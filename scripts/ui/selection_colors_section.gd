class_name SelectionColorsSection
extends VBoxContainer
## The Selection colors section of the design panel. With several layers, or
## a frame or group, selected, it lists every colour used in the selection
## and inside it (see SelectionColors): colour styles and colour variables
## first, by name, then plain colours with their hex code and opacity.
## Changing a colour here changes every use of it in the selection; clicking
## a style or variable swaps it for another one everywhere it is used.
## Long lists show the first few, with a button to see them all.

## Rows shown before "See all" (Figma-style tools show a handful).
const COLLAPSED_ROWS := 6

var state: AppState
var expanded := false
var _rows: VBoxContainer
var _more: Button
var _picker: PaintPicker
var _menu: PopupMenu
var _entries: Array = []
## The colour the open picker is editing (it follows each edit).
var _picking := Color()
var _picker_merge := false
var _menu_entry := {}
var _menu_ids: Array = []


func _init(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 6)
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 24)
	var label := Label.new()
	label.text = "Selection colors"
	label.theme_type_variation = "SectionLabel"
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(label)
	add_child(header)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	add_child(_rows)
	_more = Button.new()
	_more.flat = true
	_more.focus_mode = FOCUS_NONE
	_more.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_more.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
	_more.pressed.connect(func():
		expanded = not expanded
		_sync())
	add_child(_more)

	_picker = PaintPicker.new()
	_picker.allow_image = false
	_picker.paint_changed.connect(_on_picker_paint)
	add_child(_picker)
	_menu = PopupMenu.new()
	_menu.index_pressed.connect(_on_menu_index)
	add_child(_menu)


## Lists the colours of `nodes` (the selected layers). Returns whether the
## section has anything to show: it only shows for several layers or for
## layers with children, when they use at least one colour.
func refresh(nodes: Array) -> bool:
	var has_children := nodes.any(func(n): return not state.document.get_children(n.id).is_empty())
	if nodes.size() < 2 and not has_children:
		_entries = []
		_picker.hide()
		return false
	var entries := state.get_selection_colors()
	if entries.size() != _entries.size():
		expanded = expanded and entries.size() > COLLAPSED_ROWS
	_entries = entries
	_sync()
	if _entries.is_empty():
		_picker.hide()
	return not _entries.is_empty()


func get_entries() -> Array:
	return _entries


func _sync() -> void:
	var shown := _entries.size() if expanded else mini(_entries.size(), COLLAPSED_ROWS)
	var rows := _rows.get_children()
	while rows.size() > shown:
		var r: Node = rows.pop_back()
		_rows.remove_child(r)
		r.queue_free()
	while rows.size() < shown:
		var r := ColorRow.new(self)
		_rows.add_child(r)
		rows.append(r)
	for i in shown:
		rows[i].show_entry(_entries[i])
	_more.visible = _entries.size() > COLLAPSED_ROWS
	_more.text = "Show fewer" if expanded else "See all %d colors" % _entries.size()


# --- Editing ----------------------------------------------------------------

## Changes plain colour `from` to `to` across the selection.
func set_color(from: Color, to: Color, merge := false) -> void:
	if SelectionColors.color_key(from) == SelectionColors.color_key(to):
		return
	state.replace_selection_color(from, to, merge)


func open_picker(entry: Dictionary, anchor: Vector2) -> void:
	_picking = entry["color"]
	_picker_merge = false
	_picker.open(Paint.solid(_picking, _picking.a), 0, anchor)


func _on_picker_paint(paint: Dictionary) -> void:
	if paint.get("type") != Paint.SOLID:
		# Selection colours are plain colours: stay on the Solid tab.
		_picker.show_paint(Paint.solid(_picking, _picking.a), 0)
		return
	var to := SelectionColors.paint_color(paint)
	set_color(_picking, to, _picker_merge)
	_picking = to
	_picker_merge = true


## Opens the list of colour styles or colour variables to swap `entry` for.
func open_swap_menu(entry: Dictionary, anchor: Vector2) -> void:
	_menu_entry = entry
	_menu.clear()
	_menu_ids = []
	var lib := state.document.library
	if entry["kind"] == SelectionColors.KIND_STYLE:
		for st in lib.styles_of(DesignLibrary.KIND_PAINT):
			_menu.add_radio_check_item(str(st["name"]))
			_menu.set_item_checked(_menu.item_count - 1, st["id"] == entry["style_id"])
			_menu_ids.append(st["id"])
	else:
		for v in lib.variables_of_type(DesignLibrary.TYPE_COLOR):
			_menu.add_radio_check_item(str(v["name"]))
			_menu.set_item_checked(_menu.item_count - 1, v["id"] == entry["variable_id"])
			_menu_ids.append(v["id"])
	_menu.reset_size()
	_menu.popup(Rect2i(Vector2i(anchor), Vector2i.ZERO))


func _on_menu_index(i: int) -> void:
	if i < 0 or i >= _menu_ids.size() or _menu_entry.is_empty():
		return
	swap(_menu_entry, str(_menu_ids[i]))


## Swaps the style or variable of `entry` for `to_id` across the selection.
func swap(entry: Dictionary, to_id: String) -> void:
	if entry["kind"] == SelectionColors.KIND_STYLE:
		state.swap_selection_style(entry["style_id"], to_id)
	elif entry["kind"] == SelectionColors.KIND_VARIABLE:
		state.swap_selection_variable(entry["variable_id"], to_id)


func entry_name(entry: Dictionary) -> String:
	var lib := state.document.library
	if entry["kind"] == SelectionColors.KIND_STYLE:
		return str(lib.get_style(entry["style_id"]).get("name", "Style"))
	if entry["kind"] == SelectionColors.KIND_VARIABLE:
		return str(lib.get_variable(entry["variable_id"]).get("name", "Variable"))
	return ""


## One colour: swatch, hex (or the style or variable name) and opacity.
class ColorRow extends PanelContainer:
	var section: SelectionColorsSection
	var entry := {}
	var chip: PaintChip
	var hex: LineEdit
	var name_button: Button
	var opacity: NumberField

	func _init(p_section: SelectionColorsSection) -> void:
		section = p_section
		size_flags_horizontal = SIZE_EXPAND_FILL
		add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 1))
		var inner := HBoxContainer.new()
		inner.add_theme_constant_override("separation", 2)
		add_child(inner)
		chip = PaintChip.new(Vector2(24, 24))
		chip.ignore_opacity = true
		chip.pressed.connect(_on_chip)
		inner.add_child(chip)
		hex = LineEdit.new()
		hex.size_flags_horizontal = SIZE_EXPAND_FILL
		hex.custom_minimum_size = Vector2(0, 24)
		hex.select_all_on_focus = true
		hex.flat = true
		hex.text_submitted.connect(func(_t): _commit_hex(); hex.release_focus())
		hex.focus_exited.connect(_commit_hex)
		inner.add_child(hex)
		name_button = Button.new()
		name_button.flat = true
		name_button.focus_mode = FOCUS_NONE
		name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_button.clip_text = true
		name_button.size_flags_horizontal = SIZE_EXPAND_FILL
		name_button.pressed.connect(_on_chip)
		inner.add_child(name_button)
		opacity = NumberField.new()
		opacity.min_value = 0.0
		opacity.max_value = 100.0
		opacity.suffix = "%"
		opacity.custom_minimum_size = Vector2(52, 24)
		opacity.size_flags_horizontal = SIZE_SHRINK_END
		opacity.decimals = 0
		opacity.value_scrubbed.connect(func(v): _set_opacity(v, true))
		opacity.value_committed.connect(func(v): _set_opacity(v, false))
		inner.add_child(opacity)

	func show_entry(e: Dictionary) -> void:
		entry = e
		var c: Color = e["color"]
		chip.paint = Paint.solid(c, c.a)
		var plain: bool = e["kind"] == SelectionColors.KIND_COLOR
		hex.visible = plain
		opacity.visible = plain
		name_button.visible = not plain
		if plain:
			if not hex.has_focus():
				hex.text = c.to_html(false).to_upper()
			opacity.set_value(c.a * 100.0)
		else:
			name_button.text = section.entry_name(e)
			name_button.tooltip_text = "Swap style" if e["kind"] == SelectionColors.KIND_STYLE else "Swap variable"
		tooltip_text = "Used %d time%s" % [e["count"], "" if e["count"] == 1 else "s"]

	func _anchor() -> Vector2:
		var r := get_global_rect()
		return Vector2(r.position.x - 16.0, r.position.y)

	func _on_chip() -> void:
		if entry.is_empty():
			return
		if entry["kind"] == SelectionColors.KIND_COLOR:
			section.open_picker(entry, _anchor())
		else:
			section.open_swap_menu(entry, get_screen_position() + Vector2(0, size.y + 2))

	func _commit_hex() -> void:
		if entry.is_empty() or entry["kind"] != SelectionColors.KIND_COLOR:
			return
		var text := hex.text.strip_edges().trim_prefix("#")
		var from: Color = entry["color"]
		if Color.html_is_valid(text):
			var c := Color.html(text)
			c.a = from.a
			section.set_color(from, c)
		hex.text = from.to_html(false).to_upper()

	func _set_opacity(percent: float, scrubbing: bool) -> void:
		if entry.is_empty() or entry["kind"] != SelectionColors.KIND_COLOR:
			return
		var from: Color = entry["color"]
		var to := from
		to.a = clampf(percent / 100.0, 0.0, 1.0)
		# Scrubs fold into one undo step; the row follows the new colour.
		section.set_color(from, to, scrubbing)
		entry = entry.duplicate()
		entry["color"] = to
