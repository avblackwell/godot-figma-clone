class_name PropertiesPanel
extends VBoxContainer
## The design panel: page settings when nothing is selected, otherwise the
## selection's position, size, appearance, fill and stroke.
##
## X/Y/W/H describe the selection's bounding box, so they work the same for
## one layer or many. Number fields scrub live and commit one undo step.

var state: AppState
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
var _fill_section: VBoxContainer
var _fill_row: HBoxContainer
var _fill_swatch: ColorPickerButton
var _fill_hex: LineEdit
var _fill_toggle: ToolbarButton
var _stroke_rows: VBoxContainer
var _stroke_swatch: ColorPickerButton
var _stroke_hex: LineEdit
var _stroke_toggle: ToolbarButton
var _updating := false
var _refresh_queued := false
var _scrub_before := {}
var _color_before := {}
var _background_before := Color()


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)

	var tab_row := MarginContainer.new()
	_margins(tab_row, 16, 10, 16, 8)
	_title = Label.new()
	_title.text = "Design"
	_title.theme_type_variation = "SectionLabel"
	tab_row.add_child(_title)
	add_child(tab_row)
	add_child(HSeparator.new())

	_build_page_section()
	_build_selection_section()

	state.selection_changed.connect(_queue_refresh)
	state.document.changed.connect(_queue_refresh)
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
	_margins(margin, 16, 10, 12, 12)
	parent.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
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


func _paint_row(swatch: ColorPickerButton, hex: LineEdit, opacity_key: String, key: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	swatch.custom_minimum_size = Vector2(28, 28)
	swatch.edit_alpha = false
	swatch.focus_mode = FOCUS_NONE
	swatch.flat = true
	swatch.pressed.connect(_on_color_opened)
	swatch.color_changed.connect(_on_color_live.bind(key))
	swatch.popup_closed.connect(_on_color_closed.bind(key))
	row.add_child(swatch)
	hex.size_flags_horizontal = SIZE_EXPAND_FILL
	hex.custom_minimum_size = Vector2(0, 28)
	hex.select_all_on_focus = true
	hex.text_submitted.connect(func(_t): _on_hex_committed(hex, key); hex.release_focus())
	hex.focus_exited.connect(func(): _on_hex_committed(hex, key))
	row.add_child(hex)
	var opacity := _number(opacity_key, "", "opacity", 0.0, "%")
	opacity.max_value = 100.0
	opacity.custom_minimum_size = Vector2(72, 28)
	opacity.size_flags_horizontal = SIZE_SHRINK_END
	row.add_child(opacity)
	return row


func _build_page_section() -> void:
	_page_section = VBoxContainer.new()
	_page_section.add_theme_constant_override("separation", 0)
	add_child(_page_section)
	var box := _section(_page_section, "Page")
	_background_swatch = ColorPickerButton.new()
	_background_hex = LineEdit.new()
	_background_swatch.custom_minimum_size = Vector2(28, 28)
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

	var position_box := _section(_selection_section, "Position")
	position_box.add_child(_pair(_number("x", "X"), _number("y", "Y")))

	var layout_box := _section(_selection_section, "Layout")
	layout_box.add_child(_pair(_number("width", "W", "", 0.0), _number("height", "H", "", 0.0)))

	var appearance_box := _section(_selection_section, "Appearance")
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

	_fill_toggle = ToolbarButton.new("plus", "Add fill", Vector2(24, 24))
	_fill_toggle.pressed.connect(_on_paint_toggle.bind("fill"))
	_fill_section = _section(_selection_section, "Fill", _fill_toggle)
	_fill_swatch = ColorPickerButton.new()
	_fill_hex = LineEdit.new()
	_fill_row = _paint_row(_fill_swatch, _fill_hex, "fill_opacity", "fill")
	_fill_section.add_child(_fill_row)

	_stroke_toggle = ToolbarButton.new("plus", "Add stroke", Vector2(24, 24))
	_stroke_toggle.pressed.connect(_on_paint_toggle.bind("stroke"))
	var stroke_box := _section(_selection_section, "Stroke", _stroke_toggle)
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
	if nodes.is_empty():
		_title.text = "Design"
		_background_swatch.color = state.document.background
		if not _background_hex.has_focus():
			_background_hex.text = _hex(state.document.background)
		_updating = false
		return

	var first: DesignNode = nodes[0]
	_title.text = ("Arrow" if first.is_arrow() else DesignNode.type_label(first.type)) if nodes.size() == 1 else "%d layers" % nodes.size()
	var editable := nodes.any(func(n): return not n.locked)
	for f in _fields.values():
		f.editable = editable
		f.queue_redraw()

	var bounds := state.get_selection_bounds(false)
	_fields["x"].set_value(bounds.position.x)
	_fields["y"].set_value(bounds.position.y)
	_fields["width"].set_value(bounds.size.x)
	_fields["height"].set_value(bounds.size.y)
	_set_field("opacity", nodes, func(n): return n.opacity * 100.0)
	_set_field("corner_radius", nodes, func(n): return n.corner_radius)
	_radius_field.visible = nodes.all(func(n): return n.type in [DesignNode.TYPE_RECT, DesignNode.TYPE_POLYGON, DesignNode.TYPE_STAR])
	var shapes_only := nodes.all(func(n): return n.type in [DesignNode.TYPE_POLYGON, DesignNode.TYPE_STAR])
	var stars_only := nodes.all(func(n): return n.type == DesignNode.TYPE_STAR)
	_shape_row.visible = shapes_only
	_ratio_field.visible = stars_only
	_ratio_spacer.visible = not stars_only
	if shapes_only:
		_set_field("point_count", nodes, func(n): return float(n.point_count))
		if stars_only:
			_set_field("star_ratio", nodes, func(n): return n.star_ratio * 100.0)

	var has_fill := nodes.any(func(n): return n.fill.a > 0.0)
	var lines_only := nodes.all(func(n): return n.type == DesignNode.TYPE_LINE)
	_fill_section.get_parent().visible = not lines_only
	_fill_section.get_parent().get_parent().get_child(_fill_section.get_parent().get_index() + 1).visible = not lines_only
	_fill_row.visible = has_fill
	_fill_toggle.icon_name = "minus" if has_fill else "plus"
	_fill_toggle.tooltip_text = "Remove fill" if has_fill else "Add fill"
	_fill_toggle.queue_redraw()
	if has_fill:
		var c: Color = nodes.filter(func(n): return n.fill.a > 0.0)[0].fill
		_fill_swatch.color = Color(c, 1.0)
		if not _fill_hex.has_focus():
			_fill_hex.text = _hex(c)
		_set_field("fill_opacity", nodes, func(n): return n.fill.a * 100.0)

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
	_scrub_before = state.snapshot(state.get_editable_ids())


func _on_field_scrubbed(value: float, key: String) -> void:
	if _scrub_before.is_empty():
		return
	var after := _compute(key, value, _scrub_before)
	for id in after:
		state.document.set_node_props(id, after[id])


func _on_field_committed(value: float, key: String) -> void:
	if _updating:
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
		var before := state.snapshot(state.get_editable_ids())
		state.commit_props(label, before, _compute(key, value, before))
	_queue_refresh()


## The full after-state for `key` set to `value`, starting from `before`.
func _compute(key: String, value: float, before: Dictionary) -> Dictionary:
	var after := {}
	var bounds := AppState.snapshot_bounds(before)
	var target := bounds
	match key:
		"x":
			target.position.x = value
		"y":
			target.position.y = value
		"width":
			target.size.x = maxf(value, 0.0)
		"height":
			target.size.y = maxf(value, 0.0)
	for id in before:
		var d: Dictionary = before[id].duplicate()
		match key:
			"x", "y", "width", "height":
				d.merge(AppState.map_props(before[id], bounds, target), true)
			"opacity":
				d["opacity"] = value / 100.0
			"corner_radius", "stroke_width":
				d[key] = value
			"point_count":
				d[key] = clampi(roundi(value), DesignNode.MIN_POINTS, DesignNode.MAX_POINTS)
			"star_ratio":
				d[key] = clampf(value / 100.0, DesignNode.MIN_STAR_RATIO, 1.0)
			"fill_opacity", "stroke_opacity":
				var paint := "fill" if key == "fill_opacity" else "stroke"
				var c := DesignNode.parse_color(d[paint], Color.BLACK)
				if c.a > 0.0:
					c.a = clampf(value / 100.0, 0.0, 1.0)
					d[paint] = c.to_html(true)
		after[id] = d
	return after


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


func _on_paint_toggle(key: String) -> void:
	var nodes := state.get_selected_nodes().filter(func(n): return not n.locked)
	if nodes.is_empty():
		return
	var has_paint := nodes.any(func(n): return (n.fill if key == "fill" else n.stroke).a > 0.0)
	var ids := nodes.map(func(n): return n.id)
	if has_paint:
		state.set_props(ids, {key: Color(0, 0, 0, 0).to_html(true)}, "Remove " + key)
	else:
		var color := DesignNode.DEFAULT_FILL if key == "fill" else Color.BLACK
		state.set_props(ids, {key: color.to_html(true)}, "Add " + key)


func _on_color_opened() -> void:
	_color_before = state.snapshot(state.get_editable_ids())


func _on_color_live(color: Color, key: String) -> void:
	for id in _color_before:
		var old := DesignNode.parse_color(_color_before[id][key], Color.BLACK)
		var c := Color(color, old.a if old.a > 0.0 else 1.0)
		state.document.set_node_props(id, {key: c.to_html(true)})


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
	var before := state.snapshot(state.get_editable_ids())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var old := DesignNode.parse_color(d[key], Color.BLACK)
		d[key] = Color(picked, old.a if old.a > 0.0 else 1.0).to_html(true)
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
