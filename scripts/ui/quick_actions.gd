class_name QuickActions
extends PopupPanel
## Searchable list of every command (Ctrl/Cmd+K or Ctrl/Cmd+/, or the
## Actions button in the tool bar). Type to filter, arrows to move, Enter to run.

signal command_chosen(command: String)

var _search: LineEdit
var _tree: Tree


func _init() -> void:
	size = Vector2i(420, 360)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	_search = LineEdit.new()
	_search.placeholder_text = "Search actions"
	_search.custom_minimum_size = Vector2(0, 32)
	_search.text_changed.connect(func(_t): _populate())
	_search.text_submitted.connect(func(_t): _run_selected())
	_search.gui_input.connect(_on_search_input)
	box.add_child(_search)
	_tree = Tree.new()
	_tree.hide_root = true
	_tree.columns = 2
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.set_column_expand(1, false)
	_tree.set_column_custom_minimum_width(1, 110)
	_tree.select_mode = Tree.SELECT_ROW
	_tree.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_tree.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_tree.add_theme_stylebox_override("selected", UiTheme.box(UiTheme.ACCENT_SOFT, 5))
	_tree.add_theme_stylebox_override("selected_focus", UiTheme.box(UiTheme.ACCENT_SOFT, 5))
	_tree.add_theme_color_override("font_color", UiTheme.TEXT)
	_tree.add_theme_color_override("font_selected_color", UiTheme.TEXT)
	_tree.add_theme_constant_override("v_separation", 8)
	_tree.add_theme_constant_override("draw_guides", 0)
	_tree.add_theme_color_override("guide_color", Color(0, 0, 0, 0))
	_tree.add_theme_stylebox_override("hovered", UiTheme.box(UiTheme.HOVER, 5))
	_tree.item_activated.connect(_run_selected)
	box.add_child(_tree)
	about_to_popup.connect(func():
		_search.text = ""
		_populate()
		_search.grab_focus.call_deferred())


func _populate() -> void:
	_tree.clear()
	var root := _tree.create_item()
	var needle := _search.text.strip_edges().to_lower()
	var first: TreeItem = null
	for command in Commands.table():
		if command in ["quick_actions", "deselect"]:
			continue
		var text := Commands.label(command)
		if needle != "" and not text.to_lower().contains(needle):
			continue
		var item := _tree.create_item(root)
		item.set_text(0, text)
		item.set_text(1, Commands.shortcut_text(command))
		item.set_text_alignment(1, HORIZONTAL_ALIGNMENT_RIGHT)
		item.set_custom_color(1, UiTheme.TEXT_SECONDARY)
		item.set_metadata(0, command)
		if first == null:
			first = item
	if first:
		first.select(0)


func _on_search_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	var current := _tree.get_selected()
	match event.keycode:
		KEY_DOWN:
			var next := current.get_next() if current else _tree.get_root().get_first_child()
			if next:
				next.select(0)
				_tree.scroll_to_item(next)
			_search.accept_event()
		KEY_UP:
			var prev := current.get_prev() if current else null
			if prev:
				prev.select(0)
				_tree.scroll_to_item(prev)
			_search.accept_event()
		KEY_ESCAPE:
			hide()
			_search.accept_event()


func _run_selected() -> void:
	var item := _tree.get_selected()
	if item == null:
		return
	var command: String = item.get_metadata(0)
	hide()
	command_chosen.emit(command)


func open_centered_in(parent_rect: Rect2) -> void:
	var pos := parent_rect.position + Vector2((parent_rect.size.x - size.x) * 0.5, 80)
	popup(Rect2i(Vector2i(pos), size))
