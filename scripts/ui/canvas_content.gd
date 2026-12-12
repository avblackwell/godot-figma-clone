class_name CanvasContent
extends RefCounted
## Draws the document for a CanvasView, behind the canvas's own overlays.
##
## Layers that use the Normal (or Pass through) blend mode are drawn
## together on one surface. A layer, fill or stroke with any other blend mode
## gets a surface of its own with a blend shader, preceded by a copy of
## everything drawn so far, which the shader blends against. The surfaces are
## children of the canvas drawn behind it, so selection outlines, handles and
## rulers, which the canvas draws itself, stay on top.
##
## Text painted with its fill stack (gradients, images or several fills; see
## DesignNode.uses_text_paints()) also gets a surface of its own: the surface
## draws the characters as a white mask and clips a child control, which
## draws the paints, to it (CanvasItem.clip_children), so the paints show
## exactly through the glyphs. Characters with their own colour follow as a
## normal text operation. Where such text is drawn some other way (inside a
## layer blur, or by an effects proxy) it falls back to one colour.
##
## Layers that paint nothing inside the canvas's content region (the view
## plus a margin, see CanvasView.content_view()) are left out. The surfaces
## keep what they drew until the document, the zoom or the size changes, or
## the view leaves that region: panning inside it just moves them.

const BLEND_SHADER := """
shader_type canvas_item;
uniform int mode = 2;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;

float lum(vec3 c) { return dot(c, vec3(0.3, 0.59, 0.11)); }
vec3 clip_color(vec3 c) {
	float l = lum(c);
	float n = min(min(c.r, c.g), c.b);
	float x = max(max(c.r, c.g), c.b);
	if (n < 0.0) { c = l + (c - l) * l / max(l - n, 1e-5); }
	if (x > 1.0) { c = l + (c - l) * (1.0 - l) / max(x - l, 1e-5); }
	return c;
}
vec3 set_lum(vec3 c, float l) { return clip_color(c + (l - lum(c))); }
float sat(vec3 c) { return max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b); }
vec3 set_sat(vec3 c, float s) {
	float mx = max(max(c.r, c.g), c.b);
	float mn = min(min(c.r, c.g), c.b);
	return mx > mn ? (c - mn) * s / (mx - mn) : vec3(0.0);
}
float burn(float b, float s) {
	if (b >= 1.0) { return 1.0; }
	if (s <= 0.0) { return 0.0; }
	return 1.0 - min(1.0, (1.0 - b) / s);
}
float dodge(float b, float s) {
	if (b <= 0.0) { return 0.0; }
	if (s >= 1.0) { return 1.0; }
	return min(1.0, b / (1.0 - s));
}
float hard(float b, float s) {
	return s <= 0.5 ? b * 2.0 * s : b + (2.0 * s - 1.0) - b * (2.0 * s - 1.0);
}
float soft(float b, float s) {
	if (s <= 0.5) { return b - (1.0 - 2.0 * s) * b * (1.0 - b); }
	float d = b <= 0.25 ? ((16.0 * b - 12.0) * b + 4.0) * b : sqrt(b);
	return b + (2.0 * s - 1.0) * (d - b);
}
vec3 blend(vec3 b, vec3 s) {
	switch (mode) {
		case 1: return min(b, s);
		case 2: return b * s;
		case 3: return max(vec3(0.0), b + s - 1.0);
		case 4: return vec3(burn(b.r, s.r), burn(b.g, s.g), burn(b.b, s.b));
		case 5: return max(b, s);
		case 6: return b + s - b * s;
		case 7: return min(vec3(1.0), b + s);
		case 8: return vec3(dodge(b.r, s.r), dodge(b.g, s.g), dodge(b.b, s.b));
		case 9: return vec3(hard(s.r, b.r), hard(s.g, b.g), hard(s.b, b.b));
		case 10: return vec3(soft(b.r, s.r), soft(b.g, s.g), soft(b.b, s.b));
		case 11: return vec3(hard(b.r, s.r), hard(b.g, s.g), hard(b.b, s.b));
		case 12: return abs(b - s);
		case 13: return b + s - 2.0 * b * s;
		case 14: return set_lum(set_sat(s, sat(b)), lum(b));
		case 15: return set_lum(set_sat(b, sat(s)), lum(b));
		case 16: return set_lum(s, lum(b));
		case 17: return set_lum(b, lum(s));
	}
	return s;
}
void fragment() {
	vec4 src = COLOR;
	vec3 back = texture(screen_tex, SCREEN_UV).rgb;
	COLOR = vec4(clamp(blend(back, src.rgb), 0.0, 1.0), src.a);
}
"""

static var _shader: Shader
static var _materials := {}

var canvas: CanvasView
var _surfaces: Array[Control] = []
var _copies: Array[Node] = []
var _signature := ""
var _plan: Array = []
## True when the last update() left out layers outside the content region.
var culled_any := false


func _init(p_canvas: CanvasView) -> void:
	canvas = p_canvas


static func blend_material(blend: String) -> ShaderMaterial:
	if not Paint.needs_blending(blend):
		return null
	if _materials.has(blend):
		return _materials[blend]
	if _shader == null:
		_shader = Shader.new()
		_shader.code = BLEND_SHADER
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("mode", Paint.BLEND_IDS[blend])
	_materials[blend] = m
	return m


## Flattens the current page into draw operations, back to front, the way
## layers paint: frames before their children (clipped to the frame when it
## clips content) and frame strokes after them. Each operation is
## {"node", "part": "fills" | "strokes" | "text" | "outline", "index": the
## fill to draw or -1 for all, "alpha": opacity inherited from containers,
## "clip": polygon to clip to or empty, "blend": blend mode to draw with}.
## With `effects`, a layer that has effects becomes one "effects" operation
## (which also carries "child_map") that EffectsRenderer draws whole.
## With `root_id`, only that top-level layer is collected (Present mode).
## With a `view` (document coordinates), layers that paint nothing inside it
## are left out, and `culled` (if given) gets "any": true when some were.
static func collect(document: DesignDocument, outline_mode := false, effects: EffectsRenderer = null, root_id := "", view := Rect2(), culled := {}) -> Array:
	var ops := []
	if outline_mode:
		for node in document.nodes:
			if not node.fits_children() and not node.is_slice() and document.is_effectively_visible(node):
				if view.has_area() and not view.intersects(own_paint_bounds(node)):
					culled["any"] = true
					continue
				ops.append(_op(node, "outline", -1, 1.0, PackedVector2Array(), Paint.BLEND_NORMAL))
		return ops
	var child_map := document.get_child_map()
	if root_id != "":
		var root := document.get_node_by_id(root_id)
		if root:
			collect_tree(root, child_map, 1.0, PackedVector2Array(), Paint.BLEND_NORMAL, ops, effects, true, view, culled)
		return ops
	collect_children(child_map.get("", []), child_map, 1.0, PackedVector2Array(), Paint.BLEND_NORMAL, ops, effects, view, culled)
	return ops


## Generous bounds (document coordinates) of what `node` paints itself:
## fills, strokes (with joins, caps and arrow heads) and text (with glyphs
## that reach past the box). Children and effects are not included.
static func own_paint_bounds(node: DesignNode) -> Rect2:
	if node.type == DesignNode.TYPE_TEXT:
		var layout := node.get_text_layout()
		var area := node.get_rect().merge(Rect2(node.position + Vector2(0.0, layout.offset_y), layout.content_size))
		var largest := node.font_size
		for st in layout.styles:
			largest = maxf(largest, float(st["size"]))
		area = area.grow(maxf(largest, 1.0) * 2.0)
		if not node.is_transformed():
			return area
		var pts := node.get_transform() * PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])
		var b := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			b = b.expand(p)
		return b
	var b := node.get_bounds()
	var reach := 1.0
	if not node.strokes.is_empty():
		reach += absf(node.stroke_width) * 8.0
	if node.is_vector() or node.is_boolean():
		reach += maxf(b.size.x, b.size.y) * 0.25
	return b.grow(reach)


## Generous bounds of what `node` paints with its effects, children included.
static func effect_paint_bounds(node: DesignNode, child_map: Dictionary) -> Rect2:
	var content := _subtree_paint_bounds(node, child_map)
	var effects := DesignEffect.active(node.effects)
	var turn := node.get_transform() if node.has_own_rotation() else Transform2D.IDENTITY
	var max_reach := 0.0
	for e in effects:
		max_reach = maxf(max_reach, float(e["blur"]) * 1.5 + absf(float(e.get("spread", 0.0))))
	return DesignEffect.visual_bounds(effects, content, turn).merge(content.grow(max_reach)).grow(2.0)


static func _subtree_paint_bounds(node: DesignNode, child_map: Dictionary) -> Rect2:
	var b := own_paint_bounds(node)
	if node.is_frame() and node.clip_content:
		return b
	for child in child_map.get(node.id, []):
		if child.visible:
			var cb := _subtree_paint_bounds(child, child_map)
			if not child.effects.is_empty():
				cb = effect_paint_bounds(child, child_map)
			b = b.merge(cb)
	return b


## Collects one container's children (back to front). A mask paints nothing:
## the layers above it are clipped to its outline, and its own opacity (and
## for alpha and luminance masks, its paint's) fades them. An alpha or
## luminance mask painted with a gradient or image fades them unevenly, so
## on the canvas (with `effects`) the layers it masks become one "masked"
## operation that EffectsRenderer draws through the mask's own pixels, as
## exports do. Without `effects` such masks fade evenly.
static func collect_children(list: Array, child_map: Dictionary, alpha: float, clip: PackedVector2Array, blend: String, ops: Array, effects: EffectsRenderer = null, view := Rect2(), culled := {}) -> void:
	var masks := DesignDocument.mask_map(list)
	var mask_clips := {}
	var soft_done := {}
	for child: DesignNode in list:
		if child.is_mask:
			continue
		var a := alpha
		var c := clip
		if masks.has(child.id) and effects and effects.handles_mask(masks[child.id]):
			var soft: DesignNode = masks[child.id]
			if soft_done.has(soft.id):
				continue
			soft_done[soft.id] = true
			var ids := []
			for other: DesignNode in list:
				if masks.get(other.id) == soft and other.visible:
					ids.append(other.id)
			var op := _op(soft, "masked", -1, alpha, clip, blend)
			op["ids"] = ids
			op["child_map"] = child_map
			ops.append(op)
			continue
		if masks.has(child.id):
			var mask: DesignNode = masks[child.id]
			if not mask_clips.has(mask.id):
				mask_clips[mask.id] = mask_clip(mask, clip)
			c = mask_clips[mask.id]
			if c.is_empty():
				continue
			a *= mask_strength(mask)
		collect_tree(child, child_map, a, c, blend, ops, effects, true, view, culled)


## The outline a mask clips to, inside `clip` (empty when nothing shows).
static func mask_clip(mask: DesignNode, clip: PackedVector2Array) -> PackedVector2Array:
	var outline := mask.get_outline()
	if mask.is_group():
		outline = mask.get_corners()
	elif mask.type == DesignNode.TYPE_TEXT or mask.type == DesignNode.TYPE_LINE or outline.size() < 3:
		var b := mask.get_bounds()
		outline = PackedVector2Array([b.position, Vector2(b.end.x, b.position.y), b.end, Vector2(b.position.x, b.end.y)])
	elif mask.is_vector():
		outline = mask.get_transform() * mask.get_path_polyline()
		if outline.size() < 3:
			return PackedVector2Array()
	if clip.is_empty():
		return outline
	var parts := Geometry2D.intersect_polygons(outline, clip)
	return parts[0] if not parts.is_empty() else PackedVector2Array()


## How strongly a mask lets the layers above it show (0 to 1), from its
## opacity and, for alpha and luminance masks, its top visible fill.
static func mask_strength(mask: DesignNode) -> float:
	var a := clampf(mask.opacity, 0.0, 1.0)
	if mask.mask_type == DesignNode.MASK_VECTOR or mask.is_group():
		return a
	var paint := {}
	for i in range(mask.fills.size() - 1, -1, -1):
		if Paint.is_visible(mask.fills[i]):
			paint = mask.fills[i]
			break
	if paint.is_empty():
		return 0.0 if mask.type != DesignNode.TYPE_TEXT else a
	var c: Color = mask.fill
	a *= float(paint.get("opacity", 1.0)) if paint.get("type", "") != Paint.SOLID else c.a
	if mask.mask_type == DesignNode.MASK_LUMINANCE and paint.get("type", "") == Paint.SOLID:
		a *= clampf(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, 0.0, 1.0)
	return a


static func _op(node: DesignNode, part: String, index: int, alpha: float, clip: PackedVector2Array, blend: String) -> Dictionary:
	return {"node": node, "part": part, "index": index, "alpha": alpha, "clip": clip, "blend": blend}


## A container with a blend mode other than Pass through blends its
## contents with that mode, one layer at a time (close to blending the
## composited group, and exact for a single child).
## Pass own_effects = false to draw `node` itself without its effects (its
## children keep theirs).
## With a `view`, parts that paint nothing inside it are left out (see
## collect()).
static func collect_tree(node: DesignNode, child_map: Dictionary, alpha: float, clip: PackedVector2Array, inherited: String, ops: Array, effects: EffectsRenderer = null, own_effects := true, view := Rect2(), culled := {}) -> void:
	if not node.visible:
		return
	var blend := node.blend_mode if Paint.needs_blending(node.blend_mode) else inherited
	if own_effects and effects and effects.handles(node) and view.has_area() and not view.intersects(effect_paint_bounds(node, child_map)):
		culled["any"] = true
		return
	if own_effects and effects and effects.handles(node):
		if EffectsRenderer.needs_split(node, child_map):
			# Shadows under, the layer itself (so painted text gets its own
			# surface), then inner shadows over it.
			var under := _op(node, "effects_under", -1, alpha, clip, blend)
			under["child_map"] = child_map
			ops.append(under)
			collect_tree(node, child_map, alpha, clip, inherited, ops, effects, false, view, culled)
			var over := _op(node, "effects_over", -1, alpha, clip, blend)
			over["child_map"] = child_map
			ops.append(over)
			return
		var op := _op(node, "effects", -1, alpha, clip, blend)
		op["child_map"] = child_map
		ops.append(op)
		return
	if node.is_slice():
		return
	var a := alpha * clampf(node.opacity, 0.0, 1.0)
	if node.is_group():
		collect_children(child_map.get(node.id, []), child_map, a, clip, blend, ops, effects, view, culled)
		return
	var own_bounds := own_paint_bounds(node) if view.has_area() else Rect2()
	var shows := not view.has_area() or view.intersects(own_bounds)
	if not shows:
		culled["any"] = true
		if not (node.is_section() or (node.is_frame() and not node.clip_content)):
			# Nothing of it (or, for a clipping frame, inside it) is in view.
			return
		# A container that does not clip: its children may still show.
		if node.is_section():
			collect_children(child_map.get(node.id, []), child_map, a, clip, blend, ops, effects, view, culled)
		else:
			collect_children(DesignDocument.stacking_order(node, child_map.get(node.id, [])), child_map, a, clip, blend, ops, effects, view, culled)
		return
	if node.type == DesignNode.TYPE_TEXT:
		if not node.uses_text_paints():
			ops.append(_op(node, "text", -1, a, clip, blend))
			return
		# "pair" is shared: plan() marks it once the mask has a surface.
		var pair := {"surface": false}
		var mask := _op(node, "text", -1, a, clip, blend)
		mask["paint"] = true
		mask["pair"] = pair
		ops.append(mask)
		if node.style_runs.any(func(r): return r.has("fill")):
			var own := _op(node, "text", -1, a, clip, blend)
			own["mode"] = CanvasView.TEXT_OWN
			own["pair"] = pair
			ops.append(own)
		return
	_collect_fills(node, a, clip, blend, ops)
	if node.is_section():
		if node.has_visible_stroke():
			ops.append(_op(node, "strokes", -1, a, clip, blend))
		collect_children(child_map.get(node.id, []), child_map, a, clip, blend, ops, effects, view, culled)
		return
	if not node.is_frame():
		if node.has_visible_stroke():
			ops.append(_op(node, "strokes", -1, a, clip, blend))
		return
	var inner := clip
	if node.clip_content:
		var outline := node.get_outline()
		if clip.is_empty():
			inner = outline
		else:
			var parts := Geometry2D.intersect_polygons(outline, clip)
			inner = parts[0] if not parts.is_empty() else PackedVector2Array()
	# Everything inside a clipping frame that is wholly in view shows.
	var inner_view := Rect2() if node.clip_content and view.encloses(own_bounds) else view
	if not (node.clip_content and inner.is_empty()):
		collect_children(DesignDocument.stacking_order(node, child_map.get(node.id, [])), child_map, a, inner, blend, ops, effects, inner_view, culled)
	# Frame strokes sit on top of the frame's contents.
	if node.has_visible_stroke():
		ops.append(_op(node, "strokes", -1, a, clip, blend))


static func _collect_fills(node: DesignNode, alpha: float, clip: PackedVector2Array, blend: String, ops: Array) -> void:
	if node.type == DesignNode.TYPE_LINE or not node.has_fill():
		return
	var split := Paint.needs_blending(blend) or node.fills.any(func(p): return Paint.is_visible(p) and Paint.needs_blending(p.get("blend", "")))
	if not split:
		ops.append(_op(node, "fills", -1, alpha, clip, blend))
		return
	for i in node.fills.size():
		var paint: Dictionary = node.fills[i]
		if Paint.is_visible(paint):
			var b: String = paint.get("blend", Paint.BLEND_NORMAL)
			ops.append(_op(node, "fills", i, alpha, clip, b if Paint.needs_blending(b) else blend))


## Groups operations into surfaces: [{"blend": String, "items": [op...]}].
## Runs of normal operations share a surface; each blended operation gets
## one of its own, since it blends against everything drawn before it.
static func plan(ops: Array) -> Array:
	var out := [{"blend": Paint.BLEND_NORMAL, "items": []}]
	for op in ops:
		if op.get("paint", false):
			# Painted text: a mask surface of its own (blend modes are not
			# applied to it).
			op["pair"]["surface"] = true
			out.append({"blend": Paint.BLEND_NORMAL, "paint": true, "items": [op]})
			continue
		var blend: String = op["blend"] if Paint.needs_blending(op["blend"]) else Paint.BLEND_NORMAL
		var last: Dictionary = out[out.size() - 1]
		if last["blend"] != blend or Paint.needs_blending(blend) or last.get("paint", false):
			out.append({"blend": blend, "items": [op]})
		else:
			last["items"].append(op)
	return out


## Re-plans the surfaces and asks each one to redraw. Called from the
## canvas's own _draw().
func update() -> void:
	var culled := {}
	var view := canvas.content_view() if canvas.present_root_id == "" else Rect2()
	_plan = plan(collect(canvas.state.document, canvas.outline_mode, canvas.effects, canvas.present_root_id, view, culled))
	culled_any = culled.get("any", false)
	canvas.effects.begin_frame()
	var signature := ""
	for seg in _plan:
		signature += seg["blend"] + ("+paint" if seg.get("paint", false) else "") + ","
	if signature != _signature:
		_rebuild()
		_signature = signature
	for s in _surfaces:
		s.position = Vector2.ZERO
		s.size = canvas.size
		s.queue_redraw()
		for c in s.get_children(true):
			if c is Control:
				c.size = canvas.size
				c.queue_redraw()


## Moves what the surfaces drew by `offset` (screen pixels), for a pan that
## needs no redraw.
func shift(offset: Vector2) -> void:
	for s in _surfaces:
		s.position = offset


func get_surface_count() -> int:
	return _surfaces.size()


func _rebuild() -> void:
	for s in _surfaces:
		s.queue_free()
	for c in _copies:
		c.queue_free()
	_surfaces.clear()
	_copies.clear()
	for i in _plan.size():
		var blend: String = _plan[i]["blend"]
		if Paint.needs_blending(blend):
			var copy := BackBufferCopy.new()
			copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
			copy.show_behind_parent = true
			canvas.add_child(copy, false, Node.INTERNAL_MODE_FRONT)
			canvas.move_child(copy, -1)
			_copies.append(copy)
		var surface := Control.new()
		surface.name = "ContentSurface%d" % i
		surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
		surface.show_behind_parent = true
		surface.material = blend_material(blend)
		surface.draw.connect(_draw_surface.bind(surface, i))
		if _plan[i].get("paint", false):
			surface.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
			var paints := Control.new()
			paints.name = "TextPaints"
			paints.mouse_filter = Control.MOUSE_FILTER_IGNORE
			paints.size = canvas.size
			paints.draw.connect(_draw_text_paints.bind(paints, i))
			surface.add_child(paints, false, Node.INTERNAL_MODE_FRONT)
		canvas.add_child(surface, false, Node.INTERNAL_MODE_FRONT)
		canvas.move_child(surface, -1)
		_surfaces.append(surface)


func _draw_text_paints(paints: Control, index: int) -> void:
	if index >= _plan.size() or not _plan[index].get("paint", false) or _plan[index]["items"].is_empty():
		return
	canvas.draw_text_paints(paints, _plan[index]["items"][0]["node"])


func _draw_surface(surface: Control, index: int) -> void:
	if index >= _plan.size():
		return
	if index == 0 and canvas.present_root_id == "":
		surface.draw_rect(Rect2(Vector2.ZERO, canvas.size), canvas.state.document.background)
	var last := index == _plan.size() - 1
	canvas.draw_ops(surface, _plan[index]["items"], last)
	if last:
		# Effect chains not drawn this frame are freed once every surface drew.
		canvas.effects.end_frame()
