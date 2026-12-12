class_name EffectsRenderer
extends Node
## Draws layer effects (shadows and blurs) for a CanvasView.
##
## Blurs need the layer as an image, so each layer with effects gets a small
## chain of SubViewports:
##   1. a proxy CanvasView that draws just that layer (and its children) into
##      a texture, using the canvas's own drawing code, so every layer type
##      gets effects without effect-specific drawing;
##   2. for a background blur, a second proxy that draws everything painted
##      before the layer;
##   3. per effect, shader passes (see effect_pass.gdshader): optional spread,
##      a separable Gaussian blur at a resolution where the blur stays cheap,
##      and a full-resolution composite that colours, offsets and masks it.
## The canvas then draws the finished textures under and over the layer.
##
## Each pass is the parent of the pass before it, so Godot renders the chain
## in order within one frame. Chains are rebuilt only when the layer (or one
## of its children), the zoom or the visible part of a large layer changes;
## panning, and edits to other layers, reuse them. A background blur, which
## shows what is under the layer, is rebuilt after any edit.

const PASS_SHADER := preload("res://shaders/effect_pass.gdshader")
## Blurs are computed at a resolution where the standard deviation is at most
## this many pixels; the result is smooth, so upscaling it is invisible.
const MAX_SIGMA_PX := 12.0
const MAX_TEXTURE := 4096
const MARGIN_PX := 3.0

enum Mode { DIST_ROWS, DIST_COMBINE, BLUR_ALPHA, BLUR_INVERSE, BLUR_COLOR, DROP, INNER, LAYER, BACKGROUND }

var canvas: CanvasView
var _entries := {}
## Counts document changes.
var _version := 0
## Counts changes that can change how any layer looks (a new page or file,
## styles and variables, images that finished loading).
var _global_version := 0
var _used := {}
## True when, in the frame drawn last, a layer too large for one texture
## was rendered only around the content region (see CanvasView.content_view()).
var area_limited := false


func setup(p_canvas: CanvasView) -> void:
	canvas = p_canvas
	var doc := canvas.state.document
	doc.changed.connect(func(): _version += 1)
	for sig: Signal in [doc.reset, doc.library_changed, doc.image_textures_updated, doc.current_page_changed]:
		sig.connect(func(): _global_version += 1)


## A hash of everything that decides how the layers `ids` and their
## children look (their saved properties, in stacking order).
static func content_fingerprint(ids: Array, document: DesignDocument, child_map: Dictionary) -> int:
	var parts := []
	for id in ids:
		_add_fingerprint(document.get_node_by_id(str(id)), child_map, parts)
	return parts.hash()


static func _add_fingerprint(node: DesignNode, child_map: Dictionary, parts: Array) -> void:
	if node == null:
		parts.append(null)
		return
	parts.append(node.to_dict())
	for child in child_map.get(node.id, []):
		_add_fingerprint(child, child_map, parts)


## True when `entry` (made at document change `entry["version"]`) still
## shows the layers `ids` as they are. Records the check, so the hash is only
## worked out once per document change.
func _content_current(entry: Dictionary, ids: Array, child_map: Dictionary, any_change: bool) -> bool:
	if entry["version"] == _version:
		return true
	if any_change or entry.get("global", -1) != _global_version:
		return false
	if content_fingerprint(ids, canvas.state.document, child_map) != entry.get("fingerprint", 0):
		return false
	entry["version"] = _version
	return true


## True if `node` has effects that change how it looks.
func handles(node: DesignNode) -> bool:
	return not node.effects.is_empty() and not DesignEffect.active(node.effects).is_empty()


func begin_frame() -> void:
	_used.clear()
	area_limited = false


## Frees the chains of layers that were not drawn this frame.
func end_frame() -> void:
	for id in _entries.keys():
		if not _used.has(id):
			_free_entry(id)


func clear() -> void:
	for id in _entries.keys():
		_free_entry(id)


## Draws `node` with its effects onto the canvas's current drawing target
## (a CanvasContent surface, or a proxy canvas), whose transform is the
## document transform. `part` "under" draws only what goes below the layer
## (background blur and drop shadows) and "over" only what goes above it
## (inner shadows), so CanvasContent can draw the layer itself in between;
## neither is used for layers with a layer blur.
func draw_layer(node: DesignNode, child_map: Dictionary, alpha: float, clip: PackedVector2Array, part := "all") -> void:
	var effects := DesignEffect.active(node.effects)
	var entry := _prepare(node, child_map, effects)
	if entry.is_empty():
		if part == "all":
			canvas._draw_tree_content(node, child_map, alpha, clip)
		return
	_used[node.id] = true
	var rect: Rect2 = entry["rect"]
	var modulate := Color(1, 1, 1, alpha)
	var outputs: Array = entry["outputs"]
	var has_layer_blur := false
	if part != "over":
		# Background blur and drop shadows go under the layer, bottom row first.
		for i in range(effects.size() - 1, -1, -1):
			var t: String = effects[i]["type"]
			if t == DesignEffect.BACKGROUND_BLUR or t == DesignEffect.DROP_SHADOW:
				_blit(outputs[i], rect, modulate, clip)
			elif t == DesignEffect.LAYER_BLUR:
				has_layer_blur = true
		if part == "under":
			return
		if has_layer_blur:
			for i in range(effects.size() - 1, -1, -1):
				if effects[i]["type"] == DesignEffect.LAYER_BLUR:
					_blit(outputs[i], rect, modulate, clip)
					break
		else:
			canvas._draw_tree_content(node, child_map, alpha, clip)
	for i in range(effects.size() - 1, -1, -1):
		if effects[i]["type"] == DesignEffect.INNER_SHADOW:
			_blit(outputs[i], rect, modulate, clip)


## True when a layer with effects has to be drawn as "under", its contents,
## then "over" (see draw_layer()): it holds text painted with a fill stack,
## which needs a surface of its own, and has no layer blur.
static func needs_split(node: DesignNode, child_map: Dictionary) -> bool:
	if DesignEffect.active(node.effects).any(func(e): return e["type"] == DesignEffect.LAYER_BLUR):
		return false
	return _has_text_paints(node, child_map)


static func _has_text_paints(node: DesignNode, child_map: Dictionary) -> bool:
	if not node.visible:
		return false
	if node.uses_text_paints():
		return true
	for child in child_map.get(node.id, []):
		if _has_text_paints(child, child_map):
			return true
	return false


func _blit(tex: Texture2D, rect: Rect2, modulate: Color, clip: PackedVector2Array) -> void:
	if tex == null:
		return
	if clip.is_empty():
		canvas._ci.draw_texture_rect(tex, rect, false, modulate)
		return
	var box := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	for poly in Geometry2D.intersect_polygons(box, clip):
		if poly.size() < 3 or Geometry2D.is_polygon_clockwise(poly) != Geometry2D.is_polygon_clockwise(box):
			continue
		var uvs := PackedVector2Array()
		for p in poly:
			uvs.append((p - rect.position) / rect.size)
		canvas._ci.draw_colored_polygon(poly, modulate, uvs, tex)


# --- Soft masks ---------------------------------------------------------------

const MASK_SHADER := preload("res://shaders/soft_mask.gdshader")


## True if `mask` fades the layers above it unevenly: an alpha or luminance
## mask whose top visible fill is a gradient or an image. Solid paints fade
## evenly, which CanvasContent draws by clipping.
func handles_mask(mask: DesignNode) -> bool:
	if mask.mask_type == DesignNode.MASK_VECTOR or mask.is_group():
		return false
	for i in range(mask.fills.size() - 1, -1, -1):
		var paint: Dictionary = mask.fills[i]
		if Paint.is_visible(paint):
			return paint.get("type", Paint.SOLID) != Paint.SOLID
	return false


## Draws the layers `ids` (siblings above `mask`) through the mask's own
## pixels: each point keeps as much as the mask's alpha (or luminance) there.
func draw_masked(mask: DesignNode, ids: Array, child_map: Dictionary, alpha: float, clip: PackedVector2Array) -> void:
	var key := "mask:" + mask.id
	var zoom := canvas.zoom
	var view := canvas.content_view()
	var full := DesignExporter.render_bounds(mask, child_map).grow(MARGIN_PX / zoom)
	var needed := full.intersection(view)
	if needed.size.x <= 0.0 or needed.size.y <= 0.0 or ids.is_empty():
		return
	if full.size.x * zoom > MAX_TEXTURE or full.size.y * zoom > MAX_TEXTURE:
		area_limited = true
	_used[key] = true
	var signature := ",".join(ids)
	var entry: Dictionary = _entries.get(key, {})
	if entry.is_empty() or not is_equal_approx(entry["zoom"], zoom) or entry["signature"] != signature \
			or not entry["area"].encloses(needed) or not _content_current(entry, [mask.id] + ids, child_map, false):
		var area := full
		if full.size.x * zoom > MAX_TEXTURE or full.size.y * zoom > MAX_TEXTURE:
			area = full.intersection(view.grow_individual(view.size.x * 0.5, view.size.y * 0.5, view.size.x * 0.5, view.size.y * 0.5))
		var scale := zoom
		var longest := maxf(area.size.x, area.size.y)
		if longest * scale > MAX_TEXTURE:
			scale = MAX_TEXTURE / longest
		var px := Vector2i(maxi(1, ceili(area.size.x * scale)), maxi(1, ceili(area.size.y * scale)))
		area.size = Vector2(px) / scale
		if entry.is_empty():
			entry = _build_mask()
			_entries[key] = entry
		entry["version"] = _version
		entry["global"] = _global_version
		entry["fingerprint"] = content_fingerprint([mask.id] + ids, canvas.state.document, child_map)
		entry["zoom"] = zoom
		entry["signature"] = signature
		entry["area"] = area
		_setup_proxy(entry["content"], {"ids": ids.duplicate()}, area, scale, px)
		_setup_proxy(entry["mask"], {"id": mask.id}, area, scale, px)
		var vp: SubViewport = entry["root"]
		vp.size = px
		entry["rect_node"].size = Vector2(px)
		entry["material"].set_shader_parameter("luminance", mask.mask_type == DesignNode.MASK_LUMINANCE)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_blit(entry["root"].get_texture(), entry["area"], Color(1, 1, 1, alpha), clip)


## A composite viewport over two proxies: the masked layers and the mask.
func _build_mask() -> Dictionary:
	var content := _proxy_viewport()
	var mask := _proxy_viewport()
	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var rect := ColorRect.new()
	var mat := ShaderMaterial.new()
	mat.shader = MASK_SHADER
	mat.set_shader_parameter("content", content.get_texture())
	mat.set_shader_parameter("mask_tex", mask.get_texture())
	rect.material = mat
	vp.add_child(rect)
	# Proxies are children, so they render before the composite.
	vp.add_child(content)
	vp.add_child(mask)
	add_child(vp)
	return {"root": vp, "content": content, "mask": mask, "material": mat, "rect_node": rect}


# --- Chains -----------------------------------------------------------------

## The area a layer and its children paint, before effects.
static func content_bounds(node: DesignNode, child_map: Dictionary) -> Rect2:
	var b := node.get_bounds()
	if node.stroke.a > 0.0 and node.stroke_width > 0.0:
		b = b.grow(node.stroke_width * 0.5)
	if node.type == DesignNode.TYPE_FRAME and node.clip_content:
		return b
	for child in child_map.get(node.id, []):
		if child.visible:
			b = b.merge(content_bounds(child, child_map))
	return b


## Returns the entry for `node`, rebuilding its chain if anything it depends
## on changed, or {} if nothing of it is on screen.
func _prepare(node: DesignNode, child_map: Dictionary, effects: Array) -> Dictionary:
	var content := content_bounds(node, child_map)
	var turn := node.get_transform() if node.has_own_rotation() else Transform2D.IDENTITY
	var full := DesignEffect.visual_bounds(effects, content, turn)
	var max_reach := 0.0
	for e in effects:
		max_reach = maxf(max_reach, float(e["blur"]) * 1.5 + absf(float(e.get("spread", 0.0))))
	# The passes also need room around the unshifted layer: a shadow's offset
	# reads its blurred shape from there.
	full = full.merge(content.grow(max_reach))
	var zoom := canvas.zoom
	var margin := MARGIN_PX / zoom
	full = full.grow(margin)
	var view := canvas.content_view()
	var needed := full.intersection(view)
	if needed.size.x <= 0.0 or needed.size.y <= 0.0:
		return {}
	if full.size.x * zoom > MAX_TEXTURE or full.size.y * zoom > MAX_TEXTURE:
		area_limited = true

	var signature := JSON.stringify(effects)
	var entry: Dictionary = _entries.get(node.id, {})
	var backdrop := effects.any(func(e): return e["type"] == DesignEffect.BACKGROUND_BLUR)
	if not entry.is_empty() and is_equal_approx(entry["zoom"], zoom) and entry["signature"] == signature \
			and entry["area"].encloses(needed) and _content_current(entry, [node.id], child_map, backdrop):
		return entry

	# Render the whole effect area when it fits; otherwise the visible part
	# plus half a view on each side, so small pans reuse it.
	var area := full
	if full.size.x * zoom > MAX_TEXTURE or full.size.y * zoom > MAX_TEXTURE:
		area = full.intersection(view.grow_individual(view.size.x * 0.5, view.size.y * 0.5, view.size.x * 0.5, view.size.y * 0.5).grow(max_reach))
	var scale := zoom
	var longest := maxf(area.size.x, area.size.y)
	if longest * scale > MAX_TEXTURE:
		scale = MAX_TEXTURE / longest
	var px := Vector2i(maxi(1, ceili(area.size.x * scale)), maxi(1, ceili(area.size.y * scale)))
	area.size = Vector2(px) / scale

	var structure := ",".join(effects.map(func(e): return "%s:%s" % [e["type"], absf(float(e.get("spread", 0.0))) > 0.0]))
	if entry.is_empty() or entry["structure"] != structure:
		_free_entry(node.id)
		entry = _build(node.id, effects)
		entry["structure"] = structure
		_entries[node.id] = entry
	entry["version"] = _version
	entry["global"] = _global_version
	entry["fingerprint"] = 0 if backdrop else content_fingerprint([node.id], canvas.state.document, child_map)
	entry["zoom"] = zoom
	entry["signature"] = signature
	entry["area"] = area
	entry["rect"] = area
	_configure(entry, node, effects, area, scale, px)
	return entry


## Builds the SubViewport chain for one layer.
func _build(id: String, effects: Array) -> Dictionary:
	var entry := {"passes": [], "outputs": [], "pass_info": []}
	var chain: Array = [] # innermost first
	var source := _proxy_viewport()
	chain.append(source)
	entry["source"] = source
	var backdrop: SubViewport = null
	if effects.any(func(e): return e["type"] == DesignEffect.BACKGROUND_BLUR):
		backdrop = _proxy_viewport()
		chain.append(backdrop)
	entry["backdrop"] = backdrop
	for e in effects:
		var t: String = e["type"]
		var steps: Array = []
		var has_spread := absf(float(e.get("spread", 0.0))) > 0.0
		match t:
			DesignEffect.DROP_SHADOW, DesignEffect.INNER_SHADOW:
				if has_spread:
					steps.append(["low", Mode.DIST_ROWS, "source", Vector2(1, 0)])
					steps.append(["low", Mode.DIST_COMBINE, "prev", Vector2(0, 1)])
				var blur_mode := Mode.BLUR_INVERSE if t == DesignEffect.INNER_SHADOW else Mode.BLUR_ALPHA
				steps.append(["low", blur_mode, "prev" if has_spread else "source", Vector2(1, 0)])
				steps.append(["low", Mode.BLUR_ALPHA, "prev", Vector2(0, 1)])
				steps.append(["full", Mode.INNER if t == DesignEffect.INNER_SHADOW else Mode.DROP, "prev", Vector2.ZERO])
			DesignEffect.LAYER_BLUR:
				steps.append(["low", Mode.BLUR_COLOR, "source", Vector2(1, 0)])
				steps.append(["low", Mode.BLUR_COLOR, "prev", Vector2(0, 1)])
				steps.append(["full", Mode.LAYER, "prev", Vector2.ZERO])
			DesignEffect.BACKGROUND_BLUR:
				steps.append(["low", Mode.BLUR_COLOR, "backdrop", Vector2(1, 0)])
				steps.append(["low", Mode.BLUR_COLOR, "prev", Vector2(0, 1)])
				steps.append(["full", Mode.BACKGROUND, "prev", Vector2.ZERO])
		var prev: SubViewport = null
		var infos := []
		for step in steps:
			var vp := SubViewport.new()
			vp.transparent_bg = true
			vp.disable_3d = true
			vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			var rect := ColorRect.new()
			var mat := ShaderMaterial.new()
			mat.shader = PASS_SHADER
			mat.set_shader_parameter("mode", step[1])
			mat.set_shader_parameter("dir", step[3])
			var input: SubViewport = prev
			match step[2]:
				"source":
					input = source
				"backdrop":
					input = backdrop
			mat.set_shader_parameter("src", input.get_texture())
			mat.set_shader_parameter("mask", source.get_texture())
			rect.material = mat
			vp.add_child(rect)
			chain.append(vp)
			infos.append({"viewport": vp, "material": mat, "res": step[0], "rect": rect})
			prev = vp
		entry["pass_info"].append(infos)
		entry["outputs"].append(prev.get_texture())
	# Nest: each viewport becomes a child of the next one.
	for i in range(chain.size() - 1):
		chain[i + 1].add_child(chain[i])
	add_child(chain[chain.size() - 1])
	entry["root"] = chain[chain.size() - 1]
	entry["chain"] = chain
	return entry


func _proxy_viewport() -> SubViewport:
	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var proxy := CanvasView.new()
	proxy.name = "Proxy"
	proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	proxy.make_proxy(canvas.state)
	vp.add_child(proxy)
	return vp


## Points every pass of `entry` at the new area and settings and asks for one
## render.
func _configure(entry: Dictionary, node: DesignNode, effects: Array, area: Rect2, scale: float, px: Vector2i) -> void:
	_setup_proxy(entry["source"], {"id": node.id}, area, scale, px)
	if entry["backdrop"]:
		_setup_proxy(entry["backdrop"], {"stop_id": node.id}, area, scale, px)
	for i in effects.size():
		var e: Dictionary = effects[i]
		var sigma_world := float(e["blur"]) * 0.5
		var low_scale := scale
		if sigma_world * scale > MAX_SIGMA_PX:
			low_scale = MAX_SIGMA_PX / sigma_world
		var low_px := Vector2i(maxi(1, ceili(area.size.x * low_scale)), maxi(1, ceili(area.size.y * low_scale)))
		for info in entry["pass_info"][i]:
			var vp: SubViewport = info["viewport"]
			var full_res: bool = info["res"] == "full"
			vp.size = px if full_res else low_px
			info["rect"].size = Vector2(vp.size)
			var mat: ShaderMaterial = info["material"]
			var s := scale if full_res else low_scale
			mat.set_shader_parameter("sigma", sigma_world * s)
			var spread := float(e.get("spread", 0.0))
			if e["type"] == DesignEffect.INNER_SHADOW:
				spread = -spread # grow the shadow inwards: shrink the shape
			mat.set_shader_parameter("spread", spread * s)
			mat.set_shader_parameter("range_px", maxf(1.0, absf(spread * s) + 1.0))
			# Shadows turn and flip with their layer.
			var offset := node.get_transform().basis_xform(DesignEffect.offset_of(e)) if node.has_own_rotation() else DesignEffect.offset_of(e)
			mat.set_shader_parameter("shadow_offset", offset / area.size)
			mat.set_shader_parameter("shadow_color", DesignEffect.color_of(e))
			mat.set_shader_parameter("show_behind", bool(e.get("show_behind", false)))
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _setup_proxy(vp: SubViewport, mode: Dictionary, area: Rect2, scale: float, px: Vector2i) -> void:
	vp.size = px
	var proxy: CanvasView = vp.get_node("Proxy")
	proxy.proxy = mode
	proxy.zoom = scale
	proxy.pan = -area.position * scale
	proxy.size = Vector2(px)
	proxy.queue_redraw()
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _free_entry(id: String) -> void:
	var entry: Dictionary = _entries.get(id, {})
	_entries.erase(id)
	if not entry.is_empty() and is_instance_valid(entry["root"]):
		entry["root"].queue_free()
