class_name DesignDocument
extends RefCounted
## A list of pages, each an ordered list of layers (back to front) with its
## own background. One page is active at a time; `nodes`, `background` and
## the layer methods below all work on the active page, so code that edits
## layers does not need to know about pages.
## Images that image fills refer to are stored once for the whole document.
##
## Layers form a tree through DesignNode.parent_id. The list order decides the
## stacking order among siblings, so a layer's children need not sit right
## after it in the list, although AppState keeps them that way (depth-first).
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
## Pages were added, removed, renamed or reordered.
signal pages_changed
## Another page became active. Followed by `reset` and `changed`, so views of
## the layer list rebuild themselves.
signal current_page_changed
## Emitted just before another page is opened (lets the canvas finish
## editing text on the page being left).
signal current_page_changing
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
## Export settings of the active page.
var export_settings: Array:
	get:
		return current_page.export_settings
	set(value):
		current_page.export_settings = value
var _by_id: Dictionary:
	get:
		return current_page.by_id
	set(value):
		current_page.by_id = value
## Image store: hash -> original file bytes, shared by all pages. Images are
## only ever added while a document is open (adding is idempotent and needs
## no undo); saving writes just the images that layers still use.
var images := {}
## Layers being dragged around inside an auto layout frame: they keep their
## place in the flow, but auto layout leaves their position to the drag.
var layout_floating := {}
var _textures := {}
var _image_sizes := {}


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
	_refit_groups_from(node.parent_id)
	changed.emit()


func remove_node(id: String) -> int:
	var index := index_of(id)
	if index < 0:
		return -1
	var parent := nodes[index].parent_id
	nodes.remove_at(index)
	_by_id.erase(id)
	node_removed.emit(id)
	_refit_groups_from(parent)
	changed.emit()
	return index


func set_node_props(id: String, props: Dictionary) -> void:
	var node := get_node_by_id(id)
	if node == null:
		return
	var old_parent := node.parent_id
	node.apply_dict(props, false)
	if node.parent_id != old_parent and not _is_valid_parent(node, node.parent_id):
		node.parent_id = old_parent
	node_changed.emit(id)
	if node.parent_id != old_parent:
		_refit_groups_from(old_parent)
		order_changed.emit()
	if node.is_group():
		_refit_group(node)
	elif node.has_auto_layout():
		_layout_frame(node)
	_refit_groups_from(node.parent_id)
	changed.emit()


# --- Hierarchy --------------------------------------------------------------

func get_parent(node: DesignNode) -> DesignNode:
	return _by_id.get(node.parent_id) if node.parent_id != "" else null


## Children of `parent_id` ("" for the page), back to front.
func get_children(parent_id: String) -> Array:
	var out := []
	for node in nodes:
		if node.parent_id == parent_id:
			out.append(node)
	return out


## parent id ("" for the page) -> children back to front, in one pass.
func get_child_map() -> Dictionary:
	var out := {"": []}
	for node in nodes:
		var key := node.parent_id if _by_id.has(node.parent_id) else ""
		if not out.has(key):
			out[key] = []
		out[key].append(node)
	return out


## Ancestors of `id`, nearest first.
func get_ancestors(id: String) -> Array:
	var out := []
	var node := get_node_by_id(id)
	var guard := 0
	while node and node.parent_id != "" and guard < 1000:
		node = get_node_by_id(node.parent_id)
		if node == null:
			break
		out.append(node)
		guard += 1
	return out


func is_ancestor_of(ancestor_id: String, id: String) -> bool:
	for a in get_ancestors(id):
		if a.id == ancestor_id:
			return true
	return false


## Every descendant of `id`, depth-first, back to front.
func get_descendant_ids(id: String, child_map := {}) -> Array:
	if child_map.is_empty():
		child_map = get_child_map()
	var out := []
	for child in child_map.get(id, []):
		out.append(child.id)
		out.append_array(get_descendant_ids(child.id, child_map))
	return out


func get_depth(id: String) -> int:
	return get_ancestors(id).size()


## The nearest frame above `id`, or null.
func get_parent_frame(id: String) -> DesignNode:
	for a in get_ancestors(id):
		if a.is_frame():
			return a
	return null


## True when the node is hidden or locked, directly or through an ancestor.
func is_effectively_visible(node: DesignNode) -> bool:
	if not node.visible:
		return false
	for a in get_ancestors(node.id):
		if not a.visible:
			return false
	return true


func is_effectively_locked(node: DesignNode) -> bool:
	if node.locked:
		return true
	for a in get_ancestors(node.id):
		if a.locked:
			return true
	return false


## All ids depth-first (each layer followed by its children), back to front.
func get_tree_order() -> Array:
	var child_map := get_child_map()
	var out := []
	for root in child_map[""]:
		out.append(root.id)
		out.append_array(get_descendant_ids(root.id, child_map))
	return out


func _is_valid_parent(node: DesignNode, parent_id: String) -> bool:
	if parent_id == "":
		return true
	var parent := get_node_by_id(parent_id)
	if parent == null or not parent.is_container() or parent_id == node.id:
		return false
	return not is_ancestor_of(node.id, parent_id)


## Fits a group to the union of its children's bounds.
func _refit_group(group: DesignNode) -> void:
	var has_any := false
	var bounds := Rect2()
	for child in get_children(group.id):
		bounds = child.get_bounds() if not has_any else bounds.merge(child.get_bounds())
		has_any = true
	if not has_any:
		return
	if group.position != bounds.position or group.size != bounds.size:
		group.position = bounds.position
		group.size = bounds.size
		node_changed.emit(group.id)


## Brings `id` and its ancestors up to date after a change inside them,
## innermost first: groups fit their children and auto layout frames lay
## theirs out again.
func _refit_groups_from(id: String) -> void:
	var guard := 0
	while id != "" and guard < 1000:
		var node := get_node_by_id(id)
		if node == null:
			return
		if node.is_group():
			_refit_group(node)
		elif node.has_auto_layout():
			_layout_frame(node)
		id = node.parent_id
		guard += 1


# --- Auto layout and constraints --------------------------------------------

## Children of `frame` that auto layout places, in flow order.
func get_flow_children(frame: DesignNode) -> Array:
	return get_children(frame.id).filter(func(n): return is_in_flow(n))


## True when the layer is placed by its parent's auto layout.
func is_in_flow(node: DesignNode) -> bool:
	if not node.visible or node.layout_absolute:
		return false
	var parent := get_parent(node)
	return parent != null and parent.has_auto_layout()


## True when a layer can fill its auto layout parent along an axis: turned
## layers and groups keep their size.
static func can_fill(node: DesignNode) -> bool:
	return not node.is_group() and not node.is_transformed()


## Lays out an auto layout frame's children (and resizes the frame where it
## hugs them). `old_rect` is the frame's box before a resize that has
## already been applied, so absolutely positioned children can follow their
## constraints. Runs again while the frame's size keeps changing (filling
## children whose own height depends on their width, such as wrapping text).
func _layout_frame(frame: DesignNode, old_rect := Rect2(), depth := 0) -> void:
	if depth > 64:
		return
	if old_rect == Rect2():
		old_rect = frame.get_rect()
	for _pass in 3:
		var kids := get_flow_children(frame)
		var result := AutoLayout.compute(frame, _layout_items(frame))
		var new_size: Vector2 = result["size"]
		if not new_size.is_equal_approx(frame.size):
			frame.size = new_size
			node_changed.emit(frame.id)
		for i in kids.size():
			if layout_floating.has(kids[i].id):
				continue
			var r: Rect2 = result["rects"][i]
			_place_node(kids[i], Rect2(frame.position + r.position, r.size), depth + 1)
		if AutoLayout.compute(frame, _layout_items(frame))["size"].is_equal_approx(frame.size):
			break
	var new_rect := frame.get_rect()
	if new_rect != old_rect:
		for kid in get_children(frame.id):
			if kid.layout_absolute:
				_place_node(kid, AutoLayout.constrain(kid.get_bounds(), old_rect, new_rect, kid.constraint_h, kid.constraint_v), depth + 1)


func _layout_items(frame: DesignNode) -> Array:
	var items := []
	for kid in get_flow_children(frame):
		var fillable := can_fill(kid)
		items.append({
			"size": kid.get_bounds().size,
			"fill_h": fillable and kid.get_sizing(true) == DesignNode.SIZING_FILL,
			"fill_v": fillable and kid.get_sizing(false) == DesignNode.SIZING_FILL,
		})
	return items


## Moves (and where its size differs, resizes) a layer so its drawn bounds
## become `target`, carrying its descendants: a resized frame lays out its
## children again or applies their constraints, a resized group scales them.
func _place_node(node: DesignNode, target: Rect2, depth := 0) -> void:
	var bounds := node.get_bounds()
	var resize := not target.size.is_equal_approx(bounds.size) and not node.is_transformed()
	if not resize:
		var d := target.position - bounds.position
		if not d.is_zero_approx():
			_translate_subtree(node, d)
		return
	var old_rect := node.get_rect()
	match node.type:
		DesignNode.TYPE_LINE:
			var sx := -1.0 if node.size.x < 0.0 else 1.0
			var sy := -1.0 if node.size.y < 0.0 else 1.0
			node.size = Vector2(target.size.x * sx, target.size.y * sy)
			node.position = Vector2(target.position.x if sx > 0.0 else target.end.x, target.position.y if sy > 0.0 else target.end.y)
		DesignNode.TYPE_TEXT, DesignNode.TYPE_VECTOR:
			node.apply_dict({"width": target.size.x, "height": target.size.y}, false)
			node.position += target.position - node.get_bounds().position
		DesignNode.TYPE_GROUP:
			var kids := get_children(node.id)
			for kid in kids:
				var kb: Rect2 = kid.get_bounds()
				var f := Vector2(
					target.size.x / old_rect.size.x if old_rect.size.x > 0.0 else 1.0,
					target.size.y / old_rect.size.y if old_rect.size.y > 0.0 else 1.0)
				_place_node(kid, Rect2(target.position + (kb.position - old_rect.position) * f, kb.size * f), depth + 1)
			_refit_group(node)
			return
		_:
			node.position = target.position
			node.size = target.size.max(Vector2.ZERO)
	node_changed.emit(node.id)
	if node.is_frame():
		if node.has_auto_layout():
			_layout_frame(node, old_rect, depth + 1)
		else:
			var new_rect := node.get_rect()
			for kid in get_children(node.id):
				_place_node(kid, AutoLayout.constrain(kid.get_bounds(), old_rect, new_rect, kid.constraint_h, kid.constraint_v), depth + 1)


func _translate_subtree(node: DesignNode, delta: Vector2) -> void:
	node.position += delta
	node_changed.emit(node.id)
	for id in get_descendant_ids(node.id):
		var each := get_node_by_id(id)
		each.position += delta
		node_changed.emit(id)


## Lays out every auto layout frame on the page, innermost first.
func relayout_all() -> void:
	var frames := nodes.filter(func(n): return n.has_auto_layout())
	if frames.is_empty():
		return
	frames.sort_custom(func(a, b): return get_depth(a.id) > get_depth(b.id))
	for frame in frames:
		_refit_groups_from(frame.id)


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
	relayout_all()
	order_changed.emit()
	changed.emit()


## Sets a page's export settings (the active page when `page_id` is "").
func set_export_settings(settings: Array, page_id := "") -> void:
	var page := current_page if page_id == "" else get_page(page_id)
	if page == null:
		return
	page.export_settings = DesignExporter.normalize_settings(settings)
	export_settings_changed.emit()
	changed.emit()


func set_background(color: Color) -> void:
	background = color
	background_changed.emit()
	changed.emit()


## Deepest visible, unlocked layer under `point`, front to back. Children of
## a clipping frame only count inside the frame. Groups are never returned
## themselves, only their children; frames are returned when the point is on
## their background.
func node_at(point: Vector2, tolerance: float) -> DesignNode:
	return _node_at_in(get_child_map(), "", point, tolerance)


func _node_at_in(child_map: Dictionary, parent_id: String, point: Vector2, tolerance: float) -> DesignNode:
	var list: Array = child_map.get(parent_id, [])
	for i in range(list.size() - 1, -1, -1):
		var node: DesignNode = list[i]
		if not node.visible or node.locked:
			continue
		if node.is_container():
			var inside := not (node.is_frame() and node.clip_content) or node.get_bounds().has_point(point)
			if inside:
				var hit := _node_at_in(child_map, node.id, point, tolerance)
				if hit:
					return hit
		if node.hit_test(point, tolerance):
			return node
	return null


## Visible, unlocked children of `parent_id` that `rect` touches.
func nodes_in_rect(rect: Rect2, parent_id := "") -> Array:
	var out := []
	for node in get_children(parent_id):
		if node.visible and not node.locked and node.intersects_rect(rect):
			out.append(node)
	return out


func get_content_bounds() -> Rect2:
	var has_any := false
	var bounds := Rect2()
	for node in nodes:
		if not node.visible or node.parent_id != "":
			continue
		bounds = node.get_bounds() if not has_any else bounds.merge(node.get_bounds())
		has_any = true
	return bounds


## "Rectangle 3" and so on. Pass `label` to number a different stem, such as
## "Arrow" for lines drawn with the Arrow tool.
func next_name(node_type: String, label := "") -> String:
	if label == "":
		label = DesignNode.type_label(node_type)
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
	_clear_images()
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
	current_page_changing.emit()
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
		"images": encode_images(used_image_hashes(get_all_nodes())),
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
		"exports": data.get("exports", []),
		"nodes": data.get("nodes", []),
	}]
	if not (raw is Array):
		return ERR_INVALID_DATA
	if version < 2 and not (data.get("nodes", []) is Array):
		return ERR_INVALID_DATA
	var raw_images: Variant = data.get("images", {})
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
	_clear_images()
	if raw_images is Dictionary:
		add_encoded_images(raw_images)
	for page in pages:
		current_page = page
		_repair_tree()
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


## Fixes the open page's layer tree after loading: drops links to missing or
## non-container parents, breaks cycles and fits groups to their children.
func _repair_tree() -> void:
	var seen := _by_id
	for node in nodes:
		var parent: DesignNode = seen.get(node.parent_id)
		if parent == null or not parent.is_container() or parent == node:
			node.parent_id = ""
	for node in nodes:
		var walked := {node.id: true}
		var current := node
		while current.parent_id != "":
			if walked.has(current.parent_id):
				node.parent_id = ""
				break
			walked[current.parent_id] = true
			current = seen[current.parent_id]
	# Fit groups to their children, innermost first.
	var by_depth := nodes.duplicate()
	by_depth.sort_custom(func(a, b): return get_depth(a.id) > get_depth(b.id))
	for node in by_depth:
		if node.is_group():
			_refit_group(node)
		elif node.has_auto_layout():
			_layout_frame(node)


# --- Images -----------------------------------------------------------------

## Adds an image file's bytes to the store. Returns its hash, or "" when the
## bytes are not a readable image.
func add_image(bytes: PackedByteArray) -> String:
	var key := ImagePaint.hash_bytes(bytes)
	if images.has(key):
		return key
	var img := ImagePaint.decode(bytes)
	if img == null:
		return ""
	images[key] = bytes
	_image_sizes[key] = img.get_size()
	return key


## Adds an in-memory image (for example from the clipboard) as a PNG.
func add_image_data(img: Image) -> String:
	if img == null or img.is_empty():
		return ""
	return add_image(img.save_png_to_buffer())


func has_image(key: String) -> bool:
	return images.has(key)


## Pixel size of a stored image, or (0, 0) if it is not in the store.
func get_image_size(key: String) -> Vector2:
	if not _image_sizes.has(key):
		return Vector2.ZERO
	return Vector2(_image_sizes[key])


## A texture for drawing the image. `repeat` gives one that tiles.
func get_image_texture(key: String, repeat := false) -> Texture2D:
	if not images.has(key):
		return null
	if not _textures.has(key):
		var img := ImagePaint.decode(images[key])
		if img == null:
			return null
		if img.is_compressed():
			img.decompress()
		img.generate_mipmaps()
		var tex := ImageTexture.create_from_image(img)
		var pair := []
		for r in [false, true]:
			var ct := CanvasTexture.new()
			ct.diffuse_texture = tex
			ct.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			ct.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED if r else CanvasItem.TEXTURE_REPEAT_DISABLED
			pair.append(ct)
		pair.append(tex)
		_textures[key] = pair
	return _textures[key][1 if repeat else 0]


## The plain texture (for thumbnails in the UI).
func get_image_thumbnail(key: String) -> Texture2D:
	if get_image_texture(key) == null:
		return null
	return _textures[key][2]


## Layers on every page.
func get_all_nodes() -> Array:
	var out := []
	for page in pages:
		out.append_array(page.nodes)
	return out


static func used_image_hashes(list: Array) -> Array:
	var out := []
	for node in list:
		if node.fill_image != "" and not out.has(node.fill_image):
			out.append(node.fill_image)
	return out


## hash -> base64 of the file bytes, for the given hashes that are stored.
func encode_images(keys: Array) -> Dictionary:
	var out := {}
	for key in keys:
		if images.has(key):
			out[key] = Marshalls.raw_to_base64(images[key])
	return out


## Adds images in the shape encode_images() produces. Entries that do not
## decode are skipped.
func add_encoded_images(data: Dictionary) -> void:
	for key in data:
		if images.has(str(key)):
			continue
		var bytes := Marshalls.base64_to_raw(str(data[key]))
		add_image(bytes)


func _clear_images() -> void:
	images.clear()
	_textures.clear()
	_image_sizes.clear()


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
