class_name FontPicker
extends PopupPanel
## Searchable list of font families. Emits family_chosen when one is picked.

signal family_chosen(family: String)

var _search: LineEdit
var _list: ItemList
var _current := ""


func _init() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.custom_minimum_size = Vector2(224, 320)
	add_child(box)
	_search = LineEdit.new()
	_search.placeholder_text = "Search fonts"
	_search.clear_button_enabled = true
	_search.custom_minimum_size = Vector2(0, 28)
	_search.text_changed.connect(func(_t): _fill())
	_search.text_submitted.connect(func(_t):
		if _list.item_count > 0:
			_choose(0))
	box.add_child(_search)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_list.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_list.add_theme_stylebox_override("hovered", UiTheme.box(UiTheme.HOVER, 4))
	_list.add_theme_stylebox_override("selected", UiTheme.box(UiTheme.ACCENT_SOFT, 4))
	_list.add_theme_stylebox_override("selected_focus", UiTheme.box(UiTheme.ACCENT_SOFT, 4))
	_list.add_theme_color_override("font_color", UiTheme.TEXT)
	_list.add_theme_color_override("font_selected_color", UiTheme.TEXT)
	_list.add_theme_color_override("font_hovered_color", UiTheme.TEXT)
	_list.item_clicked.connect(func(index, _pos, _button): _choose(index))
	box.add_child(_list)


func open(anchor: Control, current: String) -> void:
	_current = current
	_search.text = ""
	_fill()
	reset_size()
	var pos := anchor.get_screen_position() + Vector2(0, anchor.size.y + 4)
	popup(Rect2i(Vector2i(pos), Vector2i(maxi(int(anchor.size.x), 224), 320)))
	_search.grab_focus()


func _fill() -> void:
	_list.clear()
	var needle := _search.text.strip_edges().to_lower()
	for family in FontLibrary.get_families():
		if needle == "" or family.to_lower().contains(needle):
			_list.add_item(family)
			if family == _current:
				_list.select(_list.item_count - 1)
	if _list.is_anything_selected():
		_list.ensure_current_is_visible()


func _choose(index: int) -> void:
	var family := _list.get_item_text(index)
	hide()
	family_chosen.emit(family)
