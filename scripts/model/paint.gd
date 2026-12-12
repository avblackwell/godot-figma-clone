class_name Paint
extends RefCounted
## Helpers for paints: the entries of a layer's fill and stroke stacks.
##
## A paint is a plain dictionary so it can live inside layer snapshots (undo,
## clipboard, files) without conversion:
##
##   {"type": "solid", "color": "1e88e5", "opacity": 1.0,
##    "visible": true, "blend": "normal"}
##   {"type": "linear" | "radial" | "angular" | "diamond",
##    "stops": [{"position": 0.0, "color": "1e88e5", "opacity": 1.0}, ...],
##    "handles": [[x, y], [x, y], [x, y]], "opacity": 1.0,
##    "visible": true, "blend": "normal"}
##   {"type": "image", "image": "<hash in the document's image store>",
##    "mode": "fill" | "fit" | "crop" | "tile", "rotation": 0, "scale": 1.0,
##    "crop": [x, y, w, h], "filters": {"exposure": 0.2, ...}, "opacity": 1.0,
##    "visible": true, "blend": "normal"}
##
## An image's "filters" are its adjustments (see ImagePaint.ADJUSTMENTS), each
## -1..1; the key is left out when none is set.
##
## Gradient handles are in the layer's unit square (0..1 across its box):
## handle 0 is the start (or centre), handle 1 the end of the main axis and
## handle 2 the end of the second axis, which sets the width of radial,
## angular and diamond gradients. A stack is ordered bottom to top, the way
## the layer is painted; the design panel lists it top first.

const SOLID := "solid"
const LINEAR := "linear"
const RADIAL := "radial"
const ANGULAR := "angular"
const DIAMOND := "diamond"
const IMAGE := "image"
const GRADIENT_TYPES := [LINEAR, RADIAL, ANGULAR, DIAMOND]
const TYPES := [SOLID, LINEAR, RADIAL, ANGULAR, DIAMOND, IMAGE]
const TYPE_LABELS := {
	SOLID: "Solid",
	LINEAR: "Linear",
	RADIAL: "Radial",
	ANGULAR: "Angular",
	DIAMOND: "Diamond",
	IMAGE: "Image",
}

## Blend modes in menu order; "" entries are separators. "pass_through" only
## applies to layers (it behaves like normal for a single shape).
const BLEND_NORMAL := "normal"
const BLEND_PASS_THROUGH := "pass_through"
const BLEND_MENU := [
	"pass_through", "normal", "",
	"darken", "multiply", "plus_darker", "color_burn", "",
	"lighten", "screen", "plus_lighter", "color_dodge", "",
	"overlay", "soft_light", "hard_light", "",
	"difference", "exclusion", "",
	"hue", "saturation", "color", "luminosity",
]
const BLEND_LABELS := {
	"pass_through": "Pass through",
	"normal": "Normal",
	"darken": "Darken",
	"multiply": "Multiply",
	"plus_darker": "Plus darker",
	"color_burn": "Color burn",
	"lighten": "Lighten",
	"screen": "Screen",
	"plus_lighter": "Plus lighter",
	"color_dodge": "Color dodge",
	"overlay": "Overlay",
	"soft_light": "Soft light",
	"hard_light": "Hard light",
	"difference": "Difference",
	"exclusion": "Exclusion",
	"hue": "Hue",
	"saturation": "Saturation",
	"color": "Color",
	"luminosity": "Luminosity",
}
## Shader ids for BlendShader; normal and pass through draw without a shader.
const BLEND_IDS := {
	"darken": 1, "multiply": 2, "plus_darker": 3, "color_burn": 4,
	"lighten": 5, "screen": 6, "plus_lighter": 7, "color_dodge": 8,
	"overlay": 9, "soft_light": 10, "hard_light": 11,
	"difference": 12, "exclusion": 13,
	"hue": 14, "saturation": 15, "color": 16, "luminosity": 17,
}

const STROKE_INSIDE := "inside"
const STROKE_CENTER := "center"
const STROKE_OUTSIDE := "outside"
const STROKE_ALIGNS := [STROKE_INSIDE, STROKE_CENTER, STROKE_OUTSIDE]
const STROKE_ALIGN_LABELS := {"inside": "Inside", "center": "Center", "outside": "Outside"}


# --- Construction -----------------------------------------------------------

static func solid(color: Color, opacity := -1.0) -> Dictionary:
	return {
		"type": SOLID,
		"color": color.to_html(false),
		"opacity": clampf(color.a if opacity < 0.0 else opacity, 0.0, 1.0),
		"visible": true,
		"blend": BLEND_NORMAL,
	}


## A new gradient of `type` running from `color` to the same colour faded out,
## the way design tools turn a solid fill into a gradient.
static func gradient(type: String, color := Color.BLACK, opacity := 1.0) -> Dictionary:
	return {
		"type": type,
		"stops": [
			{"position": 0.0, "color": color.to_html(false), "opacity": 1.0},
			{"position": 1.0, "color": color.to_html(false), "opacity": 0.0},
		],
		"handles": default_handles(type),
		"opacity": opacity,
		"visible": true,
		"blend": BLEND_NORMAL,
	}


static func image(hash: String, mode := ImagePaint.MODE_FILL, opacity := 1.0) -> Dictionary:
	return {
		"type": IMAGE,
		"image": hash,
		"mode": mode,
		"rotation": 0,
		"scale": 1.0,
		"crop": [0.0, 0.0, 1.0, 1.0],
		"opacity": opacity,
		"visible": true,
		"blend": BLEND_NORMAL,
	}


static func is_image(paint: Dictionary) -> bool:
	return paint.get("type", "") == IMAGE


## The adjustments of an image paint, cleaned ({} when there are none).
static func get_filters(paint: Dictionary) -> Dictionary:
	return ImagePaint.normalize_filters(paint.get("filters", {}))


static func get_crop(paint: Dictionary) -> Rect2:
	var c: Variant = paint.get("crop", [0, 0, 1, 1])
	if c is Array and c.size() == 4:
		var r := Rect2(float(c[0]), float(c[1]), float(c[2]), float(c[3]))
		if r.size.x > 0.0 and r.size.y > 0.0:
			return r
	return Rect2(0, 0, 1, 1)


static func default_handles(type: String) -> Array:
	if type == LINEAR:
		return [[0.5, 0.0], [0.5, 1.0], [0.0, 0.0]]
	return [[0.5, 0.5], [0.5, 1.0], [1.0, 0.5]]


static func is_gradient(paint: Dictionary) -> bool:
	return GRADIENT_TYPES.has(paint.get("type", ""))


static func is_visible(paint: Dictionary) -> bool:
	return bool(paint.get("visible", true))


## Converts `paint` to `type`, keeping what carries over: a solid's colour
## becomes the first gradient stop, a gradient's first stop becomes the solid
## colour, and gradients keep their stops and handles. Turning a paint into
## an image needs the image, so pass `image_hash` (empty leaves it to be
## chosen).
static func convert_to(paint: Dictionary, type: String, image_hash := "") -> Dictionary:
	var from := str(paint.get("type", SOLID))
	if from == type:
		return paint.duplicate(true)
	var out: Dictionary
	if type == IMAGE:
		out = image(image_hash, ImagePaint.MODE_FILL, float(paint.get("opacity", 1.0)))
	elif from == IMAGE:
		out = solid(DesignNode.DEFAULT_FILL, float(paint.get("opacity", 1.0))) if type == SOLID else gradient(type, Color.BLACK, float(paint.get("opacity", 1.0)))
	elif type == SOLID:
		var c := first_color(paint)
		out = solid(Color(c, 1.0), float(paint.get("opacity", 1.0)))
	elif GRADIENT_TYPES.has(from):
		out = paint.duplicate(true)
		out["type"] = type
		out["handles"] = default_handles(type) if (from == LINEAR) != (type == LINEAR) else paint["handles"].duplicate(true)
	else:
		var c := first_color(paint)
		out = gradient(type, Color(c, 1.0), float(paint.get("opacity", 1.0)))
		out["stops"][0]["opacity"] = c.a
	out["visible"] = paint.get("visible", true)
	out["blend"] = paint.get("blend", BLEND_NORMAL)
	return out


## The colour a paint shows in places that can only show one (canvas
## outlines, older readers): a solid's colour, or a gradient's first stop.
static func first_color(paint: Dictionary) -> Color:
	if paint.get("type", SOLID) == IMAGE:
		return Color.WHITE
	if paint.get("type", SOLID) == SOLID:
		return Color(to_color(paint.get("color", "000000")), 1.0)
	var stops: Array = paint.get("stops", [])
	if stops.is_empty():
		return Color.BLACK
	var s: Dictionary = stops[0]
	return Color(to_color(s.get("color", "000000")), float(s.get("opacity", 1.0)))


static func get_color(paint: Dictionary) -> Color:
	return Color(to_color(paint.get("color", "000000")), 1.0)


# --- Validation -------------------------------------------------------------

## A clean copy of `raw`, or {} if it is not a paint this version can draw.
static func normalize(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var type := str(raw.get("type", SOLID))
	if not TYPES.has(type):
		return {}
	var out := {
		"type": type,
		"opacity": clampf(float(raw.get("opacity", 1.0)), 0.0, 1.0),
		"visible": bool(raw.get("visible", true)),
		"blend": normalize_blend(raw.get("blend", BLEND_NORMAL), false),
	}
	if type == SOLID:
		out["color"] = to_color(raw.get("color", "000000")).to_html(false)
		# A colour variable bound to this paint (see DesignLibrary).
		if raw.get("variable") != null and str(raw.get("variable", "")) != "":
			out["variable"] = str(raw["variable"])
		return out
	if type == IMAGE:
		var mode := str(raw.get("mode", ImagePaint.MODE_FILL))
		var crop := get_crop(raw)
		out["image"] = str(raw.get("image", "")) if raw.get("image") != null else ""
		out["mode"] = mode if ImagePaint.MODES.has(mode) else ImagePaint.MODE_FILL
		out["rotation"] = posmod(snappedi(int(raw.get("rotation", 0)), 90), 360)
		out["scale"] = maxf(ImagePaint.MIN_TILE_SCALE, float(raw.get("scale", 1.0)))
		out["crop"] = [crop.position.x, crop.position.y, crop.size.x, crop.size.y]
		var filters := ImagePaint.normalize_filters(raw.get("filters", {}))
		if not filters.is_empty():
			out["filters"] = filters
		return out
	var stops := []
	var raw_stops: Variant = raw.get("stops", [])
	if raw_stops is Array:
		for s in raw_stops:
			if s is Dictionary:
				stops.append({
					"position": clampf(float(s.get("position", 0.0)), 0.0, 1.0),
					"color": to_color(s.get("color", "000000")).to_html(false),
					"opacity": clampf(float(s.get("opacity", 1.0)), 0.0, 1.0),
				})
	if stops.is_empty():
		stops = gradient(type)["stops"]
	elif stops.size() == 1:
		var only: Dictionary = stops[0].duplicate()
		only["position"] = 1.0 - float(only["position"])
		stops.append(only)
	sort_stops(stops)
	out["stops"] = stops
	var handles := []
	var raw_handles: Variant = raw.get("handles", [])
	if raw_handles is Array and raw_handles.size() == 3:
		for h in raw_handles:
			if h is Array and h.size() == 2:
				handles.append([float(h[0]), float(h[1])])
			elif h is Vector2:
				handles.append([h.x, h.y])
	if handles.size() != 3:
		handles = default_handles(type)
	out["handles"] = handles
	return out


static func normalize_list(raw: Variant) -> Array:
	var out := []
	if raw is Array:
		for item in raw:
			var p := normalize(item)
			if not p.is_empty():
				out.append(p)
	return out


static func normalize_blend(value: Variant, allow_pass_through: bool) -> String:
	var b := str(value)
	if b == BLEND_PASS_THROUGH:
		return b if allow_pass_through else BLEND_NORMAL
	return b if BLEND_LABELS.has(b) else BLEND_NORMAL


static func normalize_stroke_align(value: Variant) -> String:
	var a := str(value)
	return a if STROKE_ALIGNS.has(a) else STROKE_CENTER


static func sort_stops(stops: Array) -> void:
	stops.sort_custom(func(a, b): return float(a["position"]) < float(b["position"]))


static func to_color(value: Variant) -> Color:
	if value is Color:
		return value
	var text := str(value)
	return Color.html(text) if Color.html_is_valid(text) else Color.BLACK


static func needs_blending(blend: String) -> bool:
	return BLEND_IDS.has(blend)


# --- Gradient geometry ------------------------------------------------------

static func get_handles(paint: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for h in paint.get("handles", default_handles(str(paint.get("type", LINEAR)))):
		out.append(Vector2(float(h[0]), float(h[1])))
	return out


static func handles_to_array(handles: PackedVector2Array) -> Array:
	var out := []
	for h in handles:
		out.append([h.x, h.y])
	return out


## Maps the layer's unit square to the document. Layers with rotation or
## flips map through their own transform; this is the one place to change.
static func unit_to_world(node: DesignNode) -> Transform2D:
	var b := node.get_rect()
	var box := Transform2D(Vector2(maxf(b.size.x, 0.001), 0), Vector2(0, maxf(b.size.y, 0.001)), b.position)
	return node.get_transform() * box


## Maps unit-square points to gradient space, where the main axis runs from
## (0, 0) to (1, 0) and the second axis from (0, 0) to (0, 1).
static func unit_to_gradient(paint: Dictionary) -> Transform2D:
	var h := get_handles(paint)
	var x := h[1] - h[0]
	var y := h[2] - h[0]
	if paint.get("type", LINEAR) == LINEAR:
		# The width axis of a linear gradient does not change how it looks.
		y = Vector2(-x.y, x.x)
	var basis := Transform2D(x, y, h[0])
	if absf(basis.determinant()) < 1e-9:
		return Transform2D(Vector2(1e6, 0), Vector2(0, 1e6), Vector2.ZERO).affine_inverse()
	return basis.affine_inverse()


## Position (0..1, unclamped) along the gradient for a gradient-space point.
static func gradient_t(type: String, g: Vector2) -> float:
	match type:
		RADIAL:
			return g.length()
		DIAMOND:
			return absf(g.x) + absf(g.y)
		ANGULAR:
			return fposmod(atan2(g.y, g.x), TAU) / TAU
	return g.x


static func make_gradient(paint: Dictionary) -> Gradient:
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for s in paint.get("stops", []):
		offsets.append(float(s["position"]))
		colors.append(Color(to_color(s["color"]), float(s["opacity"])))
	if offsets.is_empty():
		offsets = PackedFloat32Array([0.0, 1.0])
		colors = PackedColorArray([Color.BLACK, Color(0, 0, 0, 0)])
	g.offsets = offsets
	g.colors = colors
	return g


## Colour of a stop list at t (clamped), without the paint's own opacity.
static func sample_stops(stops: Array, t: float) -> Color:
	if stops.is_empty():
		return Color.BLACK
	t = clampf(t, 0.0, 1.0)
	var first: Dictionary = stops[0]
	if t <= float(first["position"]):
		return Color(to_color(first["color"]), float(first["opacity"]))
	for i in range(1, stops.size()):
		var b: Dictionary = stops[i]
		if t <= float(b["position"]):
			var a: Dictionary = stops[i - 1]
			var span := float(b["position"]) - float(a["position"])
			var f := 0.0 if span <= 0.0 else (t - float(a["position"])) / span
			var ca := Color(to_color(a["color"]), float(a["opacity"]))
			var cb := Color(to_color(b["color"]), float(b["opacity"]))
			return ca.lerp(cb, f)
	var last: Dictionary = stops[stops.size() - 1]
	return Color(to_color(last["color"]), float(last["opacity"]))


## Colour of `paint` at a point of the layer's unit square, including the
## paint's opacity.
static func sample(paint: Dictionary, unit_point: Vector2) -> Color:
	var c: Color
	if paint.get("type", SOLID) == IMAGE:
		c = Color(0.85, 0.85, 0.85)
	elif paint.get("type", SOLID) == SOLID:
		c = get_color(paint)
	else:
		var g := unit_to_gradient(paint) * unit_point
		c = sample_stops(paint.get("stops", []), gradient_t(paint["type"], g))
	c.a *= float(paint.get("opacity", 1.0))
	return c


## Inserts a stop at t with the colour the gradient already has there and
## returns its index in the sorted list.
static func add_stop(paint: Dictionary, t: float) -> int:
	var stops: Array = paint["stops"]
	var c := sample_stops(stops, t)
	var stop := {"position": clampf(t, 0.0, 1.0), "color": c.to_html(false), "opacity": c.a}
	stops.append(stop)
	sort_stops(stops)
	return stops.find(stop)
