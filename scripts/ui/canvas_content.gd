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


## Splits the document into surfaces: [{"blend": String, "items": [[node,
## only], ...]}], back to front. `only` is [] for a whole layer, or the part
## PaintRenderer.draw_node() should draw.
static func plan(nodes: Array, outline_mode := false) -> Array:
	var out := [{"blend": Paint.BLEND_NORMAL, "items": []}]
	for node in nodes:
		if not node.visible:
			continue
		if outline_mode or not _needs_split(node):
			_add(out, Paint.BLEND_NORMAL, [node, []])
			continue
		var layer_blend: String = node.blend_mode
		if node.type != DesignNode.TYPE_LINE:
			for i in node.fills.size():
				var paint: Dictionary = node.fills[i]
				if not Paint.is_visible(paint):
					continue
				var b: String = paint.get("blend", Paint.BLEND_NORMAL)
				_add(out, b if Paint.needs_blending(b) else layer_blend, [node, ["fills", i]])
		if node.has_visible_stroke():
			_add(out, layer_blend, [node, ["strokes", -1]])
	return out


static func _needs_split(node: DesignNode) -> bool:
	if Paint.needs_blending(node.blend_mode):
		return true
	return node.type != DesignNode.TYPE_LINE and node.fills.any(func(p): return Paint.is_visible(p) and Paint.needs_blending(p.get("blend", "")))


static func _add(out: Array, blend: String, item: Array) -> void:
	if not Paint.needs_blending(blend):
		blend = Paint.BLEND_NORMAL
	var last: Dictionary = out[out.size() - 1]
	# Each blended part blends against everything before it, so it needs a
	# surface (and a fresh copy of the screen) of its own.
	if last["blend"] != blend or Paint.needs_blending(blend):
		out.append({"blend": blend, "items": [item]})
	else:
		last["items"].append(item)


## Re-plans the surfaces and asks each one to redraw. Called from the
## canvas's own _draw().
func update() -> void:
	_plan = plan(canvas.state.document.nodes, canvas.outline_mode)
	var signature := ""
	for seg in _plan:
		signature += seg["blend"] + ","
	if signature != _signature:
		_rebuild()
		_signature = signature
	for s in _surfaces:
		s.size = canvas.size
		s.queue_redraw()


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
		canvas.add_child(surface, false, Node.INTERNAL_MODE_FRONT)
		canvas.move_child(surface, -1)
		_surfaces.append(surface)


func _draw_surface(surface: Control, index: int) -> void:
	if index >= _plan.size():
		return
	if index == 0:
		surface.draw_rect(Rect2(Vector2.ZERO, canvas.size), canvas.state.document.background)
	var items: Array = _plan[index]["items"]
	if canvas.outline_mode:
		for item in items:
			_draw_outline(surface, item[0])
		return
	surface.draw_set_transform(canvas.pan, 0.0, Vector2(canvas.zoom, canvas.zoom))
	for item in items:
		PaintRenderer.draw_node(surface, item[0], canvas.zoom, item[1])
	surface.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_outline(ci: CanvasItem, node: DesignNode) -> void:
	var color := Color(0, 0, 0, 0.85)
	if node.type == DesignNode.TYPE_LINE:
		ci.draw_line(canvas.world_to_screen(node.position), canvas.world_to_screen(node.get_end()), color, 1.0, true)
		return
	var pts := node.get_outline()
	if pts.size() < 2:
		return
	var screen_pts := PackedVector2Array()
	for p in pts:
		screen_pts.append(canvas.world_to_screen(p))
	screen_pts.append(screen_pts[0])
	ci.draw_polyline(screen_pts, color, 1.0, true)
