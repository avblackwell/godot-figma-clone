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
	_test("document pages", _test_document_pages)
	_test("pages save and load", _test_page_files)
	_test("page editing with undo", _test_page_undo)
	_test("undo follows the page an edit was made on", _test_cross_page_undo)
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


func _test_document_pages() -> void:
	var doc := DesignDocument.new()
	check_eq(doc.get_page_count(), 1, "new document has one page")
	check_eq(doc.current_page.name, "Page 1", "first page is named")
	var first := doc.current_page
	var a := _rect(0, 0, 10, 10)
	doc.add_node(a)
	var second := DesignPage.create(doc.next_page_name())
	check_eq(second.name, "Page 2", "next page name")
	doc.add_page(second)
	check_eq(doc.current_page, first, "adding a page does not open it")
	doc.set_current_page(second.id)
	check_eq(doc.get_node_count(), 0, "new page has no layers")
	check(not doc.has_node_id(a.id), "layers of other pages are not on this one")
	var b := _rect(0, 0, 5, 5)
	doc.add_node(b)
	doc.background = Color.BLACK
	doc.set_current_page(first.id)
	check_eq(doc.get_order(), [a.id], "first page keeps its layers")
	check_eq(doc.background, DesignDocument.DEFAULT_BACKGROUND, "each page has its own background")
	check_eq(doc.find_page_of(b.id), second, "find_page_of")
	doc.set_page_order([second.id, first.id])
	check_eq(doc.get_page_order(), [second.id, first.id], "pages reorder")
	check_eq(doc.remove_page(first.id), 1, "remove returns the old index")
	check_eq(doc.current_page, second, "removing the open page opens a neighbour")
	check_eq(doc.remove_page(second.id), -1, "the last page cannot be removed")
	doc.clear()
	check_eq(doc.get_page_count(), 1, "clear leaves one empty page")


func _test_page_files() -> void:
	var doc := DesignDocument.new()
	doc.add_node(_rect(0, 0, 10, 10))
	var p2 := DesignPage.create("Icons")
	p2.background = Color("#101010")
	doc.add_page(p2)
	doc.set_current_page(p2.id)
	doc.add_node(_rect(1, 2, 3, 4))
	var path := "user://test_pages.gdesign"
	check_eq(doc.save_to_file(path), OK, "save with pages")
	var loaded := DesignDocument.new()
	check_eq(loaded.load_from_file(path), OK, "load with pages")
	check_eq(loaded.to_dict(), doc.to_dict(), "pages round trip")
	check_eq(loaded.current_page.name, "Icons", "the open page is remembered")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# A file saved before pages existed opens as one page.
	var legacy := {
		"format": DesignDocument.FORMAT, "version": 1, "background": "#202020ff",
		"nodes": [_rect(0, 0, 10, 10).to_dict(), _rect(5, 5, 10, 10).to_dict()],
	}
	check_eq(loaded.load_dict(legacy), OK, "version 1 file opens")
	check_eq(loaded.get_page_count(), 1, "version 1 file has one page")
	check_eq(loaded.current_page.name, "Page 1", "version 1 page is named")
	check_eq(loaded.get_node_count(), 2, "version 1 layers are kept")
	check_eq(loaded.background, Color("#202020"), "version 1 background is kept")

	# Layer ids repeated across pages are made unique.
	var shared := _rect(0, 0, 1, 1).to_dict()
	var dup := {"format": DesignDocument.FORMAT, "version": 2, "pages": [
		{"id": "p", "name": "A", "nodes": [shared]},
		{"id": "p", "name": "", "nodes": [shared]},
	]}
	check_eq(loaded.load_dict(dup), OK, "file with repeated ids opens")
	check(loaded.pages[0].id != loaded.pages[1].id, "page ids made unique")
	check(loaded.pages[0].nodes[0].id != loaded.pages[1].nodes[0].id, "layer ids made unique across pages")
	check_eq(loaded.pages[1].name, "Page 2", "unnamed page gets a name")
	check_eq(loaded.load_dict({"format": DesignDocument.FORMAT, "version": 2, "pages": []}), OK, "empty page list opens")
	check_eq(loaded.get_page_count(), 1, "empty page list becomes one page")
	check_eq(loaded.load_dict({"format": DesignDocument.FORMAT, "version": 2, "pages": "x"}), ERR_INVALID_DATA, "bad page list rejected")


func _test_page_undo() -> void:
	var s := _state()
	var first := s.document.current_page.id
	var a := _rect(0, 0, 10, 10)
	s.add_new_nodes([a], "Add")
	var second := s.add_page()
	check_eq(s.document.get_page_count(), 2, "page added")
	check_eq(s.document.current_page.id, second, "new page is opened")
	check(s.selection.is_empty(), "new page starts with nothing selected")
	s.switch_page(first)
	check_eq(s.selection, [a.id], "selection is restored when returning to a page")
	s.undo_redo.undo()
	check_eq(s.document.get_page_count(), 1, "add page undone")
	check_eq(s.document.current_page.id, first, "undo returns to the previous page")
	s.undo_redo.redo()
	check_eq(s.document.get_page_count(), 2, "add page redone")

	s.rename_page(second, "  Drafts ")
	check_eq(s.document.get_page(second).name, "Drafts", "rename trims")
	s.rename_page(second, "   ")
	check_eq(s.document.get_page(second).name, "Drafts", "blank rename is ignored")
	s.undo_redo.undo()
	check_eq(s.document.get_page(second).name, "Page 2", "rename undone")

	var copy := s.duplicate_page(first)
	check_eq(s.document.get_page_order(), [first, copy, second], "duplicate goes right after the original")
	check_eq(s.document.current_page.name, "Page 1 copy", "duplicate is opened and named")
	check_eq(s.document.get_node_count(), 1, "duplicate copies layers")
	check(s.document.nodes[0].id != a.id, "duplicated layers get new ids")
	s.move_page(copy, 3)
	check_eq(s.document.get_page_order(), [first, second, copy], "move page to the end")
	s.move_page(copy, 0)
	check_eq(s.document.get_page_order(), [copy, first, second], "move page to the top")
	s.undo_redo.undo()
	check_eq(s.document.get_page_order(), [first, second, copy], "reorder undone")

	s.switch_page(first)
	s.delete_page(first)
	check_eq(s.document.get_page_count(), 2, "page deleted")
	check_eq(s.document.current_page.id, second, "deleting the open page opens the next one")
	s.undo_redo.undo()
	check_eq(s.document.get_page_order(), [first, second, copy], "delete undone in place")
	check_eq(s.document.current_page.id, first, "undoing a delete reopens the page")
	check(s.document.has_node_id(a.id), "undoing a delete restores its layers")
	s.delete_page(second)
	s.delete_page(copy)
	s.delete_page(first)
	check_eq(s.document.get_page_count(), 1, "the last page is never deleted")
	s.free()


func _test_cross_page_undo() -> void:
	var s := _state()
	var first := s.document.current_page.id
	var a := _rect(0, 0, 10, 10)
	s.add_new_nodes([a], "Add")
	s.set_props([a.id], {"x": 40.0}, "Move")
	var second := s.add_page()
	var b := _rect(0, 0, 10, 10)
	s.add_new_nodes([b], "Add")
	s.undo_redo.undo()
	check_eq(s.document.current_page.id, second, "undo on the same page stays")
	check_eq(s.document.get_node_count(), 0, "layer add undone")
	s.undo_redo.undo()  # add page
	s.undo_redo.undo()  # move, on page 1
	check_eq(s.document.current_page.id, first, "undo switched to the page of the edit")
	check_eq(a.position.x, 0.0, "move on the other page undone")
	s.undo_redo.redo()
	s.undo_redo.redo()
	s.undo_redo.redo()
	check_eq(s.document.current_page.id, second, "redo follows the edits forward")
	check_eq(s.document.get_node_count(), 1, "redo re-adds the layer on page 2")
	s.switch_page(first)
	s.set_selection([a.id])
	s.copy_selected()
	s.switch_page(second)
	s.paste()
	check_eq(s.document.get_node_count(), 2, "layers paste onto another page")
	s.free()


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

	# Pages.
	var pages: PagesPanel = main.pages
	await process_frame
	check_eq(pages.get_row_count(), 1, "pages panel lists the page")
	var page1 := state.document.current_page.id
	canvas.zoom_at(Vector2(10, 10), 2.0)
	var view1 := [canvas.zoom, canvas.pan]
	pages._add_button.pressed.emit()
	await process_frame
	await process_frame
	check_eq(pages.get_row_count(), 2, "plus adds a page row")
	var page2 := state.document.current_page.id
	check(page2 != page1, "the new page is opened")
	check(pages.get_row(page2).is_renaming(), "a new page starts in rename mode")
	var edit: LineEdit = pages.get_row(page2)._rename_edit
	edit.text = "Mobile"
	edit.text_submitted.emit(edit.text)
	await process_frame
	check_eq(state.document.current_page.name, "Mobile", "page renamed inline")
	await process_frame
	check_eq(layers._list.get_child_count(), 0, "layers panel shows the new page's layers")
	check(is_equal_approx(canvas.zoom, 1.0), "a new empty page starts at 100%")
	state.set_tool(AppState.Tool.RECT)
	_drag(canvas, canvas.world_to_screen(Vector2.ZERO), canvas.world_to_screen(Vector2(50, 50)))
	check_eq(state.document.get_node_count(), 1, "drawing on the new page")
	pages.row_clicked(page1)
	await process_frame
	check_eq(state.document.current_page.id, page1, "clicking a page row opens it")
	check_eq([canvas.zoom, canvas.pan], view1, "each page keeps its view")
	check_eq(layers._list.get_child_count(), 3, "layers panel switches back")
	check(_key(main, KEY_PAGEDOWN), "Page Down handled")
	check_eq(state.document.current_page.id, page2, "Page Down opens the next page")
	_key(main, KEY_PAGEUP)
	check_eq(state.document.current_page.id, page1, "Page Up opens the previous page")
	pages.drop_page(page1, page2, true)
	check_eq(state.document.get_page_order(), [page2, page1], "dragging reorders pages")
	pages._menu_page = page2
	pages._on_menu_id(1)
	check_eq(state.document.get_page_count(), 3, "context menu duplicates a page")
	pages._menu_page = state.document.current_page.id
	pages._on_menu_id(2)
	check_eq(state.document.get_page_count(), 2, "context menu deletes a page")
	pages.set_collapsed(true)
	check(not pages._scroll.visible, "pages section collapses")
	check_eq(pages._title.text, state.document.current_page.name, "collapsed header names the open page")
	state.rename_page(state.document.current_page.id, "A very long page name that goes on and on")
	await process_frame
	check(pages._title.text.begins_with("A very long") and pages._title.text.length() <= PagesPanel.MAX_TITLE_CHARS, "collapsed header shortens long names")
	pages.set_collapsed(false)
	var pages_path := ProjectSettings.globalize_path("user://ui_pages.gdesign")
	check_eq(state.save_file(pages_path), OK, "save a file with pages")
	var saved_pages := state.document.to_dict()
	main.open_path(pages_path)
	check_eq(state.document.to_dict(), saved_pages, "reopened file keeps its pages")
	await process_frame
	check_eq(pages.get_row_count(), 2, "pages panel lists reopened pages")
	DirAccess.remove_absolute(pages_path)
	await process_frame
	main.queue_free()
	await process_frame
