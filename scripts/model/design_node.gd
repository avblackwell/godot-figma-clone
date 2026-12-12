class_name DesignNode
extends RefCounted
## One layer in a design document: a rectangle, ellipse, polygon, star or
## line. Arrows are lines with an end cap.
##
## Holds plain data plus geometry helpers (bounds, outline, hit testing).
## Rendering lives in CanvasView and persistence goes through to_dict() and
## apply_dict(), which are also what undo/redo snapshots are made of.
##
## For rectangles, ellipses, polygons and stars `position` is the top-left corner and `size` is
## never negative. For lines `position` is the start point and `size` is the
## vector from start to end, so it can be negative.

const TYPE_RECT := "rect"
const TYPE_ELLIPSE := "ellipse"
const TYPE_LINE := "line"
const TYPE_POLYGON := "polygon"
const TYPE_STAR := "star"
const TYPES := [TYPE_RECT, TYPE_ELLIPSE, TYPE_LINE, TYPE_POLYGON, TYPE_STAR]

## Stroke end caps for lines, in the order the design panel lists them.
const CAP_NONE := "none"
const CAP_LINE_ARROW := "line_arrow"
const CAP_TRIANGLE_ARROW := "triangle_arrow"
const CAP_REVERSED_TRIANGLE := "reversed_triangle"
const CAP_CIRCLE_ARROW := "circle_arrow"
const CAP_DIAMOND_ARROW := "diamond_arrow"
const CAP_ROUND := "round"
const CAP_SQUARE := "square"
const CAPS := [CAP_NONE, CAP_LINE_ARROW, CAP_TRIANGLE_ARROW, CAP_REVERSED_TRIANGLE, CAP_CIRCLE_ARROW, CAP_DIAMOND_ARROW, CAP_ROUND, CAP_SQUARE]

const MIN_POINTS := 3
const MAX_POINTS := 60
const DEFAULT_POLYGON_POINTS := 3
const DEFAULT_STAR_POINTS := 5
const DEFAULT_STAR_RATIO := 0.382
const MIN_STAR_RATIO := 0.001

const DEFAULT_FILL := Color("#d9d9d9")
const ELLIPSE_SEGMENTS := 96
const CORNER_SEGMENTS := 12

var id: String = ""
var type: String = TYPE_RECT
var name: String = ""
var position := Vector2.ZERO
var size := Vector2(100, 100)
var corner_radius := 0.0
var fill := DEFAULT_FILL
var stroke := Color(0, 0, 0, 0)
var stroke_width := 1.0
## Polygons: number of corners. Stars: number of points.
var point_count := DEFAULT_POLYGON_POINTS
## Stars: inner radius as a fraction of the outer radius (0..1).
var star_ratio := DEFAULT_STAR_RATIO
## Lines: decoration at the start and end points (one of CAPS).
var start_cap := CAP_NONE
var end_cap := CAP_NONE
var opacity := 1.0
var visible := true
var locked := false


static func create(node_type: String) -> DesignNode:
	var node := DesignNode.new()
	node.type = node_type
	node.id = generate_id()
	if node_type == TYPE_LINE:
		node.fill = Color(0, 0, 0, 0)
		node.stroke = Color.BLACK
		node.stroke_width = 1.0
		node.size = Vector2(100, 0)
	elif node_type == TYPE_STAR:
		node.point_count = DEFAULT_STAR_POINTS
	return node


## A line with a line-arrow end cap, as the Arrow tool draws it.
static func create_arrow() -> DesignNode:
	var node := create(TYPE_LINE)
	node.end_cap = CAP_LINE_ARROW
	return node


## True for lines that carry an arrowhead-style cap at either end (round
## and square caps only change how the line ends, so they do not count).
func is_arrow() -> bool:
	if type != TYPE_LINE:
		return false
	for cap in [start_cap, end_cap]:
		if cap != CAP_NONE and cap != CAP_ROUND and cap != CAP_SQUARE:
			return true
	return false


## Icon name for this layer in the layers panel.
func get_icon() -> String:
	return "arrow" if is_arrow() else type


static func generate_id() -> String:
	return "%08x%08x" % [randi(), randi()]


static func type_label(node_type: String) -> String:
	match node_type:
		TYPE_RECT:
			return "Rectangle"
		TYPE_ELLIPSE:
			return "Ellipse"
		TYPE_LINE:
			return "Line"
		TYPE_POLYGON:
			return "Polygon"
		TYPE_STAR:
			return "Star"
	return "Layer"


static func cap_label(cap: String) -> String:
	match cap:
		CAP_LINE_ARROW:
			return "Line arrow"
		CAP_TRIANGLE_ARROW:
			return "Triangle arrow"
		CAP_REVERSED_TRIANGLE:
			return "Reversed triangle"
		CAP_CIRCLE_ARROW:
			return "Circle arrow"
		CAP_DIAMOND_ARROW:
			return "Diamond arrow"
		CAP_ROUND:
			return "Round"
		CAP_SQUARE:
			return "Square"
	return "None"


func get_end() -> Vector2:
	return position + size


func get_bounds() -> Rect2:
	return Rect2(position, size).abs()


## Closed outline in document coordinates (for lines, the two end points).
## Shapes are kept as polygons so later features such as boolean operations
## (Geometry2D.merge_polygons and friends) can work on the same data.
func get_outline() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var b := get_bounds()
	match type:
		TYPE_LINE:
			pts.append(position)
			pts.append(get_end())
		TYPE_ELLIPSE:
			var c := b.get_center()
			var r := b.size * 0.5
			for i in ELLIPSE_SEGMENTS:
				var a := TAU * i / ELLIPSE_SEGMENTS
				pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
		TYPE_POLYGON, TYPE_STAR:
			pts = round_corners(get_vertices(), corner_radius)
		_:
			var radius := minf(corner_radius, minf(b.size.x, b.size.y) * 0.5)
			if radius <= 0.0:
				pts.append(b.position)
				pts.append(Vector2(b.end.x, b.position.y))
				pts.append(b.end)
				pts.append(Vector2(b.position.x, b.end.y))
			else:
				var centers := [
					Vector2(b.position.x + radius, b.position.y + radius),
					Vector2(b.end.x - radius, b.position.y + radius),
					Vector2(b.end.x - radius, b.end.y - radius),
					Vector2(b.position.x + radius, b.end.y - radius),
				]
				var start_angles := [PI, PI * 1.5, 0.0, PI * 0.5]
				for corner in 4:
					for s in CORNER_SEGMENTS + 1:
						var a: float = start_angles[corner] + (PI * 0.5) * s / CORNER_SEGMENTS
						var p: Vector2 = centers[corner] + Vector2(cos(a), sin(a)) * radius
						if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 0.001:
							pts.append(p)
				if pts.size() > 2 and pts[0].distance_to(pts[pts.size() - 1]) <= 0.001:
					pts.remove_at(pts.size() - 1)
	return pts


## Corner points of a polygon or star, clockwise from the top, before any
## corner rounding. Like a regular shape inscribed in a circle, then stretched
## so its outer corners touch every side of the bounding box.
func get_vertices() -> PackedVector2Array:
	var unit := regular_vertices(type == TYPE_STAR, point_count, star_ratio)
	var ub := Rect2(unit[0], Vector2.ZERO)
	for p in unit:
		ub = ub.expand(p)
	var b := get_bounds()
	var pts := PackedVector2Array()
	for p in unit:
		var t := Vector2(
			(p.x - ub.position.x) / ub.size.x if ub.size.x > 0.0 else 0.5,
			(p.y - ub.position.y) / ub.size.y if ub.size.y > 0.0 else 0.5)
		pts.append(b.position + t * b.size)
	return pts


## Unit-circle corners for a regular polygon (count corners) or a star
## (count points alternating with inner corners at `ratio`), starting at the
## top and going clockwise.
static func regular_vertices(star: bool, count: int, ratio: float) -> PackedVector2Array:
	count = clampi(count, MIN_POINTS, MAX_POINTS)
	var pts := PackedVector2Array()
	var steps := count * 2 if star else count
	for i in steps:
		var a := -PI * 0.5 + TAU * i / steps
		var r := ratio if star and i % 2 == 1 else 1.0
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts


## Rounds every corner of a closed polygon with an arc of up to `radius`,
## shrinking the arc where the neighbouring edges are too short. Works for
## convex and concave corners alike (star points and their inner corners).
static func round_corners(pts: PackedVector2Array, radius: float) -> PackedVector2Array:
	if radius <= 0.0 or pts.size() < 3:
		return pts
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n:
		var p := pts[i]
		var prev := pts[(i - 1 + n) % n]
		var next := pts[(i + 1) % n]
		var u := prev - p
		var v := next - p
		var lu := u.length()
		var lv := v.length()
		if lu < 0.0001 or lv < 0.0001:
			out.append(p)
			continue
		u /= lu
		v /= lv
		var theta := acos(clampf(u.dot(v), -1.0, 1.0))
		if theta < 0.0001 or theta > PI - 0.0001:
			out.append(p)
			continue
		var half := theta * 0.5
		var t := minf(radius / tan(half), minf(lu, lv) * 0.5)
		var r := t * tan(half)
		var t1 := p + u * t
		var t2 := p + v * t
		var center := p + (u + v).normalized() * (r / sin(half))
		var a1 := (t1 - center).angle()
		var sweep := wrapf((t2 - center).angle() - a1, -PI, PI)
		var segs := maxi(2, ceili(absf(sweep) / (PI * 0.5) * CORNER_SEGMENTS))
		for s in segs + 1:
			out.append(center + Vector2.from_angle(a1 + sweep * s / segs) * r)
	return out


func hit_test(point: Vector2, tolerance: float) -> bool:
	match type:
		TYPE_POLYGON, TYPE_STAR:
			var outline := get_outline()
			if Geometry2D.is_point_in_polygon(point, outline):
				return true
			var reach := tolerance + (stroke_width * 0.5 if stroke.a > 0.0 else 0.0)
			for i in outline.size():
				var q := Geometry2D.get_closest_point_to_segment(point, outline[i], outline[(i + 1) % outline.size()])
				if q.distance_to(point) <= reach:
					return true
			return false
		TYPE_LINE:
			var closest := Geometry2D.get_closest_point_to_segment(point, position, get_end())
			return closest.distance_to(point) <= tolerance + stroke_width * 0.5
		TYPE_ELLIPSE:
			var b := get_bounds()
			var r := b.size * 0.5 + Vector2(tolerance, tolerance)
			if r.x <= 0.0 or r.y <= 0.0:
				return false
			var d := (point - b.get_center()) / r
			return d.length_squared() <= 1.0
	return get_bounds().grow(tolerance).has_point(point)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"type": type,
		"name": name,
		"x": position.x,
		"y": position.y,
		"width": size.x,
		"height": size.y,
		"corner_radius": corner_radius,
		"fill": fill.to_html(true),
		"stroke": stroke.to_html(true),
		"stroke_width": stroke_width,
		"point_count": point_count,
		"star_ratio": star_ratio,
		"start_cap": start_cap,
		"end_cap": end_cap,
		"opacity": opacity,
		"visible": visible,
		"locked": locked,
	}


## Applies any subset of the keys produced by to_dict().
func apply_dict(data: Dictionary, include_id := true) -> void:
	if include_id and data.has("id"):
		id = str(data["id"])
	if data.has("type"):
		type = str(data["type"])
	if data.has("name"):
		name = str(data["name"])
	if data.has("x"):
		position.x = float(data["x"])
	if data.has("y"):
		position.y = float(data["y"])
	if data.has("width"):
		size.x = float(data["width"])
	if data.has("height"):
		size.y = float(data["height"])
	if data.has("corner_radius"):
		corner_radius = maxf(0.0, float(data["corner_radius"]))
	if data.has("fill"):
		fill = parse_color(data["fill"], fill)
	if data.has("stroke"):
		stroke = parse_color(data["stroke"], stroke)
	if data.has("stroke_width"):
		stroke_width = maxf(0.0, float(data["stroke_width"]))
	if data.has("point_count"):
		point_count = clampi(int(data["point_count"]), MIN_POINTS, MAX_POINTS)
	if data.has("star_ratio"):
		star_ratio = clampf(float(data["star_ratio"]), MIN_STAR_RATIO, 1.0)
	if data.has("start_cap"):
		start_cap = _parse_cap(data["start_cap"])
	if data.has("end_cap"):
		end_cap = _parse_cap(data["end_cap"])
	if data.has("opacity"):
		opacity = clampf(float(data["opacity"]), 0.0, 1.0)
	if data.has("visible"):
		visible = bool(data["visible"])
	if data.has("locked"):
		locked = bool(data["locked"])
	if type != TYPE_LINE:
		size = size.max(Vector2.ZERO)


static func from_dict(data: Dictionary) -> DesignNode:
	var node_type := str(data.get("type", ""))
	if not TYPES.has(node_type):
		return null
	var node := DesignNode.create(node_type)
	node.apply_dict(data)
	if node.id == "":
		node.id = generate_id()
	return node


func clone_with_new_id() -> DesignNode:
	var copy := DesignNode.from_dict(to_dict())
	copy.id = generate_id()
	return copy


static func _parse_cap(value: Variant) -> String:
	var cap := str(value)
	return cap if CAPS.has(cap) else CAP_NONE


# --- Line caps ----------------------------------------------------------------

## How far a cap reaches along the line, in document units, for a stroke of
## weight `w`. Caps grow with the stroke weight.
static func cap_size(w: float) -> float:
	return 4.0 + w * 3.0


## Geometry for drawing a line with its caps, in document coordinates:
## "shaft" is the stroked segment (trimmed or extended to meet the caps),
## "strokes" are open polylines stroked at the line's weight and "fills" are
## closed polygons filled with the stroke colour.
func get_line_geometry() -> Dictionary:
	var a := position
	var b := get_end()
	var out := {"shaft": PackedVector2Array([a, b]), "strokes": [], "fills": []}
	var length := a.distance_to(b)
	if length <= 0.0:
		return out
	var dir := (b - a) / length
	var trim_a := _add_cap(out, start_cap, a, -dir)
	var trim_b := _add_cap(out, end_cap, b, dir)
	# Never trim past the middle, so very short arrows keep a shaft.
	var limit := length * 0.5
	var shaft_a := a + dir * minf(trim_a, limit)
	var shaft_b := b - dir * minf(trim_b, limit)
	out["shaft"] = PackedVector2Array([shaft_a, shaft_b])
	return out


## Adds the shapes for one cap at `tip`, facing outward along `dir`, and
## returns how far the shaft should be trimmed back from the tip (negative
## extends it).
func _add_cap(out: Dictionary, cap: String, tip: Vector2, dir: Vector2) -> float:
	var w := maxf(stroke_width, 0.0)
	var size := cap_size(w)
	var side := dir.orthogonal()
	match cap:
		CAP_LINE_ARROW:
			var back := tip - dir * size
			out["strokes"].append(PackedVector2Array([back + side * size * 0.75, tip, back - side * size * 0.75]))
			return w * 0.5
		CAP_TRIANGLE_ARROW:
			var back := tip - dir * size * 1.2
			out["fills"].append(PackedVector2Array([tip, back + side * size * 0.6, back - side * size * 0.6]))
			return size
		CAP_REVERSED_TRIANGLE:
			var back := tip - dir * size * 1.2
			out["fills"].append(PackedVector2Array([back, tip - side * size * 0.6, tip + side * size * 0.6]))
			return 0.0
		CAP_CIRCLE_ARROW:
			out["fills"].append(_circle(tip, size * 0.5))
			return 0.0
		CAP_DIAMOND_ARROW:
			var h := size * 0.6
			out["fills"].append(PackedVector2Array([tip + dir * h, tip + side * h, tip - dir * h, tip - side * h]))
			return 0.0
		CAP_ROUND:
			out["fills"].append(_circle(tip, w * 0.5))
			return 0.0
		CAP_SQUARE:
			return -w * 0.5
	return 0.0


static func _circle(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 24:
		pts.append(c + Vector2.from_angle(TAU * i / 24.0) * r)
	return pts


static func parse_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	var text := str(value)
	if Color.html_is_valid(text):
		return Color.html(text)
	return fallback
