class_name ComponentSection
extends VBoxContainer
## Top of the design panel for components and instances.
##
## A main component shows its name and a button to place an instance. A
## component set (or a variant) shows its name and an Add variant button. An
## instance shows the component it comes from (click it to swap the instance
## for another component) and buttons to go to the main component, reset its
## changes and detach it.

signal go_to_main_requested

var state: AppState
var _icon: Control
var _name_button: Button
var _go_button: ToolbarButton
var _reset_button: ToolbarButton
var _detach_button: ToolbarButton
var _instance_button: Button
var _variant_button: Button
var _swap_menu: PopupMenu
var _note: Label
var _kind := ""
var _target_id := ""


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.custom_minimum_size = Vector2(0, 28)
	box.add_child(row)
	_icon = Control.new()
	_icon.custom_minimum_size = Vector2(16, 28)
	_icon.mouse_filter = MOUSE_FILTER_IGNORE
	_icon.draw.connect(func(): Icons.draw(_icon, _kind if _kind != "" else "component", Rect2(Vector2(0, 7), Vector2(14, 14)), UiTheme.COMPONENT))
	row.add_child(_icon)
	_name_button = Button.new()
	_name_button.flat = true
	_name_button.focus_mode = FOCUS_NONE
	_name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_button.size_flags_horizontal = SIZE_EXPAND_FILL
	_name_button.clip_text = true
	_name_button.add_theme_color_override("font_color", UiTheme.COMPONENT)
	_name_button.add_theme_color_override("font_hover_color", UiTheme.COMPONENT)
	_name_button.pressed.connect(func():
		if _kind == "instance":
			open_swap_menu())
	row.add_child(_name_button)
	_go_button = ToolbarButton.new("go_to_main", Commands.label("go_to_main"), Vector2(28, 28))
	_go_button.pressed.connect(func(): go_to_main_requested.emit())
	row.add_child(_go_button)
	_reset_button = ToolbarButton.new("reset", Commands.label("reset_overrides"), Vector2(28, 28))
	_reset_button.pressed.connect(func(): state.reset_selected_overrides())
	row.add_child(_reset_button)
	_detach_button = ToolbarButton.new("unlink", "%s (%s)" % [Commands.label("detach_instance"), Commands.shortcut_text("detach_instance")], Vector2(28, 28))
	_detach_button.pressed.connect(func(): state.detach_selected())
	row.add_child(_detach_button)

	_note = Label.new()
	_note.theme_type_variation = "SecondaryLabel"
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_note)
	_instance_button = Button.new()
	_instance_button.text = "Create instance"
	_instance_button.focus_mode = FOCUS_NONE
	_instance_button.pressed.connect(_place_instance)
	box.add_child(_instance_button)
	_variant_button = Button.new()
	_variant_button.text = "Add variant"
	_variant_button.focus_mode = FOCUS_NONE
	_variant_button.pressed.connect(func():
		state.set_selection([_target_id])
		state.add_variant())
	box.add_child(_variant_button)
	add_child(HSeparator.new())
	_swap_menu = PopupMenu.new()
	_swap_menu.index_pressed.connect(func(i): state.swap_instance(_target_id, str(_swap_menu.get_item_metadata(i))))
	add_child(_swap_menu)


## "component", "instance" or "" (section hidden), for tests.
func get_kind() -> String:
	return _kind


func refresh(nodes: Array) -> void:
	_kind = ""
	_target_id = ""
	if nodes.size() == 1:
		var node: DesignNode = nodes[0]
		if node.is_component():
			_kind = "component"
		elif node.is_component_set():
			_kind = "component_set"
		elif node.is_instance():
			_kind = "instance"
		_target_id = node.id
	visible = _kind != ""
	if not visible:
		return
	var node := state.document.get_node_by_id(_target_id)
	_icon.queue_redraw()
	_instance_button.visible = _kind == "component"
	_variant_button.visible = (_kind == "component" or _kind == "component_set") and not state.document.is_inside_instance(node.id)
	_go_button.visible = _kind == "instance"
	_reset_button.visible = _kind == "instance"
	_detach_button.visible = _kind == "instance" and not state.document.is_inside_instance(node.id)
	if _kind == "component_set":
		_name_button.text = node.name
		_name_button.tooltip_text = "Component set"
		var variants := state.document.get_variants(node).size()
		_note.text = "Component set · %s" % ("1 variant" if variants == 1 else "%d variants" % variants)
		return
	if _kind == "component":
		_name_button.text = node.name
		_name_button.tooltip_text = "Main component"
		var count := state.document.get_instances_of(node.id).size()
		var set_node := state.document.get_component_set_of(node)
		var kind := "Variant of %s" % set_node.name if set_node else "Main component"
		_note.text = "%s · %s" % [kind, "no instances yet" if count == 0 else ("1 instance" if count == 1 else "%d instances" % count)]
		return
	var main := state.get_main_component(node)
	_name_button.text = state.component_display_name(main.id) if main else node.name
	_name_button.tooltip_text = "Swap instance" if main else ""
	_go_button.disabled = main == null
	_go_button.modulate.a = 1.0 if main else 0.4
	var changed := state.has_overrides(node.id)
	_reset_button.disabled = not changed
	_reset_button.modulate.a = 1.0 if changed else 0.4
	if main == null:
		_note.text = "Instance · the main component is no longer in this file"
	else:
		_note.text = "Instance · has changes" if changed else "Instance"


## Opens the menu of components the selected instance can be swapped for
## (component sets as one entry).
func open_swap_menu() -> void:
	var node := state.document.get_node_by_id(_target_id)
	if node == null or not node.is_instance():
		return
	_swap_menu.clear()
	for choice in state.get_swap_choices():
		if not state.can_swap_instance(node, choice["id"]):
			continue
		_swap_menu.add_radio_check_item(choice["name"])
		var i := _swap_menu.item_count - 1
		_swap_menu.set_item_metadata(i, choice["id"])
		var comp := state.document.resolve_component(choice["id"])
		var mine := state.document.get_node_anywhere(node.component_id)
		_swap_menu.set_item_checked(i, comp != null and mine != null and (comp.id == mine.id or state.document.get_component_set_of(mine) == state.document.get_node_anywhere(choice["id"])))
	if _swap_menu.item_count == 0:
		return
	_swap_menu.reset_size()
	_swap_menu.popup(Rect2i(Vector2i(_name_button.get_screen_position() + Vector2(0, _name_button.size.y + 2)), Vector2i.ZERO))


## The swap menu, for tests.
func get_swap_menu() -> PopupMenu:
	return _swap_menu


## Places an instance to the right of the main component.
func _place_instance() -> void:
	var node := state.document.get_node_by_id(_target_id)
	if node == null or not node.is_component():
		return
	var b := node.get_bounds()
	state.create_instance(node.id, Vector2(b.end.x + 40.0 + b.size.x * 0.5, b.get_center().y).round())
