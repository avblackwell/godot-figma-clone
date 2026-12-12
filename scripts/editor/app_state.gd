class_name AppState
extends Node
## Owns the open document and the editor state around it: selection, active
## tool, undo history, clipboard and file path.
##
## Every user edit goes through this class so it lands in the undo history.
## Edits to layers are recorded against the page they were made on: undoing
## one while another page is open switches back to that page first. New undo
## steps that touch layers should wrap their callables with on_page().
## Live interactions (dragging, scrubbing, colour picking) change the document
## directly while the pointer moves and then call commit_props() or
## commit_live_insert() once with the before/after state.

signal selection_changed
signal tool_changed(tool: int)
## The file path or the unsaved-changes flag changed.
signal file_state_changed

enum Tool { MOVE, HAND, RECT, ELLIPSE, LINE }

const CLIPBOARD_FORMAT := "godot-design-clipboard"

var document := DesignDocument.new()
var undo_redo := UndoRedo.new()
var selection: Array = []
var tool: int = Tool.MOVE
## The shape tool the toolbar's shape button shows (last one used).
var last_shape_tool: int = Tool.RECT
var file_path := ""
var _saved_version := 0
var _clipboard := ""
## Page id -> the selection that page had when it was last left.
var _page_selection := {}


func _init() -> void:
	_saved_version = undo_redo.get_version()
	undo_redo.version_changed.connect(_on_version_changed)
	document.node_removed.connect(_on_node_removed)
	document.reset.connect(_on_document_reset)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(undo_redo):
		undo_redo.version_changed.disconnect(_on_version_changed)
		undo_redo.free()


static func node_type_for_tool(t: int) -> String:
	match t:
		Tool.RECT:
			return DesignNode.TYPE_RECT
		Tool.ELLIPSE:
			return DesignNode.TYPE_ELLIPSE
		Tool.LINE:
			return DesignNode.TYPE_LINE
	return ""


static func is_shape_tool(t: int) -> bool:
	return node_type_for_tool(t) != ""


## Maps a layer's geometry from one bounding box to another. Used for resizing
## a selection on the canvas and for editing X/Y/W/H in the properties panel.
static func map_props(data: Dictionary, from: Rect2, to: Rect2) -> Dictionary:
	var factor := Vector2(
		to.size.x / from.size.x if from.size.x > 0.0 else 1.0,
		to.size.y / from.size.y if from.size.y > 0.0 else 1.0)
	var pos := Vector2(float(data["x"]), float(data["y"]))
	var extent := Vector2(float(data["width"]), float(data["height"]))
	var new_pos := to.position + (pos - from.position) * factor
	var new_extent := extent * factor
	return {"x": new_pos.x, "y": new_pos.y, "width": new_extent.x, "height": new_extent.y}


## Union of the bounds described by a snapshot from snapshot().
static func snapshot_bounds(snap: Dictionary) -> Rect2:
	var has_any := false
	var bounds := Rect2()
	for id in snap:
		var d: Dictionary = snap[id]
		var r := Rect2(float(d["x"]), float(d["y"]), float(d["width"]), float(d["height"])).abs()
		bounds = r if not has_any else bounds.merge(r)
		has_any = true
	return bounds


# --- File state -------------------------------------------------------------

func is_dirty() -> bool:
	return undo_redo.get_version() != _saved_version


func get_document_title() -> String:
	if file_path == "":
		return "Untitled"
	return file_path.get_file().get_basename()


func new_document() -> void:
	_page_selection.clear()
	document.clear()
	_reset_history("")


func open_file(path: String) -> Error:
	var err := document.load_from_file(path)
	if err != OK:
		return err
	_page_selection.clear()
	_reset_history(path)
	return OK


func save_file(path: String) -> Error:
	var err := document.save_to_file(path)
	if err != OK:
		return err
	file_path = path
	_saved_version = undo_redo.get_version()
	file_state_changed.emit()
	return OK


func _reset_history(path: String) -> void:
	undo_redo.clear_history()
	_saved_version = undo_redo.get_version()
	file_path = path
	set_tool(Tool.MOVE)
	file_state_changed.emit()


func _on_version_changed() -> void:
	file_state_changed.emit()


# --- Tools ------------------------------------------------------------------

func set_tool(t: int) -> void:
	if is_shape_tool(t):
		last_shape_tool = t
	if tool == t:
		return
	tool = t
	tool_changed.emit(t)


# --- Selection --------------------------------------------------------------

func set_selection(ids: Array) -> void:
	var clean := []
	for id in ids:
		if document.has_node_id(id) and not clean.has(id):
			clean.append(id)
	if clean == selection:
		return
	selection = clean
	selection_changed.emit()


func clear_selection() -> void:
	set_selection([])


func select_all() -> void:
	var ids := []
	for node in document.nodes:
		if node.visible and not node.locked:
			ids.append(node.id)
	set_selection(ids)


func is_selected(id: String) -> bool:
	return selection.has(id)


func toggle_selected(id: String) -> void:
	var ids := selection.duplicate()
	if ids.has(id):
		ids.erase(id)
	else:
		ids.append(id)
	set_selection(ids)


## Selected layers in back-to-front order.
func get_selected_nodes() -> Array:
	var out := []
	for node in document.nodes:
		if selection.has(node.id):
			out.append(node)
	return out


## Selected layers that may be moved or resized (not locked).
func get_editable_ids() -> Array:
	var ids := []
	for node in get_selected_nodes():
		if not node.locked:
			ids.append(node.id)
	return ids


func get_selection_bounds(editable_only := true) -> Rect2:
	var ids := get_editable_ids() if editable_only else selection
	var has_any := false
	var bounds := Rect2()
	for id in ids:
		var node := document.get_node_by_id(id)
		if node == null:
			continue
		bounds = node.get_bounds() if not has_any else bounds.merge(node.get_bounds())
		has_any = true
	return bounds


func _on_node_removed(id: String) -> void:
	if selection.has(id):
		selection.erase(id)
		selection_changed.emit()


func _on_document_reset() -> void:
	selection = []
	selection_changed.emit()


# --- Undoable edits ---------------------------------------------------------

## id -> property dictionary for each existing id.
func snapshot(ids: Array) -> Dictionary:
	var out := {}
	for id in ids:
		var node := document.get_node_by_id(id)
		if node:
			out[id] = node.to_dict()
	return out


## Records a property change. Pass already_applied=true when the document was
## changed live during a drag; merge=true folds repeated actions with the same
## name (arrow-key nudges) into one undo step.
func commit_props(action: String, before: Dictionary, after: Dictionary, already_applied := false, merge := false) -> void:
	if before.is_empty() or before == after:
		return
	undo_redo.create_action(action, UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(on_page(_apply_snapshot.bind(after)))
	undo_redo.add_undo_method(on_page(_apply_snapshot.bind(before)))
	undo_redo.commit_action(not already_applied)


## Sets the same properties on several layers as one undo step.
func set_props(ids: Array, props: Dictionary, action: String, merge := false) -> void:
	var before := snapshot(ids)
	var after := {}
	for id in before:
		var data: Dictionary = before[id].duplicate()
		data.merge(props, true)
		after[id] = data
	commit_props(action, before, after, false, merge)


func _apply_snapshot(snap: Dictionary) -> void:
	for id in snap:
		document.set_node_props(id, snap[id])


## Adds new layers on top and selects them.
func add_new_nodes(new_nodes: Array, action: String) -> void:
	if new_nodes.is_empty():
		return
	var entries := []
	var index := document.get_node_count()
	for node in new_nodes:
		entries.append({"index": index, "data": node.to_dict()})
		index += 1
	_commit_insert(action, entries, true)
	set_selection(entries.map(func(e): return e["data"]["id"]))


## Records the insertion of layers that were already added to the document
## during a live interaction (drawing a shape, Alt-dragging a copy).
func commit_live_insert(ids: Array, action: String) -> void:
	var entries := []
	for id in ids:
		var index := document.index_of(id)
		if index >= 0:
			entries.append({"index": index, "data": document.get_node_by_id(id).to_dict()})
	entries.sort_custom(func(a, b): return a["index"] < b["index"])
	_commit_insert(action, entries, false)


func _commit_insert(action: String, entries: Array, execute: bool) -> void:
	if entries.is_empty():
		return
	var ids := entries.map(func(e): return e["data"]["id"])
	undo_redo.create_action(action)
	undo_redo.add_do_method(on_page(_insert_entries.bind(entries)))
	undo_redo.add_undo_method(on_page(_remove_ids.bind(ids)))
	undo_redo.commit_action(execute)


func delete_nodes(ids: Array, action := "Delete") -> void:
	var entries := []
	for id in ids:
		var index := document.index_of(id)
		if index >= 0:
			entries.append({"index": index, "data": document.get_node_by_id(id).to_dict()})
	if entries.is_empty():
		return
	entries.sort_custom(func(a, b): return a["index"] < b["index"])
	var remove_ids := entries.map(func(e): return e["data"]["id"])
	undo_redo.create_action(action)
	undo_redo.add_do_method(on_page(_remove_ids.bind(remove_ids)))
	undo_redo.add_undo_method(on_page(_insert_entries.bind(entries)))
	undo_redo.commit_action()


func _insert_entries(entries: Array) -> void:
	# Entries are sorted by index, so inserting in order restores the stack.
	for entry in entries:
		document.add_node(DesignNode.from_dict(entry["data"]), entry["index"])


func _remove_ids(ids: Array) -> void:
	for id in ids:
		document.remove_node(id)


func delete_selected() -> void:
	delete_nodes(selection.duplicate())


func duplicate_selected() -> void:
	var copies := []
	for node in get_selected_nodes():
		var copy: DesignNode = node.clone_with_new_id()
		copy.position += Vector2(10, 10)
		copies.append(copy)
	add_new_nodes(copies, "Duplicate")


func nudge_selected(delta: Vector2) -> void:
	var before := snapshot(get_editable_ids())
	var after := {}
	for id in before:
		var data: Dictionary = before[id].duplicate()
		data["x"] = float(data["x"]) + delta.x
		data["y"] = float(data["y"]) + delta.y
		after[id] = data
	commit_props("Nudge", before, after, false, true)


func toggle_visible_selected() -> void:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return
	var show := not nodes.all(func(n): return n.visible)
	set_props(selection.duplicate(), {"visible": show}, "Show/Hide")


func toggle_locked_selected() -> void:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return
	var lock := not nodes.all(func(n): return n.locked)
	set_props(selection.duplicate(), {"locked": lock}, "Lock/Unlock")


func set_background(color: Color, before: Color, already_applied := false) -> void:
	if color == before:
		return
	undo_redo.create_action("Change background")
	undo_redo.add_do_method(on_page(document.set_background.bind(color)))
	undo_redo.add_undo_method(on_page(document.set_background.bind(before)))
	undo_redo.commit_action(not already_applied)


# --- Pages ------------------------------------------------------------------

## Wraps an undo/redo callable so it runs on the page that is active now,
## switching back to that page first if needed.
func on_page(callable: Callable) -> Callable:
	return _run_on_page.bind(document.current_page.id, callable)


func _run_on_page(page_id: String, callable: Callable) -> void:
	switch_page(page_id)
	callable.call()


## Opens another page, remembering this page's selection and restoring the
## other page's. Not an undo step.
func switch_page(id: String) -> void:
	if document.get_page(id) == null or document.current_page.id == id:
		return
	_page_selection[document.current_page.id] = selection.duplicate()
	document.set_current_page(id)
	set_selection(_page_selection.get(id, []))


func switch_page_by_offset(offset: int) -> void:
	var index := document.page_index_of(document.current_page.id) + offset
	if index >= 0 and index < document.get_page_count():
		switch_page(document.pages[index].id)


## Adds an empty page after the last one and opens it. Returns its id.
func add_page() -> String:
	var page := DesignPage.create(document.next_page_name())
	_commit_add_page(page, document.get_page_count(), "Add page")
	return page.id


## Copies a page and all its layers (with new ids) right after it, and opens
## the copy. Returns the copy's id.
func duplicate_page(id: String) -> String:
	var source := document.get_page(id)
	if source == null:
		return ""
	var copy := source.duplicate_page(source.name + " copy")
	_commit_add_page(copy, document.page_index_of(id) + 1, "Duplicate page")
	return copy.id


func _commit_add_page(page: DesignPage, index: int, action: String) -> void:
	var previous := document.current_page.id
	undo_redo.create_action(action)
	undo_redo.add_do_method(_insert_page.bind(page, index))
	undo_redo.add_undo_method(_remove_page.bind(page.id, previous))
	undo_redo.commit_action()


## Deletes a page and its layers. The only page cannot be deleted.
func delete_page(id: String) -> void:
	var page := document.get_page(id)
	if page == null or document.get_page_count() <= 1:
		return
	var index := document.page_index_of(id)
	var previous := document.current_page.id
	# Opening the neighbour first keeps "where am I" obvious after a delete.
	var show := previous
	if previous == id:
		show = document.pages[index + 1 if index + 1 < document.get_page_count() else index - 1].id
	undo_redo.create_action("Delete page")
	undo_redo.add_do_method(_remove_page.bind(id, show))
	undo_redo.add_undo_method(_insert_page.bind(page, index, previous))
	undo_redo.commit_action()


func rename_page(id: String, new_name: String) -> void:
	var page := document.get_page(id)
	new_name = new_name.strip_edges()
	if page == null or new_name == "" or page.name == new_name:
		return
	undo_redo.create_action("Rename page")
	undo_redo.add_do_method(document.set_page_name.bind(id, new_name))
	undo_redo.add_undo_method(document.set_page_name.bind(id, page.name))
	undo_redo.commit_action()


func set_page_order(new_order: Array) -> void:
	var old_order := document.get_page_order()
	if old_order == new_order:
		return
	undo_redo.create_action("Reorder pages")
	undo_redo.add_do_method(document.set_page_order.bind(new_order))
	undo_redo.add_undo_method(document.set_page_order.bind(old_order))
	undo_redo.commit_action()


## Moves page `id` to `index` in the list (counted before the move).
func move_page(id: String, index: int) -> void:
	var order := document.get_page_order()
	var from := order.find(id)
	if from < 0:
		return
	order.remove_at(from)
	if index > from:
		index -= 1
	order.insert(clampi(index, 0, order.size()), id)
	set_page_order(order)


func _insert_page(page: DesignPage, index: int, show := "") -> void:
	document.add_page(page, index)
	switch_page(show if show != "" else page.id)


func _remove_page(id: String, show: String) -> void:
	switch_page(show)
	_page_selection.erase(id)
	document.remove_page(id)


## Aligns the editable selection to its own bounding box.
## mode: left, hcenter, right, top, vcenter, bottom.
func align_selection(mode: String) -> void:
	var ids := get_editable_ids()
	if ids.size() < 2:
		return
	var bounds := get_selection_bounds()
	var before := snapshot(ids)
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var r := Rect2(float(d["x"]), float(d["y"]), float(d["width"]), float(d["height"])).abs()
		var shift := Vector2.ZERO
		match mode:
			"left":
				shift.x = bounds.position.x - r.position.x
			"hcenter":
				shift.x = bounds.get_center().x - r.get_center().x
			"right":
				shift.x = bounds.end.x - r.end.x
			"top":
				shift.y = bounds.position.y - r.position.y
			"vcenter":
				shift.y = bounds.get_center().y - r.get_center().y
			"bottom":
				shift.y = bounds.end.y - r.end.y
		d["x"] = roundf(float(d["x"]) + shift.x)
		d["y"] = roundf(float(d["y"]) + shift.y)
		after[id] = d
	commit_props("Align " + mode, before, after)


# --- Layer order ------------------------------------------------------------

func set_order(new_order: Array, action := "Reorder layers") -> void:
	var old_order := document.get_order()
	if old_order == new_order:
		return
	undo_redo.create_action(action)
	undo_redo.add_do_method(on_page(document.set_order.bind(new_order)))
	undo_redo.add_undo_method(on_page(document.set_order.bind(old_order)))
	undo_redo.commit_action()


func bring_forward() -> void:
	var order := document.get_order()
	for i in range(order.size() - 2, -1, -1):
		if selection.has(order[i]) and not selection.has(order[i + 1]):
			var tmp = order[i]
			order[i] = order[i + 1]
			order[i + 1] = tmp
	set_order(order, "Bring forward")


func send_backward() -> void:
	var order := document.get_order()
	for i in range(1, order.size()):
		if selection.has(order[i]) and not selection.has(order[i - 1]):
			var tmp = order[i]
			order[i] = order[i - 1]
			order[i - 1] = tmp
	set_order(order, "Send backward")


func bring_to_front() -> void:
	var order := document.get_order()
	var rest := order.filter(func(id): return not selection.has(id))
	set_order(rest + order.filter(func(id): return selection.has(id)), "Bring to front")


func send_to_back() -> void:
	var order := document.get_order()
	var rest := order.filter(func(id): return not selection.has(id))
	set_order(order.filter(func(id): return selection.has(id)) + rest, "Send to back")


# --- Clipboard --------------------------------------------------------------

func copy_selected() -> bool:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return false
	var data := []
	for node in nodes:
		data.append(node.to_dict())
	_clipboard = JSON.stringify({"format": CLIPBOARD_FORMAT, "nodes": data})
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(_clipboard)
	return true


func cut_selected() -> void:
	if copy_selected():
		delete_nodes(selection.duplicate(), "Cut")


## Pastes on top of the stack, at the copied position, with fresh ids.
func paste() -> void:
	var text := ""
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		text = DisplayServer.clipboard_get()
	var parsed: Variant = JSON.parse_string(text) if text != "" else null
	if not (parsed is Dictionary and str(parsed.get("format", "")) == CLIPBOARD_FORMAT):
		parsed = JSON.parse_string(_clipboard) if _clipboard != "" else null
	if not (parsed is Dictionary) or not (parsed.get("nodes") is Array):
		return
	var copies := []
	for item in parsed["nodes"]:
		if item is Dictionary:
			var node := DesignNode.from_dict(item)
			if node:
				node.id = DesignNode.generate_id()
				copies.append(node)
	add_new_nodes(copies, "Paste")
