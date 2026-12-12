class_name PrototypePlayer
extends RefCounted
## Plays a prototype: which frame is on screen, the overlays over it, the
## history Back returns through, scroll positions and the triggers that fire
## as the pointer and keyboard are used. Present mode (PresentView) draws what
## this says and animates the changes; this class has no drawing of its own,
## so the whole behaviour runs headless in tests.
##
## It plays a private copy of the document (see copy_page_into()), so
## scrolling, smart animate, variant changes and variable actions can change
## layers without touching the open document. Interactive components (Change
## to) switch instances to another variant with the document's own instance
## syncing, turned on just for the switch; variables live in the copy's
## library, and setting one writes the new value into every layer bound to
## it.
## Scrolling moves a frame's children (all but those fixed in place) and
## remembers the offset per frame.
##
## Positions in "viewport" coordinates are relative to the top-left corner of
## the screen: the device when one is set, otherwise the frame on screen.

## The frame on screen changed. change: {"kind": "start" | "navigate" |
## "back", "from": id, "to": id, "interaction": the transition to play}.
signal screen_changed(change: Dictionary)
## An overlay opened, closed or was swapped. change: {"kind": "open" |
## "close" | "swap", "frame": id, "old_frame": id (swap), "interaction"}.
signal overlays_changed(change: Dictionary)
## A frame scrolled (to animate: {"frame", "from", "to", "interaction"}).
signal scroll_requested(change: Dictionary)
signal link_requested(url: String)
## An instance switched variant: {"instance": id, "from": component id,
## "to": component id, "interaction", "before": the instance's layers before
## the switch, for smart animate (see prepare_variant_smart())}.
signal variant_changed(change: Dictionary)
## A variable's value or a page's variable mode changed.
signal variables_changed
## A click landed where nothing happens: show where the hotspots are.
signal hint_requested

var document: DesignDocument
## The device size, or ZERO to use each frame's own size.
var device_size := Vector2.ZERO
var start_frame := ""
## The frame on screen.
var current := ""
## Earlier screens, oldest first: {"frame", "interaction"}.
var history: Array = []
## Open overlays, bottom first: {"frame", "interaction", "position"
## (viewport), "source"}.
var overlays: Array = []
## Frame id -> how far it is scrolled.
var scroll := {}
## Milliseconds since the prototype started (advanced by tick()).
var clock := 0.0
var _originals := {}
## Momentary interactions to undo when their hover or press ends:
## {"node", "trigger", "undo": "back" | "close", "frame"}.
var _momentary: Array = []
## Pending After delay interactions: {"at", "node", "interaction", "root"}.
var _timers: Array = []
var _hovered: Array = []
var _pressed: Array = []
## The document as it was when playing started (for restart()).
var _initial_pages: Array = []
var _initial_library := {}
## Undo records of the actions the last perform() ran (for momentary
## triggers): {"undo": "back" | "close" | "variant", ...}.
var _records: Array = []
## Actions run by the current perform() (guards against runaway chains).
var _budget := 0
const ACTION_BUDGET := 256


## Fills `target` (an empty document) with a copy of `source` for playing,
## with `source`'s active page active: every page (so instances can switch to
## variants kept on other pages) and the library. Images are shared, not
## copied.
static func copy_page_into(target: DesignDocument, source: DesignDocument) -> void:
	var taken := {}
	var copies: Array[DesignPage] = []
	var active: DesignPage = null
	for p in source.pages:
		var page := DesignPage.from_dict(p.to_dict(), taken)
		page.id = p.id
		copies.append(page)
		if p == source.current_page:
			active = page
	target.sync_enabled = false
	# Playing changes layers directly, so the copy keeps no derived data.
	target.caches_enabled = false
	target.library = DesignLibrary.new()
	target.library.load_dict(source.library.to_dict())
	target.pages = copies
	target.current_page = active
	target.images = source.images
	target._image_sizes = source._image_sizes
	target._textures = source._textures
	target.reset.emit()
	target.changed.emit()


## Frames in reading order: rows top to bottom (frames whose vertical spans
## overlap share a row), left to right within a row.
static func reading_order(frames: Array) -> Array:
	var sorted := frames.duplicate()
	sorted.sort_custom(func(a, b): return a.get_bounds().position.y < b.get_bounds().position.y)
	var rows := []
	for f in sorted:
		var r: Rect2 = f.get_bounds()
		var placed := false
		for row in rows:
			if r.position.y < row["bottom"] and r.end.y > row["top"]:
				row["items"].append(f)
				row["bottom"] = maxf(row["bottom"], r.end.y)
				placed = true
				break
		if not placed:
			rows.append({"top": r.position.y, "bottom": r.end.y, "items": [f]})
	var out := []
	for row in rows:
		var items: Array = row["items"]
		items.sort_custom(func(a, b): return a.get_bounds().position.x < b.get_bounds().position.x)
		out.append_array(items)
	return out


func _init(p_document: DesignDocument, device := Vector2.ZERO) -> void:
	document = p_document
	device_size = device
	for node in document.nodes:
		_originals[node.id] = node.to_dict()
	for page in document.pages:
		_initial_pages.append(page.to_dict())
	_initial_library = document.library.to_dict()


# --- Screens ----------------------------------------------------------------

## Top-level frames in the order the arrow keys step through them.
func screens() -> Array:
	return reading_order(document.nodes.filter(func(n): return n.is_frame() and document.is_top_level(n) and document.is_effectively_visible(n)))


func start(frame_id: String) -> void:
	start_frame = frame_id
	_show_fresh(frame_id)
	screen_changed.emit({"kind": "start", "from": "", "to": frame_id, "interaction": Prototype.normalize({})})


## Back to the flow's first frame with nothing remembered: layers, variants,
## variable values and modes as they were in the file.
func restart() -> void:
	var active := document.current_page.id
	var taken := {}
	var copies: Array[DesignPage] = []
	var current_copy: DesignPage = null
	for data in _initial_pages:
		var page := DesignPage.from_dict(data, taken)
		page.id = str(data.get("id", page.id))
		copies.append(page)
		if page.id == active:
			current_copy = page
	document.pages = copies
	document.current_page = current_copy if current_copy else copies[0]
	document.library = DesignLibrary.new()
	document.library.load_dict(_initial_library)
	scroll.clear()
	_timers.clear()
	document.reset.emit()
	document.changed.emit()
	variables_changed.emit()
	start(start_frame)


func _show_fresh(frame_id: String) -> void:
	current = frame_id
	history.clear()
	overlays.clear()
	_momentary.clear()
	_hovered.clear()
	_pressed.clear()
	_reschedule()


## The size of the screen: the device, or the frame on screen.
func viewport_size() -> Vector2:
	if device_size != Vector2.ZERO:
		return device_size
	var node := document.get_node_by_id(current)
	return node.size if node else Vector2.ZERO


## Every frame showing, bottom first: the screen, then the overlays.
func visible_roots() -> Array:
	var out := [current] if current != "" else []
	for o in overlays:
		out.append(o["frame"])
	return out


## Where `root` (the screen or an overlay) sits in the viewport.
func root_offset(root: String) -> Vector2:
	for o in overlays:
		if o["frame"] == root:
			return o["position"]
	return Vector2.ZERO


func navigate(dest: String, interaction: Dictionary) -> bool:
	var node := document.get_node_by_id(dest)
	if node == null or not node.is_frame():
		return false
	var from := current
	overlays.clear()
	history.append({"frame": from, "interaction": interaction})
	if not bool(interaction.get("preserve_scroll", false)):
		reset_scroll_in(dest)
	if bool(interaction.get("reset_components", false)):
		reset_components_in(dest)
	current = dest
	_reschedule()
	screen_changed.emit({"kind": "navigate", "from": from, "to": dest, "interaction": interaction})
	return true


## Steps one screen along reading order (the arrow keys).
func step(offset: int) -> bool:
	var list := screens()
	var i := -1
	for k in list.size():
		if list[k].id == current:
			i = k
	if list.is_empty():
		return false
	var j := clampi(i + offset, 0, list.size() - 1) if i >= 0 else 0
	if list[j].id == current:
		return false
	return navigate(list[j].id, Prototype.normalize({"action": Prototype.NAVIGATE}))


## Closes the top overlay, or returns to the previous screen.
func back() -> bool:
	if not overlays.is_empty():
		return close_overlay()
	if history.is_empty():
		return false
	var entry: Dictionary = history.pop_back()
	var from := current
	current = entry["frame"]
	_reschedule()
	screen_changed.emit({"kind": "back", "from": from, "to": current, "interaction": Prototype.reverse_transition(entry["interaction"])})
	return true


# --- Overlays ---------------------------------------------------------------

## Where an overlay of `frame_size` opens, in viewport coordinates.
## `source_rect` is the layer that opened it (for manual placement).
func overlay_position(interaction: Dictionary, frame_size: Vector2, source_rect: Rect2) -> Vector2:
	var view := viewport_size()
	var free := view - frame_size
	match str(interaction.get("overlay_position", Prototype.OVERLAY_CENTER)):
		Prototype.OVERLAY_TOP_LEFT:
			return Vector2.ZERO
		Prototype.OVERLAY_TOP_CENTER:
			return Vector2(free.x * 0.5, 0)
		Prototype.OVERLAY_TOP_RIGHT:
			return Vector2(free.x, 0)
		Prototype.OVERLAY_BOTTOM_LEFT:
			return Vector2(0, free.y)
		Prototype.OVERLAY_BOTTOM_CENTER:
			return Vector2(free.x * 0.5, free.y)
		Prototype.OVERLAY_BOTTOM_RIGHT:
			return free
		Prototype.OVERLAY_MANUAL:
			var off: Array = interaction.get("overlay_offset", [0, 0])
			return source_rect.position + Vector2(float(off[0]), float(off[1]))
	return (free * 0.5).round()


## The bounds of layer `id` in viewport coordinates (within its root).
func viewport_rect(id: String) -> Rect2:
	var node := document.get_node_by_id(id)
	if node == null:
		return Rect2()
	var root := _root_of(id)
	var root_node := document.get_node_by_id(root)
	var b := node.get_bounds()
	if root_node == null:
		return b
	b.position += root_offset(root) - root_node.position
	return b


func open_overlay(dest: String, interaction: Dictionary, source_id := "") -> bool:
	var node := document.get_node_by_id(dest)
	if node == null or not node.is_frame() or dest == current or visible_roots().has(dest):
		return false
	reset_scroll_in(dest)
	var pos := overlay_position(interaction, node.size, viewport_rect(source_id))
	overlays.append({"frame": dest, "interaction": interaction, "position": pos, "source": source_id})
	_reschedule()
	overlays_changed.emit({"kind": "open", "frame": dest, "interaction": interaction})
	return true


## Replaces the top overlay (or, with none open, the screen).
func swap_overlay(dest: String, interaction: Dictionary, source_id := "") -> bool:
	if overlays.is_empty():
		return navigate(dest, interaction)
	var node := document.get_node_by_id(dest)
	if node == null or not node.is_frame() or visible_roots().has(dest):
		return false
	var top: Dictionary = overlays[overlays.size() - 1]
	reset_scroll_in(dest)
	var old: String = top["frame"]
	var pos := overlay_position(interaction, node.size, viewport_rect(source_id))
	overlays[overlays.size() - 1] = {"frame": dest, "interaction": interaction, "position": pos, "source": source_id}
	_reschedule()
	overlays_changed.emit({"kind": "swap", "frame": dest, "old_frame": old, "interaction": interaction})
	return true


## Closes the overlay `frame` (the top one when "").
func close_overlay(frame := "", interaction := {}) -> bool:
	if overlays.is_empty():
		return false
	var index := overlays.size() - 1
	if frame != "":
		index = -1
		for i in overlays.size():
			if overlays[i]["frame"] == frame:
				index = i
		if index < 0:
			return false
	var entry: Dictionary = overlays[index]
	overlays.remove_at(index)
	_reschedule()
	var played: Dictionary = interaction if not interaction.is_empty() else Prototype.reverse_transition(entry["interaction"])
	overlays_changed.emit({"kind": "close", "frame": entry["frame"], "interaction": played})
	return true


# --- Scrolling --------------------------------------------------------------

func _top_level(frame: DesignNode) -> bool:
	return document.is_top_level(frame)


## Axes `frame` scrolls along: [horizontal, vertical]. Top-level frames
## taller than the device always scroll vertically.
func scroll_axes(frame: DesignNode) -> Array:
	var o := frame.overflow
	var h := o == Prototype.OVERFLOW_HORIZONTAL or o == Prototype.OVERFLOW_BOTH
	var v := o == Prototype.OVERFLOW_VERTICAL or o == Prototype.OVERFLOW_BOTH
	if _top_level(frame) and device_size != Vector2.ZERO:
		v = true
	return [h, v]


## How far `frame` can scroll on each axis (it starts at zero).
func scroll_range(frame_id: String) -> Vector2:
	var frame := document.get_node_by_id(frame_id)
	if frame == null or not frame.is_frame():
		return Vector2.ZERO
	var offset: Vector2 = scroll.get(frame_id, Vector2.ZERO)
	var visible := frame.size
	var end := frame.size
	if _top_level(frame) and device_size != Vector2.ZERO:
		visible = visible.min(device_size)
	for child in document.get_children(frame_id):
		if child.scroll_fixed or not child.visible:
			continue
		var b: Rect2 = child.get_bounds()
		end = end.max(b.end - frame.position + offset)
	var axes := scroll_axes(frame)
	var out := (end - visible).max(Vector2.ZERO)
	return Vector2(out.x if axes[0] else 0.0, out.y if axes[1] else 0.0)


func get_scroll(frame_id: String) -> Vector2:
	return scroll.get(frame_id, Vector2.ZERO)


## Scrolls `frame_id` to `offset` (clamped). Returns the offset reached.
func set_scroll(frame_id: String, offset: Vector2) -> Vector2:
	var frame := document.get_node_by_id(frame_id)
	if frame == null:
		return Vector2.ZERO
	var target := offset.clamp(Vector2.ZERO, scroll_range(frame_id))
	var now: Vector2 = scroll.get(frame_id, Vector2.ZERO)
	var delta := target - now
	if delta == Vector2.ZERO:
		return now
	for child in document.get_children(frame_id):
		if not child.scroll_fixed:
			document._translate_subtree(child, -delta)
	if target == Vector2.ZERO:
		scroll.erase(frame_id)
	else:
		scroll[frame_id] = target
	document.changed.emit()
	return target


## Scrolls the innermost frame in `chain` (innermost first) that can still
## move along `delta`. Returns true if anything scrolled.
func scroll_by(chain: Array, delta: Vector2) -> bool:
	for id in chain:
		var node := document.get_node_by_id(id)
		if node == null or not node.is_frame():
			continue
		var range := scroll_range(id)
		if range == Vector2.ZERO:
			continue
		var now := get_scroll(id)
		var reached := set_scroll(id, now + delta)
		if reached != now:
			return true
	return false


## Puts every frame inside `root` (and `root`) back at the top.
func reset_scroll_in(root: String) -> void:
	var ids := [root] + document.get_descendant_ids(root)
	var changed := false
	# Innermost first, so each frame measures its own children at rest.
	ids.reverse()
	for id in ids:
		if scroll.has(id):
			set_scroll(id, Vector2.ZERO)
			changed = true
	if changed:
		document.changed.emit()


## The scrolling frame that `target_id` sits in, and the offset that brings
## the target to the frame's top-left corner (plus the interaction's
## offset). {} when no frame around it scrolls.
func scroll_target(target_id: String, interaction: Dictionary) -> Dictionary:
	var target := document.get_node_by_id(target_id)
	if target == null:
		return {}
	for a in document.get_ancestors(target_id):
		if not a.is_frame() or scroll_range(a.id) == Vector2.ZERO:
			continue
		var now := get_scroll(a.id)
		var off: Array = interaction.get("scroll_offset", [0, 0])
		var want: Vector2 = target.get_bounds().position - a.position + now - Vector2(float(off[0]), float(off[1]))
		var axes := scroll_axes(a)
		if not axes[0]:
			want.x = now.x
		if not axes[1]:
			want.y = now.y
		want = want.clamp(Vector2.ZERO, scroll_range(a.id))
		return {"frame": a.id, "from": now, "to": want}
	return {}


func scroll_to(target_id: String, interaction: Dictionary) -> bool:
	var t := scroll_target(target_id, interaction)
	if t.is_empty() or t["from"] == t["to"]:
		return false
	t["interaction"] = interaction
	if Prototype.transition_time(interaction) <= 0.0:
		set_scroll(t["frame"], t["to"])
	scroll_requested.emit(t)
	return true


# --- Picking ----------------------------------------------------------------

## The top-level frame (screen or overlay) that layer `id` belongs to.
func _root_of(id: String) -> String:
	var node := document.get_node_by_id(id)
	if node == null:
		return id
	for each in [node] + document.get_ancestors(id):
		if each.is_frame() and document.is_top_level(each):
			return each.id
	var ancestors := document.get_ancestors(id)
	return ancestors[ancestors.size() - 1].id if not ancestors.is_empty() else id


## Layers under `point` (document coordinates) inside `root`, innermost
## first and ending with `root`; [] when the point misses it. Children of a
## clipping frame only count inside the frame.
func pick(root: String, point: Vector2) -> Array:
	var node := document.get_node_by_id(root)
	if node == null or not node.visible:
		return []
	var child_map := document.get_child_map()
	var chain := _pick_in(node, child_map, point)
	return chain


func _pick_in(node: DesignNode, child_map: Dictionary, point: Vector2) -> Array:
	if not node.visible:
		return []
	var inside := node.hit_test(point, 0.0) if not node.is_group() else false
	if node.is_frame() and node.clip_content and not inside:
		return []
	var kids: Array = child_map.get(node.id, [])
	for i in range(kids.size() - 1, -1, -1):
		var sub := _pick_in(kids[i], child_map, point)
		if not sub.is_empty():
			sub.append(node.id)
			return sub
	return [node.id] if inside else []


## The overlay or screen the point (viewport coordinates) lands on, top
## first, and the document point inside it: {"root", "point"}, or {} when it
## lands outside every frame.
func root_at(viewport_point: Vector2) -> Dictionary:
	var roots := visible_roots()
	for i in range(roots.size() - 1, -1, -1):
		var node := document.get_node_by_id(roots[i])
		if node == null:
			continue
		var p := viewport_point - root_offset(roots[i]) + node.position
		if Rect2(node.position, node.size).has_point(p):
			return {"root": roots[i], "point": p}
	return {}


## The chain of layers under a viewport point (innermost first).
func chain_at(viewport_point: Vector2) -> Array:
	var hit := root_at(viewport_point)
	if hit.is_empty():
		return []
	return pick(hit["root"], hit["point"])


# --- Triggers ---------------------------------------------------------------

## The innermost layer in `chain` with an interaction for `trigger`:
## {"node": id, "interaction"}, or {}.
func handler(chain: Array, trigger: String) -> Dictionary:
	for id in chain:
		var node := document.get_node_by_id(id)
		if node == null:
			continue
		for i in node.interactions:
			if i["trigger"] == trigger:
				return {"node": id, "interaction": i}
	return {}


## Layers that react to the pointer in the frames on screen (the hotspots
## shown when a click lands on nothing), as viewport rects.
func hotspots() -> Array:
	var out := []
	for root in visible_roots():
		for id in [root] + document.get_descendant_ids(root):
			var node := document.get_node_by_id(id)
			if node and node.visible and document.is_effectively_visible(node) and node.interactions.any(func(i): return i["trigger"] != Prototype.AFTER_DELAY and i["trigger"] != Prototype.KEY):
				out.append(viewport_rect(id))
	return out


## Runs an interaction's actions in order. Returns true if something
## happened. The undo records of what ran are left in _records.
func perform(node_id: String, interaction: Dictionary) -> bool:
	_records = []
	_budget = ACTION_BUDGET
	return run_actions(node_id, Prototype.actions_of(interaction))


## Runs `actions` (for the layer `node_id`) one after another.
func run_actions(node_id: String, actions: Array) -> bool:
	var done := false
	for a in actions:
		if _budget <= 0:
			break
		_budget -= 1
		done = run_action(node_id, a) or done
	return done


## Runs one action. Returns true if something happened.
func run_action(node_id: String, interaction: Dictionary) -> bool:
	var dest := str(interaction.get("destination", ""))
	match str(interaction.get("action", Prototype.NONE)):
		Prototype.NAVIGATE:
			if navigate(dest, interaction):
				_records.append({"undo": "back", "frame": current})
				return true
			return false
		Prototype.BACK:
			return back()
		Prototype.SCROLL_TO:
			return scroll_to(dest, interaction)
		Prototype.OPEN_LINK:
			var url := str(interaction.get("url", "")).strip_edges()
			if url == "":
				return false
			if not (url.begins_with("http://") or url.begins_with("https://") or url.begins_with("mailto:")):
				url = "https://" + url
			link_requested.emit(url)
			return true
		Prototype.OPEN_OVERLAY:
			if open_overlay(dest, interaction, node_id):
				_records.append({"undo": "close", "frame": overlays[overlays.size() - 1]["frame"]})
				return true
			return false
		Prototype.SWAP_OVERLAY:
			var had_overlay := not overlays.is_empty()
			if swap_overlay(dest, interaction, node_id):
				if had_overlay:
					_records.append({"undo": "close", "frame": overlays[overlays.size() - 1]["frame"]})
				else:
					_records.append({"undo": "back", "frame": current})
				return true
			return false
		Prototype.CLOSE_OVERLAY:
			var root := _root_of(node_id)
			return close_overlay(root if overlays.any(func(o): return o["frame"] == root) else "", interaction)
		Prototype.CHANGE_TO:
			return change_to(node_id, dest, interaction)
		Prototype.SET_VARIABLE:
			return set_variable(node_id, str(interaction.get("variable", "")), str(interaction.get("value", "")))
		Prototype.SET_VARIABLE_MODE:
			return set_variable_mode(str(interaction.get("collection", "")), str(interaction.get("mode", "")))
		Prototype.CONDITIONAL:
			var met := PrototypeExpression.truthy(evaluate(node_id, str(interaction.get("condition", ""))))
			return run_actions(node_id, interaction.get("if_actions" if met else "else_actions", []))
	return false


# --- Interactive components -------------------------------------------------

## The instance that a Change to on layer `node_id` switches to variant
## `variant_id`: the nearest instance (the layer itself or one around it)
## of a variant in the same component set. null when there is none.
func variant_instance_for(node_id: String, variant_id: String) -> DesignNode:
	var variant := document.get_node_anywhere(variant_id)
	var node := document.get_node_by_id(node_id)
	if variant == null or not variant.is_component() or node == null:
		return null
	var set_node := document.get_component_set_of(variant)
	for each in [node] + document.get_ancestors(node_id):
		if not each.is_instance():
			continue
		var main := document.get_node_anywhere(each.component_id)
		if main == null:
			continue
		if main.id == variant_id or (set_node != null and document.get_component_set_of(main) == set_node):
			return each
	return null


## Change to: switches the instance that layer `node_id` belongs to over to
## variant `variant_id`. Returns true if it changed.
func change_to(node_id: String, variant_id: String, interaction := {}) -> bool:
	var inst := variant_instance_for(node_id, variant_id)
	if inst == null or inst.component_id == variant_id:
		return false
	var old := inst.component_id
	var before := capture_layers(inst.id)
	switch_variant(inst.id, variant_id)
	_records.append({"undo": "variant", "instance": inst.id, "component": old, "to": variant_id, "interaction": interaction})
	variant_changed.emit({"instance": inst.id, "from": old, "to": variant_id,
		"interaction": interaction if not interaction.is_empty() else Prototype.normalize_action({}), "before": before})
	return true


## Makes instance `inst_id` an instance of `variant_id`, keeping changes on
## layers that share a name (as the design panel's variant menus do), and
## schedules the After delay interactions of the variant it now shows.
func switch_variant(inst_id: String, variant_id: String) -> void:
	var inst := document.get_node_by_id(inst_id)
	var variant := document.get_node_anywhere(variant_id)
	if inst == null or variant == null:
		return
	document.sync_enabled = true
	document.begin_batch()
	document.remap_instance_sources(inst, variant)
	document.set_node_props(inst_id, {"component_id": variant_id})
	document.end_batch()
	document.sync_enabled = false
	# Scroll offsets inside the old variant's layers no longer apply.
	for id in [inst_id] + document.get_descendant_ids(inst_id):
		if id != inst_id:
			scroll.erase(id)
	var inside := {}
	for id in [inst_id] + document.get_descendant_ids(inst_id):
		inside[id] = true
	_timers = _timers.filter(func(t): return not inside.has(t["node"]) and document.get_node_by_id(t["node"]) != null)
	_reschedule()
	document.changed.emit()


## Puts the interactive components inside `root` back to the variants they
## had when playing started (Navigate to with Reset component state).
func reset_components_in(root: String) -> void:
	var guard := 0
	var changed := true
	while changed and guard < 64:
		changed = false
		guard += 1
		for id in [root] + document.get_descendant_ids(root):
			var node := document.get_node_by_id(id)
			if node == null or not node.is_instance() or not _originals.has(id):
				continue
			var first := str(_originals[id].get("component_id", ""))
			if first != "" and first != node.component_id and document.get_node_anywhere(first) != null:
				switch_variant(id, first)
				changed = true
				break


## Smart animate data for the layers of `root` (and `root`): name path ->
## absolute properties. Paths are "" for `root` itself.
func capture_layers(root: String) -> Dictionary:
	var out := {}
	var node := document.get_node_by_id(root)
	if node == null:
		return out
	out[""] = _abs_props(node)
	var paths := document.name_paths(root)
	for path in paths:
		var n := document.get_node_by_id(paths[path])
		if n:
			out[path] = _abs_props(n)
	return out


func _abs_props(node: DesignNode) -> Dictionary:
	return {"x": node.position.x, "y": node.position.y, "width": node.size.x, "height": node.size.y,
		"rotation": node.rotation, "opacity": node.opacity, "corner_radius": node.corner_radius,
		"fill": node.fill, "solid": node.fills.size() == 1 and node.fills[0].get("type") == Paint.SOLID}


## How a variant change animates: layers of the new variant with the same
## name path as one in `before` (see capture_layers()) move, resize and fade
## from their old values; the rest fade in. `transition` is Dissolve (only
## colour and opacity change) or Smart animate.
func prepare_variant_smart(inst_id: String, before: Dictionary, transition: String) -> Dictionary:
	var pairs := []
	var appearing := []
	var node := document.get_node_by_id(inst_id)
	if node == null:
		return {"pairs": [], "appearing": []}
	var paths := {"": inst_id}
	paths.merge(document.name_paths(inst_id))
	for path in paths:
		var n := document.get_node_by_id(paths[path])
		if n == null:
			continue
		var b := _abs_props(n)
		if before.has(path):
			var a: Dictionary = before[path].duplicate()
			if transition != Prototype.SMART_ANIMATE:
				for k in ["x", "y", "width", "height", "rotation", "corner_radius"]:
					a[k] = b[k]
			pairs.append({"id": n.id, "a": a, "b": b})
		else:
			appearing.append({"id": n.id, "opacity": n.opacity})
	return {"pairs": pairs, "appearing": appearing}


## Applies variant-change progress `t` (eased; may overshoot). At t = 1
## every layer is exactly as the new variant has it.
func apply_variant_smart(plan: Dictionary, t: float) -> void:
	for p in plan["pairs"]:
		var node := document.get_node_by_id(p["id"])
		if node == null:
			continue
		var a: Dictionary = p["a"]
		var b: Dictionary = p["b"]
		var props := {}
		var tt := t if t < 1.0 else 1.0
		for k in ["x", "y", "width", "height", "rotation", "corner_radius"]:
			props[k] = lerpf(float(a[k]), float(b[k]), tt)
		props["width"] = maxf(0.0, props["width"])
		props["height"] = maxf(0.0, props["height"])
		if node.type == DesignNode.TYPE_TEXT or node.is_group():
			props.erase("width")
			props.erase("height")
		if node.type == DesignNode.TYPE_LINE:
			props.erase("rotation")
		props["opacity"] = clampf(lerpf(float(a["opacity"]), float(b["opacity"]), tt), 0.0, 1.0)
		if a["solid"] and b["solid"]:
			props["fill"] = (a["fill"] as Color).lerp(b["fill"], clampf(tt, 0.0, 1.0))
		_apply_raw(node, props)
	for entry in plan["appearing"]:
		var node := document.get_node_by_id(entry["id"])
		if node:
			node.opacity = float(entry["opacity"]) * clampf(t, 0.0, 1.0)
	document.changed.emit()


# --- Variables --------------------------------------------------------------

## The value of expression `text` as layer `node_id` sees it (its modes pick
## the variables' values), or null.
func evaluate(node_id: String, text: String) -> Variant:
	var node := document.get_node_by_id(node_id)
	var lib := document.library
	return PrototypeExpression.evaluate(text, func(ref: String) -> Variant:
		var v := lib.get_variable(ref)
		if v.is_empty():
			v = find_variable(ref)
		if v.is_empty():
			return null
		var value: Variant = document.resolve_for(node, v["id"]) if node else lib.resolve(v["id"], func(c): return str(document.current_page.variable_modes.get(c, "")))
		if value == null:
			return null
		match str(v["type"]):
			DesignLibrary.TYPE_COLOR:
				return DesignLibrary.to_color(value)
			DesignLibrary.TYPE_NUMBER:
				return float(value)
			DesignLibrary.TYPE_BOOLEAN:
				return bool(value)
		return str(value))


## A variable by name ("" when none has it).
func find_variable(variable_name: String) -> Dictionary:
	for v in document.library.variables:
		if v["name"] == variable_name:
			return v
	return {}


## Set variable: gives `variable_id` the value of `expression` in the mode
## that layer `node_id` sees for the variable's collection (so a layer set
## to one mode changes only that mode's value). Returns true if it changed.
func set_variable(node_id: String, variable_id: String, expression: String) -> bool:
	var lib := document.library
	var v := lib.get_variable(variable_id)
	if v.is_empty():
		return false
	var value: Variant = evaluate(node_id, expression)
	if value == null:
		return false
	var type := str(v["type"])
	if type == DesignLibrary.TYPE_NUMBER and not (value is float or value is int):
		if value is bool:
			value = 1.0 if value else 0.0
		elif value is String and (value as String).is_valid_float():
			value = (value as String).to_float()
		else:
			return false
	elif type == DesignLibrary.TYPE_BOOLEAN and not (value is bool):
		value = PrototypeExpression.truthy(value)
	elif type == DesignLibrary.TYPE_COLOR and not (value is Color):
		if not (value is String and Color.html_is_valid(str(value).trim_prefix("#"))):
			return false
		value = Color.html(str(value).trim_prefix("#"))
	elif type == DesignLibrary.TYPE_STRING:
		value = PrototypeExpression._as_text(value)
	var collection := str(v["collection"])
	var node := document.get_node_by_id(node_id)
	var mode := document.mode_for(node, collection) if node else str(document.current_page.variable_modes.get(collection, ""))
	if mode == "" or not lib.has_mode(collection, mode):
		mode = lib.default_mode(collection)
	var clean: Variant = DesignLibrary.clean_value(type, value)
	var values: Dictionary = v["values"]
	if values.get(mode) == clean:
		return false
	values[mode] = clean
	_refresh_variables()
	return true


## Set variable mode: the page (and every layer on it whose mode for
## `collection_id` is Auto) switches to `mode_id`. It stays switched on
## other screens. Returns true if it changed.
func set_variable_mode(collection_id: String, mode_id: String) -> bool:
	if not document.library.has_mode(collection_id, mode_id):
		return false
	var page := document.current_page
	var modes := page.variable_modes.duplicate()
	if str(modes.get(collection_id, document.library.default_mode(collection_id))) == mode_id:
		return false
	modes[collection_id] = mode_id
	page.variable_modes = modes
	_refresh_variables()
	return true


func _refresh_variables() -> void:
	var was := document.sync_enabled
	document.sync_enabled = false
	document.refresh_links(document.nodes.map(func(n): return n.id))
	document.sync_enabled = was
	# Layers bound to a variable may have appeared or gone.
	_reschedule()
	variables_changed.emit()
	document.changed.emit()


## Runs a momentary interaction and remembers how to undo it.
func _perform_momentary(node_id: String, interaction: Dictionary) -> bool:
	if not perform(node_id, interaction):
		return false
	for r in _records:
		var m: Dictionary = r.duplicate()
		m["node"] = node_id
		m["trigger"] = interaction["trigger"]
		_momentary.append(m)
	return true


func _end_momentary(node_id: String, trigger: String) -> void:
	for i in range(_momentary.size() - 1, -1, -1):
		var m: Dictionary = _momentary[i]
		if m["node"] != node_id or m["trigger"] != trigger:
			continue
		_momentary.remove_at(i)
		match str(m["undo"]):
			"close":
				close_overlay(m["frame"])
			"variant":
				var inst := document.get_node_by_id(m["instance"])
				if inst and inst.component_id == m["to"] and document.get_node_anywhere(m["component"]) != null:
					var before := capture_layers(inst.id)
					switch_variant(inst.id, m["component"])
					variant_changed.emit({"instance": inst.id, "from": m["to"], "to": m["component"],
						"interaction": m["interaction"], "before": before})
			_:
				if current == m["frame"]:
					back()


## The pointer moved: fires Mouse enter / Mouse leave and While hovering
## for the layers it entered or left. `chain` is chain_at() for the pointer.
func hover(chain: Array) -> void:
	var left := _hovered.filter(func(id): return not chain.has(id))
	var entered := chain.filter(func(id): return not _hovered.has(id))
	_hovered = chain.duplicate()
	for id in left:
		_end_momentary(id, Prototype.WHILE_HOVERING)
		_fire_own(id, Prototype.MOUSE_LEAVE)
	# Outermost first, so a layer and its parent both react in order.
	entered.reverse()
	for id in entered:
		if not _still_shown(id):
			continue
		var node := document.get_node_by_id(id)
		for i in node.interactions:
			if i["trigger"] == Prototype.MOUSE_ENTER:
				perform(id, i)
				break
		for i in node.interactions:
			if i["trigger"] == Prototype.WHILE_HOVERING:
				_perform_momentary(id, i)
				break


func _fire_own(id: String, trigger: String) -> void:
	var node := document.get_node_by_id(id)
	if node == null or not _still_shown(id):
		return
	for i in node.interactions:
		if i["trigger"] == trigger:
			perform(id, i)
			return


func _still_shown(id: String) -> bool:
	return document.get_node_by_id(id) != null and visible_roots().has(_root_of(id))


## Mouse button pressed over `chain`.
func press(chain: Array) -> bool:
	_pressed = chain.duplicate()
	var done := false
	var h := handler(chain, Prototype.MOUSE_DOWN)
	if not h.is_empty():
		done = perform(h["node"], h["interaction"]) or done
	h = handler(chain, Prototype.WHILE_PRESSING)
	if not h.is_empty() and _still_shown(h["node"]):
		done = _perform_momentary(h["node"], h["interaction"]) or done
	return done or not handler(chain, Prototype.ON_CLICK).is_empty() or not handler(chain, Prototype.MOUSE_UP).is_empty()


## Mouse button released over `chain`: ends While pressing, fires Mouse up
## and, when released over the layer it went down on, On click. Returns
## true if anything reacted; a click on nothing asks for the hotspot hint.
func release(chain: Array) -> bool:
	var pressed := _pressed
	_pressed = []
	var done := false
	for id in pressed:
		if _momentary.any(func(m): return m["node"] == id and m["trigger"] == Prototype.WHILE_PRESSING):
			_end_momentary(id, Prototype.WHILE_PRESSING)
			done = true
	var h := handler(chain, Prototype.MOUSE_UP)
	if not h.is_empty():
		done = perform(h["node"], h["interaction"]) or done
	var click := handler(chain, Prototype.ON_CLICK)
	if not click.is_empty() and pressed.has(click["node"]) and _still_shown(click["node"]):
		done = perform(click["node"], click["interaction"]) or done
	var reacted := done or not handler(pressed, Prototype.MOUSE_DOWN).is_empty()
	if not reacted:
		hint_requested.emit()
	return reacted


## A key went down: runs the first Key/Gamepad interaction for it in the
## top overlay, then lower overlays, then the screen.
func key(keycode: int) -> bool:
	var roots := visible_roots()
	for r in range(roots.size() - 1, -1, -1):
		for id in [roots[r]] + document.get_descendant_ids(roots[r]):
			var node := document.get_node_by_id(id)
			if node == null or not document.is_effectively_visible(node):
				continue
			for i in node.interactions:
				if i["trigger"] == Prototype.KEY and int(i["key"]) == keycode and keycode != 0:
					return perform(id, i)
	return false


# --- After delay -------------------------------------------------------------

func _reschedule() -> void:
	var roots := visible_roots()
	_timers = _timers.filter(func(t): return roots.has(t["root"]) and _root_of(t["node"]) == t["root"])
	var known := {}
	for t in _timers:
		known[t["node"]] = true
	for root in roots:
		for id in [root] + document.get_descendant_ids(root):
			if known.has(id):
				continue
			var node := document.get_node_by_id(id)
			if node == null or not document.is_effectively_visible(node):
				continue
			for i in node.interactions:
				if i["trigger"] == Prototype.AFTER_DELAY:
					_timers.append({"at": clock + float(i["delay"]), "node": id, "interaction": i, "root": root})
					break


## Advances the clock and runs After delay interactions that are due.
func tick(ms: float) -> void:
	clock += ms
	var due := _timers.filter(func(t): return t["at"] <= clock)
	if due.is_empty():
		return
	_timers = _timers.filter(func(t): return t["at"] > clock)
	# Fired timers never repeat on the same showing of a frame: keep a
	# spent marker so _reschedule() leaves the frame alone.
	for t in due:
		_timers.append({"at": INF, "node": t["node"], "interaction": t["interaction"], "root": t["root"]})
	for t in due:
		if _still_shown(t["node"]):
			perform(t["node"], t["interaction"])


# --- Smart animate ----------------------------------------------------------

## Layer name paths below `root` ("Card/Title"), mapped to layer ids.
func _name_paths(root: String) -> Array:
	var out := []
	for id in document.get_descendant_ids(root):
		var names := []
		var n := document.get_node_by_id(id)
		var cursor := n
		while cursor and cursor.id != root:
			names.push_front(cursor.name)
			cursor = document.get_node_by_id(cursor.parent_id)
		out.append({"id": id, "path": "/".join(names)})
	return out


## Pairs layers in `from_root` with layers of the same name and nesting in
## `to_root`: [{"from": id, "to": id}]. Each layer pairs at most once.
func smart_pairs(from_root: String, to_root: String) -> Array:
	var sources := _name_paths(from_root)
	var used := {}
	var out := []
	for t in _name_paths(to_root):
		for s in sources:
			if not used.has(s["id"]) and s["path"] == t["path"]:
				used[s["id"]] = true
				out.append({"from": s["id"], "to": t["id"]})
				break
	return out


## Properties that smart animate tweens, relative to each layer's root.
func _smart_props(id: String, root: String) -> Dictionary:
	var node := document.get_node_by_id(id)
	var root_node := document.get_node_by_id(root)
	var rel := node.position - root_node.position
	return {"x": rel.x, "y": rel.y, "width": node.size.x, "height": node.size.y,
		"rotation": node.rotation, "opacity": node.opacity, "corner_radius": node.corner_radius,
		"fill": node.fill, "solid": node.fills.size() == 1 and node.fills[0].get("type") == Paint.SOLID}


## Everything a smart animate between two screens needs: pairs with their
## start and end values, and the layers that only exist on one side.
func prepare_smart(from_root: String, to_root: String) -> Dictionary:
	var pairs := smart_pairs(from_root, to_root)
	var paired_to := {}
	var paired_from := {}
	for p in pairs:
		p["a"] = _smart_props(p["from"], from_root)
		p["b"] = _smart_props(p["to"], to_root)
		paired_to[p["to"]] = true
		paired_from[p["from"]] = true
	var root_a := _smart_props(from_root, from_root)
	var root_b := _smart_props(to_root, to_root)
	# Both screens as they are now, to put back when the animation ends
	# (variants switched and variables set while playing stay).
	var saved := {}
	var opacities := {}
	for id in [from_root, to_root] + document.get_descendant_ids(from_root) + document.get_descendant_ids(to_root):
		var n := document.get_node_by_id(id)
		if n:
			saved[id] = n.to_dict()
			opacities[id] = n.opacity
	return {
		"saved": saved, "opacities": opacities,
		"from": from_root, "to": to_root, "pairs": pairs,
		"appearing": document.get_descendant_ids(to_root).filter(func(id): return not paired_to.has(id)),
		"leaving": document.get_descendant_ids(from_root).filter(func(id): return not paired_from.has(id)),
		"root_fill": [root_a["fill"], root_b["fill"], root_a["solid"] and root_b["solid"]],
	}


## Applies smart animate progress `t` (eased; may overshoot) to the
## destination screen: paired layers move from their old place to their new
## one, new layers fade in. The source screen is drawn on top showing only
## the layers that leave, fading out (see leaving_alpha()).
func apply_smart(plan: Dictionary, t: float) -> void:
	var to_root := document.get_node_by_id(plan["to"])
	if to_root == null:
		return
	for p in plan["pairs"]:
		var node := document.get_node_by_id(p["to"])
		if node == null:
			continue
		var a: Dictionary = p["a"]
		var b: Dictionary = p["b"]
		var props := {}
		for k in ["x", "y", "width", "height", "rotation", "corner_radius"]:
			props[k] = lerpf(float(a[k]), float(b[k]), t)
		props["x"] += to_root.position.x
		props["y"] += to_root.position.y
		props["width"] = maxf(0.0, props["width"])
		props["height"] = maxf(0.0, props["height"])
		if node.type == DesignNode.TYPE_TEXT or node.is_group():
			props.erase("width")
			props.erase("height")
		if node.type == DesignNode.TYPE_LINE:
			props.erase("rotation")
		props["opacity"] = clampf(lerpf(float(a["opacity"]), float(b["opacity"]), t), 0.0, 1.0)
		if a["solid"] and b["solid"]:
			props["fill"] = (a["fill"] as Color).lerp(b["fill"], clampf(t, 0.0, 1.0))
		_apply_raw(node, props)
	for id in plan["appearing"]:
		var node := document.get_node_by_id(id)
		if node:
			node.opacity = float(plan.get("opacities", {}).get(id, _originals.get(id, {}).get("opacity", 1.0))) * clampf(t, 0.0, 1.0)
	var rf: Array = plan["root_fill"]
	if rf[2]:
		to_root.fill = (rf[0] as Color).lerp(rf[1], clampf(t, 0.0, 1.0))
	document.changed.emit()


## Sets layout-free properties without refitting text or auto layout.
func _apply_raw(node: DesignNode, props: Dictionary) -> void:
	var old_size := node.size
	if props.has("x"):
		node.position = Vector2(props["x"], props["y"])
	if props.has("width"):
		node.size = Vector2(props["width"], props["height"])
		if node.is_vector() and old_size != node.size:
			node._scale_path(old_size)
	if props.has("rotation"):
		node.rotation = props["rotation"]
	node.opacity = props["opacity"]
	node.corner_radius = maxf(0.0, props["corner_radius"])
	if props.has("fill"):
		node.fill = props["fill"]


## Prepares the source screen for the end of a smart animate: paired layers
## and the frame's own fill are hidden, so only leaving layers remain.
func hide_paired_sources(plan: Dictionary) -> void:
	for p in plan["pairs"]:
		var node := document.get_node_by_id(p["from"])
		if node:
			node.visible = false
	var root := document.get_node_by_id(plan["from"])
	if root:
		root.fills = []
		root.strokes = []
		root.effects = []
	document.changed.emit()


const SMART_KEYS := ["x", "y", "width", "height", "rotation", "opacity", "corner_radius", "fills", "strokes", "effects", "visible", "points"]


## Puts both screens of a smart animate back as they were before it.
func finish_smart(plan: Dictionary) -> void:
	var saved: Dictionary = plan.get("saved", {})
	for id in saved:
		var node := document.get_node_by_id(id)
		if node == null:
			continue
		# Only what smart animate touches: a variant switched or a variable
		# set during the animation keeps its effect.
		var props := {}
		for k in SMART_KEYS:
			if saved[id].has(k):
				props[k] = saved[id][k]
		node.apply_dict(props, false)
	document.changed.emit()


## Puts every layer in `root` back as it was in the file (scroll offsets
## inside it are forgotten).
func restore(root: String) -> void:
	for id in [root] + document.get_descendant_ids(root):
		var node := document.get_node_by_id(id)
		if node and _originals.has(id):
			node.apply_dict(_originals[id], false)
		scroll.erase(id)
	document.changed.emit()
