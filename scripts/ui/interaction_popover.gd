class_name InteractionPopover
extends PopupPanel
## Floating editor for one interaction, opened from its row in the
## Prototype tab: the trigger (with its delay or key) and its actions, run
## in order, each in an ActionEditor (what it does, what it points at, its
## options and its animation). + adds another action. Every change is one
## undo step.

const WIDTH := 260.0

var panel: PrototypePanel
var index := -1
var _trigger: OptionButton
var _delay_row: Control
var _delay: NumberField
var _key_row: Control
var _key_button: Button
var _listening := false
var _actions_list: VBoxContainer
## Long lists of actions scroll inside the popover.
var _actions_scroll: ScrollContainer
const MAX_ACTIONS_HEIGHT := 600.0
var _add_action: Button
## One ActionEditor per action of the interaction.
var _editors: Array = []
## The first action's controls (used by tests and the panel).
var _action: OptionButton:
	get:
		return _editors[0]._action if not _editors.is_empty() else null
var _dest: OptionButton:
	get:
		return _editors[0]._dest if not _editors.is_empty() else null
var _transition: OptionButton:
	get:
		return _editors[0]._transition if not _editors.is_empty() else null
var _direction_row: HBoxContainer:
	get:
		return _editors[0]._direction_row if not _editors.is_empty() else null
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
	var actions_head := HBoxContainer.new()
	var actions_label := Label.new()
	actions_label.text = "Actions"
	actions_label.theme_type_variation = "SectionLabel"
	actions_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions_head.add_child(actions_label)
	var add := ToolbarButton.new("plus", "Add action", Vector2(24, 24))
	add.pressed.connect(add_action)
	actions_head.add_child(add)
	root.add_child(actions_head)
	_actions_list = VBoxContainer.new()
	_actions_list.add_theme_constant_override("separation", 12)
	_actions_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions_scroll = ScrollContainer.new()
	_actions_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_actions_scroll.add_child(_actions_list)
	root.add_child(_actions_scroll)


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
	PrototypePanel.select_meta(_trigger, trigger)
	_delay_row.visible = trigger == Prototype.AFTER_DELAY
	_delay.set_value(float(i["delay"]))
	_key_row.visible = trigger == Prototype.KEY
	if not _listening:
		_key_button.text = Prototype.key_label(int(i["key"]))
	var actions := Prototype.actions_of(i)
	if _editors.size() != actions.size():
		for c in _actions_list.get_children():
			_actions_list.remove_child(c)
			c.queue_free()
		_editors = []
		for k in actions.size():
			var e := ActionEditor.new(self, 0, actions.size() > 1)
			var at := k
			e.edited.connect(func(next: Dictionary, label: String): _edit_action(at, next, label))
			e.remove_requested.connect(func(): remove_action(at))
			if k > 0:
				_actions_list.add_child(HSeparator.new())
			_actions_list.add_child(e)
			_editors.append(e)
	for k in actions.size():
		_editors[k].set_action(actions[k])
	_updating = false
	_actions_scroll.custom_minimum_size = Vector2(0, minf(_actions_list.get_combined_minimum_size().y, MAX_ACTIONS_HEIGHT))
	reset_size()


# --- Editing ----------------------------------------------------------------

func _change(props: Dictionary, action: String) -> void:
	if _updating:
		return
	var i := current()
	if i.is_empty():
		return
	var next := i.duplicate(true)
	next.merge(props, true)
	panel.set_interaction(index, next, action)


func _edit_action(at: int, action: Dictionary, label: String) -> void:
	if _updating:
		return
	var i := current()
	if i.is_empty():
		return
	var actions := Prototype.actions_of(i)
	if at >= actions.size():
		return
	actions[at] = action
	panel.set_interaction(index, Prototype.with_actions(i, actions), label)


## Adds another action at the end (None until it is set).
func add_action() -> void:
	var i := current()
	if i.is_empty():
		return
	var actions := Prototype.actions_of(i)
	if actions.size() >= Prototype.MAX_ACTIONS:
		return
	actions.append(Prototype.normalize_action({}))
	panel.set_interaction(index, Prototype.with_actions(i, actions), "Add action")
	refresh()


func remove_action(at: int) -> void:
	var i := current()
	if i.is_empty():
		return
	var actions := Prototype.actions_of(i)
	if at >= actions.size() or actions.size() <= 1:
		return
	actions.remove_at(at)
	panel.set_interaction(index, Prototype.with_actions(i, actions), "Remove action")
	refresh()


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
