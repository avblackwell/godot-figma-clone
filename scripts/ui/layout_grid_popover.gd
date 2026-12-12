class_name LayoutGridPopover
extends PopupPanel
## Floating settings for one layout grid, opened from its row in the Layout
## guide section and placed beside the design panel. The title switches
## between a uniform grid, columns and rows. A grid has a size; columns and
## rows have a count (or Auto), a type (stretch, or fixed to one side or the
## centre), a width or height for fixed types, an offset for types fixed to
## a side, a margin for stretch, and a gutter. All of them have a colour.

const WIDTH := 240.0

var section: LayoutGridSection
var index := -1
var _title: MenuButton
var _fields := {}
var _type: OptionButton
var _swatch: ColorPickerButton
var _hex: LineEdit
var _grid_box: VBoxContainer
var _bands_box: VBoxContainer
var _updating := false


func _init() -> void:
	wrap_controls = true
	transient = true
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(WIDTH, 0)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	var header := HBoxContainer.new()
	_title = MenuButton.new()
	_title.flat = true
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.tooltip_text = "Layout guide type"
	_title.add_theme_font_override("font", EffectPopover._bold_font())
	var popup := _title.get_popup()
	for k in LayoutGrid.PATTERNS.size():
		popup.add_radio_check_item(LayoutGrid.label(LayoutGrid.PATTERNS[k]), k)
	popup.id_pressed.connect(func(k): section.set_pattern(index, LayoutGrid.PATTERNS[k]))
	_title.draw.connect(func():
		var font := _title.get_theme_font("font")
		var fs := _title.get_theme_font_size("font_size")
		var x := 6.0 + font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 6.0
		Icons.draw(_title, "chevron_down", Rect2(x, (_title.size.y - 12) * 0.5, 12, 12), UiTheme.TEXT_SECONDARY))
	header.add_child(_title)
	var close := ToolbarButton.new("close", "Close", Vector2(24, 24))
	close.pressed.connect(hide)
	header.add_child(close)
	root.add_child(header)

	# Uniform grid.
	_grid_box = VBoxContainer.new()
	_grid_box.add_theme_constant_override("separation", 8)
	root.add_child(_grid_box)
	_grid_box.add_child(_caption("Size"))
	_grid_box.add_child(_pair(_number("size", "", 1.0), Control.new()))

	# Columns and rows.
	_bands_box = VBoxContainer.new()
	_bands_box.add_theme_constant_override("separation", 8)
	root.add_child(_bands_box)
	var cells := GridContainer.new()
	cells.columns = 2
	cells.add_theme_constant_override("h_separation", 8)
	cells.add_theme_constant_override("v_separation", 8)
	_bands_box.add_child(cells)
	var count := _number("count", "", 0.0)
	count.zero_text = "Auto"
	count.max_value = LayoutGrid.MAX_COUNT
	count.decimals = 0
	cells.add_child(_cell("Count", count))
	_type = OptionButton.new()
	_type.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type.custom_minimum_size = Vector2(0, 26)
	_type.focus_mode = Control.FOCUS_NONE
	_type.tooltip_text = "Type"
	for k in LayoutGrid.ALIGNS.size():
		_type.add_item(LayoutGrid.align_label(LayoutGrid.ALIGNS[k], true), k)
	_type.item_selected.connect(func(k):
		if not _updating:
			section.set_align(index, LayoutGrid.ALIGNS[k]))
	cells.add_child(_cell("Type", _type))
	cells.add_child(_cell("Width", _number("section", "", 1.0)))
	cells.add_child(_cell("Offset", _number("offset", "", 0.0)))
	cells.add_child(_cell("Margin", _number("margin", "", 0.0)))
	cells.add_child(_cell("Gutter", _number("gutter", "", 0.0)))

	root.add_child(_caption("Color"))
	var color_row := HBoxContainer.new()
	color_row.add_theme_constant_override("separation", 6)
	_swatch = ColorPickerButton.new()
	_swatch.custom_minimum_size = Vector2(24, 24)
	_swatch.edit_alpha = false
	_swatch.flat = true
	_swatch.focus_mode = Control.FOCUS_NONE
	_swatch.pressed.connect(func(): section.begin_live())
	_swatch.color_changed.connect(_on_color_live)
	_swatch.popup_closed.connect(func(): section.end_live("Change layout guide color"))
	color_row.add_child(_swatch)
	_hex = LineEdit.new()
	_hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hex.custom_minimum_size = Vector2(0, 26)
	_hex.select_all_on_focus = true
	_hex.text_submitted.connect(func(_t): _on_hex(); _hex.release_focus())
	_hex.focus_exited.connect(_on_hex)
	color_row.add_child(_hex)
	var opacity := _number("opacity", "", 0.0, "%")
	opacity.max_value = 100.0
	opacity.custom_minimum_size = Vector2(70, 26)
	opacity.size_flags_horizontal = Control.SIZE_SHRINK_END
	color_row.add_child(opacity)
	root.add_child(color_row)


func _caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SecondaryLabel"
	return l


## A caption over a field, as one cell of the settings grid. The field keeps
## its cell in the "cell" meta, so the two show and hide together.
func _cell(text: String, field: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2((WIDTH - 8) * 0.5, 0)
	box.add_theme_constant_override("separation", 4)
	var caption := _caption(text)
	box.add_child(caption)
	box.add_child(field)
	field.set_meta("cell", box)
	field.set_meta("caption", caption)
	return box


func _pair(a: Control, b: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(a)
	row.add_child(b)
	if b is Control and not (b is OptionButton):
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return row


func _number(key: String, label: String, min_value := 0.0, suffix := "") -> NumberField:
	var f := NumberField.new(label)
	f.min_value = min_value
	f.suffix = suffix
	f.scrub_started.connect(func(): section.begin_live())
	f.value_scrubbed.connect(func(v): section.live_values(index, _values_for(key, v)))
	f.value_committed.connect(func(v):
		if _updating:
			return
		if section._live_before.is_empty():
			section.set_values(index, _values_for(key, v), "Change layout guide " + key)
		else:
			section.live_values(index, _values_for(key, v))
			section.end_live("Change layout guide " + key))
	_fields[key] = f
	return f


func _values_for(key: String, v: float) -> Dictionary:
	if key == "opacity":
		var c := LayoutGrid.color_of(section.get_grid(index))
		c.a = clampf(v / 100.0, 0.0, 1.0)
		return {"color": c.to_html(true)}
	if key == "count":
		return {"count": int(roundf(v))}
	return {key: v}


## Shows the settings of grid `p_index` beside the design panel, level with
## `anchor` (its row).
func open(p_index: int, anchor: Control) -> void:
	index = p_index
	refresh()
	var host := get_parent() as Control
	var panel_left := host.get_global_rect().position.x
	var y := anchor.get_global_rect().position.y if anchor else host.get_global_rect().position.y
	var vp_size := host.get_viewport_rect().size
	var min_size := get_contents_minimum_size()
	var pos := Vector2(panel_left - WIDTH - 40, y - 8)
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vp_size.y - min_size.y - 8.0))
	popup(Rect2i(Vector2i(pos), Vector2i(0, 0)))
	reset_size()


func refresh() -> void:
	var g := section.get_grid(index)
	if g.is_empty():
		hide()
		return
	_updating = true
	var pattern: String = g["pattern"]
	var horizontal := pattern == LayoutGrid.COLUMNS
	_title.text = LayoutGrid.label(pattern)
	_title.queue_redraw()
	var popup := _title.get_popup()
	for k in LayoutGrid.PATTERNS.size():
		popup.set_item_checked(k, LayoutGrid.PATTERNS[k] == pattern)
	_grid_box.visible = pattern == LayoutGrid.GRID
	_bands_box.visible = pattern != LayoutGrid.GRID
	if pattern == LayoutGrid.GRID:
		_fields["size"].set_value(float(g["size"]))
	else:
		var align: String = g["align"]
		for k in LayoutGrid.ALIGNS.size():
			_type.set_item_text(k, LayoutGrid.align_label(LayoutGrid.ALIGNS[k], horizontal))
		_type.select(LayoutGrid.ALIGNS.find(align))
		var stretch := align == LayoutGrid.STRETCH
		var count: NumberField = _fields["count"]
		# Stretched bands share the frame, so they need a count.
		count.min_value = 1.0 if stretch else 0.0
		count.set_value(float(g["count"]))
		var section_field: NumberField = _fields["section"]
		section_field.get_meta("cell").visible = not stretch
		section_field.get_meta("caption").text = "Width" if horizontal else "Height"
		section_field.set_value(float(g["section"]))
		var offset_field: NumberField = _fields["offset"]
		offset_field.get_meta("cell").visible = align == LayoutGrid.MIN or align == LayoutGrid.MAX
		offset_field.set_value(float(g["offset"]))
		_fields["margin"].get_meta("cell").visible = stretch
		_fields["margin"].set_value(float(g["margin"]))
		_fields["gutter"].set_value(float(g["gutter"]))
	var c := LayoutGrid.color_of(g)
	_swatch.color = Color(c, 1.0)
	if not _hex.has_focus():
		_hex.text = c.to_html(false).to_upper()
	_fields["opacity"].set_value(roundf(c.a * 100.0))
	_updating = false
	reset_size.call_deferred()


func _on_color_live(color: Color) -> void:
	var old := LayoutGrid.color_of(section.get_grid(index))
	section.live_values(index, {"color": Color(color, old.a).to_html(true)})


func _on_hex() -> void:
	if _updating or not visible:
		return
	var text := _hex.text.strip_edges().trim_prefix("#")
	if not Color.html_is_valid(text):
		refresh()
		return
	var old := LayoutGrid.color_of(section.get_grid(index))
	var picked := Color.html(text)
	var alpha := picked.a if text.length() == 8 else old.a
	section.set_values(index, {"color": Color(picked, alpha).to_html(true)}, "Change layout guide color")
