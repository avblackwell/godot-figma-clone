class_name EffectsSection
extends VBoxContainer
## The Effects section of the design panel: one row per effect with a
## settings button, a type menu, a show/hide toggle and a remove button, and
## a + in the header that adds a drop shadow. The settings button opens an
## EffectPopover with the effect's values.
##
## With several layers selected the rows edit all of them when their effects
## match; otherwise the section says the effects are mixed and + replaces them.

## The styles button was pressed or the style row clicked.
signal style_requested(anchor: Vector2)
signal style_edit_requested(style_id: String, anchor: Vector2)

var state: AppState
## Effect style every selected layer uses, or "".
var style_id := ""
var _style_button: ToolbarButton
var _style_row: HBoxContainer
var _style_name: Button
var _rows: VBoxContainer
var _mixed_label: Label
var _add_button: ToolbarButton
var _popover: EffectPopover
var _refresh_queued := false
## Snapshot taken when a live edit (scrub, colour drag) starts.
var _live_before := {}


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
	var title := Label.new()
	title.text = "Effects"
	title.theme_type_variation = "SectionLabel"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	_style_button = ToolbarButton.new("styles", "Effect styles", Vector2(24, 24))
	_style_button.pressed.connect(func(): style_requested.emit(_anchor()))
	header.add_child(_style_button)
	_add_button = ToolbarButton.new("plus", "Add effect", Vector2(24, 24))
	_add_button.pressed.connect(add_effect)
	header.add_child(_add_button)
	box.add_child(header)

	_style_row = HBoxContainer.new()
	_style_row.add_theme_constant_override("separation", 2)
	var field := PanelContainer.new()
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	field.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 1))
	_style_row.add_child(field)
	var inner := HBoxContainer.new()
	field.add_child(inner)
	var preview := Button.new()
	preview.flat = true
	preview.focus_mode = FOCUS_NONE
	preview.custom_minimum_size = Vector2(24, 24)
	preview.tooltip_text = "Edit style"
	preview.draw.connect(func(): Icons.draw(preview, "style_effect", Rect2(4, 4, 16, 16), UiTheme.TEXT))
	preview.pressed.connect(func(): style_edit_requested.emit(style_id, _anchor()))
	inner.add_child(preview)
	_style_name = Button.new()
	_style_name.flat = true
	_style_name.focus_mode = FOCUS_NONE
	_style_name.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_style_name.clip_text = true
	_style_name.size_flags_horizontal = SIZE_EXPAND_FILL
	_style_name.pressed.connect(func(): style_requested.emit(_anchor()))
	inner.add_child(_style_name)
	var detach := ToolbarButton.new("unlink", "Detach style", Vector2(24, 24))
	detach.pressed.connect(func(): state.detach_style("effect_style_id"))
	_style_row.add_child(detach)
	_style_row.visible = false
	box.add_child(_style_row)

	_mixed_label = Label.new()
	_mixed_label.text = "Click + to replace mixed effects"
	_mixed_label.theme_type_variation = "SecondaryLabel"
	box.add_child(_mixed_label)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 2)
	box.add_child(_rows)
	add_child(HSeparator.new())

	_popover = EffectPopover.new()
	_popover.section = self
	add_child(_popover)

	state.selection_changed.connect(_on_selection_changed)
	state.document.changed.connect(_queue_refresh)
	state.document.library_changed.connect(_queue_refresh)
	_refresh()


func _anchor() -> Vector2:
	return Vector2(get_global_rect().position.x, get_global_rect().position.y)


# --- Reading ----------------------------------------------------------------

func _editable_nodes() -> Array:
	return state.get_selected_nodes().filter(func(n): return not n.locked)


## The effects shared by the whole selection, or null when they differ.
func shared_effects() -> Variant:
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		return []
	var first: Array = nodes[0].effects
	for n in nodes:
		if n.effects != first:
			return null
	return first


func get_effect(index: int) -> Dictionary:
	var effects: Variant = shared_effects()
	if effects == null or index < 0 or index >= effects.size():
		return {}
	return effects[index]


# --- Refresh ----------------------------------------------------------------

func _on_selection_changed() -> void:
	_popover.hide()
	_queue_refresh()


func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		return
	var effects: Variant = shared_effects()
	var editable := not _editable_nodes().is_empty()
	_add_button.disabled = not editable
	_add_button.queue_redraw()
	var first := str(nodes[0].effect_style_id)
	style_id = first if first != "" and nodes.all(func(n): return n.effect_style_id == first) and state.document.library.has_style(first) else ""
	_style_row.visible = style_id != ""
	if style_id != "":
		_style_name.text = str(state.document.library.get_style(style_id)["name"])
		effects = []
	_mixed_label.visible = effects == null
	var list: Array = effects if effects != null else []
	# Rebuild rows only when the list's shape changes, so typing and hovering
	# are not interrupted by edits that keep the same rows.
	var shape := ",".join(list.map(func(e): return "%s:%s" % [e["type"], e["visible"]]))
	if _rows.get_meta("shape", "") != shape or _rows.get_child_count() != list.size():
		_rows.set_meta("shape", shape)
		for child in _rows.get_children():
			child.queue_free()
		for i in list.size():
			_rows.add_child(_make_row(i, list[i], editable))
	if _popover.visible:
		if _popover.index >= list.size():
			_popover.hide()
		else:
			_popover.refresh()


func _make_row(index: int, effect: Dictionary, editable: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.custom_minimum_size = Vector2(0, 28)
	var t: String = effect["type"]
	var shown: bool = effect["visible"]

	var settings := ToolbarButton.new("fx_" + t, "Effect settings", Vector2(28, 28))
	settings.disabled = not editable
	settings.pressed.connect(func(): open_settings(index, row))
	row.add_child(settings)

	var type_menu := MenuButton.new()
	type_menu.text = DesignEffect.label(t)
	type_menu.alignment = HORIZONTAL_ALIGNMENT_LEFT
	type_menu.size_flags_horizontal = SIZE_EXPAND_FILL
	type_menu.custom_minimum_size = Vector2(0, 28)
	type_menu.disabled = not editable
	type_menu.flat = true
	type_menu.tooltip_text = "Effect type"
	if not shown:
		type_menu.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
	var popup := type_menu.get_popup()
	for k in DesignEffect.TYPES.size():
		popup.add_radio_check_item(DesignEffect.label(DesignEffect.TYPES[k]), k)
		popup.set_item_checked(k, DesignEffect.TYPES[k] == t)
	popup.id_pressed.connect(func(k): set_effect_type(index, DesignEffect.TYPES[k]))
	type_menu.draw.connect(func():
		var c := UiTheme.TEXT_SECONDARY
		Icons.draw(type_menu, "chevron_down", Rect2(type_menu.size.x - 18, (type_menu.size.y - 12) * 0.5, 12, 12), c))
	row.add_child(type_menu)

	var eye := ToolbarButton.new("eye" if shown else "eye_off", "Hide effect" if shown else "Show effect", Vector2(26, 28))
	eye.disabled = not editable
	eye.pressed.connect(func(): toggle_visible(index))
	row.add_child(eye)
	var remove := ToolbarButton.new("minus", "Remove effect", Vector2(26, 28))
	remove.disabled = not editable
	remove.pressed.connect(func(): remove_effect(index))
	row.add_child(remove)
	row.set_meta("settings_button", settings)
	return row


func open_settings(index: int, anchor: Control = null) -> void:
	if get_effect(index).is_empty():
		return
	if anchor == null and index < _rows.get_child_count():
		anchor = _rows.get_child(index)
	_popover.open(index, anchor)


# --- Editing ----------------------------------------------------------------

## Applies `change` (called with a copy of a layer's effect list, to modify in
## place) to every editable selected layer as one undo step. A selection with
## mixed effects starts from an empty list.
func _edit(action: String, change: Callable) -> void:
	var ids := _editable_nodes().map(func(n): return n.id)
	if ids.is_empty():
		return
	var mixed := shared_effects() == null
	var before := state.snapshot(ids)
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var list: Array = [] if mixed else DesignEffect.copy_list(before[id]["effects"])
		change.call(list)
		d["effects"] = list
		after[id] = d
	state.commit_props(action, before, after)


func add_effect() -> void:
	_edit("Add effect", func(list: Array): list.insert(0, DesignEffect.create(DesignEffect.DROP_SHADOW)))


func remove_effect(index: int) -> void:
	_popover.hide()
	_edit("Remove effect", func(list: Array):
		if index < list.size():
			list.remove_at(index))


func toggle_visible(index: int) -> void:
	_edit("Show/hide effect", func(list: Array):
		if index < list.size():
			list[index]["visible"] = not list[index]["visible"])


func set_effect_type(index: int, effect_type: String) -> void:
	_edit("Change effect type", func(list: Array):
		if index < list.size():
			list[index] = DesignEffect.change_type(list[index], effect_type))


## Sets `values` (a subset of an effect's keys) on effect `index`.
func set_values(index: int, values: Dictionary, action := "Change effect") -> void:
	_edit(action, func(list: Array):
		if index < list.size():
			var e: Dictionary = list[index]
			e.merge(values, true)
			list[index] = DesignEffect.normalize(e))


## Live edits change the document while the pointer moves and record one
## undo step when they end.
func begin_live() -> void:
	_live_before = state.snapshot(_editable_nodes().map(func(n): return n.id))


func live_values(index: int, values: Dictionary) -> void:
	if _live_before.is_empty():
		begin_live()
	for id in _live_before:
		var list := DesignEffect.copy_list(_live_before[id]["effects"])
		if index < list.size():
			var e: Dictionary = list[index]
			e.merge(values, true)
			list[index] = DesignEffect.normalize(e)
			state.document.set_node_props(id, {"effects": list})


func end_live(action := "Change effect") -> void:
	if _live_before.is_empty():
		return
	var before := _live_before
	_live_before = {}
	state.commit_props(action, before, state.snapshot(before.keys()), true)
