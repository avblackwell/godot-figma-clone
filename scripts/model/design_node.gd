class_name DesignNode
extends RefCounted
## One layer in a design document: a rectangle, ellipse, line, frame or group.
##
## Holds plain data plus geometry helpers (bounds, outline, hit testing).
## Rendering lives in CanvasView and persistence goes through to_dict() and
## apply_dict(), which are also what undo/redo snapshots are made of.
##
## For rectangles and ellipses `position` is the top-left corner of the
## unrotated box and `size` is never negative. `rotation` (degrees, positive is
## counter-clockwise on screen, as in the design panel) and the flips turn that
## box about its centre; get_transform() maps the box into the document.
##
## For lines `position` is the start point and `size` is the vector from start
## to end, so it can be negative. Lines never store a rotation or flip: turning
## a line moves its end points, and get_rotation_degrees() reports its angle.
##
## Frames and groups are containers: other layers point at them through
## `parent_id`. Every layer keeps absolute document coordinates, so moving a
## container means moving its descendants too (AppState does that). A group's
## position and size always fit its children; DesignDocument keeps them in
## sync, so like a line a group stores no rotation of its own: turning it turns
## its children. A frame has its own geometry, fill, stroke and rotation, and
## can clip its children.
##
## A layer's fill is either a solid colour or an image. With an image fill,
## `fill_image` holds the image's hash in the document's image store and the
## alpha of `fill` is the image's opacity (its colour is kept for switching
## back to solid).

const TYPE_RECT := "rect"
const TYPE_ELLIPSE := "ellipse"
const TYPE_LINE := "line"
const TYPE_FRAME := "frame"
const TYPE_GROUP := "group"
const TYPES := [TYPE_RECT, TYPE_ELLIPSE, TYPE_LINE, TYPE_FRAME, TYPE_GROUP]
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
var fill_image := ""
var image_mode := ImagePaint.MODE_FILL
var image_rotation := 0
var image_scale := 1.0
## Visible part of the image in crop mode, in image units (0..1).
var image_crop := Rect2(0, 0, 1, 1)
var opacity := 1.0
var visible := true
var locked := false
var rotation := 0.0
var flip_x := false
var flip_y := false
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


func has_fill() -> bool:
	return type != TYPE_LINE and (fill_image != "" or fill.a > 0.0)


func has_image_fill() -> bool:
	return type != TYPE_LINE and fill_image != ""


func get_end() -> Vector2:
	return position + size


## The unrotated box (for lines, the normalised box between the end points).
func get_rect() -> Rect2:
	return Rect2(position, size).abs()


func get_center() -> Vector2:
	return position + size * 0.5


func is_transformed() -> bool:
	return has_own_rotation() and (not is_zero_approx(normalize_degrees(rotation)) or flip_x or flip_y)


## Maps points of the unrotated box (document coordinates) to where they are
## drawn: flip, then rotate, both about the box centre.
func get_transform() -> Transform2D:
	if not is_transformed():
		return Transform2D.IDENTITY
	var c := get_center()
	var scale := Vector2(-1.0 if flip_x else 1.0, -1.0 if flip_y else 1.0)
	var turn := Transform2D(-deg_to_rad(rotation), scale, 0.0, Vector2.ZERO)
	return Transform2D(0.0, c) * turn * Transform2D(0.0, -c)


## Where the box's own top-left corner ends up: what X and Y show for a single
## rotated or flipped layer.
func get_origin() -> Vector2:
	return get_transform() * position


## The angle shown in the rotation field, in (-180, 180].
func get_rotation_degrees() -> float:
	if type == TYPE_LINE:
		if size == Vector2.ZERO:
			return 0.0
		return normalize_degrees(-rad_to_deg(size.angle()))
	return normalize_degrees(rotation)


## Corners of the (possibly rotated) box, clockwise from the box's top-left.
func get_corners() -> PackedVector2Array:
	var r := get_rect()
	var xf := get_transform()
	return PackedVector2Array([xf * r.position, xf * Vector2(r.end.x, r.position.y), xf * r.end, xf * Vector2(r.position.x, r.end.y)])


## Axis-aligned bounds of what is drawn (ignoring stroke width).
func get_bounds() -> Rect2:
	if not is_transformed():
		return get_rect()
	var corners := get_corners()
	var b := Rect2(corners[0], Vector2.ZERO)
	for p in corners:
		b = b.expand(p)
	return b


## Closed outline in document coordinates (for lines, the two end points).
## Shapes are kept as polygons so later features such as boolean operations
## (Geometry2D.merge_polygons and friends) can work on the same data.
func get_outline() -> PackedVector2Array:
	var pts := get_local_outline()
	if is_transformed():
		pts = get_transform() * pts
	return pts


## Outline of the unrotated shape.
func get_local_outline() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var b := get_rect()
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
	if is_transformed():
		point = get_transform().affine_inverse() * point
	match type:
		TYPE_LINE:
			var closest := Geometry2D.get_closest_point_to_segment(point, position, get_end())
			return closest.distance_to(point) <= tolerance + stroke_width * 0.5
		TYPE_ELLIPSE:
			var b := get_rect()
			var r := b.size * 0.5 + Vector2(tolerance, tolerance)
			if r.x <= 0.0 or r.y <= 0.0:
				return false
			var d := (point - b.get_center()) / r
			return d.length_squared() <= 1.0
		TYPE_GROUP:
			# A group is only hit through its children (see DesignDocument).
			return false
		TYPE_FRAME:
			return get_rect().has_point(point)
	return get_rect().grow(tolerance).has_point(point)


## True if the layer's box touches `rect` (marquee selection).
func intersects_rect(rect: Rect2) -> bool:
	if not rect.intersects(get_bounds(), true):
		return false
	if not is_transformed():
		return true
	var box := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	return not Geometry2D.intersect_polygons(get_corners(), box).is_empty()


# --- Rotation and flipping --------------------------------------------------

## True for layers whose own box can be turned or flipped. Lines turn their
## end points instead, and groups turn their children.
func has_own_rotation() -> bool:
	return type != TYPE_LINE and type != TYPE_GROUP


## Turns the layer about `pivot` by `degrees` (positive is counter-clockwise).
## For a container this turns only the container itself; AppState turns its
## descendants with it.
func rotate_about(pivot: Vector2, degrees: float) -> void:
	var turn := Transform2D(-deg_to_rad(degrees), Vector2.ZERO)
	if type == TYPE_LINE:
		var start := pivot + turn * (position - pivot)
		var end := pivot + turn * (get_end() - pivot)
		position = start
		size = end - start
		return
	var c := pivot + turn * (get_center() - pivot)
	position = c - size * 0.5
	if has_own_rotation():
		rotation = normalize_degrees(rotation + degrees)


## Mirrors the layer across the vertical (horizontal=true) or horizontal line
## through `pivot`.
func flip_about(pivot: Vector2, horizontal: bool) -> void:
	var mirror := func(p: Vector2) -> Vector2:
		return Vector2(2.0 * pivot.x - p.x, p.y) if horizontal else Vector2(p.x, 2.0 * pivot.y - p.y)
	if type == TYPE_LINE:
		var start: Vector2 = mirror.call(position)
		var end: Vector2 = mirror.call(get_end())
		position = start
		size = end - start
		return
	var c: Vector2 = mirror.call(get_center())
	position = c - size * 0.5
	if not has_own_rotation():
		return
	# Mirroring a turned box equals turning the other way with the box's own
	# axis flipped.
	rotation = normalize_degrees(-rotation)
	if horizontal:
		flip_x = not flip_x
	else:
		flip_y = not flip_y


## Sets the angle shown in the rotation field, turning about the centre.
func set_rotation_degrees(degrees: float) -> void:
	rotate_about(get_center(), normalize_degrees(degrees - get_rotation_degrees()))


static func normalize_degrees(degrees: float) -> float:
	var d := fposmod(degrees + 180.0, 360.0) - 180.0
	if d <= -180.0 + 1e-9:
		d = 180.0
	if absf(d) < 1e-9:
		d = 0.0
	return d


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
		"fill_image": fill_image,
		"image_mode": image_mode,
		"image_rotation": image_rotation,
		"image_scale": image_scale,
		"image_crop": [image_crop.position.x, image_crop.position.y, image_crop.size.x, image_crop.size.y],
		"stroke": stroke.to_html(true),
		"stroke_width": stroke_width,
		"opacity": opacity,
		"visible": visible,
		"locked": locked,
		"rotation": rotation,
		"flip_x": flip_x,
		"flip_y": flip_y,
		"parent_id": parent_id,
		"clip_content": clip_content,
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
	if data.has("fill_image"):
		fill_image = str(data["fill_image"]) if data["fill_image"] != null else ""
	if data.has("image_mode"):
		var mode := str(data["image_mode"])
		image_mode = mode if ImagePaint.MODES.has(mode) else ImagePaint.MODE_FILL
	if data.has("image_rotation"):
		image_rotation = posmod(snappedi(int(data["image_rotation"]), 90), 360)
	if data.has("image_scale"):
		image_scale = maxf(ImagePaint.MIN_TILE_SCALE, float(data["image_scale"]))
	if data.has("image_crop"):
		image_crop = _parse_crop(data["image_crop"])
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
	if data.has("rotation"):
		rotation = normalize_degrees(float(data["rotation"]))
	if data.has("flip_x"):
		flip_x = bool(data["flip_x"])
	if data.has("flip_y"):
		flip_y = bool(data["flip_y"])
	if data.has("parent_id"):
		parent_id = str(data["parent_id"])
	if data.has("clip_content"):
		clip_content = bool(data["clip_content"])
	if not has_own_rotation():
		rotation = 0.0
		flip_x = false
		flip_y = false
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


static func _parse_crop(value: Variant) -> Rect2:
	if value is Rect2:
		return value
	if value is Array and value.size() == 4:
		var r := Rect2(float(value[0]), float(value[1]), float(value[2]), float(value[3]))
		if r.size.x > 0.0 and r.size.y > 0.0:
			return r
	return Rect2(0, 0, 1, 1)


static func parse_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	var text := str(value)
	if Color.html_is_valid(text):
		return Color.html(text)
	return fallback
