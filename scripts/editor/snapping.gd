class_name Snapping
extends RefCounted
## Smart guides: snapping a moving selection, a resize handle or a drawing
## point to the edges and centres of other layers and to equal spacing, and
## working out the guide lines, spacing hints and measurements to draw.
##
## Pure geometry on Rect2s in document coordinates, so it knows nothing about
## layers, frames or the canvas. CanvasView decides which rects are targets
## (other visible layers near the view, not the ones being edited) and turns
## screen distances into document units.

const AXIS_X := 0
const AXIS_Y := 1
## Indices into rect_values(): the start edge, the centre and the end edge.
const START := 0
const CENTER := 1
const END := 2
const ALL := [START, CENTER, END]

## Rects (document coordinates) that can be snapped to.
var targets: Array = []
## How close (document units) a value must come before it snaps.
var threshold := 6.0
## Values this close count as aligned when collecting guides and hints. Half
## a pixel when positions are rounded to the pixel grid, since a centre on a
## half pixel can then only come within half a pixel of another.
var epsilon := 0.01

var _lines := [[], []]
## Extra lines to snap to that belong to no layer: ruler guides and layout
## grid lines, per axis (see add_lines()).
var lines := [[], []]


func _init(p_targets: Array = [], p_threshold := 6.0, p_epsilon := 0.01) -> void:
	targets = p_targets
	threshold = p_threshold
	epsilon = p_epsilon
	for t in targets:
		for axis in 2:
			for v in rect_values(t, axis):
				_lines[axis].append(v)


## Adds lines across `axis` (x values for AXIS_X) to snap to, such as ruler
## guides and layout grid lines. Edges that line up with one get a guide.
func add_lines(axis: int, values: Array) -> void:
	for v in values:
		lines[axis].append(float(v))
		_lines[axis].append(float(v))


static func rect_values(r: Rect2, axis: int) -> Array:
	return [r.position[axis], r.position[axis] + r.size[axis] * 0.5, r.end[axis]]


static func _cross(axis: int) -> int:
	return AXIS_Y if axis == AXIS_X else AXIS_X


## The offset that brings the nearest of `values` onto a target line along
## `axis`, or NAN when none is within the threshold.
func snap_values(values: Array, axis: int) -> float:
	var best := NAN
	for v in values:
		for t in _lines[axis]:
			var d: float = t - v
			if absf(d) <= threshold and (is_nan(best) or absf(d) < absf(best)):
				best = d
	return best


## `p` with each coordinate moved onto the nearest target line in reach.
func snap_point(p: Vector2, snap_x := true, snap_y := true) -> Vector2:
	if snap_x:
		var dx := snap_values([p.x], AXIS_X)
		if not is_nan(dx):
			p.x += dx
	if snap_y:
		var dy := snap_values([p.y], AXIS_Y)
		if not is_nan(dy):
			p.y += dy
	return p


## The distance along `dir` (a unit vector) that brings the nearest of
## `points` onto a target line, or NAN when none is within the threshold.
## Used for the edges of a turned layer, which can only move along its own
## axis: a point that slides along `dir` crosses a vertical line and a
## horizontal one, and either can catch it.
func snap_along(points: Array, dir: Vector2) -> float:
	var best := NAN
	for axis in 2:
		var step: float = dir[axis]
		# Nearly parallel to the lines of this axis: the edge would have to
		# travel far to reach one, which feels like a jump rather than a snap.
		if absf(step) < 0.2:
			continue
		for p in points:
			for t in _lines[axis]:
				var gap: float = t - p[axis]
				if absf(gap) > threshold:
					continue
				var s := gap / step
				if is_nan(best) or absf(s) < absf(best):
					best = s
	return best


## Offset for a selection being moved to `rect`: edges and centres snap to
## other layers' edges and centres, or the selection snaps to a spot where it
## would be spaced equally with its neighbours, whichever is closer.
func snap_move(rect: Rect2, snap_x := true, snap_y := true) -> Vector2:
	var out := Vector2.ZERO
	for axis in 2:
		if (axis == AXIS_X and not snap_x) or (axis == AXIS_Y and not snap_y):
			continue
		var best := snap_values(rect_values(rect, axis), axis)
		for pos in spacing_positions(rect, axis):
			var d: float = pos - rect.position[axis]
			# Ties go to alignment.
			if absf(d) <= threshold and (is_nan(best) or absf(d) < absf(best) - 0.0001):
				best = d
		if not is_nan(best):
			out[axis] = best
	return out


# --- Equal spacing ----------------------------------------------------------

## Targets that share some of `rect`'s extent across `axis`, so they sit in
## the same row (axis X) or column (axis Y), sorted by start along `axis`.
func _row(rect: Rect2, axis: int) -> Array:
	var c := _cross(axis)
	var lo := rect.position[c]
	var hi := rect.end[c]
	var out := []
	for t in targets:
		var r: Rect2 = t
		if minf(hi, r.end[c]) - maxf(lo, r.position[c]) > 0.0:
			out.append(r)
	out.sort_custom(func(a: Rect2, b: Rect2): return a.position[axis] < b.position[axis])
	return out


static func _free(row: Array, axis: int, a: float, b: float, skip: Array = []) -> bool:
	for r in row:
		if skip.has(r):
			continue
		if minf(b, r.end[axis]) - maxf(a, r.position[axis]) > 0.0001:
			return false
	return true


## Start positions along `axis` where `rect` would be spaced equally with
## layers in its row: as far from a neighbour as that neighbour is from the
## next one, or centred in the gap between two neighbours.
func spacing_positions(rect: Rect2, axis: int) -> Array:
	var row := _row(rect, axis)
	var size: float = rect.size[axis]
	var out := []
	for i in row.size():
		for j in row.size():
			var b: Rect2 = row[i]
			var c: Rect2 = row[j]
			var gap: float = c.position[axis] - b.end[axis]
			if i == j or gap < 0.0 or not _free(row, axis, b.end[axis], c.position[axis], [b, c]):
				continue
			# After c, before b, or in the middle between them.
			var after: float = c.end[axis] + gap
			if _free(row, axis, c.end[axis], after + size, [c]):
				out.append(after)
			var before: float = b.position[axis] - gap - size
			if _free(row, axis, before, b.position[axis], [b]):
				out.append(before)
			if gap >= size:
				out.append(b.end[axis] + (gap - size) * 0.5)
	return out


## Equal gaps around `rect` at its current place, as pairs of [from, to]
## along `axis`, or [] when the gaps either side of it are not repeated. The
## chain extends past the immediate neighbours while the gaps stay equal.
func spacing_hints(rect: Rect2, axis: int) -> Array:
	var row := _row(rect, axis)
	var lo: float = rect.position[axis]
	var hi: float = rect.end[axis]
	var left := _neighbour(row, axis, lo, true)
	var right := _neighbour(row, axis, hi, false)
	var gl := NAN if left.is_empty() else lo - float(left["edge"])
	var gr := NAN if right.is_empty() else float(right["edge"]) - hi
	var gap := NAN
	if not is_nan(gl) and not is_nan(gr) and absf(gl - gr) <= epsilon:
		gap = gl
	var chain_l := _chain(row, axis, left, gl, true)
	var chain_r := _chain(row, axis, right, gr, false)
	if is_nan(gap):
		if not chain_l.is_empty():
			gap = gl
		elif not chain_r.is_empty():
			gap = gr
	if is_nan(gap) or gap <= 0.0:
		return []
	var out := []
	if not is_nan(gl) and absf(gl - gap) <= epsilon:
		out.append(_gap_hint(rect, left["rect"], axis, float(left["edge"]), lo))
		out.append_array(chain_l)
	if not is_nan(gr) and absf(gr - gap) <= epsilon:
		out.append(_gap_hint(rect, right["rect"], axis, hi, float(right["edge"])))
		out.append_array(chain_r)
	return out


## The nearest layer before `edge` (its end edge) or after it (its start edge).
func _neighbour(row: Array, axis: int, edge: float, before: bool) -> Dictionary:
	var best := {}
	for r in row:
		var e: float = r.end[axis] if before else r.position[axis]
		var ok := e <= edge + epsilon if before else e >= edge - epsilon
		if not ok:
			continue
		if best.is_empty() or (e > float(best["edge"]) if before else e < float(best["edge"])):
			best = {"rect": r, "edge": e}
	return best


func _chain(row: Array, axis: int, start: Dictionary, gap: float, before: bool) -> Array:
	var out := []
	if start.is_empty() or is_nan(gap):
		return out
	var current: Rect2 = start["rect"]
	for _guard in row.size():
		var edge: float = current.position[axis] if before else current.end[axis]
		var next := _neighbour(row, axis, edge, before)
		if next.is_empty():
			break
		var g: float = edge - float(next["edge"]) if before else float(next["edge"]) - edge
		if absf(g - gap) > epsilon:
			break
		var a: float = float(next["edge"]) if before else edge
		var b: float = edge if before else float(next["edge"])
		out.append(_gap_hint(current, next["rect"], axis, a, b))
		current = next["rect"]
	return out


## A gap from `a` to `b` along `axis`, drawn across the middle of the part
## the two rects share on the other axis.
static func _gap_hint(r1: Rect2, r2: Rect2, axis: int, a: float, b: float) -> Dictionary:
	var c := _cross(axis)
	var lo := maxf(r1.position[c], r2.position[c])
	var hi := minf(r1.end[c], r2.end[c])
	var mid := (lo + hi) * 0.5 if hi >= lo else (r1.get_center()[c] + r2.get_center()[c]) * 0.5
	return {"axis": axis, "from": a, "to": b, "at": mid, "value": b - a}


# --- Guides -----------------------------------------------------------------

## Alignment guides for `rect`: one per edge or centre (limited to `x_parts`
## and `y_parts`, indices into rect_values()) that lines up with targets.
## Each guide is {axis, value, from, to, marks}: a line across `axis` at
## `value` running from `from` to `to` on the other axis, with a cross drawn
## at each mark (the aligned corners and centres).
func guides_for_rect(rect: Rect2, x_parts: Array = ALL, y_parts: Array = ALL) -> Array:
	var out := []
	for axis in 2:
		var parts := x_parts if axis == AXIS_X else y_parts
		var values := rect_values(rect, axis)
		var done := []
		for i in parts:
			var v: float = values[i]
			if done.any(func(d): return absf(d - v) <= epsilon):
				continue
			var g := _guide_at(axis, v, [_marks_for(rect, axis, i)])
			if not g.is_empty():
				done.append(v)
				out.append(g)
	return out


## Guides through a single point (a drawing corner or a line end point).
func guides_for_point(p: Vector2) -> Array:
	var out := []
	for axis in 2:
		var g := _guide_at(axis, p[axis], [PackedVector2Array([p])])
		if not g.is_empty():
			out.append(g)
	return out


func _guide_at(axis: int, v: float, own_marks: Array) -> Dictionary:
	var c := _cross(axis)
	var marks := PackedVector2Array()
	for m in own_marks:
		marks.append_array(m)
	var own := marks.size()
	for t in targets:
		var vals := rect_values(t, axis)
		for i in 3:
			if absf(vals[i] - v) <= epsilon:
				marks.append_array(_marks_for(t, axis, i))
	if marks.size() == own and not lines[axis].any(func(l): return absf(l - v) <= epsilon):
		return {}
	var lo := INF
	var hi := -INF
	for i in marks.size():
		var p := marks[i]
		p[axis] = v
		marks[i] = p
		lo = minf(lo, p[c])
		hi = maxf(hi, p[c])
	return {"axis": axis, "value": v, "from": lo, "to": hi, "marks": marks}


static func _marks_for(r: Rect2, axis: int, part: int) -> PackedVector2Array:
	var c := _cross(axis)
	var v: float = rect_values(r, axis)[part]
	var pts := PackedVector2Array()
	var cross_values: Array = [rect_values(r, c)[CENTER]] if part == CENTER else [r.position[c], r.end[c]]
	for cv in cross_values:
		var p := Vector2.ZERO
		p[axis] = v
		p[c] = cv
		pts.append(p)
	return pts


# --- Measuring --------------------------------------------------------------

## Distances from `sel` to `other`, as shown while holding Alt over a layer.
## Returns lines {from, to, value} plus dashed `extensions` [from, to] that
## carry a measurement line over to the other layer when they do not share
## that row or column.
static func measure(sel: Rect2, other: Rect2) -> Dictionary:
	var lines := []
	var extensions := []
	var apart := [sel.end.x <= other.position.x or other.end.x <= sel.position.x, sel.end.y <= other.position.y or other.end.y <= sel.position.y]
	for axis in 2:
		var c := _cross(axis)
		# Beside each other: only the gap between them counts.
		if apart[c] and not apart[axis]:
			continue
		var s0: float = sel.position[axis]
		var s1: float = sel.end[axis]
		var t0: float = other.position[axis]
		var t1: float = other.end[axis]
		var segments := []
		if s1 <= t0:
			segments.append([s1, t0, t0])
		elif t1 <= s0:
			segments.append([t1, s0, t1])
		else:
			if absf(s0 - t0) > 0.0001:
				segments.append([minf(s0, t0), maxf(s0, t0), t0])
			if absf(s1 - t1) > 0.0001:
				segments.append([minf(s1, t1), maxf(s1, t1), t1])
		# Draw across the middle of the selection, or of the part the two
		# layers share when the selection is inside the other layer.
		var at := sel.get_center()[c]
		for seg in segments:
			var a := Vector2.ZERO
			var b := Vector2.ZERO
			a[axis] = seg[0]
			b[axis] = seg[1]
			a[c] = at
			b[c] = at
			lines.append({"from": a, "to": b, "value": float(seg[1]) - float(seg[0])})
			# The edge of the other layer this line ends on, if the line
			# misses the other layer, needs a dashed extension to reach it.
			if at < other.position[c] or at > other.end[c]:
				var e0 := Vector2.ZERO
				var e1 := Vector2.ZERO
				e0[axis] = seg[2]
				e1[axis] = seg[2]
				e0[c] = at
				e1[c] = other.position[c] if at < other.position[c] else other.end[c]
				extensions.append([e0, e1])
	return {"lines": lines, "extensions": extensions}
