extends RefCounted
## Auto layout and constraints tests, run by run_tests.gd. Kept in their own
## file so other features can grow the main runner without conflicts.

var t: SceneTree


func _init(runner: SceneTree) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _node(type: String, x: float, y: float, w: float, h: float, parent := "") -> DesignNode:
	var n := DesignNode.create(type)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.parent_id = parent
	return n


func _al_frame(mode: String, props := {}) -> DesignNode:
	var f := _node("frame", 0, 0, 300, 100)
	f.layout_mode = mode
	f.apply_dict(props, false)
	return f


## Adds `nodes` and returns the document's own copies, in the same order.
func _add(s: AppState, nodes: Array) -> Array:
	s.add_new_nodes(nodes, "Add")
	return nodes.map(func(n): return s.document.get_node_by_id(n.id))


func _items(sizes: Array) -> Array:
	return sizes.map(func(s): return {"size": s})


func run_unit() -> void:
	_test_compute()
	_test_constrain()
	_test_document_layout()
	_test_nested_layout()
	_test_serialization()


func _test_compute() -> void:
	# Horizontal, fixed size, start aligned, with padding and gap.
	var f := _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_gap": 10, "padding_left": 5, "padding_top": 8, "padding_right": 5, "padding_bottom": 8})
	var r := AutoLayout.compute(f, _items([Vector2(40, 20), Vector2(60, 30)]))
	check_eq(r["size"], Vector2(300, 100), "fixed frame keeps its size")
	check_eq(r["rects"][0], Rect2(5, 8, 40, 20), "first child after the padding")
	check_eq(r["rects"][1], Rect2(55, 8, 60, 30), "second child one gap later")

	# Centre / end alignment on both axes.
	f.layout_align_x = DesignNode.LAYOUT_CENTER
	f.layout_align_y = DesignNode.LAYOUT_END
	r = AutoLayout.compute(f, _items([Vector2(40, 20), Vector2(60, 30)]))
	# content 110 in 290 of room: starts at 5 + 90.
	check_eq(r["rects"][0].position, Vector2(95, 72), "centred along the row, bottom aligned")
	check_eq(r["rects"][1].position, Vector2(145, 62), "bottom aligned by its own height")

	# Hug both ways.
	f = _al_frame(DesignNode.LAYOUT_VERTICAL, {"layout_gap": 4, "padding_left": 10, "padding_top": 10, "padding_right": 10, "padding_bottom": 10,
		"layout_sizing_h": "hug", "layout_sizing_v": "hug"})
	r = AutoLayout.compute(f, _items([Vector2(40, 20), Vector2(60, 30)]))
	check_eq(r["size"], Vector2(80, 74), "hug fits content and padding")
	check_eq(r["rects"][1], Rect2(10, 34, 60, 30), "vertical stack")

	# Fill on the main axis shares the room; fill across takes the full height.
	f = _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_gap": 10})
	r = AutoLayout.compute(f, [{"size": Vector2(50, 20)}, {"size": Vector2(10, 10), "fill_h": true, "fill_v": true}, {"size": Vector2(10, 10), "fill_h": true}])
	check_eq(r["rects"][1], Rect2(60, 0, 115, 100), "fill shares the rest and fills the height")
	check_eq(r["rects"][2], Rect2(185, 0, 115, 10), "second filler")

	# Space between.
	f = _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_gap_auto": true, "padding_left": 10, "padding_right": 10})
	r = AutoLayout.compute(f, _items([Vector2(20, 20), Vector2(20, 20), Vector2(20, 20)]))
	check_eq(r["rects"][0].position.x, 10.0, "space between: first at the padding")
	check_eq(r["rects"][1].position.x, 140.0, "space between: middle centred")
	check_eq(r["rects"][2].position.x, 270.0, "space between: last at the far padding")

	# Wrap into rows.
	f = _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_wrap": true, "layout_gap": 10, "layout_counter_gap": 5, "layout_sizing_v": "hug"})
	f.size = Vector2(100, 10)
	r = AutoLayout.compute(f, _items([Vector2(40, 20), Vector2(40, 30), Vector2(40, 20)]))
	check_eq(r["rects"][1], Rect2(50, 0, 40, 30), "second item fits in the first row")
	check_eq(r["rects"][2], Rect2(0, 35, 40, 20), "third wraps below the tallest of the first row")
	check_eq(r["size"], Vector2(100, 55), "wrapped rows hug in height")

	# Fill is ignored along an axis where the frame hugs.
	f = _al_frame(DesignNode.LAYOUT_VERTICAL, {"layout_sizing_h": "hug", "layout_sizing_v": "hug"})
	r = AutoLayout.compute(f, [{"size": Vector2(30, 10), "fill_h": true}, {"size": Vector2(50, 10)}])
	check_eq(r["size"], Vector2(50, 20), "fill in a hugging frame keeps its own size")
	check_eq(r["rects"][0].size, Vector2(30, 10), "no fill against hug")


func _test_constrain() -> void:
	var from := Rect2(0, 0, 100, 100)
	var to := Rect2(0, 0, 200, 50)
	var child := Rect2(10, 20, 30, 10)
	check_eq(AutoLayout.constrain(child, from, to, "min", "min"), Rect2(10, 20, 30, 10), "left / top keep their offsets")
	check_eq(AutoLayout.constrain(child, from, to, "max", "max"), Rect2(110, -30, 30, 10), "right / bottom keep their distance to the far side")
	check_eq(AutoLayout.constrain(child, from, to, "stretch", "stretch"), Rect2(10, 20, 130, 0), "left and right stretch; top and bottom clamp at zero")
	check_eq(AutoLayout.constrain(child, from, to, "center", "center"), Rect2(60, -5, 30, 10), "centre keeps its offset from the middle")
	check_eq(AutoLayout.constrain(child, from, to, "scale", "scale"), Rect2(20, 10, 60, 5), "scale grows with the frame")
	check_eq(AutoLayout.constrain(child, from, Rect2(50, 50, 100, 100), "max", "min"), Rect2(60, 70, 30, 10), "moving the frame moves the child")


func _test_document_layout() -> void:
	var s := AppState.new()
	t.root.add_child(s)
	var doc := s.document
	var a := _node("rect", 110, 500, 40, 20)
	var b := _node("rect", 100, 300, 60, 30)
	var c := _node("text", 0, 0, 0, 0)
	c.text = "Hi"
	var added := _add(s, [a, b])
	a = added[0]
	b = added[1]
	s.set_selection([a.id, b.id])
	s.add_auto_layout()
	var frame := doc.get_node_by_id(s.selection[0])
	check(frame.has_auto_layout(), "Shift+A wraps the selection in an auto layout frame")
	check_eq(frame.layout_mode, DesignNode.LAYOUT_VERTICAL, "items spread vertically make a vertical layout")
	check_eq(doc.get_flow_children(frame).map(func(n): return n.id), [b.id, a.id], "flow follows position, top first")
	check_eq(frame.get_sizing(true), DesignNode.SIZING_HUG, "new auto layout frame hugs")
	check_eq(b.position, frame.position, "first child at the frame's corner")
	check_eq(a.position, frame.position + Vector2(0, 30 + frame.layout_gap), "second below the first")
	check_eq(frame.size, Vector2(60, 50 + frame.layout_gap), "frame hugs its children")
	check_eq(frame.layout_gap, 170.0, "gap guessed from the space between them")

	s.set_selection([frame.id])
	s.set_layout_props({"layout_gap": 8, "padding_left": 12, "padding_top": 12, "padding_right": 12, "padding_bottom": 12}, "Change padding")
	check_eq(b.position, frame.position + Vector2(12, 12), "padding moves the children")
	check_eq(frame.size, Vector2(84, 82), "frame grows with the padding")
	s.set_layout_props({"layout_mode": DesignNode.LAYOUT_HORIZONTAL}, "Direction")
	check_eq(a.position, frame.position + Vector2(12 + 60 + 8, 12), "switching to horizontal lays out a row")
	check_eq(frame.size, Vector2(132, 54), "row hugs")
	s.undo_redo.undo()
	check_eq(frame.layout_mode, DesignNode.LAYOUT_VERTICAL, "direction undone")
	check_eq(a.position, frame.position + Vector2(12, 12 + 30 + 8), "undo lays the column out again")

	# Children change size: the frame follows.
	s.set_props([a.id], {"width": 100}, "Resize")
	check_eq(frame.size.x, 124.0, "a wider child widens a hugging frame")
	s.undo_redo.undo()
	check_eq(frame.size.x, 84.0, "undo narrows it again")

	# Fill width.
	s.set_selection([frame.id])
	s.set_sizing(true, DesignNode.SIZING_FIXED)
	s.set_props([frame.id], {"width": 200}, "Resize")
	s.set_selection([a.id])
	check(s.sizing_options(a, true).has(DesignNode.SIZING_FILL), "children of auto layout can fill")
	s.set_sizing(true, DesignNode.SIZING_FILL)
	check_eq(a.size.x, 176.0, "fill takes the width inside the padding")
	s.set_props([frame.id], {"width": 300}, "Resize")
	check_eq(a.size.x, 276.0, "fill follows the frame")

	# Hand-resizing a filling child fixes it.
	var props := AppState.map_props(a.to_dict(), a.get_rect(), Rect2(a.position, Vector2(50, 20)))
	check_eq(props.get("layout_sizing_h"), DesignNode.SIZING_FIXED, "resizing by hand fixes a filling side")

	# Absolute position takes a child out of the flow.
	s.set_selection([b.id])
	var a_before := a.position
	s.set_absolute(true)
	check(b.layout_absolute, "absolute position on")
	check_eq(a.position, frame.position + Vector2(12, 12), "the rest of the flow closes the gap")
	s.undo_redo.undo()
	check_eq(a.position, a_before, "absolute position undone")

	# Hidden children leave the flow.
	s.set_props([b.id], {"visible": false}, "Hide")
	check_eq(a.position, frame.position + Vector2(12, 12), "hidden children take no room")
	s.undo_redo.undo()

	# Reorder with arrow keys.
	s.set_selection([b.id])
	s.nudge_selected(Vector2(0, 1))
	check_eq(doc.get_flow_children(frame).map(func(n): return n.id), [a.id, b.id], "arrow down moves a child later in the flow")
	check_eq(a.position, frame.position + Vector2(12, 12), "reordered children swap places")
	s.undo_redo.undo()
	check_eq(doc.get_flow_children(frame).map(func(n): return n.id), [b.id, a.id], "reorder undone")

	# Text that hugs grows the frame as it changes.
	c = _add(s, [c])[0]
	s.move_layers([c.id], frame.id)
	var height_before := frame.size.y
	s.set_props([c.id], {"text": "Hi\nthere"}, "Edit")
	check(frame.size.y > height_before, "frame hugs text that grows")
	check_eq(c.get_sizing(true), DesignNode.SIZING_HUG, "auto width text hugs")
	s.set_selection([c.id])
	s.set_sizing(true, DesignNode.SIZING_FILL)
	check_eq(c.text_resize, DesignNode.RESIZE_AUTO_HEIGHT, "fill width turns auto width text into auto height")
	check_eq(c.size.x, frame.size.x - 24.0, "text fills the width")

	# Remove auto layout keeps everything where it is.
	var positions := [a.position, b.position, c.position]
	s.set_selection([frame.id])
	s.remove_auto_layout()
	check(not frame.has_auto_layout(), "auto layout removed")
	check_eq([a.position, b.position, c.position], positions, "children stay put")
	check_eq(a.layout_sizing_h, DesignNode.SIZING_FIXED, "fill dropped with auto layout")
	s.undo_redo.undo()
	check(frame.has_auto_layout(), "removing undone")

	# Shift+A on a plain frame keeps the layout it already has.
	var plain := _node("frame", 1000, 0, 200, 100)
	var p1 := _node("rect", 1010, 20, 30, 30, plain.id)
	var p2 := _node("rect", 1060, 20, 30, 30, plain.id)
	added = _add(s, [plain, p2, p1])
	plain = added[0]
	p2 = added[1]
	p1 = added[2]
	s.set_selection([plain.id])
	s.add_auto_layout()
	check_eq(plain.layout_mode, DesignNode.LAYOUT_HORIZONTAL, "side by side becomes horizontal")
	check_eq(plain.layout_gap, 20.0, "gap from the spacing")
	check_eq(plain.padding_left, 10.0, "padding from the frame's sides")
	check_eq(p1.position, Vector2(1010, 20), "children stay where they were")
	check_eq(p2.position, Vector2(1060, 20), "second child too")
	check_eq(doc.get_flow_children(plain).map(func(n): return n.id), [p1.id, p2.id], "flow ordered left to right")
	s.undo_redo.undo()
	check(not plain.has_auto_layout(), "adding auto layout undone")
	check_eq(doc.get_children(plain.id).map(func(n): return n.id), [p2.id, p1.id], "undo restores the layer order")
	s.free()


func _test_nested_layout() -> void:
	var s := AppState.new()
	t.root.add_child(s)
	var doc := s.document
	var outer := _al_frame(DesignNode.LAYOUT_VERTICAL, {"layout_gap": 10, "padding_left": 10, "padding_top": 10, "padding_right": 10, "padding_bottom": 10, "layout_sizing_v": "hug"})
	outer.size = Vector2(200, 10)
	var inner := _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_gap": 5, "layout_sizing_h": "fill", "layout_sizing_v": "hug"})
	inner.parent_id = outer.id
	var i1 := _node("rect", 0, 0, 20, 20, inner.id)
	var i2 := _node("rect", 0, 0, 20, 40, inner.id)
	i2.layout_sizing_h = DesignNode.SIZING_FILL
	var below := _node("rect", 0, 0, 30, 30, outer.id)
	var added := _add(s, [outer, inner, i1, i2, below])
	outer = added[0]
	inner = added[1]
	i1 = added[2]
	i2 = added[3]
	below = added[4]
	check_eq(inner.get_rect(), Rect2(10, 10, 180, 40), "inner frame fills the width and hugs its tallest child")
	check_eq(i2.get_rect(), Rect2(35, 10, 155, 40), "filling grandchild takes the rest of the row")
	check_eq(below.position, Vector2(10, 60), "next sibling after the inner frame")
	check_eq(outer.size, Vector2(200, 100), "outer hugs everything")
	s.set_props([outer.id], {"width": 300}, "Resize")
	check_eq(i2.size.x, 255.0, "widening the outer frame reaches the grandchild")
	var before := s.snapshot_subtrees([outer.id])
	s.commit_props("Move", before, AppState.move_subtrees(before, [outer.id], Vector2(100, 50)))
	check_eq(i1.position, Vector2(110, 60), "moving the frame carries the laid out children")
	check_eq(below.position, Vector2(110, 110), "and the rest")

	# Constraints in an ordinary frame, through a resize.
	var frame := _node("frame", 0, 500, 100, 100)
	var right := _node("rect", 70, 510, 20, 20, frame.id)
	right.constraint_h = DesignNode.CONSTRAINT_MAX
	var stretch := _node("rect", 10, 550, 80, 10, frame.id)
	stretch.constraint_h = DesignNode.CONSTRAINT_STRETCH
	stretch.constraint_v = DesignNode.CONSTRAINT_MAX
	var nested := _node("frame", 10, 570, 80, 20, frame.id)
	nested.constraint_h = DesignNode.CONSTRAINT_STRETCH
	var pin := _node("rect", 70, 575, 10, 10, nested.id)
	pin.constraint_h = DesignNode.CONSTRAINT_MAX
	added = _add(s, [frame, right, stretch, nested, pin])
	frame = added[0]
	right = added[1]
	stretch = added[2]
	nested = added[3]
	pin = added[4]
	before = s.snapshot_subtrees([frame.id])
	s.commit_props("Resize", before, AppState.resize_subtrees(before, [frame.id], Rect2(0, 500, 100, 100), Rect2(0, 500, 200, 150)))
	check_eq(right.position, Vector2(170, 510), "right constraint keeps the distance to the right side")
	check_eq(stretch.get_rect(), Rect2(10, 600, 180, 10), "left and right stretches; bottom keeps its distance")
	check_eq(nested.size.x, 180.0, "nested frame stretches")
	check_eq(pin.position.x, 170.0, "its own child follows its constraint")
	s.undo_redo.undo()
	check_eq(right.position, Vector2(70, 510), "constraint resize undone")
	check_eq(pin.position.x, 70.0, "nested constraint undone")
	before = s.snapshot_subtrees([frame.id])
	s.commit_props("Resize", before, AppState.resize_subtrees(before, [frame.id], Rect2(0, 500, 100, 100), Rect2(0, 500, 200, 150), false))
	check_eq(right.position, Vector2(70, 510), "resizing without constraints keeps offsets")
	s.free()


func _test_serialization() -> void:
	var f := _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_wrap": true, "layout_gap": 6, "layout_gap_auto": true, "layout_counter_gap": 3,
		"padding_left": 1, "padding_top": 2, "padding_right": 3, "padding_bottom": 4, "layout_align_x": "end", "layout_align_y": "center",
		"layout_sizing_h": "fixed", "layout_sizing_v": "hug", "constraint_h": "scale", "constraint_v": "stretch", "layout_absolute": true})
	var copy := DesignNode.from_dict(JSON.parse_string(JSON.stringify(f.to_dict())))
	check_eq(copy.to_dict(), f.to_dict(), "auto layout settings survive a round trip")
	var r := _node("rect", 0, 0, 10, 10)
	r.apply_dict({"layout_mode": "vertical", "constraint_h": "nonsense"}, false)
	check_eq(r.layout_mode, DesignNode.LAYOUT_NONE, "only frames take auto layout")
	check_eq(r.constraint_h, DesignNode.CONSTRAINT_MIN, "unknown constraints fall back to left")
	var old := _node("frame", 0, 0, 10, 10).to_dict()
	for key in DesignNode.LAYOUT_KEYS + ["constraint_h", "constraint_v"]:
		old.erase(key)
	var loaded := DesignNode.from_dict(old)
	check(not loaded.has_auto_layout() and loaded.constraint_h == DesignNode.CONSTRAINT_MIN, "older files open without auto layout")
