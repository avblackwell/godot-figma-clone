class_name DevInspect
extends RefCounted
## What Dev Mode shows about a layer: its box relative to its frame, colours,
## typography, the styles and variables it uses, and CSS for it.
##
## Everything here only reads the document. Values bound to a variable come
## out of the CSS as `var(--variable-name, value)`, so the code keeps the
## token as well as the value, the way design handoff tools write it.

const UNIT_PX := "px"
const UNIT_REM := "rem"
const REM_BASE := 16.0

const COLOR_HEX := "hex"
const COLOR_RGB := "rgb"
const COLOR_HSL := "hsl"
const COLOR_FORMATS := [COLOR_HEX, COLOR_RGB, COLOR_HSL]
const COLOR_FORMAT_LABELS := {COLOR_HEX: "Hex", COLOR_RGB: "RGB", COLOR_HSL: "HSL"}


# --- Numbers and colours ----------------------------------------------------

## A number with at most two decimals and no trailing zeros.
static func num(v: float) -> String:
	var r := snappedf(v, 0.01)
	if is_zero_approx(r):
		return "0"
	if is_equal_approx(r, roundf(r)):
		return str(int(roundf(r)))
	var s := "%.2f" % r
	return s.rstrip("0").rstrip(".")


## A length in the chosen unit, as in "12px" or "0.75rem".
static func length(v: float, unit := UNIT_PX) -> String:
	if unit == UNIT_REM:
		return num(v / REM_BASE) + "rem"
	return num(v) + "px"


static func hex(c: Color) -> String:
	return "#" + c.to_html(false).to_upper()


## A colour as CSS: hex when opaque, rgba() when see-through.
static func color_css(c: Color) -> String:
	if c.a >= 0.999:
		return hex(c)
	return "rgba(%d, %d, %d, %s)" % [c.r8, c.g8, c.b8, num(c.a)]


## A colour in one of COLOR_FORMATS, for the Colors section.
static func format_color(c: Color, fmt := COLOR_HEX) -> String:
	match fmt:
		COLOR_RGB:
			if c.a >= 0.999:
				return "rgb(%d, %d, %d)" % [c.r8, c.g8, c.b8]
			return "rgba(%d, %d, %d, %s)" % [c.r8, c.g8, c.b8, num(c.a)]
		COLOR_HSL:
			var h := roundi(c.h * 360.0) % 360
			var l := (maxf(c.r, maxf(c.g, c.b)) + minf(c.r, minf(c.g, c.b))) * 0.5
			var d := maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))
			var s := 0.0 if is_zero_approx(d) else d / (1.0 - absf(2.0 * l - 1.0))
			var body := "%d, %d%%, %d%%" % [h, roundi(s * 100.0), roundi(l * 100.0)]
			if c.a >= 0.999:
				return "hsl(%s)" % body
			return "hsla(%s, %s)" % [body, num(c.a)]
	var out := hex(c)
	if c.a < 0.999:
		out += " · %d%%" % roundi(c.a * 100.0)
	return out


## "Brand/Primary blue" -> "brand-primary-blue".
static func css_name(full_name: String) -> String:
	var out := ""
	var dash := false
	for ch in full_name.to_lower():
		var ok := (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9")
		if ok:
			if dash and out != "":
				out += "-"
			out += ch
			dash = false
		else:
			dash = true
	return out if out != "" else "variable"


static func _var_wrap(doc: DesignDocument, variable_id: String, fallback: String) -> String:
	var v := doc.library.get_variable(variable_id)
	if v.is_empty():
		return fallback
	return "var(--%s, %s)" % [css_name(str(v["name"])), fallback]


## A layer's own length property, through its variable if one is bound.
static func _bound_len(doc: DesignDocument, node: DesignNode, key: String, value: float, unit: String) -> String:
	var text := length(value, unit)
	if node.bound_variables.has(key):
		return _var_wrap(doc, str(node.bound_variables[key]), text)
	return text


# --- Geometry ---------------------------------------------------------------

## The layer's unturned box with its position measured from the frame (or
## section) it sits in, or from the page.
static func relative_rect(doc: DesignDocument, node: DesignNode) -> Rect2:
	var r := node.get_rect()
	if node.type == DesignNode.TYPE_LINE:
		r = Rect2(node.position, Vector2(node.size.length(), 0))
	var frame := doc.get_parent_frame(node.id)
	if frame:
		r.position -= frame.get_rect().position
	return r


## Padding, gap and stroke for the box model diagram.
static func box_model(doc: DesignDocument, node: DesignNode) -> Dictionary:
	var r := relative_rect(doc, node)
	var auto := node.has_auto_layout()
	var stroke := node.stroke_width if node.has_visible_stroke() else 0.0
	return {
		"left": r.position.x,
		"top": r.position.y,
		"width": r.size.x,
		"height": r.size.y,
		"border": stroke,
		"padding": [node.padding_top, node.padding_right, node.padding_bottom, node.padding_left] if auto else [0.0, 0.0, 0.0, 0.0],
		"gap": (-1.0 if node.layout_gap_auto else node.layout_gap) if auto else 0.0,
		"auto_layout": auto,
	}


# --- Colours used -----------------------------------------------------------

## One entry per visible paint of the layer's fills and strokes:
## {"role": "Fill" | "Stroke", "type", "color", "label", "style", "variable",
## "stops"}. Gradients carry their stops; `color` is their first stop.
static func colors(doc: DesignDocument, node: DesignNode) -> Array:
	var out := []
	for role in ["Fill", "Stroke"]:
		var stack: Array = node.fills if role == "Fill" else node.strokes
		if role == "Fill" and not node.has_fill() and node.is_container() and not node.is_frame():
			continue
		var style_id: String = node.fill_style_id if role == "Fill" else node.stroke_style_id
		var style_name := ""
		if style_id != "" and doc.library.has_style(style_id):
			style_name = str(doc.library.get_style(style_id)["name"])
		for i in range(stack.size() - 1, -1, -1):
			var p: Dictionary = stack[i]
			if not Paint.is_visible(p):
				continue
			var entry := {"role": role, "type": str(p.get("type", Paint.SOLID)), "style": style_name, "variable": "", "stops": []}
			var opacity := float(p.get("opacity", 1.0))
			if Paint.is_gradient(p):
				for s in p.get("stops", []):
					entry["stops"].append({"position": float(s.get("position", 0.0)), "color": Color(Paint.to_color(s.get("color", "000000")), float(s.get("opacity", 1.0)) * opacity)})
				entry["color"] = entry["stops"][0]["color"] if not entry["stops"].is_empty() else Color.BLACK
				entry["label"] = "%s gradient" % Paint.TYPE_LABELS[entry["type"]]
			elif Paint.is_image(p):
				entry["color"] = Color.WHITE
				entry["label"] = "Image"
			else:
				entry["color"] = Color(Paint.get_color(p), opacity)
				entry["label"] = hex(entry["color"])
				var vid := str(p.get("variable", ""))
				if vid != "" and doc.library.has_variable(vid):
					entry["variable"] = str(doc.library.get_variable(vid)["name"])
			out.append(entry)
	return out


# --- Typography -------------------------------------------------------------

## Line height in px for a text layer (auto uses the font's own spacing).
static func line_height_px(node: DesignNode) -> float:
	match node.line_height_unit:
		DesignNode.LINE_HEIGHT_PX:
			return node.line_height
		DesignNode.LINE_HEIGHT_PERCENT:
			return node.font_size * node.line_height / 100.0
	var font := FontLibrary.get_font(node.font_family, node.font_weight, node.font_italic)
	if font:
		return snappedf(font.get_height(maxi(1, roundi(node.font_size))) * node.font_size / maxf(1.0, roundf(node.font_size)), 0.01)
	return node.font_size * 1.2


## Rows for the Typography section: [[label, value], ...].
static func typography(doc: DesignDocument, node: DesignNode) -> Array:
	if node.type != DesignNode.TYPE_TEXT:
		return []
	var rows := []
	if node.text_style_id != "" and doc.library.has_style(node.text_style_id):
		rows.append(["Text style", str(doc.library.get_style(node.text_style_id)["name"])])
	rows.append(["Font", node.font_family])
	rows.append(["Weight", "%s (%d)" % [FontLibrary.style_name(node.font_weight, node.font_italic), node.font_weight]])
	rows.append(["Size", num(node.font_size) + "px"])
	var lh := num(line_height_px(node)) + "px"
	if node.line_height_unit == DesignNode.LINE_HEIGHT_AUTO:
		lh += " (Auto)"
	elif node.line_height_unit == DesignNode.LINE_HEIGHT_PERCENT:
		lh += " (%s%%)" % num(node.line_height)
	rows.append(["Line height", lh])
	rows.append(["Letter spacing", num(node.letter_spacing) + "%" if not is_zero_approx(node.letter_spacing) else "0"])
	rows.append(["Align", node.text_align.capitalize()])
	if node.text_decoration != TextStyles.DECORATION_NONE:
		rows.append(["Decoration", node.text_decoration.capitalize()])
	if node.text_case != TextStyles.CASE_ORIGINAL:
		rows.append(["Case", node.text_case.capitalize()])
	var lists := node.text_style_values("list_type").filter(func(v): return v != TextStyles.LIST_NONE)
	if not lists.is_empty():
		var kinds := PackedStringArray()
		for v in lists:
			kinds.append("Numbered" if v == TextStyles.LIST_NUMBER else "Bulleted")
		var levels := node.text_style_values("list_level")
		var deepest := 0
		for v in levels:
			deepest = maxi(deepest, int(v))
		rows.append(["List", ", ".join(kinds) + (" (%d levels)" % (deepest + 1) if deepest > 0 else "")])
	var range_styles := PackedStringArray()
	for v in node.text_style_values("text_style_id"):
		var sid := str(v)
		if sid != "" and sid != node.text_style_id and doc.library.has_style(sid):
			range_styles.append(str(doc.library.get_style(sid)["name"]))
	if not range_styles.is_empty():
		rows.append(["Range styles", ", ".join(range_styles)])
	if node.has_mixed_styles():
		rows.append(["Mixed", "%d styled ranges" % node.style_runs.size()])
	return rows


# --- Styles and variables ---------------------------------------------------

## The styles the layer uses: [{"kind", "name", "role"}].
static func used_styles(doc: DesignDocument, node: DesignNode) -> Array:
	var out := []
	var roles := {"fill_style_id": "Fill", "stroke_style_id": "Stroke", "text_style_id": "Text", "effect_style_id": "Effect", "grid_style_id": "Grid"}
	for key in DesignLibrary.STYLE_KEYS:
		var id := str(node.get(key))
		if id == "" or not doc.library.has_style(id):
			continue
		var style := doc.library.get_style(id)
		out.append({"kind": str(style["kind"]), "name": str(style["name"]), "role": roles[key], "id": id})
	if node.type == DesignNode.TYPE_TEXT:
		# Text styles used by ranges of the text.
		for v in node.text_style_values("text_style_id"):
			var sid := str(v)
			if sid == "" or not doc.library.has_style(sid) or out.any(func(e): return e["id"] == sid):
				continue
			var style := doc.library.get_style(sid)
			out.append({"kind": str(style["kind"]), "name": str(style["name"]), "role": "Text", "id": sid})
	return out


## The variables the layer uses, with the value it sees:
## [{"name", "collection", "property", "value", "type"}].
static func used_variables(doc: DesignDocument, node: DesignNode) -> Array:
	var out := []
	var add := func(vid: String, prop: String) -> void:
		var v := doc.library.get_variable(vid)
		if v.is_empty():
			return
		var coll := doc.library.get_collection(str(v["collection"]))
		var value: Variant = doc.resolve_for(node, vid)
		out.append({
			"name": str(v["name"]),
			"collection": str(coll.get("name", "")),
			"property": prop,
			"type": str(v["type"]),
			"value": value_text(str(v["type"]), value),
		})
	var keys := node.bound_variables.keys()
	keys.sort()
	for key in keys:
		add.call(str(node.bound_variables[key]), str(key).capitalize())
	for role in ["Fill", "Stroke"]:
		for p in (node.fills if role == "Fill" else node.strokes):
			var vid := str(p.get("variable", ""))
			if vid != "":
				add.call(vid, role)
	return out


static func value_text(type: String, value: Variant) -> String:
	if value == null:
		return "—"
	match type:
		DesignLibrary.TYPE_COLOR:
			return color_css(DesignLibrary.to_color(value))
		DesignLibrary.TYPE_NUMBER:
			return num(float(value))
		DesignLibrary.TYPE_BOOLEAN:
			return "true" if bool(value) else "false"
	return str(value)


# --- CSS --------------------------------------------------------------------

static func _paint_css(doc: DesignDocument, node: DesignNode, p: Dictionary, as_layer: bool) -> String:
	var opacity := float(p.get("opacity", 1.0))
	var type := str(p.get("type", Paint.SOLID))
	if type == Paint.SOLID:
		var c := color_css(Color(Paint.get_color(p), opacity))
		var vid := str(p.get("variable", ""))
		if vid != "":
			c = _var_wrap(doc, vid, c)
		# Only the bottom background layer may be a plain colour.
		return "linear-gradient(0deg, %s, %s)" % [c, c] if as_layer else c
	if type == Paint.IMAGE:
		var size := {ImagePaint.MODE_FIT: "contain", ImagePaint.MODE_TILE: "auto", ImagePaint.MODE_FILL: "cover", ImagePaint.MODE_CROP: "cover"}
		var name := DesignExporter.sanitize_file_name(node.name).to_lower().replace(" ", "-")
		var repeat := "repeat" if str(p.get("mode", "")) == ImagePaint.MODE_TILE else "no-repeat"
		return "url(%s.png) center / %s %s" % [name if name != "" else "image", size.get(str(p.get("mode", "")), "cover"), repeat]
	var box := node.get_rect().size
	box = Vector2(maxf(box.x, 0.001), maxf(box.y, 0.001))
	var h := Paint.get_handles(p)
	var p0 := h[0] * box
	var p1 := h[1] * box
	var dir := p1 - p0
	var stops: Array = p.get("stops", [])
	var stop_color := func(s: Dictionary) -> String:
		return color_css(Color(Paint.to_color(s.get("color", "000000")), float(s.get("opacity", 1.0)) * opacity))
	var parts := PackedStringArray()
	match type:
		Paint.LINEAR:
			var angle := rad_to_deg(atan2(dir.x, -dir.y))
			var u := Vector2(sin(deg_to_rad(angle)), -cos(deg_to_rad(angle)))
			var span := absf(box.x * u.x) + absf(box.y * u.y)
			var center := box * 0.5
			for s in stops:
				var at := p0 + dir * float(s.get("position", 0.0))
				var t := (at - center).dot(u) / maxf(span, 0.001) + 0.5
				parts.append("%s %s%%" % [stop_color.call(s), num(t * 100.0)])
			return "linear-gradient(%sdeg, %s)" % [num(fposmod(angle, 360.0)), ", ".join(parts)]
		Paint.ANGULAR:
			var from := rad_to_deg(atan2(dir.x, -dir.y))
			for s in stops:
				parts.append("%s %sdeg" % [stop_color.call(s), num(float(s.get("position", 0.0)) * 360.0)])
			return "conic-gradient(from %sdeg at %s%% %s%%, %s)" % [num(fposmod(from, 360.0)), num(h[0].x * 100.0), num(h[0].y * 100.0), ", ".join(parts)]
		_:
			# Radial, and diamond drawn as the nearest radial gradient.
			var r1 := dir.length()
			var r2 := ((h[2] - h[0]) * box).length() if h.size() > 2 else r1
			for s in stops:
				parts.append("%s %s%%" % [stop_color.call(s), num(float(s.get("position", 0.0)) * 100.0)])
			return "radial-gradient(%spx %spx at %s%% %s%%, %s)" % [num(r1), num(r2), num(h[0].x * 100.0), num(h[0].y * 100.0), ", ".join(parts)]


static func _visible(stack: Array) -> Array:
	return stack.filter(func(p): return Paint.is_visible(p))


static func _align_css(v: String) -> String:
	match v:
		DesignNode.LAYOUT_CENTER:
			return "center"
		DesignNode.LAYOUT_END:
			return "flex-end"
	return "flex-start"


## CSS for one layer. `opts`: "unit" (UNIT_PX or UNIT_REM).
static func css(doc: DesignDocument, node: DesignNode, opts := {}) -> String:
	var unit: String = opts.get("unit", UNIT_PX)
	var L := func(v: float) -> String: return length(v, unit)
	var lines := PackedStringArray()
	lines.append("/* %s */" % node.name.replace("*/", "* /"))
	lines.append("")
	var parent := doc.get_parent(node)
	var in_flow := doc.is_in_flow(node)
	var r := relative_rect(doc, node)
	var is_text := node.type == DesignNode.TYPE_TEXT

	# Box.
	if not in_flow:
		lines.append("position: %s;" % ("absolute" if parent else "relative"))
	lines.append("width: %s;" % _bound_len(doc, node, "width", r.size.x, unit))
	lines.append("height: %s;" % _bound_len(doc, node, "height", r.size.y, unit))
	for pair in [["min_width", "min-width"], ["max_width", "max-width"], ["min_height", "min-height"], ["max_height", "max-height"]]:
		if float(node.get(pair[0])) >= 0.0:
			lines.append("%s: %s;" % [pair[1], _bound_len(doc, node, pair[0], float(node.get(pair[0])), unit)])
	if not in_flow and parent:
		lines.append("left: %s;" % L.call(r.position.x))
		lines.append("top: %s;" % L.call(r.position.y))

	# Auto layout.
	if node.has_auto_layout():
		lines.append("")
		lines.append("/* Auto layout */")
		lines.append("display: flex;")
		var horizontal := node.is_horizontal_layout()
		lines.append("flex-direction: %s;" % ("row" if horizontal else "column"))
		if node.layout_wrap:
			lines.append("flex-wrap: wrap;")
		var main := node.layout_align_x if horizontal else node.layout_align_y
		var cross := node.layout_align_y if horizontal else node.layout_align_x
		lines.append("justify-content: %s;" % ("space-between" if node.layout_gap_auto else _align_css(main)))
		lines.append("align-items: %s;" % ("baseline" if horizontal and node.layout_align_baseline else _align_css(cross)))
		if node.layout_wrap and node.layout_counter_gap_auto:
			lines.append("align-content: space-between;")
		var pads := [["padding_top", node.padding_top], ["padding_right", node.padding_right], ["padding_bottom", node.padding_bottom], ["padding_left", node.padding_left]]
		var pad_text := PackedStringArray()
		for pd in pads:
			pad_text.append(_bound_len(doc, node, pd[0], pd[1], unit))
		if pad_text[0] == pad_text[2] and pad_text[1] == pad_text[3]:
			pad_text = PackedStringArray([pad_text[0]]) if pad_text[0] == pad_text[1] else PackedStringArray([pad_text[0], pad_text[1]])
		lines.append("padding: %s;" % " ".join(pad_text))
		if not node.layout_gap_auto:
			lines.append("gap: %s;" % _bound_len(doc, node, "layout_gap", node.layout_gap, unit))
		if node.layout_wrap and not node.layout_counter_gap_auto:
			lines.append("row-gap: %s;" % _bound_len(doc, node, "layout_counter_gap", node.layout_counter_gap, unit) if horizontal else "column-gap: %s;" % _bound_len(doc, node, "layout_counter_gap", node.layout_counter_gap, unit))

	# Paint.
	var visual := PackedStringArray()
	var fills := _visible(node.fills)
	if is_text and node.uses_text_paints():
		# Gradient, image or stacked fills: painted as a background clipped
		# to the glyphs.
		var layers := PackedStringArray()
		for i in range(fills.size() - 1, -1, -1):
			layers.append(_paint_css(doc, node, fills[i], i > 0))
		visual.append("background: %s;" % ", ".join(layers))
		visual.append("background-clip: text;")
		visual.append("-webkit-background-clip: text;")
		visual.append("color: transparent;")
	elif is_text:
		var top: Variant = null
		for i in range(fills.size() - 1, -1, -1):
			if fills[i].get("type", Paint.SOLID) == Paint.SOLID:
				top = fills[i]
				break
		if top != null:
			visual.append("color: %s;" % _paint_css(doc, node, top, false))
	elif not fills.is_empty() and node.type != DesignNode.TYPE_LINE and not node.is_group() and not node.is_slice():
		var layers := PackedStringArray()
		for i in range(fills.size() - 1, -1, -1):
			layers.append(_paint_css(doc, node, fills[i], i > 0))
		visual.append("background: %s;" % ", ".join(layers))
	var strokes := _visible(node.strokes)
	if not strokes.is_empty() and not is_text:
		var top_stroke: Dictionary = strokes[strokes.size() - 1]
		var sc := color_css(Paint.first_color(top_stroke) if Paint.is_gradient(top_stroke) else Color(Paint.get_color(top_stroke), float(top_stroke.get("opacity", 1.0))))
		if str(top_stroke.get("variable", "")) != "":
			sc = _var_wrap(doc, str(top_stroke["variable"]), sc)
		var w := _bound_len(doc, node, "stroke_width", node.stroke_width, unit)
		if node.type == DesignNode.TYPE_LINE:
			visual.append("border: %s solid %s;" % [w, sc])
		else:
			match node.stroke_align:
				Paint.STROKE_INSIDE:
					visual.append("border: %s solid %s;" % [w, sc])
					visual.append("box-sizing: border-box;")
				Paint.STROKE_OUTSIDE:
					visual.append("outline: %s solid %s;" % [w, sc])
				_:
					visual.append("outline: %s solid %s;" % [w, sc])
					visual.append("outline-offset: -%s;" % L.call(node.stroke_width * 0.5))
	if node.corner_radius > 0.0 and node.type in [DesignNode.TYPE_RECT, DesignNode.TYPE_FRAME]:
		visual.append("border-radius: %s;" % _bound_len(doc, node, "corner_radius", node.corner_radius, unit))
	elif node.type == DesignNode.TYPE_ELLIPSE:
		visual.append("border-radius: 50%;")

	# Effects.
	var shadows := PackedStringArray()
	for e in DesignEffect.active(node.effects):
		var et := str(e.get("type", ""))
		if DesignEffect.is_shadow(et):
			var off := DesignEffect.offset_of(e)
			var parts := [L.call(off.x), L.call(off.y), L.call(float(e.get("blur", 0.0)))]
			if not is_text:
				parts.append(L.call(float(e.get("spread", 0.0))))
			var s := " ".join(parts) + " " + color_css(DesignEffect.color_of(e))
			if et == DesignEffect.INNER_SHADOW:
				if is_text:
					continue
				s = "inset " + s
			shadows.append(s)
		elif et == DesignEffect.LAYER_BLUR:
			visual.append("filter: blur(%s);" % L.call(float(e.get("blur", 0.0)) * 0.5))
		elif et == DesignEffect.BACKGROUND_BLUR:
			visual.append("backdrop-filter: blur(%s);" % L.call(float(e.get("blur", 0.0)) * 0.5))
	if not shadows.is_empty():
		visual.append("%s: %s;" % ["text-shadow" if is_text else "box-shadow", ", ".join(shadows)])
	if node.opacity < 0.999:
		var op := num(node.opacity)
		if node.bound_variables.has("opacity"):
			op = _var_wrap(doc, str(node.bound_variables["opacity"]), op)
		visual.append("opacity: %s;" % op)
	var degrees := node.get_rotation_degrees()
	if not is_zero_approx(degrees) or node.flip_x or node.flip_y:
		var tf := PackedStringArray()
		if not is_zero_approx(degrees):
			tf.append("rotate(%sdeg)" % num(-degrees))
		if node.flip_x:
			tf.append("scaleX(-1)")
		if node.flip_y:
			tf.append("scaleY(-1)")
		visual.append("transform: %s;" % " ".join(tf))
	if node.blend_mode != Paint.BLEND_NORMAL and node.blend_mode != Paint.BLEND_PASS_THROUGH:
		visual.append("mix-blend-mode: %s;" % node.blend_mode.replace("_", "-"))

	# Typography.
	if is_text:
		lines.append("")
		lines.append("font-family: '%s';" % node.font_family)
		lines.append("font-style: %s;" % ("italic" if node.font_italic else "normal"))
		lines.append("font-weight: %d;" % node.font_weight)
		lines.append("font-size: %s;" % _bound_len(doc, node, "font_size", node.font_size, unit))
		var lh := "line-height: %s;" % L.call(line_height_px(node))
		if node.line_height_unit == DesignNode.LINE_HEIGHT_PERCENT:
			lh += " /* %s%% */" % num(node.line_height)
		lines.append(lh)
		if not is_zero_approx(node.letter_spacing):
			lines.append("letter-spacing: %sem;" % num(node.letter_spacing / 100.0))
		if node.text_align != DesignNode.ALIGN_LEFT:
			lines.append("text-align: %s;" % node.text_align)
		match node.text_case:
			TextStyles.CASE_UPPER:
				lines.append("text-transform: uppercase;")
			TextStyles.CASE_LOWER:
				lines.append("text-transform: lowercase;")
			TextStyles.CASE_TITLE:
				lines.append("text-transform: capitalize;")
		match node.text_decoration:
			TextStyles.DECORATION_UNDERLINE:
				lines.append("text-decoration-line: underline;")
			TextStyles.DECORATION_STRIKETHROUGH:
				lines.append("text-decoration-line: line-through;")
		if node.text_align_vertical != DesignNode.ALIGN_TOP:
			lines.append("display: flex;")
			lines.append("align-items: %s;" % ("center" if node.text_align_vertical == DesignNode.ALIGN_CENTER else "flex-end"))

	if not visual.is_empty():
		lines.append("")
		lines.append_array(visual)

	# Place inside an auto layout parent.
	if in_flow:
		lines.append("")
		lines.append("/* Inside auto layout */")
		lines.append("flex: none;")
		lines.append("order: %d;" % doc.get_flow_children(parent).find(node))
		var horizontal := parent.is_horizontal_layout()
		var main_fill := node.get_sizing(horizontal) == DesignNode.SIZING_FILL
		var cross_fill := node.get_sizing(not horizontal) == DesignNode.SIZING_FILL
		if cross_fill:
			lines.append("align-self: stretch;")
		lines.append("flex-grow: %d;" % (1 if main_fill else 0))
	return "\n".join(lines)
