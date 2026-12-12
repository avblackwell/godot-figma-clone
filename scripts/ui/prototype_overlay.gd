class_name PrototypeOverlay
extends RefCounted
## What the canvas shows while the Prototype tab is open: a connection from
## each layer with an interaction to the frame it shows, a tag above each
## flow starting point, and a round handle on the selected layer that can be
## dragged onto a frame to connect it (an On click, Navigate to interaction,
## or a new destination for the layer's existing click connection).

const HANDLE_RADIUS := 6.0
const GRAB := 9.0
const TAG_HEIGHT := 18.0
const TAG_GAP := 4.0
const FAINT := 0.35

var canvas: CanvasView
## While dragging a connection: the layer it starts from.
var drag_source := ""
var drag_point := Vector2.ZERO
var drag_target := ""


func _init(p_canvas: CanvasView) -> void:
	canvas = p_canvas


func _state() -> AppState:
	return canvas.state


## Connections on the active page: {"source": node, "dest": node,
## "interaction", "selected": bool}. Interactions pointing at missing or
## hidden frames are left out.
func connections() -> Array:
	var out := []
	var state := _state()
	var selected := {}
	for id in state.selection:
		selected[id] = true
	for node in state.document.nodes:
		if node.interactions.is_empty() or not state.document.is_effectively_visible(node):
			continue
		for i in Prototype.all_actions_of_list(node.interactions):
			if not Prototype.CONNECTION_ACTIONS.has(i["action"]):
				continue
			var dest := state.document.get_node_by_id(i["destination"])
			if dest == null or not dest.visible or dest == node:
				continue
			out.append({"source": node, "dest": dest, "interaction": i, "selected": selected.has(node.id)})
	return out


## The layer whose connection handle shows: one selected, unlocked, visible
## layer (not while text or points are being edited).
func handle_owner() -> DesignNode:
	var state := _state()
	if state.selection.size() != 1 or state.is_editing_path() or canvas.is_editing_text():
		return null
	var node := state.document.get_node_by_id(state.selection[0])
	if node == null or node.locked or not node.visible:
		return null
	return node


func handle_position(node: DesignNode) -> Vector2:
	var r := canvas._bounds_to_screen(node.get_bounds())
	return Vector2(r.end.x, r.get_center().y)


## Screen points of a connection: start, the two bezier handles, end, and
## which way the arrow points at the end.
func connection_points(source: DesignNode, dest: DesignNode, end_override := Vector2.INF) -> Array:
	var a := canvas._bounds_to_screen(source.get_bounds())
	var b := canvas._bounds_to_screen(dest.get_bounds()) if dest else Rect2(end_override, Vector2.ZERO)
	var to_right := b.get_center().x >= a.get_center().x
	var start := Vector2(a.end.x if to_right else a.position.x, a.get_center().y)
	var end := Vector2(b.position.x if to_right else b.end.x, b.position.y + minf(b.size.y * 0.5, 40.0))
	if end_override != Vector2.INF:
		end = end_override
		to_right = end.x >= start.x
	var reach := maxf(absf(end.x - start.x) * 0.5, 40.0)
	var dir := 1.0 if to_right else -1.0
	return [start, start + Vector2(reach * dir, 0), end - Vector2(reach * dir, 0), end, Vector2(dir, 0)]


static func _bezier(p: Array, steps := 32) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in steps + 1:
		var t := float(k) / steps
		var u := 1.0 - t
		out.append(p[0] * u * u * u + p[1] * 3.0 * u * u * t + p[2] * 3.0 * u * t * t + p[3] * t * t * t)
	return out


# --- Drawing ----------------------------------------------------------------

func draw() -> void:
	var state := _state()
	_draw_flow_tags()
	var any_selected := not state.selection.is_empty()
	for c in connections():
		var strong: bool = c["selected"] or not any_selected
		_draw_connection(c["source"], c["dest"], Color(UiTheme.ACCENT, 1.0 if strong else FAINT), c["selected"])
	var owner := handle_owner()
	if drag_source != "":
		var source := state.document.get_node_by_id(drag_source)
		var target := state.document.get_node_by_id(drag_target)
		if target:
			canvas._draw_outline(target, UiTheme.ACCENT, 2.0)
		if source:
			_draw_connection(source, target, UiTheme.ACCENT, true, drag_point if target == null else Vector2.INF)
	elif owner:
		var p := handle_position(owner)
		canvas.draw_circle(p, HANDLE_RADIUS + 1.5, Color.WHITE)
		canvas.draw_circle(p, HANDLE_RADIUS, UiTheme.ACCENT)
		canvas.draw_line(p - Vector2(3, 0), p + Vector2(3, 0), Color.WHITE, 1.5, true)
		canvas.draw_line(p - Vector2(0, 3), p + Vector2(0, 3), Color.WHITE, 1.5, true)


func _draw_connection(source: DesignNode, dest: DesignNode, color: Color, outline_source: bool, end_override := Vector2.INF) -> void:
	var pts := connection_points(source, dest, end_override)
	if outline_source:
		canvas._draw_outline(source, color, 1.0)
	var curve := _bezier(pts)
	canvas.draw_polyline(curve, Color.WHITE, 4.0, true)
	canvas.draw_polyline(curve, color, 2.0, true)
	canvas.draw_circle(pts[0], 4.0, Color.WHITE)
	canvas.draw_circle(pts[0], 3.0, color)
	var tip: Vector2 = pts[3]
	var dir: Vector2 = pts[4]
	var side := Vector2(-dir.y, dir.x)
	var head := PackedVector2Array([tip, tip - dir * 9.0 + side * 5.0, tip - dir * 9.0 - side * 5.0])
	canvas.draw_colored_polygon(head, color)


func _draw_flow_tags() -> void:
	var font := canvas.get_theme_default_font()
	for frame in _state().get_flows():
		if not _state().document.is_effectively_visible(frame):
			continue
		var r := tag_rect(frame)
		canvas.draw_style_box(UiTheme.box(UiTheme.ACCENT, 4, 0, 0), r)
		Icons.draw(canvas, "play", Rect2(r.position + Vector2(4, 3), Vector2(12, 12)), Color.WHITE)
		canvas.draw_string(font, r.position + Vector2(19, (r.size.y + font.get_ascent(11) - font.get_descent(11)) * 0.5), frame.flow_name, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 22, 11, Color.WHITE)


## The flow tag above a flow starting point, over the frame's name label.
func tag_rect(frame: DesignNode) -> Rect2:
	var font := canvas.get_theme_default_font()
	var label := canvas._frame_label_rect(frame)
	var w := font.get_string_size(frame.flow_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 26.0
	return Rect2(Vector2(label.position.x, label.position.y - TAG_GAP - TAG_HEIGHT), Vector2(w, TAG_HEIGHT))


# --- Input ------------------------------------------------------------------

## Top-level frame under a screen point that a connection can go to.
func frame_at(screen: Vector2, source_id: String) -> DesignNode:
	var state := _state()
	var world := canvas.screen_to_world(screen)
	var top := state.top_frame_of(source_id)
	# Variants of the set the layer belongs to come first (Change to).
	var set_node := state.change_to_set(source_id)
	if set_node:
		var own := state.document.get_component_ancestor(source_id)
		var variants := state.document.get_variants(set_node)
		for k in range(variants.size() - 1, -1, -1):
			var v: DesignNode = variants[k]
			if v != own and state.document.is_effectively_visible(v) and v.get_bounds().has_point(world):
				return v
	var roots := state.top_level_frames()
	for k in range(roots.size() - 1, -1, -1):
		var n: DesignNode = roots[k]
		if state.document.is_effectively_visible(n) and n.id != source_id and n != top and n.get_bounds().has_point(world):
			return n
	return null


## Handles a press on the connection handle and the drag that follows.
## Returns true when the event was used.
func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed and drag_source == "":
			var owner := handle_owner()
			if owner and mb.position.distance_to(handle_position(owner)) <= GRAB:
				drag_source = owner.id
				drag_point = mb.position
				drag_target = ""
				return true
			return false
		if not mb.pressed and drag_source != "":
			var source := drag_source
			var target := drag_target
			drag_source = ""
			drag_target = ""
			if target != "":
				_state().connect_layers(source, target)
			return true
	elif event is InputEventMouseMotion and drag_source != "":
		drag_point = (event as InputEventMouseMotion).position
		var f := frame_at(drag_point, drag_source)
		drag_target = f.id if f else ""
		return true
	return false
