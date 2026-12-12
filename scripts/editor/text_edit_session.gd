class_name TextEditSession
extends RefCounted
## Editing the content of one text layer on the canvas: caret, selection,
## typing, deleting, word and line movement, clipboard and a small undo
## history of its own.
##
## Text changes go straight to the document while typing and become one
## undo step when the session ends: "Add text" for a layer made with the
## text tool, "Edit text" for an existing one. A layer left empty is removed
## (a new one leaves no trace in the history).

signal changed

const UNDO_LIMIT := 200

var state: AppState
var node_id := ""
## True for a layer the text tool just made (not in the undo history yet).
var is_new := false
var caret := 0
var anchor := 0
var _before := {}
var _undo: Array = []
var _redo: Array = []
var _last_edit_kind := ""
## Remembered x for moving up and down through lines of different length.
var _goal_x := NAN


func _init(p_state: AppState, id: String, new_layer: bool) -> void:
	state = p_state
	node_id = id
	is_new = new_layer
	_before = state.snapshot([id]).get(id, {})


func get_node() -> DesignNode:
	return state.document.get_node_by_id(node_id)


func get_text() -> String:
	var node := get_node()
	return node.text if node else ""


func has_selection() -> bool:
	return caret != anchor


func selection_range() -> Vector2i:
	return Vector2i(mini(caret, anchor), maxi(caret, anchor))


func get_selected_text() -> String:
	var r := selection_range()
	return get_text().substr(r.x, r.y - r.x)


func set_caret(index: int, extend := false) -> void:
	caret = clampi(index, 0, get_text().length())
	if not extend:
		anchor = caret
	_goal_x = NAN
	changed.emit()


func select_all() -> void:
	anchor = 0
	caret = get_text().length()
	changed.emit()


func select_range(from: int, to: int) -> void:
	var n := get_text().length()
	anchor = clampi(from, 0, n)
	caret = clampi(to, 0, n)
	changed.emit()


## Selects the word (or run of spaces) around `index`.
func select_word_at(index: int) -> void:
	var t := get_text()
	if t == "":
		return
	index = clampi(index, 0, t.length())
	var probe := index if index < t.length() else index - 1
	var kind := _char_kind(t[probe])
	var a := probe
	var b := probe + 1
	while a > 0 and _char_kind(t[a - 1]) == kind and t[a - 1] != "\n":
		a -= 1
	while b < t.length() and _char_kind(t[b]) == kind and t[b] != "\n":
		b += 1
	select_range(a, b)


# --- Editing ----------------------------------------------------------------

func insert(s: String, kind := "type") -> void:
	var r := selection_range()
	var t := get_text()
	if has_selection():
		_record("replace")
		_last_edit_kind = kind # Typing after replacing joins the same step.
	else:
		_record(kind)
	_set_text(t.substr(0, r.x) + s + t.substr(r.y))
	caret = r.x + s.length()
	anchor = caret
	_goal_x = NAN
	changed.emit()


func backspace(word := false) -> void:
	if has_selection():
		_delete_selection()
		return
	if caret == 0:
		return
	var from := _word_left(caret) if word else caret - 1
	_record("delete")
	var t := get_text()
	_set_text(t.substr(0, from) + t.substr(caret))
	caret = from
	anchor = caret
	changed.emit()


func delete_forward(word := false) -> void:
	if has_selection():
		_delete_selection()
		return
	var t := get_text()
	if caret >= t.length():
		return
	var to := _word_right(caret) if word else caret + 1
	_record("delete")
	_set_text(t.substr(0, caret) + t.substr(to))
	changed.emit()


func _delete_selection() -> void:
	var r := selection_range()
	var t := get_text()
	_record("cut")
	_set_text(t.substr(0, r.x) + t.substr(r.y))
	caret = r.x
	anchor = caret
	changed.emit()


func _set_text(t: String) -> void:
	state.document.set_node_props(node_id, {"text": t})


## Typing runs merge into one undo step; anything else starts a new one.
func _record(kind: String) -> void:
	if kind == _last_edit_kind and kind in ["type", "delete"]:
		return
	_last_edit_kind = kind
	_undo.append({"text": get_text(), "caret": caret, "anchor": anchor})
	if _undo.size() > UNDO_LIMIT:
		_undo.pop_front()
	_redo.clear()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append({"text": get_text(), "caret": caret, "anchor": anchor})
	_restore(_undo.pop_back())


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append({"text": get_text(), "caret": caret, "anchor": anchor})
	_restore(_redo.pop_back())


func _restore(entry: Dictionary) -> void:
	_last_edit_kind = ""
	_set_text(entry["text"])
	caret = entry["caret"]
	anchor = entry["anchor"]
	changed.emit()


func copy() -> void:
	if has_selection() and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(get_selected_text())


func cut() -> void:
	if has_selection():
		copy()
		_delete_selection()


func paste() -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return
	var s := DisplayServer.clipboard_get().replace("\r\n", "\n").replace("\r", "\n")
	if s == "" or s.begins_with("{\"format\":\"" + AppState.CLIPBOARD_FORMAT):
		return
	insert(s, "paste")


# --- Caret movement -----------------------------------------------------------

func move_horizontal(dir: int, word: bool, extend: bool) -> void:
	if has_selection() and not extend:
		var r := selection_range()
		set_caret(r.x if dir < 0 else r.y)
		return
	var target := caret + dir
	if word:
		target = _word_left(caret) if dir < 0 else _word_right(caret)
	set_caret(target, extend)


func move_vertical(dir: int, extend: bool) -> void:
	var node := get_node()
	if node == null:
		return
	var layout := node.get_text_layout()
	var r := layout.caret_rect(caret)
	var goal := _goal_x if not is_nan(_goal_x) else r.position.x
	var line := layout.line_for_index(caret) + dir
	var target := caret
	if line < 0:
		target = 0
	elif line >= layout.lines.size():
		target = get_text().length()
	else:
		target = layout.index_at(Vector2(goal, layout.lines[line]["top"] + layout.line_height * 0.5))
	set_caret(target, extend)
	_goal_x = goal


func move_line_edge(to_end: bool, extend: bool) -> void:
	var node := get_node()
	if node == null:
		return
	var layout := node.get_text_layout()
	var line: Dictionary = layout.lines[layout.line_for_index(caret)]
	var target: int = line["start"]
	if to_end:
		target = line["end"]
		var soft_wrapped := target < get_text().length() and get_text()[target] != "\n"
		if soft_wrapped:
			# Stay on this line: stop before the spaces the wrap happened at.
			target = int(line["start"]) + String(line["text"]).rstrip(" ").length()
	set_caret(target, extend)


func move_document_edge(to_end: bool, extend: bool) -> void:
	set_caret(get_text().length() if to_end else 0, extend)


static func _char_kind(c: String) -> int:
	if c == " " or c == "\t" or c == "\n":
		return 0
	if c.is_valid_identifier() or c.is_valid_int() or c.unicode_at(0) > 127:
		return 1
	return 2


func _word_left(from: int) -> int:
	var t := get_text()
	var i := from
	while i > 0 and _char_kind(t[i - 1]) == 0:
		i -= 1
	if i > 0:
		var kind := _char_kind(t[i - 1])
		while i > 0 and _char_kind(t[i - 1]) == kind:
			i -= 1
	return i


func _word_right(from: int) -> int:
	var t := get_text()
	var i := from
	while i < t.length() and _char_kind(t[i]) == 0:
		i += 1
	if i < t.length():
		var kind := _char_kind(t[i])
		while i < t.length() and _char_kind(t[i]) == kind:
			i += 1
	return i


# --- Keyboard -----------------------------------------------------------------

## Handles a key while editing. Returns false for keys the editor should
## treat as shortcuts (Escape, saving and the like).
func handle_key(k: InputEventKey) -> bool:
	if not k.pressed:
		return true
	var cmd := k.is_command_or_control_pressed()
	var shift := k.shift_pressed
	# On macOS Option moves by word; elsewhere Ctrl does.
	var word := k.alt_pressed if OS.get_name() == "macOS" else k.ctrl_pressed
	match k.keycode:
		KEY_LEFT:
			if cmd and OS.get_name() == "macOS":
				move_line_edge(false, shift)
			else:
				move_horizontal(-1, word, shift)
			return true
		KEY_RIGHT:
			if cmd and OS.get_name() == "macOS":
				move_line_edge(true, shift)
			else:
				move_horizontal(1, word, shift)
			return true
		KEY_UP:
			if cmd:
				move_document_edge(false, shift)
			else:
				move_vertical(-1, shift)
			return true
		KEY_DOWN:
			if cmd:
				move_document_edge(true, shift)
			else:
				move_vertical(1, shift)
			return true
		KEY_HOME:
			if cmd:
				move_document_edge(false, shift)
			else:
				move_line_edge(false, shift)
			return true
		KEY_END:
			if cmd:
				move_document_edge(true, shift)
			else:
				move_line_edge(true, shift)
			return true
		KEY_BACKSPACE:
			backspace(word)
			return true
		KEY_DELETE:
			delete_forward(word)
			return true
		KEY_ENTER, KEY_KP_ENTER:
			if cmd:
				return false # Ctrl+Enter ends editing.
			insert("\n", "newline")
			return true
		KEY_TAB:
			insert("\t", "type")
			return true
	if cmd:
		match k.keycode:
			KEY_A:
				select_all()
				return true
			KEY_C:
				copy()
				return true
			KEY_X:
				cut()
				return true
			KEY_V:
				paste()
				return true
			KEY_Z:
				if shift:
					redo()
				else:
					undo()
				return true
			KEY_Y:
				redo()
				return true
		return false
	if k.keycode == KEY_ESCAPE:
		return false
	if k.unicode >= 32:
		insert(String.chr(k.unicode))
		return true
	# Swallow other keys so single-letter tool shortcuts never fire mid-typing.
	return true


# --- Finishing ----------------------------------------------------------------

## Ends the session and records it in the undo history.
func finish() -> void:
	var node := get_node()
	if node == null:
		return
	if node.text.strip_edges() == "":
		if is_new:
			state.document.remove_node(node_id)
		else:
			# Put the original text back first so undoing the delete restores it.
			state.document.set_node_props(node_id, _before)
			state.delete_nodes([node_id], "Delete text")
		return
	if is_new:
		state.commit_live_insert([node_id], "Add text")
		return
	# Only the text and the box it changed belong to this step; typography
	# edits made from the design panel during the session have their own.
	var after: Dictionary = state.snapshot([node_id])[node_id]
	var before := after.duplicate()
	for key in ["text", "name", "x", "y", "width", "height"]:
		if _before.has(key):
			before[key] = _before[key]
	state.commit_props("Edit text", {node_id: before}, {node_id: after}, true)
