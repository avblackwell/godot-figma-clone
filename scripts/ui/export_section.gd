class_name ExportSection
extends VBoxContainer
## The Export section at the bottom of the design panel.
##
## Shows the export settings of the selection (or of the page when nothing is
## selected): one row per setting with scale, suffix and format, "+" to add a
## setting, "−" to remove one, and an Export button that exports every
## selected layer with its own settings. Settings live on the layers, so they
## are saved with the file and every change is one undo step.

## Emitted by the Export button with the targets to write (see
## DesignExporter.layer_target()).
signal export_requested(targets: Array)

const MIXED_TEXT := "Click + to replace mixed content"

var state: AppState
var _add_button: ToolbarButton
var _rows: VBoxContainer
var _mixed_label: Label
var _export_button: Button
var _built_signature := ""
var _refresh_queued := false


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)

	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 24)
	var title := Label.new()
	title.text = "Export"
	title.theme_type_variation = "SectionLabel"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	_add_button = ToolbarButton.new("plus", "Add export settings", Vector2(24, 24))
	_add_button.pressed.connect(add_setting)
	header.add_child(_add_button)
	box.add_child(header)

	_mixed_label = Label.new()
	_mixed_label.text = MIXED_TEXT
	_mixed_label.theme_type_variation = "SecondaryLabel"
	box.add_child(_mixed_label)

	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	box.add_child(_rows)

	_export_button = Button.new()
	_export_button.focus_mode = FOCUS_NONE
	_export_button.custom_minimum_size = Vector2(0, 28)
	_export_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_export_button.add_theme_stylebox_override("normal", _button_box(UiTheme.PANEL))
	_export_button.add_theme_stylebox_override("hover", _button_box(UiTheme.HOVER))
	_export_button.add_theme_stylebox_override("pressed", _button_box(UiTheme.HOVER.darkened(0.04)))
	_export_button.add_theme_stylebox_override("hover_pressed", _button_box(UiTheme.HOVER.darkened(0.04)))
	_export_button.pressed.connect(request_export)
	box.add_child(_export_button)

	state.selection_changed.connect(_queue_refresh)
	state.document.changed.connect(_queue_refresh)
	_refresh()


static func _button_box(bg: Color) -> StyleBoxFlat:
	var sb := UiTheme.bordered(bg, UiTheme.BORDER, 5)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


# --- State ------------------------------------------------------------------

## The settings being edited, or null when the selection's settings differ.
func get_settings() -> Variant:
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		return state.document.export_settings
	var first: Array = nodes[0].export_settings
	for n in nodes:
		if n.export_settings != first:
			return null
	return first


func _apply(settings: Array, action := "Change export settings") -> void:
	if state.selection.is_empty():
		state.set_page_export_settings(settings, action)
	else:
		state.set_export_settings(state.selection.duplicate(), settings, action)
	_refresh()


func add_setting() -> void:
	var current: Variant = get_settings()
	if current == null:
		_apply([DesignExporter.make_setting()], "Add export settings")
		return
	var list: Array = current.duplicate(true)
	list.append(DesignExporter.next_setting(list))
	_apply(list, "Add export settings")


func remove_setting(index: int) -> void:
	var current: Variant = get_settings()
	if current == null or index < 0 or index >= current.size():
		return
	var list: Array = current.duplicate(true)
	list.remove_at(index)
	_apply(list, "Remove export settings")


func update_setting(index: int, key: String, value: String) -> void:
	var current: Variant = get_settings()
	if current == null or index < 0 or index >= current.size():
		return
	var list: Array = current.duplicate(true)
	list[index][key] = value
	_apply(DesignExporter.normalize_settings(list))


func request_export() -> void:
	var targets := state.get_export_targets().filter(func(t): return not t["settings"].is_empty())
	if not targets.is_empty():
		export_requested.emit(targets)


func get_export_button_text() -> String:
	return _export_button.text


# --- Refresh ----------------------------------------------------------------

func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	if state == null:
		return
	var settings: Variant = get_settings()
	var mixed := settings == null
	_mixed_label.visible = mixed
	var list: Array = [] if mixed else settings
	var signature := JSON.stringify([state.selection, list])
	if signature != _built_signature:
		_built_signature = signature
		_rebuild_rows(list)
	_export_button.visible = not mixed and not list.is_empty()
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		_export_button.text = "Export " + (state.document.current_page.name if state.document.current_page.name != "" else DesignExporter.PAGE_NAME)
	elif nodes.size() == 1:
		_export_button.text = "Export " + (nodes[0].name if nodes[0].name != "" else DesignNode.type_label(nodes[0].type))
	else:
		_export_button.text = "Export %d layers" % nodes.size()


func _rebuild_rows(list: Array) -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	for i in list.size():
		_rows.add_child(_make_row(i, list[i]))


func _make_row(index: int, setting: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	# Scale: type any "2x", "0.5", "512w" or "512h", or pick a preset.
	var scale := LineEdit.new()
	scale.name = "Scale"
	scale.text = setting["scale"]
	scale.tooltip_text = "Scale"
	scale.custom_minimum_size = Vector2(60, 28)
	scale.select_all_on_focus = true
	scale.add_theme_constant_override("minimum_character_width", 0)
	var scale_style := UiTheme.box(UiTheme.FIELD, 5, 8, 5)
	scale_style.content_margin_right = 18
	scale.add_theme_stylebox_override("normal", scale_style)
	var commit_scale := func(): update_setting(index, "scale", scale.text)
	scale.text_submitted.connect(func(_t): commit_scale.call(); if scale.is_inside_tree(): scale.release_focus())
	scale.focus_exited.connect(commit_scale)
	var presets := DropdownButton.new(DesignExporter.SCALE_PRESETS, "Scale presets")
	presets.name = "ScalePresets"
	presets.flat = true
	presets.custom_minimum_size = Vector2(18, 28)
	presets.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	presets.show_value = false
	presets.value = setting["scale"]
	presets.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
	presets.offset_left = -20
	presets.option_chosen.connect(func(v): update_setting(index, "scale", v))
	scale.add_child(presets)
	row.add_child(scale)

	var suffix := LineEdit.new()
	suffix.name = "Suffix"
	suffix.text = setting["suffix"]
	suffix.placeholder_text = "Suffix"
	suffix.tooltip_text = "Added to the file name"
	suffix.size_flags_horizontal = SIZE_EXPAND_FILL
	suffix.custom_minimum_size = Vector2(0, 28)
	suffix.add_theme_constant_override("minimum_character_width", 0)
	var commit_suffix := func(): update_setting(index, "suffix", suffix.text)
	suffix.text_submitted.connect(func(_t): commit_suffix.call(); if suffix.is_inside_tree(): suffix.release_focus())
	suffix.focus_exited.connect(commit_suffix)
	row.add_child(suffix)

	var format := DropdownButton.new(DesignExporter.FORMATS, "File format")
	format.name = "Format"
	format.value = setting["format"]
	format.custom_minimum_size = Vector2(64, 28)
	format.option_chosen.connect(func(v): update_setting(index, "format", v))
	row.add_child(format)

	var remove := ToolbarButton.new("minus", "Remove export settings", Vector2(24, 28))
	remove.name = "Remove"
	remove.pressed.connect(remove_setting.bind(index))
	row.add_child(remove)
	return row
