class_name LayerRow
extends Control
## One row in the layers panel: type icon, name, and lock/visibility toggles
## that show on hover (or always, when the layer is hidden or locked).
## Click to select, Shift/Ctrl-click to add, double-click to rename, drag to
## reorder.

var panel: LayersPanel
var node_id := ""
var _hovered := false
var _rename_edit: LineEdit


func _init(p_panel: LayersPanel, id: String) -> void:
	panel = p_panel
	node_id = id
	custom_minimum_size = Vector2(0, UiTheme.ROW_HEIGHT)
	mouse_filter = MOUSE_FILTER_STOP
	mouse_entered.connect(func(): _hovered = true; queue_redraw())
	mouse_exited.connect(func(): _hovered = false; queue_redraw())


func _node() -> DesignNode:
	return panel.state.document.get_node_by_id(node_id)


func _eye_rect() -> Rect2:
	return Rect2(Vector2(size.x - 30, (size.y - 16) * 0.5), Vector2(16, 16))


func _lock_rect() -> Rect2:
	return Rect2(Vector2(size.x - 52, (size.y - 16) * 0.5), Vector2(16, 16))


func _draw() -> void:
	var node := _node()
	if node == null:
		return
	var selected := panel.state.is_selected(node_id)
	var r := Rect2(Vector2(6, 1), size - Vector2(12, 2))
	if selected:
		draw_style_box(UiTheme.box(UiTheme.ACCENT_SOFT, 5), r)
	elif _hovered:
		draw_style_box(UiTheme.box(UiTheme.HOVER, 5), r)
	var dim := 0.4 if not node.visible else 1.0
	var icon_color := Color(UiTheme.TEXT_SECONDARY, dim)
	Icons.draw(self, "image" if node.has_image_fill() else node.type, Rect2(Vector2(14, (size.y - 14) * 0.5), Vector2(14, 14)), icon_color)
	if _rename_edit == null:
		var font := get_theme_font("font", "Label")
		var fs := get_theme_font_size("font_size", "Label")
		var y := (size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		var max_w := size.x - 36 - 60
		draw_string(font, Vector2(36, y), node.name, HORIZONTAL_ALIGNMENT_LEFT, max_w, fs, Color(UiTheme.TEXT, dim))
	if _hovered or node.locked:
		Icons.draw(self, "lock" if node.locked else "unlock", _lock_rect(), UiTheme.TEXT if _hovered else UiTheme.TEXT_SECONDARY)
	if _hovered or not node.visible:
		Icons.draw(self, "eye" if node.visible else "eye_off", _eye_rect(), UiTheme.TEXT if _hovered else UiTheme.TEXT_SECONDARY)
	var drop := panel.get_drop_hint(self)
	if drop != 0:
		var y := 0.0 if drop < 0 else size.y - 1.0
		draw_line(Vector2(8, y), Vector2(size.x - 8, y), UiTheme.ACCENT, 2.0)


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or not event.pressed:
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	if _eye_rect().grow(4).has_point(mb.position):
		panel.toggle_visible(node_id)
		return
	if _lock_rect().grow(4).has_point(mb.position):
		panel.toggle_locked(node_id)
		return
	if mb.double_click:
		start_rename()
		return
	panel.row_clicked(node_id, mb.shift_pressed or mb.is_command_or_control_pressed())


func _get_drag_data(_at_position: Vector2) -> Variant:
	if _rename_edit:
		return null
	var ids := panel.state.selection.duplicate() if panel.state.is_selected(node_id) else [node_id]
	var preview := Label.new()
	preview.text = _node().name if ids.size() == 1 else "%d layers" % ids.size()
	preview.add_theme_color_override("font_color", UiTheme.TEXT)
	set_drag_preview(preview)
	return {"type": "design_layers", "ids": ids}


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if not (data is Dictionary and data.get("type") == "design_layers"):
		return false
	panel.set_drop_hint(self, -1 if at_position.y < size.y * 0.5 else 1)
	return true


func _drop_data(at_position: Vector2, data: Variant) -> void:
	panel.drop_layers(data["ids"], node_id, at_position.y < size.y * 0.5)


func start_rename() -> void:
	var node := _node()
	if node == null or _rename_edit:
		return
	_rename_edit = LineEdit.new()
	_rename_edit.text = node.name
	_rename_edit.position = Vector2(30, 3)
	_rename_edit.size = Vector2(size.x - 40, size.y - 6)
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
	var new_name := edit.text.strip_edges()
	edit.queue_free()
	queue_redraw()
	if apply and new_name != "":
		panel.rename(node_id, new_name)
