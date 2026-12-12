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
	_test("node serialization", _test_node_serialization)
	_test("document add, remove, order", _test_document_basics)
	_test("document save and load", _test_document_files)
	_test("document rejects bad files", _test_document_bad_files)
	_test("undo and redo of edits", _test_undo_redo)
	_test("layer ordering commands", _test_ordering)
	_test("clipboard and duplicate", _test_clipboard)
	_test("bounds mapping", _test_map_props)
	_test("rotation geometry", _test_rotation_geometry)
	_test("flipping", _test_flip)
	_test("rotate and flip commands", _test_rotate_commands)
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


func near(a: Variant, b: Variant, eps := 0.001) -> bool:
	if a is Vector2:
		return a.distance_to(b) <= eps
	if a is Rect2:
		return a.position.distance_to(b.position) <= eps and a.size.distance_to(b.size) <= eps
	return absf(float(a) - float(b)) <= eps


func check_near(a: Variant, b: Variant, what: String, eps := 0.001) -> void:
	check(near(a, b, eps), "%s (got %s, expected %s)" % [what, a, b])


func _test_rotation_geometry() -> void:
	var r := _rect(0, 0, 100, 50)
	r.rotation = 90.0
	check(r.is_transformed(), "rotated rect is transformed")
	check_near(r.get_bounds(), Rect2(25, -25, 50, 100), "90° bounds swap width and height")
	# Counter-clockwise: the box's top-left corner swings down to bottom-left.
	check_near(r.get_origin(), Vector2(25, 75), "origin of a quarter turn")
	check(r.hit_test(Vector2(50, -20), 0), "point inside the turned box hits")
	check(not r.hit_test(Vector2(5, 25), 0), "point outside the turned box misses")
	r.rotation = 45.0
	var half_diag := Vector2(100, 50).length() * 0.5
	check(r.get_bounds().size.x > 100.0 and r.get_bounds().size.x < half_diag * 2.0 + 0.01, "45° bounds grow")
	check_eq(r.get_outline().size(), 4, "rotated rect outline keeps 4 points")
	check(not r.intersects_rect(Rect2(-2, -12, 4, 4)), "marquee in the empty bounds corner misses")
	check(r.intersects_rect(Rect2(45, 20, 10, 10)), "marquee over the centre hits")
	r.rotation = 0.0
	r.rotate_about(Vector2(50, 25), 450.0)
	check_near(r.rotation, 90.0, "rotation is normalised")
	r.rotate_about(Vector2(50, 25), 90.0)
	check_near(r.rotation, 180.0, "180 stays 180")
	r.rotate_about(Vector2(50, 25), 180.0)
	check_eq(r.rotation, 0.0, "full turn returns to 0")
	check_near(r.position, Vector2.ZERO, "full turn about the centre keeps the box")
	r.rotate_about(Vector2(0, 0), -90.0)
	check_near(r.get_center(), Vector2(-25, 50), "turning about another point moves the centre")
	check_near(DesignNode.normalize_degrees(-180.0), 180.0, "-180 normalises to 180")
	check_near(DesignNode.normalize_degrees(-190.0), 170.0, "-190 normalises to 170")

	var l := DesignNode.create(DesignNode.TYPE_LINE)
	l.position = Vector2(0, 0)
	l.size = Vector2(100, 0)
	check_eq(l.get_rotation_degrees(), 0.0, "horizontal line has no angle")
	l.rotate_about(l.get_center(), 90.0)
	check_near(l.position, Vector2(50, 50), "line start turns")
	check_near(l.get_end(), Vector2(50, -50), "line end turns")
	check_near(l.get_rotation_degrees(), 90.0, "line angle reported")
	check_eq(l.rotation, 0.0, "lines store no rotation")
	l.set_rotation_degrees(45.0)
	check_near(l.get_rotation_degrees(), 45.0, "set line angle")
	check_near(l.get_center(), Vector2(50, 0), "line turns about its middle")

	var e := _rect(0, 0, 10, 10)
	e.rotation = 30.0
	e.flip_x = true
	var copy := DesignNode.from_dict(e.to_dict())
	check_eq(copy.to_dict(), e.to_dict(), "rotation and flips survive a round trip")
	var old := DesignNode.from_dict({"type": "rect", "x": 1})
	check(not old.is_transformed(), "files without rotation load unrotated")
	var line_dict := DesignNode.from_dict({"type": "line", "rotation": 30, "flip_x": true})
	check(not line_dict.is_transformed(), "lines ignore stored rotation")


func _test_flip() -> void:
	var r := _rect(0, 0, 100, 50)
	r.flip_about(Vector2(200, 0), true)
	check(r.flip_x, "horizontal flip sets flip_x")
	check_near(r.position, Vector2(300, 0), "flip mirrors across the pivot")
	check_near(r.get_origin(), Vector2(400, 0), "flipped origin is the far corner")
	r.flip_about(r.get_center(), true)
	check(not r.flip_x, "flipping twice restores")
	r.rotation = 30.0
	var corners_before := r.get_corners()
	r.flip_about(r.get_center(), false)
	check_near(r.rotation, -30.0, "vertical flip negates the angle")
	check(r.flip_y, "vertical flip sets flip_y")
	var c := r.get_center()
	var mirrored := true
	for p in corners_before:
		var m := Vector2(p.x, 2.0 * c.y - p.y)
		var found := false
		for q in r.get_corners():
			found = found or near(q, m)
		mirrored = mirrored and found
	check(mirrored, "flipped corners are the mirrored corners")
	var l := DesignNode.create(DesignNode.TYPE_LINE)
	l.size = Vector2(100, 20)
	l.flip_about(Vector2(50, 10), true)
	check_near(l.position, Vector2(100, 0), "line flip mirrors the start")
	check_near(l.get_end(), Vector2(0, 20), "line flip mirrors the end")


func _test_rotate_commands() -> void:
	var s := _state()
	var a := _rect(0, 0, 100, 50)
	var b := _rect(200, 0, 100, 50)
	s.add_new_nodes([a, b], "Add")
	a = s.document.get_node_by_id(a.id)
	b = s.document.get_node_by_id(b.id)
	s.set_selection([a.id])
	s.rotate_selected(-90.0)
	check_near(a.rotation, -90.0, "rotate 90° right turns clockwise")
	check_near(a.get_bounds(), Rect2(25, -25, 50, 100), "turned in place")
	s.undo_redo.undo()
	check_eq(a.rotation, 0.0, "rotate undone")
	s.set_selection([a.id, b.id])
	s.flip_selected(true)
	check_near(a.position, Vector2(200, 0), "multi flip swaps places")
	check(a.flip_x and b.flip_x, "multi flip flips each layer")
	s.undo_redo.undo()
	check_near(a.position, Vector2.ZERO, "flip undone")
	check(not a.flip_x, "flip state undone")
	s.rotate_selected(90.0)
	check_near(a.get_center(), Vector2(150, 125), "multi rotate turns about the selection centre")
	check_near(b.rotation, 90.0, "each layer turns")
	s.free()

	var snap := {"r": _rect(0, 0, 100, 50).to_dict()}
	snap["r"]["rotation"] = 90.0
	var m := AppState.map_props(snap["r"], Rect2(25, -25, 50, 100), Rect2(25, -25, 100, 100))
	check_near(Vector2(m["width"], m["height"]), Vector2(100, 100), "quarter turn stretches the right side")
	snap["r"]["rotation"] = 45.0
	var bounds := AppState.snapshot_bounds(snap)
	var m2 := AppState.map_props(snap["r"], bounds, Rect2(bounds.position, bounds.size * 2.0))
	check_near(Vector2(m2["width"], m2["height"]), Vector2(200, 100), "uniform scale keeps proportions")
	check_near(float(m2["rotation"]), 45.0, "uniform scale keeps the angle")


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
	RecentFiles.storage_path = "user://test_recent_files.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RecentFiles.storage_path))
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
	check_eq(main.workspaces.size(), 2, "Ctrl+N opens a second tab")
	check(main.state != state, "the new tab has its own document")
	check_eq(main.state.document.get_node_count(), 0, "new tab is empty")
	var copy_path := path.get_basename() + "_copy.gdesign"
	DirAccess.copy_absolute(path, copy_path)
	main.open_path(copy_path)
	check_eq(main.workspaces.size(), 2, "opening reuses the untouched tab")
	check_eq(main.current_index, 1, "the opened file is in the second tab")
	check_eq(main.state.document.to_dict(), before, "reopened document matches")
	main.open_path(path)
	check_eq(main.current_index, 0, "opening an already open file switches to its tab")
	check_eq(RecentFiles.list(), [path, copy_path], "recent files, most recent first")
	main.close_tab(1)
	await process_frame
	check_eq(main.workspaces.size(), 1, "closing a clean tab")
	check(main.state == state, "the first tab is active again")
	main.show_home()
	check(main.active() == null and main._home.visible, "Home shows the home view")
	await process_frame
	check_eq(main._home._grid.get_child_count(), 2, "home lists the recent files")
	check(not _key(main, KEY_DELETE), "editing keys do nothing on Home")
	main._select(0)
	check(main.active().visible and not main._home.visible, "back to the file tab")
	var tab_bar: FileTabBar = main._tabs
	check_eq(tab_bar.tabs.size(), 1, "tab bar shows one tab")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(copy_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RecentFiles.storage_path))

	# Alignment.
	state.set_selection([rect.id, ellipse.id])
	main.run_command("align_top")
	check_eq(ellipse.get_bounds().position.y, rect.get_bounds().position.y, "align top")
	state.undo_redo.undo()

	# View options and panels.
	var ws: EditorWorkspace = main.active()
	check(_key(main, KEY_R, false, true), "Shift+R handled")
	check(canvas.show_rulers, "rulers on")
	_key(main, KEY_Y, true)
	check(canvas.outline_mode, "outline mode on")
	_key(main, KEY_Y, true)
	_key(main, KEY_BACKSLASH, false, true)
	check(ws.minimized, "Shift+\\ minimizes the UI")
	check(not ws._left_panel.visible, "left panel hidden when minimized")
	state.set_selection([rect.id])
	check(ws._right_panel.visible, "design panel returns for a selection")
	state.clear_selection()
	check(not ws._right_panel.visible, "and hides again without one")
	_key(main, KEY_BACKSLASH, false, true)
	check(ws._left_panel.visible, "UI restored")
	_key(main, KEY_F, true)
	check(ws.layers.is_searching(), "Ctrl+F opens find")
	ws.layers.set_filter("rect")
	check(ws.layers.get_row(rect.id).visible and not ws.layers.get_row(ellipse.id).visible, "find filters layers by name")
	ws.layers.show_search(false)
	check(ws.layers.get_row(ellipse.id).visible, "closing find shows all layers")

	# Zoom commands.
	_key(main, KEY_0, false, true)
	check(is_equal_approx(canvas.zoom, 1.0), "shift+0 zooms to 100%")
	canvas.zoom_at(Vector2(10, 10), 4.0)
	var world_before := canvas.screen_to_world(Vector2(10, 10))
	check(world_before.distance_to(canvas.screen_to_world(Vector2(10, 10))) < 0.001, "zoom keeps the point under the cursor")
	_key(main, KEY_1, false, true)
	check(canvas.zoom > 0.0, "shift+1 zooms to fit")

	await _test_ui_rotation(main, canvas, state)
	await process_frame
	main.queue_free()
	await process_frame


func _test_ui_rotation(main: Control, canvas: CanvasView, state: AppState) -> void:
	_current = "editor UI: rotation"
	print("• editor UI: rotation")
	state.new_document()
	canvas.reset_view()
	var r := _rect(0, 0, 100, 60)
	state.add_new_nodes([r], "Add")
	r = state.document.get_node_by_id(r.id)
	await process_frame

	# Drag from just outside the top-right corner, a quarter turn clockwise.
	var c := canvas.world_to_screen(r.get_center())
	var start := canvas.world_to_screen(Vector2(100, 0)) + Vector2(8, -8)
	check(canvas._rotate_corner_at(start) != -1, "rotate zone outside a corner")
	check_eq(canvas._handle_at(start), -1, "rotate zone is not a resize handle")
	check_eq(canvas._rotate_corner_at(canvas.world_to_screen(Vector2(90, 10))), -1, "no rotate zone inside the box")
	var rel := start - c
	var end := c + Vector2(-rel.y, rel.x).rotated(0.05)
	_drag(canvas, start, end, true)
	check_near(r.rotation, -90.0, "shift snaps the angle to 15° steps")
	check_near(r.get_center(), Vector2(50, 30), "rotation turns about the centre")
	_key(main, KEY_Z, true)
	check_eq(r.rotation, 0.0, "canvas rotation undone in one step")
	_drag(canvas, start, start + Vector2(-20, 30))
	check(not is_zero_approx(r.rotation) and absf(fmod(r.rotation, 15.0)) > 0.01, "without shift the angle is free (%s)" % r.rotation)
	_key(main, KEY_Z, true)

	# Resize a rotated layer along its own axes.
	state.set_props([r.id], {"rotation": 90.0}, "Rotate")
	await process_frame
	# Its own right edge (handle 3) now faces up the screen.
	var right_mid := canvas.world_to_screen(r.get_transform() * Vector2(100, 30))
	check_eq(canvas._handle_at(right_mid), 3, "edge handle follows the rotation")
	_drag(canvas, right_mid, right_mid + Vector2(0, -40))
	check_near(r.size, Vector2(140, 60), "dragging the turned edge changes the width")
	check_near(r.rotation, 90.0, "resizing keeps the angle")
	check_near(r.get_transform() * (r.position + Vector2(0, 30)), Vector2(50, 80), "opposite edge stays put")

	# Design panel: rotation field, X/Y of the turned corner, flip buttons.
	await process_frame
	var props: PropertiesPanel = main.properties
	var rot: NumberField = props._fields["rotation"]
	check_near(rot.value, 90.0, "rotation field shows the angle")
	check_near(props._fields["x"].value, r.get_origin().x, "X shows the turned corner")
	check_near(props._fields["width"].value, 140.0, "W shows the layer's own width")
	rot.text = "30"
	rot._commit_text()
	check_near(r.rotation, 30.0, "typing an angle rotates")
	var center := r.get_center()
	var x: NumberField = props._fields["x"]
	x.text = "500"
	x._commit_text()
	check_near(r.get_origin().x, 500.0, "typing X moves the turned corner")
	check_near(r.get_center().y, center.y, "typing X keeps Y")
	var origin := r.get_origin()
	var w: NumberField = props._fields["width"]
	w.text = "40"
	w._commit_text()
	check_near(r.size.x, 40.0, "typing W resizes the own box")
	check_near(r.get_origin(), origin, "typing W keeps the turned corner")
	props._on_turn_button("flip_horizontal")
	check(r.flip_x, "flip button flips")
	check_near(r.rotation, -30.0, "flip mirrors the angle")
	check(_key(main, KEY_H, false, true), "Shift+H handled")
	check(not r.flip_x, "Shift+H flips back")
	check(_key(main, KEY_V, false, true), "Shift+V handled")
	check(r.flip_y, "Shift+V flips vertically")
	check_eq(state.tool, AppState.Tool.MOVE, "Shift+V does not change the tool")
	props._on_turn_button("rotate_90")
	check_near(r.get_rotation_degrees(), -120.0, "rotate 90° right")
	await process_frame
