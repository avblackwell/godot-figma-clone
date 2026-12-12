class_name GuideOverlay
extends RefCounted
## Layout grids and ruler guides on the canvas: draws them, picks guides
## under the pointer, and runs the drags that create, move, duplicate and
## remove guides. CanvasView owns one and forwards input to it.
##
## Guides show while the rulers do. A guide is dragged out of a ruler (the
## top ruler gives a horizontal guide, the left one a vertical guide);
## dropped on a top-level frame it belongs to that frame and moves with it,
## anywhere else it belongs to the page. Dragging a guide moves it (Alt-drag
## copies it), dropping it back on a ruler removes it, and a click picks it so
## Delete removes it. Guides snap to layer edges and centres while dragged
## (hold Ctrl to stop that), and layers snap to guides. Holding Alt while
## dragging a guide, or with a guide picked, measures from the guide to the
## edges of the layer under the pointer (or the frame the pointer is in).

const COLOR := Color("#f24e8c")
## How close (screen pixels) the pointer must come to pick a guide.
const PICK_DISTANCE := 4.0
## Uniform grid lines closer than this on screen are not drawn.
const MIN_GRID_STEP := 3.0

var canvas: CanvasView
## The guide drag in progress: {"axis", "owner", "index" (-1 for a new
## guide), "copy", "value" (page coordinate along the axis), "over_ruler"},
## or {} when none is.
var drag := {}
## The guide under the pointer ({"owner", "index"}), or {}.
var hover := {}
var _snapper: Snapping


func _init(p_canvas: CanvasView) -> void:
	canvas = p_canvas


func _state() -> AppState:
	return canvas.state


# --- Geometry ---------------------------------------------------------------

## The ruler under a screen point: RulerGuide.AXIS_Y for the top ruler (it
## makes horizontal guides), AXIS_X for the left one, or -1.
func ruler_axis_at(screen: Vector2) -> int:
	if not canvas.show_rulers:
		return -1
	var r := CanvasView.RULER_SIZE
	if screen.y < r and screen.x >= r:
		return RulerGuide.AXIS_Y
	if screen.x < r and screen.y >= r:
		return RulerGuide.AXIS_X
	return -1


func _over_ruler(screen: Vector2) -> bool:
	var r := CanvasView.RULER_SIZE
	return screen.x < r or screen.y < r or not Rect2(Vector2.ZERO, canvas.size).has_point(screen)


## Where guide `g` of `owner` sits along its axis, in page coordinates, and
## the span it is drawn across ([from, to] on the other axis; INF for page
## guides).
func guide_value(owner: String, g: Dictionary) -> float:
	var axis := int(g["axis"])
	var v := float(g["offset"])
	if owner != "":
		var f := _state().document.get_node_by_id(owner)
		if f:
			v += f.position[axis]
	return v


func _span(owner: String, axis: int) -> Vector2:
	if owner == "":
		return Vector2(-INF, INF)
	var f := _state().document.get_node_by_id(owner)
	if f == null:
		return Vector2.ZERO
	var c := 1 - axis
	return Vector2(f.position[c], f.position[c] + f.size[c])


## Frames whose guides show: visible top-level frames that can hold guides.
func guide_frames() -> Array:
	var doc := _state().document
	return doc.nodes.filter(func(n): return not n.guides.is_empty() and _state().can_hold_guides(n) and doc.is_effectively_visible(n))


## The guide under a screen point that can be moved ({"owner", "index"}),
## or {}. Frame guides come before page guides, front frames first.
func guide_at(screen: Vector2) -> Dictionary:
	if not canvas.guides_visible():
		return {}
	var world := canvas.screen_to_world(screen)
	var tol := PICK_DISTANCE / canvas.zoom
	var frames := guide_frames()
	for fi in range(frames.size() - 1, -1, -1):
		var f: DesignNode = frames[fi]
		if _state().guides_locked_for(f.id):
			continue
		for i in range(f.guides.size() - 1, -1, -1):
			var g: Dictionary = f.guides[i]
			var axis := int(g["axis"])
			var span := _span(f.id, axis)
			var c := world[1 - axis]
			if c < span.x - tol or c > span.y + tol:
				continue
			if absf(world[axis] - guide_value(f.id, g)) <= tol:
				return {"owner": f.id, "index": i}
	if _state().guides_locked_for(""):
		return {}
	var page: Array = _state().document.current_page.guides
	for i in range(page.size() - 1, -1, -1):
		var g: Dictionary = page[i]
		if absf(world[int(g["axis"])] - float(g["offset"])) <= tol:
			return {"owner": "", "index": i}
	return {}


## The top-level frame a guide dropped at `world` belongs to, or "" for the
## page.
func owner_at(world: Vector2) -> String:
	var doc := _state().document
	var nodes := doc.nodes
	for i in range(nodes.size() - 1, -1, -1):
		var n: DesignNode = nodes[i]
		if _state().can_hold_guides(n) and doc.is_effectively_visible(n) and n.get_rect().has_point(world):
			return n.id
	return ""


# --- Input ------------------------------------------------------------------

## A press on a ruler starts a new guide; a press on a guide picks it and
## starts moving it. Returns true when the press was taken.
func press(screen: Vector2, alt: bool) -> bool:
	var axis := ruler_axis_at(screen)
	if axis != -1:
		drag = {"axis": axis, "owner": "", "index": -1, "copy": false, "value": canvas.screen_to_world(screen)[axis], "over_ruler": true, "active": false}
		_begin()
		return true
	if _state().tool != AppState.Tool.MOVE:
		return false
	var pick := guide_at(screen)
	if pick.is_empty():
		return false
	var g: Dictionary = _state().guide_list(pick["owner"])[pick["index"]]
	drag = {"axis": int(g["axis"]), "owner": pick["owner"], "index": pick["index"], "copy": alt, "value": guide_value(pick["owner"], g), "over_ruler": false, "active": false}
	_begin()
	return true


func _begin() -> void:
	_snapper = canvas._make_snapper([])


func motion(screen: Vector2, snap: bool) -> void:
	if drag.is_empty():
		return
	drag["active"] = true
	var axis: int = drag["axis"]
	var v := canvas.screen_to_world(screen)[axis]
	if snap and _snapper:
		var d := _snapper.snap_values([v], axis)
		if not is_nan(d):
			v += d
	if canvas.snap_to_pixel_grid:
		v = roundf(v)
	drag["value"] = v
	drag["over_ruler"] = _over_ruler(screen)
	canvas.queue_redraw()


func release(screen: Vector2) -> void:
	var d := drag
	drag = {}
	_snapper = null
	if d.is_empty():
		return
	var state := _state()
	if not d["active"]:
		# A click on a guide picks it; a click on a ruler does nothing.
		if int(d["index"]) >= 0:
			state.select_guide({"owner": d["owner"], "index": d["index"]})
		canvas.queue_redraw()
		return
	var axis: int = d["axis"]
	var value: float = d["value"]
	if _over_ruler(screen):
		# Dropped back on a ruler: a new guide is dropped, a moved one removed.
		if int(d["index"]) >= 0 and not d["copy"]:
			state.remove_guide(d["owner"], d["index"])
		canvas.queue_redraw()
		return
	var world := canvas.screen_to_world(screen)
	world[axis] = value
	var owner := owner_at(world)
	var offset := value
	if owner != "":
		offset -= state.document.get_node_by_id(owner).position[axis]
	if int(d["index"]) < 0 or d["copy"]:
		state.add_guide(owner, axis, offset, "Add guide")
	else:
		state.move_guide(d["owner"], d["index"], owner, offset)
	canvas.queue_redraw()


func update_hover(screen: Vector2) -> void:
	var pick := guide_at(screen) if _state().tool == AppState.Tool.MOVE else {}
	if pick != hover:
		hover = pick
		canvas.queue_redraw()


## The cursor for guide work at `screen`, or -1 when none applies.
func cursor_at(screen: Vector2) -> int:
	var axis := -1
	if not drag.is_empty():
		axis = drag["axis"]
	elif ruler_axis_at(screen) != -1:
		axis = ruler_axis_at(screen)
	elif not hover.is_empty():
		var g := _state().guide_list(hover["owner"])
		if int(hover["index"]) < g.size():
			axis = int(g[hover["index"]]["axis"])
	if axis == -1:
		return -1
	return Control.CURSOR_HSIZE if axis == RulerGuide.AXIS_X else Control.CURSOR_VSIZE


# --- Drawing ----------------------------------------------------------------

## Layout grids of every visible frame, over the frames' contents.
func draw_layout_grids() -> void:
	var doc := _state().document
	for node in canvas.overlay_nodes("grids"):
		if node.layout_grids.is_empty() or not node.is_frame() or not doc.is_effectively_visible(node):
			continue
		for g in node.layout_grids:
			if bool(g["visible"]):
				_draw_grid(node, g)


func _draw_grid(node: DesignNode, g: Dictionary) -> void:
	var color := LayoutGrid.color_of(g)
	var r := node.get_rect()
	var axis := LayoutGrid.axis_of(g)
	if axis == -1:
		var step := float(g["size"])
		if step * canvas.zoom < MIN_GRID_STEP:
			return
		var lines := LayoutGrid.grid_lines(g, r.size)
		# Only the lines inside the view are drawn.
		var view := Rect2(canvas.screen_to_world(Vector2.ZERO), canvas.size / canvas.zoom)
		for a in 2:
			for v in lines[a]:
				var at: float = r.position[a] + v
				if not node.is_transformed() and (at < view.position[a] or at > view.end[a]):
					continue
				var p0 := r.position
				var p1 := r.position
				p0[a] = at
				p1[a] = at
				p1[1 - a] = r.end[1 - a]
				_line(node, p0, p1, color)
		return
	for s in LayoutGrid.spans(g, r.size[axis]):
		var lo := clampf(s.x, 0.0, r.size[axis])
		var hi := clampf(s.y, 0.0, r.size[axis])
		if hi <= lo:
			continue
		var band := r
		band.position[axis] = r.position[axis] + lo
		band.size[axis] = hi - lo
		canvas.draw_colored_polygon(canvas._layer_rect_to_screen(node, band), color)


func _line(node: DesignNode, a: Vector2, b: Vector2, color: Color) -> void:
	var xf := node.get_transform()
	var sa := canvas.world_to_screen(xf * a)
	var sb := canvas.world_to_screen(xf * b)
	if not node.is_transformed():
		# Keep axis-aligned 1 px lines crisp.
		if is_equal_approx(sa.x, sb.x):
			sa.x = CanvasView._crisp(sa.x)
			sb.x = sa.x
		else:
			sa.y = CanvasView._crisp(sa.y)
			sb.y = sa.y
	canvas.draw_line(sa, sb, color, 1.0)


## Ruler guides, and the one being dragged.
func draw_guides() -> void:
	if not canvas.guides_visible():
		return
	var state := _state()
	var picked := state.selected_guide
	var dragging: bool = int(drag.get("index", -1)) >= 0 and drag.get("active", false) and not drag.get("copy", false)
	var hidden := {"owner": drag.get("owner"), "index": drag.get("index")} if dragging else {}
	for f in guide_frames():
		for i in f.guides.size():
			var pick := {"owner": f.id, "index": i}
			if pick != hidden:
				_draw_guide(f.id, f.guides[i], pick == picked or pick == hover)
	var page: Array = state.document.current_page.guides
	for i in page.size():
		var pick := {"owner": "", "index": i}
		if pick != hidden:
			_draw_guide("", page[i], pick == picked or pick == hover)
	if not drag.is_empty() and drag.get("active", false):
		var axis: int = drag["axis"]
		var g := RulerGuide.make(axis, float(drag["value"]))
		var color := UiTheme.ACCENT if not drag["over_ruler"] else Color(UiTheme.ACCENT, 0.4)
		_draw_line_at("", g, color)
	var target := measure_target()
	if target:
		canvas._draw_outline(target, CanvasView.GUIDE_COLOR, 1.0)
		canvas.draw_measure_lines(measure_lines())


# --- Measuring --------------------------------------------------------------

## The guide being measured from while Alt is held, as {"axis", "value"}
## (page coordinates): the one being dragged, or else the picked one. {}
## when not measuring.
func measured_guide() -> Dictionary:
	if not canvas._alt_held or not canvas.guides_visible():
		return {}
	if not drag.is_empty():
		if not drag.get("active", false) or drag.get("over_ruler", false):
			return {}
		return {"axis": int(drag["axis"]), "value": float(drag["value"])}
	var pick: Dictionary = _state().selected_guide
	if pick.is_empty() or _state().tool != AppState.Tool.MOVE:
		return {}
	var list := _state().guide_list(pick["owner"])
	if int(pick["index"]) >= list.size():
		return {}
	var g: Dictionary = list[pick["index"]]
	return {"axis": int(g["axis"]), "value": guide_value(pick["owner"], g)}


## The layer measured to: the innermost visible layer under the pointer, or
## else the frame the pointer is in. Null when not measuring.
func measure_target() -> DesignNode:
	if measured_guide().is_empty() or canvas._mouse_screen.x < 0.0:
		return null
	var world := canvas.screen_to_world(canvas._mouse_screen)
	var doc := _state().document
	var node := doc.node_at(world, 0.0)
	if node == null:
		node = _state().frame_at(world)
	if node == null or not doc.is_effectively_visible(node):
		return null
	return node


## Distances across the guide to the target's edges, at the pointer, in the
## shape Snapping.measure() gives: one line to the nearer edge when the
## guide is outside the layer, one to each side when it runs through it.
func measure_lines() -> Array:
	var g := measured_guide()
	var target := measure_target()
	if g.is_empty() or target == null:
		return []
	var axis: int = g["axis"]
	var at := canvas.screen_to_world(canvas._mouse_screen)
	at[axis] = g["value"]
	return guide_measure(axis, at, target.get_bounds())


## Distances along `axis` from the guide point `at` to the edges of `rect`.
static func guide_measure(axis: int, at: Vector2, rect: Rect2) -> Array:
	var c := 1 - axis
	var v: float = at[axis]
	var lo: float = rect.position[axis]
	var hi: float = rect.end[axis]
	# The measurement runs at the pointer, kept within the layer's span.
	var p := at
	p[c] = clampf(at[c], rect.position[c], rect.end[c])
	var ends := []
	if v < lo:
		ends.append(lo)
	elif v > hi:
		ends.append(hi)
	else:
		ends.append(lo)
		ends.append(hi)
	var out := []
	for e in ends:
		if absf(e - v) < 0.0001:
			continue
		var a := p
		var b := p
		b[axis] = e
		out.append({"from": a, "to": b, "value": absf(e - v)})
	return out


func _draw_guide(owner: String, g: Dictionary, active: bool) -> void:
	_draw_line_at(owner, g, UiTheme.ACCENT if active else COLOR)


func _draw_line_at(owner: String, g: Dictionary, color: Color) -> void:
	var axis := int(g["axis"])
	var v := guide_value(owner, g)
	var span := _span(owner, axis)
	var s := canvas.world_to_screen(Vector2(v, v))[axis]
	s = CanvasView._crisp(s)
	var c := 1 - axis
	var lo := 0.0 if is_inf(span.x) else canvas.world_to_screen(Vector2(span.x, span.x))[c]
	var hi := canvas.size[c] if is_inf(span.y) else canvas.world_to_screen(Vector2(span.y, span.y))[c]
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	a[axis] = s
	b[axis] = s
	a[c] = lo
	b[c] = hi
	canvas.draw_line(a, b, color, 1.0)


## Position labels on the rulers for the dragged, picked or hovered guide.
## Drawn after the rulers.
func draw_ruler_labels() -> void:
	if not canvas.guides_visible():
		return
	var axis := -1
	var value := 0.0
	var shown := 0.0
	if not drag.is_empty() and drag.get("active", false):
		axis = drag["axis"]
		value = drag["value"]
		var world := canvas.screen_to_world(canvas._mouse_screen)
		world[axis] = value
		var owner := owner_at(world)
		shown = value - (_state().document.get_node_by_id(owner).position[axis] if owner != "" else 0.0)
	else:
		var pick := hover if not hover.is_empty() else _state().selected_guide
		if pick.is_empty():
			return
		var list := _state().guide_list(pick["owner"])
		if int(pick["index"]) >= list.size():
			return
		var g: Dictionary = list[pick["index"]]
		axis = int(g["axis"])
		value = guide_value(pick["owner"], g)
		shown = float(g["offset"])
	var s := canvas.world_to_screen(Vector2(value, value))[axis]
	var r := CanvasView.RULER_SIZE
	var center := Vector2(s, r * 0.5) if axis == RulerGuide.AXIS_X else Vector2(r * 0.5, s)
	if axis == RulerGuide.AXIS_X:
		# Vertical guides read on the top ruler.
		canvas._draw_pill(center, NumberField.format_number(shown, 1), UiTheme.ACCENT)
	else:
		canvas.draw_set_transform(center, -PI * 0.5, Vector2.ONE)
		canvas._draw_pill(Vector2.ZERO, NumberField.format_number(shown, 1), UiTheme.ACCENT)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
