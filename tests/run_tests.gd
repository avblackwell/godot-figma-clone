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
	_test("path geometry", _test_path_geometry)
	_test("vector layers", _test_vector_node)
	_test("point editing commands", _test_point_commands)
	_test("hierarchy in the document", _test_hierarchy_model)
	_test("files keep the hierarchy", _test_hierarchy_files)
	_test("group, frame and ungroup", _test_group_ungroup)
	_test("containers carry their children", _test_container_transforms)
	_test("click picking rules", _test_picking)
	_test("moving layers between containers", _test_move_layers)
	_test("copy, duplicate and delete subtrees", _test_subtree_clipboard)
	_test("ordering and selecting inside containers", _test_nested_ordering)
	await _test_ui()
	await _test_containers_ui()
	await _test_path_ui()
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


# --- Frames and groups ------------------------------------------------------

func _id(node: DesignNode) -> String:
	return node.id if node else ""


func _node(type: String, x: float, y: float, w: float, h: float, parent := "") -> DesignNode:
	var n := DesignNode.create(type)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.parent_id = parent
	return n


func _test_hierarchy_model() -> void:
	var doc := DesignDocument.new()
	var frame := _node("frame", 0, 0, 200, 200)
	var group := _node("group", 0, 0, 0, 0, frame.id)
	var a := _node("rect", 10, 10, 20, 20, group.id)
	var b := _node("ellipse", 50, 60, 30, 30, group.id)
	for n in [frame, group, a, b]:
		doc.add_node(n)
	check_eq(group.get_bounds(), Rect2(10, 10, 70, 80), "group fits its children")
	doc.set_node_props(b.id, {"x": 100.0})
	check_eq(group.get_bounds(), Rect2(10, 10, 120, 80), "group refits when a child moves")
	check_eq(doc.get_children(group.id), [a, b], "children back to front")
	check_eq(doc.get_ancestors(a.id), [group, frame], "ancestors nearest first")
	check(doc.is_ancestor_of(frame.id, a.id), "frame is an ancestor of a")
	check_eq(doc.get_descendant_ids(frame.id), [group.id, a.id, b.id], "descendants depth-first")
	check_eq(doc.get_parent_frame(a.id), frame, "parent frame skips groups")
	doc.set_node_props(frame.id, {"parent_id": a.id})
	check_eq(frame.parent_id, "", "a container cannot move into its own descendant")
	doc.set_node_props(a.id, {"parent_id": b.id})
	check_eq(a.parent_id, group.id, "only frames and groups can hold layers")
	check_eq(doc.node_at(Vector2(20, 20), 0), a, "hit test finds the leaf inside a group")
	check_eq(doc.node_at(Vector2(190, 190), 0), frame, "frame background is hit")
	var outside := _node("rect", 250, 10, 20, 20, frame.id)
	doc.add_node(outside)
	check_eq(doc.node_at(Vector2(255, 15), 0), null, "clipped children are not hit outside the frame")
	frame.clip_content = false
	check_eq(doc.node_at(Vector2(255, 15), 0), outside, "unclipped children are hit outside the frame")
	frame.locked = true
	check_eq(doc.node_at(Vector2(20, 20), 0), null, "locked frames lock their children")
	check(doc.is_effectively_locked(a), "child of a locked frame is locked")
	check_eq(doc.get_content_bounds(), Rect2(0, 0, 200, 200), "content bounds use top-level layers")
	doc.remove_node(b.id)
	check_eq(group.get_bounds(), Rect2(10, 10, 20, 20), "group refits when a child is removed")


func _test_hierarchy_files() -> void:
	var doc := DesignDocument.new()
	var frame := _node("frame", 0, 0, 100, 100)
	frame.clip_content = false
	var child := _node("rect", 10, 10, 10, 10, frame.id)
	doc.add_node(frame)
	doc.add_node(child)
	var loaded := DesignDocument.new()
	check_eq(loaded.load_dict(doc.to_dict()), OK, "loads")
	check_eq(loaded.to_dict(), doc.to_dict(), "hierarchy round-trips")
	check_eq(loaded.get_node_by_id(child.id).parent_id, frame.id, "parent kept")
	check(not loaded.get_node_by_id(frame.id).clip_content, "clip content kept")
	var bad := {"format": DesignDocument.FORMAT, "version": 1, "nodes": [
		{"id": "a", "type": "group", "parent_id": "b"},
		{"id": "b", "type": "group", "parent_id": "a"},
		{"id": "c", "type": "rect", "parent_id": "missing"},
		{"id": "d", "type": "rect", "parent_id": "c"},
		{"id": "e", "type": "rect", "x": 5, "y": 5, "width": 10, "height": 10, "parent_id": "g"},
		{"id": "g", "type": "group", "x": 0, "y": 0, "width": 1, "height": 1},
	]}
	check_eq(loaded.load_dict(bad), OK, "loads a damaged hierarchy")
	check_eq(loaded.get_node_by_id("c").parent_id, "", "missing parent dropped")
	check_eq(loaded.get_node_by_id("d").parent_id, "", "non-container parent dropped")
	var cycle_broken := loaded.get_node_by_id("a").parent_id == "" or loaded.get_node_by_id("b").parent_id == ""
	check(cycle_broken, "parent cycle broken")
	check_eq(loaded.get_node_by_id("g").get_bounds(), Rect2(5, 5, 10, 10), "groups refit on load")


func _test_group_ungroup() -> void:
	var s := _state()
	var a := _rect(0, 0, 10, 10)
	var b := _rect(20, 20, 10, 10)
	var c := _rect(100, 100, 10, 10)
	s.add_new_nodes([a, b, c], "Add")
	s.set_selection([a.id, b.id])
	s.group_selected()
	check_eq(s.document.get_node_count(), 4, "group added")
	var group := s.document.get_node_by_id(s.selection[0])
	check(group.is_group(), "group selected after grouping")
	check_eq(group.name, "Group 1", "group named")
	check_eq(group.get_bounds(), Rect2(0, 0, 30, 30), "group fits the selection")
	check_eq(s.document.get_node_by_id(a.id).parent_id, group.id, "a inside the group")
	check_eq(s.document.get_order(), [group.id, a.id, b.id, c.id], "group takes the place of the frontmost grouped layer")
	s.undo_redo.undo()
	check_eq(s.document.get_node_count(), 3, "group undone")
	check_eq(s.document.get_node_by_id(a.id).parent_id, "", "child restored to the page")
	check_eq(s.document.get_order(), [a.id, b.id, c.id], "order restored")
	s.undo_redo.redo()
	check_eq(s.document.get_node_by_id(a.id).parent_id, group.id, "group redone")
	group = s.document.get_node_by_id(group.id)

	s.set_selection([group.id])
	s.ungroup_selected()
	check(not s.document.has_node_id(group.id), "ungroup removes the group")
	check_eq(s.selection, [a.id, b.id], "ungroup selects the released layers")
	check_eq(s.document.get_node_by_id(a.id).parent_id, "", "released to the page")
	s.undo_redo.undo()
	check(s.document.has_node_id(group.id), "ungroup undone")
	check_eq(s.document.get_node_by_id(b.id).parent_id, group.id, "children back in the group")

	s.set_selection([c.id, group.id])
	s.frame_selected()
	var frame := s.document.get_node_by_id(s.selection[0])
	check(frame.is_frame(), "frame selection makes a frame")
	check_eq(frame.get_bounds(), Rect2(0, 0, 110, 110), "frame fits the selection")
	check_eq(s.document.get_children(frame.id).map(func(n): return n.id), [group.id, c.id], "frame holds the selection in order")
	s.set_selection([frame.id])
	s.ungroup_selected()
	check_eq(s.document.get_node_by_id(group.id).parent_id, "", "ungrouping a frame releases its children")
	s.free()


func _test_container_transforms() -> void:
	var s := _state()
	var frame := _node("frame", 0, 0, 100, 100)
	var child := _node("rect", 10, 10, 20, 20, frame.id)
	var group := _node("group", 0, 0, 0, 0)
	var g1 := _node("rect", 200, 0, 50, 50, group.id)
	var g2 := _node("rect", 250, 50, 50, 50, group.id)
	s.add_new_nodes([frame, child, group, g1, g2], "Add")
	s.set_selection([frame.id])
	s.nudge_selected(Vector2(5, 0))
	check_eq(s.document.get_node_by_id(child.id).position, Vector2(15, 10), "nudging a frame moves its children")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(child.id).position, Vector2(10, 10), "nudge undone for children")

	var before := s.snapshot_subtrees([frame.id])
	var after := AppState.resize_subtrees(before, [frame.id], Rect2(0, 0, 100, 100), Rect2(-50, 0, 300, 100))
	s.commit_props("Resize", before, after)
	check_eq(s.document.get_node_by_id(frame.id).get_bounds(), Rect2(-50, 0, 300, 100), "frame resized")
	check_eq(s.document.get_node_by_id(child.id).get_bounds(), Rect2(-40, 10, 20, 20), "frame children keep size and offset")

	before = s.snapshot_subtrees([group.id])
	after = AppState.resize_subtrees(before, [group.id], Rect2(200, 0, 100, 100), Rect2(200, 0, 200, 50))
	s.commit_props("Resize", before, after)
	check_eq(s.document.get_node_by_id(g2.id).get_bounds(), Rect2(300, 25, 100, 25), "group children scale")
	check_eq(s.document.get_node_by_id(group.id).get_bounds(), Rect2(200, 0, 200, 50), "group follows")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(g2.id).get_bounds(), Rect2(250, 50, 50, 50), "group resize undone")
	check_eq(s.document.get_node_by_id(group.id).get_bounds(), Rect2(200, 0, 100, 100), "group bounds undone")
	s.free()


func _test_picking() -> void:
	var s := _state()
	var frame := _node("frame", 0, 0, 300, 300)
	var group := _node("group", 0, 0, 0, 0, frame.id)
	var a := _node("rect", 10, 10, 20, 20, group.id)
	var b := _node("rect", 50, 10, 20, 20, group.id)
	var inner := _node("frame", 100, 100, 100, 100, frame.id)
	var c := _node("rect", 110, 110, 20, 20, inner.id)
	var loose := _node("rect", 50, 50, 20, 20, frame.id)
	var outer_group := _node("group", 0, 0, 0, 0)
	var d := _node("rect", 400, 0, 20, 20, outer_group.id)
	s.add_new_nodes([frame, group, a, b, inner, c, loose, outer_group, d], "Add")
	s.clear_selection()
	check_eq(_id(s.pick_at(Vector2(15, 15), 0)), group.id, "click in a top-level frame picks the group, not its child")
	check_eq(_id(s.pick_at(Vector2(55, 55), 0)), loose.id, "children of top-level frames are picked directly")
	check_eq(_id(s.pick_at(Vector2(115, 115), 0)), inner.id, "nested frames are picked as a whole")
	check_eq(_id(s.pick_at(Vector2(405, 5), 0)), outer_group.id, "top-level groups are picked as a whole")
	check_eq(_id(s.pick_at(Vector2(250, 250), 0)), frame.id, "frame background picks the frame")
	check_eq(_id(s.pick_at(Vector2(15, 15), 0, true)), a.id, "deep pick finds the innermost layer")
	s.set_selection([group.id])
	check_eq(_id(s.pick_child_at(Vector2(15, 15), 0)), a.id, "double-click enters the selected group")
	s.set_selection([a.id])
	check_eq(_id(s.pick_at(Vector2(55, 15), 0)), b.id, "siblings of a selected child are picked directly")
	check(s.select_parent(), "select parent")
	check_eq(s.selection, [group.id], "parent selected")
	s.select_children()
	check_eq(s.selection, [a.id, b.id], "children selected")
	s.set_selection([group.id, a.id])
	check_eq(s.selection, [group.id], "a layer is never selected with its container")
	s.free()


func _test_move_layers() -> void:
	var s := _state()
	var frame := _node("frame", 0, 0, 100, 100)
	var a := _rect(10, 10, 10, 10)
	var b := _rect(30, 30, 10, 10)
	var group := _node("group", 0, 0, 0, 0)
	var g := _node("rect", 200, 200, 10, 10, group.id)
	s.add_new_nodes([frame, a, b, group, g], "Add")
	s.move_layers([a.id], frame.id)
	check_eq(s.document.get_node_by_id(a.id).parent_id, frame.id, "moved into the frame")
	check_eq(s.document.get_node_by_id(a.id).position, Vector2(10, 10), "position kept")
	s.move_layers([b.id], frame.id, a.id, false)
	check_eq(s.document.get_children(frame.id).map(func(n): return n.id), [b.id, a.id], "placed behind the anchor")
	s.move_layers([g.id], frame.id)
	check(not s.document.has_node_id(group.id), "a group left empty is removed")
	s.undo_redo.undo()
	check(s.document.has_node_id(group.id), "empty group removal undone")
	check_eq(s.document.get_node_by_id(g.id).parent_id, group.id, "child back in its group")
	s.move_layers([frame.id], a.id)
	check_eq(s.document.get_node_by_id(frame.id).parent_id, "", "a frame cannot move into its own child")
	s.move_layers([a.id], "", "", false)
	check_eq(s.document.get_order()[0], a.id, "moved to the back of the page")
	s.free()


func _test_subtree_clipboard() -> void:
	var s := _state()
	var frame := _node("frame", 0, 0, 100, 100)
	var a := _node("rect", 10, 10, 10, 10, frame.id)
	var other := _node("frame", 200, 0, 100, 100)
	s.add_new_nodes([frame, a, other], "Add")
	s.set_selection([frame.id])
	s.duplicate_selected()
	check_eq(s.document.get_node_count(), 5, "duplicate copies the frame and its child")
	var copy := s.document.get_node_by_id(s.selection[0])
	check_eq(copy.position, Vector2(10, 10), "copy offset")
	var copy_children := s.document.get_children(copy.id)
	check_eq(copy_children.size(), 1, "copy has its own child")
	check_eq(copy_children[0].position, Vector2(20, 20), "copied child offset")
	check(copy_children[0].id != a.id, "copied child has a new id")
	s.set_selection([a.id])
	s.copy_selected()
	s.paste()
	var pasted := s.document.get_node_by_id(s.selection[0])
	check_eq(pasted.parent_id, frame.id, "paste goes back into the original frame")
	s.set_selection([other.id])
	s.paste()
	check_eq(s.document.get_node_by_id(s.selection[0]).parent_id, other.id, "paste goes into the selected frame")
	var count := s.document.get_node_count()
	s.set_selection([frame.id])
	s.delete_selected()
	check_eq(s.document.get_node_count(), count - 3, "deleting a frame deletes its children")
	s.undo_redo.undo()
	check_eq(s.document.get_node_count(), count, "delete undone")
	check_eq(s.document.get_node_by_id(a.id).parent_id, frame.id, "children restored in the frame")
	s.free()


func _test_nested_ordering() -> void:
	var s := _state()
	var top := _rect(0, 0, 1, 1)
	var frame := _node("frame", 0, 0, 100, 100)
	var a := _node("rect", 0, 0, 1, 1, frame.id)
	var b := _node("rect", 0, 0, 1, 1, frame.id)
	var c := _node("rect", 0, 0, 1, 1, frame.id)
	s.add_new_nodes([frame, a, b, c, top], "Add")
	s.set_selection([a.id])
	s.bring_to_front()
	check_eq(s.document.get_children(frame.id).map(func(n): return n.id), [b.id, c.id, a.id], "bring to front stays inside the frame")
	check_eq(s.document.get_order(), [frame.id, b.id, c.id, a.id, top.id], "list stays depth-first")
	s.send_backward()
	check_eq(s.document.get_children(frame.id).map(func(n): return n.id), [b.id, a.id, c.id], "send backward among siblings")
	s.select_all()
	check_eq(s.selection, [b.id, a.id, c.id], "select all picks the siblings")
	s.clear_selection()
	s.select_all()
	check_eq(s.selection, [frame.id, top.id], "select all on the page picks top-level layers")
	s.free()


func _vec(world_pts: Array, closed := false, ins := [], outs := []) -> DesignNode:
	var pts := PackedVector2Array(world_pts)
	var i_arr := PackedVector2Array(ins)
	var o_arr := PackedVector2Array(outs)
	i_arr.resize(pts.size())
	o_arr.resize(pts.size())
	var n := DesignNode.create(DesignNode.TYPE_VECTOR)
	n.apply_dict(DesignNode.path_props(pts, i_arr, o_arr, closed), false)
	return n


func _test_path_geometry() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(100, 0)])
	var none := PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
	check_eq(PathGeometry.bounds(pts, none, none, false), Rect2(0, 0, 100, 0), "straight bounds")
	# An arch: both handles point up by 40, so the curve peaks at 30 (3/4 of 40).
	var up := PackedVector2Array([Vector2.ZERO, Vector2(0, -40)])
	var up_out := PackedVector2Array([Vector2(0, -40), Vector2.ZERO])
	var b := PathGeometry.bounds(pts, up, up_out, false)
	check(is_equal_approx(b.position.y, -30.0), "curve bounds reach the peak, not the handles (%s)" % b)
	check(is_equal_approx(b.size.x, 100.0), "curve bounds keep the end points")
	var seg := PathGeometry.segment(pts, up, up_out, 0)
	var halves := PathGeometry.split(seg, 0.5)
	check(halves[0][3].distance_to(PathGeometry.cubic_point(seg, 0.5)) < 0.001, "split point lies on the curve")
	check(PathGeometry.cubic_point(halves[1], 0.5).distance_to(PathGeometry.cubic_point(seg, 0.75)) < 0.001, "split keeps the shape")
	var r := PathGeometry.closest_on_segment(seg, Vector2(50, -40))
	check(absf(r[0] - 10.0) < 0.01 and absf(r[1] - 0.5) < 0.01, "closest point on a curve (%s)" % [r])
	var noisy := PackedVector2Array()
	for i in 101:
		noisy.append(Vector2(i, 0.2 * sin(i)))
	check_eq(PathGeometry.simplify(noisy, 1.0).size(), 2, "simplify drops points within tolerance")
	var zig := PackedVector2Array([Vector2(0, 0), Vector2(50, 50), Vector2(100, 0)])
	check_eq(PathGeometry.simplify(zig, 1.0).size(), 3, "simplify keeps real corners")
	var smooth := PathGeometry.smooth_handles(zig, false)
	check_eq(smooth[0][0], Vector2.ZERO, "open path start has no incoming handle")
	check(smooth[1][1].x > 0.0 and is_zero_approx(smooth[1][1].y), "middle handle follows the tangent")
	check_eq(PathGeometry.flatten(zig, PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]), PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]), true).size(), 3, "closed straight path flattens to its corners")
	check_eq(PathGeometry.mirror(Vector2(10, 0), Vector2(-5, 0), false), Vector2(-5, 0), "mirror angle keeps the other length")
	check_eq(PathGeometry.mirror(Vector2(10, 0), Vector2(-5, 0), true), Vector2(-10, 0), "mirror length mirrors fully")


func _test_vector_node() -> void:
	var tri := _vec([Vector2(10, 10), Vector2(110, 10), Vector2(60, 60)], true)
	check_eq(tri.get_bounds(), Rect2(10, 10, 100, 50), "vector bounds follow its points")
	check_eq(tri.path_points[0], Vector2.ZERO, "points are stored relative to the layer")
	check_eq(DesignDocument.new().next_name("vector"), "Vector 1", "vectors are named Vector")
	check(tri.hit_test(Vector2(60, 10), 1.0), "stroke of a vector hits")
	check(not tri.hit_test(Vector2(60, 30), 1.0), "inside of an unfilled vector misses")
	tri.fill = Color.RED
	check(tri.hit_test(Vector2(60, 30), 1.0), "inside of a filled closed vector hits")
	var copy := DesignNode.from_dict(tri.to_dict())
	check_eq(copy.to_dict(), tri.to_dict(), "vector round trip keeps points")
	check(copy.path_closed, "closed flag survives")
	tri.apply_dict({"width": 200.0})
	check_eq(tri.get_path_world_points()[1], Vector2(210, 10), "resizing scales the points")
	tri.apply_dict({"x": 0.0})
	check_eq(tri.get_path_world_points()[0], Vector2(0, 10), "moving moves the points")
	var snap := tri.to_dict()
	var flat := AppState.map_props(snap, tri.get_bounds(), Rect2(0, 10, 0, 50))
	tri.apply_dict(flat)
	var back := AppState.map_props(snap, tri.get_bounds(), Rect2(0, 10, 200, 50))
	back = AppState.map_props(snap, Rect2(0, 10, 200, 50), Rect2(0, 10, 200, 50))
	tri.apply_dict(back)
	check_eq(tri.get_path_world_points()[1], Vector2(200, 10), "squashing flat mid-drag loses nothing")
	var straight := _vec([Vector2(0, 0), Vector2(100, 0)])
	straight.apply_dict({"height": 50.0})
	check_eq(straight.size.y, 0.0, "a flat path stays flat")
	var doc := DesignDocument.new()
	doc.add_node(tri)
	var loaded := DesignDocument.new()
	check_eq(loaded.load_dict(JSON.parse_string(JSON.stringify(doc.to_dict()))), OK, "document with a vector loads")
	check_eq(loaded.to_dict(), doc.to_dict(), "vector survives JSON")


func _test_point_commands() -> void:
	var s := _state()
	var v := _vec([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)], true)
	s.add_new_nodes([v], "Add")
	v = s.document.get_node_by_id(v.id) # the document holds its own copy
	check(s.enter_path_edit(v.id, [1]), "enter point editing")
	check_eq(s.point_selection, [1], "initial point selection")
	s.nudge_points(Vector2(5, 0))
	check_eq(v.get_path_world_points()[1], Vector2(105, 0), "nudge moves selected points")
	check_eq(v.get_bounds().size.x, 105.0, "bounds follow the points")
	s.undo_redo.undo()
	check_eq(v.get_path_world_points()[1], Vector2(100, 0), "nudge undone")
	s.set_point_selection([0, 1])
	s.delete_points()
	check_eq(v.path_points.size(), 2, "delete removes points")
	check(not v.path_closed, "two points cannot stay closed")
	s.undo_redo.undo()
	v = s.document.get_node_by_id(v.id)
	check_eq(v.path_points.size(), 4, "delete points undone")
	s.set_point_selection([0, 1, 2])
	s.delete_points()
	check(not s.document.has_node_id(v.id), "deleting all but one point deletes the layer")
	check(not s.is_editing_path(), "editing stops when the layer goes")
	s.undo_redo.undo()
	check(s.document.has_node_id(v.id), "layer comes back on undo")
	s.enter_path_edit(v.id)
	s.set_selection([])
	check(not s.is_editing_path(), "selecting something else stops editing")
	s.free()


# --- UI smoke test ----------------------------------------------------------

func _mouse(canvas: Control, pos: Vector2, pressed: bool, shift := false, double := false, ctrl := false, alt := false) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.double_click = double
	ev.position = pos
	ev.global_position = canvas.get_global_transform() * pos
	ev.shift_pressed = shift
	ev.ctrl_pressed = ctrl
	ev.command_or_control_autoremap = ctrl
	ev.alt_pressed = alt
	canvas._gui_input(ev)


func _tap(canvas: Control, pos: Vector2, double := false) -> void:
	_mouse(canvas, pos, true, false, double)
	_mouse(canvas, pos, false)


func _hover(canvas: Control, pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = canvas.get_global_transform() * pos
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


func _key(main: Node, keycode: Key, ctrl := false, shift := false, alt := false) -> bool:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	ev.ctrl_pressed = ctrl
	ev.command_or_control_autoremap = ctrl
	ev.shift_pressed = shift
	ev.alt_pressed = alt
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
	await process_frame
	main.queue_free()
	await process_frame


func _click(canvas: Control, pos: Vector2, shift := false) -> void:
	_mouse(canvas, pos, true, shift)
	_mouse(canvas, pos, false, shift)


func _test_containers_ui() -> void:
	_current = "frames and groups UI"
	print("• frames and groups UI")
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var layers: LayersPanel = main.layers
	var o := canvas.world_to_screen(Vector2.ZERO)

	# Two rectangles, then a frame drawn around the first adopts it.
	state.set_tool(AppState.Tool.RECT)
	_drag(canvas, o + Vector2(20, 20), o + Vector2(60, 60))
	var r1: DesignNode = state.document.nodes[0]
	state.set_tool(AppState.Tool.RECT)
	_drag(canvas, o + Vector2(300, 20), o + Vector2(340, 60))
	var r2: DesignNode = state.document.nodes[1]
	check(_key(main, KEY_F), "F picks the frame tool")
	check_eq(state.tool, AppState.Tool.FRAME, "frame tool active")
	_drag(canvas, o, o + Vector2(200, 200))
	var frame := state.document.get_node_by_id(state.selection[0])
	check(frame.is_frame(), "frame drawn and selected")
	check_eq(frame.name, "Frame 1", "frame named")
	check_eq(frame.get_bounds(), Rect2(0, 0, 200, 200), "frame bounds")
	check_eq(r1.parent_id, frame.id, "frame adopts the layer it encloses")
	check_eq(r2.parent_id, "", "layers outside stay on the page")
	check_eq(state.tool, AppState.Tool.MOVE, "back to Move after drawing a frame")
	_key(main, KEY_Z, true)
	check(not state.document.has_node_id(frame.id), "drawing the frame undone in one step")
	check_eq(r1.parent_id, "", "adopted layer released by undo")
	_key(main, KEY_Z, true, true)
	frame = state.document.get_node_by_id(frame.id)
	r1 = state.document.get_node_by_id(r1.id)

	# A shape drawn inside the frame goes into it.
	_key(main, KEY_O)
	_drag(canvas, o + Vector2(100, 100), o + Vector2(140, 140))
	var dot := state.document.get_node_by_id(state.selection[0])
	check_eq(dot.parent_id, frame.id, "shape drawn in a frame goes into it")

	# Clicks: a child of a top-level frame is picked directly.
	_click(canvas, o + Vector2(40, 40))
	check_eq(state.selection, [r1.id], "click picks the frame's child")
	# Clicking the frame's empty background selects the frame.
	_click(canvas, o + Vector2(180, 20))
	check_eq(state.selection, [frame.id], "click on frame background selects it")
	# Clicking its name label works too.
	state.clear_selection()
	var label := canvas._frame_label_rect(frame)
	_click(canvas, label.get_center())
	check_eq(state.selection, [frame.id], "click on the frame name selects it")
	# Dragging from the background of an unselected frame draws a marquee.
	state.clear_selection()
	_drag(canvas, o + Vector2(10, 190), o + Vector2(130, 130))
	check_eq(state.selection, [dot.id], "marquee inside a frame selects its children")

	# Dragging the selected frame moves its children.
	state.set_selection([frame.id])
	_drag(canvas, o + Vector2(180, 20), o + Vector2(190, 30))
	check_eq(frame.position, Vector2(10, 10), "frame moved")
	check_eq(r1.position, Vector2(30, 30), "children move with the frame")
	_key(main, KEY_Z, true)
	check_eq(r1.position, Vector2(20, 20), "move undone for children")

	# Group with Ctrl+G and select into it.
	state.set_selection([r1.id, dot.id])
	check(_key(main, KEY_G, true), "Ctrl+G handled")
	var group := state.document.get_node_by_id(state.selection[0])
	check(group.is_group(), "Ctrl+G groups")
	check_eq(group.parent_id, frame.id, "group stays in the frame")
	state.clear_selection()
	_click(canvas, o + Vector2(40, 40))
	check_eq(state.selection, [group.id], "click picks the group")
	_mouse(canvas, o + Vector2(40, 40), true, false, true)
	_mouse(canvas, o + Vector2(40, 40), false)
	check_eq(state.selection, [r1.id], "double-click selects inside the group")
	_key(main, KEY_ESCAPE)
	check_eq(state.selection, [group.id], "Esc selects the parent")
	_key(main, KEY_ENTER)
	check_eq(state.selection.size(), 2, "Enter selects the children")
	_key(main, KEY_ENTER, false, true)
	check_eq(state.selection, [group.id], "Shift+Enter selects the parent")

	# Layers panel shows the tree.
	await process_frame
	check(layers.is_expanded(frame.id), "selecting inside a frame expands it")
	check(layers.is_expanded(group.id), "and the group")
	var frame_row := layers.get_row(frame.id)
	var group_row := layers.get_row(group.id)
	var r1_row := layers.get_row(r1.id)
	check(frame_row != null and group_row != null and r1_row != null, "rows for every level")
	if frame_row and group_row and r1_row:
		check_eq([frame_row.depth, group_row.depth, r1_row.depth], [0, 1, 2], "rows are indented by depth")
		check(frame_row.get_index() < group_row.get_index() and group_row.get_index() < r1_row.get_index(), "children listed under their container")
	layers.toggle_expanded(frame.id)
	await process_frame
	check(layers.get_row(r1.id) == null, "collapsing hides children")
	layers.toggle_expanded(frame.id)
	await process_frame
	layers.drop_into([r2.id], group.id)
	check_eq(state.document.get_node_by_id(r2.id).parent_id, group.id, "dropping a row onto a group moves it in")
	_key(main, KEY_Z, true)
	check_eq(state.document.get_node_by_id(r2.id).parent_id, "", "layer drop undone")
	r2 = state.document.get_node_by_id(r2.id)

	# Dragging a layer out of the frame moves it onto the page, and back in.
	state.clear_selection()
	var r2_center := canvas.world_to_screen(r2.get_bounds().get_center())
	_drag(canvas, r2_center, canvas.world_to_screen(Vector2(160, 160)))
	check_eq(r2.parent_id, frame.id, "dragging a layer onto a frame moves it in")
	check_eq(state.selection, [r2.id], "dragged layer still selected")
	_drag(canvas, canvas.world_to_screen(Vector2(160, 160)), canvas.world_to_screen(Vector2(400, 160)))
	check_eq(r2.parent_id, "", "dragging it off the frame moves it out")
	_key(main, KEY_Z, true)
	check_eq(r2.parent_id, frame.id, "drag out undone")

	# Design panel measures X/Y from the parent frame.
	state.set_selection([frame.id])
	_key(main, KEY_RIGHT, false, true)
	state.set_selection([r2.id])
	await process_frame
	var props: PropertiesPanel = main.properties
	var x: NumberField = props._fields["x"]
	check_eq(x.value, r2.position.x - frame.position.x, "X is relative to the parent frame")
	x.text = "0"
	x._commit_text()
	check_eq(r2.position.x, frame.position.x, "typing X places relative to the frame")
	state.set_selection([frame.id])
	await process_frame
	check(props._clip_check.visible, "clip content shown for frames")
	props._clip_check.button_pressed = false
	check(not frame.clip_content, "clip content toggled off")

	# Frame selection and ungroup shortcuts.
	state.set_selection([group.id])
	_key(main, KEY_G, true, false, true)
	var wrapper := state.document.get_node_by_id(state.selection[0])
	check(wrapper.is_frame() and wrapper.parent_id == frame.id, "Ctrl+Alt+G frames the selection in place")
	_key(main, KEY_G, true, true)
	check(not state.document.has_node_id(wrapper.id), "Ctrl+Shift+G removes the frame")
	check_eq(state.document.get_node_by_id(group.id).parent_id, frame.id, "its child moves up a level")

	# Drawing still renders with clipping and nesting.
	frame.clip_content = true
	canvas.queue_redraw()
	await process_frame
	main.queue_free()
	await process_frame


func _test_path_ui() -> void:
	_current = "pen, pencil and point editing"
	print("• pen, pencil and point editing")
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var o := canvas.world_to_screen(Vector2.ZERO)

	# Pen: two corners, one curve, Enter finishes and starts point editing.
	check(_key(main, KEY_P), "P selects the pen")
	check_eq(state.tool, AppState.Tool.PEN, "pen tool active")
	_tap(canvas, o)
	_tap(canvas, o + Vector2(100, 0))
	_hover(canvas, o + Vector2(150, 50))
	await process_frame # draws the preview segment
	_drag(canvas, o + Vector2(100, 100), o + Vector2(130, 100))
	check_eq(state.document.get_node_count(), 1, "pen draws one layer")
	var v: DesignNode = state.document.nodes[0]
	check_eq(v.type, DesignNode.TYPE_VECTOR, "pen makes a vector")
	check_eq(v.path_points.size(), 3, "three points placed")
	check_eq(v.path_out[2], Vector2(30, 0), "dragging pulls the outgoing handle")
	check_eq(v.path_in[2], Vector2(-30, 0), "incoming handle mirrors it")
	check(v.stroke.a > 0.0 and v.fill.a == 0.0, "pen paths get a stroke and no fill")
	_key(main, KEY_BACKSPACE)
	check_eq(v.path_points.size(), 2, "Backspace removes the last point while drawing")
	_tap(canvas, o + Vector2(100, 100))
	check(_key(main, KEY_ENTER), "Enter finishes the path")
	check_eq(state.tool, AppState.Tool.MOVE, "back to Move after finishing")
	check(state.is_editing_path(), "finishing leaves the path in point editing")
	check_eq(state.editing_path_id, v.id, "editing the new path")
	await process_frame # draws the edit overlay
	check(_key(main, KEY_ESCAPE), "Esc stops editing")
	check(not state.is_editing_path(), "editing stopped")
	check_eq(state.selection, [v.id], "path stays selected")
	state.undo_redo.undo()
	check_eq(state.document.get_node_count(), 0, "one undo removes the whole path")
	state.undo_redo.redo()
	v = state.document.nodes[0]

	# Closing: click the first point.
	_key(main, KEY_P)
	var start := o + Vector2(300, 0)
	_tap(canvas, start)
	_tap(canvas, start + Vector2(80, 0))
	_tap(canvas, start + Vector2(40, 60))
	_tap(canvas, start + Vector2(1, 1))
	var tri: DesignNode = state.document.nodes[1]
	check(tri.path_closed, "clicking the first point closes the path")
	check_eq(tri.path_points.size(), 3, "closing adds no extra point")
	check(state.is_editing_path(), "closing finishes the path")
	_key(main, KEY_ENTER)

	# A single pen click leaves nothing behind.
	_key(main, KEY_P)
	_tap(canvas, o + Vector2(0, 300))
	_key(main, KEY_ESCAPE)
	check_eq(state.document.get_node_count(), 2, "a one-point path is discarded")
	_key(main, KEY_ESCAPE)
	check_eq(state.tool, AppState.Tool.MOVE, "second Esc returns to Move")

	# Point editing: double-click enters, drag a point, undo.
	_tap(canvas, start + Vector2(40, 0))
	check_eq(state.selection, [tri.id], "click selects the triangle")
	_tap(canvas, start + Vector2(40, 0), true)
	check(state.is_editing_path(), "double-click enters point editing")
	var apex := canvas.world_to_screen(tri.get_path_world_points()[2])
	_drag(canvas, apex, apex + Vector2(0, 20))
	check_eq(tri.get_path_world_points()[2], Vector2(340, 80), "dragging a point moves it")
	check_eq(state.point_selection, [2], "dragged point is selected")
	check_eq(tri.get_bounds().size.y, 80.0, "bounds follow the edit")
	_key(main, KEY_Z, true)
	check_eq(tri.get_path_world_points()[2], Vector2(340, 60), "point drag undone")
	check(state.is_editing_path(), "undo keeps point editing")

	# Ctrl-drag bends a corner into a curve; then drag its handle.
	_mouse(canvas, apex, true, false, false, true)
	_move(canvas, apex + Vector2(10, 0))
	_move(canvas, apex + Vector2(20, 0))
	_mouse(canvas, apex + Vector2(20, 0), false)
	check_eq(tri.path_out[2], Vector2(20, 0), "bend pulls out a handle")
	check_eq(tri.path_in[2], Vector2(-20, 0), "bend mirrors the other handle")
	var knob := apex + Vector2(20, 0)
	_drag(canvas, knob, knob + Vector2(0, 10))
	check_eq(tri.path_out[2], Vector2(20, 10), "dragging a handle moves it")
	check_eq(tri.path_in[2], Vector2(-20, -10), "the opposite handle stays mirrored")
	_tap(canvas, apex, true)
	check_eq(tri.path_out[2], Vector2.ZERO, "double-click turns a smooth point into a corner")

	# Double-click a segment to add a point on it.
	_tap(canvas, start + Vector2(40, 0), true)
	check_eq(tri.path_points.size(), 4, "double-click on a segment adds a point")
	check_eq(tri.get_path_world_points()[1], Vector2(340, 0), "new point sits on the segment")
	check_eq(state.point_selection, [1], "new point is selected")
	_key(main, KEY_RIGHT, false, true)
	check_eq(tri.get_path_world_points()[1], Vector2(350, 0), "arrow keys nudge points")
	_key(main, KEY_DELETE)
	check_eq(tri.path_points.size(), 3, "Delete removes the selected point")
	check_eq(state.document.get_node_count(), 2, "and keeps the layer")

	# Pen while editing continues an open path from its end.
	_key(main, KEY_ESCAPE)
	state.set_selection([v.id])
	_key(main, KEY_ENTER)
	check(state.is_editing_path(), "Enter on a selected vector edits its points")
	_key(main, KEY_P)
	check(state.is_editing_path(), "switching to the pen keeps point editing")
	var end := canvas.world_to_screen(v.get_path_world_points()[2])
	_tap(canvas, end)
	_tap(canvas, end + Vector2(-100, 0))
	_key(main, KEY_ENTER)
	check_eq(v.path_points.size(), 4, "pen continues the open path")
	_key(main, KEY_Z, true)
	check_eq(v.path_points.size(), 3, "continuing undoes in one step")
	_key(main, KEY_ESCAPE)

	# Pencil: freehand stroke is simplified into a smooth path.
	check(_key(main, KEY_P, false, true), "Shift+P selects the pencil")
	check_eq(state.tool, AppState.Tool.PENCIL, "pencil tool active")
	var p0 := o + Vector2(0, 200)
	_mouse(canvas, p0, true)
	for i in range(1, 61):
		var t := i / 60.0
		_move(canvas, p0 + Vector2(200.0 * t, 40.0 * sin(t * TAU)))
	_mouse(canvas, p0 + Vector2(200, 0), false)
	check_eq(state.document.get_node_count(), 3, "pencil draws a layer")
	var pen_line: DesignNode = state.document.nodes[2]
	check(pen_line.path_points.size() >= 3 and pen_line.path_points.size() < 30, "pencil stroke is simplified (%d points)" % pen_line.path_points.size())
	check(pen_line.path_out.size() > 1 and pen_line.path_out[1] != Vector2.ZERO, "pencil points are smooth")
	check(absf(pen_line.get_bounds().size.x - 200.0) < 1.0, "pencil path spans the stroke")
	check_eq(state.tool, AppState.Tool.PENCIL, "pencil stays active")
	_tap(canvas, o + Vector2(0, 400))
	check_eq(state.document.get_node_count(), 3, "a pencil click draws nothing")
	state.undo_redo.undo()
	check_eq(state.document.get_node_count(), 2, "pencil stroke undone")

	# Resizing a vector with the selection handles scales it.
	_key(main, KEY_V)
	state.set_selection([tri.id])
	var br := canvas.world_to_screen(tri.get_bounds().end)
	var old_size := tri.get_bounds().size
	_drag(canvas, br, br + Vector2(old_size.x, 0))
	check(absf(tri.get_bounds().size.x - old_size.x * 2.0) < 0.01, "resize scales the vector")

	# A path drawn inside a frame goes into it.
	var fr := DesignNode.create(DesignNode.TYPE_FRAME)
	fr.position = Vector2(-400, -400)
	fr.size = Vector2(200, 200)
	state.add_new_nodes([fr], "Add frame")
	_key(main, KEY_P)
	var f0 := canvas.world_to_screen(Vector2(-380, -380))
	_tap(canvas, f0)
	_tap(canvas, f0 + Vector2(50, 50))
	_key(main, KEY_ENTER)
	_key(main, KEY_ESCAPE)
	var inner: DesignNode = state.document.get_node_by_id(state.selection[0])
	check(inner.is_vector() and inner.parent_id == fr.id, "pen path drawn in a frame joins it")

	# Save and reopen keeps the paths.
	var path := ProjectSettings.globalize_path("user://path_test.gdesign")
	check_eq(state.save_file(path), OK, "save with vectors")
	var saved := state.document.to_dict()
	main.open_path(path)
	check_eq(state.document.to_dict(), saved, "vectors reopen unchanged")
	DirAccess.remove_absolute(path)
	await process_frame
	main.queue_free()
	await process_frame
