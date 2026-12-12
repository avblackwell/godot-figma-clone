class_name DesignDocument
extends RefCounted
## A list of pages, each an ordered list of layers (back to front) with its
## own background. One page is active at a time; `nodes`, `background` and
## the layer methods below all work on the active page, so code that edits
## layers does not need to know about pages.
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
## Pages were added, removed, renamed or reordered.
signal pages_changed
## Another page became active. Followed by `reset` and `changed`, so views of
## the layer list rebuild themselves.
signal current_page_changed
## The layer list was replaced as a whole (new, open, or switching pages).
signal reset
## Emitted after any of the above.
signal changed

const FORMAT := "godot-design-document"
## Version 2 added pages. Version 1 files open as a single page.
const FORMAT_VERSION := 2
const FILE_EXTENSION := "gdesign"
const DEFAULT_BACKGROUND := Color("#f5f5f5")
const PAGE_LABEL := "Page"

var pages: Array[DesignPage] = []
var current_page: DesignPage

## Layers of the active page, back to front.
var nodes: Array[DesignNode]:
	get:
		return current_page.nodes
	set(value):
		current_page.nodes = value
## Background of the active page.
var background: Color:
	get:
		return current_page.background
	set(value):
		current_page.background = value
var _by_id: Dictionary:
	get:
		return current_page.by_id
	set(value):
		current_page.by_id = value


func _init() -> void:
	current_page = DesignPage.create(PAGE_LABEL + " 1")
	pages.append(current_page)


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
	current_page = DesignPage.create(PAGE_LABEL + " 1")
	pages = [current_page]
	pages_changed.emit()
	current_page_changed.emit()
	reset.emit()
	changed.emit()


# --- Pages ------------------------------------------------------------------

func get_page_count() -> int:
	return pages.size()


func get_page(id: String) -> DesignPage:
	for page in pages:
		if page.id == id:
			return page
	return null


func page_index_of(id: String) -> int:
	for i in pages.size():
		if pages[i].id == id:
			return i
	return -1


func get_page_order() -> Array:
	return pages.map(func(p): return p.id)


## The page that holds layer `id`, or null.
func find_page_of(node_id: String) -> DesignPage:
	for page in pages:
		if page.by_id.has(node_id):
			return page
	return null


func add_page(page: DesignPage, index := -1) -> void:
	if page == null or get_page(page.id) != null:
		push_error("Cannot add page: missing or duplicate id")
		return
	if index < 0 or index > pages.size():
		index = pages.size()
	pages.insert(index, page)
	pages_changed.emit()
	changed.emit()


## Removes a page and returns its old index. The last page cannot be removed.
## Removing the active page activates the one that took its place.
func remove_page(id: String) -> int:
	var index := page_index_of(id)
	if index < 0 or pages.size() <= 1:
		return -1
	var was_current := pages[index] == current_page
	pages.remove_at(index)
	pages_changed.emit()
	if was_current:
		set_current_page(pages[mini(index, pages.size() - 1)].id)
	else:
		changed.emit()
	return index


func set_page_name(id: String, new_name: String) -> void:
	var page := get_page(id)
	if page == null or page.name == new_name:
		return
	page.name = new_name
	pages_changed.emit()
	changed.emit()


## Reorders pages to match `order`. Like set_order(), never drops a page.
func set_page_order(order: Array) -> void:
	var new_list: Array[DesignPage] = []
	for id in order:
		var page := get_page(id)
		if page and not new_list.has(page):
			new_list.append(page)
	for page in pages:
		if not new_list.has(page):
			new_list.append(page)
	pages = new_list
	pages_changed.emit()
	changed.emit()


func set_current_page(id: String) -> void:
	var page := get_page(id)
	if page == null or page == current_page:
		return
	current_page = page
	current_page_changed.emit()
	reset.emit()
	changed.emit()


func next_page_name() -> String:
	var highest := pages.size()
	for page in pages:
		if page.name.begins_with(PAGE_LABEL + " "):
			var suffix := page.name.substr(PAGE_LABEL.length() + 1)
			if suffix.is_valid_int():
				highest = maxi(highest, suffix.to_int())
	return "%s %d" % [PAGE_LABEL, highest + 1]


# --- Files ------------------------------------------------------------------

func to_dict() -> Dictionary:
	var page_dicts := []
	for page in pages:
		page_dicts.append(page.to_dict())
	return {
		"format": FORMAT,
		"version": FORMAT_VERSION,
		"current_page": current_page.id,
		"pages": page_dicts,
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
	# Version 1 had one implicit page: top-level layers and background.
	var raw: Variant = data.get("pages") if version >= 2 else [{
		"name": PAGE_LABEL + " 1",
		"background": data.get("background", ""),
		"nodes": data.get("nodes", []),
	}]
	if not (raw is Array):
		return ERR_INVALID_DATA
	if version < 2 and not (data.get("nodes", []) is Array):
		return ERR_INVALID_DATA
	var new_pages: Array[DesignPage] = []
	var taken_nodes := {}
	var taken_pages := {}
	for item in raw:
		if not (item is Dictionary):
			continue
		var page := DesignPage.from_dict(item, taken_nodes)
		if taken_pages.has(page.id):
			page.id = DesignNode.generate_id()
		taken_pages[page.id] = true
		if page.name.strip_edges() == "":
			page.name = "%s %d" % [PAGE_LABEL, new_pages.size() + 1]
		new_pages.append(page)
	if new_pages.is_empty():
		new_pages.append(DesignPage.create(PAGE_LABEL + " 1"))
	pages = new_pages
	current_page = pages[0]
	var saved_current := str(data.get("current_page", ""))
	for page in pages:
		if page.id == saved_current:
			current_page = page
	pages_changed.emit()
	current_page_changed.emit()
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
