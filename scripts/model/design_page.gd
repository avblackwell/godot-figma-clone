class_name DesignPage
extends RefCounted
## One page of a document: its own layers (back to front) and background.
##
## The document edits the active page through its `nodes` and `background`
## properties, so most code never needs to know pages exist.

var id := ""
var name := ""
var nodes: Array[DesignNode] = []
var background := DesignDocument.DEFAULT_BACKGROUND
## Export settings for the whole page (the Export section with nothing
## selected). See DesignExporter.make_setting().
var export_settings: Array = []
## Present mode settings: the device frame (Prototype.DEVICES) and the
## colour around the prototype.
var prototype_device := "none"
var prototype_background := Prototype.DEFAULT_PRESENT_BACKGROUND
## Collection id -> mode id: the variable modes this page uses where they
## differ from each collection's default (see DesignLibrary).
var variable_modes := {}
## Canvas guides dragged out of the rulers (see RulerGuide), in page
## coordinates. Guides inside top-level frames live on the frames.
var guides: Array = []
## While true, guides on this page cannot be moved or removed on the canvas.
var guides_locked := false
## id -> DesignNode for this page.
var by_id := {}
## Last canvas view on this page. Editor state, not saved to the file.
var has_view := false
var view_zoom := 1.0
var view_pan := Vector2.ZERO


static func create(page_name: String) -> DesignPage:
	var page := DesignPage.new()
	page.id = DesignNode.generate_id()
	page.name = page_name
	return page


func to_dict() -> Dictionary:
	var node_dicts := []
	for node in nodes:
		node_dicts.append(node.to_dict())
	return {
		"id": id,
		"name": name,
		"background": background.to_html(true),
		"exports": export_settings.duplicate(true),
		"prototype": prototype_dict(),
		"variable_modes": variable_modes.duplicate(),
		"guides": guides.duplicate(true),
		"guides_locked": guides_locked,
		"nodes": node_dicts,
	}


func prototype_dict() -> Dictionary:
	return {"device": prototype_device, "background": prototype_background.to_html(true)}


func apply_prototype_dict(data: Variant) -> void:
	if not (data is Dictionary):
		return
	if data.has("device"):
		prototype_device = Prototype.normalize_device(data["device"])
	if data.has("background"):
		prototype_background = DesignNode.parse_color(data["background"], Prototype.DEFAULT_PRESENT_BACKGROUND)


## Points interactions at renamed layers (ids in `renamed`: old -> new).
func remap_interactions(renamed: Dictionary) -> void:
	if renamed.is_empty():
		return
	for node in nodes:
		if node.interactions.is_empty():
			continue
		var list := node.interactions.duplicate(true)
		for i in list:
			if renamed.has(i["destination"]):
				i["destination"] = renamed[i["destination"]]
		node.interactions = list


## Builds a page from saved data. Layer ids already in `taken` (used on other
## pages) are replaced, so ids stay unique across the whole document. New ids
## are added to `taken`.
static func from_dict(data: Dictionary, taken: Dictionary) -> DesignPage:
	var page := DesignPage.new()
	page.id = str(data.get("id", ""))
	if page.id == "":
		page.id = DesignNode.generate_id()
	page.name = str(data.get("name", ""))
	page.background = DesignNode.parse_color(data.get("background", ""), DesignDocument.DEFAULT_BACKGROUND)
	page.export_settings = DesignExporter.normalize_settings(data.get("exports", []))
	page.apply_prototype_dict(data.get("prototype", {}))
	page.variable_modes = DesignNode._string_map(data.get("variable_modes", {}))
	page.guides = RulerGuide.normalize_list(data.get("guides", []))
	page.guides_locked = bool(data.get("guides_locked", false))
	var raw: Variant = data.get("nodes", [])
	var renamed := {}
	if raw is Array:
		for item in raw:
			if not (item is Dictionary):
				continue
			var node := DesignNode.from_dict(item)
			if node == null:
				continue
			if taken.has(node.id):
				var old_id := node.id
				node.id = DesignNode.generate_id()
				if not renamed.has(old_id):
					renamed[old_id] = node.id
			taken[node.id] = true
			page.by_id[node.id] = node
			page.nodes.append(node)
	# Children of a renamed layer follow it, unless the old id is still here.
	for node in page.nodes:
		if renamed.has(node.parent_id) and not page.by_id.has(node.parent_id):
			node.parent_id = renamed[node.parent_id]
	var moved := {}
	for old_id in renamed:
		if not page.by_id.has(old_id):
			moved[old_id] = renamed[old_id]
	page.remap_interactions(moved)
	return page


## A copy with fresh page and layer ids, starting from the same view.
func duplicate_page(new_name: String) -> DesignPage:
	var copy := DesignPage.create(new_name)
	copy.background = background
	copy.export_settings = export_settings.duplicate(true)
	copy.prototype_device = prototype_device
	copy.prototype_background = prototype_background
	copy.variable_modes = variable_modes.duplicate()
	copy.guides = guides.duplicate(true)
	copy.guides_locked = guides_locked
	var new_ids := {}
	for node in nodes:
		var n := node.clone_with_new_id()
		new_ids[node.id] = n.id
		copy.nodes.append(n)
		copy.by_id[n.id] = n
	for n in copy.nodes:
		n.parent_id = new_ids.get(n.parent_id, "")
	copy.remap_interactions(new_ids)
	copy.has_view = has_view
	copy.view_zoom = view_zoom
	copy.view_pan = view_pan
	return copy
