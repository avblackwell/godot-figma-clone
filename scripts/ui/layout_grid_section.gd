class_name LayoutGridSection
extends VBoxContainer
## The Layout guide section of the design panel, shown for frames: one row
## per layout grid with a settings button, its summary, a show/hide toggle
## and a remove button, and a + in the header that adds a 10 px uniform grid.
## The settings button opens a LayoutGridPopover.
##
## With several frames selected the rows edit all of them when their grids
## match; otherwise the section says the grids are mixed and + replaces them.
##
## The styles button picks or creates a grid style. While the frames use one,
## the section shows the style's name instead of the rows, with a button to
## detach it.

## The styles button was pressed or the style row clicked.
signal style_requested(anchor: Vector2)
signal style_edit_requested(style_id: String, anchor: Vector2)

var state: AppState
## Grid style every selected frame uses, or "".
var style_id := ""
var _style_button: ToolbarButton
var _style_row: HBoxContainer
var _style_name: Button
var _rows: VBoxContainer
var _mixed_label: Label
var _add_button: ToolbarButton
var _popover: LayoutGridPopover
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
	title.text = "Layout guide"
	title.theme_type_variation = "SectionLabel"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	_style_button = ToolbarButton.new("styles", "Grid styles", Vector2(24, 24))
	_style_button.pressed.connect(func(): style_requested.emit(_anchor()))
	header.add_child(_style_button)
	_add_button = ToolbarButton.new("plus", "Add layout guide", Vector2(24, 24))
	_add_button.pressed.connect(add_grid)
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
	preview.draw.connect(func(): Icons.draw(preview, "style_grid", Rect2(4, 4, 16, 16), UiTheme.TEXT))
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
	detach.pressed.connect(func(): state.detach_style("grid_style_id"))
	_style_row.add_child(detach)
	_style_row.visible = false
	box.add_child(_style_row)

	_mixed_label = Label.new()
	_mixed_label.text = "Click + to replace mixed layout guides"
	_mixed_label.theme_type_variation = "SecondaryLabel"
	box.add_child(_mixed_label)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 2)
	box.add_child(_rows)
	add_child(HSeparator.new())

	_popover = LayoutGridPopover.new()
	_popover.section = self
	add_child(_popover)

	state.selection_changed.connect(_on_selection_changed)
	state.document.changed.connect(_queue_refresh)
	state.document.library_changed.connect(_queue_refresh)
	_refresh()


func _anchor() -> Vector2:
	return get_global_rect().position


# --- Reading ----------------------------------------------------------------

func _frames() -> Array:
	return state.get_selected_nodes().filter(func(n): return n.is_frame())


func _editable_frames() -> Array:
	return _frames().filter(func(n): return not n.locked)


## The grids shared by the whole selection, or null when they differ.
func shared_grids() -> Variant:
	var nodes := _frames()
	if nodes.is_empty():
		return []
	var first: Array = nodes[0].layout_grids
	for n in nodes:
		if n.layout_grids != first:
			return null
	return first


func get_grid(index: int) -> Dictionary:
	var grids: Variant = shared_grids()
	if grids == null or index < 0 or index >= grids.size():
		return {}
	return grids[index]


## The size of the first selected frame, which fixed-width conversions use.
func frame_size() -> Vector2:
	var nodes := _frames()
	return nodes[0].size if not nodes.is_empty() else Vector2.ZERO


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
	if _frames().is_empty():
		return
	var grids: Variant = shared_grids()
	var editable := not _editable_frames().is_empty()
	_add_button.disabled = not editable
	_add_button.queue_redraw()
	var frames := _frames()
	var first := str(frames[0].grid_style_id)
	style_id = first if first != "" and frames.all(func(n): return n.grid_style_id == first) and state.document.library.has_style(first) else ""
	_style_row.visible = style_id != ""
	_add_button.visible = style_id == ""
	if style_id != "":
		_style_name.text = str(state.document.library.get_style(style_id)["name"])
		grids = []
	_mixed_label.visible = grids == null
	var list: Array = grids if grids != null else []
	# Rebuild rows only when the list's shape changes, so typing and hovering
	# are not interrupted by edits that keep the same rows.
	var shape := ",".join(list.map(func(g): return "%s:%s:%s" % [g["pattern"], g["visible"], LayoutGrid.summary(g)]))
	if _rows.get_meta("shape", "") != shape or _rows.get_child_count() != list.size():
		_rows.set_meta("shape", shape)
		for child in _rows.get_children():
			_rows.remove_child(child)
			child.queue_free()
		for i in list.size():
			_rows.add_child(_make_row(i, list[i], editable))
	if _popover.visible:
		if _popover.index >= list.size():
			_popover.hide()
		else:
			_popover.refresh()


func _make_row(index: int, grid: Dictionary, editable: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.custom_minimum_size = Vector2(0, 28)
	var shown: bool = grid["visible"]
	var settings := ToolbarButton.new("grid_" + str(grid["pattern"]), "Layout guide settings", Vector2(28, 28))
	settings.disabled = not editable
	settings.pressed.connect(func(): open_settings(index, row))
	row.add_child(settings)
	var name_button := Button.new()
	name_button.flat = true
	name_button.focus_mode = FOCUS_NONE
	name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_button.size_flags_horizontal = SIZE_EXPAND_FILL
	name_button.text = LayoutGrid.summary(grid)
	name_button.disabled = not editable
	if not shown:
		name_button.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
	name_button.pressed.connect(func(): open_settings(index, row))
	row.add_child(name_button)
	var eye := ToolbarButton.new("eye" if shown else "eye_off", "Hide layout guide" if shown else "Show layout guide", Vector2(26, 28))
	eye.disabled = not editable
	eye.pressed.connect(func(): toggle_visible(index))
	row.add_child(eye)
	var remove := ToolbarButton.new("minus", "Remove layout guide", Vector2(26, 28))
	remove.disabled = not editable
	remove.pressed.connect(func(): remove_grid(index))
	row.add_child(remove)
	row.set_meta("settings_button", settings)
	return row


func open_settings(index: int, anchor: Control = null) -> void:
	if get_grid(index).is_empty():
		return
	if anchor == null and index < _rows.get_child_count():
		anchor = _rows.get_child(index)
	_popover.open(index, anchor)


# --- Editing ----------------------------------------------------------------

## Applies `change` (called with a copy of a frame's grid list, to modify in
## place) to every editable selected frame as one undo step. A selection with
## mixed grids starts from an empty list.
func _edit(action: String, change: Callable) -> void:
	var ids := _editable_frames().map(func(n): return n.id)
	if ids.is_empty():
		return
	var mixed := shared_grids() == null
	var before := state.snapshot(ids)
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var list: Array = [] if mixed else LayoutGrid.copy_list(before[id]["layout_grids"])
		change.call(list)
		d["layout_grids"] = LayoutGrid.normalize_list(list)
		after[id] = d
	state.commit_props(action, before, after)


func add_grid() -> void:
	_edit("Add layout guide", func(list: Array): list.insert(0, LayoutGrid.create(LayoutGrid.GRID)))


func remove_grid(index: int) -> void:
	_popover.hide()
	_edit("Remove layout guide", func(list: Array):
		if index < list.size():
			list.remove_at(index))


func toggle_visible(index: int) -> void:
	_edit("Show/hide layout guide", func(list: Array):
		if index < list.size():
			list[index]["visible"] = not list[index]["visible"])


func set_pattern(index: int, pattern: String) -> void:
	_edit("Change layout guide type", func(list: Array):
		if index < list.size():
			list[index] = LayoutGrid.change_pattern(list[index], pattern))


func set_align(index: int, align: String) -> void:
	var fs := frame_size()
	_edit("Change layout guide type", func(list: Array):
		if index < list.size():
			var axis := maxi(LayoutGrid.axis_of(list[index]), 0)
			list[index] = LayoutGrid.change_align(list[index], align, fs[axis]))


## Sets `values` (a subset of a grid's keys) on grid `index`.
func set_values(index: int, values: Dictionary, action := "Change layout guide") -> void:
	_edit(action, func(list: Array):
		if index < list.size():
			var g: Dictionary = list[index]
			g.merge(values, true)
			list[index] = LayoutGrid.normalize(g))


## Live edits change the document while the pointer moves and record one
## undo step when they end.
func begin_live() -> void:
	_live_before = state.snapshot(_editable_frames().map(func(n): return n.id))


func live_values(index: int, values: Dictionary) -> void:
	if _live_before.is_empty():
		begin_live()
	for id in _live_before:
		var list := LayoutGrid.copy_list(_live_before[id]["layout_grids"])
		if index < list.size():
			var g: Dictionary = list[index]
			g.merge(values, true)
			list[index] = LayoutGrid.normalize(g)
			state.document.set_node_props(id, {"layout_grids": list})


func end_live(action := "Change layout guide") -> void:
	if _live_before.is_empty():
		return
	var before := _live_before
	_live_before = {}
	state.commit_props(action, before, state.snapshot(before.keys()), true)
