class_name PresentView
extends Control
## Present mode: plays the prototype of the active page in its own full-window
## view, over the editor. A PrototypePlayer decides what is on screen; this
## view draws each frame showing (the screen, then any overlays) with its own
## CanvasView limited to that frame, scaled down to fit when the screen is
## bigger than the window, and animates the changes between them.
##
## Mouse and keyboard go to the player. Clicking where nothing happens
## flashes the hotspots. Keys: the prototype's own key interactions first,
## then Right / Left (or Down / Up) to step through the frames in reading
## order, R to restart, Esc to leave.

signal closed

const BAR_HEIGHT := 44.0
const MARGIN := 32.0
const WHEEL_STEP := 48.0
const HINT_TIME := 0.7
const HINT_COLOR := Color(0.17, 0.55, 0.95, 0.35)
const BAR_COLOR := Color("#2c2c2c")
const BAR_TEXT := Color("#ffffff")

var player: PrototypePlayer
## Opens links with the system browser (off in tests).
var open_links := true
## Links the prototype asked to open, latest last.
var opened_links: Array = []
var _state: AppState
var _source: AppState
var _bar: PanelContainer
var _title: Label
var _flow_menu: OptionButton
var _stage: Control
var _screen: Control
var _hint_layer: Control
var _scale := 1.0
## Root id -> {"holder": Control, "canvas": CanvasView, "dim": ColorRect or null}.
var _layers := {}
## Running animations: {"elapsed", "time", "easing", "step": Callable(t, eased), "done": Callable}.
var _anims: Array = []
var _hint_left := 0.0
var _pressing := false
## The window's header behaviour; the top bar stands in for the tab strip,
## so it keeps room for the window buttons and moves the window when dragged.
var chrome: WindowChrome
var _bar_drag_from := Vector2.INF


## Opens Present mode for `source`'s active page at `frame_id` ("" for the
## default start: the selection's frame, the first flow, the first frame).
func setup(source: AppState, frame_id := "") -> void:
	_source = source
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	focus_mode = FOCUS_ALL
	mouse_filter = MOUSE_FILTER_STOP
	_state = AppState.new()
	_state.name = "PresentState"
	add_child(_state)
	PrototypePlayer.copy_page_into(_state.document, source.document)
	var page := source.document.current_page
	player = PrototypePlayer.new(_state.document, Prototype.device_size(page.prototype_device))
	player.screen_changed.connect(_on_screen_changed)
	player.overlays_changed.connect(_on_overlays_changed)
	player.scroll_requested.connect(_on_scroll_requested)
	player.link_requested.connect(_on_link)
	player.variant_changed.connect(_on_variant_changed)
	player.hint_requested.connect(func(): _hint_left = HINT_TIME; _hint_layer.queue_redraw())
	_build(page.prototype_background)
	var start := frame_id if frame_id != "" else source.present_start_frame()
	if start != "":
		player.start(start)
	_refresh_bar()
	grab_focus.call_deferred()


func _build(background: Color) -> void:
	var bg := ColorRect.new()
	bg.color = background
	bg.mouse_filter = MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(bg)

	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_stage.offset_top = BAR_HEIGHT
	_stage.clip_contents = true
	_stage.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_stage)
	_screen = Control.new()
	_screen.clip_contents = true
	_screen.mouse_filter = MOUSE_FILTER_IGNORE
	_screen.draw.connect(_draw_device)
	_stage.add_child(_screen)
	_hint_layer = Control.new()
	_hint_layer.mouse_filter = MOUSE_FILTER_IGNORE
	_hint_layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_hint_layer.draw.connect(_draw_hints)
	_screen.add_child(_hint_layer)
	_stage.resized.connect(_layout)

	_bar = PanelContainer.new()
	_bar.add_theme_stylebox_override("panel", UiTheme.box(BAR_COLOR, 0, 12, 6))
	_bar.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	_bar.offset_bottom = BAR_HEIGHT
	add_child(_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_bar.add_child(row)
	_bar.gui_input.connect(_on_bar_input)
	var left_room := chrome.left_inset() if chrome else 0.0
	if left_room > 0.0:
		var spacer := Control.new()
		spacer.custom_minimum_size.x = left_room - 12.0
		spacer.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_child(spacer)
	_flow_menu = OptionButton.new()
	_flow_menu.focus_mode = FOCUS_NONE
	_flow_menu.custom_minimum_size = Vector2(160, 30)
	_flow_menu.tooltip_text = "Flows"
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		_flow_menu.add_theme_color_override(c, BAR_TEXT)
	_flow_menu.add_theme_stylebox_override("normal", UiTheme.box(Color(1, 1, 1, 0.06), 6, 10, 4))
	_flow_menu.add_theme_stylebox_override("hover", UiTheme.box(Color(1, 1, 1, 0.12), 6, 10, 4))
	_flow_menu.add_theme_stylebox_override("pressed", UiTheme.box(Color(1, 1, 1, 0.12), 6, 10, 4))
	_flow_menu.add_theme_stylebox_override("hover_pressed", UiTheme.box(Color(1, 1, 1, 0.12), 6, 10, 4))
	_flow_menu.add_theme_stylebox_override("disabled", UiTheme.box(Color(1, 1, 1, 0.06), 6, 10, 4))
	_flow_menu.add_theme_color_override("font_disabled_color", Color(BAR_TEXT, 0.5))
	_flow_menu.item_selected.connect(_on_flow_selected)
	row.add_child(_flow_menu)
	_title = Label.new()
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_color_override("font_color", BAR_TEXT)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_title)
	var restart := _bar_button("restart", "Restart (R)")
	restart.pressed.connect(restart_prototype)
	row.add_child(restart)
	var close := _bar_button("close", "Close (Esc)")
	close.pressed.connect(close_view)
	row.add_child(close)
	if chrome and chrome.shows_window_buttons():
		var controls := WindowControls.new()
		controls.chrome = chrome
		controls.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
		controls.offset_left = -WindowControls.BUTTON_WIDTH * WindowControls.BUTTONS.size()
		controls.offset_bottom = BAR_HEIGHT
		add_child(controls)
		var room := Control.new()
		room.custom_minimum_size.x = -controls.offset_left - 12.0
		room.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_child(room)
	_fill_flows()


## Presses on the empty top bar move the window; a double-click maximizes.
func _on_bar_input(event: InputEvent) -> void:
	if chrome == null:
		return
	var mb := event as InputEventMouseButton
	if mb and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed and mb.double_click:
			_bar_drag_from = Vector2.INF
			chrome.header_double_clicked()
		elif mb.pressed:
			_bar_drag_from = mb.position
		else:
			_bar_drag_from = Vector2.INF
	elif event is InputEventMouseMotion and _bar_drag_from != Vector2.INF:
		if event.position.distance_to(_bar_drag_from) > 3.0:
			_bar_drag_from = Vector2.INF
			chrome.begin_window_drag()


func _bar_button(icon: String, tooltip: String) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = FOCUS_NONE
	b.tooltip_text = tooltip
	b.custom_minimum_size = Vector2(32, 32)
	b.draw.connect(func():
		if b.is_hovered():
			b.draw_style_box(UiTheme.box(Color(1, 1, 1, 0.12), 6), Rect2(Vector2.ZERO, b.size))
		Icons.draw(b, icon, Rect2((b.size - Vector2(16, 16)) * 0.5, Vector2(16, 16)), BAR_TEXT))
	b.mouse_entered.connect(b.queue_redraw)
	b.mouse_exited.connect(b.queue_redraw)
	return b


func _fill_flows() -> void:
	_flow_menu.clear()
	var flows := _source.get_flows().filter(func(n): return _source.document.is_effectively_visible(n))
	for f in flows:
		_flow_menu.add_item(f.flow_name)
		_flow_menu.set_item_metadata(_flow_menu.item_count - 1, f.id)
	if flows.is_empty():
		_flow_menu.add_item("All frames")
		_flow_menu.set_item_metadata(0, "")
	_flow_menu.visible = true


func _refresh_bar() -> void:
	var node := _state.document.get_node_by_id(player.current)
	var screens := player.screens()
	var index := screens.map(func(n): return n.id).find(player.current)
	_title.text = "%s   %d / %d" % [node.name, index + 1, screens.size()] if node and index >= 0 else (node.name if node else "No frames to present")
	PrototypePanel.select_meta(_flow_menu, player.start_frame)
	if _flow_menu.selected < 0 and _flow_menu.item_count > 0 and str(_flow_menu.get_item_metadata(0)) == "":
		_flow_menu.select(0)


func _on_flow_selected(i: int) -> void:
	var id := str(_flow_menu.get_item_metadata(i))
	if id != "":
		player.start_frame = id
		restart_prototype()


func restart_prototype() -> void:
	_finish_anims()
	if player.start_frame != "":
		player.restart()


func close_view() -> void:
	_finish_anims()
	closed.emit()


# --- Layout -----------------------------------------------------------------

## The size of the screen on the stage and where it sits.
func screen_rect() -> Rect2:
	return Rect2(_screen.position, _screen.size)


func view_scale() -> float:
	return _scale


func _layout() -> void:
	if player == null:
		return
	var vp := player.viewport_size()
	if vp.x <= 0.0 or vp.y <= 0.0:
		_screen.size = Vector2.ZERO
		return
	var avail := (_stage.size - Vector2(MARGIN, MARGIN) * 2.0).max(Vector2.ONE)
	_scale = minf(1.0, minf(avail.x / vp.x, avail.y / vp.y))
	_screen.size = (vp * _scale).round()
	_screen.position = ((_stage.size - _screen.size) * 0.5).round()
	for root in _layers:
		_place_layer(root)
	_screen.queue_redraw()


func _place_layer(root: String) -> void:
	var entry: Dictionary = _layers[root]
	var node := _state.document.get_node_by_id(root)
	var holder: Control = entry["holder"]
	holder.size = _screen.size
	var canvas: CanvasView = entry["canvas"]
	canvas.size = _screen.size
	canvas.zoom = _scale
	if node:
		canvas.pan = (player.root_offset(root) - node.position) * _scale
	canvas.queue_redraw()
	if entry["dim"]:
		entry["dim"].size = _screen.size


func _draw_device() -> void:
	if player and player.device_size != Vector2.ZERO:
		# The screen's own corners are left square; a soft edge marks the device.
		_screen.draw_rect(Rect2(Vector2.ZERO, _screen.size), Color(1, 1, 1, 0.08), false, 1.0)


# --- Layers -----------------------------------------------------------------

func _make_layer(root: String, dim_color := Color(0, 0, 0, 0)) -> Dictionary:
	var dim: ColorRect = null
	if dim_color.a > 0.0:
		dim = ColorRect.new()
		dim.color = dim_color
		dim.mouse_filter = MOUSE_FILTER_IGNORE
		_screen.add_child(dim)
	var holder := Control.new()
	holder.mouse_filter = MOUSE_FILTER_IGNORE
	_screen.add_child(holder)
	var canvas := CanvasView.new()
	canvas.mouse_filter = MOUSE_FILTER_IGNORE
	canvas.present_root_id = root
	holder.add_child(canvas)
	canvas.focus_mode = FOCUS_NONE
	canvas.setup(_state)
	canvas.show_pixel_grid = false
	# Keep the view this layer sets; the canvas would otherwise centre itself.
	canvas._centered = true
	_screen.move_child(_hint_layer, -1)
	var entry := {"holder": holder, "canvas": canvas, "dim": dim}
	_layers[root] = entry
	_place_layer(root)
	return entry


func _drop_layer(root: String) -> void:
	if not _layers.has(root):
		return
	var entry: Dictionary = _layers[root]
	_layers.erase(root)
	entry["holder"].queue_free()
	if entry["dim"]:
		entry["dim"].queue_free()


## Makes the layers match what the player shows (no animation).
func _sync_layers() -> void:
	var roots := player.visible_roots()
	for root in _layers.keys():
		if not roots.has(root):
			_drop_layer(root)
	for o in player.overlays:
		if not _layers.has(o["frame"]):
			var i: Dictionary = o["interaction"]
			_make_layer(o["frame"], Color.html(str(i["overlay_background_color"])) if i["overlay_background"] else Color(0, 0, 0, 0))
	if player.current != "" and not _layers.has(player.current):
		_make_layer(player.current)
	# Stacking: the screen, then each overlay (its dim right below it).
	for root in roots:
		var entry: Dictionary = _layers[root]
		if entry["dim"]:
			_screen.move_child(entry["dim"], -1)
		_screen.move_child(entry["holder"], -1)
		entry["holder"].position = Vector2.ZERO
		entry["holder"].modulate = Color.WHITE
	_screen.move_child(_hint_layer, -1)
	for root in roots:
		_place_layer(root)


# --- Changes from the player ------------------------------------------------

func _on_screen_changed(change: Dictionary) -> void:
	_finish_anims()
	var from := str(change["from"])
	var to := str(change["to"])
	var interaction: Dictionary = change["interaction"]
	var time := Prototype.transition_time(interaction) / 1000.0
	# The old screen (and its overlays) stay until the transition ends.
	var old: Dictionary = _layers.get(from, {})
	if not old.is_empty():
		_layers.erase(from)
	for root in _layers.keys():
		_drop_layer(root)
	_layout()
	_sync_layers()
	_refresh_bar()
	if old.is_empty() or time <= 0.0 or from == to:
		if not old.is_empty():
			old["holder"].queue_free()
		return
	var new: Dictionary = _layers[to]
	var old_holder: Control = old["holder"]
	var new_holder: Control = new["holder"]
	var size := _screen.size
	var dir := Prototype.direction_vector(str(interaction["direction"]))
	var transition := str(interaction["transition"])
	var on_top := new_holder
	match transition:
		Prototype.MOVE_OUT, Prototype.SLIDE_OUT, Prototype.SMART_ANIMATE:
			on_top = old_holder
	_screen.move_child(new_holder, -1)
	if on_top == old_holder:
		_screen.move_child(old_holder, -1)
	else:
		_screen.move_child(old_holder, new_holder.get_index())
	_screen.move_child(_hint_layer, -1)
	var plan := {}
	if transition == Prototype.SMART_ANIMATE:
		plan = player.prepare_smart(from, to)
		player.hide_paired_sources(plan)
	var step := func(_t: float, e: float) -> void:
		match transition:
			Prototype.DISSOLVE:
				new_holder.modulate.a = clampf(e, 0.0, 1.0)
			Prototype.MOVE_IN:
				new_holder.position = -dir * size * (1.0 - e)
			Prototype.MOVE_OUT:
				old_holder.position = dir * size * e
			Prototype.PUSH:
				new_holder.position = -dir * size * (1.0 - e)
				old_holder.position = dir * size * e
			Prototype.SLIDE_IN:
				new_holder.position = -dir * size * (1.0 - e)
				old_holder.position = dir * size * 0.3 * e
			Prototype.SLIDE_OUT:
				old_holder.position = dir * size * e
				new_holder.position = -dir * size * 0.3 * (1.0 - e)
			Prototype.SMART_ANIMATE:
				player.apply_smart(plan, e)
				old_holder.modulate.a = clampf(1.0 - e, 0.0, 1.0)
	var done := func() -> void:
		old_holder.queue_free()
		new_holder.position = Vector2.ZERO
		new_holder.modulate = Color.WHITE
		if transition == Prototype.SMART_ANIMATE:
			player.finish_smart(plan)
	step.call(0.0, 0.0)
	_anims.append({"elapsed": 0.0, "time": time, "easing": str(interaction["easing"]), "step": step, "done": done})


func _on_overlays_changed(change: Dictionary) -> void:
	_finish_anims()
	var kind := str(change["kind"])
	var frame := str(change["frame"])
	var interaction: Dictionary = change["interaction"]
	var time := Prototype.transition_time(interaction) / 1000.0
	var leaving: Dictionary = {}
	if kind == "close":
		leaving = _layers.get(frame, {})
		_layers.erase(frame)
	elif kind == "swap":
		leaving = _layers.get(str(change["old_frame"]), {})
		_layers.erase(str(change["old_frame"]))
	_sync_layers()
	var transition := str(interaction["transition"])
	if time <= 0.0 or transition == Prototype.INSTANT:
		_free_entry(leaving)
		return
	var size := _screen.size
	var dir := Prototype.direction_vector(str(interaction["direction"]))
	var coming: Dictionary = _layers.get(frame, {}) if kind != "close" else {}
	if not leaving.is_empty() and leaving["holder"].get_parent() == _screen:
		_screen.move_child(leaving["holder"], -1)
		_screen.move_child(_hint_layer, -1)
	var step := func(_t: float, e: float) -> void:
		var a := clampf(e, 0.0, 1.0)
		if not coming.is_empty():
			if transition == Prototype.DISSOLVE:
				coming["holder"].modulate.a = a
			else:
				coming["holder"].position = -dir * size * (1.0 - e)
			if coming["dim"]:
				coming["dim"].modulate.a = a
		if not leaving.is_empty():
			if transition == Prototype.DISSOLVE:
				leaving["holder"].modulate.a = 1.0 - a
			else:
				leaving["holder"].position = dir * size * e
			if leaving["dim"]:
				leaving["dim"].modulate.a = 1.0 - a
	var done := func() -> void:
		_free_entry(leaving)
		if not coming.is_empty():
			coming["holder"].position = Vector2.ZERO
			coming["holder"].modulate = Color.WHITE
			if coming["dim"]:
				coming["dim"].modulate = Color.WHITE
	step.call(0.0, 0.0)
	_anims.append({"elapsed": 0.0, "time": time, "easing": str(interaction["easing"]), "step": step, "done": done})


## An interactive component switched variant: animate its layers from how
## they looked (Smart animate moves them, Dissolve only fades colours and
## opacity).
func _on_variant_changed(change: Dictionary) -> void:
	var inst := str(change["instance"])
	# A switch on the same instance takes over from one still running.
	_anims = _anims.filter(func(a): return str(a.get("instance", "")) != inst)
	var interaction: Dictionary = change["interaction"]
	var transition := str(interaction.get("transition", Prototype.INSTANT))
	var time := Prototype.transition_time(interaction) / 1000.0
	if time <= 0.0 or transition == Prototype.INSTANT:
		return
	var plan := player.prepare_variant_smart(inst, change["before"], transition)
	var step := func(_t: float, e: float) -> void:
		player.apply_variant_smart(plan, e)
	var done := func() -> void:
		player.apply_variant_smart(plan, 1.0)
	step.call(0.0, 0.0)
	_anims.append({"elapsed": 0.0, "time": time, "easing": str(interaction["easing"]), "step": step, "done": done, "instance": inst})


func _free_entry(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	entry["holder"].queue_free()
	if entry["dim"]:
		entry["dim"].queue_free()


func _on_scroll_requested(change: Dictionary) -> void:
	var interaction: Dictionary = change["interaction"]
	var time := Prototype.transition_time(interaction) / 1000.0
	if time <= 0.0:
		return
	var frame := str(change["frame"])
	var from: Vector2 = change["from"]
	var to: Vector2 = change["to"]
	var step := func(_t: float, e: float) -> void:
		player.set_scroll(frame, from.lerp(to, e))
	_anims.append({"elapsed": 0.0, "time": time, "easing": str(interaction["easing"]), "step": step, "done": func(): player.set_scroll(frame, to)})


func _on_link(url: String) -> void:
	opened_links.append(url)
	if open_links:
		OS.shell_open(url)


# --- Animation --------------------------------------------------------------

func is_animating() -> bool:
	return not _anims.is_empty()


func _process(delta: float) -> void:
	if player == null:
		return
	player.tick(delta * 1000.0)
	if _hint_left > 0.0:
		_hint_left = maxf(0.0, _hint_left - delta)
		_hint_layer.queue_redraw()
	advance(delta)


## Moves running animations on by `delta` seconds.
func advance(delta: float) -> void:
	var finished := []
	for a in _anims:
		a["elapsed"] += delta
		var t := clampf(a["elapsed"] / maxf(a["time"], 0.001), 0.0, 1.0)
		a["step"].call(t, Prototype.ease_value(a["easing"], t))
		if t >= 1.0:
			finished.append(a)
	for a in finished:
		_anims.erase(a)
		a["done"].call()


## Jumps every running animation to its end.
func _finish_anims() -> void:
	var running := _anims
	_anims = []
	for a in running:
		a["step"].call(1.0, 1.0)
		a["done"].call()


func _draw_hints() -> void:
	if _hint_left <= 0.0 or player == null:
		return
	var alpha := clampf(_hint_left / HINT_TIME * 1.6, 0.0, 1.0)
	for r in player.hotspots():
		var sr := Rect2(r.position * _scale, r.size * _scale)
		_hint_layer.draw_rect(sr, Color(HINT_COLOR, HINT_COLOR.a * alpha))
		_hint_layer.draw_rect(sr, Color(UiTheme.ACCENT, alpha), false, 1.0)


# --- Input ------------------------------------------------------------------

## Stage position (this control's coordinates) to viewport coordinates.
func to_viewport(pos: Vector2) -> Vector2:
	return (pos - Vector2(0, BAR_HEIGHT) - _screen.position) / maxf(_scale, 0.0001)


func _gui_input(event: InputEvent) -> void:
	if player == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.position.y < BAR_HEIGHT:
			return
		var vp := to_viewport(mb.position)
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_on_press(vp)
				elif _pressing:
					_pressing = false
					player.release(player.chain_at(vp))
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
				if mb.pressed:
					var d := {MOUSE_BUTTON_WHEEL_UP: Vector2.UP, MOUSE_BUTTON_WHEEL_DOWN: Vector2.DOWN, MOUSE_BUTTON_WHEEL_LEFT: Vector2.LEFT, MOUSE_BUTTON_WHEEL_RIGHT: Vector2.RIGHT}[mb.button_index] as Vector2
					if mb.shift_pressed:
						d = Vector2(d.y, d.x)
					scroll_at(vp, d * WHEEL_STEP * maxf(mb.factor, 1.0))
		accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var vp := to_viewport(mm.position)
		var chain := player.chain_at(vp) if mm.position.y >= BAR_HEIGHT else []
		player.hover(chain)
		var clickable := false
		for t in [Prototype.ON_CLICK, Prototype.MOUSE_DOWN, Prototype.MOUSE_UP, Prototype.WHILE_PRESSING]:
			if not player.handler(chain, t).is_empty():
				clickable = true
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if clickable else CURSOR_ARROW
	elif event is InputEventPanGesture:
		var g := event as InputEventPanGesture
		scroll_at(to_viewport(g.position), g.delta * 20.0)
		accept_event()


func _on_press(vp: Vector2) -> void:
	grab_focus()
	if not player.overlays.is_empty():
		var top: Dictionary = player.overlays[player.overlays.size() - 1]
		var node := _state.document.get_node_by_id(top["frame"])
		var rect := Rect2(top["position"], node.size if node else Vector2.ZERO)
		if not rect.has_point(vp) and bool(top["interaction"]["close_on_outside"]):
			player.close_overlay()
			return
	_pressing = true
	player.press(player.chain_at(vp))


func scroll_at(vp: Vector2, delta: Vector2) -> bool:
	var chain := player.chain_at(vp)
	if chain.is_empty() and player.current != "":
		chain = [player.current]
	return player.scroll_by(chain, delta)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or player == null:
		return
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	if handle_key(k):
		get_viewport().set_input_as_handled()


## Present mode's keys. Returns true when the key was used (always, so the
## editor behind never sees them).
func handle_key(k: InputEventKey) -> bool:
	if k.echo:
		return true
	if k.keycode == KEY_ESCAPE:
		close_view()
		return true
	if player.key(k.get_keycode_with_modifiers()):
		return true
	if k.is_command_or_control_pressed() or k.alt_pressed:
		return true
	match k.keycode:
		KEY_RIGHT, KEY_DOWN, KEY_PAGEDOWN, KEY_SPACE:
			_finish_anims()
			player.step(1)
		KEY_LEFT, KEY_UP, KEY_PAGEUP:
			_finish_anims()
			if not player.back():
				player.step(-1)
		KEY_R:
			restart_prototype()
	return true
