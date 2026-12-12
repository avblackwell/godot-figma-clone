class_name PagesPanel
extends VBoxContainer
## The Pages section at the top of the left panel: a header with a collapse
## toggle and an add button, then the page list. The list's height can be
## dragged at its bottom edge. Collapsed, the header shows the open page.

const MIN_LIST_HEIGHT := UiTheme.ROW_HEIGHT * 2.0
const DEFAULT_MAX_ROWS := 5
## Collapsed, the header shows the open page's name, shortened past this.
const MAX_TITLE_CHARS := 26

var state: AppState
var collapsed := false
## Height the user dragged the list to; < 0 means fit up to DEFAULT_MAX_ROWS.
var list_height := -1.0

var _title: Label
var _toggle: ToolbarButton
var _add_button: ToolbarButton
var _scroll: ScrollContainer
var _list: VBoxContainer
var _resize_handle: Control
var _rows := {}
var _rebuild_queued := false
var _drop_row: PageRow
var _drop_side := 0
var _menu: PopupMenu
var _menu_page := ""
var _rename_after_rebuild := ""
var _resizing := false


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)

	var header := MarginContainer.new()
	header.add_theme_constant_override("margin_left", 16)
	header.add_theme_constant_override("margin_right", 8)
	header.add_theme_constant_override("margin_top", 6)
	header.add_theme_constant_override("margin_bottom", 2)
	add_child(header)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	header.add_child(row)
	_title = Label.new()
	_title.theme_type_variation = "SectionLabel"
	_title.mouse_filter = MOUSE_FILTER_STOP
	_title.gui_input.connect(_on_title_input)
	row.add_child(_title)
	_toggle = ToolbarButton.new("chevron_down", "Collapse pages", Vector2(20, 24))
	_toggle.icon_size = 12
	_toggle.pressed.connect(func(): set_collapsed(not collapsed))
	row.add_child(_toggle)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(spacer)
	_add_button = ToolbarButton.new("plus", "Add new page", Vector2(24, 24))
	_add_button.icon_size = 14
	_add_button.pressed.connect(add_page)
	row.add_child(_add_button)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	_scroll.add_child(_list)

	_resize_handle = Control.new()
	_resize_handle.custom_minimum_size = Vector2(0, 6)
	_resize_handle.mouse_default_cursor_shape = CURSOR_VSIZE
	_resize_handle.tooltip_text = ""
	_resize_handle.gui_input.connect(_on_handle_input)
	add_child(_resize_handle)

	_menu = PopupMenu.new()
	_menu.add_item("Rename page", 0)
	_menu.add_item("Duplicate page", 1)
	_menu.add_separator()
	_menu.add_item("Delete page", 2)
	_menu.id_pressed.connect(_on_menu_id)
	add_child(_menu)

	state.dev_mode_changed.connect(func(): _add_button.visible = not state.dev_mode)
	state.document.pages_changed.connect(_queue_rebuild)
	state.document.current_page_changed.connect(_on_current_page_changed)
	_rebuild()


func get_row(id: String) -> PageRow:
	return _rows.get(id)


func get_row_count() -> int:
	return _list.get_child_count()


func set_collapsed(value: bool) -> void:
	collapsed = value
	_update_header()
	_update_list_height()


# --- Actions ----------------------------------------------------------------

func add_page() -> void:
	if state.dev_mode:
		return
	get_viewport().gui_release_focus()
	if collapsed:
		set_collapsed(false)
	_rename_after_rebuild = state.add_page()


func row_clicked(id: String) -> void:
	get_viewport().gui_release_focus()
	state.switch_page(id)


func show_page_menu(id: String, screen_position: Vector2) -> void:
	_menu_page = id
	_menu.set_item_disabled(_menu.get_item_index(2), state.document.get_page_count() <= 1)
	_menu.reset_size()
	_menu.popup(Rect2i(Vector2i(screen_position), Vector2i.ZERO))


func _on_menu_id(id: int) -> void:
	match id:
		0:
			var row := get_row(_menu_page)
			if row:
				row.start_rename()
		1:
			state.duplicate_page(_menu_page)
		2:
			state.delete_page(_menu_page)


func _on_title_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		set_collapsed(not collapsed)


# --- List -------------------------------------------------------------------

func _queue_rebuild() -> void:
	if not _rebuild_queued:
		_rebuild_queued = true
		_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	for child in _list.get_children():
		child.queue_free()
		_list.remove_child(child)
	_rows.clear()
	for page in state.document.pages:
		var row := PageRow.new(self, page.id)
		_list.add_child(row)
		_rows[page.id] = row
	_update_header()
	_update_list_height()
	if _rename_after_rebuild != "":
		var row := get_row(_rename_after_rebuild)
		_rename_after_rebuild = ""
		if row:
			_scroll_to.call_deferred(row)
			row.start_rename()
	else:
		_scroll_to_current.call_deferred()


func _on_current_page_changed() -> void:
	for row in _rows.values():
		row.queue_redraw()
	_update_header()
	_scroll_to_current.call_deferred()


func _scroll_to_current() -> void:
	var row := get_row(state.document.current_page.id)
	if row:
		_scroll_to(row)


func _scroll_to(row: PageRow) -> void:
	if is_instance_valid(row) and _scroll.is_ancestor_of(row):
		_scroll.ensure_control_visible(row)


func _update_header() -> void:
	var page_name := state.document.current_page.name
	if page_name.length() > MAX_TITLE_CHARS:
		page_name = page_name.left(MAX_TITLE_CHARS - 1).strip_edges() + "…"
	_title.text = page_name if collapsed else "Pages"
	_toggle.icon_name = "chevron_right" if collapsed else "chevron_down"
	_toggle.tooltip_text = "Show pages" if collapsed else "Collapse pages"
	_toggle.queue_redraw()


func _update_list_height() -> void:
	_scroll.visible = not collapsed
	_resize_handle.visible = not collapsed
	var content := UiTheme.ROW_HEIGHT * state.document.get_page_count()
	var h := minf(content, UiTheme.ROW_HEIGHT * DEFAULT_MAX_ROWS) if list_height < 0.0 else list_height
	_scroll.custom_minimum_size = Vector2(0, h)


func _on_handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_resizing = event.pressed
		if event.pressed and event.double_click:
			list_height = -1.0
			_update_list_height()
	elif event is InputEventMouseMotion and _resizing:
		var max_h := maxf(MIN_LIST_HEIGHT, get_viewport_rect().size.y * 0.6)
		list_height = clampf(_scroll.custom_minimum_size.y + event.relative.y, MIN_LIST_HEIGHT, max_h)
		_update_list_height()


# --- Drag and drop ----------------------------------------------------------

func set_drop_hint(row: PageRow, side: int) -> void:
	if _drop_row == row and _drop_side == side:
		return
	var old := _drop_row
	_drop_row = row
	_drop_side = side
	if old and is_instance_valid(old):
		old.queue_redraw()
	if row:
		row.queue_redraw()


func get_drop_hint(row: PageRow) -> int:
	return _drop_side if row == _drop_row else 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		set_drop_hint(null, 0)


## Moves page `id` next to `target_id`, below it in the list or above.
func drop_page(id: String, target_id: String, below: bool) -> void:
	set_drop_hint(null, 0)
	if id == target_id:
		return
	var target := state.document.page_index_of(target_id)
	if target < 0:
		return
	state.move_page(id, target + 1 if below else target)
