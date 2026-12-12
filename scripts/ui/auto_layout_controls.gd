class_name AutoLayoutControls
extends RefCounted
## The auto layout parts of the design panel's Layout section: the add /
## remove button in its header, the direction buttons above W and H, the
## resizing menus below them (fixed, hug contents, fill container), and for
## auto layout frames the alignment box, gap and padding. The section is
## titled "Auto layout" while the selection is all auto layout frames.
##
## Every edit is one undo step that also records what the new layout moved
## (AppState.set_layout_props), and number fields scrub live.

const SIZING_LABELS := {
	DesignNode.SIZING_FIXED: "Fixed",
	DesignNode.SIZING_HUG: "Hug",
	DesignNode.SIZING_FILL: "Fill",
}
const LIMIT_KEYS := ["min_width", "max_width", "min_height", "max_height"]
const LIMIT_LABELS := {"min_width": "Min W", "max_width": "Max W", "min_height": "Min H", "max_height": "Max H"}
const LIMIT_NAMES := {"min_width": "min width", "max_width": "max width", "min_height": "min height", "max_height": "max height"}
## Items of the auto layout settings menu, by id.
const SETTING_STROKES_EXCLUDED := 0
const SETTING_STROKES_INCLUDED := 1
const SETTING_LAST_ON_TOP := 2
const SETTING_FIRST_ON_TOP := 3
const SETTING_BASELINE := 4
const SIZING_MENU_LABELS := {
	DesignNode.SIZING_FIXED: ["Fixed width", "Fixed height"],
	DesignNode.SIZING_HUG: ["Hug contents", "Hug contents"],
	DesignNode.SIZING_FILL: ["Fill container", "Fill container"],
}

var state: AppState
## Goes in the section header: adds or removes auto layout.
var header_button: ToolbarButton
var direction_row: Control
var sizing_row: HBoxContainer
var auto_rows: VBoxContainer
## Min and max width (left) and height (right), shown for the ones set.
var limits_row: HBoxContainer
## Opens the auto layout settings menu (strokes, canvas stacking, baseline).
var settings_button: ToolbarButton
var settings_menu: PopupMenu
var alignment: AlignmentGrid
var fields := {}
var _title: Label
var _direction := {}
var _sizing_buttons: Array = []
var _sizing_menu: PopupMenu
var _sizing_axis := true
var _gap_auto: ToolbarButton
var _counter_auto: ToolbarButton
var _limit_columns: Array = []
var _counter_row: Control
var _padding_pair: HBoxContainer
var _padding_sides: GridContainer
var _sides_button: ToolbarButton
var _show_sides := false
var _before := {}
var _updating := false


func _init(p_state: AppState) -> void:
	state = p_state
	header_button = ToolbarButton.new("auto_layout", "", Vector2(24, 24))
	header_button.pressed.connect(func():
		if _frames().is_empty() or not _all_auto():
			state.add_auto_layout()
		else:
			state.remove_auto_layout())


## Puts the controls into the Layout section `box`, around its W/H row.
func attach(box: VBoxContainer, size_row: Control) -> void:
	_title = box.get_child(0).get_child(0)
	direction_row = _build_direction()
	box.add_child(direction_row)
	box.move_child(direction_row, size_row.get_index())
	sizing_row = _build_sizing()
	box.add_child(sizing_row)
	box.move_child(sizing_row, size_row.get_index() + 1)
	limits_row = _build_limits()
	box.add_child(limits_row)
	box.move_child(limits_row, sizing_row.get_index() + 1)
	auto_rows = _build_auto_rows()
	box.add_child(auto_rows)
	box.move_child(auto_rows, limits_row.get_index() + 1)


# --- Building ---------------------------------------------------------------

func _build_direction() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 2))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	panel.add_child(row)
	for entry in [["vertical", "layout_vertical", "Vertical layout"], ["horizontal", "layout_horizontal", "Horizontal layout"], ["wrap", "layout_wrap", "Wrap"]]:
		var b := ToolbarButton.new(entry[1], entry[2], Vector2(24, 24))
		b.segment = true
		b.icon_size = 14
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(set_direction.bind(entry[0]))
		row.add_child(b)
		_direction[entry[0]] = b
	return panel


func _build_sizing() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for horizontal in [true, false]:
		var b := DropdownField.new("Horizontal resizing" if horizontal else "Vertical resizing")
		b.pressed.connect(_open_sizing_menu.bind(horizontal, b))
		row.add_child(b)
		_sizing_buttons.append(b)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(26, 0)
	row.add_child(spacer)
	_sizing_menu = PopupMenu.new()
	_sizing_menu.index_pressed.connect(func(i): _sizing_menu_pick(str(_sizing_menu.get_item_metadata(i))))
	row.add_child(_sizing_menu)
	return row


func _build_limits() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for keys in [["min_width", "max_width"], ["min_height", "max_height"]]:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 6)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for key in keys:
			var f := NumberField.new(LIMIT_LABELS[key])
			f.label_width = 46.0
			f.min_value = 0.0
			f.tooltip_text = LIMIT_NAMES[key].capitalize()
			f.scrub_started.connect(func(): _before = state.capture())
			f.value_scrubbed.connect(func(v): _apply_limit_live(key, v))
			f.value_committed.connect(func(v): _commit_limit(key, v))
			fields[key] = f
			col.add_child(f)
		row.add_child(col)
		_limit_columns.append(col)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(26, 0)
	row.add_child(spacer)
	row.visible = false
	return row


func _build_auto_rows() -> VBoxContainer:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	alignment = AlignmentGrid.new()
	alignment.picked.connect(set_alignment)
	top.add_child(alignment)
	var gaps := VBoxContainer.new()
	gaps.add_theme_constant_override("separation", 6)
	gaps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gap_row := HBoxContainer.new()
	gap_row.add_theme_constant_override("separation", 4)
	var gap := _number("layout_gap", "gap_h", 0.0, "Gap between items")
	gap.min_value = -1.0e7
	gap_row.add_child(gap)
	_gap_auto = ToolbarButton.new("gap_auto", "Auto gap: space between", Vector2(26, 26))
	_gap_auto.pressed.connect(func(): set_props({"layout_gap_auto": not _gap_auto.active}, "Change gap"))
	gap_row.add_child(_gap_auto)
	gaps.add_child(gap_row)
	var counter := _number("layout_counter_gap", "gap_v", 0.0, "Gap between rows")
	_counter_row = HBoxContainer.new()
	_counter_row.add_theme_constant_override("separation", 4)
	_counter_row.add_child(counter)
	_counter_auto = ToolbarButton.new("gap_auto_v", "Auto gap between rows: space between", Vector2(26, 26))
	_counter_auto.pressed.connect(func(): set_props({"layout_counter_gap_auto": not _counter_auto.active}, "Change gap between rows"))
	_counter_row.add_child(_counter_auto)
	gaps.add_child(_counter_row)
	top.add_child(gaps)
	rows.add_child(top)

	_padding_pair = HBoxContainer.new()
	_padding_pair.add_theme_constant_override("separation", 8)
	_padding_pair.add_child(_number("padding_h", "padding_h", 0.0, "Horizontal padding"))
	_padding_pair.add_child(_number("padding_v", "padding_v", 0.0, "Vertical padding"))
	_sides_button = ToolbarButton.new("padding_sides", "Individual padding", Vector2(26, 26))
	_sides_button.pressed.connect(func():
		_show_sides = not _show_sides
		_sides_button.active = _show_sides
		_padding_sides.visible = _show_sides)
	_padding_pair.add_child(_sides_button)
	settings_button = ToolbarButton.new("more", "Auto layout settings", Vector2(26, 26))
	settings_button.pressed.connect(open_settings)
	_padding_pair.add_child(settings_button)
	settings_menu = PopupMenu.new()
	settings_menu.hide_on_checkable_item_selection = false
	settings_menu.id_pressed.connect(choose_setting)
	_padding_pair.add_child(settings_menu)
	rows.add_child(_padding_pair)
	_padding_sides = GridContainer.new()
	_padding_sides.columns = 2
	_padding_sides.add_theme_constant_override("h_separation", 8)
	_padding_sides.add_theme_constant_override("v_separation", 6)
	for entry in [["padding_left", "padding_left", "Left padding"], ["padding_top", "padding_top", "Top padding"],
			["padding_right", "padding_right", "Right padding"], ["padding_bottom", "padding_bottom", "Bottom padding"]]:
		_padding_sides.add_child(_number(entry[0], entry[1], 0.0, entry[2]))
	_padding_sides.visible = false
	rows.add_child(_padding_sides)
	return rows


func _number(key: String, icon: String, min_value: float, tooltip: String) -> NumberField:
	var f := NumberField.new("", icon)
	f.min_value = min_value
	f.tooltip_text = tooltip
	f.scrub_started.connect(func(): _before = state.capture())
	f.value_scrubbed.connect(func(v): _apply_live(_props_for(key, v)))
	f.value_committed.connect(func(v): _commit(_props_for(key, v), "Change " + tooltip.to_lower()))
	fields[key] = f
	return f


# --- Editing ----------------------------------------------------------------

func _frames() -> Array:
	return state.get_selected_nodes().filter(func(n): return n.has_auto_layout() and not n.locked)


func _all_auto() -> bool:
	var nodes := state.get_selected_nodes()
	return not nodes.is_empty() and nodes.all(func(n): return n.has_auto_layout())


static func _props_for(key: String, value: float) -> Dictionary:
	match key:
		"layout_gap":
			return {"layout_gap": value, "layout_gap_auto": false}
		"layout_counter_gap":
			return {"layout_counter_gap": value, "layout_counter_gap_auto": false}
		"padding_h":
			return {"padding_left": value, "padding_right": value}
		"padding_v":
			return {"padding_top": value, "padding_bottom": value}
	return {key: value}


func _apply_live(props: Dictionary) -> void:
	for frame in _frames():
		state.document.set_node_props(frame.id, props)


func _commit(props: Dictionary, action: String) -> void:
	if _updating:
		return
	if not _before.is_empty():
		var before := _before
		_before = {}
		_apply_live(props)
		state.commit_structure(action, before)
	else:
		set_props(props, action)


func set_props(props: Dictionary, action: String) -> void:
	state.set_layout_props(props, action)


## vertical, horizontal or wrap (a horizontal layout that wraps).
func set_direction(direction: String) -> void:
	var mode := DesignNode.LAYOUT_VERTICAL if direction == "vertical" else DesignNode.LAYOUT_HORIZONTAL
	set_props({"layout_mode": mode, "layout_wrap": direction == "wrap"}, "Change layout direction")


func set_alignment(x: String, y: String) -> void:
	set_props({"layout_align_x": x, "layout_align_y": y}, "Change alignment")


func choose_sizing(horizontal: bool, mode: String) -> void:
	state.set_sizing(horizontal, mode)


func _sizing_menu_pick(meta: String) -> void:
	if meta.begins_with("add:"):
		state.set_size_limit(meta.substr(4))
	elif meta.begins_with("remove:"):
		state.set_size_limit(meta.substr(7), -1.0)
	elif meta == "clear":
		state.clear_size_limits(_sizing_axis)
	else:
		choose_sizing(_sizing_axis, meta)


## True when every selected layer can have a min and max size.
func can_limit() -> bool:
	var nodes := state.get_selected_nodes()
	return not nodes.is_empty() and nodes.all(func(n): return state.can_limit_size(n))


## Entries for the min / max part of the resizing menu on one axis, as
## [label, metadata] pairs.
func limit_menu_entries(horizontal: bool) -> Array:
	if not can_limit():
		return []
	var nodes := state.get_selected_nodes()
	var out := []
	var any := false
	for key in (["min_width", "max_width"] if horizontal else ["min_height", "max_height"]):
		var set_on := nodes.any(func(n): return float(n.get(key)) >= 0.0)
		any = any or set_on
		if set_on:
			out.append(["Remove " + LIMIT_NAMES[key], "remove:" + key])
		else:
			out.append(["Add " + LIMIT_NAMES[key] + "…", "add:" + key])
	if any:
		out.append(["Remove min and max", "clear"])
	return out


func _apply_limit_live(key: String, value: float) -> void:
	for node in state.get_limitable_nodes():
		state.document.set_node_props(node.id, {key: value})


func _commit_limit(key: String, value: float) -> void:
	if _updating:
		return
	if not _before.is_empty():
		var before := _before
		_before = {}
		_apply_limit_live(key, value)
		state.commit_structure("Change " + LIMIT_NAMES[key], before)
	else:
		state.set_size_limit(key, value)


## Opens the auto layout settings menu under its button.
func open_settings() -> void:
	_fill_settings_menu()
	settings_menu.reset_size()
	var at := settings_button.get_screen_position() + Vector2(0, settings_button.size.y + 2)
	settings_menu.popup(Rect2i(Vector2i(at), Vector2i.ZERO))


func _fill_settings_menu() -> void:
	settings_menu.clear()
	var frames := _frames()
	if frames.is_empty():
		return
	var included: bool = frames.all(func(n): return n.layout_strokes_included)
	var excluded: bool = frames.all(func(n): return not n.layout_strokes_included)
	var first: bool = frames.all(func(n): return n.layout_first_on_top)
	var last: bool = frames.all(func(n): return not n.layout_first_on_top)
	settings_menu.add_separator("Strokes")
	settings_menu.add_radio_check_item("Excluded from layout", SETTING_STROKES_EXCLUDED)
	settings_menu.set_item_checked(-1, excluded)
	settings_menu.add_radio_check_item("Included in layout", SETTING_STROKES_INCLUDED)
	settings_menu.set_item_checked(-1, included)
	settings_menu.add_separator("Canvas stacking")
	settings_menu.add_radio_check_item("Last on top", SETTING_LAST_ON_TOP)
	settings_menu.set_item_checked(-1, last)
	settings_menu.add_radio_check_item("First on top", SETTING_FIRST_ON_TOP)
	settings_menu.set_item_checked(-1, first)
	if frames.all(func(n): return n.is_horizontal_layout()):
		settings_menu.add_separator("Alignment")
		settings_menu.add_check_item("Align text baseline", SETTING_BASELINE)
		settings_menu.set_item_checked(-1, frames.all(func(n): return n.layout_align_baseline))


## Applies one item of the auto layout settings menu (SETTING_*).
func choose_setting(id: int) -> void:
	match id:
		SETTING_STROKES_EXCLUDED, SETTING_STROKES_INCLUDED:
			set_props({"layout_strokes_included": id == SETTING_STROKES_INCLUDED}, "Change stroke layout")
		SETTING_LAST_ON_TOP, SETTING_FIRST_ON_TOP:
			set_props({"layout_first_on_top": id == SETTING_FIRST_ON_TOP}, "Change canvas stacking")
		SETTING_BASELINE:
			var on := not _frames().all(func(n): return n.layout_align_baseline)
			set_props({"layout_align_baseline": on}, "Align text baseline" if on else "Stop aligning text baseline")
	if settings_menu.visible:
		_fill_settings_menu()


## Sizing choices every selected layer has on one axis.
func sizing_choices(horizontal: bool) -> Array:
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		return []
	var out: Array = state.sizing_options(nodes[0], horizontal)
	for n in nodes:
		var own := state.sizing_options(n, horizontal)
		out = out.filter(func(m): return own.has(m))
	return out


func _open_sizing_menu(horizontal: bool, anchor: Control) -> void:
	_sizing_axis = horizontal
	_sizing_menu.clear()
	for mode in sizing_choices(horizontal):
		_sizing_menu.add_item(SIZING_MENU_LABELS[mode][0 if horizontal else 1])
		_sizing_menu.set_item_metadata(_sizing_menu.item_count - 1, mode)
	var limits := limit_menu_entries(horizontal)
	if not limits.is_empty():
		_sizing_menu.add_separator()
		for entry in limits:
			_sizing_menu.add_item(entry[0])
			_sizing_menu.set_item_metadata(_sizing_menu.item_count - 1, entry[1])
	_sizing_menu.reset_size()
	_sizing_menu.popup(Rect2i(Vector2i(anchor.get_screen_position() + Vector2(0, anchor.size.y + 2)), Vector2i.ZERO))


# --- Refresh ----------------------------------------------------------------

func refresh(nodes: Array) -> void:
	_updating = true
	var auto := not nodes.is_empty() and nodes.all(func(n): return n.has_auto_layout())
	_title.text = "Auto layout" if auto else "Layout"
	header_button.icon_name = "minus" if auto else "auto_layout"
	header_button.tooltip_text = "%s (%s)" % [Commands.label("remove_auto_layout"), Commands.shortcut_text("remove_auto_layout")] if auto \
		else "%s (%s)" % [Commands.label("add_auto_layout"), Commands.shortcut_text("add_auto_layout")]
	header_button.queue_redraw()
	direction_row.visible = auto
	auto_rows.visible = auto

	var any_choice := false
	for i in 2:
		var horizontal := i == 0
		var choices := sizing_choices(horizontal)
		var b: DropdownField = _sizing_buttons[i]
		b.disabled = choices.size() < 2 and not can_limit()
		any_choice = any_choice or choices.size() > 1 or can_limit()
		var modes := {}
		for n in nodes:
			modes[n.get_sizing(horizontal)] = true
		var mode: String = modes.keys()[0] if modes.size() == 1 else ""
		b.text = "Mixed" if mode == "" else SIZING_LABELS[mode]
	sizing_row.visible = any_choice
	_refresh_limits(nodes)

	if auto:
		var first: DesignNode = nodes[0]
		var direction := "wrap" if first.layout_wrap and first.is_horizontal_layout() else ("horizontal" if first.is_horizontal_layout() else "vertical")
		var same_direction := nodes.all(func(n): return n.layout_mode == first.layout_mode and n.layout_wrap == first.layout_wrap)
		for key in _direction:
			_direction[key].active = same_direction and key == direction
		var same_align := nodes.all(func(n): return n.layout_align_x == first.layout_align_x and n.layout_align_y == first.layout_align_y and n.layout_gap_auto == first.layout_gap_auto)
		alignment.set_state(first.layout_align_x, first.layout_align_y, first.is_horizontal_layout(), first.layout_gap_auto, not same_align)
		_gap_auto.active = nodes.all(func(n): return n.layout_gap_auto)
		var gap: NumberField = fields["layout_gap"]
		gap.icon_name = "gap_h" if first.is_horizontal_layout() else "gap_v"
		gap.queue_redraw()
		if _gap_auto.active:
			if not gap.has_focus():
				gap.text = "Auto"
		else:
			_set_field("layout_gap", nodes, func(n): return n.layout_gap)
		_counter_row.visible = nodes.all(func(n): return n.layout_wrap)
		_counter_auto.active = nodes.all(func(n): return n.layout_counter_gap_auto)
		var counter: NumberField = fields["layout_counter_gap"]
		if _counter_auto.active:
			if not counter.has_focus():
				counter.text = "Auto"
		else:
			_set_field("layout_counter_gap", nodes, func(n): return n.layout_counter_gap)
		_set_field("padding_h", nodes, func(n): return n.padding_left if is_equal_approx(n.padding_left, n.padding_right) else NAN)
		_set_field("padding_v", nodes, func(n): return n.padding_top if is_equal_approx(n.padding_top, n.padding_bottom) else NAN)
		for key in ["padding_left", "padding_top", "padding_right", "padding_bottom"]:
			_set_field(key, nodes, func(n): return n.get(key))
		var uneven := nodes.any(func(n): return not is_equal_approx(n.padding_left, n.padding_right) or not is_equal_approx(n.padding_top, n.padding_bottom))
		if uneven and not _show_sides:
			_show_sides = true
		_sides_button.active = _show_sides
		_padding_sides.visible = _show_sides
	_updating = false


## Shows the min / max fields that any selected layer uses.
func _refresh_limits(nodes: Array) -> void:
	var limitable := not nodes.is_empty() and nodes.all(func(n): return state.can_limit_size(n))
	var shown := false
	for col in 2:
		var col_shown := false
		for key in (["min_width", "max_width"] if col == 0 else ["min_height", "max_height"]):
			var f: NumberField = fields[key]
			var used: bool = limitable and nodes.any(func(n): return float(n.get(key)) >= 0.0)
			f.visible = used
			col_shown = col_shown or used
			if used:
				var v := float(nodes[0].get(key))
				if nodes.all(func(n): return is_equal_approx(float(n.get(key)), v)) and v >= 0.0:
					f.set_value(v)
				else:
					f.set_mixed()
		_limit_columns[col].modulate.a = 1.0 if col_shown else 0.0
		shown = shown or col_shown
	limits_row.visible = shown


func _set_field(key: String, nodes: Array, getter: Callable) -> void:
	var f: NumberField = fields[key]
	var v: float = getter.call(nodes[0])
	for n in nodes:
		var other: float = getter.call(n)
		if is_nan(v) or is_nan(other) or not is_equal_approx(other, v):
			f.set_mixed()
			return
	f.set_value(v)
