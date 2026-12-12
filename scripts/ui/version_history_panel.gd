class_name VersionHistoryPanel
extends VBoxContainer
## The version history, shown in the right sidebar in place of the Design
## and Prototype tabs. A header with the title, a button to save a named
## version, a filter menu and a close button; then the timeline, newest
## first: the current version, then named versions (title, description,
## time) and autosaves (time only). Runs of autosaves fold into one
## "N autosave versions" row that expands on click.
##
## Clicking a version previews it; each row's "…" button (or a right-click)
## opens Name this version / Edit version info, Restore this version,
## Duplicate and Delete version info.

## `id` is "" for the current version.
signal version_selected(id: String)
signal save_requested
signal close_requested
## action is "edit_info", "restore", "duplicate" or "delete_info".
signal action_requested(id: String, action: String)

const CURRENT := ""
const ROW_SELECTED := Color("#e2f0fe")

var state: AppState
## The version being previewed, CURRENT for the editable document.
var selected_id := CURRENT
## Shows autosaves (otherwise only named versions).
var show_autosaves := true
## Group key (id of a run's newest autosave) -> expanded.
var _expanded := {}
var _list: VBoxContainer
var _menu: PopupMenu
var _menu_id := ""
var _filter_menu: PopupMenu
var _rows := {}


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)
	_build()
	state.history_changed.connect(refresh)
	refresh()


func _build() -> void:
	var header := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		header.add_theme_constant_override("margin_" + side, 8)
	header.add_theme_constant_override("margin_left", 16)
	add_child(header)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	header.add_child(row)
	var title := Label.new()
	title.text = "Version history"
	title.theme_type_variation = "SectionLabel"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.custom_minimum_size = Vector2(0, 32)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title)
	var add := ToolbarButton.new("plus", "Save to version history (%s)" % Commands.shortcut_text("save_version"), Vector2(28, 32))
	add.name = "SaveVersion"
	add.pressed.connect(func(): save_requested.emit())
	row.add_child(add)
	var filter := ToolbarButton.new("chevron_down", "Filter versions", Vector2(24, 32))
	filter.icon_size = 12
	row.add_child(filter)
	_filter_menu = PopupMenu.new()
	_filter_menu.add_check_item("Show autosave versions", 0)
	_filter_menu.set_item_checked(0, show_autosaves)
	_filter_menu.id_pressed.connect(func(_i): set_show_autosaves(not show_autosaves))
	filter.add_child(_filter_menu)
	filter.pressed.connect(func():
		_filter_menu.reset_size()
		_filter_menu.popup(Rect2i(Vector2i(filter.get_screen_position() + Vector2(0, filter.size.y)), Vector2i.ZERO)))
	var close := ToolbarButton.new("close", "Close version history", Vector2(28, 32))
	close.name = "Close"
	close.pressed.connect(func(): close_requested.emit())
	row.add_child(close)
	add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	scroll.add_child(margin)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	margin.add_child(_list)

	_menu = PopupMenu.new()
	_menu.id_pressed.connect(func(i):
		var action: String = ["edit_info", "restore", "duplicate", "delete_info"][i]
		action_requested.emit(_menu_id, action))
	add_child(_menu)


func set_show_autosaves(on: bool) -> void:
	show_autosaves = on
	_filter_menu.set_item_checked(0, on)
	refresh()


func select(id: String) -> void:
	selected_id = id
	refresh()


## The row for a version (CURRENT for the current version), or null.
func get_row(id: String) -> Control:
	return _rows.get(id)


## Rows from top to bottom as [kind, id or group key] pairs, kind being
## "current", "named", "auto" or "group". For tests.
func get_entries() -> Array:
	var out := []
	for child in _list.get_children():
		if child.has_meta("entry"):
			out.append(child.get_meta("entry"))
	return out


func refresh() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows = {}
	var current := _row(CURRENT, "Current version", "Unsaved changes" if state.is_dirty() else "", "", false)
	current.set_meta("entry", ["current", CURRENT])
	_list.add_child(current)
	# Runs of autosaves between named versions fold into groups.
	var runs := []
	for v in state.history.newest_first():
		if v["kind"] == VersionHistory.KIND_NAMED:
			runs.append(v)
		elif not show_autosaves:
			continue
		elif not runs.is_empty() and runs[-1] is Array:
			runs[-1].append(v)
		else:
			runs.append([v])
	for item in runs:
		if item is Dictionary:
			_list.add_child(_version_row(item))
		elif item.size() == 1:
			_list.add_child(_version_row(item[0]))
		else:
			var key: String = item[0]["id"]
			var has_selected: bool = item.any(func(v): return v["id"] == selected_id)
			var open: bool = _expanded.get(key, has_selected)
			_list.add_child(_group_row(key, item.size(), open))
			if open:
				for v in item:
					var r := _version_row(v)
					r.get_child(0).add_theme_constant_override("margin_left", 22)
					_list.add_child(r)


func _version_row(v: Dictionary) -> Control:
	var named: bool = v["kind"] == VersionHistory.KIND_NAMED
	var title: String = state.version_label(v)
	var lines := []
	if named and v["description"] != "":
		lines.append(v["description"])
	if v.get("note", "") != "":
		lines.append(v["note"])
	if named:
		lines.append(VersionHistory.format_time(float(v["time"])))
	var r := _row(v["id"], title, "\n".join(lines), v["id"], named)
	r.set_meta("entry", ["named" if named else "auto", v["id"]])
	return r


func _row(id: String, title: String, detail: String, menu_id: String, bold: bool) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	var selected := id == selected_id
	var normal := UiTheme.box(ROW_SELECTED if selected else Color(0, 0, 0, 0), 6, 0, 0)
	var hover := UiTheme.box(ROW_SELECTED if selected else UiTheme.HOVER, 6, 0, 0)
	panel.add_theme_stylebox_override("panel", normal)
	panel.mouse_entered.connect(func(): panel.add_theme_stylebox_override("panel", hover))
	panel.mouse_exited.connect(func(): panel.add_theme_stylebox_override("panel", normal))
	var margin := MarginContainer.new()
	margin.mouse_filter = MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 4)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	panel.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_IGNORE
	margin.add_child(row)
	var texts := VBoxContainer.new()
	texts.mouse_filter = MOUSE_FILTER_IGNORE
	texts.size_flags_horizontal = SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 1)
	row.add_child(texts)
	var label := Label.new()
	label.name = "Title"
	label.text = title
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if bold or id == CURRENT:
		label.theme_type_variation = "SectionLabel"
	texts.add_child(label)
	if detail != "":
		var sub := Label.new()
		sub.name = "Detail"
		sub.text = detail
		sub.theme_type_variation = "SecondaryLabel"
		sub.mouse_filter = MOUSE_FILTER_IGNORE
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub.custom_minimum_size = Vector2(120, 0)
		texts.add_child(sub)
	if menu_id != "":
		var more := ToolbarButton.new("more", "Version actions", Vector2(24, 24))
		more.name = "More"
		more.size_flags_vertical = SIZE_SHRINK_BEGIN
		more.pressed.connect(func(): open_menu(menu_id, more.get_screen_position() + Vector2(0, more.size.y)))
		row.add_child(more)
	panel.gui_input.connect(func(e: InputEvent):
		var mb := e as InputEventMouseButton
		if mb == null or not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			version_selected.emit(id)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and menu_id != "":
			open_menu(menu_id, panel.get_screen_transform() * mb.position))
	_rows[id] = panel
	return panel


func _group_row(key: String, count: int, open: bool) -> Control:
	var b := Button.new()
	b.flat = true
	b.focus_mode = FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = "%d autosave versions" % count
	b.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
	b.custom_minimum_size = Vector2(0, 28)
	b.tooltip_text = "Hide autosave versions" if open else "Show autosave versions"
	var chevron := ToolbarButton.new("chevron_down" if open else "chevron_right", "", Vector2(16, 28))
	chevron.icon_size = 10
	chevron.mouse_filter = MOUSE_FILTER_IGNORE
	b.add_child(chevron)
	b.add_theme_constant_override("h_separation", 0)
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(0, 0, 0, 0), 6, 18, 0))
	b.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.HOVER, 6, 18, 0))
	b.add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.HOVER, 6, 18, 0))
	b.pressed.connect(func():
		_expanded[key] = not open
		refresh.call_deferred())
	b.set_meta("entry", ["group", key])
	b.name = "Group"
	return b


## Toggles a folded run of autosaves; `key` is its newest autosave's id.
func toggle_group(key: String) -> void:
	for child in _list.get_children():
		if child.get_meta("entry", []) == ["group", key]:
			(child as Button).pressed.emit()
			refresh()
			return


func open_menu(id: String, screen_position: Vector2) -> void:
	var v := state.history.get_version(id)
	if v.is_empty():
		return
	var named: bool = v["kind"] == VersionHistory.KIND_NAMED
	_menu_id = id
	_menu.clear()
	_menu.add_item("Edit version info" if named else "Name this version", 0)
	_menu.add_separator()
	_menu.add_item("Restore this version", 1)
	_menu.add_item("Duplicate", 2)
	if named:
		_menu.add_separator()
		_menu.add_item("Delete version info", 3)
	_menu.reset_size()
	_menu.popup(Rect2i(Vector2i(screen_position), Vector2i.ZERO))
