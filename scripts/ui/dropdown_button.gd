class_name DropdownButton
extends Button
## A compact field-style button that shows its value and a chevron, and opens
## a menu of options when pressed.

signal option_chosen(value: String)

var options: Array = []
## The current value; shown as the button text when show_value is on.
var value := "":
	set(v):
		value = v
		if show_value:
			text = v
var show_value := true
var _menu: PopupMenu


func _init(p_options: Array = [], p_tooltip := "") -> void:
	options = p_options
	tooltip_text = p_tooltip
	focus_mode = FOCUS_NONE
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	custom_minimum_size = Vector2(0, 28)
	clip_text = true
	add_theme_stylebox_override("normal", UiTheme.box(UiTheme.FIELD, 5, 8, 5))
	add_theme_stylebox_override("hover", UiTheme.box(UiTheme.HOVER.darkened(0.03), 5, 8, 5))
	add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.HOVER.darkened(0.03), 5, 8, 5))
	add_theme_stylebox_override("hover_pressed", UiTheme.box(UiTheme.HOVER.darkened(0.03), 5, 8, 5))
	_menu = PopupMenu.new()
	_menu.index_pressed.connect(func(i): option_chosen.emit(str(_menu.get_item_metadata(i))))
	add_child(_menu)
	pressed.connect(open_menu)


func open_menu() -> void:
	_menu.clear()
	for o in options:
		_menu.add_radio_check_item(str(o))
		_menu.set_item_metadata(_menu.item_count - 1, o)
		_menu.set_item_checked(_menu.item_count - 1, str(o) == value)
	_menu.reset_size()
	_menu.popup(Rect2i(Vector2i(get_screen_position() + Vector2(0, size.y + 4)), Vector2i.ZERO))


func get_menu() -> PopupMenu:
	return _menu


func _draw() -> void:
	var r := Rect2(Vector2(size.x - 18, (size.y - 12) * 0.5), Vector2(12, 12))
	Icons.draw(self, "chevron_down", r, UiTheme.TEXT_SECONDARY)
