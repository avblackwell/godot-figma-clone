class_name DesignExporter
extends RefCounted
## Turns layers into PNG, JPG and SVG files.
##
## Every export goes through SVG: layers are written as SVG elements, and
## bitmaps are rasterized from that SVG with Godot's built-in SVG renderer.
## That keeps PNG and SVG output identical, needs no GPU (so it works in the
## headless tests), and means a new layer type only has to describe itself in
## SVG once, in node_to_svg(), and say how far it reaches in render_bounds().
## A closed shape that provides DesignNode.get_outline() is already covered by
## the generic path fallback.
##
## An export setting is a dictionary: {"scale": "2x", "suffix": "@2x",
## "format": "PNG"}. Scale is "<n>x" (multiplier), "<n>w" (fixed width in
## pixels) or "<n>h" (fixed height in pixels).

const FORMAT_PNG := "PNG"
const FORMAT_JPG := "JPG"
const FORMAT_SVG := "SVG"
const FORMATS := [FORMAT_PNG, FORMAT_JPG, FORMAT_SVG]
const SCALE_PRESETS := ["0.5x", "0.75x", "1x", "1.5x", "2x", "3x", "4x", "512w", "512h"]
const MIN_SCALE := 0.01
const MAX_SCALE := 32.0
## Largest bitmap side Godot's Image supports.
const MAX_PIXELS := 16384
const JPG_QUALITY := 0.92
const PAGE_NAME := "Page 1"
const INVALID_FILE_CHARS := ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]


# --- Settings ---------------------------------------------------------------

static func make_setting(scale := "1x", suffix := "", format := FORMAT_PNG) -> Dictionary:
	return {"scale": normalize_scale(scale), "suffix": suffix, "format": normalize_format(format)}


## Cleans a list of settings read from a file or the clipboard.
static func normalize_settings(raw: Variant) -> Array:
	var out := []
	if not (raw is Array):
		return out
	for item in raw:
		if item is Dictionary:
			out.append(make_setting(str(item.get("scale", "1x")), str(item.get("suffix", "")), str(item.get("format", FORMAT_PNG))))
	return out


## The setting the "+" button adds after `existing`: the first one is 1x PNG,
## each next one goes up a whole step (2x, 3x…) with a matching suffix.
static func next_setting(existing: Array) -> Dictionary:
	if existing.is_empty():
		return make_setting()
	var last: Dictionary = existing[existing.size() - 1]
	var parsed := parse_scale(last["scale"])
	var n := 2
	if parsed["mode"] == "x":
		n = maxi(1, floori(parsed["value"])) + 1
	return make_setting("%dx" % n, "@%dx" % n, last["format"])


## {"mode": "x" | "w" | "h", "value": float}, or {} if `text` is not a scale.
static func parse_scale(text: String) -> Dictionary:
	var t := text.strip_edges().to_lower().replace(" ", "")
	var mode := "x"
	if t.ends_with("x") or t.ends_with("w") or t.ends_with("h"):
		mode = t.right(1)
		t = t.left(-1)
	if not t.is_valid_float():
		return {}
	var v := t.to_float()
	if v <= 0.0:
		return {}
	if mode == "x":
		v = clampf(v, MIN_SCALE, MAX_SCALE)
	else:
		v = clampf(roundf(v), 1.0, MAX_PIXELS)
	return {"mode": mode, "value": v}


## "2" → "2x", "512W" → "512w"; anything unreadable becomes "1x".
static func normalize_scale(text: String) -> String:
	var p := parse_scale(text)
	if p.is_empty():
		return "1x"
	return "%s%s" % [_num(p["value"]), p["mode"]]


static func normalize_format(text: String) -> String:
	var f := text.strip_edges().to_upper()
	if f == "JPEG":
		f = FORMAT_JPG
	return f if FORMATS.has(f) else FORMAT_PNG


static func extension(format: String) -> String:
	return normalize_format(format).to_lower()


## The multiplier a setting applies to content of `content_size`.
static func scale_factor(scale: String, content_size: Vector2) -> float:
	var p := parse_scale(scale)
	if p.is_empty():
		return 1.0
	match p["mode"]:
		"w":
			return p["value"] / content_size.x if content_size.x > 0.0 else 1.0
		"h":
			return p["value"] / content_size.y if content_size.y > 0.0 else 1.0
	return p["value"]


static func sanitize_file_name(name: String) -> String:
	var out := name.strip_edges()
	for c in INVALID_FILE_CHARS:
		out = out.replace(c, "_")
	return out if out != "" else "Untitled"


# --- Targets ----------------------------------------------------------------

## One thing to export: a single layer or the whole page, with its settings.
## {"id", "name", "nodes", "bounds", "background", "settings"}; the page's id
## is "".
static func layer_target(node: DesignNode, settings: Array = []) -> Dictionary:
	return {
		"id": node.id,
		"name": node.name if node.name != "" else DesignNode.type_label(node.type),
		"nodes": [node],
		"bounds": render_bounds(node),
		"background": Color(0, 0, 0, 0),
		"settings": settings if not settings.is_empty() else node.export_settings,
	}


static func page_target(document: DesignDocument, settings: Array = []) -> Dictionary:
	var nodes := document.nodes.filter(func(n): return n.visible)
	return {
		"id": "",
		"name": PAGE_NAME,
		"nodes": nodes,
		"bounds": content_bounds(nodes),
		"background": document.background,
		"settings": settings if not settings.is_empty() else document.export_settings,
	}


## The area a layer paints, including strokes, in document coordinates.
static func render_bounds(node: DesignNode) -> Rect2:
	var half := node.stroke_width * 0.5 if node.stroke.a > 0.0 and node.stroke_width > 0.0 else 0.0
	match node.type:
		DesignNode.TYPE_LINE:
			var a := node.position
			var b := node.get_end()
			var dir := (b - a).normalized()
			var n := Vector2(-dir.y, dir.x) * half if dir != Vector2.ZERO else Vector2.ZERO
			var r := Rect2(a + n, Vector2.ZERO).expand(a - n).expand(b + n).expand(b - n)
			return r
		DesignNode.TYPE_RECT, DesignNode.TYPE_ELLIPSE:
			return node.get_bounds().grow(half)
	var pts := node.get_outline()
	if pts.is_empty():
		return node.get_bounds().grow(half)
	var out := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		out = out.expand(p)
	return out.grow(half)


static func content_bounds(nodes: Array) -> Rect2:
	var has_any := false
	var out := Rect2()
	for node in nodes:
		var r := render_bounds(node)
		out = r if not has_any else out.merge(r)
		has_any = true
	return out


## Files for `targets`: [{"file_name", "format", "data": PackedByteArray}].
## File names are made unique by adding " 2", " 3"… before the extension.
static func build_files(targets: Array) -> Array:
	var files := []
	var used := {}
	for target in targets:
		for setting in target["settings"]:
			var format: String = normalize_format(setting.get("format", FORMAT_PNG))
			var base := sanitize_file_name(str(target["name"]) + str(setting.get("suffix", "")))
			var file_name := "%s.%s" % [base, extension(format)]
			var n := 2
			while used.has(file_name.to_lower()):
				file_name = "%s %d.%s" % [base, n, extension(format)]
				n += 1
			used[file_name.to_lower()] = true
			files.append({"file_name": file_name, "format": format, "data": render(target, setting)})
	return files


static func render(target: Dictionary, setting: Dictionary) -> PackedByteArray:
	var bounds: Rect2 = target["bounds"]
	var scale := scale_factor(str(setting.get("scale", "1x")), bounds.size)
	var format := normalize_format(str(setting.get("format", FORMAT_PNG)))
	if format == FORMAT_SVG:
		return to_svg(target["nodes"], bounds, scale, target["background"]).to_utf8_buffer()
	var background: Color = target["background"]
	if format == FORMAT_JPG and background.a < 1.0:
		# JPG has no transparency; composite onto white like other tools do.
		background = Color.WHITE.blend(background)
	var img := render_image(target["nodes"], bounds, scale, background)
	if img == null:
		return PackedByteArray()
	return img.save_jpg_to_buffer(JPG_QUALITY) if format == FORMAT_JPG else img.save_png_to_buffer()


# --- Raster -----------------------------------------------------------------

## Pixel size of `bounds` at `scale` (at least 1x1, at most MAX_PIXELS).
static func pixel_size(bounds: Rect2, scale: float) -> Vector2i:
	var s := bounds.size * scale
	return Vector2i(clampi(ceili(s.x - 0.001), 1, MAX_PIXELS), clampi(ceili(s.y - 0.001), 1, MAX_PIXELS))


static func render_image(nodes: Array, bounds: Rect2, scale: float, background := Color(0, 0, 0, 0)) -> Image:
	if bounds.size.x * scale > MAX_PIXELS or bounds.size.y * scale > MAX_PIXELS:
		scale = minf(MAX_PIXELS / maxf(bounds.size.x, 0.001), MAX_PIXELS / maxf(bounds.size.y, 0.001))
	var px := pixel_size(bounds, scale)
	# The view box covers exactly the pixel grid so the scale stays uniform.
	var view := Rect2(bounds.position, Vector2(px) / scale)
	var svg := _svg_document(nodes, view, Vector2(px), background)
	var img := Image.new()
	if img.load_svg_from_string(svg, 1.0) != OK:
		push_error("Could not rasterize export")
		return null
	if img.get_size() != px:
		img.resize(px.x, px.y, Image.INTERPOLATE_BILINEAR)
	return img


# --- SVG --------------------------------------------------------------------

## A standalone SVG file. Coordinates are relative to the top-left of `bounds`.
static func to_svg(nodes: Array, bounds: Rect2, scale := 1.0, background := Color(0, 0, 0, 0)) -> String:
	return _svg_document(nodes, bounds, bounds.size * scale, background)


static func _svg_document(nodes: Array, view: Rect2, out_size: Vector2, background: Color) -> String:
	var lines := PackedStringArray()
	lines.append('<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s" fill="none">' % [
		_num(out_size.x), _num(out_size.y), _num(view.size.x), _num(view.size.y)])
	if background.a > 0.0:
		lines.append('<rect width="%s" height="%s" fill="%s"%s/>' % [
			_num(view.size.x), _num(view.size.y), _hex(background), _opacity_attr("fill-opacity", background.a)])
	for node in nodes:
		var el := node_to_svg(node, view.position)
		if el != "":
			lines.append(el)
	lines.append("</svg>")
	return "\n".join(lines) + "\n"


## One layer as an SVG element, with `origin` moved to (0, 0). Add a branch
## here for each new layer type that is not a plain closed outline.
static func node_to_svg(node: DesignNode, origin := Vector2.ZERO) -> String:
	var paint := _paint_attrs(node)
	match node.type:
		DesignNode.TYPE_LINE:
			if node.stroke.a <= 0.0 or node.stroke_width <= 0.0:
				return ""
			var a := node.position - origin
			var b := node.get_end() - origin
			return '<line x1="%s" y1="%s" x2="%s" y2="%s"%s/>' % [_num(a.x), _num(a.y), _num(b.x), _num(b.y), _paint_attrs(node, false)]
		DesignNode.TYPE_RECT:
			var r := node.get_bounds()
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return ""
			var radius := minf(node.corner_radius, minf(r.size.x, r.size.y) * 0.5)
			var rx := ' rx="%s"' % _num(radius) if radius > 0.0 else ""
			return '<rect x="%s" y="%s" width="%s" height="%s"%s%s/>' % [
				_num(r.position.x - origin.x), _num(r.position.y - origin.y), _num(r.size.x), _num(r.size.y), rx, paint]
		DesignNode.TYPE_ELLIPSE:
			var r := node.get_bounds()
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return ""
			var c := r.get_center() - origin
			return '<ellipse cx="%s" cy="%s" rx="%s" ry="%s"%s/>' % [
				_num(c.x), _num(c.y), _num(r.size.x * 0.5), _num(r.size.y * 0.5), paint]
	# Any other closed shape: its outline as a path.
	var pts := node.get_outline()
	if pts.size() < 3:
		return ""
	var d := PackedStringArray()
	for i in pts.size():
		var p := pts[i] - origin
		d.append("%s%s %s" % ["M" if i == 0 else "L", _num(p.x), _num(p.y)])
	return '<path d="%sZ"%s/>' % [" ".join(d), paint]


static func _paint_attrs(node: DesignNode, with_fill := true) -> String:
	var out := ""
	if with_fill and node.fill.a > 0.0:
		out += ' fill="%s"%s' % [_hex(node.fill), _opacity_attr("fill-opacity", node.fill.a)]
	if node.stroke.a > 0.0 and node.stroke_width > 0.0:
		out += ' stroke="%s"%s stroke-width="%s"' % [_hex(node.stroke), _opacity_attr("stroke-opacity", node.stroke.a), _num(node.stroke_width)]
	out += _opacity_attr("opacity", node.opacity)
	return out


static func _opacity_attr(attr: String, value: float) -> String:
	return ' %s="%s"' % [attr, _num(value)] if value < 0.9995 else ""


static func _hex(c: Color) -> String:
	return "#" + c.to_html(false).to_upper()


## Short number text: at most 3 decimals, no trailing zeros, no "-0".
static func _num(v: float) -> String:
	var r := snappedf(v, 0.001)
	if is_zero_approx(r):
		return "0"
	var text := String.num(r, 3)
	if text.contains("."):
		text = text.rstrip("0").rstrip(".")
	return text
