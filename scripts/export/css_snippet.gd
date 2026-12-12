class_name CssSnippet
extends RefCounted
## Copy as code ▸ CSS: a CSS block describing one layer, in the shape design
## tools hand to developers: a comment with the layer's name, its box
## (absolutely positioned within its parent frame), then its look: fills as
## backgrounds (or the text colour), strokes as borders, corner radius,
## opacity, rotation, shadows and blurs, blend mode and type settings.


static func for_node(document: DesignDocument, node: DesignNode) -> String:
	var lines := PackedStringArray()
	lines.append("/* %s */" % node.name.replace("*/", "* /"))
	lines.append("")
	var parent := document.get_node_by_id(node.parent_id)
	while parent != null and parent.is_group():
		parent = document.get_node_by_id(parent.parent_id)
	var origin := parent.get_rect().position if parent != null else Vector2.ZERO
	var rect := node.get_rect().abs() if node.type != DesignNode.TYPE_LINE else Rect2(node.position, Vector2(node.size.length(), 0))
	lines.append("position: absolute;")
	lines.append("width: %s;" % px(rect.size.x))
	lines.append("height: %s;" % px(rect.size.y))
	lines.append("left: %s;" % px(rect.position.x - origin.x))
	lines.append("top: %s;" % px(rect.position.y - origin.y))
	if node.has_auto_layout():
		lines.append("")
		lines.append("/* Auto layout */")
		lines.append("display: flex;")
		lines.append("flex-direction: %s;" % ("row" if node.layout_mode == DesignNode.LAYOUT_HORIZONTAL else "column"))
		if node.layout_wrap:
			lines.append("flex-wrap: wrap;")
		lines.append("padding: %s %s %s %s;" % [px(node.padding_top), px(node.padding_right), px(node.padding_bottom), px(node.padding_left)])
		if node.layout_gap_auto:
			lines.append("justify-content: space-between;")
		else:
			lines.append("gap: %s;" % px(node.layout_gap))
	lines.append("")
	var is_text := node.type == DesignNode.TYPE_TEXT
	if is_text:
		_text_lines(node, lines)
	var visible_fills := node.fills.filter(func(p): return Paint.is_visible(p))
	if not visible_fills.is_empty() and node.type != DesignNode.TYPE_LINE:
		if is_text:
			lines.append("color: %s;" % color(Paint.first_color(visible_fills[-1]), float(visible_fills[-1].get("opacity", 1.0))))
		else:
			var layers := PackedStringArray()
			for i in range(visible_fills.size() - 1, -1, -1):
				layers.append(_background(visible_fills[i], node, i == visible_fills.size() - 1 and visible_fills.size() == 1))
			lines.append("background: %s;" % ", ".join(layers))
			if visible_fills.any(func(p): return Paint.is_image(p)):
				lines.append("background-size: cover;")
	var visible_strokes := node.strokes.filter(func(p): return Paint.is_visible(p))
	if not visible_strokes.is_empty() and node.stroke_width > 0.0:
		var c := color(Paint.first_color(visible_strokes[-1]), float(visible_strokes[-1].get("opacity", 1.0)))
		if node.type == DesignNode.TYPE_LINE:
			lines.append("border: %s solid %s;" % [px(node.stroke_width), c])
		elif node.stroke_align == Paint.STROKE_OUTSIDE:
			lines.append("outline: %s solid %s;" % [px(node.stroke_width), c])
		else:
			lines.append("border: %s solid %s;" % [px(node.stroke_width), c])
			if node.stroke_align == Paint.STROKE_INSIDE:
				lines.append("box-sizing: border-box;")
	if node.type == DesignNode.TYPE_ELLIPSE:
		lines.append("border-radius: 50%;")
	elif node.corner_radius > 0.0 and node.type in [DesignNode.TYPE_RECT, DesignNode.TYPE_FRAME]:
		lines.append("border-radius: %s;" % px(node.corner_radius))
	var shadows := PackedStringArray()
	for e in DesignEffect.active(node.effects):
		var c := DesignEffect.color_of(e)
		var off := DesignEffect.offset_of(e)
		match e.get("type", ""):
			DesignEffect.DROP_SHADOW, DesignEffect.INNER_SHADOW:
				var inset := "inset " if e["type"] == DesignEffect.INNER_SHADOW else ""
				shadows.append("%s%s %s %s %s %s" % [inset, px(off.x), px(off.y), px(float(e.get("blur", 0.0))), px(float(e.get("spread", 0.0))), color(Color(c.r, c.g, c.b), c.a)])
			DesignEffect.LAYER_BLUR:
				lines.append("filter: blur(%s);" % px(float(e.get("blur", 0.0)) * 0.5))
			DesignEffect.BACKGROUND_BLUR:
				lines.append("backdrop-filter: blur(%s);" % px(float(e.get("blur", 0.0)) * 0.5))
	if not shadows.is_empty():
		lines.append("%s: %s;" % ["text-shadow" if is_text else "box-shadow", ", ".join(shadows)])
	var angle := node.get_rotation_degrees()
	if not is_zero_approx(angle) or node.flip_x or node.flip_y:
		var parts := PackedStringArray()
		if not is_zero_approx(angle):
			parts.append("rotate(%sdeg)" % num(-angle))
		if node.flip_x or node.flip_y:
			parts.append("scale(%s, %s)" % ["-1" if node.flip_x else "1", "-1" if node.flip_y else "1"])
		lines.append("transform: %s;" % " ".join(parts))
	if node.opacity < 1.0:
		lines.append("opacity: %s;" % num(node.opacity))
	if node.blend_mode != Paint.BLEND_NORMAL and node.blend_mode != Paint.BLEND_PASS_THROUGH:
		lines.append("mix-blend-mode: %s;" % PaintSvg.css_blend(node.blend_mode))
	if node.is_frame() and node.clip_content:
		lines.append("overflow: hidden;")
	while lines[-1] == "":
		lines.remove_at(lines.size() - 1)
	return "\n".join(lines)


static func _text_lines(node: DesignNode, lines: PackedStringArray) -> void:
	lines.append("font-family: '%s';" % node.font_family.replace("'", "\\'"))
	lines.append("font-style: %s;" % ("italic" if node.font_italic else "normal"))
	lines.append("font-weight: %d;" % node.font_weight)
	lines.append("font-size: %s;" % px(node.font_size))
	match node.line_height_unit:
		DesignNode.LINE_HEIGHT_PX:
			lines.append("line-height: %s;" % px(node.line_height))
		DesignNode.LINE_HEIGHT_PERCENT:
			lines.append("line-height: %s%%;" % num(node.line_height))
		_:
			lines.append("line-height: normal;")
	if not is_zero_approx(node.letter_spacing):
		lines.append("letter-spacing: %s;" % px(node.letter_spacing))
	lines.append("text-align: %s;" % node.text_align)
	match node.text_decoration:
		TextStyles.DECORATION_UNDERLINE:
			lines.append("text-decoration-line: underline;")
		TextStyles.DECORATION_STRIKETHROUGH:
			lines.append("text-decoration-line: line-through;")
	match node.text_case:
		TextStyles.CASE_UPPER:
			lines.append("text-transform: uppercase;")
		TextStyles.CASE_LOWER:
			lines.append("text-transform: lowercase;")
		TextStyles.CASE_TITLE:
			lines.append("text-transform: capitalize;")
	lines.append("")


## One background layer for a paint.
static func _background(paint: Dictionary, node: DesignNode, only: bool) -> String:
	var opacity := float(paint.get("opacity", 1.0))
	match paint.get("type", Paint.SOLID):
		Paint.SOLID:
			var c := color(Paint.to_color(paint["color"]), opacity)
			return c if only else "linear-gradient(0deg, %s, %s)" % [c, c]
		Paint.IMAGE:
			return "url(image.png)"
		Paint.LINEAR:
			return _linear(paint, node, opacity)
	var size := node.get_rect().abs().size
	var h := Paint.get_handles(paint)
	var center := h[0] * size
	var stops := _stops(paint, opacity, func(t): return t)
	if paint["type"] == Paint.ANGULAR:
		var d := (h[1] - h[0]) * size
		var from := rad_to_deg(atan2(d.x, -d.y))
		return "conic-gradient(from %sdeg at %s %s, %s)" % [num(from), pct(center.x, size.x), pct(center.y, size.y), stops]
	var rx := ((h[1] - h[0]) * size).length()
	var ry := ((h[2] - h[0]) * size).length()
	return "radial-gradient(%s %s at %s %s, %s)" % [px(rx), px(ry), pct(center.x, size.x), pct(center.y, size.y), stops]


## A CSS linear gradient matching the handles: CSS runs its gradient line
## through the box centre and across the whole box, so stops are moved to
## where the handles put them on that line.
static func _linear(paint: Dictionary, node: DesignNode, opacity: float) -> String:
	var size := node.get_rect().abs().size.max(Vector2(0.001, 0.001))
	var h := Paint.get_handles(paint)
	var p0 := h[0] * size
	var p1 := h[1] * size
	var d := p1 - p0
	if d.length() < 1e-6:
		d = Vector2(0, 1)
	var angle := atan2(d.x, -d.y)
	var dir := Vector2(sin(angle), -cos(angle))
	var length := absf(size.x * sin(angle)) + absf(size.y * cos(angle))
	var start := size * 0.5 - dir * length * 0.5
	var map := func(t: float) -> float:
		var p := p0 + (p1 - p0) * t
		return (p - start).dot(dir) / maxf(length, 1e-6)
	return "linear-gradient(%sdeg, %s)" % [num(fposmod(rad_to_deg(angle), 360.0)), _stops(paint, opacity, map)]


static func _stops(paint: Dictionary, opacity: float, map: Callable) -> String:
	var parts := PackedStringArray()
	for stop in paint.get("stops", []):
		var t: float = map.call(float(stop.get("position", 0.0)))
		parts.append("%s %s%%" % [color(Paint.to_color(stop.get("color", "000000")), float(stop.get("opacity", 1.0)) * opacity), num(t * 100.0)])
	return ", ".join(parts)


static func color(c: Color, opacity := 1.0) -> String:
	var a := clampf(c.a * opacity, 0.0, 1.0)
	if a >= 0.999:
		return "#" + c.to_html(false).to_upper()
	return "rgba(%d, %d, %d, %s)" % [roundi(c.r * 255.0), roundi(c.g * 255.0), roundi(c.b * 255.0), num(a)]


static func num(v: float) -> String:
	var r := snappedf(v, 0.01)
	if is_equal_approx(r, roundf(r)):
		return str(int(roundf(r)))
	return String.num(r, 2)


static func px(v: float) -> String:
	return "0px" if is_zero_approx(snappedf(v, 0.01)) else num(v) + "px"


static func pct(v: float, of: float) -> String:
	return num(v / maxf(of, 0.001) * 100.0) + "%"
