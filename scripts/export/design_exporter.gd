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
## Layer effects are written by EffectSvg with plain blur filters and masks.
##
## An export setting is a dictionary: {"scale": "2x", "suffix": "@2x",
## "format": "PNG"}. Scale is "<n>x" (multiplier), "<n>w" (fixed width in
## pixels) or "<n>h" (fixed height in pixels).

const FORMAT_PNG := "PNG"
const FORMAT_JPG := "JPG"
const FORMAT_SVG := "SVG"
const FORMATS := [FORMAT_PNG, FORMAT_JPG, FORMAT_SVG]
## Key of the glyph path painted with a text layer's fill stack.
const STACK_KEY := "stack"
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

## One thing to export: a layer with everything inside it, or a whole page.
## {"id", "document", "name", "roots", "child_map", "bounds", "background",
## "settings"}:
## `roots` are drawn back to front with their descendants from `child_map`
## (parent id -> children, as DesignDocument.get_child_map() returns). The
## page's id is "".
static func layer_target(document: DesignDocument, node: DesignNode, settings: Array = []) -> Dictionary:
	var child_map := document.get_child_map()
	if node.is_slice():
		return slice_target(document, node, settings)
	return {
		"id": node.id,
		"document": document,
		"name": node.name if node.name != "" else DesignNode.type_label(node.type),
		"roots": [node],
		"child_map": child_map,
		"bounds": render_bounds(node, child_map),
		"background": Color(0, 0, 0, 0),
		"settings": settings if not settings.is_empty() else node.export_settings,
	}


## A slice exports everything on its page that shows inside its box (with a
## transparent background), whatever container the slice sits in.
static func slice_target(document: DesignDocument, node: DesignNode, settings: Array = []) -> Dictionary:
	var child_map := document.get_child_map()
	return {
		"id": node.id,
		"document": document,
		"name": node.name if node.name != "" else DesignNode.type_label(node.type),
		"roots": child_map[""],
		"child_map": child_map,
		"bounds": node.get_bounds(),
		"background": Color(0, 0, 0, 0),
		"settings": settings if not settings.is_empty() else node.export_settings,
	}


static func page_target(document: DesignDocument, settings: Array = []) -> Dictionary:
	var child_map := document.get_child_map()
	var roots: Array = child_map[""]
	var page_name := document.current_page.name if document.current_page else PAGE_NAME
	return {
		"id": "",
		"document": document,
		"name": page_name if page_name != "" else PAGE_NAME,
		"roots": roots,
		"child_map": child_map,
		"bounds": content_bounds(roots, child_map),
		"background": document.background,
		"settings": settings if not settings.is_empty() else document.export_settings,
	}


## The area a layer paints, including strokes, effects and (for groups and
## frames that do not clip) its children, in document coordinates.
static func render_bounds(node: DesignNode, child_map := {}) -> Rect2:
	var own := _paint_bounds(node, child_map)
	if DesignEffect.active(node.effects).is_empty():
		return own
	var turn := node.get_transform() if node.has_own_rotation() else Transform2D.IDENTITY
	return DesignEffect.visual_bounds(node.effects, own, turn)


static func _paint_bounds(node: DesignNode, child_map := {}) -> Rect2:
	var half := node.stroke_width * 0.5 if node.has_visible_stroke() else 0.0
	# Inside strokes stay within the shape and outside ones reach a full
	# stroke weight beyond it (lines and open paths are always centred).
	var closed := node.type != DesignNode.TYPE_LINE and not (node.is_vector() and not node.path_closed)
	if closed and node.stroke_align == Paint.STROKE_INSIDE:
		half = 0.0
	elif closed and node.stroke_align == Paint.STROKE_OUTSIDE:
		half *= 2.0
	match node.type:
		DesignNode.TYPE_GROUP:
			var kids := content_bounds(child_map.get(node.id, []), child_map)
			return kids if kids.has_area() else node.get_bounds()
		DesignNode.TYPE_SLICE:
			return node.get_bounds()
		DesignNode.TYPE_FRAME, DesignNode.TYPE_SECTION:
			var own := node.get_bounds().grow(half)
			if node.clip_content and node.is_frame():
				return own
			var kids := content_bounds(child_map.get(node.id, []), child_map)
			return own.merge(kids) if kids.has_area() else own
		DesignNode.TYPE_LINE:
			var a := node.position
			var b := node.get_end()
			var dir := (b - a).normalized()
			var n := Vector2(-dir.y, dir.x) * half if dir != Vector2.ZERO else Vector2.ZERO
			var r := Rect2(a + n, Vector2.ZERO).expand(a - n).expand(b + n).expand(b - n)
			if node.start_cap != DesignNode.CAP_NONE or node.end_cap != DesignNode.CAP_NONE:
				var geo := node.get_line_geometry()
				for shape in geo["strokes"] + geo["fills"] + [geo["shaft"]]:
					for p in shape:
						r = r.expand(p - Vector2(half, half)).expand(p + Vector2(half, half))
			return r
		DesignNode.TYPE_RECT, DesignNode.TYPE_ELLIPSE, DesignNode.TYPE_TEXT, DesignNode.TYPE_BOOLEAN:
			return node.get_bounds().grow(half)
		DesignNode.TYPE_VECTOR when node.has_subpaths():
			return node.get_bounds().grow(half)
	var pts := node.get_outline()
	if pts.is_empty():
		return node.get_bounds().grow(half)
	var out := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		out = out.expand(p)
	return out.grow(half)


## Union of the render bounds of the visible layers in `nodes` (siblings).
## Masked layers reach only as far as their mask, and slices paint nothing.
static func content_bounds(nodes: Array, child_map := {}) -> Rect2:
	var has_any := false
	var out := Rect2()
	var masks := DesignDocument.mask_map(nodes)
	for node in nodes:
		if not node.visible or node.is_slice() or masks.has(node.id):
			continue
		var r := render_bounds(node, child_map)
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
		return to_svg(target, scale).to_utf8_buffer()
	var background: Color = target["background"]
	if format == FORMAT_JPG and background.a < 1.0:
		# JPG has no transparency; composite onto white like other tools do.
		background = Color.WHITE.blend(background)
	var img := render_image(target, scale, background)
	if img == null:
		return PackedByteArray()
	return img.save_jpg_to_buffer(JPG_QUALITY) if format == FORMAT_JPG else img.save_png_to_buffer()


# --- Raster -----------------------------------------------------------------

## Pixel size of `bounds` at `scale` (at least 1x1, at most MAX_PIXELS).
static func pixel_size(bounds: Rect2, scale: float) -> Vector2i:
	var s := bounds.size * scale
	return Vector2i(clampi(ceili(s.x - 0.001), 1, MAX_PIXELS), clampi(ceili(s.y - 0.001), 1, MAX_PIXELS))


## Rasterizes a target. `background` replaces the target's own background.
static func render_image(target: Dictionary, scale: float, background := Color(0, 0, 0, 0)) -> Image:
	var bounds: Rect2 = target["bounds"]
	if bounds.size.x * scale > MAX_PIXELS or bounds.size.y * scale > MAX_PIXELS:
		scale = minf(MAX_PIXELS / maxf(bounds.size.x, 0.001), MAX_PIXELS / maxf(bounds.size.y, 0.001))
	var px := pixel_size(bounds, scale)
	# The view box covers exactly the pixel grid so the scale stays uniform.
	var view := Rect2(bounds.position, Vector2(px) / scale)
	var svg := _svg_document(target, view, Vector2(px), background)
	var img := Image.new()
	if img.load_svg_from_string(svg, 1.0) != OK:
		push_error("Could not rasterize export")
		return null
	if img.get_size() != px:
		img.resize(px.x, px.y, Image.INTERPOLATE_BILINEAR)
	return img


# --- SVG --------------------------------------------------------------------

## A standalone SVG file for `target`, `scale` times its size in pixels.
static func to_svg(target: Dictionary, scale := 1.0) -> String:
	var bounds: Rect2 = target["bounds"]
	return _svg_document(target, bounds, bounds.size * scale, target["background"])


static func _svg_document(target: Dictionary, view: Rect2, out_size: Vector2, background: Color) -> String:
	var lines := PackedStringArray()
	lines.append('<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s" fill="none">' % [
		_num(out_size.x), _num(out_size.y), _num(view.size.x), _num(view.size.y)])
	if background.a > 0.0:
		lines.append('<rect width="%s" height="%s" fill="%s"%s/>' % [
			_num(view.size.x), _num(view.size.y), _hex(background), _opacity_attr("fill-opacity", background.a)])
	# Layers are written in document coordinates inside one translation.
	var shifted := not view.position.is_zero_approx()
	if shifted:
		lines.append('<g transform="translate(%s %s)">' % [_num(-view.position.x), _num(-view.position.y)])
	var ctx := {"clip": 0, "document": target.get("document"), "images": {}, "scale": out_size.x / maxf(view.size.x, 0.001),
		"roots": target["roots"], "child_map": target["child_map"], "background": background}
	var roots: Array = target["roots"]
	if roots.size() == 1:
		# A layer exported on its own is drawn as it is, even a mask.
		_emit_tree(roots[0], target["child_map"], lines, ctx)
	else:
		emit_children(roots, target["child_map"], lines, ctx)
	if shifted:
		lines.append("</g>")
	lines.append("</svg>")
	return "\n".join(lines) + "\n"


## Writes a layer and its children. Groups become <g>, frames draw their fill,
## then their (optionally clipped) children, then their stroke on top.
static func _emit_tree(node: DesignNode, child_map: Dictionary, out: PackedStringArray, ctx: Dictionary) -> void:
	if not node.visible or ctx.get("stopped", false):
		return
	# A background blur repaints what lies under its layer: stop there.
	if ctx.get("stop_id", "") == node.id:
		ctx["stopped"] = true
		return
	# The layer's blend mode covers its effects too.
	var blend := PaintSvg.blend_style(node.blend_mode)
	if blend != "":
		out.append("<g%s>" % blend)
	var effects := DesignEffect.active(node.effects)
	if not effects.is_empty():
		EffectSvg.write(node, effects, out, ctx, func(lines: PackedStringArray, c: Dictionary): _emit_tree_content(node, child_map, lines, c))
	else:
		_emit_tree_content(node, child_map, out, ctx)
	if blend != "":
		out.append("</g>")


## Writes a layer and its children, without effects.
static func _emit_tree_content(node: DesignNode, child_map: Dictionary, out: PackedStringArray, ctx: Dictionary) -> void:
	# A boolean group is written as its result; its children only shape it.
	if not node.is_container() or node.is_boolean():
		var el := node_to_svg(node, ctx)
		if el != "":
			out.append(el)
		return
	var wrap := node.opacity < 0.9995
	if wrap:
		out.append('<g%s>' % _opacity_attr("opacity", node.opacity))
	var painted := node.is_frame() or node.is_section()
	if painted:
		var fill := _shape_svg(node, ctx, true, false, false)
		if fill != "":
			out.append(fill)
	var kids: Array = DesignDocument.stacking_order(node, child_map.get(node.id, []))
	var clipped := node.is_frame() and node.clip_content and not kids.is_empty()
	if clipped:
		var clip_id := _next_id(ctx, "clip")
		out.append('<clipPath id="%s">%s%s/></clipPath>' % [clip_id, _geometry(node), _transform_attr(node)])
		out.append('<g clip-path="url(#%s)">' % clip_id)
	emit_children(kids, child_map, out, ctx)
	if clipped:
		out.append("</g>")
	if painted and not ctx.get("stopped", false):
		var stroke := _shape_svg(node, ctx, false, true, false)
		if stroke != "":
			out.append(stroke)
	if wrap:
		out.append("</g>")


## Writes one container's children, back to front. A mask is not drawn:
## it becomes an SVG <mask> that the layers above it (up to the next mask)
## are wrapped in. Rasterizing reads masks by luminance, so alpha masks are
## written in white with their own opacity, which gives the same result
## under either reading.
static func emit_children(kids: Array, child_map: Dictionary, out: PackedStringArray, ctx: Dictionary) -> void:
	var masks := DesignDocument.mask_map(kids)
	var open_mask := ""
	for child: DesignNode in kids:
		if child.is_mask:
			if open_mask != "":
				out.append("</g>")
				open_mask = ""
			continue
		if masks.has(child.id) and child.visible:
			var mask: DesignNode = masks[child.id]
			if open_mask != mask.id:
				if open_mask != "":
					out.append("</g>")
				out.append('<g mask="url(#%s)">' % _mask_svg(mask, child_map, out, ctx))
				open_mask = mask.id
		elif open_mask != "":
			out.append("</g>")
			open_mask = ""
		_emit_tree(child, child_map, out, ctx)
	if open_mask != "":
		out.append("</g>")


## Writes the <mask> element for a mask layer and returns its id.
static func _mask_svg(mask: DesignNode, child_map: Dictionary, out: PackedStringArray, ctx: Dictionary) -> String:
	var id := _next_id(ctx, "mask")
	var region := render_bounds(mask, child_map).grow(1.0)
	var kind := "luminance" if mask.mask_type == DesignNode.MASK_LUMINANCE else "alpha"
	var inner := PackedStringArray()
	if mask.mask_type == DesignNode.MASK_VECTOR and not mask.is_group():
		var geom := _geometry(mask, ctx)
		if mask.type == DesignNode.TYPE_TEXT or geom == "":
			var b := mask.get_bounds()
			geom = '<rect x="%s" y="%s" width="%s" height="%s"' % [_num(b.position.x), _num(b.position.y), _num(b.size.x), _num(b.size.y)]
		inner.append(geom + ' fill="#FFFFFF"' + _opacity_attr("opacity", mask.opacity) + _transform_attr(mask) + "/>")
	else:
		var source := mask
		var map := child_map
		if kind == "alpha":
			var white := _whitened(mask, child_map)
			source = white[0]
			map = white[1]
		# The mask's own effects and blend mode shape it too.
		var plain := source.is_mask
		source.is_mask = false
		_emit_tree(source, map, inner, ctx)
		source.is_mask = plain
	out.append('<mask id="%s" mask-type="%s" maskUnits="userSpaceOnUse" x="%s" y="%s" width="%s" height="%s">%s</mask>' % [
		id, kind, _num(region.position.x), _num(region.position.y), _num(region.size.x), _num(region.size.y), "\n".join(inner)])
	return id


## A copy of `node` (and, for containers, its descendants, in a new child
## map) with every paint turned white, keeping each paint's opacity, so a
## luminance reading of it equals an alpha reading of the original.
static func _whitened(node: DesignNode, child_map: Dictionary) -> Array:
	var copy := DesignNode.from_dict(node.to_dict())
	copy.fills = copy.fills.map(_white_paint)
	copy.strokes = copy.strokes.map(_white_paint)
	if copy.type == DesignNode.TYPE_TEXT:
		var runs := []
		for run in copy.style_runs:
			var r: Dictionary = run.duplicate(true) if run is Dictionary else run
			if r is Dictionary and r.has("fill"):
				var c := Color.from_string(str(r["fill"]), Color.WHITE)
				r["fill"] = Color(1, 1, 1, c.a).to_html(true)
			runs.append(r)
		copy.style_runs = runs
	var map := {}
	if node.is_container():
		var kids := []
		for child in child_map.get(node.id, []):
			var w := _whitened(child, child_map)
			kids.append(w[0])
			map.merge(w[1])
		map[node.id] = kids
	return [copy, map]


static func _white_paint(paint: Dictionary) -> Dictionary:
	var p := paint.duplicate(true)
	match str(p.get("type", Paint.SOLID)):
		Paint.SOLID:
			p["color"] = "ffffff"
		Paint.IMAGE:
			# The image's own transparency is not kept: it counts as solid.
			p = Paint.solid(Color.WHITE, float(paint.get("opacity", 1.0)))
			p["visible"] = paint.get("visible", true)
		_:
			for stop in p.get("stops", []):
				stop["color"] = "ffffff"
	p["blend"] = Paint.BLEND_NORMAL
	return p


## One layer (without children) as SVG in document coordinates. A new layer
## type that is a closed shape is covered by _geometry()'s outline fallback;
## add a branch here (and in _geometry() or render_bounds()) for anything
## else.
static func node_to_svg(node: DesignNode, ctx := {}) -> String:
	match node.type:
		DesignNode.TYPE_LINE:
			return _line_svg(node, ctx)
		DesignNode.TYPE_TEXT:
			return _text_svg(node, ctx)
		DesignNode.TYPE_GROUP, DesignNode.TYPE_SLICE:
			return ""
	return _shape_svg(node, ctx, true, true, true)


## A closed shape with its fills (bottom to top) and strokes. Opacity is
## left out for frames, whose opacity wraps their children too. A shape with
## one solid fill and one centred solid stroke is a single element.
static func _shape_svg(node: DesignNode, ctx: Dictionary, with_fill: bool, with_stroke: bool, with_opacity: bool) -> String:
	var geom := _geometry(node, ctx)
	if geom == "":
		return ""
	var fills := node.fills.filter(func(p): return Paint.is_visible(p) and float(p.get("opacity", 1.0)) > 0.0) if with_fill else []
	var strokes := node.strokes.filter(func(p): return Paint.is_visible(p) and float(p.get("opacity", 1.0)) > 0.0) if with_stroke and node.stroke_width > 0.0 else []
	if fills.is_empty() and strokes.is_empty():
		return ""
	var xf := _transform_attr(node)
	var opacity := _opacity_attr("opacity", node.opacity) if with_opacity else ""
	var open := node.is_vector() and not node.path_closed
	var align := Paint.STROKE_CENTER if open else node.stroke_align
	var simple := fills.size() <= 1 and strokes.size() <= 1 \
		and fills.all(func(p): return p["type"] == Paint.SOLID and not Paint.needs_blending(p.get("blend", Paint.BLEND_NORMAL))) \
		and strokes.all(func(p): return p["type"] == Paint.SOLID and not Paint.needs_blending(p.get("blend", Paint.BLEND_NORMAL))) \
		and (strokes.is_empty() or align == Paint.STROKE_CENTER)
	var u2s := node.get_transform().affine_inverse() * Paint.unit_to_world(node)
	var r := node.get_rect()
	var defs := PackedStringArray()
	if simple:
		var attrs := ""
		if not fills.is_empty():
			attrs += PaintSvg.paint_attrs(fills[0], "fill", u2s, r, ctx, defs)
		if not strokes.is_empty():
			attrs += PaintSvg.paint_attrs(strokes[0], "stroke", u2s, r, ctx, defs) + ' stroke-width="%s"' % _num(node.stroke_width)
		return geom + attrs + opacity + xf + "/>"
	var out := PackedStringArray()
	out.append("<g%s%s>" % [xf, opacity])
	for paint in fills:
		var blend := PaintSvg.blend_style(paint.get("blend", Paint.BLEND_NORMAL))
		if Paint.is_image(paint):
			out.append(_image_fill_svg(node, paint, ctx, geom, blend))
		else:
			out.append(PaintSvg.painted(geom, paint, "fill", u2s, r, ctx, out))
	if not strokes.is_empty():
		var w := node.stroke_width
		var width := w if align == Paint.STROKE_CENTER else w * 2.0
		var close := ""
		# Inside strokes are a double-width stroke clipped to the shape,
		# outside ones a double-width stroke with the shape masked out.
		if align == Paint.STROKE_INSIDE:
			var clip_id := _next_id(ctx, "clip")
			out.append('<clipPath id="%s">%s/></clipPath>' % [clip_id, geom])
			out.append('<g clip-path="url(#%s)">' % clip_id)
			close = "</g>"
		elif align == Paint.STROKE_OUTSIDE:
			var mask_id := _next_id(ctx, "mask")
			var m := r.grow(w * 2.0 + 1.0)
			out.append('<mask id="%s" maskUnits="userSpaceOnUse" x="%s" y="%s" width="%s" height="%s"><rect x="%s" y="%s" width="%s" height="%s" fill="#FFFFFF"/>%s fill="#000000"/></mask>' % [
				mask_id, _num(m.position.x), _num(m.position.y), _num(m.size.x), _num(m.size.y),
				_num(m.position.x), _num(m.position.y), _num(m.size.x), _num(m.size.y), geom])
			out.append('<g mask="url(#%s)">' % mask_id)
			close = "</g>"
		for paint in strokes:
			out.append(PaintSvg.painted(geom + ' fill="none"', paint, "stroke", u2s, r.grow(w), ctx, out, ' stroke-width="%s"' % _num(width)))
		if close != "":
			out.append(close)
	out.append("</g>")
	return "\n".join(out)


## The unrotated shape as an unclosed SVG element (no paint, no transform),
## or "" when it has no area to draw.
static func _geometry(node: DesignNode, ctx := {}) -> String:
	var r := node.get_rect()
	match node.type:
		DesignNode.TYPE_RECT, DesignNode.TYPE_FRAME, DesignNode.TYPE_SECTION:
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return ""
			var radius := minf(node.corner_radius, minf(r.size.x, r.size.y) * 0.5)
			var rx := ' rx="%s"' % _num(radius) if radius > 0.0 else ""
			return '<rect x="%s" y="%s" width="%s" height="%s"%s' % [_num(r.position.x), _num(r.position.y), _num(r.size.x), _num(r.size.y), rx]
		DesignNode.TYPE_ELLIPSE:
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return ""
			var c := r.get_center()
			return '<ellipse cx="%s" cy="%s" rx="%s" ry="%s"' % [_num(c.x), _num(c.y), _num(r.size.x * 0.5), _num(r.size.y * 0.5)]
		DesignNode.TYPE_BOOLEAN:
			var doc: DesignDocument = ctx.get("document")
			if doc == null:
				return ""
			var d := PathBoolean.to_svg_path(doc.get_boolean_result(node)["paths"], _num)
			return '<path d="%s"' % d if d != "" else ""
		DesignNode.TYPE_VECTOR when node.has_subpaths():
			var d := PathBoolean.to_svg_path(node.get_path_set(), _num)
			return '<path d="%s"' % d if d != "" else ""
		DesignNode.TYPE_VECTOR:
			var pts := node.get_path_world_points()
			if pts.size() < 2:
				return ""
			var d := "M%s %s" % [_num(pts[0].x), _num(pts[0].y)]
			for i in PathGeometry.segment_count(pts.size(), node.path_closed):
				var seg := PathGeometry.segment(pts, node.path_in, node.path_out, i)
				var end: Vector2 = seg[3]
				if PathGeometry.is_straight(seg):
					d += " L%s %s" % [_num(end.x), _num(end.y)]
				else:
					d += " C%s %s %s %s %s %s" % [_num(seg[1].x), _num(seg[1].y), _num(seg[2].x), _num(seg[2].y), _num(end.x), _num(end.y)]
			if node.path_closed:
				d += " Z"
			return '<path d="%s" fill-rule="evenodd"' % d
	# Polygons, stars and any other closed shape: the unrotated outline.
	if r.size.x <= 0.0 and r.size.y <= 0.0:
		return ""
	var outline := node.get_local_outline()
	if outline.size() < 3:
		return ""
	var parts := PackedStringArray()
	for i in outline.size():
		parts.append("%s%s %s" % ["M" if i == 0 else "L", _num(outline[i].x), _num(outline[i].y)])
	return '<path d="%sZ"' % " ".join(parts)


## A line with its caps, once per stroke paint: the shaft and open caps
## are stroked, closed caps are filled with the paint.
static func _line_svg(node: DesignNode, ctx: Dictionary) -> String:
	var strokes := node.strokes.filter(func(p): return Paint.is_visible(p) and float(p.get("opacity", 1.0)) > 0.0)
	if strokes.is_empty() or node.stroke_width <= 0.0:
		return ""
	var u2s := Paint.unit_to_world(node)
	var area := render_bounds(node)
	var has_caps := node.start_cap != DesignNode.CAP_NONE or node.end_cap != DesignNode.CAP_NONE
	var width := ' stroke-width="%s"' % _num(node.stroke_width)
	if not has_caps and strokes.size() == 1 and strokes[0]["type"] == Paint.SOLID and not Paint.needs_blending(strokes[0].get("blend", Paint.BLEND_NORMAL)):
		var a := node.position
		var b := node.get_end()
		var paint := PaintSvg.paint_attrs(strokes[0], "stroke", u2s, area, ctx, PackedStringArray())
		return '<line x1="%s" y1="%s" x2="%s" y2="%s"%s%s%s/>' % [_num(a.x), _num(a.y), _num(b.x), _num(b.y), paint, width, _opacity_attr("opacity", node.opacity)]
	var geo := node.get_line_geometry()
	var out := PackedStringArray()
	out.append("<g%s>" % _opacity_attr("opacity", node.opacity))
	var shaft: PackedVector2Array = geo["shaft"]
	for p in strokes:
		out.append(PaintSvg.painted('<line x1="%s" y1="%s" x2="%s" y2="%s"' % [_num(shaft[0].x), _num(shaft[0].y), _num(shaft[1].x), _num(shaft[1].y)], p, "stroke", u2s, area, ctx, out, width))
		for line in geo["strokes"]:
			out.append(PaintSvg.painted('<polyline points="%s"' % _points(line), p, "stroke", u2s, area, ctx, out, width + ' stroke-linejoin="round"'))
		for poly in geo["fills"]:
			out.append(PaintSvg.painted('<polygon points="%s"' % _points(poly), p, "fill", u2s, area, ctx, out))
	out.append("</g>")
	return "\n".join(out)


## An image paint: the image (or a tile pattern) clipped to the shape, laid
## out in the layer's unrotated box (the caller turns it with the layer).
static func _image_fill_svg(node: DesignNode, paint: Dictionary, ctx: Dictionary, geom: String, blend: String) -> String:
	var alpha := clampf(float(paint.get("opacity", 1.0)), 0.0, 1.0)
	var doc: DesignDocument = ctx.get("document")
	var key := str(paint.get("image", ""))
	var href := _image_href(doc, key, ctx, Paint.get_filters(paint))
	if href == "":
		# Missing image: a neutral placeholder, as on the canvas.
		return geom + ' fill="#D9D9D9"%s%s/>' % [_opacity_attr("fill-opacity", alpha), blend]
	var mode := str(paint.get("mode", ImagePaint.MODE_FILL))
	var rotation := int(paint.get("rotation", 0))
	var shown := ImagePaint.image_rect(node.get_rect(), doc.get_image_size(key), mode, rotation, float(paint.get("scale", 1.0)), Paint.get_crop(paint))
	var clip_id := _next_id(ctx, "clip")
	var out := PackedStringArray()
	out.append('<clipPath id="%s">%s/></clipPath>' % [clip_id, geom])
	out.append('<g clip-path="url(#%s)"%s%s>' % [clip_id, _opacity_attr("opacity", alpha), blend])
	var rot := posmod(rotation, 360)
	if mode == ImagePaint.MODE_TILE:
		var pattern_id := _next_id(ctx, "tile")
		out.append('<pattern id="%s" patternUnits="userSpaceOnUse" x="%s" y="%s" width="%s" height="%s">%s</pattern>' % [
			pattern_id, _num(shown.position.x), _num(shown.position.y), _num(shown.size.x), _num(shown.size.y),
			_image_element(href, Rect2(Vector2.ZERO, shown.size), rot)])
		var r := node.get_rect()
		out.append('<rect x="%s" y="%s" width="%s" height="%s" fill="url(#%s)"/>' % [_num(r.position.x), _num(r.position.y), _num(r.size.x), _num(r.size.y), pattern_id])
	else:
		out.append(_image_element(href, shown, rot))
	out.append("</g>")
	return "\n".join(out)


## An <image> that covers `shown` after turning clockwise by `rot` degrees.
static func _image_element(href: String, shown: Rect2, rot: int) -> String:
	var sz := ImagePaint.rotated_size(shown.size, rot)
	var c := shown.get_center()
	var turn := " rotate(%d)" % rot if rot != 0 else ""
	return '<image href="%s" x="%s" y="%s" width="%s" height="%s" preserveAspectRatio="none" transform="translate(%s %s)%s"/>' % [
		href, _num(-sz.x * 0.5), _num(-sz.y * 0.5), _num(sz.x), _num(sz.y), _num(c.x), _num(c.y), turn]


## A data: URL for a stored image (PNG and JPEG as they are, other formats
## converted to PNG), cached per export. Adjustments in `filters` are baked
## into a PNG, since SVG filters cannot match them everywhere. "" if the
## image is missing.
static func _image_href(doc: DesignDocument, key: String, ctx: Dictionary, filters := {}) -> String:
	if doc == null or not doc.has_image(key):
		return ""
	var cache: Dictionary = ctx.get("images", {})
	var cache_key := key + "|" + ImagePaint.filters_key(filters)
	if cache.has(cache_key):
		return cache[cache_key]
	var bytes: PackedByteArray = doc.images[key]
	var mime := ""
	if ImagePaint.has_adjustments(filters):
		var adjusted := doc.get_adjusted_image(key, filters)
		if adjusted == null:
			return ""
		bytes = adjusted.save_png_to_buffer()
		mime = "image/png"
	elif bytes.size() > 4 and bytes[0] == 0x89 and bytes[1] == 0x50:
		mime = "image/png"
	elif bytes.size() > 2 and bytes[0] == 0xFF and bytes[1] == 0xD8:
		mime = "image/jpeg"
	else:
		var img := ImagePaint.decode(bytes)
		if img == null:
			return ""
		bytes = img.save_png_to_buffer()
		mime = "image/png"
	var href := "data:%s;base64,%s" % [mime, Marshalls.raw_to_base64(bytes)]
	cache[cache_key] = href
	ctx["images"] = cache
	return href


static func _next_id(ctx: Dictionary, prefix: String) -> String:
	ctx[prefix] = int(ctx.get(prefix, 0)) + 1
	return "%s%d" % [prefix, ctx[prefix]]


static func _points(pts: PackedVector2Array) -> String:
	var parts := PackedStringArray()
	for p in pts:
		parts.append("%s,%s" % [_num(p.x), _num(p.y)])
	return " ".join(parts)


## Text as glyph outlines, so it looks the same everywhere (including Godot's
## own SVG rasterizer, which does not draw <text>). Glyphs are placed exactly
## where the text layout puts them on the canvas. Each colour used in the
## text becomes one path holding its glyphs, underlines, strike lines and
## list markers. Text painted with its fill stack (gradients, images or
## several fills) puts the characters without a colour of their own into one
## path that every fill paints in turn, as shapes do.
static func _text_svg(node: DesignNode, ctx := {}) -> String:
	if node.text == "":
		return ""
	var layout := node.get_text_layout()
	var ts := TextServerManager.get_primary_interface()
	var stacked := node.uses_text_paints()
	## colour html (or STACK_KEY) -> PackedStringArray of path data, in
	## first-use order.
	var paths := {}
	var path_for := func(st: Dictionary) -> Variant:
		if stacked and not st.get("own_fill", false):
			if not paths.has(STACK_KEY):
				paths[STACK_KEY] = PackedStringArray()
			return paths[STACK_KEY]
		return _color_path(paths, st["color"])
	for line in layout.lines:
		var t: String = line["text"]
		var origin := node.position + Vector2(float(line["x"]), float(line["baseline"]))
		var carets: PackedFloat32Array = line["carets"]
		for span in layout.draw_spans(line):
			var st: Dictionary = layout.styles[span[2]]
			var d: Variant = path_for.call(st)
			if d == null:
				continue
			var a: int = span[0]
			var b: int = span[1]
			if not layout.needs_per_char(line, span[2]):
				_glyph_path(ts, st["font"], t.substr(a, b - a), origin + Vector2(carets[a], 0.0), st["scale"], d)
				continue
			for i in range(a, b):
				var c := t[i]
				if c != " " and c != "\t":
					_glyph_path(ts, st["font"], c, origin + Vector2(carets[i], 0.0), st["scale"], d)
		for deco in line["decorations"]:
			var d: Variant = path_for.call(layout.styles[deco[1]])
			if d != null:
				var r: Rect2 = deco[0]
				r.position += node.position
				d.append("M%s %sH%sV%sH%sZ" % [_num(r.position.x), _num(r.position.y), _num(r.end.x), _num(r.end.y), _num(r.position.x)])
		var marker: Dictionary = line["marker"]
		if not marker.is_empty():
			var st: Dictionary = layout.styles[marker["style"]]
			var d: Variant = path_for.call(st)
			if d != null:
				_glyph_path(ts, st["font"], marker["text"], node.position + Vector2(float(marker["x"]), float(line["baseline"])), st["scale"], d)
	var used := paths.keys().filter(func(c): return not paths[c].is_empty())
	if used.is_empty():
		return ""
	var els := PackedStringArray()
	for html in used:
		if html == STACK_KEY:
			var painted := _text_paints_svg(node, '<path d="%s"' % " ".join(paths[html]), ctx)
			if painted != "":
				els.append(painted)
			continue
		var c := Color.html(html)
		els.append('<path d="%s" fill="%s"%s/>' % [" ".join(paths[html]), _hex(c), _opacity_attr("fill-opacity", c.a)])
	if els.is_empty():
		return ""
	if els.size() == 1 and not used.has(STACK_KEY):
		return els[0].trim_suffix("/>") + "%s%s/>" % [_opacity_attr("opacity", node.opacity), _transform_attr(node)]
	return "<g%s%s>\n%s\n</g>" % [_opacity_attr("opacity", node.opacity), _transform_attr(node), "\n".join(els)]


## Every visible fill of a text layer painting `geom` (an unclosed glyph
## path element), bottom fill first, in the layer's unrotated box.
static func _text_paints_svg(node: DesignNode, geom: String, ctx: Dictionary) -> String:
	var u2s := node.get_transform().affine_inverse() * Paint.unit_to_world(node)
	var r := node.get_rect()
	var out := PackedStringArray()
	for paint in node.fills:
		if not Paint.is_visible(paint) or float(paint.get("opacity", 1.0)) <= 0.0:
			continue
		if Paint.is_image(paint):
			out.append(_image_fill_svg(node, paint, ctx, geom, PaintSvg.blend_style(paint.get("blend", Paint.BLEND_NORMAL))))
		else:
			out.append(PaintSvg.painted(geom, paint, "fill", u2s, r, ctx, out))
	return "\n".join(out)


## The path data list for a colour (null for a transparent one).
static func _color_path(paths: Dictionary, c: Color) -> Variant:
	if c.a <= 0.0:
		return null
	var key := c.to_html(true)
	if not paths.has(key):
		paths[key] = PackedStringArray()
	return paths[key]


## Appends the outlines of `text` shaped with `font` at FontLibrary.REF_SIZE,
## scaled by `k` and placed with its baseline starting at `origin`.
static func _glyph_path(ts: TextServer, font: Font, text: String, origin: Vector2, k: float, d: PackedStringArray) -> void:
	var size := FontLibrary.REF_SIZE
	var shaped := ts.create_shaped_text()
	ts.shaped_text_add_string(shaped, text, font.get_rids(), size)
	var pen := 0.0
	for g in ts.shaped_text_get_glyphs(shaped):
		var font_rid: RID = g["font_rid"]
		if font_rid.is_valid():
			var offset: Vector2 = g["offset"]
			var at: Vector2 = origin + (Vector2(pen, 0.0) + offset) * k
			var contours: Dictionary = ts.font_get_glyph_contours(font_rid, size, g["index"])
			if not contours.is_empty():
				_contours_to_path(contours["points"], contours["contours"], at, k, d)
		pen += float(g["advance"]) * int(g.get("repeat", 1))
	ts.free_rid(shaped)


## Turns TextServer glyph contours (on-curve points, quadratic and cubic
## control points) into SVG path commands.
static func _contours_to_path(points: PackedVector3Array, ends: PackedInt32Array, at: Vector2, k: float, d: PackedStringArray) -> void:
	var start := 0
	for end in ends:
		var pts := []
		var tags := []
		for i in range(start, end + 1):
			pts.append(at + Vector2(points[i].x, points[i].y) * k)
			tags.append(int(points[i].z))
		start = end + 1
		var n := pts.size()
		if n < 2:
			continue
		# Start on an on-curve point (or between two quadratic controls).
		var first := tags.find(TextServer.CONTOUR_CURVE_TAG_ON)
		var begin: Vector2
		if first < 0:
			begin = (pts[0] + pts[1]) * 0.5
			first = 0
		else:
			begin = pts[first]
			first += 1
		var cmd := "M%s %s" % [_num(begin.x), _num(begin.y)]
		var i := 0
		var count := n if tags.find(TextServer.CONTOUR_CURVE_TAG_ON) >= 0 else n
		while i < count:
			var idx := (first + i) % n
			var p: Vector2 = pts[idx]
			match tags[idx]:
				TextServer.CONTOUR_CURVE_TAG_ON:
					cmd += " L%s %s" % [_num(p.x), _num(p.y)]
					i += 1
				TextServer.CONTOUR_CURVE_TAG_OFF_CUBIC:
					var c2: Vector2 = pts[(idx + 1) % n]
					var e: Vector2 = pts[(idx + 2) % n] if i + 2 < count else begin
					cmd += " C%s %s %s %s %s %s" % [_num(p.x), _num(p.y), _num(c2.x), _num(c2.y), _num(e.x), _num(e.y)]
					i += 3
				_:
					var next_i := (idx + 1) % n
					var e: Vector2
					if i + 1 >= count:
						e = begin
					elif tags[next_i] == TextServer.CONTOUR_CURVE_TAG_ON:
						e = pts[next_i]
						i += 1
					else:
						e = (p + pts[next_i]) * 0.5
					cmd += " Q%s %s %s %s" % [_num(p.x), _num(p.y), _num(e.x), _num(e.y)]
					i += 1
		d.append(cmd + " Z")


## The layer's rotation and flips, or "" when it has none.
static func _transform_attr(node: DesignNode) -> String:
	if not node.is_transformed():
		return ""
	var xf := node.get_transform()
	return ' transform="matrix(%s %s %s %s %s %s)"' % [_num(xf.x.x), _num(xf.x.y), _num(xf.y.x), _num(xf.y.y), _num(xf.origin.x), _num(xf.origin.y)]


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
