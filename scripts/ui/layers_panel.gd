class_name LayersPanel
extends VBoxContainer
## The layer list, frontmost layer at the top. Frames and groups show their
## children indented below them and can be expanded or collapsed; selecting a
## layer on the canvas expands the containers around it.

var state: AppState
var _list: VBoxContainer
var _scroll: ScrollContainer
var _filler: Control
var _rows := {}
var _rebuild_queued := false
var _drop_row: LayerRow
var _drop_side := 0
## Ids of expanded frames and groups.
var _expanded := {}
var _title: Label
var _search: LineEdit
var _filter := ""
var _empty_hint: Label


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)

	var header := MarginContainer.new()
	header.add_theme_constant_override("margin_left", 16)
	header.add_theme_constant_override("margin_top", 10)
	header.add_theme_constant_override("margin_bottom", 6)
	header.add_theme_constant_override("margin_right", 12)
	var header_box := VBoxContainer.new()
	header.add_child(header_box)
	_title = Label.new()
	_title.text = "Layers"
	_title.theme_type_variation = "SectionLabel"
	header_box.add_child(_title)
	_search = LineEdit.new()
	_search.placeholder_text = "Find layers"
	_search.clear_button_enabled = true
	_search.visible = false
	_search.text_changed.connect(set_filter)
	_search.gui_input.connect(func(e):
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			show_search(false))
	header_box.add_child(_search)
	add_child(header)
	_empty_hint = Label.new()
	_empty_hint.theme_type_variation = "SecondaryLabel"
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_hint.custom_minimum_size = Vector2(0, 0)
	var hint_margin := MarginContainer.new()
	hint_margin.add_theme_constant_override("margin_left", 16)
	hint_margin.add_theme_constant_override("margin_right", 16)
	hint_margin.add_child(_empty_hint)
	add_child(hint_margin)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.size_flags_vertical = SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 0)
	_scroll.add_child(content)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 0)
	content.add_child(_list)
	_filler = Control.new()
	_filler.size_flags_vertical = SIZE_EXPAND_FILL
	_filler.mouse_filter = MOUSE_FILTER_STOP
	_filler.gui_input.connect(_on_filler_input)
	_filler.set_drag_forwarding(Callable(), _filler_can_drop, _filler_drop)
	content.add_child(_filler)

	state.document.node_added.connect(func(_n): _queue_rebuild())
	state.document.node_removed.connect(func(_id): _queue_rebuild())
	state.document.order_changed.connect(_queue_rebuild)
	state.document.reset.connect(_queue_rebuild)
	state.document.node_changed.connect(_on_node_changed)
	state.selection_changed.connect(_on_selection_changed)
	_rebuild()


func get_row(id: String) -> LayerRow:
	return _rows.get(id)


func _queue_rebuild() -> void:
	if not _rebuild_queued:
		_rebuild_queued = true
		_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_queued = false
	for child in _list.get_children():
		child.queue_free()
		_list.remove_child(child)
	_rows.clear()
	_add_rows(state.document.get_child_map(), "", 0)
	_apply_filter()


func _add_rows(child_map: Dictionary, parent_id: String, depth: int) -> void:
	var children: Array = child_map.get(parent_id, [])
	for i in range(children.size() - 1, -1, -1):
		var node: DesignNode = children[i]
		var row := LayerRow.new(self, node.id)
		row.depth = depth
		row.has_children = child_map.has(node.id) and not child_map[node.id].is_empty()
		_list.add_child(row)
		_rows[node.id] = row
		if row.has_children and is_expanded(node.id):
			_add_rows(child_map, node.id, depth + 1)


func is_expanded(id: String) -> bool:
	return _expanded.has(id)


func toggle_expanded(id: String) -> void:
	if _expanded.has(id):
		_expanded.erase(id)
	else:
		_expanded[id] = true
	_rebuild()


## True when one of the layer's containers is selected (drawn with a lighter
## highlight).
func is_inside_selection(id: String) -> bool:
	for a in state.document.get_ancestors(id):
		if state.is_selected(a.id):
			return true
	return false


## Find mode: a search field that filters the list by layer name.
func show_search(on: bool) -> void:
	_search.visible = on
	_title.visible = not on
	if on:
		_search.grab_focus()
		_search.select_all()
	else:
		_search.text = ""
		set_filter("")


func is_searching() -> bool:
	return _search.visible


func set_filter(text: String) -> void:
	_filter = text.strip_edges().to_lower()
	_apply_filter()


func _apply_filter() -> void:
	var shown := 0
	for id in _rows:
		var node := state.document.get_node_by_id(id)
		var row: LayerRow = _rows[id]
		row.visible = _filter == "" or (node and node.name.to_lower().contains(_filter))
		if row.visible:
			shown += 1
	if state.document.get_node_count() == 0:
		_empty_hint.text = "Draw a shape with the tools at the bottom, or press R, O or L."
	elif shown == 0:
		_empty_hint.text = "No layers match \"%s\"." % _filter
	else:
		_empty_hint.text = ""
	_empty_hint.get_parent().visible = _empty_hint.text != ""


func _on_node_changed(id: String) -> void:
	var row: LayerRow = _rows.get(id)
	if row:
		row.queue_redraw()
		if _filter != "":
			_apply_filter()


func _on_selection_changed() -> void:
	var expanded_more := false
	for id in state.selection:
		for a in state.document.get_ancestors(id):
			if not _expanded.has(a.id):
				_expanded[a.id] = true
				expanded_more = true
	if expanded_more:
		_rebuild()
	for row in _rows.values():
		row.queue_redraw()
	if state.selection.size() > 0:
		_scroll_to_selection.call_deferred()


func _scroll_to_selection() -> void:
	if state.selection.is_empty():
		return
	var row: LayerRow = _rows.get(state.selection[state.selection.size() - 1])
	if row and _scroll.is_ancestor_of(row):
		_scroll.ensure_control_visible(row)


func _on_filler_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().gui_release_focus()
		state.clear_selection()


func row_clicked(id: String, additive: bool) -> void:
	get_viewport().gui_release_focus()
	if additive:
		state.toggle_selected(id)
	else:
		state.set_selection([id])


func toggle_visible(id: String) -> void:
	var node := state.document.get_node_by_id(id)
	if node:
		state.set_props([id], {"visible": not node.visible}, "Show/Hide")


func toggle_locked(id: String) -> void:
	var node := state.document.get_node_by_id(id)
	if node:
		state.set_props([id], {"locked": not node.locked}, "Lock/Unlock")


## Opens the name field of layer `id`'s row (Ctrl+R with one layer).
func start_rename(id: String) -> void:
	var row: LayerRow = _rows.get(id)
	if row == null:
		return
	if _scroll.is_ancestor_of(row):
		_scroll.ensure_control_visible(row)
	row.start_rename()


func rename(id: String, new_name: String) -> void:
	var node := state.document.get_node_by_id(id)
	if node and node.name != new_name:
		state.set_props([id], {"name": new_name, "auto_name": false}, "Rename")


# --- Drag and drop ----------------------------------------------------------

func set_drop_hint(row: LayerRow, side: int) -> void:
	if _drop_row == row and _drop_side == side:
		return
	var old := _drop_row
	_drop_row = row
	_drop_side = side
	if old and is_instance_valid(old):
		old.queue_redraw()
	if row:
		row.queue_redraw()


func get_drop_hint(row: LayerRow) -> int:
	return _drop_side if row == _drop_row else 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		set_drop_hint(null, 0)


func _filler_can_drop(_pos: Vector2, data: Variant) -> bool:
	var ok: bool = data is Dictionary and data.get("type") == "design_layers"
	if ok and _list.get_child_count() > 0:
		set_drop_hint(_list.get_child(_list.get_child_count() - 1), 1)
	return ok


func _filler_drop(_pos: Vector2, data: Variant) -> void:
	# Dropped below the last row: send to the back of the page.
	set_drop_hint(null, 0)
	state.move_layers(data["ids"], "", "", false, "Reorder layers")


## Moves `ids` next to `target_id`, in the same container: above it in the
## list (in front) or below.
func drop_layers(ids: Array, target_id: String, above: bool) -> void:
	set_drop_hint(null, 0)
	var target := state.document.get_node_by_id(target_id)
	if target == null or ids.has(target_id):
		return
	state.move_layers(ids, target.parent_id, target_id, above, "Reorder layers")


## Moves `ids` into the frame or group `target_id`, in front of its children.
func drop_into(ids: Array, target_id: String) -> void:
	set_drop_hint(null, 0)
	state.move_layers(ids, target_id, "", true, "Move into " + state.document.get_node_by_id(target_id).name)
	_expanded[target_id] = true
	_queue_rebuild()
