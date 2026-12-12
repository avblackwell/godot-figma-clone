class_name CanvasView
extends Control
## The infinite canvas. Draws the document and handles navigation (scroll to
## pan, Ctrl/Cmd+scroll or pinch to zoom, Space/middle-drag or Hand tool to
## pan) and the editing tools (select, move, resize, marquee, draw shapes,
## create and edit text).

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

enum Drag { NONE, PAN, MOVE, RESIZE, MARQUEE, CREATE, CREATE_TEXT, TEXT_SELECT }

const CARET_BLINK := 0.53
const TEXT_SELECTION := Color(0.17, 0.55, 0.95, 0.28)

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
var _handle := -1
var _start_bounds := Rect2()
var _creating_id := ""
var _duplicating := false
var _marquee_base := []
var _marquee_rect := Rect2()
var _hover_id := ""
var _space_held := false
var _centered := false
## The text layer being edited on the canvas, if any.
var text_session: TextEditSession
var _caret_on := true
var _blink: Timer
var _text_rect := Rect2()
var _last_double_click := -10000


func setup(p_state: AppState) -> void:
	state = p_state
	state.document.changed.connect(queue_redraw)
	state.selection_changed.connect(queue_redraw)
	state.tool_changed.connect(func(_t): end_text_edit(); _update_cursor(); queue_redraw())
	state.selection_changed.connect(_on_selection_changed)
	state.document.node_removed.connect(func(id):
		if text_session and text_session.node_id == id:
			_drop_session())
	state.document.reset.connect(_drop_session)


func _ready() -> void:
	focus_mode = FOCUS_ALL
	clip_contents = true
	_blink = Timer.new()
	_blink.wait_time = CARET_BLINK
	_blink.timeout.connect(func(): _caret_on = not _caret_on; queue_redraw())
	add_child(_blink)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			if not _centered and size.x > 0.0:
				_centered = true
				reset_view()
		NOTIFICATION_MOUSE_EXIT:
			if _hover_id != "":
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


func _view_updated() -> void:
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
		if text_session and _text_key(event):
			accept_event()
		elif shortcut_handler.is_valid() and shortcut_handler.call(event):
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
				elif text_session and _text_press(mb):
					return
				else:
					_on_left_press(mb)
			elif _drag != Drag.NONE:
				_finish_drag()
		MOUSE_BUTTON_RIGHT:
			if mb.pressed and _drag == Drag.NONE:
				grab_focus()
				end_text_edit()
				var hit := state.document.node_at(screen_to_world(mb.position), HIT_TOLERANCE / zoom)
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


func _on_left_press(mb: InputEventMouseButton) -> void:
	if AppState.is_shape_tool(state.tool):
		_begin_create(mb.position)
		return
	if state.tool == AppState.Tool.TEXT:
		var target := state.document.node_at(screen_to_world(mb.position), HIT_TOLERANCE / zoom)
		if target and target.type == DesignNode.TYPE_TEXT:
			# The text tool edits existing text where it is clicked.
			state.set_tool(AppState.Tool.MOVE)
			begin_text_edit(target.id)
			text_session.set_caret(_text_index_at(target, mb.position))
			_begin(Drag.TEXT_SELECT, mb.position)
		else:
			_begin(Drag.CREATE_TEXT, mb.position)
			_text_rect = Rect2(screen_to_world(mb.position).round(), Vector2.ZERO)
		return
	if mb.double_click:
		var dbl := state.document.node_at(screen_to_world(mb.position), HIT_TOLERANCE / zoom)
		if dbl and dbl.type == DesignNode.TYPE_TEXT and not mb.shift_pressed:
			begin_text_edit(dbl.id)
			text_session.set_caret(_text_index_at(dbl, mb.position))
			_begin(Drag.TEXT_SELECT, mb.position)
			return
	var handle := _handle_at(mb.position)
	if handle != -1:
		_begin(Drag.RESIZE, mb.position)
		_handle = handle
		_before = state.snapshot(state.get_editable_ids())
		_start_bounds = state.get_selection_bounds()
		return
	var hit := state.document.node_at(screen_to_world(mb.position), HIT_TOLERANCE / zoom)
	if hit:
		if mb.shift_pressed:
			state.toggle_selected(hit.id)
			if not state.is_selected(hit.id):
				return
		elif not state.is_selected(hit.id):
			state.set_selection([hit.id])
		_begin(Drag.MOVE, mb.position)
		_duplicating = mb.alt_pressed
		_before = state.snapshot(state.get_editable_ids())
	else:
		_begin(Drag.MARQUEE, mb.position)
		_marquee_base = state.selection.duplicate() if mb.shift_pressed else []
		if not mb.shift_pressed:
			state.clear_selection()


func _on_mouse_motion(mm: InputEventMouseMotion) -> void:
	var pos := mm.position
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
		Drag.CREATE_TEXT:
			var p := world.round()
			_text_rect = Rect2(_press_world.round(), p - _press_world.round()).abs()
		Drag.TEXT_SELECT:
			if text_session and text_session.get_node():
				text_session.set_caret(_text_index_at(text_session.get_node(), pos), true)
	_last_screen = pos
	queue_redraw()


func _finish_drag() -> void:
	var kind := _drag
	var was_active := _drag_active
	_drag = Drag.NONE
	_drag_active = false
	match kind:
		Drag.MOVE:
			if _duplicating and was_active:
				state.commit_live_insert(_before.keys(), "Duplicate")
			elif was_active:
				state.commit_props("Move", _before, state.snapshot(_before.keys()), true)
		Drag.RESIZE:
			if was_active:
				state.commit_props("Resize", _before, state.snapshot(_before.keys()), true)
		Drag.CREATE:
			_finish_create(was_active)
		Drag.CREATE_TEXT:
			_finish_create_text(was_active)
	_before = {}
	_handle = -1
	_duplicating = false
	_marquee_rect = Rect2()
	_update_cursor()
	queue_redraw()


# --- Move / duplicate -------------------------------------------------------

## Alt-drag: leave the originals in place and drag copies placed above them.
func _start_duplicate_drag() -> void:
	var copies := {}
	var ids := []
	for id in _before:
		var original := state.document.get_node_by_id(id)
		var copy := original.clone_with_new_id()
		state.document.add_node(copy, state.document.index_of(id) + 1)
		copies[copy.id] = copy.to_dict()
		ids.append(copy.id)
	_before = copies
	state.set_selection(ids)


func _drag_move(world: Vector2, constrain: bool) -> void:
	var delta := world - _press_world
	if constrain:
		if absf(delta.x) > absf(delta.y):
			delta.y = 0.0
		else:
			delta.x = 0.0
	for id in _before:
		var d: Dictionary = _before[id]
		var p := (Vector2(float(d["x"]), float(d["y"])) + delta).round()
		state.document.set_node_props(id, {"x": p.x, "y": p.y})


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
	for id in _before:
		state.document.set_node_props(id, AppState.map_props(_before[id], ob, new_bounds))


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
	if state == null or state.tool != AppState.Tool.MOVE or text_session:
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

func _drag_marquee(pos: Vector2) -> void:
	_marquee_rect = Rect2(_press_screen, pos - _press_screen).abs()
	var world_rect := Rect2(screen_to_world(_marquee_rect.position), _marquee_rect.size / zoom)
	var ids := _marquee_base.duplicate()
	for node in state.document.nodes_in_rect(world_rect):
		if not ids.has(node.id):
			ids.append(node.id)
	state.set_selection(ids)


# --- Create -----------------------------------------------------------------

func _begin_create(screen: Vector2) -> void:
	var node_type := AppState.node_type_for_tool(state.tool)
	var node := DesignNode.create(node_type)
	node.name = state.document.next_name(node_type)
	node.position = screen_to_world(screen).round()
	node.size = Vector2.ZERO
	state.document.add_node(node)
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
	state.commit_live_insert([node.id], "Add " + DesignNode.type_label(node.type).to_lower())
	state.set_tool(AppState.Tool.MOVE)


# --- Text -------------------------------------------------------------------

func is_editing_text() -> bool:
	return text_session != null


## Starts editing a text layer on the canvas.
func begin_text_edit(id: String, select_all := false, new_layer := false) -> void:
	var node := state.document.get_node_by_id(id)
	if node == null or node.type != DesignNode.TYPE_TEXT or node.locked:
		return
	end_text_edit()
	state.set_selection([id])
	text_session = TextEditSession.new(state, id, new_layer)
	text_session.changed.connect(_on_text_session_changed)
	if select_all:
		text_session.select_all()
	else:
		text_session.set_caret(node.text.length())
	grab_focus()
	_on_text_session_changed()


## Leaves text editing and records the edit. Safe to call at any time.
func end_text_edit() -> void:
	if text_session == null:
		return
	var session := text_session
	text_session = null
	_blink.stop()
	session.finish()
	if state.document.has_node_id(session.node_id):
		state.set_selection([session.node_id])
	_update_cursor()
	queue_redraw()


## The edited layer went away (undo, new document): drop the session.
func _drop_session() -> void:
	if text_session:
		text_session = null
		_blink.stop()
		queue_redraw()


func _on_selection_changed() -> void:
	if text_session and state.selection != [text_session.node_id]:
		end_text_edit()
	queue_redraw()


func _on_text_session_changed() -> void:
	_caret_on = true
	if is_inside_tree():
		_blink.start()
	queue_redraw()


func _text_key(k: InputEventKey) -> bool:
	if text_session.handle_key(k):
		return true
	if k.pressed and (k.keycode == KEY_ESCAPE or k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER):
		end_text_edit()
		return true
	return false


func _text_index_at(node: DesignNode, screen: Vector2) -> int:
	return node.get_text_layout().index_at(screen_to_world(screen) - node.position)


func _over_edited_text(screen: Vector2) -> bool:
	var node := text_session.get_node()
	return node != null and node.get_bounds().grow(HIT_TOLERANCE / zoom).has_point(screen_to_world(screen))


## A press while editing: inside the text it moves the caret or selects
## (double-click selects a word, triple-click everything); outside it ends
## editing and is handled like any other press.
func _text_press(mb: InputEventMouseButton) -> bool:
	var node := text_session.get_node()
	if node and _over_edited_text(mb.position):
		var index := _text_index_at(node, mb.position)
		var now := Time.get_ticks_msec()
		if mb.double_click:
			text_session.select_word_at(index)
			_last_double_click = now
		elif now - _last_double_click < 450:
			text_session.select_all()
			_last_double_click = -10000
		else:
			text_session.set_caret(index, mb.shift_pressed)
			_begin(Drag.TEXT_SELECT, mb.position)
		return true
	end_text_edit()
	return false


func _finish_create_text(was_dragged: bool) -> void:
	var node := DesignNode.create(DesignNode.TYPE_TEXT)
	if was_dragged and _text_rect.size.x >= 1.0 and _text_rect.size.y >= 1.0:
		# Dragging draws a fixed-size text box.
		node.apply_dict({"x": _text_rect.position.x, "y": _text_rect.position.y,
			"text_resize": DesignNode.RESIZE_FIXED, "width": _text_rect.size.x, "height": _text_rect.size.y})
	else:
		# A click starts auto width text with the first line centred on the pointer.
		node.apply_dict({"text": ""})
		var p := _text_rect.position - Vector2(0, roundf(node.size.y * 0.5))
		node.apply_dict({"x": p.x, "y": p.y})
	_text_rect = Rect2()
	state.document.add_node(node)
	state.set_tool(AppState.Tool.MOVE)
	begin_text_edit(node.id, false, true)


# --- Hover and cursor -------------------------------------------------------

func _update_hover(pos: Vector2) -> void:
	var id := ""
	if state.tool == AppState.Tool.MOVE and not _space_held and text_session == null:
		var node := state.document.node_at(screen_to_world(pos), HIT_TOLERANCE / zoom)
		if node:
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
	elif state and AppState.is_shape_tool(state.tool):
		shape = CURSOR_CROSS
	elif state and state.tool == AppState.Tool.TEXT:
		shape = CURSOR_IBEAM
	elif text_session and (_drag == Drag.TEXT_SELECT or _over_edited_text(pos)):
		shape = CURSOR_IBEAM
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
	if outline_mode:
		for node in state.document.nodes:
			if not node.visible:
				continue
			if node.type == DesignNode.TYPE_TEXT:
				# Text stays readable in outline mode, in plain black.
				_draw_text(node, 1.0, Color(0, 0, 0, 0.85))
			else:
				_draw_outline(node, Color(0, 0, 0, 0.85), 1.0)
	else:
		draw_set_transform(pan, 0.0, Vector2(zoom, zoom))
		for node in state.document.nodes:
			if node.visible:
				_draw_node(node)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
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


func _draw_node(node: DesignNode) -> void:
	var alpha := clampf(node.opacity, 0.0, 1.0)
	if node.type == DesignNode.TYPE_TEXT:
		_draw_text(node, alpha)
		return
	var has_stroke := node.stroke.a > 0.0 and node.stroke_width > 0.0
	if node.type == DesignNode.TYPE_LINE:
		if has_stroke:
			draw_line(node.position, node.get_end(), _fade(node.stroke, alpha), node.stroke_width, true)
		return
	var b := node.get_bounds()
	if b.size.x <= 0.0 or b.size.y <= 0.0:
		return
	var pts := node.get_outline()
	if pts.size() < 3:
		return
	if node.fill.a > 0.0:
		var fill_color := _fade(node.fill, alpha)
		draw_colored_polygon(pts, fill_color)
		if not has_stroke and fill_color.a >= 0.99:
			# Polygons are not antialiased; a hairline of the fill smooths the edge.
			draw_polyline(_closed(pts), fill_color, 1.0 / zoom, true)
	if has_stroke:
		# Strokes are centred on the outline.
		draw_polyline(_closed(pts), _fade(node.stroke, alpha), node.stroke_width, true)


## Text is drawn in screen space at a font size close to its size on screen
## (FontLibrary.render_size), with a small scale making up the rest, so it is
## sharp at any zoom while glyphs land exactly where the layout puts them.
func _draw_text(node: DesignNode, alpha: float, override := Color(0, 0, 0, 0)) -> void:
	var color := override if override.a > 0.0 else _fade(node.fill, alpha)
	if color.a <= 0.0 or node.text == "":
		return
	var layout := node.get_text_layout()
	var screen_size := node.font_size * zoom
	if screen_size < 0.5:
		return
	var raster := FontLibrary.render_size(screen_size)
	# Document units -> drawing units: one doc unit is `zoom` screen pixels,
	# and drawing units are screen pixels divided by `correction`.
	var correction := screen_size / raster
	var k := zoom / correction
	draw_set_transform(world_to_screen(node.position), 0.0, Vector2(correction, correction))
	for line in layout.lines:
		var t: String = line["text"]
		if t.strip_edges() == "":
			continue
		var origin := Vector2(float(line["x"]), float(line["baseline"])) * k
		var carets: PackedFloat32Array = line["carets"]
		var per_char: bool = layout.letter_spacing != 0.0 or line["justify"] or t.contains("\t")
		if not per_char:
			draw_string(layout.font, origin, t, HORIZONTAL_ALIGNMENT_LEFT, -1, raster, color)
			continue
		for i in t.length():
			var c := t[i]
			if c != " " and c != "\t":
				draw_char(layout.font, origin + Vector2(carets[i] * k, 0.0), c, raster, color)
	if outline_mode:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		draw_set_transform(pan, 0.0, Vector2(zoom, zoom))


static func _fade(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * alpha)


static func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	out.append(pts[0])
	return out


func _draw_overlay() -> void:
	if _drag == Drag.CREATE_TEXT and _drag_active:
		draw_rect(_bounds_to_screen(_text_rect), ACCENT, false, 1.0)
	if text_session:
		_draw_text_session()
		return
	if _hover_id != "" and _drag == Drag.NONE and not state.is_selected(_hover_id):
		var hovered := state.document.get_node_by_id(_hover_id)
		if hovered and hovered.visible:
			_draw_outline(hovered, ACCENT, 2.0)
	var moving := _drag == Drag.MOVE and _drag_active
	for node in state.get_selected_nodes():
		if node.visible:
			_draw_outline(node, ACCENT, 1.0)
	var ids := state.get_editable_ids()
	if not ids.is_empty():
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


func _draw_text_session() -> void:
	var node := text_session.get_node()
	if node == null:
		return
	var layout := node.get_text_layout()
	var r := _bounds_to_screen(node.get_bounds())
	if r.size.x < 2.0:
		r = r.grow_individual(0, 0, 2.0 - r.size.x, 0)
	draw_rect(r, ACCENT, false, 1.0)
	for rect in layout.selection_rects(text_session.caret, text_session.anchor):
		var sr := Rect2(world_to_screen(node.position + rect.position), rect.size * zoom)
		draw_rect(sr, TEXT_SELECTION)
	if _caret_on and not text_session.has_selection():
		var c := layout.caret_rect(text_session.caret)
		var top := world_to_screen(node.position + c.position)
		var caret_color := Color(node.fill, 1.0) if node.fill.a > 0.0 else UiTheme.TEXT
		draw_rect(Rect2(Vector2(roundf(top.x), top.y), Vector2(1.0, maxf(c.size.y * zoom, 4.0))), caret_color)


func _draw_outline(node: DesignNode, color: Color, width: float) -> void:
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
