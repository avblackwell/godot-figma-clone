class_name CanvasView
extends Control
## The infinite canvas. Draws the document and handles navigation (scroll to
## pan, Ctrl/Cmd+scroll or pinch to zoom, Space/middle-drag or Hand tool to
## pan) and the editing tools (select, move, resize, rotate, marquee, draw
## shapes and frames, create and edit text, place images, crop image fills). Frames clip their children by
## intersecting outlines with the frame's outline, so clipping needs no extra
## render passes.
##
## The selection frame is the box the handles sit on: for one rotated or
## flipped layer it is that layer's own box, turned with it; otherwise it is
## the selection's axis-aligned bounds. Dragging just outside a corner of the
## frame rotates the selection about the frame's centre.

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
## How far beyond a corner (screen pixels) the rotate zone reaches.
const ROTATE_REACH := 16.0
const ROTATE_SNAP := 15.0
const FRAME_LABEL_SIZE := 11
const FRAME_LABEL_GAP := 4.0
const SECTION_LABEL_SIZE := 12
const SECTION_LABEL_PAD := 8.0
const SECTION_LABEL_INSET := 8.0
## How close (screen pixels) an edge, centre or point must come to another
## layer's before it snaps.
const SNAP_DISTANCE := 5.0
const GUIDE_COLOR := Color("#f2493a")

enum Drag { NONE, PAN, MOVE, RESIZE, ROTATE, MARQUEE, CREATE, CREATE_TEXT, TEXT_SELECT, PATH, PLACE, CROP_MOVE, CROP_SCALE, GUIDE }

const CARET_BLINK := 0.53
const TEXT_SELECTION := Color(0.17, 0.55, 0.95, 0.28)
const PLACE_PREVIEW_SIZE := 56.0
const CROP_GHOST_ALPHA := 0.35
## What _draw_text() draws: every character, only those painted with the
## layer's fills (as a white mask), or only those with their own colour.
const TEXT_ALL := 0
const TEXT_MASK := 1
const TEXT_OWN := 2

var state: AppState
var zoom := 1.0
## Screen position of the document origin.
var pan := Vector2.ZERO
## Called with each key event the canvas receives; returns true if handled.
var shortcut_handler: Callable
## Pen, pencil and point editing.
var path_tools: PathTools
var show_rulers := false:
	set(v):
		show_rulers = v
		_view_updated()
var outline_mode := false:
	set(v):
		outline_mode = v
		_view_updated()
## Layout grids on frames (Shift+G).
var show_layout_grids := true:
	set(v):
		show_layout_grids = v
		queue_redraw()
## Layout grids and ruler guides.
var guide_overlay: GuideOverlay
var show_pixel_grid := true:
	set(v):
		show_pixel_grid = v
		_view_updated()
## Round positions and sizes to whole pixels while moving, resizing and drawing.
var snap_to_pixel_grid := true
## Snap to other layers' edges and centres and to equal spacing, with guides.
## Holding Ctrl while dragging turns it off for that drag.
var snap_to_objects := true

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
## While dragging over an auto layout frame: the frame and where in its flow
## the dragged layers would go.
var _flow_target_id := ""
var _flow_index := -1
## A press on a top-level frame's background: selects the frame if released
## without dragging, otherwise draws a marquee inside it.
var _click_select_id := ""
var _marquee_parent := ""
var _handle := -1
var _start_bounds := Rect2()
## Maps _start_bounds (the frame's own box) into the document.
var _start_xf := Transform2D.IDENTITY
var _rotate_pivot := Vector2.ZERO
var _rotate_start_angle := 0.0
var _rotate_start_degrees := 0.0
var _rotate_degrees := 0.0
var _rotate_cursor_step := -1
var _creating_id := ""
var _duplicating := false
var _marquee_base := []
var _marquee_rect := Rect2()
var _hover_id := ""
var _space_held := false
## Shadows and blurs (none on proxies).
var effects: EffectsRenderer
## Set on the hidden copies of the canvas that EffectsRenderer draws layers
## with: {"id": layer} draws one layer and its children, {"stop_id": layer}
## draws the page up to that layer (for background blur).
var proxy := {}
var _centered := false
var _snapper: Snapping
## Selection bounds on the page when a resize started (_start_bounds is the
## layer's own box for a rotated layer).
var _start_page_bounds := Rect2()
## Alignment guides and equal-spacing hints for the drag in progress, in the
## shapes Snapping.guides_for_rect() and Snapping.spacing_hints() return.
var _guides := []
var _spacing := []
var _alt_held := false
var _hover_pos := Vector2(-1, -1)
## The text layer being edited on the canvas, if any.
var text_session: TextEditSession
var _caret_on := true
var _blink: Timer
var _text_rect := Rect2()
var _last_double_click := -10000
var _mouse_screen := Vector2(-1, -1)
## Layer whose image fill is being cropped on the canvas, or "".
var _crop_id := ""
## Where layer drawing goes: a CanvasContent surface while it draws the
## document, this control otherwise (overlays).
var _ci: CanvasItem = self
var _content: CanvasContent
## What the content surfaces were last drawn for (see _update_content()).
var _content_dirty := true
var _content_key := []
var _content_pan := Vector2.ZERO
## The part of the document (view plus a margin) the surfaces hold; layers
## outside it were left out.
var _content_region := Rect2()
## See overlay_nodes().
var _overlay_nodes := {}
## How far past each side of the view the surfaces draw, as a fraction of
## the view, so panning a little needs no redraw.
const CONTENT_MARGIN := 0.4
var _gradient: GradientHandles
var layout_handles: LayoutHandles
## Prototype connections, flow tags and the connection handle.
var prototype_overlay: PrototypeOverlay
## True while the Prototype tab is open: the canvas shows connections.
var prototype_mode := false:
	set(v):
		prototype_mode = v
		queue_redraw()
## Dev Mode: clicks select the layer under the pointer without moving it,
## no handles are shown, and hovering another layer measures the distance
## to it from the selection (no Alt needed).
var dev_mode := false:
	set(v):
		dev_mode = v
		_hover_id = ""
		queue_redraw()
## Dev Mode: the auto layout frame whose padding and gaps are shaded (while
## the pointer is over its box model in the inspect panel).
var spacing_overlay_id := "":
	set(v):
		spacing_overlay_id = v
		queue_redraw()
## Present mode: draw only this top-level frame (and what is in it), with
## no page background, overlays or editing.
var present_root_id := ""
## Read-only viewing (an old version): pan, zoom and select only. Clicks
## select layers and drags draw a marquee or pan; nothing moves, resizes or
## gets edited, and there is no context menu.
var view_only := false
var _crop_shown := Rect2()


func setup(p_state: AppState) -> void:
	state = p_state
	_content = CanvasContent.new(self)
	_gradient = GradientHandles.new(self)
	layout_handles = LayoutHandles.new(self)
	prototype_overlay = PrototypeOverlay.new(self)
	guide_overlay = GuideOverlay.new(self)
	state.paint_focus_changed.connect(queue_redraw)
	effects = EffectsRenderer.new()
	effects.name = "Effects"
	add_child(effects)
	effects.setup(self)
	state.document.changed.connect(_on_content_changed)
	state.document.image_textures_updated.connect(_on_content_changed)
	state.document.current_page_changed.connect(_restore_page_view)
	state.selection_changed.connect(queue_redraw)
	state.tool_changed.connect(func(_t): end_text_edit(); end_crop_edit(); _update_cursor(); queue_redraw())
	state.selection_changed.connect(_on_selection_changed)
	state.document.node_removed.connect(func(id):
		if text_session and text_session.node_id == id:
			_drop_session())
	state.document.reset.connect(_drop_session)
	state.document.current_page_changing.connect(end_text_edit)
	state.selection_changed.connect(func():
		if _crop_id != "" and state.selection != [_crop_id]:
			end_crop_edit())
	state.document.reset.connect(end_crop_edit)
	state.document.current_page_changing.connect(end_crop_edit)
	path_tools = PathTools.new(self, state)


func _on_content_changed() -> void:
	_content_dirty = true
	_overlay_nodes.clear()
	queue_redraw()


## The layers of the open page that overlays mark on the canvas, back to
## front: "slices", "sets" (component sets) and "grids" (frames with layout
## guides). Worked out once per document change.
func overlay_nodes(kind: String) -> Array:
	if _overlay_nodes.is_empty():
		_overlay_nodes = {"slices": [], "sets": [], "grids": []}
		for node in state.document.nodes:
			if node.is_slice():
				_overlay_nodes["slices"].append(node)
			if node.is_component_set():
				_overlay_nodes["sets"].append(node)
			if not node.layout_grids.is_empty() and node.is_frame():
				_overlay_nodes["grids"].append(node)
	return _overlay_nodes[kind]


## Asks for the layers to be drawn again on the next redraw (for changes the
## document does not signal).
func redraw_content() -> void:
	_on_content_changed()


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
			_mouse_screen = Vector2(-1, -1)
			if _hover_id != "" or (state and state.tool == AppState.Tool.IMAGE):
				_hover_id = ""
				queue_redraw()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			# Alt+Tab away never delivers the Alt release.
			_set_alt_held(false)


## Alt shows distances from the selection to the layer under the pointer.
## Watched here rather than in _gui_input so it works without canvas focus.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).keycode == KEY_ALT and is_visible_in_tree():
		_set_alt_held(event.pressed)


func _set_alt_held(held: bool) -> void:
	if _alt_held != held:
		_alt_held = held
		queue_redraw()


func is_dragging() -> bool:
	return _drag != Drag.NONE


## Ends a pen path that is being drawn, keeping it.
func finish_path_session() -> void:
	path_tools.finish_pen(false)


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
	if dev_mode and event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and _drag == Drag.NONE and event.pressed and not (_space_held or state.tool == AppState.Tool.HAND):
		_dev_press(event)
		accept_event()
		return
	if prototype_mode and _drag == Drag.NONE and prototype_overlay.handle_input(event):
		queue_redraw()
		accept_event()
		return
	if _drag == Drag.NONE and not dev_mode and _gradient.handle_input(event):
		queue_redraw()
		accept_event()
		return
	if _drag == Drag.NONE and not _space_held and layout_handles.handle_input(event):
		_update_cursor()
		accept_event()
		return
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
		if text_session and _text_key(event):
			accept_event()
		elif _drag != Drag.NONE and _drag != Drag.PATH:
			return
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
				if guide_overlay.ruler_axis_at(mb.position) != -1 and guide_overlay.press(mb.position, mb.alt_pressed):
					end_text_edit()
					_begin(Drag.GUIDE, mb.position)
					return
				if _space_held or state.tool == AppState.Tool.HAND:
					_begin(Drag.PAN, mb.position)
				elif view_only:
					_view_only_press(mb)
				elif text_session and _text_press(mb):
					return
				elif path_tools.press(mb):
					_begin(Drag.PATH, mb.position)
				else:
					_on_left_press(mb)
			elif _drag == Drag.PATH:
				_drag = Drag.NONE
				path_tools.release(mb)
				_update_cursor()
			elif _drag != Drag.NONE:
				_finish_drag()
		MOUSE_BUTTON_RIGHT:
			if mb.pressed and _drag == Drag.NONE:
				grab_focus()
				end_text_edit()
				var hit := _pick(mb.position, mb.is_command_or_control_pressed() or dev_mode)
				if hit and not state.is_selected(hit.id):
					state.set_selection([hit.id])
				elif hit == null:
					state.clear_selection()
				if view_only:
					return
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
		_begin_create(mb.position, not mb.ctrl_pressed)
		return
	if state.tool == AppState.Tool.IMAGE:
		_begin(Drag.PLACE, mb.position)
		_creating_id = ""
		return
	if _crop_id != "":
		if _begin_crop_drag(mb.position):
			return
		end_crop_edit()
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
		# Double-clicking a selected text layer (or one on its own, outside any
		# group) edits it; inside a group the first double-click selects it.
		var dbl := state.document.node_at(screen_to_world(mb.position), HIT_TOLERANCE / zoom)
		if dbl and dbl.type == DesignNode.TYPE_TEXT and not mb.shift_pressed and (state.is_selected(dbl.id) or _pick(mb.position) == dbl):
			begin_text_edit(dbl.id)
			text_session.set_caret(_text_index_at(dbl, mb.position))
			_begin(Drag.TEXT_SELECT, mb.position)
			return
	var handle := _handle_at(mb.position)
	if handle != -1:
		_begin(Drag.RESIZE, mb.position)
		_handle = handle
		_roots = state.get_editable_ids()
		_before = state.snapshot_subtrees(_roots)
		var frame := _selection_frame()
		_start_bounds = frame["rect"]
		_start_xf = frame["xf"]
		return
	if _rotate_corner_at(mb.position) != -1:
		_begin_rotate(mb.position)
		return
	if not mb.double_click and _crop_id == "" and not state.is_editing_path() and guide_overlay.press(mb.position, mb.alt_pressed):
		_begin(Drag.GUIDE, mb.position)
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


## A press while viewing read-only: select what was clicked, or start a
## marquee.
func _view_only_press(mb: InputEventMouseButton) -> void:
	var hit := _pick(mb.position, mb.is_command_or_control_pressed())
	if hit and _is_see_through_frame(hit) and _frame_label_at(mb.position) == null and not state.is_selected(hit.id) and not mb.shift_pressed:
		_begin(Drag.MARQUEE, mb.position)
		_marquee_base = []
		_marquee_parent = hit.id
		_click_select_id = hit.id
		state.clear_selection()
	elif hit:
		if mb.shift_pressed:
			state.toggle_selected(hit.id)
		else:
			state.set_selection([hit.id])
	else:
		_begin(Drag.MARQUEE, mb.position)
		_marquee_parent = ""
		_marquee_base = state.selection.duplicate() if mb.shift_pressed else []
		if not mb.shift_pressed:
			state.clear_selection()


## Dev Mode click: select the innermost layer under the pointer (Shift adds
## or removes it); nothing moves.
func _dev_press(mb: InputEventMouseButton) -> void:
	grab_focus()
	var hit := _pick(mb.position, true)
	if hit == null:
		if not mb.shift_pressed:
			state.clear_selection()
		return
	if mb.shift_pressed:
		state.toggle_selected(hit.id)
	else:
		state.set_selection([hit.id])
	queue_redraw()


func _begin_move(mb: InputEventMouseButton) -> void:
	_begin(Drag.MOVE, mb.position)
	_duplicating = mb.alt_pressed
	_roots = state.get_editable_ids()
	_before = state.snapshot_subtrees(_roots)
	_structure_before = state.capture()
	_float_roots()


## Dragged children of auto layout frames keep their place in the flow while
## they follow the pointer.
func _float_roots() -> void:
	state.document.layout_floating = {}
	for id in _roots:
		state.document.layout_floating[id] = true


## Top-level frames with children act like artboards: clicking their empty
## background does not grab them.
func _is_see_through_frame(node: DesignNode) -> bool:
	if node.is_section():
		return true
	return node.is_frame() and not node.is_instance() and state.document.is_top_level(node) and not state.document.get_children(node.id).is_empty()


func _on_mouse_motion(mm: InputEventMouseMotion) -> void:
	var pos := mm.position
	_set_alt_held(mm.alt_pressed)
	_mouse_screen = pos
	if state.tool == AppState.Tool.IMAGE:
		queue_redraw()
	if _drag == Drag.NONE:
		path_tools.hover(pos)
		guide_overlay.update_hover(pos)
		_update_hover(pos)
		return
	if _drag == Drag.PATH:
		path_tools.drag(mm)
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
		if _drag == Drag.MOVE:
			_start_bounds = state.get_selection_bounds()
		if _drag == Drag.CREATE_TEXT:
			_snapper = _make_snapper([])
		if _drag == Drag.MOVE or _drag == Drag.RESIZE:
			_start_page_bounds = state.get_selection_bounds()
			_snapper = _make_snapper(_before.keys())
	var world := screen_to_world(pos)
	var snap := not mm.ctrl_pressed
	match _drag:
		Drag.MOVE:
			_drag_move(world, mm.shift_pressed, snap)
		Drag.RESIZE:
			_drag_resize(world, mm.shift_pressed, mm.alt_pressed, snap, snap)
		Drag.ROTATE:
			_drag_rotate(world, mm.shift_pressed)
		Drag.MARQUEE:
			_drag_marquee(pos)
		Drag.CREATE:
			_drag_create(world, mm.shift_pressed, mm.alt_pressed, snap)
		Drag.CREATE_TEXT:
			var p := _snap_point(world, snap)
			_show_point_guides(p, snap)
			_text_rect = Rect2(_press_world.round(), p - _press_world.round()).abs()
		Drag.TEXT_SELECT:
			if text_session and text_session.get_node():
				text_session.set_caret(_text_index_at(text_session.get_node(), pos), true)
		Drag.PLACE:
			_drag_place(world, mm.alt_pressed)
		Drag.CROP_MOVE, Drag.CROP_SCALE:
			_drag_crop(world, mm.alt_pressed)
		Drag.GUIDE:
			guide_overlay.motion(pos, snap)
	_last_screen = pos
	queue_redraw()


func _finish_drag() -> void:
	var kind := _drag
	var was_active := _drag_active
	_drag = Drag.NONE
	_drag_active = false
	match kind:
		Drag.MOVE:
			state.document.layout_floating = {}
			if was_active:
				_reparent_dragged()
				state.document.relayout_all()
				state.commit_structure("Duplicate" if _duplicating else "Move", _structure_before)
				if not _roots.is_empty():
					state.set_selection(_roots)
		Drag.RESIZE:
			if was_active:
				state.commit_props("Scale" if state.tool == AppState.Tool.SCALE else "Resize", _before, state.snapshot(_before.keys()), true)
		Drag.ROTATE:
			if was_active:
				state.commit_props("Rotate", _before, state.snapshot(_before.keys()), true)
		Drag.CREATE:
			_finish_create(was_active)
		Drag.CREATE_TEXT:
			_finish_create_text(was_active)
		Drag.MARQUEE:
			if not was_active and _click_select_id != "":
				state.set_selection([_click_select_id])
		Drag.PLACE:
			_finish_place(was_active)
		Drag.CROP_MOVE, Drag.CROP_SCALE:
			if was_active:
				state.commit_props("Crop image", _before, state.snapshot(_before.keys()), true)
		Drag.GUIDE:
			guide_overlay.release(_last_screen)
	_before = {}
	_roots = []
	_structure_before = {}
	_drop_target_id = ""
	_flow_target_id = ""
	_flow_index = -1
	state.document.layout_floating = {}
	_click_select_id = ""
	_handle = -1
	_duplicating = false
	_marquee_rect = Rect2()
	_snapper = null
	_guides = []
	_spacing = []
	_update_cursor()
	queue_redraw()


# --- Snapping ---------------------------------------------------------------

## A snapper whose targets are the visible layers near the view (frames,
## their children and everything else on the page), except `exclude` (the
## layers being edited, with their children). Null when snapping to objects
## is off.
func _make_snapper(exclude: Array) -> Snapping:
	if not snap_to_objects:
		return null
	var margin := SNAP_DISTANCE / zoom
	var view := Rect2(screen_to_world(Vector2.ZERO), size / zoom).grow(margin)
	# Groups around the edited layers refit as they change, so they cannot be
	# targets either. Parent frames stay put and are good targets.
	var skip := {}
	for id in exclude:
		skip[id] = true
		for a in state.document.get_ancestors(id):
			if a.is_group():
				skip[a.id] = true
	var targets := []
	for node in state.document.nodes:
		if skip.has(node.id) or not state.document.is_effectively_visible(node):
			continue
		var b := node.get_bounds()
		if view.intersects(b, true):
			targets.append(b)
	var snapper := Snapping.new(targets, margin, 0.5 if snap_to_pixel_grid else 0.01)
	_add_guide_snaps(snapper, exclude)
	return snapper


## Adds ruler guides and layout grid lines to `snapper`: the page's guides,
## and the guides and grids of the frames the edited layers sit in (or the
## frames under the point where the drag started).
func _add_guide_snaps(snapper: Snapping, exclude: Array) -> void:
	var frames := {}
	for id in exclude:
		for a in state.document.get_ancestors(id):
			if not exclude.has(a.id):
				frames[a.id] = a
	var skip := {}
	for id in exclude:
		skip[id] = true
	var under := state.frame_at(_press_world, skip)
	if under:
		frames[under.id] = under
		for a in state.document.get_ancestors(under.id):
			frames[a.id] = a
	if guides_visible():
		for g in state.document.current_page.guides:
			snapper.add_lines(int(g["axis"]), [float(g["offset"])])
	for id in frames:
		var f: DesignNode = frames[id]
		if not f.is_frame() or f.is_transformed():
			continue
		if guides_visible():
			for g in f.guides:
				snapper.add_lines(int(g["axis"]), [f.position[int(g["axis"])] + float(g["offset"])])
		if show_layout_grids and not f.layout_grids.is_empty():
			var lines := LayoutGrid.snap_lines(f.layout_grids, f.size)
			for axis in 2:
				snapper.add_lines(axis, lines[axis].map(func(v): return f.position[axis] + v))


## A snapper for single points (the pen and point editing): the usual layer
## targets except `exclude`, plus `points` (document coordinates), such as
## the other points of the path being drawn. Null when snapping is off.
func make_point_snapper(exclude: Array, points: PackedVector2Array) -> Snapping:
	var base := _make_snapper(exclude)
	if base == null:
		return null
	var targets := base.targets.duplicate()
	for p in points:
		targets.append(Rect2(p, Vector2.ZERO))
	var snapper := Snapping.new(targets, base.threshold, base.epsilon)
	for axis in 2:
		snapper.add_lines(axis, base.lines[axis])
	return snapper


func _px(p: Vector2) -> Vector2:
	return p.round() if snap_to_pixel_grid else p


func _snap_point(world: Vector2, snap: bool, snap_x := true, snap_y := true) -> Vector2:
	if snap and _snapper:
		world = _snapper.snap_point(world, snap_x, snap_y)
	return _px(world)


func _show_point_guides(p: Vector2, snap: bool) -> void:
	_guides = _snapper.guides_for_point(p) if snap and _snapper else []
	_spacing = []


## Ruler guides show while the rulers do.
func guides_visible() -> bool:
	return show_rulers and present_root_id == ""


func get_guides() -> Array:
	return _guides


func get_spacing_hints() -> Array:
	return _spacing


# --- Move / duplicate -------------------------------------------------------

## Alt-drag: leave the originals in place and drag copies placed above them.
func _start_duplicate_drag() -> void:
	_roots = state.insert_copies(_roots, Vector2.ZERO)
	_before = state.snapshot_subtrees(_roots)
	state.set_selection(_roots)
	_float_roots()


func _drag_move(world: Vector2, constrain: bool, snap := true) -> void:
	var delta := world - _press_world
	if constrain:
		if absf(delta.x) > absf(delta.y):
			delta.y = 0.0
		else:
			delta.x = 0.0
	snap = snap and _snapper != null
	if snap:
		var moved := Rect2(_start_bounds.position + delta, _start_bounds.size)
		delta += _snapper.snap_move(moved, not (constrain and delta.x == 0.0), not (constrain and delta.y == 0.0))
	# Keep whole-pixel positions for the dragged layers.
	if snap_to_pixel_grid and not _roots.is_empty() and _before.has(_roots[0]):
		var first := Vector2(float(_before[_roots[0]]["x"]), float(_before[_roots[0]]["y"]))
		delta = (first + delta).round() - first
	state.apply_live(AppState.move_subtrees(_before, _roots, delta))
	var target := _drop_target(world)
	_drop_target_id = target.id if target else ""
	_guides = []
	_spacing = []
	if snap:
		var bounds := state.get_selection_bounds()
		_guides = _snapper.guides_for_rect(bounds)
		for axis in 2:
			_spacing.append_array(_snapper.spacing_hints(bounds, axis))
	_update_flow_drop(target, world)


## Over an auto layout frame, works out where in its flow the dragged layers
## go. Over their own frame they take that place right away, so the other
## children make room as the pointer moves.
func _update_flow_drop(target: DesignNode, world: Vector2) -> void:
	_flow_target_id = ""
	_flow_index = -1
	if target == null or not target.has_auto_layout():
		return
	var dragged := {}
	for id in _roots:
		dragged[id] = true
	_flow_target_id = target.id
	_flow_index = state.flow_index_at(target, world, dragged)
	var own := _roots.all(func(id):
		var node := state.document.get_node_by_id(id)
		return node != null and node.parent_id == target.id and state.document.is_in_flow(node))
	if not own:
		return
	var flow := state.document.get_flow_children(target).map(func(n): return n.id)
	var others := flow.filter(func(id): return not dragged.has(id))
	var current := flow.find(_roots[0])
	var count_before := flow.slice(0, maxi(current, 0)).filter(func(id): return not dragged.has(id)).size()
	if count_before != _flow_index:
		state.move_into_flow_live(_roots, target.id, _flow_index)
	_flow_target_id = target.id if not others.is_empty() else ""


## The frame the dragged layers would land in, or null for the page. Layers
## inside groups stay in their group.
func _drop_target(world: Vector2) -> DesignNode:
	var only_sections := not _roots.is_empty() and _roots.all(func(id):
		var n := state.document.get_node_by_id(id)
		return n != null and n.is_section())
	return state.frame_at(world, _before, DesignNode.TYPE_SECTION if only_sections else "")


## Moves dragged layers into the frame under the pointer, or out onto the
## page, the way frames adopt layers dropped on them.
func _reparent_dragged() -> void:
	var target := _drop_target(screen_to_world(_last_screen))
	var section_target := state.frame_at(screen_to_world(_last_screen), _before, DesignNode.TYPE_SECTION)
	var target_id := target.id if target else ""
	var moving := _roots.filter(func(id):
		var node := state.document.get_node_by_id(id)
		if node == null or node.is_section() or node.parent_id == target_id:
			return false
		var parent := state.document.get_parent(node)
		return parent == null or not parent.is_group())
	# Sections land only in sections (or on the page).
	var section_id := section_target.id if section_target else ""
	for id in _roots:
		var node := state.document.get_node_by_id(id)
		if node and node.is_section() and node.parent_id != section_id:
			state.document.set_node_props(id, {"parent_id": section_id})
			moving.append(id)
	if moving.is_empty():
		return
	if target and target.has_auto_layout():
		state.move_into_flow_live(moving.filter(func(id): return not state.document.get_node_by_id(id).is_section()), target_id, state.flow_index_at(target, screen_to_world(_last_screen), {}))
		return
	for id in moving:
		if not state.document.get_node_by_id(id).is_section():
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

## Ctrl/Cmd (snap and use_constraints false) resizes without snapping and,
## for frames, without applying their children's constraints.
func _drag_resize(world: Vector2, keep_aspect: bool, from_center: bool, snap := true, use_constraints := true) -> void:
	var scaling := state.tool == AppState.Tool.SCALE
	if scaling:
		keep_aspect = true
	var is_line := _handle == HANDLE_LINE_START or _handle == HANDLE_LINE_END
	var p: Vector2
	var framed := _start_xf != Transform2D.IDENTITY
	if framed:
		# Work in the layer's own box; rounding and snapping only make sense
		# when that box still lines up with the page.
		var aligned := _is_axis_aligned(_start_xf)
		var w := _snapper.snap_point(world) if snap and aligned and _snapper else world
		p = _start_xf.affine_inverse() * w
		if aligned:
			p = _px(p)
		elif snap and _snapper:
			p = _snap_turned_handle(world, p)
	else:
		p = _snap_point(world, snap, is_line or _handle in [0, 2, 3, 4, 6, 7], is_line or _handle in [0, 1, 2, 4, 5, 6])
	if is_line:
		var id: String = _before.keys()[0]
		var d: Dictionary = _before[id]
		var start := Vector2(float(d["x"]), float(d["y"]))
		var end := start + Vector2(float(d["width"]), float(d["height"]))
		var anchor := end if _handle == HANDLE_LINE_START else start
		if keep_aspect:
			p = _px(_snap_angle(anchor, p))
		if _handle == HANDLE_LINE_START:
			state.document.set_node_props(id, {"x": p.x, "y": p.y, "width": end.x - p.x, "height": end.y - p.y})
		else:
			state.document.set_node_props(id, {"width": p.x - start.x, "height": p.y - start.y})
		_show_point_guides(p, snap)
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
	if scaling:
		_drag_scale(ob, new_bounds, from_center)
	elif framed:
		# One rotated layer: its new box, placed back through its own turn.
		var id: String = _roots[0]
		var center := _start_xf * new_bounds.get_center()
		var corner := center - new_bounds.size * 0.5
		state.apply_live(AppState.transform_subtrees(_before, {id: {"x": corner.x, "y": corner.y, "width": new_bounds.size.x, "height": new_bounds.size.y}}, use_constraints))
	else:
		state.apply_live(AppState.resize_subtrees(_before, _roots, ob, new_bounds, use_constraints))
	_guides = []
	_spacing = []
	if snap and _snapper and framed and not _is_axis_aligned(_start_xf):
		# A turned layer: guides through the corners and handle points of
		# the sides this drag moved that landed on a line.
		var pts := _handle_points(new_bounds)
		for i in [(_handle + 7) % 8, _handle, (_handle + 1) % 8]:
			_guides.append_array(_snapper.guides_for_point(_start_xf * pts[i]))
	elif snap and _snapper and (not framed or _is_axis_aligned(_start_xf)):
		# Guides only for the edges this drag moved, on the page.
		var now := state.get_selection_bounds()
		var parts := [[], []]
		for axis in 2:
			if absf(now.position[axis] - _start_page_bounds.position[axis]) > 0.001:
				parts[axis].append(Snapping.START)
			if absf(now.end[axis] - _start_page_bounds.end[axis]) > 0.001:
				parts[axis].append(Snapping.END)
		_guides = _snapper.guides_for_rect(now, parts[0], parts[1])


## The dragged handle of a turned layer, in the layer's own box (`local` is
## `world` mapped there), snapped to other layers and guides. A corner
## snaps where it lands on the page; a side can only slide along the layer's
## own axis, so it snaps when one of its corners or its middle crosses a line.
func _snap_turned_handle(world: Vector2, local: Vector2) -> Vector2:
	var inv := _start_xf.affine_inverse()
	if _handle % 2 == 0:
		return inv * _snapper.snap_point(world)
	var ob := _start_bounds
	var horizontal := _handle == 3 or _handle == 7
	var pts := []
	if horizontal:
		for y in [ob.position.y, ob.get_center().y, ob.end.y]:
			pts.append(_start_xf * Vector2(local.x, y))
	else:
		for x in [ob.position.x, ob.get_center().x, ob.end.x]:
			pts.append(_start_xf * Vector2(x, local.y))
	var axis := _start_xf.basis_xform(Vector2.RIGHT if horizontal else Vector2.DOWN)
	var s := _snapper.snap_along(pts, axis.normalized())
	if is_nan(s):
		return local
	if horizontal:
		local.x += s / axis.length()
	else:
		local.y += s / axis.length()
	return local


## The Scale tool: the selection grows or shrinks about the handle opposite
## the one dragged (or its centre with Alt), and everything in it, strokes,
## radii, effects and text included, scales with it.
func _drag_scale(ob: Rect2, new_bounds: Rect2, from_center: bool) -> void:
	var sx := new_bounds.size.x / ob.size.x if ob.size.x > 0.0 else -1.0
	var sy := new_bounds.size.y / ob.size.y if ob.size.y > 0.0 else -1.0
	var k := maxf(sx, sy)
	if _handle == 1 or _handle == 5:
		k = sy if sy >= 0.0 else sx
	elif _handle == 3 or _handle == 7:
		k = sx if sx >= 0.0 else sy
	if k <= 0.0:
		return
	k = maxf(k, LayerScaling.MIN_FACTOR)
	var anchor := ob.get_center() if from_center else _handle_points(ob)[(_handle + 4) % 8]
	state.apply_live(LayerScaling.scale_snapshot(_before, k, _start_xf * anchor))


## Tools that select and move layers: Move, and Scale, which drags the
## selection handles to scale instead of resize.
func _is_select_tool() -> bool:
	return state.tool == AppState.Tool.MOVE or state.tool == AppState.Tool.SCALE


static func _is_axis_aligned(xf: Transform2D) -> bool:
	return is_zero_approx(xf.x.x * xf.x.y)


# --- Rotate -----------------------------------------------------------------

func _begin_rotate(screen: Vector2) -> void:
	_begin(Drag.ROTATE, screen)
	_roots = state.get_editable_ids()
	_before = state.snapshot_subtrees(_roots)
	var line := _single_line_selected()
	var frame := _selection_frame()
	_rotate_pivot = line.get_center() if line else frame["xf"] * frame["rect"].get_center()
	_rotate_start_angle = (_press_world - _rotate_pivot).angle()
	_rotate_degrees = 0.0
	_rotate_start_degrees = 0.0
	if _roots.size() == 1:
		_rotate_start_degrees = state.document.get_node_by_id(_roots[0]).get_rotation_degrees()


## Shift snaps the angle to 15° steps: a single layer's own angle, or the
## amount a multi-layer selection has turned.
func _drag_rotate(world: Vector2, snap: bool) -> void:
	var turned := -rad_to_deg(angle_difference(_rotate_start_angle, (world - _rotate_pivot).angle()))
	if snap:
		var target := snappedf(_rotate_start_degrees + turned, ROTATE_SNAP)
		turned = target - _rotate_start_degrees
	_rotate_degrees = turned
	state.apply_live(AppState.rotate_snapshot(_before, _rotate_pivot, turned))


static func _sign1(v: float) -> float:
	return -1.0 if v < 0.0 else 1.0


static func _snap_angle(anchor: Vector2, p: Vector2) -> Vector2:
	var rel := p - anchor
	if rel == Vector2.ZERO:
		return p
	var a := snappedf(rel.angle(), PI / 4.0)
	return anchor + Vector2.from_angle(a) * rel.length()


## The box the handles sit on: {"rect": box, "xf": box to document}.
func _selection_frame() -> Dictionary:
	var ids := state.get_editable_ids()
	if ids.size() == 1:
		var node := state.document.get_node_by_id(ids[0])
		if node.is_transformed():
			return {"rect": node.get_rect(), "xf": node.get_transform()}
	return {"rect": state.get_selection_bounds(), "xf": Transform2D.IDENTITY}


## Handle positions of the selection frame on screen (see _handle_points).
func _frame_screen_points() -> PackedVector2Array:
	var frame := _selection_frame()
	var pts := _handle_points(frame["rect"])
	var xf: Transform2D = frame["xf"]
	for i in pts.size():
		pts[i] = world_to_screen(xf * pts[i])
	return pts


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
	# The Scale tool scales a line by its box, like any other layer.
	if state.tool == AppState.Tool.SCALE:
		return null
	var ids := state.get_editable_ids()
	if ids.size() != 1:
		return null
	var node := state.document.get_node_by_id(ids[0])
	return node if node.type == DesignNode.TYPE_LINE else null


func _handle_at(screen: Vector2) -> int:
	if state == null or not _is_select_tool() or text_session or state.is_editing_path():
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
	var pts := _frame_screen_points()
	for i in [0, 2, 4, 6]:
		if pts[i].distance_to(screen) <= HANDLE_GRAB * 1.2:
			return i
	# Edges resize anywhere along their length.
	var g := HANDLE_GRAB * 0.75
	for i in [1, 3, 5, 7]:
		var a := pts[i - 1]
		var b := pts[(i + 1) % 8]
		var along := (screen - a).dot(b - a) / maxf((b - a).length_squared(), 0.0001)
		if along > 0.0 and along < 1.0 and Geometry2D.get_closest_point_to_segment(screen, a, b).distance_to(screen) <= g:
			return i
	return -1


## The corner (0-3 clockwise from the frame's top-left, or 4/5 for a line's
## start/end) whose rotate zone is under `screen`, or -1.
func _rotate_corner_at(screen: Vector2) -> int:
	if state == null or state.tool != AppState.Tool.MOVE or not state.can_rotate(state.get_editable_ids()):
		return -1
	var line := _single_line_selected()
	if line:
		if line.hit_test(screen_to_world(screen), HIT_TOLERANCE / zoom):
			return -1
		var ends := [world_to_screen(line.position), world_to_screen(line.get_end())]
		for i in 2:
			var d: float = ends[i].distance_to(screen)
			if d > HANDLE_GRAB and d <= HANDLE_GRAB + ROTATE_REACH:
				return 4 + i
		return -1
	var pts := _frame_screen_points()
	var corners := PackedVector2Array([pts[0], pts[2], pts[4], pts[6]])
	if Geometry2D.is_point_in_polygon(screen, corners):
		return -1
	for i in 4:
		if corners[i].distance_to(screen) <= HANDLE_GRAB + ROTATE_REACH:
			return i
	return -1


## Screen direction from the frame's centre out through a rotate zone.
func _rotate_zone_angle(corner: int) -> float:
	var line := _single_line_selected()
	if line:
		var c := world_to_screen(line.get_center())
		var end := world_to_screen(line.position if corner == 4 else line.get_end())
		return (end - c).angle()
	var pts := _frame_screen_points()
	var c := (pts[0] + pts[4]) * 0.5
	return (pts[corner * 2] - c).angle()


# --- Marquee ----------------------------------------------------------------

## Selects the layers the marquee touches, at one level: on the page, or
## inside the top-level frame the drag started in. Top-level frames are only
## selected when the marquee encloses them.
func _drag_marquee(pos: Vector2) -> void:
	_marquee_rect = Rect2(_press_screen, pos - _press_screen).abs()
	var world_rect := Rect2(screen_to_world(_marquee_rect.position), _marquee_rect.size / zoom)
	var ids := _marquee_base.duplicate()
	for node in state.document.nodes_in_rect(world_rect, _marquee_parent):
		if (node.is_section() or (node.is_frame() and state.document.is_top_level(node))) and not world_rect.encloses(node.get_bounds()):
			continue
		if not ids.has(node.id):
			ids.append(node.id)
	state.set_selection(ids)


# --- Create -----------------------------------------------------------------

func _begin_create(screen: Vector2, snap := true) -> void:
	_structure_before = state.capture()
	_snapper = _make_snapper([])
	var node := AppState.create_node_for_tool(state.tool)
	node.name = state.document.next_name(node.type, AppState.tool_label(state.tool) if state.tool == AppState.Tool.ARROW else "")
	node.position = _snap_point(screen_to_world(screen), snap)
	node.size = Vector2.ZERO
	# Shapes and frames drawn inside a frame go into it, in front (sections
	# only go into sections).
	var parent := state.frame_at(node.position, {}, node.type)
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


func _drag_create(world: Vector2, constrain: bool, from_center: bool, snap := true) -> void:
	var node := state.document.get_node_by_id(_creating_id)
	if node == null:
		return
	var p := _snap_point(world, snap)
	var start := _press_world
	if node.type == DesignNode.TYPE_LINE:
		if constrain:
			p = _px(_snap_angle(start, p))
		_show_point_guides(p, snap)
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
	_show_point_guides(start + d, snap)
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
	if (node.is_frame() or node.is_section()) and was_dragged:
		_adopt_enclosed(node)
	state.commit_structure("Add " + ("arrow" if node.is_arrow() else DesignNode.type_label(node.type).to_lower()), _structure_before)
	_structure_before = {}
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
	state.text_session = text_session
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
	state.text_session = null
	_blink.stop()
	session.finish()
	state.text_edit_changed.emit()
	if state.document.has_node_id(session.node_id):
		state.set_selection([session.node_id])
	_update_cursor()
	queue_redraw()


## The edited layer went away (undo, new document): drop the session.
func _drop_session() -> void:
	if text_session:
		text_session = null
		state.text_session = null
		_blink.stop()
		state.text_edit_changed.emit()
		queue_redraw()


func _on_selection_changed() -> void:
	if text_session and state.selection != [text_session.node_id]:
		end_text_edit()
	queue_redraw()


func _on_text_session_changed() -> void:
	state.text_edit_changed.emit()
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
	var local := node.get_transform().affine_inverse() * screen_to_world(screen) - node.position
	return node.get_text_layout().index_at(local)


func _over_edited_text(screen: Vector2) -> bool:
	var node := text_session.get_node()
	return node != null and node.hit_test(screen_to_world(screen), HIT_TOLERANCE / zoom)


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
	# Text made inside a frame goes into it, in front.
	var parent := state.frame_at(node.position)
	var index := -1
	if parent:
		node.parent_id = parent.id
		for id in [parent.id] + state.document.get_descendant_ids(parent.id):
			index = maxi(index, state.document.index_of(id) + 1)
	state.document.add_node(node, index)
	state.set_tool(AppState.Tool.MOVE)
	begin_text_edit(node.id, false, true)


## A frame drawn around layers takes in the ones it fully encloses.
func _adopt_enclosed(frame: DesignNode) -> void:
	var bounds := frame.get_bounds()
	var adopted := []
	for sibling in state.document.get_children(frame.parent_id):
		if sibling != frame and sibling.visible and not sibling.locked and frame.can_hold(sibling.type) and bounds.encloses(sibling.get_bounds()):
			adopted.append(sibling.id)
	if adopted.is_empty():
		return
	for id in adopted:
		state.document.set_node_props(id, {"parent_id": frame.id})
	state.document.set_order(state.document.get_tree_order())


# --- Frame labels -----------------------------------------------------------

## Components, instances and the layers inside them are outlined in the
## component colour.
func _outline_color(node: DesignNode) -> Color:
	if node.is_component() or node.is_component_set() or node.is_instance() or state.document.is_inside_instance(node.id):
		return UiTheme.COMPONENT
	return ACCENT


## Width of the icon in front of a component's or instance's name label.
func _label_icon_width(frame: DesignNode) -> float:
	return FRAME_LABEL_SIZE + 3.0 if frame.is_component() or frame.is_component_set() or frame.is_instance() else 0.0


## Layers with a name label on the canvas, back to front: sections and
## top-level frames (on the page or directly in a section).
func _labelled_nodes() -> Array:
	var out := []
	_collect_labelled(state.document.get_child_map(), "", out)
	return out


func _collect_labelled(child_map: Dictionary, parent_id: String, out: Array) -> void:
	for node: DesignNode in child_map.get(parent_id, []):
		if node.is_section():
			out.append(node)
			_collect_labelled(child_map, node.id, out)
		elif node.is_frame():
			out.append(node)


## Name labels above top-level frames, and the title pill inside the
## top-left corner of a section, in screen space.
func _frame_label_rect(frame: DesignNode) -> Rect2:
	var font := get_theme_default_font()
	var r := _bounds_to_screen(frame.get_bounds())
	if frame.is_section():
		var tw := font.get_string_size(frame.name, HORIZONTAL_ALIGNMENT_LEFT, -1, SECTION_LABEL_SIZE).x
		var pill := Vector2(tw + SECTION_LABEL_PAD * 2.0, font.get_height(SECTION_LABEL_SIZE) + 8.0)
		pill.x = minf(pill.x, maxf(r.size.x - SECTION_LABEL_INSET * 2.0, 24.0))
		return Rect2(r.position + Vector2(SECTION_LABEL_INSET, SECTION_LABEL_INSET), pill)
	var text_w := font.get_string_size(frame.name, HORIZONTAL_ALIGNMENT_LEFT, -1, FRAME_LABEL_SIZE).x + _label_icon_width(frame)
	var h := font.get_height(FRAME_LABEL_SIZE)
	var w := minf(text_w, maxf(r.size.x, 24.0))
	return Rect2(Vector2(r.position.x, r.position.y - FRAME_LABEL_GAP - h), Vector2(w, h))


func _frame_label_at(screen: Vector2) -> DesignNode:
	if state == null or not _is_select_tool():
		return null
	var labelled := _labelled_nodes()
	for i in range(labelled.size() - 1, -1, -1):
		var node: DesignNode = labelled[i]
		if state.document.is_effectively_visible(node) and not state.document.is_effectively_locked(node) and _frame_label_rect(node).grow(2).has_point(screen):
			return node
	return null


# --- Hover and cursor -------------------------------------------------------

func _update_hover(pos: Vector2) -> void:
	_hover_pos = pos
	var id := ""
	if dev_mode and state.tool == AppState.Tool.MOVE and not _space_held:
		var node := _pick(pos, true)
		if node:
			id = node.id
	elif _is_select_tool() and not _space_held and text_session == null and not state.is_editing_path():
		var node := _pick(pos)
		if node and not (_is_see_through_frame(node) and _frame_label_at(pos) == null):
			id = node.id
	elif state.tool == AppState.Tool.IMAGE and not _space_held:
		# Clicking a shape with the image tool fills it with the image.
		var node := state.document.node_at(screen_to_world(pos), HIT_TOLERANCE / zoom)
		if node and node.accepts_image_fill():
			id = node.id
	if id != _hover_id:
		_hover_id = id
		queue_redraw()
	_update_cursor(pos)


func _update_cursor(pos := Vector2(-1, -1)) -> void:
	if pos == Vector2(-1, -1):
		pos = get_local_mouse_position()
	var shape := CURSOR_ARROW
	var guide_cursor := guide_overlay.cursor_at(pos) if state and guide_overlay and (_drag == Drag.NONE or _drag == Drag.GUIDE) else -1
	var spacing_cursor := layout_handles.cursor_at(pos) if state and layout_handles and _drag == Drag.NONE and not _space_held and _handle_at(pos) == -1 else -1
	if spacing_cursor != -1:
		shape = spacing_cursor as CursorShape
	elif _drag == Drag.GUIDE or (guide_cursor != -1 and guide_overlay.ruler_axis_at(pos) != -1):
		shape = guide_cursor as CursorShape
	elif _drag == Drag.PAN or _space_held or (state and state.tool == AppState.Tool.HAND):
		shape = CURSOR_DRAG
	elif state and (AppState.is_shape_tool(state.tool) or state.tool == AppState.Tool.IMAGE or path_tools.wants_crosshair()):
		shape = CURSOR_CROSS
	elif state and state.tool == AppState.Tool.TEXT:
		shape = CURSOR_IBEAM
	elif text_session and (_drag == Drag.TEXT_SELECT or _over_edited_text(pos)):
		shape = CURSOR_IBEAM
	elif dev_mode:
		shape = CURSOR_ARROW
	elif _crop_id != "" or _drag == Drag.CROP_MOVE or _drag == Drag.CROP_SCALE:
		var corner := _crop_corner_at(pos) if _drag == Drag.NONE else (_handle if _drag == Drag.CROP_SCALE else -1)
		match corner:
			0, 4:
				shape = CURSOR_FDIAGSIZE
			2, 6:
				shape = CURSOR_BDIAGSIZE
			_:
				var crop_node := _crop_node()
				shape = CURSOR_MOVE if _drag == Drag.CROP_MOVE or (crop_node and _crop_shown.has_point(_screen_to_layer(crop_node, pos))) else CURSOR_ARROW
	else:
		var h := _handle if _drag == Drag.RESIZE else (_handle_at(pos) if _drag == Drag.NONE else -1)
		if h == HANDLE_LINE_START or h == HANDLE_LINE_END:
			shape = CURSOR_CROSS
		elif h >= 0:
			shape = _resize_cursor(h)
		elif _drag == Drag.ROTATE or (_drag == Drag.NONE and _rotate_corner_at(pos) != -1):
			var angle := (pos - world_to_screen(_rotate_pivot)).angle() if _drag == Drag.ROTATE else _rotate_zone_angle(_rotate_corner_at(pos))
			shape = _use_rotate_cursor(angle)
		elif guide_cursor != -1 and state.tool == AppState.Tool.MOVE:
			shape = guide_cursor as CursorShape
	mouse_default_cursor_shape = shape


## Resize cursor matching the on-screen direction of handle `h`.
func _resize_cursor(h: int) -> CursorShape:
	var pts := _frame_screen_points()
	var dir := pts[h] - (pts[0] + pts[4]) * 0.5
	var deg := fposmod(rad_to_deg(dir.angle()), 180.0)
	if deg < 22.5 or deg >= 157.5:
		return CURSOR_HSIZE
	if deg < 67.5:
		return CURSOR_FDIAGSIZE
	if deg < 112.5:
		return CURSOR_VSIZE
	return CURSOR_BDIAGSIZE


## Godot has no rotate cursor, so the canvas borrows the otherwise unused
## "help" shape and gives it a drawn arrow facing the right way.
func _use_rotate_cursor(angle: float) -> CursorShape:
	if DisplayServer.get_name() == "headless":
		return CURSOR_HELP
	var step := int(roundf(fposmod(rad_to_deg(angle), 360.0) / 5.0)) % 72
	if step != _rotate_cursor_step:
		_rotate_cursor_step = step
		var img := RotateCursor.get_image(angle)
		Input.set_custom_mouse_cursor(img, Input.CURSOR_HELP, Vector2(img.get_width(), img.get_height()) * 0.5)
	return CURSOR_HELP


# --- Drawing ----------------------------------------------------------------

## Turns this canvas into a hidden renderer for EffectsRenderer.
func make_proxy(p_state: AppState) -> void:
	state = p_state
	_centered = true


func _draw() -> void:
	if state == null:
		return
	if not proxy.is_empty():
		_draw_proxy()
		return
	# The background and layers are drawn by CanvasContent's surfaces, which
	# sit behind this control; everything drawn here is overlay.
	_update_content()
	if present_root_id != "":
		return
	if show_layout_grids:
		guide_overlay.draw_layout_grids()
	_draw_frame_labels(state.document.get_child_map()[""])
	_draw_frame_labels(_labelled_nodes())
	if not outline_mode:
		_draw_slices()
	_draw_component_sets()
	if show_pixel_grid and zoom >= PIXEL_GRID_MIN_ZOOM:
		_draw_pixel_grid()
	guide_overlay.draw_guides()
	_draw_overlay()
	layout_handles.draw()
	_gradient.draw()
	if prototype_mode:
		prototype_overlay.draw()
	if show_rulers:
		_draw_rulers()
		guide_overlay.draw_ruler_labels()


## The part of the document the content surfaces draw: the view plus a
## margin on each side (just the view for proxies and Present mode). Layers
## outside it are left out, and effects are rendered for what lies inside.
func content_view() -> Rect2:
	var view := Rect2(screen_to_world(Vector2.ZERO), size / zoom)
	if not proxy.is_empty() or present_root_id != "" or not _content_region.has_area():
		return view
	return _content_region


## Redraws the layers when something they show changed. When only the view
## moved, and it is still inside the region the surfaces hold, the surfaces
## are moved instead: hovering, selecting and panning cost no redraw.
func _update_content() -> void:
	var key := [zoom, size, outline_mode, present_root_id, _crop_id, state.document, state.document.current_page]
	var view := Rect2(screen_to_world(Vector2.ZERO), size / zoom)
	# Outline mode draws in screen space, so it is always redrawn.
	if not _content_dirty and present_root_id == "" and not outline_mode and key == _content_key \
			and (_content_region.encloses(view) or (not _content.culled_any and not effects.area_limited)):
		_content.shift(pan - _content_pan)
		return
	_content_dirty = false
	_content_key = key
	_content_pan = pan
	_content_region = Rect2()
	if present_root_id == "" and view.has_area():
		_content_region = view.grow_individual(view.size.x * CONTENT_MARGIN, view.size.y * CONTENT_MARGIN, view.size.x * CONTENT_MARGIN, view.size.y * CONTENT_MARGIN)
	_content.update()


## A proxy draws one layer without its effects ("id"), the layers under a
## soft mask with theirs ("ids"), or everything painted before a layer
## ("stop_id", the backdrop of a background blur).
## Proxies draw blend modes as Normal.
func _draw_proxy() -> void:
	var child_map := state.document.get_child_map()
	draw_set_transform(pan, 0.0, Vector2(zoom, zoom))
	if proxy.has("stop_id"):
		draw_rect(Rect2(screen_to_world(Vector2.ZERO), size / zoom), state.document.background)
		var stop_id := str(proxy["stop_id"])
		# Only what lies inside this proxy's area can show.
		for op in CanvasContent.collect(state.document, false, effects, "", Rect2(screen_to_world(Vector2.ZERO), size / zoom)):
			if _is_within(op["node"], stop_id):
				break
			_draw_op(op)
	elif proxy.has("ids"):
		# The layers under a soft mask, with their own effects.
		if effects == null:
			effects = EffectsRenderer.new()
			effects.name = "Effects"
			add_child(effects)
			effects.setup(self)
		effects.begin_frame()
		for id in proxy["ids"]:
			var node := state.document.get_node_by_id(str(id))
			if node and node.visible:
				_draw_tree(node, child_map, 1.0, PackedVector2Array())
		effects.end_frame()
	else:
		var node := state.document.get_node_by_id(str(proxy.get("id", "")))
		if node and node.visible:
			_draw_tree_content(node, child_map, 1.0, PackedVector2Array())
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## True if `node` is the layer `id` or inside it.
func _is_within(node: DesignNode, id: String) -> bool:
	var n := node
	while n:
		if n.id == id:
			return true
		n = state.document.get_node_by_id(n.parent_id) if n.parent_id != "" else null
	return false


## Draws a layer and its children right away onto the current target,
## with effects. Used by EffectsRenderer and proxies.
func _draw_tree(node: DesignNode, child_map: Dictionary, alpha: float, clip: PackedVector2Array) -> void:
	var ops := []
	CanvasContent.collect_tree(node, child_map, alpha, clip, Paint.BLEND_NORMAL, ops, effects)
	for op in ops:
		_draw_op(op)


## Draws a layer and its children without the layer's own effects.
func _draw_tree_content(node: DesignNode, child_map: Dictionary, alpha: float, clip: PackedVector2Array) -> void:
	var ops := []
	CanvasContent.collect_tree(node, child_map, alpha, clip, Paint.BLEND_NORMAL, ops, effects, false)
	for op in ops:
		_draw_op(op)


func _draw_op(op: Dictionary) -> void:
	match op["part"]:
		"fills":
			_draw_fill(op["node"], op["alpha"], op["clip"], op["index"])
		"strokes":
			_draw_stroke(op["node"], op["alpha"], op["clip"])
		"text":
			var mode := int(op.get("mode", TEXT_ALL))
			if op.has("pair"):
				# Painted text: the mask when it has a surface of its own,
				# otherwise every character in one colour.
				var own_surface: bool = op["pair"]["surface"] and not outline_mode
				if op.get("paint", false):
					mode = TEXT_MASK if own_surface else TEXT_ALL
				elif not own_surface:
					return
			_draw_text(op["node"], op["alpha"], Color(0, 0, 0, 0), op["clip"], mode)
		"effects_under", "effects_over":
			effects.draw_layer(op["node"], op["child_map"], op["alpha"], op["clip"], "under" if op["part"] == "effects_under" else "over")
		"effects":
			effects.draw_layer(op["node"], op["child_map"], op["alpha"], op["clip"])
		"masked":
			effects.draw_masked(op["node"], op["ids"], op["child_map"], op["alpha"], op["clip"])


func _draw_pixel_grid() -> void:
	var top_left := screen_to_world(Vector2.ZERO).floor()
	var bottom_right := screen_to_world(size).ceil()
	for x in range(int(top_left.x), int(bottom_right.x) + 1):
		var sx := roundf(world_to_screen(Vector2(x, 0)).x) + 0.5
		draw_line(Vector2(sx, 0), Vector2(sx, size.y), GRID_COLOR, 1.0)
	for y in range(int(top_left.y), int(bottom_right.y) + 1):
		var sy := roundf(world_to_screen(Vector2(0, y)).y) + 0.5
		draw_line(Vector2(0, sy), Vector2(size.x, sy), GRID_COLOR, 1.0)


## Draws operations made by CanvasContent.collect() onto `ci` (a content
## surface). `last` is true for the topmost surface, which also shows the
## crop ghost while an image is being cropped.
func draw_ops(ci: CanvasItem, ops: Array, last: bool) -> void:
	_ci = ci
	if outline_mode:
		for op in ops:
			var node: DesignNode = op["node"]
			if node.type == DesignNode.TYPE_TEXT:
				# Text stays readable in outline mode, in plain black.
				_draw_text(node, 1.0, Color(0, 0, 0, 0.85))
			else:
				_draw_outline(node, Color(0, 0, 0, 0.85), 1.0)
	else:
		ci.draw_set_transform(pan, 0.0, Vector2(zoom, zoom))
		for op in ops:
			_draw_op(op)
		if last and _crop_id != "":
			_draw_crop_ghost()
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_ci = self


## The polygons a layer's fills cover, clipped to `clip` (empty for none).
## Open and self-crossing vector paths fill as design tools fill them.
func _fill_polygons(node: DesignNode, clip: PackedVector2Array) -> Array:
	var out := []
	var region := _region_of(node)
	if not region.is_empty():
		# Boolean results and multi-path vectors come as convex pieces.
		for poly: PackedVector2Array in region["fills"]:
			var parts: Array = [poly] if clip.is_empty() else Geometry2D.intersect_polygons(poly, clip)
			for part: PackedVector2Array in parts:
				if part.size() >= 3:
					out.append(part)
		return out
	if node.is_vector():
		var pts := node.get_transform() * node.get_path_polyline()
		if pts.size() < 3:
			return out
		# Clipping a self-intersecting outline against nothing splits it into
		# simple polygons that can be triangulated; ones inside another are
		# holes.
		var polys: Array = [pts]
		if Geometry2D.triangulate_polygon(pts).is_empty():
			polys = Geometry2D.merge_polygons(pts, PackedVector2Array())
		for poly: PackedVector2Array in polys:
			var is_hole := false
			for other: PackedVector2Array in polys:
				if other != poly and Geometry2D.is_point_in_polygon(poly[0], other):
					is_hole = true
			if is_hole:
				continue
			var parts: Array = [poly] if clip.is_empty() else Geometry2D.intersect_polygons(poly, clip)
			for part: PackedVector2Array in parts:
				if part.size() >= 3 and not Geometry2D.triangulate_polygon(part).is_empty():
					out.append(part)
		return out
	var b := node.get_rect()
	if b.size.x <= 0.0 or b.size.y <= 0.0:
		return out
	var outline := node.get_outline()
	if outline.size() < 3:
		return out
	var polys: Array = [outline] if clip.is_empty() else Geometry2D.intersect_polygons(outline, clip)
	for poly: PackedVector2Array in polys:
		if poly.size() >= 3 and Geometry2D.is_polygon_clockwise(poly) == Geometry2D.is_polygon_clockwise(outline):
			out.append(poly)
	return out


## The area of a boolean group or a vector layer with several sub-paths, in
## document coordinates: {"rings", "fills"} (see PathBoolean), or {} for
## other layers.
func _region_of(node: DesignNode) -> Dictionary:
	if node.is_boolean():
		return state.document.get_boolean_result(node)
	if node.is_vector() and node.has_subpaths():
		var region := node.get_path_region()
		var xf := node.get_transform()
		if xf == Transform2D.IDENTITY:
			return region
		return {"rings": region["rings"].map(func(r): return xf * r), "fills": region["fills"].map(func(f): return xf * f)}
	return {}


## Draws a layer's fills (or only fill `index`), bottom to top.
func _draw_fill(node: DesignNode, alpha: float, clip: PackedVector2Array, index := -1) -> void:
	if node.type == DesignNode.TYPE_LINE or node.type == DesignNode.TYPE_TEXT or not node.has_fill():
		return
	var polys := _fill_polygons(node, clip)
	if polys.is_empty():
		return
	var u2w := Paint.unit_to_world(node)
	var smooth := not node.has_visible_stroke()
	for i in node.fills.size():
		if index >= 0 and i != index:
			continue
		var paint: Dictionary = node.fills[i]
		if not Paint.is_visible(paint):
			continue
		# Polygons are not antialiased; a hairline of the top fill smooths the edge.
		var hairline := 1.0 / zoom if smooth and i == node.fills.size() - 1 else 0.0
		var region := _region_of(node)
		if not region.is_empty():
			# Convex pieces: a hairline round each would show their seams, so
			# it goes round the outline instead.
			if hairline > 0.0 and paint.get("type") == Paint.SOLID:
				var c := Paint.first_color(paint)
				c.a *= float(paint.get("opacity", 1.0)) * alpha
				if c.a >= 0.99:
					for ring: PackedVector2Array in region["rings"]:
						var line := ring.duplicate()
						line.append(ring[0])
						var pieces: Array = [line] if clip.is_empty() else Geometry2D.intersect_polyline_with_polygon(line, clip)
						for piece: PackedVector2Array in pieces:
							_ci.draw_polyline(piece, c, hairline, true)
			hairline = 0.0
		for poly in polys:
			if Paint.is_image(paint):
				PaintRenderer.draw_image(_ci, paint, poly, node, state.document, alpha)
			else:
				PaintRenderer.draw_fill(_ci, paint, poly, u2w, alpha, hairline)


## Draws a layer's strokes at its stroke position. Lines draw their caps
## with the stroke paints too.
func _draw_stroke(node: DesignNode, alpha: float, clip: PackedVector2Array) -> void:
	if not node.has_visible_stroke():
		return
	var u2w := Paint.unit_to_world(node)
	var w := node.stroke_width
	var bands := []
	var cap_fills := []
	if node.type == DesignNode.TYPE_LINE:
		var geo := node.get_line_geometry()
		for line: PackedVector2Array in [geo["shaft"]] + geo["strokes"]:
			bands.append([PaintRenderer.stroke_band(line, false, Paint.STROKE_CENTER, w), false])
		cap_fills = geo["fills"]
	elif node.is_boolean():
		# Every outline of the result is stroked. Holes run the other way, so
		# inside and outside swap for them.
		for ring: PackedVector2Array in state.document.get_boolean_result(node)["rings"]:
			var align := node.stroke_align
			if Geometry2D.is_polygon_clockwise(ring):
				align = {Paint.STROKE_INSIDE: Paint.STROKE_OUTSIDE, Paint.STROKE_OUTSIDE: Paint.STROKE_INSIDE}.get(align, align)
			bands.append([PaintRenderer.stroke_band(ring, true, align, w), true])
	elif node.is_vector() and node.has_subpaths():
		var xf := node.get_transform()
		var ranges := node.get_subpath_ranges()
		var lines := node.get_path_polylines()
		for k in lines.size():
			var line: PackedVector2Array = xf * lines[k]
			if line.size() >= 2:
				bands.append([PaintRenderer.stroke_band(line, ranges[k][2], node.stroke_align, w), ranges[k][2]])
	elif node.is_vector():
		var pts := node.get_transform() * node.get_path_polyline()
		if pts.size() < 2:
			return
		bands.append([PaintRenderer.stroke_band(pts, node.path_closed, node.stroke_align, w), node.path_closed])
	else:
		var b := node.get_rect()
		if b.size.x <= 0.0 or b.size.y <= 0.0:
			return
		var pts := node.get_outline()
		if pts.size() < 3:
			return
		bands.append([PaintRenderer.stroke_band(pts, true, node.stroke_align, w), true])
	for paint in node.strokes:
		if not Paint.is_visible(paint):
			continue
		for band in bands:
			PaintRenderer.draw_band(_ci, paint, band[0], band[1], u2w, alpha, 1.0 / zoom, clip)
		for pts: PackedVector2Array in cap_fills:
			var parts: Array = [pts] if clip.is_empty() else Geometry2D.intersect_polygons(pts, clip)
			for part: PackedVector2Array in parts:
				if part.size() >= 3:
					PaintRenderer.draw_fill(_ci, paint, part, u2w, alpha, 1.0 / zoom)


## Component sets are always outlined with a dashed line in the component
## colour, like a container on the canvas rather than part of the design.
func _draw_component_sets() -> void:
	for node in overlay_nodes("sets"):
		if not node.is_component_set() or not node.visible:
			continue
		var r := _bounds_to_screen(node.get_bounds())
		var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
		for i in 4:
			draw_dashed_line(corners[i], corners[(i + 1) % 4], UiTheme.COMPONENT, 1.0, 5.0)


func _draw_frame_labels(labelled: Array) -> void:
	var font := get_theme_default_font()
	for node: DesignNode in labelled:
		if not state.document.is_effectively_visible(node):
			continue
		if node.is_section():
			_draw_section_label(node, font)
			continue
		var r := _frame_label_rect(node)
		var selected := state.is_selected(node.id)
		var color := ACCENT if selected or node.id == _hover_id else UiTheme.TEXT_SECONDARY
		var icon_w := _label_icon_width(node)
		if icon_w > 0.0:
			color = UiTheme.COMPONENT
			Icons.draw(self, node.get_icon(), Rect2(r.position + Vector2(0, (r.size.y - FRAME_LABEL_SIZE) * 0.5), Vector2(FRAME_LABEL_SIZE, FRAME_LABEL_SIZE)), color)
		draw_string(font, r.position + Vector2(icon_w, font.get_ascent(FRAME_LABEL_SIZE)), node.name, HORIZONTAL_ALIGNMENT_LEFT, maxf(r.size.x - icon_w, 1.0), FRAME_LABEL_SIZE, color, TextServer.JUSTIFICATION_NONE)


## A section's title: a rounded pill inside its top-left corner, tinted from
## the section's fill, or in the accent colour while selected or hovered.
func _draw_section_label(node: DesignNode, font: Font) -> void:
	var r := _frame_label_rect(node)
	var active := state.is_selected(node.id) or node.id == _hover_id
	var base: Color = node.fill if node.has_fill() else Color.WHITE
	base.a = 1.0
	var bg := ACCENT if active else (base.darkened(0.1) if base.get_luminance() > 0.5 else base.lightened(0.15))
	var fg := Color.WHITE if active or bg.get_luminance() < 0.5 else Color(0, 0, 0, 0.8)
	var box := UiTheme.box(bg, 5)
	draw_style_box(box, r)
	draw_string(font, r.position + Vector2(SECTION_LABEL_PAD, (r.size.y - font.get_height(SECTION_LABEL_SIZE)) * 0.5 + font.get_ascent(SECTION_LABEL_SIZE)),
		node.name, HORIZONTAL_ALIGNMENT_LEFT, maxf(r.size.x - SECTION_LABEL_PAD * 2.0, 1.0), SECTION_LABEL_SIZE, fg, TextServer.JUSTIFICATION_NONE)


## Slices paint nothing; a faint dashed outline shows where they are.
func _draw_slices() -> void:
	for node in overlay_nodes("slices"):
		if not node.is_slice() or not state.document.is_effectively_visible(node):
			continue
		var r := _bounds_to_screen(node.get_bounds())
		var color := ACCENT if state.is_selected(node.id) or node.id == _hover_id else Color(0, 0, 0, 0.35)
		for edge in [[r.position, Vector2(r.end.x, r.position.y)], [Vector2(r.end.x, r.position.y), r.end],
				[r.end, Vector2(r.position.x, r.end.y)], [Vector2(r.position.x, r.end.y), r.position]]:
			draw_dashed_line(edge[0], edge[1], color, 1.0, 4.0)


## Text is drawn in screen space at a font size close to its size on screen
## (FontLibrary.render_size), with a small scale making up the rest, so it is
## sharp at any zoom while glyphs land exactly where the layout puts them.
## Each run of one style is drawn with its own font, size and colour, then
## underlines, strike lines and list markers.
##
## Inside a clipping frame (or mask), lines entirely outside the clip are
## skipped and lines that cross its edge are cut glyph by glyph against the
## clip polygon, whatever the text's and the frame's rotation.
##
## `mode` picks which characters are drawn: TEXT_ALL, TEXT_MASK (only the
## characters painted with the layer's fill stack, in white, as the mask a
## CanvasContent paint surface fills) or TEXT_OWN (only characters with a
## colour of their own).
func _draw_text(node: DesignNode, alpha: float, override := Color(0, 0, 0, 0), clip := PackedVector2Array(), mode := TEXT_ALL) -> void:
	if node.text == "":
		return
	var layout := node.get_text_layout()
	var view := Transform2D(0.0, Vector2(zoom, zoom), 0.0, pan)
	var xf := node.get_transform()
	var to_doc := view * xf
	# The clip in the text's own (unrotated) coordinates.
	var cut := PackedVector2Array()
	var cut_box := Rect2()
	var cut_convex := true
	if not clip.is_empty():
		cut = xf.affine_inverse() * clip
		cut_box = _points_box(cut)
		cut_convex = _is_convex(cut)
	var raster_cache := {}
	var cut_cache := {}
	for line in layout.lines:
		var line_rect := Rect2(node.position + Vector2(float(line["x"]) - float(line["indent"]), float(line["top"])),
			Vector2(float(line["width"]) + float(line["indent"]), float(line["height"])))
		var line_cut := PackedVector2Array()
		if not cut.is_empty():
			if not cut_box.intersects(line_rect.grow(float(line["height"]) * 0.5)):
				continue
			if not (cut_convex and _rect_inside(line_rect.grow(float(line["height"]) * 0.5), cut)):
				line_cut = cut
		var origin_y := float(line["baseline"])
		var carets: PackedFloat32Array = line["carets"]
		var t: String = line["text"]
		for span in layout.draw_spans(line):
			var st: Dictionary = layout.styles[span[2]]
			var color := _text_color(st, alpha, override, mode)
			if color.a <= 0.0:
				continue
			var r := _text_raster(st, raster_cache)
			if r.is_empty():
				continue
			var k: float = r["k"]
			_ci.draw_set_transform_matrix(to_doc * Transform2D(0.0, Vector2.ONE / k, 0.0, node.position))
			var dcut := _drawing_cut(line_cut, node.position, k, cut_cache)
			var f: Font = st["font"]
			var a: int = span[0]
			var b: int = span[1]
			if not layout.needs_per_char(line, span[2]):
				var at := Vector2(float(line["x"]) + carets[a], origin_y) * k
				_draw_text_run(f, at, t.substr(a, b - a), r["raster"], color, dcut)
				continue
			for i in range(a, b):
				var c := t[i]
				if c != " " and c != "\t":
					_draw_text_run(f, Vector2(float(line["x"]) + carets[i], origin_y) * k, c, r["raster"], color, dcut)
		# Underlines, strike lines and the list marker.
		var decorations: Array = line["decorations"]
		var marker: Dictionary = line["marker"]
		if decorations.is_empty() and marker.is_empty():
			continue
		_ci.draw_set_transform_matrix(to_doc)
		for deco in decorations:
			var st: Dictionary = layout.styles[deco[1]]
			var color := _text_color(st, alpha, override, mode)
			var rect: Rect2 = deco[0]
			rect.position += node.position
			if color.a <= 0.0 or not rect.has_area():
				continue
			if line_cut.is_empty():
				_ci.draw_rect(rect, color)
				continue
			for part in Geometry2D.intersect_polygons(_rect_points(rect), line_cut):
				if part.size() >= 3:
					_ci.draw_colored_polygon(part, color)
		if not marker.is_empty():
			var st: Dictionary = layout.styles[marker["style"]]
			var color := _text_color(st, alpha, override, mode)
			var r := _text_raster(st, raster_cache)
			if color.a > 0.0 and not r.is_empty():
				var k: float = r["k"]
				_ci.draw_set_transform_matrix(to_doc * Transform2D(0.0, Vector2.ONE / k, 0.0, node.position))
				var dcut := _drawing_cut(line_cut, node.position, k, cut_cache)
				_draw_text_run(st["font"], Vector2(float(marker["x"]), origin_y) * k, marker["text"], r["raster"], color, dcut)
	if outline_mode:
		_ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		_ci.draw_set_transform(pan, 0.0, Vector2(zoom, zoom))


## Colour of characters in style `st` for a drawing mode (transparent for
## characters the mode leaves out).
func _text_color(st: Dictionary, alpha: float, override: Color, mode: int) -> Color:
	if override.a > 0.0:
		return override
	var own: bool = st.get("own_fill", false)
	match mode:
		TEXT_MASK:
			return Color(1, 1, 1, alpha) if not own else Color(0, 0, 0, 0)
		TEXT_OWN:
			return _fade(st["color"], alpha) if own else Color(0, 0, 0, 0)
	return _fade(st["color"], alpha)


## The clip in drawing units for raster factor `k` (cached per line clip).
func _drawing_cut(cut: PackedVector2Array, origin: Vector2, k: float, cache: Dictionary) -> PackedVector2Array:
	if cut.is_empty():
		return cut
	var key := [cut.size(), k]
	if not cache.has(key):
		cache[key] = Transform2D(0.0, Vector2(k, k), 0.0, -origin * k) * cut
	return cache[key]


## Draws the fill stack of a text layer that uses text paints (see
## DesignNode.uses_text_paints()) over the whole area its characters can
## reach. CanvasContent draws this as the child of a surface holding the
## characters' mask (TEXT_MASK), so the paints show only through them.
func draw_text_paints(ci: CanvasItem, node: DesignNode) -> void:
	var layout := node.get_text_layout()
	var area := node.get_rect().merge(Rect2(node.position + Vector2(0.0, layout.offset_y), layout.content_size))
	# Glyphs can reach past the box (italics, overflowing fixed boxes).
	var largest := node.font_size
	for st in layout.styles:
		largest = maxf(largest, float(st["size"]))
	area = area.grow(maxf(largest, 1.0))
	var pts := node.get_transform() * _rect_points(area)
	var u2w := Paint.unit_to_world(node)
	ci.draw_set_transform(pan, 0.0, Vector2(zoom, zoom))
	for paint in node.fills:
		if not Paint.is_visible(paint):
			continue
		if Paint.is_image(paint):
			PaintRenderer.draw_image(ci, paint, pts, node, state.document)
		else:
			PaintRenderer.draw_fill(ci, paint, pts, u2w)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Raster size for a text style at the current zoom, and `k`, the number of
## drawing units per document unit. Empty when the text is too small to see.
func _text_raster(st: Dictionary, cache: Dictionary) -> Dictionary:
	var fs: float = st["size"]
	if cache.has(fs):
		return cache[fs]
	var screen_size := fs * zoom
	var out := {}
	if screen_size >= 0.5:
		var raster := FontLibrary.render_size(screen_size)
		# Document units -> drawing units: one doc unit is `zoom` screen
		# pixels, and drawing units are screen pixels divided by the
		# correction (screen size / raster size).
		out = {"raster": raster, "k": zoom / (screen_size / raster)}
	cache[fs] = out
	return out


## Draws `s` with its baseline starting at `at` (drawing units). With a
## `cut` polygon (drawing units), only the parts of glyphs inside it are
## drawn: each glyph that crosses its edge becomes textured polygons.
func _draw_text_run(f: Font, at: Vector2, s: String, raster: int, color: Color, cut: PackedVector2Array) -> void:
	if cut.is_empty():
		_ci.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, raster, color)
		return
	var width := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, raster).x
	var box := Rect2(at.x, at.y - f.get_ascent(raster), width, f.get_height(raster)).grow(raster * 0.25)
	if not _points_box(cut).intersects(box):
		return
	var ts := TextServerManager.get_primary_interface()
	var shaped := ts.create_shaped_text()
	ts.shaped_text_add_string(shaped, s, f.get_rids(), raster)
	var pen := at
	var size := Vector2i(raster, 0)
	var colors := PackedColorArray([color])
	var convex := _is_convex(cut)
	for g in ts.shaped_text_get_glyphs(shaped):
		var rid: RID = g["font_rid"]
		var index: int = g["index"]
		for rep in int(g.get("repeat", 1)):
			if rid.is_valid():
				ts.font_render_glyph(rid, size, index)
				if ts.font_get_glyph_texture_idx(rid, size, index) >= 0:
					var dest := Rect2(pen + Vector2(g["offset"]) + ts.font_get_glyph_offset(rid, size, index), ts.font_get_glyph_size(rid, size, index))
					if dest.has_area():
						var tex := ts.font_get_glyph_texture_rid(rid, size, index)
						var uv := ts.font_get_glyph_uv_rect(rid, size, index)
						var tex_size := ts.font_get_glyph_texture_size(rid, size, index)
						if convex and _rect_inside(dest, cut):
							RenderingServer.canvas_item_add_texture_rect_region(_ci.get_canvas_item(), dest, tex, uv, color)
						elif tex_size.x > 0.0 and tex_size.y > 0.0:
							for part in Geometry2D.intersect_polygons(_rect_points(dest), cut):
								if part.size() < 3:
									continue
								var uvs := PackedVector2Array()
								for p in part:
									uvs.append((uv.position + (p - dest.position) / dest.size * uv.size) / tex_size)
								RenderingServer.canvas_item_add_polygon(_ci.get_canvas_item(), part, colors, uvs, tex)
			pen.x += float(g["advance"])
	ts.free_rid(shaped)


static func _rect_points(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])


static func _points_box(pts: PackedVector2Array) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		box = box.expand(p)
	return box


## True when every corner of `r` is inside polygon `poly` (enough for a
## convex polygon to hold the whole rectangle).
static func _rect_inside(r: Rect2, poly: PackedVector2Array) -> bool:
	for p in _rect_points(r):
		if not Geometry2D.is_point_in_polygon(p, poly):
			return false
	return true


static func _is_convex(poly: PackedVector2Array) -> bool:
	var n := poly.size()
	if n < 4:
		return true
	var sign := 0
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var c := poly[(i + 2) % n]
		var cross := (b - a).cross(c - b)
		if absf(cross) < 1e-9:
			continue
		var s := 1 if cross > 0.0 else -1
		if sign == 0:
			sign = s
		elif s != sign:
			return false
	return true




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
	if path_tools.is_active():
		path_tools.draw_overlay()
		return
	var measured := get_measure_target()
	if measured:
		_draw_outline(measured, GUIDE_COLOR, 1.0)
	elif _hover_id != "" and _drag == Drag.NONE and not state.is_selected(_hover_id):
		var hovered := state.document.get_node_by_id(_hover_id)
		if hovered and hovered.visible:
			_draw_outline(hovered, _outline_color(hovered), 2.0)
	var moving := (_drag == Drag.MOVE or _drag == Drag.ROTATE) and _drag_active
	if _drag == Drag.MOVE and _drag_active and _drop_target_id != "":
		var target := state.document.get_node_by_id(_drop_target_id)
		if target:
			_draw_outline(target, ACCENT, 1.0)
	if _drag == Drag.MOVE and _drag_active and _flow_target_id != "":
		_draw_flow_indicator()
	for node in state.get_selected_nodes():
		if node.visible:
			_draw_outline(node, _outline_color(node), 1.0)
	if dev_mode:
		_draw_dev_overlay()
	var ids := state.get_editable_ids() if not dev_mode else []
	if not ids.is_empty() and _crop_id == "":
		var bounds := state.get_selection_bounds()
		var line := _single_line_selected()
		if line:
			if not moving:
				_draw_handle(world_to_screen(line.position))
				_draw_handle(world_to_screen(line.get_end()))
			var length := line.size.length()
			_draw_size_label(bounds, _rotation_text() if _drag == Drag.ROTATE else NumberField.format_number(length, 1))
		else:
			var pts := _frame_screen_points()
			if ids.size() > 1 or state.document.get_node_by_id(ids[0]).is_transformed():
				draw_polyline(PackedVector2Array([pts[0], pts[2], pts[4], pts[6], pts[0]]), ACCENT, 1.0, true)
			if not moving:
				for i in [0, 2, 4, 6]:
					_draw_handle(pts[i])
			var frame_size: Vector2 = _selection_frame()["rect"].size
			var text := "%s × %s" % [NumberField.format_number(frame_size.x, 1), NumberField.format_number(frame_size.y, 1)]
			_draw_size_label(bounds, _rotation_text() if _drag == Drag.ROTATE else text)
	if _drag == Drag.MARQUEE and _drag_active:
		draw_rect(_marquee_rect, Color(ACCENT, 0.08))
		draw_rect(_marquee_rect, ACCENT, false, 1.0)
	if _drag_active:
		_draw_guides()
	if measured:
		_draw_measure(state.get_selection_bounds(false), measured.get_bounds())
	if _crop_id != "":
		_draw_crop_overlay()
	if state.tool == AppState.Tool.IMAGE and not state.pending_images.is_empty() and _drag == Drag.NONE:
		_draw_place_preview()


## Dev Mode: the selection's size, and the shaded padding and gaps of the
## frame whose box model is hovered in the inspect panel.
func _draw_dev_overlay() -> void:
	if not state.selection.is_empty():
		var bounds := state.get_selection_bounds(false)
		var frame_size: Vector2 = bounds.size
		var nodes := state.get_selected_nodes()
		if nodes.size() == 1:
			frame_size = DevInspect.relative_rect(state.document, nodes[0]).size
		_draw_size_label(bounds, "%s × %s" % [NumberField.format_number(frame_size.x, 1), NumberField.format_number(frame_size.y, 1)])
	for r in get_spacing_overlay():
		var sr := _bounds_to_screen(r)
		draw_rect(sr, Color(UiTheme.SPACING, 0.25))
		draw_rect(sr, Color(UiTheme.SPACING, 0.6), false, 1.0)


## Document rects of the padding and gaps of `spacing_overlay_id` (empty
## unless it is an auto layout frame).
func get_spacing_overlay() -> Array:
	var frame := state.document.get_node_by_id(spacing_overlay_id) if spacing_overlay_id != "" else null
	if frame == null or not frame.has_auto_layout():
		return []
	var out := []
	var r := frame.get_rect()
	var inner := Rect2(r.position + Vector2(frame.padding_left, frame.padding_top), r.size - Vector2(frame.padding_left + frame.padding_right, frame.padding_top + frame.padding_bottom))
	if frame.padding_top > 0.0:
		out.append(Rect2(r.position, Vector2(r.size.x, frame.padding_top)))
	if frame.padding_bottom > 0.0:
		out.append(Rect2(Vector2(r.position.x, r.end.y - frame.padding_bottom), Vector2(r.size.x, frame.padding_bottom)))
	if frame.padding_left > 0.0:
		out.append(Rect2(Vector2(r.position.x, inner.position.y), Vector2(frame.padding_left, maxf(inner.size.y, 0.0))))
	if frame.padding_right > 0.0:
		out.append(Rect2(Vector2(r.end.x - frame.padding_right, inner.position.y), Vector2(frame.padding_right, maxf(inner.size.y, 0.0))))
	var a := 0 if frame.is_horizontal_layout() else 1
	var c := 1 - a
	var kids := state.document.get_flow_children(frame)
	for i in range(1, kids.size()):
		var prev: Rect2 = kids[i - 1].get_bounds()
		var next: Rect2 = kids[i].get_bounds()
		if next.position[a] <= prev.end[a]:
			continue # a new row when wrapping
		var g := Rect2()
		g.position[a] = prev.end[a]
		g.size[a] = next.position[a] - prev.end[a]
		g.position[c] = minf(prev.position[c], next.position[c])
		g.size[c] = maxf(prev.end[c], next.end[c]) - g.position[c]
		out.append(g)
	return out


## A bar across the auto layout frame where dragged layers will land.
func _draw_flow_indicator() -> void:
	var frame := state.document.get_node_by_id(_flow_target_id)
	if frame == null:
		return
	var dragged := {}
	for id in _roots:
		dragged[id] = true
	var others := state.document.get_flow_children(frame).filter(func(n): return not dragged.has(n.id))
	var a := 0 if frame.is_horizontal_layout() else 1
	var c := 1 - a
	var at: float
	var span: Rect2
	if others.is_empty():
		span = frame.get_rect()
		at = span.position[a] + (frame.padding_left if a == 0 else frame.padding_top)
	elif _flow_index < others.size():
		span = others[_flow_index].get_bounds()
		var prev_end: float = others[_flow_index - 1].get_bounds().end[a] if _flow_index > 0 else span.position[a] - frame.layout_gap
		at = (prev_end + span.position[a]) * 0.5 if prev_end <= span.position[a] else span.position[a]
	else:
		span = others[others.size() - 1].get_bounds()
		at = span.end[a] + frame.layout_gap * 0.5
	var p0 := Vector2.ZERO
	var p1 := Vector2.ZERO
	p0[a] = at
	p1[a] = at
	p0[c] = span.position[c]
	p1[c] = span.end[c]
	draw_line(world_to_screen(p0), world_to_screen(p1), ACCENT, 2.0)


# --- Smart guides -----------------------------------------------------------

## While Alt is held with a selection: the layer under the pointer to measure
## to, or else the frame the pointer is in (so distances to a parent frame's
## edges show anywhere inside it). Null when not measuring.
func get_measure_target() -> DesignNode:
	if not (_alt_held or dev_mode) or _drag != Drag.NONE or state.selection.is_empty() or state.tool != AppState.Tool.MOVE:
		return null
	var node: DesignNode = null
	if _hover_id != "" and not state.is_selected(_hover_id):
		node = state.document.get_node_by_id(_hover_id)
	if node == null:
		var skip := {}
		for id in state.selection:
			skip[id] = true
		node = state.frame_at(screen_to_world(_hover_pos), skip)
	if node == null or state.is_selected(node.id) or not state.document.is_effectively_visible(node):
		return null
	return node

## A screen coordinate in the middle of a device pixel, so 1 px lines are crisp.
static func _crisp(v: float) -> float:
	return floorf(v) + 0.5


func _draw_guides() -> void:
	draw_guide_lines(_guides)
	for h in _spacing:
		_draw_gap(h)


## Draws alignment guides in the shape Snapping.guides_for_rect() returns.
## The pen and point editing draw theirs through this too.
func draw_guide_lines(guides: Array) -> void:
	for g in guides:
		var axis: int = g["axis"]
		var a := Vector2.ZERO
		var b := Vector2.ZERO
		a[axis] = g["value"]
		b[axis] = g["value"]
		a[1 - axis] = g["from"]
		b[1 - axis] = g["to"]
		a = world_to_screen(a)
		b = world_to_screen(b)
		a[axis] = _crisp(a[axis])
		b[axis] = _crisp(b[axis])
		draw_line(a, b, GUIDE_COLOR, 1.0)
		for m in g["marks"]:
			var p := world_to_screen(m)
			p[axis] = a[axis]
			_draw_cross(p)


func _draw_cross(p: Vector2) -> void:
	var r := 3.0
	draw_line(p + Vector2(-r, -r), p + Vector2(r, r), GUIDE_COLOR, 1.0, true)
	draw_line(p + Vector2(-r, r), p + Vector2(r, -r), GUIDE_COLOR, 1.0, true)


## An equal-spacing hint: the gap shaded, a line across it with end ticks and
## its size in a label.
func _draw_gap(h: Dictionary) -> void:
	var axis: int = h["axis"]
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	a[axis] = h["from"]
	b[axis] = h["to"]
	a[1 - axis] = h["at"]
	b[1 - axis] = h["at"]
	a = world_to_screen(a)
	b = world_to_screen(b)
	a[1 - axis] = _crisp(a[1 - axis])
	b[1 - axis] = _crisp(b[1 - axis])
	var tick := Vector2.ZERO
	tick[1 - axis] = 4.0
	draw_line(a, b, GUIDE_COLOR, 1.0)
	draw_line(a - tick, a + tick, GUIDE_COLOR, 1.0)
	draw_line(b - tick, b + tick, GUIDE_COLOR, 1.0)
	_draw_pill((a + b) * 0.5, NumberField.format_number(float(h["value"]), 1), GUIDE_COLOR)


## Alt over another layer: distances from the selection to it.
func _draw_measure(sel: Rect2, other: Rect2) -> void:
	var m := Snapping.measure(sel, other)
	for e in m["extensions"]:
		draw_dashed_line(world_to_screen(e[0]), world_to_screen(e[1]), GUIDE_COLOR, 1.0, 4.0)
	draw_measure_lines(m["lines"])


## Measurement lines ({from, to, value} in document coordinates), each with
## its length in a label.
func draw_measure_lines(lines: Array) -> void:
	for line in lines:
		var a := world_to_screen(line["from"])
		var b := world_to_screen(line["to"])
		var axis := 0 if absf(b.x - a.x) >= absf(b.y - a.y) else 1
		a[1 - axis] = _crisp(a[1 - axis])
		b[1 - axis] = _crisp(b[1 - axis])
		draw_line(a, b, GUIDE_COLOR, 1.0)
		_draw_pill((a + b) * 0.5, NumberField.format_number(float(line["value"]), 1), GUIDE_COLOR)


func _draw_pill(center: Vector2, text: String, color: Color) -> void:
	var font := get_theme_default_font()
	var fs := 11
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var box_size := text_size + Vector2(8, 4)
	var box := Rect2((center - box_size * 0.5).round(), box_size)
	draw_style_box(UiTheme.box(color, 3, 0, 0), box)
	draw_string(font, box.position + Vector2(4, 2 + font.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _draw_text_session() -> void:
	var node := text_session.get_node()
	if node == null:
		return
	var layout := node.get_text_layout()
	var xf := node.get_transform()
	var to_screen := func(local: Vector2) -> Vector2: return world_to_screen(xf * (node.position + local))
	var box := Rect2(Vector2.ZERO, Vector2(maxf(node.size.x, 2.0 / zoom), node.size.y))
	var corners := PackedVector2Array([box.position, Vector2(box.end.x, 0), box.end, Vector2(0, box.end.y), box.position])
	var outline := PackedVector2Array()
	for c in corners:
		outline.append(to_screen.call(c))
	draw_polyline(outline, ACCENT, 1.0)
	for rect in layout.selection_rects(text_session.caret, text_session.anchor):
		var r: Rect2 = rect
		draw_colored_polygon(PackedVector2Array([to_screen.call(r.position), to_screen.call(Vector2(r.end.x, r.position.y)),
			to_screen.call(r.end), to_screen.call(Vector2(r.position.x, r.end.y))]), TEXT_SELECTION)
	if _caret_on and not text_session.has_selection():
		var c := layout.caret_rect(text_session.caret)
		var caret_fill: Color = layout.styles[layout.style_at_caret(text_session.caret)]["color"]
		var caret_color := Color(caret_fill, 1.0) if caret_fill.a > 0.0 else UiTheme.TEXT
		var top: Vector2 = to_screen.call(c.position)
		var bottom: Vector2 = to_screen.call(c.position + Vector2(0, c.size.y))
		if not node.is_transformed():
			top.x = roundf(top.x) + 0.5
			bottom.x = top.x
		draw_line(top, bottom, caret_color, 1.0)


func _draw_outline(node: DesignNode, color: Color, width: float) -> void:
	if node.is_boolean() or (node.is_vector() and node.has_subpaths()):
		var lines := []
		if node.is_boolean():
			for ring in state.document.get_boolean_result(node)["rings"]:
				lines.append(_closed(ring))
		else:
			var xf := node.get_transform()
			var ranges := node.get_subpath_ranges()
			var polys := node.get_path_polylines()
			for k in polys.size():
				lines.append(_closed(xf * polys[k]) if ranges[k][2] else xf * polys[k])
		if lines.is_empty():
			_ci.draw_rect(_bounds_to_screen(node.get_bounds()), color, false, width)
		for line: PackedVector2Array in lines:
			var screen_pts := PackedVector2Array()
			for p in line:
				screen_pts.append(world_to_screen(p))
			if screen_pts.size() >= 2:
				_ci.draw_polyline(screen_pts, color, width, true)
		return
	if node.is_container():
		_ci.draw_rect(_bounds_to_screen(node.get_bounds()), color, false, width)
		return
	if node.type == DesignNode.TYPE_LINE:
		_ci.draw_line(world_to_screen(node.position), world_to_screen(node.get_end()), color, width, true)
		return
	var pts := node.get_outline()
	if pts.size() < 2:
		return
	var screen_pts := PackedVector2Array()
	for p in pts:
		screen_pts.append(world_to_screen(p))
	if not (node.is_vector() and not node.path_closed):
		screen_pts.append(screen_pts[0])
	_ci.draw_polyline(screen_pts, color, width, true)


func _rotation_text() -> String:
	var degrees := _rotate_degrees
	if _roots.size() == 1:
		var node := state.document.get_node_by_id(_roots[0])
		if node:
			degrees = node.get_rotation_degrees()
	return NumberField.format_number(degrees, 1) + "°"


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

func _image_shown_rect(node: DesignNode) -> Rect2:
	var isz := state.document.get_image_size(node.fill_image)
	return ImagePaint.image_rect(node.get_rect(), isz, node.image_mode, node.image_rotation, node.image_scale, node.image_crop)


## Corners of a rect in the layer's box space, as drawn on screen.
func _layer_rect_to_screen(node: DesignNode, r: Rect2) -> PackedVector2Array:
	var xf := node.get_transform()
	var out := PackedVector2Array()
	for p in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		out.append(world_to_screen(xf * p))
	return out


## A screen point in the layer's unrotated box space.
func _screen_to_layer(node: DesignNode, screen: Vector2) -> Vector2:
	return node.get_transform().affine_inverse() * screen_to_world(screen)


# --- Dropping components from the Assets panel --------------------------------

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.get("type") == "design_component"


func _drop_data(at_position: Vector2, data: Variant) -> void:
	if dev_mode:
		return
	var world := screen_to_world(at_position).round()
	var frame := state.frame_at(world)
	state.create_instance(str(data.get("id", "")), world, frame.id if frame else "")
	grab_focus()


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
		if target and target.accepts_image_fill():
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
		var crop := ImagePaint.crop_for(node.get_rect(), shown)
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
	var pts := _layer_rect_to_screen(_crop_node(), _crop_shown)
	for i in 4:
		if pts[i].distance_to(screen) <= HANDLE_GRAB * 1.4:
			return i * 2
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
	elif _crop_shown.has_point(_screen_to_layer(node, screen)):
		_begin(Drag.CROP_MOVE, screen)
	else:
		return false
	_before = state.snapshot([_crop_id])
	_start_bounds = _crop_shown
	_press_world = _screen_to_layer(node, screen)
	return true


## Moves the image inside the layer, or scales it from a corner keeping its
## proportions (Alt scales around the centre).
func _drag_crop(world: Vector2, from_center: bool) -> void:
	var node := _crop_node()
	if node == null:
		return
	# Work in the layer's unrotated box space.
	world = node.get_transform().affine_inverse() * world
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
	var crop := ImagePaint.crop_for(node.get_rect(), shown)
	state.document.set_node_props(_crop_id, {"image_crop": [crop.position.x, crop.position.y, crop.size.x, crop.size.y]})


## The parts of the image outside the layer, faded, drawn above everything.
func _draw_crop_ghost() -> void:
	var node := _crop_node()
	if node == null or not node.visible:
		return
	var i := node.image_paint_index()
	var filters := Paint.get_filters(node.fills[i]) if i >= 0 else {}
	var tex := state.document.get_image_texture(node.fill_image, false, filters)
	if tex == null:
		return
	_crop_shown = _image_shown_rect(node)
	var r := _crop_shown
	var quad := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var uvs := PackedVector2Array()
	for p in quad:
		uvs.append(ImagePaint.uv_at(p, r, node.image_rotation))
	_ci.draw_polygon(node.get_transform() * quad, PackedColorArray([Color(1, 1, 1, CROP_GHOST_ALPHA)]), uvs, tex)
	var a := clampf(node.opacity, 0.0, 1.0)
	_draw_fill(node, a, PackedVector2Array())
	_draw_stroke(node, a, PackedVector2Array())


func _draw_crop_overlay() -> void:
	var node := _crop_node()
	if node == null:
		return
	var pts := _layer_rect_to_screen(node, _crop_shown)
	var ring := pts.duplicate()
	ring.append(pts[0])
	draw_polyline(ring, Color(ACCENT, 0.8), 1.0, true)
	_draw_outline(node, ACCENT, 1.5)
	for p in pts:
		_draw_handle(p)
