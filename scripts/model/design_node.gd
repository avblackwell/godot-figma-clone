class_name DesignNode
extends RefCounted
## One layer in a design document: a rectangle, ellipse or line.
##
## Holds plain data plus geometry helpers (bounds, outline, hit testing).
## Rendering lives in CanvasView and persistence goes through to_dict() and
## apply_dict(), which are also what undo/redo snapshots are made of.
##
## For rectangles and ellipses `position` is the top-left corner and `size` is
## never negative. For lines `position` is the start point and `size` is the
## vector from start to end, so it can be negative.
##
## Paint lives in two stacks, `fills` and `strokes` (see Paint), painted
## bottom to top. `fill` and `stroke` are shorthands for a single solid
## colour: reading gives the top visible paint's colour, writing replaces the
## stack with one solid paint (or empties it for a transparent colour). Files
## from before the stacks existed only have those two keys.

const TYPE_RECT := "rect"
const TYPE_ELLIPSE := "ellipse"
const TYPE_LINE := "line"
const TYPES := [TYPE_RECT, TYPE_ELLIPSE, TYPE_LINE]

const DEFAULT_FILL := Color("#d9d9d9")
const ELLIPSE_SEGMENTS := 96
const CORNER_SEGMENTS := 12

var id: String = ""
var type: String = TYPE_RECT
var name: String = ""
var position := Vector2.ZERO
var size := Vector2(100, 100)
var corner_radius := 0.0
var fills: Array = [Paint.solid(DEFAULT_FILL)]
var strokes: Array = []
var stroke_width := 1.0
var stroke_align := Paint.STROKE_INSIDE
var blend_mode := Paint.BLEND_NORMAL
var fill: Color:
	get:
		return _top_color(fills)
	set(v):
		fills = _set_top_color(fills, v)
var stroke: Color:
	get:
		return _top_color(strokes)
	set(v):
		strokes = _set_top_color(strokes, v)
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
		node.stroke_align = Paint.STROKE_CENTER
		node.size = Vector2(100, 0)
	return node


static func _top_color(stack: Array) -> Color:
	for i in range(stack.size() - 1, -1, -1):
		var p: Dictionary = stack[i]
		if Paint.is_visible(p):
			var c := Paint.first_color(p)
			c.a *= float(p.get("opacity", 1.0))
			return c
	return Color(0, 0, 0, 0)


static func _set_top_color(stack: Array, c: Color) -> Array:
	if c.a <= 0.0:
		return []
	if stack.size() == 1 and stack[0].get("type") == Paint.SOLID:
		var p: Dictionary = stack[0].duplicate()
		p["color"] = c.to_html(false)
		p["opacity"] = c.a
		return [p]
	return [Paint.solid(c)]


func has_visible_fill() -> bool:
	return type != TYPE_LINE and fills.any(func(p): return Paint.is_visible(p) and float(p["opacity"]) > 0.0)


func has_visible_stroke() -> bool:
	return stroke_width > 0.0 and strokes.any(func(p): return Paint.is_visible(p) and float(p["opacity"]) > 0.0)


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
	return "Layer"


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


func hit_test(point: Vector2, tolerance: float) -> bool:
	match type:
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
		"fills": fills.duplicate(true),
		"strokes": strokes.duplicate(true),
		"stroke_width": stroke_width,
		"stroke_align": stroke_align,
		"blend_mode": blend_mode,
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
	# Single-colour keys from older files and callers; the stacks win.
	if data.has("fills"):
		fills = Paint.normalize_list(data["fills"])
	elif data.has("fill"):
		fill = parse_color(data["fill"], fill)
	if data.has("strokes"):
		strokes = Paint.normalize_list(data["strokes"])
	elif data.has("stroke"):
		stroke = parse_color(data["stroke"], stroke)
	if data.has("stroke_width"):
		stroke_width = maxf(0.0, float(data["stroke_width"]))
	if data.has("stroke_align"):
		stroke_align = Paint.normalize_stroke_align(data["stroke_align"])
	if data.has("blend_mode"):
		blend_mode = Paint.normalize_blend(data["blend_mode"], true)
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
	if not data.has("stroke_align"):
		# Files from before stroke position drew every stroke centred.
		node.stroke_align = Paint.STROKE_CENTER
	node.apply_dict(data)
	if node.id == "":
		node.id = generate_id()
	return node


func clone_with_new_id() -> DesignNode:
	var copy := DesignNode.from_dict(to_dict())
	copy.id = generate_id()
	return copy


static func parse_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	var text := str(value)
	if Color.html_is_valid(text):
		return Color.html(text)
	return fallback
