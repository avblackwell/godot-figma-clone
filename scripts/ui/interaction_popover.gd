class_name InteractionPopover
extends PopupPanel
## Floating editor for one interaction, opened from its row in the
## Prototype tab: the trigger (with its delay or key), the action and what it
## points at, overlay placement, and the animation (transition, direction,
## easing and duration). Every change is one undo step.

const WIDTH := 260.0

var panel: PrototypePanel
var index := -1
var _trigger: OptionButton
var _delay_row: Control
var _delay: NumberField
var _key_row: Control
var _key_button: Button
var _listening := false
var _action: OptionButton
var _dest_row: Control
var _dest: OptionButton
var _url_row: Control
var _url: LineEdit
var _preserve: CheckBox
var _overlay_box: VBoxContainer
var _overlay_position: OptionButton
var _manual_row: Control
var _offset_x: NumberField
var _offset_y: NumberField
var _close_outside: CheckBox
var _background: CheckBox
var _background_swatch: ColorPickerButton
var _scroll_row: Control
var _scroll_x: NumberField
var _scroll_y: NumberField
var _animation_box: VBoxContainer
var _transition: OptionButton
var _direction_row: HBoxContainer
var _direction_buttons := {}
var _easing: OptionButton
var _duration_row: Control
var _duration: NumberField
var _updating := false


func _init() -> void:
	wrap_controls = true
	transient = true
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(WIDTH, 0)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Interaction"
	title.theme_type_variation = "SectionLabel"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := ToolbarButton.new("close", "Close", Vector2(24, 24))
	close.pressed.connect(hide)
	header.add_child(close)
	root.add_child(header)

	_trigger = _menu(Prototype.TRIGGERS.map(func(t): return [t, Prototype.trigger_label(t)]), "Trigger")
	_trigger.item_selected.connect(func(i): _change({"trigger": _trigger.get_item_metadata(i)}, "Change trigger"))
	root.add_child(_trigger)
	_delay = _number("", "ms", 0.0)
	_delay.value_committed.connect(func(v): _change({"delay": v}, "Change delay"))
	_delay_row = _row("Delay", _delay)
	root.add_child(_delay_row)
	_key_button = Button.new()
	_key_button.focus_mode = Control.FOCUS_ALL
	_key_button.custom_minimum_size = Vector2(0, 28)
	_key_button.tooltip_text = "Click, then press the key that runs this interaction"
	_key_button.pressed.connect(func():
		_listening = true
		_key_button.text = "Press a key…"
		_key_button.grab_focus())
	_key_button.gui_input.connect(_on_key_input)
	_key_row = _row("Key", _key_button)
	root.add_child(_key_row)

	root.add_child(HSeparator.new())
	_action = _menu(Prototype.ACTIONS.map(func(a): return [a, Prototype.action_label(a)]), "Action")
	_action.item_selected.connect(func(i): _change({"action": _action.get_item_metadata(i)}, "Change action"))
	root.add_child(_action)
	_dest = OptionButton.new()
	_style_menu(_dest, "Destination")
	_dest.item_selected.connect(func(i): _change({"destination": _dest.get_item_metadata(i)}, "Change destination"))
	_dest_row = _row("To", _dest)
	root.add_child(_dest_row)
	_url = LineEdit.new()
	_url.placeholder_text = "https://"
	_url.select_all_on_focus = true
	_url.text_submitted.connect(func(_t): _commit_url(); _url.release_focus())
	_url.focus_exited.connect(_commit_url)
	_url_row = _row("Link", _url)
	root.add_child(_url_row)
	_preserve = _check("Preserve scroll position", "preserve_scroll")
	root.add_child(_preserve)
	_scroll_x = _number("X", "", -1.0e6)
	_scroll_y = _number("Y", "", -1.0e6)
	_scroll_x.value_committed.connect(func(v): _set_pair("scroll_offset", 0, v))
	_scroll_y.value_committed.connect(func(v): _set_pair("scroll_offset", 1, v))
	_scroll_row = _row("Offset", _pair(_scroll_x, _scroll_y))
	root.add_child(_scroll_row)

	_overlay_box = VBoxContainer.new()
	_overlay_box.add_theme_constant_override("separation", 8)
	root.add_child(_overlay_box)
	_overlay_position = _menu(Prototype.OVERLAY_POSITIONS.map(func(p): return [p, Prototype.overlay_position_label(p)]), "Where the overlay opens")
	_overlay_position.item_selected.connect(func(i): _change({"overlay_position": _overlay_position.get_item_metadata(i)}, "Change overlay position"))
	_overlay_box.add_child(_row("Position", _overlay_position))
	_offset_x = _number("X", "", -1.0e6)
	_offset_y = _number("Y", "", -1.0e6)
	_offset_x.value_committed.connect(func(v): _set_pair("overlay_offset", 0, v))
	_offset_y.value_committed.connect(func(v): _set_pair("overlay_offset", 1, v))
	_manual_row = _row("Offset", _pair(_offset_x, _offset_y))
	_overlay_box.add_child(_manual_row)
	_close_outside = _check("Close when clicking outside", "close_on_outside")
	_overlay_box.add_child(_close_outside)
	var bg_row := HBoxContainer.new()
	bg_row.add_theme_constant_override("separation", 6)
	_background = _check("Add background behind overlay", "overlay_background")
	_background.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bg_row.add_child(_background)
	_background_swatch = ColorPickerButton.new()
	_background_swatch.custom_minimum_size = Vector2(24, 24)
	_background_swatch.flat = true
	_background_swatch.focus_mode = Control.FOCUS_NONE
	_background_swatch.popup_closed.connect(func(): _change({"overlay_background_color": _background_swatch.color.to_html(true)}, "Change overlay background"))
	bg_row.add_child(_background_swatch)
	_overlay_box.add_child(bg_row)

	_animation_box = VBoxContainer.new()
	_animation_box.add_theme_constant_override("separation", 8)
	root.add_child(_animation_box)
	_animation_box.add_child(HSeparator.new())
	var anim_label := Label.new()
	anim_label.text = "Animation"
	anim_label.theme_type_variation = "SectionLabel"
	_animation_box.add_child(anim_label)
	_transition = OptionButton.new()
	_style_menu(_transition, "Transition")
	_transition.item_selected.connect(func(i): _change({"transition": _transition.get_item_metadata(i)}, "Change transition"))
	_animation_box.add_child(_transition)
	_direction_row = HBoxContainer.new()
	_direction_row.add_theme_constant_override("separation", 0)
	var group := PanelContainer.new()
	group.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 0))
	group.add_child(_direction_row)
	for d in Prototype.DIRECTIONS:
		var b := ToolbarButton.new("dir_" + d, Prototype.direction_label(d), Vector2(30, 26))
		b.segment = true
		b.pressed.connect(func(): _change({"direction": d}, "Change direction"))
		_direction_row.add_child(b)
		_direction_buttons[d] = b
	_animation_box.add_child(group)
	_easing = _menu(Prototype.EASINGS.map(func(e): return [e, Prototype.easing_label(e)]), "Easing")
	_easing.item_selected.connect(func(i): _change({"easing": _easing.get_item_metadata(i)}, "Change easing"))
	_animation_box.add_child(_easing)
	_duration = _number("", "ms", 1.0)
	_duration.max_value = Prototype.MAX_DURATION
	_duration.value_committed.connect(func(v): _change({"duration": v}, "Change duration"))
	_duration_row = _row("Duration", _duration)
	_animation_box.add_child(_duration_row)


# --- Building helpers -------------------------------------------------------

static func _style_menu(menu: OptionButton, tooltip: String) -> void:
	menu.tooltip_text = tooltip
	menu.focus_mode = Control.FOCUS_NONE
	menu.fit_to_longest_item = false
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.custom_minimum_size = Vector2(0, 28)
	menu.clip_text = true


static func _menu(items: Array, tooltip: String) -> OptionButton:
	var menu := OptionButton.new()
	_style_menu(menu, tooltip)
	for item in items:
		menu.add_item(item[1])
		menu.set_item_metadata(menu.item_count - 1, item[0])
	return menu


static func _number(label: String, suffix: String, min_value: float) -> NumberField:
	var f := NumberField.new(label)
	f.min_value = min_value
	f.suffix = suffix
	f.decimals = 0
	return f


static func _pair(a: Control, b: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(a)
	row.add_child(b)
	return row


static func _row(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SecondaryLabel"
	l.custom_minimum_size = Vector2(56, 0)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _check(text: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(func(on): _change({key: on}, "Change interaction"))
	return c


# --- Opening and refreshing -------------------------------------------------

func open(p_index: int, anchor: Control) -> void:
	index = p_index
	_listening = false
	refresh()
	reset_size()
	# Beside the panel, level with the row, kept on screen.
	var at := anchor.get_screen_position() - Vector2(WIDTH + 40, 0)
	var screen := DisplayServer.screen_get_usable_rect()
	var h := get_contents_minimum_size().y + 16
	if anchor.get_window():
		var win := anchor.get_window()
		at.y = minf(at.y, win.position.y + win.size.y - h - 8)
	at.x = maxf(at.x, float(screen.position.x))
	popup(Rect2i(Vector2i(at), Vector2i.ZERO))


func current() -> Dictionary:
	return panel.get_interaction(index) if panel else {}


func refresh() -> void:
	var i := current()
	if i.is_empty():
		return
	_updating = true
	var trigger: String = i["trigger"]
	var action: String = i["action"]
	PrototypePanel.select_meta(_trigger, trigger)
	_delay_row.visible = trigger == Prototype.AFTER_DELAY
	_delay.set_value(float(i["delay"]))
	_key_row.visible = trigger == Prototype.KEY
	if not _listening:
		_key_button.text = Prototype.key_label(int(i["key"]))
	PrototypePanel.select_meta(_action, action)
	_dest_row.visible = Prototype.needs_destination(action)
	if _dest_row.visible:
		_fill_destinations(action, str(i["destination"]))
	_url_row.visible = action == Prototype.OPEN_LINK
	if not _url.has_focus():
		_url.text = str(i["url"])
	_preserve.visible = action == Prototype.NAVIGATE
	_preserve.set_pressed_no_signal(bool(i["preserve_scroll"]))
	_scroll_row.visible = action == Prototype.SCROLL_TO
	_scroll_x.set_value(float(i["scroll_offset"][0]))
	_scroll_y.set_value(float(i["scroll_offset"][1]))
	_overlay_box.visible = Prototype.is_overlay_action(action)
	PrototypePanel.select_meta(_overlay_position, str(i["overlay_position"]))
	_manual_row.visible = str(i["overlay_position"]) == Prototype.OVERLAY_MANUAL
	_offset_x.set_value(float(i["overlay_offset"][0]))
	_offset_y.set_value(float(i["overlay_offset"][1]))
	_close_outside.set_pressed_no_signal(bool(i["close_on_outside"]))
	_background.set_pressed_no_signal(bool(i["overlay_background"]))
	_background_swatch.color = Color.html(str(i["overlay_background_color"]))
	_background_swatch.visible = bool(i["overlay_background"])
	var animated := action in [Prototype.NAVIGATE, Prototype.BACK, Prototype.SCROLL_TO, Prototype.OPEN_OVERLAY, Prototype.SWAP_OVERLAY, Prototype.CLOSE_OVERLAY]
	_animation_box.visible = animated
	var transitions: Array = Prototype.OVERLAY_TRANSITIONS if Prototype.is_overlay_action(action) else Prototype.TRANSITIONS
	if action == Prototype.SCROLL_TO:
		transitions = [Prototype.INSTANT, Prototype.SMART_ANIMATE]
	_transition.clear()
	for t in transitions:
		_transition.add_item(Prototype.transition_label(t) if not (action == Prototype.SCROLL_TO and t == Prototype.SMART_ANIMATE) else "Animate")
		_transition.set_item_metadata(_transition.item_count - 1, t)
	PrototypePanel.select_meta(_transition, str(i["transition"]))
	var transition: String = i["transition"]
	_direction_row.get_parent().visible = Prototype.DIRECTIONAL.has(transition)
	for d in _direction_buttons:
		_direction_buttons[d].active = d == str(i["direction"])
	var moving := transition != Prototype.INSTANT
	_easing.visible = moving
	PrototypePanel.select_meta(_easing, str(i["easing"]))
	_duration_row.visible = moving and not Prototype.is_spring(str(i["easing"]))
	_duration.set_value(float(i["duration"]))
	_updating = false
	reset_size()


## Destination choices: top-level frames for navigation and overlays, layers
## in the same frame for Scroll to.
func _fill_destinations(action: String, selected: String) -> void:
	var state := panel.state
	_dest.clear()
	_dest.add_item("None")
	_dest.set_item_metadata(0, "")
	var sources := state.get_selected_nodes()
	if action == Prototype.SCROLL_TO:
		var top := state.top_frame_of(sources[0].id) if not sources.is_empty() else null
		if top:
			for id in state.document.get_descendant_ids(top.id):
				var n := state.document.get_node_by_id(id)
				var depth := state.document.get_depth(id) - state.document.get_depth(top.id)
				_dest.add_item("  ".repeat(maxi(depth - 1, 0)) + n.name)
				_dest.set_item_metadata(_dest.item_count - 1, id)
	else:
		for f in state.get_screens():
			_dest.add_item(f.name)
			_dest.set_item_metadata(_dest.item_count - 1, f.id)
	PrototypePanel.select_meta(_dest, selected)


# --- Editing ----------------------------------------------------------------

func _change(props: Dictionary, action: String) -> void:
	if _updating:
		return
	var i := current()
	if i.is_empty():
		return
	var next := i.duplicate(true)
	next.merge(props, true)
	# Overlays only open with the transitions they support.
	if props.has("action"):
		next = Prototype.normalize(next)
		if next["action"] == Prototype.SCROLL_TO and not next["transition"] in [Prototype.INSTANT, Prototype.SMART_ANIMATE]:
			next["transition"] = Prototype.SMART_ANIMATE
	if props.has("transition") and props["transition"] != Prototype.INSTANT and i["transition"] == Prototype.INSTANT and not props.has("easing"):
		next["easing"] = Prototype.EASE_OUT
	panel.set_interaction(index, next, action)


func _set_pair(key: String, axis: int, value: float) -> void:
	var i := current()
	if i.is_empty():
		return
	var pair: Array = i[key].duplicate()
	pair[axis] = value
	_change({key: pair}, "Change offset")


func _commit_url() -> void:
	var i := current()
	if i.is_empty() or _url.text == str(i["url"]):
		return
	_change({"url": _url.text.strip_edges()}, "Change link")


func _on_key_input(event: InputEvent) -> void:
	if not _listening or not (event is InputEventKey) or not event.pressed:
		return
	var k := event as InputEventKey
	if k.keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
		return
	_listening = false
	_key_button.accept_event()
	_change({"key": k.get_keycode_with_modifiers()}, "Change key")
	refresh()
