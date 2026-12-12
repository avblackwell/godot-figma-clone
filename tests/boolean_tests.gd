extends RefCounted
## Tests for boolean groups, flattening, shapes turned into paths and vector
## layers with several sub-paths. Run from tests/run_tests.gd, which owns
## check() and the scene tree.

const Runner := preload("res://tests/run_tests.gd")

var t: Runner


func _init(runner: SceneTree) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func check_near(a: Variant, b: Variant, what: String, eps := 0.001) -> void:
	t.check_near(a, b, what, eps)


func run_unit() -> void:
	t._test("boolean geometry", _test_path_boolean)
	t._test("shapes as paths", _test_shape_paths)
	t._test("vector layers with several sub-paths", _test_multi_path_vector)
	t._test("boolean groups", _test_boolean_groups)
	t._test("flatten and convert to path", _test_flatten)
	t._test("boolean export", _test_boolean_export)


func run_ui() -> void:
	await _test_boolean_ui()


func _sq(x: float, y: float, w: float, h: float) -> Array:
	return [ShapePaths.rect_path(Rect2(x, y, w, h), 0.0)]


func _circle_paths(c: Vector2, r: float) -> Array:
	return [ShapePaths.ellipse_path(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0))]


## Area covered by convex fill pieces.
func _fill_area(polys: Array) -> float:
	var total := 0.0
	for p in polys:
		var s := 0.0
		for i in p.size():
			s += p[i].cross(p[(i + 1) % p.size()])
		total += absf(s) * 0.5
	return total


func _signed_area(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		s += pts[i].cross(pts[(i + 1) % pts.size()])
	return s * 0.5


func _region_area(result: Dictionary) -> float:
	return _fill_area(PathBoolean.fill_polygons(result["rings"]))


func _test_path_boolean() -> void:
	var a := _sq(0, 0, 100, 100)
	var b := _sq(50, 50, 100, 100)
	check_near(_region_area(PathBoolean.combine([a, b], "union")), 17500.0, "union area")
	check_near(_region_area(PathBoolean.combine([a, b], "subtract")), 7500.0, "subtract area")
	check_near(_region_area(PathBoolean.combine([a, b], "intersect")), 2500.0, "intersect area")
	check_near(_region_area(PathBoolean.combine([a, b], "exclude")), 15000.0, "exclude area")
	var union := PathBoolean.combine([a, b], "union")
	check_eq(union["paths"].size(), 1, "overlapping squares unite into one outline")
	check_eq(union["paths"][0]["points"].size(), 8, "the union has eight corners")
	var inter := PathBoolean.combine([a, b], "intersect")
	check_eq(PathBoolean.paths_bounds(inter["paths"]), Rect2(50, 50, 50, 50), "intersection bounds")
	check(PathBoolean.combine([a, _sq(300, 0, 10, 10)], "intersect")["paths"].is_empty(), "shapes that do not overlap intersect to nothing")
	var side := PathBoolean.combine([a, _sq(100, 0, 100, 100)], "union")
	check_eq(side["paths"].size(), 1, "squares sharing an edge merge")
	check_eq(side["paths"][0]["points"].size(), 4, "the shared edge and its corners disappear")
	check(PathBoolean.combine([a, _sq(0, 0, 100, 100)], "exclude")["paths"].is_empty(), "a shape excluding itself leaves nothing")
	check_eq(PathBoolean.combine([a, _sq(0, 0, 100, 100)], "union")["paths"][0]["points"].size(), 4, "identical shapes unite into one")
	# Curves survive: two circles unite into arcs with handles, not a polygon.
	var circles := PathBoolean.combine([_circle_paths(Vector2(50, 50), 50), _circle_paths(Vector2(110, 50), 50)], "union")
	check_eq(circles["paths"].size(), 1, "two circles unite into one outline")
	var pts: PackedVector2Array = circles["paths"][0]["points"]
	check(pts.size() <= 10, "circle union keeps a handful of curve points (%d)" % pts.size())
	var curved := 0
	for h in circles["paths"][0]["outs"]:
		if h != Vector2.ZERO:
			curved += 1
	check(curved >= pts.size() - 2, "circle union points carry handles")
	var expected := 2.0 * PI * 2500.0 - (2.0 * 2500.0 * acos(0.6) - 30.0 * 80.0)
	check_near(_region_area(circles), expected, "circle union area", 40.0)
	check_near(PathBoolean.paths_bounds(circles["paths"]), Rect2(0, 0, 160, 100), "circle union bounds follow the curves", 0.2)
	# A hole: the cut-out runs the other way round from the outline.
	var holed := PathBoolean.combine([_sq(0, 0, 100, 100), _circle_paths(Vector2(50, 50), 25)], "subtract")
	check_eq(holed["paths"].size(), 2, "subtracting from the middle leaves an outline and a hole")
	check(signf(_signed_area(holed["rings"][0])) != signf(_signed_area(holed["rings"][1])), "hole and outline wind opposite ways")
	check_near(_region_area(holed), 10000.0 - PI * 625.0, "area with the hole", 15.0)
	check(not PathBoolean.rings_contain(holed["rings"], Vector2(50, 50)), "the hole is empty")
	check(PathBoolean.rings_contain(holed["rings"], Vector2(5, 5)), "the rest is filled")
	# More than two operands: subtract takes everything in front from the back one.
	var three := PathBoolean.combine([_sq(0, 0, 300, 100), _sq(0, 0, 100, 100), _sq(200, 0, 100, 100)], "subtract")
	check_near(_region_area(three), 10000.0, "subtract with two cutters")
	var xor3 := PathBoolean.combine([_sq(0, 0, 100, 100), _sq(0, 0, 100, 100), _sq(0, 0, 100, 100)], "exclude")
	check_near(_region_area(xor3), 10000.0, "exclude keeps areas covered an odd number of times")
	# Union of one operand tidies a self-crossing outline (a bow tie).
	var bow := [PathBoolean.make_subpath(PackedVector2Array([Vector2(0, 0), Vector2(100, 100), Vector2(100, 0), Vector2(0, 100)]))]
	check_eq(PathBoolean.combine([bow], "union")["paths"].size(), 2, "a bow tie splits into two triangles")
	check_near(_region_area(PathBoolean.combine([bow], "union")), 5000.0, "bow tie area")
	var svg := PathBoolean.to_svg_path(holed["paths"], func(v): return str(snappedf(v, 0.01)))
	check(svg.count("M") == 2 and svg.count("Z") == 2 and svg.contains("C"), "SVG path data has both rings with curves")
	# Speed: two circles are combined well within a frame.
	var t0 := Time.get_ticks_usec()
	for i in 5:
		PathBoolean.combine([_circle_paths(Vector2(50, 50), 50), _circle_paths(Vector2(80 + i, 60), 50)], "subtract")
	check((Time.get_ticks_usec() - t0) / 5.0 < 30000.0, "combining two circles takes under 30 ms")


func _test_shape_paths() -> void:
	var r := t._rect(10, 20, 100, 50)
	var rp: Array = ShapePaths.local_paths(r)
	check_eq(rp[0]["points"].size(), 4, "a sharp rectangle is four corners")
	r.corner_radius = 10.0
	rp = ShapePaths.local_paths(r)
	check_eq(rp[0]["points"].size(), 8, "rounded corners add arc points")
	check_near(PathBoolean.paths_bounds(rp), Rect2(10, 20, 100, 50), "rounded rectangle keeps its box")
	check_near(_region_area(PathBoolean.combine([rp], "union")), 5000.0 - (4.0 - PI) * 100.0, "rounded rectangle area", 5.0)
	r.corner_radius = 100.0
	check_eq(ShapePaths.local_paths(r)[0]["points"].size(), 6, "a pill has no repeated points")
	var e := t._node(DesignNode.TYPE_ELLIPSE, 0, 0, 200, 100)
	var ep: Array = ShapePaths.local_paths(e)
	check_eq(ep[0]["points"].size(), 4, "an ellipse is four arcs")
	check_near(_region_area(PathBoolean.combine([ep], "union")), PI * 100.0 * 50.0, "ellipse area", 20.0)
	var star := t._node(DesignNode.TYPE_STAR, 0, 0, 100, 100)
	check_eq(ShapePaths.local_paths(star)[0]["points"].size(), 10, "a star has ten corners")
	star.corner_radius = 4.0
	check_eq(ShapePaths.local_paths(star)[0]["points"].size(), 20, "rounding gives each corner two points")
	var rounded := DesignNode.round_corners(star.get_vertices(), 4.0)
	var star_box := Rect2(rounded[0], Vector2.ZERO)
	for q in rounded:
		star_box = star_box.expand(q)
	check_near(PathBoolean.paths_bounds(ShapePaths.local_paths(star)), star_box, "rounded star matches its drawn outline", 0.1)
	var turned := t._rect(0, 0, 100, 50)
	turned.rotation = 90.0
	var wp: Array = ShapePaths.world_paths(turned)
	check_near(PathBoolean.paths_bounds(wp), turned.get_bounds(), "rotated outline lands where it is drawn")
	var line := t._node(DesignNode.TYPE_LINE, 0, 0, 100, 0)
	var lp: Array = ShapePaths.local_paths(line)
	check(lp.size() == 1 and not lp[0]["closed"], "a line is an open path")
	var t := t._text("Hi", {"font_size": 40.0})
	var tp: Array = ShapePaths.local_paths(t)
	check(tp.size() >= 2, "text gives glyph outlines (%d)" % tp.size())
	check(t.get_rect().grow(4.0).encloses(PathBoolean.paths_bounds(tp)), "glyph outlines sit inside the text box")


func _test_multi_path_vector() -> void:
	var outer := ShapePaths.rect_path(Rect2(0, 0, 100, 100), 0.0)
	var hole: Array = PathBoolean.combine([_sq(0, 0, 100, 100), _sq(25, 25, 50, 50)], "subtract")["paths"]
	var v := DesignNode.create(DesignNode.TYPE_VECTOR)
	v.fill = Color.RED
	v.apply_dict(DesignNode.path_set_props(hole), false)
	check(v.has_subpaths(), "a vector can hold two sub-paths")
	check_eq(v.get_subpath_ranges().size(), 2, "two ranges")
	check_eq(v.get_rect(), Rect2(0, 0, 100, 100), "box fits all sub-paths")
	check(v.hit_test(Vector2(10, 10), 0.0), "filled ring is hit")
	check(not v.hit_test(Vector2(50, 50), 0.0), "the hole is not hit")
	var copy := DesignNode.from_dict(JSON.parse_string(JSON.stringify(v.to_dict())))
	check_eq(copy.path_subpaths, v.path_subpaths, "sub-paths survive saving")
	check_eq(copy.get_segment_pairs().size(), 8, "segments stay inside their sub-path")
	check_eq(copy.path_neighbors(4), [7, 5], "neighbours wrap within a sub-path")
	check_eq(copy.path_neighbors(0), [3, 1], "and in the first one")
	# Resizing scales every sub-path.
	v.apply_dict({"width": 200.0}, false)
	var boxes := v.get_path_set().map(func(sp): return PathBoolean.paths_bounds([sp]))
	check(boxes.has(Rect2(50, 25, 100, 50)) and boxes.has(Rect2(0, 0, 200, 100)), "resize scales every sub-path (%s)" % [boxes])
	# A stale sub-path list (wrong count) falls back to one path.
	var bad := v.to_dict()
	bad["subpaths"] = [[3, true], [3, true]]
	check(DesignNode.from_dict(bad).path_subpaths.is_empty(), "a sub-path list that does not add up is dropped")
	# Deleting points works per sub-path.
	var s := t._state()
	var w := DesignNode.create(DesignNode.TYPE_VECTOR)
	w.apply_dict(DesignNode.path_set_props(hole), false)
	w = _add(s, [w])[0]
	s.enter_path_edit(w.id)
	var inner_range: Array = w.get_subpath_ranges()[0]
	for rr in w.get_subpath_ranges():
		if PathBoolean.paths_bounds([w.get_path_set()[w.get_subpath_ranges().find(rr)]]).size.x < 100.0:
			inner_range = rr
	s.set_point_selection([inner_range[0], inner_range[0] + 1, inner_range[0] + 2])
	s.delete_points()
	check(not w.has_subpaths(), "a sub-path left with one point goes away")
	check_eq(w.path_points.size(), 4, "the outer square stays")
	s.undo_redo.undo()
	check(w.has_subpaths() and w.path_points.size() == 8, "undo brings the hole back")
	s.queue_free()
	var _unused := outer


func _two_rects(s: AppState) -> Array:
	var back := t._rect(0, 0, 100, 100)
	back.fill = Color.RED
	var front := t._rect(50, 50, 100, 100)
	front.fill = Color.BLUE
	s.add_new_nodes([back, front], "Add")
	s.set_selection([back.id, front.id])
	return [s.document.get_node_by_id(back.id), s.document.get_node_by_id(front.id)]


## Adds `nodes` through the undo history and returns the document's copies.
func _add(s: AppState, nodes: Array) -> Array:
	s.add_new_nodes(nodes, "Add")
	return nodes.map(func(n): return s.document.get_node_by_id(n.id))


func _test_boolean_groups() -> void:
	var s := t._state()
	var doc := s.document
	var pair := _two_rects(s)
	var back: DesignNode = pair[0]
	var front: DesignNode = pair[1]
	check(s.can_boolean(), "two layers can be combined")
	s.boolean_selected("union")
	check_eq(s.selection.size(), 1, "the boolean group is selected")
	var b := doc.get_node_by_id(s.selection[0])
	check_eq(b.type, DesignNode.TYPE_BOOLEAN, "union makes a boolean group")
	check_eq(b.name, "Union", "named after the operation")
	check_eq(b.boolean_op, "union", "operation stored")
	check_eq(b.fill, Color.BLUE, "union takes the frontmost layer's paint")
	check_eq(back.parent_id, b.id, "back layer moved inside")
	check_eq(front.parent_id, b.id, "front layer moved inside")
	check_eq(doc.get_order(), [b.id, back.id, front.id], "children keep their order after the group")
	check_eq(b.get_rect(), Rect2(0, 0, 150, 150), "box fits the union")
	check(not b.has_own_rotation(), "boolean groups turn their children, like groups")
	check_eq(doc.node_at(Vector2(10, 10), 0.0), back, "clicks reach the children for deep picking")
	check_eq(s.pick_at(Vector2(10, 10), 0.0), b, "a click picks the whole boolean group")
	check_eq(s.selected_boolean_op(), "union", "the selected group's operation")
	# Changing the operation of a selected boolean group.
	s.boolean_selected("subtract")
	check_eq(b.boolean_op, "subtract", "picking another operation changes it")
	check_eq(b.name, "Subtract", "the default name follows")
	check_eq(b.get_rect(), Rect2(0, 0, 100, 100), "box fits what is left")
	check(doc.node_at(Vector2(75, 75), 0.0) == null, "the cut-away part is not clickable")
	check(doc.node_at(Vector2(125, 125), 0.0) == null, "nor is the cutter outside the result")
	check_eq(s.pick_at(Vector2(25, 25), 0.0), b, "the rest still is")
	s.undo_redo.undo()
	check_eq(b.boolean_op, "union", "undo restores the operation")
	check_eq(b.get_rect(), Rect2(0, 0, 150, 150), "and the box")
	s.undo_redo.redo()
	# Children stay editable: moving one updates the result live.
	s.set_props([front.id], {"x": 100.0, "y": 0.0}, "Move")
	check_eq(b.get_rect(), Rect2(0, 0, 100, 100), "moving the cutter away keeps the back square")
	check_near(_fill_area(doc.get_boolean_result(b)["fills"]), 10000.0, "nothing is cut any more")
	s.set_props([front.id], {"x": 50.0, "y": 0.0}, "Move")
	check_near(_fill_area(doc.get_boolean_result(b)["fills"]), 5000.0, "cutter moved back in cuts half")
	s.set_props([front.id], {"visible": false}, "Hide")
	check_near(_fill_area(doc.get_boolean_result(b)["fills"]), 10000.0, "hidden children do not count")
	s.set_props([front.id], {"visible": true}, "Show")
	# Moving the group moves its children.
	s.set_selection([b.id])
	s.nudge_selected(Vector2(10, 0))
	check_eq(back.position, Vector2(10, 0), "children move with the group")
	check_eq(b.position, Vector2(10, 0), "the group follows")
	# Resizing scales the children like a group.
	var before := s.snapshot_subtrees([b.id])
	var box := b.get_rect()
	var after := AppState.resize_subtrees(before, [b.id], box, Rect2(box.position, box.size * 2.0))
	s.commit_props("Resize", before, after)
	check_eq(back.size, Vector2(200, 200), "resizing scales the children")
	check_eq(b.get_rect().size, box.size * 2.0, "and the result")
	s.undo_redo.undo()
	s.undo_redo.undo()
	# Save and load.
	var data: Dictionary = JSON.parse_string(JSON.stringify(doc.to_dict()))
	var loaded := DesignDocument.new()
	check_eq(loaded.load_dict(data), OK, "a document with a boolean group loads")
	var lb := loaded.get_node_by_id(b.id)
	check(lb != null and lb.is_boolean() and lb.boolean_op == "subtract", "boolean group saved with its operation")
	check_eq(lb.get_rect(), b.get_rect(), "loaded group fits its result")
	# Copy and paste a boolean group.
	s.set_selection([b.id])
	s.copy_selected()
	s.paste()
	var pasted := doc.get_node_by_id(s.selection[0])
	check(pasted.is_boolean() and doc.get_children(pasted.id).size() == 2, "pasting brings the children along")
	check_near(_fill_area(doc.get_boolean_result(pasted)["fills"]), 5000.0, "the pasted copy combines the same way")
	s.delete_selected()
	# Ungrouping gives the children back.
	s.set_selection([b.id])
	s.ungroup_selected()
	check(not doc.has_node_id(b.id), "ungroup removes the boolean group")
	check(back.parent_id == "" and front.parent_id == "", "children are released")
	s.undo_redo.undo()
	check(doc.has_node_id(b.id) and back.parent_id == b.id, "undo restores the boolean group")
	# Deleting all children removes the group.
	s.delete_nodes([back.id, front.id])
	check(not doc.has_node_id(b.id), "an empty boolean group goes away")
	s.undo_redo.undo()
	# One layer is not enough to combine.
	s.set_selection([back.id])
	check(not s.can_boolean(), "a single shape cannot be combined")
	var count := doc.get_node_count()
	s.boolean_selected("union")
	check_eq(doc.get_node_count(), count, "nothing happens with one layer")
	# Subtract takes the backmost layer's paint; intersect the frontmost.
	var s2 := t._state()
	var p2 := _two_rects(s2)
	s2.boolean_selected("subtract")
	check_eq(s2.document.get_node_by_id(s2.selection[0]).fill, Color.RED, "subtract takes the backmost paint")
	s2.undo_redo.undo()
	check(s2.document.get_node_count() == 2 and p2[0].parent_id == "", "undo removes the boolean group")
	s2.set_selection([p2[0].id, p2[1].id])
	s2.boolean_selected("intersect")
	var ib := s2.document.get_node_by_id(s2.selection[0])
	check_eq(ib.get_rect(), Rect2(50, 50, 50, 50), "intersect fits the overlap")
	# Nested: a boolean group inside another, and rotated children.
	var circle := t._node(DesignNode.TYPE_ELLIPSE, 60, 60, 30, 30)
	circle = _add(s2, [circle])[0]
	s2.set_selection([ib.id, circle.id])
	s2.boolean_selected("exclude")
	var outer := s2.document.get_node_by_id(s2.selection[0])
	check_eq(ib.parent_id, outer.id, "boolean groups nest")
	check_near(_fill_area(s2.document.get_boolean_result(outer)["fills"]), 2500.0 - PI * 225.0, "nested result uses the inner result", 5.0)
	s.queue_free()
	s2.queue_free()


func _test_flatten() -> void:
	var s := t._state()
	var doc := s.document
	# One rotated rectangle becomes a vector that looks the same.
	var r := t._rect(0, 0, 100, 50)
	r.corner_radius = 8.0
	r.rotation = 30.0
	r.name = "Card"
	r.fill = Color.GREEN
	r = _add(s, [r])[0]
	var drawn := r.get_bounds()
	s.flatten_selected()
	check_eq(r.type, DesignNode.TYPE_VECTOR, "flatten turns a shape into a vector in place")
	check_eq(r.name, "Card", "name kept")
	check_near(r.rotation, 30.0, "rotation kept")
	check_eq(r.fill, Color.GREEN, "paint kept")
	check_eq(r.path_points.size(), 8, "rounded corners become arcs")
	check_near(r.get_bounds(), drawn, "the vector covers the same area", 0.05)
	s.undo_redo.undo()
	check_eq(r.type, DesignNode.TYPE_RECT, "undo brings the rectangle back")
	check_near(r.corner_radius, 8.0, "with its radius")
	# Point editing a shape converts it first.
	check(s.edit_points(r.id), "edit points on a rectangle")
	check(r.is_vector() and s.editing_path_id == r.id, "it is a vector being edited")
	s.exit_path_edit()
	s.undo_redo.undo()
	check_eq(r.type, DesignNode.TYPE_RECT, "converting for point editing is one undo step")
	# A boolean group flattens into its result.
	var pair := _two_rects(s)
	s.boolean_selected("subtract")
	var b := doc.get_node_by_id(s.selection[0])
	s.flatten_selected()
	check_eq(b.type, DesignNode.TYPE_VECTOR, "flatten turns a boolean group into a vector")
	check(not doc.has_node_id(pair[0].id) and not doc.has_node_id(pair[1].id), "its children are gone")
	check_eq(b.get_rect(), Rect2(0, 0, 100, 100), "the vector covers the result")
	check_eq(b.fill, Color.RED, "with the group's paint")
	check(b.hit_test(Vector2(20, 20), 0.0) and not b.hit_test(Vector2(75, 75), 0.0), "and its shape")
	s.undo_redo.undo()
	check(b.is_boolean() and doc.has_node_id(pair[0].id), "undo brings the boolean group back")
	# Several layers merge into one vector in place of the frontmost.
	var c1 := t._node(DesignNode.TYPE_ELLIPSE, 300, 0, 100, 100)
	var c2 := t._node(DesignNode.TYPE_ELLIPSE, 500, 0, 100, 100)
	var added := _add(s, [c1, c2])
	c1 = added[0]
	c2 = added[1]
	s.set_selection([c1.id, c2.id])
	s.flatten_selected()
	check_eq(s.selection, [c2.id], "the frontmost layer becomes the vector")
	check(not doc.has_node_id(c1.id), "the others are merged into it")
	check(c2.has_subpaths(), "separate shapes stay separate sub-paths")
	check_eq(c2.get_rect(), Rect2(300, 0, 300, 100), "covering both")
	# Text flattens into glyph outlines.
	var t := t._text("Ok", {"font_size": 40.0})
	t = _add(s, [t])[0]
	s.flatten_selected()
	check(t.is_vector() and t.has_subpaths(), "text flattens into glyph outlines")
	check(t.fill.a > 0.0 and t.stroke.a == 0.0, "glyphs are filled, not stroked")
	s.queue_free()


func _test_boolean_export() -> void:
	var doc := DesignDocument.new()
	var back := t._rect(0, 0, 40, 40)
	var hole := t._node(DesignNode.TYPE_ELLIPSE, 10, 10, 20, 20)
	var b := DesignNode.create_boolean("subtract")
	b.fill = Color.BLACK
	doc.add_node(b)
	back.parent_id = b.id
	hole.parent_id = b.id
	doc.add_node(back)
	doc.add_node(hole)
	check_eq(b.get_rect(), Rect2(0, 0, 40, 40), "group fits its result")
	var svg := t._render_svg(doc, b)
	check(svg.contains("<path") and svg.count("M") >= 2, "SVG writes the result as one path with its hole")
	check(not svg.contains("<ellipse"), "children are not written themselves")
	var img := t._render_png(doc, b)
	check_eq(img.get_size(), Vector2i(40, 40), "PNG has the result's size")
	check(img.get_pixel(3, 3).a > 0.9, "the ring is painted")
	check(img.get_pixel(20, 20).a < 0.1, "the hole is transparent")
	var v := DesignNode.create(DesignNode.TYPE_VECTOR)
	v.apply_dict(DesignNode.path_set_props(doc.get_paths(b)), false)
	v.fill = Color.BLACK
	var doc2 := t._export_doc([v])
	var img2 := t._render_png(doc2, v)
	check(img2.get_pixel(3, 3).a > 0.9 and img2.get_pixel(20, 20).a < 0.1, "a flattened vector exports with its hole")
	# The page export includes boolean groups.
	var page := DesignExporter.page_target(doc)
	check_near(page["bounds"], Rect2(0, 0, 40, 40), "page bounds include the boolean group")


func _test_boolean_ui() -> void:
	t._current = "boolean UI"
	print("• boolean UI")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var pair := _two_rects(state)
	await t.process_frame
	check(main.properties._boolean_box.visible, "the design panel shows the boolean button for two layers")
	check(t._key(main, KEY_S, false, true, true), "Alt+Shift+S is a shortcut")
	var b := state.document.get_node_by_id(state.selection[0])
	check(b.is_boolean() and b.boolean_op == "subtract", "Alt+Shift+S subtracts")
	await t.process_frame
	canvas.queue_redraw()
	await t.process_frame # draws the boolean group
	check(t._key(main, KEY_U, false, true, true), "Alt+Shift+U is a shortcut")
	check_eq(b.boolean_op, "union", "Alt+Shift+U changes it to union")
	main.properties._boolean_menu.index_pressed.emit(2)
	check_eq(b.boolean_op, "intersect", "the design panel menu picks intersect")
	check(t._key(main, KEY_E, true), "Ctrl+E is a shortcut")
	check(b.is_vector() and not state.document.has_node_id(pair[0].id), "Ctrl+E flattens the boolean group")
	await t.process_frame
	# Double-clicking a selected ellipse turns it into a path and edits it.
	var e := t._node(DesignNode.TYPE_ELLIPSE, 300, 0, 100, 100)
	e = _add(state, [e])[0]
	await t.process_frame
	var center := canvas.world_to_screen(Vector2(350, 50))
	t._tap(canvas, center)
	t._tap(canvas, center, true)
	check(e.is_vector(), "double-clicking an ellipse makes it a vector")
	check_eq(state.editing_path_id, e.id, "and starts point editing")
	check_eq(e.path_points.size(), 4, "with four points")
	t._canvas_key(canvas, KEY_ESCAPE)
	await t.process_frame
	# Enter on a star does the same.
	var star := t._node(DesignNode.TYPE_STAR, 500, 0, 100, 100)
	star = _add(state, [star])[0]
	check(t._key(main, KEY_ENTER), "Enter on a star")
	check(star.is_vector() and state.editing_path_id == star.id, "Enter edits a star's points")
	main.queue_free()
	await t.process_frame
