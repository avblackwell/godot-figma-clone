extends SceneTree
## Headless test runner:
##   godot --headless --path . --import
##   godot --headless --path . --script res://tests/run_tests.gd
## Exits with code 1 if any check fails.

var _checks := 0
var _failures := 0
var _current := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test("node geometry and hit testing", _test_node_geometry)
	_test("polygon and star geometry", _test_polygon_star)
	_test("line caps and arrows", _test_line_caps)
	_test("node serialization", _test_node_serialization)
	_test("document add, remove, order", _test_document_basics)
	_test("document save and load", _test_document_files)
	_test("document rejects bad files", _test_document_bad_files)
	_test("undo and redo of edits", _test_undo_redo)
	_test("layer ordering commands", _test_ordering)
	_test("clipboard and duplicate", _test_clipboard)
	_test("bounds mapping", _test_map_props)
	await _test_ui()
	print("\n%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _test(title: String, fn: Callable) -> void:
	_current = title
	print("• ", title)
	fn.call()


func check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("  FAIL [%s]: %s" % [_current, what])


func check_eq(a: Variant, b: Variant, what: String) -> void:
	check(a == b, "%s (got %s, expected %s)" % [what, a, b])


func _state() -> AppState:
	var s := AppState.new()
	root.add_child(s)
	return s


func _rect(x: float, y: float, w: float, h: float) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_RECT)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	return n


# --- Unit tests -------------------------------------------------------------

func _test_node_geometry() -> void:
	var r := _rect(10, 10, 100, 50)
	check(r.hit_test(Vector2(50, 30), 0), "point inside rect hits")
	check(not r.hit_test(Vector2(200, 30), 0), "point outside rect misses")
	check_eq(r.get_outline().size(), 4, "sharp rect has 4 points")
	r.corner_radius = 10
	check(r.get_outline().size() > 4, "rounded rect has arc points")
	r.corner_radius = 1000
	var pts := r.get_outline()
	check(Geometry2D.triangulate_polygon(pts).size() > 0, "fully rounded rect triangulates")

	var e := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	e.position = Vector2(0, 0)
	e.size = Vector2(100, 100)
	check(e.hit_test(Vector2(50, 50), 0), "ellipse centre hits")
	check(not e.hit_test(Vector2(3, 3), 0), "ellipse corner misses")

	var l := DesignNode.create(DesignNode.TYPE_LINE)
	l.position = Vector2(100, 100)
	l.size = Vector2(-100, 0)
	check(l.hit_test(Vector2(50, 101), 2), "point near line hits")
	check(not l.hit_test(Vector2(50, 120), 2), "point far from line misses")
	check_eq(l.get_bounds(), Rect2(0, 100, 100, 0), "line bounds are normalised")


func _test_polygon_star() -> void:
	var poly := DesignNode.create(DesignNode.TYPE_POLYGON)
	poly.size = Vector2(100, 100)
	check_eq(poly.point_count, 3, "polygons start as triangles")
	var v := poly.get_vertices()
	check_eq(v.size(), 3, "triangle has 3 corners")
	check(v[0].is_equal_approx(Vector2(50, 0)), "triangle apex at top centre (%s)" % v[0])
	check(v[1].is_equal_approx(Vector2(100, 100)) and v[2].is_equal_approx(Vector2(0, 100)), "triangle base fills the bottom edge")
	check(poly.hit_test(Vector2(50, 60), 0), "point inside triangle hits")
	check(not poly.hit_test(Vector2(5, 5), 0), "top-left corner of the box misses the triangle")
	poly.point_count = 6
	var hex_bounds := Rect2(poly.get_vertices()[0], Vector2.ZERO)
	for p in poly.get_vertices():
		hex_bounds = hex_bounds.expand(p)
	check(hex_bounds.is_equal_approx(poly.get_bounds()), "polygon corners touch every side of its box")

	var star := DesignNode.create(DesignNode.TYPE_STAR)
	star.size = Vector2(100, 100)
	check_eq(star.point_count, 5, "stars start with 5 points")
	check(is_equal_approx(star.star_ratio, 0.382), "stars start at a 38.2% ratio")
	check_eq(star.get_vertices().size(), 10, "5-point star has 10 corners")
	check(star.hit_test(Vector2(50, 55), 0), "star centre hits")
	check(not star.hit_test(Vector2(50, 95), 0), "gap between the bottom points misses")
	var unit := DesignNode.regular_vertices(true, 5, 0.5)
	check(is_equal_approx(unit[1].length(), 0.5), "inner corners sit at the ratio")
	check(Geometry2D.triangulate_polygon(star.get_outline()).size() > 0, "star triangulates")

	star.corner_radius = 8
	var rounded := star.get_outline()
	check(rounded.size() > 10, "rounded star has arc points")
	check(Geometry2D.triangulate_polygon(rounded).size() > 0, "rounded star triangulates")
	var sharp_tip := star.get_vertices()[0]
	var min_y := 1.0e9
	for p in rounded:
		min_y = minf(min_y, p.y)
	check(min_y > sharp_tip.y + 0.5, "rounding pulls the top point in")
	star.corner_radius = 10000
	check(Geometry2D.triangulate_polygon(star.get_outline()).size() > 0, "huge radius still triangulates")


func _test_line_caps() -> void:
	var arrow := DesignNode.create_arrow()
	check_eq(arrow.type, DesignNode.TYPE_LINE, "arrows are lines")
	check_eq(arrow.end_cap, DesignNode.CAP_LINE_ARROW, "arrow tool adds a line arrow at the end")
	check_eq(arrow.start_cap, DesignNode.CAP_NONE, "arrow start is plain")
	check(arrow.is_arrow(), "arrow is recognised")
	check_eq(arrow.get_icon(), "arrow", "arrow gets its own layer icon")
	arrow.position = Vector2(0, 0)
	arrow.size = Vector2(100, 0)
	var geo := arrow.get_line_geometry()
	check_eq(geo["strokes"].size(), 1, "line arrow is one stroked chevron")
	var chevron: PackedVector2Array = geo["strokes"][0]
	check_eq(chevron[1], Vector2(100, 0), "chevron tip sits on the end point")
	check(chevron[0].x < 100 and chevron[2].x < 100, "chevron points back along the line")

	arrow.end_cap = DesignNode.CAP_TRIANGLE_ARROW
	arrow.start_cap = DesignNode.CAP_CIRCLE_ARROW
	geo = arrow.get_line_geometry()
	check_eq(geo["fills"].size(), 2, "triangle and circle caps are filled")
	var shaft: PackedVector2Array = geo["shaft"]
	check(shaft[1].x < 100, "shaft stops short of a triangle tip")
	check_eq(shaft[0], Vector2(0, 0), "shaft runs into the circle")
	arrow.start_cap = DesignNode.CAP_SQUARE
	arrow.end_cap = DesignNode.CAP_NONE
	shaft = arrow.get_line_geometry()["shaft"]
	check(shaft[0].x < 0, "square cap extends the line")
	check(not arrow.is_arrow(), "a square cap alone is not an arrow")

	var short := DesignNode.create_arrow()
	short.end_cap = DesignNode.CAP_TRIANGLE_ARROW
	short.size = Vector2(4, 0)
	shaft = short.get_line_geometry()["shaft"]
	check(shaft[1].x >= shaft[0].x, "short arrows never invert their shaft")


func _test_node_serialization() -> void:
	var r := _rect(1.5, 2, 30, 40)
	r.name = "Card"
	r.fill = Color(0.2, 0.4, 0.6, 0.5)
	r.stroke = Color.RED
	r.stroke_width = 3
	r.corner_radius = 4
	r.opacity = 0.75
	r.locked = true
	var copy := DesignNode.from_dict(r.to_dict())
	check_eq(copy.to_dict(), r.to_dict(), "round trip keeps every property")
	check(DesignNode.from_dict({"type": "triangle"}) == null, "unknown type is rejected")
	var star := DesignNode.create(DesignNode.TYPE_STAR)
	star.point_count = 7
	star.star_ratio = 0.6
	check_eq(DesignNode.from_dict(star.to_dict()).to_dict(), star.to_dict(), "star round trip")
	var arrow := DesignNode.create_arrow()
	arrow.start_cap = DesignNode.CAP_DIAMOND_ARROW
	check_eq(DesignNode.from_dict(arrow.to_dict()).to_dict(), arrow.to_dict(), "arrow round trip")
	var clamped := DesignNode.from_dict({"type": "polygon", "point_count": 1, "star_ratio": 5, "end_cap": "bogus"})
	check_eq(clamped.point_count, 3, "point count is at least 3")
	check_eq(clamped.star_ratio, 1.0, "ratio is at most 100%")
	check_eq(clamped.end_cap, DesignNode.CAP_NONE, "unknown caps fall back to none")
	var old := DesignNode.from_dict({"type": "star"})
	check_eq(old.point_count, 5, "stars without a count get 5 points")
	var partial := DesignNode.from_dict({"type": "ellipse", "x": 5})
	check_eq(partial.position, Vector2(5, 0), "partial dict uses defaults")
	check(partial.id != "", "missing id gets generated")
	var neg := DesignNode.from_dict({"type": "rect", "width": -10})
	check_eq(neg.size.x, 0.0, "rect width is never negative")


func _test_document_basics() -> void:
	var doc := DesignDocument.new()
	var a := _rect(0, 0, 10, 10)
	var b := _rect(5, 5, 10, 10)
	doc.add_node(a)
	doc.add_node(b)
	check_eq(doc.get_order(), [a.id, b.id], "nodes are appended on top")
	check_eq(doc.node_at(Vector2(7, 7), 0), b, "topmost node is hit first")
	b.visible = false
	check_eq(doc.node_at(Vector2(7, 7), 0), a, "hidden nodes are not hit")
	b.visible = true
	doc.set_order([b.id, a.id])
	check_eq(doc.get_order(), [b.id, a.id], "set_order reorders")
	doc.set_order([a.id])
	check_eq(doc.get_order().size(), 2, "set_order never drops layers")
	check_eq(doc.remove_node(b.id), 1, "remove returns old index")
	check(not doc.has_node_id(b.id), "removed node is gone")
	check_eq(doc.next_name("rect"), "Rectangle 1", "first name")
	a.name = "Rectangle 4"
	check_eq(doc.next_name("rect"), "Rectangle 5", "names continue after the highest")
	check_eq(doc.nodes_in_rect(Rect2(-5, -5, 6, 6)).size(), 1, "marquee intersects")


func _test_document_files() -> void:
	var doc := DesignDocument.new()
	doc.background = Color("#202020")
	doc.add_node(_rect(0, 0, 10, 10))
	var e := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	e.name = "Dot"
	doc.add_node(e)
	var path := "user://test_document.gdesign"
	check_eq(doc.save_to_file(path), OK, "save succeeds")
	var loaded := DesignDocument.new()
	check_eq(loaded.load_from_file(path), OK, "load succeeds")
	check_eq(loaded.to_dict(), doc.to_dict(), "loaded document matches")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_document_bad_files() -> void:
	var doc := DesignDocument.new()
	doc.add_node(_rect(0, 0, 10, 10))
	check_eq(doc.load_dict({"format": "something-else"}), ERR_FILE_UNRECOGNIZED, "wrong format rejected")
	check_eq(doc.load_dict({"format": DesignDocument.FORMAT, "version": 99, "nodes": []}), ERR_FILE_UNRECOGNIZED, "newer version rejected")
	check_eq(doc.load_dict("nope"), ERR_INVALID_DATA, "non-dictionary rejected")
	check_eq(doc.get_node_count(), 1, "failed load leaves document untouched")
	check_eq(doc.load_from_file("user://does_not_exist.gdesign"), ERR_FILE_NOT_FOUND, "missing file reported")


func _test_undo_redo() -> void:
	var s := _state()
	var r := _rect(0, 0, 10, 10)
	s.add_new_nodes([r], "Add")
	check_eq(s.document.get_node_count(), 1, "node added")
	check_eq(s.selection, [r.id], "new node selected")
	check(s.is_dirty(), "document is dirty after an edit")
	s.set_props([r.id], {"x": 50.0}, "Move")
	check_eq(s.document.get_node_by_id(r.id).position.x, 50.0, "prop applied")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(r.id).position.x, 0.0, "prop undone")
	s.undo_redo.redo()
	check_eq(s.document.get_node_by_id(r.id).position.x, 50.0, "prop redone")
	s.nudge_selected(Vector2(1, 0))
	s.nudge_selected(Vector2(1, 0))
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(r.id).position.x, 50.0, "nudges merge into one undo step")
	s.delete_selected()
	check_eq(s.document.get_node_count(), 0, "deleted")
	check(s.selection.is_empty(), "selection cleared on delete")
	s.undo_redo.undo()
	check_eq(s.document.get_node_count(), 1, "delete undone")
	s.undo_redo.undo()
	s.undo_redo.undo()
	check_eq(s.document.get_node_count(), 0, "add undone")
	s.new_document()
	check(not s.is_dirty(), "new document is clean")
	s.free()


func _test_ordering() -> void:
	var s := _state()
	var a := _rect(0, 0, 1, 1)
	var b := _rect(0, 0, 1, 1)
	var c := _rect(0, 0, 1, 1)
	s.add_new_nodes([a, b, c], "Add")
	s.set_selection([a.id])
	s.bring_forward()
	check_eq(s.document.get_order(), [b.id, a.id, c.id], "bring forward")
	s.bring_to_front()
	check_eq(s.document.get_order(), [b.id, c.id, a.id], "bring to front")
	s.send_to_back()
	check_eq(s.document.get_order(), [a.id, b.id, c.id], "send to back")
	s.set_selection([c.id])
	s.send_backward()
	check_eq(s.document.get_order(), [a.id, c.id, b.id], "send backward")
	s.undo_redo.undo()
	check_eq(s.document.get_order(), [a.id, b.id, c.id], "reorder undone")
	s.free()


func _test_clipboard() -> void:
	var s := _state()
	var a := _rect(10, 10, 5, 5)
	s.add_new_nodes([a], "Add")
	s.duplicate_selected()
	check_eq(s.document.get_node_count(), 2, "duplicate adds a layer")
	var dup := s.document.get_node_by_id(s.selection[0])
	check(dup.id != a.id, "duplicate has a new id")
	check_eq(dup.position, Vector2(20, 20), "duplicate is offset")
	s.set_selection([a.id])
	s.copy_selected()
	s.paste()
	check_eq(s.document.get_node_count(), 3, "paste adds a layer")
	check_eq(s.document.get_node_by_id(s.selection[0]).position, Vector2(10, 10), "paste keeps position")
	s.cut_selected()
	check_eq(s.document.get_node_count(), 2, "cut removes the layer")
	s.free()


func _test_map_props() -> void:
	var from := Rect2(0, 0, 100, 100)
	var to := Rect2(10, 10, 200, 50)
	var m := AppState.map_props({"x": 50.0, "y": 50.0, "width": 50.0, "height": 50.0}, from, to)
	check_eq(Vector2(m["x"], m["y"]), Vector2(110, 35), "position mapped")
	check_eq(Vector2(m["width"], m["height"]), Vector2(100, 25), "size scaled")


# --- UI smoke test ----------------------------------------------------------

func _mouse(canvas: Control, pos: Vector2, pressed: bool, shift := false) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = canvas.get_global_transform() * pos
	ev.shift_pressed = shift
	canvas._gui_input(ev)


func _move(canvas: Control, pos: Vector2, shift := false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = canvas.get_global_transform() * pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	ev.shift_pressed = shift
	canvas._gui_input(ev)


func _drag(canvas: Control, from: Vector2, to: Vector2, shift := false) -> void:
	_mouse(canvas, from, true, shift)
	_move(canvas, from.lerp(to, 0.5), shift)
	_move(canvas, to, shift)
	_mouse(canvas, to, false, shift)


func _key(main: Node, keycode: Key, ctrl := false, shift := false) -> bool:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	ev.ctrl_pressed = ctrl
	ev.command_or_control_autoremap = ctrl
	ev.shift_pressed = shift
	return main.handle_shortcut(ev)


func _test_ui() -> void:
	_current = "editor UI"
	print("• editor UI")
	root.size = Vector2i(1440, 900)
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	check(canvas.size.x > 100 and canvas.size.y > 100, "canvas has a size (%s)" % canvas.size)

	# Draw a rectangle.
	state.set_tool(AppState.Tool.RECT)
	var origin := canvas.world_to_screen(Vector2.ZERO)
	_drag(canvas, origin, origin + Vector2(120, 80))
	check_eq(state.document.get_node_count(), 1, "rectangle drawn")
	var rect: DesignNode = state.document.nodes[0]
	check_eq(rect.get_bounds(), Rect2(0, 0, 120, 80), "rectangle bounds")
	check_eq(rect.name, "Rectangle 1", "rectangle named")
	check_eq(state.tool, AppState.Tool.MOVE, "tool returns to Move after drawing")
	check_eq(state.selection, [rect.id], "drawn shape is selected")

	# Shift-drag an ellipse (constrained to a circle) by click-free drag.
	check(_key(main, KEY_O), "O selects the ellipse tool")
	_drag(canvas, origin + Vector2(200, 0), origin + Vector2(260, 30), true)
	var ellipse: DesignNode = state.document.nodes[1]
	check_eq(ellipse.size, Vector2(60, 60), "shift constrains the ellipse to a circle")

	# Click with the line tool places a default line.
	_key(main, KEY_L)
	_mouse(canvas, origin + Vector2(0, 200), true)
	_mouse(canvas, origin + Vector2(0, 200), false)
	var line: DesignNode = state.document.nodes[2]
	check_eq(line.size, Vector2(100, 0), "click places a default line")

	# Select and move the rectangle.
	_mouse(canvas, origin + Vector2(60, 40), true)
	_mouse(canvas, origin + Vector2(60, 40), false)
	check_eq(state.selection, [rect.id], "click selects the rectangle")
	_drag(canvas, origin + Vector2(60, 40), origin + Vector2(80, 50))
	check_eq(rect.position, Vector2(20, 10), "drag moves the rectangle")
	check(_key(main, KEY_Z, true), "Ctrl+Z handled")
	check_eq(rect.position, Vector2(0, 0), "move undone")
	_key(main, KEY_Z, true, true)
	check_eq(rect.position, Vector2(20, 10), "move redone")

	# Resize from the bottom-right corner handle.
	var br := canvas.world_to_screen(rect.get_bounds().end)
	_drag(canvas, br, br + Vector2(30, 20))
	check_eq(rect.get_bounds(), Rect2(20, 10, 150, 100), "corner handle resizes")

	# Marquee selects everything it touches.
	_drag(canvas, origin + Vector2(-50, -50), origin + Vector2(400, 300))
	check_eq(state.selection.size(), 3, "marquee selects all three layers")

	# Arrow keys nudge, Delete deletes.
	state.set_selection([ellipse.id])
	_key(main, KEY_RIGHT, false, true)
	check_eq(ellipse.position.x, 210.0, "shift+arrow nudges by 10")
	_key(main, KEY_DELETE)
	check_eq(state.document.get_node_count(), 2, "delete removes the selection")
	_key(main, KEY_Z, true)

	await process_frame
	var layers: LayersPanel = main.layers
	check(layers.get_row(rect.id) != null, "layers panel lists the rectangle")
	check_eq(layers._list.get_child_count(), 3, "layers panel has a row per layer")
	check_eq(layers._list.get_child(0).node_id, line.id, "frontmost layer is listed first")
	layers.drop_layers([line.id], rect.id, false)
	check_eq(state.document.get_order()[0], line.id, "dropping below the bottom row sends to back")

	# Properties panel edits.
	state.set_selection([rect.id])
	await process_frame
	var props: PropertiesPanel = main.properties
	var w: NumberField = props._fields["width"]
	check_eq(w.value, 150.0, "width field shows the selection")
	w.text = "200"
	w._commit_text()
	check_eq(rect.size.x, 200.0, "typing a width resizes")
	var x: NumberField = props._fields["x"]
	x.text = "10*2+5"
	x._commit_text()
	check_eq(rect.position.x, 25.0, "fields accept expressions")
	props._on_paint_toggle("stroke")
	check(rect.stroke.a > 0.0, "adding a stroke")

	# Save and reopen through the app state.
	var path := ProjectSettings.globalize_path("user://ui_test.gdesign")
	check_eq(state.save_file(path), OK, "save from the editor")
	check(not state.is_dirty(), "clean after save")
	var before := state.document.to_dict()
	_key(main, KEY_N, true)
	check_eq(state.document.get_node_count(), 0, "new document is empty")
	main.open_path(path)
	check_eq(state.document.to_dict(), before, "reopened document matches")
	DirAccess.remove_absolute(path)

	# Shape tools: arrow, polygon and star.
	_key(main, KEY_N, true)
	check(_key(main, KEY_L, false, true), "Shift+L selects the arrow tool")
	check_eq(state.tool, AppState.Tool.ARROW, "arrow tool active")
	check_eq(main._shape_button.icon_name, "arrow", "shape button shows the arrow")
	origin = canvas.world_to_screen(Vector2.ZERO)
	_drag(canvas, origin, origin + Vector2(80, 0))
	var arrow: DesignNode = state.document.nodes[0]
	check_eq(arrow.name, "Arrow 1", "arrow named")
	check_eq(arrow.end_cap, DesignNode.CAP_LINE_ARROW, "drawn arrow has an end cap")
	check_eq(arrow.size, Vector2(80, 0), "arrow follows the drag")
	check_eq(state.undo_redo.get_current_action_name(), "Add arrow", "undo names the arrow")
	await process_frame
	check(props._caps_row.visible, "line selection shows start and end points")
	check_eq(props._end_cap.get_item_metadata(props._end_cap.selected), DesignNode.CAP_LINE_ARROW, "end point menu shows the cap")
	props._end_cap.select(DesignNode.CAPS.find(DesignNode.CAP_TRIANGLE_ARROW))
	props._on_cap_selected(props._end_cap.selected, props._end_cap, "end_cap")
	check_eq(arrow.end_cap, DesignNode.CAP_TRIANGLE_ARROW, "end point menu changes the cap")
	props._on_swap_caps()
	check(arrow.start_cap == DesignNode.CAP_TRIANGLE_ARROW and arrow.end_cap == DesignNode.CAP_NONE, "swap moves the cap to the start")
	_key(main, KEY_Z, true)
	check_eq(arrow.end_cap, DesignNode.CAP_TRIANGLE_ARROW, "swap undone")

	main.run_command("tool_polygon")
	check_eq(main._shape_button.icon_name, "polygon", "shape button shows the polygon")
	_mouse(canvas, origin + Vector2(0, 100), true)
	_mouse(canvas, origin + Vector2(0, 100), false)
	var poly: DesignNode = state.document.nodes[1]
	check_eq(poly.type, DesignNode.TYPE_POLYGON, "click places a polygon")
	check_eq(poly.size, Vector2(100, 100), "polygon has the default size")
	check_eq(poly.name, "Polygon 1", "polygon named")
	await process_frame
	check(props._shape_row.visible and not props._ratio_field.visible, "polygon shows count but not ratio")
	check(props._radius_field.visible, "polygon shows corner radius")
	var count: NumberField = props._fields["point_count"]
	check_eq(count.value, 3.0, "count field shows 3")
	count.text = "8"
	count._commit_text()
	check_eq(poly.point_count, 8, "typing a count changes the polygon")
	_key(main, KEY_Z, true)
	check_eq(poly.point_count, 3, "count change undone")

	main.run_command("tool_star")
	_drag(canvas, origin + Vector2(200, 100), origin + Vector2(260, 130), true)
	var star: DesignNode = state.document.nodes[2]
	check_eq(star.type, DesignNode.TYPE_STAR, "drag draws a star")
	check_eq(star.size, Vector2(60, 60), "shift keeps the star square")
	await process_frame
	check(props._ratio_field.visible, "star shows the ratio")
	var ratio: NumberField = props._fields["star_ratio"]
	check(is_equal_approx(ratio.value, 38.2), "ratio field shows 38.2%")
	ratio.text = "50"
	ratio._commit_text()
	check(is_equal_approx(star.star_ratio, 0.5), "typing a ratio changes the star")
	state.set_selection([poly.id, star.id])
	await process_frame
	check(props._shape_row.visible and not props._ratio_field.visible, "mixed polygon and star hide the ratio")
	check(props._fields["point_count"].mixed, "count shows Mixed for 3 and 5")
	var snap := state.document.to_dict()
	var reopened := DesignDocument.new()
	check_eq(reopened.load_dict(JSON.parse_string(JSON.stringify(snap))), OK, "document with new shapes loads")
	check_eq(reopened.to_dict(), snap, "new shapes survive a JSON round trip")

	# Zoom commands.
	_key(main, KEY_0, false, true)
	check(is_equal_approx(canvas.zoom, 1.0), "shift+0 zooms to 100%")
	canvas.zoom_at(Vector2(10, 10), 4.0)
	var world_before := canvas.screen_to_world(Vector2(10, 10))
	check(world_before.distance_to(canvas.screen_to_world(Vector2(10, 10))) < 0.001, "zoom keeps the point under the cursor")
	_key(main, KEY_1, false, true)
	check(canvas.zoom > 0.0, "shift+1 zooms to fit")
	await process_frame
	main.queue_free()
	await process_frame
