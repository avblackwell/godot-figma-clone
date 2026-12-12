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
## Fill and Stroke are PaintSections; their swatches open the one
## PaintPicker this panel owns (solid, gradient and image paints), and the
## canvas shows the open gradient's handles through AppState.paint_focus.
##
## Typography and the fill colour of text follow the characters they act on:
## while a text layer is edited on the canvas they show and change the
## selected characters (or what the caret will type next); otherwise they act
## on whole layers, and a property whose characters differ shows as Mixed.

## Asks the canvas to start cropping a layer's image fill.
signal crop_requested(id: String)
## The component section asked to show the selected instance's main component.
signal go_to_main_requested

var state: AppState
var component_section: ComponentSection
var component_props_section: ComponentPropsSection
## Opens a file picker and calls its argument with the chosen image entries
## (see AppState.import_image_file). Set by the window.
var image_chooser: Callable
var effects_section: EffectsSection
var layout_grid_section: LayoutGridSection
var _title: Label
## Selection actions next to the title: the boolean operation button (shows
## the last one used, or the selected boolean group's) and its menu.
var _boolean_box: HBoxContainer
var _boolean_button: ToolbarButton
var _boolean_menu: PopupMenu
var _last_boolean := PathBoolean.OP_UNION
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
var _turn_row: HBoxContainer
var _appearance_box: VBoxContainer
## Mask settings, shown when every selected layer is a mask.
var _mask_row: HBoxContainer
var _mask_type: OptionButton
var _auto_layout: AutoLayoutControls
var _constraints: ConstraintsControls
var _fill_section: PaintSection
var _stroke_section: PaintSection
var _picker: PaintPicker
var _picker_merge := false
## Text layers before a whole-layer text colour scrub (see _on_char_edited).
var _char_before := {}
var _blend_button: ToolbarButton
var _blend_menu: BlendMenu
var _blend_before := {}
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
var _background_before := Color()
## The Export section at the bottom of the panel (always shown).
var export_section: ExportSection
## The Scale tool's fields (shown while the Scale tool is in use).
var scale_section: ScaleSection
var _scale_box: Control
## Every colour in the selection, editable in one place.
var selection_colors: SelectionColorsSection
var _selection_colors_box: Control
## Variables and styles shown when nothing is selected.
var local_styles: LocalStylesSection
var variables_window: VariablesWindow
## The list for picking a style or variable, and the style editor popover.
var library_picker: LibraryPicker
var style_editor: StyleEditor
var _page_modes: VariableModesControl
var _page_modes_box: VBoxContainer
var _layer_modes: VariableModesControl
var _text_style_button: ToolbarButton
var _text_variable_button: ToolbarButton
var _text_style_row: HBoxContainer
var _text_style_name: Button
## Typography controls a text style replaces.
var _text_style_fields: Array = []
## The common text style of the selected text layers, or "".
var _text_style_id := ""
## What a pick in library_picker applies to (see _open_library()).
var _pick_context := {}
## NumberField -> layer keys a variable bound through it sets.
var _var_fields := {}


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)

	var title_row := MarginContainer.new()
	_margins(title_row, 16, 10, 16, 2)
	var title_box := HBoxContainer.new()
	title_box.add_theme_constant_override("separation", 0)
	title_row.add_child(title_box)
	_title = Label.new()
	_title.text = ""
	_title.theme_type_variation = "SectionLabel"
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	title_box.add_child(_title)
	title_box.add_child(_build_boolean_actions())
	add_child(title_row)

	component_section = ComponentSection.new()
	add_child(component_section)
	component_section.setup(state)
	component_section.go_to_main_requested.connect(func(): go_to_main_requested.emit())
	library_picker = LibraryPicker.new(state)
	library_picker.picked.connect(_on_library_picked)
	library_picker.detach_requested.connect(_on_library_detach)
	library_picker.create_requested.connect(_on_library_create)
	add_child(library_picker)
	style_editor = StyleEditor.new(state)
	add_child(style_editor)
	variables_window = VariablesWindow.new(state)
	add_child(variables_window)
	component_props_section = ComponentPropsSection.new()
	add_child(component_props_section)
	component_props_section.setup(state)
	_build_page_section()
	_build_selection_section()
	export_section = ExportSection.new()
	add_child(export_section)
	export_section.setup(state)

	state.selection_changed.connect(_queue_refresh)
	state.tool_changed.connect(func(_t): _queue_refresh())
	state.document.changed.connect(_queue_refresh)
	state.paint_focus_changed.connect(_on_paint_focus_changed)
	state.text_edit_changed.connect(_queue_refresh)
	state.document.library_changed.connect(_queue_refresh)
	_bind_fields()
	_refresh()


# --- Building ---------------------------------------------------------------

func _build_boolean_actions() -> Control:
	_boolean_box = HBoxContainer.new()
	_boolean_box.add_theme_constant_override("separation", 0)
	_boolean_button = ToolbarButton.new("boolean_union", "", Vector2(28, 28))
	_boolean_button.pressed.connect(func(): _apply_boolean(_shown_boolean()))
	_boolean_box.add_child(_boolean_button)
	var more := ToolbarButton.new("chevron_down", "Boolean operations", Vector2(16, 28))
	more.icon_size = 12
	_boolean_box.add_child(more)
	_boolean_menu = PopupMenu.new()
	for op in PathBoolean.OPS:
		var command: String = "boolean_" + op
		_boolean_menu.add_radio_check_item(PathBoolean.op_label(op), -1, Commands.accel(command))
		_boolean_menu.set_item_metadata(_boolean_menu.item_count - 1, op)
	_boolean_menu.add_separator()
	_boolean_menu.add_item(Commands.label("flatten"), -1, Commands.accel("flatten"))
	_boolean_menu.set_item_metadata(_boolean_menu.item_count - 1, "flatten")
	_boolean_menu.index_pressed.connect(func(i):
		var choice := str(_boolean_menu.get_item_metadata(i))
		if choice == "flatten":
			state.flatten_selected()
		else:
			_apply_boolean(choice))
	more.add_child(_boolean_menu)
	more.pressed.connect(func():
		var current := state.selected_boolean_op()
		for i in _boolean_menu.item_count:
			if _boolean_menu.is_item_radio_checkable(i):
				_boolean_menu.set_item_checked(i, _boolean_menu.get_item_metadata(i) == current)
		_boolean_menu.reset_size()
		var pos := _boolean_button.get_screen_position() + Vector2(0, _boolean_button.size.y + 4)
		_boolean_menu.popup(Rect2i(Vector2i(pos), Vector2i.ZERO)))
	return _boolean_box


func _apply_boolean(op: String) -> void:
	_last_boolean = op
	state.boolean_selected(op)
	_queue_refresh()


## The operation the boolean button applies: the selected boolean group's,
## else the last one used.
func _shown_boolean() -> String:
	var current := state.selected_boolean_op()
	return current if current != "" else _last_boolean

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
	_page_modes = VariableModesControl.new(state, true)
	_page_modes_box = _section(_page_section, "Variable modes", _page_modes.header_button)
	_page_modes_box.add_child(_page_modes)
	local_styles = LocalStylesSection.new()
	_page_section.add_child(local_styles)
	local_styles.setup(state)
	local_styles.variables_requested.connect(open_variables)
	local_styles.edit_requested.connect(func(id, anchor): style_editor.open(id, anchor))


func _build_selection_section() -> void:
	_selection_section = VBoxContainer.new()
	_selection_section.add_theme_constant_override("separation", 0)
	add_child(_selection_section)

	# The Scale tool's section comes first while that tool is in use.
	scale_section = ScaleSection.new(state)
	_scale_box = _wrap_section(scale_section)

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
	_turn_row = turn_row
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
	_blend_button = ToolbarButton.new("blend", "Blend mode", Vector2(24, 24))
	_blend_button.soft_active = true
	_blend_button.pressed.connect(_open_blend_menu)
	_blend_menu = BlendMenu.new(true)
	_blend_menu.blend_previewed.connect(_preview_blend)
	_blend_menu.preview_ended.connect(_end_blend_preview)
	_blend_menu.blend_chosen.connect(_choose_blend)
	add_child(_blend_menu)
	var appearance_buttons := HBoxContainer.new()
	appearance_buttons.add_theme_constant_override("separation", 0)
	_layer_modes = VariableModesControl.new(state, false)
	appearance_buttons.add_child(_layer_modes.header_button)
	appearance_buttons.add_child(_blend_button)
	appearance_buttons.add_child(_visibility_button)
	var appearance_box := _section(_selection_section, "Appearance", appearance_buttons)
	_appearance_box = appearance_box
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
	appearance_box.add_child(_layer_modes)
	_build_mask_row(appearance_box)
	_clip_check = CheckBox.new()
	_clip_check.text = "Clip content"
	_clip_check.focus_mode = FOCUS_NONE
	_clip_check.toggled.connect(_on_clip_toggled)
	# UI3 keeps Clip content with the frame's layout.
	layout_box.add_child(_clip_check)

	_build_typography_section()

	_fill_section = _paint_section("fills", "Fill")
	_stroke_section = _paint_section("strokes", "Stroke")
	selection_colors = SelectionColorsSection.new(state)
	_selection_colors_box = _wrap_section(selection_colors)
	_picker = PaintPicker.new()
	_picker.paint_changed.connect(_on_picker_paint)
	_picker.stop_focused.connect(_on_picker_stop)
	_picker.image_mode_selected.connect(_on_image_mode_selected)
	_picker.image_rotate_requested.connect(_on_image_rotate)
	_picker.image_scale_committed.connect(_on_image_scale)
	_picker.image_choose_requested.connect(_choose_fill_image)
	_picker.image_crop_requested.connect(_on_crop_requested)
	_picker.adjust_started.connect(func(): _picker_merge = false)
	_picker.visibility_changed.connect(func():
		if not _picker.visible:
			state.set_paint_focus({}))
	add_child(_picker)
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
	_stroke_section.add_child(_caps_row)

	effects_section = EffectsSection.new()
	_selection_section.add_child(effects_section)
	effects_section.setup(state)
	effects_section.style_requested.connect(func(anchor): _open_style_picker("effect_style_id", anchor))
	effects_section.style_edit_requested.connect(func(id, anchor): style_editor.open(id, anchor))
	layout_grid_section = LayoutGridSection.new()
	_selection_section.add_child(layout_grid_section)
	layout_grid_section.setup(state)
	layout_grid_section.style_requested.connect(func(anchor): _open_style_picker("grid_style_id", anchor))
	layout_grid_section.style_edit_requested.connect(func(id, anchor): style_editor.open(id, anchor))


## `section` in the selection part of the panel, in a margin with a
## separator under it like the sections made by _section(). Returns the
## margin, which shows and hides the whole thing.
func _wrap_section(section: Control) -> Control:
	var margin := MarginContainer.new()
	_margins(margin, 16, 8, 12, 10)
	margin.add_child(section)
	_selection_section.add_child(margin)
	var sep := HSeparator.new()
	_selection_section.add_child(sep)
	margin.visibility_changed.connect(func(): sep.visible = margin.visible)
	return margin


## A Fill or Stroke section, in a margin with a separator under it like the
## sections made by _section().
func _paint_section(key: String, title: String) -> PaintSection:
	var section := PaintSection.new(state, key, title)
	var margin := MarginContainer.new()
	_margins(margin, 16, 8, 12, 10)
	margin.add_child(section)
	_selection_section.add_child(margin)
	_selection_section.add_child(HSeparator.new())
	section.picker_requested.connect(_open_picker)
	section.char_edited.connect(_on_char_edited)
	section.style_requested.connect(func(sec, anchor): _open_style_picker(sec.style_key(), anchor))
	section.style_edit_requested.connect(func(id, anchor): style_editor.open(id, anchor))
	section.paint_variable_requested.connect(_open_paint_variable)
	return section


## Changes the colour of text characters with fn (Color -> Color): the
## edited characters while editing text, otherwise every character of the
## selected text layers, keeping each range's own value as its start.
## Picker drags merge into one step.
func _on_char_edited(fn: Callable, kind: String, merge: bool) -> void:
	var map := func(c): return fn.call(DesignNode.parse_color(c, Color.BLACK)).to_html(true)
	var session := _session()
	if session:
		session.map_style("fill", map, "scrub" if merge else kind)
		_queue_refresh()
		return
	if _char_before.is_empty():
		var ids := state.get_selected_nodes().filter(func(n): return not n.locked and n.type == DesignNode.TYPE_TEXT).map(func(n): return n.id)
		_char_before = state.snapshot(ids)
	for id in _char_before:
		state.document.set_node_props(id, _map_data(_char_before[id], "fill", map))
	if kind == "scrub":
		return
	var before := _char_before
	_char_before = {}
	state.commit_props("Change fill", before, state.snapshot(before.keys()), true, merge)


## A row with the mask type menu and a button that releases the mask.
func _build_mask_row(box: VBoxContainer) -> void:
	_mask_row = HBoxContainer.new()
	_mask_row.add_theme_constant_override("separation", 6)
	var icon := ToolbarButton.new("mask", "Mask", Vector2(24, 26))
	icon.disabled = true
	_mask_row.add_child(icon)
	_mask_type = OptionButton.new()
	_mask_type.focus_mode = FOCUS_NONE
	_mask_type.size_flags_horizontal = SIZE_EXPAND_FILL
	_mask_type.tooltip_text = "Mask type"
	for entry in [[DesignNode.MASK_ALPHA, "Alpha mask"], [DesignNode.MASK_VECTOR, "Vector mask"], [DesignNode.MASK_LUMINANCE, "Luminance mask"]]:
		_mask_type.add_item(entry[1])
		_mask_type.set_item_metadata(_mask_type.item_count - 1, entry[0])
	_mask_type.item_selected.connect(func(i):
		if _updating:
			return
		state.set_props(state.selection.duplicate(), {"mask_type": _mask_type.get_item_metadata(i)}, "Change mask type"))
	_mask_row.add_child(_mask_type)
	var release := ToolbarButton.new("close", Commands.label("release_mask"), Vector2(26, 26))
	release.pressed.connect(func(): state.release_mask())
	_mask_row.add_child(release)
	box.add_child(_mask_row)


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
	var type_buttons := HBoxContainer.new()
	type_buttons.add_theme_constant_override("separation", 0)
	_text_variable_button = ToolbarButton.new("variable", "Apply variable to text content", Vector2(24, 24))
	_text_variable_button.pressed.connect(func():
		_open_field_library(["text"], _text_variable_button.get_global_rect().position))
	type_buttons.add_child(_text_variable_button)
	_text_style_button = ToolbarButton.new("styles", "Text styles", Vector2(24, 24))
	_text_style_button.pressed.connect(func(): _open_style_picker("text_style_id", _typography_box.get_global_rect().position))
	type_buttons.add_child(_text_style_button)
	_typography_box = _section(_selection_section, "Typography", type_buttons)
	_build_text_style_row()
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
	_text_style_fields = [_family_button, style_row]

	_line_height_field = LineHeightField.new("", "line_height")
	_line_height_field.tooltip_text = "Line height"
	_line_height_field.scrub_step = 0.5
	_register_field(_line_height_field, "line_height")
	var spacing := _number("letter_spacing", "", "letter_spacing", -1000.0, "%", 0.1)
	spacing.tooltip_text = "Letter spacing"
	var metrics_row := _pair(_line_height_field, spacing)
	_typography_box.add_child(metrics_row)
	_text_style_fields.append(metrics_row)

	var align_row := HBoxContainer.new()
	align_row.add_theme_constant_override("separation", 6)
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
	_type_settings_button.size_flags_vertical = SIZE_SHRINK_CENTER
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
	_margins(margin, 8, 4, 4, 8)
	_type_settings.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(240, 0)
	margin.add_child(box)
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "Type settings"
	title.theme_type_variation = "SectionLabel"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	var close := ToolbarButton.new("close", "Close", Vector2(24, 24))
	close.pressed.connect(_type_settings.hide)
	header.add_child(close)
	box.add_child(header)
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
		var b := ToolbarButton.new(option[1], option[2], Vector2(20, 24))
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
	_boolean_box.visible = state.can_boolean()
	if _boolean_box.visible:
		var op := _shown_boolean()
		_boolean_button.icon_name = "boolean_" + op
		_boolean_button.tooltip_text = "%s (%s)" % [Commands.label("boolean_" + op), Commands.shortcut_text("boolean_" + op)]
		_boolean_button.active = state.selected_boolean_op() != ""
		_boolean_button.soft_active = true
		_boolean_button.queue_redraw()
	_page_section.visible = nodes.is_empty()
	_selection_section.visible = not nodes.is_empty()
	component_section.refresh(nodes)
	component_props_section.refresh(nodes)
	if nodes.is_empty():
		_title.text = "Page"
		_page_modes.refresh()
		_set_section_visible(_page_modes_box, not state.document.library.collections_with_modes().is_empty())
		_background_swatch.color = state.document.background
		if not _background_hex.has_focus():
			_background_hex.text = _hex(state.document.background)
		_updating = false
		return

	var first: DesignNode = nodes[0]
	_title.text = ("Arrow" if first.is_arrow() else DesignNode.type_label(first.type)) if nodes.size() == 1 else "%d layers" % nodes.size()
	if nodes.size() == 1 and first.is_component():
		_title.text = "Component"
	elif nodes.size() == 1 and first.is_component_set():
		_title.text = "Component set"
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
	# Sections and slices are plain regions: no turning, no appearance, and
	# slices paint nothing at all.
	var regions := nodes.any(func(n): return n.is_section() or n.is_slice())
	var slices_only := nodes.all(func(n): return n.is_slice())
	_turn_row.visible = not regions
	_set_section_visible(_appearance_box, not regions)
	effects_section.visible = not regions
	layout_grid_section.visible = nodes.all(func(n): return n.is_frame())
	var masks_only := nodes.all(func(n): return n.is_mask)
	_mask_row.visible = masks_only
	if masks_only:
		var kinds := _distinct(nodes.map(func(n): return n.mask_type))
		if kinds.size() == 1:
			_mask_type.select(DesignNode.MASK_TYPES.find(kinds[0]))
		else:
			_mask_type.select(-1)
			_mask_type.text = "Mixed"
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
	_auto_layout.header_button.visible = not nodes.any(func(n): return n.is_section() or n.is_slice())
	_constraints.refresh(nodes)
	_layer_modes.refresh()
	_refresh_bindings(nodes)

	var lines_only := nodes.all(func(n): return n.type == DesignNode.TYPE_LINE)
	# Groups have no paint of their own.
	var groups_only := nodes.all(func(n): return n.is_group())
	_set_section_visible(_fill_section, not lines_only and not groups_only and not slices_only)
	# Text has no stroke yet.
	var text_only := nodes.all(func(n): return n.type == DesignNode.TYPE_TEXT)
	_set_section_visible(_stroke_section, not groups_only and not text_only and not regions)
	_scale_box.visible = state.tool == AppState.Tool.SCALE
	if _scale_box.visible:
		scale_section.refresh()
	_selection_colors_box.visible = selection_colors.refresh(nodes)
	# Text whose characters have their own colours, or text being edited,
	# shows and changes the colours of its characters.
	var char_colors := []
	if text_only and (_session() or nodes.any(func(n): return n.text_style_values("fill").size() > 1)):
		char_colors = _char_values("fill").map(func(v): return DesignNode.parse_color(v, Color.BLACK))
	_fill_section.char_colors = char_colors
	_fill_section.refresh(nodes.filter(func(n): return n.type != DesignNode.TYPE_LINE and not n.is_group()))
	_stroke_section.refresh(nodes.filter(func(n): return not n.is_group() and n.type != DesignNode.TYPE_TEXT))
	var blend: String = first.blend_mode
	var same_blend := nodes.all(func(n): return n.blend_mode == blend)
	_blend_button.tooltip_text = "Blend mode: " + (Paint.BLEND_LABELS[blend] if same_blend else "Mixed")
	_blend_button.active = same_blend and Paint.needs_blending(blend)
	_blend_button.queue_redraw()
	_sync_picker()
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
	var sid: String = first.text_style_id
	_text_style_id = sid if sid != "" and texts.all(func(n): return n.text_style_id == sid) and state.document.library.has_style(sid) else ""
	if _session():
		# While editing, the style of the selected characters.
		var sids := _session().style_values("text_style_id")
		_text_style_id = str(sids[0]) if sids.size() == 1 and state.document.library.has_style(str(sids[0])) else ""
	_text_style_row.visible = _text_style_id != ""
	for c in _text_style_fields:
		c.visible = _text_style_id == ""
	if _text_style_id != "":
		_text_style_name.text = str(state.document.library.get_style(_text_style_id)["name"])
	var text_bound := _common_binding(texts, "text")
	_text_variable_button.active = text_bound != ""
	_text_variable_button.tooltip_text = "Text content: " + str(state.document.library.get_variable(text_bound).get("name", "")) if text_bound != "" else "Apply variable to text content"
	_text_variable_button.queue_redraw()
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
const SESSION_FIELDS := ["font_size", "letter_spacing", "line_height"]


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
			"corner_radius":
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


func _on_background_hex() -> void:
	if _updating:
		return
	var text := _background_hex.text.strip_edges().trim_prefix("#")
	if Color.html_is_valid(text):
		state.set_background(Color.html(text), state.document.background)
	_queue_refresh()


# --- Paint picker -----------------------------------------------------------

func _section_for(key: String) -> PaintSection:
	return _fill_section if key == "fills" else _stroke_section


func _open_picker(section: PaintSection, index: int, anchor: Vector2) -> void:
	var stack := section.get_stack()
	if index >= stack.size() or state.get_editable_ids().is_empty():
		return
	_picker_merge = false
	state.set_paint_focus({"key": section.key, "index": index, "stop": 0})
	_picker.allow_image = section.key == "fills" and state.get_selected_nodes().all(func(n): return n.can_hold_image_paint())
	_picker.open(stack[index], 0, get_viewport().get_screen_transform() * anchor, _image_info(stack[index]))


## The paint the picker edits, or {} if it no longer exists.
func _focused_paint() -> Dictionary:
	var f := state.paint_focus
	if f.is_empty() or state.get_selected_nodes().is_empty():
		return {}
	var stack := _section_for(f["key"]).get_stack()
	return stack[f["index"]] if f["index"] < stack.size() else {}


## {"texture", "mixed_mode"} for the image page of the picker.
func _image_info(paint: Dictionary) -> Dictionary:
	if not Paint.is_image(paint):
		return {}
	var hash := str(paint.get("image", ""))
	return {"texture": state.document.get_image_thumbnail(hash, Paint.get_filters(paint)) if hash != "" else null}


func _on_picker_paint(paint: Dictionary) -> void:
	var f := state.paint_focus
	if f.is_empty():
		return
	var section := _section_for(f["key"])
	var old := _focused_paint()
	# Switching to an image paint needs an image: ask for one first.
	if Paint.is_image(paint) and str(paint.get("image", "")) == "" and not Paint.is_image(old):
		var last := ""
		for node in state.get_selected_nodes():
			if node.fill_image != "":
				last = node.fill_image
		if last != "":
			paint["image"] = last
		else:
			_choose_fill_image()
			return
	section.set_paint(f["index"], paint, "Edit " + section.title.to_lower(), _picker_merge and Paint.is_image(paint) == Paint.is_image(old))
	_picker_merge = true


func _on_picker_stop(index: int) -> void:
	if state.paint_focus.is_empty():
		return
	var f := state.paint_focus.duplicate()
	f["stop"] = index
	state.set_paint_focus(f)


func _on_paint_focus_changed() -> void:
	if state.paint_focus.is_empty():
		if _picker.visible:
			_picker.hide()
	else:
		_sync_picker()


## Keeps an open picker in step with the document (undo, canvas handles).
func _sync_picker() -> void:
	if not _picker.visible:
		return
	var paint := _focused_paint()
	if paint.is_empty():
		_picker.hide()
		return
	var stop: int = state.paint_focus.get("stop", 0)
	if paint != _picker.paint or stop != _picker.stop:
		_picker.show_paint(paint, stop, _image_info(paint))


## Ids and image paint index for image edits: the paint open in the picker,
## or each layer's top image fill.
func _image_targets() -> Dictionary:
	var out := {}
	var f := state.paint_focus
	for node in state.get_selected_nodes():
		if node.locked:
			continue
		var i: int = node.image_paint_index()
		if not f.is_empty() and f["key"] == "fills" and f["index"] < node.fills.size() and Paint.is_image(node.fills[f["index"]]):
			i = f["index"]
		if i >= 0:
			out[node.id] = i
	return out


## Applies fn(paint, node) -> paint to the image paint of each target layer
## as one undo step.
func _edit_image_paints(fn: Callable, action: String) -> void:
	var targets := _image_targets()
	var before := state.snapshot(targets.keys())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var node := state.document.get_node_by_id(id)
		var stack: Array = d["fills"].duplicate(true)
		stack[targets[id]] = fn.call(stack[targets[id]], node)
		d["fills"] = stack
		after[id] = d
	_picker_merge = false
	state.commit_props(action, before, after)


func _image_fill_ids() -> Array:
	return _image_targets().keys()


func _choose_fill_image() -> void:
	if not image_chooser.is_valid():
		return
	var f := state.paint_focus.duplicate()
	var ids := state.get_editable_ids()
	image_chooser.call(func(entries: Array):
		if entries.is_empty():
			return
		var key: String = entries[0]["hash"]
		if not f.is_empty() and f["key"] == "fills":
			# Put the image into the paint open in the picker.
			var before := state.snapshot(ids)
			var after := {}
			for id in before:
				var d: Dictionary = before[id].duplicate()
				var stack: Array = d["fills"].duplicate(true)
				if f["index"] < stack.size():
					var p: Dictionary = stack[f["index"]]
					stack[f["index"]] = Paint.convert_to(p, Paint.IMAGE, key) if not Paint.is_image(p) else p
					stack[f["index"]]["image"] = key
					stack[f["index"]]["crop"] = [0.0, 0.0, 1.0, 1.0]
				d["fills"] = stack
				after[id] = d
			_picker_merge = false
			state.commit_props("Set image fill", before, after)
		else:
			state.set_image_fill(ids, key))


## Image fills switch scale mode; going to crop keeps what is visible now.
func _on_image_mode_selected(mode: String) -> void:
	var doc := state.document
	var fn := func(paint: Dictionary, node: DesignNode) -> Dictionary:
		if mode == ImagePaint.MODE_CROP and paint["mode"] != ImagePaint.MODE_CROP:
			var crop := ImagePaint.crop_for(node.get_rect(), PaintRenderer.image_rect(paint, node, doc))
			paint["crop"] = [crop.position.x, crop.position.y, crop.size.x, crop.size.y]
		paint["mode"] = mode
		return paint
	_edit_image_paints(fn, "Change image mode")


func _on_image_rotate() -> void:
	var doc := state.document
	var fn := func(paint: Dictionary, node: DesignNode) -> Dictionary:
		paint["rotation"] = posmod(int(paint["rotation"]) + 90, 360)
		if paint["mode"] == ImagePaint.MODE_CROP:
			# Restart the crop from a centred fill of the rotated image.
			var fill := paint.duplicate()
			fill["mode"] = ImagePaint.MODE_FILL
			fill["scale"] = 1.0
			var crop := ImagePaint.crop_for(node.get_rect(), PaintRenderer.image_rect(fill, node, doc))
			paint["crop"] = [crop.position.x, crop.position.y, crop.size.x, crop.size.y]
		return paint
	_edit_image_paints(fn, "Rotate image")


func _on_image_scale(percent: float) -> void:
	var fn := func(paint: Dictionary, _node: DesignNode) -> Dictionary:
		paint["scale"] = maxf(ImagePaint.MIN_TILE_SCALE, percent / 100.0)
		return paint
	_edit_image_paints(fn, "Change tile scale")


func _on_crop_requested() -> void:
	var ids := _image_fill_ids()
	if ids.size() == 1:
		_picker.hide()
		crop_requested.emit(ids[0])


# --- Layer blend mode -------------------------------------------------------

func _open_blend_menu() -> void:
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		return
	_blend_before = state.snapshot(state.get_editable_ids())
	var r := _blend_button.get_global_rect()
	_blend_menu.open(nodes[0].blend_mode, get_viewport().get_screen_transform() * Vector2(r.position.x, r.end.y))


func _preview_blend(blend: String) -> void:
	for id in _blend_before:
		state.document.set_node_props(id, {"blend_mode": blend})


func _end_blend_preview() -> void:
	for id in _blend_before:
		state.document.set_node_props(id, {"blend_mode": _blend_before[id]["blend_mode"]})
	_blend_before = {}


func _choose_blend(blend: String) -> void:
	_end_blend_preview()
	state.set_props(state.get_editable_ids(), {"blend_mode": blend}, "Change blend mode")


# --- Styles and variables ---------------------------------------------------

func open_variables() -> void:
	variables_window.open()


func _build_text_style_row() -> void:
	_text_style_row = HBoxContainer.new()
	_text_style_row.add_theme_constant_override("separation", 2)
	var field := PanelContainer.new()
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	field.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 1))
	_text_style_row.add_child(field)
	var inner := HBoxContainer.new()
	field.add_child(inner)
	var preview := Button.new()
	preview.flat = true
	preview.focus_mode = FOCUS_NONE
	preview.custom_minimum_size = Vector2(24, 24)
	preview.tooltip_text = "Edit style"
	preview.draw.connect(func(): Icons.draw(preview, "txt:Ag", Rect2(4, 4, 16, 16), UiTheme.TEXT))
	preview.pressed.connect(func(): style_editor.open(_text_style_id, _typography_box.get_global_rect().position))
	inner.add_child(preview)
	_text_style_name = Button.new()
	_text_style_name.flat = true
	_text_style_name.focus_mode = FOCUS_NONE
	_text_style_name.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_text_style_name.clip_text = true
	_text_style_name.size_flags_horizontal = SIZE_EXPAND_FILL
	_text_style_name.pressed.connect(func(): _open_style_picker("text_style_id", _typography_box.get_global_rect().position))
	inner.add_child(_text_style_name)
	var detach := ToolbarButton.new("unlink", "Detach style", Vector2(24, 24))
	detach.pressed.connect(func():
		if _session():
			_session().apply_style({"text_style_id": ""})
		else:
			state.detach_style("text_style_id"))
	_text_style_row.add_child(detach)
	_text_style_row.visible = false
	_typography_box.add_child(_text_style_row)


## Lets number fields take variables: each field binds the layer keys given.
func _bind_fields() -> void:
	for key in ["width", "height", "corner_radius", "opacity", "font_size", "letter_spacing", "paragraph_spacing"]:
		_bindable(_fields[key], [key])
	_bindable(_line_height_field, ["line_height"])
	_bindable(_stroke_section.weight_field(), ["stroke_width"])
	var auto: Dictionary = _auto_layout.fields
	for key in ["layout_gap", "layout_counter_gap", "padding_left", "padding_top", "padding_right", "padding_bottom",
			"min_width", "max_width", "min_height", "max_height"]:
		if auto.has(key):
			_bindable(auto[key], [key])
	if auto.has("padding_h"):
		_bindable(auto["padding_h"], ["padding_left", "padding_right"])
	if auto.has("padding_v"):
		_bindable(auto["padding_v"], ["padding_top", "padding_bottom"])


func _bindable(f: NumberField, keys: Array) -> void:
	if f == null:
		return
	f.variable_key = keys[0]
	_var_fields[f] = keys
	f.variable_requested.connect(func(field): _open_field_library(_var_fields[field], field.get_global_rect().position))


## The variable every node binds to `key`, or "".
func _common_binding(nodes: Array, key: String) -> String:
	if nodes.is_empty():
		return ""
	var first := str(nodes[0].bound_variables.get(key, ""))
	if first == "" or not state.document.library.has_variable(first):
		return ""
	return first if nodes.all(func(n): return n.bound_variables.get(key, "") == first) else ""


func _refresh_bindings(nodes: Array) -> void:
	for f in _var_fields:
		var keys: Array = _var_fields[f]
		var ids := keys.map(func(k): return _common_binding(nodes, k))
		var id: String = ids[0] if ids.all(func(i): return i == ids[0]) else ""
		f.bound_name = DesignLibrary.leaf_name(state.document.library.get_variable(id)["name"]) if id != "" else ""
		if id != "":
			f.tooltip_text = "Variable: " + str(state.document.library.get_variable(id)["name"])


## Makes a text style from the selected characters (the first one's values)
## and applies it to them. Returns the new style's id.
func _create_range_text_style(session: TextEditSession) -> String:
	var node := session.get_node()
	var values := node.base_text_style()
	var r := session.selection_range()
	values.merge(TextStyles.at(node.style_runs, r.x) if r.x < r.y else node.typing_overrides(r.x), true)
	values.merge(session.typing_style, true)
	values["paragraph_spacing"] = node.paragraph_spacing
	values["paragraph_indent"] = node.paragraph_indent
	var style := DesignLibrary.make_style(DesignLibrary.KIND_TEXT, state.next_style_name(DesignLibrary.KIND_TEXT), DesignLibrary.style_value_from(values, DesignLibrary.KIND_TEXT))
	state.edit_library(func(lib: DesignLibrary): lib.styles.append(style), "Create style")
	session.apply_style(DesignLibrary.range_style_props(style))
	return str(style["id"])


## Opens the style list for `style_key` (with colour variables for fills
## and strokes).
func _open_style_picker(style_key: String, anchor: Vector2) -> void:
	var kind := DesignLibrary.kind_for_key(style_key)
	var nodes := state.get_selected_nodes()
	var ids := nodes.map(func(n): return str(n.get(style_key)))
	if style_key == "text_style_id" and _session():
		ids = _session().style_values("text_style_id").map(func(v): return str(v))
	_pick_context = {"style_key": style_key}
	if kind == DesignLibrary.KIND_PAINT:
		_pick_context["paint_key"] = "strokes" if style_key == "stroke_style_id" else "fills"
	library_picker.open({
		"title": DesignLibrary.kind_label(kind) + " styles",
		"style_kind": kind,
		"variable_type": DesignLibrary.TYPE_COLOR if kind == DesignLibrary.KIND_PAINT else "",
		"current": ids[0] if not ids.is_empty() and ids.all(func(i): return i == ids[0]) else "",
		"linked": ids.any(func(i): return i != ""),
		"can_create": not state.get_editable_ids().is_empty(),
	}, anchor)


## Opens the variable list for number or text fields that set `keys`.
func _open_field_library(keys: Array, anchor: Vector2) -> void:
	var nodes := state.get_selected_nodes()
	_pick_context = {"field_keys": keys}
	var current := _common_binding(nodes, keys[0])
	library_picker.open({
		"title": DesignLibrary.type_label(DesignLibrary.type_for_key(keys[0])) + " variables",
		"variable_type": DesignLibrary.type_for_key(keys[0]),
		"current": current,
		"linked": nodes.any(func(n): return keys.any(func(k): return n.bound_variables.has(k))),
	}, anchor)


func _open_paint_variable(section: PaintSection, index: int, anchor: Vector2) -> void:
	var stack := section.get_stack()
	_pick_context = {"paint_key": section.key, "paint_index": index}
	library_picker.open({
		"title": "Color variables",
		"variable_type": DesignLibrary.TYPE_COLOR,
		"current": str(stack[index].get("variable", "")) if index < stack.size() else "",
		"linked": index < stack.size() and stack[index].has("variable"),
	}, anchor)


func _on_library_picked(kind: String, id: String) -> void:
	var ctx := _pick_context
	if kind == "style" and ctx.get("style_key") == "text_style_id" and _session():
		# While editing text, a text style applies to the selected characters.
		_session().apply_style(DesignLibrary.range_style_props(state.document.library.get_style(id)))
	elif kind == "style" and ctx.has("style_key"):
		state.apply_style(id, ctx["style_key"])
	elif kind == "variable" and ctx.has("field_keys"):
		for k in ctx["field_keys"]:
			state.bind_variable(k, id)
	elif kind == "variable" and ctx.has("paint_key"):
		var index: int = ctx.get("paint_index", _section_for(ctx["paint_key"]).get_stack().size() - 1)
		state.bind_paint_variable(ctx["paint_key"], index, id)


func _on_library_detach() -> void:
	var ctx := _pick_context
	if ctx.has("paint_index"):
		state.bind_paint_variable(ctx["paint_key"], ctx["paint_index"], "")
	elif ctx.get("style_key") == "text_style_id" and _session():
		_session().apply_style({"text_style_id": ""})
	elif ctx.has("style_key"):
		state.detach_style(ctx["style_key"])
	elif ctx.has("field_keys"):
		for k in ctx["field_keys"]:
			state.unbind_variable(k)


func _on_library_create() -> void:
	var ctx := _pick_context
	if not ctx.has("style_key"):
		return
	var id := ""
	if ctx["style_key"] == "text_style_id" and _session():
		id = _create_range_text_style(_session())
	else:
		id = state.create_style(ctx["style_key"])
	if id != "":
		style_editor.open(id, library_picker.position + Vector2i(LibraryPicker.WIDTH + 24, 0))
