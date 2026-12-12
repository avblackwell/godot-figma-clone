class_name PathGeometry
extends RefCounted
## Pure functions for cubic bezier paths, shared by the model and the pen,
## pencil and point-editing tools.
##
## A path is a list of vertices. Each vertex has a position plus an incoming
## and an outgoing handle, both stored as offsets from the vertex. A handle of
## (0, 0) means "no handle", so a vertex with two zero handles is a sharp
## corner. Segment i runs from vertex i to vertex i + 1 (and, for a closed
## path, from the last vertex back to the first).

const FLATTEN_STEPS := 24


static func segment_count(count: int, closed: bool) -> int:
	if count < 2:
		return 0
	return count if closed else count - 1


## The four control points of segment `i`.
static func segment(points: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array, i: int) -> Array:
	var j := (i + 1) % points.size()
	var a := points[i]
	var b := points[j]
	return [a, a + outs[i], b + ins[j], b]


static func is_straight(seg: Array) -> bool:
	return seg[1] == seg[0] and seg[2] == seg[3]


static func cubic_point(seg: Array, t: float) -> Vector2:
	var u := 1.0 - t
	return seg[0] * (u * u * u) + seg[1] * (3.0 * u * u * t) + seg[2] * (3.0 * u * t * t) + seg[3] * (t * t * t)


## Polyline through the whole path. Closed paths do not repeat the first
## point at the end.
static func flatten(points: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array, closed: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	if points.is_empty():
		return out
	out.append(points[0])
	var n := segment_count(points.size(), closed)
	for i in n:
		var seg := segment(points, ins, outs, i)
		if is_straight(seg):
			out.append(seg[3])
		else:
			for s in range(1, FLATTEN_STEPS + 1):
				out.append(cubic_point(seg, float(s) / FLATTEN_STEPS))
	if closed and out.size() > 1 and out[out.size() - 1].distance_to(out[0]) < 0.0001:
		out.remove_at(out.size() - 1)
	return out


## Exact bounds of the curve (not of its control points), like design tools
## report for vector layers.
static func bounds(points: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array, closed: bool) -> Rect2:
	if points.is_empty():
		return Rect2()
	var r := Rect2(points[0], Vector2.ZERO)
	for p in points:
		r = r.expand(p)
	for i in segment_count(points.size(), closed):
		var seg := segment(points, ins, outs, i)
		if is_straight(seg):
			continue
		for axis in 2:
			for t in _extrema(seg[0][axis], seg[1][axis], seg[2][axis], seg[3][axis]):
				r = r.expand(cubic_point(seg, t))
	return r


## Parameters in (0, 1) where one coordinate of a cubic has a turning point.
static func _extrema(p0: float, p1: float, p2: float, p3: float) -> Array:
	# Derivative: a t^2 + b t + c.
	var a := 3.0 * (-p0 + 3.0 * p1 - 3.0 * p2 + p3)
	var b := 6.0 * (p0 - 2.0 * p1 + p2)
	var c := 3.0 * (p1 - p0)
	var roots := []
	if absf(a) < 1e-9:
		if absf(b) > 1e-9:
			roots.append(-c / b)
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var sq := sqrt(disc)
			roots.append((-b + sq) / (2.0 * a))
			roots.append((-b - sq) / (2.0 * a))
	return roots.filter(func(t): return t > 0.0 and t < 1.0)


## Closest point on segment `i`: returns [distance, t].
static func closest_on_segment(seg: Array, p: Vector2) -> Array:
	if is_straight(seg):
		var q := Geometry2D.get_closest_point_to_segment(p, seg[0], seg[3])
		var length: float = seg[0].distance_to(seg[3])
		var t: float = 0.0 if length <= 0.0 else seg[0].distance_to(q) / length
		return [q.distance_to(p), t]
	var best_t := 0.0
	var best_d := INF
	var steps := 48
	for s in steps + 1:
		var t := float(s) / steps
		var d := cubic_point(seg, t).distance_to(p)
		if d < best_d:
			best_d = d
			best_t = t
	# Refine around the best sample.
	var step := 1.0 / steps
	for _i in 12:
		step *= 0.5
		for t in [best_t - step, best_t + step]:
			if t >= 0.0 and t <= 1.0:
				var d := cubic_point(seg, t).distance_to(p)
				if d < best_d:
					best_d = d
					best_t = t
	return [best_d, best_t]


## Splits a cubic at t (de Casteljau). Returns [left, right] control points.
static func split(seg: Array, t: float) -> Array:
	var p01: Vector2 = seg[0].lerp(seg[1], t)
	var p12: Vector2 = seg[1].lerp(seg[2], t)
	var p23: Vector2 = seg[2].lerp(seg[3], t)
	var p012 := p01.lerp(p12, t)
	var p123 := p12.lerp(p23, t)
	var mid := p012.lerp(p123, t)
	return [[seg[0], p01, p012, mid], [mid, p123, p23, seg[3]]]


## Ramer–Douglas–Peucker simplification of an open polyline.
static func simplify(pts: PackedVector2Array, tolerance: float) -> PackedVector2Array:
	if pts.size() < 3:
		return pts.duplicate()
	var keep := []
	keep.resize(pts.size())
	keep.fill(false)
	keep[0] = true
	keep[pts.size() - 1] = true
	var stack := [[0, pts.size() - 1]]
	while not stack.is_empty():
		var span: Array = stack.pop_back()
		var first: int = span[0]
		var last: int = span[1]
		var max_d := 0.0
		var index := -1
		for i in range(first + 1, last):
			var q := Geometry2D.get_closest_point_to_segment(pts[i], pts[first], pts[last])
			var d := q.distance_to(pts[i])
			if d > max_d:
				max_d = d
				index = i
		if index >= 0 and max_d > tolerance:
			keep[index] = true
			stack.append([first, index])
			stack.append([index, last])
	var out := PackedVector2Array()
	for i in pts.size():
		if keep[i]:
			out.append(pts[i])
	return out


## Smooth handles through `pts` (Catmull-Rom converted to cubic bezier).
## Returns [ins, outs]. End points of an open path get no outer handle.
static func smooth_handles(pts: PackedVector2Array, closed: bool, tension := 1.0 / 6.0) -> Array:
	var n := pts.size()
	var ins := PackedVector2Array()
	var outs := PackedVector2Array()
	ins.resize(n)
	outs.resize(n)
	if n < 3 and not closed:
		return [ins, outs]
	for i in n:
		var has_prev := closed or i > 0
		var has_next := closed or i < n - 1
		if not (has_prev and has_next):
			continue
		var prev: Vector2 = pts[(i - 1 + n) % n]
		var next: Vector2 = pts[(i + 1) % n]
		var tangent := (next - prev) * tension
		# Keep handles proportional to the neighbouring segment lengths, so
		# short segments next to long ones do not overshoot.
		var total := prev.distance_to(pts[i]) + pts[i].distance_to(next)
		if total <= 0.0:
			continue
		var d_in := prev.distance_to(pts[i])
		var d_out := pts[i].distance_to(next)
		ins[i] = -tangent * (2.0 * d_in / total)
		outs[i] = tangent * (2.0 * d_out / total)
	return [ins, outs]


## Mirrors handle `h` for the opposite side. With keep_length false the
## opposite handle keeps its own length and only follows the angle.
static func mirror(h: Vector2, opposite: Vector2, keep_length: bool) -> Vector2:
	if keep_length or opposite == Vector2.ZERO:
		return -h
	if h == Vector2.ZERO:
		return opposite
	return -h.normalized() * opposite.length()


## True when the two handles of a vertex point in opposite directions.
static func handles_aligned(h_in: Vector2, h_out: Vector2) -> bool:
	if h_in == Vector2.ZERO or h_out == Vector2.ZERO:
		return false
	return h_in.normalized().dot(h_out.normalized()) < -0.999


static func snap_angle(anchor: Vector2, p: Vector2) -> Vector2:
	var rel := p - anchor
	if rel == Vector2.ZERO:
		return p
	var a := snappedf(rel.angle(), PI / 4.0)
	return anchor + Vector2.from_angle(a) * rel.length()
