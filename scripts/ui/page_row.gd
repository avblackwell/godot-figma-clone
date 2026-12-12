class_name PageRow
extends Control
## One row in the Pages section. Click to open the page, double-click to
## rename, right-click for page actions, drag to reorder.

var panel: PagesPanel
var page_id := ""
var _hovered := false
var _rename_edit: LineEdit


func _init(p_panel: PagesPanel, id: String) -> void:
	panel = p_panel
	page_id = id
	custom_minimum_size = Vector2(0, UiTheme.ROW_HEIGHT)
	mouse_filter = MOUSE_FILTER_STOP
	mouse_entered.connect(func(): _hovered = true; queue_redraw())
	mouse_exited.connect(func(): _hovered = false; queue_redraw())


func _page() -> DesignPage:
	return panel.state.document.get_page(page_id)


func is_current() -> bool:
	return panel.state.document.current_page.id == page_id


func is_renaming() -> bool:
	return _rename_edit != null


func _draw() -> void:
	var page := _page()
	if page == null:
		return
	var current := is_current()
	var r := Rect2(Vector2(6, 1), size - Vector2(12, 2))
	if current:
		draw_style_box(UiTheme.box(UiTheme.HOVER.darkened(0.05), 5), r)
	elif _hovered:
		draw_style_box(UiTheme.box(UiTheme.HOVER, 5), r)
	if _rename_edit == null:
		var font := get_theme_font("font", "SectionLabel") if current else get_theme_font("font", "Label")
		var fs := get_theme_font_size("font_size", "Label")
		var y := (size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(16, y), page.name, HORIZONTAL_ALIGNMENT_LEFT, size.x - 32, fs, UiTheme.TEXT)
	var drop := panel.get_drop_hint(self)
	if drop != 0:
		var y := 0.0 if drop < 0 else size.y - 1.0
		draw_line(Vector2(8, y), Vector2(size.x - 8, y), UiTheme.ACCENT, 2.0)


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or not event.pressed:
		return
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		accept_event()
		if panel.state.dev_mode:
			return
		panel.show_page_menu(page_id, mb.global_position)
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	if mb.double_click and not panel.state.dev_mode:
		start_rename()
		return
	panel.row_clicked(page_id)


func _get_drag_data(_at_position: Vector2) -> Variant:
	if _rename_edit or panel.state.dev_mode:
		return null
	var preview := Label.new()
	preview.text = _page().name
	preview.add_theme_color_override("font_color", UiTheme.TEXT)
	set_drag_preview(preview)
	return {"type": "design_pages", "id": page_id}


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not (data is Dictionary and data.get("type") == "design_pages"):
		return false
	panel.set_drop_hint(self, -1 if at_position.y < size.y * 0.5 else 1)
	return true


func _drop_data(at_position: Vector2, data: Variant) -> void:
	panel.drop_page(data["id"], page_id, at_position.y >= size.y * 0.5)


func start_rename() -> void:
	var page := _page()
	if page == null or _rename_edit:
		return
	_rename_edit = LineEdit.new()
	_rename_edit.text = page.name
	_rename_edit.position = Vector2(8, 3)
	_rename_edit.size = Vector2(size.x - 16, size.y - 6)
	add_child(_rename_edit)
	_rename_edit.grab_focus()
	_rename_edit.select_all()
	_rename_edit.text_submitted.connect(func(_t): _finish_rename(true))
	_rename_edit.focus_exited.connect(func(): _finish_rename(true))
	_rename_edit.gui_input.connect(func(e):
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			_finish_rename(false))
	queue_redraw()


func _finish_rename(apply: bool) -> void:
	if _rename_edit == null:
		return
	var edit := _rename_edit
	_rename_edit = null
	var new_name := edit.text
	edit.queue_free()
	queue_redraw()
	if apply:
		panel.state.rename_page(page_id, new_name)
