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
##
## Styles follow the text: typed text takes the style of the character
## before the caret (or of the text it replaces). Style changes from the
## design panel or shortcuts apply to the selected characters; with only a
## caret they become the style of what is typed next (`typing_style`), and
## list styles apply to the caret's paragraph. They are part of this
## session's undo history and of its one step in the editor's.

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
## Style overrides for the next typed text (cleared when the caret moves).
var typing_style := {}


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
	typing_style = {}
	changed.emit()


func select_all() -> void:
	typing_style = {}
	anchor = 0
	caret = get_text().length()
	changed.emit()


func select_range(from: int, to: int) -> void:
	var n := get_text().length()
	typing_style = {}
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
	var node := get_node()
	if node == null:
		return
	var ov := TextStyles.at(node.style_runs, r.x) if has_selection() else node.typing_overrides(r.x)
	if not typing_style.is_empty():
		ov = TextStyles.merge_overrides(ov, typing_style, node.base_text_style())
	if has_selection():
		_record("replace")
		_last_edit_kind = kind # Typing after replacing joins the same step.
	else:
		_record(kind)
	_replace(r.x, r.y, s, ov)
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
	if not word and _at_list_item_start():
		# Backspace at the start of a nested list item moves it out a level;
		# at the first level it ends the list there.
		_outdent_or_end_list()
		return
	var from := _word_left(caret) if word else caret - 1
	_record("delete")
	_replace(from, caret, "", {})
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
	_replace(caret, to, "", {})
	changed.emit()


func _delete_selection() -> void:
	var r := selection_range()
	_record("cut")
	_replace(r.x, r.y, "", {})
	caret = r.x
	anchor = caret
	changed.emit()


## Replaces characters from..to with `s`, which takes the overrides `ov`.
func _replace(from: int, to: int, s: String, ov: Dictionary) -> void:
	var node := get_node()
	var t := node.text
	var runs := TextStyles.splice(node.style_runs, t.length(), from, to, s.length(), ov)
	state.document.set_node_props(node_id, {"text": t.substr(0, from) + s + t.substr(to), "styles": runs})


## Sets character style properties (TextStyles.CHAR_KEYS) from the design
## panel or a shortcut: on the selection, on the caret's paragraph for list
## styles, otherwise on what is typed next. Empty text takes them as its
## base style. `kind` joins repeated changes (scrubbing) into one undo step.
func apply_style(props: Dictionary, kind := "style") -> void:
	var node := get_node()
	if node == null:
		return
	var r := selection_range()
	var paragraph := props.keys().any(func(k): return TextStyles.PARAGRAPH_KEYS.has(k))
	if node.text == "":
		_record(kind)
		state.document.set_node_props(node_id, node.whole_text_style_props(props))
	elif has_selection() or paragraph:
		_record(kind)
		state.document.set_node_props(node_id, node.range_style_props(r.x, r.y, props))
	else:
		var base := node.base_text_style()
		var current := TextStyles.merge_overrides(node.typing_overrides(caret), typing_style, base)
		var wanted := TextStyles.merge_overrides(current, props, base)
		# Keep only what differs from the text around the caret.
		var around := node.typing_overrides(caret)
		typing_style = {}
		for key in wanted:
			if not around.has(key) or not TextStyles.same_value(around[key], wanted[key]):
				typing_style[key] = wanted[key]
		for key in around:
			if not wanted.has(key):
				typing_style[key] = base[key]
	if kind != "scrub":
		_last_edit_kind = ""
	changed.emit()


## Changes character key `key` with `fn` (old value -> new value) on the
## selection, keeping each range's own starting value; with only a caret,
## on what is typed next.
func map_style(key: String, fn: Callable, kind := "style") -> void:
	var node := get_node()
	if node == null:
		return
	var r := selection_range()
	if r.x == r.y:
		apply_style({key: fn.call(style_values(key)[0])}, kind)
		return
	_record(kind)
	state.document.set_node_props(node_id, node.map_style_props(r.x, r.y, key, fn))
	if kind != "scrub":
		_last_edit_kind = ""
	changed.emit()


## Values of a character key for the design panel: over the selection, or
## what typing at the caret would get.
func style_values(key: String) -> Array:
	var node := get_node()
	if node == null:
		return []
	var r := selection_range()
	if r.x == r.y and typing_style.has(key):
		return [typing_style[key]]
	if r.x == r.y and key == "line_height" and typing_style.has("line_height_unit"):
		return [[float(typing_style.get("line_height", node.line_height)), str(typing_style["line_height_unit"])]]
	return node.text_style_values(key, r.x, r.y)


## List style of the paragraph holding `index`.
func _paragraph_list(index: int) -> String:
	var node := get_node()
	var t := node.text
	var a := index
	while a > 0 and t[a - 1] != "\n":
		a -= 1
	if t == "" or node.style_runs.is_empty():
		return node.list_type
	var ov := TextStyles.at(node.style_runs, a if a < t.length() else a - 1)
	return str(ov.get("list_type", node.list_type))


## Nesting level of the paragraph holding `index` (0 outside lists).
func _paragraph_level(index: int) -> int:
	var node := get_node()
	var t := node.text
	var a := index
	while a > 0 and t[a - 1] != "\n":
		a -= 1
	if t == "" or node.style_runs.is_empty():
		return node.list_level
	var ov := TextStyles.at(node.style_runs, a if a < t.length() else a - 1)
	return int(ov.get("list_level", node.list_level))


## True when the caret's paragraph, or any selected one, is a list item.
func _in_list() -> bool:
	var node := get_node()
	if node == null:
		return false
	var r := selection_range()
	if r.x == r.y or node.text == "":
		return _paragraph_list(caret) != TextStyles.LIST_NONE
	var p := TextStyles.paragraph_range(node.text, r.x, r.y)
	return node.text_style_values("list_type", p.x, p.y).any(func(v): return v != TextStyles.LIST_NONE)


## Moves the list items of the caret's paragraph (or of every selected
## paragraph) `delta` levels deeper (negative: back out), each from its own
## level. Paragraphs that are not list items stay as they are.
func change_list_level(delta: int) -> void:
	var node := get_node()
	if node == null:
		return
	var r := selection_range()
	var p := TextStyles.paragraph_range(node.text, r.x, r.y) if node.text != "" else Vector2i.ZERO
	var before := str(node.style_runs) + str(node.list_level)
	var props := {}
	if node.text == "" or (p.x <= 0 and p.y >= node.text.length() and not node.has_mixed_styles()):
		props = {"list_level": clampi(node.list_level + delta, 0, TextStyles.MAX_LIST_LEVEL)} if node.list_type != TextStyles.LIST_NONE else {}
	else:
		var n := node.text.length()
		var chars := TextStyles.expand(node.style_runs, n)
		var base := node.base_text_style()
		var cache := {}
		for i in range(p.x, p.y):
			var ov: Dictionary = chars[i]
			if str(ov.get("list_type", node.list_type)) == TextStyles.LIST_NONE:
				continue
			if not cache.has(ov):
				var level := clampi(int(ov.get("list_level", node.list_level)) + delta, 0, TextStyles.MAX_LIST_LEVEL)
				cache[ov] = TextStyles.merge_overrides(ov, {"list_level": level}, base)
			chars[i] = cache[ov]
		props = {"styles": TextStyles.compress(chars)}
	if props.is_empty() or str(props.get("styles", node.style_runs)) + str(props.get("list_level", node.list_level)) == before:
		return
	_record("list")
	state.document.set_node_props(node_id, props)
	_last_edit_kind = ""
	changed.emit()


func _outdent_or_end_list() -> void:
	if _paragraph_level(caret) > 0:
		change_list_level(-1)
	else:
		apply_style({"list_type": TextStyles.LIST_NONE, "list_level": 0}, "list")


func _at_list_item_start() -> bool:
	if has_selection():
		return false
	var t := get_text()
	if caret > 0 and t[caret - 1] != "\n":
		return false
	return _paragraph_list(caret) != TextStyles.LIST_NONE


func _on_empty_list_item() -> bool:
	var t := get_text()
	if has_selection():
		return false
	var empty := (caret == 0 or t[caret - 1] == "\n") and (caret >= t.length() or t[caret] == "\n")
	return empty and _paragraph_list(caret) != TextStyles.LIST_NONE


## Typing runs merge into one undo step; anything else starts a new one.
func _record(kind: String) -> void:
	if kind == _last_edit_kind and kind in ["type", "delete", "scrub"]:
		return
	_last_edit_kind = kind
	_undo.append(_entry())
	if _undo.size() > UNDO_LIMIT:
		_undo.pop_front()
	_redo.clear()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(_entry())
	_restore(_undo.pop_back())


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_entry())
	_restore(_redo.pop_back())


func _entry() -> Dictionary:
	var node := get_node()
	var props := node.base_text_style() if node else {}
	props["text"] = get_text()
	props["styles"] = node.style_runs.duplicate(true) if node else []
	# The whole fill stack, so undo keeps gradients and extra fills.
	if node:
		props["fills"] = node.fills.duplicate(true)
	return {"props": props, "caret": caret, "anchor": anchor}


func _restore(entry: Dictionary) -> void:
	_last_edit_kind = ""
	typing_style = {}
	state.document.set_node_props(node_id, entry["props"])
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
			if _on_empty_list_item():
				# Enter on an empty list item moves it out a level, or ends
				# the list at the first level.
				_outdent_or_end_list()
				return true
			insert("\n", "newline")
			return true
		KEY_TAB:
			# In a list, Tab nests the item one level deeper and Shift+Tab
			# moves it back out; elsewhere Tab types a tab.
			if _in_list():
				change_list_level(-1 if shift else 1)
			elif not shift:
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
				if shift:
					return false # Strikethrough.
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
	for key in ["text", "name", "x", "y", "width", "height", "styles"] + TextStyles.CHAR_KEYS:
		if _before.has(key):
			before[key] = _before[key]
	state.commit_props("Edit text", {node_id: before}, {node_id: after}, true)
