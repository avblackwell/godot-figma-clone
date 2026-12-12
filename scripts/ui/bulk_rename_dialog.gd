class_name BulkRenameDialog
extends ConfirmationDialog
## The dialog for renaming several layers at once (Ctrl/Cmd+R with more than
## one layer selected): Match, Rename to with buttons that insert the current
## name and a number (counting up or down), Start from, and a preview of
## the new names. See BulkRename for the rules.

const PREVIEW_ROWS := 6

var state: AppState
var match_edit: LineEdit
var rename_edit: LineEdit
var start_field: SpinBox
var descending := false
var _order_button: Button
var _preview: VBoxContainer
var _more_label: Label
var _ids: Array = []


func _init(p_state: AppState) -> void:
	state = p_state
	min_size = Vector2i(360, 0)
	ok_button_text = "Rename"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)

	box.add_child(_caption("Match"))
	match_edit = LineEdit.new()
	match_edit.placeholder_text = "Text to find (leave empty to rename all)"
	match_edit.text_changed.connect(func(_t): _update())
	box.add_child(match_edit)

	box.add_child(_caption("Rename to"))
	rename_edit = LineEdit.new()
	rename_edit.placeholder_text = "New name"
	rename_edit.text_changed.connect(func(_t): _update())
	rename_edit.text_submitted.connect(func(_t):
		if not get_ok_button().disabled:
			_apply()
			hide())
	box.add_child(rename_edit)

	var tokens := HBoxContainer.new()
	tokens.add_theme_constant_override("separation", 4)
	tokens.add_child(_token_button("Current name", "Insert the layer's current name ($&)", func(): return BulkRename.CURRENT_NAME))
	tokens.add_child(_token_button("Number", "Insert a number ($n counts up, $N counts down)", func(): return BulkRename.NUMBER_DOWN if descending else BulkRename.NUMBER_UP))
	_order_button = Button.new()
	_order_button.theme_type_variation = "ChipButton"
	_order_button.focus_mode = Control.FOCUS_NONE
	_order_button.tooltip_text = "Number order"
	_order_button.pressed.connect(func():
		descending = not descending
		_swap_number_tokens()
		_update())
	tokens.add_child(_order_button)
	box.add_child(tokens)

	var start_row := HBoxContainer.new()
	start_row.add_theme_constant_override("separation", 8)
	var start_label := _caption("Start from")
	start_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_row.add_child(start_label)
	start_field = SpinBox.new()
	start_field.min_value = 0
	start_field.max_value = 999999
	start_field.value = 1
	start_field.custom_minimum_size = Vector2(96, 0)
	start_field.value_changed.connect(func(_v): _update())
	start_row.add_child(start_field)
	box.add_child(start_row)

	box.add_child(HSeparator.new())
	box.add_child(_caption("Preview"))
	_preview = VBoxContainer.new()
	_preview.add_theme_constant_override("separation", 2)
	box.add_child(_preview)
	_more_label = Label.new()
	_more_label.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
	box.add_child(_more_label)
	confirmed.connect(_apply)


func _caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SectionLabel"
	return l


func _token_button(text: String, tip: String, token: Callable) -> Button:
	var b := Button.new()
	b.theme_type_variation = "ChipButton"
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func(): insert_token(token.call()))
	return b


## Puts `token` at the caret of Rename to.
func insert_token(token: String) -> void:
	rename_edit.insert_text_at_caret(token)
	rename_edit.grab_focus()
	_update()


## Number tokens already typed follow the order button.
func _swap_number_tokens() -> void:
	var from := "$n" if descending else "$N"
	var to := "$N" if descending else "$n"
	var text := rename_edit.text
	var out := ""
	var i := 0
	while i < text.length():
		if text[i] == "$" and i + 1 < text.length() and text[i + 1] == from[1]:
			out += "$"
			i += 1
			while i < text.length() and text[i] == from[1]:
				out += to[1]
				i += 1
		else:
			out += text[i]
			i += 1
	if out != text:
		var caret := rename_edit.caret_column
		rename_edit.text = out
		rename_edit.caret_column = caret


## Shows the dialog for `ids`.
func open(ids: Array) -> void:
	_ids = BulkRename.panel_order(state.document, ids)
	title = "Rename %d layers" % _ids.size()
	match_edit.text = ""
	rename_edit.text = ""
	start_field.set_value_no_signal(1)
	descending = false
	_update()
	reset_size()
	popup_centered()
	rename_edit.grab_focus()


## The current names, and the names Rename would give: [[old, new], ...].
func preview() -> Array:
	var names := _names()
	var renamed := BulkRename.rename(names, rename_edit.text, match_edit.text, int(start_field.value))
	var out := []
	for i in names.size():
		out.append([names[i], renamed[i]])
	return out


func _names() -> Array:
	var out := []
	for id in _ids:
		var node := state.document.get_node_by_id(id)
		if node:
			out.append(node.name)
	return out


func _update() -> void:
	_order_button.text = "9 → 1" if descending else "1 → 9"
	var rows := preview()
	for child in _preview.get_children():
		_preview.remove_child(child)
		child.queue_free()
	var changed := 0
	for pair in rows:
		if pair[0] != pair[1]:
			changed += 1
	for i in mini(rows.size(), PREVIEW_ROWS):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var old := Label.new()
		old.text = rows[i][0]
		old.clip_text = true
		old.custom_minimum_size = Vector2(140, 0)
		old.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
		row.add_child(old)
		var arrow := Label.new()
		arrow.text = "→"
		arrow.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
		row.add_child(arrow)
		var fresh := Label.new()
		fresh.text = rows[i][1]
		fresh.clip_text = true
		fresh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(fresh)
		_preview.add_child(row)
	_more_label.visible = rows.size() > PREVIEW_ROWS
	_more_label.text = "and %d more" % (rows.size() - PREVIEW_ROWS)
	get_ok_button().disabled = changed == 0
	ok_button_text = "Rename" if changed == 0 else "Rename %d layer%s" % [changed, "" if changed == 1 else "s"]


func _apply() -> void:
	state.rename_layers(_ids, rename_edit.text, match_edit.text, int(start_field.value))
