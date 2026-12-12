class_name DesignNode
extends RefCounted
## One layer in a design document: a rectangle, ellipse, line, text, frame or group.
##
## Holds plain data plus geometry helpers (bounds, outline, hit testing).
## Rendering lives in CanvasView and persistence goes through to_dict() and
## apply_dict(), which are also what undo/redo snapshots are made of.
##
## For rectangles and ellipses `position` is the top-left corner and `size` is
## never negative. For lines `position` is the start point and `size` is the
## vector from start to end, so it can be negative.
##
## Text layers keep their box in `position` and `size`. Auto width text sizes
## the box to its content, auto height text keeps its width and grows down,
## and fixed text keeps both. The box is refitted whenever a property that
## changes the text's layout is applied.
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
const TYPE_TEXT := "text"
const TYPE_FRAME := "frame"
const TYPE_GROUP := "group"
const TYPES := [TYPE_RECT, TYPE_ELLIPSE, TYPE_LINE, TYPE_TEXT, TYPE_FRAME, TYPE_GROUP]
const CONTAINER_TYPES := [TYPE_FRAME, TYPE_GROUP]

const RESIZE_AUTO_WIDTH := "auto_width"
const RESIZE_AUTO_HEIGHT := "auto_height"
const RESIZE_FIXED := "fixed"
const ALIGN_LEFT := "left"
const ALIGN_CENTER := "center"
const ALIGN_RIGHT := "right"
const ALIGN_JUSTIFY := "justify"
const ALIGN_TOP := "top"
const ALIGN_BOTTOM := "bottom"
const LINE_HEIGHT_AUTO := "auto"
const LINE_HEIGHT_PX := "px"
const LINE_HEIGHT_PERCENT := "percent"
const DEFAULT_FONT_SIZE := 12.0
const DEFAULT_TEXT_COLOR := Color.BLACK
## Properties that change how text is laid out (and so the box of auto
## width and auto height text).
const TEXT_LAYOUT_KEYS := ["text", "font_family", "font_weight", "font_italic", "font_size",
	"line_height", "line_height_unit", "letter_spacing", "text_align", "text_resize", "width", "height", "type"]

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
## Id of the containing frame or group, or "" for a layer on the page.
var parent_id := ""
## Frames only: hide the parts of children outside the frame.
var clip_content := true

# Text layers only.
var text := ""
var font_family := FontLibrary.DEFAULT_FAMILY
var font_weight := 400
var font_italic := false
var font_size := DEFAULT_FONT_SIZE
## Meaning depends on line_height_unit; ignored when it is "auto".
var line_height := 0.0
var line_height_unit := LINE_HEIGHT_AUTO
## Percent of the font size, as in "2%".
var letter_spacing := 0.0
var text_align := ALIGN_LEFT
var text_align_vertical := ALIGN_TOP
var text_resize := RESIZE_AUTO_WIDTH
## While true the layer's name follows its text (until it is renamed).
var auto_name := true
var _layout: TextLayout
var _layout_key := ""


static func create(node_type: String) -> DesignNode:
	var node := DesignNode.new()
	node.type = node_type
	node.id = generate_id()
	if node_type == TYPE_LINE:
		node.fill = Color(0, 0, 0, 0)
		node.stroke = Color.BLACK
		node.stroke_width = 1.0
		node.size = Vector2(100, 0)
	elif node_type == TYPE_TEXT:
		node.fill = DEFAULT_TEXT_COLOR
		node.size = Vector2.ZERO
		node.name = "Text"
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
		TYPE_TEXT:
			return "Text"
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
	if type == TYPE_TEXT:
		d.merge({
			"text": text,
			"font_family": font_family,
			"font_weight": font_weight,
			"font_italic": font_italic,
			"font_size": font_size,
			"line_height": line_height,
			"line_height_unit": line_height_unit,
			"letter_spacing": letter_spacing,
			"text_align": text_align,
			"text_align_vertical": text_align_vertical,
			"text_resize": text_resize,
			"auto_name": auto_name,
		})
	return d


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
	if data.has("opacity"):
		opacity = clampf(float(data["opacity"]), 0.0, 1.0)
	if data.has("visible"):
		visible = bool(data["visible"])
	if data.has("locked"):
		locked = bool(data["locked"])
	if data.has("text"):
		text = str(data["text"])
	if data.has("font_family"):
		font_family = str(data["font_family"])
	if data.has("font_weight"):
		font_weight = clampi(int(data["font_weight"]), 100, 900)
	if data.has("font_italic"):
		font_italic = bool(data["font_italic"])
	if data.has("font_size"):
		font_size = clampf(float(data["font_size"]), 1.0, 10000.0)
	if data.has("line_height"):
		line_height = maxf(0.0, float(data["line_height"]))
	if data.has("line_height_unit"):
		line_height_unit = _pick(data["line_height_unit"], [LINE_HEIGHT_AUTO, LINE_HEIGHT_PX, LINE_HEIGHT_PERCENT], line_height_unit)
	if data.has("letter_spacing"):
		letter_spacing = float(data["letter_spacing"])
	if data.has("text_align"):
		text_align = _pick(data["text_align"], [ALIGN_LEFT, ALIGN_CENTER, ALIGN_RIGHT, ALIGN_JUSTIFY], text_align)
	if data.has("text_align_vertical"):
		text_align_vertical = _pick(data["text_align_vertical"], [ALIGN_TOP, ALIGN_CENTER, ALIGN_BOTTOM], text_align_vertical)
	if data.has("text_resize"):
		text_resize = _pick(data["text_resize"], [RESIZE_AUTO_WIDTH, RESIZE_AUTO_HEIGHT, RESIZE_FIXED], text_resize)
	if data.has("auto_name"):
		auto_name = bool(data["auto_name"])
	if data.has("parent_id"):
		parent_id = str(data["parent_id"])
	if data.has("clip_content"):
		clip_content = bool(data["clip_content"])
	if type != TYPE_LINE:
		size = size.max(Vector2.ZERO)
	if type == TYPE_TEXT:
		if auto_name and data.has("text"):
			name = name_for_text(text)
		if TEXT_LAYOUT_KEYS.any(func(k): return data.has(k)):
			fit_text()


static func _pick(value: Variant, allowed: Array, fallback: String) -> String:
	var s := str(value)
	return s if allowed.has(s) else fallback


## Layer name for a text layer that follows its content.
static func name_for_text(content: String) -> String:
	var first := content.strip_edges().split("\n")[0].strip_edges()
	if first == "":
		return "Text"
	return first.left(40)


## Line layout for a text layer, cached until a property it depends on
## changes.
func get_text_layout() -> TextLayout:
	var key := "%s|%s|%d|%s|%s|%s|%s|%s|%s|%s|%s|%s" % [text, font_family, font_weight, font_italic, font_size,
		line_height, line_height_unit, letter_spacing, text_align, text_align_vertical, text_resize,
		_layout_box_key()]
	if _layout == null or key != _layout_key:
		_layout = TextLayout.build(self)
		_layout_key = key
	return _layout


func _layout_box_key() -> String:
	match text_resize:
		RESIZE_AUTO_WIDTH:
			return ""
		RESIZE_AUTO_HEIGHT:
			return str(size.x)
	return str(size)


## Resizes the box of auto width and auto height text to fit its content.
## Auto width text grows away from its alignment edge: left-aligned text
## grows to the right, centred text both ways, right-aligned text leftwards.
func fit_text() -> void:
	if type != TYPE_TEXT or text_resize == RESIZE_FIXED:
		return
	var layout := get_text_layout()
	if text_resize == RESIZE_AUTO_WIDTH:
		var new_w := maxf(ceilf(layout.content_size.x * 100.0) / 100.0, 1.0)
		if size.x > 0.0 and not is_equal_approx(size.x, new_w):
			match text_align:
				ALIGN_CENTER:
					position.x += (size.x - new_w) * 0.5
				ALIGN_RIGHT:
					position.x += size.x - new_w
		size.x = new_w
	size.y = layout.content_size.y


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
