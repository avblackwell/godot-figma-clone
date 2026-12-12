class_name DesignDocument
extends RefCounted
## An ordered list of layers (back to front) plus page settings.
##
## The document only knows how to change itself and tell listeners about it.
## Undo/redo, selection and tools live in AppState, which makes every edit go
## through a small set of operations (insert, remove, set properties, reorder).
## Keeping edits in that shape is what later makes collaboration possible.

signal node_added(node: DesignNode)
signal node_removed(id: String)
signal node_changed(id: String)
signal order_changed
signal background_changed
signal export_settings_changed
## The whole document was replaced (new or open).
signal reset
## Emitted after any of the above.
signal changed

const FORMAT := "godot-design-document"
const FORMAT_VERSION := 1
const FILE_EXTENSION := "gdesign"
const DEFAULT_BACKGROUND := Color("#f5f5f5")

var nodes: Array[DesignNode] = []
var background := DEFAULT_BACKGROUND
## Export settings for the whole page (used when nothing is selected).
var export_settings: Array = []
var _by_id := {}


func get_node_count() -> int:
	return nodes.size()


func has_node_id(id: String) -> bool:
	return _by_id.has(id)


func get_node_by_id(id: String) -> DesignNode:
	return _by_id.get(id)


func index_of(id: String) -> int:
	for i in nodes.size():
		if nodes[i].id == id:
			return i
	return -1


func get_order() -> Array:
	var ids := []
	for node in nodes:
		ids.append(node.id)
	return ids


func add_node(node: DesignNode, index := -1) -> void:
	if node == null or _by_id.has(node.id):
		push_error("Cannot add node: missing or duplicate id")
		return
	if index < 0 or index > nodes.size():
		index = nodes.size()
	nodes.insert(index, node)
	_by_id[node.id] = node
	node_added.emit(node)
	changed.emit()


func remove_node(id: String) -> int:
	var index := index_of(id)
	if index < 0:
		return -1
	nodes.remove_at(index)
	_by_id.erase(id)
	node_removed.emit(id)
	changed.emit()
	return index


func set_node_props(id: String, props: Dictionary) -> void:
	var node := get_node_by_id(id)
	if node == null:
		return
	node.apply_dict(props, false)
	node_changed.emit(id)
	changed.emit()


## Reorders layers to match `order` (ids back to front). Ids that are not in
## the document are ignored; layers missing from `order` keep their place at
## the end, so a stale list can never drop a layer.
func set_order(order: Array) -> void:
	var new_list: Array[DesignNode] = []
	var used := {}
	for id in order:
		var node := get_node_by_id(id)
		if node and not used.has(id):
			new_list.append(node)
			used[id] = true
	for node in nodes:
		if not used.has(node.id):
			new_list.append(node)
	nodes = new_list
	order_changed.emit()
	changed.emit()


func set_export_settings(settings: Array) -> void:
	export_settings = DesignExporter.normalize_settings(settings)
	export_settings_changed.emit()
	changed.emit()


func set_background(color: Color) -> void:
	background = color
	background_changed.emit()
	changed.emit()


## Topmost visible, unlocked layer under `point`.
func node_at(point: Vector2, tolerance: float) -> DesignNode:
	for i in range(nodes.size() - 1, -1, -1):
		var node := nodes[i]
		if node.visible and not node.locked and node.hit_test(point, tolerance):
			return node
	return null


func nodes_in_rect(rect: Rect2) -> Array:
	var out := []
	for node in nodes:
		if node.visible and not node.locked and rect.intersects(node.get_bounds(), true):
			out.append(node)
	return out


func get_content_bounds() -> Rect2:
	var has_any := false
	var bounds := Rect2()
	for node in nodes:
		if not node.visible:
			continue
		bounds = node.get_bounds() if not has_any else bounds.merge(node.get_bounds())
		has_any = true
	return bounds


func next_name(node_type: String) -> String:
	var label := DesignNode.type_label(node_type)
	var highest := 0
	for node in nodes:
		if node.name.begins_with(label + " "):
			var suffix := node.name.substr(label.length() + 1)
			if suffix.is_valid_int():
				highest = maxi(highest, suffix.to_int())
	return "%s %d" % [label, highest + 1]


func clear() -> void:
	nodes.clear()
	_by_id.clear()
	background = DEFAULT_BACKGROUND
	export_settings = []
	reset.emit()
	changed.emit()


func to_dict() -> Dictionary:
	var node_dicts := []
	for node in nodes:
		node_dicts.append(node.to_dict())
	return {
		"format": FORMAT,
		"version": FORMAT_VERSION,
		"background": background.to_html(true),
		"exports": export_settings.duplicate(true),
		"nodes": node_dicts,
	}


## Replaces the document with `data`. Leaves the document untouched and
## returns an error if `data` is not a document this version can read.
func load_dict(data: Variant) -> Error:
	if not (data is Dictionary):
		return ERR_INVALID_DATA
	if str(data.get("format", "")) != FORMAT:
		return ERR_FILE_UNRECOGNIZED
	var version := int(data.get("version", 0))
	if version < 1 or version > FORMAT_VERSION:
		return ERR_FILE_UNRECOGNIZED
	var raw: Variant = data.get("nodes", [])
	if not (raw is Array):
		return ERR_INVALID_DATA
	var new_nodes: Array[DesignNode] = []
	var seen := {}
	for item in raw:
		if not (item is Dictionary):
			continue
		var node := DesignNode.from_dict(item)
		if node == null:
			continue
		if seen.has(node.id):
			node.id = DesignNode.generate_id()
		seen[node.id] = node
		new_nodes.append(node)
	nodes = new_nodes
	_by_id = seen
	background = DesignNode.parse_color(data.get("background", ""), DEFAULT_BACKGROUND)
	export_settings = DesignExporter.normalize_settings(data.get("exports", []))
	reset.emit()
	changed.emit()
	return OK


func save_to_file(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(to_dict(), "\t"))
	file.close()
	return OK


func load_from_file(path: String) -> Error:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		return ERR_PARSE_ERROR
	return load_dict(json.data)
