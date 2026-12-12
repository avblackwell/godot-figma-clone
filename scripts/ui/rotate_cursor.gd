class_name RotateCursor
extends RefCounted
## The pointer shown near a selection's corners where dragging rotates it: a
## short curved arrow with a head at each end, drawn here pixel by pixel so the
## app ships no cursor images. The arc bulges towards `direction`.

const SIZE := 32
const RADIUS := 8.0
const SPAN := 0.95 # radians each side of the direction
const HEAD := 4.5

static var _cache := {}


## `angle` is the screen direction (radians) from the selection's centre to
## the corner. Images are cached per 5° step.
static func get_image(angle: float) -> Image:
	var step := int(roundf(fposmod(rad_to_deg(angle), 360.0) / 5.0)) % 72
	if _cache.has(step):
		return _cache[step]
	var img := _draw(deg_to_rad(step * 5.0))
	_cache[step] = img
	return img


static func _draw(angle: float) -> Image:
	var img := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var mid := Vector2(SIZE, SIZE) * 0.5
	var dir := Vector2.from_angle(angle)
	var center := mid - dir * RADIUS * 0.6
	var a0 := angle - SPAN
	var a1 := angle + SPAN
	var heads := []
	for end in [[a0, -1.0], [a1, 1.0]]:
		var a: float = end[0]
		var p := center + Vector2.from_angle(a) * RADIUS
		var tangent: Vector2 = Vector2.from_angle(a + PI * 0.5) * float(end[1])
		var normal := Vector2.from_angle(a)
		heads.append(PackedVector2Array([p + tangent * HEAD, p + normal * HEAD * 0.9, p - normal * HEAD * 0.9]))
	for y in SIZE:
		for x in SIZE:
			var q := Vector2(x + 0.5, y + 0.5)
			var d := _arc_distance(q, center, a0, a1)
			for tri in heads:
				d = minf(d, _triangle_distance(q, tri))
			# Dark arrow with a light halo so it reads on any background.
			var ink := clampf(1.25 - d, 0.0, 1.0)
			var halo := clampf(2.75 - d, 0.0, 1.0)
			if halo <= 0.0:
				continue
			var c := Color.WHITE.lerp(Color(0.1, 0.1, 0.1), ink)
			c.a = halo
			img.set_pixel(x, y, c)
	return img


static func _arc_distance(q: Vector2, center: Vector2, a0: float, a1: float) -> float:
	var rel := q - center
	var a := rel.angle()
	var mid := (a0 + a1) * 0.5
	if absf(angle_difference(mid, a)) <= (a1 - a0) * 0.5:
		return absf(rel.length() - RADIUS)
	var p0 := center + Vector2.from_angle(a0) * RADIUS
	var p1 := center + Vector2.from_angle(a1) * RADIUS
	return minf(q.distance_to(p0), q.distance_to(p1))


static func _triangle_distance(q: Vector2, tri: PackedVector2Array) -> float:
	if Geometry2D.is_point_in_polygon(q, tri):
		return 0.0
	var d := INF
	for i in 3:
		var c := Geometry2D.get_closest_point_to_segment(q, tri[i], tri[(i + 1) % 3])
		d = minf(d, q.distance_to(c))
	return d
