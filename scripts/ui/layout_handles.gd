class_name LayoutHandles
extends RefCounted
## On-canvas handles for the padding and gaps of the selected auto layout
## frame.
##
## While one auto layout frame is selected, pointing at one of its padding
## bands or at the space between two of its children shades that space and
## shows a handle in the middle of it. Dragging a padding handle changes that
## side's padding; with Alt the opposite side follows, and with Shift all
## four sides do. Dragging a gap handle changes the gap between all the
## children (an Auto gap becomes a fixed one). A label shows the value while
## dragging. Each drag is one undo step.

const COLOR := Color(0.91, 0.27, 0.62)
const SHADE := Color(0.91, 0.27, 0.62, 0.14)
## Size of a handle on screen: its length along the band and its thickness.
const HANDLE_LENGTH := 12.0
const HANDLE_THICK := 3.0
## How far from a handle a press still grabs it (screen pixels).
const GRAB := 5.0
## Bands narrower than this on screen keep their handle this far inside.
const MIN_BAND := 8.0
const SIDES := ["left", "top", "right", "bottom"]

var canvas: CanvasView
## The part under the pointer ({"kind": "padding", "side": ...} or
## {"kind": "gap", "index": i}) or being dragged.
var hovered := {}
var _drag := {}
var _before := {}
var _start := {}
var _press_world := Vector2.ZERO
var _moved := false


func _init(p_canvas: CanvasView) -> void:
	canvas = p_canvas


## The selected auto layout frame whose spacing can be dragged, or null.
func target() -> DesignNode:
	var state := canvas.state
	if state == null or canvas.dev_mode or canvas.prototype_mode or canvas.view_only or canvas.text_session != null:
		return null
	if state.tool != AppState.Tool.MOVE and state.tool != AppState.Tool.SCALE:
		return null
	if state.is_editing_path() or canvas.is_crop_editing():
		return null
	var nodes := state.get_selected_nodes()
	if nodes.size() != 1:
		return null
	var frame: DesignNode = nodes[0]
	if not frame.has_auto_layout() or frame.is_transformed() or not frame.visible or state.document.is_effectively_locked(frame):
		return null
	return frame


## Every padding band and gap of `frame`, in document coordinates: an array
## of {"kind", "side" or "index", "rect", "axis"} where axis is the page axis
## the value is measured along (0 for x, 1 for y).
func parts(frame: DesignNode) -> Array:
	var r := frame.get_rect()
	var out := []
	out.append({"kind": "padding", "side": "left", "axis": 0, "rect": Rect2(r.position, Vector2(frame.padding_left, r.size.y))})
	out.append({"kind": "padding", "side": "right", "axis": 0, "rect": Rect2(Vector2(r.end.x - frame.padding_right, r.position.y), Vector2(frame.padding_right, r.size.y))})
	out.append({"kind": "padding", "side": "top", "axis": 1, "rect": Rect2(r.position, Vector2(r.size.x, frame.padding_top))})
	out.append({"kind": "padding", "side": "bottom", "axis": 1, "rect": Rect2(Vector2(r.position.x, r.end.y - frame.padding_bottom), Vector2(r.size.x, frame.padding_bottom))})
	var kids: Array = canvas.state.document.get_flow_children(frame)
	var a := 0 if frame.is_horizontal_layout() else 1
	var c := 1 - a
	for i in range(1, kids.size()):
		var prev: Rect2 = kids[i - 1].get_bounds()
		var next: Rect2 = kids[i].get_bounds()
		# Wrapped children on a new row have no gap before them on this row.
		if next.position[a] < prev.end[a] - 0.5 and frame.layout_wrap:
			continue
		var lo := minf(prev.end[a], next.position[a])
		var hi := maxf(prev.end[a], next.position[a])
		var cross_lo := minf(prev.position[c], next.position[c])
		var cross_hi := maxf(prev.end[c], next.end[c])
		var pos := Vector2.ZERO
		var size := Vector2.ZERO
		pos[a] = lo
		size[a] = hi - lo
		pos[c] = cross_lo
		size[c] = cross_hi - cross_lo
		out.append({"kind": "gap", "index": i, "axis": a, "rect": Rect2(pos, size)})
	return out


## The screen centre of a part's handle and the direction its bar runs in.
func _handle(part: Dictionary) -> Dictionary:
	var rect: Rect2 = part["rect"]
	var a: int = part["axis"]
	var screen := Rect2(canvas.world_to_screen(rect.position), rect.size * canvas.zoom)
	var center := screen.get_center()
	if part["kind"] == "padding" and screen.size[a] < MIN_BAND:
		# Thin bands keep their handle just inside the frame, clear of the
		# resize edge.
		var inward := 1.0 if part["side"] in ["left", "top"] else -1.0
		var edge: float = screen.position[a] if inward > 0.0 else screen.end[a]
		center[a] = edge + inward * MIN_BAND
	var along := Vector2(0, 1) if a == 0 else Vector2(1, 0)
	return {"center": center, "along": along, "screen": screen}


## The part whose handle is under `pos` (screen), or {}.
func hit(pos: Vector2) -> Dictionary:
	var frame := target()
	if frame == null:
		return {}
	for part in parts(frame):
		var h := _handle(part)
		var d: Vector2 = pos - h["center"]
		var along: Vector2 = h["along"]
		if absf(d.dot(along)) <= HANDLE_LENGTH * 0.5 + GRAB and absf(d.cross(along)) <= HANDLE_THICK * 0.5 + GRAB:
			return part
	return {}


## The part whose band is under `pos` (screen), or {}.
func band_at(pos: Vector2) -> Dictionary:
	var frame := target()
	if frame == null:
		return {}
	var world := canvas.screen_to_world(pos)
	if not frame.get_rect().has_point(world):
		return {}
	var found := hit(pos)
	if not found.is_empty():
		return found
	# Gaps first: they sit inside the padding box.
	var all := parts(frame)
	for part in all:
		if part["kind"] == "gap" and (part["rect"] as Rect2).grow(0.001).has_point(world):
			return part
	for part in all:
		if part["kind"] == "padding" and (part["rect"] as Rect2).has_point(world):
			return part
	return {}


func is_dragging() -> bool:
	return not _drag.is_empty()


static func _same(p: Dictionary, q: Dictionary) -> bool:
	return not p.is_empty() and not q.is_empty() and p["kind"] == q["kind"] and p.get("side") == q.get("side") and p.get("index") == q.get("index")


# --- Input ------------------------------------------------------------------

## Handles `event` if it is aimed at a padding or gap handle; returns true
## then. Pointer motion over the frame only updates what is shaded.
func handle_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if event.double_click or event.is_command_or_control_pressed():
				return false
			return press(event.position)
		if not _drag.is_empty():
			release()
			return true
		return false
	if event is InputEventMouseMotion:
		if not _drag.is_empty():
			drag_to(event.position, event.alt_pressed, event.shift_pressed)
			return true
		_hover(event.position)
	return false


func _hover(pos: Vector2) -> void:
	var now := band_at(pos)
	if not _same(now, hovered) and not (now.is_empty() and hovered.is_empty()):
		hovered = now
		canvas.queue_redraw()


## Starts dragging the handle under `pos`. Returns false when there is none
## (or a resize handle of the selection is there instead).
func press(pos: Vector2) -> bool:
	if canvas._handle_at(pos) != -1:
		return false
	var found := hit(pos)
	if found.is_empty():
		return false
	var frame := target()
	_drag = found
	hovered = found
	_before = canvas.state.capture()
	_press_world = canvas.screen_to_world(pos)
	_start = {
		"padding_left": frame.padding_left, "padding_top": frame.padding_top,
		"padding_right": frame.padding_right, "padding_bottom": frame.padding_bottom,
		"gap": _current_gap(frame),
	}
	_moved = false
	canvas.queue_redraw()
	return true


## The space between the children as it is drawn now (an Auto gap's
## spread-out space included).
func _current_gap(frame: DesignNode) -> float:
	if not frame.layout_gap_auto:
		return frame.layout_gap
	for part in parts(frame):
		if part["kind"] == "gap":
			return roundf((part["rect"] as Rect2).size[part["axis"]])
	return frame.layout_gap


## Props for dragging the grabbed handle to `pos` (screen).
func drag_props(pos: Vector2, alt := false, shift := false) -> Dictionary:
	if _drag.is_empty():
		return {}
	var world := canvas.screen_to_world(pos)
	var a: int = _drag["axis"]
	var d: float = (world - _press_world)[a]
	if _drag["kind"] == "gap":
		return {"layout_gap": roundf(float(_start["gap"]) + d), "layout_gap_auto": false}
	var side: String = _drag["side"]
	# Dragging into the frame makes the padding bigger.
	var inward := 1.0 if side in ["left", "top"] else -1.0
	var value := maxf(0.0, roundf(float(_start["padding_" + side]) + d * inward))
	var props := {"padding_" + side: value}
	if shift:
		for s in SIDES:
			props["padding_" + s] = value
	elif alt:
		props["padding_" + SIDES[(SIDES.find(side) + 2) % 4]] = value
	return props


func drag_to(pos: Vector2, alt := false, shift := false) -> void:
	var frame := target()
	if frame == null or _drag.is_empty():
		return
	var props := drag_props(pos, alt, shift)
	# Sides that Alt or Shift let go of return to where they started.
	for s in SIDES:
		var key: String = "padding_" + s
		if _drag["kind"] == "padding" and not props.has(key):
			props[key] = _start[key]
	canvas.state.document.set_node_props(frame.id, props)
	_moved = true
	canvas.queue_redraw()


func release() -> void:
	var before := _before
	var kind: String = _drag.get("kind", "")
	_drag = {}
	_before = {}
	if _moved:
		canvas.state.commit_structure("Change gap" if kind == "gap" else "Change padding", before)
	canvas.queue_redraw()


## Cursor for `pos`, or -1 when no handle is there.
func cursor_at(pos: Vector2) -> int:
	var part := _drag if not _drag.is_empty() else hit(pos)
	if part.is_empty():
		return -1
	return Control.CURSOR_HSIZE if part["axis"] == 0 else Control.CURSOR_VSIZE


# --- Drawing ----------------------------------------------------------------

func draw() -> void:
	var frame := target()
	if frame == null:
		hovered = {}
		return
	var shown := _drag if not _drag.is_empty() else hovered
	if shown.is_empty():
		return
	for part in parts(frame):
		if not _same(part, shown):
			continue
		var h := _handle(part)
		var screen: Rect2 = h["screen"]
		canvas.draw_rect(screen, SHADE)
		_draw_stripes(screen)
		var along: Vector2 = h["along"]
		var center: Vector2 = h["center"]
		var bar := Rect2(center - (along * HANDLE_LENGTH + along.orthogonal().abs() * HANDLE_THICK) * 0.5,
			along * HANDLE_LENGTH + along.orthogonal().abs() * HANDLE_THICK)
		bar = bar.abs()
		canvas.draw_rect(bar.grow(1.0), Color.WHITE)
		canvas.draw_rect(bar, COLOR)
		if not _drag.is_empty():
			var value := _value_text(frame, part)
			var label_at := center + along.orthogonal().abs() * 0.0 + along * (HANDLE_LENGTH * 0.5 + 12.0)
			canvas._draw_pill(label_at, value, COLOR)


func _value_text(frame: DesignNode, part: Dictionary) -> String:
	var v: float = frame.get("padding_" + part["side"]) if part["kind"] == "padding" else frame.layout_gap
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v


## Thin diagonal lines across a shaded band.
func _draw_stripes(r: Rect2) -> void:
	if r.size.x < 2.0 or r.size.y < 2.0:
		return
	var step := 6.0
	var t := -r.size.y
	while t < r.size.x:
		var p0 := Vector2(r.position.x + t, r.end.y)
		var p1 := Vector2(r.position.x + t + r.size.y, r.position.y)
		# Clip the segment to the band.
		var seg := _clip_segment(p0, p1, r)
		if not seg.is_empty():
			canvas.draw_line(seg[0], seg[1], Color(COLOR, 0.35), 1.0, true)
		t += step


static func _clip_segment(p0: Vector2, p1: Vector2, r: Rect2) -> PackedVector2Array:
	var d := p1 - p0
	var t0 := 0.0
	var t1 := 1.0
	for axis in 2:
		if absf(d[axis]) < 1e-9:
			if p0[axis] < r.position[axis] or p0[axis] > r.end[axis]:
				return PackedVector2Array()
			continue
		var ta := (r.position[axis] - p0[axis]) / d[axis]
		var tb := (r.end[axis] - p0[axis]) / d[axis]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	if t0 >= t1:
		return PackedVector2Array()
	return PackedVector2Array([p0 + d * t0, p0 + d * t1])
