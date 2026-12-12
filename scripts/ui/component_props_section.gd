class_name ComponentPropsSection
extends VBoxContainer
## The design panel's component properties, under the component section.
##
## For a main component or component set it lists the properties defined
## there (variant properties first) with a + menu to add one; each row edits
## the name and default value, and − removes it. A variant also gets its own
## values to edit. For an instance it shows a control per property: a menu
## of values for variant properties, a switch for booleans, a text field and
## a component menu for instance swaps. For a layer inside a main component
## it offers to apply a property to the layer's visibility, text or (nested
## instances) main component.

var state: AppState
var _title: Label
var _add_button: ToolbarButton
var _add_menu: PopupMenu
var _rows: VBoxContainer
var _mode := ""
var _target_id := ""
var _signature := ""
var _refresh_queued := false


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
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 24)
	_title = Label.new()
	_title.theme_type_variation = "SectionLabel"
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(_title)
	_add_button = ToolbarButton.new("plus", "Create component property", Vector2(24, 24))
	_add_button.pressed.connect(_open_add_menu)
	header.add_child(_add_button)
	box.add_child(header)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	box.add_child(_rows)
	add_child(HSeparator.new())
	_add_menu = PopupMenu.new()
	_add_menu.id_pressed.connect(_on_add_chosen)
	add_child(_add_menu)
	state.document.changed.connect(_queue_refresh)
	visible = false


## "holder", "instance", "binding" or "" (hidden), for tests.
func get_mode() -> String:
	return _mode


func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		(func():
			_refresh_queued = false
			refresh(state.get_selected_nodes())).call_deferred()


func refresh(nodes: Array) -> void:
	_mode = ""
	_target_id = ""
	if nodes.size() == 1:
		var node: DesignNode = nodes[0]
		_target_id = node.id
		if state.get_props_holder_of(node) != null:
			_mode = "holder"
		elif node.is_instance() and _instance_has_props(node):
			_mode = "instance"
		elif state.get_binding_holder(node) != null:
			_mode = "binding"
	visible = _mode != ""
	if not visible:
		_signature = ""
		return
	var sig := _make_signature()
	if sig == _signature:
		return
	# Leave rows alone while one of their fields is being typed in.
	var focused := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focused is LineEdit and _rows.is_ancestor_of(focused):
		return
	_signature = sig
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	match _mode:
		"holder":
			_build_holder()
		"instance":
			_build_instance()
		"binding":
			_build_binding()


func _target() -> DesignNode:
	return state.document.get_node_by_id(_target_id)


## Everything the rows show, to rebuild them only when it changes.
func _make_signature() -> String:
	var node := _target()
	var parts := [_mode, _target_id, node.name, JSON.stringify(node.prop_refs), JSON.stringify(node.prop_values), node.component_id]
	var holder := state.get_props_holder_of(node) if _mode == "holder" else null
	if _mode == "instance":
		holder = _instance_holder(node)
		for def in _instance_defs(node):
			parts.append(str(state.get_instance_prop_value(node, def)))
	elif _mode == "binding":
		holder = state.get_binding_holder(node)
	if holder:
		parts.append(JSON.stringify(holder.component_props))
		if holder.is_component_set():
			parts.append(JSON.stringify(state.document.get_variant_props(holder)))
	parts.append(JSON.stringify(state.get_swap_choices()))
	return "|".join(parts.map(func(x): return str(x)))


# --- Main components and sets -----------------------------------------------------

func _build_holder() -> void:
	var node := _target()
	var holder := state.get_props_holder_of(node)
	_title.text = "Properties"
	_add_button.visible = true
	if node.is_component() and holder.is_component_set():
		# A variant: its own values first.
		var values := state.document.get_variant_values(holder, node)
		for prop_name in values:
			var field := _line_edit(values[prop_name], "Value of %s for this variant" % prop_name)
			field.text_submitted.connect(func(text): state.set_variant_value(node.id, prop_name, text))
			field.focus_exited.connect(func(): state.set_variant_value(node.id, prop_name, field.text))
			_rows.add_child(_labeled(prop_name, field))
		if not values.is_empty():
			_rows.add_child(HSeparator.new())
	if holder.is_component_set():
		for prop in state.document.get_variant_props(holder):
			_rows.add_child(_variant_def_row(holder, prop))
	for def in holder.component_props:
		_rows.add_child(_def_row(holder, def))
	if _rows.get_child_count() == 0:
		var hint := Label.new()
		hint.text = "Add properties that instances can change."
		hint.theme_type_variation = "SecondaryLabel"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_rows.add_child(hint)


func _variant_def_row(holder: DesignNode, prop: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.add_child(_icon("prop_variant"))
	var name_field := _line_edit(prop["name"], "Property name")
	name_field.custom_minimum_size.x = 80
	name_field.text_submitted.connect(func(text): state.rename_variant_property(holder.id, prop["name"], text))
	name_field.focus_exited.connect(func(): state.rename_variant_property(holder.id, prop["name"], name_field.text))
	row.add_child(name_field)
	var values := Label.new()
	values.text = ", ".join(prop["values"])
	values.tooltip_text = values.text
	values.theme_type_variation = "SecondaryLabel"
	values.clip_text = true
	values.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	values.size_flags_horizontal = SIZE_EXPAND_FILL
	values.mouse_filter = MOUSE_FILTER_PASS
	row.add_child(values)
	var remove := ToolbarButton.new("minus", "Remove property", Vector2(24, 24))
	remove.pressed.connect(func(): state.remove_variant_property(holder.id, prop["name"]))
	row.add_child(remove)
	return row


func _def_row(holder: DesignNode, def: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.add_child(_icon(_type_icon(def["type"])))
	var name_field := _line_edit(def["name"], "Property name")
	name_field.custom_minimum_size.x = 80
	name_field.text_submitted.connect(func(text): state.edit_component_property(holder.id, def["id"], {"name": text}))
	name_field.focus_exited.connect(func():
		if name_field.text != def["name"]:
			state.edit_component_property(holder.id, def["id"], {"name": name_field.text}))
	row.add_child(name_field)
	var value := _value_control(def["type"], def["default"], func(v): state.edit_component_property(holder.id, def["id"], {"default": v}))
	value.tooltip_text = "Default value"
	row.add_child(value)
	var remove := ToolbarButton.new("minus", "Remove property", Vector2(24, 24))
	remove.pressed.connect(func(): state.remove_component_property(holder.id, def["id"]))
	row.add_child(remove)
	return row


func _open_add_menu() -> void:
	var node := _target()
	if node == null:
		return
	_add_menu.clear()
	_add_menu.add_item("Variant", 0)
	_add_menu.add_item("Boolean", 1)
	_add_menu.add_item("Text", 2)
	_add_menu.add_item("Instance swap", 3)
	_add_menu.reset_size()
	_add_menu.popup(Rect2i(Vector2i(_add_button.get_screen_position() + Vector2(0, _add_button.size.y + 4)), Vector2i.ZERO))


func _on_add_chosen(id: int) -> void:
	var node := _target()
	var holder := state.get_props_holder_of(node)
	if holder == null:
		return
	match id:
		0:
			if holder.is_component_set():
				state.add_variant_property(holder.id)
			else:
				# A standalone component becomes a set with a second variant.
				state.set_selection([holder.id])
				state.add_variant()
		1:
			state.add_component_property(holder.id, DesignNode.PROP_BOOLEAN)
		2:
			state.add_component_property(holder.id, DesignNode.PROP_TEXT)
		3:
			state.add_component_property(holder.id, DesignNode.PROP_INSTANCE_SWAP)


# --- Instances ----------------------------------------------------------------

func _instance_holder(inst: DesignNode) -> DesignNode:
	var main := state.document.get_node_anywhere(inst.component_id)
	return state.document.get_props_holder(main) if main and main.is_component() else null


func _instance_defs(inst: DesignNode) -> Array:
	var holder := _instance_holder(inst)
	return holder.component_props if holder else []


func _instance_has_props(inst: DesignNode) -> bool:
	return state.get_instance_set(inst) != null or not _instance_defs(inst).is_empty()


func _build_instance() -> void:
	var inst := _target()
	_title.text = "Properties"
	_add_button.visible = false
	var set_node := state.get_instance_set(inst)
	if set_node:
		var current := state.document.get_variant_values(set_node, state.document.get_node_anywhere(inst.component_id))
		for prop in state.document.get_variant_props(set_node):
			var menu := DropdownButton.new(prop["values"], prop["name"])
			menu.value = current.get(prop["name"], "")
			menu.size_flags_horizontal = SIZE_EXPAND_FILL
			var prop_name: String = prop["name"]
			menu.option_chosen.connect(func(v): state.set_instance_variant(inst.id, prop_name, v))
			_rows.add_child(_labeled(prop_name, menu, "prop_variant"))
	for def in _instance_defs(inst):
		var pid: String = def["id"]
		var control := _value_control(def["type"], state.get_instance_prop_value(inst, def), func(v): state.set_instance_property(inst.id, pid, v))
		_rows.add_child(_labeled(def["name"], control, _type_icon(def["type"])))


# --- Layers inside main components ------------------------------------------------

const _KEY_LABELS := {"visible": "Visibility", "text": "Text", "component_id": "Instance"}


func _build_binding() -> void:
	var layer := _target()
	var holder := state.get_binding_holder(layer)
	_title.text = "Component property"
	_add_button.visible = false
	for key in AppState.bindable_keys(layer):
		var type := ""
		for t in DesignNode.PROP_TARGET_KEYS:
			if DesignNode.PROP_TARGET_KEYS[t] == key:
				type = t
		var defs: Array = holder.component_props.filter(func(d): return d["type"] == type)
		var by_label := {"None": ""}
		var options := ["None"]
		for d in defs:
			var label: String = d["name"]
			while by_label.has(label):
				label += " "
			by_label[label] = d["id"]
			options.append(label)
		var create_label := "Create property…"
		options.append(create_label)
		var menu := DropdownButton.new(options, "Apply a component property to the layer's %s" % _KEY_LABELS[key].to_lower())
		var bound: String = layer.prop_refs.get(key, "")
		menu.value = "None"
		for label in by_label:
			if by_label[label] == bound and bound != "":
				menu.value = label
		menu.size_flags_horizontal = SIZE_EXPAND_FILL
		var layer_id := layer.id
		menu.option_chosen.connect(func(v):
			if v == create_label:
				state.create_bound_property(layer_id, key)
			else:
				state.bind_component_property(layer_id, key, by_label.get(v, "")))
		_rows.add_child(_labeled(_KEY_LABELS[key], menu, "bind_prop"))


# --- Controls -----------------------------------------------------------------

## An editor for a property value of `type`; `commit` gets the new value.
func _value_control(type: String, value: Variant, commit: Callable) -> Control:
	match type:
		DesignNode.PROP_BOOLEAN:
			var check := CheckButton.new()
			check.focus_mode = FOCUS_NONE
			check.set_pressed_no_signal(bool(value))
			check.size_flags_horizontal = SIZE_EXPAND_FILL
			check.toggled.connect(func(on): commit.call(on))
			return check
		DesignNode.PROP_TEXT:
			var field := _line_edit(str(value), "")
			field.size_flags_horizontal = SIZE_EXPAND_FILL
			field.text_submitted.connect(func(text): commit.call(text))
			field.focus_exited.connect(func():
				if field.text != str(value):
					commit.call(field.text))
			return field
		_:
			var choices := state.get_swap_choices()
			var by_label := {}
			var options := []
			for c in choices:
				var label: String = c["name"]
				while by_label.has(label):
					label += " "
				by_label[label] = c["id"]
				options.append(label)
			var menu := DropdownButton.new(options, "")
			menu.value = state.component_display_name(str(value))
			menu.size_flags_horizontal = SIZE_EXPAND_FILL
			menu.option_chosen.connect(func(v):
				var comp := state.document.resolve_component(by_label.get(v, ""))
				if comp:
					commit.call(comp.id))
			return menu


func _labeled(text: String, control: Control, icon := "") -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	if icon != "":
		row.add_child(_icon(icon))
	var label := Label.new()
	label.text = text
	label.tooltip_text = text
	label.custom_minimum_size = Vector2(76, 0)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.theme_type_variation = "SecondaryLabel"
	label.mouse_filter = MOUSE_FILTER_PASS
	row.add_child(label)
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _line_edit(text: String, tooltip: String) -> LineEdit:
	var field := LineEdit.new()
	field.text = text
	field.tooltip_text = tooltip
	field.custom_minimum_size = Vector2(0, 28)
	field.select_all_on_focus = true
	return field


func _icon(icon_name: String) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(16, 28)
	c.mouse_filter = MOUSE_FILTER_IGNORE
	c.draw.connect(func(): Icons.draw(c, icon_name, Rect2(Vector2(1, 8), Vector2(12, 12)), UiTheme.COMPONENT))
	return c


static func _type_icon(type: String) -> String:
	match type:
		DesignNode.PROP_BOOLEAN:
			return "prop_boolean"
		DesignNode.PROP_TEXT:
			return "text"
		_:
			return "instance"
