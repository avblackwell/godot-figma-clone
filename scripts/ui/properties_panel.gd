class_name PropertiesPanel
extends VBoxContainer
## The design panel: page settings when nothing is selected, otherwise the
## selection's position, size, appearance, typography, fill and stroke.
##
## X/Y/W/H describe the selection's bounding box, so they work the same for
## one layer or many. X and Y are measured from the parent frame's top-left
## corner when the selection sits inside one. For a single rotated or flipped
## layer they describe the layer's own box instead: X/Y is where its top-left
## corner ended up and W/H its unrotated size. Number fields scrub live and
## commit one undo step. Moving, resizing or rotating a frame or group carries
## its children along (see AppState.transform_subtrees).
## The fill swatch opens a PaintPopover for solid colours and image fills.
##
## Typography and the fill of text follow the characters they act on: while
## a text layer is edited on the canvas they show and change the selected
## characters (or what the caret will type next); otherwise they act on whole
## layers, and a property whose characters differ shows as Mixed.

## Asks the canvas to start cropping a layer's image fill.
signal crop_requested(id: String)
## The component section asked to show the selected instance's main component.
signal go_to_main_requested

var state: AppState
var component_section: ComponentSection
## Opens a file picker and calls its argument with the chosen image entries
## (see AppState.import_image_file). Set by the window.
var image_chooser: Callable
var effects_section: EffectsSection
var _title: Label
var _page_section: VBoxContainer
var _selection_section: VBoxContainer
var _background_swatch: ColorPickerButton
var _background_hex: LineEdit
var _fields := {}
var _radius_field: NumberField
var _appearance_row: HBoxContainer
var _shape_row: HBoxContainer
var _ratio_field: NumberField
var _ratio_spacer: Control
var _caps_row: HBoxContainer
var _start_cap: OptionButton
var _end_cap: OptionButton
var _clip_check: CheckBox
var _auto_layout: AutoLayoutControls
var _constraints: ConstraintsControls
var _stroke_section: VBoxContainer
var _fill_section: VBoxContainer
var _fill_row: HBoxContainer
var _fill_swatch: PaintSwatch
var _fill_popover: PaintPopover
var _fill_hex: LineEdit
var _fill_image_label: Label
var _fill_toggle: ToolbarButton
var _stroke_rows: VBoxContainer
var _stroke_swatch: ColorPickerButton
var _stroke_hex: LineEdit
var _stroke_toggle: ToolbarButton
var _resize_row: Control
var _typography_box: VBoxContainer
var _family_button: DropdownField
var _style_button: DropdownField
var _style_menu: PopupMenu
var _font_picker: FontPicker
var _line_height_field: LineHeightField
var _type_settings: PopupPanel
var _type_settings_button: ToolbarButton
## key -> {value: ToolbarButton} for segmented controls.
var _segments := {}
var _align_buttons: Array = []
var _ratio_button: ToolbarButton
var _keep_ratio := false
var _visibility_button: ToolbarButton
var _updating := false
var _refresh_queued := false
var _scrub_before := {}
var _color_before := {}
var _background_before := Color()
## The Export section at the bottom of the panel (always shown).
var export_section: ExportSection


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)

	var title_row := MarginContainer.new()
	_margins(title_row, 16, 10, 16, 2)
	_title = Label.new()
	_title.text = ""
	_title.theme_type_variation = "SectionLabel"
	title_row.add_child(_title)
	add_child(title_row)

	component_section = ComponentSection.new()
	add_child(component_section)
	component_section.setup(state)
	component_section.go_to_main_requested.connect(func(): go_to_main_requested.emit())
	_build_page_section()
	_build_selection_section()
	export_section = ExportSection.new()
	add_child(export_section)
	export_section.setup(state)

	state.selection_changed.connect(_queue_refresh)
	state.document.changed.connect(_queue_refresh)
	state.text_edit_changed.connect(_queue_refresh)
	_refresh()


# --- Building ---------------------------------------------------------------

func _margins(c: MarginContainer, l: int, t: int, r: int, b: int) -> void:
	c.add_theme_constant_override("margin_left", l)
	c.add_theme_constant_override("margin_top", t)
	c.add_theme_constant_override("margin_right", r)
	c.add_theme_constant_override("margin_bottom", b)


## A titled section with an optional button on the right of the header.
func _section(parent: Container, title: String, header_button: Control = null) -> VBoxContainer:
	var margin := MarginContainer.new()
	_margins(margin, 16, 8, 12, 10)
	parent.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 24)
	var label := Label.new()
	label.text = title
	label.theme_type_variation = "SectionLabel"
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(label)
	if header_button:
		header.add_child(header_button)
	box.add_child(header)
	parent.add_child(HSeparator.new())
	return box


func _pair(a: Control, b: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(a)
	row.add_child(b)
	return row


func _number(key: String, label: String, icon := "", min_value := -1.0e7, suffix := "", scrub := 1.0) -> NumberField:
	var f := NumberField.new(label, icon)
	f.min_value = min_value
	f.suffix = suffix
	f.scrub_step = scrub
	f.scrub_started.connect(_on_scrub_started)
	f.value_scrubbed.connect(_on_field_scrubbed.bind(key))
	f.value_committed.connect(_on_field_committed.bind(key))
	_fields[key] = f
	return f


func _paint_row(swatch: Button, hex: LineEdit, opacity_key: String, key: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	swatch.custom_minimum_size = Vector2(24, 24)
	swatch.focus_mode = FOCUS_NONE
	swatch.flat = true
	if swatch is ColorPickerButton:
		swatch.edit_alpha = false
		swatch.pressed.connect(_on_color_opened)
		swatch.color_changed.connect(_on_color_live.bind(key))
		swatch.popup_closed.connect(_on_color_closed.bind(key))
	row.add_child(swatch)
	hex.size_flags_horizontal = SIZE_EXPAND_FILL
	hex.custom_minimum_size = Vector2(0, 26)
	hex.select_all_on_focus = true
	hex.text_submitted.connect(func(_t): _on_hex_committed(hex, key); hex.release_focus())
	hex.focus_exited.connect(func(): _on_hex_committed(hex, key))
	row.add_child(hex)
	var opacity := _number(opacity_key, "", "opacity", 0.0, "%")
	opacity.max_value = 100.0
	opacity.custom_minimum_size = Vector2(70, 26)
	opacity.size_flags_horizontal = SIZE_SHRINK_END
	row.add_child(opacity)
	return row


func _build_page_section() -> void:
	_page_section = VBoxContainer.new()
	_page_section.add_theme_constant_override("separation", 0)
	add_child(_page_section)
	var box := _section(_page_section, "Background")
	_background_swatch = ColorPickerButton.new()
	_background_hex = LineEdit.new()
	_background_swatch.custom_minimum_size = Vector2(24, 24)
	_background_swatch.flat = true
	_background_swatch.focus_mode = FOCUS_NONE
	_background_swatch.pressed.connect(func(): _background_before = state.document.background)
	_background_swatch.color_changed.connect(func(c): state.document.set_background(c))
	_background_swatch.popup_closed.connect(func(): state.set_background(state.document.background, _background_before, true))
	_background_hex.size_flags_horizontal = SIZE_EXPAND_FILL
	_background_hex.select_all_on_focus = true
	_background_hex.text_submitted.connect(func(_t): _on_background_hex(); _background_hex.release_focus())
	_background_hex.focus_exited.connect(_on_background_hex)
	box.add_child(_pair(_background_swatch, _background_hex))


func _build_selection_section() -> void:
	_selection_section = VBoxContainer.new()
	_selection_section.add_theme_constant_override("separation", 0)
	add_child(_selection_section)

	_constraints = ConstraintsControls.new(state)
	var position_box := _section(_selection_section, "Position", _constraints.absolute_button)
	var align_row := HBoxContainer.new()
	align_row.add_theme_constant_override("separation", 0)
	var align_group := PanelContainer.new()
	align_group.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 0))
	align_group.add_child(align_row)
	for mode in ["left", "hcenter", "right", "top", "vcenter", "bottom"]:
		var b := ToolbarButton.new("align_" + mode, "%s (%s)" % [Commands.label("align_" + mode), Commands.shortcut_text("align_" + mode)], Vector2(30, 26))
		b.pressed.connect(func(): state.align_selection(mode))
		align_row.add_child(b)
		_align_buttons.append(b)
	position_box.add_child(align_group)
	position_box.add_child(_pair(_number("x", "X"), _number("y", "Y")))
	position_box.add_child(_constraints.row)
	var turn_row := HBoxContainer.new()
	turn_row.add_theme_constant_override("separation", 8)
	var rotation := _number("rotation", "", "rotation", -1.0e7, "°")
	rotation.tooltip_text = "Rotation"
	turn_row.add_child(rotation)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 2)
	buttons.size_flags_horizontal = SIZE_EXPAND_FILL
	for entry in [["rotate_90", "Rotate 90° right"], ["flip_horizontal", "Flip horizontal"], ["flip_vertical", "Flip vertical"]]:
		var button := ToolbarButton.new(entry[0], entry[1], Vector2(28, 28))
		button.pressed.connect(_on_turn_button.bind(entry[0]))
		buttons.add_child(button)
	turn_row.add_child(buttons)
	position_box.add_child(turn_row)

	_auto_layout = AutoLayoutControls.new(state)
	var layout_box := _section(_selection_section, "Layout", _auto_layout.header_button)
	var size_row := _pair(_number("width", "W", "", 0.0), _number("height", "H", "", 0.0))
	_ratio_button = ToolbarButton.new("unlink", "Constrain proportions", Vector2(26, 26))
	_ratio_button.pressed.connect(func():
		_keep_ratio = not _keep_ratio
		_ratio_button.icon_name = "link" if _keep_ratio else "unlink"
		_ratio_button.active = _keep_ratio)
	size_row.add_child(_ratio_button)
	layout_box.add_child(size_row)
	_auto_layout.attach(layout_box, size_row)
	_resize_row = _segmented("text_resize", [
		[DesignNode.RESIZE_AUTO_WIDTH, "auto_width", "Auto width"],
		[DesignNode.RESIZE_AUTO_HEIGHT, "auto_height", "Auto height"],
		[DesignNode.RESIZE_FIXED, "fixed_size", "Fixed size"],
	], "Resize text")
	layout_box.add_child(_resize_row)

	_visibility_button = ToolbarButton.new("eye", "Show/Hide selection", Vector2(24, 24))
	_visibility_button.pressed.connect(func(): state.toggle_visible_selected())
	var appearance_box := _section(_selection_section, "Appearance", _visibility_button)
	var opacity := _number("opacity", "", "opacity", 0.0, "%")
	opacity.max_value = 100.0
	_radius_field = _number("corner_radius", "", "radius", 0.0)
	_appearance_row = _pair(opacity, _radius_field)
	appearance_box.add_child(_appearance_row)
	# Polygons and stars: corner count, and for stars the inner radius ratio.
	var count := _number("point_count", "", "point_count", DesignNode.MIN_POINTS)
	count.max_value = DesignNode.MAX_POINTS
	count.decimals = 0
	count.tooltip_text = "Count"
	_ratio_field = _number("star_ratio", "", "star_ratio", DesignNode.MIN_STAR_RATIO * 100.0, "%", 0.5)
	_ratio_field.max_value = 100.0
	_ratio_field.decimals = 1
	_ratio_field.tooltip_text = "Ratio"
	_ratio_spacer = Control.new()
	_ratio_spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	_shape_row = _pair(count, _ratio_field)
	_shape_row.add_child(_ratio_spacer)
	appearance_box.add_child(_shape_row)
	_clip_check = CheckBox.new()
	_clip_check.text = "Clip content"
	_clip_check.focus_mode = FOCUS_NONE
	_clip_check.toggled.connect(_on_clip_toggled)
	# UI3 keeps Clip content with the frame's layout.
	layout_box.add_child(_clip_check)

	_build_typography_section()

	_fill_toggle = ToolbarButton.new("plus", "Add fill", Vector2(24, 24))
	_fill_toggle.pressed.connect(_on_paint_toggle.bind("fill"))
	_fill_section = _section(_selection_section, "Fill", _fill_toggle)
	_fill_swatch = PaintSwatch.new()
	_fill_hex = LineEdit.new()
	_fill_row = _paint_row(_fill_swatch, _fill_hex, "fill_opacity", "fill")
	_fill_image_label = Label.new()
	_fill_image_label.text = "Image"
	_fill_image_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_fill_image_label.mouse_filter = MOUSE_FILTER_STOP
	_fill_image_label.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_open_fill_popover())
	_fill_row.add_child(_fill_image_label)
	_fill_row.move_child(_fill_image_label, 1)
	_fill_section.add_child(_fill_row)
	_build_fill_popover()

	_stroke_toggle = ToolbarButton.new("plus", "Add stroke", Vector2(24, 24))
	_stroke_toggle.pressed.connect(_on_paint_toggle.bind("stroke"))
	var stroke_box := _section(_selection_section, "Stroke", _stroke_toggle)
	_stroke_section = stroke_box
	_stroke_rows = VBoxContainer.new()
	_stroke_rows.add_theme_constant_override("separation", 8)
	stroke_box.add_child(_stroke_rows)
	_stroke_swatch = ColorPickerButton.new()
	_stroke_hex = LineEdit.new()
	_stroke_rows.add_child(_paint_row(_stroke_swatch, _stroke_hex, "stroke_opacity", "stroke"))
	var weight := _number("stroke_width", "", "stroke_width", 0.0, "", 0.5)
	weight.tooltip_text = "Stroke weight"
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	_stroke_rows.add_child(_pair(weight, spacer))
	# Lines: start and end point caps, with a button to swap them.
	_start_cap = _cap_menu("start_cap", "Start point")
	_end_cap = _cap_menu("end_cap", "End point")
	var swap := ToolbarButton.new("swap", "Swap start and end points", Vector2(28, 28))
	swap.pressed.connect(_on_swap_caps)
	_caps_row = HBoxContainer.new()
	_caps_row.add_theme_constant_override("separation", 4)
	_caps_row.add_child(_start_cap)
	_caps_row.add_child(swap)
	_caps_row.add_child(_end_cap)
	_stroke_rows.add_child(_caps_row)

	effects_section = EffectsSection.new()
	_selection_section.add_child(effects_section)
	effects_section.setup(state)


func _cap_menu(key: String, tooltip: String) -> OptionButton:
	var menu := OptionButton.new()
	menu.tooltip_text = tooltip
	menu.focus_mode = FOCUS_NONE
	menu.fit_to_longest_item = false
	menu.size_flags_horizontal = SIZE_EXPAND_FILL
	menu.custom_minimum_size = Vector2(0, 28)
	menu.clip_text = true
	for cap in DesignNode.CAPS:
		menu.add_item(DesignNode.cap_label(cap))
		menu.set_item_metadata(menu.item_count - 1, cap)
	menu.item_selected.connect(_on_cap_selected.bind(menu, key))
	return menu


func _build_typography_section() -> void:
	_typography_box = _section(_selection_section, "Typography")
	_family_button = DropdownField.new("Font family")
	_family_button.pressed.connect(func(): _font_picker.open(_family_button, _family_button.text))
	_typography_box.add_child(_family_button)
	_font_picker = FontPicker.new()
	_font_picker.family_chosen.connect(func(f): _set_text_props({"font_family": f}, "Change font"))
	add_child(_font_picker)

	_style_button = DropdownField.new("Font style")
	_style_menu = PopupMenu.new()
	for italic in [false, true]:
		if italic:
			_style_menu.add_separator()
		for w in FontLibrary.WEIGHTS:
			_style_menu.add_item(FontLibrary.style_name(w[0], italic))
			_style_menu.set_item_metadata(_style_menu.item_count - 1, [w[0], italic])
	_style_menu.index_pressed.connect(func(i):
		var m: Array = _style_menu.get_item_metadata(i)
		_set_text_props({"font_weight": m[0], "font_italic": m[1]}, "Change font style"))
	_style_button.add_child(_style_menu)
	_style_button.pressed.connect(func():
		_style_menu.reset_size()
		_style_menu.popup(Rect2i(Vector2i(_style_button.get_screen_position() + Vector2(0, _style_button.size.y + 4)), Vector2i.ZERO)))
	var size_field := _number("font_size", "", "", 1.0)
	size_field.tooltip_text = "Font size"
	size_field.custom_minimum_size = Vector2(72, 28)
	size_field.size_flags_horizontal = SIZE_SHRINK_END
	var style_row := _pair(_style_button, size_field)
	_typography_box.add_child(style_row)

	_line_height_field = LineHeightField.new("", "line_height")
	_line_height_field.tooltip_text = "Line height"
	_line_height_field.scrub_step = 0.5
	_register_field(_line_height_field, "line_height")
	var spacing := _number("letter_spacing", "", "letter_spacing", -1000.0, "%", 0.1)
	spacing.tooltip_text = "Letter spacing"
	_typography_box.add_child(_pair(_line_height_field, spacing))

	var align_row := HBoxContainer.new()
	align_row.add_theme_constant_override("separation", 8)
	align_row.add_child(_segmented("text_align", [
		[DesignNode.ALIGN_LEFT, "align_left", "Align left"],
		[DesignNode.ALIGN_CENTER, "align_center", "Align center"],
		[DesignNode.ALIGN_RIGHT, "align_right", "Align right"],
		[DesignNode.ALIGN_JUSTIFY, "align_justify", "Justify"],
	], "Change text alignment"))
	align_row.add_child(_segmented("text_align_vertical", [
		[DesignNode.ALIGN_TOP, "align_top", "Align top"],
		[DesignNode.ALIGN_CENTER, "align_middle", "Align middle"],
		[DesignNode.ALIGN_BOTTOM, "align_bottom", "Align bottom"],
	], "Change vertical alignment"))
	_type_settings_button = ToolbarButton.new("type_settings", "Type settings", Vector2(28, 28))
	_type_settings_button.pressed.connect(_open_type_settings)
	align_row.add_child(_type_settings_button)
	_typography_box.add_child(align_row)
	_build_type_settings()


## The Type settings popover: decoration, letter case, list style and
## paragraph spacing and indent.
func _build_type_settings() -> void:
	_type_settings = PopupPanel.new()
	_type_settings.popup_hide.connect(func(): _type_settings_button.active = false)
	var margin := MarginContainer.new()
	_margins(margin, 12, 10, 12, 12)
	_type_settings.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(240, 0)
	margin.add_child(box)
	var title := Label.new()
	title.text = "Type settings"
	title.theme_type_variation = "SectionLabel"
	box.add_child(title)
	box.add_child(_setting_row("Decoration", _segmented("text_decoration", [
		[TextStyles.DECORATION_NONE, "minus", "None"],
		[TextStyles.DECORATION_UNDERLINE, "underline", "Underline"],
		[TextStyles.DECORATION_STRIKETHROUGH, "strikethrough", "Strikethrough"],
	], "Change decoration")))
	box.add_child(_setting_row("Case", _segmented("text_case", [
		[TextStyles.CASE_ORIGINAL, "minus", "As typed"],
		[TextStyles.CASE_UPPER, "txt:AA", "Uppercase"],
		[TextStyles.CASE_LOWER, "txt:aa", "Lowercase"],
		[TextStyles.CASE_TITLE, "txt:Aa", "Title case"],
	], "Change case")))
	box.add_child(_setting_row("List style", _segmented("list_type", [
		[TextStyles.LIST_NONE, "minus", "No list"],
		[TextStyles.LIST_BULLET, "list_bullet", "Bulleted list"],
		[TextStyles.LIST_NUMBER, "list_number", "Numbered list"],
	], "Change list style")))
	var spacing := _number("paragraph_spacing", "", "", 0.0)
	spacing.tooltip_text = "Paragraph spacing"
	box.add_child(_setting_row("Paragraph spacing", spacing))
	var indent := _number("paragraph_indent", "", "", 0.0)
	indent.tooltip_text = "Paragraph indent"
	box.add_child(_setting_row("Paragraph indent", indent))
	add_child(_type_settings)


func _setting_row(label: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = label
	l.theme_type_variation = "SecondaryLabel"
	l.custom_minimum_size = Vector2(110, 0)
	row.add_child(l)
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	control.custom_minimum_size.y = 28
	row.add_child(control)
	return row


func _open_type_settings() -> void:
	_refresh()
	_type_settings.reset_size()
	var pos := _type_settings_button.get_screen_position()
	var popup_size := _type_settings.get_contents_minimum_size()
	# Open to the left of the design panel, like the fill editor.
	pos.x = get_screen_position().x - popup_size.x - 8.0
	pos.y = clampf(pos.y - 40.0, 8.0, maxf(8.0, get_viewport_rect().size.y - popup_size.y - 16.0))
	_type_settings_button.active = true
	_type_settings.popup(Rect2i(Vector2i(pos), Vector2i.ZERO))


## A row of icon buttons for one text property, one button per value.
func _segmented(key: String, options: Array, action: String) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 2))
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	panel.add_child(row)
	_segments[key] = {}
	for option in options:
		var b := ToolbarButton.new(option[1], option[2], Vector2(24, 24))
		b.segment = true
		b.icon_size = 14
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.pressed.connect(_set_text_props.bind({key: option[0]}, action))
		row.add_child(b)
		_segments[key][option[0]] = b
	return panel


func _register_field(f: NumberField, key: String) -> void:
	f.scrub_started.connect(_on_scrub_started)
	f.value_scrubbed.connect(_on_field_scrubbed.bind(key))
	f.value_committed.connect(_on_field_committed.bind(key))
	_fields[key] = f


func _text_ids() -> Array:
	return state.get_selected_nodes().filter(func(n): return n.type == DesignNode.TYPE_TEXT and not n.locked).map(func(n): return n.id)


## The text session the panel acts on, if a text layer is being edited.
func _session() -> TextEditSession:
	var session := state.text_session
	if session and session.get_node() and state.selection == [session.node_id]:
		return session
	return null


## Sets properties on the selected text layers as one undo step. Character
## properties go to the edited characters while editing text; on whole
## layers they replace the ranges' own values.
func _set_text_props(props: Dictionary, action: String) -> void:
	var session := _session()
	var char_props := {}
	var layer_props := {}
	for key in props:
		if TextStyles.CHAR_KEYS.has(key) and session:
			char_props[key] = props[key]
		else:
			layer_props[key] = props[key]
	if not char_props.is_empty():
		session.apply_style(char_props)
	if layer_props.is_empty():
		return
	var ids := _text_ids()
	if ids.is_empty():
		return
	var before := state.snapshot(ids)
	var after := {}
	for id in before:
		after[id] = DesignNode.whole_text_style_data(before[id], layer_props)
	state.commit_props(action, before, after)


## Distinct values of a character key: over the edited characters while
## editing text, otherwise over every character of the selected text layers.
func _char_values(key: String) -> Array:
	var session := _session()
	if session:
		return session.style_values(key)
	var out := []
	for n in state.get_selected_nodes():
		if n.type != DesignNode.TYPE_TEXT:
			continue
		for v in n.text_style_values(key):
			if not out.any(func(o): return _same(o, v)):
				out.append(v)
	return out


static func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY:
		return a.size() == b.size() and range(a.size()).all(func(i): return TextStyles.same_value(a[i], b[i]))
	return TextStyles.same_value(a, b)


## Changes a character key with `fn` (old -> new value), keeping each
## range's own starting value. One undo step (merged for repeats when
## `merge` is set, as for keyboard steps).
func _map_text_style(key: String, fn: Callable, action: String, merge := false) -> void:
	var session := _session()
	if session:
		session.map_style(key, fn)
		return
	var ids := _text_ids()
	var before := state.snapshot(ids)
	var after := {}
	for id in before:
		var node := state.document.get_node_by_id(id)
		var d: Dictionary = before[id].duplicate()
		d.merge(node.map_style_props(0, node.text.length(), key, fn), true)
		after[id] = d
	state.commit_props(action, before, after, false, merge)


func toggle_bold() -> void:
	var weights := _char_values("font_weight")
	if not weights.is_empty():
		var bold := not weights.all(func(w): return int(w) >= 700)
		_set_text_props({"font_weight": 700 if bold else 400}, "Bold")


func toggle_italic() -> void:
	var italics := _char_values("font_italic")
	if not italics.is_empty():
		_set_text_props({"font_italic": not italics.all(func(i): return bool(i))}, "Italic")


## Turns a decoration (underline or strikethrough) on, or off when all the
## text already has it.
func toggle_decoration(decoration: String) -> void:
	var values := _char_values("text_decoration")
	if not values.is_empty():
		var on := values.all(func(v): return v == decoration)
		_set_text_props({"text_decoration": TextStyles.DECORATION_NONE if on else decoration}, "Change decoration")


## Turns a list style on for the edited paragraphs (or the layers), or off
## when they already have it.
func toggle_list(list: String) -> void:
	var values := _char_values("list_type")
	if not values.is_empty():
		var on := values.all(func(v): return v == list)
		_set_text_props({"list_type": TextStyles.LIST_NONE if on else list}, "Change list style")


## Grows or shrinks the font size of the selected text by `step`.
func step_font_size(step: float) -> void:
	if _char_values("font_size").is_empty():
		return
	_map_text_style("font_size", func(v): return maxf(1.0, float(v) + step), "Change font size", true)


# --- Refresh ----------------------------------------------------------------

func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	_updating = true
	var nodes := state.get_selected_nodes()
	_page_section.visible = nodes.is_empty()
	_selection_section.visible = not nodes.is_empty()
	component_section.refresh(nodes)
	if nodes.is_empty():
		_title.text = "Page"
		_background_swatch.color = state.document.background
		if not _background_hex.has_focus():
			_background_hex.text = _hex(state.document.background)
		_updating = false
		return

	var first: DesignNode = nodes[0]
	_title.text = ("Arrow" if first.is_arrow() else DesignNode.type_label(first.type)) if nodes.size() == 1 else "%d layers" % nodes.size()
	if nodes.size() == 1 and first.is_component():
		_title.text = "Component"
	elif nodes.size() == 1 and first.is_instance():
		_title.text = "Instance"
	var editable := nodes.any(func(n): return not n.locked)
	# Layers inside an instance take their place and size from the main.
	var placed := nodes.all(func(n): return state.document.is_inside_instance(n.id))
	for key in _fields:
		var f: NumberField = _fields[key]
		f.editable = editable and not (placed and key in ["x", "y", "width", "height", "rotation"])
		f.queue_redraw()

	var can_align := state.get_editable_ids().size() >= 2
	for b in _align_buttons:
		b.disabled = not can_align
		b.queue_redraw()
	var all_hidden := nodes.all(func(n): return not n.visible)
	_visibility_button.icon_name = "eye_off" if all_hidden else "eye"
	_visibility_button.queue_redraw()

	var bounds := state.get_selection_bounds(false)
	if nodes.size() == 1 and first.is_transformed():
		bounds = Rect2(first.get_origin(), first.size)
	var origin := _coordinate_origin()
	_fields["x"].set_value(bounds.position.x - origin.x)
	_fields["y"].set_value(bounds.position.y - origin.y)
	_fields["width"].set_value(bounds.size.x)
	_fields["height"].set_value(bounds.size.y)
	_set_field("rotation", nodes, func(n): return n.get_rotation_degrees())
	_set_field("opacity", nodes, func(n): return n.opacity * 100.0)
	_set_field("corner_radius", nodes, func(n): return n.corner_radius)
	_radius_field.visible = nodes.all(func(n): return n.type in [DesignNode.TYPE_RECT, DesignNode.TYPE_POLYGON, DesignNode.TYPE_STAR] or n.is_frame())
	var shapes_only := nodes.all(func(n): return n.type in [DesignNode.TYPE_POLYGON, DesignNode.TYPE_STAR])
	var stars_only := nodes.all(func(n): return n.type == DesignNode.TYPE_STAR)
	_shape_row.visible = shapes_only
	_ratio_field.visible = stars_only
	_ratio_spacer.visible = not stars_only
	if shapes_only:
		_set_field("point_count", nodes, func(n): return float(n.point_count))
		if stars_only:
			_set_field("star_ratio", nodes, func(n): return n.star_ratio * 100.0)
	var frames_only := nodes.all(func(n): return n.is_frame())
	_clip_check.visible = frames_only
	if frames_only:
		_clip_check.set_pressed_no_signal(nodes.all(func(n): return n.clip_content))

	_refresh_typography(nodes)
	_auto_layout.refresh(nodes)
	_constraints.refresh(nodes)

	var has_fill := nodes.any(func(n): return n.has_fill())
	var lines_only := nodes.all(func(n): return n.type == DesignNode.TYPE_LINE)
	# Groups have no paint of their own.
	var groups_only := nodes.all(func(n): return n.is_group())
	_set_section_visible(_fill_section, not lines_only and not groups_only)
	# Text has no stroke yet.
	var text_only := nodes.all(func(n): return n.type == DesignNode.TYPE_TEXT)
	_set_section_visible(_stroke_section, not groups_only and not text_only)
	_fill_row.visible = has_fill
	_fill_toggle.icon_name = "minus" if has_fill else "plus"
	_fill_toggle.tooltip_text = "Remove fill" if has_fill else "Add fill"
	_fill_toggle.queue_redraw()
	if has_fill:
		var filled: DesignNode = nodes.filter(func(n): return n.has_fill())[0]
		var c: Color = filled.fill
		var is_image := filled.has_image_fill()
		# Text colours come from its characters (the edited ones while
		# editing); shapes in the selection add their own.
		var colors := []
		for n in nodes:
			if n.type != DesignNode.TYPE_TEXT and n.has_fill():
				colors.append(n.fill)
		if nodes.any(func(n): return n.type == DesignNode.TYPE_TEXT):
			for v in _char_values("fill"):
				colors.append(DesignNode.parse_color(v, Color.BLACK))
		if not is_image and not colors.is_empty():
			c = colors[0]
		var same_color := colors.all(func(o: Color): return Color(o, 1.0).is_equal_approx(Color(colors[0], 1.0)))
		_fill_swatch.color = Color(c, 1.0)
		_fill_swatch.texture = state.document.get_image_thumbnail(filled.fill_image) if is_image else null
		_fill_hex.visible = not is_image
		_fill_image_label.visible = is_image
		if not _fill_hex.has_focus():
			_fill_hex.text = _hex(c) if same_color else "Mixed"
		_set_values("fill_opacity", colors.map(func(o: Color): return o.a * 100.0) if not colors.is_empty() else [c.a * 100.0])
	if _fill_popover.visible:
		if has_fill:
			_sync_fill_popover()
		else:
			_fill_popover.hide()

	# Text has no stroke yet.
	var has_stroke := nodes.any(func(n): return n.stroke.a > 0.0)
	_stroke_rows.visible = has_stroke
	_stroke_toggle.icon_name = "minus" if has_stroke else "plus"
	_stroke_toggle.tooltip_text = "Remove stroke" if has_stroke else "Add stroke"
	_stroke_toggle.queue_redraw()
	if has_stroke:
		var c: Color = nodes.filter(func(n): return n.stroke.a > 0.0)[0].stroke
		_stroke_swatch.color = Color(c, 1.0)
		if not _stroke_hex.has_focus():
			_stroke_hex.text = _hex(c)
		_set_field("stroke_opacity", nodes, func(n): return n.stroke.a * 100.0)
		_set_field("stroke_width", nodes, func(n): return n.stroke_width)
	_caps_row.visible = lines_only
	if lines_only:
		_set_cap_menu(_start_cap, nodes, "start_cap")
		_set_cap_menu(_end_cap, nodes, "end_cap")
	_updating = false


## Shows the shared cap, or no selection when the lines differ.
func _set_cap_menu(menu: OptionButton, nodes: Array, key: String) -> void:
	var cap: String = nodes[0].get(key)
	if nodes.any(func(n): return n.get(key) != cap):
		menu.select(-1)
		menu.text = "Mixed"
		return
	menu.select(DesignNode.CAPS.find(cap))
func _refresh_typography(nodes: Array) -> void:
	var texts := nodes.filter(func(n): return n.type == DesignNode.TYPE_TEXT)
	_set_section_visible(_typography_box, not texts.is_empty())
	_resize_row.visible = not texts.is_empty() and texts.size() == nodes.size()
	if texts.is_empty():
		return
	var first: DesignNode = texts[0]
	var families := _char_values("font_family")
	_family_button.text = str(families[0]) if families.size() == 1 else "Mixed"
	var weights := _char_values("font_weight")
	var italics := _char_values("font_italic")
	_style_button.text = FontLibrary.style_name(int(weights[0]), bool(italics[0])) if weights.size() == 1 and italics.size() == 1 else "Mixed"
	_set_values("font_size", _char_values("font_size"))
	_set_values("letter_spacing", _char_values("letter_spacing"))
	_set_values("paragraph_spacing", texts.map(func(n): return n.paragraph_spacing))
	_set_values("paragraph_indent", texts.map(func(n): return n.paragraph_indent))
	var layout := first.get_text_layout()
	var session := _session()
	_line_height_field.auto_px = layout.styles[layout.style_at_caret(session.caret)]["line_height"] if session else layout.line_height
	var heights := _char_values("line_height")
	if heights.size() == 1:
		_line_height_field.set_line_height(float(heights[0][0]), str(heights[0][1]))
	else:
		_line_height_field.set_mixed()
	for key in _segments:
		var values := _char_values(key) if TextStyles.CHAR_KEYS.has(key) else _distinct(texts.map(func(n): return n.get(key)))
		for option in _segments[key]:
			_segments[key][option].active = values.size() == 1 and option == values[0]


static func _distinct(values: Array) -> Array:
	var out := []
	for v in values:
		if not out.has(v):
			out.append(v)
	return out


## Shows one value in a number field, or Mixed.
func _set_values(key: String, values: Array) -> void:
	var f: NumberField = _fields[key]
	var distinct := []
	for v in values:
		if not distinct.any(func(o): return is_equal_approx(float(o), float(v))):
			distinct.append(v)
	if distinct.size() == 1:
		f.set_value(float(distinct[0]))
	else:
		f.set_mixed()


## Shows or hides a section made by _section() along with its separator.
func _set_section_visible(box: VBoxContainer, show: bool) -> void:
	var margin := box.get_parent()
	margin.visible = show
	margin.get_parent().get_child(margin.get_index() + 1).visible = show


## Document position that X and Y are measured from: the top-left corner of
## the frame that holds the whole selection, or the page origin.
func _coordinate_origin() -> Vector2:
	var frame: DesignNode = null
	for i in state.selection.size():
		var f := state.document.get_parent_frame(state.selection[i])
		if i == 0:
			frame = f
		elif f != frame:
			return Vector2.ZERO
	return frame.position if frame else Vector2.ZERO


func _on_clip_toggled(on: bool) -> void:
	if _updating:
		return
	var ids := state.get_selected_nodes().filter(func(n): return n.is_frame()).map(func(n): return n.id)
	state.set_props(ids, {"clip_content": on}, "Clip content")


func _set_field(key: String, nodes: Array, getter: Callable) -> void:
	var f: NumberField = _fields[key]
	var v: float = getter.call(nodes[0])
	for n in nodes:
		if not is_equal_approx(getter.call(n), v):
			f.set_mixed()
			return
	f.set_value(v)


static func _hex(c: Color) -> String:
	return c.to_html(false).to_upper()


# --- Editing ----------------------------------------------------------------

func _on_scrub_started() -> void:
	_scrub_before = state.snapshot_subtrees(state.get_editable_ids())


## Number fields that act on the edited characters while editing text.
const SESSION_FIELDS := ["font_size", "letter_spacing", "line_height", "fill_opacity"]


## Applies a character field to the text being edited. False when the
## field acts on layers instead.
func _session_field(value: float, key: String, kind: String) -> bool:
	var session := _session()
	if session == null or not SESSION_FIELDS.has(key):
		return false
	_scrub_before = {}
	match key:
		"line_height":
			session.apply_style({"line_height": value, "line_height_unit": _line_height_field.unit}, kind)
		"fill_opacity":
			session.map_style("fill", func(c): return Color(DesignNode.parse_color(c, Color.BLACK), clampf(value / 100.0, 0.0, 1.0)).to_html(true), kind)
		_:
			session.apply_style({key: value}, kind)
	return true


func _on_field_scrubbed(value: float, key: String) -> void:
	if _session_field(value, key, "scrub"):
		return
	if _scrub_before.is_empty():
		return
	var after := _compute(key, value, _scrub_before)
	for id in after:
		state.document.set_node_props(id, after[id])


func _on_field_committed(value: float, key: String) -> void:
	if _updating:
		return
	if _session_field(value, key, "style"):
		_queue_refresh()
		return
	var label := "Change " + key.replace("_", " ")
	if not _scrub_before.is_empty():
		var before := _scrub_before
		_scrub_before = {}
		var after := _compute(key, value, before)
		for id in after:
			state.document.set_node_props(id, after[id])
		state.commit_props(label, before, after, true)
	else:
		var before := state.snapshot_subtrees(state.get_editable_ids())
		state.commit_props(label, before, _compute(key, value, before))
	_queue_refresh()


## The full after-state for `key` set to `value`, starting from `before`
## (the selected layers and their descendants).
func _compute(key: String, value: float, before: Dictionary) -> Dictionary:
	var roots := before.keys().filter(func(id): return state.is_selected(id))
	if key == "rotation":
		return _compute_rotation(before, roots, value)
	if roots.size() == 1 and key in ["x", "y", "width", "height"]:
		var id: String = roots[0]
		var node := DesignNode.from_dict(before[id])
		if node and node.is_transformed():
			var own := _compute_own_box(before[id], node, key, value + (_coordinate_origin().x if key == "x" else _coordinate_origin().y if key == "y" else 0.0))
			return AppState.transform_subtrees(before, {id: own})
	var bounds := AppState.snapshot_bounds(before, roots)
	var target := bounds
	var origin := _coordinate_origin()
	match key:
		"x":
			target.position.x = value + origin.x
		"y":
			target.position.y = value + origin.y
		"width":
			target.size.x = maxf(value, 0.0)
			if _keep_ratio and bounds.size.x > 0.0:
				target.size.y = bounds.size.y * target.size.x / bounds.size.x
		"height":
			target.size.y = maxf(value, 0.0)
			if _keep_ratio and bounds.size.y > 0.0:
				target.size.x = bounds.size.x * target.size.y / bounds.size.y
	if key in ["x", "y", "width", "height"]:
		return AppState.resize_subtrees(before, roots, bounds, target)
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		if not roots.has(id):
			after[id] = d
			continue
		match key:
			"opacity":
				d["opacity"] = value / 100.0
			"corner_radius", "stroke_width":
				d[key] = value
			"point_count":
				d[key] = clampi(roundi(value), DesignNode.MIN_POINTS, DesignNode.MAX_POINTS)
			"star_ratio":
				d[key] = clampf(value / 100.0, DesignNode.MIN_STAR_RATIO, 1.0)
			"font_size", "letter_spacing":
				if d.get("type") == DesignNode.TYPE_TEXT:
					d = DesignNode.whole_text_style_data(d, {key: value})
			"paragraph_spacing", "paragraph_indent":
				if d.get("type") == DesignNode.TYPE_TEXT:
					d[key] = maxf(value, 0.0)
			"line_height":
				if d.get("type") == DesignNode.TYPE_TEXT:
					d = DesignNode.whole_text_style_data(d, {"line_height": value, "line_height_unit": _line_height_field.unit})
			"fill_opacity" when d.get("type") == DesignNode.TYPE_TEXT:
				d.merge(_map_data(d, "fill", func(c): return Color(DesignNode.parse_color(c, Color.BLACK), clampf(value / 100.0, 0.0, 1.0)).to_html(true)), true)
			"fill_opacity", "stroke_opacity":
				var paint := "fill" if key == "fill_opacity" else "stroke"
				var c := DesignNode.parse_color(d[paint], Color.BLACK)
				if c.a > 0.0 or (paint == "fill" and str(d.get("fill_image", "")) != ""):
					c.a = clampf(value / 100.0, 0.0, 1.0)
					d[paint] = c.to_html(true)
		after[id] = d
	return after


## map_style_props() over the whole text of a text layer's snapshot.
static func _map_data(d: Dictionary, key: String, fn: Callable) -> Dictionary:
	var node := DesignNode.from_dict(d)
	return node.map_style_props(0, node.text.length(), key, fn)


func _line_ids() -> Array:
	return state.get_selected_nodes().filter(func(n): return not n.locked and n.type == DesignNode.TYPE_LINE).map(func(n): return n.id)


func _on_cap_selected(index: int, menu: OptionButton, key: String) -> void:
	if _updating or index < 0:
		return
	var label := "Change start point" if key == "start_cap" else "Change end point"
	state.set_props(_line_ids(), {key: menu.get_item_metadata(index)}, label)


func _on_swap_caps() -> void:
	var before := state.snapshot(_line_ids())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		d["start_cap"] = before[id]["end_cap"]
		d["end_cap"] = before[id]["start_cap"]
		after[id] = d
	state.commit_props("Swap start and end points", before, after)
## Sets each selected layer's angle, turning it about its own centre together
## with its descendants.
func _compute_rotation(before: Dictionary, roots: Array, value: float) -> Dictionary:
	var after := before.duplicate(true)
	for root in roots:
		var node := DesignNode.from_dict(before[root])
		var delta := DesignNode.normalize_degrees(value - node.get_rotation_degrees())
		var subtree := {root: before[root]}
		for id in before:
			if _is_inside(before, id, root):
				subtree[id] = before[id]
		after.merge(AppState.rotate_snapshot(subtree, node.get_bounds().get_center(), delta), true)
	return after


static func _is_inside(snap: Dictionary, id: String, ancestor: String) -> bool:
	var parent := str(snap[id].get("parent_id", ""))
	while parent != "" and snap.has(parent):
		if parent == ancestor:
			return true
		parent = str(snap[parent].get("parent_id", ""))
	return false


## X/Y/W/H for one rotated layer: X/Y move its turned top-left corner, W/H
## resize its own box while that corner stays put.
func _compute_own_box(data: Dictionary, node: DesignNode, key: String, value: float) -> Dictionary:
	var d := data.duplicate()
	var origin := node.get_origin()
	match key:
		"x", "y":
			var shift := Vector2(value - origin.x, 0.0) if key == "x" else Vector2(0.0, value - origin.y)
			d["x"] = node.position.x + shift.x
			d["y"] = node.position.y + shift.y
		"width", "height":
			var new_size := node.size
			if key == "width":
				new_size.x = maxf(value, 0.0)
				if _keep_ratio and node.size.x > 0.0:
					new_size.y = node.size.y * new_size.x / node.size.x
			else:
				new_size.y = maxf(value, 0.0)
				if _keep_ratio and node.size.y > 0.0:
					new_size.x = node.size.x * new_size.y / node.size.y
			var center := node.get_transform() * (node.position + new_size * 0.5)
			d["x"] = center.x - new_size.x * 0.5
			d["y"] = center.y - new_size.y * 0.5
			d["width"] = new_size.x
			d["height"] = new_size.y
	return d


func _on_turn_button(command: String) -> void:
	match command:
		"rotate_90":
			state.rotate_selected(-90.0, "Rotate 90° right")
		"flip_horizontal":
			state.flip_selected(true)
		"flip_vertical":
			state.flip_selected(false)


func _on_paint_toggle(key: String) -> void:
	var nodes := state.get_selected_nodes().filter(func(n): return not n.locked)
	if nodes.is_empty():
		return
	var has_paint := nodes.any(func(n): return n.has_fill() if key == "fill" else n.stroke.a > 0.0)
	var ids := nodes.map(func(n): return n.id)
	var props := {}
	if has_paint:
		props = {key: Color(0, 0, 0, 0).to_html(true)}
		if key == "fill":
			props["fill_image"] = ""
	else:
		var color := DesignNode.DEFAULT_FILL if key == "fill" else Color.BLACK
		if key == "fill" and nodes.all(func(n): return n.type == DesignNode.TYPE_TEXT):
			color = DesignNode.DEFAULT_TEXT_COLOR
		props = {key: color.to_html(true)}
	# Text loses the colours of its ranges along with its fill.
	var before := state.snapshot(ids)
	var after := {}
	for id in before:
		after[id] = DesignNode.whole_text_style_data(before[id], props) if key == "fill" else _merged(before[id], props)
	state.commit_props(("Remove " if has_paint else "Add ") + key, before, after)


static func _merged(d: Dictionary, props: Dictionary) -> Dictionary:
	var out := d.duplicate()
	out.merge(props, true)
	return out


func _on_color_opened() -> void:
	_color_before = {} if _session() else state.snapshot(state.get_editable_ids())


## Colour `color` keeping the opacity of `old` (html), as a fill value.
static func _recolor(old: Variant, color: Color) -> String:
	var c := DesignNode.parse_color(old, Color.BLACK)
	return Color(color, c.a if c.a > 0.0 else 1.0).to_html(true)


func _on_color_live(color: Color, key: String) -> void:
	if key == "fill" and _session():
		_session().map_style("fill", _recolor.bind(color), "scrub")
		return
	for id in _color_before:
		var d: Dictionary = _color_before[id]
		if key == "fill" and d.get("type") == DesignNode.TYPE_TEXT:
			# Every range takes the colour, keeping its own opacity.
			state.document.set_node_props(id, _map_data(d, "fill", _recolor.bind(color)))
			continue
		state.document.set_node_props(id, {key: _recolor(d[key], color)})


func _on_color_closed(key: String) -> void:
	if _color_before.is_empty():
		return
	var before := _color_before
	_color_before = {}
	state.commit_props("Change " + key, before, state.snapshot(before.keys()), true)


func _on_hex_committed(hex: LineEdit, key: String) -> void:
	if _updating:
		return
	var text := hex.text.strip_edges().trim_prefix("#")
	if not Color.html_is_valid(text):
		_queue_refresh()
		return
	var picked := Color.html(text)
	if key == "fill" and _session():
		_session().map_style("fill", _recolor.bind(picked))
		_queue_refresh()
		return
	var before := state.snapshot(state.get_editable_ids())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		if key == "fill" and d.get("type") == DesignNode.TYPE_TEXT:
			d.merge(_map_data(d, "fill", _recolor.bind(picked)), true)
		else:
			d[key] = _recolor(d[key], picked)
		after[id] = d
	state.commit_props("Change " + key, before, after)
	_queue_refresh()


func _on_background_hex() -> void:
	if _updating:
		return
	var text := _background_hex.text.strip_edges().trim_prefix("#")
	if Color.html_is_valid(text):
		state.set_background(Color.html(text), state.document.background)
	_queue_refresh()


# --- Fill popover -----------------------------------------------------------

func _build_fill_popover() -> void:
	_fill_popover = PaintPopover.new()
	add_child(_fill_popover)
	_fill_swatch.pressed.connect(_open_fill_popover)
	_fill_popover.color_changed.connect(_on_color_live.bind("fill"))
	_fill_popover.popup_hide.connect(_on_color_closed.bind("fill"))
	_fill_popover.type_selected.connect(_on_fill_type_selected)
	_fill_popover.mode_selected.connect(_on_image_mode_selected)
	_fill_popover.tile_scale_committed.connect(func(percent):
		state.set_props(state.get_editable_ids(), {"image_scale": percent / 100.0}, "Change tile scale"))
	_fill_popover.rotate_requested.connect(_on_image_rotate)
	_fill_popover.choose_requested.connect(_choose_fill_image)
	_fill_popover.crop_requested.connect(func():
		var ids := _image_fill_ids()
		if ids.size() == 1:
			_fill_popover.hide()
			crop_requested.emit(ids[0]))


func _open_fill_popover() -> void:
	if state.get_editable_ids().is_empty():
		return
	_on_color_opened()
	_sync_fill_popover()
	_fill_popover.reset_size()
	var pos := _fill_swatch.get_screen_position()
	var popup_size := _fill_popover.get_contents_minimum_size()
	# Open to the left of the design panel, like a floating inspector.
	pos.x -= popup_size.x + 24.0
	pos.y = clampf(pos.y - 40.0, 8.0, maxf(8.0, get_viewport_rect().size.y - popup_size.y - 16.0))
	_fill_popover.popup(Rect2i(Vector2i(pos), Vector2i.ZERO))


func _sync_fill_popover() -> void:
	var nodes := state.get_selected_nodes().filter(func(n): return n.has_fill())
	if nodes.is_empty():
		_fill_popover.show_solid(DesignNode.DEFAULT_FILL)
		return
	var first: DesignNode = nodes[0]
	if not first.has_image_fill() and _fill_popover.visible and _fill_popover.get_kind() == PaintPopover.KIND_IMAGE:
		# The Image tab was picked but no image chosen yet: stay on it.
		_fill_popover.show_image(null, ImagePaint.MODE_FILL, 1.0)
	elif first.has_image_fill():
		var mixed := nodes.any(func(n): return n.image_mode != first.image_mode)
		_fill_popover.show_image(state.document.get_image_thumbnail(first.fill_image), first.image_mode, first.image_scale, mixed)
	else:
		_fill_popover.show_solid(Color(_fill_swatch.color, first.fill.a))


func _image_fill_ids() -> Array:
	return state.get_selected_nodes().filter(func(n): return not n.locked and n.has_image_fill()).map(func(n): return n.id)


func _on_fill_type_selected(kind: String) -> void:
	var ids := state.get_editable_ids()
	if kind == PaintPopover.KIND_SOLID:
		_commit_fill_popover_edits()
		state.set_props(_image_fill_ids(), {"fill_image": ""}, "Change fill to solid")
		_on_color_opened()
		_sync_fill_popover()
	elif _image_fill_ids().is_empty():
		# No image yet: show the empty image page and ask for one.
		_fill_popover.show_image(null, ImagePaint.MODE_FILL, 1.0)
		if not ids.is_empty():
			_choose_fill_image()


func _choose_fill_image() -> void:
	if not image_chooser.is_valid():
		return
	var ids := state.get_editable_ids()
	image_chooser.call(func(entries: Array):
		if entries.is_empty():
			return
		_commit_fill_popover_edits()
		state.set_image_fill(ids, entries[0]["hash"])
		_on_color_opened()
		if _fill_popover.visible:
			_sync_fill_popover())


## Image fills switch scale mode; going to crop keeps what is visible now.
func _on_image_mode_selected(mode: String) -> void:
	var before := state.snapshot(_image_fill_ids())
	var after := {}
	for id in before:
		var node := state.document.get_node_by_id(id)
		var d: Dictionary = before[id].duplicate()
		d["image_mode"] = mode
		if mode == ImagePaint.MODE_CROP and node.image_mode != ImagePaint.MODE_CROP:
			var shown := ImagePaint.image_rect(node.get_rect(), state.document.get_image_size(node.fill_image), node.image_mode, node.image_rotation, node.image_scale, node.image_crop)
			var crop := ImagePaint.crop_for(node.get_rect(), shown)
			d["image_crop"] = [crop.position.x, crop.position.y, crop.size.x, crop.size.y]
		after[id] = d
	_commit_fill_popover_edits()
	state.commit_props("Change image mode", before, after)
	_on_color_opened()


func _on_image_rotate() -> void:
	var before := state.snapshot(_image_fill_ids())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		d["image_rotation"] = posmod(int(d["image_rotation"]) + 90, 360)
		if d["image_mode"] == ImagePaint.MODE_CROP:
			# Restart the crop from a centred fill of the rotated image.
			var node := state.document.get_node_by_id(id)
			var shown := ImagePaint.image_rect(node.get_rect(), state.document.get_image_size(node.fill_image), ImagePaint.MODE_FILL, d["image_rotation"], 1.0, Rect2())
			var crop := ImagePaint.crop_for(node.get_rect(), shown)
			d["image_crop"] = [crop.position.x, crop.position.y, crop.size.x, crop.size.y]
		after[id] = d
	_commit_fill_popover_edits()
	state.commit_props("Rotate image", before, after)
	_on_color_opened()


## Records colour picked so far as its own undo step, so a following
## discrete edit in the popover does not swallow it.
func _commit_fill_popover_edits() -> void:
	_on_color_closed("fill")
