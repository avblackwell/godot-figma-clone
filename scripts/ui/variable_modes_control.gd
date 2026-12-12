class_name VariableModesControl
extends VBoxContainer
## Picks the variable modes of the page (nothing selected) or of the
## selected layers: a header button opens a menu with every collection that
## has more than one mode, and each collection set here gets a row with a
## mode menu. "Auto" goes back to the mode the layer inherits from its
## parent frame or page.

var state: AppState
## true: acts on the open page; false: on the selected layers.
var for_page := false
## Button for the section header that opens the collection menu.
var header_button: ToolbarButton
var _menu: PopupMenu


func _init(p_state: AppState, p_for_page: bool) -> void:
	state = p_state
	for_page = p_for_page
	add_theme_constant_override("separation", 4)
	header_button = ToolbarButton.new("variable_modes", "Apply variable mode", Vector2(24, 24))
	header_button.pressed.connect(_open_menu)
	_menu = PopupMenu.new()
	_menu.id_pressed.connect(_on_menu)
	add_child(_menu)


## Collection id -> mode id set on the target ("" when the layers differ).
func current_modes() -> Dictionary:
	if for_page:
		return state.document.current_page.variable_modes.duplicate()
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		return {}
	var out := {}
	for c in state.document.library.collections:
		var cid: String = c["id"]
		var values := nodes.map(func(n): return str(n.variable_modes.get(cid, "")))
		if values.any(func(v): return v != ""):
			out[cid] = values[0] if values.all(func(v): return v == values[0]) else ""
	return out


func set_mode(collection_id: String, mode_id: String) -> void:
	if for_page:
		state.set_page_variable_mode(collection_id, mode_id)
	else:
		state.set_variable_mode(collection_id, mode_id)


## Mode a target would use with Auto: the parent's or the page's.
func _inherited_mode(collection_id: String) -> String:
	var lib := state.document.library
	var mode := ""
	if not for_page:
		var nodes := state.get_selected_nodes()
		if not nodes.is_empty():
			var parent := state.document.get_parent(nodes[0])
			mode = state.document.mode_for(parent, collection_id) if parent else str(state.document.current_page.variable_modes.get(collection_id, ""))
	if mode == "" or not lib.has_mode(collection_id, mode):
		mode = lib.default_mode(collection_id)
	return lib.mode_name(collection_id, mode)


func refresh() -> void:
	var lib := state.document.library
	var switchable := lib.collections_with_modes()
	header_button.visible = not switchable.is_empty()
	for c in get_children():
		if c != _menu:
			remove_child(c)
			c.queue_free()
	var modes := current_modes()
	for c in switchable:
		var cid: String = c["id"]
		if not modes.has(cid):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(16, 26)
		icon.draw.connect(func(): Icons.draw(icon, "variable_modes", Rect2(0, 6, 14, 14), UiTheme.TEXT_SECONDARY))
		row.add_child(icon)
		var label := Label.new()
		label.text = str(c["name"])
		label.clip_text = true
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(label)
		var pick := OptionButton.new()
		pick.focus_mode = FOCUS_NONE
		pick.custom_minimum_size = Vector2(100, 26)
		pick.add_item("Auto (%s)" % _inherited_mode(cid))
		pick.set_item_metadata(0, "")
		for m in c["modes"]:
			pick.add_item(str(m["name"]))
			pick.set_item_metadata(pick.item_count - 1, m["id"])
			if m["id"] == modes[cid]:
				pick.select(pick.item_count - 1)
		if modes[cid] == "":
			pick.select(-1)
			pick.text = "Mixed"
		pick.item_selected.connect(func(i): set_mode(cid, str(pick.get_item_metadata(i))))
		row.add_child(pick)
		var remove := ToolbarButton.new("minus", "Use the inherited mode", Vector2(24, 24))
		remove.pressed.connect(func(): set_mode(cid, ""))
		row.add_child(remove)
		add_child(row)


func _open_menu() -> void:
	_menu.clear()
	var modes := current_modes()
	var lib := state.document.library
	var id := 0
	for c in lib.collections_with_modes():
		_menu.add_separator(str(c["name"]))
		_menu.add_radio_check_item("Auto (%s)" % _inherited_mode(c["id"]), id)
		_menu.set_item_metadata(_menu.get_item_index(id), [c["id"], ""])
		_menu.set_item_checked(_menu.get_item_index(id), not modes.has(c["id"]))
		id += 1
		for m in c["modes"]:
			_menu.add_radio_check_item(str(m["name"]), id)
			_menu.set_item_metadata(_menu.get_item_index(id), [c["id"], m["id"]])
			_menu.set_item_checked(_menu.get_item_index(id), modes.get(c["id"]) == m["id"])
			id += 1
	_menu.reset_size()
	var r := header_button.get_global_rect()
	_menu.popup(Rect2i(Vector2i(r.position + Vector2(r.size.x - 180, r.size.y + 4)), Vector2i(180, 0)))


func _on_menu(id: int) -> void:
	var m: Array = _menu.get_item_metadata(_menu.get_item_index(id))
	set_mode(m[0], m[1])
