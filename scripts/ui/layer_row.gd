class_name LayerRow
extends Control
## One row in the layers panel: type icon, name, and lock/visibility toggles
## that show on hover (or always, when the layer is hidden or locked).
## Click to select, Shift/Ctrl-click to add, double-click to rename, drag to
## reorder (or onto the middle of a frame or group row to move into it).
## Children are indented under their container, which has an arrow to expand
## or collapse them.

const INDENT := 16.0
## Drop hint values: -1 above, 1 below, 2 into.
const DROP_INTO := 2

var panel: LayersPanel
var node_id := ""
var depth := 0
var has_children := false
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


func _indent() -> float:
	return depth * INDENT


func _arrow_rect() -> Rect2:
	return Rect2(Vector2(_indent() + 4, (size.y - 12) * 0.5), Vector2(12, 12))


func _draw() -> void:
	var node := _node()
	if node == null:
		return
	var selected := panel.state.is_selected(node_id)
	var r := Rect2(Vector2(6, 1), size - Vector2(12, 2))
	var linked := node.is_component() or node.is_component_set() or node.is_instance()
	if selected:
		draw_style_box(UiTheme.box(UiTheme.COMPONENT_SOFT if linked else UiTheme.ACCENT_SOFT, 5), r)
	elif panel.is_inside_selection(node_id):
		draw_style_box(UiTheme.box(Color(UiTheme.ACCENT_SOFT, 0.45), 0), Rect2(Vector2(6, 0), size - Vector2(12, 0)))
	elif _hovered:
		draw_style_box(UiTheme.box(UiTheme.HOVER, 5), r)
	var dim := 0.4 if not node.visible else 1.0
	var icon_color := Color(UiTheme.COMPONENT if linked else UiTheme.TEXT_SECONDARY, dim)
	var x := _indent()
	if has_children:
		Icons.draw(self, "chevron_down" if panel.is_expanded(node_id) else "chevron_right", _arrow_rect(), UiTheme.TEXT_SECONDARY)
	var doc := panel.state.document
	var icon := node.get_icon()
	if node.is_group() and doc.has_mask_child(node.id):
		icon = "mask"
	Icons.draw(self, icon, Rect2(Vector2(x + 18, (size.y - 14) * 0.5), Vector2(14, 14)), icon_color)
	if doc.get_mask_of(node) != null:
		# Layers a mask clips hang off a thin line, like a clip marker.
		var mx := x + 15.5
		draw_line(Vector2(mx, 0), Vector2(mx, size.y), Color(UiTheme.TEXT_SECONDARY, 0.6 * dim), 1.5)
		draw_line(Vector2(mx, size.y * 0.5), Vector2(mx + 2.5, size.y * 0.5), Color(UiTheme.TEXT_SECONDARY, 0.6 * dim), 1.5)
	if _rename_edit == null:
		var font := get_theme_font("font", "Label")
		var fs := get_theme_font_size("font_size", "Label")
		var y := (size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		var max_w := size.x - (x + 40) - 60
		draw_string(font, Vector2(x + 40, y), node.name, HORIZONTAL_ALIGNMENT_LEFT, max_w, fs, Color(UiTheme.COMPONENT if linked else UiTheme.TEXT, dim))
	if _hovered or node.locked:
		Icons.draw(self, "lock" if node.locked else "unlock", _lock_rect(), UiTheme.TEXT if _hovered else UiTheme.TEXT_SECONDARY)
	if _hovered or not node.visible:
		Icons.draw(self, "eye" if node.visible else "eye_off", _eye_rect(), UiTheme.TEXT if _hovered else UiTheme.TEXT_SECONDARY)
	var drop := panel.get_drop_hint(self)
	if drop == DROP_INTO:
		var outline := UiTheme.box(Color(0, 0, 0, 0), 5)
		outline.set_border_width_all(2)
		outline.border_color = UiTheme.ACCENT
		draw_style_box(outline, r)
	elif drop != 0:
		var y := 0.0 if drop < 0 else size.y - 1.0
		draw_line(Vector2(x + 8, y), Vector2(size.x - 8, y), UiTheme.ACCENT, 2.0)


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or not event.pressed:
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	if has_children and _arrow_rect().grow(4).has_point(mb.position):
		panel.toggle_expanded(node_id)
		return
	if panel.state.dev_mode:
		# Dev Mode is read-only: rows only select.
		panel.row_clicked(node_id, mb.shift_pressed or mb.is_command_or_control_pressed())
		return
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
	if _rename_edit or panel.state.dev_mode:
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
	panel.set_drop_hint(self, _drop_zone(at_position))
	return true


## Above or below the row; the middle of a frame or group row means "into".
func _drop_zone(at_position: Vector2) -> int:
	var node := _node()
	if node and node.is_container() and not node.is_instance() and not panel.state.document.is_inside_instance(node_id) and at_position.y > size.y * 0.25 and at_position.y < size.y * 0.75:
		return DROP_INTO
	return -1 if at_position.y < size.y * 0.5 else 1


func _drop_data(at_position: Vector2, data: Variant) -> void:
	var zone := _drop_zone(at_position)
	if zone == DROP_INTO:
		panel.drop_into(data["ids"], node_id)
	else:
		panel.drop_layers(data["ids"], node_id, zone < 0)


func start_rename() -> void:
	var node := _node()
	if node == null or _rename_edit:
		return
	_rename_edit = LineEdit.new()
	_rename_edit.text = node.name
	_rename_edit.position = Vector2(_indent() + 34, 3)
	_rename_edit.size = Vector2(size.x - _indent() - 44, size.y - 6)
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
