class_name ActionEditor
extends VBoxContainer
## Edits one prototype action inside the InteractionPopover: what it does
## and what it points at (a frame, a layer to scroll to, a variant, a link),
## its options (overlay placement, scroll, component state), variable
## actions (Set variable with a value expression, Set variable mode) and
## Conditionals, whose "if" and "else" branches hold more ActionEditors.
## The animation section follows actions that animate.
##
## It never writes to the document: every change is sent up as `edited` with
## the whole new action, and the popover saves the interaction.

## The action changed: `action` is the new action, `label` the undo name.
signal edited(action: Dictionary, label: String)
signal remove_requested

var popover: InteractionPopover
## How many Conditionals this action sits in.
var depth := 0
var _value_action := {}
var _updating := false

var _action: OptionButton
var _remove: ToolbarButton
var _dest_row: Control
var _dest_label: Label
var _dest: OptionButton
var _dest_hint: Label
var _url_row: Control
var _url: LineEdit
var _preserve: CheckBox
var _reset_components: CheckBox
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
var _variable_row: Control
var _variable: OptionButton
var _value_row: Control
var _value: LineEdit
var _value_error: Label
var _collection_row: Control
var _collection: OptionButton
var _mode_row: Control
var _mode: OptionButton
var _condition_box: VBoxContainer
var _condition: LineEdit
var _condition_error: Label
var _if_list: VBoxContainer
var _else_box: VBoxContainer
var _else_list: VBoxContainer
var _else_add: Button
var _if_editors: Array = []
var _else_editors: Array = []
var _animation_box: VBoxContainer
var _transition: OptionButton
var _direction_row: HBoxContainer
var _direction_buttons := {}
var _easing: OptionButton
var _duration_row: Control
var _duration: NumberField


func _init(p_popover: InteractionPopover, p_depth := 0, removable := false) -> void:
	popover = p_popover
	depth = p_depth
	add_theme_constant_override("separation", 8)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 4)
	var actions := Prototype.ACTIONS.filter(func(a): return a != Prototype.CONDITIONAL or depth < Prototype.MAX_NESTING)
	_action = InteractionPopover._menu(actions.map(func(a): return [a, Prototype.action_label(a)]), "Action")
	_action.item_selected.connect(func(i): _change({"action": _action.get_item_metadata(i)}, "Change action"))
	head.add_child(_action)
	_remove = ToolbarButton.new("minus", "Remove action", Vector2(28, 28))
	_remove.pressed.connect(func(): remove_requested.emit())
	_remove.visible = removable
	head.add_child(_remove)
	add_child(head)

	_dest = OptionButton.new()
	InteractionPopover._style_menu(_dest, "Destination")
	_dest.item_selected.connect(func(i): _change({"destination": _dest.get_item_metadata(i)}, "Change destination"))
	_dest_row = InteractionPopover._row("To", _dest)
	_dest_label = _dest_row.get_child(0)
	add_child(_dest_row)
	_dest_hint = _hint("Add Change to on a variant of a component set, or a layer inside one.")
	add_child(_dest_hint)
	_url = LineEdit.new()
	_url.placeholder_text = "https://"
	_url.select_all_on_focus = true
	_url.text_submitted.connect(func(_t): _commit_url(); _url.release_focus())
	_url.focus_exited.connect(_commit_url)
	_url_row = InteractionPopover._row("Link", _url)
	add_child(_url_row)
	_preserve = _check("Preserve scroll position", "preserve_scroll")
	add_child(_preserve)
	_reset_components = _check("Reset component state", "reset_components")
	_reset_components.tooltip_text = "Interactive components on the destination go back to their first variant"
	add_child(_reset_components)
	_scroll_x = InteractionPopover._number("X", "", -1.0e6)
	_scroll_y = InteractionPopover._number("Y", "", -1.0e6)
	_scroll_x.value_committed.connect(func(v): _set_pair("scroll_offset", 0, v))
	_scroll_y.value_committed.connect(func(v): _set_pair("scroll_offset", 1, v))
	_scroll_row = InteractionPopover._row("Offset", InteractionPopover._pair(_scroll_x, _scroll_y))
	add_child(_scroll_row)

	_build_overlay()
	_build_variables()
	_build_conditional()
	_build_animation()


func _build_overlay() -> void:
	_overlay_box = VBoxContainer.new()
	_overlay_box.add_theme_constant_override("separation", 8)
	add_child(_overlay_box)
	_overlay_position = InteractionPopover._menu(Prototype.OVERLAY_POSITIONS.map(func(p): return [p, Prototype.overlay_position_label(p)]), "Where the overlay opens")
	_overlay_position.item_selected.connect(func(i): _change({"overlay_position": _overlay_position.get_item_metadata(i)}, "Change overlay position"))
	_overlay_box.add_child(InteractionPopover._row("Position", _overlay_position))
	_offset_x = InteractionPopover._number("X", "", -1.0e6)
	_offset_y = InteractionPopover._number("Y", "", -1.0e6)
	_offset_x.value_committed.connect(func(v): _set_pair("overlay_offset", 0, v))
	_offset_y.value_committed.connect(func(v): _set_pair("overlay_offset", 1, v))
	_manual_row = InteractionPopover._row("Offset", InteractionPopover._pair(_offset_x, _offset_y))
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


func _build_variables() -> void:
	_variable = OptionButton.new()
	InteractionPopover._style_menu(_variable, "Variable to set")
	_variable.item_selected.connect(func(i): _change({"variable": _variable.get_item_metadata(i)}, "Change variable"))
	_variable_row = InteractionPopover._row("Variable", _variable)
	add_child(_variable_row)
	_value = LineEdit.new()
	_value.tooltip_text = "A value or an expression, such as {count} + 1, not {open}, or \"Hi \" + {name}"
	_value.text_submitted.connect(func(_t): _commit_value(); _value.release_focus())
	_value.focus_exited.connect(_commit_value)
	_value_row = InteractionPopover._row("To", _value)
	add_child(_value_row)
	_value_error = _error_label()
	add_child(_value_error)
	_collection = OptionButton.new()
	InteractionPopover._style_menu(_collection, "Variable collection")
	_collection.item_selected.connect(func(i):
		var c := str(_collection.get_item_metadata(i))
		var lib := popover.panel.state.document.library
		_change({"collection": c, "mode": lib.default_mode(c)}, "Change collection"))
	_collection_row = InteractionPopover._row("Collection", _collection)
	add_child(_collection_row)
	_mode = OptionButton.new()
	InteractionPopover._style_menu(_mode, "Mode to switch to")
	_mode.item_selected.connect(func(i): _change({"mode": _mode.get_item_metadata(i)}, "Change mode"))
	_mode_row = InteractionPopover._row("Mode", _mode)
	add_child(_mode_row)


func _build_conditional() -> void:
	_condition_box = VBoxContainer.new()
	_condition_box.add_theme_constant_override("separation", 6)
	add_child(_condition_box)
	_condition = LineEdit.new()
	_condition.placeholder_text = "{count} > 3"
	_condition.tooltip_text = "Compare variables with == != < > <= >=, combine with and, or, not"
	_condition.text_submitted.connect(func(_t): _commit_condition(); _condition.release_focus())
	_condition.focus_exited.connect(_commit_condition)
	_condition_box.add_child(InteractionPopover._row("If", _condition))
	_condition_error = _error_label()
	_condition_box.add_child(_condition_error)
	_if_list = _branch_list()
	_condition_box.add_child(_indent(_if_list))
	var add_if := _add_button("Add action")
	add_if.pressed.connect(func(): _add_branch_action("if_actions"))
	_condition_box.add_child(_indent(add_if))
	_else_add = _add_button("Add else")
	_else_add.pressed.connect(func(): _add_branch_action("else_actions"))
	_condition_box.add_child(_else_add)
	_else_box = VBoxContainer.new()
	_else_box.add_theme_constant_override("separation", 6)
	var else_head := HBoxContainer.new()
	var else_label := Label.new()
	else_label.text = "Else"
	else_label.theme_type_variation = "SecondaryLabel"
	else_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else_head.add_child(else_label)
	var else_remove := ToolbarButton.new("minus", "Remove else", Vector2(24, 24))
	else_remove.pressed.connect(func():
		var next := _value_action.duplicate(true)
		next["else_actions"] = []
		edited.emit(next, "Remove else"))
	else_head.add_child(else_remove)
	_else_box.add_child(else_head)
	_else_list = _branch_list()
	_else_box.add_child(_indent(_else_list))
	var add_else := _add_button("Add action")
	add_else.pressed.connect(func(): _add_branch_action("else_actions"))
	_else_box.add_child(_indent(add_else))
	_condition_box.add_child(_else_box)


func _build_animation() -> void:
	_animation_box = VBoxContainer.new()
	_animation_box.add_theme_constant_override("separation", 8)
	add_child(_animation_box)
	var anim_label := Label.new()
	anim_label.text = "Animation"
	anim_label.theme_type_variation = "SecondaryLabel"
	_animation_box.add_child(anim_label)
	_transition = OptionButton.new()
	InteractionPopover._style_menu(_transition, "Transition")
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
	_easing = InteractionPopover._menu(Prototype.EASINGS.map(func(e): return [e, Prototype.easing_label(e)]), "Easing")
	_easing.item_selected.connect(func(i): _change({"easing": _easing.get_item_metadata(i)}, "Change easing"))
	_animation_box.add_child(_easing)
	_duration = InteractionPopover._number("", "ms", 1.0)
	_duration.max_value = Prototype.MAX_DURATION
	_duration.value_committed.connect(func(v): _change({"duration": v}, "Change duration"))
	_duration_row = InteractionPopover._row("Duration", _duration)
	_animation_box.add_child(_duration_row)


# --- Building helpers -------------------------------------------------------

func _check(text: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(func(on): _change({key: on}, "Change interaction"))
	return c


static func _hint(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SecondaryLabel"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(InteractionPopover.WIDTH - 20, 0)
	return l


static func _error_label() -> Label:
	var l := _hint("")
	l.add_theme_color_override("font_color", Color("#e03e3e"))
	l.visible = false
	return l


static func _branch_list() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	return box


static func _indent(c: Control) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 12)
	m.add_child(c)
	return m


static func _add_button(text: String) -> Button:
	var b := Button.new()
	b.text = "+ " + text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_color_override("font_color", UiTheme.ACCENT)
	return b


# --- Refreshing -------------------------------------------------------------

## Shows `action`, an action from Prototype.normalize_action().
func set_action(action: Dictionary) -> void:
	_value_action = action.duplicate(true)
	_updating = true
	var a := str(action["action"])
	PrototypePanel.select_meta(_action, a)
	var state := popover.panel.state
	_dest_row.visible = Prototype.needs_destination(a)
	_dest_label.text = "To"
	_dest_hint.visible = false
	if _dest_row.visible:
		_fill_destinations(a, str(action["destination"]))
		if a == Prototype.CHANGE_TO and _dest.item_count <= 1:
			_dest_hint.visible = true
	_url_row.visible = a == Prototype.OPEN_LINK
	if not _url.has_focus():
		_url.text = str(action["url"])
	_preserve.visible = a == Prototype.NAVIGATE
	_preserve.set_pressed_no_signal(bool(action["preserve_scroll"]))
	_reset_components.visible = a == Prototype.NAVIGATE
	_reset_components.set_pressed_no_signal(bool(action["reset_components"]))
	_scroll_row.visible = a == Prototype.SCROLL_TO
	_scroll_x.set_value(float(action["scroll_offset"][0]))
	_scroll_y.set_value(float(action["scroll_offset"][1]))
	_overlay_box.visible = Prototype.is_overlay_action(a)
	PrototypePanel.select_meta(_overlay_position, str(action["overlay_position"]))
	_manual_row.visible = str(action["overlay_position"]) == Prototype.OVERLAY_MANUAL
	_offset_x.set_value(float(action["overlay_offset"][0]))
	_offset_y.set_value(float(action["overlay_offset"][1]))
	_close_outside.set_pressed_no_signal(bool(action["close_on_outside"]))
	_background.set_pressed_no_signal(bool(action["overlay_background"]))
	_background_swatch.color = Color.html(str(action["overlay_background_color"]))
	_background_swatch.visible = bool(action["overlay_background"])

	var lib := state.document.library
	var names := popover.panel.layer_names()
	_variable_row.visible = a == Prototype.SET_VARIABLE
	_value_row.visible = a == Prototype.SET_VARIABLE
	if _variable_row.visible:
		_fill_variables(str(action["variable"]))
		var v := lib.get_variable(str(action["variable"]))
		_value.placeholder_text = _value_placeholder(str(v.get("type", "")))
		if not _value.has_focus():
			_value.text = PrototypeExpression.to_display(str(action["value"]), names)
	_show_error(_value_error, str(action["value"]) if a == Prototype.SET_VARIABLE and str(action["variable"]) != "" else "")
	_collection_row.visible = a == Prototype.SET_VARIABLE_MODE
	_mode_row.visible = a == Prototype.SET_VARIABLE_MODE
	if _collection_row.visible:
		_fill_collections(str(action["collection"]), str(action["mode"]))

	_condition_box.visible = a == Prototype.CONDITIONAL
	if _condition_box.visible:
		if not _condition.has_focus():
			_condition.text = PrototypeExpression.to_display(str(action["condition"]), names)
		_show_error(_condition_error, str(action["condition"]))
		_if_editors = _sync_branch(_if_list, _if_editors, action["if_actions"], "if_actions")
		_else_editors = _sync_branch(_else_list, _else_editors, action["else_actions"], "else_actions")
		_else_box.visible = not action["else_actions"].is_empty()
		_else_add.visible = not _else_box.visible
	else:
		_if_editors = _sync_branch(_if_list, _if_editors, [], "if_actions")
		_else_editors = _sync_branch(_else_list, _else_editors, [], "else_actions")

	_animation_box.visible = Prototype.is_animated(a)
	_transition.clear()
	for t in Prototype.transitions_for(a):
		_transition.add_item(Prototype.transition_label(t) if not (a == Prototype.SCROLL_TO and t == Prototype.SMART_ANIMATE) else "Animate")
		_transition.set_item_metadata(_transition.item_count - 1, t)
	PrototypePanel.select_meta(_transition, str(action["transition"]))
	var transition := str(action["transition"])
	_direction_row.get_parent().visible = Prototype.DIRECTIONAL.has(transition)
	for d in _direction_buttons:
		_direction_buttons[d].active = d == str(action["direction"])
	var moving := transition != Prototype.INSTANT
	_easing.visible = moving
	PrototypePanel.select_meta(_easing, str(action["easing"]))
	_duration_row.visible = moving and not Prototype.is_spring(str(action["easing"]))
	_duration.set_value(float(action["duration"]))
	_updating = false


static func _value_placeholder(type: String) -> String:
	match type:
		DesignLibrary.TYPE_BOOLEAN:
			return "true, false or not {variable}"
		DesignLibrary.TYPE_NUMBER:
			return "0, or {variable} + 1"
		DesignLibrary.TYPE_COLOR:
			return "#ff0000"
		DesignLibrary.TYPE_STRING:
			return "\"Text\""
	return "Value"


func _show_error(label: Label, text: String) -> void:
	var err := PrototypeExpression.syntax_error(text) if text != "" else ""
	if err == "" and text != "":
		var lib := popover.panel.state.document.library
		for ref in PrototypeExpression.references(text):
			if lib.get_variable(ref).is_empty():
				err = "Unknown variable {%s}" % ref
				break
	label.text = err
	label.visible = err != ""


## Destination choices: top-level frames for navigation and overlays, layers
## in the same frame for Scroll to, the set's variants for Change to.
func _fill_destinations(action: String, selected: String) -> void:
	var state := popover.panel.state
	_dest.clear()
	_dest.add_item("None")
	_dest.set_item_metadata(0, "")
	var sources := state.get_selected_nodes()
	if action == Prototype.SCROLL_TO:
		var top := state.top_frame_of(sources[0].id) if not sources.is_empty() else null
		if top:
			for id in state.document.get_descendant_ids(top.id):
				var n := state.document.get_node_by_id(id)
				var depth_in := state.document.get_depth(id) - state.document.get_depth(top.id)
				_dest.add_item("  ".repeat(maxi(depth_in - 1, 0)) + n.name)
				_dest.set_item_metadata(_dest.item_count - 1, id)
	elif action == Prototype.CHANGE_TO:
		var set_node := state.change_to_set(sources[0].id) if not sources.is_empty() else null
		if set_node:
			for v in state.document.get_variants(set_node):
				_dest.add_item(v.name)
				_dest.set_item_metadata(_dest.item_count - 1, v.id)
	else:
		for f in state.get_screens():
			_dest.add_item(f.name)
			_dest.set_item_metadata(_dest.item_count - 1, f.id)
	PrototypePanel.select_meta(_dest, selected)


func _fill_variables(selected: String) -> void:
	var lib := popover.panel.state.document.library
	_variable.clear()
	_variable.add_item("Choose a variable")
	_variable.set_item_metadata(0, "")
	for c in lib.collections:
		for v in lib.variables_in(c["id"]):
			_variable.add_item("%s  ·  %s" % [v["name"], DesignLibrary.type_label(v["type"])])
			_variable.set_item_metadata(_variable.item_count - 1, v["id"])
	PrototypePanel.select_meta(_variable, selected)


func _fill_collections(selected: String, mode: String) -> void:
	var lib := popover.panel.state.document.library
	_collection.clear()
	_collection.add_item("Choose a collection")
	_collection.set_item_metadata(0, "")
	for c in lib.collections:
		_collection.add_item(c["name"])
		_collection.set_item_metadata(_collection.item_count - 1, c["id"])
	PrototypePanel.select_meta(_collection, selected)
	_mode.clear()
	var c := lib.get_collection(selected)
	_mode_row.visible = not c.is_empty()
	if c.is_empty():
		return
	for m in c["modes"]:
		_mode.add_item(m["name"])
		_mode.set_item_metadata(_mode.item_count - 1, m["id"])
	PrototypePanel.select_meta(_mode, mode)


## Makes `list` hold one editor per action in `actions` (rebuilding only
## when the count changes) and shows them. Returns the editors.
func _sync_branch(list: VBoxContainer, editors: Array, actions: Array, key: String) -> Array:
	if editors.size() != actions.size():
		for e in editors:
			e.queue_free()
			list.remove_child(e)
		editors = []
		for k in actions.size():
			var e := ActionEditor.new(popover, depth + 1, true)
			var at := k
			e.edited.connect(func(next: Dictionary, label: String): _edit_branch(key, at, next, label))
			e.remove_requested.connect(func(): _remove_branch_action(key, at))
			list.add_child(e)
			editors.append(e)
	for k in actions.size():
		editors[k].set_action(actions[k])
	return editors


# --- Editing ----------------------------------------------------------------

func _change(props: Dictionary, label: String) -> void:
	if _updating or _value_action.is_empty():
		return
	edited.emit(ActionEditor.changed_action(_value_action, props, depth), label)


## `action` with `props` changed, with the defaults a new action type
## brings (Change to smart animates, Scroll to animates, Set variable mode
## starts at the first collection's next mode).
static func changed_action(action: Dictionary, props: Dictionary, p_depth := 0) -> Dictionary:
	var next := action.duplicate(true)
	next.merge(props, true)
	if props.has("action") and props["action"] != action.get("action"):
		next = Prototype.normalize_action(next, p_depth)
		match str(next["action"]):
			Prototype.SCROLL_TO:
				if not next["transition"] in [Prototype.INSTANT, Prototype.SMART_ANIMATE]:
					next["transition"] = Prototype.SMART_ANIMATE
			Prototype.CHANGE_TO:
				next["transition"] = Prototype.SMART_ANIMATE
				next["easing"] = Prototype.EASE_OUT
				next["duration"] = Prototype.DEFAULT_DURATION
				next["destination"] = ""
			Prototype.NAVIGATE, Prototype.OPEN_OVERLAY, Prototype.SWAP_OVERLAY:
				if str(action.get("action")) == Prototype.CHANGE_TO or str(action.get("action")) == Prototype.SCROLL_TO:
					next["destination"] = ""
	if props.has("transition") and props["transition"] != Prototype.INSTANT and action.get("transition") == Prototype.INSTANT and not props.has("easing"):
		next["easing"] = Prototype.EASE_OUT
	return Prototype.normalize_action(next, p_depth)


func _set_pair(key: String, axis: int, value: float) -> void:
	if _value_action.is_empty():
		return
	var pair: Array = _value_action[key].duplicate()
	pair[axis] = value
	_change({key: pair}, "Change offset")


func _commit_url() -> void:
	if _value_action.is_empty() or _url.text == str(_value_action["url"]):
		return
	_change({"url": _url.text.strip_edges()}, "Change link")


## Variable names typed in braces, as ids.
func _to_ids(text: String) -> String:
	var lib := popover.panel.state.document.library
	return PrototypeExpression.from_display(text.strip_edges(), func(ref: String) -> String:
		if not lib.get_variable(ref).is_empty():
			return ref
		for v in lib.variables:
			if v["name"] == ref:
				return v["id"]
		for v in lib.variables:
			if DesignLibrary.leaf_name(v["name"]) == ref:
				return v["id"]
		return "")


func _commit_value() -> void:
	if _value_action.is_empty():
		return
	var text := _to_ids(_value.text)
	if text != str(_value_action["value"]):
		_change({"value": text}, "Change value")


func _commit_condition() -> void:
	if _value_action.is_empty():
		return
	var text := _to_ids(_condition.text)
	if text != str(_value_action["condition"]):
		_change({"condition": text}, "Change condition")


func _add_branch_action(key: String) -> void:
	var next := _value_action.duplicate(true)
	var list: Array = next[key]
	if list.size() >= Prototype.MAX_ACTIONS:
		return
	list.append(Prototype.normalize_action({}))
	edited.emit(next, "Add action")


func _edit_branch(key: String, at: int, action: Dictionary, label: String) -> void:
	var next := _value_action.duplicate(true)
	var list: Array = next[key]
	if at < list.size():
		list[at] = action
		edited.emit(next, label)


func _remove_branch_action(key: String, at: int) -> void:
	var next := _value_action.duplicate(true)
	var list: Array = next[key]
	if at < list.size():
		list.remove_at(at)
		edited.emit(next, "Remove action")
