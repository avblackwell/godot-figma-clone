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
## The version history gained, lost or changed a version.
signal history_changed
## The paint being edited in the paint picker changed (see paint_focus).
signal paint_focus_changed
## Point editing of a vector layer started, ended, or its selected points changed.
signal path_edit_changed
## Text editing on the canvas started or ended, or its caret, selection or
## typing style changed.
signal text_edit_changed
## Dev Mode was turned on or off (see dev_mode).
signal dev_mode_changed

## Dev Mode: the file is open for inspecting, not editing. Only the move and
## hand tools work, and the window lets through only commands that leave the
## document as it is (see Commands.allowed_in_dev_mode()).
var dev_mode := false

## The text layer being edited on the canvas, if any (set by the canvas).
var text_session: TextEditSession

enum Tool { MOVE, HAND, RECT, ELLIPSE, LINE, FRAME, TEXT, PEN, PENCIL, ARROW, POLYGON, STAR, IMAGE, SECTION, SLICE, SCALE }

## Region tools in the order the toolbar's frame menu lists them.
const REGION_TOOLS := [Tool.FRAME, Tool.SECTION, Tool.SLICE]

## Shape tools in the order the toolbar's shape menu lists them.
const SHAPE_TOOLS := [Tool.RECT, Tool.LINE, Tool.ARROW, Tool.ELLIPSE, Tool.POLYGON, Tool.STAR]

const CLIPBOARD_FORMAT := "godot-design-clipboard"
## Copy as PNG renders at twice the layer size, like other design tools.
const PNG_COPY_SCALE := 2.0
## What Copy properties carries for every layer, and for text layers.
const COPIED_PROPERTIES := ["fills", "strokes", "stroke_width", "stroke_align", "blend_mode", "opacity",
	"effects", "corner_radius", "fill_style_id", "stroke_style_id", "effect_style_id", "exports"]
const TEXT_PROPERTIES := ["font_family", "font_weight", "font_italic", "font_size", "line_height",
	"line_height_unit", "letter_spacing", "text_align", "text_align_vertical", "text_decoration", "text_case",
	"paragraph_spacing", "paragraph_indent", "list_type", "list_level", "text_style_id"]
## Room left around layers wrapped in a new section.
const SECTION_PADDING := 40.0

var document := DesignDocument.new()
var undo_redo := UndoRedo.new()
var selection: Array = []
## [[page, layer tree version], selection, selected layers] from the last
## get_selected_nodes().
var _selected_cache := []
var tool: int = Tool.MOVE
## The shape tool the toolbar's shape button shows (last one used).
var last_shape_tool: int = Tool.RECT
## The region tool (frame, section or slice) the frame button shows.
var last_region_tool: int = Tool.FRAME
var file_path := ""
## Images waiting to be placed with the image tool, in order. Each entry is
## {"hash": String, "name": String}.
var pending_images: Array = []
var _saved_version := 0
## Checkpoints and named versions of this document (see VersionHistory).
var history := VersionHistory.new()
## The name of an untitled document, such as a duplicated version's.
var untitled_name := ""
## True once the document changed after the last checkpoint.
var _changed_since_checkpoint := false
## Checks every minute whether an autosave checkpoint is due.
var _autosave_timer: Timer
## The paint open in the paint picker, whose gradient handles the canvas
## shows: {"key": "fills" | "strokes", "index": int, "stop": int}, or {}.
var paint_focus := {}
var _clipboard := ""
## Stands in for the system clipboard's text where there is none.
var _text_clipboard := ""
## The last Copy as PNG, and the clipboard text right after it (to tell
## whether something else has been copied since).
var _png_clipboard: Image = null
var _png_marker := ""
## Copy properties: the copied keys and "_type", the source layer's type.
var _properties_clipboard := {}
## The vector layer whose points are being edited, or "".
var editing_path_id := ""
## Indices of the selected vertices while editing points.
var point_selection: Array = []
## Page id -> the selection that page had when it was last left.
var _page_selection := {}
## The ruler guide picked on the canvas: {"owner": "" (the page) or a frame
## id, "index": int}, or {} when none is. A picked guide and a layer
## selection never go together.
var selected_guide := {}


func _init() -> void:
	_saved_version = undo_redo.get_version()
	undo_redo.version_changed.connect(_on_version_changed)
	document.node_removed.connect(_on_node_removed)
	document.reset.connect(_on_document_reset)
	_autosave_timer = Timer.new()
	_autosave_timer.wait_time = 60.0
	_autosave_timer.autostart = true
	_autosave_timer.timeout.connect(autosave_if_due)
	add_child(_autosave_timer)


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
		Tool.LINE, Tool.ARROW:
			return DesignNode.TYPE_LINE
		Tool.POLYGON:
			return DesignNode.TYPE_POLYGON
		Tool.STAR:
			return DesignNode.TYPE_STAR
		Tool.FRAME:
			return DesignNode.TYPE_FRAME
		Tool.SECTION:
			return DesignNode.TYPE_SECTION
		Tool.SLICE:
			return DesignNode.TYPE_SLICE
	return ""


## A new, unnamed layer of the kind `t` draws.
static func create_node_for_tool(t: int) -> DesignNode:
	if t == Tool.ARROW:
		return DesignNode.create_arrow()
	return DesignNode.create(node_type_for_tool(t))


static func tool_label(t: int) -> String:
	match t:
		Tool.MOVE:
			return "Move"
		Tool.HAND:
			return "Hand tool"
		Tool.SCALE:
			return "Scale"
		Tool.ARROW:
			return "Arrow"
	return DesignNode.type_label(node_type_for_tool(t))


static func tool_icon(t: int) -> String:
	match t:
		Tool.MOVE:
			return "move"
		Tool.HAND:
			return "hand"
		Tool.SCALE:
			return "scale"
		Tool.ARROW:
			return "arrow"
	return node_type_for_tool(t)


static func is_shape_tool(t: int) -> bool:
	return node_type_for_tool(t) != ""


## Maps a layer's geometry from one bounding box to another. Used for resizing
## a selection on the canvas and for editing X/Y/W/H in the properties panel.
## A rotated layer keeps its angle where it can: its centre is mapped, and its
## sides are stretched by how much the mapping stretches their directions.
static func map_props(data: Dictionary, from: Rect2, to: Rect2) -> Dictionary:
	var out := _map_box(data, from, to)
	if str(data.get("type", "")) == DesignNode.TYPE_TEXT:
		# Text keeps its font size when its box is resized. Changing the height
		# fixes the box; changing only the width makes auto width text wrap.
		var mode := str(data.get("text_resize", DesignNode.RESIZE_AUTO_WIDTH))
		if not is_equal_approx(float(out["height"]), float(data["height"])):
			mode = DesignNode.RESIZE_FIXED
		elif not is_equal_approx(float(out["width"]), float(data["width"])) and mode == DesignNode.RESIZE_AUTO_WIDTH:
			mode = DesignNode.RESIZE_AUTO_HEIGHT
		out["text_resize"] = mode
	else:
		# Resizing by hand fixes a side that hugged its content or filled
		# its auto layout parent, as in other design tools.
		for axis in [["width", "layout_sizing_h"], ["height", "layout_sizing_v"]]:
			if data.has(axis[1]) and str(data[axis[1]]) != DesignNode.SIZING_FIXED \
					and not is_equal_approx(float(out[axis[0]]), float(data[axis[0]])):
				out[axis[1]] = DesignNode.SIZING_FIXED
	if data.has("points"):
		# Vector paths scale with their own box, from the snapshot, so
		# squashing a path flat mid-drag and pulling it back loses nothing.
		var w := float(data["width"])
		var h := float(data["height"])
		var f := Vector2(float(out["width"]) / w if w > 0.0 else 1.0, float(out["height"]) / h if h > 0.0 else 1.0)
		var scaled := []
		for v in data["points"]:
			scaled.append([v[0] * f.x, v[1] * f.y, v[2] * f.x, v[3] * f.y, v[4] * f.x, v[5] * f.y])
		out["points"] = scaled
	return out


static func _map_box(data: Dictionary, from: Rect2, to: Rect2) -> Dictionary:
	var factor := Vector2(
		to.size.x / from.size.x if from.size.x > 0.0 else 1.0,
		to.size.y / from.size.y if from.size.y > 0.0 else 1.0)
	var pos := Vector2(float(data["x"]), float(data["y"]))
	var extent := Vector2(float(data["width"]), float(data["height"]))
	var degrees := 0.0 if str(data.get("type", "")) == DesignNode.TYPE_LINE else float(data.get("rotation", 0.0))
	if _is_multiple(degrees, 180.0):
		var new_pos := to.position + (pos - from.position) * factor
		var new_extent := extent * factor
		return {"x": new_pos.x, "y": new_pos.y, "width": new_extent.x, "height": new_extent.y}
	if _is_multiple(degrees, 90.0):
		# A quarter turn: the box's width runs along the page's y axis.
		var center := pos + extent * 0.5
		var new_center := to.position + (center - from.position) * factor
		var turned := extent * Vector2(factor.y, factor.x)
		var corner := new_center - turned * 0.5
		return {"x": corner.x, "y": corner.y, "width": turned.x, "height": turned.y}
	var angle := -deg_to_rad(degrees)
	var u := Vector2(cos(angle), sin(angle)) * factor
	var v := Vector2(-sin(angle), cos(angle)) * factor
	var c := pos + extent * 0.5
	var nc := to.position + (c - from.position) * factor
	var ns := Vector2(extent.x * u.length(), extent.y * v.length())
	var np := nc - ns * 0.5
	return {"x": np.x, "y": np.y, "width": ns.x, "height": ns.y, "rotation": DesignNode.normalize_degrees(-rad_to_deg(u.angle()))}


static func _is_multiple(value: float, step: float) -> bool:
	var r := fposmod(value, step)
	return r < 1e-6 or step - r < 1e-6


static func rect_of(data: Dictionary) -> Rect2:
	return Rect2(float(data["x"]), float(data["y"]), float(data["width"]), float(data["height"]))


## Union of the drawn bounds described by a snapshot from snapshot(), or of
## the entries listed in `only` when given.
static func snapshot_bounds(snap: Dictionary, only: Array = []) -> Rect2:
	var has_any := false
	var bounds := Rect2()
	for id in snap:
		if not only.is_empty() and not only.has(id):
			continue
		var d: Dictionary = snap[id]
		var r := Rect2(float(d["x"]), float(d["y"]), float(d["width"]), float(d["height"])).abs()
		var node := DesignNode.from_dict(d)
		if node:
			r = node.get_bounds()
		bounds = r if not has_any else bounds.merge(r)
		has_any = true
	return bounds


## Returns `snap` with every layer mirrored across `pivot`.
static func flip_snapshot(snap: Dictionary, pivot: Vector2, horizontal: bool) -> Dictionary:
	var out := {}
	for id in snap:
		var node := DesignNode.from_dict(snap[id])
		node.flip_about(pivot, horizontal)
		var d: Dictionary = snap[id].duplicate()
		d.merge(node.to_dict(), true)
		d["id"] = id
		out[id] = d
	return out


## Returns `snap` with every layer turned about `pivot` by `degrees`
## (positive is counter-clockwise).
static func rotate_snapshot(snap: Dictionary, pivot: Vector2, degrees: float) -> Dictionary:
	var out := {}
	for id in snap:
		var node := DesignNode.from_dict(snap[id])
		node.rotate_about(pivot, degrees)
		var d: Dictionary = snap[id].duplicate()
		d.merge(node.to_dict(), true)
		d["id"] = id
		out[id] = d
	return out


# --- File state -------------------------------------------------------------

func is_dirty() -> bool:
	return undo_redo.get_version() != _saved_version


func get_document_title() -> String:
	if file_path == "":
		return untitled_name if untitled_name != "" else "Untitled"
	return file_path.get_file().get_basename()


func new_document() -> void:
	_page_selection.clear()
	document.clear()
	untitled_name = ""
	history = VersionHistory.new()
	_reset_history("")
	history_changed.emit()


func open_file(path: String) -> Error:
	var err := document.load_from_file(path)
	if err != OK:
		return err
	_page_selection.clear()
	history = VersionHistory.new()
	if history.load_from_file(VersionHistory.sidecar_path(path)) != OK:
		push_warning("Could not read the version history of %s." % path.get_file())
		history = VersionHistory.new()
	_reset_history(path)
	_changed_since_checkpoint = false
	history_changed.emit()
	return OK


## Saves the document to `path`, records an autosave checkpoint and writes
## the version history next to it.
func save_file(path: String) -> Error:
	var err := document.save_to_file(path)
	if err != OK:
		return err
	file_path = path
	_saved_version = undo_redo.get_version()
	checkpoint()
	file_state_changed.emit()
	return OK


## Opens `data` (a document dict) as a new untitled document named `title`,
## with unsaved changes. Used to duplicate a version as a new file.
func load_as_new(data: Dictionary, title: String) -> Error:
	var err := document.load_dict(data)
	if err != OK:
		return err
	_page_selection.clear()
	history = VersionHistory.new()
	_reset_history("")
	untitled_name = title
	_saved_version = -1
	_changed_since_checkpoint = true
	file_state_changed.emit()
	history_changed.emit()
	return OK


# --- Version history ----------------------------------------------------------

## Records an autosave checkpoint if the document changed since the last
## one (see VersionHistory.autosave).
func checkpoint() -> void:
	var before := [history.versions.size(), history.latest().get("time", 0.0)]
	history.autosave(document.to_dict())
	_changed_since_checkpoint = false
	if before != [history.versions.size(), history.latest().get("time", 0.0)]:
		_write_history()
		history_changed.emit()


## Called every minute: records a checkpoint once the document has changed
## and the newest autosave's 30 minute window has passed.
func autosave_if_due() -> void:
	if not _changed_since_checkpoint:
		return
	var last := history.latest()
	if last.is_empty() or history.now() - float(last["window"]) >= VersionHistory.AUTOSAVE_WINDOW:
		checkpoint()


## Saves the document as it is now as a named version (Ctrl+Alt+S).
func save_version(title: String, description := "") -> Dictionary:
	var v := history.add_named(document.to_dict(), title, description)
	_changed_since_checkpoint = false
	_write_history()
	history_changed.emit()
	return v


## Names an autosave, edits a named version's info, or (with both empty)
## removes a version's info.
func set_version_info(id: String, title: String, description: String) -> void:
	history.set_info(id, title, description)
	_write_history()
	history_changed.emit()


## The name the history shows for a version.
func version_label(v: Dictionary) -> String:
	return v["title"] if v.get("kind", "") == VersionHistory.KIND_NAMED else VersionHistory.default_title(v)


## Replaces the document with version `id`. Restoring loses nothing: the
## state before it is kept as an autosave, and the restored state is
## recorded as a new one. Clears undo history and leaves unsaved changes.
func restore_version(id: String) -> bool:
	var v := history.get_version(id)
	var data := history.get_document(id)
	if data.is_empty():
		return false
	var current := document.to_dict()
	if history.differs_from_latest(current):
		history.autosave(current, "Before restoring", true)
	if document.load_dict(data) != OK:
		return false
	_page_selection.clear()
	selection = []
	history.autosave(document.to_dict(), "Restored %s" % version_label(v), true)
	_reset_history(file_path)
	_changed_since_checkpoint = false
	_saved_version = -1
	_write_history()
	file_state_changed.emit()
	history_changed.emit()
	selection_changed.emit()
	return true


func _write_history() -> void:
	if file_path == "" or history.is_empty():
		return
	var err := history.save_to_file(VersionHistory.sidecar_path(file_path))
	if err != OK:
		push_warning("Could not save the version history (%s)." % error_string(err))


func _reset_history(path: String) -> void:
	undo_redo.clear_history()
	_saved_version = undo_redo.get_version()
	file_path = path
	set_tool(Tool.MOVE)
	file_state_changed.emit()


func _on_version_changed() -> void:
	_changed_since_checkpoint = true
	file_state_changed.emit()


# --- Tools ------------------------------------------------------------------

func set_tool(t: int) -> void:
	if dev_mode and t != Tool.MOVE and t != Tool.HAND:
		return
	if t != Tool.IMAGE:
		pending_images = []
	if t in SHAPE_TOOLS:
		last_shape_tool = t
	if t in REGION_TOOLS:
		last_region_tool = t
	if tool == t:
		return
	tool = t
	tool_changed.emit(t)


func set_dev_mode(on: bool) -> void:
	if on == dev_mode:
		return
	if on:
		exit_path_edit()
		set_tool(Tool.MOVE)
	dev_mode = on
	dev_mode_changed.emit()


# --- Selection --------------------------------------------------------------

func set_selection(ids: Array) -> void:
	var clean := []
	for id in ids:
		if document.has_node_id(id) and not clean.has(id):
			clean.append(id)
	# A layer is never selected together with one of its containers.
	clean = clean.filter(func(id): return not document.get_ancestors(id).any(func(a): return clean.has(a.id)))
	if clean == selection:
		return
	selection = clean
	if not clean.is_empty():
		selected_guide = {}
	set_paint_focus({})
	if editing_path_id != "" and selection != [editing_path_id]:
		exit_path_edit()
	selection_changed.emit()


func clear_selection() -> void:
	_drop_guide_pick()
	set_selection([])


## Selects every layer at the level of the current selection: its siblings
## when something inside a frame or group is selected, else the whole page.
func select_all() -> void:
	var parent_id := ""
	if not selection.is_empty():
		parent_id = document.get_node_by_id(selection[0]).parent_id
	var ids := []
	for node in document.get_children(parent_id):
		if node.visible and not node.locked:
			ids.append(node.id)
	set_selection(ids)


## Enter: select the children of the selected frames and groups.
func select_children() -> void:
	var ids := []
	for node in get_selected_nodes():
		for child in document.get_children(node.id):
			if child.visible and not child.locked:
				ids.append(child.id)
	if not ids.is_empty():
		set_selection(ids)


## Shift+Enter: select the containers of the selected layers. Returns false
## when nothing selected is inside a container.
func select_parent() -> bool:
	var ids := []
	for node in get_selected_nodes():
		if node.parent_id != "" and not ids.has(node.parent_id):
			ids.append(node.parent_id)
	if ids.is_empty():
		return false
	set_selection(ids)
	return true


## The layer a click at `point` selects. Groups and nested frames are picked
## as a whole; top-level frames let clicks through to their children, and
## once something inside a container is selected, clicks inside that
## container pick at the same depth. With `deep` (Ctrl/Cmd-click) the
## innermost layer is picked.
func pick_at(point: Vector2, tolerance: float, deep := false) -> DesignNode:
	var leaf := document.node_at(point, tolerance)
	if leaf == null or deep:
		return leaf
	var chain := document.get_ancestors(leaf.id)
	chain.reverse()
	var entered := _entered_containers()
	for node in chain:
		if not entered.has(node.id):
			return node
	return leaf


## Double-click: the next layer down under `point` inside a selected
## container, or null when the click is not inside one.
func pick_child_at(point: Vector2, tolerance: float) -> DesignNode:
	var leaf := document.node_at(point, tolerance)
	if leaf == null:
		return null
	var chain := document.get_ancestors(leaf.id)
	chain.reverse()
	chain.append(leaf)
	for i in chain.size() - 1:
		if is_selected(chain[i].id):
			return chain[i + 1]
	return null


## Containers whose children are picked directly: top-level frames and the
## containers around the current selection.
func _entered_containers() -> Dictionary:
	var out := {}
	for node in document.nodes:
		if node.is_section() or (node.is_frame() and not node.is_instance() and document.is_top_level(node)):
			out[node.id] = true
	for id in selection:
		for a in document.get_ancestors(id):
			out[a.id] = true
	return out


## The innermost visible, unlocked frame or section under `point` that is
## not in `exclude` (ids), or null. Used to find where dragged layers land.
## With `for_type`, only containers that can hold that kind of layer count
## (sections go only into sections).
func frame_at(point: Vector2, exclude: Dictionary = {}, for_type := "") -> DesignNode:
	return _frame_at_in(document.get_child_map(), "", point, exclude, for_type)


func _frame_at_in(child_map: Dictionary, parent_id: String, point: Vector2, exclude: Dictionary, for_type := "") -> DesignNode:
	var list: Array = child_map.get(parent_id, [])
	for i in range(list.size() - 1, -1, -1):
		var node: DesignNode = list[i]
		if not node.is_container() or not node.visible or node.locked or exclude.has(node.id) or node.is_instance():
			continue
		if not node.fits_children() and not node.get_bounds().has_point(point):
			continue
		if for_type == DesignNode.TYPE_SECTION and not node.is_section():
			continue
		var inner := _frame_at_in(child_map, node.id, point, exclude, for_type)
		if inner:
			return inner
		if not node.fits_children():
			return node
	return null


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
	var key := [document.current_page, document.get_structure_version()]
	if _selected_cache.size() == 3 and _selected_cache[0] == key and _selected_cache[1] == selection:
		return _selected_cache[2].duplicate()
	var wanted := {}
	for id in selection:
		wanted[id] = true
	var out := []
	for node in document.nodes:
		if wanted.has(node.id):
			out.append(node)
	_selected_cache = [key, selection.duplicate(), out.duplicate()]
	return out


## Selected layers that may be moved or resized (not locked, and not inside
## a locked container).
func get_editable_ids() -> Array:
	var ids := []
	for node in get_selected_nodes():
		if not document.is_effectively_locked(node) and not document.is_inside_instance(node.id):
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
	if id == editing_path_id:
		exit_path_edit()
	if selection.has(id):
		selection.erase(id)
		selection_changed.emit()


func _on_document_reset() -> void:
	exit_path_edit()
	selection = []
	selected_guide = {}
	selection_changed.emit()


# --- Point editing ----------------------------------------------------------

func is_editing_path() -> bool:
	return editing_path_id != ""


func get_editing_node() -> DesignNode:
	return document.get_node_by_id(editing_path_id) if editing_path_id != "" else null


## Enter or double-click on a layer: edits its points. A rectangle, ellipse,
## polygon, star or line is turned into a vector layer first, as one undo
## step. Returns true when point editing started.
func edit_points(id: String) -> bool:
	var node := document.get_node_by_id(id)
	if node == null or node.locked:
		return false
	if DesignNode.PATH_CONVERTIBLE_TYPES.has(node.type):
		if not convert_to_path(id, "Edit points"):
			return false
	return enter_path_edit(id)


## Turns one shape into a vector layer in place (same id, place, paint and
## rotation). Returns false when the layer has no outline to turn into one.
func convert_to_path(id: String, action := "Convert to path") -> bool:
	var node := document.get_node_by_id(id)
	if node == null or not DesignNode.PATH_CONVERTIBLE_TYPES.has(node.type) or document.is_inside_instance(id):
		return false
	var props := _vector_props_for(node, [node])
	if props.is_empty():
		return false
	var before := snapshot([id])
	var after := {id: before[id].duplicate()}
	after[id].merge(props, true)
	commit_props(action, before, after)
	return true


## Starts editing the points of a vector layer (Enter or double-click).
func enter_path_edit(id: String, points: Array = []) -> bool:
	var node := document.get_node_by_id(id)
	if node == null or not node.is_vector() or node.locked or document.is_inside_instance(id):
		return false
	if selection != [id]:
		set_selection([id])
	editing_path_id = id
	point_selection = []
	set_point_selection(points)
	path_edit_changed.emit()
	return true


func exit_path_edit() -> void:
	if editing_path_id == "":
		return
	editing_path_id = ""
	point_selection = []
	path_edit_changed.emit()


func set_point_selection(indices: Array) -> void:
	var node := get_editing_node()
	var clean := []
	if node:
		for i in indices:
			if i >= 0 and i < node.path_points.size() and not clean.has(i):
				clean.append(i)
	clean.sort()
	if clean == point_selection:
		return
	point_selection = clean
	path_edit_changed.emit()


func nudge_points(delta: Vector2) -> void:
	var node := get_editing_node()
	if node == null or point_selection.is_empty():
		return
	var pts := node.get_path_world_points()
	var linear := node.get_transform()
	linear.origin = Vector2.ZERO
	var local_delta := linear.affine_inverse() * delta
	for i in point_selection:
		pts[i] += local_delta
	var before := snapshot([node.id])
	var after := {node.id: node.path_props_keep(pts, node.path_in, node.path_out, node.path_closed)}
	commit_props("Nudge points", before, after, false, true)


## Deletes the selected vertices. A path left with fewer than two vertices
## is removed altogether.
func delete_points() -> void:
	var node := get_editing_node()
	if node == null or point_selection.is_empty():
		return
	var pts := PackedVector2Array()
	var ins := PackedVector2Array()
	var outs := PackedVector2Array()
	var subpaths := []
	var world := node.get_path_world_points()
	# Each sub-path keeps its remaining points; one left with fewer than two
	# goes away, and one left with two cannot stay closed.
	for r in node.get_subpath_ranges():
		var kept := []
		for i in range(r[0], r[0] + r[1]):
			if not point_selection.has(i):
				kept.append(i)
		if kept.size() < 2:
			continue
		for i in kept:
			pts.append(world[i])
			ins.append(node.path_in[i])
			outs.append(node.path_out[i])
		subpaths.append([kept.size(), r[2] and kept.size() > 2])
	if pts.size() < 2:
		var id := node.id
		exit_path_edit()
		delete_nodes([id], "Delete points")
		return
	var before := snapshot([node.id])
	var closed: bool = subpaths.all(func(e): return e[1])
	var after := {node.id: node.path_props_keep(pts, ins, outs, closed, Rect2(), subpaths if subpaths.size() > 1 else [])}
	point_selection = []
	commit_props("Delete points", before, after)
	path_edit_changed.emit()


# --- Undoable edits ---------------------------------------------------------

## id -> property dictionary for each existing id.
func snapshot(ids: Array) -> Dictionary:
	var out := {}
	for id in ids:
		var node := document.get_node_by_id(id)
		if node:
			out[id] = node.to_dict()
	return out


## Snapshot of `ids` and all their descendants, each container before its
## children.
func snapshot_subtrees(ids: Array) -> Dictionary:
	var all := []
	var seen := {}
	var child_map := document.get_child_map()
	for id in ids:
		for each in [id] + document.get_descendant_ids(id, child_map):
			if not seen.has(each):
				seen[each] = true
				all.append(each)
	return snapshot(all)


## The after-state of a snapshot from snapshot_subtrees() once the layers in
## `root_after` take the given geometry. Children of a resized group scale
## with it; children of a resized section stay where they are. Children of
## a resized frame follow their constraints (unless
## `use_constraints` is false, or the frame is turned, when they keep their
## offset from its top-left corner); children that auto layout places just
## move along, and the document lays them out again.
static func transform_subtrees(before: Dictionary, root_after: Dictionary, use_constraints := true) -> Dictionary:
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var parent_id := str(d.get("parent_id", ""))
		if root_after.has(id):
			d.merge(root_after[id], true)
		elif after.has(parent_id):
			var parent_before: Dictionary = before[parent_id]
			var from := rect_of(parent_before)
			var to := rect_of(after[parent_id])
			if str(parent_before["type"]) in [DesignNode.TYPE_GROUP, DesignNode.TYPE_BOOLEAN]:
				d.merge(map_in_group(before[id], parent_before, after[parent_id]), true)
			elif str(parent_before["type"]) == DesignNode.TYPE_SECTION and not from.size.is_equal_approx(to.size):
				# Resizing a section leaves what is inside it where it is.
				pass
			elif use_constraints and _follows_constraints(d, parent_before, after[parent_id]) and not from.size.is_equal_approx(to.size):
				var child := DesignNode.from_dict(before[id])
				var cb := child.get_bounds()
				var nb := AutoLayout.constrain(cb, from, to, child.constraint_h, child.constraint_v)
				if nb.size.is_equal_approx(cb.size):
					d["x"] = float(d["x"]) + nb.position.x - cb.position.x
					d["y"] = float(d["y"]) + nb.position.y - cb.position.y
				else:
					d.merge(map_props(before[id], cb, nb), true)
			else:
				d["x"] = float(d["x"]) + to.position.x - from.position.x
				d["y"] = float(d["y"]) + to.position.y - from.position.y
		after[id] = d
	return after


## A group child's data (`child`) mapped as its group goes from
## `group_before` to `group_after`. A turned group scales its children in
## its own frame, so layers that turn with it stay true rectangles.
static func map_in_group(child: Dictionary, group_before: Dictionary, group_after: Dictionary) -> Dictionary:
	var from := rect_of(group_before)
	var to := rect_of(group_after)
	var a0 := float(group_before.get("rotation", 0.0))
	var a1 := float(group_after.get("rotation", a0))
	if is_zero_approx(a0) and is_zero_approx(a1):
		return map_props(child, from, to)
	var node := DesignNode.from_dict(child)
	if node == null:
		return map_props(child, from, to)
	node.rotate_about(from.get_center(), -a0)
	var local: Dictionary = child.duplicate()
	local.merge(node.to_dict(), true)
	local.merge(map_props(local, from, to), true)
	var placed := DesignNode.from_dict(local)
	placed.rotate_about(to.get_center(), a1)
	local.merge(placed.to_dict(), true)
	return local


## True when a child (as snapshot data) follows its constraints as its parent
## frame goes from `parent_before` to `parent_after`: the frame is not turned
## or flipped, and the child is not placed by auto layout.
static func _follows_constraints(child: Dictionary, parent_before: Dictionary, parent_after: Dictionary) -> bool:
	for p in [parent_before, parent_after]:
		if not is_zero_approx(float(p.get("rotation", 0.0))) or bool(p.get("flip_x", false)) or bool(p.get("flip_y", false)):
			return false
	var auto := str(parent_before.get("layout_mode", DesignNode.LAYOUT_NONE)) != DesignNode.LAYOUT_NONE
	return not auto or bool(child.get("layout_absolute", false)) or not bool(child.get("visible", true))


## Moves `roots` (and the descendants in `before`) by `delta`.
static func move_subtrees(before: Dictionary, roots: Array, delta: Vector2) -> Dictionary:
	var root_after := {}
	for id in roots:
		if before.has(id):
			root_after[id] = {"x": float(before[id]["x"]) + delta.x, "y": float(before[id]["y"]) + delta.y}
	return transform_subtrees(before, root_after)


## Maps `roots` from the box `from` to `to`, carrying their descendants.
static func resize_subtrees(before: Dictionary, roots: Array, from: Rect2, to: Rect2, use_constraints := true) -> Dictionary:
	var root_after := {}
	for id in roots:
		if before.has(id):
			root_after[id] = map_props(before[id], from, to)
	return transform_subtrees(before, root_after, use_constraints)


## Applies a snapshot to the document without recording it (live edits).
func apply_live(snap: Dictionary) -> void:
	_apply_snapshot(snap)


## Records a property change. Pass already_applied=true when the document was
## changed live during a drag; merge=true folds repeated actions with the same
## name (arrow-key nudges) into one undo step.
func commit_props(action: String, before: Dictionary, after: Dictionary, already_applied := false, merge := false) -> void:
	if before.is_empty() or before == after:
		return
	var kept := detach_edited_links(_keep_instance_geometry(before, after), before)
	if kept != after:
		after = kept
		if already_applied:
			_apply_snapshot(after)
	if before == after:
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
		# Single-paint keys ("fill", "fill_image", "image_mode"... and
		# "stroke") act on the paint stacks, which would otherwise win.
		if not props.has("fills") and ["fill", "fill_image", "image_mode", "image_rotation", "image_scale", "image_crop"].any(func(k): return props.has(k)):
			data.erase("fills")
		if props.has("stroke") and not props.has("strokes"):
			data.erase("strokes")
		after[id] = data
	commit_props(action, before, after, false, merge)


## Replaces the "fills" or "strokes" stack of every editable selected layer
## with fn(stack) (fn gets a deep copy and returns the new stack) as one undo
## step. With merge, consecutive edits under the same action name fold into
## one step, which is how a colour drag in the paint picker stays one undo.
func edit_paints(key: String, fn: Callable, action: String, merge := false) -> void:
	var before := snapshot(get_editable_ids())
	var after := {}
	for id in before:
		var data: Dictionary = before[id].duplicate()
		var stack: Array = data.get(key, []).duplicate(true)
		var result: Variant = fn.call(stack)
		after[id] = with_paints(data, key, result if result is Array else stack)
	commit_props(action, before, after, false, merge)


## `data` (a layer snapshot) with paint stack `key` set to `stack`. Text
## characters lose their own colours when the whole layer gets new fills.
static func with_paints(data: Dictionary, key: String, stack: Array) -> Dictionary:
	data[key] = stack
	if key == "fills" and data.get("type") == DesignNode.TYPE_TEXT and data.has("styles"):
		data["styles"] = TextStyles.without_keys(data["styles"], str(data.get("text", "")).length(), ["fill"])
	return data


func set_paint_focus(focus: Dictionary) -> void:
	if focus == paint_focus:
		return
	paint_focus = focus
	paint_focus_changed.emit()


## Layers inside an instance take their place and shape from the main
## component, so edits to those keys are dropped, unless the edit moves a
## container around them (moving or turning the instance itself).
func _keep_instance_geometry(before: Dictionary, after: Dictionary) -> Dictionary:
	var out := after
	for id in after:
		if not before.has(id) or not document.is_inside_instance(id):
			continue
		if document.get_ancestors(id).any(func(a): return after.has(a.id)):
			continue
		var node := document.get_node_by_id(id)
		var d: Dictionary = after[id].duplicate()
		var touched := false
		for k in d.keys():
			if not node.is_overridable(str(k)) and before[id].has(k) and d[k] != before[id][k] and not (k in ["overrides", "auto_name"]):
				if node.type == DesignNode.TYPE_TEXT and k in ["width", "height", "x", "y"] \
						and DesignNode.TEXT_LAYOUT_KEYS.any(func(t): return t != "width" and t != "height" and d.has(t) and d[t] != before[id].get(t)):
					continue # text boxes refit to their (overridden) text
				d[k] = before[id][k]
				touched = true
		if touched:
			if out == after:
				out = after.duplicate()
			out[id] = d
	return out


func _apply_snapshot(snap: Dictionary) -> void:
	document.begin_batch()
	for id in snap:
		document.set_node_props(id, snap[id])
	document.end_batch()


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


## Deletes layers with everything inside them. Groups left empty go too.
func delete_nodes(ids: Array, action := "Delete") -> void:
	ids = ids.filter(func(id): return document.has_node_id(id) and not document.is_inside_instance(id))
	if ids.is_empty():
		return
	var before := capture()
	var child_map := document.get_child_map()
	var remove := []
	for id in ids:
		for each in [id] + document.get_descendant_ids(id, child_map):
			if not remove.has(each):
				remove.append(each)
	document.begin_batch()
	for id in remove:
		document.remove_node(id)
	_remove_empty_groups()
	document.end_batch()
	commit_structure(action, before)


func _insert_entries(entries: Array) -> void:
	document.begin_batch()
	_insert_entries_now(entries)
	document.end_batch()


func _insert_entries_now(entries: Array) -> void:
	# Entries are sorted by index, so inserting in order restores the stack.
	for entry in entries:
		var id := str(entry["data"].get("id", ""))
		if document.has_node_id(id):
			# Already recreated by an instance syncing with its main
			# component: bring back the recorded state (its overrides).
			document.set_node_props(id, entry["data"])
			continue
		document.add_node(DesignNode.from_dict(entry["data"]), entry["index"])


func _remove_ids(ids: Array) -> void:
	for id in ids:
		document.remove_node(id)


func delete_selected() -> void:
	delete_nodes(selection.duplicate())


func duplicate_selected() -> void:
	var ids := get_selected_nodes().map(func(n): return n.id)
	if ids.is_empty():
		return
	var before := capture()
	var copies := insert_copies(ids, Vector2(10, 10))
	commit_structure("Duplicate", before)
	set_selection(copies)


## Live: adds copies of `ids` (with their children) right in front of each
## original, in the same container, and returns the ids of the copies.
func insert_copies(ids: Array, offset: Vector2) -> Array:
	var out := []
	for id in ids:
		var node := document.get_node_by_id(id)
		if node == null:
			continue
		var subtree := [id] + document.get_descendant_ids(id)
		var end := 0
		for each in subtree:
			end = maxi(end, document.index_of(each))
		var data := []
		for each in subtree:
			data.append(document.get_node_by_id(each).to_dict())
		var copies := _copy_dicts(data, node.parent_id, offset)
		link_component_copies(copies)
		document.begin_batch()
		for i in copies.size():
			document.add_node(copies[i], end + 1 + i)
		document.end_batch()
		out.append(copies[0].id)
	return out


## Fresh nodes from to_dict() data (containers before their children), with
## new ids. Layers whose parent is not in `data` go into `parent_id`.
static func _copy_dicts(data: Array, parent_id: String, offset: Vector2) -> Array:
	var new_ids := {}
	for d in data:
		new_ids[str(d.get("id", ""))] = DesignNode.generate_id()
	var out := []
	for d in data:
		var node := DesignNode.from_dict(d)
		if node == null:
			continue
		node.set_meta("copied_from", str(d.get("id", "")))
		node.id = new_ids[str(d.get("id", ""))]
		node.parent_id = new_ids.get(node.parent_id, parent_id)
		node.position += offset
		# Interactions that point inside the copied layers point at the
		# copies; a copy is never another flow starting point.
		if not node.interactions.is_empty():
			node.interactions = node.interactions.map(func(i): return Prototype.remap_destinations(i, new_ids))
		node.flow_name = ""
		node.flow_description = ""
		out.append(node)
	return out


func nudge_selected(delta: Vector2) -> void:
	if reorder_in_flow(delta):
		return
	var roots := get_editable_ids()
	var before := snapshot_subtrees(roots)
	commit_props("Nudge", before, move_subtrees(before, roots, delta), false, true)


## Turns the editable selection about the centre of its bounds. Containers
## carry their descendants (every layer is in page coordinates, so turning a
## whole subtree about one pivot keeps it together).
## The colours, colour styles and colour variables used in the editable
## selection and everything inside it (see SelectionColors.collect()).
func get_selection_colors() -> Array:
	return SelectionColors.collect(document, snapshot_subtrees(get_editable_ids()))


## Changes every plain use of colour `from` in the editable selection (and
## inside it) to `to`. With merge, picker drags fold into one undo step.
func replace_selection_color(from: Color, to: Color, merge := false) -> void:
	_edit_selection_tree(func(d): return SelectionColors.replace_color(d, from, to), "Change selection color", merge)


## Swaps colour style `from_id` for `to_id` wherever the selection uses it.
func swap_selection_style(from_id: String, to_id: String) -> void:
	var style := document.library.get_style(to_id)
	if style.is_empty() or str(style["kind"]) != DesignLibrary.KIND_PAINT or from_id == to_id:
		return
	_edit_selection_tree(func(d): return SelectionColors.replace_style(d, from_id, style), "Swap style")


## Binds the selection's paints that use colour variable `from_id` to
## `to_id` instead.
func swap_selection_variable(from_id: String, to_id: String) -> void:
	if document.library.get_variable(to_id).get("type") != DesignLibrary.TYPE_COLOR or from_id == to_id:
		return
	_edit_selection_tree(func(d):
		var value: Variant = document.resolve_for_data(d, to_id)
		var c := DesignLibrary.to_color(value) if value != null else Color.BLACK
		return SelectionColors.replace_variable(d, from_id, to_id, c), "Swap variable")


## Runs fn (layer data -> layer data) over the editable selection and its
## descendants as one undo step.
func _edit_selection_tree(fn: Callable, action: String, merge := false) -> void:
	var before := snapshot_subtrees(get_editable_ids())
	var after := {}
	for id in before:
		var d: Dictionary = fn.call(before[id])
		if d != before[id]:
			after[id] = d
	for id in before.keys():
		if not after.has(id):
			before.erase(id)
	commit_props(action, before, after, false, merge)


## Renames `ids` with BulkRename.rename() as one undo step, numbering them
## in layers panel order. Returns the number of layers whose name changed.
func rename_layers(ids: Array, rename_to: String, match_text := "", start := 1) -> int:
	var ordered := BulkRename.panel_order(document, ids)
	var names := ordered.map(func(id): return document.get_node_by_id(id).name)
	var renamed := BulkRename.rename(names, rename_to, match_text, start)
	var before := {}
	var after := {}
	for i in ordered.size():
		if renamed[i] == names[i]:
			continue
		var node := document.get_node_by_id(ordered[i])
		before[node.id] = node.to_dict()
		var d: Dictionary = before[node.id].duplicate()
		d["name"] = renamed[i]
		# Renamed text stops following its content.
		d["auto_name"] = false
		after[node.id] = d
	commit_props("Rename layers", before, after)
	return after.size()


## Scales the editable selection by `factor` about one of its anchor points
## (see LayerScaling.ANCHORS), with strokes, radii, effects and text sizes,
## as one undo step.
func scale_selected(factor: float, anchor := LayerScaling.DEFAULT_ANCHOR, action := "Scale") -> void:
	var roots := get_editable_ids()
	if roots.is_empty() or factor <= 0.0 or is_equal_approx(factor, 1.0):
		return
	var before := snapshot_subtrees(roots)
	var point := LayerScaling.anchor_point(get_selection_bounds(), anchor)
	apply_live(LayerScaling.scale_snapshot(before, factor, point))
	commit_props(action, before, snapshot(before.keys()), true)


func rotate_selected(degrees: float, action := "Rotate") -> void:
	var roots := get_editable_ids()
	if not can_rotate(roots):
		return
	var before := snapshot_subtrees(roots)
	if before.is_empty():
		return
	var pivot := snapshot_bounds(before, roots).get_center()
	apply_live(rotate_snapshot(before, pivot, degrees))
	commit_props(action, before, snapshot(before.keys()), true)


## Mirrors the editable selection across the centre of its bounds.
func flip_selected(horizontal: bool) -> void:
	var roots := get_editable_ids()
	if not can_rotate(roots):
		return
	var before := snapshot_subtrees(roots)
	if before.is_empty():
		return
	var pivot := snapshot_bounds(before, roots).get_center()
	apply_live(flip_snapshot(before, pivot, horizontal))
	commit_props("Flip horizontal" if horizontal else "Flip vertical", before, snapshot(before.keys()), true)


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


# --- Ruler guides -----------------------------------------------------------

## The guides of `owner`: the page's canvas guides for "", else a frame's.
func guide_list(owner: String) -> Array:
	if owner == "":
		return document.current_page.guides
	var node := document.get_node_by_id(owner)
	return node.guides if node else []


## Frames that can hold guides: top-level, unturned frames.
func can_hold_guides(node: DesignNode) -> bool:
	return node != null and node.is_frame() and document.is_top_level(node) and not node.is_transformed()


## True when the guides of `owner` cannot be moved or removed on the canvas:
## the page's guides are locked, or the frame holding them is.
func guides_locked_for(owner: String) -> bool:
	if document.current_page.guides_locked:
		return true
	var node := document.get_node_by_id(owner) if owner != "" else null
	return node != null and node.locked


## Picks a guide (and drops the layer selection), or clears the pick with {}.
func select_guide(guide: Dictionary) -> void:
	if guide == selected_guide:
		return
	selected_guide = guide.duplicate()
	if not guide.is_empty() and not selection.is_empty():
		selection = []
		set_paint_focus({})
		if editing_path_id != "":
			exit_path_edit()
		selection_changed.emit()
	else:
		selection_changed.emit()


## The picked guide's data, or {} when none is picked (or it is gone).
func get_selected_guide() -> Dictionary:
	if selected_guide.is_empty():
		return {}
	var list := guide_list(str(selected_guide["owner"]))
	var i := int(selected_guide["index"])
	return list[i] if i >= 0 and i < list.size() else {}


## Replaces the guides of each owner in `changes` ("" for the page, else a
## frame id -> its new guide list) as one undo step.
func set_guides(changes: Dictionary, action := "Change guides") -> void:
	var page_before := document.current_page.guides.duplicate(true)
	var page_after: Array = RulerGuide.normalize_list(changes[""]) if changes.has("") else page_before
	var ids := changes.keys().filter(func(k): return k != "" and document.has_node_id(k))
	var before := snapshot(ids)
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		d["guides"] = RulerGuide.normalize_list(changes[id])
		after[id] = d
	var nodes_change := before != after
	if page_after == page_before and not nodes_change:
		return
	undo_redo.create_action(action)
	if page_after != page_before:
		undo_redo.add_do_method(on_page(document.set_page_guides.bind(page_after)))
		undo_redo.add_undo_method(on_page(document.set_page_guides.bind(page_before)))
	if nodes_change:
		undo_redo.add_do_method(on_page(_apply_snapshot.bind(after)))
		undo_redo.add_undo_method(on_page(_apply_snapshot.bind(before)))
	undo_redo.add_do_method(_drop_guide_pick)
	undo_redo.add_undo_method(_drop_guide_pick)
	undo_redo.commit_action()


func _drop_guide_pick() -> void:
	if not selected_guide.is_empty():
		selected_guide = {}
		selection_changed.emit()


## Adds a guide to `owner` ("" for the page) at `offset` (page coordinates
## for the page, from the frame's top-left corner for a frame). Returns its
## pick ({"owner", "index"}).
func add_guide(owner: String, axis: int, offset: float, action := "Add guide") -> Dictionary:
	var list := guide_list(owner).duplicate(true)
	list.append(RulerGuide.make(axis, offset))
	set_guides({owner: list}, action)
	var pick := {"owner": owner, "index": guide_list(owner).size() - 1}
	select_guide(pick)
	return pick


## Moves guide `index` of `from_owner` to `offset` in `to_owner` (which may
## be the same). Returns its new pick.
func move_guide(from_owner: String, index: int, to_owner: String, offset: float) -> Dictionary:
	var src := guide_list(from_owner).duplicate(true)
	if index < 0 or index >= src.size():
		return {}
	var g: Dictionary = src[index]
	var moved := RulerGuide.make(int(g["axis"]), offset)
	if to_owner == from_owner:
		if src[index] == moved:
			return {"owner": from_owner, "index": index}
		src[index] = moved
		set_guides({from_owner: src}, "Move guide")
		var pick := {"owner": from_owner, "index": index}
		select_guide(pick)
		return pick
	src.remove_at(index)
	var dst := guide_list(to_owner).duplicate(true)
	dst.append(moved)
	set_guides({from_owner: src, to_owner: dst}, "Move guide")
	var pick := {"owner": to_owner, "index": guide_list(to_owner).size() - 1}
	select_guide(pick)
	return pick


func remove_guide(owner: String, index: int) -> void:
	var list := guide_list(owner).duplicate(true)
	if index < 0 or index >= list.size():
		return
	list.remove_at(index)
	set_guides({owner: list}, "Remove guide")


## Removes the picked guide. Returns false when no guide is picked.
func remove_selected_guide() -> bool:
	if get_selected_guide().is_empty():
		return false
	var pick := selected_guide
	remove_guide(str(pick["owner"]), int(pick["index"]))
	selected_guide = {}
	selection_changed.emit()
	return true


## Removes every guide on the page, its frames' included, as one undo step.
func remove_all_guides() -> void:
	var changes := {}
	if not document.current_page.guides.is_empty():
		changes[""] = []
	for node in document.nodes:
		if not node.guides.is_empty():
			changes[node.id] = []
	if not changes.is_empty():
		set_guides(changes, "Remove all guides")


func set_guides_locked(locked: bool) -> void:
	var before := document.current_page.guides_locked
	if before == locked:
		return
	undo_redo.create_action("Lock guides" if locked else "Unlock guides")
	undo_redo.add_do_method(on_page(document.set_guides_locked.bind(locked)))
	undo_redo.add_undo_method(on_page(document.set_guides_locked.bind(before)))
	undo_redo.add_do_method(_drop_guide_pick)
	undo_redo.commit_action()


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
	selected_guide = {}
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
	for i in mini(copy.nodes.size(), source.nodes.size()):
		copy.nodes[i].set_meta("copied_from", source.nodes[i].id)
	link_component_copies(copy.nodes)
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


# --- Structure --------------------------------------------------------------

## The document's layers as {order, data}, to pass to commit_structure().
func capture() -> Dictionary:
	var data := {}
	for node in document.nodes:
		data[node.id] = document.get_node_dict(node)
	return {"order": document.get_order(), "data": data}


## Records, as one undo step, everything that changed in the document since
## `before` (from capture()). The changes must already be applied. The step
## is stored as the usual operations: remove, insert, set properties and
## reorder.
func commit_structure(action: String, before: Dictionary) -> void:
	var after := capture()
	var detached := detach_edited_links(after["data"], before["data"])
	if detached != after["data"]:
		document.begin_batch()
		for id in detached:
			if detached[id] != after["data"][id]:
				document.set_node_props(id, detached[id])
		document.end_batch()
		after = capture()
	var do_ops := _diff_ops(before, after)
	if do_ops.is_empty():
		return
	undo_redo.create_action(action)
	undo_redo.add_do_method(on_page(_run_ops.bind(do_ops)))
	undo_redo.add_undo_method(on_page(_run_ops.bind(_diff_ops(after, before))))
	undo_redo.commit_action(false)


## Operations that turn document state `a` into `b`.
static func _diff_ops(a: Dictionary, b: Dictionary) -> Array:
	var ops := []
	var removed: Array = a["order"].filter(func(id): return not b["data"].has(id))
	if not removed.is_empty():
		ops.append(["remove", removed])
	var inserted := []
	var order: Array = b["order"]
	for i in order.size():
		if not a["data"].has(order[i]):
			inserted.append({"index": i, "data": b["data"][order[i]]})
	if not inserted.is_empty():
		ops.append(["insert", inserted])
	var props := {}
	for id in order:
		if a["data"].has(id) and a["data"][id] != b["data"][id]:
			props[id] = b["data"][id]
	if not props.is_empty():
		ops.append(["props", props])
	if a["order"] != order or not inserted.is_empty():
		ops.append(["order", order])
	return ops


func _run_ops(ops: Array) -> void:
	document.begin_batch()
	_run_ops_now(ops)
	document.end_batch()


func _run_ops_now(ops: Array) -> void:
	for op in ops:
		match op[0]:
			"remove":
				_remove_ids(op[1])
			"insert":
				_insert_entries(op[1])
			"props":
				_apply_snapshot(op[1])
			"order":
				document.set_order(op[1])


func _remove_empty_groups() -> void:
	var again := true
	while again:
		again = false
		for node in document.nodes.duplicate():
			if node.fits_children() and document.get_children(node.id).is_empty():
				document.remove_node(node.id)
				again = true


## Keeps the layer list depth-first: each container followed by its children.
func _normalize_order() -> void:
	var order := document.get_tree_order()
	if order != document.get_order():
		document.set_order(order)


## Sections and slices are never turned or flipped, nor is anything
## selected together with them.
func can_rotate(ids: Array) -> bool:
	return not ids.is_empty() and ids.all(func(id):
		var n := document.get_node_by_id(id)
		return n != null and not n.is_section() and not n.is_slice())


# --- Masks and sections -----------------------------------------------------

## Layers that can become masks: not sections or slices, and not inside an
## instance (whose structure comes from its main component).
func _maskable(nodes: Array) -> Array:
	return nodes.filter(func(n): return not n.is_section() and not n.is_slice() and not document.is_inside_instance(n.id))


func can_use_as_mask() -> bool:
	var nodes := get_selected_nodes()
	return not nodes.is_empty() and _maskable(nodes).size() == nodes.size()


## Ctrl+Alt+M. When every selected layer is a mask, releases them. One layer
## becomes a mask for the layers above it in its container; several are
## grouped into a "Mask group" whose bottom layer becomes the mask.
func toggle_mask() -> void:
	var nodes := get_selected_nodes()
	if not nodes.is_empty() and nodes.all(func(n): return n.is_mask):
		release_mask()
	else:
		use_as_mask()


func use_as_mask() -> void:
	if not can_use_as_mask():
		return
	var nodes := get_selected_nodes()
	if nodes.size() == 1:
		set_props([nodes[0].id], {"is_mask": true}, "Use as mask")
		return
	var before := capture()
	var group := DesignNode.create(DesignNode.TYPE_GROUP)
	group.name = _next_mask_group_name()
	_wrap_nodes(group, nodes)
	var bottom: DesignNode = document.get_children(group.id)[0]
	document.set_node_props(bottom.id, {"is_mask": true})
	commit_structure("Use as mask", before)
	set_selection([group.id])


## Turns the selected masks back into ordinary layers. With a mask group
## selected, releases the masks inside it.
func release_mask() -> void:
	var ids := []
	for node in get_selected_nodes():
		if node.is_mask:
			ids.append(node.id)
		elif node.is_container():
			for child in document.get_children(node.id):
				if child.is_mask:
					ids.append(child.id)
	ids = ids.filter(func(id): return not document.is_inside_instance(id))
	if not ids.is_empty():
		set_props(ids, {"is_mask": false}, "Release mask")


func _next_mask_group_name() -> String:
	var label := "Mask group"
	for node in document.nodes:
		if node.name == label:
			return document.next_name(DesignNode.TYPE_GROUP, label)
	return label


## Ctrl+Alt+S: wraps the selected layers in a new section with some room
## around them. Only layers that may sit in a section's place qualify.
func wrap_in_section() -> void:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return
	var parent_id: String = nodes[0].parent_id
	var parent := document.get_node_by_id(parent_id)
	if parent != null and not parent.is_section():
		return
	if nodes.any(func(n): return n.parent_id != parent_id):
		return
	var section := DesignNode.create(DesignNode.TYPE_SECTION)
	var bounds := get_selection_bounds(false).grow(SECTION_PADDING)
	section.position = bounds.position
	section.size = bounds.size
	_wrap_selection(section, "Wrap in section")


## Ctrl+G: wraps the selection in a new group.
func group_selected() -> void:
	_wrap_selection(DesignNode.create(DesignNode.TYPE_GROUP), "Group selection")


## Ctrl+Alt+G: wraps the selection in a new frame that fits it.
func frame_selected() -> void:
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	var bounds := get_selection_bounds(false)
	frame.position = bounds.position
	frame.size = bounds.size
	_wrap_selection(frame, "Frame selection")


## Puts the selected layers into `container`, which takes the place of the
## frontmost selected layer.
func _wrap_selection(container: DesignNode, action: String) -> void:
	var nodes := get_selected_nodes()
	if nodes.is_empty() or nodes.any(func(n): return document.is_inside_instance(n.id) or not container.can_hold(n.type)):
		return
	var before := capture()
	_wrap_nodes(container, nodes)
	commit_structure(action, before)
	set_selection([container.id])


## Live part of _wrap_selection(): adds `container` in front of the frontmost
## of `nodes` and moves them into it.
func _wrap_nodes(container: DesignNode, nodes: Array) -> void:
	var tree := document.get_tree_order()
	nodes.sort_custom(func(a, b): return tree.find(a.id) < tree.find(b.id))
	var front: DesignNode = nodes[nodes.size() - 1]
	if container.name == "":
		container.name = document.next_name(container.type)
	container.parent_id = front.parent_id
	if container.fits_children():
		container.position = get_selection_bounds(false).position
		container.size = get_selection_bounds(false).size
	var front_subtree := [front.id] + document.get_descendant_ids(front.id)
	var anchor: String = front_subtree[front_subtree.size() - 1]
	document.add_node(container, document.index_of(anchor) + 1)
	for node in nodes:
		document.set_node_props(node.id, {"parent_id": container.id})
	_normalize_order()
	_remove_empty_groups()


## Ctrl+Shift+G: removes the selected groups and frames, keeping their
## children in their place.
func ungroup_selected() -> void:
	var containers := get_selected_nodes().filter(func(n): return n.is_container() and not n.is_instance() and not document.is_inside_instance(n.id))
	if containers.is_empty():
		return
	var before := capture()
	var released := []
	for container in containers:
		for child in document.get_children(container.id):
			document.set_node_props(child.id, {"parent_id": container.parent_id})
			released.append(child.id)
		document.remove_node(container.id)
	_normalize_order()
	commit_structure("Ungroup", before)
	var keep := selection.filter(func(id): return document.has_node_id(id))
	set_selection(keep + released)


# --- Boolean groups and flattening ------------------------------------------

## Combines the selection into a boolean group with `op`, or changes the
## operation of a selected boolean group. Union and intersect take the paint
## of the frontmost layer, subtract and exclude that of the backmost, as
## design tools do.
func boolean_selected(op: String) -> void:
	if not PathBoolean.OPS.has(op):
		return
	var nodes := get_selected_nodes().filter(func(n): return not document.is_effectively_locked(n))
	if nodes.size() == 1 and nodes[0].is_boolean():
		var node: DesignNode = nodes[0]
		if node.boolean_op == op:
			return
		var props := {"boolean_op": op}
		if node.name == PathBoolean.op_label(node.boolean_op):
			props["name"] = PathBoolean.op_label(op)
		set_props([node.id], props, "Change boolean operation")
		return
	if nodes.size() < 2:
		return
	var tree := document.get_tree_order()
	nodes.sort_custom(func(a, b): return tree.find(a.id) < tree.find(b.id))
	var source: DesignNode = nodes[0] if op in [PathBoolean.OP_SUBTRACT, PathBoolean.OP_EXCLUDE] else nodes[nodes.size() - 1]
	source = _paint_source(source)
	var boolean := DesignNode.create_boolean(op)
	boolean.name = PathBoolean.op_label(op)
	_copy_paint(source, boolean)
	_wrap_selection(boolean, PathBoolean.op_label(op) + " selection")


## Can the selection be combined (or, for one boolean group, re-combined)?
func can_boolean() -> bool:
	var nodes := get_selected_nodes()
	return nodes.size() >= 2 or (nodes.size() == 1 and nodes[0].is_boolean())


## The selected boolean group's operation, or "".
func selected_boolean_op() -> String:
	var nodes := get_selected_nodes()
	return nodes[0].boolean_op if nodes.size() == 1 and nodes[0].is_boolean() else ""


## Ctrl+E: turns the selection into one vector layer. One shape keeps its
## rotation; a boolean group becomes its result, a group the union of its
## contents and text its glyph outlines. Several layers are merged into one
## vector in place of the frontmost, with its paint.
func flatten_selected() -> void:
	var nodes := get_selected_nodes().filter(func(n): return not document.is_effectively_locked(n))
	# Layers inside an instance follow their main component.
	if nodes.is_empty() or nodes.any(func(n): return document.is_inside_instance(n.id) or n.is_instance() or n.is_component()):
		return
	var tree := document.get_tree_order()
	nodes.sort_custom(func(a, b): return tree.find(a.id) < tree.find(b.id))
	var target: DesignNode = nodes[nodes.size() - 1]
	if nodes.size() == 1 and target.is_vector() and not target.has_subpaths():
		return
	var props := _vector_props_for(target, nodes)
	if props.is_empty():
		return
	var before := capture()
	exit_path_edit()
	var child_map := document.get_child_map()
	var remove := []
	for node in nodes:
		var ids: Array = document.get_descendant_ids(node.id, child_map)
		if node != target:
			ids = [node.id] + ids
		for each in ids:
			if not remove.has(each):
				remove.append(each)
	for id in remove:
		document.remove_node(id)
	document.set_node_props(target.id, props)
	_remove_empty_groups()
	_normalize_order()
	commit_structure("Flatten", before)
	set_selection([target.id])


## Properties that turn `target` into a vector layer holding the outlines of
## `nodes` (target included), or {} when they have no outline.
func _vector_props_for(target: DesignNode, nodes: Array) -> Dictionary:
	var props := {}
	if nodes.size() == 1 and target.has_own_rotation() and not target.is_container():
		# One shape keeps its own rotation and flips around its box.
		var local := ShapePaths.local_paths(target)
		if local.is_empty():
			return {}
		props = target.keep_frame(DesignNode.path_set_props(local), target.get_rect())
	else:
		var sets := []
		for node in nodes:
			var paths := document.get_paths(node)
			if not paths.is_empty():
				sets.append(paths)
		if sets.is_empty():
			return {}
		var paths: Array = sets[0]
		if sets.size() > 1:
			var all_closed := sets.all(func(one): return one.all(func(sp): return sp["closed"]))
			if all_closed:
				paths = PathBoolean.combine(sets, PathBoolean.OP_UNION)["paths"]
			else:
				paths = []
				for one in sets:
					paths.append_array(one)
		if paths.is_empty():
			return {}
		props = DesignNode.path_set_props(paths)
		props.merge({"rotation": 0.0, "flip_x": false, "flip_y": false}, true)
	props["type"] = DesignNode.TYPE_VECTOR
	var paint := DesignNode.new()
	_copy_paint(_paint_source(target), paint)
	var paint_dict := paint.to_dict()
	for key in ["fills", "strokes", "stroke_width", "stroke_align"]:
		props[key] = paint_dict[key]
	if target.is_container():
		props["name"] = document.next_name(DesignNode.TYPE_VECTOR) if not target.is_boolean() else target.name
	return props


## The layer whose paint stands for `node`: itself, or for a group its
## frontmost visible descendant that is not a plain group.
func _paint_source(node: DesignNode) -> DesignNode:
	var guard := 0
	while node.is_group() and guard < 1000:
		var kids := document.get_children(node.id).filter(func(n): return n.visible)
		if kids.is_empty():
			break
		node = kids[kids.size() - 1]
		guard += 1
	return node


static func _copy_paint(from: DesignNode, to: DesignNode) -> void:
	to.fills = from.fills.duplicate(true) if from.type != DesignNode.TYPE_LINE else []
	if from.type == DesignNode.TYPE_GROUP:
		to.fills = [Paint.solid(DesignNode.DEFAULT_FILL)]
	to.strokes = from.strokes.duplicate(true)
	to.stroke_width = from.stroke_width
	to.stroke_align = from.stroke_align


## Moves `ids` (with their children) into `parent_id` ("" for the page). With
## an `anchor_id` sibling they go just in front of it (above) or behind it;
## without one they go to the front (above) or back of the container.
func move_layers(ids: Array, parent_id: String, anchor_id := "", above := true, action := "Move layers") -> void:
	var before := capture()
	var roots := move_layers_live(ids, parent_id, anchor_id, above)
	if roots.is_empty():
		return
	commit_structure(action, before)
	set_selection(roots)


## Does what move_layers() does without recording it, and returns the layers
## that moved (for live drags, which record the whole drag at the end).
func move_layers_live(ids: Array, parent_id: String, anchor_id := "", above := true) -> Array:
	var parent: DesignNode = null
	if parent_id != "":
		parent = document.get_node_by_id(parent_id)
		if parent == null or not parent.is_container() or parent.is_instance() or document.is_inside_instance(parent_id):
			return []
	var roots := ids.filter(func(id):
		return document.has_node_id(id) and id != parent_id and id != anchor_id \
			and (parent == null or parent.can_hold(document.get_node_by_id(id).type)) \
			and not document.is_inside_instance(id) and not _nests_in_own_component(id, parent_id) \
			and not document.is_ancestor_of(id, parent_id) \
			and not document.get_ancestors(id).any(func(a): return ids.has(a.id)))
	if roots.is_empty():
		return []
	var tree := document.get_tree_order()
	roots.sort_custom(func(a, b): return tree.find(a) < tree.find(b))
	var block := []
	for id in roots:
		block.append(id)
		block.append_array(document.get_descendant_ids(id))
	var rest := tree.filter(func(id): return not block.has(id))
	var insert_at := rest.size()
	if anchor_id != "" and document.has_node_id(anchor_id):
		var anchor_block := [anchor_id] + document.get_descendant_ids(anchor_id)
		insert_at = rest.find(anchor_block[anchor_block.size() - 1]) + 1 if above else rest.find(anchor_id)
	elif parent_id != "":
		var parent_block := [parent_id] + document.get_descendant_ids(parent_id).filter(func(id): return not block.has(id))
		insert_at = rest.find(parent_block[parent_block.size() - 1]) + 1 if above else rest.find(parent_id) + 1
	elif not above:
		insert_at = 0
	for id in roots:
		if document.get_node_by_id(id).parent_id != parent_id:
			document.set_node_props(id, {"parent_id": parent_id})
	document.set_order(rest.slice(0, insert_at) + block + rest.slice(insert_at))
	_normalize_order()
	_remove_empty_groups()
	return roots


## Live: puts `ids` into auto layout frame `frame_id` at position `index` of
## its flow (counted among the in-flow children that are not being moved).
func move_into_flow_live(ids: Array, frame_id: String, index: int) -> void:
	var frame := document.get_node_by_id(frame_id)
	if frame == null:
		return
	var others := document.get_flow_children(frame).filter(func(n): return not ids.has(n.id))
	if others.is_empty():
		move_layers_live(ids, frame_id, "", true)
	elif index >= others.size():
		move_layers_live(ids, frame_id, others[others.size() - 1].id, true)
	else:
		move_layers_live(ids, frame_id, others[maxi(index, 0)].id, false)


## Where in an auto layout frame's flow a layer dropped at `point` goes: the
## index among the in-flow children not in `exclude`.
func flow_index_at(frame: DesignNode, point: Vector2, exclude: Dictionary = {}) -> int:
	var others := document.get_flow_children(frame).filter(func(n): return not exclude.has(n.id))
	var a := 0 if frame.is_horizontal_layout() else 1
	var c := 1 - a
	for i in others.size():
		var b: Rect2 = others[i].get_bounds()
		if frame.layout_wrap:
			# Rows (or columns) first, then the place within the row.
			if point[c] < b.position[c]:
				return i
			if point[c] <= b.end[c] and point[a] < b.get_center()[a]:
				return i
		elif point[a] < b.get_center()[a]:
			return i
	return others.size()


# --- Auto layout and constraints --------------------------------------------

## Shift+A: turns on auto layout for a selected frame that has none, or wraps
## the selection in a new auto layout frame. Children are put in flow order
## by where they sit.
func add_auto_layout() -> void:
	var nodes := get_selected_nodes().filter(func(n): return not document.is_effectively_locked(n))
	if nodes.is_empty() or nodes.any(func(n): return n.is_section()):
		return
	var before := capture()
	var frame: DesignNode
	if nodes.size() == 1 and nodes[0].is_frame() and not nodes[0].has_auto_layout():
		frame = nodes[0]
		var kids := document.get_children(frame.id).filter(func(n): return n.visible)
		var props := AutoLayout.guess_props(kids, frame.get_rect())
		if kids.is_empty():
			props.erase("layout_sizing_h")
			props.erase("layout_sizing_v")
		_sort_flow(frame.id, AutoLayout.sort_along(kids, props["layout_mode"] == DesignNode.LAYOUT_HORIZONTAL))
		document.set_node_props(frame.id, props)
	else:
		var props := AutoLayout.guess_props(nodes)
		frame = DesignNode.create(DesignNode.TYPE_FRAME)
		var bounds := get_selection_bounds(false)
		frame.position = bounds.position
		frame.size = bounds.size
		frame.apply_dict(props, false)
		# Sorted before wrapping, since the new layout moves them.
		var sorted := AutoLayout.sort_along(nodes, frame.is_horizontal_layout())
		_wrap_nodes(frame, nodes)
		_sort_flow(frame.id, sorted)
	commit_structure("Add auto layout", before)
	set_selection([frame.id])


## Alt+Shift+A: turns auto layout off for the selected frames. Their children
## stay where they are.
func remove_auto_layout() -> void:
	var frames := get_selected_nodes().filter(func(n): return n.has_auto_layout())
	if frames.is_empty():
		return
	var before := capture()
	for frame in frames:
		for kid in document.get_children(frame.id):
			var props := {"layout_absolute": false}
			for key in ["layout_sizing_h", "layout_sizing_v"]:
				if kid.get(key) == DesignNode.SIZING_FILL:
					props[key] = DesignNode.SIZING_FIXED
			document.set_node_props(kid.id, props)
		document.set_node_props(frame.id, {"layout_mode": DesignNode.LAYOUT_NONE,
			"layout_sizing_h": DesignNode.SIZING_FIXED, "layout_sizing_v": DesignNode.SIZING_FIXED})
	commit_structure("Remove auto layout", before)


## Puts a frame's children (`sorted_nodes`, as sorted by where they sat) in
## that order, so turning on auto layout keeps them in the order they read.
func _sort_flow(frame_id: String, sorted_nodes: Array) -> void:
	if sorted_nodes.size() < 2:
		return
	var sorted := sorted_nodes.map(func(n): return n.id)
	var order := document.get_order().filter(func(id): return not sorted.has(id))
	var at := order.find(frame_id) + 1
	document.set_order(order.slice(0, at) + sorted + order.slice(at))
	_normalize_order()


## Sets auto layout properties on the selected auto layout frames (or, with
## `ids`, on those layers) as one undo step, including everything the new
## layout moves.
func set_layout_props(props: Dictionary, action: String, ids: Array = []) -> void:
	if ids.is_empty():
		ids = get_selected_nodes().filter(func(n): return n.has_auto_layout() and not n.locked).map(func(n): return n.id)
	if ids.is_empty():
		return
	var before := capture()
	for id in ids:
		document.set_node_props(id, props)
	commit_structure(action, before)


## Sets how the selected layers size themselves on one axis: fixed, hug
## (auto layout frames and text) or fill (children of auto layout frames).
## For text this sets its resize mode, which is what hugging means there.
func set_sizing(horizontal: bool, mode: String) -> void:
	var nodes := get_selected_nodes().filter(func(n): return not n.locked)
	if nodes.is_empty():
		return
	var before := capture()
	var key := "layout_sizing_h" if horizontal else "layout_sizing_v"
	for node in nodes:
		if not sizing_options(node, horizontal).has(mode):
			continue
		var props := {key: mode}
		if node.type == DesignNode.TYPE_TEXT:
			props.merge(_text_sizing_props(node, horizontal, mode), true)
		document.set_node_props(node.id, props)
	commit_structure("Change resizing", before)


static func _text_sizing_props(node: DesignNode, horizontal: bool, mode: String) -> Dictionary:
	var resize := node.text_resize
	if horizontal:
		if mode == DesignNode.SIZING_HUG:
			resize = DesignNode.RESIZE_AUTO_WIDTH
		elif resize == DesignNode.RESIZE_AUTO_WIDTH:
			resize = DesignNode.RESIZE_AUTO_HEIGHT
	else:
		if mode == DesignNode.SIZING_HUG:
			if resize == DesignNode.RESIZE_FIXED:
				resize = DesignNode.RESIZE_AUTO_HEIGHT
		else:
			resize = DesignNode.RESIZE_FIXED
	return {"text_resize": resize}


## Sizing choices the design panel offers for a layer on one axis.
func sizing_options(node: DesignNode, horizontal: bool) -> Array:
	var out := [DesignNode.SIZING_FIXED]
	if node.has_auto_layout() or node.type == DesignNode.TYPE_TEXT:
		out.append(DesignNode.SIZING_HUG)
	if document.is_in_flow(node) and DesignDocument.can_fill(node):
		out.append(DesignNode.SIZING_FILL)
	return out


## True when the layer can have a min and max size: auto layout frames and
## the layers auto layout places.
func can_limit_size(node: DesignNode) -> bool:
	return not node.is_transformed() and (node.has_auto_layout() or document.is_in_flow(node))


## Selected layers that can take a min or max size.
func get_limitable_nodes() -> Array:
	return get_selected_nodes().filter(func(n): return not n.locked and can_limit_size(n))


## Sets one size limit ("min_width", "max_width", "min_height" or
## "max_height") on the selected layers that can have one, as one undo step.
## A value below zero removes it. Without `value` each layer starts from its
## current size, as adding a limit from the resizing menu does.
func set_size_limit(key: String, value := NAN) -> void:
	var nodes := get_limitable_nodes()
	if nodes.is_empty():
		return
	var before := capture()
	var horizontal := key.ends_with("width")
	for node in nodes:
		var v := value
		if is_nan(v):
			v = roundf(node.get_bounds().size.x if horizontal else node.get_bounds().size.y)
		elif v < 0.0:
			v = DesignNode.NO_LIMIT
		document.set_node_props(node.id, {key: v})
	var removing := not is_nan(value) and value < 0.0
	commit_structure(("Remove " if removing else "Set ") + key.replace("_", " "), before)


## Removes the min and max size along one axis from the selected layers.
func clear_size_limits(horizontal: bool) -> void:
	var nodes := get_selected_nodes().filter(func(n): return not n.locked)
	if nodes.is_empty():
		return
	var before := capture()
	var keys := ["min_width", "max_width"] if horizontal else ["min_height", "max_height"]
	for node in nodes:
		document.set_node_props(node.id, {keys[0]: DesignNode.NO_LIMIT, keys[1]: DesignNode.NO_LIMIT})
	commit_structure("Remove min and max " + ("width" if horizontal else "height"), before)


## Sets one constraint (horizontal or vertical) on the selected layers.
func set_constraint(horizontal: bool, value: String) -> void:
	var ids := get_editable_ids()
	if ids.is_empty():
		return
	set_props(ids, {"constraint_h" if horizontal else "constraint_v": value}, "Change constraints")


## Takes the selected children of auto layout frames out of the flow (or
## puts them back).
func set_absolute(on: bool) -> void:
	var ids := get_selected_nodes().filter(func(n):
		var parent := document.get_parent(n)
		return not n.locked and parent != null and parent.has_auto_layout()).map(func(n): return n.id)
	if ids.is_empty():
		return
	set_layout_props({"layout_absolute": on}, "Absolute position" if on else "Auto layout position", ids)


## Arrow keys on children of an auto layout frame move them one place along
## the flow instead of nudging them. Returns false when the selection is not
## made of such children.
func reorder_in_flow(delta: Vector2) -> bool:
	var nodes := get_selected_nodes()
	if nodes.is_empty() or not nodes.all(func(n): return document.is_in_flow(n) and n.parent_id == nodes[0].parent_id):
		return false
	var frame := document.get_parent(nodes[0])
	var along := delta.x if frame.is_horizontal_layout() else delta.y
	if is_zero_approx(along):
		return true
	var flow := document.get_flow_children(frame)
	var ids := nodes.map(func(n): return n.id)
	var first := flow.find(nodes.reduce(func(m, n): return n if flow.find(n) < flow.find(m) else m, nodes[0]))
	var others := flow.filter(func(n): return not ids.has(n.id))
	var index := clampi(first + (1 if along > 0.0 else -1), 0, others.size())
	var before := capture()
	move_into_flow_live(ids, frame.id, index)
	commit_structure("Reorder", before)
	set_selection(ids)
	return true


## Aligns the editable selection to its own bounding box.
## mode: left, hcenter, right, top, vcenter, bottom.
func align_selection(mode: String) -> void:
	var ids := get_editable_ids()
	if ids.size() < 2:
		return
	var bounds := get_selection_bounds()
	var before := snapshot_subtrees(ids)
	var root_after := {}
	for id in ids:
		var d: Dictionary = before[id]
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
		root_after[id] = {"x": roundf(float(d["x"]) + shift.x), "y": roundf(float(d["y"]) + shift.y)}
	# Frames and groups carry their children.
	commit_props("Align " + mode, before, transform_subtrees(before, root_after))


# --- Export settings --------------------------------------------------------

## Replaces the export settings of several layers as one undo step.
func set_export_settings(ids: Array, settings: Array, action := "Change export settings") -> void:
	set_props(ids, {"exports": DesignExporter.normalize_settings(settings)}, action)


## Replaces the active page's export settings as one undo step.
func set_page_export_settings(settings: Array, action := "Change export settings") -> void:
	var before := document.export_settings.duplicate(true)
	var after := DesignExporter.normalize_settings(settings)
	if before == after:
		return
	undo_redo.create_action(action)
	undo_redo.add_do_method(on_page(document.set_export_settings.bind(after)))
	undo_redo.add_undo_method(on_page(document.set_export_settings.bind(before)))
	undo_redo.commit_action()


## What the Export section exports: each selected layer, or the page when
## nothing is selected. Each target uses its own export settings.
func get_export_targets() -> Array:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return [DesignExporter.page_target(document)]
	return nodes.map(func(n): return DesignExporter.layer_target(document, n))


## Everything on the active page that has export settings (for the Export
## window): the page first, then layers front to back like the layers panel.
func get_all_export_targets() -> Array:
	var out := []
	if not document.export_settings.is_empty():
		out.append(DesignExporter.page_target(document))
	for i in range(document.nodes.size() - 1, -1, -1):
		var node := document.nodes[i]
		if not node.export_settings.is_empty():
			out.append(DesignExporter.layer_target(document, node))
	return out


# --- Layer order ------------------------------------------------------------

func set_order(new_order: Array, action := "Reorder layers") -> void:
	var old_order := document.get_order()
	if old_order == new_order:
		return
	undo_redo.create_action(action)
	undo_redo.add_do_method(on_page(document.set_order.bind(new_order)))
	undo_redo.add_undo_method(on_page(document.set_order.bind(old_order)))
	undo_redo.commit_action()


## Reorders each container's children with `fn` (sibling ids back to front ->
## new order) and keeps the list depth-first.
func _reorder_siblings(fn: Callable, action: String) -> void:
	var child_map := document.get_child_map()
	var sorted := {}
	for parent_id in child_map:
		sorted[parent_id] = fn.call(child_map[parent_id].map(func(n): return n.id))
	var order := []
	_flatten(sorted, "", order)
	set_order(order, action)


static func _flatten(sorted: Dictionary, parent_id: String, out: Array) -> void:
	for id in sorted.get(parent_id, []):
		out.append(id)
		_flatten(sorted, id, out)


func bring_forward() -> void:
	_reorder_siblings(func(order: Array) -> Array:
		for i in range(order.size() - 2, -1, -1):
			if selection.has(order[i]) and not selection.has(order[i + 1]):
				var tmp = order[i]
				order[i] = order[i + 1]
				order[i + 1] = tmp
		return order, "Bring forward")


func send_backward() -> void:
	_reorder_siblings(func(order: Array) -> Array:
		for i in range(1, order.size()):
			if selection.has(order[i]) and not selection.has(order[i - 1]):
				var tmp = order[i]
				order[i] = order[i - 1]
				order[i - 1] = tmp
		return order, "Send backward")


func bring_to_front() -> void:
	_reorder_siblings(func(order: Array) -> Array:
		return order.filter(func(id): return not selection.has(id)) + order.filter(func(id): return selection.has(id)), "Bring to front")


func send_to_back() -> void:
	_reorder_siblings(func(order: Array) -> Array:
		return order.filter(func(id): return selection.has(id)) + order.filter(func(id): return not selection.has(id)), "Send to back")


# --- Clipboard --------------------------------------------------------------

## The system clipboard's text. Without a system clipboard (headless runs)
## an internal one stands in, so every clipboard command still works.
func get_clipboard_text() -> String:
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return DisplayServer.clipboard_get()
	return _text_clipboard


func set_clipboard_text(text: String) -> void:
	_text_clipboard = text
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(text)


func copy_selected() -> bool:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return false
	var data := []
	var child_map := document.get_child_map()
	for node in nodes:
		for id in [node.id] + document.get_descendant_ids(node.id, child_map):
			data.append(document.get_node_by_id(id).to_dict())
	var image_data := document.encode_images(DesignDocument.used_image_hashes(data.map(func(d): return DesignNode.from_dict(d)).filter(func(n): return n != null)))
	_clipboard = JSON.stringify({"format": CLIPBOARD_FORMAT, "nodes": data, "images": image_data})
	_png_clipboard = null
	set_clipboard_text(_clipboard)
	return true


func cut_selected() -> void:
	if copy_selected():
		delete_nodes(selection.duplicate(), "Cut")


## Layers copied in the editor: {"nodes": [...], "images": {...}}, or {}.
## The system clipboard wins; without layers there, the last layers copied
## in this tab are used.
func _clipboard_layers() -> Dictionary:
	var text := get_clipboard_text()
	var parsed: Variant = JSON.parse_string(text) if text.contains(CLIPBOARD_FORMAT) else null
	if not (parsed is Dictionary and str(parsed.get("format", "")) == CLIPBOARD_FORMAT):
		parsed = JSON.parse_string(_clipboard) if _clipboard != "" else null
	if not (parsed is Dictionary) or not (parsed.get("nodes") is Array):
		return {}
	return parsed


## Pastes at the copied position with fresh ids: into the selected frame if
## one frame is selected, otherwise into the layers' original container if it
## still exists, otherwise onto the page. Pasted layers go to the front.
func paste() -> void:
	var before := capture()
	var roots := _paste_layers({})
	if roots.is_empty():
		return
	_normalize_order()
	commit_structure("Paste", before)
	set_selection(roots)


## Adds a copy of the clipboard's layers and returns the ids of its top
## layers (nothing is recorded for undo: callers wrap this in capture() and
## commit_structure()). `place` may hold "parent" (the container to paste
## into, "" for the page), "index" (where in the layer list), and "at" (a
## point for the top-left corner of the pasted layers) or "center".
func _paste_layers(place: Dictionary) -> Array:
	var parsed := _clipboard_layers()
	if parsed.is_empty():
		return []
	if parsed.get("images") is Dictionary:
		document.add_encoded_images(parsed["images"])
	var items: Array = parsed["nodes"].filter(func(item): return item is Dictionary and DesignNode.from_dict(item) != null)
	if items.is_empty():
		return []
	var target := ""
	var selected := get_selected_nodes()
	if place.is_empty() and selected.size() == 1 and (selected[0].is_frame() or selected[0].is_section()) and not selected[0].is_instance() and not document.is_inside_instance(selected[0].id):
		target = selected[0].id
	var ids := {}
	for item in items:
		ids[str(item.get("id", ""))] = true
	var roots := []
	# Copies remember their original container; resolve it per root.
	var copies := _copy_dicts(items, "", Vector2.ZERO)
	_keep_cut_component_ids(copies)
	var forced_parent: Variant = str(place.get("parent", "")) if place.has("parent") else null
	for i in copies.size():
		var node: DesignNode = copies[i]
		var original_parent := str(items[i].get("parent_id", ""))
		if not ids.has(original_parent):
			if forced_parent != null:
				var holder := document.get_node_by_id(forced_parent)
				node.parent_id = forced_parent if holder != null and holder.can_hold(node.type) else ""
			else:
				var parent := document.get_node_by_id(original_parent)
				var usable := parent != null and parent.can_hold(node.type) and not parent.is_instance() and not document.is_inside_instance(original_parent)
				var target_ok := target != "" and document.get_node_by_id(target).can_hold(node.type)
				node.parent_id = target if target_ok else (original_parent if usable else "")
			roots.append(node)
	if place.has("at") or place.has("center"):
		var bounds := Rect2()
		for k in roots.size():
			bounds = roots[k].get_bounds() if k == 0 else bounds.merge(roots[k].get_bounds())
		var delta: Vector2 = place["at"] - bounds.position if place.has("at") else place["center"] - bounds.get_center()
		delta = delta.round()
		for node in copies:
			node.position += delta
	link_component_copies(copies)
	document.begin_batch()
	var index := int(place.get("index", -1))
	for node in copies:
		document.add_node(node, index)
		if index >= 0:
			index += 1
	document.end_batch()
	return roots.map(func(n): return n.id)


## Pastes whatever the clipboard holds, the way the Paste command does:
## layers copied in the editor, an image, SVG markup (as editable layers) or
## plain text (as a new text layer), centred on `center` when it comes from
## outside the editor.
func paste_from_clipboard(center: Vector2) -> void:
	var text := get_clipboard_text()
	if text.contains(CLIPBOARD_FORMAT):
		paste()
	elif _png_clipboard != null and text == _png_marker and not _system_has_image():
		_paste_png(center)
	elif paste_clipboard_image(center):
		pass
	elif SvgImporter.looks_like_svg(text):
		import_svg(text, center, "SVG", "Paste")
	elif text.strip_edges() != "":
		paste_text_layer(text, center)
	else:
		paste()


func _system_has_image() -> bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD) and DisplayServer.clipboard_has_image()


func _paste_png(center: Vector2) -> void:
	var key := document.add_image_data(_png_clipboard)
	if key != "":
		place_images([{"hash": key, "name": ""}], center, "Paste")


## Plain text pasted onto the canvas becomes an auto width text layer
## centred on `center` (or into the selected frame, like other pastes).
func paste_text_layer(text: String, center: Vector2) -> String:
	text = text.replace("\r\n", "\n").replace("\r", "\n")
	if text.length() > 100000:
		text = text.left(100000)
	var node := DesignNode.create(DesignNode.TYPE_TEXT)
	node.apply_dict({"text": text, "font_size": 12.0, "text_resize": DesignNode.RESIZE_AUTO_WIDTH}, false)
	node.fit_text()
	node.position = (center - node.size * 0.5).round()
	var selected := get_selected_nodes()
	if selected.size() == 1 and selected[0].is_frame() and not selected[0].is_instance() and not document.is_inside_instance(selected[0].id):
		node.parent_id = selected[0].id
	var before := capture()
	document.add_node(node)
	_normalize_order()
	commit_structure("Paste", before)
	set_selection([node.id])
	return node.id


## Paste over selection (Ctrl+Shift+V): the copied layers go next to the
## selected layer, in front of it in the same container, with their top-left
## corner on the selection's. With nothing selected it is a normal paste.
func paste_over_selection(center: Vector2) -> void:
	var selected := get_selected_nodes()
	if selected.is_empty() or not text_has_layers():
		paste_from_clipboard(center)
		return
	var top: DesignNode = selected[-1]
	var child_map := document.get_child_map()
	var after_index := document.index_of(top.id) + document.get_descendant_ids(top.id, child_map).size() + 1
	var parent_id := top.parent_id
	if document.is_inside_instance(top.id):
		parent_id = ""
		after_index = -1
	var before := capture()
	var roots := _paste_layers({"parent": parent_id, "index": after_index, "at": get_selection_bounds(false).position})
	if roots.is_empty():
		return
	_normalize_order()
	commit_structure("Paste over selection", before)
	set_selection(roots)


## Paste to replace (Ctrl+Shift+R): each selected layer is swapped for a copy
## of the clipboard's layers, centred where it was, in the same container
## and place in the layer order, taking over its constraints.
func paste_to_replace() -> void:
	var targets := get_selected_nodes().filter(func(n): return not document.is_inside_instance(n.id))
	if targets.is_empty() or not text_has_layers():
		return
	var before := capture()
	var all_roots := []
	for target in targets:
		var roots := _paste_layers({"parent": target.parent_id, "index": document.index_of(target.id), "center": target.get_bounds().get_center()})
		for id in roots:
			var node := document.get_node_by_id(id)
			if node != null:
				document.set_node_props(id, {"constraint_h": target.constraint_h, "constraint_v": target.constraint_v})
		all_roots.append_array(roots)
	var child_map := document.get_child_map()
	var doomed := []
	for target in targets:
		if document.has_node_id(target.id):
			doomed.append_array([target.id] + document.get_descendant_ids(target.id, child_map))
	for id in doomed:
		if document.has_node_id(id):
			document.remove_node(id)
	_remove_empty_groups()
	_normalize_order()
	commit_structure("Paste to replace", before)
	set_selection(all_roots.filter(func(id): return document.has_node_id(id)))


## True when the clipboard holds layers copied in the editor.
func text_has_layers() -> bool:
	return not _clipboard_layers().is_empty()


# --- Copy as ----------------------------------------------------------------

## What Copy as SVG and Copy as PNG write: the selected layer, or several
## layers together over their combined bounds.
func selection_export_target() -> Dictionary:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return {}
	if nodes.size() == 1:
		return DesignExporter.layer_target(document, nodes[0])
	var child_map := document.get_child_map()
	return {
		"id": "",
		"document": document,
		"name": "Selection",
		"roots": nodes,
		"child_map": child_map,
		"bounds": DesignExporter.content_bounds(nodes, child_map),
		"background": Color(0, 0, 0, 0),
		"settings": [],
	}


## Copy as SVG: the selection as SVG markup, on the clipboard as text.
func copy_as_svg() -> bool:
	var target := selection_export_target()
	if target.is_empty() or not target["bounds"].has_area():
		return false
	set_clipboard_text(DesignExporter.to_svg(target, 1.0))
	_png_clipboard = null
	return true


## Copy as PNG (Ctrl+Shift+C): the selection rendered at 2x. Godot cannot
## put images on the system clipboard itself, so SystemClipboard hands the
## PNG to the platform's clipboard tool; pasting in the editor uses the
## image kept here either way.
func copy_as_png() -> bool:
	var target := selection_export_target()
	if target.is_empty() or not target["bounds"].has_area():
		return false
	var img := DesignExporter.render_image(target, PNG_COPY_SCALE)
	if img == null:
		return false
	_png_clipboard = img
	if not SystemClipboard.set_png(img.save_png_to_buffer()):
		# Nothing else to paste: clear text so Paste picks the image.
		set_clipboard_text("")
	_png_marker = get_clipboard_text()
	return true


## Copy as text: the characters of the selected text layers (and text
## layers inside selected frames and groups), one layer per line.
func copy_as_text() -> bool:
	var parts := PackedStringArray()
	var child_map := document.get_child_map()
	for node in get_selected_nodes():
		for id in [node.id] + document.get_descendant_ids(node.id, child_map):
			var n := document.get_node_by_id(id)
			if n.type == DesignNode.TYPE_TEXT and n.visible:
				parts.append(n.text)
	if parts.is_empty():
		return false
	set_clipboard_text("\n".join(parts))
	_png_clipboard = null
	return true


## Copy as code ▸ CSS: a CSS block per selected layer.
func copy_as_css() -> bool:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return false
	var blocks := PackedStringArray()
	for node in nodes:
		blocks.append(CssSnippet.for_node(document, node))
	set_clipboard_text("\n\n".join(blocks))
	_png_clipboard = null
	return true


func can_copy_as_text() -> bool:
	var child_map := document.get_child_map()
	for node in get_selected_nodes():
		for id in [node.id] + document.get_descendant_ids(node.id, child_map):
			if document.get_node_by_id(id).type == DesignNode.TYPE_TEXT:
				return true
	return false


## Copy properties (Ctrl+Alt+C): the look of the first selected layer.
func copy_properties() -> bool:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return false
	var d: Dictionary = nodes[-1].to_dict()
	var props := {}
	for key in COPIED_PROPERTIES + TEXT_PROPERTIES:
		if d.has(key):
			props[key] = d[key] if not (d[key] is Array or d[key] is Dictionary) else d[key].duplicate(true)
	props["_type"] = nodes[-1].type
	_properties_clipboard = props
	return true


func has_copied_properties() -> bool:
	return not _properties_clipboard.is_empty()


## Paste properties (Ctrl+Alt+V): applies the copied look to every selected
## layer, as far as each layer type has those properties.
func paste_properties() -> void:
	if _properties_clipboard.is_empty():
		return
	var ids := get_selected_nodes().map(func(n): return n.id)
	var before := snapshot(ids)
	var after := {}
	for id in before:
		var node := document.get_node_by_id(id)
		var d: Dictionary = before[id].duplicate(true)
		for key in COPIED_PROPERTIES:
			if not _properties_clipboard.has(key):
				continue
			if key == "fills" and node.type == DesignNode.TYPE_LINE:
				continue
			if key == "corner_radius" and not node.type in [DesignNode.TYPE_RECT, DesignNode.TYPE_FRAME, DesignNode.TYPE_POLYGON, DesignNode.TYPE_STAR]:
				continue
			if key == "blend_mode" and node.is_container() != DesignNode.is_container_type(_properties_clipboard["_type"]):
				continue
			d[key] = _properties_clipboard[key].duplicate(true) if (_properties_clipboard[key] is Array or _properties_clipboard[key] is Dictionary) else _properties_clipboard[key]
		if node.type == DesignNode.TYPE_TEXT and _properties_clipboard["_type"] == DesignNode.TYPE_TEXT:
			for key in TEXT_PROPERTIES:
				if _properties_clipboard.has(key):
					d[key] = _properties_clipboard[key]
			d["styles"] = []
		after[id] = d
	commit_props("Paste properties", before, after)


# --- Images -----------------------------------------------------------------

## Reads an image file into the document's image store. Returns the entry
## used by the image tool, or an empty dictionary if the file is not an image.
func import_image_file(path: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return {}
	var key := document.add_image(bytes)
	if key == "":
		return {}
	return {"hash": key, "name": path.get_file().get_basename()}


## Arms the image tool with images to place one click at a time.
func begin_place_images(entries: Array) -> void:
	if entries.is_empty():
		return
	set_tool(Tool.IMAGE)
	pending_images = entries.duplicate()
	tool_changed.emit(tool)


## A rectangle filled with the image at its natural size, centred on `center`.
func make_image_node(entry: Dictionary, center: Vector2) -> DesignNode:
	var node := DesignNode.create(DesignNode.TYPE_RECT)
	var key: String = entry["hash"]
	var label := str(entry.get("name", ""))
	node.name = label if label != "" else document.next_name(DesignNode.TYPE_RECT, "Image")
	node.size = document.get_image_size(key).max(Vector2.ONE)
	node.position = (center - node.size * 0.5).round()
	node.fills = [Paint.image(key)]
	return node


## Places images side by side at their natural size, centred as a row on
## `center`, as one undo step. Used for drag and drop and paste.
func place_images(entries: Array, center: Vector2, action := "Place image") -> void:
	var gap := 20.0
	var total := -gap
	for entry in entries:
		total += document.get_image_size(entry["hash"]).x + gap
	var x := center.x - total * 0.5
	var new_nodes := []
	for entry in entries:
		var w := document.get_image_size(entry["hash"]).x
		new_nodes.append(make_image_node(entry, Vector2(x + w * 0.5, center.y)))
		x += w + gap
	add_new_nodes(new_nodes, action)


## Gives layers an image fill: a layer that has an image fill gets the new
## image in it, any other layer's fills are replaced by the image (keeping
## the top fill's opacity).
func set_image_fill(ids: Array, key: String, action := "Set image fill") -> void:
	var before := snapshot(ids)
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var node := DesignNode.from_dict(d)
		if not node.can_hold_image_paint():
			continue
		var i := node.image_paint_index()
		var stack: Array = node.fills.duplicate(true)
		if i >= 0:
			stack[i]["image"] = key
			stack[i]["crop"] = [0.0, 0.0, 1.0, 1.0]
		else:
			var alpha := node.fill.a
			stack = [Paint.image(key, ImagePaint.MODE_FILL, alpha if alpha > 0.0 else 1.0)]
		d["fills"] = stack
		after[id] = d
	var kept := {}
	for id in after:
		kept[id] = before[id]
	commit_props(action, kept, after)


## Pastes an image from the system clipboard, if it holds one. Returns true
## when an image was pasted.
func paste_clipboard_image(center: Vector2) -> bool:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD) or not DisplayServer.clipboard_has_image():
		return false
	var key := document.add_image_data(DisplayServer.clipboard_get_image())
	if key == "":
		return false
	place_images([{"hash": key, "name": ""}], center, "Paste")
	return true


## Imports SVG markup as editable layers: a frame named `name` holding the
## SVG's groups, paths, shapes and text, centred on `center`, as one undo
## step. Returns the frame's id, or "" when the markup could not be read.
func import_svg(text: String, center: Vector2, name := "SVG", action := "Import SVG") -> String:
	var result := SvgImporter.import_svg(text, name, document)
	var nodes: Array = result["nodes"]
	if nodes.is_empty():
		return ""
	var frame: DesignNode = nodes[0]
	var offset := (center - frame.size * 0.5).round() - frame.position
	for node in nodes:
		node.position += offset
	var before := capture()
	document.begin_batch()
	for node in nodes:
		document.add_node(node)
	document.end_batch()
	_remove_empty_groups()
	_normalize_order()
	commit_structure(action, before)
	set_selection([frame.id])
	return frame.id


## Reads an SVG file and imports it (see import_svg()).
func import_svg_file(path: String, center: Vector2) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > SvgImporter.MAX_BYTES:
		return ""
	var text := f.get_as_text()
	return import_svg(text, center, path.get_file().get_basename(), "Import SVG")


## True when the system clipboard holds layers copied from this editor.
func clipboard_has_layers() -> bool:
	return get_clipboard_text().contains(CLIPBOARD_FORMAT)


# --- Components -----------------------------------------------------------------

## True when the selection can become a component: nothing in it is inside an
## instance or a component already, and it holds no main component.
func can_create_component() -> bool:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return false
	for node in nodes:
		if node.is_component() or node.is_section() or document.is_inside_instance(node.id):
			return false
		if document.get_ancestors(node.id).any(func(a): return a.is_component()):
			return false
		for each in document.get_descendant_ids(node.id):
			if document.get_node_by_id(each).is_component():
				return false
	return true


## Ctrl+Alt+K: turns the selection into one main component. A single frame
## becomes the component itself, a group is replaced by a component holding
## its layers, and anything else is wrapped in a new component that fits it.
func create_component() -> void:
	if not can_create_component():
		return
	var before := capture()
	var id := _make_component(get_selected_nodes())
	commit_structure("Create component", before)
	set_selection([id])


## Makes each selected layer its own main component.
func create_multiple_components() -> void:
	if not can_create_component():
		return
	var before := capture()
	var ids := []
	for node in get_selected_nodes():
		ids.append(_make_component([node]))
	commit_structure("Create components", before)
	set_selection(ids)


## Live: makes a component from `nodes` and returns its id.
func _make_component(nodes: Array) -> String:
	if nodes.size() == 1 and nodes[0].is_frame() and not nodes[0].is_instance():
		document.set_node_props(nodes[0].id, {"component_role": DesignNode.ROLE_COMPONENT})
		return nodes[0].id
	var comp := DesignNode.create(DesignNode.TYPE_FRAME)
	comp.component_role = DesignNode.ROLE_COMPONENT
	comp.fill = Color(1, 1, 1, 0)
	comp.clip_content = false
	var bounds := Rect2()
	for i in nodes.size():
		bounds = nodes[i].get_bounds() if i == 0 else bounds.merge(nodes[i].get_bounds())
	comp.position = bounds.position
	comp.size = bounds.size
	if nodes.size() == 1 and nodes[0].is_group():
		# A group turns into a component that holds its layers.
		var group: DesignNode = nodes[0]
		comp.name = group.name
		comp.parent_id = group.parent_id
		document.add_node(comp, document.index_of(group.id) + 1)
		for child in document.get_children(group.id):
			document.set_node_props(child.id, {"parent_id": comp.id})
		document.remove_node(group.id)
		_normalize_order()
		return comp.id
	comp.name = nodes[0].name if nodes.size() == 1 else _next_component_name()
	_wrap_nodes(comp, nodes)
	return comp.id


func _next_component_name() -> String:
	var highest := 0
	for entry in document.get_components():
		var n: String = entry["node"].name
		if n.begins_with("Component ") and n.substr(10).is_valid_int():
			highest = maxi(highest, n.substr(10).to_int())
	return "Component %d" % (highest + 1)


## The main component of an instance (or of the instance a layer is in), on
## any page, or null.
func get_main_component(node: DesignNode) -> DesignNode:
	if node == null:
		return null
	if not node.is_instance():
		node = document.get_instance_ancestor(node.id)
		if node == null:
			return null
	var main := document.get_node_anywhere(node.component_id)
	return main if main and main.is_component() else null


## Places a new instance of `component_id` centred on `center`, inside
## `parent_id` (a frame, or "" for the page), and selects it. Returns its id.
func create_instance(component_id: String, center: Vector2, parent_id := "") -> String:
	var main := document.resolve_component(component_id)
	if main == null:
		return ""
	component_id = main.id
	if parent_id != "" and (_nests_in_own_component_id(component_id, parent_id) or document.get_node_by_id(parent_id) == null):
		parent_id = ""
	var inst := DesignNode.from_dict(main.to_dict())
	inst.id = DesignNode.generate_id()
	inst.component_role = DesignNode.ROLE_INSTANCE
	inst.component_id = component_id
	inst.source_id = ""
	inst.overrides = []
	inst.component_props = []
	inst.prop_refs = {}
	inst.prop_values = {}
	inst.rotation = 0.0
	inst.flip_x = false
	inst.flip_y = false
	inst.visible = true
	inst.locked = false
	inst.export_settings = []
	inst.parent_id = parent_id
	inst.position = (center - inst.size * 0.5).round()
	var set_node := document.get_component_set_of(main)
	if set_node:
		inst.name = set_node.name
	var before := capture()
	document.add_node(inst)
	document.queue_component_sync(component_id)
	_normalize_order()
	commit_structure("Create instance", before)
	set_selection([inst.id])
	return inst.id


## True when moving `id` into `parent_id` would put an instance inside its
## own main component.
func _nests_in_own_component(id: String, parent_id: String) -> bool:
	if parent_id == "":
		return false
	var ids := [id] + document.get_descendant_ids(id)
	for each in ids:
		var n := document.get_node_by_id(each)
		if n and n.is_instance() and _nests_in_own_component_id(n.component_id, parent_id):
			return true
	return false


func _nests_in_own_component_id(component_id: String, parent_id: String) -> bool:
	return parent_id == component_id or document.is_ancestor_of(component_id, parent_id)


## Ctrl+Alt+B: turns the selected instances into plain frames that no longer
## follow their main component. Instances nested inside stay instances.
func detach_selected() -> void:
	var targets := get_selected_nodes().filter(func(n): return n.is_instance() and not document.is_inside_instance(n.id))
	if targets.is_empty():
		return
	var before := capture()
	var nested := []
	for inst in targets:
		var inside := document.get_descendant_ids(inst.id)
		document.set_node_props(inst.id, {"component_role": "", "component_id": "", "overrides": []})
		for each in inside:
			var node := document.get_node_by_id(each)
			var owner := document.get_instance_ancestor(each)
			if owner == null or not inside.has(owner.id):
				var props := {"source_id": ""}
				if not node.is_instance():
					props["overrides"] = []
				else:
					nested.append(node.component_id)
				document.set_node_props(each, props)
			else:
				document.set_node_props(each, {"source_id": _resolve_source(node.source_id, owner.component_id)})
	for cid in nested:
		document.queue_component_sync(cid)
	commit_structure("Detach instance", before)
	set_selection(targets.map(func(n): return n.id))


## Follows a chain of source ids (a layer copied from a layer that is itself
## a copy) until it reaches a layer inside component `component_id`.
func _resolve_source(source: String, component_id: String) -> String:
	var current := source
	var guard := 0
	while current != "" and guard < 64:
		var page := document.find_page_of(current)
		if page == null:
			break
		if current == component_id or document.with_page(page, func(): return document.is_ancestor_of(component_id, current)):
			return current
		current = page.by_id[current].source_id
		guard += 1
	return source


## True when the instance `id` (or any layer inside it) has overrides.
func has_overrides(id: String) -> bool:
	var node := document.get_node_by_id(id)
	if node == null:
		return false
	for each in [id] + document.get_descendant_ids(id):
		if not document.get_node_by_id(each).overrides.is_empty():
			return true
	return false


## Drops the overrides of the selected instances (with everything inside
## them) or of selected layers inside instances, so they match their main
## component again.
func reset_selected_overrides() -> void:
	var nodes := get_selected_nodes().filter(func(n): return n.is_instance() or document.is_inside_instance(n.id))
	if nodes.is_empty():
		return
	var before := capture()
	var sync := []
	for node in nodes:
		for each in [node.id] + document.get_descendant_ids(node.id):
			if not document.get_node_by_id(each).overrides.is_empty():
				document.set_node_props(each, {"overrides": []})
		# The outermost instance decides what the layers are synced from.
		var outer: DesignNode = node if node.is_instance() else null
		for a in document.get_ancestors(node.id):
			if a.is_instance():
				outer = a
		if outer and not sync.has(outer.component_id):
			sync.append(outer.component_id)
	for cid in sync:
		document.queue_component_sync(cid)
	commit_structure("Reset all changes", before)


## Selects the main component of the selected instance, opening its page.
## Returns false when there is none to go to.
func go_to_main_component() -> bool:
	var nodes := get_selected_nodes()
	if nodes.size() != 1:
		return false
	var main := get_main_component(nodes[0])
	if main == null:
		return false
	var page := document.find_page_of(main.id)
	switch_page(page.id)
	set_selection([main.id])
	return true


## After copying layers (with _copy_dicts, which records the id each copy was
## made from): copies of main components become instances of them, and the
## layers inside instances point at the right main-component layers. Copied
## layers that left their instance stop pointing at anything.
func link_component_copies(copies: Array) -> void:
	var by_new := {}
	for c in copies:
		by_new[c.id] = c
	var fresh := {}
	for c in copies:
		var old := str(c.get_meta("copied_from", ""))
		var original := document.get_node_anywhere(old)
		if c.is_component() and original != null and original.is_component() and not _goes_into_set(c, by_new):
			c.component_props = []
			c.component_role = DesignNode.ROLE_INSTANCE
			c.component_id = old
			c.source_id = ""
			c.overrides = []
			fresh[c.id] = true
	for c in copies:
		# Nearest copied ancestor that is a new instance or any instance.
		var under_fresh := false
		var owner: DesignNode = null
		var p: DesignNode = by_new.get(c.parent_id)
		var guard := 0
		while p != null and guard < 1000:
			if fresh.has(p.id):
				under_fresh = true
				break
			if p.is_instance() and owner == null:
				owner = p
			p = by_new.get(p.parent_id)
			guard += 1
		if under_fresh:
			c.source_id = str(c.get_meta("copied_from", ""))
			c.overrides = []
		elif owner != null and not fresh.has(c.id):
			c.source_id = _resolve_source(c.source_id, owner.component_id)
		elif not fresh.has(c.id):
			c.source_id = ""
			if not c.is_instance():
				c.overrides = []


## True when copy `c` lands in a component set (copied along with it, or
## pasted or duplicated into one), so it stays a main component: a variant.
func _goes_into_set(c: DesignNode, by_new: Dictionary) -> bool:
	var parent: DesignNode = by_new.get(c.parent_id)
	if parent == null:
		parent = document.get_node_by_id(c.parent_id)
	return parent != null and parent.is_component_set()


## Pasting a main component whose original is gone (cut and paste) keeps its
## ids, so instances of it keep following it.
func _keep_cut_component_ids(copies: Array) -> void:
	var rename := {}
	var by_new := {}
	for c in copies:
		by_new[c.id] = c
	for c in copies:
		var old := str(c.get_meta("copied_from", ""))
		if not c.is_component() or old == "" or document.get_node_anywhere(old) != null:
			continue
		rename[c.id] = old
	if rename.is_empty():
		return
	# Layers inside a kept component keep their ids too, where they are free.
	for c in copies:
		if rename.has(c.id):
			continue
		var p: DesignNode = by_new.get(c.parent_id)
		var guard := 0
		while p != null and guard < 1000:
			if rename.has(p.id):
				var old := str(c.get_meta("copied_from", ""))
				if old != "" and document.get_node_anywhere(old) == null:
					rename[c.id] = old
				break
			p = by_new.get(p.parent_id)
			guard += 1
	for c in copies:
		if rename.has(c.parent_id):
			c.parent_id = rename[c.parent_id]
	for c in copies:
		if rename.has(c.id):
			c.id = rename[c.id]


# --- Prototype --------------------------------------------------------------

## The top-level frame `id` sits in (or the layer itself when it is one), or
## null for layers outside frames.
func top_frame_of(id: String) -> DesignNode:
	var node := document.get_node_by_id(id)
	if node == null:
		return null
	for each in [node] + document.get_ancestors(id):
		if each.is_frame() and document.is_top_level(each):
			return each
	return null


## Frames on the page or directly in a section (the screens of a
## prototype), in layer order.
func top_level_frames() -> Array:
	return document.nodes.filter(func(n): return n.is_frame() and document.is_top_level(n))


## Top-level frames on the active page in reading order: rows top to
## bottom, left to right within a row (the order Present mode steps through).
func get_screens() -> Array:
	return PrototypePlayer.reading_order(top_level_frames().filter(func(n): return document.is_effectively_visible(n)))


## Flow starting points on the active page, in layer order (back to front).
func get_flows() -> Array:
	return top_level_frames().filter(func(n): return n.flow_name != "")


func _next_flow_name() -> String:
	var highest := 0
	for f in get_flows():
		var parts: PackedStringArray = f.flow_name.split(" ")
		if parts.size() == 2 and parts[0] == "Flow" and parts[1].is_valid_int():
			highest = maxi(highest, parts[1].to_int())
	return "Flow %d" % (highest + 1)


## Makes a top-level frame a flow starting point.
func add_flow_start(frame_id: String) -> void:
	var frame := document.get_node_by_id(frame_id)
	if frame == null or not frame.is_frame() or not document.is_top_level(frame) or frame.flow_name != "":
		return
	set_props([frame_id], {"flow_name": _next_flow_name(), "flow_description": ""}, "Add flow starting point")


func remove_flow_start(frame_id: String) -> void:
	set_props([frame_id], {"flow_name": "", "flow_description": ""}, "Remove flow starting point")


func rename_flow(frame_id: String, new_name: String) -> void:
	var n := new_name.strip_edges()
	var frame := document.get_node_by_id(frame_id)
	if frame == null or n == "" or n == frame.flow_name:
		return
	set_props([frame_id], {"flow_name": n}, "Rename flow")


## Changes the Present mode device or background of the active page.
func set_prototype_settings(props: Dictionary, action := "Change prototype settings") -> void:
	var before := document.current_page.prototype_dict()
	var after := before.duplicate()
	after.merge(props, true)
	var scratch := DesignPage.new()
	scratch.apply_prototype_dict(after)
	after = scratch.prototype_dict()
	if after == before:
		return
	undo_redo.create_action(action)
	undo_redo.add_do_method(on_page(document.set_prototype_settings.bind(after)))
	undo_redo.add_undo_method(on_page(document.set_prototype_settings.bind(before)))
	undo_redo.commit_action()


## Replaces the interaction list of every editable selected layer with
## fn(list) (fn gets a deep copy) as one undo step.
func edit_interactions(fn: Callable, action: String, merge := false, ids: Array = []) -> void:
	var targets := ids if not ids.is_empty() else get_editable_ids()
	var before := snapshot(targets)
	var after := {}
	for id in before:
		var data: Dictionary = before[id].duplicate()
		var list: Array = data.get("interactions", []).duplicate(true)
		var result: Variant = fn.call(list)
		data["interactions"] = Prototype.normalize_list(result if result is Array else list)
		after[id] = data
	commit_props(action, before, after, false, merge)


func add_interaction(interaction: Dictionary, ids: Array = []) -> void:
	edit_interactions(func(list): list.append(Prototype.normalize(interaction)); return list, "Add interaction", false, ids)


func set_interaction(index: int, interaction: Dictionary, action := "Change interaction", merge := false) -> void:
	var fn := func(list: Array) -> Array:
		if index >= 0 and index < list.size():
			list[index] = Prototype.normalize(interaction)
		return list
	edit_interactions(fn, action, merge)


func remove_interaction(index: int) -> void:
	var fn := func(list: Array) -> Array:
		if index >= 0 and index < list.size():
			list.remove_at(index)
		return list
	edit_interactions(fn, "Remove interaction")


## Connects `source_id` to the frame `dest_id`, as dragging a connection on
## the canvas does: the layer's first click interaction that shows a frame
## gets the new destination, otherwise an On click, Navigate to interaction
## is added. Returns false when the layers cannot be connected.
func connect_layers(source_id: String, dest_id: String) -> bool:
	var source := document.get_node_by_id(source_id)
	var dest := document.get_node_by_id(dest_id)
	if source == null or dest == null or not dest.is_frame() or source_id == dest_id:
		return false
	var set_node := change_to_set(source_id)
	if dest.is_component() and set_node != null and document.get_component_set_of(dest) == set_node:
		# Between variants of one set: an interactive component.
		var changes := source.interactions.duplicate(true)
		for i in changes.size():
			if changes[i]["trigger"] == Prototype.ON_CLICK and changes[i]["action"] == Prototype.CHANGE_TO:
				changes[i]["destination"] = dest_id
				edit_interactions(func(_l): return changes, "Change connection", false, [source_id])
				return true
		edit_interactions(func(l): l.append(Prototype.create_change_to(dest_id)); return l, "Add connection", false, [source_id])
		return true
	var list := source.interactions.duplicate(true)
	for i in list.size():
		if list[i]["trigger"] == Prototype.ON_CLICK and Prototype.FRAME_ACTIONS.has(list[i]["action"]):
			list[i]["destination"] = dest_id
			edit_interactions(func(_l): return list, "Change connection", false, [source_id])
			return true
	edit_interactions(func(l): l.append(Prototype.create(dest_id)); return l, "Add connection", false, [source_id])
	return true


## The component set whose variants a Change to on layer `node_id` can
## switch to: the set of the variant it is or sits in, or of the instance it
## sits in. null when there is none.
func change_to_set(node_id: String) -> DesignNode:
	var node := document.get_node_by_id(node_id)
	if node == null:
		return null
	for each in [node] + document.get_ancestors(node_id):
		var found: DesignNode = null
		if each.is_component():
			found = document.get_component_set_of(each)
		elif each.is_instance():
			found = get_instance_set(each)
		if found:
			return found
	return null


## Where Present mode starts: the top-level frame of the selection, else
## the first flow's frame, else the first frame in reading order. "" when
## the page has no frames.
func present_start_frame() -> String:
	for id in selection:
		var top := top_frame_of(id)
		if top and document.is_effectively_visible(top):
			return top.id
	var flows := get_flows().filter(func(n): return document.is_effectively_visible(n))
	if not flows.is_empty():
		return flows[0].id
	var screens := get_screens()
	return screens[0].id if not screens.is_empty() else ""
# --- Styles and variables ---------------------------------------------------
# The library (styles, collections, variables) changes as a whole: each edit
# stores the library before and after. Layers keep the values of the styles
# and variables they use, and the document writes them in again whenever the
# library changes, so undoing a library edit puts those values back too.

## Layers whose style or variable value was changed by hand stop using that
## style or variable (as in other design tools): a fill edit detaches the fill
## style, typing a width unbinds the width variable, and so on. A link stays
## while the layer's value is still what the link gives it, so values that
## change because a layer moved into another variable mode keep their links.
## Returns `after` with the edited links removed.
func detach_edited_links(after: Dictionary, before: Dictionary) -> Dictionary:
	var out := after
	for id in after:
		if not before.has(id):
			continue
		var a: Dictionary = after[id]
		if a == before[id] or not DesignLibrary.data_has_links(a):
			continue
		var d := _detached(a, before[id])
		if d != a:
			if out == after:
				out = after.duplicate()
			out[id] = d
	return out


func _detached(a: Dictionary, b: Dictionary) -> Dictionary:
	var lib := document.library
	var d := a.duplicate()
	var ua := DesignLibrary.unresolved(a)
	for sk in DesignLibrary.STYLE_KEYS:
		var style := lib.get_style(str(a.get(sk, "")))
		if style.is_empty() or a.get(sk) != b.get(sk):
			continue
		var given := DesignLibrary.unresolved(DesignLibrary.style_props(style, sk, a))
		for k in given:
			if k == "styles" or not a.has(k) or DesignDocument._same_value(a[k], b.get(k)):
				continue
			if not DesignDocument._same_value(ua[k], given[k]):
				d[sk] = ""
				break
	var bound: Dictionary = a.get("bound_variables", {})
	var kept := bound.duplicate()
	for k in bound:
		if not a.has(k) or DesignDocument._same_value(a[k], b.get(k)) or b.get("bound_variables", {}).get(k) != bound[k]:
			continue
		var value: Variant = document.resolve_for_data(a, str(bound[k]))
		if value == null or not DesignDocument._same_value(a[k], DesignLibrary.prop_value(k, value)):
			kept.erase(k)
	if kept.size() != bound.size():
		d["bound_variables"] = kept
	for key in ["fills", "strokes"]:
		var sa: Array = a.get(key, [])
		var sb: Array = b.get(key, [])
		var stack := []
		var touched := false
		for i in sa.size():
			var p: Dictionary = sa[i]
			var v := str(p.get("variable", ""))
			if v != "" and i < sb.size() and str(sb[i].get("variable", "")) == v \
					and (p.get("color") != sb[i].get("color") or not is_equal_approx(float(p.get("opacity", 1.0)), float(sb[i].get("opacity", 1.0)))):
				var value: Variant = document.resolve_for_data(a, v)
				var c := DesignLibrary.to_color(value) if value != null else Color.TRANSPARENT
				if value == null or p.get("color") != c.to_html(false) or not is_equal_approx(float(p.get("opacity", 1.0)), c.a):
					p = p.duplicate()
					p.erase("variable")
					touched = true
			stack.append(p)
		if touched:
			d[key] = stack
	return d if d != a else a


## Records a library change (already applied with document.set_library()
## when `already_applied`). With merge, edits under the same action name
## fold into one step (colour drags).
func commit_library(action: String, before: Dictionary, after: Dictionary, already_applied := false, merge := false) -> void:
	if before == after:
		return
	undo_redo.create_action(action, UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(document.set_library.bind(after))
	undo_redo.add_undo_method(document.set_library.bind(before))
	undo_redo.commit_action(not already_applied)


## Changes the library with fn(library) (a working copy) as one undo step.
## Returns what fn returned.
func edit_library(fn: Callable, action: String, merge := false) -> Variant:
	var before := document.library.to_dict()
	var work := DesignLibrary.new()
	work.load_dict(before.duplicate(true))
	var result: Variant = fn.call(work)
	commit_library(action, before, work.to_dict(), false, merge)
	return result


## One undo step that changes the library and the given layers together.
## `after_nodes` is applied after the new library, `before_nodes` before the
## old one comes back.
func _commit_library_and_layers(action: String, lib_before: Dictionary, lib_after: Dictionary, before_nodes: Dictionary, after_nodes: Dictionary) -> void:
	after_nodes = _keep_instance_geometry(before_nodes, after_nodes)
	undo_redo.create_action(action)
	undo_redo.add_do_method(document.set_library.bind(lib_after))
	undo_redo.add_do_method(on_page(_apply_snapshot.bind(after_nodes)))
	undo_redo.add_undo_method(on_page(_apply_snapshot.bind(before_nodes)))
	undo_redo.add_undo_method(document.set_library.bind(lib_before))
	undo_redo.commit_action()


# Styles

## The style key of the selection for a paint key ("fills" or "strokes").
static func style_key_for(prop_key: String) -> String:
	match prop_key:
		"strokes":
			return "stroke_style_id"
		"effects":
			return "effect_style_id"
		"layout_grids":
			return "grid_style_id"
		"text":
			return "text_style_id"
	return "fill_style_id"


## A name for a new style of `kind` that no style uses yet.
func next_style_name(kind: String) -> String:
	var base := DesignLibrary.kind_label(kind)
	var taken := {}
	for st in document.library.styles:
		taken[st["name"]] = true
	var i := 1
	while taken.has("%s %d" % [base, i]):
		i += 1
	return "%s %d" % [base, i]


## Makes a style from the first editable selected layer's values for
## `style_key` and applies it to every editable selected layer, as one undo
## step. With nothing selected, makes a style with default values. Returns the
## new style's id.
func create_style(style_key: String, style_name := "") -> String:
	var kind := DesignLibrary.kind_for_key(style_key)
	var ids := get_editable_ids().filter(func(id): return DesignLibrary.key_applies(style_key, document.get_node_by_id(id).type))
	if style_name.strip_edges() == "":
		style_name = next_style_name(kind)
	var value: Variant
	if ids.is_empty():
		value = DesignLibrary.style_value_from(DesignNode.create(DesignNode.TYPE_TEXT if kind == DesignLibrary.KIND_TEXT else DesignNode.TYPE_RECT).to_dict(), kind, style_key)
		if kind == DesignLibrary.KIND_EFFECT:
			value = [DesignEffect.create()]
		elif kind == DesignLibrary.KIND_GRID:
			value = [LayoutGrid.create()]
	else:
		value = DesignLibrary.style_value_from(document.get_node_by_id(ids[0]).to_dict(), kind, style_key)
	var style := DesignLibrary.make_style(kind, style_name, value)
	var lib_before := document.library.to_dict()
	var lib_after := lib_before.duplicate(true)
	lib_after["styles"].append(style)
	if ids.is_empty():
		commit_library("Create style", lib_before, lib_after)
		return style["id"]
	var before := snapshot(ids)
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		d.merge(DesignLibrary.style_props(style, style_key, d), true)
		d[style_key] = style["id"]
		after[id] = d
	_commit_library_and_layers("Create style", lib_before, lib_after, before, after)
	return style["id"]


## Applies style `style_id` to the editable selected layers (for paint
## styles, as their fills or strokes by `style_key`).
func apply_style(style_id: String, style_key: String) -> void:
	var style := document.library.get_style(style_id)
	if style.is_empty():
		return
	var ids := get_editable_ids().filter(func(id): return DesignLibrary.key_applies(style_key, document.get_node_by_id(id).type))
	var before := snapshot(ids)
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		d.merge(DesignLibrary.style_props(style, style_key, d), true)
		d[style_key] = style_id
		after[id] = d
	commit_props("Apply style", before, after)


## Stops the editable selected layers from using their `style_key` style,
## keeping its values.
func detach_style(style_key: String) -> void:
	var ids := get_editable_ids().filter(func(id): return str(document.get_node_by_id(id).get(style_key)) != "")
	set_props(ids, {style_key: ""}, "Detach style")


## Changes keys of style `style_id` ("name", "description" or "value").
func update_style(style_id: String, changes: Dictionary, action := "Edit style", merge := false) -> void:
	edit_library(func(lib: DesignLibrary):
		for st in lib.styles:
			if st["id"] == style_id:
				for k in changes:
					st[k] = DesignLibrary.normalize_style_value(st["kind"], changes[k]) if k == "value" else str(changes[k])
	, action, merge)


func delete_style(style_id: String) -> void:
	edit_library(func(lib: DesignLibrary): lib.styles = lib.styles.filter(func(st): return st["id"] != style_id), "Delete style")


func duplicate_style(style_id: String) -> String:
	return edit_library(func(lib: DesignLibrary):
		var st := lib.get_style(style_id)
		if st.is_empty():
			return ""
		var copy: Dictionary = st.duplicate(true)
		copy["id"] = DesignNode.generate_id()
		copy["name"] = str(st["name"]) + " copy"
		lib.styles.insert(lib.styles.find(st) + 1, copy)
		return copy["id"], "Duplicate style")


## Every layer (on every page) that uses style `style_id`, as {"page", "node"}.
func get_style_users(style_id: String) -> Array:
	var out := []
	for page in document.pages:
		for node in page.nodes:
			var uses := DesignLibrary.STYLE_KEYS.any(func(k): return node.get(k) == style_id)
			if not uses and node.type == DesignNode.TYPE_TEXT:
				uses = node.style_runs.any(func(r): return str(r.get("text_style_id", "")) == style_id)
			if uses:
				out.append({"page": page, "node": node})
	return out


# Variables

func create_collection(collection_name := "") -> String:
	return edit_library(func(lib: DesignLibrary):
		var c := {"id": DesignNode.generate_id(), "name": collection_name if collection_name != "" else _next_name(lib.collections, "Collection"), "modes": [{"id": DesignNode.generate_id(), "name": "Mode 1"}]}
		lib.collections.append(c)
		return c["id"], "Create collection")


static func _next_name(list: Array, base: String) -> String:
	var taken := {}
	for e in list:
		taken[str(e["name"])] = true
	if not taken.has(base):
		return base
	var i := 2
	while taken.has("%s %d" % [base, i]):
		i += 1
	return "%s %d" % [base, i]


func rename_collection(collection_id: String, new_name: String) -> void:
	if new_name.strip_edges() == "":
		return
	edit_library(func(lib: DesignLibrary):
		var c := lib.get_collection(collection_id)
		if not c.is_empty():
			c["name"] = new_name.strip_edges(), "Rename collection")


## Deletes a collection and its variables.
func delete_collection(collection_id: String) -> void:
	edit_library(func(lib: DesignLibrary):
		lib.collections = lib.collections.filter(func(c): return c["id"] != collection_id)
		lib.variables = lib.variables.filter(func(v): return v["collection"] != collection_id), "Delete collection")


## Adds a mode to a collection, starting with the values of its first mode.
## Returns the mode id.
func add_mode(collection_id: String, mode_name := "") -> String:
	return edit_library(func(lib: DesignLibrary):
		var c := lib.get_collection(collection_id)
		if c.is_empty():
			return ""
		var id := DesignNode.generate_id()
		var first := str(c["modes"][0]["id"])
		c["modes"].append({"id": id, "name": mode_name if mode_name != "" else _next_name(c["modes"], "Mode %d" % (c["modes"].size() + 1))})
		for v in lib.variables_in(collection_id):
			var values: Dictionary = v["values"]
			var start: Variant = values.get(first, DesignLibrary.default_value(v["type"]))
			values[id] = start.duplicate() if start is Dictionary else start
		return id, "Add mode")


func rename_mode(collection_id: String, mode_id: String, new_name: String) -> void:
	if new_name.strip_edges() == "":
		return
	edit_library(func(lib: DesignLibrary):
		var c := lib.get_collection(collection_id)
		for m in c.get("modes", []):
			if m["id"] == mode_id:
				m["name"] = new_name.strip_edges(), "Rename mode")


## Deletes a mode (a collection always keeps at least one). Layers set to it
## go back to the default mode.
func delete_mode(collection_id: String, mode_id: String) -> void:
	var c := document.library.get_collection(collection_id)
	if c.is_empty() or c["modes"].size() <= 1:
		return
	edit_library(func(lib: DesignLibrary):
		var col := lib.get_collection(collection_id)
		col["modes"] = col["modes"].filter(func(m): return m["id"] != mode_id)
		for v in lib.variables_in(collection_id):
			v["values"].erase(mode_id), "Delete mode")


## Makes the mode the collection's default by moving it first.
func make_default_mode(collection_id: String, mode_id: String) -> void:
	edit_library(func(lib: DesignLibrary):
		var col := lib.get_collection(collection_id)
		var m: Array = col.get("modes", []).filter(func(x): return x["id"] == mode_id)
		if m.is_empty():
			return
		col["modes"].erase(m[0])
		col["modes"].insert(0, m[0]), "Change default mode")


## Creates a variable of `type` in a collection with `value` in every mode
## (the type's default when null). Returns its id.
func create_variable(collection_id: String, type: String, variable_name := "", value: Variant = null) -> String:
	return edit_library(func(lib: DesignLibrary):
		var c := lib.get_collection(collection_id)
		if c.is_empty() or not DesignLibrary.TYPES.has(type):
			return ""
		var values := {}
		for m in c["modes"]:
			values[m["id"]] = DesignLibrary.clean_value(type, value if value != null else DesignLibrary.default_value(type))
		var v := {"id": DesignNode.generate_id(), "collection": collection_id, "type": type, "description": "",
			"name": variable_name if variable_name != "" else _next_name(lib.variables_in(collection_id), DesignLibrary.type_label(type).to_lower()),
			"values": values}
		lib.variables.append(v)
		return v["id"], "Create variable")


## Sets a variable's value in one mode (`value` may be {"alias": id}).
## Aliases that would loop are refused.
func set_variable_value(variable_id: String, mode_id: String, value: Variant, merge := false) -> void:
	var v := document.library.get_variable(variable_id)
	if v.is_empty():
		return
	if value is Dictionary and value.has("alias"):
		var target := document.library.get_variable(str(value["alias"]))
		if target.is_empty() or target["type"] != v["type"] or document.library.alias_loops(variable_id, target["id"]):
			return
	edit_library(func(lib: DesignLibrary):
		var w := lib.get_variable(variable_id)
		w["values"][mode_id] = DesignLibrary.clean_value(w["type"], value), "Change variable value", merge)


## Changes "name" or "description" of a variable.
func update_variable(variable_id: String, changes: Dictionary, action := "Edit variable") -> void:
	edit_library(func(lib: DesignLibrary):
		var w := lib.get_variable(variable_id)
		for k in changes:
			if k in ["name", "description"]:
				w[k] = str(changes[k]), action)


func delete_variable(variable_id: String) -> void:
	edit_library(func(lib: DesignLibrary): lib.variables = lib.variables.filter(func(v): return v["id"] != variable_id), "Delete variable")


func duplicate_variable(variable_id: String) -> String:
	return edit_library(func(lib: DesignLibrary):
		var v := lib.get_variable(variable_id)
		if v.is_empty():
			return ""
		var copy: Dictionary = v.duplicate(true)
		copy["id"] = DesignNode.generate_id()
		copy["name"] = str(v["name"]) + " copy"
		lib.variables.insert(lib.variables.find(v) + 1, copy)
		return copy["id"], "Duplicate variable")


## Binds variable `variable_id` to property `key` of the editable selected
## layers (properties the layer cannot take are left alone). Text bound to
## a width or height stops sizing itself on that axis.
func bind_variable(key: String, variable_id: String) -> void:
	var v := document.library.get_variable(variable_id)
	if v.is_empty() or v["type"] != DesignLibrary.type_for_key(key):
		return
	var before := snapshot(get_editable_ids())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		if not d.has(key):
			continue
		var bound: Dictionary = d.get("bound_variables", {}).duplicate()
		bound[key] = variable_id
		d["bound_variables"] = bound
		if d["type"] == DesignNode.TYPE_TEXT and (key == "width" or key == "height"):
			d["text_resize"] = DesignNode.RESIZE_FIXED if key == "height" or d["text_resize"] == DesignNode.RESIZE_FIXED else DesignNode.RESIZE_AUTO_HEIGHT
		if key in ["width", "height"]:
			d["layout_sizing_" + ("h" if key == "width" else "v")] = DesignNode.SIZING_FIXED
		after[id] = d
	commit_props("Apply variable", before, after)


## Removes the variable bound to `key` from the selected layers, keeping
## the value it gave them.
func unbind_variable(key: String) -> void:
	var before := snapshot(get_editable_ids())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var bound: Dictionary = d.get("bound_variables", {}).duplicate()
		if bound.erase(key):
			d["bound_variables"] = bound
			after[id] = d
	for id in before.keys():
		if not after.has(id):
			before.erase(id)
	commit_props("Detach variable", before, after)


## Binds a colour variable to paint `index` of the "fills" or "strokes"
## stacks (the paint becomes solid), or unbinds it when `variable_id` is "".
func bind_paint_variable(key: String, index: int, variable_id: String) -> void:
	if variable_id != "" and document.library.get_variable(variable_id).get("type") != DesignLibrary.TYPE_COLOR:
		return
	var style_key := style_key_for(key)
	var before := snapshot(get_editable_ids())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var stack: Array = d.get(key, []).duplicate(true)
		if index < 0 or index >= stack.size():
			if variable_id == "" or index >= 0:
				continue
			stack.append(Paint.solid(Color.WHITE))
			index = stack.size() - 1
		var p: Dictionary = stack[index]
		if variable_id == "":
			p.erase("variable")
		else:
			if p.get("type") != Paint.SOLID:
				p = Paint.convert_to(p, Paint.SOLID)
			p["variable"] = variable_id
		stack[index] = p
		d = with_paints(d, key, stack)
		d[style_key] = ""
		after[id] = d
	for id in before.keys():
		if not after.has(id):
			before.erase(id)
	commit_props("Apply variable" if variable_id != "" else "Detach variable", before, after)


## Sets the mode the selected layers use for a collection ("" goes back to
## the mode they inherit).
func set_variable_mode(collection_id: String, mode_id: String) -> void:
	var before := snapshot(get_editable_ids())
	var after := {}
	for id in before:
		var d: Dictionary = before[id].duplicate()
		var modes: Dictionary = d.get("variable_modes", {}).duplicate()
		if mode_id == "":
			modes.erase(collection_id)
		else:
			modes[collection_id] = mode_id
		d["variable_modes"] = modes
		after[id] = d
	commit_props("Change variable mode", before, after)


## Sets the mode the open page uses for a collection ("" for the default).
func set_page_variable_mode(collection_id: String, mode_id: String) -> void:
	var page := document.current_page
	var before := page.variable_modes.duplicate()
	var after := before.duplicate()
	if mode_id == "":
		after.erase(collection_id)
	else:
		after[collection_id] = mode_id
	if before == after:
		return
	undo_redo.create_action("Change variable mode")
	undo_redo.add_do_method(on_page(document.set_page_variable_modes.bind(page.id, after)))
	undo_redo.add_undo_method(on_page(document.set_page_variable_modes.bind(page.id, before)))
	undo_redo.commit_action()


# --- Variants and component properties ---------------------------------------

## Space between a component set's edge and its variants, and between the
## variants that Add variant places.
const SET_PADDING := 20.0


## True when the selection can be combined into a component set: main
## components that are not variants already.
func can_combine_as_variants() -> bool:
	var nodes := get_selected_nodes()
	if nodes.is_empty():
		return false
	for n in nodes:
		if not n.is_component() or document.get_component_set_of(n) != null or document.is_inside_instance(n.id):
			return false
	return true


## Combines the selected main components into a component set. Their names
## become variant property values, and their component properties move to
## the set.
func combine_as_variants() -> void:
	if not can_combine_as_variants():
		return
	var before := capture()
	var id := _make_component_set(get_selected_nodes())
	commit_structure("Combine as variants", before)
	set_selection([id])


## Live: wraps main components `comps` in a new component set. Returns its id.
func _make_component_set(comps: Array) -> String:
	var names := _variant_names(comps)
	var set_node := DesignNode.create(DesignNode.TYPE_FRAME)
	set_node.component_role = DesignNode.ROLE_COMPONENT_SET
	set_node.fill = Color(1, 1, 1, 0)
	set_node.clip_content = false
	set_node.corner_radius = 5.0
	set_node.name = names["set"]
	var bounds := Rect2()
	for i in comps.size():
		bounds = comps[i].get_bounds() if i == 0 else bounds.merge(comps[i].get_bounds())
	bounds = bounds.grow(SET_PADDING)
	set_node.position = bounds.position
	set_node.size = bounds.size
	var props := []
	var seen := {}
	for c in comps:
		for d in c.component_props:
			if not seen.has(d["id"]):
				seen[d["id"]] = true
				props.append(d.duplicate())
	set_node.component_props = props
	_wrap_nodes(set_node, comps)
	for i in comps.size():
		document.set_node_props(comps[i].id, {"name": names["variants"][i], "component_props": []})
	return set_node.id


## The set name and variant names for combining `comps`. Names that already
## list property values are kept. "Button/Primary/Large" style names become a
## set "Button" with one property per remaining part; any other names become
## the values of "Property 1".
static func _variant_names(comps: Array) -> Dictionary:
	var names: Array = comps.map(func(c): return c.name)
	if names.all(func(n): return n.contains("=")):
		return {"set": "Component set", "variants": names}
	var parts: Array = names.map(func(n): return Array(n.split("/")).map(func(x): return x.strip_edges()))
	var count: int = parts[0].size()
	if comps.size() > 1 and count >= 2 and parts.all(func(p): return p.size() == count and p[0] == parts[0][0]):
		var out := []
		for p in parts:
			var values := {}
			for i in range(1, count):
				values["Property %d" % i] = p[i]
			out.append(DesignNode.format_variant_name(values))
		return {"set": parts[0][0], "variants": out}
	if comps.size() == 1:
		return {"set": names[0], "variants": ["Property 1=Default"]}
	var used := {}
	var out := []
	for n in names:
		var v: String = n.replace("=", "-").replace(",", " ")
		var unique := v
		var k := 2
		while used.has(unique):
			unique = "%s %d" % [v, k]
			k += 1
		used[unique] = true
		out.append("Property 1=" + unique)
	return {"set": names[0], "variants": out}


## True when Add variant applies: one component set, variant or standalone
## main component selected.
func can_add_variant() -> bool:
	var nodes := get_selected_nodes()
	return nodes.size() == 1 and (nodes[0].is_component_set() or nodes[0].is_component()) and not document.is_inside_instance(nodes[0].id)


## Adds a variant: a copy of the selected variant (or of the set's last
## variant) placed below the others, with a new value for the first
## property. A standalone component becomes a set first. Selects the new
## variant.
func add_variant() -> void:
	if not can_add_variant():
		return
	var node: DesignNode = get_selected_nodes()[0]
	var before := capture()
	var set_node: DesignNode
	var source: DesignNode
	if node.is_component_set():
		set_node = node
		var variants := document.get_variants(set_node)
		source = variants[variants.size() - 1] if not variants.is_empty() else null
	else:
		set_node = document.get_component_set_of(node)
		if set_node == null:
			set_node = document.get_node_by_id(_make_component_set([node]))
		source = node
	if source == null:
		return
	var id := _add_variant_live(set_node, source)
	commit_structure("Add variant", before)
	set_selection([id])


func _add_variant_live(set_node: DesignNode, source: DesignNode) -> String:
	var bottom := source.get_bounds().end.y
	for v in document.get_variants(set_node):
		if absf(v.position.x - source.position.x) < source.size.x:
			bottom = maxf(bottom, v.get_bounds().end.y)
	var ids := insert_copies([source.id], Vector2(0, bottom + SET_PADDING - source.position.y))
	if ids.is_empty():
		return ""
	var values := document.get_variant_values(set_node, source)
	if values.is_empty():
		values = {"Property 1": "Default"}
	var first: String = values.keys()[0]
	var taken := []
	for prop in document.get_variant_props(set_node):
		if prop["name"] == first:
			taken = prop["values"]
	var n := 2
	while taken.has("Variant%d" % n):
		n += 1
	values[first] = "Variant%d" % n
	document.set_node_props(ids[0], {"name": DesignNode.format_variant_name(values)})
	_fit_component_set(set_node)
	return ids[0]


## Grows a component set so its variants sit at least SET_PADDING inside it.
func _fit_component_set(set_node: DesignNode) -> void:
	var variants := document.get_variants(set_node)
	if variants.is_empty():
		return
	var b: Rect2 = variants[0].get_bounds()
	for v in variants:
		b = b.merge(v.get_bounds())
	b = b.grow(SET_PADDING).merge(set_node.get_bounds())
	if b != set_node.get_bounds():
		document.set_node_props(set_node.id, {"x": b.position.x, "y": b.position.y, "width": b.size.x, "height": b.size.y})


## Renames every variant of `set_id` through fn(values) -> new values, as
## one undo step.
func _rewrite_variants(set_id: String, fn: Callable, action: String, only := "") -> void:
	var set_node := document.get_node_by_id(set_id)
	if set_node == null or not set_node.is_component_set():
		return
	var before := capture()
	for v in document.get_variants(set_node):
		if only != "" and v.id != only:
			continue
		var values: Dictionary = fn.call(document.get_variant_values(set_node, v))
		var new_name := DesignNode.format_variant_name(values)
		if new_name != v.name:
			document.set_node_props(v.id, {"name": new_name})
	commit_structure(action, before)


## Adds a variant property to every variant of a set, with value "Default".
func add_variant_property(set_id: String, prop_name := "") -> String:
	var set_node := document.get_node_by_id(set_id)
	if set_node == null or not set_node.is_component_set():
		return ""
	if prop_name == "":
		prop_name = _unique_prop_name(set_node, "Property")
	_rewrite_variants(set_id, func(values):
		values[prop_name] = "Default"
		return values, "Add variant property")
	return prop_name


func rename_variant_property(set_id: String, old_name: String, new_name: String) -> void:
	new_name = new_name.strip_edges().replace("=", "").replace(",", "")
	if new_name == "" or new_name == old_name:
		return
	_rewrite_variants(set_id, func(values):
		var out := {}
		for k in values:
			out[new_name if k == old_name else k] = values[k]
		return out, "Rename property")


func remove_variant_property(set_id: String, prop_name: String) -> void:
	_rewrite_variants(set_id, func(values):
		values.erase(prop_name)
		return values, "Remove property")


## Renames value `old_value` of a variant property in every variant.
func rename_variant_value(set_id: String, prop_name: String, old_value: String, new_value: String) -> void:
	new_value = new_value.strip_edges().replace(",", "")
	if new_value == "" or new_value == old_value:
		return
	_rewrite_variants(set_id, func(values):
		if values.get(prop_name) == old_value:
			values[prop_name] = new_value
		return values, "Rename value")


## Sets one variant's value of a variant property.
func set_variant_value(variant_id: String, prop_name: String, value: String) -> void:
	var variant := document.get_node_by_id(variant_id)
	var set_node := document.get_component_set_of(variant)
	value = value.strip_edges().replace(",", "")
	if set_node == null or value == "":
		return
	_rewrite_variants(set_node.id, func(values):
		values[prop_name] = value
		return values, "Change variant", variant_id)


func _unique_prop_name(holder: DesignNode, base: String) -> String:
	var used := {}
	for d in holder.component_props:
		used[d["name"]] = true
	if holder.is_component_set():
		for prop in document.get_variant_props(holder):
			used[prop["name"]] = true
	var n := 1
	while used.has("%s %d" % [base, n]):
		n += 1
	return "%s %d" % [base, n]


## The layer holding the component properties for a selected main component,
## variant or component set, or null.
func get_props_holder_of(node: DesignNode) -> DesignNode:
	if node == null or document.is_inside_instance(node.id):
		return null
	if node.is_component_set():
		return node
	if node.is_component():
		return document.get_props_holder(node)
	return null


## Main components a property holder covers: the set's variants, or itself.
func _holder_components(holder: DesignNode) -> Array:
	return document.get_variants(holder) if holder.is_component_set() else [holder]


## Adds a boolean, text or instance swap property to a main component (or a
## variant's set). Returns its id.
func add_component_property(holder_id: String, type: String, prop_name := "", default: Variant = null) -> String:
	var holder := get_props_holder_of(document.get_node_by_id(holder_id))
	if holder == null or not DesignNode.PROP_TYPES.has(type):
		return ""
	if prop_name == "":
		prop_name = _unique_prop_name(holder, "Property")
	if default == null:
		match type:
			DesignNode.PROP_BOOLEAN:
				default = true
			DesignNode.PROP_TEXT:
				default = "Text"
			_:
				var first: Array = document.get_components()
				default = first[0]["node"].id if not first.is_empty() else ""
	var pid := DesignNode.generate_id()
	var props: Array = holder.component_props.duplicate(true)
	props.append({"id": pid, "name": prop_name, "type": type, "default": default})
	var before := capture()
	document.set_node_props(holder.id, {"component_props": props})
	commit_structure("Add property", before)
	return pid


## Changes a component property's name or default value ({"name": ...,
## "default": ...}). A new default is given to the layers bound to it.
func edit_component_property(holder_id: String, pid: String, changes: Dictionary) -> void:
	var holder := get_props_holder_of(document.get_node_by_id(holder_id))
	if holder == null:
		return
	var props: Array = holder.component_props.duplicate(true)
	var index := -1
	for i in props.size():
		if props[i]["id"] == pid:
			index = i
	if index < 0:
		return
	if changes.has("name"):
		var n := str(changes["name"]).strip_edges()
		if n != "":
			props[index]["name"] = n
	if changes.has("default"):
		props[index]["default"] = changes["default"]
	var before := capture()
	document.begin_batch()
	document.set_node_props(holder.id, {"component_props": props})
	if changes.has("default"):
		_apply_default(holder, props[index])
	document.end_batch()
	commit_structure("Change property", before)


## Gives the layers bound to property `def` (in `holder`'s components) its
## default value.
func _apply_default(holder: DesignNode, def: Dictionary) -> void:
	for comp in _holder_components(holder):
		for each in document.get_descendant_ids(comp.id):
			var n := document.get_node_by_id(each)
			if n == null or document.is_inside_instance(each):
				continue
			for key in n.prop_refs:
				if n.prop_refs[key] == def["id"]:
					document.set_node_props(each, {key: def["default"]})


## Removes a component property and unbinds the layers that used it.
func remove_component_property(holder_id: String, pid: String) -> void:
	var holder := get_props_holder_of(document.get_node_by_id(holder_id))
	if holder == null:
		return
	var before := capture()
	document.begin_batch()
	document.set_node_props(holder.id, {"component_props": holder.component_props.filter(func(d): return d["id"] != pid)})
	for comp in _holder_components(holder):
		for each in document.get_descendant_ids(comp.id):
			var n := document.get_node_by_id(each)
			if n == null or document.is_inside_instance(each):
				continue
			var refs := n.prop_refs.duplicate()
			for key in n.prop_refs:
				if n.prop_refs[key] == pid:
					refs.erase(key)
			if refs.size() != n.prop_refs.size():
				document.set_node_props(each, {"prop_refs": refs})
	document.end_batch()
	commit_structure("Remove property", before)


## The property holder for a layer inside a main component (where its
## bindings point), or null when the layer is not inside one.
func get_binding_holder(layer: DesignNode) -> DesignNode:
	if layer == null or layer.is_component() or layer.is_component_set() or document.is_inside_instance(layer.id):
		return null
	var comp := document.get_component_ancestor(layer.id)
	return document.get_props_holder(comp) if comp else null


## Layer keys a layer inside a main component can bind to a property:
## visibility always, text for text layers, the main component for nested
## instances.
static func bindable_keys(layer: DesignNode) -> Array:
	var out := ["visible"]
	if layer.type == DesignNode.TYPE_TEXT:
		out.append("text")
	if layer.is_instance():
		out.append("component_id")
	return out


## Binds `key` ("visible", "text" or "component_id") of a layer inside a
## main component to property `pid` ("" unbinds). The layer takes the
## property's default value.
func bind_component_property(layer_id: String, key: String, pid: String) -> void:
	var layer := document.get_node_by_id(layer_id)
	var holder := get_binding_holder(layer)
	if holder == null or not bindable_keys(layer).has(key):
		return
	var refs := layer.prop_refs.duplicate()
	var props := {}
	if pid == "":
		refs.erase(key)
	else:
		var def := DesignDocument.find_prop_def(holder.component_props, pid)
		if def.is_empty() or DesignNode.PROP_TARGET_KEYS[def["type"]] != key:
			return
		refs[key] = pid
		props[key] = def["default"]
	props["prop_refs"] = refs
	var before := capture()
	document.set_node_props(layer_id, props)
	commit_structure("Apply property" if pid != "" else "Detach property", before)


## Creates a property from a layer inside a main component (its name and
## current value) and binds the layer's `key` to it, as one undo step.
## Returns the property id.
func create_bound_property(layer_id: String, key: String) -> String:
	var layer := document.get_node_by_id(layer_id)
	var holder := get_binding_holder(layer)
	if holder == null or not bindable_keys(layer).has(key):
		return ""
	var type := ""
	for t in DesignNode.PROP_TARGET_KEYS:
		if DesignNode.PROP_TARGET_KEYS[t] == key:
			type = t
	var value: Variant = layer.visible if key == "visible" else (layer.text if key == "text" else layer.component_id)
	var base := layer.name if layer.name != "" else "Property"
	var prop_name := base
	var n := 2
	while holder.component_props.any(func(d): return d["name"] == prop_name):
		prop_name = "%s %d" % [base, n]
		n += 1
	var pid := DesignNode.generate_id()
	var props: Array = holder.component_props.duplicate(true)
	props.append({"id": pid, "name": prop_name, "type": type, "default": value})
	var refs := layer.prop_refs.duplicate()
	refs[key] = pid
	var before := capture()
	document.begin_batch()
	document.set_node_props(holder.id, {"component_props": props})
	document.set_node_props(layer_id, {"prop_refs": refs})
	document.end_batch()
	commit_structure("Create property", before)
	return pid


## The value instance `inst` uses for property `def`: the value it picked,
## else the default. For a text or boolean property, a bound layer changed
## directly inside the instance shows its own value.
func get_instance_prop_value(inst: DesignNode, def: Dictionary) -> Variant:
	var value: Variant = inst.prop_values.get(def["id"], def["default"])
	var key: String = DesignNode.PROP_TARGET_KEYS[def["type"]]
	if key == "component_id":
		for each in document.get_descendant_ids(inst.id):
			var n := document.get_node_by_id(each)
			if n.prop_refs.get(key) == def["id"] and n.is_instance():
				return n.component_id
		return value
	for each in document.get_descendant_ids(inst.id):
		var n := document.get_node_by_id(each)
		if n.prop_refs.get(key) == def["id"]:
			return n.visible if key == "visible" else n.text
	return value


## Sets the value instance `inst_id` uses for component property `pid`, as
## one undo step. Bound layers inside it drop their own changes to the bound
## key so the value shows.
func set_instance_property(inst_id: String, pid: String, value: Variant) -> void:
	var inst := document.get_node_by_id(inst_id)
	if inst == null or not inst.is_instance():
		return
	var before := capture()
	document.begin_batch()
	for each in document.get_descendant_ids(inst_id):
		var n := document.get_node_by_id(each)
		var ov := n.overrides.duplicate()
		for key in n.prop_refs:
			if n.prop_refs[key] == pid:
				ov.erase(key)
		if ov.size() != n.overrides.size():
			document.set_node_props(each, {"overrides": ov})
	var values := inst.prop_values.duplicate()
	values[pid] = value
	document.set_node_props(inst_id, {"prop_values": values})
	document.end_batch()
	commit_structure("Change property", before)


## The component set the main component of instance `inst` belongs to, or null.
func get_instance_set(inst: DesignNode) -> DesignNode:
	if inst == null or not inst.is_instance():
		return null
	return document.get_component_set_of(document.get_node_anywhere(inst.component_id))


## Switches instance `inst_id` to the variant of its set that has `value`
## for variant property `prop_name` (and otherwise its current values, as
## far as a variant has them).
func set_instance_variant(inst_id: String, prop_name: String, value: String) -> void:
	var inst := document.get_node_by_id(inst_id)
	var set_node := get_instance_set(inst)
	if set_node == null:
		return
	var values := document.get_variant_values(set_node, document.get_node_anywhere(inst.component_id))
	values[prop_name] = value
	var variant := document.find_variant(set_node, values, prop_name)
	if variant:
		swap_instance(inst_id, variant.id, "Change variant")


## True when instance `inst` may be swapped for component `comp_id`.
func can_swap_instance(inst: DesignNode, comp_id: String) -> bool:
	var comp := document.resolve_component(comp_id)
	if inst == null or not inst.is_instance() or comp == null:
		return false
	if document.find_page_of(comp.id) == document.current_page and (comp.id == inst.id or document.is_ancestor_of(comp.id, inst.id)):
		return false
	return true


## Swaps instance `inst_id` for an instance of another main component (a
## component set means its default variant). Layers with the same name and
## place keep their changes, as do the instance's own.
func swap_instance(inst_id: String, comp_id: String, action := "Swap instance") -> void:
	var inst := document.get_node_by_id(inst_id)
	if not can_swap_instance(inst, comp_id):
		return
	var comp := document.resolve_component(comp_id)
	if comp.id == inst.component_id:
		return
	var before := capture()
	document.begin_batch()
	_remap_sources(inst, comp)
	document.set_node_props(inst_id, {"component_id": comp.id})
	document.end_batch()
	commit_structure(action, before)


## Points the layers inside `inst` at the layers they will copy once it is
## an instance of `comp` (see DesignDocument.remap_instance_sources()).
func _remap_sources(inst: DesignNode, comp: DesignNode) -> void:
	document.remap_instance_sources(inst, comp)


## Every layer below `root_id` on the active page by its path of names.
func _name_paths(root_id: String) -> Dictionary:
	return document.name_paths(root_id)


## What an instance can be swapped for (and the choices of an instance swap
## property): every standalone main component and every component set, as
## one entry each, {"id", "name"}, sorted by name.
func get_swap_choices() -> Array:
	var out := []
	for page in document.pages:
		for node in page.nodes:
			if node.is_component_set() or (node.is_component() and not (page.by_id.has(node.parent_id) and page.by_id[node.parent_id].is_component_set())):
				out.append({"id": node.id, "name": node.name})
	out.sort_custom(func(a, b): return a["name"].naturalnocasecmp_to(b["name"]) < 0)
	return out


## The name a main component goes by in menus: its set's name for a variant.
func component_display_name(id: String) -> String:
	var node := document.get_node_anywhere(id)
	if node == null:
		return ""
	var set_node := document.get_component_set_of(node)
	return set_node.name if set_node else node.name
