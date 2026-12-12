class_name StyleEditor
extends PopupPanel
## Popover for editing one local style: its name, description and values.
## Every change edits the style itself, so every layer that uses it updates
## at once. Colour styles list their paints (solid colours can be edited
## here; gradients and images keep what they were made from), text styles
## show their typography, effect styles their shadows and blurs, and grid
## styles their layout grids.

const WIDTH := 260.0

var state: AppState
var style_id := ""
var _title: Label
var _name: LineEdit
var _description: LineEdit
var _values: VBoxContainer
var _font_picker: FontPicker
var _built_for := ""


func _init(p_state: AppState) -> void:
	state = p_state
	wrap_controls = true
	transient = true
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(WIDTH, 0)
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	var header := HBoxContainer.new()
	_title = Label.new()
	_title.theme_type_variation = "SectionLabel"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var close := ToolbarButton.new("close", "Close", Vector2(24, 24))
	close.pressed.connect(hide)
	header.add_child(close)
	root.add_child(header)
	_name = _line(root, "Name", func(t): _set_meta("name", t))
	_description = _line(root, "Description", func(t): _set_meta("description", t))
	root.add_child(HSeparator.new())
	_values = VBoxContainer.new()
	_values.add_theme_constant_override("separation", 6)
	root.add_child(_values)
	_font_picker = FontPicker.new()
	_font_picker.family_chosen.connect(func(f): _set_text_key({"font_family": f}))
	add_child(_font_picker)
	state.document.library_changed.connect(func():
		if visible:
			_refresh())


func _line(parent: Control, placeholder: String, on_commit: Callable) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.custom_minimum_size = Vector2(0, 28)
	e.select_all_on_focus = true
	e.text_submitted.connect(func(t):
		on_commit.call(t)
		e.release_focus())
	e.focus_exited.connect(func(): on_commit.call(e.text))
	parent.add_child(e)
	return e


func open(id: String, anchor: Vector2) -> void:
	style_id = id
	_built_for = ""
	_refresh()
	reset_size()
	popup(Rect2i(Vector2i(anchor - Vector2(WIDTH + 24.0, 0)), Vector2i.ZERO))


func _style() -> Dictionary:
	return state.document.library.get_style(style_id)


func _set_meta(key: String, text: String) -> void:
	var st := _style()
	if st.is_empty():
		return
	text = text.strip_edges()
	if key == "name" and text == "":
		_name.text = str(st["name"])
		return
	if str(st[key]) != text:
		state.update_style(style_id, {key: text}, "Rename style" if key == "name" else "Edit style description")


func _set_value(value: Variant, action := "Edit style", merge := false) -> void:
	state.update_style(style_id, {"value": value}, action, merge)


func _refresh() -> void:
	var st := _style()
	if st.is_empty():
		hide()
		return
	_title.text = "Edit %s style" % DesignLibrary.kind_label(st["kind"]).to_lower()
	if not _name.has_focus():
		_name.text = str(st["name"])
	if not _description.has_focus():
		_description.text = str(st["description"])
	# Rebuild the value controls unless one of them is being used.
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus and _values.is_ancestor_of(focus) and _built_for == style_id:
		return
	_built_for = style_id
	for c in _values.get_children():
		_values.remove_child(c)
		c.queue_free()
	match str(st["kind"]):
		DesignLibrary.KIND_PAINT:
			_build_paints(st["value"])
		DesignLibrary.KIND_TEXT:
			_build_text(st["value"])
		DesignLibrary.KIND_GRID:
			_build_grids(st["value"])
		_:
			_build_effects(st["value"])


func _caption(text: String, button: Control = null) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SectionLabel"
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	if button:
		row.add_child(button)
	_values.add_child(row)


func _number(value: float, label: String, icon: String, on_commit: Callable, min_value := -1.0e7, suffix := "") -> NumberField:
	var f := NumberField.new(label, icon)
	f.min_value = min_value
	f.suffix = suffix
	f.set_value(value)
	f.value_committed.connect(on_commit)
	return f


func _pair(a: Control, b: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(a)
	row.add_child(b)
	return row


func _option(items: Array, current: String, on_pick: Callable) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.custom_minimum_size = Vector2(0, 26)
	for it in items:
		o.add_item(str(it[1]))
		o.set_item_metadata(o.item_count - 1, it[0])
		if str(it[0]) == current:
			o.select(o.item_count - 1)
	o.item_selected.connect(func(i): on_pick.call(o.get_item_metadata(i)))
	return o


# --- Colour styles ------------------------------------------------------------

func _build_paints(stack: Array) -> void:
	var add := ToolbarButton.new("plus", "Add paint", Vector2(24, 24))
	add.pressed.connect(func():
		var s: Array = _style()["value"].duplicate(true)
		s.append(Paint.solid(Color.BLACK, 0.2 if not s.is_empty() else 1.0))
		_set_value(s, "Add paint"))
	_caption("Properties", add)
	for d in stack.size():
		var i := stack.size() - 1 - d
		var p: Dictionary = stack[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		if p["type"] == Paint.SOLID:
			var swatch := ColorPickerButton.new()
			swatch.custom_minimum_size = Vector2(26, 26)
			swatch.flat = true
			swatch.focus_mode = Control.FOCUS_NONE
			swatch.edit_alpha = false
			swatch.color = Paint.get_color(p)
			swatch.color_changed.connect(func(c): _set_paint_color(i, c, true))
			row.add_child(swatch)
			var hex := LineEdit.new()
			hex.text = Paint.get_color(p).to_html(false).to_upper()
			hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hex.select_all_on_focus = true
			hex.text_submitted.connect(func(t):
				if Color.html_is_valid(t.strip_edges().trim_prefix("#")):
					_set_paint_color(i, Color.html(t.strip_edges().trim_prefix("#")), false)
				hex.release_focus())
			row.add_child(hex)
		else:
			var chip := PaintChip.new(Vector2(26, 26))
			chip.paint = p
			chip.disabled = true
			row.add_child(chip)
			var l := Label.new()
			l.text = Paint.TYPE_LABELS.get(p["type"], "")
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
		var op := NumberField.new()
		op.min_value = 0.0
		op.max_value = 100.0
		op.suffix = "%"
		op.custom_minimum_size = Vector2(52, 26)
		op.size_flags_horizontal = Control.SIZE_SHRINK_END
		op.set_value(float(p["opacity"]) * 100.0)
		op.value_committed.connect(func(v):
			var s: Array = _style()["value"].duplicate(true)
			if i < s.size():
				s[i]["opacity"] = clampf(v / 100.0, 0.0, 1.0)
				_set_value(s, "Change style opacity"))
		row.add_child(op)
		var remove := ToolbarButton.new("minus", "Remove", Vector2(24, 24))
		remove.pressed.connect(func():
			var s: Array = _style()["value"].duplicate(true)
			if i < s.size():
				s.remove_at(i)
				_set_value(s, "Remove paint"))
		row.add_child(remove)
		_values.add_child(row)


func _set_paint_color(i: int, c: Color, merge: bool) -> void:
	var s: Array = _style()["value"].duplicate(true)
	if i >= s.size():
		return
	s[i]["color"] = c.to_html(false)
	s[i].erase("variable")
	_set_value(s, "Change style color", merge)


# --- Text styles --------------------------------------------------------------

func _set_text_key(changes: Dictionary) -> void:
	var v: Dictionary = _style().get("value", {}).duplicate()
	v.merge(changes, true)
	_set_value(v, "Edit text style")


func _build_text(v: Dictionary) -> void:
	_caption("Properties")
	var family := DropdownField.new("Font family")
	family.text = str(v.get("font_family", ""))
	family.pressed.connect(func(): _font_picker.open(family, family.text))
	_values.add_child(family)
	var styles := []
	for italic in [false, true]:
		for w in FontLibrary.WEIGHTS:
			styles.append(["%d:%s" % [w[0], italic], FontLibrary.style_name(w[0], italic)])
	var weight := _option(styles, "%d:%s" % [int(v.get("font_weight", 400)), bool(v.get("font_italic", false))], func(m):
		var parts := str(m).split(":")
		_set_text_key({"font_weight": int(parts[0]), "font_italic": parts[1] == "true"}))
	var size := _number(float(v.get("font_size", 12.0)), "", "txt:Aa", func(x): _set_text_key({"font_size": x}), 1.0)
	size.tooltip_text = "Font size"
	size.custom_minimum_size = Vector2(72, 26)
	size.size_flags_horizontal = Control.SIZE_SHRINK_END
	_values.add_child(_pair(weight, size))
	var unit := str(v.get("line_height_unit", DesignNode.LINE_HEIGHT_AUTO))
	var lh := _number(float(v.get("line_height", 0.0)), "", "line_height", func(x):
		_set_text_key({"line_height": x, "line_height_unit": DesignNode.LINE_HEIGHT_PX if unit == DesignNode.LINE_HEIGHT_AUTO else unit}), 0.0)
	lh.tooltip_text = "Line height"
	if unit == DesignNode.LINE_HEIGHT_AUTO:
		lh.text = "Auto"
	var lh_unit := _option([[DesignNode.LINE_HEIGHT_AUTO, "Auto"], [DesignNode.LINE_HEIGHT_PX, "px"], [DesignNode.LINE_HEIGHT_PERCENT, "%"]], unit, func(m):
		_set_text_key({"line_height_unit": m, "line_height": 100.0 if m == DesignNode.LINE_HEIGHT_PERCENT and unit != m else float(v.get("line_height", 0.0))}))
	lh_unit.custom_minimum_size = Vector2(70, 26)
	lh_unit.size_flags_horizontal = Control.SIZE_SHRINK_END
	_values.add_child(_pair(lh, lh_unit))
	var spacing := _number(float(v.get("letter_spacing", 0.0)), "", "letter_spacing", func(x): _set_text_key({"letter_spacing": x}), -1000.0, "%")
	spacing.tooltip_text = "Letter spacing"
	var para := _number(float(v.get("paragraph_spacing", 0.0)), "", "gap_v", func(x): _set_text_key({"paragraph_spacing": x}), 0.0)
	para.tooltip_text = "Paragraph spacing"
	_values.add_child(_pair(spacing, para))
	var case := _option([[TextStyles.CASE_ORIGINAL, "Original case"], [TextStyles.CASE_UPPER, "Uppercase"], [TextStyles.CASE_LOWER, "Lowercase"], [TextStyles.CASE_TITLE, "Title case"]],
		str(v.get("text_case", TextStyles.CASE_ORIGINAL)), func(m): _set_text_key({"text_case": m}))
	var deco := _option([[TextStyles.DECORATION_NONE, "No decoration"], [TextStyles.DECORATION_UNDERLINE, "Underline"], [TextStyles.DECORATION_STRIKETHROUGH, "Strikethrough"]],
		str(v.get("text_decoration", TextStyles.DECORATION_NONE)), func(m): _set_text_key({"text_decoration": m}))
	_values.add_child(_pair(case, deco))


# --- Effect styles ------------------------------------------------------------

func _build_effects(effects: Array) -> void:
	var add := ToolbarButton.new("plus", "Add effect", Vector2(24, 24))
	add.pressed.connect(func():
		var s: Array = DesignEffect.copy_list(_style()["value"])
		s.insert(0, DesignEffect.create())
		_set_value(s, "Add effect"))
	_caption("Effects", add)
	for i in effects.size():
		var e: Dictionary = effects[i]
		var head := HBoxContainer.new()
		var types := []
		for ty in DesignEffect.TYPES:
			types.append([ty, DesignEffect.label(ty)])
		head.add_child(_option(types, str(e["type"]), func(m): _edit_effect(i, func(x): return DesignEffect.change_type(x, m))))
		var remove := ToolbarButton.new("minus", "Remove", Vector2(24, 24))
		remove.pressed.connect(func():
			var s: Array = DesignEffect.copy_list(_style()["value"])
			if i < s.size():
				s.remove_at(i)
				_set_value(s, "Remove effect"))
		head.add_child(remove)
		_values.add_child(head)
		var blur := _number(float(e.get("blur", 0.0)), "", "fx_blur_amount", func(x): _set_effect_key(i, "blur", x), 0.0)
		blur.tooltip_text = "Blur"
		if DesignEffect.is_shadow(str(e["type"])):
			_values.add_child(_pair(
				_number(float(e.get("x", 0.0)), "X", "", func(x): _set_effect_key(i, "x", x)),
				_number(float(e.get("y", 0.0)), "Y", "", func(x): _set_effect_key(i, "y", x))))
			var spread := _number(float(e.get("spread", 0.0)), "", "fx_spread", func(x): _set_effect_key(i, "spread", x))
			spread.tooltip_text = "Spread"
			_values.add_child(_pair(blur, spread))
			var swatch := ColorPickerButton.new()
			swatch.custom_minimum_size = Vector2(0, 26)
			swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			swatch.focus_mode = Control.FOCUS_NONE
			swatch.color = DesignEffect.color_of(e)
			swatch.color_changed.connect(func(c): _set_effect_key(i, "color", c.to_html(true), true))
			_values.add_child(swatch)
		else:
			_values.add_child(blur)


func _set_effect_key(i: int, key: String, value: Variant, merge := false) -> void:
	var s: Array = DesignEffect.copy_list(_style()["value"])
	if i >= s.size():
		return
	s[i][key] = value
	_set_value(DesignEffect.normalize_list(s), "Edit effect style", merge)


func _edit_effect(i: int, fn: Callable, merge := false) -> void:
	var s: Array = DesignEffect.copy_list(_style()["value"])
	if i >= s.size():
		return
	s[i] = fn.call(s[i])
	_set_value(s, "Edit effect style", merge)


# --- Grid styles --------------------------------------------------------------

func _build_grids(grids: Array) -> void:
	var add := ToolbarButton.new("plus", "Add layout guide", Vector2(24, 24))
	add.pressed.connect(func():
		var s := LayoutGrid.copy_list(_style()["value"])
		s.insert(0, LayoutGrid.create())
		_set_value(s, "Add layout guide"))
	_caption("Layout guides", add)
	for i in grids.size():
		var g: Dictionary = grids[i]
		var pattern := str(g["pattern"])
		var head := HBoxContainer.new()
		var kinds := []
		for p in LayoutGrid.PATTERNS:
			kinds.append([p, LayoutGrid.label(p)])
		head.add_child(_option(kinds, pattern, func(m): _edit_grid(i, func(x): return LayoutGrid.change_pattern(x, m))))
		var remove := ToolbarButton.new("minus", "Remove", Vector2(24, 24))
		remove.pressed.connect(func():
			var s := LayoutGrid.copy_list(_style()["value"])
			if i < s.size():
				s.remove_at(i)
				_set_value(s, "Remove layout guide"))
		head.add_child(remove)
		_values.add_child(head)
		if pattern == LayoutGrid.GRID:
			var size := _number(float(g["size"]), "", "grid_grid", func(x): _set_grid_key(i, "size", x), 1.0)
			size.tooltip_text = "Size"
			_values.add_child(size)
		else:
			var count := _number(float(g["count"]), "", "txt:#", func(x): _set_grid_key(i, "count", x), 0.0)
			count.tooltip_text = "Count (0 for Auto)"
			if int(g["count"]) == 0:
				count.text = "Auto"
			var gutter := _number(float(g["gutter"]), "", "gap_h" if pattern == LayoutGrid.COLUMNS else "gap_v", func(x): _set_grid_key(i, "gutter", x), 0.0)
			gutter.tooltip_text = "Gutter"
			_values.add_child(_pair(count, gutter))
			var margin := _number(float(g["margin"]), "", "txt:M", func(x): _set_grid_key(i, "margin", x), 0.0)
			margin.tooltip_text = "Margin"
			var section := _number(float(g["section"]), "", "txt:W" if pattern == LayoutGrid.COLUMNS else "txt:H", func(x): _set_grid_key(i, "section", x), 1.0)
			section.tooltip_text = "Width" if pattern == LayoutGrid.COLUMNS else "Height"
			_values.add_child(_pair(margin, section))
		var swatch := ColorPickerButton.new()
		swatch.custom_minimum_size = Vector2(0, 26)
		swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		swatch.focus_mode = Control.FOCUS_NONE
		swatch.color = LayoutGrid.color_of(g)
		swatch.color_changed.connect(func(c): _set_grid_key(i, "color", c.to_html(true), true))
		_values.add_child(swatch)


func _set_grid_key(i: int, key: String, value: Variant, merge := false) -> void:
	_edit_grid(i, func(g):
		g[key] = value
		return g, merge)


func _edit_grid(i: int, fn: Callable, merge := false) -> void:
	var s := LayoutGrid.copy_list(_style()["value"])
	if i >= s.size():
		return
	s[i] = LayoutGrid.normalize(fn.call(s[i]))
	_set_value(s, "Edit grid style", merge)
