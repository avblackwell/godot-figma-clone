class_name DesignDocument
extends RefCounted
## An ordered list of layers (back to front) plus page settings, and the
## images that image fills refer to.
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
## Image store: hash -> original file bytes. Images are only ever added
## while a document is open (adding is idempotent and needs no undo); saving
## writes just the images that layers still use.
var images := {}
var _by_id := {}
var _textures := {}
var _image_sizes := {}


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
	return next_name_for(DesignNode.type_label(node_type))


## "<label> N" with N one past the highest number in use.
func next_name_for(label: String) -> String:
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
	_clear_images()
	background = DEFAULT_BACKGROUND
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
		"nodes": node_dicts,
		"images": encode_images(used_image_hashes(nodes)),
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
	var raw_images: Variant = data.get("images", {})
	nodes = new_nodes
	_by_id = seen
	_clear_images()
	if raw_images is Dictionary:
		add_encoded_images(raw_images)
	background = DesignNode.parse_color(data.get("background", ""), DEFAULT_BACKGROUND)
	reset.emit()
	changed.emit()
	return OK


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
