class_name GradientHandles
extends RefCounted
## On-canvas handles for the gradient open in the paint picker.
##
## A line runs from the gradient's start (or centre) to its end with the
## colour stops on it; radial, angular and diamond gradients also show the
## second axis that sets their width. Drag the ends to move or turn the
## gradient (the centre moves the whole gradient for the round kinds), drag a
## stop along the line, click the line to add a stop, and press Delete to
## remove the selected stop. Each drag is one undo step.

const END_RADIUS := 6.5
const STOP_RADIUS := 5.0
const GRAB := 8.0
const LINE_DARK := Color(0, 0, 0, 0.45)

var canvas: CanvasView
var _drag := {}
var _before := {}
var _moved := false


func _init(p_canvas: CanvasView) -> void:
	canvas = p_canvas


## {"node", "paint", "key", "index"} for the gradient being edited, or {}.
func target() -> Dictionary:
	var state := canvas.state
	var f := state.paint_focus
	if f.is_empty():
		return {}
	for node in state.get_selected_nodes():
		if node.locked or not node.visible:
			continue
		var stack: Array = node.get(f["key"])
		if f["index"] >= stack.size():
			return {}
		var paint: Dictionary = stack[f["index"]]
		if not Paint.is_gradient(paint):
			return {}
		return {"node": node, "paint": paint, "key": f["key"], "index": f["index"]}
	return {}


func _screen_handles(t: Dictionary) -> PackedVector2Array:
	var u2w := Paint.unit_to_world(t["node"])
	var out := PackedVector2Array()
	for h in Paint.get_handles(t["paint"]):
		out.append(canvas.world_to_screen(u2w * h))
	return out


func _stop_screen(h: PackedVector2Array, pos: float) -> Vector2:
	return h[0].lerp(h[1], pos)


# --- Drawing ----------------------------------------------------------------

func draw() -> void:
	var t := target()
	if t.is_empty():
		return
	var paint: Dictionary = t["paint"]
	var h := _screen_handles(t)
	if paint["type"] != Paint.LINEAR:
		_line(h[0], h[2])
	_line(h[0], h[1])
	var stops: Array = paint["stops"]
	var focus_stop: int = canvas.state.paint_focus.get("stop", 0)
	for i in stops.size():
		var s: Dictionary = stops[i]
		var p := _stop_screen(h, float(s["position"]))
		var c := Color(Paint.to_color(s["color"]), 1.0)
		var ring := UiTheme.ACCENT if i == focus_stop else Color.WHITE
		canvas.draw_circle(p, STOP_RADIUS + 2.5, LINE_DARK)
		canvas.draw_circle(p, STOP_RADIUS + 2.0, ring)
		canvas.draw_circle(p, STOP_RADIUS, c)
	for i in [0, 1]:
		var p := h[i]
		canvas.draw_circle(p, END_RADIUS + 0.5, LINE_DARK)
		canvas.draw_circle(p, END_RADIUS, Color.WHITE)
		canvas.draw_circle(p, END_RADIUS - 2.5, Color(Paint.sample_stops(stops, float(i)), 1.0))
	if paint["type"] != Paint.LINEAR:
		canvas.draw_circle(h[2], END_RADIUS - 1.0, LINE_DARK)
		canvas.draw_circle(h[2], END_RADIUS - 1.5, Color.WHITE)


func _line(a: Vector2, b: Vector2) -> void:
	canvas.draw_line(a, b, LINE_DARK, 3.0, true)
	canvas.draw_line(a, b, Color.WHITE, 1.5, true)


# --- Input ------------------------------------------------------------------

## Handles `event` if it is aimed at the gradient handles; returns true then.
func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			return _press(event.position)
		if not _drag.is_empty():
			_release()
			return true
		return false
	if event is InputEventMouseMotion and not _drag.is_empty():
		_motion(event.position, event.shift_pressed)
		return true
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE):
		return _delete_stop()
	return false


func is_dragging() -> bool:
	return not _drag.is_empty()


## What is under `pos`: {"kind": "handle", "index": i}, {"kind": "stop",
## "index": i}, {"kind": "line", "t": t} or {}.
func hit(pos: Vector2) -> Dictionary:
	var t := target()
	if t.is_empty():
		return {}
	var h := _screen_handles(t)
	var round_kind: bool = t["paint"]["type"] != Paint.LINEAR
	for i in ([0, 1, 2] if round_kind else [0, 1]):
		if pos.distance_to(h[i]) <= GRAB:
			return {"kind": "handle", "index": i}
	var stops: Array = t["paint"]["stops"]
	var best := -1
	var best_d := GRAB
	for i in stops.size():
		var d := pos.distance_to(_stop_screen(h, float(stops[i]["position"])))
		if d <= best_d:
			best = i
			best_d = d
	if best >= 0:
		return {"kind": "stop", "index": best}
	var closest := Geometry2D.get_closest_point_to_segment(pos, h[0], h[1])
	if closest.distance_to(pos) <= GRAB * 0.75 and h[0] != h[1]:
		return {"kind": "line", "t": (closest - h[0]).length() / (h[1] - h[0]).length()}
	return {}


func _press(pos: Vector2) -> bool:
	var found := hit(pos)
	if found.is_empty():
		return false
	var t := target()
	_before = canvas.state.snapshot(canvas.state.get_editable_ids())
	_moved = false
	if found["kind"] == "line":
		var paint: Dictionary = t["paint"].duplicate(true)
		var index := Paint.add_stop(paint, found["t"])
		_apply(paint)
		_moved = true
		found = {"kind": "stop", "index": index}
	if found["kind"] == "stop":
		_focus_stop(found["index"])
	elif found["kind"] == "handle" and found["index"] < 2:
		# Grabbing an end also selects the stop sitting on it, if any.
		var stops: Array = t["paint"]["stops"]
		var end := float(found["index"])
		for i in stops.size():
			if is_equal_approx(float(stops[i]["position"]), end):
				_focus_stop(i)
	_drag = found
	canvas.queue_redraw()
	return true


func _focus_stop(index: int) -> void:
	var f := canvas.state.paint_focus.duplicate()
	f["stop"] = index
	canvas.state.set_paint_focus(f)


func _motion(pos: Vector2, _shift: bool) -> void:
	var t := target()
	if t.is_empty():
		return
	var node: DesignNode = t["node"]
	var paint: Dictionary = t["paint"].duplicate(true)
	var u2w := Paint.unit_to_world(node)
	var w2u := u2w.affine_inverse()
	var world := canvas.screen_to_world(pos)
	var hu := Paint.get_handles(paint)
	var hw := PackedVector2Array([u2w * hu[0], u2w * hu[1], u2w * hu[2]])
	var round_kind: bool = paint["type"] != Paint.LINEAR
	if _drag["kind"] == "stop":
		var axis := hw[1] - hw[0]
		var along := 0.0 if axis.length_squared() < 1e-9 else clampf((world - hw[0]).dot(axis) / axis.length_squared(), 0.0, 1.0)
		var stops: Array = paint["stops"]
		var stop: Dictionary = stops[_drag["index"]]
		stop["position"] = along
		Paint.sort_stops(stops)
		_drag["index"] = stops.find(stop)
		_focus_stop(_drag["index"])
	else:
		match _drag["index"]:
			0:
				if round_kind:
					var d := world - hw[0]
					hw = PackedVector2Array([hw[0] + d, hw[1] + d, hw[2] + d])
				else:
					hw[0] = world
			1:
				var old_axis := hw[1] - hw[0]
				var ratio := (hw[2] - hw[0]).length() / maxf(old_axis.length(), 1e-6)
				var side := signf(old_axis.cross(hw[2] - hw[0]))
				if side == 0.0:
					side = 1.0
				hw[1] = world
				var axis := hw[1] - hw[0]
				hw[2] = hw[0] + Vector2(-axis.y, axis.x) * side * ratio
			2:
				var axis := hw[1] - hw[0]
				var perp := Vector2(-axis.y, axis.x).normalized()
				if perp == Vector2.ZERO:
					perp = Vector2(0, 1)
				var side := signf(perp.dot(hw[2] - hw[0]))
				if side == 0.0:
					side = 1.0
				hw[2] = hw[0] + perp * side * maxf(absf((world - hw[0]).dot(perp)), 0.5)
		paint["handles"] = Paint.handles_to_array(PackedVector2Array([w2u * hw[0], w2u * hw[1], w2u * hw[2]]))
	_apply(paint)
	_moved = true


func _apply(paint: Dictionary) -> void:
	var t := target()
	if t.is_empty():
		return
	for id in _before:
		var stack: Array = _before[id].get(t["key"], []).duplicate(true)
		if t["index"] < stack.size():
			stack[t["index"]] = paint.duplicate(true)
		canvas.state.document.set_node_props(id, {t["key"]: stack})


func _release() -> void:
	var before := _before
	_drag = {}
	_before = {}
	if _moved:
		canvas.state.commit_props("Edit gradient", before, canvas.state.snapshot(before.keys()), true)
	canvas.queue_redraw()


func _delete_stop() -> bool:
	var t := target()
	if t.is_empty():
		return false
	var paint: Dictionary = t["paint"].duplicate(true)
	var stops: Array = paint["stops"]
	var index: int = canvas.state.paint_focus.get("stop", 0)
	if stops.size() > 2 and index < stops.size():
		stops.remove_at(index)
		var key: String = t["key"]
		var i: int = t["index"]
		var fn := func(stack: Array) -> Array:
			if i < stack.size():
				stack[i] = paint
			return stack
		canvas.state.edit_paints(key, fn, "Delete gradient stop")
		_focus_stop(clampi(index - 1, 0, stops.size() - 1))
	# While a gradient is open Delete never removes the layer itself.
	return true
