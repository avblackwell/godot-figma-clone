class_name EffectSvg
extends RefCounted
## Writes layer effects (shadows and blurs) as SVG for DesignExporter.
##
## Only plain SVG that Godot's own SVG renderer draws is used (Gaussian blur
## filters, masks and transforms), so PNG/JPG exports, which are rasterized
## from the same SVG, match the SVG file. Effects are drawn the way the canvas
## draws them (see EffectsRenderer):
##   - a drop shadow is the layer repainted in the shadow colour, grown or
##     shrunk by its spread, offset and blurred; unless it shows behind
##     transparent areas, the layer's own coverage is masked out of it;
##   - an inner shadow is a shadow-coloured area with a layer-shaped hole,
##     offset and blurred, then masked to the layer;
##   - a layer blur blurs the layer itself;
##   - a background blur blurs a second copy of everything painted before
##     the layer, masked to the layer's shape.
## The shadow colour comes from repainting the layer's SVG: every solid,
## pattern or image paint becomes the shadow colour, keeping each paint's
## opacity, so the shadow follows what is actually drawn. Spread uses the
## layer's own outline (with a stroke to grow or a mask to shrink it) for
## shapes that have one; like other design tools, text, lines and groups
## ignore spread.



## Writes `node` with its effects. `emit_content` writes the layer itself
## (and its children) into the array it is given.
static func write(node: DesignNode, effects: Array, out: PackedStringArray, ctx: Dictionary, emit_content: Callable) -> void:
	var body_lines := PackedStringArray()
	emit_content.call(body_lines, ctx)
	var body := "\n".join(body_lines)
	if body.strip_edges() == "":
		return
	var region := _region(node, effects, ctx)
	var turn := node.get_transform() if node.has_own_rotation() else Transform2D.IDENTITY

	# Under the layer: background blur and drop shadows, bottom row first.
	for i in range(effects.size() - 1, -1, -1):
		var e: Dictionary = effects[i]
		match str(e["type"]):
			DesignEffect.BACKGROUND_BLUR:
				_background_blur(node, e, body, region, out, ctx)
			DesignEffect.DROP_SHADOW:
				_drop_shadow(node, e, body, region, turn, out, ctx)

	var layer_blur := {}
	for i in range(effects.size() - 1, -1, -1):
		if effects[i]["type"] == DesignEffect.LAYER_BLUR:
			layer_blur = effects[i]
			break
	if layer_blur.is_empty():
		out.append(body)
	else:
		var fid := _blur_filter(float(layer_blur["blur"]) * 0.5, region, out, ctx)
		out.append('<g filter="url(#%s)">' % fid)
		out.append(body)
		out.append("</g>")

	for i in range(effects.size() - 1, -1, -1):
		var e: Dictionary = effects[i]
		if e["type"] == DesignEffect.INNER_SHADOW:
			_inner_shadow(node, e, body, region, turn, out, ctx)


## The area effects may paint into, with room for blur falloff.
static func _region(node: DesignNode, effects: Array, ctx: Dictionary) -> Rect2:
	var reach := 0.0
	var offset := 0.0
	for e in effects:
		reach = maxf(reach, float(e["blur"]) * 1.5 + absf(float(e.get("spread", 0.0))))
		offset = maxf(offset, DesignEffect.offset_of(e).length())
	return DesignExporter.render_bounds(node, ctx.get("child_map", {})).grow(reach * 2.0 + offset + 4.0)


static func _rect_attrs(r: Rect2) -> String:
	return 'x="%s" y="%s" width="%s" height="%s"' % [DesignExporter._num(r.position.x), DesignExporter._num(r.position.y), DesignExporter._num(r.size.x), DesignExporter._num(r.size.y)]


static func _blur_filter(sigma: float, region: Rect2, out: PackedStringArray, ctx: Dictionary) -> String:
	var fid := DesignExporter._next_id(ctx, "fx")
	out.append('<filter id="%s" filterUnits="userSpaceOnUse" %s><feGaussianBlur stdDeviation="%s"/></filter>' % [fid, _rect_attrs(region), DesignExporter._num(maxf(sigma, 0.0))])
	return fid


static func _mask(content: String, region: Rect2, out: PackedStringArray, ctx: Dictionary) -> String:
	var mid := DesignExporter._next_id(ctx, "fxmask")
	out.append('<mask id="%s" maskUnits="userSpaceOnUse" %s>%s</mask>' % [mid, _rect_attrs(region), content])
	return mid


## `markup` with every paint replaced by `color` (opaque). With
## `keep_alpha` false, opacity attributes are dropped too, so anything drawn
## counts fully (for masks of the layer's coverage).
static func recolor(markup: String, color: Color, keep_alpha := true) -> String:
	var hex := DesignExporter._hex(color)
	var re := RegEx.new()
	re.compile('(fill|stroke)="(#[0-9A-Fa-f]{3,8}|url\\(#[^)]*\\))"')
	var s := re.sub(markup, '$1="%s"' % hex, true)
	# Images become rectangles of the same placement.
	re.compile('<image href="[^"]*"')
	s = re.sub(s, '<rect fill="%s"' % hex, true)
	if not keep_alpha:
		re.compile(' (fill-opacity|stroke-opacity|opacity)="[^"]*"')
		s = re.sub(s, "", true)
	return s


## A recoloured copy of `markup` whose ids (clip paths, patterns) are renamed
## so they stay unique in the file.
static func _copy(markup: String, color: Color, ctx: Dictionary, keep_alpha := true) -> String:
	var tag := DesignExporter._next_id(ctx, "fxc")
	var re := RegEx.new()
	re.compile('id="([^"]+)"')
	var s := re.sub(markup, 'id="$1-%s"' % tag, true)
	re.compile('url\\(#([^)]+)\\)')
	s = re.sub(s, 'url(#$1-%s)' % tag, true)
	return recolor(s, color, keep_alpha)


## Spread needs an outline: closed shapes and frames have one.
static func _has_outline(node: DesignNode) -> bool:
	if node.type in [DesignNode.TYPE_LINE, DesignNode.TYPE_TEXT, DesignNode.TYPE_GROUP]:
		return false
	return DesignExporter._geometry(node) != ""


## The layer's shape in `color`, grown (spread > 0) or shrunk (spread < 0).
static func _spread_shape(node: DesignNode, spread: float, color: String, region: Rect2, out: PackedStringArray, ctx: Dictionary) -> String:
	var geom := DesignExporter._geometry(node)
	var xf := DesignExporter._transform_attr(node)
	if spread > 0.0:
		return '%s fill="%s" stroke="%s" stroke-width="%s" stroke-linejoin="round"%s/>' % [geom, color, color, DesignExporter._num(spread * 2.0), xf]
	var mid := _mask('%s fill="#FFFFFF"%s/>%s fill="none" stroke="#000000" stroke-width="%s" stroke-linejoin="round"%s/>' % [
		geom, xf, geom, DesignExporter._num(-spread * 2.0), xf], region, out, ctx)
	return '<g mask="url(#%s)">%s fill="%s"%s/></g>' % [mid, geom, color, xf]


static func _drop_shadow(node: DesignNode, e: Dictionary, body: String, region: Rect2, turn: Transform2D, out: PackedStringArray, ctx: Dictionary) -> void:
	var color := DesignEffect.color_of(e)
	var spread := float(e["spread"])
	var shape := ""
	if not is_zero_approx(spread) and _has_outline(node):
		shape = _spread_shape(node, spread, DesignExporter._hex(color), region, out, ctx)
	else:
		shape = _copy(body, color, ctx)
	var offset := turn.basis_xform(DesignEffect.offset_of(e))
	var sigma := float(e["blur"]) * 0.5
	var filter := ""
	if sigma > 0.0:
		filter = ' filter="url(#%s)"' % _blur_filter(sigma, region, out, ctx)
	var knockout := ""
	if not bool(e["show_behind"]):
		var white := '<rect %s fill="#FFFFFF"/>' % _rect_attrs(region)
		knockout = ' mask="url(#%s)"' % _mask(white + _copy(body, Color.BLACK, ctx), region, out, ctx)
	# Opacity goes on its own group: Godot's SVG renderer can drop it when it
	# shares a group with a filter.
	out.append('<g%s><g%s><g%s>' % [knockout, DesignExporter._opacity_attr("opacity", color.a), filter])
	out.append('<g transform="translate(%s %s)">%s</g>' % [DesignExporter._num(offset.x), DesignExporter._num(offset.y), shape])
	out.append("</g></g></g>")


static func _inner_shadow(node: DesignNode, e: Dictionary, body: String, region: Rect2, turn: Transform2D, out: PackedStringArray, ctx: Dictionary) -> void:
	var color := DesignEffect.color_of(e)
	var spread := float(e["spread"])
	var offset := turn.basis_xform(DesignEffect.offset_of(e))
	var sigma := float(e["blur"]) * 0.5
	# The hole is the layer, shrunk by the spread so the shadow grows inwards.
	var hole := ""
	if spread > 0.0 and _has_outline(node):
		var geom := DesignExporter._geometry(node)
		var xf := DesignExporter._transform_attr(node)
		hole = '%s fill="#000000"%s/>%s fill="none" stroke="#FFFFFF" stroke-width="%s" stroke-linejoin="round"%s/>' % [geom, xf, geom, DesignExporter._num(spread * 2.0), xf]
	else:
		hole = _copy(body, Color.BLACK, ctx)
	var big := region.grow(offset.length() + 4.0)
	var inverse := _mask('<rect %s fill="#FFFFFF"/>%s' % [_rect_attrs(big), hole], big, out, ctx)
	var inside := _mask(_copy(body, Color.WHITE, ctx), region, out, ctx)
	var filter := ""
	if sigma > 0.0:
		filter = ' filter="url(#%s)"' % _blur_filter(sigma, region, out, ctx)
	out.append('<g mask="url(#%s)"><g%s><g%s>' % [inside, DesignExporter._opacity_attr("opacity", color.a), filter])
	out.append('<g transform="translate(%s %s)" mask="url(#%s)"><rect %s fill="%s"/></g>' % [
		DesignExporter._num(offset.x), DesignExporter._num(offset.y), inverse, _rect_attrs(big.grow(offset.length())), DesignExporter._hex(color)])
	out.append("</g></g></g>")


## Repaints everything before `node` (as the export draws it), blurred and
## masked to the layer.
static func _background_blur(node: DesignNode, e: Dictionary, body: String, region: Rect2, out: PackedStringArray, ctx: Dictionary) -> void:
	var backdrop := PackedStringArray()
	var background: Color = ctx.get("background", Color(0, 0, 0, 0))
	if background.a > 0.0:
		backdrop.append('<rect %s fill="%s"%s/>' % [_rect_attrs(region), DesignExporter._hex(background), DesignExporter._opacity_attr("fill-opacity", background.a)])
	var sub := ctx.duplicate()
	sub["stop_id"] = node.id
	sub["stopped"] = false
	for root in ctx.get("roots", []):
		DesignExporter._emit_tree(root, ctx.get("child_map", {}), backdrop, sub)
	# Keep ids unique: carry the counters back.
	for key in sub:
		if key != "stop_id" and key != "stopped":
			ctx[key] = sub[key]
	if "\n".join(backdrop).strip_edges() == "":
		return
	var mask := _mask(_copy(body, Color.WHITE, ctx, false), region, out, ctx)
	var fid := _blur_filter(float(e["blur"]) * 0.5, region, out, ctx)
	out.append('<g mask="url(#%s)"><g filter="url(#%s)">' % [mask, fid])
	out.append("\n".join(backdrop))
	out.append("</g></g>")
