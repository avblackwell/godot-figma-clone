class_name PathBoolean
extends RefCounted
## Boolean operations (union, subtract, intersect, exclude) on bezier path
## sets, and helpers to fill the resulting regions.
##
## A path set is an Array of sub-paths, each a Dictionary
## {"points": PackedVector2Array, "ins": PackedVector2Array,
##  "outs": PackedVector2Array, "closed": bool} in document coordinates, with
## handles stored as offsets like PathGeometry. Open sub-paths count as
## closed when working out areas, like fills do.
##
## How it works: every operand is flattened into short edges that remember
## which bezier segment (and which stretch of it, as curve parameters) they
## came from. All edges are split where they cross. An edge piece belongs to
## the result's outline exactly when the operation's rule gives a different
## answer just to its left and just to its right; it is kept, turned so the
## result is always on the same side. The kept pieces are chained into rings,
## and runs of pieces that come from the same bezier segment are turned back
## into one exact sub-segment of it, so curves stay curves (an ellipse minus
## a rectangle still has four smooth arcs, not a hundred corners).
##
## Every operand is filled with the non-zero rule. The rings that come out
## never cross, and holes run the other way round from their outer rings, so
## the result fills the same with the non-zero and even-odd rules.

const OP_UNION := "union"
const OP_SUBTRACT := "subtract"
const OP_INTERSECT := "intersect"
const OP_EXCLUDE := "exclude"
const OPS := [OP_UNION, OP_SUBTRACT, OP_INTERSECT, OP_EXCLUDE]

## Grid that crossing points are snapped to, so pieces meet exactly.
const SNAP := 1024.0
## How far beside an edge the inside test looks, in document units.
const SIDE := 0.004
const MIN_CURVE_STEPS := 6
const MAX_CURVE_STEPS := 64
## The closest a careful inside test looks beside a piece.
const MIN_SIDE := 0.00002
## Rows of the bucket grid used to speed up inside tests.
const BUCKETS := 64
## Result points closer than this are merged.
const MERGE_DISTANCE := 0.01


static func op_label(op: String) -> String:
	match op:
		OP_SUBTRACT:
			return "Subtract"
		OP_INTERSECT:
			return "Intersect"
		OP_EXCLUDE:
			return "Exclude"
	return "Union"


static func make_subpath(points: PackedVector2Array, ins := PackedVector2Array(), outs := PackedVector2Array(), closed := true) -> Dictionary:
	var n := points.size()
	var i2 := ins.duplicate()
	var o2 := outs.duplicate()
	i2.resize(n)
	o2.resize(n)
	return {"points": points.duplicate(), "ins": i2, "outs": o2, "closed": closed}


## Applies an affine transform to a path set (exact for beziers).
static func transform_paths(paths: Array, xf: Transform2D) -> Array:
	if xf == Transform2D.IDENTITY:
		return paths
	var linear := xf
	linear.origin = Vector2.ZERO
	var out := []
	for sp in paths:
		var pts := PackedVector2Array()
		var ins := PackedVector2Array()
		var outs := PackedVector2Array()
		for i in sp["points"].size():
			pts.append(xf * sp["points"][i])
			ins.append(linear * sp["ins"][i])
			outs.append(linear * sp["outs"][i])
		out.append({"points": pts, "ins": ins, "outs": outs, "closed": sp["closed"]})
	return out


## Exact bounds of a path set's curves.
static func paths_bounds(paths: Array) -> Rect2:
	var has_any := false
	var out := Rect2()
	for sp in paths:
		if sp["points"].is_empty():
			continue
		var b := PathGeometry.bounds(sp["points"], sp["ins"], sp["outs"], sp["closed"])
		out = b if not has_any else out.merge(b)
		has_any = true
	return out


## Polylines of a path set, one per sub-path (closed ones do not repeat
## their first point).
static func flatten_paths(paths: Array) -> Array:
	var out := []
	for sp in paths:
		var line := PathGeometry.flatten(sp["points"], sp["ins"], sp["outs"], sp["closed"])
		if line.size() >= 2:
			out.append(line)
	return out


# --- Boolean operations -----------------------------------------------------

## Combines `operands` (each a path set, back to front) with `op`. Returns
## {"paths": path set, "rings": Array of closed polylines}. Union of a single
## operand tidies it up: overlaps merge and self-crossings are resolved.
static func combine(operands: Array, op: String) -> Dictionary:
	var result := _combine(operands, op)
	# A piece that runs a hair from another edge (a shape touching another
	# at a point or along a tangent, as the rings of an Exclude result do)
	# can be misjudged when the inside test looks past that edge. Looking
	# only as far as the nearest other edge fixes that.
	if not result["balanced"]:
		var careful := _combine(operands, op, true)
		if careful["balanced"]:
			result = careful
	# Crossings that land a hair apart can, after snapping, leave a piece
	# misjudged and a ring unclosed. Moving everything by a tiny odd amount
	# changes how points snap; the result is moved back.
	var attempt := 0
	while not result["balanced"] and attempt < 3:
		attempt += 1
		var shift := Vector2(0.000731, 0.000419) * attempt
		var moved := operands.map(func(o): return transform_paths(o, Transform2D(0.0, shift)))
		var retry := _combine(moved, op, true)
		if retry["balanced"] or attempt == 3:
			var back := Transform2D(0.0, -shift)
			retry["paths"] = transform_paths(retry["paths"], back)
			retry["rings"] = retry["rings"].map(func(r): return back * r)
			if retry["balanced"]:
				result = retry
	result.erase("balanced")
	return result


static func _combine(operands: Array, op: String, careful := false) -> Dictionary:
	var curves := []
	var edges := []
	var by_operand := []
	for k in operands.size():
		var own := []
		_flatten_operand(operands[k], k, curves, edges, own)
		by_operand.append(own)
	if edges.is_empty():
		return {"paths": [], "rings": [], "balanced": true}
	var tests := []
	for own in by_operand:
		tests.append(_make_tester(own))
	var pieces := _split_edges(edges)
	var near := _piece_rows(pieces) if careful else {}
	var kept := []
	for e in pieces:
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		var d := b - a
		var length := d.length()
		if length <= 0.0:
			continue
		var n := Vector2(-d.y, d.x) / length
		var m := (a + b) * 0.5
		# Look just beside the piece; short pieces (between crossings that
		# lie close together) look closer, so the test stays beside them.
		var side := clampf(length * 0.25, SIDE * 0.05, SIDE)
		if careful:
			side = minf(side, maxf(_nearest_other(near, e, m, side) * 0.45, MIN_SIDE))
		var plus := _rule(op, tests, m + n * side)
		var minus := _rule(op, tests, m - n * side)
		if plus == minus:
			continue
		if plus:
			kept.append(e)
		else:
			kept.append([b, a, e[2], e[4], e[3]])
	var rings := _chain(kept)
	# Every point must have as many pieces leaving as arriving.
	var balance := {}
	for e in kept:
		var ka := _pkey(e[0])
		var kb := _pkey(e[1])
		balance[ka] = balance.get(ka, 0) + 1
		balance[kb] = balance.get(kb, 0) - 1
	var balanced := balance.values().all(func(v): return v == 0)
	var paths := []
	var polylines := []
	for ring in rings:
		var sp := _rebuild(ring, curves)
		if sp["points"].size() >= 2:
			paths.append(sp)
		var line := PackedVector2Array()
		for e in ring:
			line.append(e[0])
		if line.size() >= 3:
			polylines.append(line)
	return {"paths": paths, "rings": polylines, "balanced": balanced}


## Pieces bucketed by the rows of y they span, for _nearest_other().
static func _piece_rows(pieces: Array) -> Dictionary:
	var y0 := INF
	var y1 := -INF
	for e in pieces:
		y0 = minf(y0, minf(e[0].y, e[1].y))
		y1 = maxf(y1, maxf(e[0].y, e[1].y))
	var count := clampi(pieces.size() / 4, 1, 4096)
	var h := maxf((y1 - y0) / count, SIDE)
	var rows := []
	rows.resize(count)
	for r in count:
		rows[r] = []
	for e in pieces:
		var lo := clampi(floori((minf(e[0].y, e[1].y) - y0) / h), 0, count - 1)
		var hi := clampi(floori((maxf(e[0].y, e[1].y) - y0) / h), 0, count - 1)
		for r in range(lo, hi + 1):
			rows[r].append(e)
	return {"y0": y0, "h": h, "rows": rows}


## Distance from `m` (the middle of piece `e`) to the nearest other piece
## within `reach`, or `reach` when none is that close.
static func _nearest_other(near: Dictionary, e: Array, m: Vector2, reach: float) -> float:
	var rows: Array = near["rows"]
	var lo := clampi(floori((m.y - reach - near["y0"]) / near["h"]), 0, rows.size() - 1)
	var hi := clampi(floori((m.y + reach - near["y0"]) / near["h"]), 0, rows.size() - 1)
	var best := reach
	for r in range(lo, hi + 1):
		for o in rows[r]:
			if o == e:
				continue
			var a: Vector2 = o[0]
			var b: Vector2 = o[1]
			if minf(a.x, b.x) > m.x + best or maxf(a.x, b.x) < m.x - best:
				continue
			best = minf(best, Geometry2D.get_closest_point_to_segment(m, a, b).distance_to(m))
	return best


static func _rule(op: String, tests: Array, p: Vector2) -> bool:
	match op:
		OP_INTERSECT:
			for t in tests:
				if not _inside(t, p):
					return false
			return not tests.is_empty()
		OP_SUBTRACT:
			if tests.is_empty() or not _inside(tests[0], p):
				return false
			for i in range(1, tests.size()):
				if _inside(tests[i], p):
					return false
			return true
		OP_EXCLUDE:
			var count := 0
			for t in tests:
				if _inside(t, p):
					count += 1
			return count % 2 == 1
	for t in tests:
		if _inside(t, p):
			return true
	return false


## Adds the edges of one operand. Each edge is [a, b, curve index, t0, t1].
static func _flatten_operand(paths: Array, k: int, curves: Array, edges: Array, own: Array) -> void:
	for sp in paths:
		var pts: PackedVector2Array = sp["points"]
		var n := pts.size()
		if n < 2:
			continue
		# Areas are always closed, so an open path gets its closing segment.
		for i in n:
			var j := (i + 1) % n
			var seg := [pts[i], pts[i] + sp["outs"][i], pts[j] + sp["ins"][j], pts[j]]
			if i == n - 1 and not sp["closed"]:
				seg = [pts[i], pts[i], pts[j], pts[j]]
			var c := curves.size()
			curves.append(seg)
			if PathGeometry.is_straight(seg):
				_add_edge(seg[0], seg[3], c, 0.0, 1.0, edges, own)
				continue
			var reach: float = seg[0].distance_to(seg[1]) + seg[1].distance_to(seg[2]) + seg[2].distance_to(seg[3])
			var steps := clampi(ceili(sqrt(reach) * 1.6), MIN_CURVE_STEPS, MAX_CURVE_STEPS)
			var prev: Vector2 = seg[0]
			var prev_t := 0.0
			for s in range(1, steps + 1):
				var t := float(s) / steps
				var q := PathGeometry.cubic_point(seg, t)
				_add_edge(prev, q, c, prev_t, t, edges, own)
				prev = q
				prev_t = t


static func _add_edge(a: Vector2, b: Vector2, c: int, t0: float, t1: float, edges: Array, own: Array) -> void:
	if a.distance_squared_to(b) < 1e-12:
		return
	var e := [a, b, c, t0, t1]
	edges.append(e)
	own.append(e)


## A structure for fast non-zero inside tests against one operand's edges:
## edges bucketed by the rows of y they span.
static func _make_tester(own: Array) -> Dictionary:
	if own.is_empty():
		return {"empty": true}
	var y0 := INF
	var y1 := -INF
	for e in own:
		y0 = minf(y0, minf(e[0].y, e[1].y))
		y1 = maxf(y1, maxf(e[0].y, e[1].y))
	var h := maxf((y1 - y0) / BUCKETS, 1e-6)
	var rows := []
	rows.resize(BUCKETS)
	for r in BUCKETS:
		rows[r] = []
	for e in own:
		var lo := clampi(floori((minf(e[0].y, e[1].y) - y0) / h), 0, BUCKETS - 1)
		var hi := clampi(floori((maxf(e[0].y, e[1].y) - y0) / h), 0, BUCKETS - 1)
		for r in range(lo, hi + 1):
			rows[r].append(e)
	return {"empty": false, "y0": y0, "y1": y1, "h": h, "rows": rows}


static func _inside(t: Dictionary, p: Vector2) -> bool:
	if t["empty"] or p.y < t["y0"] or p.y > t["y1"]:
		return false
	var r := clampi(floori((p.y - t["y0"]) / t["h"]), 0, BUCKETS - 1)
	var winding := 0
	for e in t["rows"][r]:
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		if a.y <= p.y:
			if b.y > p.y and (b - a).cross(p - a) > 0.0:
				winding += 1
		elif b.y <= p.y and (b - a).cross(p - a) < 0.0:
			winding -= 1
	return winding != 0


static func _snap(p: Vector2) -> Vector2:
	return Vector2(roundf(p.x * SNAP), roundf(p.y * SNAP)) / SNAP


## Splits every edge where it meets another, snaps the pieces' ends to the
## grid and drops repeats (edges that lie on top of each other).
static func _split_edges(edges: Array) -> Array:
	var n := edges.size()
	var splits := []
	splits.resize(n)
	var order := []
	order.resize(n)
	var min_x := PackedFloat64Array()
	var max_x := PackedFloat64Array()
	min_x.resize(n)
	max_x.resize(n)
	for i in n:
		splits[i] = []
		order[i] = i
		min_x[i] = minf(edges[i][0].x, edges[i][1].x)
		max_x[i] = maxf(edges[i][0].x, edges[i][1].x)
	order.sort_custom(func(x, y): return min_x[x] < min_x[y])
	for oi in n:
		var i: int = order[oi]
		var ea: Array = edges[i]
		var a1: Vector2 = ea[0]
		var b1: Vector2 = ea[1]
		var ylo := minf(a1.y, b1.y)
		var yhi := maxf(a1.y, b1.y)
		for oj in range(oi + 1, n):
			var j: int = order[oj]
			if min_x[j] > max_x[i] + 1e-9:
				break
			var eb: Array = edges[j]
			var a2: Vector2 = eb[0]
			var b2: Vector2 = eb[1]
			if maxf(a2.y, b2.y) < ylo - 1e-9 or minf(a2.y, b2.y) > yhi + 1e-9:
				continue
			_intersect(a1, b1, a2, b2, splits[i], splits[j])
	var out := []
	var seen := {}
	for i in n:
		var e: Array = edges[i]
		var ts: Array = splits[i]
		ts.sort_custom(func(x, y): return x[0] < y[0])
		var cuts := [[0.0, e[0]]] + ts + [[1.0, e[1]]]
		var prev := _snap(e[0])
		var prev_f := 0.0
		for k in range(1, cuts.size()):
			var f: float = cuts[k][0]
			var q := _snap(cuts[k][1])
			if q == prev:
				continue
			var t0: float = lerpf(e[3], e[4], prev_f)
			var t1: float = lerpf(e[3], e[4], f)
			var key := _edge_key(prev, q)
			if not seen.has(key):
				seen[key] = true
				out.append([prev, q, e[2], t0, t1])
			prev = q
			prev_f = f
	return out


static func _edge_key(a: Vector2, b: Vector2) -> Vector4i:
	var ka := Vector2i(roundi(a.x * SNAP), roundi(a.y * SNAP))
	var kb := Vector2i(roundi(b.x * SNAP), roundi(b.y * SNAP))
	if kb.x < ka.x or (kb.x == ka.x and kb.y < ka.y):
		var tmp := ka
		ka = kb
		kb = tmp
	return Vector4i(ka.x, ka.y, kb.x, kb.y)


## Records where two edges meet: [fraction along the edge, point]. Both
## edges get the very same point, so their pieces meet exactly.
static func _intersect(a1: Vector2, b1: Vector2, a2: Vector2, b2: Vector2, s1: Array, s2: Array) -> void:
	var d1 := b1 - a1
	var d2 := b2 - a2
	var denom := d1.cross(d2)
	var l1 := d1.length_squared()
	var l2 := d2.length_squared()
	const TOL := 1e-9
	if absf(denom) > 1e-12 * sqrt(l1 * l2) and absf(denom) > 1e-14:
		var w := a2 - a1
		var t := w.cross(d2) / denom
		var u := w.cross(d1) / denom
		if t < -TOL or t > 1.0 + TOL or u < -TOL or u > 1.0 + TOL:
			return
		var t_inner := t > TOL and t < 1.0 - TOL
		var u_inner := u > TOL and u < 1.0 - TOL
		if not t_inner and not u_inner:
			return
		# Where one edge ends on the other, use that end point itself.
		var p := a1 + d1 * t
		if not u_inner:
			p = a2 if u <= TOL else b2
		elif not t_inner:
			p = a1 if t <= TOL else b1
		if t_inner:
			s1.append([t, p])
		if u_inner:
			s2.append([u, p])
		return
	# Parallel: only collinear overlaps matter.
	if absf((a2 - a1).cross(d1)) > 1e-6 * sqrt(l1):
		return
	for p in [a2, b2]:
		var t: float = (p - a1).dot(d1) / l1
		if t > TOL and t < 1.0 - TOL:
			s1.append([t, p])
	for p in [a1, b1]:
		var u: float = (p - a2).dot(d2) / l2
		if u > TOL and u < 1.0 - TOL:
			s2.append([u, p])


## Joins kept pieces end to start into closed rings.
static func _chain(kept: Array) -> Array:
	var outgoing := {}
	for i in kept.size():
		var k := _pkey(kept[i][0])
		if not outgoing.has(k):
			outgoing[k] = []
		outgoing[k].append(i)
	var used := PackedByteArray()
	used.resize(kept.size())
	var rings := []
	for start in kept.size():
		if used[start]:
			continue
		var ring := [kept[start]]
		used[start] = 1
		# Where each vertex of the open chain sits in it, to cut off loops
		# that close before getting back to the start.
		var at := {_pkey(kept[start][0]): 0}
		var current: Array = kept[start]
		var guard := 0
		while guard < kept.size() + 1 and not ring.is_empty():
			guard += 1
			var end_key := _pkey(current[1])
			if at.has(end_key):
				var k: int = at[end_key]
				var loop := ring.slice(k)
				if loop.size() >= 2:
					rings.append(loop)
				for e in loop:
					at.erase(_pkey(e[0]))
				ring = ring.slice(0, k)
				if ring.is_empty():
					break
				at[end_key] = k
				current = ring[ring.size() - 1]
				at.erase(end_key)
				end_key = _pkey(current[1])
			var next := -1
			var best_turn := -INF
			var d: Vector2 = current[1] - current[0]
			for cand in outgoing.get(end_key, []):
				if used[cand]:
					continue
				# Where several pieces leave one point, take the one that turns
				# furthest towards the inside, so touching shapes come out as
				# separate outlines rather than one figure eight.
				var c: Vector2 = kept[cand][1] - kept[cand][0]
				var turn := atan2(d.cross(c), d.dot(c))
				if kept[cand][2] == current[2] and absf(kept[cand][3] - current[4]) < 1e-7:
					turn += 0.001
				if turn > best_turn:
					best_turn = turn
					next = cand
			if next < 0:
				# A dead end (only after rounding trouble): drop the rest.
				break
			used[next] = 1
			at[end_key] = ring.size()
			current = kept[next]
			ring.append(current)
	return rings


static func _pkey(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * SNAP), roundi(p.y * SNAP))


## Turns a ring of pieces back into a bezier sub-path.
static func _rebuild(ring: Array, curves: Array) -> Dictionary:
	var n := ring.size()
	# Start where one run of pieces from the same curve ends.
	var begin := 0
	for i in n:
		if not _continues(ring[(i - 1 + n) % n], ring[i]):
			begin = i
			break
	var runs := []
	var i := 0
	while i < n:
		var first: Array = ring[(begin + i) % n]
		var last := first
		i += 1
		while i < n and _continues(last, ring[(begin + i) % n]):
			last = ring[(begin + i) % n]
			i += 1
		runs.append([first[0], last[1], first[2], first[3], last[4]])
	var pts := PackedVector2Array()
	var ins := PackedVector2Array()
	var outs := PackedVector2Array()
	var m := runs.size()
	pts.resize(m)
	ins.resize(m)
	outs.resize(m)
	for r in m:
		var run: Array = runs[r]
		pts[r] = run[0]
		var seg: Array = curves[run[2]]
		if PathGeometry.is_straight(seg):
			continue
		var sub := _sub_cubic(seg, run[3], run[4])
		outs[r] = sub[1] - sub[0]
		ins[(r + 1) % m] = sub[2] - sub[3]
	return _tidy({"points": pts, "ins": ins, "outs": outs, "closed": true})


static func _continues(a: Array, b: Array) -> bool:
	return a[2] == b[2] and absf(a[4] - b[3]) < 1e-7


## The part of a cubic between parameters ta and tb (reversed if tb < ta).
static func _sub_cubic(seg: Array, ta: float, tb: float) -> Array:
	if tb < ta:
		var r := _sub_cubic(seg, tb, ta)
		return [r[3], r[2], r[1], r[0]]
	var right: Array = seg if ta <= 0.0 else PathGeometry.split(seg, ta)[1]
	if 1.0 - ta < 1e-9:
		return [right[0], right[0], right[0], right[0]]
	var tt := (tb - ta) / (1.0 - ta)
	return right if tt >= 1.0 else PathGeometry.split(right, tt)[0]


## Drops vertices that sit in the middle of a straight run and repeated
## vertices.
static func _tidy(sp: Dictionary) -> Dictionary:
	var pts: PackedVector2Array = sp["points"]
	var ins: PackedVector2Array = sp["ins"]
	var outs: PackedVector2Array = sp["outs"]
	var changed := true
	while changed and pts.size() > 3:
		changed = false
		var n := pts.size()
		for i in n:
			var prev := pts[(i - 1 + n) % n]
			var p := pts[i]
			var next := pts[(i + 1) % n]
			var straight_in := ins[i] == Vector2.ZERO and outs[(i - 1 + n) % n] == Vector2.ZERO
			var straight_out := outs[i] == Vector2.ZERO and ins[(i + 1) % n] == Vector2.ZERO
			# Points closer than this are one point (crossings a hair apart).
			var drop := p.distance_squared_to(next) < MERGE_DISTANCE * MERGE_DISTANCE and n > 3
			if not drop and straight_in and straight_out:
				var u := p - prev
				var v := next - p
				drop = absf(u.cross(v)) <= 1e-6 * maxf(u.length() * v.length(), 1e-12) and u.dot(v) > 0.0
			if drop and p.distance_squared_to(next) < MERGE_DISTANCE * MERGE_DISTANCE:
				# Keep this point's incoming handle on the next point.
				var j := (i + 1) % n
				ins[j] = ins[i] if ins[i] != Vector2.ZERO else ins[j]
				pts[j] = (p + next) * 0.5
			if drop:
				pts.remove_at(i)
				ins.remove_at(i)
				outs.remove_at(i)
				changed = true
				break
	return {"points": pts, "ins": ins, "outs": outs, "closed": true}


# --- Filling ----------------------------------------------------------------

## Convex pieces (trapezoids and triangles) that cover the non-zero area of
## `rings`, for drawing with draw_colored_polygon. The rings must not cross
## each other, as combine() guarantees.
static func fill_polygons(rings: Array) -> Array:
	var edges := []
	var ys := {}
	for ring in rings:
		var n: int = ring.size()
		for i in n:
			var a: Vector2 = ring[i]
			var b: Vector2 = ring[(i + 1) % n]
			ys[a.y] = true
			if absf(a.y - b.y) < 1e-12:
				continue
			edges.append([a, b] if a.y < b.y else [b, a])
			edges[edges.size() - 1].append(1 if a.y < b.y else -1)
	if edges.is_empty():
		return []
	var levels := ys.keys()
	levels.sort()
	edges.sort_custom(func(x, y): return x[0].y < y[0].y)
	var out := []
	var active := []
	var next_edge := 0
	for li in range(levels.size() - 1):
		var y0: float = levels[li]
		var y1: float = levels[li + 1]
		if y1 - y0 < 1e-9:
			continue
		while next_edge < edges.size() and edges[next_edge][0].y <= y0 + 1e-12:
			active.append(edges[next_edge])
			next_edge += 1
		active = active.filter(func(e): return e[1].y > y0 + 1e-12)
		var ym := (y0 + y1) * 0.5
		var crossing := []
		for e in active:
			if e[0].y <= ym and e[1].y >= ym:
				crossing.append([_x_at(e, y0), _x_at(e, y1), _x_at(e, ym), e[2]])
		crossing.sort_custom(func(x, y): return x[2] < y[2])
		var winding := 0
		var left: Array = []
		for c in crossing:
			var before := winding
			winding += c[3]
			if before == 0 and winding != 0:
				left = c
			elif before != 0 and winding == 0:
				var poly := PackedVector2Array()
				poly.append(Vector2(left[0], y0))
				if absf(c[0] - left[0]) > 1e-9:
					poly.append(Vector2(c[0], y0))
				poly.append(Vector2(c[1], y1))
				if absf(c[1] - left[1]) > 1e-9:
					poly.append(Vector2(left[1], y1))
				if poly.size() >= 3:
					out.append(poly)
	return out


static func _x_at(e: Array, y: float) -> float:
	var a: Vector2 = e[0]
	var b: Vector2 = e[1]
	var t := clampf((y - a.y) / (b.y - a.y), 0.0, 1.0)
	return lerpf(a.x, b.x, t)


## Non-zero inside test against closed polylines.
static func rings_contain(rings: Array, p: Vector2) -> bool:
	var winding := 0
	for ring in rings:
		var n: int = ring.size()
		for i in n:
			var a: Vector2 = ring[i]
			var b: Vector2 = ring[(i + 1) % n]
			if a.y <= p.y:
				if b.y > p.y and (b - a).cross(p - a) > 0.0:
					winding += 1
			elif b.y <= p.y and (b - a).cross(p - a) < 0.0:
				winding -= 1
	return winding != 0


## Distance from `p` to the nearest ring edge.
static func rings_distance(rings: Array, p: Vector2) -> float:
	var best := INF
	for ring in rings:
		var n: int = ring.size()
		for i in n:
			var q := Geometry2D.get_closest_point_to_segment(p, ring[i], ring[(i + 1) % n])
			best = minf(best, q.distance_to(p))
	return best


## SVG path data for a path set.
static func to_svg_path(paths: Array, num: Callable) -> String:
	var parts := PackedStringArray()
	for sp in paths:
		var pts: PackedVector2Array = sp["points"]
		var n := pts.size()
		if n < 2:
			continue
		var d := "M%s %s" % [num.call(pts[0].x), num.call(pts[0].y)]
		var segs := n if sp["closed"] else n - 1
		for i in segs:
			var j := (i + 1) % n
			var c1: Vector2 = pts[i] + sp["outs"][i]
			var c2: Vector2 = pts[j] + sp["ins"][j]
			if c1 == pts[i] and c2 == pts[j]:
				d += " L%s %s" % [num.call(pts[j].x), num.call(pts[j].y)]
			else:
				d += " C%s %s %s %s %s %s" % [num.call(c1.x), num.call(c1.y), num.call(c2.x), num.call(c2.y), num.call(pts[j].x), num.call(pts[j].y)]
		if sp["closed"]:
			d += "Z"
		parts.append(d)
	return " ".join(parts)
