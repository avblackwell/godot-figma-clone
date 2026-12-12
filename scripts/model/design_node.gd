class_name DesignNode
extends RefCounted
## One layer in a design document: a rectangle, ellipse, line, vector path,
## frame or group.
##
## Holds plain data plus geometry helpers (bounds, outline, hit testing).
## Rendering lives in CanvasView and persistence goes through to_dict() and
## apply_dict(), which are also what undo/redo snapshots are made of.
##
## For rectangles and ellipses `position` is the top-left corner and `size` is
## never negative. For lines `position` is the start point and `size` is the
## vector from start to end, so it can be negative.
##
## Vector layers keep their bezier vertices in `path_points`, relative to
## `position`, with handles as offsets from each vertex (see PathGeometry).
## `position` and `size` always match the exact bounds of the curve, so moving
## and resizing work like any other layer: changing the size without new
## points scales the path.
##
## Frames and groups are containers: other layers point at them through
## `parent_id`. Every layer keeps absolute document coordinates, so moving a
## container means moving its descendants too (AppState does that). A group's
## position and size always fit its children; DesignDocument keeps them in
## sync. A frame has its own geometry, fill and stroke, and can clip its
## children.

const TYPE_RECT := "rect"
const TYPE_ELLIPSE := "ellipse"
const TYPE_LINE := "line"
const TYPE_VECTOR := "vector"
const TYPE_FRAME := "frame"
const TYPE_GROUP := "group"
const TYPES := [TYPE_RECT, TYPE_ELLIPSE, TYPE_LINE, TYPE_VECTOR, TYPE_FRAME, TYPE_GROUP]
const CONTAINER_TYPES := [TYPE_FRAME, TYPE_GROUP]

const DEFAULT_FILL := Color("#d9d9d9")
const DEFAULT_FRAME_FILL := Color("#ffffff")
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
var opacity := 1.0
var visible := true
var locked := false
## Vector layers only: vertices relative to `position`, and handle offsets.
var path_points := PackedVector2Array()
var path_in := PackedVector2Array()
var path_out := PackedVector2Array()
var path_closed := false
## Id of the containing frame or group, or "" for a layer on the page.
var parent_id := ""
## Frames only: hide the parts of children outside the frame.
var clip_content := true


static func create(node_type: String) -> DesignNode:
	var node := DesignNode.new()
	node.type = node_type
	node.id = generate_id()
	if node_type == TYPE_LINE:
		node.fill = Color(0, 0, 0, 0)
		node.stroke = Color.BLACK
		node.stroke_width = 1.0
		node.size = Vector2(100, 0)
	elif node_type == TYPE_VECTOR:
		node.fill = Color(0, 0, 0, 0)
		node.stroke = Color.BLACK
		node.stroke_width = 1.0
		node.size = Vector2.ZERO
	elif node_type == TYPE_FRAME:
		node.fill = DEFAULT_FRAME_FILL
	elif node_type == TYPE_GROUP:
		node.fill = Color(0, 0, 0, 0)
	return node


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
		TYPE_VECTOR:
			return "Vector"
		TYPE_FRAME:
			return "Frame"
		TYPE_GROUP:
			return "Group"
	return "Layer"


static func is_container_type(node_type: String) -> bool:
	return CONTAINER_TYPES.has(node_type)


func is_container() -> bool:
	return is_container_type(type)


func is_frame() -> bool:
	return type == TYPE_FRAME


func is_group() -> bool:
	return type == TYPE_GROUP


func get_end() -> Vector2:
	return position + size


func get_bounds() -> Rect2:
	return Rect2(position, size).abs()


# --- Vector paths -----------------------------------------------------------

func is_vector() -> bool:
	return type == TYPE_VECTOR


## Vertices in document coordinates.
func get_path_world_points() -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in path_points:
		out.append(p + position)
	return out


## The flattened curve in document coordinates.
func get_path_polyline() -> PackedVector2Array:
	return PathGeometry.flatten(get_path_world_points(), path_in, path_out, path_closed)


## Properties for a vector layer whose vertices are given in document
## coordinates. Works out the position and size from the curve bounds and
## stores vertices relative to it. Use with DesignDocument.set_node_props().
static func path_props(world_points: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array, closed: bool) -> Dictionary:
	var b := PathGeometry.bounds(world_points, ins, outs, closed)
	var local := []
	for i in world_points.size():
		var p := world_points[i] - b.position
		var h_in: Vector2 = ins[i] if i < ins.size() else Vector2.ZERO
		var h_out: Vector2 = outs[i] if i < outs.size() else Vector2.ZERO
		local.append([p.x, p.y, h_in.x, h_in.y, h_out.x, h_out.y])
	return {
		"x": b.position.x,
		"y": b.position.y,
		"width": b.size.x,
		"height": b.size.y,
		"points": local,
		"closed": closed,
	}


func _path_to_array() -> Array:
	var out := []
	for i in path_points.size():
		var p := path_points[i]
		out.append([p.x, p.y, path_in[i].x, path_in[i].y, path_out[i].x, path_out[i].y])
	return out


func _path_from_array(raw: Variant) -> void:
	path_points = PackedVector2Array()
	path_in = PackedVector2Array()
	path_out = PackedVector2Array()
	if not (raw is Array):
		return
	for item in raw:
		if not (item is Array) or item.size() < 2:
			continue
		var v := []
		for k in 6:
			v.append(float(item[k]) if k < item.size() else 0.0)
		path_points.append(Vector2(v[0], v[1]))
		path_in.append(Vector2(v[2], v[3]))
		path_out.append(Vector2(v[4], v[5]))


## Scales the path when the layer was resized without new points. An axis
## with no extent cannot be scaled, so it stays flat.
func _scale_path(old_size: Vector2) -> void:
	var factor := Vector2(
		size.x / old_size.x if old_size.x > 0.0 else 1.0,
		size.y / old_size.y if old_size.y > 0.0 else 1.0)
	if old_size.x <= 0.0:
		size.x = 0.0
	if old_size.y <= 0.0:
		size.y = 0.0
	for i in path_points.size():
		path_points[i] *= factor
		path_in[i] *= factor
		path_out[i] *= factor


## Closed outline in document coordinates (for lines, the two end points).
## Shapes are kept as polygons so later features such as boolean operations
## (Geometry2D.merge_polygons and friends) can work on the same data.
func get_outline() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var b := get_bounds()
	match type:
		TYPE_VECTOR:
			return get_path_polyline()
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
		TYPE_VECTOR:
			if not get_bounds().grow(tolerance + stroke_width * 0.5).has_point(point):
				return false
			var pts := get_path_polyline()
			if pts.size() == 1:
				return pts[0].distance_to(point) <= tolerance
			var reach := tolerance + maxf(stroke_width * 0.5, 0.0)
			var count := pts.size() if path_closed else pts.size() - 1
			for i in count:
				var q := Geometry2D.get_closest_point_to_segment(point, pts[i], pts[(i + 1) % pts.size()])
				if q.distance_to(point) <= reach:
					return true
			return fill.a > 0.0 and pts.size() > 2 and Geometry2D.is_point_in_polygon(point, pts)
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
		TYPE_GROUP:
			# A group is only hit through its children (see DesignDocument).
			return false
		TYPE_FRAME:
			return get_bounds().has_point(point)
	return get_bounds().grow(tolerance).has_point(point)


func to_dict() -> Dictionary:
	var d := {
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
		"opacity": opacity,
		"visible": visible,
		"locked": locked,
		"parent_id": parent_id,
		"clip_content": clip_content,
	}
	if type == TYPE_VECTOR:
		d["points"] = _path_to_array()
		d["closed"] = path_closed
	return d


## Applies any subset of the keys produced by to_dict().
func apply_dict(data: Dictionary, include_id := true) -> void:
	var old_size := size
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
	if data.has("opacity"):
		opacity = clampf(float(data["opacity"]), 0.0, 1.0)
	if data.has("visible"):
		visible = bool(data["visible"])
	if data.has("locked"):
		locked = bool(data["locked"])
	if data.has("closed"):
		path_closed = bool(data["closed"])
	if data.has("parent_id"):
		parent_id = str(data["parent_id"])
	if data.has("clip_content"):
		clip_content = bool(data["clip_content"])
	if type != TYPE_LINE:
		size = size.max(Vector2.ZERO)
	if type == TYPE_VECTOR:
		if data.has("points"):
			_path_from_array(data["points"])
		elif size != old_size:
			_scale_path(old_size)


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


static func parse_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	var text := str(value)
	if Color.html_is_valid(text):
		return Color.html(text)
	return fallback
