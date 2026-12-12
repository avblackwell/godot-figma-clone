class_name CanvasView
extends Control
## The infinite canvas. Draws the document and handles navigation (scroll to
## pan, Ctrl/Cmd+scroll or pinch to zoom, Space/middle-drag or Hand tool to
## pan) and the editing tools (select, move, resize, marquee, draw shapes and
## frames, place images, crop image fills). Frames clip their children by
## intersecting outlines with the frame's outline, so clipping needs no extra
## render passes.

signal view_changed
signal context_menu_requested(screen_position: Vector2)

const MIN_ZOOM := 0.02
const MAX_ZOOM := 256.0
const ZOOM_STEP := 1.15
const HANDLE_SIZE := 7.0
const HANDLE_GRAB := 6.0
const HIT_TOLERANCE := 4.0 # screen pixels
const DRAG_THRESHOLD := 3.0 # screen pixels before a press becomes a drag
const PIXEL_GRID_MIN_ZOOM := 8.0
const ACCENT := UiTheme.ACCENT
const GRID_COLOR := Color(0, 0, 0, 0.07)
const HANDLE_LINE_START := 100
const HANDLE_LINE_END := 101
const FRAME_LABEL_SIZE := 11
const FRAME_LABEL_GAP := 4.0

enum Drag { NONE, PAN, MOVE, RESIZE, MARQUEE, CREATE, PLACE, CROP_MOVE, CROP_SCALE }

const PLACE_PREVIEW_SIZE := 56.0
const CROP_GHOST_ALPHA := 0.35

var state: AppState
var zoom := 1.0
## Screen position of the document origin.
var pan := Vector2.ZERO
## Called with each key event the canvas receives; returns true if handled.
var shortcut_handler: Callable
var show_rulers := false:
	set(v):
		show_rulers = v
		_view_updated()
var outline_mode := false:
	set(v):
		outline_mode = v
		_view_updated()
var show_pixel_grid := true:
	set(v):
		show_pixel_grid = v
		_view_updated()

var _drag := Drag.NONE
var _drag_active := false
var _press_screen := Vector2.ZERO
var _press_world := Vector2.ZERO
var _last_screen := Vector2.ZERO
var _before := {}
## The layers being moved or resized; _before also holds their descendants.
var _roots := []
## Document state at the start of a drag that may change structure.
var _structure_before := {}
## Frame that dragged layers would move into (outlined while dragging).
var _drop_target_id := ""
## A press on a top-level frame's background: selects the frame if released
## without dragging, otherwise draws a marquee inside it.
var _click_select_id := ""
var _marquee_parent := ""
var _handle := -1
var _start_bounds := Rect2()
var _creating_id := ""
var _duplicating := false
var _marquee_base := []
var _marquee_rect := Rect2()
var _hover_id := ""
var _space_held := false
var _centered := false
var _mouse_screen := Vector2(-1, -1)
## Layer whose image fill is being cropped on the canvas, or "".
var _crop_id := ""
var _crop_shown := Rect2()


func setup(p_state: AppState) -> void:
	state = p_state
	state.document.changed.connect(queue_redraw)
	state.document.current_page_changed.connect(_restore_page_view)
	state.selection_changed.connect(queue_redraw)
	state.tool_changed.connect(func(_t): end_crop_edit(); _update_cursor(); queue_redraw())
	state.selection_changed.connect(func():
		if _crop_id != "" and state.selection != [_crop_id]:
			end_crop_edit())
	state.document.reset.connect(end_crop_edit)


func _ready() -> void:
	focus_mode = FOCUS_ALL
	clip_contents = true


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			if not _centered and size.x > 0.0:
				_centered = true
				reset_view()
		NOTIFICATION_MOUSE_EXIT:
			_mouse_screen = Vector2(-1, -1)
			if _hover_id != "" or (state and state.tool == AppState.Tool.IMAGE):
				_hover_id = ""
				queue_redraw()


func is_dragging() -> bool:
	return _drag != Drag.NONE


func set_space_held(held: bool) -> void:
	if _space_held != held:
		_space_held = held
		_update_cursor()


# --- View -------------------------------------------------------------------

func world_to_screen(p: Vector2) -> Vector2:
	return p * zoom + pan


func screen_to_world(p: Vector2) -> Vector2:
	return (p - pan) / zoom


func zoom_at(screen_point: Vector2, new_zoom: float) -> void:
	new_zoom = clampf(new_zoom, MIN_ZOOM, MAX_ZOOM)
	var world := screen_to_world(screen_point)
	zoom = new_zoom
	pan = screen_point - world * zoom
	_view_updated()


func zoom_in() -> void:
	zoom_at(size * 0.5, zoom * 2.0 if zoom >= 1.0 else zoom * 1.5)


func zoom_out() -> void:
	zoom_at(size * 0.5, zoom * 0.5 if zoom > 1.0 else zoom / 1.5)


func set_zoom_centered(new_zoom: float) -> void:
	zoom_at(size * 0.5, new_zoom)


## Origin at the centre of the view, 100%.
func reset_view() -> void:
	zoom = 1.0
	pan = (size * 0.5).round()
	_view_updated()


func zoom_to_fit() -> void:
	if state.document.nodes.all(func(n): return not n.visible):
		reset_view()
		return
	zoom_to_rect(state.document.get_content_bounds())


func zoom_to_selection() -> void:
	if state.selection.is_empty():
		zoom_to_fit()
		return
	zoom_to_rect(state.get_selection_bounds(false))


func zoom_to_rect(bounds: Rect2) -> void:
	if size.x <= 0.0:
		return
	var margin := 64.0
	var avail := (size - Vector2(margin, margin) * 2.0).max(Vector2.ONE)
	var extent := bounds.size.max(Vector2.ONE)
	zoom = clampf(minf(avail.x / extent.x, avail.y / extent.y), MIN_ZOOM, MAX_ZOOM)
	pan = size * 0.5 - bounds.get_center() * zoom
	_view_updated()


## Each page keeps its own view: return to where you were on that page, or
## fit its contents on the first visit.
func _restore_page_view() -> void:
	var page := state.document.current_page
	_hover_id = ""
	if page.has_view:
		zoom = page.view_zoom
		pan = page.view_pan
		_view_updated()
	elif size.x > 0.0 and not state.document.nodes.is_empty():
		zoom_to_fit()
	else:
		reset_view()


func _view_updated() -> void:
	var page := state.document.current_page
	page.has_view = true
	page.view_zoom = zoom
	page.view_pan = pan
	queue_redraw()
	view_changed.emit()


# --- Input ------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_on_mouse_button(event)
		accept_event()
	elif event is InputEventMouseMotion:
		_on_mouse_motion(event)
	elif event is InputEventPanGesture:
		var g := event as InputEventPanGesture
		if g.is_command_or_control_pressed():
			zoom_at(g.position, zoom * pow(ZOOM_STEP, -g.delta.y))
		else:
			pan -= g.delta * 20.0
			_view_updated()
		accept_event()
	elif event is InputEventMagnifyGesture:
		var m := event as InputEventMagnifyGesture
		zoom_at(m.position, zoom * m.factor)
		accept_event()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if _crop_id != "" and k.pressed and k.keycode in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
			end_crop_edit()
			accept_event()
			return
		if shortcut_handler.is_valid() and shortcut_handler.call(event):
			accept_event()


func _on_mouse_button(mb: InputEventMouseButton) -> void:
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			if mb.pressed:
				_on_wheel(mb)
		MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				_begin(Drag.PAN, mb.position)
			elif _drag == Drag.PAN:
				_finish_drag()
		MOUSE_BUTTON_LEFT:
			if mb.pressed:
				grab_focus()
				if _drag != Drag.NONE:
					return
				if _space_held or state.tool == AppState.Tool.HAND:
					_begin(Drag.PAN, mb.position)
				else:
					_on_left_press(mb)
			elif _drag != Drag.NONE:
				_finish_drag()
		MOUSE_BUTTON_RIGHT:
			if mb.pressed and _drag == Drag.NONE:
				grab_focus()
				var hit := _pick(mb.position, mb.is_command_or_control_pressed())
				if hit and not state.is_selected(hit.id):
					state.set_selection([hit.id])
				elif hit == null:
					state.clear_selection()
				context_menu_requested.emit(get_screen_transform() * mb.position)


func _on_wheel(mb: InputEventMouseButton) -> void:
	var f := mb.factor if mb.factor > 0.0 else 1.0
	var vertical := mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN
	if mb.is_command_or_control_pressed() and vertical:
		var up := mb.button_index == MOUSE_BUTTON_WHEEL_UP
		zoom_at(mb.position, zoom * pow(ZOOM_STEP, f if up else -f))
		return
	var step := 40.0 * f
	var d := Vector2.ZERO
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			d.y = step
		MOUSE_BUTTON_WHEEL_DOWN:
			d.y = -step
		MOUSE_BUTTON_WHEEL_LEFT:
			d.x = step
		MOUSE_BUTTON_WHEEL_RIGHT:
			d.x = -step
	if mb.shift_pressed:
		d = Vector2(d.y, d.x)
	pan += d
	_view_updated()


func _begin(kind: Drag, screen: Vector2) -> void:
	_drag = kind
	_drag_active = false
	_press_screen = screen
	_last_screen = screen
	_press_world = screen_to_world(screen)
	_update_cursor()


func _pick(screen: Vector2, deep := false) -> DesignNode:
	var label_hit := _frame_label_at(screen)
	if label_hit:
		return label_hit
	return state.pick_at(screen_to_world(screen), HIT_TOLERANCE / zoom, deep)


func _on_left_press(mb: InputEventMouseButton) -> void:
	if AppState.is_shape_tool(state.tool):
		_begin_create(mb.position)
		return
	if state.tool == AppState.Tool.IMAGE:
		_begin(Drag.PLACE, mb.position)
		_creating_id = ""
		return
	if _crop_id != "":
		if _begin_crop_drag(mb.position):
			return
		end_crop_edit()
	var handle := _handle_at(mb.position)
	if handle != -1:
		_begin(Drag.RESIZE, mb.position)
		_handle = handle
		_roots = state.get_editable_ids()
		_before = state.snapshot_subtrees(_roots)
		_start_bounds = state.get_selection_bounds()
		return
	if mb.double_click and not mb.shift_pressed:
		# Double-click goes one level into the selected frame or group.
		var child := state.pick_child_at(screen_to_world(mb.position), HIT_TOLERANCE / zoom)
		if child:
			state.set_selection([child.id])
			_begin_move(mb)
			return
		# Double-clicking a selected image layer crops its image.
		var selected := state.get_selected_nodes()
		if selected.size() == 1 and selected[0].has_image_fill() and selected[0].hit_test(screen_to_world(mb.position), HIT_TOLERANCE / zoom):
			begin_crop_edit(selected[0].id)
			return
	var on_label := _frame_label_at(mb.position) != null
	var hit := _pick(mb.position, mb.is_command_or_control_pressed())
	if hit and not on_label and _is_see_through_frame(hit) and not state.is_selected(hit.id) and not mb.shift_pressed:
		# Pressing a top-level frame's background starts a marquee inside it;
		# a plain click still selects the frame.
		_begin(Drag.MARQUEE, mb.position)
		_marquee_base = []
		_marquee_parent = hit.id
		_click_select_id = hit.id
		state.clear_selection()
		return
	if hit:
		if mb.shift_pressed:
			state.toggle_selected(hit.id)
			if not state.is_selected(hit.id):
				return
		elif not state.is_selected(hit.id):
			state.set_selection([hit.id])
		_begin_move(mb)
	else:
		_begin(Drag.MARQUEE, mb.position)
		_marquee_parent = ""
		_marquee_base = state.selection.duplicate() if mb.shift_pressed else []
		if not mb.shift_pressed:
			state.clear_selection()


func _begin_move(mb: InputEventMouseButton) -> void:
	_begin(Drag.MOVE, mb.position)
	_duplicating = mb.alt_pressed
	_roots = state.get_editable_ids()
	_before = state.snapshot_subtrees(_roots)
	_structure_before = state.capture()


## Top-level frames with children act like artboards: clicking their empty
## background does not grab them.
func _is_see_through_frame(node: DesignNode) -> bool:
	return node.is_frame() and node.parent_id == "" and not state.document.get_children(node.id).is_empty()


func _on_mouse_motion(mm: InputEventMouseMotion) -> void:
	var pos := mm.position
	_mouse_screen = pos
	if state.tool == AppState.Tool.IMAGE:
		queue_redraw()
	if _drag == Drag.NONE:
		_update_hover(pos)
		return
	if _drag == Drag.PAN:
		pan += pos - _last_screen
		_last_screen = pos
		_view_updated()
		return
	if not _drag_active:
		if pos.distance_to(_press_screen) < DRAG_THRESHOLD:
			return
		_drag_active = true
		if _drag == Drag.MOVE and _duplicating:
			_start_duplicate_drag()
	var world := screen_to_world(pos)
	match _drag:
		Drag.MOVE:
			_drag_move(world, mm.shift_pressed)
		Drag.RESIZE:
			_drag_resize(world, mm.shift_pressed, mm.alt_pressed)
		Drag.MARQUEE:
			_drag_marquee(pos)
		Drag.CREATE:
			_drag_create(world, mm.shift_pressed, mm.alt_pressed)
		Drag.PLACE:
			_drag_place(world, mm.alt_pressed)
		Drag.CROP_MOVE, Drag.CROP_SCALE:
			_drag_crop(world, mm.alt_pressed)
	_last_screen = pos
	queue_redraw()


func _finish_drag() -> void:
	var kind := _drag
	var was_active := _drag_active
	_drag = Drag.NONE
	_drag_active = false
	match kind:
		Drag.MOVE:
			if was_active:
				_reparent_dragged()
				state.commit_structure("Duplicate" if _duplicating else "Move", _structure_before)
				state.set_selection(_roots)
		Drag.RESIZE:
			if was_active:
				state.commit_props("Resize", _before, state.snapshot(_before.keys()), true)
		Drag.CREATE:
			_finish_create(was_active)
		Drag.MARQUEE:
			if not was_active and _click_select_id != "":
				state.set_selection([_click_select_id])
		Drag.PLACE:
			_finish_place(was_active)
		Drag.CROP_MOVE, Drag.CROP_SCALE:
			if was_active:
				state.commit_props("Crop image", _before, state.snapshot(_before.keys()), true)
	_before = {}
	_roots = []
	_structure_before = {}
	_drop_target_id = ""
	_click_select_id = ""
	_handle = -1
	_duplicating = false
	_marquee_rect = Rect2()
	_update_cursor()
	queue_redraw()


# --- Move / duplicate -------------------------------------------------------

## Alt-drag: leave the originals in place and drag copies placed above them.
func _start_duplicate_drag() -> void:
	_roots = state.insert_copies(_roots, Vector2.ZERO)
	_before = state.snapshot_subtrees(_roots)
	state.set_selection(_roots)


func _drag_move(world: Vector2, constrain: bool) -> void:
	var delta := world - _press_world
	if constrain:
		if absf(delta.x) > absf(delta.y):
			delta.y = 0.0
		else:
			delta.x = 0.0
	# Keep whole-pixel positions for the dragged layers.
	if not _roots.is_empty() and _before.has(_roots[0]):
		var first := Vector2(float(_before[_roots[0]]["x"]), float(_before[_roots[0]]["y"]))
		delta = (first + delta).round() - first
	state.apply_live(AppState.move_subtrees(_before, _roots, delta))
	var target := _drop_target(world)
	_drop_target_id = target.id if target else ""


## The frame the dragged layers would land in, or null for the page. Layers
## inside groups stay in their group.
func _drop_target(world: Vector2) -> DesignNode:
	return state.frame_at(world, _before)


## Moves dragged layers into the frame under the pointer, or out onto the
## page, the way frames adopt layers dropped on them.
func _reparent_dragged() -> void:
	var target := _drop_target(screen_to_world(_last_screen))
	var target_id := target.id if target else ""
	var moving := _roots.filter(func(id):
		var node := state.document.get_node_by_id(id)
		if node == null or node.parent_id == target_id:
			return false
		var parent := state.document.get_parent(node)
		return parent == null or not parent.is_group())
	if moving.is_empty():
		return
	for id in moving:
		state.document.set_node_props(id, {"parent_id": target_id})
	# Adopted layers go to the front of their new container.
	var order := state.document.get_order()
	var block := []
	for id in moving:
		block.append(id)
		block.append_array(state.document.get_descendant_ids(id))
	state.document.set_order(order.filter(func(id): return not block.has(id)) + block)
	state.document.set_order(state.document.get_tree_order())


# --- Resize -----------------------------------------------------------------

func _drag_resize(world: Vector2, keep_aspect: bool, from_center: bool) -> void:
	var p := world.round()
	if _handle == HANDLE_LINE_START or _handle == HANDLE_LINE_END:
		var id: String = _before.keys()[0]
		var d: Dictionary = _before[id]
		var start := Vector2(float(d["x"]), float(d["y"]))
		var end := start + Vector2(float(d["width"]), float(d["height"]))
		var anchor := end if _handle == HANDLE_LINE_START else start
		if keep_aspect:
			p = _snap_angle(anchor, p)
		if _handle == HANDLE_LINE_START:
			state.document.set_node_props(id, {"x": p.x, "y": p.y, "width": end.x - p.x, "height": end.y - p.y})
		else:
			state.document.set_node_props(id, {"width": p.x - start.x, "height": p.y - start.y})
		return

	var ob := _start_bounds
	var c := ob.get_center()
	var l := ob.position.x
	var t := ob.position.y
	var r := ob.end.x
	var b := ob.end.y
	var moves_left := _handle in [0, 6, 7]
	var moves_right := _handle in [2, 3, 4]
	var moves_top := _handle in [0, 1, 2]
	var moves_bottom := _handle in [4, 5, 6]
	if moves_left:
		l = p.x
		if from_center:
			r = 2.0 * c.x - p.x
	if moves_right:
		r = p.x
		if from_center:
			l = 2.0 * c.x - p.x
	if moves_top:
		t = p.y
		if from_center:
			b = 2.0 * c.y - p.y
	if moves_bottom:
		b = p.y
		if from_center:
			t = 2.0 * c.y - p.y
	if keep_aspect and ob.size.x > 0.0 and ob.size.y > 0.0:
		var w := r - l
		var h := b - t
		var sx := absf(w) / ob.size.x
		var sy := absf(h) / ob.size.y
		var s := maxf(sx, sy)
		if _handle == 1 or _handle == 5:
			s = sy
		elif _handle == 3 or _handle == 7:
			s = sx
		w = _sign1(w) * ob.size.x * s
		h = _sign1(h) * ob.size.y * s
		var moves_x := moves_left or moves_right
		var moves_y := moves_top or moves_bottom
		if from_center or not moves_x:
			l = c.x - w * 0.5
			r = c.x + w * 0.5
		elif moves_left:
			l = r - w
		else:
			r = l + w
		if from_center or not moves_y:
			t = c.y - h * 0.5
			b = c.y + h * 0.5
		elif moves_top:
			t = b - h
		else:
			b = t + h
	var new_bounds := Rect2(l, t, r - l, b - t).abs()
	state.apply_live(AppState.resize_subtrees(_before, _roots, ob, new_bounds))


static func _sign1(v: float) -> float:
	return -1.0 if v < 0.0 else 1.0


static func _snap_angle(anchor: Vector2, p: Vector2) -> Vector2:
	var rel := p - anchor
	if rel == Vector2.ZERO:
		return p
	var a := snappedf(rel.angle(), PI / 4.0)
	return (anchor + Vector2.from_angle(a) * rel.length()).round()


## Handle positions around `r`, clockwise from top-left:
## 0 top-left, 1 top, 2 top-right, 3 right, 4 bottom-right, 5 bottom,
## 6 bottom-left, 7 left.
static func _handle_points(r: Rect2) -> PackedVector2Array:
	var a := r.position
	var e := r.end
	var c := r.get_center()
	return PackedVector2Array([a, Vector2(c.x, a.y), Vector2(e.x, a.y), Vector2(e.x, c.y), e, Vector2(c.x, e.y), Vector2(a.x, e.y), Vector2(a.x, c.y)])


func _bounds_to_screen(r: Rect2) -> Rect2:
	return Rect2(world_to_screen(r.position), r.size * zoom)


func _single_line_selected() -> DesignNode:
	var ids := state.get_editable_ids()
	if ids.size() != 1:
		return null
	var node := state.document.get_node_by_id(ids[0])
	return node if node.type == DesignNode.TYPE_LINE else null


func _handle_at(screen: Vector2) -> int:
	if state == null or state.tool != AppState.Tool.MOVE:
		return -1
	var ids := state.get_editable_ids()
	if ids.is_empty():
		return -1
	var line := _single_line_selected()
	if line:
		if world_to_screen(line.get_end()).distance_to(screen) <= HANDLE_GRAB:
			return HANDLE_LINE_END
		if world_to_screen(line.position).distance_to(screen) <= HANDLE_GRAB:
			return HANDLE_LINE_START
		return -1
	var r := _bounds_to_screen(state.get_selection_bounds())
	var pts := _handle_points(r)
	for i in [0, 2, 4, 6]:
		if absf(pts[i].x - screen.x) <= HANDLE_GRAB and absf(pts[i].y - screen.y) <= HANDLE_GRAB:
			return i
	# Edges resize anywhere along their length.
	var g := HANDLE_GRAB * 0.75
	if screen.x > r.position.x and screen.x < r.end.x:
		if absf(screen.y - r.position.y) <= g:
			return 1
		if absf(screen.y - r.end.y) <= g:
			return 5
	if screen.y > r.position.y and screen.y < r.end.y:
		if absf(screen.x - r.end.x) <= g:
			return 3
		if absf(screen.x - r.position.x) <= g:
			return 7
	return -1


# --- Marquee ----------------------------------------------------------------

## Selects the layers the marquee touches, at one level: on the page, or
## inside the top-level frame the drag started in. Top-level frames are only
## selected when the marquee encloses them.
func _drag_marquee(pos: Vector2) -> void:
	_marquee_rect = Rect2(_press_screen, pos - _press_screen).abs()
	var world_rect := Rect2(screen_to_world(_marquee_rect.position), _marquee_rect.size / zoom)
	var ids := _marquee_base.duplicate()
	for node in state.document.nodes_in_rect(world_rect, _marquee_parent):
		if node.is_frame() and node.parent_id == "" and not world_rect.encloses(node.get_bounds()):
			continue
		if not ids.has(node.id):
			ids.append(node.id)
	state.set_selection(ids)


# --- Create -----------------------------------------------------------------

func _begin_create(screen: Vector2) -> void:
	_structure_before = state.capture()
	var node_type := AppState.node_type_for_tool(state.tool)
	var node := DesignNode.create(node_type)
	node.name = state.document.next_name(node_type)
	node.position = screen_to_world(screen).round()
	node.size = Vector2.ZERO
	# Shapes and frames drawn inside a frame go into it, in front.
	var parent := state.frame_at(node.position)
	var index := -1
	if parent:
		node.parent_id = parent.id
		var subtree := [parent.id] + state.document.get_descendant_ids(parent.id)
		for id in subtree:
			index = maxi(index, state.document.index_of(id) + 1)
	state.document.add_node(node, index)
	_creating_id = node.id
	state.set_selection([node.id])
	_begin(Drag.CREATE, screen)
	_press_world = node.position


func _drag_create(world: Vector2, constrain: bool, from_center: bool) -> void:
	var node := state.document.get_node_by_id(_creating_id)
	if node == null:
		return
	var p := world.round()
	var start := _press_world
	if node.type == DesignNode.TYPE_LINE:
		if constrain:
			p = _snap_angle(start, p)
		if from_center:
			var half := p - start
			state.document.set_node_props(node.id, {"x": start.x - half.x, "y": start.y - half.y, "width": half.x * 2.0, "height": half.y * 2.0})
		else:
			state.document.set_node_props(node.id, {"x": start.x, "y": start.y, "width": p.x - start.x, "height": p.y - start.y})
		return
	var d := p - start
	if constrain:
		var m := maxf(absf(d.x), absf(d.y))
		d = Vector2(_sign1(d.x) * m, _sign1(d.y) * m)
	var r := Rect2(start - d.abs(), d.abs() * 2.0) if from_center else Rect2(start, d).abs()
	state.document.set_node_props(node.id, {"x": r.position.x, "y": r.position.y, "width": r.size.x, "height": r.size.y})


func _finish_create(was_dragged: bool) -> void:
	var node := state.document.get_node_by_id(_creating_id)
	_creating_id = ""
	if node == null:
		return
	if not was_dragged:
		# A click without a drag places a default-sized shape.
		var default_size := Vector2(100, 0) if node.type == DesignNode.TYPE_LINE else Vector2(100, 100)
		state.document.set_node_props(node.id, {"width": default_size.x, "height": default_size.y})
	elif node.type != DesignNode.TYPE_LINE:
		state.document.set_node_props(node.id, {"width": maxf(node.size.x, 1.0), "height": maxf(node.size.y, 1.0)})
	if node.is_frame() and was_dragged:
		_adopt_enclosed(node)
	state.commit_structure("Add " + DesignNode.type_label(node.type).to_lower(), _structure_before)
	_structure_before = {}
	state.set_tool(AppState.Tool.MOVE)


## A frame drawn around layers takes in the ones it fully encloses.
func _adopt_enclosed(frame: DesignNode) -> void:
	var bounds := frame.get_bounds()
	var adopted := []
	for sibling in state.document.get_children(frame.parent_id):
		if sibling != frame and sibling.visible and not sibling.locked and bounds.encloses(sibling.get_bounds()):
			adopted.append(sibling.id)
	if adopted.is_empty():
		return
	for id in adopted:
		state.document.set_node_props(id, {"parent_id": frame.id})
	state.document.set_order(state.document.get_tree_order())


# --- Frame labels -----------------------------------------------------------

## Name labels above top-level frames, in screen space.
func _frame_label_rect(frame: DesignNode) -> Rect2:
	var font := get_theme_default_font()
	var r := _bounds_to_screen(frame.get_bounds())
	var text_w := font.get_string_size(frame.name, HORIZONTAL_ALIGNMENT_LEFT, -1, FRAME_LABEL_SIZE).x
	var h := font.get_height(FRAME_LABEL_SIZE)
	var w := minf(text_w, maxf(r.size.x, 24.0))
	return Rect2(Vector2(r.position.x, r.position.y - FRAME_LABEL_GAP - h), Vector2(w, h))


func _frame_label_at(screen: Vector2) -> DesignNode:
	if state == null or state.tool != AppState.Tool.MOVE:
		return null
	var roots := state.document.get_children("")
	for i in range(roots.size() - 1, -1, -1):
		var node: DesignNode = roots[i]
		if node.is_frame() and node.visible and not node.locked and _frame_label_rect(node).grow(2).has_point(screen):
			return node
	return null


# --- Hover and cursor -------------------------------------------------------

func _update_hover(pos: Vector2) -> void:
	var id := ""
	if state.tool == AppState.Tool.MOVE and not _space_held:
		var node := _pick(pos)
		if node and not (_is_see_through_frame(node) and _frame_label_at(pos) == null):
			id = node.id
	elif state.tool == AppState.Tool.IMAGE and not _space_held:
		# Clicking a shape with the image tool fills it with the image.
		var node := state.document.node_at(screen_to_world(pos), HIT_TOLERANCE / zoom)
		if node and node.type != DesignNode.TYPE_LINE and not node.is_group():
			id = node.id
	if id != _hover_id:
		_hover_id = id
		queue_redraw()
	_update_cursor(pos)


func _update_cursor(pos := Vector2(-1, -1)) -> void:
	if pos == Vector2(-1, -1):
		pos = get_local_mouse_position()
	var shape := CURSOR_ARROW
	if _drag == Drag.PAN or _space_held or (state and state.tool == AppState.Tool.HAND):
		shape = CURSOR_DRAG
	elif state and (AppState.is_shape_tool(state.tool) or state.tool == AppState.Tool.IMAGE):
		shape = CURSOR_CROSS
	elif _crop_id != "" or _drag == Drag.CROP_MOVE or _drag == Drag.CROP_SCALE:
		var corner := _crop_corner_at(pos) if _drag == Drag.NONE else (_handle if _drag == Drag.CROP_SCALE else -1)
		match corner:
			0, 4:
				shape = CURSOR_FDIAGSIZE
			2, 6:
				shape = CURSOR_BDIAGSIZE
			_:
				shape = CURSOR_MOVE if _drag == Drag.CROP_MOVE or _bounds_to_screen(_crop_shown).has_point(pos) else CURSOR_ARROW
	else:
		var h := _handle if _drag == Drag.RESIZE else (_handle_at(pos) if _drag == Drag.NONE else -1)
		match h:
			0, 4:
				shape = CURSOR_FDIAGSIZE
			2, 6:
				shape = CURSOR_BDIAGSIZE
			1, 5:
				shape = CURSOR_VSIZE
			3, 7:
				shape = CURSOR_HSIZE
			HANDLE_LINE_START, HANDLE_LINE_END:
				shape = CURSOR_CROSS
	mouse_default_cursor_shape = shape


# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	if state == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), state.document.background)
	var child_map := state.document.get_child_map()
	if outline_mode:
		for node in state.document.nodes:
			if not node.is_group() and state.document.is_effectively_visible(node):
				_draw_outline(node, Color(0, 0, 0, 0.85), 1.0)
	else:
		draw_set_transform(pan, 0.0, Vector2(zoom, zoom))
		for node in child_map[""]:
			_draw_tree(node, child_map, 1.0, PackedVector2Array())
		if _crop_id != "":
			_draw_crop_ghost()
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_frame_labels(child_map[""])
	if show_pixel_grid and zoom >= PIXEL_GRID_MIN_ZOOM:
		_draw_pixel_grid()
	_draw_overlay()
	if show_rulers:
		_draw_rulers()


func _draw_pixel_grid() -> void:
	var top_left := screen_to_world(Vector2.ZERO).floor()
	var bottom_right := screen_to_world(size).ceil()
	for x in range(int(top_left.x), int(bottom_right.x) + 1):
		var sx := roundf(world_to_screen(Vector2(x, 0)).x) + 0.5
		draw_line(Vector2(sx, 0), Vector2(sx, size.y), GRID_COLOR, 1.0)
	for y in range(int(top_left.y), int(bottom_right.y) + 1):
		var sy := roundf(world_to_screen(Vector2(0, y)).y) + 0.5
		draw_line(Vector2(0, sy), Vector2(size.x, sy), GRID_COLOR, 1.0)


## Draws a layer and its children. `alpha` is the opacity inherited from
## containers; `clip` (empty for none) is the area that clipping frames
## around this layer leave visible.
func _draw_tree(node: DesignNode, child_map: Dictionary, alpha: float, clip: PackedVector2Array) -> void:
	if not node.visible:
		return
	var a := alpha * clampf(node.opacity, 0.0, 1.0)
	if node.is_group():
		for child in child_map.get(node.id, []):
			_draw_tree(child, child_map, a, clip)
		return
	if not node.is_frame():
		_draw_fill(node, a, clip)
		_draw_stroke(node, a, clip)
		return
	_draw_fill(node, a, clip)
	var inner := clip
	if node.clip_content:
		var outline := node.get_outline()
		if clip.is_empty():
			inner = outline
		else:
			var parts := Geometry2D.intersect_polygons(outline, clip)
			if parts.is_empty():
				inner = PackedVector2Array()
				_draw_stroke(node, a, clip)
				return
			inner = parts[0]
	for child in child_map.get(node.id, []):
		_draw_tree(child, child_map, a, inner)
	# Frame strokes sit on top of the frame's contents.
	_draw_stroke(node, a, clip)


func _draw_fill(node: DesignNode, alpha: float, clip: PackedVector2Array) -> void:
	if node.type == DesignNode.TYPE_LINE or not node.has_fill():
		return
	var b := node.get_bounds()
	if b.size.x <= 0.0 or b.size.y <= 0.0:
		return
	var pts := node.get_outline()
	if pts.size() < 3:
		return
	var fill_color := _fade(node.fill, alpha)
	var has_stroke := node.stroke.a > 0.0 and node.stroke_width > 0.0
	var polys: Array = [pts] if clip.is_empty() else Geometry2D.intersect_polygons(pts, clip)
	for poly in polys:
		if poly.size() < 3 or Geometry2D.is_polygon_clockwise(poly) != Geometry2D.is_polygon_clockwise(pts):
			continue
		if node.has_image_fill():
			_draw_image_fill(node, poly, alpha)
			continue
		draw_colored_polygon(poly, fill_color)
		if not has_stroke and fill_color.a >= 0.99:
			# Polygons are not antialiased; a hairline of the fill smooths the edge.
			draw_polyline(_closed(poly), fill_color, 1.0 / zoom, true)


func _draw_stroke(node: DesignNode, alpha: float, clip: PackedVector2Array) -> void:
	if node.stroke.a <= 0.0 or node.stroke_width <= 0.0:
		return
	var color := _fade(node.stroke, alpha)
	var line: PackedVector2Array
	if node.type == DesignNode.TYPE_LINE:
		line = PackedVector2Array([node.position, node.get_end()])
	else:
		var b := node.get_bounds()
		if b.size.x <= 0.0 or b.size.y <= 0.0:
			return
		var pts := node.get_outline()
		if pts.size() < 3:
			return
		line = _closed(pts)
	# Strokes are centred on the outline.
	var pieces: Array = [line] if clip.is_empty() else Geometry2D.intersect_polyline_with_polygon(line, clip)
	for piece in pieces:
		if piece.size() >= 2:
			draw_polyline(piece, color, node.stroke_width, true)


func _draw_frame_labels(roots: Array) -> void:
	var font := get_theme_default_font()
	for node in roots:
		if not node.is_frame() or not node.visible:
			continue
		var r := _frame_label_rect(node)
		var selected := state.is_selected(node.id)
		var color := ACCENT if selected or node.id == _hover_id else UiTheme.TEXT_SECONDARY
		draw_string(font, r.position + Vector2(0, font.get_ascent(FRAME_LABEL_SIZE)), node.name, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, FRAME_LABEL_SIZE, color, TextServer.JUSTIFICATION_NONE)


static func _fade(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * alpha)


static func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	out.append(pts[0])
	return out


func _draw_overlay() -> void:
	if _hover_id != "" and _drag == Drag.NONE and not state.is_selected(_hover_id):
		var hovered := state.document.get_node_by_id(_hover_id)
		if hovered and hovered.visible:
			_draw_outline(hovered, ACCENT, 2.0)
	var moving := _drag == Drag.MOVE and _drag_active
	if moving and _drop_target_id != "":
		var target := state.document.get_node_by_id(_drop_target_id)
		if target:
			_draw_outline(target, ACCENT, 1.0)
	for node in state.get_selected_nodes():
		if node.visible:
			_draw_outline(node, ACCENT, 1.0)
	var ids := state.get_editable_ids()
	if not ids.is_empty() and _crop_id == "":
		var bounds := state.get_selection_bounds()
		var line := _single_line_selected()
		if line:
			if not moving:
				_draw_handle(world_to_screen(line.position))
				_draw_handle(world_to_screen(line.get_end()))
			var length := line.size.length()
			_draw_size_label(bounds, NumberField.format_number(length, 1))
		else:
			var r := _bounds_to_screen(bounds)
			if ids.size() > 1:
				draw_rect(r, ACCENT, false, 1.0)
			if not moving:
				var pts := _handle_points(r)
				for i in [0, 2, 4, 6]:
					_draw_handle(pts[i])
			_draw_size_label(bounds, "%s × %s" % [NumberField.format_number(bounds.size.x, 1), NumberField.format_number(bounds.size.y, 1)])
	if _drag == Drag.MARQUEE and _drag_active:
		draw_rect(_marquee_rect, Color(ACCENT, 0.08))
		draw_rect(_marquee_rect, ACCENT, false, 1.0)
	if _crop_id != "":
		_draw_crop_overlay()
	if state.tool == AppState.Tool.IMAGE and not state.pending_images.is_empty() and _drag == Drag.NONE:
		_draw_place_preview()


func _draw_outline(node: DesignNode, color: Color, width: float) -> void:
	if node.is_container():
		draw_rect(_bounds_to_screen(node.get_bounds()), color, false, width)
		return
	if node.type == DesignNode.TYPE_LINE:
		draw_line(world_to_screen(node.position), world_to_screen(node.get_end()), color, width, true)
		return
	var pts := node.get_outline()
	if pts.size() < 2:
		return
	var screen_pts := PackedVector2Array()
	for p in pts:
		screen_pts.append(world_to_screen(p))
	screen_pts.append(screen_pts[0])
	draw_polyline(screen_pts, color, width, true)


func _draw_handle(p: Vector2) -> void:
	var r := Rect2((p - Vector2.ONE * HANDLE_SIZE * 0.5).round(), Vector2.ONE * HANDLE_SIZE)
	draw_rect(r, Color.WHITE)
	draw_rect(r, ACCENT, false, 1.0)


func _draw_size_label(bounds: Rect2, text: String) -> void:
	var font := get_theme_default_font()
	var fs := 11
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var r := _bounds_to_screen(bounds)
	var box_size := text_size + Vector2(10, 4)
	var box := Rect2(Vector2(r.get_center().x - box_size.x * 0.5, r.end.y + 8.0).round(), box_size)
	draw_style_box(UiTheme.box(ACCENT, 3, 0, 0), box)
	draw_string(font, box.position + Vector2(5, 2 + font.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


# --- Rulers -----------------------------------------------------------------

const RULER_SIZE := 20.0


static func _ruler_step(z: float) -> float:
	for step in [1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0, 20000.0, 50000.0]:
		if step * z >= 60.0:
			return step
	return 100000.0


func _draw_rulers() -> void:
	var font := get_theme_default_font()
	var fs := 9
	var bg := Color(1, 1, 1, 0.96)
	var tick := Color(0, 0, 0, 0.35)
	var text_color := Color(0, 0, 0, 0.55)
	draw_rect(Rect2(0, 0, size.x, RULER_SIZE), bg)
	draw_rect(Rect2(0, 0, RULER_SIZE, size.y), bg)
	# Selection extent bands.
	if not state.selection.is_empty():
		var b := _bounds_to_screen(state.get_selection_bounds(false))
		draw_rect(Rect2(b.position.x, 0, b.size.x, RULER_SIZE), Color(ACCENT, 0.15))
		draw_rect(Rect2(0, b.position.y, RULER_SIZE, b.size.y), Color(ACCENT, 0.15))
	var step := _ruler_step(zoom)
	var minor := step / 5.0
	var w0 := screen_to_world(Vector2(RULER_SIZE, RULER_SIZE))
	var w1 := screen_to_world(size)
	for i in range(int(floorf(w0.x / minor)), int(ceilf(w1.x / minor)) + 1):
		var x := i * minor
		var sx := roundf(world_to_screen(Vector2(x, 0)).x) + 0.5
		var major := posmod(i, 5) == 0
		draw_line(Vector2(sx, RULER_SIZE - (8.0 if major else 4.0)), Vector2(sx, RULER_SIZE), tick, 1.0)
		if major:
			draw_string(font, Vector2(sx + 3, 10), NumberField.format_number(x, 0), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, text_color)
	for i in range(int(floorf(w0.y / minor)), int(ceilf(w1.y / minor)) + 1):
		var y := i * minor
		var sy := roundf(world_to_screen(Vector2(0, y)).y) + 0.5
		var major := posmod(i, 5) == 0
		draw_line(Vector2(RULER_SIZE - (8.0 if major else 4.0), sy), Vector2(RULER_SIZE, sy), tick, 1.0)
		if major:
			# Vertical labels, reading bottom to top.
			draw_set_transform(Vector2(10, sy - 3), -PI * 0.5, Vector2.ONE)
			draw_string(font, Vector2.ZERO, NumberField.format_number(y, 0), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, text_color)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_rect(Rect2(0, 0, RULER_SIZE, RULER_SIZE), Color.WHITE)
	draw_line(Vector2(0, RULER_SIZE - 0.5), Vector2(size.x, RULER_SIZE - 0.5), UiTheme.BORDER, 1.0)
	draw_line(Vector2(RULER_SIZE - 0.5, 0), Vector2(RULER_SIZE - 0.5, size.y), UiTheme.BORDER, 1.0)


# --- Images -----------------------------------------------------------------

func _draw_image_fill(node: DesignNode, outline: PackedVector2Array, alpha: float) -> void:
	var doc := state.document
	var tile := node.image_mode == ImagePaint.MODE_TILE
	var tex := doc.get_image_texture(node.fill_image, tile)
	var paint_alpha := node.fill.a * alpha
	if tex == null:
		# Missing image: a neutral placeholder so the layer stays visible.
		draw_colored_polygon(outline, Color(0.85, 0.85, 0.85, paint_alpha))
		return
	var shown := _image_shown_rect(node)
	var colors := PackedColorArray([Color(1, 1, 1, paint_alpha)])
	for part in ImagePaint.fill_polygons(outline, shown, node.image_mode, node.image_rotation):
		draw_polygon(part[0], colors, part[1], tex)


## Where the node's whole image sits in document space.
func _image_shown_rect(node: DesignNode) -> Rect2:
	var isz := state.document.get_image_size(node.fill_image)
	return ImagePaint.image_rect(node.get_bounds(), isz, node.image_mode, node.image_rotation, node.image_scale, node.image_crop)


## Screen position for dropping or pasting: the pointer if it is over the
## canvas, otherwise the centre of the view. In document coordinates.
func get_drop_point() -> Vector2:
	var p := get_local_mouse_position()
	if not Rect2(Vector2.ZERO, size).has_point(p):
		p = size * 0.5
	return screen_to_world(p).round()


func get_view_center() -> Vector2:
	return screen_to_world(size * 0.5).round()


func _pending_image_aspect() -> float:
	var entry: Dictionary = state.pending_images[0]
	var isz := state.document.get_image_size(entry["hash"])
	return isz.x / isz.y if isz.y > 0.0 else 1.0


func _drag_place(world: Vector2, from_center: bool) -> void:
	if state.pending_images.is_empty():
		return
	if _creating_id == "":
		var node := state.make_image_node(state.pending_images[0], _press_world)
		state.document.add_node(node)
		_creating_id = node.id
		state.set_selection([node.id])
	var start := _press_world.round()
	var d := world.round() - start
	var aspect := _pending_image_aspect()
	var w := absf(d.x)
	var h := absf(d.y)
	if h <= 0.0 or w / h > aspect:
		h = w / aspect
	else:
		w = h * aspect
	var ext := Vector2(_sign1(d.x) * w, _sign1(d.y) * h)
	var r := Rect2(start - ext.abs(), ext.abs() * 2.0) if from_center else Rect2(start, ext).abs()
	state.document.set_node_props(_creating_id, {"x": r.position.x, "y": r.position.y, "width": r.size.x, "height": r.size.y})


func _finish_place(was_dragged: bool) -> void:
	if state.pending_images.is_empty():
		state.set_tool(AppState.Tool.MOVE)
		return
	var entry: Dictionary = state.pending_images[0]
	if was_dragged and _creating_id != "":
		var node := state.document.get_node_by_id(_creating_id)
		state.document.set_node_props(_creating_id, {"width": maxf(node.size.x, 1.0), "height": maxf(node.size.y, 1.0)})
		state.commit_live_insert([_creating_id], "Place image")
		state.set_selection([_creating_id])
	else:
		var target := state.document.node_at(_press_world, HIT_TOLERANCE / zoom)
		if target and target.type != DesignNode.TYPE_LINE and not target.is_group():
			state.set_image_fill([target.id], entry["hash"], "Fill with image")
			state.set_selection([target.id])
		else:
			state.add_new_nodes([state.make_image_node(entry, _press_world.round())], "Place image")
	_creating_id = ""
	state.pending_images.remove_at(0)
	if state.pending_images.is_empty():
		state.set_tool(AppState.Tool.MOVE)


func _draw_place_preview() -> void:
	if _mouse_screen.x < 0.0:
		return
	var entry: Dictionary = state.pending_images[0]
	var tex := state.document.get_image_thumbnail(entry["hash"])
	if tex == null:
		return
	var isz := Vector2(tex.get_size())
	var s := PLACE_PREVIEW_SIZE / maxf(isz.x, isz.y)
	var r := Rect2((_mouse_screen + Vector2(14, 14)).round(), (isz * s).round().max(Vector2.ONE))
	draw_rect(r.grow(2), Color.WHITE)
	draw_texture_rect(tex, r, false)
	draw_rect(r.grow(2), Color(0, 0, 0, 0.2), false, 1.0)
	var count := state.pending_images.size()
	if count > 1:
		var font := get_theme_default_font()
		var text := str(count)
		var fs := 11
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var badge := Rect2(Vector2(r.end.x - tw * 0.5 - 8, r.position.y - 10), Vector2(tw + 10, 18))
		draw_style_box(UiTheme.box(ACCENT, 9, 0, 0), badge)
		draw_string(font, badge.position + Vector2(5, 2 + font.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


# --- Crop -------------------------------------------------------------------

func is_crop_editing() -> bool:
	return _crop_id != ""


## Shows the whole image around a layer so it can be moved and scaled
## inside the layer. Switches the fill to crop mode first, keeping what is
## visible, as its own undo step.
func begin_crop_edit(id: String) -> void:
	var node := state.document.get_node_by_id(id)
	if node == null or not node.has_image_fill() or node.locked:
		return
	if node.image_mode != ImagePaint.MODE_CROP:
		var shown := _image_shown_rect(node)
		var crop := ImagePaint.crop_for(node.get_bounds(), shown)
		state.set_props([id], {"image_mode": ImagePaint.MODE_CROP, "image_crop": [crop.position.x, crop.position.y, crop.size.x, crop.size.y]}, "Crop image")
	state.set_selection([id])
	_crop_id = id
	_crop_shown = _image_shown_rect(node)
	_update_cursor()
	queue_redraw()


func end_crop_edit() -> void:
	if _crop_id == "":
		return
	_crop_id = ""
	_update_cursor()
	queue_redraw()


func _crop_node() -> DesignNode:
	var node := state.document.get_node_by_id(_crop_id)
	if node == null or not node.has_image_fill():
		_crop_id = ""
		return null
	return node


## Corner of the shown image under `screen` (0, 2, 4, 6 as for handles) or -1.
func _crop_corner_at(screen: Vector2) -> int:
	if _crop_node() == null:
		return -1
	var pts := _handle_points(_bounds_to_screen(_crop_shown))
	for i in [0, 2, 4, 6]:
		if absf(pts[i].x - screen.x) <= HANDLE_GRAB and absf(pts[i].y - screen.y) <= HANDLE_GRAB:
			return i
	return -1


func _begin_crop_drag(screen: Vector2) -> bool:
	var node := _crop_node()
	if node == null:
		return false
	_crop_shown = _image_shown_rect(node)
	var corner := _crop_corner_at(screen)
	if corner != -1:
		_begin(Drag.CROP_SCALE, screen)
		_handle = corner
	elif _bounds_to_screen(_crop_shown).has_point(screen):
		_begin(Drag.CROP_MOVE, screen)
	else:
		return false
	_before = state.snapshot([_crop_id])
	_start_bounds = _crop_shown
	return true


## Moves the image inside the layer, or scales it from a corner keeping its
## proportions (Alt scales around the centre).
func _drag_crop(world: Vector2, from_center: bool) -> void:
	var node := _crop_node()
	if node == null:
		return
	var start := _start_bounds
	var shown := start
	if _drag == Drag.CROP_MOVE:
		shown.position = start.position + (world - _press_world).round()
	else:
		var anchor := start.get_center() if from_center else _handle_points(start)[(_handle + 4) % 8]
		var grabbed := _handle_points(start)[_handle]
		var base := (grabbed - anchor).abs()
		var now := (world - anchor).abs()
		var factor := maxf(now.x / maxf(base.x, 0.001), now.y / maxf(base.y, 0.001))
		var min_side := 1.0
		factor = maxf(factor, min_side / maxf(minf(start.size.x, start.size.y), 0.001))
		var new_size := start.size * factor
		var dir := (start.get_center() - anchor).sign()
		var center := anchor + dir * new_size * 0.5 if not from_center else anchor
		shown = Rect2(center - new_size * 0.5, new_size)
	_crop_shown = shown
	var crop := ImagePaint.crop_for(node.get_bounds(), shown)
	state.document.set_node_props(_crop_id, {"image_crop": [crop.position.x, crop.position.y, crop.size.x, crop.size.y]})


## The parts of the image outside the layer, faded, drawn above everything.
func _draw_crop_ghost() -> void:
	var node := _crop_node()
	if node == null or not node.visible:
		return
	var tex := state.document.get_image_texture(node.fill_image)
	if tex == null:
		return
	_crop_shown = _image_shown_rect(node)
	var r := _crop_shown
	var quad := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var uvs := PackedVector2Array()
	for p in quad:
		uvs.append(ImagePaint.uv_at(p, r, node.image_rotation))
	draw_polygon(quad, PackedColorArray([Color(1, 1, 1, CROP_GHOST_ALPHA)]), uvs, tex)
	var a := clampf(node.opacity, 0.0, 1.0)
	_draw_fill(node, a, PackedVector2Array())
	_draw_stroke(node, a, PackedVector2Array())


func _draw_crop_overlay() -> void:
	var node := _crop_node()
	if node == null:
		return
	var shown := _bounds_to_screen(_crop_shown)
	draw_rect(shown, Color(ACCENT, 0.8), false, 1.0)
	_draw_outline(node, ACCENT, 1.5)
	var pts := _handle_points(shown)
	for i in [0, 2, 4, 6]:
		_draw_handle(pts[i])
