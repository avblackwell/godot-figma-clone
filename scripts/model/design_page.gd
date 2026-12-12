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
		"nodes": node_dicts,
	}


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
	var raw: Variant = data.get("nodes", [])
	if raw is Array:
		for item in raw:
			if not (item is Dictionary):
				continue
			var node := DesignNode.from_dict(item)
			if node == null:
				continue
			if taken.has(node.id):
				node.id = DesignNode.generate_id()
			taken[node.id] = true
			page.by_id[node.id] = node
			page.nodes.append(node)
	return page


## A copy with fresh page and layer ids, starting from the same view.
func duplicate_page(new_name: String) -> DesignPage:
	var copy := DesignPage.create(new_name)
	copy.background = background
	for node in nodes:
		var n := node.clone_with_new_id()
		copy.nodes.append(n)
		copy.by_id[n.id] = n
	copy.has_view = has_view
	copy.view_zoom = view_zoom
	copy.view_pan = view_pan
	return copy
