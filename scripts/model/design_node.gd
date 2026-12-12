class_name DesignNode
extends RefCounted
## One layer in a design document: a rectangle, ellipse, polygon, star,
## line (arrows are lines with end caps), vector path, text, frame or group.
##
## Holds plain data plus geometry helpers (bounds, outline, hit testing).
## Rendering lives in CanvasView and persistence goes through to_dict() and
## apply_dict(), which are also what undo/redo snapshots are made of.
##
## For rectangles, ellipses, polygons and stars `position` is the top-left
## corner of the unrotated box and `size` is never negative. `rotation` (degrees, positive is
## counter-clockwise on screen, as in the design panel) and the flips turn that
## box about its centre; get_transform() maps the box into the document.
##
## For lines `position` is the start point and `size` is the vector from start
## to end, so it can be negative. Lines never store a rotation or flip: turning
## a line moves its end points, and get_rotation_degrees() reports its angle.
##
## Text layers keep their box in `position` and `size`. Auto width text sizes
## the box to its content, auto height text keeps its width and grows down,
## and fixed text keeps both. The box is refitted whenever a property that
## changes the text's layout is applied.
##
## Vector layers keep their bezier vertices in `path_points`, relative to
## `position`, with handles as offsets from each vertex (see PathGeometry).
## `position` and `size` always match the exact bounds of the curve, so moving
## and resizing work like any other layer: changing the size without new
## points scales the path.
##
## Boolean groups are containers too: they combine their children's shapes
## with `boolean_op` (PathBoolean.OPS) and paint the result with their own
## fill and stroke, while the children stay editable. A boolean group stores
## no rotation, and DesignDocument fits its box to the result.
##
## A vector layer can hold several sub-paths (after flattening or a boolean
## result): `path_subpaths` lists [vertex count, closed] for each, in order,
## over the shared vertex arrays. It is empty for the usual single path, whose
## closed flag is `path_closed`.
##
## Frames and groups are containers: other layers point at them through
## `parent_id`. Every layer keeps absolute document coordinates, so moving a
## container means moving its descendants too (AppState does that). A group's
## position and size always fit its children; DesignDocument keeps them in
## sync. A group keeps the angle it was turned by in `rotation` (it never
## flips): its box fits its children in its own turned frame, so the box and
## the rotation field turn with it, while turning it also turns its
## children. A frame has its own geometry, fill, stroke and rotation, and
## can clip its children.
##
## A frame can use auto layout (`layout_mode` horizontal or vertical): its
## children are then placed in a row or column (see AutoLayout), and each
## layer's `layout_sizing_h` / `layout_sizing_v` says whether it keeps a fixed
## size, hugs its contents or fills its auto layout parent. Positions that
## auto layout sets are stored like any other, so files and undo snapshots
## need nothing special. Children of ordinary frames carry constraints
## (`constraint_h`, `constraint_v`) that say how they follow the frame when it
## is resized.
##
## Components and instances are frames with a `component_role`. A main
## component is an ordinary frame that instances copy. An instance points at
## its main component through `component_id`, and each layer inside an
## instance points at the layer it copies through `source_id`. DesignDocument
## keeps instances in step with their main component; the property keys an
## instance layer changed itself are listed in `overrides` and survive syncs.
##
## A component set is a frame (role ROLE_COMPONENT_SET) whose children are
## main components, its variants. A variant's name lists its variant
## property values ("Size=Large, State=Hover"); the set's variant properties
## are read from those names. Component properties (boolean, text and
## instance swap) are defined in `component_props` on a main component, or
## on the set for variants. Layers inside a main component bind their
## visibility, text or (nested instances) main component to a property
## through `prop_refs`, and an instance keeps the values it picked in
## `prop_values` (property id -> value).
##
## Paint lives in two stacks, `fills` and `strokes` (see Paint), painted
## bottom to top: solid colours, gradients and images (fills only; the image
## bytes live in the document's image store under the paint's hash).
## `fill` and `stroke` are shorthands for a single colour: reading gives the
## top visible paint's colour (white for an image) with its opacity as alpha,
## writing replaces the stack with one solid paint (or empties it for a
## transparent colour). `fill_image` and the `image_*` properties read and
## write the top image paint in `fills`. Files from before the stacks existed
## only have those single-paint keys, and apply_dict() still reads them.

const TYPE_RECT := "rect"
const TYPE_ELLIPSE := "ellipse"
const TYPE_LINE := "line"
const TYPE_POLYGON := "polygon"
const TYPE_STAR := "star"
const TYPE_VECTOR := "vector"
const TYPE_TEXT := "text"
const TYPE_FRAME := "frame"
const TYPE_GROUP := "group"
const TYPE_SECTION := "section"
const TYPE_SLICE := "slice"
const TYPE_BOOLEAN := "boolean"
const TYPES := [TYPE_RECT, TYPE_ELLIPSE, TYPE_LINE, TYPE_POLYGON, TYPE_STAR, TYPE_VECTOR, TYPE_TEXT, TYPE_FRAME, TYPE_GROUP, TYPE_SECTION, TYPE_SLICE, TYPE_BOOLEAN]
const CONTAINER_TYPES := [TYPE_FRAME, TYPE_GROUP, TYPE_SECTION, TYPE_BOOLEAN]
## Layers that can be turned into an editable vector path (Flatten, or
## Enter / double-click to edit their points).
const PATH_CONVERTIBLE_TYPES := [TYPE_RECT, TYPE_ELLIPSE, TYPE_LINE, TYPE_POLYGON, TYPE_STAR]

## How a mask layer hides the layers above it: by the opacity of what it
## paints (alpha), by its outline alone (vector), or by its brightness
## (luminance).
const MASK_ALPHA := "alpha"
const MASK_VECTOR := "vector"
const MASK_LUMINANCE := "luminance"
const MASK_TYPES := [MASK_ALPHA, MASK_VECTOR, MASK_LUMINANCE]
const DEFAULT_SECTION_FILL := Color("#ffffff")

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
	"line_height", "line_height_unit", "letter_spacing", "text_align", "text_resize", "width", "height", "type",
	"styles", "text_case", "list_type", "list_level", "paragraph_spacing", "paragraph_indent"]

# Auto layout (frames) and how a layer sizes itself inside one.
const LAYOUT_NONE := "none"
const LAYOUT_HORIZONTAL := "horizontal"
const LAYOUT_VERTICAL := "vertical"
const LAYOUT_MODES := [LAYOUT_NONE, LAYOUT_HORIZONTAL, LAYOUT_VERTICAL]
const SIZING_FIXED := "fixed"
const SIZING_HUG := "hug"
const SIZING_FILL := "fill"
const SIZINGS := [SIZING_FIXED, SIZING_HUG, SIZING_FILL]
## Where children sit inside an auto layout frame, on each page axis.
const LAYOUT_START := "start"
const LAYOUT_CENTER := "center"
const LAYOUT_END := "end"
const LAYOUT_ALIGNS := [LAYOUT_START, LAYOUT_CENTER, LAYOUT_END]
# Constraints for children of ordinary frames.
const CONSTRAINT_MIN := "min"
const CONSTRAINT_MAX := "max"
const CONSTRAINT_STRETCH := "stretch"
const CONSTRAINT_CENTER := "center"
const CONSTRAINT_SCALE := "scale"
const CONSTRAINTS := [CONSTRAINT_MIN, CONSTRAINT_MAX, CONSTRAINT_STRETCH, CONSTRAINT_CENTER, CONSTRAINT_SCALE]
## Properties that can change how an auto layout frame places its children.
const LAYOUT_KEYS := ["layout_mode", "layout_wrap", "layout_gap", "layout_gap_auto", "layout_counter_gap",
	"padding_left", "padding_top", "padding_right", "padding_bottom", "layout_align_x", "layout_align_y",
	"layout_sizing_h", "layout_sizing_v", "layout_absolute", "min_width", "max_width", "min_height", "max_height",
	"layout_strokes_included", "layout_first_on_top", "layout_align_baseline", "layout_counter_gap_auto"]
## Min / max size values meaning "no limit".
const NO_LIMIT := -1.0
const ROLE_COMPONENT := "component"
const ROLE_INSTANCE := "instance"
const ROLE_COMPONENT_SET := "component_set"
const ROLES := ["", ROLE_COMPONENT, ROLE_INSTANCE, ROLE_COMPONENT_SET]
## Component property types (`component_props` entries).
const PROP_BOOLEAN := "boolean"
const PROP_TEXT := "text"
const PROP_INSTANCE_SWAP := "instance_swap"
const PROP_TYPES := [PROP_BOOLEAN, PROP_TEXT, PROP_INSTANCE_SWAP]
## Layer keys a component property can drive (`prop_refs` keys), by type.
const PROP_TARGET_KEYS := {PROP_BOOLEAN: "visible", PROP_TEXT: "text", PROP_INSTANCE_SWAP: "component_id"}
## Keys an instance layer never overrides: where it sits and how it is built
## always come from the main component (an instance's own box and transform
## are handled separately, see is_overridable()).
const NON_OVERRIDABLE_KEYS := ["id", "type", "x", "y", "width", "height", "rotation", "flip_x", "flip_y",
	"parent_id", "component_role", "component_id", "source_id", "overrides", "points", "closed", "auto_name", "is_mask",
	"component_props", "prop_refs"]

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
## Hash of the top image fill, or "". Setting "" removes that image fill;
## setting a hash changes it, or adds an image fill on top.
var fill_image: String:
	get:
		var i := image_paint_index()
		return str(fills[i]["image"]) if i >= 0 else ""
	set(v):
		var i := image_paint_index()
		if v == "":
			if i >= 0:
				fills = fills.duplicate()
				fills.remove_at(i)
		elif i >= 0:
			_set_image_key("image", v)
		else:
			fills = fills + [Paint.image(v)]
var image_mode: String:
	get:
		var i := image_paint_index()
		return str(fills[i]["mode"]) if i >= 0 else ImagePaint.MODE_FILL
	set(v):
		_set_image_key("mode", v if ImagePaint.MODES.has(v) else ImagePaint.MODE_FILL)
var image_rotation: int:
	get:
		var i := image_paint_index()
		return int(fills[i]["rotation"]) if i >= 0 else 0
	set(v):
		_set_image_key("rotation", posmod(snappedi(v, 90), 360))
var image_scale: float:
	get:
		var i := image_paint_index()
		return float(fills[i]["scale"]) if i >= 0 else 1.0
	set(v):
		_set_image_key("scale", maxf(ImagePaint.MIN_TILE_SCALE, v))
## Visible part of the image in crop mode, in image units (0..1).
var image_crop: Rect2:
	get:
		var i := image_paint_index()
		return Paint.get_crop(fills[i]) if i >= 0 else Rect2(0, 0, 1, 1)
	set(v):
		_set_image_key("crop", [v.position.x, v.position.y, v.size.x, v.size.y])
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
## Vector layers only: vertices relative to `position`, and handle offsets.
var path_points := PackedVector2Array()
var path_in := PackedVector2Array()
var path_out := PackedVector2Array()
var path_closed := false
## Vector layers with more than one sub-path: [count, closed] for each.
var path_subpaths: Array = []
## Boolean groups only: one of PathBoolean.OPS.
var boolean_op := PathBoolean.OP_UNION
## Cached fill of a multi-path vector layer (relative to `position`).
var _region: Dictionary = {}
## Cached result of a boolean group (filled in by DesignDocument).
var boolean_cache: Dictionary = {}
var rotation := 0.0
var flip_x := false
var flip_y := false
## Id of the containing frame or group, or "" for a layer on the page.
var parent_id := ""
## Frames only: hide the parts of children outside the frame.
var clip_content := true
## Frames only: auto layout direction (LAYOUT_MODES) and its settings.
var layout_mode := LAYOUT_NONE
## Children that run out of room start a new row (or column).
var layout_wrap := false
## Space between children; with layout_gap_auto the space is shared out so
## the children reach both ends (space between).
var layout_gap := 0.0
var layout_gap_auto := false
## Space between rows (or columns) of wrapped children; with
## layout_counter_gap_auto the rows are spread to reach both ends.
var layout_counter_gap := 0.0
var layout_counter_gap_auto := false
## Strokes (the frame's own and its children's) take up room in the layout.
var layout_strokes_included := false
## Canvas stacking: true draws the first child in the flow on top.
var layout_first_on_top := false
## Horizontal layouts: children line up on the first baseline of their text.
var layout_align_baseline := false
var padding_left := 0.0
var padding_top := 0.0
var padding_right := 0.0
var padding_bottom := 0.0
## Where children sit along the page's x and y axes (LAYOUT_ALIGNS).
var layout_align_x := LAYOUT_START
var layout_align_y := LAYOUT_START
## How this layer is sized on each axis (SIZINGS). Hug applies to auto layout
## frames, fill to children of auto layout frames; text sizing follows
## `text_resize` instead (see get_sizing()).
var layout_sizing_h := SIZING_FIXED
var layout_sizing_v := SIZING_FIXED
## Children of auto layout frames: true keeps the layer out of the flow, where
## its constraints apply as in an ordinary frame.
var layout_absolute := false
## Smallest and largest size auto layout may give the layer (NO_LIMIT for
## none). They apply to auto layout frames and children of them.
var min_width := NO_LIMIT
var max_width := NO_LIMIT
var min_height := NO_LIMIT
var max_height := NO_LIMIT
## How the layer follows its frame when the frame is resized (CONSTRAINTS):
## min is left / top, max is right / bottom, stretch is left and right / top
## and bottom.
var constraint_h := CONSTRAINT_MIN
var constraint_v := CONSTRAINT_MIN
## Frames only: "" for a plain frame, ROLE_COMPONENT or ROLE_INSTANCE.
var component_role := ""
## Instances only: id of the main component.
var component_id := ""
## Layers inside an instance: id of the layer in the main component that this
## layer copies.
var source_id := ""
## Instances and the layers inside them: property keys changed on this layer
## (kept when the instance syncs with its main component).
var overrides: Array = []
## Main components and component sets: property definitions, each
## {"id", "name", "type" (PROP_TYPES), "default"}.
var component_props: Array = []
## Layers inside a main component: layer key ("visible", "text" or
## "component_id") -> id of the component property that drives it.
var prop_refs: Dictionary = {}
## Instances: component property id -> the value this instance uses.
var prop_values: Dictionary = {}
## A mask hides everything outside it on the layers above it in the same
## container (up to the next mask); it paints nothing itself.
var is_mask := false
var mask_type := MASK_ALPHA
## Export settings shown in the design panel's Export section. Each entry is a
## dictionary as made by DesignExporter.make_setting().
var export_settings: Array = []
## Shadows and blurs, top row first (see DesignEffect).
var effects: Array = []
## Frames only: layout grids, top row first (see LayoutGrid).
var layout_grids: Array = []
## Top-level frames only: ruler guides, as offsets from the frame's top-left
## corner (see RulerGuide).
var guides: Array = []
## Prototype interactions, in panel order (see Prototype).
var interactions: Array = []
## Frames only: which way the frame scrolls in Present mode when its content
## is bigger than it is (Prototype.OVERFLOWS).
var overflow := Prototype.OVERFLOW_NONE
## Children of frames: stays in place while the frame scrolls.
var scroll_fixed := false
## Top-level frames only: a flow starting point when not "".
var flow_name := ""
var flow_description := ""
## Styles this layer uses (see DesignLibrary), or "".
var fill_style_id := ""
var stroke_style_id := ""
var text_style_id := ""
var effect_style_id := ""
## Grid style the frame's layout grids come from, or "".
var grid_style_id := ""
## Property key -> id of the variable bound to it (see DesignLibrary.BINDABLE).
var bound_variables := {}
## Collection id -> mode id: the variable modes this layer and everything
## inside it use, where they differ from the parent's.
var variable_modes := {}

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
var text_decoration := TextStyles.DECORATION_NONE
var text_case := TextStyles.CASE_ORIGINAL
## Bulleted or numbered list (per paragraph; this is the base value).
var list_type := TextStyles.LIST_NONE
## Nesting level of list items (per paragraph; this is the base value).
var list_level := 0
## Extra space after each paragraph, in px.
var paragraph_spacing := 0.0
## Indent of the first line of each paragraph, in px.
var paragraph_indent := 0.0
## Ranges with their own style (see TextStyles).
var style_runs: Array = []
## While true the layer's name follows its text (until it is renamed).
var auto_name := true
var _layout: TextLayout
## What _layout was built from (see get_text_layout()).
var _layout_key := []
## [what the outline was made from, outline] (see get_local_outline()).
var _outline_cache := []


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
	elif node_type == TYPE_STAR:
		node.point_count = DEFAULT_STAR_POINTS
	elif node_type == TYPE_VECTOR:
		node.fill = Color(0, 0, 0, 0)
		node.stroke = Color.BLACK
		node.stroke_width = 1.0
		node.stroke_align = Paint.STROKE_CENTER
		node.size = Vector2.ZERO
	elif node_type == TYPE_TEXT:
		node.fill = DEFAULT_TEXT_COLOR
		node.size = Vector2.ZERO
		node.name = "Text"
	elif node_type == TYPE_FRAME:
		node.fill = DEFAULT_FRAME_FILL
		node.blend_mode = Paint.BLEND_PASS_THROUGH
	elif node_type == TYPE_GROUP:
		node.fill = Color(0, 0, 0, 0)
		node.blend_mode = Paint.BLEND_PASS_THROUGH
	elif node_type == TYPE_SECTION:
		node.fill = DEFAULT_SECTION_FILL
		node.blend_mode = Paint.BLEND_PASS_THROUGH
		node.clip_content = false
	elif node_type == TYPE_SLICE:
		node.fills = []
		node.strokes = []
		node.export_settings = [DesignExporter.make_setting()]
	return node


## A boolean group combining its children with `op`.
static func create_boolean(op: String) -> DesignNode:
	var node := create(TYPE_BOOLEAN)
	node.boolean_op = op if PathBoolean.OPS.has(op) else PathBoolean.OP_UNION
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


## Index of the top image paint in `fills`, or -1.
func image_paint_index() -> int:
	for i in range(fills.size() - 1, -1, -1):
		if Paint.is_image(fills[i]):
			return i
	return -1


func _set_image_key(key: String, value: Variant) -> void:
	var i := image_paint_index()
	if i < 0:
		return
	fills = fills.duplicate()
	fills[i] = fills[i].duplicate()
	fills[i][key] = value


func has_visible_stroke() -> bool:
	return stroke_width > 0.0 and strokes.any(func(p): return Paint.is_visible(p) and float(p["opacity"]) > 0.0)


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
	if type == TYPE_BOOLEAN:
		return "boolean_" + boolean_op
	if is_component():
		return "component"
	if is_component_set():
		return "component_set"
	if is_instance():
		return "instance"
	if is_mask:
		return "mask"
	if has_image_fill():
		return "image"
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
		TYPE_VECTOR:
			return "Vector"
		TYPE_TEXT:
			return "Text"
		TYPE_FRAME:
			return "Frame"
		TYPE_GROUP:
			return "Group"
		TYPE_BOOLEAN:
			return "Boolean group"
		TYPE_SECTION:
			return "Section"
		TYPE_SLICE:
			return "Slice"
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


static func is_container_type(node_type: String) -> bool:
	return CONTAINER_TYPES.has(node_type)


func is_container() -> bool:
	return is_container_type(type)


## True when a layer of `child_type` may sit inside this container. Sections
## sit only on the page or inside other sections.
func can_hold(child_type: String) -> bool:
	if not is_container():
		return false
	return child_type != TYPE_SECTION or type == TYPE_SECTION


func is_frame() -> bool:
	return type == TYPE_FRAME


func is_group() -> bool:
	return type == TYPE_GROUP


func is_boolean() -> bool:
	return type == TYPE_BOOLEAN


## Groups and boolean groups: containers whose box always fits their
## contents and whose children scale with them.
func fits_children() -> bool:
	return type == TYPE_GROUP or type == TYPE_BOOLEAN


## A titled region of the canvas that holds frames and other layers.
func is_section() -> bool:
	return type == TYPE_SECTION


## An export-only region: it paints nothing and exports what lies under it.
func is_slice() -> bool:
	return type == TYPE_SLICE


## True for a mask layer that is in effect (hidden masks mask nothing).
func is_active_mask() -> bool:
	return is_mask and visible and type != TYPE_SLICE and type != TYPE_SECTION


## True for frames that place their children with auto layout.
func has_auto_layout() -> bool:
	return type == TYPE_FRAME and layout_mode != LAYOUT_NONE


func is_horizontal_layout() -> bool:
	return layout_mode == LAYOUT_HORIZONTAL


## How the layer is sized on one axis (horizontal=true for width). Text
## sizing follows its resize mode: auto width hugs both ways, auto height
## hugs its height. Hug only means something for auto layout frames and
## text; anything else that says hug is fixed.
func get_sizing(horizontal: bool) -> String:
	var stored := layout_sizing_h if horizontal else layout_sizing_v
	if type == TYPE_TEXT:
		if text_resize == RESIZE_AUTO_WIDTH or (not horizontal and text_resize == RESIZE_AUTO_HEIGHT):
			return SIZING_HUG
		return SIZING_FILL if stored == SIZING_FILL else SIZING_FIXED
	if stored == SIZING_HUG and not has_auto_layout():
		return SIZING_FIXED
	return stored
## The (min, max) auto layout may size the layer to along one axis; max is
## INF when there is no limit. A max below the min gives way to the min.
func get_size_limits(horizontal: bool) -> Vector2:
	var lo := min_width if horizontal else min_height
	var hi := max_width if horizontal else max_height
	var out := Vector2(maxf(lo, 0.0), INF if hi < 0.0 else hi)
	out.y = maxf(out.y, out.x)
	return out


## True when the layer has any min or max size.
func has_size_limits() -> bool:
	return min_width >= 0.0 or max_width >= 0.0 or min_height >= 0.0 or max_height >= 0.0


## Clamps `value` (a size along one axis) to the layer's min and max.
func clamp_size(value: float, horizontal: bool) -> float:
	var lim := get_size_limits(horizontal)
	return clampf(value, lim.x, lim.y)


## A main component.
func is_component() -> bool:
	return type == TYPE_FRAME and component_role == ROLE_COMPONENT


## A component set (the frame holding a component's variants).
func is_component_set() -> bool:
	return type == TYPE_FRAME and component_role == ROLE_COMPONENT_SET


## An instance of a component.
func is_instance() -> bool:
	return type == TYPE_FRAME and component_role == ROLE_INSTANCE


## True when `key` may differ from the main component on this layer. An
## instance's own position and transform are always its own (not overrides);
## its size is an override.
## The to_dict() key a property is stored under: the single-paint
## shorthands live in the "fills" and "strokes" stacks.
static func stored_key(key: String) -> String:
	if key == "fill" or key == "fill_image" or key.begins_with("image_"):
		return "fills"
	if key == "stroke":
		return "strokes"
	return key


func is_overridable(key: String) -> bool:
	if is_instance() and source_id == "" and (key == "width" or key == "height"):
		return true
	# A nested instance can be swapped for another component (or variant).
	if is_instance() and source_id != "" and key == "component_id":
		return true
	return not NON_OVERRIDABLE_KEYS.has(key)


func has_fill() -> bool:
	return type != TYPE_LINE and fills.any(func(p): return Paint.is_visible(p) and float(p["opacity"]) > 0.0)


func has_image_fill() -> bool:
	return accepts_image_fill() and fills.any(func(p): return Paint.is_image(p) and Paint.is_visible(p) and str(p["image"]) != "")


## Text and lines have no area for an image (groups have no fill at all).
## Dropped images and the image tool use this; text can still take an image
## fill from the paint picker (see can_hold_image_paint()).
func accepts_image_fill() -> bool:
	return not (type in [TYPE_LINE, TYPE_TEXT, TYPE_GROUP])


## True for layers whose fills can include an image paint: shapes, frames
## and text (the image shows through the characters).
func can_hold_image_paint() -> bool:
	return accepts_image_fill() or type == TYPE_TEXT


## True for text whose characters are painted with its fill stack rather
## than one colour: a gradient or image fill, or several visible fills.
## Characters with a colour of their own still use that colour.
func uses_text_paints() -> bool:
	if type != TYPE_TEXT:
		return false
	var shown := fills.filter(func(p): return Paint.is_visible(p) and float(p.get("opacity", 1.0)) > 0.0)
	return shown.size() > 1 or shown.any(func(p): return str(p.get("type", Paint.SOLID)) != Paint.SOLID)


## One colour standing in for the text's fill where a fill stack cannot be
## drawn (outline previews, effect passes): the top fill's colour at the
## middle of the box.
func text_display_color() -> Color:
	if not uses_text_paints():
		return fill
	for i in range(fills.size() - 1, -1, -1):
		var p: Dictionary = fills[i]
		if Paint.is_visible(p) and float(p.get("opacity", 1.0)) > 0.0:
			return Paint.sample(p, Vector2(0.5, 0.5))
	return fill


func get_end() -> Vector2:
	return position + size


## The unrotated box (for lines, the normalised box between the end points).
func get_rect() -> Rect2:
	return Rect2(position, size).abs()


# --- Vector paths -----------------------------------------------------------

func is_vector() -> bool:
	return type == TYPE_VECTOR


## Sub-paths as [start index, vertex count, closed].
func get_subpath_ranges() -> Array:
	if path_subpaths.is_empty():
		return [[0, path_points.size(), path_closed]]
	var out := []
	var start := 0
	for entry in path_subpaths:
		out.append([start, entry[0], entry[1]])
		start += entry[0]
	return out


func has_subpaths() -> bool:
	return path_subpaths.size() > 1


## Segments as vertex index pairs [i, j], across all sub-paths.
func get_segment_pairs() -> Array:
	var out := []
	for r in get_subpath_ranges():
		var start: int = r[0]
		var count: int = r[1]
		for k in PathGeometry.segment_count(count, r[2]):
			out.append([start + k, start + (k + 1) % count])
	return out


## The sub-path range [start, count, closed] holding vertex `index`.
func subpath_of(index: int) -> Array:
	for r in get_subpath_ranges():
		if index >= r[0] and index < r[0] + r[1]:
			return r
	return [0, path_points.size(), path_closed]


## Neighbouring vertices of `index` within its sub-path: [prev, next], -1
## at the ends of an open sub-path.
func path_neighbors(index: int) -> Array:
	var r := subpath_of(index)
	var start: int = r[0]
	var count: int = r[1]
	var k := index - start
	var prev := start + k - 1 if k > 0 else (start + count - 1 if r[2] else -1)
	var next := start + k + 1 if k < count - 1 else (start if r[2] else -1)
	return [prev, next]


## The path as a path set (see PathBoolean) in unrotated document
## coordinates.
func get_path_set() -> Array:
	var out := []
	var world := get_path_world_points()
	for r in get_subpath_ranges():
		var start: int = r[0]
		var count: int = r[1]
		out.append({"points": world.slice(start, start + count), "ins": path_in.slice(start, start + count),
			"outs": path_out.slice(start, start + count), "closed": r[2]})
	return out


## Sub-path lists for a vertex list made by concatenating `paths`.
static func subpaths_for(paths: Array) -> Array:
	if paths.size() <= 1:
		return []
	return paths.map(func(sp): return [sp["points"].size(), bool(sp["closed"])])


## Flattened sub-paths in unrotated document coordinates.
func get_path_polylines() -> Array:
	var out := []
	for sp in get_path_set():
		out.append(PathGeometry.flatten(sp["points"], sp["ins"], sp["outs"], sp["closed"]))
	return out


## The filled area of a multi-path vector layer, cached: {"rings", "fills"}
## in unrotated document coordinates (non-zero rule).
func get_path_region() -> Dictionary:
	if _region.is_empty():
		var local := PathBoolean.transform_paths(get_path_set(), Transform2D(0.0, -position))
		var result := PathBoolean.combine([local], PathBoolean.OP_UNION)
		_region = {"rings": result["rings"], "fills": PathBoolean.fill_polygons(result["rings"])}
	var shift := Transform2D(0.0, position)
	var rings := []
	for ring in _region["rings"]:
		rings.append(shift * ring)
	var fills := []
	for poly in _region["fills"]:
		fills.append(shift * poly)
	return {"rings": rings, "fills": fills}


## Vertices in document coordinates.
func get_path_world_points() -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in path_points:
		out.append(p + position)
	return out


## The flattened curve in document coordinates (for several sub-paths, the
## first one; see get_path_polylines()).
func get_path_polyline() -> PackedVector2Array:
	if has_subpaths():
		return get_path_polylines()[0]
	return PathGeometry.flatten(get_path_world_points(), path_in, path_out, path_closed)


## Properties for a vector layer whose vertices are given in document
## coordinates. Works out the position and size from the curve bounds and
## stores vertices relative to it. Use with DesignDocument.set_node_props().
## `subpaths` (see path_subpaths) splits the vertices into several sub-paths.
static func path_props(world_points: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array, closed: bool, subpaths: Array = []) -> Dictionary:
	var b := _multi_bounds(world_points, ins, outs, closed, subpaths)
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
		"subpaths": subpaths.duplicate(true),
	}


static func _multi_bounds(pts: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array, closed: bool, subpaths: Array) -> Rect2:
	if subpaths.size() <= 1:
		return PathGeometry.bounds(pts, ins, outs, closed)
	var out := Rect2()
	var start := 0
	for entry in subpaths:
		var count: int = entry[0]
		var b := PathGeometry.bounds(pts.slice(start, start + count), ins.slice(start, start + count), outs.slice(start, start + count), entry[1])
		out = b if start == 0 else out.merge(b)
		start += count
	return out


## Path properties for a path set (see PathBoolean) in unrotated document
## coordinates.
static func path_set_props(paths: Array) -> Dictionary:
	var pts := PackedVector2Array()
	var ins := PackedVector2Array()
	var outs := PackedVector2Array()
	for sp in paths:
		pts.append_array(sp["points"])
		ins.append_array(sp["ins"])
		outs.append_array(sp["outs"])
	var closed: bool = paths.all(func(sp): return sp["closed"]) if not paths.is_empty() else false
	return path_props(pts, ins, outs, closed, subpaths_for(paths))

## Like path_props(), for new vertices of this layer given in its unrotated
## frame as it was when `ref_rect` was its box. For a rotated or flipped
## layer the box moves so that vertices that did not change stay where they
## are drawn, even though the box (and so its pivot) changed. Without
## `subpaths`, the layer's own sub-paths are kept when the vertex count did
## not change.
func path_props_keep(world_points: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array, closed: bool, ref_rect := Rect2(), subpaths: Variant = null) -> Dictionary:
	if subpaths == null:
		subpaths = path_subpaths if world_points.size() == path_points.size() else []
	var props := path_props(world_points, ins, outs, closed, subpaths)
	return keep_frame(props, ref_rect)


## Moves the box in `props` (from path_props()) so that, for a rotated or
## flipped layer, unchanged geometry stays where it is drawn. See
## path_props_keep().
func keep_frame(props: Dictionary, ref_rect := Rect2()) -> Dictionary:
	if not is_transformed():
		return props
	if ref_rect == Rect2():
		ref_rect = get_rect()
	var linear := get_transform()
	linear.origin = Vector2.ZERO
	var shift: Vector2 = Rect2(props["x"], props["y"], props["width"], props["height"]).get_center() - ref_rect.get_center()
	var d := linear * shift - shift
	props["x"] += d.x
	props["y"] += d.y
	return props


## Converts a document point to this layer's unrotated frame.
func to_local_frame(p: Vector2) -> Vector2:
	return get_transform().affine_inverse() * p if is_transformed() else p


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
	if type == TYPE_VECTOR:
		return get_path_polyline()
	if type == TYPE_LINE:
		return PackedVector2Array([position, get_end()])
	# Shapes are kept until their box or shape settings change.
	var key := [type, position, size, corner_radius, point_count, star_ratio]
	if _outline_cache.size() == 2 and _outline_cache[0] == key:
		return _outline_cache[1]
	var pts := _make_local_outline()
	_outline_cache = [key, pts]
	return pts


func _make_local_outline() -> PackedVector2Array:
	var pts := PackedVector2Array()
	var b := get_rect()
	match type:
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
	var b := get_rect()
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
	if is_transformed():
		point = get_transform().affine_inverse() * point
	match type:
		TYPE_POLYGON, TYPE_STAR:
			var outline := get_local_outline()
			if Geometry2D.is_point_in_polygon(point, outline):
				return true
			var reach := tolerance + (stroke_width * 0.5 if stroke.a > 0.0 else 0.0)
			for i in outline.size():
				var q := Geometry2D.get_closest_point_to_segment(point, outline[i], outline[(i + 1) % outline.size()])
				if q.distance_to(point) <= reach:
					return true
			return false
		TYPE_VECTOR:
			if not get_rect().grow(tolerance + stroke_width * 0.5).has_point(point):
				return false
			if has_subpaths():
				var reach_all := tolerance + maxf(stroke_width * 0.5, 0.0)
				var lines := get_path_polylines()
				var ranges := get_subpath_ranges()
				for k in lines.size():
					var line: PackedVector2Array = lines[k]
					var segs: int = line.size() if ranges[k][2] else line.size() - 1
					for i in segs:
						if Geometry2D.get_closest_point_to_segment(point, line[i], line[(i + 1) % line.size()]).distance_to(point) <= reach_all:
							return true
				return fill.a > 0.0 and PathBoolean.rings_contain(get_path_region()["rings"], point)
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
			var b := get_rect()
			var r := b.size * 0.5 + Vector2(tolerance, tolerance)
			if r.x <= 0.0 or r.y <= 0.0:
				return false
			var d := (point - b.get_center()) / r
			return d.length_squared() <= 1.0
		TYPE_GROUP, TYPE_BOOLEAN:
			# Groups are only hit through their children, boolean groups
			# through their result (see DesignDocument).
			return false
		TYPE_FRAME, TYPE_SECTION:
			return get_rect().has_point(point)
		TYPE_SLICE:
			# Slices paint nothing, so only their edge picks them.
			var r := get_rect()
			return r.grow(tolerance).has_point(point) and not r.grow(-tolerance).has_point(point)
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

## True for layers whose own box can be turned. Lines turn their end points
## instead. A group keeps an angle too, but its box always fits its children
## (see DesignDocument), and it never flips (see can_flip()).
func has_own_rotation() -> bool:
	return type != TYPE_LINE and type != TYPE_SECTION and type != TYPE_SLICE and type != TYPE_BOOLEAN


## True for layers whose own box can be mirrored. Flipping a group mirrors
## its children and turns its angle the other way.
func can_flip() -> bool:
	return has_own_rotation() and type != TYPE_GROUP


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
	if not can_flip():
		return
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
	var d := {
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
		"point_count": point_count,
		"star_ratio": star_ratio,
		"start_cap": start_cap,
		"end_cap": end_cap,
		"opacity": opacity,
		"visible": visible,
		"locked": locked,
		"rotation": rotation,
		"flip_x": flip_x,
		"flip_y": flip_y,
		"parent_id": parent_id,
		"clip_content": clip_content,
		"exports": export_settings.duplicate(true),
		"effects": DesignEffect.copy_list(effects),
		"layout_grids": LayoutGrid.copy_list(layout_grids),
		"guides": guides.duplicate(true),
		"layout_mode": layout_mode,
		"layout_wrap": layout_wrap,
		"layout_gap": layout_gap,
		"layout_gap_auto": layout_gap_auto,
		"layout_counter_gap": layout_counter_gap,
		"padding_left": padding_left,
		"padding_top": padding_top,
		"padding_right": padding_right,
		"padding_bottom": padding_bottom,
		"layout_align_x": layout_align_x,
		"layout_align_y": layout_align_y,
		"layout_sizing_h": layout_sizing_h,
		"layout_sizing_v": layout_sizing_v,
		"layout_absolute": layout_absolute,
		"layout_counter_gap_auto": layout_counter_gap_auto,
		"layout_strokes_included": layout_strokes_included,
		"layout_first_on_top": layout_first_on_top,
		"layout_align_baseline": layout_align_baseline,
		"min_width": min_width,
		"max_width": max_width,
		"min_height": min_height,
		"max_height": max_height,
		"constraint_h": constraint_h,
		"constraint_v": constraint_v,
		"component_role": component_role,
		"component_id": component_id,
		"source_id": source_id,
		"overrides": overrides.duplicate(),
		"interactions": interactions.duplicate(true),
		"overflow": overflow,
		"scroll_fixed": scroll_fixed,
		"flow_name": flow_name,
		"flow_description": flow_description,
		"fill_style_id": fill_style_id,
		"stroke_style_id": stroke_style_id,
		"text_style_id": text_style_id,
		"effect_style_id": effect_style_id,
		"grid_style_id": grid_style_id,
		"bound_variables": bound_variables.duplicate(),
		"variable_modes": variable_modes.duplicate(),
		"component_props": component_props.duplicate(true),
		"prop_refs": prop_refs.duplicate(),
		"prop_values": prop_values.duplicate(),
		"is_mask": is_mask,
		"mask_type": mask_type,
	}
	if type == TYPE_VECTOR:
		d["points"] = _path_to_array()
		d["closed"] = path_closed
		if not path_subpaths.is_empty():
			d["subpaths"] = path_subpaths.duplicate(true)
	if type == TYPE_BOOLEAN:
		d["boolean_op"] = boolean_op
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
			"text_decoration": text_decoration,
			"text_case": text_case,
			"list_type": list_type,
			"list_level": list_level,
			"paragraph_spacing": paragraph_spacing,
			"paragraph_indent": paragraph_indent,
			"styles": style_runs.duplicate(true),
			"auto_name": auto_name,
		})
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
	if data.has("exports"):
		export_settings = DesignExporter.normalize_settings(data["exports"])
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
	if data.has("fills"):
		fills = Paint.normalize_list(data["fills"])
	else:
		_apply_single_fill(data)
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
	if data.has("closed"):
		path_closed = bool(data["closed"])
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
	if data.has("text_decoration"):
		text_decoration = _pick(data["text_decoration"], TextStyles.DECORATIONS, text_decoration)
	if data.has("text_case"):
		text_case = _pick(data["text_case"], TextStyles.CASES, text_case)
	if data.has("list_type"):
		list_type = _pick(data["list_type"], TextStyles.LISTS, list_type)
	if data.has("list_level"):
		list_level = TextStyles.clean_value("list_level", data["list_level"])
	if data.has("paragraph_spacing"):
		paragraph_spacing = maxf(0.0, float(data["paragraph_spacing"]))
	if data.has("paragraph_indent"):
		paragraph_indent = maxf(0.0, float(data["paragraph_indent"]))
	if data.has("styles"):
		style_runs = TextStyles.sanitize(data["styles"], text.length())
	elif data.has("text"):
		style_runs = TextStyles.sanitize(style_runs, text.length())
	if data.has("auto_name"):
		auto_name = bool(data["auto_name"])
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
	if data.has("effects"):
		effects = DesignEffect.normalize_list(data["effects"])
	if data.has("interactions"):
		interactions = Prototype.normalize_list(data["interactions"])
	if data.has("layout_grids"):
		layout_grids = LayoutGrid.normalize_list(data["layout_grids"])
	if data.has("guides"):
		guides = RulerGuide.normalize_list(data["guides"])
	if data.has("overflow"):
		overflow = _pick(data["overflow"], Prototype.OVERFLOWS, overflow)
	if data.has("scroll_fixed"):
		scroll_fixed = bool(data["scroll_fixed"])
	if data.has("flow_name"):
		flow_name = str(data["flow_name"]).strip_edges()
	if data.has("flow_description"):
		flow_description = str(data["flow_description"])
	if data.has("layout_mode"):
		layout_mode = _pick(data["layout_mode"], LAYOUT_MODES, layout_mode)
	if data.has("layout_wrap"):
		layout_wrap = bool(data["layout_wrap"])
	if data.has("layout_gap"):
		layout_gap = float(data["layout_gap"])
	if data.has("layout_gap_auto"):
		layout_gap_auto = bool(data["layout_gap_auto"])
	if data.has("layout_counter_gap"):
		layout_counter_gap = float(data["layout_counter_gap"])
	for key in ["padding_left", "padding_top", "padding_right", "padding_bottom"]:
		if data.has(key):
			set(key, maxf(0.0, float(data[key])))
	if data.has("layout_align_x"):
		layout_align_x = _pick(data["layout_align_x"], LAYOUT_ALIGNS, layout_align_x)
	if data.has("layout_align_y"):
		layout_align_y = _pick(data["layout_align_y"], LAYOUT_ALIGNS, layout_align_y)
	if data.has("layout_sizing_h"):
		layout_sizing_h = _pick(data["layout_sizing_h"], SIZINGS, layout_sizing_h)
	if data.has("layout_sizing_v"):
		layout_sizing_v = _pick(data["layout_sizing_v"], SIZINGS, layout_sizing_v)
	if data.has("layout_absolute"):
		layout_absolute = bool(data["layout_absolute"])
	for key in ["layout_counter_gap_auto", "layout_strokes_included", "layout_first_on_top", "layout_align_baseline"]:
		if data.has(key):
			set(key, bool(data[key]))
	for key in ["min_width", "max_width", "min_height", "max_height"]:
		if data.has(key):
			var v = data[key]
			set(key, NO_LIMIT if v == null or float(v) < 0.0 else float(v))
	if data.has("constraint_h"):
		constraint_h = _pick(data["constraint_h"], CONSTRAINTS, constraint_h)
	if data.has("constraint_v"):
		constraint_v = _pick(data["constraint_v"], CONSTRAINTS, constraint_v)
	if type != TYPE_FRAME:
		layout_mode = LAYOUT_NONE
		overflow = Prototype.OVERFLOW_NONE
		flow_name = ""
		layout_grids = []
		guides = []
	if data.has("component_role"):
		component_role = _pick(data["component_role"], ROLES, "")
	if data.has("component_id"):
		component_id = str(data["component_id"]) if data["component_id"] != null else ""
	if data.has("source_id"):
		source_id = str(data["source_id"]) if data["source_id"] != null else ""
	if data.has("overrides"):
		overrides = []
		if data["overrides"] is Array:
			for k in data["overrides"]:
				if not overrides.has(str(k)):
					overrides.append(str(k))
	for key in DesignLibrary.STYLE_KEYS:
		if data.has(key):
			set(key, str(data[key]) if data[key] != null else "")
	if type != TYPE_FRAME:
		grid_style_id = ""
	if data.has("bound_variables"):
		bound_variables = _string_map(data["bound_variables"], DesignLibrary.BINDABLE.keys())
	if data.has("variable_modes"):
		variable_modes = _string_map(data["variable_modes"])
	if data.has("component_props"):
		component_props = _sanitize_props(data["component_props"])
	if data.has("prop_refs"):
		prop_refs = {}
		if data["prop_refs"] is Dictionary:
			for k in data["prop_refs"]:
				if PROP_TARGET_KEYS.values().has(str(k)) and str(data["prop_refs"][k]) != "":
					prop_refs[str(k)] = str(data["prop_refs"][k])
	if data.has("prop_values"):
		prop_values = {}
		if data["prop_values"] is Dictionary:
			for k in data["prop_values"]:
				var v: Variant = data["prop_values"][k]
				if v is bool or v is String:
					prop_values[str(k)] = v
	if data.has("is_mask"):
		is_mask = bool(data["is_mask"])
	if data.has("mask_type"):
		mask_type = _pick(data["mask_type"], MASK_TYPES, mask_type)
	if type == TYPE_SECTION or type == TYPE_SLICE:
		is_mask = false
	if type == TYPE_SECTION:
		clip_content = false
	if type != TYPE_FRAME:
		component_role = ""
		component_id = ""
	elif component_role != ROLE_INSTANCE:
		component_id = ""
	if component_role != ROLE_COMPONENT and component_role != ROLE_COMPONENT_SET:
		component_props = []
	if component_role != ROLE_INSTANCE:
		prop_values = {}
	if not has_own_rotation():
		rotation = 0.0
	if not can_flip():
		flip_x = false
		flip_y = false
	if type != TYPE_LINE:
		size = size.max(Vector2.ZERO)
	if data.has("boolean_op"):
		var op := str(data["boolean_op"])
		boolean_op = op if PathBoolean.OPS.has(op) else PathBoolean.OP_UNION
	if type == TYPE_VECTOR:
		if data.has("points"):
			_path_from_array(data["points"])
			_region = {}
			if data.has("subpaths"):
				path_subpaths = _parse_subpaths(data["subpaths"], path_points.size())
			elif _subpath_total() != path_points.size():
				path_subpaths = []
		elif size != old_size:
			_scale_path(old_size)
			_region = {}
	if type == TYPE_TEXT:
		if auto_name and data.has("text"):
			name = name_for_text(text)
		if TEXT_LAYOUT_KEYS.any(func(k): return data.has(k)):
			fit_text()


## A String -> String copy of `raw` (only `allowed` keys when given).
static func _string_map(raw: Variant, allowed: Array = []) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for k in raw:
			if raw[k] == null or str(raw[k]) == "":
				continue
			if allowed.is_empty() or allowed.has(str(k)):
				out[str(k)] = str(raw[k])
	return out


## True when the layer uses a style or a variable.
func has_links() -> bool:
	if fill_style_id != "" or stroke_style_id != "" or text_style_id != "" or effect_style_id != "" or grid_style_id != "":
		return true
	if not bound_variables.is_empty():
		return true
	if type == TYPE_TEXT and style_runs.any(func(r): return str(r.get("text_style_id", "")) != ""):
		return true
	for stack in [fills, strokes]:
		for p in stack:
			if str(p.get("variable", "")) != "":
				return true
	return false


## Component property definitions read from a file or a snapshot, with bad
## entries dropped.
static func _sanitize_props(value: Variant) -> Array:
	var out := []
	if not value is Array:
		return out
	var seen := {}
	for e in value:
		if not e is Dictionary or not PROP_TYPES.has(str(e.get("type", ""))):
			continue
		var pid := str(e.get("id", ""))
		if pid == "" or seen.has(pid):
			continue
		seen[pid] = true
		var t := str(e["type"])
		var def: Variant = e.get("default", false if t == PROP_BOOLEAN else "")
		def = bool(def) if t == PROP_BOOLEAN else str(def)
		out.append({"id": pid, "name": str(e.get("name", "Property")), "type": t, "default": def})
	return out


## The variant property values in a variant name, as an ordered dictionary
## ("Size=Large, State=Hover" -> {"Size": "Large", "State": "Hover"}). Parts
## without "=" are skipped.
static func parse_variant_name(variant_name: String) -> Dictionary:
	var out := {}
	for part in variant_name.split(","):
		var i := part.find("=")
		if i < 0:
			continue
		var k := part.substr(0, i).strip_edges()
		if k != "" and not out.has(k):
			out[k] = part.substr(i + 1).strip_edges()
	return out


## The variant name for property values (the inverse of parse_variant_name).
static func format_variant_name(values: Dictionary) -> String:
	var parts := []
	for k in values:
		parts.append("%s=%s" % [k, values[k]])
	return ", ".join(parts)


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
	# Compared as values (cheaper than formatting them into a string each
	# time); the runs are kept as a deep copy, since they change in place.
	var key := [text, font_family, font_weight, font_italic, font_size,
		line_height, line_height_unit, letter_spacing, text_align, text_align_vertical, text_resize,
		_layout_box_key(), text_display_color(), text_decoration, text_case, list_type, list_level, paragraph_spacing, paragraph_indent,
		style_runs]
	if _layout == null or key != _layout_key:
		_layout = TextLayout.build(self)
		key[key.size() - 1] = style_runs.duplicate(true)
		_layout_key = key
	return _layout


## The base style as stored in runs (see TextStyles.CHAR_KEYS).
func base_text_style() -> Dictionary:
	return {
		"font_family": font_family,
		"font_weight": font_weight,
		"font_italic": font_italic,
		"font_size": font_size,
		"line_height": line_height,
		"line_height_unit": line_height_unit,
		"letter_spacing": letter_spacing,
		"fill": fill.to_html(true),
		"text_decoration": text_decoration,
		"text_case": text_case,
		"list_type": list_type,
		"list_level": list_level,
		"text_style_id": text_style_id,
	}


func has_mixed_styles() -> bool:
	return not style_runs.is_empty()


## Distinct values of a character key over characters from..to. With
## from == to, the value at that caret position (as typing would get it).
func text_style_values(key: String, from := 0, to := -1) -> Array:
	if to < 0:
		to = text.length()
	var base: Variant = base_text_style()[key]
	if from >= to:
		if key == "line_height":
			return [line_height_pair_at(from)]
		return [typing_overrides(from).get(key, base)]
	if key == "line_height":
		var pairs := []
		for ov in TextStyles.expand(style_runs, text.length()).slice(from, to):
			var pair := [float(ov.get("line_height", line_height)), str(ov.get("line_height_unit", line_height_unit))]
			if not pairs.has(pair):
				pairs.append(pair)
		return pairs
	return TextStyles.values(style_runs, text.length(), from, to, key, base)


## [line height, unit] at a caret position.
func line_height_pair_at(index: int) -> Array:
	var ov := typing_overrides(index)
	return [float(ov.get("line_height", line_height)), str(ov.get("line_height_unit", line_height_unit))]


## Overrides that text typed at `index` takes: those of the character before
## it, or of the first character at the start.
func typing_overrides(index: int) -> Dictionary:
	if style_runs.is_empty():
		return {}
	return TextStyles.at(style_runs, maxi(index - 1, 0))


## Properties that set `props` (character keys) on characters from..to,
## for apply_dict(). Widened to whole paragraphs for paragraph keys.
func range_style_props(from: int, to: int, props: Dictionary) -> Dictionary:
	if props.keys().any(func(k): return TextStyles.PARAGRAPH_KEYS.has(k)):
		var r := TextStyles.paragraph_range(text, from, to)
		from = r.x
		to = r.y
	if from <= 0 and to >= text.length():
		return whole_text_style_props(props)
	return {"styles": TextStyles.apply(style_runs, text.length(), from, to, props, base_text_style())}


## Properties that set `props` on the whole layer: the base style changes
## and the ranges lose their own value for those keys.
func whole_text_style_props(props: Dictionary) -> Dictionary:
	var out := props.duplicate()
	out["styles"] = TextStyles.without_keys(style_runs, text.length(), props.keys())
	return out


## Properties that change character key `key` on characters from..to with
## `fn` (old value -> new value), keeping each range's own value as its
## starting point (font size steps, fill opacity). Over the whole text the
## base style changes too.
func map_style_props(from: int, to: int, key: String, fn: Callable) -> Dictionary:
	var n := text.length()
	var whole := from <= 0 and to >= n
	var old_base := base_text_style()
	var base := old_base.duplicate()
	var out := {}
	if whole:
		base[key] = TextStyles.clean_value(key, fn.call(old_base[key]))
		out[key] = base[key]
	var chars := TextStyles.expand(style_runs, n)
	var cache := {}
	for i in range(clampi(from, 0, n), clampi(to, 0, n)):
		var ov: Dictionary = chars[i]
		if not cache.has(ov):
			cache[ov] = TextStyles.merge_overrides(ov, {key: fn.call(ov.get(key, old_base[key]))}, base)
		chars[i] = cache[ov]
	out["styles"] = TextStyles.compress(chars)
	return out


## Same as whole_text_style_props() for a snapshot dictionary.
static func whole_text_style_data(data: Dictionary, props: Dictionary) -> Dictionary:
	var d := data.duplicate()
	d.merge(props, true)
	if d.get("type") == TYPE_TEXT and d.has("styles"):
		d["styles"] = TextStyles.without_keys(d["styles"], str(d.get("text", "")).length(), props.keys())
	return d


func _layout_box_key() -> Variant:
	match text_resize:
		RESIZE_AUTO_WIDTH:
			return null
		RESIZE_AUTO_HEIGHT:
			return size.x
	return size


## Resizes the box of auto width and auto height text to fit its content.
## Auto width text grows away from its alignment edge: left-aligned text
## grows to the right, centred text both ways, right-aligned text leftwards;
## text always grows downwards, along its own axes when rotated.
func fit_text() -> void:
	if type != TYPE_TEXT or text_resize == RESIZE_FIXED:
		return
	var layout := get_text_layout()
	var new_size := Vector2(size.x, layout.content_size.y)
	if text_resize == RESIZE_AUTO_WIDTH:
		new_size.x = maxf(ceilf(layout.content_size.x * 100.0) / 100.0, 1.0)
	if new_size.is_equal_approx(size):
		size = new_size
		return
	# The point on the top edge at the alignment side stays where it is drawn,
	# also when the layer is rotated or flipped.
	var ax := 0.0
	if size.x > 0.0:
		ax = {ALIGN_CENTER: 0.5, ALIGN_RIGHT: 1.0}.get(text_align, 0.0) if text_resize == RESIZE_AUTO_WIDTH else 0.0
	var before := get_transform() * (position + Vector2(size.x * ax, 0.0))
	size = new_size
	var after := get_transform() * (position + Vector2(size.x * ax, 0.0))
	position += before - after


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


## Reads the single-paint keys of files from before paint stacks: "fill"
## (a colour) and "fill_image" with its "image_*" settings, where the fill
## colour's alpha was the image's opacity.
func _apply_single_fill(data: Dictionary) -> void:
	if not (data.has("fill") or data.has("fill_image")):
		for key in ["image_mode", "image_rotation", "image_scale", "image_crop"]:
			if data.has(key):
				var setting: Variant = data[key]
				match key:
					"image_mode": image_mode = str(setting)
					"image_rotation": image_rotation = int(setting)
					"image_scale": image_scale = float(setting)
					"image_crop": image_crop = _parse_crop(setting)
		return
	var color := parse_color(data.get("fill", fill.to_html(true)), fill)
	var hash := str(data.get("fill_image", "")) if data.get("fill_image") != null else ""
	if hash == "":
		fill = color
		return
	var paint := Paint.image(hash, str(data.get("image_mode", ImagePaint.MODE_FILL)), color.a)
	paint["rotation"] = int(data.get("image_rotation", 0))
	paint["scale"] = float(data.get("image_scale", 1.0))
	var crop := _parse_crop(data.get("image_crop", null))
	paint["crop"] = [crop.position.x, crop.position.y, crop.size.x, crop.size.y]
	fills = [Paint.normalize(paint)]


static func _parse_crop(value: Variant) -> Rect2:
	if value is Rect2:
		return value
	if value is Array and value.size() == 4:
		var r := Rect2(float(value[0]), float(value[1]), float(value[2]), float(value[3]))
		if r.size.x > 0.0 and r.size.y > 0.0:
			return r
	return Rect2(0, 0, 1, 1)


func _subpath_total() -> int:
	var total := 0
	for entry in path_subpaths:
		total += int(entry[0])
	return total if not path_subpaths.is_empty() else path_points.size()


## Cleans a sub-path list read from a file: entries must add up to `total`
## vertices, else the vertices form one path. One entry is the same as none.
static func _parse_subpaths(raw: Variant, total: int) -> Array:
	var out := []
	if not (raw is Array):
		return out
	var sum := 0
	for item in raw:
		if not (item is Array) or item.is_empty():
			return []
		var count := int(item[0])
		if count < 1:
			return []
		out.append([count, bool(item[1]) if item.size() > 1 else true])
		sum += count
	if sum != total or out.size() <= 1:
		return []
	return out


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
