class_name LayersPanel
extends VBoxContainer
## The layer list, frontmost layer at the top.

var state: AppState
var _list: VBoxContainer
var _scroll: ScrollContainer
var _filler: Control
var _rows := {}
var _rebuild_queued := false
var _drop_row: LayerRow
var _drop_side := 0


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)

	var header := MarginContainer.new()
	header.add_theme_constant_override("margin_left", 16)
	header.add_theme_constant_override("margin_top", 10)
	header.add_theme_constant_override("margin_bottom", 6)
	var title := Label.new()
	title.text = "Layers"
	title.theme_type_variation = "SectionLabel"
	header.add_child(title)
	add_child(header)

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
	var nodes := state.document.nodes
	for i in range(nodes.size() - 1, -1, -1):
		var row := LayerRow.new(self, nodes[i].id)
		_list.add_child(row)
		_rows[nodes[i].id] = row


func _on_node_changed(id: String) -> void:
	var row: LayerRow = _rows.get(id)
	if row:
		row.queue_redraw()


func _on_selection_changed() -> void:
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


func rename(id: String, new_name: String) -> void:
	var node := state.document.get_node_by_id(id)
	if node and node.name != new_name:
		state.set_props([id], {"name": new_name}, "Rename")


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
	# Dropped below the last row: send to the back.
	var order := state.document.get_order().filter(func(id): return not data["ids"].has(id))
	var moved := state.document.get_order().filter(func(id): return data["ids"].has(id))
	state.set_order(moved + order)
	set_drop_hint(null, 0)


## Moves `ids` next to `target_id`: above it in the list (in front) or below.
func drop_layers(ids: Array, target_id: String, above: bool) -> void:
	set_drop_hint(null, 0)
	if ids.has(target_id):
		return
	var order := state.document.get_order()
	var moved := order.filter(func(id): return ids.has(id))
	var rest := order.filter(func(id): return not ids.has(id))
	var target_index := rest.find(target_id)
	if target_index < 0:
		return
	# The list is drawn front to back, so "above" means a higher index.
	var insert_at := target_index + 1 if above else target_index
	var new_order := rest.slice(0, insert_at) + moved + rest.slice(insert_at)
	state.set_order(new_order)
	state.set_selection(moved)
