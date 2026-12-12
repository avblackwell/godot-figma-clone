class_name PathTools
extends RefCounted
## The pen and pencil tools and point editing of vector layers. CanvasView
## owns one of these and forwards pointer and key events to it.
##
## Pen: click adds a corner point, press-and-drag adds a smooth point whose
## handles follow the pointer (Alt moves only the outgoing handle, Shift snaps
## to 45°). Clicking the first point closes the path. Enter or Esc finishes
## the path and leaves it open for point editing; Backspace or Ctrl+Z removes
## the last point while drawing.
##
## Pencil: drag to draw freehand. The stroke is simplified and smoothed into a
## bezier path on release.
##
## Point editing (Enter or double-click a vector layer): click, Shift-click or
## marquee points, drag points, segments or handles, Ctrl-drag a point to bend
## out new handles, double-click a point to switch it between corner and
## smooth, double-click a segment to add a point, Delete to remove points,
## arrow keys to nudge. Enter or Esc stops editing. With the pen active while
## editing, clicking a segment adds a point and clicking an end point of an
## open path continues it.

enum Mode { NONE, PEN_HANDLE, PENCIL, POINTS, HANDLE, BEND, MARQUEE }

const POINT_GRAB := 7.0 # screen pixels
const SEGMENT_GRAB := 5.0
const CLOSE_GRAB := 8.0
const POINT_RADIUS := 3.5
const HANDLE_RADIUS := 3.0
const DRAG_THRESHOLD := 3.0
const PENCIL_TOLERANCE := 1.5 # screen pixels kept by simplification
const PENCIL_STROKE := 2.0
const ACCENT := UiTheme.ACCENT

var canvas: CanvasView
var state: AppState

var _mode := Mode.NONE
var _moved := false
var _press_screen := Vector2.ZERO
var _press_world := Vector2.ZERO
# The frame pointer positions are converted into: the unrotated frame of the
# layer being drawn or edited, as it was when the session or drag started.
var _ref_xf := Transform2D.IDENTITY
var _ref_rect := Rect2()
var _hover_screen := Vector2(-1, -1)

# Pen session: the vector layer being drawn, in document coordinates.
var _pen_id := ""
var _pen_new := true
var _pen_before := {}
var _pts := PackedVector2Array()
var _ins := PackedVector2Array()
var _outs := PackedVector2Array()
var _closed := false
var _drag_index := -1
var _drag_in_start := Vector2.ZERO
var _closing := false

# Pencil.
var _stroke := PackedVector2Array()

# Point editing drags.
var _before := {}
var _base_pts := PackedVector2Array()
var _base_ins := PackedVector2Array()
var _base_outs := PackedVector2Array()
var _handle_index := -1
var _handle_is_in := false
var _mirror := false
var _mirror_length := false
var _marquee_base := []
var _marquee_rect := Rect2()

# Snapping to other layers and to the path's own points, with the guides to
# draw for the point being placed or dragged (document coordinates).
var _snapper: Snapping
var _guides := []
var _snap_on := true
var _hover_guides := []


func _init(p_canvas: CanvasView, p_state: AppState) -> void:
	canvas = p_canvas
	state = p_state
	state.tool_changed.connect(_on_tool_changed)
	state.selection_changed.connect(_on_selection_changed)
	state.path_edit_changed.connect(canvas.queue_redraw)


func is_drawing() -> bool:
	return _pen_id != ""


func is_dragging() -> bool:
	return _mode != Mode.NONE


func is_active() -> bool:
	return is_drawing() or state.is_editing_path()


## Tools that make the canvas show a crosshair.
func wants_crosshair() -> bool:
	return state.tool == AppState.Tool.PEN or state.tool == AppState.Tool.PENCIL


func _on_tool_changed(t: int) -> void:
	if is_drawing() and t != AppState.Tool.PEN:
		finish_pen(false)
	if state.is_editing_path() and not t in [AppState.Tool.MOVE, AppState.Tool.HAND, AppState.Tool.PEN]:
		state.exit_path_edit()


func _on_selection_changed() -> void:
	if is_drawing() and state.selection != [_pen_id]:
		finish_pen(false)


# --- Pointer ----------------------------------------------------------------

## Left press on the canvas. Returns true if this class takes the press; the
## canvas then forwards motion and release until the button is let go.
func press(mb: InputEventMouseButton) -> bool:
	var editing := state.get_editing_node()
	if editing and not is_drawing():
		_ref_xf = editing.get_transform()
		_ref_rect = editing.get_rect()
	elif not is_drawing():
		_ref_xf = Transform2D.IDENTITY
		_ref_rect = Rect2()
	var world := _ref_xf.affine_inverse() * canvas.screen_to_world(mb.position)
	_press_screen = mb.position
	_press_world = world
	_moved = false
	_snap_on = not mb.ctrl_pressed
	_guides = []
	_snapper = null
	match state.tool:
		AppState.Tool.PEN:
			_pen_press(mb, world)
			return true
		AppState.Tool.PENCIL:
			_pencil_press(world)
			return true
		AppState.Tool.MOVE:
			if state.is_editing_path():
				_edit_press(mb, world)
				return true
			if mb.double_click:
				var hit := state.document.node_at(world, CanvasView.HIT_TOLERANCE / canvas.zoom)
				# Double-clicking a selected vector (or shape, which turns
				# into one) edits its points; inside a group, the canvas first
				# goes a level in.
				if hit and can_edit_points(hit) and state.is_selected(hit.id):
					state.edit_points(hit.id)
					return true
	return false


func drag(mm: InputEventMouseMotion) -> void:
	if not _moved and mm.position.distance_to(_press_screen) < DRAG_THRESHOLD:
		return
	_moved = true
	var world := _ref_xf.affine_inverse() * canvas.screen_to_world(mm.position)
	_snap_on = not mm.ctrl_pressed
	match _mode:
		Mode.PEN_HANDLE:
			_pen_drag(world, mm.shift_pressed, mm.alt_pressed)
		Mode.PENCIL:
			if _stroke[_stroke.size() - 1].distance_to(world) * canvas.zoom >= 1.0:
				_stroke.append(world)
				_apply_live(_stroke, PackedVector2Array(), PackedVector2Array(), false)
		Mode.POINTS:
			_drag_points(world, mm.shift_pressed)
		Mode.HANDLE:
			_drag_handle(world, mm.shift_pressed, mm.alt_pressed)
		Mode.BEND:
			_drag_bend(world, mm.shift_pressed)
		Mode.MARQUEE:
			_drag_marquee(mm.position)
	_hover_screen = mm.position
	canvas.queue_redraw()


func release(_mb: InputEventMouseButton) -> void:
	var mode := _mode
	_mode = Mode.NONE
	match mode:
		Mode.PEN_HANDLE:
			_drag_index = -1
			if _closing:
				_closing = false
				finish_pen(true)
		Mode.PENCIL:
			_pencil_release()
		Mode.POINTS, Mode.HANDLE, Mode.BEND:
			var node := state.get_editing_node()
			if node and _moved:
				state.commit_props(_edit_action(mode), _before, state.snapshot([node.id]), true)
		Mode.MARQUEE:
			_marquee_rect = Rect2()
	_before = {}
	_snapper = null
	_guides = []
	canvas.queue_redraw()


## Pointer moved with no button held.
func hover(pos: Vector2) -> void:
	if _hover_screen == pos:
		return
	_hover_screen = pos
	_guides = []
	if is_drawing() or state.tool == AppState.Tool.PEN or state.is_editing_path():
		canvas.queue_redraw()


static func _edit_action(mode: Mode) -> String:
	match mode:
		Mode.HANDLE:
			return "Move handle"
		Mode.BEND:
			return "Bend point"
	return "Move points"


# --- Pen --------------------------------------------------------------------

func _pen_press(mb: InputEventMouseButton, world: Vector2) -> void:
	if not is_drawing():
		if state.is_editing_path() and _pen_edit_press(world):
			return
		_ref_xf = Transform2D.IDENTITY
		_ref_rect = Rect2()
		_snapper = canvas.make_point_snapper([], PackedVector2Array())
		_start_pen(_snap_ref(canvas.screen_to_world(mb.position)))
		return
	_snapper = _pen_snapper()
	var p := _snap_ref(world, not mb.shift_pressed)
	# Close the path by clicking its first point.
	if _pts.size() >= 2 and _ref_scr(_pts[0]).distance_to(mb.position) <= CLOSE_GRAB:
		_closed = true
		_closing = true
		_begin_pen_handle(0)
		_apply_pen()
		return
	if mb.shift_pressed:
		p = canvas._px(PathGeometry.snap_angle(_pts[_pts.size() - 1], world))
	if p == _pts[_pts.size() - 1]:
		# Clicking the last point again (or double-clicking) ends the path.
		if _pts.size() >= 2:
			finish_pen(true)
		return
	_pts.append(p)
	_ins.append(Vector2.ZERO)
	_outs.append(Vector2.ZERO)
	_begin_pen_handle(_pts.size() - 1)
	_apply_pen()


func _start_pen(p: Vector2) -> void:
	var node := DesignNode.create(DesignNode.TYPE_VECTOR)
	node.name = state.document.next_name(DesignNode.TYPE_VECTOR)
	_pts = PackedVector2Array([p])
	_ins = PackedVector2Array([Vector2.ZERO])
	_outs = PackedVector2Array([Vector2.ZERO])
	_closed = false
	node.apply_dict(DesignNode.path_props(_pts, _ins, _outs, false), false)
	_add_live(node, p)
	_pen_id = node.id
	_pen_new = true
	_pen_before = {}
	state.set_selection([node.id])
	_begin_pen_handle(0)


## Continues an existing open path from one of its end points.
func _continue_pen(node: DesignNode, from_start: bool) -> void:
	_pts = node.get_path_world_points()
	_ins = node.path_in.duplicate()
	_outs = node.path_out.duplicate()
	if from_start:
		# Reverse so the end being extended is last.
		_pts.reverse()
		var new_ins := _outs.duplicate()
		var new_outs := _ins.duplicate()
		new_ins.reverse()
		new_outs.reverse()
		_ins = new_ins
		_outs = new_outs
	_closed = false
	_pen_before = state.snapshot([node.id])
	_pen_new = false
	_pen_id = node.id
	state.exit_path_edit()
	_apply_pen()


## Pen clicks on the path being edited: on an open end point to continue it,
## on a segment to add a point. Returns true if the click was used.
func _pen_edit_press(world: Vector2) -> bool:
	var node := state.get_editing_node()
	if node == null:
		return false
	var pts := node.get_path_world_points()
	if not node.path_closed and not node.has_subpaths() and pts.size() >= 2:
		var screen := _node_scr(node, world)
		if _node_scr(node, pts[pts.size() - 1]).distance_to(screen) <= POINT_GRAB:
			_continue_pen(node, false)
			return true
		if _node_scr(node, pts[0]).distance_to(screen) <= POINT_GRAB:
			_continue_pen(node, true)
			return true
	if _point_at(_node_scr(node, world)) >= 0:
		return true
	var hit := _segment_at(world)
	if hit.size() > 0:
		insert_point(hit[0], hit[1])
		return true
	return false


## Adds a new layer while drawing. Paths started inside a frame go into it,
## in front of its other contents, like shapes do.
func _add_live(node: DesignNode, world: Vector2) -> void:
	var parent := state.frame_at(world)
	var index := -1
	if parent:
		node.parent_id = parent.id
		for id in [parent.id] + state.document.get_descendant_ids(parent.id):
			index = maxi(index, state.document.index_of(id) + 1)
	state.document.add_node(node, index)


func _begin_pen_handle(index: int) -> void:
	_mode = Mode.PEN_HANDLE
	_drag_index = index
	_drag_in_start = _ins[index]


func _pen_drag(world: Vector2, shift: bool, alt: bool) -> void:
	if _drag_index < 0:
		return
	var anchor := _pts[_drag_index]
	var p := _snap_ref(world, not shift)
	if shift:
		p = canvas._px(PathGeometry.snap_angle(anchor, world))
	var h := p - anchor
	_outs[_drag_index] = h
	_ins[_drag_index] = _drag_in_start if alt else -h
	_apply_pen()


func _apply_pen() -> void:
	if _pen_id == "":
		return
	var node := state.document.get_node_by_id(_pen_id)
	if node == null:
		return
	var props := DesignNode.path_props(_pts, _ins, _outs, _closed) if _pen_new else node.path_props_keep(_pts, _ins, _outs, _closed, _ref_rect)
	state.document.set_node_props(_pen_id, props)


## Removes the last point while drawing (Backspace or Ctrl+Z).
func remove_last_pen_point() -> void:
	if not is_drawing():
		return
	if _pts.size() <= 1:
		cancel_pen()
		return
	_pts.remove_at(_pts.size() - 1)
	_ins.remove_at(_ins.size() - 1)
	_outs.remove_at(_outs.size() - 1)
	_apply_pen()
	canvas.queue_redraw()


func cancel_pen() -> void:
	if not is_drawing():
		return
	var id := _pen_id
	_pen_id = ""
	if _pen_new:
		state.document.remove_node(id)
	else:
		state._apply_snapshot(_pen_before)
	_mode = Mode.NONE
	canvas.queue_redraw()


## Ends the path being drawn and records it as one undo step. With
## enter_edit, the new path is left open for point editing.
func finish_pen(enter_edit: bool) -> void:
	if not is_drawing():
		return
	var id := _pen_id
	if _pts.size() < 2:
		cancel_pen()
		return
	_pen_id = ""
	_mode = Mode.NONE
	_drag_index = -1
	_closing = false
	if _pen_new:
		state.commit_live_insert([id], "Add vector")
	else:
		state.commit_props("Edit path", _pen_before, state.snapshot([id]), true)
	if enter_edit:
		state.set_tool(AppState.Tool.MOVE)
		state.enter_path_edit(id)
	canvas.queue_redraw()


# --- Pencil -----------------------------------------------------------------

func _pencil_press(world: Vector2) -> void:
	var node := DesignNode.create(DesignNode.TYPE_VECTOR)
	node.name = state.document.next_name(DesignNode.TYPE_VECTOR)
	node.stroke_width = PENCIL_STROKE
	_stroke = PackedVector2Array([world])
	node.apply_dict(DesignNode.path_props(_stroke, PackedVector2Array(), PackedVector2Array(), false), false)
	_add_live(node, world)
	_pen_id = ""
	_before = {"id": node.id}
	_mode = Mode.PENCIL
	state.set_selection([node.id])


func _pencil_release() -> void:
	var id: String = _before.get("id", "")
	if id == "" or not state.document.has_node_id(id):
		return
	if _stroke.size() < 2 or not _moved:
		state.document.remove_node(id)
		return
	var pts := PathGeometry.simplify(_stroke, PENCIL_TOLERANCE / canvas.zoom)
	if pts.size() < 2:
		pts = PackedVector2Array([_stroke[0], _stroke[_stroke.size() - 1]])
	var handles := PathGeometry.smooth_handles(pts, false)
	_apply_live(pts, handles[0], handles[1], false, id)
	state.commit_live_insert([id], "Draw with pencil")
	_stroke = PackedVector2Array()


func _apply_live(pts: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array, closed: bool, id := "") -> void:
	if id == "":
		id = _before.get("id", "")
	if ins.size() != pts.size():
		ins = PackedVector2Array()
		ins.resize(pts.size())
	if outs.size() != pts.size():
		outs = PackedVector2Array()
		outs.resize(pts.size())
	state.document.set_node_props(id, DesignNode.path_props(pts, ins, outs, closed))


# --- Snapping ---------------------------------------------------------------

## Snaps `p` (in the reference frame) to other layers and the path's own
## points, rounds it to the pixel grid, and records guides for it. Snapping
## only happens while the reference frame lines up with the page and Ctrl is
## not held.
func _snap_ref(p: Vector2, enabled := true, snap_x := true, snap_y := true) -> Vector2:
	_guides = []
	var aligned := CanvasView._is_axis_aligned(_ref_xf)
	if not enabled or not _snap_on or _snapper == null or not aligned:
		return canvas._px(p) if aligned else p.round()
	var w := _snapper.snap_point(_ref_xf * p, snap_x, snap_y)
	var out := canvas._px(_ref_xf.affine_inverse() * w)
	_guides = _snapper.guides_for_point(_ref_xf * out)
	return out


## Targets while drawing: other layers, and the points already placed.
func _pen_snapper() -> Snapping:
	var own := PackedVector2Array()
	for p in _pts:
		own.append(_ref_xf * p)
	return canvas.make_point_snapper([_pen_id] if _pen_id != "" else [], own)


## Targets while editing points: other layers, and the path's points that
## are not in `moving` (indices).
func _edit_snapper(moving: Array) -> Snapping:
	var node := state.get_editing_node()
	if node == null:
		return null
	var own := PackedVector2Array()
	for i in _base_pts.size():
		if not moving.has(i):
			own.append(_ref_xf * _base_pts[i])
	return canvas.make_point_snapper([node.id], own)


## The point a points drag snaps by: the one pressed, else the first selected.
func _lead_point() -> int:
	var node := state.get_editing_node()
	if node:
		var pressed := _point_at(_node_scr(node, _press_world))
		if pressed >= 0 and state.point_selection.has(pressed):
			return pressed
	for i in state.point_selection:
		if i < _base_pts.size():
			return i
	return -1


# --- Point editing ----------------------------------------------------------

func _edit_press(mb: InputEventMouseButton, world: Vector2) -> void:
	var node := state.get_editing_node()
	if node == null:
		return
	var screen := mb.position
	_load_base(node)
	_before = state.snapshot([node.id])

	var handle := _handle_at(screen)
	if handle.size() > 0:
		_handle_index = handle[0]
		_handle_is_in = handle[1]
		var own: Vector2 = _base_ins[_handle_index] if _handle_is_in else _base_outs[_handle_index]
		var other: Vector2 = _base_outs[_handle_index] if _handle_is_in else _base_ins[_handle_index]
		_mirror = PathGeometry.handles_aligned(own, other)
		_mirror_length = _mirror and is_equal_approx(own.length(), other.length())
		_mode = Mode.HANDLE
		return

	var index := _point_at(screen)
	if index >= 0:
		if mb.double_click:
			toggle_point_smooth(index)
			_before = {}
			return
		if mb.is_command_or_control_pressed():
			state.set_point_selection([index])
			_handle_index = index
			_mode = Mode.BEND
			return
		if mb.shift_pressed:
			var sel := state.point_selection.duplicate()
			if sel.has(index):
				sel.erase(index)
			else:
				sel.append(index)
			state.set_point_selection(sel)
			if not sel.has(index):
				return
		elif not state.point_selection.has(index):
			state.set_point_selection([index])
		_mode = Mode.POINTS
		return

	var seg := _segment_at(world)
	if seg.size() > 0:
		if mb.double_click:
			insert_point(seg[0], seg[1])
			_before = {}
			return
		var a: int = seg[0]
		var b: int = node.path_neighbors(a)[1]
		if mb.shift_pressed:
			var sel := state.point_selection.duplicate()
			for i in [a, b]:
				if not sel.has(i):
					sel.append(i)
			state.set_point_selection(sel)
		else:
			state.set_point_selection([a, b])
		_mode = Mode.POINTS
		return

	if mb.double_click:
		state.exit_path_edit()
		_before = {}
		return
	_marquee_base = state.point_selection.duplicate() if mb.shift_pressed else []
	if not mb.shift_pressed:
		state.set_point_selection([])
	_mode = Mode.MARQUEE


func _load_base(node: DesignNode) -> void:
	_base_pts = node.get_path_world_points()
	_base_ins = node.path_in.duplicate()
	_base_outs = node.path_out.duplicate()


func _commit_edit_geometry(pts: PackedVector2Array, ins: PackedVector2Array, outs: PackedVector2Array) -> void:
	var node := state.get_editing_node()
	if node:
		state.document.set_node_props(node.id, node.path_props_keep(pts, ins, outs, node.path_closed, _ref_rect))


func _drag_points(world: Vector2, constrain: bool) -> void:
	var delta := world - _press_world
	if constrain:
		if absf(delta.x) > absf(delta.y):
			delta.y = 0.0
		else:
			delta.x = 0.0
	# The point under the pointer (or the first selected one) snaps, and the
	# rest of the selection follows it.
	var lead := _lead_point()
	if lead >= 0:
		if _snapper == null:
			_snapper = _edit_snapper(state.point_selection)
		var start := _base_pts[lead]
		var moved := _snap_ref(start + delta, true, not (constrain and delta.x == 0.0), not (constrain and delta.y == 0.0))
		delta = moved - start
	else:
		delta = delta.round() if canvas.snap_to_pixel_grid else delta
	var pts := _base_pts.duplicate()
	for i in state.point_selection:
		if i < pts.size():
			pts[i] += delta
	_commit_edit_geometry(pts, _base_ins, _base_outs)


func _drag_handle(world: Vector2, snap: bool, independent: bool) -> void:
	var i := _handle_index
	var anchor := _base_pts[i]
	if _snapper == null:
		_snapper = _edit_snapper([])
	var p := _snap_ref(world, not snap)
	if snap:
		p = canvas._px(PathGeometry.snap_angle(anchor, world))
	var h := p - anchor
	var ins := _base_ins.duplicate()
	var outs := _base_outs.duplicate()
	if _handle_is_in:
		ins[i] = h
		if _mirror and not independent:
			outs[i] = PathGeometry.mirror(h, _base_outs[i], _mirror_length)
	else:
		outs[i] = h
		if _mirror and not independent:
			ins[i] = PathGeometry.mirror(h, _base_ins[i], _mirror_length)
	_commit_edit_geometry(_base_pts, ins, outs)


## Ctrl-drag on a point pulls out a pair of mirrored handles.
func _drag_bend(world: Vector2, snap: bool) -> void:
	var i := _handle_index
	var anchor := _base_pts[i]
	if _snapper == null:
		_snapper = _edit_snapper([])
	var p := _snap_ref(world, not snap)
	if snap:
		p = canvas._px(PathGeometry.snap_angle(anchor, world))
	var ins := _base_ins.duplicate()
	var outs := _base_outs.duplicate()
	outs[i] = p - anchor
	ins[i] = anchor - p
	_commit_edit_geometry(_base_pts, ins, outs)


func _drag_marquee(pos: Vector2) -> void:
	_marquee_rect = Rect2(_press_screen, pos - _press_screen).abs()
	var node := state.get_editing_node()
	if node == null:
		return
	var sel := _marquee_base.duplicate()
	var pts := node.get_path_world_points()
	for i in pts.size():
		if _marquee_rect.has_point(_node_scr(node, pts[i])) and not sel.has(i):
			sel.append(i)
	state.set_point_selection(sel)


## Switches a vertex between a sharp corner and a smooth point.
func toggle_point_smooth(index: int) -> void:
	var node := state.get_editing_node()
	if node == null or index < 0 or index >= node.path_points.size():
		return
	var pts := node.get_path_world_points()
	var ins := node.path_in.duplicate()
	var outs := node.path_out.duplicate()
	if ins[index] != Vector2.ZERO or outs[index] != Vector2.ZERO:
		ins[index] = Vector2.ZERO
		outs[index] = Vector2.ZERO
	else:
		var r := node.subpath_of(index)
		var smooth := PathGeometry.smooth_handles(pts.slice(r[0], r[0] + r[1]), r[2])
		ins[index] = smooth[0][index - r[0]].round()
		outs[index] = smooth[1][index - r[0]].round()
		if ins[index] == Vector2.ZERO and outs[index] == Vector2.ZERO:
			return # An end point of an open path has no neighbour to curve towards.
	var before := state.snapshot([node.id])
	state.commit_props("Change point type", before, {node.id: node.path_props_keep(pts, ins, outs, node.path_closed)})
	state.set_point_selection([index])


## Adds a vertex on segment `seg_index` at parameter t without changing the
## shape of the curve.
func insert_point(seg_index: int, t: float) -> void:
	var node := state.get_editing_node()
	if node == null:
		return
	var pts := node.get_path_world_points()
	var ins := node.path_in.duplicate()
	var outs := node.path_out.duplicate()
	var j: int = node.path_neighbors(seg_index)[1]
	if j < 0:
		return
	var seg := [pts[seg_index], pts[seg_index] + outs[seg_index], pts[j] + ins[j], pts[j]]
	var new_index := seg_index + 1
	var subpaths := []
	if node.has_subpaths():
		var r := node.subpath_of(seg_index)
		for entry in node.path_subpaths:
			subpaths.append(entry.duplicate())
		subpaths[node.get_subpath_ranges().find(r)][0] += 1
	if PathGeometry.is_straight(seg):
		var p: Vector2 = seg[0].lerp(seg[3], t).round()
		pts.insert(new_index, p)
		ins.insert(new_index, Vector2.ZERO)
		outs.insert(new_index, Vector2.ZERO)
	else:
		var halves := PathGeometry.split(seg, t)
		var left: Array = halves[0]
		var right: Array = halves[1]
		var mid: Vector2 = left[3]
		outs[seg_index] = left[1] - left[0]
		ins[j] = right[2] - right[3]
		pts.insert(new_index, mid)
		ins.insert(new_index, left[2] - mid)
		outs.insert(new_index, right[1] - mid)
	var before := state.snapshot([node.id])
	state.commit_props("Add point", before, {node.id: node.path_props_keep(pts, ins, outs, node.path_closed, Rect2(), subpaths)})
	state.set_point_selection([new_index])


func _point_at(screen: Vector2) -> int:
	var node := state.get_editing_node()
	if node == null:
		return -1
	var pts := node.get_path_world_points()
	var best := -1
	var best_d := POINT_GRAB
	for i in pts.size():
		var d := _node_scr(node, pts[i]).distance_to(screen)
		if d <= best_d:
			best_d = d
			best = i
	return best


## Handles that are visible: those of selected points and the neighbouring
## handles facing them. Returns [index, is_in] or [].
func _visible_handles(node: DesignNode) -> Array:
	var out := []
	var n := node.path_points.size()
	for i in state.point_selection:
		if i >= n:
			continue
		out.append([i, true])
		out.append([i, false])
		var around := node.path_neighbors(i)
		var prev: int = around[0]
		var next: int = around[1]
		if prev >= 0:
			out.append([prev, false])
		if next >= 0:
			out.append([next, true])
	var clean := []
	for h in out:
		var v: Vector2 = node.path_in[h[0]] if h[1] else node.path_out[h[0]]
		if v != Vector2.ZERO and not clean.has(h):
			clean.append(h)
	return clean


func _handle_at(screen: Vector2) -> Array:
	var node := state.get_editing_node()
	if node == null:
		return []
	var pts := node.get_path_world_points()
	for h in _visible_handles(node):
		var v: Vector2 = node.path_in[h[0]] if h[1] else node.path_out[h[0]]
		if _node_scr(node, pts[h[0]] + v).distance_to(screen) <= POINT_GRAB:
			return h
	return []


## Segment under `world`: returns [segment index, t] or [].
func _segment_at(world: Vector2) -> Array:
	var node := state.get_editing_node()
	if node == null:
		return []
	var pts := node.get_path_world_points()
	var best := []
	var best_d := SEGMENT_GRAB / canvas.zoom
	for pair in node.get_segment_pairs():
		var i: int = pair[0]
		var j: int = pair[1]
		var seg := [pts[i], pts[i] + node.path_out[i], pts[j] + node.path_in[j], pts[j]]
		var r := PathGeometry.closest_on_segment(seg, world)
		if r[0] <= best_d:
			best_d = r[0]
			best = [i, r[1]]
	return best


# --- Keys -------------------------------------------------------------------

## Keys for the pen session and point editing. Returns true if handled.
func key(k: InputEventKey) -> bool:
	if not k.pressed:
		return false
	var cmd := k.is_command_or_control_pressed()
	if is_drawing():
		match k.keycode:
			KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE:
				finish_pen(true)
				return true
			KEY_BACKSPACE, KEY_DELETE:
				remove_last_pen_point()
				return true
			KEY_Z:
				if cmd and not k.shift_pressed:
					remove_last_pen_point()
					return true
		return false
	if state.is_editing_path():
		if _mode != Mode.NONE:
			return k.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]
		match k.keycode:
			KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE:
				state.exit_path_edit()
				state.set_tool(AppState.Tool.MOVE)
				return true
			KEY_BACKSPACE, KEY_DELETE:
				if not cmd:
					state.delete_points()
					return true
			KEY_A:
				if cmd:
					select_all_points()
					return true
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
				if not cmd:
					var step := 10.0 if k.shift_pressed else 1.0
					var dir := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
					state.nudge_points(dir[k.keycode] * step)
					return true
		return false
	if (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER) and not cmd and state.selection.size() == 1:
		var node := state.document.get_node_by_id(state.selection[0])
		if node and can_edit_points(node):
			state.edit_points(node.id)
			return true
	return false


## Vector layers, and shapes that point editing turns into one. Shapes with
## an image fill keep double-click for cropping.
static func can_edit_points(node: DesignNode) -> bool:
	if node.is_vector():
		return true
	return DesignNode.PATH_CONVERTIBLE_TYPES.has(node.type) and not node.has_image_fill()


func select_all_points() -> void:
	var node := state.get_editing_node()
	if node:
		state.set_point_selection(range(node.path_points.size()))


# --- Drawing ----------------------------------------------------------------

func draw_overlay() -> void:
	if is_drawing():
		_draw_pen_overlay()
		_draw_hint("Click for corners, drag for curves · Enter to finish")
	elif state.is_editing_path():
		_draw_edit_overlay()
		_draw_hint("Editing points · Enter to finish")
	if _mode == Mode.MARQUEE and _moved:
		canvas.draw_rect(_marquee_rect, Color(ACCENT, 0.08))
		canvas.draw_rect(_marquee_rect, ACCENT, false, 1.0)
	canvas.draw_guide_lines(_guides)


func _draw_pen_overlay() -> void:
	var screen_pts := PackedVector2Array()
	for p in PathGeometry.flatten(_pts, _ins, _outs, _closed):
		screen_pts.append(_ref_scr(p))
	if _closed and screen_pts.size() > 1:
		screen_pts.append(screen_pts[0])
	if screen_pts.size() > 1:
		canvas.draw_polyline(screen_pts, ACCENT, 1.0, true)
	# Preview of the next segment.
	if _mode == Mode.NONE and _hover_screen.x >= 0.0 and not _closed and not _pts.is_empty():
		var last := _pts.size() - 1
		var target := hover_target()
		var snap_close := _pts.size() >= 2 and _ref_scr(_pts[0]).distance_to(_hover_screen) <= CLOSE_GRAB
		if snap_close:
			target = _pts[0]
		else:
			canvas.draw_guide_lines(_hover_guides)
		var seg := [_pts[last], _pts[last] + _outs[last], target + (_ins[0] if snap_close else Vector2.ZERO), target]
		var preview := PackedVector2Array()
		for s in PathGeometry.FLATTEN_STEPS + 1:
			preview.append(_ref_scr(PathGeometry.cubic_point(seg, float(s) / PathGeometry.FLATTEN_STEPS)))
		canvas.draw_polyline(preview, Color(ACCENT, 0.7), 1.0, true)
		if snap_close:
			canvas.draw_arc(_ref_scr(_pts[0]), POINT_RADIUS + 3.0, 0.0, TAU, 24, ACCENT, 1.5, true)
	# Handles of the point being dragged, or the last point.
	var show := _drag_index if _drag_index >= 0 else _pts.size() - 1
	if show >= 0 and show < _pts.size():
		_draw_handles_of(_pts[show], _ins[show], _outs[show])
	for i in _pts.size():
		_draw_point(_ref_scr(_pts[i]), i == show)


## Where the next pen point would go if clicked now, snapped like a click.
## Also sets the guides shown for it.
func hover_target() -> Vector2:
	var raw := _ref_xf.affine_inverse() * canvas.screen_to_world(_hover_screen)
	var keep := _guides
	_snapper = _pen_snapper()
	_snap_on = not Input.is_key_pressed(KEY_CTRL)
	var target := _snap_ref(raw)
	_hover_guides = _guides
	_guides = keep
	_snapper = null
	return target


func _draw_edit_overlay() -> void:
	var node := state.get_editing_node()
	if node == null:
		return
	var ranges := node.get_subpath_ranges()
	var lines := node.get_path_polylines()
	for k in lines.size():
		var screen_pts := PackedVector2Array()
		for p in lines[k]:
			screen_pts.append(_node_scr(node, p))
		if ranges[k][2] and screen_pts.size() > 1:
			screen_pts.append(screen_pts[0])
		if screen_pts.size() > 1:
			canvas.draw_polyline(screen_pts, ACCENT, 1.0, true)
	var pts := node.get_path_world_points()
	for h in _visible_handles(node):
		var v: Vector2 = node.path_in[h[0]] if h[1] else node.path_out[h[0]]
		var a := _node_scr(node, pts[h[0]])
		var b := _node_scr(node, pts[h[0]] + v)
		canvas.draw_line(a, b, ACCENT, 1.0, true)
		_draw_handle_knob(b)
	for i in pts.size():
		_draw_point(_node_scr(node, pts[i]), state.point_selection.has(i))


func _draw_handles_of(p: Vector2, h_in: Vector2, h_out: Vector2) -> void:
	var a := _ref_scr(p)
	for h in [h_in, h_out]:
		if h != Vector2.ZERO:
			var b := _ref_scr(p + h)
			canvas.draw_line(a, b, ACCENT, 1.0, true)
			_draw_handle_knob(b)


func _ref_scr(p: Vector2) -> Vector2:
	return canvas.world_to_screen(_ref_xf * p)


func _node_scr(node: DesignNode, p: Vector2) -> Vector2:
	return canvas.world_to_screen(node.get_transform() * p)


func _draw_point(p: Vector2, selected: bool) -> void:
	canvas.draw_circle(p, POINT_RADIUS + 1.0, ACCENT)
	canvas.draw_circle(p, POINT_RADIUS, ACCENT if selected else Color.WHITE)


func _draw_handle_knob(p: Vector2) -> void:
	# Diamond-shaped knobs keep handles distinct from points.
	var r := HANDLE_RADIUS + 0.5
	var outer := PackedVector2Array([p + Vector2(0, -r - 1), p + Vector2(r + 1, 0), p + Vector2(0, r + 1), p + Vector2(-r - 1, 0)])
	var inner := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
	canvas.draw_colored_polygon(outer, ACCENT)
	canvas.draw_colored_polygon(inner, Color.WHITE)


func _draw_hint(text: String) -> void:
	var font := canvas.get_theme_default_font()
	var fs := 11
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var box_size := text_size + Vector2(20, 10)
	var box := Rect2(Vector2((canvas.size.x - box_size.x) * 0.5, 12.0).round(), box_size)
	canvas.draw_style_box(UiTheme.box(Color(0.12, 0.12, 0.12, 0.9), 6, 0, 0), box)
	canvas.draw_string(font, box.position + Vector2(10, 5 + font.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
