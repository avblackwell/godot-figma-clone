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
## Styles, variables, collections or modes changed (see DesignLibrary).
signal library_changed
## The layer list was replaced as a whole (new, open, or switching pages).
signal reset
## Emitted after any of the above.
signal changed
## A full-size adjusted image finished in the background; redraw to show it.
signal image_textures_updated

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
		_structure_version += 1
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
## Local styles and variables (see DesignLibrary).
var library := DesignLibrary.new()
## While true, set_node_props() writes every style and variable value into
## the layer, even over values the same call changes (see _link_props()).
var _force_links := false
var _textures := {}
var _image_sizes := {}
## Adjusted images (see ImagePaint.adjust()): "hash|filters" ->
## [texture, repeating texture, plain texture, full size?], least recently
## used first.
var _adjusted := {}
## Decoded images kept for adjusting: hash -> Image, least recently used first.
var _sources := {}
## Small copies of _sources, adjusted while full-size copies bake.
var _source_previews := {}
## Background bakes: hash -> {"task": id, "key": cache key, "next": [cache
## key, filters] or []}.
var _bakes := {}
## Placed files that were scaled down: hash of the file -> stored hash.
var _downscaled_from := {}
## Whether full-size adjusted images are made on a worker thread (showing a
## small copy until then). Tests turn this off to get them at once.
var bake_in_background := true
var _bake_serial := 0
## Boolean groups waiting for end_batch() to work out their result.
var _pending_refit := {}
## Whether derived data (child map, layer data, indices) is kept between
## calls. Off for copies whose layers are changed directly rather than
## through the document (Present mode).
var caches_enabled := true
## Counts changes to the layer tree (layers added, removed, reordered or
## moved to another parent), so get_child_map() can reuse its last result.
var _structure_version := 0
## Page -> [structure version, child map] (see get_child_map()).
var _child_maps := {}
## Layer id -> [layer, its to_dict()], until the layer changes (see
## get_node_dict()).
var _dicts := {}
## [[page, structure version], id -> index] (see get_index_map()).
var _index_map := []


func _init() -> void:
	current_page = DesignPage.create(PAGE_LABEL + " 1")
	pages.append(current_page)


## The layer's data (DesignNode.to_dict()), kept until the document changes
## the layer. Read-only, so it can be shared: duplicate it to change it.
## Layers must only be changed through the document (set_node_props() and
## the like) for this to stay current.
func get_node_dict(node: DesignNode) -> Dictionary:
	if not caches_enabled:
		return node.to_dict()
	var cached: Array = _dicts.get(node.id, [])
	if not cached.is_empty() and cached[0] == node:
		return cached[1]
	var d := node.to_dict()
	_make_read_only(d)
	_dicts[node.id] = [node, d]
	return d


static func _make_read_only(v: Variant) -> void:
	if v is Dictionary:
		for k in v:
			_make_read_only(v[k])
		v.make_read_only()
	elif v is Array:
		for e in v:
			_make_read_only(e)
		v.make_read_only()


## Every change to a layer's own data goes through here (or add_node() and
## remove_node()), also while signals are blocked.
func _emit_node_changed(id: String) -> void:
	_dicts.erase(id)
	node_changed.emit(id)


func get_node_count() -> int:
	return nodes.size()


func has_node_id(id: String) -> bool:
	return _by_id.has(id)


func get_node_by_id(id: String) -> DesignNode:
	return _by_id.get(id)


func index_of(id: String) -> int:
	return get_index_map().get(id, -1)


## Layer id -> its index in `nodes`, kept until the layer tree changes.
func get_index_map() -> Dictionary:
	if caches_enabled and _index_map.size() == 2 and _index_map[0] == [current_page, _structure_version]:
		return _index_map[1]
	var out := {}
	for i in nodes.size():
		out[nodes[i].id] = i
	_index_map = [[current_page, _structure_version], out]
	return out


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
	_dicts.erase(node.id)
	_structure_version += 1
	if node.has_links():
		var linked := _link_props(node, {}, true)
		if not linked.is_empty():
			node.apply_dict(linked, false)
	node_added.emit(node)
	_refit_groups_from(node.parent_id)
	changed.emit()
	_after_change(node.id)


func remove_node(id: String) -> int:
	var index := index_of(id)
	if index < 0:
		return -1
	var parent := nodes[index].parent_id
	nodes.remove_at(index)
	_by_id.erase(id)
	_dicts.erase(id)
	_structure_version += 1
	node_removed.emit(id)
	_refit_groups_from(parent)
	changed.emit()
	_after_change(parent)
	return index


func set_node_props(id: String, props: Dictionary) -> void:
	var node := get_node_by_id(id)
	if node == null:
		return
	var old_parent := node.parent_id
	_dicts.erase(id)
	var tracked := node.is_instance() or node.source_id != ""
	var old_data := node.to_dict() if tracked or node.has_links() or DesignLibrary.data_has_links(props) or props.has("variable_modes") else {}
	node.apply_dict(props, false)
	if node.parent_id != old_parent and not _is_valid_parent(node, node.parent_id):
		node.parent_id = old_parent
	if node.parent_id != old_parent:
		_structure_version += 1
	var modes_moved: bool = node.parent_id != old_parent or (props.has("variable_modes") and old_data.get("variable_modes", {}) != node.variable_modes)
	if node.has_links():
		var relinked := DesignLibrary.link_signature(old_data) != DesignLibrary.link_signature(node.to_dict())
		var linked := _link_props(node, _explicit_keys(props, old_data), _force_links or relinked)
		if not linked.is_empty():
			node.apply_dict(linked, false)
	if tracked and not _syncing:
		_track_overrides(node, props, old_data)
	_emit_node_changed(id)
	if node.parent_id != old_parent:
		_refit_groups_from(old_parent)
		order_changed.emit()
	if node.is_group():
		_refit_group(node)
	elif node.is_boolean():
		_refit_boolean(node)
	elif node.has_auto_layout():
		_layout_frame(node)
	_refit_groups_from(node.parent_id)
	changed.emit()
	if node.parent_id != old_parent:
		_after_change(old_parent)
	_after_change(id)
	if modes_moved and not library.variables.is_empty():
		refresh_links(get_descendant_ids(id))
	if node.is_instance() and not _syncing and sync_enabled and (props.has("prop_values") or props.has("component_id")):
		# A new property value or main component: rebuild the instance (from
		# its outermost instance, which owns the layers inside).
		var outer := node
		for a in get_ancestors(id):
			if a.is_instance():
				outer = a
		queue_component_sync(outer.component_id)


# --- Hierarchy --------------------------------------------------------------

func get_parent(node: DesignNode) -> DesignNode:
	return _by_id.get(node.parent_id) if node.parent_id != "" else null


## Counts changes to the layer tree: layers added, removed, reordered or
## moved to another container.
func get_structure_version() -> int:
	if not caches_enabled:
		_structure_version += 1
	return _structure_version


## Children of `parent_id` ("" for the page), back to front.
func get_children(parent_id: String) -> Array:
	if parent_id != "" and _by_id.has(parent_id):
		return get_child_map().get(parent_id, []).duplicate()
	if parent_id == "":
		get_child_map()
		return _child_maps[current_page][2].duplicate()
	var out := []
	for node in nodes:
		if node.parent_id == parent_id:
			out.append(node)
	return out


## parent id ("" for the page) -> children back to front, in one pass.
## The map is kept until the layer tree changes, so it is read-only: copy a
## list before changing it.
func get_child_map() -> Dictionary:
	var cached: Array = _child_maps.get(current_page, [])
	if caches_enabled and not cached.is_empty() and cached[0] == _structure_version:
		return cached[1]
	var out := {"": []}
	# Layers whose parent_id is "" (the page's own layers, without the
	# orphans that out[""] also takes in), for get_children("").
	var roots := []
	for node in nodes:
		var key := node.parent_id if _by_id.has(node.parent_id) else ""
		if not out.has(key):
			out[key] = []
		out[key].append(node)
		if node.parent_id == "":
			roots.append(node)
	for key in out:
		out[key].make_read_only()
	out.make_read_only()
	if _child_maps.size() > pages.size() + 1:
		_child_maps.clear()
	_child_maps[current_page] = [_structure_version, out, roots]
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


## True for layers directly on the page or directly inside a section: such
## frames act as top-level frames (artboards), with name labels.
func is_top_level(node: DesignNode) -> bool:
	if node.parent_id == "":
		return true
	var parent := get_node_by_id(node.parent_id)
	return parent == null or parent.is_section()


## The nearest frame or section above `id`, or null.
func get_parent_frame(id: String) -> DesignNode:
	for a in get_ancestors(id):
		if a.is_frame() or a.is_section():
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
	if parent == null or not parent.can_hold(node.type) or parent_id == node.id:
		return false
	return not is_ancestor_of(node.id, parent_id)


## Fits a group to the union of its children's bounds, and a boolean group
## to its result (or to its children while the result is empty). Masked
## children count only as far as their mask reaches, so a mask group fits
## its mask.
func _refit_group(group: DesignNode) -> void:
	var has_any := false
	var bounds := Rect2()
	if group.is_boolean():
		group.boolean_cache = {}
		var result := get_boolean_result(group)
		if not result["paths"].is_empty():
			bounds = result["bounds"]
			has_any = true
	if not has_any and group.is_transformed():
		bounds = _turned_fit(group)
		has_any = bounds != Rect2()
	if not has_any:
		var kids := get_children(group.id)
		var masks := mask_map(kids)
		for child in kids:
			if masks.has(child.id):
				continue
			bounds = child.get_bounds() if not has_any else bounds.merge(child.get_bounds())
			has_any = true
	if not has_any:
		return
	if group.position != bounds.position or group.size != bounds.size:
		group.position = bounds.position
		group.size = bounds.size
		_emit_node_changed(group.id)


## The box (unturned, as `position` and `size` store it) that fits a turned
## group's children in the group's own frame, so that turned through the
## group's angle about its centre it wraps them tightly. Rect2() when the
## group has nothing to fit.
func _turned_fit(group: DesignNode) -> Rect2:
	var unturn := Transform2D(deg_to_rad(group.rotation), Vector2.ZERO)
	var kids := get_children(group.id)
	var masks := mask_map(kids)
	var has_any := false
	var local := Rect2()
	for child in kids:
		if masks.has(child.id):
			continue
		for p in turned_fit_points(child):
			var q: Vector2 = unturn * p
			local = Rect2(q, Vector2.ZERO) if not has_any else local.expand(q)
			has_any = true
	if not has_any:
		return Rect2()
	var center: Vector2 = unturn.affine_inverse() * local.get_center()
	return Rect2(center - local.size * 0.5, local.size)


## Points (document coordinates) whose extent is a layer's extent in any
## direction: its outline where that is exact, its turned box otherwise.
static func turned_fit_points(node: DesignNode) -> PackedVector2Array:
	if node.type in [DesignNode.TYPE_LINE, DesignNode.TYPE_ELLIPSE, DesignNode.TYPE_POLYGON, DesignNode.TYPE_STAR]:
		var outline := node.get_outline()
		if not outline.is_empty():
			return outline
	return node.get_corners()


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
		elif node.is_boolean():
			_refit_boolean(node)
		elif node.has_auto_layout():
			_layout_frame(node)
		id = node.parent_id
		guard += 1


## Between begin_batch() and end_batch(), boolean groups work out their
## result once at the end instead of after every edit (moving a boolean
## group moves each of its children). Everything else is fitted as usual.
func _flush_boolean_refits() -> void:
	if _pending_refit.is_empty():
		return
	var list := []
	for id in _pending_refit:
		var node := get_node_by_id(id)
		if node != null:
			list.append(node)
	_pending_refit.clear()
	list.sort_custom(func(a, b): return get_depth(a.id) > get_depth(b.id))
	for node in list:
		_refit_groups_from(node.id)
	if not list.is_empty():
		changed.emit()


## Fits a boolean group to its result now, or at end_batch() while edits
## are being batched.
func _refit_boolean(node: DesignNode) -> void:
	node.boolean_cache = {}
	if _batch > 0:
		_pending_refit[node.id] = true
	else:
		_refit_group(node)


# --- Paths and boolean groups -----------------------------------------------

## A layer's outline as a path set (see PathBoolean) in document
## coordinates. Groups give the union of their visible children, boolean
## groups their result.
func get_paths(node: DesignNode) -> Array:
	if node.is_boolean():
		return get_boolean_result(node)["paths"]
	if node.is_group():
		var operands := []
		for child in get_children(node.id):
			if child.visible:
				operands.append(get_paths(child))
		if operands.size() == 1:
			return operands[0]
		return PathBoolean.combine(operands, PathBoolean.OP_UNION)["paths"]
	return ShapePaths.world_paths(node)


## The combined shape of a boolean group, cached until one of its
## descendants changes: {"paths", "rings", "fills", "bounds"} in document
## coordinates ("fills" are convex pieces for drawing).
func get_boolean_result(node: DesignNode) -> Dictionary:
	if node.boolean_cache.is_empty():
		var operands := []
		for child in get_children(node.id):
			if child.visible:
				operands.append(get_paths(child))
		var result := PathBoolean.combine(operands, node.boolean_op)
		node.boolean_cache = {
			"paths": result["paths"],
			"rings": result["rings"],
			"fills": PathBoolean.fill_polygons(result["rings"]),
			"bounds": PathBoolean.paths_bounds(result["paths"]),
		}
	return node.boolean_cache


## True when `point` is on a boolean group's result (its area or stroke).
func boolean_hit(node: DesignNode, point: Vector2, tolerance: float) -> bool:
	var result := get_boolean_result(node)
	if result["rings"].is_empty() or not result["bounds"].grow(tolerance + node.stroke_width).has_point(point):
		return false
	if PathBoolean.rings_contain(result["rings"], point):
		return true
	var reach := tolerance + (node.stroke_width * 0.5 if node.stroke.a > 0.0 else 0.0)
	return PathBoolean.rings_distance(result["rings"], point) <= reach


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
	return not node.fits_children() and not node.is_transformed()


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
			_emit_node_changed(frame.id)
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
	var baseline := frame.layout_align_baseline and frame.is_horizontal_layout()
	for kid in get_flow_children(frame):
		var fillable := can_fill(kid)
		var item := {
			"size": kid.get_bounds().size,
			"fill_h": fillable and kid.get_sizing(true) == DesignNode.SIZING_FILL,
			"fill_v": fillable and kid.get_sizing(false) == DesignNode.SIZING_FILL,
		}
		if kid.has_size_limits() and not kid.is_transformed():
			var lw: Vector2 = kid.get_size_limits(true)
			var lh: Vector2 = kid.get_size_limits(false)
			item["min"] = Vector2(lw.x, lh.x)
			item["max"] = Vector2(lw.y, lh.y)
		if baseline:
			item["baseline"] = get_baseline(kid)
		if frame.layout_strokes_included:
			item["outset"] = AutoLayout.stroke_outset(kid)
		items.append(item)
	return items


## A container's children in the order they are drawn, back to front:
## their layer order, or reversed for auto layout frames whose canvas
## stacking puts the first child on top. Masks keep the layer order, since
## they clip the layers above them.
static func stacking_order(parent: DesignNode, children: Array) -> Array:
	if parent == null or not parent.layout_first_on_top or not parent.has_auto_layout() or children.size() < 2:
		return children
	if children.any(func(n): return n.is_mask):
		return children
	var out := children.duplicate()
	out.reverse()
	return out


## The first text baseline in a layer, measured from the top of its bounds:
## a text layer's first line, or for an auto layout frame the baseline of
## the first child in its flow that has one. NAN when there is none.
func get_baseline(node: DesignNode, depth := 0) -> float:
	if depth > 64 or node.is_transformed():
		return NAN
	if node.type == DesignNode.TYPE_TEXT:
		var layout := node.get_text_layout()
		if layout.lines.is_empty():
			return NAN
		return float(layout.lines[0]["baseline"])
	if node.has_auto_layout():
		for kid in get_flow_children(node):
			var b := get_baseline(kid, depth + 1)
			if not is_nan(b):
				return kid.get_bounds().position.y - node.position.y + b
	return NAN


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
		DesignNode.TYPE_GROUP, DesignNode.TYPE_BOOLEAN:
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
	_emit_node_changed(node.id)
	if node.is_frame():
		if node.has_auto_layout():
			_layout_frame(node, old_rect, depth + 1)
		else:
			var new_rect := node.get_rect()
			for kid in get_children(node.id):
				_place_node(kid, AutoLayout.constrain(kid.get_bounds(), old_rect, new_rect, kid.constraint_h, kid.constraint_v), depth + 1)


func _translate_subtree(node: DesignNode, delta: Vector2) -> void:
	node.position += delta
	_emit_node_changed(node.id)
	for id in get_descendant_ids(node.id):
		var each := get_node_by_id(id)
		each.position += delta
		_emit_node_changed(id)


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
	var before := get_child_map()
	nodes = new_list
	var after := get_child_map()
	# Only containers whose children changed order need work: auto layout
	# frames lay out again, mask groups refit (reordering can change what a
	# mask covers, and so the group's box), and main components around them
	# update their instances.
	var reordered := []
	for parent_id in after:
		if parent_id != "" and before.get(parent_id, []) != after[parent_id]:
			reordered.append(parent_id)
	for parent_id in before:
		if parent_id != "" and not after.has(parent_id) and _by_id.has(parent_id):
			reordered.append(parent_id)
	var frames := reordered.map(func(id): return get_node_by_id(id)).filter(func(n): return n != null and n.has_auto_layout())
	frames.sort_custom(func(a, b): return get_depth(a.id) > get_depth(b.id))
	for frame in frames:
		_refit_groups_from(frame.id)
	for parent_id in reordered:
		if after.get(parent_id, []).any(func(n): return n.is_mask):
			_refit_groups_from(parent_id)
	order_changed.emit()
	changed.emit()
	var components := {}
	for parent_id in reordered:
		var n := get_node_by_id(parent_id)
		while n:
			if n.is_component():
				components[n.id] = true
			n = get_node_by_id(n.parent_id) if n.parent_id != "" else null
	if not components.is_empty():
		for id in nodes.filter(func(n): return components.has(n.id)).map(func(n): return n.id):
			_after_change(id)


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


## Sets the active page's canvas guides (see RulerGuide).
func set_page_guides(list: Array) -> void:
	current_page.guides = RulerGuide.normalize_list(list)
	changed.emit()


func set_guides_locked(locked: bool) -> void:
	current_page.guides_locked = locked
	changed.emit()


## Sets the active page's Present mode settings (see DesignPage).
func set_prototype_settings(data: Dictionary) -> void:
	current_page.apply_prototype_dict(data)
	changed.emit()


## Deepest visible, unlocked layer under `point`, front to back. Children of
## a clipping frame only count inside the frame. Groups are never returned
## themselves, only their children; frames are returned when the point is on
## their background.
func node_at(point: Vector2, tolerance: float) -> DesignNode:
	return _node_at_in(get_child_map(), "", point, tolerance)


func _node_at_in(child_map: Dictionary, parent_id: String, point: Vector2, tolerance: float) -> DesignNode:
	var list: Array = stacking_order(get_node_by_id(parent_id) if parent_id != "" else null, child_map.get(parent_id, []))
	var masks := mask_map(list)
	for i in range(list.size() - 1, -1, -1):
		var node: DesignNode = list[i]
		if not node.visible or node.locked:
			continue
		# Masked layers only count inside their mask.
		if masks.has(node.id) and not masks[node.id].hit_test(point, 0.0):
			continue
		if node.is_boolean():
			# Only the combined shape counts, not the parts it cuts away.
			if not boolean_hit(node, point, tolerance):
				continue
			var inner := _node_at_in(child_map, node.id, point, tolerance)
			return inner if inner else node
		if node.is_container():
			var inside := not (node.is_frame() and node.clip_content) or node.get_bounds().has_point(point)
			if inside:
				var hit := _node_at_in(child_map, node.id, point, tolerance)
				if hit:
					return hit
		if node.hit_test(point, tolerance):
			return node
	return null


## Which layers in `children` (one container's children, back to front) a
## mask hides parts of: layer id -> the mask layer. A mask applies to the
## layers above it up to the next mask; a hidden mask masks nothing.
static func mask_map(children: Array) -> Dictionary:
	var out := {}
	var current: DesignNode = null
	for child: DesignNode in children:
		if child.is_mask and not child.is_section() and not child.is_slice():
			current = child if child.visible else null
		elif current != null:
			out[child.id] = current
	return out


## The mask that hides parts of `node`, or null.
func get_mask_of(node: DesignNode) -> DesignNode:
	return mask_map(get_children(node.parent_id)).get(node.id)


## True when `node`'s container uses a mask (a "mask group").
func has_mask_child(container_id: String) -> bool:
	return get_children(container_id).any(func(n): return n.is_mask)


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
	_dicts.clear()
	current_page = DesignPage.create(PAGE_LABEL + " 1")
	pages = [current_page]
	library = DesignLibrary.new()
	library_changed.emit()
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
		"library": library.to_dict(),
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
	_dicts.clear()
	library = DesignLibrary.new()
	library.load_dict(data.get("library", {}))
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
	set_block_signals(true)
	refresh_all_links()
	sync_all_components()
	set_block_signals(false)
	library_changed.emit()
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
		if parent == null or not parent.can_hold(node.type) or parent == node:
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
	_structure_version += 1
	# Fit groups to their children, innermost first.
	var by_depth := nodes.duplicate()
	var depths := {}
	for node in nodes:
		depths[node.id] = get_depth(node.id)
	by_depth.sort_custom(func(a, b): return depths[a.id] > depths[b.id])
	for node in by_depth:
		if node.fits_children():
			_refit_group(node)
		elif node.has_auto_layout():
			_layout_frame(node)


# --- Images -----------------------------------------------------------------

## Adds an image file's bytes to the store. Returns its hash, or "" when the
## bytes are not a readable image.
## With `downscale`, an image larger than ImagePaint.MAX_IMAGE_SIDE is
## stored scaled down to fit it (as JPEG when it was an opaque JPEG, PNG
## otherwise), the way placing a huge photo works in design tools. Images
## coming back from files and the clipboard are stored as they are.
func add_image(bytes: PackedByteArray, downscale := true) -> String:
	var key := ImagePaint.hash_bytes(bytes)
	if images.has(key):
		return key
	if _downscaled_from.has(key) and images.has(_downscaled_from[key]):
		return _downscaled_from[key]
	var img := ImagePaint.decode(bytes)
	if img == null:
		return ""
	var small := ImagePaint.downscaled(img) if downscale else null
	if small:
		var jpeg := bytes.size() > 2 and bytes[0] == 0xFF and bytes[1] == 0xD8
		var original := key
		bytes = small.save_jpg_to_buffer(0.92) if jpeg and not small.detect_alpha() else small.save_png_to_buffer()
		img = small
		key = ImagePaint.hash_bytes(bytes)
		_downscaled_from[original] = key
		if images.has(key):
			return key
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
## `filters` are an image paint's adjustments; with any set, the texture is
## an adjusted copy (see get_adjusted_texture()).
func get_image_texture(key: String, repeat := false, filters := {}) -> Texture2D:
	if not images.has(key):
		return null
	if ImagePaint.has_adjustments(filters):
		var entry := _adjusted_entry(key, filters)
		return null if entry.is_empty() else entry[1 if repeat else 0]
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


## The plain texture (for thumbnails in the UI), adjusted by `filters`.
func get_image_thumbnail(key: String, filters := {}) -> Texture2D:
	if ImagePaint.has_adjustments(filters) and images.has(key):
		var entry := _adjusted_entry(key, filters)
		return null if entry.is_empty() else entry[2]
	if get_image_texture(key) == null:
		return null
	return _textures[key][2]


## The stored image with `filters` applied, at full size (for export). null
## if the image is missing.
func get_adjusted_image(key: String, filters := {}) -> Image:
	var src := _source_image(key)
	if src == null:
		return null
	return ImagePaint.adjust(src, filters)


## Whether the adjusted texture for `key` and `filters` is the full-size one
## rather than the small copy shown while it bakes.
func is_adjusted_texture_ready(key: String, filters := {}) -> bool:
	var ck := key + "|" + ImagePaint.filters_key(filters)
	return _adjusted.has(ck) and bool(_adjusted[ck][3])


## The cache entry for an adjusted image, making it if needed. A large image
## first gets a quickly adjusted small copy, and a full-size one is baked on
## a worker thread; image_textures_updated tells when it is in.
func _adjusted_entry(key: String, filters: Variant) -> Array:
	var f := ImagePaint.normalize_filters(filters)
	var ck := key + "|" + ImagePaint.filters_key(f)
	if _adjusted.has(ck):
		var hit: Array = _adjusted[ck]
		_adjusted.erase(ck)
		_adjusted[ck] = hit
		return hit
	var src := _source_image(key)
	if src == null:
		return []
	var full := not bake_in_background or maxi(src.get_width(), src.get_height()) <= ADJUST_PREVIEW_SIDE
	var img: Image
	if full:
		img = ImagePaint.adjust(src, f)
	else:
		if not _source_previews.has(key):
			_source_previews[key] = ImagePaint.downscaled(src, ADJUST_PREVIEW_SIDE)
		img = ImagePaint.adjust(_source_previews[key], f)
		_queue_bake(key, ck, f)
	return _store_adjusted(ck, img, full)


const ADJUST_PREVIEW_SIDE := 512
const ADJUSTED_CACHE_LIMIT := 16
const SOURCE_CACHE_LIMIT := 4


func _store_adjusted(ck: String, img: Image, full: bool) -> Array:
	img = img.duplicate() as Image
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var entry := []
	for r in [false, true]:
		var ct := CanvasTexture.new()
		ct.diffuse_texture = tex
		ct.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		ct.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED if r else CanvasItem.TEXTURE_REPEAT_DISABLED
		entry.append(ct)
	entry.append(tex)
	entry.append(full)
	_adjusted.erase(ck)
	_adjusted[ck] = entry
	while _adjusted.size() > ADJUSTED_CACHE_LIMIT:
		_adjusted.erase(_adjusted.keys()[0])
	return entry


## The decoded image for `key` (uncompressed, without mipmaps), cached.
func _source_image(key: String) -> Image:
	if _sources.has(key):
		var hit: Image = _sources[key]
		_sources.erase(key)
		_sources[key] = hit
		return hit
	if not images.has(key):
		return null
	var img := ImagePaint.decode(images[key])
	if img == null:
		return null
	if img.is_compressed():
		img.decompress()
	if img.has_mipmaps():
		img.clear_mipmaps()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	_sources[key] = img
	while _sources.size() > SOURCE_CACHE_LIMIT:
		var old: String = _sources.keys()[0]
		_sources.erase(old)
		_source_previews.erase(old)
	return img


## Bakes one full-size adjusted image per source image at a time; while one
## runs, only the latest request waits (slider drags ask for many).
func _queue_bake(key: String, ck: String, f: Dictionary) -> void:
	if _bakes.has(key):
		_bakes[key]["next"] = [ck, f]
		return
	var src := _source_image(key)
	# The worker only writes `out`; nothing else reads it until it is done.
	var out := [null]
	_bake_serial += 1
	var serial := _bake_serial
	_bakes[key] = {"key": ck, "next": [], "out": out, "serial": serial}
	_bakes[key]["task"] = WorkerThreadPool.add_task(func():
		out[0] = ImagePaint.adjust(src, f)
		_finish_bake.call_deferred(key, serial))


## Takes in a finished bake. `serial` is the bake's own number; -1 takes
## whichever bake is running (waiting for it).
func _finish_bake(key: String, serial := -1) -> void:
	if not _bakes.has(key) or (serial >= 0 and int(_bakes[key]["serial"]) != serial):
		return
	var job: Dictionary = _bakes[key]
	WorkerThreadPool.wait_for_task_completion(job["task"])
	_bakes.erase(key)
	var result: Image = job["out"][0]
	if result != null and images.has(key):
		_store_adjusted(job["key"], result, true)
		image_textures_updated.emit()
	var next: Array = job["next"]
	if not next.is_empty() and not is_adjusted_texture_ready(key, next[1]) and images.has(key):
		_queue_bake(key, next[0], next[1])


## Waits for background bakes to finish (tests, and before closing).
func finish_bakes() -> void:
	while not _bakes.is_empty():
		_finish_bake(_bakes.keys()[0])


## Layers on every page.
func get_all_nodes() -> Array:
	var out := []
	for page in pages:
		out.append_array(page.nodes)
	return out


static func used_image_hashes(list: Array) -> Array:
	var out := []
	for node in list:
		for paint in node.fills:
			if Paint.is_image(paint) and str(paint["image"]) != "" and not out.has(paint["image"]):
				out.append(paint["image"])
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
		add_image(bytes, false)


func _clear_images() -> void:
	finish_bakes()
	images.clear()
	_textures.clear()
	_image_sizes.clear()
	_adjusted.clear()
	_sources.clear()
	_source_previews.clear()
	_downscaled_from.clear()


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


# --- Components ---------------------------------------------------------------
#
# Instances follow their main component: whenever a layer inside a main
# component changes, every instance of it (on any page) is rebuilt from the
# main component's layers, keeping the properties each instance layer has
# overridden. Syncing is a pure function of the main component and the
# overrides, so it is never recorded for undo: undoing an edit to the main
# component syncs the instances back. Layers that syncing creates get ids
# derived from their instance and source, so redoing an edit recreates them
# with the same ids and later undo steps that name them still apply.

## Set to false to stop instances from following their main components.
var sync_enabled := true
var _sync_queue: Array = []
var _syncing := false
var _batch := 0


## Holds instance syncing (and boolean results) until the matching
## end_batch(), so a run of edits
## (such as re-inserting a main component and then its layers) syncs once,
## after the main component is whole again.
func begin_batch() -> void:
	_batch += 1


func end_batch() -> void:
	_batch = maxi(_batch - 1, 0)
	if _batch == 0:
		_flush_boolean_refits()
	if _batch == 0 and not _sync_queue.is_empty():
		var pending := _sync_queue.duplicate()
		_sync_queue.clear()
		for id in pending:
			queue_component_sync(id)


## Any layer by id, looking at the active page first, then every other page.
func get_node_anywhere(id: String) -> DesignNode:
	if id == "":
		return null
	if _by_id.has(id):
		return _by_id[id]
	for page in pages:
		if page.by_id.has(id):
			return page.by_id[id]
	return null


## Runs `fn` with `page` as the active page, without telling listeners (the
## views only ever show the page that is really active).
func with_page(page: DesignPage, fn: Callable) -> Variant:
	if page == null or page == current_page:
		return fn.call()
	var saved := current_page
	var was_blocking := is_blocking_signals()
	set_block_signals(true)
	current_page = page
	var result: Variant = fn.call()
	current_page = saved
	set_block_signals(was_blocking)
	return result


## The nearest instance above `id` on the active page (not `id` itself).
func get_instance_ancestor(id: String) -> DesignNode:
	for a in get_ancestors(id):
		if a.is_instance():
			return a
	return null


## True for a layer inside an instance (whose structure and geometry come
## from the main component).
func is_inside_instance(id: String) -> bool:
	return get_instance_ancestor(id) != null


## The main component that `id` is or sits inside, on the active page.
func get_component_ancestor(id: String) -> DesignNode:
	var node := get_node_by_id(id)
	if node and node.is_component():
		return node
	for a in get_ancestors(id):
		if a.is_component():
			return a
	return null


## Every main component in the document as {"page": DesignPage, "node":
## DesignNode}, page by page, back to front.
func get_components() -> Array:
	var out := []
	for page in pages:
		for node in page.nodes:
			if node.is_component():
				out.append({"page": page, "node": node})
	return out


## Every instance of component `component_id`, on every page, as {"page",
## "node"}.
func get_instances_of(component_id: String) -> Array:
	var out := []
	for page in pages:
		for node in page.nodes:
			if node.is_instance() and node.component_id == component_id:
				out.append({"page": page, "node": node})
	return out


## The component set that variant `comp` belongs to, or null.
func get_component_set_of(comp: DesignNode) -> DesignNode:
	if comp == null or not comp.is_component() or comp.parent_id == "":
		return null
	var page := find_page_of(comp.id)
	if page == null:
		return null
	var parent: DesignNode = page.by_id.get(comp.parent_id)
	return parent if parent and parent.is_component_set() else null


## The layer that holds the component property definitions of main component
## `comp`: its set for a variant, else the component itself.
func get_props_holder(comp: DesignNode) -> DesignNode:
	var set_node := get_component_set_of(comp)
	return set_node if set_node else comp


## Component property definitions that apply to main component `comp` (or
## to a component set).
func get_prop_defs(comp: DesignNode) -> Array:
	if comp == null:
		return []
	var holder := comp if comp.is_component_set() else get_props_holder(comp)
	return holder.component_props if holder else []


## A property definition by id among `defs`, or {}.
static func find_prop_def(defs: Array, pid: String) -> Dictionary:
	for d in defs:
		if d["id"] == pid:
			return d
	return {}


## The variants (main components) of a component set, back to front.
func get_variants(set_node: DesignNode) -> Array:
	if set_node == null or not set_node.is_component_set():
		return []
	var page := find_page_of(set_node.id)
	if page == null:
		return []
	return page.nodes.filter(func(n): return n.parent_id == set_node.id and n.is_component())


## A set's variant properties, read from its variants' names, in the order
## they first appear: [{"name": String, "values": Array}].
func get_variant_props(set_node: DesignNode) -> Array:
	var out := []
	var index := {}
	for v in get_variants(set_node):
		var values := DesignNode.parse_variant_name(v.name)
		for k in values:
			if not index.has(k):
				index[k] = out.size()
				out.append({"name": k, "values": []})
			var list: Array = out[index[k]]["values"]
			if not list.has(values[k]):
				list.append(values[k])
	return out


## The values of every variant property of `set_node` for variant `variant`
## (properties missing from its name are "").
func get_variant_values(set_node: DesignNode, variant: DesignNode) -> Dictionary:
	var own := DesignNode.parse_variant_name(variant.name) if variant else {}
	var out := {}
	for prop in get_variant_props(set_node):
		out[prop["name"]] = own.get(prop["name"], "")
	return out


## The variant an instance of the set gets by default: the top-left one.
func get_default_variant(set_node: DesignNode) -> DesignNode:
	var best: DesignNode = null
	for v in get_variants(set_node):
		if best == null or v.position.y < best.position.y - 0.5 or (absf(v.position.y - best.position.y) <= 0.5 and v.position.x < best.position.x):
			best = v
	return best


## The variant of `set_node` whose values match `values`. When none matches
## every value, the closest one that has `key`'s value (if given) is picked.
func find_variant(set_node: DesignNode, values: Dictionary, key := "") -> DesignNode:
	var best: DesignNode = null
	var best_score := -1
	for v in get_variants(set_node):
		var own := get_variant_values(set_node, v)
		if key != "" and values.has(key) and own.get(key) != values[key]:
			continue
		var score := 0
		for k in values:
			if own.get(k) == values[k]:
				score += 1
		if score > best_score:
			best = v
			best_score = score
	return best


## A main component or, for a component set, its default variant.
func resolve_component(id: String) -> DesignNode:
	var node := get_node_anywhere(id)
	if node and node.is_component_set():
		return get_default_variant(node)
	return node if node and node.is_component() else null


## Id for the copy of main-component layer `source` inside `instance_id`.
static func derived_id(instance_id: String, source: String) -> String:
	return ("%s/%s" % [instance_id, source]).md5_text().substr(0, 16)


func _after_change(id: String) -> void:
	if not sync_enabled or id == "":
		return
	var comp := get_component_ancestor(id)
	if comp:
		queue_component_sync(comp.id)
	elif _by_id.has(id) and _by_id[id].is_component_set():
		# Instances of the variants take the set's name.
		for v in get_children(id):
			if v.is_component():
				queue_component_sync(v.id)


## Brings every instance of `component_id` up to date. Changes this causes in
## other components (instances nested inside them) are synced in turn.
func queue_component_sync(component_id: String) -> void:
	if not _sync_queue.has(component_id):
		_sync_queue.append(component_id)
	if _syncing or _batch > 0:
		return
	_syncing = true
	var was_forcing := _force_links
	_force_links = true
	var guard := 0
	while not _sync_queue.is_empty() and guard < 500:
		_sync_component(_sync_queue.pop_front())
		guard += 1
	_sync_queue.clear()
	_force_links = was_forcing
	_syncing = false


## Syncs every component that has instances (after loading a file).
func sync_all_components() -> void:
	for entry in get_components():
		queue_component_sync(entry["node"].id)


func _sync_component(component_id: String) -> void:
	var main_page := find_page_of(component_id)
	if main_page == null:
		return
	var main: DesignNode = main_page.by_id[component_id]
	if not main.is_component():
		return
	var main_data: Array = with_page(main_page, func():
		var out := []
		for each in [component_id] + get_descendant_ids(component_id):
			out.append(get_node_by_id(each).to_dict())
		return out)
	for entry in get_instances_of(component_id):
		var inst: DesignNode = entry["node"]
		if inst.parent_id != "" and with_page(entry["page"], func(): return is_ancestor_of(component_id, inst.id)):
			# An instance inside its own main component cannot follow it.
			continue
		var outer: DesignNode = null
		if inst.parent_id != "":
			outer = with_page(entry["page"], func():
				var found: DesignNode = null
				for a in get_ancestors(inst.id):
					if a.is_instance():
						found = a
				return found)
		if outer != null:
			# Instances nested in another instance are rebuilt by that
			# instance (a swapped one from this component).
			if outer.component_id != component_id and not _sync_queue.has(outer.component_id):
				_sync_queue.append(outer.component_id)
			continue
		with_page(entry["page"], func(): _sync_instance(inst, main, main_data))


## Rebuilds the layers of `inst` from `main_data` (the main component and its
## descendants as to_dict() data, tree order) on the active page.
func _sync_instance(inst: DesignNode, main: DesignNode, main_data: Array) -> void:
	if not _by_id.has(inst.id):
		return
	# The instance itself: everything but its place, turn and overrides.
	var root: Dictionary = main_data[0].duplicate()
	for k in ["id", "x", "y", "rotation", "flip_x", "flip_y", "parent_id", "component_role", "component_id", "source_id", "overrides", "visible", "locked", "exports", "component_props", "prop_refs", "flow_name", "flow_description"]:
		root.erase(k)
	# Instances of a variant go by the set's name.
	var set_node := get_component_set_of(main)
	if set_node:
		root["name"] = set_node.name
	for k in inst.overrides:
		root.erase(k)
	_set_if_different(inst, root)
	# Existing copies by the main-component layer they copy.
	var existing := {}
	var stray := []
	for each in get_descendant_ids(inst.id):
		var n := get_node_by_id(each)
		if n.source_id != "" and not existing.has(n.source_id):
			existing[n.source_id] = n
		else:
			stray.append(each)
	var found := existing.duplicate()
	# Main-component rows by id, to look up their containers.
	var rows := {}
	for i in range(1, main_data.size()):
		rows[str(main_data[i]["id"])] = main_data[i]
	# Nested instances swapped for another component (by an instance swap
	# property or a swap made on this instance): their layers come from that
	# component, synced below, instead of from the main component's copy.
	var swapped := {}
	var skipped := {}
	for i in range(1, main_data.size()):
		var md: Dictionary = main_data[i]
		var src := str(md["id"])
		if skipped.has(str(md.get("parent_id", ""))) or swapped.has(str(md.get("parent_id", ""))):
			skipped[src] = true
			continue
		if str(md.get("component_role", "")) != DesignNode.ROLE_INSTANCE:
			continue
		var cid := str(md.get("component_id", ""))
		var refs: Dictionary = md.get("prop_refs", {})
		var vals := _row_prop_values(md, rows, found, inst)
		if refs.has("component_id") and vals.has(refs["component_id"]):
			cid = str(vals[refs["component_id"]])
		var target: DesignNode = found.get(src)
		if target and target.overrides.has("component_id"):
			cid = target.component_id
		var other := get_node_anywhere(cid)
		if cid != str(md.get("component_id", "")) and other != null and other.is_component() and cid != main.id:
			swapped[src] = cid
	var map := {main.id: inst.id}
	var wanted := []
	for i in range(1, main_data.size()):
		var md: Dictionary = main_data[i]
		var src := str(md["id"])
		if skipped.has(src):
			continue
		var data := _map_into_instance(md, main, inst)
		data["parent_id"] = map.get(str(md.get("parent_id", "")), inst.id)
		data["source_id"] = src
		if str(md.get("component_role", "")) != DesignNode.ROLE_INSTANCE:
			data["component_role"] = ""
			data["component_id"] = ""
		data.erase("id")
		# Component property values this instance (or a nested one) picked.
		var vals := _row_prop_values(md, rows, found, inst)
		var refs: Dictionary = md.get("prop_refs", {})
		for key in refs:
			if key != "component_id" and vals.has(refs[key]):
				data[key] = bool(vals[refs[key]]) if key == "visible" else str(vals[refs[key]])
		if swapped.has(src):
			data["component_id"] = swapped[src]
		var target: DesignNode = existing.get(src)
		if target == null:
			var node := DesignNode.from_dict(data)
			if node == null:
				continue
			node.id = derived_id(inst.id, src)
			if get_node_anywhere(node.id) != null:
				node.id = DesignNode.generate_id()
			node.overrides = []
			add_node(node)
			map[src] = node.id
		else:
			existing.erase(src)
			data.erase("overrides")
			for k in target.overrides:
				data.erase(k)
			if target.fits_children():
				for k in ["x", "y", "width", "height"]:
					data.erase(k)
			if swapped.has(src):
				# Its look and size come from the component it was swapped for.
				var placed := {}
				for k in ["x", "y", "rotation", "flip_x", "flip_y", "parent_id", "source_id", "component_role", "component_id",
						"visible", "locked", "layout_absolute", "constraint_h", "constraint_v"]:
					if data.has(k):
						placed[k] = data[k]
				data = placed
			_set_if_different(target, data)
			map[src] = target.id
		wanted.append(map[src])
	# Layers inside swapped instances belong to them.
	var owned := {}
	for src in swapped:
		for each in get_descendant_ids(map[src]):
			owned[each] = true
	for n in existing.values():
		if not owned.has(n.id):
			stray.append(n.id)
	for each in stray:
		if not owned.has(each):
			remove_node(each)
	for src in swapped:
		var other := get_node_anywhere(swapped[src])
		var other_page := find_page_of(other.id)
		var other_data: Array = with_page(other_page, func():
			var out := []
			for each in [other.id] + get_descendant_ids(other.id):
				out.append(get_node_by_id(each).to_dict())
			return out)
		var nested := get_node_by_id(map[src])
		if nested:
			_sync_instance(nested, other, other_data)
	# Keep the swapped instances' layers right after them.
	var full := []
	for each in wanted:
		full.append(each)
		if swapped.has(get_node_by_id(each).source_id) and get_node_by_id(each).is_instance():
			var tree := get_descendant_ids(each)
			full += get_order().filter(func(x): return tree.has(x))
	wanted = full
	# Same stacking order as in the main component.
	var current := get_descendant_ids(inst.id)
	var index := get_index_map()
	current.sort_custom(func(a, b): return index[a] < index[b])
	if current != wanted:
		var order := get_order()
		var inside := {}
		for each in current:
			inside[each] = true
		var rest := order.filter(func(each): return not inside.has(each))
		var at := rest.find(inst.id) + 1
		set_order(rest.slice(0, at) + wanted + rest.slice(at))


func _set_if_different(node: DesignNode, data: Dictionary) -> void:
	var now := get_node_dict(node)
	var scratch := DesignNode.from_dict(now)
	scratch.apply_dict(data, false)
	# Values that come from variables may differ (the instance can use
	# another mode); the bindings are what has to match.
	if DesignLibrary.unresolved(scratch.to_dict()) != DesignLibrary.unresolved(now):
		set_node_props(node.id, data)


## The component property values that apply to main-component row `md`
## while syncing `inst`: those of the nearest nested instance above it when
## that instance's values were changed inside `inst`, else (for rows of the
## main component itself) the values `inst` picked.
func _row_prop_values(md: Dictionary, rows: Dictionary, existing: Dictionary, inst: DesignNode) -> Dictionary:
	var p: Dictionary = rows.get(str(md.get("parent_id", "")), {})
	var guard := 0
	while not p.is_empty() and guard < 1000:
		if str(p.get("component_role", "")) == DesignNode.ROLE_INSTANCE:
			var target: DesignNode = existing.get(str(p["id"]))
			if target and target.overrides.has("prop_values"):
				return target.prop_values
			return {}
		p = rows.get(str(p.get("parent_id", "")), {})
		guard += 1
	return inst.prop_values


## A main-component layer's data placed inside `inst`: the same offset from
## the instance's top-left corner as from the main component's, turned and
## flipped with the instance.
static func _map_into_instance(md: Dictionary, main: DesignNode, inst: DesignNode) -> Dictionary:
	var n := DesignNode.from_dict(md)
	if n == null:
		return md.duplicate()
	var mc := main.get_center()
	if main.is_transformed():
		n.rotate_about(mc, -main.rotation)
		if main.flip_x:
			n.flip_about(mc, true)
		if main.flip_y:
			n.flip_about(mc, false)
	n.position += inst.position - main.position
	if inst.is_transformed():
		var ic := inst.get_center()
		if inst.flip_x:
			n.flip_about(ic, true)
		if inst.flip_y:
			n.flip_about(ic, false)
		n.rotate_about(ic, inst.rotation)
	var out := md.duplicate()
	var d := n.to_dict()
	for k in ["x", "y", "width", "height", "rotation", "flip_x", "flip_y"]:
		out[k] = d[k]
	return out


## Points the layers inside `inst` at the layers they will copy once it is
## an instance of `comp`, matched by name and place, so their changes carry
## over. Unmatched layers are left to be replaced.
func remap_instance_sources(inst: DesignNode, comp: DesignNode) -> void:
	var src_root := comp
	if inst.source_id != "":
		# A nested instance going back to the component its main-component
		# layer uses copies that layer's layers.
		var orig := get_node_anywhere(inst.source_id)
		if orig and orig.is_instance() and orig.component_id == comp.id:
			src_root = orig
	var page := find_page_of(src_root.id)
	var targets: Dictionary = with_page(page, func(): return name_paths(src_root.id))
	var mine := name_paths(inst.id)
	for path in mine:
		var node := get_node_by_id(mine[path])
		var target: DesignNode = get_node_anywhere(targets.get(path, ""))
		var new_source := target.id if target and target.type == node.type else ""
		if node.source_id != new_source:
			set_node_props(node.id, {"source_id": new_source})


## Every layer below `root_id` on the active page by its path of names from
## there ("Card/Title#2" for the second layer named Title).
func name_paths(root_id: String) -> Dictionary:
	var out := {}
	var walk := func(parent_id: String, prefix: String, self_ref: Callable) -> void:
		var seen := {}
		for child in get_children(parent_id):
			var k: int = seen.get(child.name, 0) + 1
			seen[child.name] = k
			var path: String = prefix + child.name + ("#%d" % k if k > 1 else "")
			out[path] = child.id
			self_ref.call(child.id, path + "/", self_ref)
	walk.call(root_id, "", walk)
	return out


## Data of the main-component layer that `node` copies (for an instance, its
## main component), or {} when it is not on any page.
func get_source_data(node: DesignNode) -> Dictionary:
	var src := get_node_anywhere(node.source_id if node.source_id != "" else node.component_id)
	return src.to_dict() if src else {}


## Updates `node.overrides` for the keys in `props` that changed: a key is
## overridden while its value differs from the main component's.
func _track_overrides(node: DesignNode, props: Dictionary, old_data: Dictionary) -> void:
	var keys := []
	for k in props.keys():
		# Single-paint shorthands are stored in the paint stacks.
		var stored := DesignNode.stored_key(str(k))
		if node.is_overridable(stored) and not keys.has(stored):
			keys.append(stored)
	if node.type == DesignNode.TYPE_TEXT and props.has("text") and node.auto_name:
		keys.append("name")
	if keys.is_empty():
		return
	var now := node.to_dict()
	var changed_keys := keys.filter(func(k): return old_data.get(k) != now.get(k))
	if changed_keys.is_empty():
		return
	var main_data := DesignLibrary.unresolved(get_source_data(node))
	if main_data.is_empty():
		return
	now = DesignLibrary.unresolved(now)
	for k in changed_keys:
		var differs: bool = now.get(k) != main_data.get(k)
		if differs and not node.overrides.has(k):
			node.overrides.append(k)
		elif not differs:
			node.overrides.erase(k)


# --- Styles and variables ---------------------------------------------------
# Layers keep the values of the styles and variables they use in their own
# properties (see DesignLibrary). These methods write those values in: when
# a layer's links change (set_node_props), when it is added, and for every
# layer when the library or a mode changes.

## Replaces the library (styles, collections and variables) with `data` from
## DesignLibrary.to_dict(), and updates every layer that uses it.
func set_library(data: Dictionary) -> void:
	library.load_dict(data)
	refresh_all_links()
	library_changed.emit()
	changed.emit()


## Sets the variable modes of page `page_id` (collection id -> mode id).
func set_page_variable_modes(page_id: String, modes: Dictionary) -> void:
	var page := get_page(page_id)
	if page == null or page.variable_modes == modes:
		return
	page.variable_modes = modes.duplicate()
	with_page_signals(page, func(): refresh_links(page.nodes.map(func(n): return n.id)))
	library_changed.emit()
	changed.emit()


## Like with_page(), but listeners hear about changes on the active page.
func with_page_signals(page: DesignPage, fn: Callable) -> Variant:
	if page == current_page:
		return fn.call()
	return with_page(page, fn)


## Writes style and variable values into every layer of every page.
func refresh_all_links() -> void:
	for page in pages:
		with_page_signals(page, func(): refresh_links(page.nodes.map(func(n): return n.id)))


## Writes style and variable values into the layers `ids` of the active page.
func refresh_links(ids: Array) -> void:
	var was := _force_links
	_force_links = true
	begin_batch()
	for id in ids:
		var node := get_node_by_id(id)
		if node == null or not node.has_links():
			continue
		var linked := _link_props(node, {}, true)
		if not linked.is_empty():
			set_node_props(id, linked)
	end_batch()
	_force_links = was


## The mode of collection `collection_id` that `node` (on the active page)
## sees: its own, its nearest ancestor's, its page's, or "" for the default.
func mode_for(node: DesignNode, collection_id: String) -> String:
	var current := node
	var guard := 0
	while current != null and guard < 1000:
		if current.variable_modes.has(collection_id):
			return str(current.variable_modes[collection_id])
		current = get_parent(current)
		guard += 1
	return str(current_page.variable_modes.get(collection_id, ""))


## Value of variable `variable_id` for a layer with snapshot `data` on the
## active page (its own modes, then its parent's chain and the page's).
func resolve_for_data(data: Dictionary, variable_id: String) -> Variant:
	var own: Dictionary = data.get("variable_modes", {})
	var parent := get_node_by_id(str(data.get("parent_id", "")))
	return library.resolve(variable_id, func(c):
		if own.has(c):
			return str(own[c])
		if parent:
			return mode_for(parent, c)
		return str(current_page.variable_modes.get(c, "")))


## Value of variable `variable_id` as `node` sees it, or null.
func resolve_for(node: DesignNode, variable_id: String) -> Variant:
	return library.resolve(variable_id, func(c): return mode_for(node, c))


## Keys of `props` that change the layer's own value (the layer is being
## edited by hand, so the link gives way until the edit is committed, which
## detaches it; see AppState.commit_props()).
static func _explicit_keys(props: Dictionary, old_data: Dictionary) -> Dictionary:
	var out := {}
	for k in props:
		if old_data.has(k) and props[k] != old_data[k]:
			out[k] = true
	return out


## Properties that bring `node` in line with its styles and variables,
## leaving out keys in `skip` unless `force`. Only values that differ.
func _link_props(node: DesignNode, skip: Dictionary, force: bool) -> Dictionary:
	var data := node.to_dict()
	var props := {}
	for style_key in DesignLibrary.STYLE_KEYS:
		var style := library.get_style(str(data[style_key]))
		if style.is_empty() or style["kind"] != DesignLibrary.kind_for_key(style_key):
			continue
		if not DesignLibrary.key_applies(style_key, node.type):
			continue
		props.merge(DesignLibrary.style_props(style, style_key, data, true), true)
	if node.type == DesignNode.TYPE_TEXT:
		# Ranges with a text style of their own follow that style.
		var runs: Array = props.get("styles", data.get("styles", []))
		var base := node.base_text_style()
		for k in props:
			if base.has(k):
				base[k] = props[k]
		var synced := library.sync_text_runs(runs, node.text.length(), base)
		if synced != runs:
			props["styles"] = synced
	for key in ["fills", "strokes"]:
		var stack: Array = props.get(key, data[key])
		var resolved := []
		var touched := false
		for p in stack:
			var v := str(p.get("variable", ""))
			var value: Variant = resolve_for(node, v) if v != "" else null
			if value == null:
				resolved.append(p)
				continue
			var c := DesignLibrary.to_color(value)
			var q: Dictionary = p.duplicate()
			q["color"] = c.to_html(false)
			q["opacity"] = c.a
			resolved.append(q)
			touched = true
		if touched:
			props[key] = resolved
	for key in node.bound_variables:
		var value: Variant = resolve_for(node, str(node.bound_variables[key]))
		if value == null or library.get_variable(str(node.bound_variables[key]))["type"] != DesignLibrary.type_for_key(key):
			continue
		props[key] = DesignLibrary.prop_value(key, value)
		if key == "line_height":
			props["line_height_unit"] = DesignNode.LINE_HEIGHT_PX
	var out := {}
	for k in props:
		if not force and skip.has(k):
			continue
		if not data.has(k) or not _same_value(data[k], props[k]):
			out[k] = props[k]
	return out


static func _same_value(a: Variant, b: Variant) -> bool:
	if (a is float or a is int) and (b is float or b is int):
		return is_equal_approx(float(a), float(b))
	return a == b
