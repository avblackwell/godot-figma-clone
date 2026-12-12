extends SceneTree
## Headless test runner:
##   godot --headless --path . --import
##   godot --headless --path . --script res://tests/run_tests.gd
## Exits with code 1 if any check fails.

var _checks := 0
var _failures := 0
var _current := ""
var _boolean_tests: RefCounted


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
	_test("rotation geometry", _test_rotation_geometry)
	_test("flipping", _test_flip)
	_test("rotate and flip commands", _test_rotate_commands)
	_test("rotating frames and groups", _test_rotate_containers)
	_test("document pages", _test_document_pages)
	_test("pages save and load", _test_page_files)
	_test("page editing with undo", _test_page_undo)
	_test("undo follows the page an edit was made on", _test_cross_page_undo)
	_test("pages keep frames and groups", _test_page_hierarchy)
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
	_test("snapping and smart guides", _test_snapping)
	_test("text layout and sizing", _test_text_layout)
	_test("text serialization and undo", _test_text_model)
	_test("text editing session", _test_text_session)
	_test("style runs", _test_style_runs)
	_test("mixed styles in one text layer", _test_mixed_text_model)
	_test("decoration, case, lists and paragraphs", _test_text_details)
	_test("styling while editing text", _test_rich_text_session)
	_test("export of styled text", _test_styled_text_export)
	_test("image paint geometry", _test_image_geometry)
	_test("document image store", _test_image_store)
	_test("placing images and image fills", _test_image_edits)
	_test("export settings", _test_export_settings)
	_test("export rendering", _test_export_render)
	_test("export of every layer type", _test_export_layer_types)
	_test("export settings are saved and undoable", _test_export_model)
	_test("auto layout and constraints", load("res://tests/auto_layout_tests.gd").new(self).run_unit)
	_test("auto layout options", load("res://tests/auto_layout_options_tests.gd").new(self).run_unit)
	_test("components and instances", func(): load("res://tests/component_tests.gd").new(self).run())
	load("res://tests/library_tests.gd").new(self).run_unit()
	_test("variants and component properties", func(): load("res://tests/variant_tests.gd").new(self).run())
	_test("masks, sections and slices", func(): load("res://tests/region_tests.gd").new(self).run())
	_test("layout grids and ruler guides", func(): load("res://tests/guide_tests.gd").new(self).run())
	_test("scale tool, selection colors and bulk rename", func(): load("res://tests/editing_tools_tests.gd").new(self).run())
	_test("SVG import and Copy/Paste as", func(): load("res://tests/svg_tests.gd").new(self).run())
	_boolean_tests = load("res://tests/boolean_tests.gd").new(self)
	_boolean_tests.run_unit()
	_test("version history", func(): load("res://tests/version_tests.gd").new(self).run())
	_test("rough edges", func(): load("res://tests/rough_edges_tests.gd").new(self).run())
	load("res://tests/window_chrome_tests.gd").new(self).run()
	load("res://tests/image_adjust_tests.gd").new(self).run()
	load("res://tests/text_polish_tests.gd").new(self).run()
	await _test_ui()
	await _test_containers_ui()
	await _test_text_ui()
	await _test_snapping_ui()
	await _test_rich_text_ui()
	await _test_path_ui()
	await _test_export_ui()
	_test("effects model and files", _test_effects_model)
	_test("effects in exports", _test_effects_export)
	await _test_effects_ui()
	await load("res://tests/auto_layout_tests.gd").new(self).run_ui()
	await load("res://tests/auto_layout_options_tests.gd").new(self).run_ui()
	_current = "components UI"
	print("• components UI")
	await load("res://tests/component_tests.gd").new(self).run_ui()
	_current = "variants UI"
	print("• variants UI")
	await load("res://tests/variant_tests.gd").new(self).run_ui()
	await load("res://tests/paint_tests.gd").new(self).run()
	_test("prototyping", func(): load("res://tests/prototype_tests.gd").new(self).run())
	_current = "prototyping UI"
	print("• prototyping UI")
	await load("res://tests/prototype_tests.gd").new(self).run_ui()
	_test("interactive components and variable actions", func(): load("res://tests/interactive_tests.gd").new(self).run())
	_current = "interactive components and variable actions UI"
	print("• interactive components and variable actions UI")
	await load("res://tests/interactive_tests.gd").new(self).run_ui()
	await load("res://tests/library_tests.gd").new(self).run_ui()
	_current = "masks, sections and slices UI"
	print("• masks, sections and slices UI")
	await load("res://tests/region_tests.gd").new(self).run_ui()
	await _boolean_tests.run_ui()
	_current = "version history UI"
	print("• version history UI")
	await load("res://tests/version_tests.gd").new(self).run_ui()
	_current = "layout grids and guides UI"
	print("• layout grids and guides UI")
	await load("res://tests/guide_tests.gd").new(self).run_ui()
	_current = "scale tool, selection colors and bulk rename UI"
	print("• scale tool, selection colors and bulk rename UI")
	await load("res://tests/editing_tools_tests.gd").new(self).run_ui()
	_test("dev mode inspect", func(): load("res://tests/dev_mode_tests.gd").new(self).run())
	_current = "dev mode UI"
	print("• dev mode UI")
	await load("res://tests/dev_mode_tests.gd").new(self).run_ui()
	await load("res://tests/svg_tests.gd").new(self).run_ui()
	await load("res://tests/rough_edges_tests.gd").new(self).run_ui()
	await load("res://tests/image_adjust_tests.gd").new(self).run_ui()
	await load("res://tests/text_polish_tests.gd").new(self).run_ui()
	await load("res://tests/window_chrome_tests.gd").new(self).run_ui()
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
# --- Frames and groups ------------------------------------------------------

func _id(node: DesignNode) -> String:
	return node.id if node else ""


func _node(type: String, x: float, y: float, w: float, h: float, parent := "") -> DesignNode:
	var n := DesignNode.create(type)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.parent_id = parent
	return n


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

	# Editing a rotated path leaves the untouched points where they are drawn.
	var r := _vec([Vector2(0, 0), Vector2(100, 0), Vector2(50, 60)], true)
	s.add_new_nodes([r], "Add")
	r = s.document.get_node_by_id(r.id)
	s.set_props([r.id], {"rotation": 30.0}, "Rotate")
	var drawn := func(): return r.get_transform() * r.get_path_world_points()
	var before: PackedVector2Array = drawn.call()
	s.enter_path_edit(r.id, [1])
	s.nudge_points(Vector2(40, 0))
	var after: PackedVector2Array = drawn.call()
	check(after[0].distance_to(before[0]) < 0.001 and after[2].distance_to(before[2]) < 0.001, "other points stay put on a rotated path")
	check(after[1].distance_to(before[1] + Vector2(40, 0)) < 0.001, "nudge moves a rotated path's point along the page axes")
	check(absf(r.rotation - 30.0) < 0.001, "rotation is kept")
	s.free()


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


func _png(w: int, h: int, color := Color.RED) -> PackedByteArray:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img.save_png_to_buffer()


func _test_image_geometry() -> void:
	var b := Rect2(0, 0, 200, 100)
	var isz := Vector2(100, 100)
	check_eq(ImagePaint.image_rect(b, isz, ImagePaint.MODE_FILL, 0, 1.0, Rect2()), Rect2(0, -50, 200, 200), "fill covers the layer")
	check_eq(ImagePaint.image_rect(b, isz, ImagePaint.MODE_FIT, 0, 1.0, Rect2()), Rect2(50, 0, 100, 100), "fit sits inside the layer")
	check_eq(ImagePaint.image_rect(b, isz, ImagePaint.MODE_TILE, 0, 0.5, Rect2()), Rect2(0, 0, 50, 50), "tile is scaled from the top-left")
	var crop := Rect2(0.25, 0.25, 0.5, 0.5)
	var shown := ImagePaint.image_rect(b, isz, ImagePaint.MODE_CROP, 0, 1.0, crop)
	check_eq(shown, Rect2(-100, -50, 400, 200), "crop maps the crop rect onto the layer")
	check(ImagePaint.crop_for(b, shown).is_equal_approx(crop), "crop_for inverts image_rect")
	check_eq(ImagePaint.rotated_size(Vector2(30, 10), 90), Vector2(10, 30), "rotation swaps the image size")
	var r := Rect2(0, 0, 10, 10)
	check_eq(ImagePaint.uv_at(Vector2(0, 0), r, 0), Vector2(0, 0), "uv top-left")
	check_eq(ImagePaint.uv_at(Vector2(10, 0), r, 90), Vector2(0, 0), "90° puts the image's top-left at the top-right")
	check_eq(ImagePaint.uv_at(Vector2(0, 0), r, 180), Vector2(1, 1), "180° flips both ways")
	var outline := PackedVector2Array([Vector2(0, 0), Vector2(200, 0), Vector2(200, 100), Vector2(0, 100)])
	var fit := ImagePaint.fill_polygons(outline, Rect2(50, 0, 100, 100), ImagePaint.MODE_FIT, 0)
	check_eq(fit.size(), 1, "fit draws one clipped piece")
	var fit_bounds := Rect2(fit[0][0][0], Vector2.ZERO)
	for pt in fit[0][0]:
		fit_bounds = fit_bounds.expand(pt)
	check_eq(fit_bounds, Rect2(50, 0, 100, 100), "fit piece is clipped to the image")
	check(ImagePaint.decode(PackedByteArray([1, 2, 3, 4, 5])) == null, "garbage bytes do not decode")
	check(ImagePaint.decode(_png(3, 2)) != null, "png decodes")


func _test_image_store() -> void:
	var doc := DesignDocument.new()
	var key := doc.add_image(_png(40, 20))
	check(key != "", "image added")
	check_eq(doc.add_image(_png(40, 20)), key, "same bytes share one entry")
	check_eq(doc.images.size(), 1, "no duplicate stored")
	check_eq(doc.get_image_size(key), Vector2(40, 20), "image size known")
	check(doc.get_image_texture(key) != null, "texture created")
	check_eq(doc.add_image(PackedByteArray([0, 1, 2])), "", "unreadable bytes rejected")
	var unused := doc.add_image(_png(5, 5, Color.BLUE))

	var n := _rect(0, 0, 40, 20)
	n.fill_image = key
	n.image_mode = ImagePaint.MODE_TILE
	n.image_scale = 0.5
	n.image_rotation = 270
	n.image_crop = Rect2(0.1, 0.2, 0.3, 0.4)
	doc.add_node(n)
	var data := doc.to_dict()
	check(data["images"].has(key), "used image saved")
	check(not data["images"].has(unused), "unused image not saved")
	var text := JSON.stringify(data)
	var doc2 := DesignDocument.new()
	check_eq(doc2.load_dict(JSON.parse_string(text)), OK, "document with images loads")
	var n2 := doc2.get_node_by_id(n.id)
	check_eq(n2.fill_image, key, "fill image restored")
	check_eq(n2.image_mode, ImagePaint.MODE_TILE, "mode restored")
	check_eq(n2.image_rotation, 270, "rotation restored")
	check(is_equal_approx(n2.image_scale, 0.5), "tile scale restored")
	check(n2.image_crop.is_equal_approx(Rect2(0.1, 0.2, 0.3, 0.4)), "crop restored")
	check(doc2.has_image(key), "image bytes restored")
	check_eq(doc2.get_image_size(key), Vector2(40, 20), "restored image decodes")

	# Images used only on a page that isn't open are still saved.
	var other := DesignPage.create("Other")
	doc.add_page(other)
	var first_page := doc.current_page.id
	doc.set_current_page(other.id)
	var m := _rect(0, 0, 5, 5)
	m.fill_image = unused
	doc.add_node(m)
	doc.set_current_page(first_page)
	check(doc.to_dict()["images"].has(unused), "images on other pages saved")

	var old := {"format": DesignDocument.FORMAT, "version": 1, "nodes": [_rect(0, 0, 1, 1).to_dict()]}
	old["nodes"][0].erase("fill_image")
	check_eq(doc2.load_dict(old), OK, "files without images still load")
	check(not doc2.nodes[0].has_image_fill(), "old layers have solid fills")
	check(doc2.images.is_empty(), "opening a file replaces the image store")
	var bad := _rect(0, 0, 1, 1).to_dict()
	# A layer as saved before paint stacks: one image fill on the layer.
	bad.erase("fills")
	bad["fill_image"] = "abc"
	bad["image_mode"] = "stretch"
	bad["image_rotation"] = 100
	var parsed := DesignNode.from_dict(bad)
	check_eq(parsed.image_mode, ImagePaint.MODE_FILL, "unknown mode falls back to fill")
	check_eq(parsed.image_rotation, 90, "rotation snaps to 90° steps")


func _test_image_edits() -> void:
	var s := _state()
	var path := ProjectSettings.globalize_path("user://test_image.png")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(_png(64, 32))
	f.close()
	var entry := s.import_image_file(path)
	check_eq(entry.get("name"), "test_image", "layer named after the file")
	var bad_path := ProjectSettings.globalize_path("user://not_an_image.png")
	f = FileAccess.open(bad_path, FileAccess.WRITE)
	f.store_string("hello")
	f.close()
	check(s.import_image_file(bad_path).is_empty(), "non-image file refused")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(bad_path)

	s.place_images([entry, entry], Vector2(0, 0))
	check_eq(s.document.get_node_count(), 2, "two images placed")
	var a := s.document.nodes[0]
	var b := s.document.nodes[1]
	check_eq(a.size, Vector2(64, 32), "placed at natural size")
	check_eq(a.position, Vector2(-74, -16), "row centred on the point")
	check_eq(b.position.x, 10.0, "second image beside the first")
	check(a.has_image_fill() and a.fill_image == entry["hash"], "placed layer has the image fill")
	check_eq(s.selection.size(), 2, "placed images selected")
	s.undo_redo.undo()
	check_eq(s.document.get_node_count(), 0, "placing is one undo step")
	s.undo_redo.redo()

	var r := _rect(0, 100, 50, 50)
	r.fill = Color(1, 0, 0, 0.5)
	s.add_new_nodes([r], "Add")
	r = s.document.get_node_by_id(r.id)
	s.set_image_fill([r.id], entry["hash"])
	check(r.has_image_fill(), "shape filled with image")
	check(absf(r.fill.a - 0.5) < 0.01, "fill opacity kept")
	s.undo_redo.undo()
	check(not r.has_image_fill(), "image fill undone")
	var vector_node := DesignNode.create(DesignNode.TYPE_VECTOR)
	check(vector_node.accepts_image_fill(), "vector paths take image fills")
	check(not DesignNode.create(DesignNode.TYPE_TEXT).accepts_image_fill(), "text does not take image fills")
	s.undo_redo.redo()

	# Copying a layer carries its image into a new document.
	s.set_selection([r.id])
	s.copy_selected()
	s.new_document()
	check(s.document.images.is_empty(), "new document has no images")
	s.paste()
	check_eq(s.document.get_node_count(), 1, "image layer pasted")
	var pasted := s.document.nodes[0]
	check(s.document.has_image(pasted.fill_image), "pasted layer's image came along")

	# Duplicate shares the image.
	s.duplicate_selected()
	check_eq(s.document.nodes[1].fill_image, pasted.fill_image, "duplicate shares the image")
	check_eq(s.document.images.size(), 1, "still one stored image")

	# Image tool queue.
	s.begin_place_images([entry, entry])
	check_eq(s.tool, AppState.Tool.IMAGE, "image tool armed")
	check_eq(s.pending_images.size(), 2, "two images waiting")
	s.set_tool(AppState.Tool.MOVE)
	check(s.pending_images.is_empty(), "leaving the tool drops the queue")
	s.free()


func _text(content: String, props := {}) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_TEXT)
	var d := {"text": content}
	d.merge(props, true)
	n.apply_dict(d)
	return n


func _test_text_layout() -> void:
	var t := _text("Hello")
	check_eq(t.text_resize, DesignNode.RESIZE_AUTO_WIDTH, "new text is auto width")
	check_eq(t.name, "Hello", "name follows the text")
	check_eq(t.font_family, "Inter", "default font is Inter")
	var w := t.size.x
	check(w > 10.0 and w < 60.0, "auto width fits the text (%s)" % w)
	check(t.size.y > 12.0 and t.size.y < 18.0, "auto line height is about 1.2x the size (%s)" % t.size.y)
	t.apply_dict({"text": "Hello world"})
	check(t.size.x > w, "auto width grows with the text")
	t.apply_dict({"font_size": 24.0})
	var big := t.size
	t.apply_dict({"font_weight": 700})
	check(t.size.x > big.x, "bold text is wider")
	t.apply_dict({"text": "Hello\nworld"})
	check_eq(t.get_text_layout().lines.size(), 2, "line breaks start new lines")
	check(is_equal_approx(t.size.y, big.y * 2.0), "two lines are twice as tall")
	t.apply_dict({"line_height": 40.0, "line_height_unit": "px"})
	check_eq(t.size.y, 80.0, "pixel line height")
	t.apply_dict({"line_height": 200.0, "line_height_unit": "percent"})
	check_eq(t.size.y, 96.0, "percent line height")

	# Auto height wraps at the box width and grows down.
	var p := _text("one two three four five six", {"text_resize": "auto_height", "width": 60.0})
	check_eq(p.size.x, 60.0, "auto height keeps its width")
	var layout := p.get_text_layout()
	check(layout.lines.size() >= 3, "text wraps into several lines (%d)" % layout.lines.size())
	for line in layout.lines:
		check(float(line["width"]) <= 60.0, "wrapped line fits: '%s'" % line["text"])
	check(is_equal_approx(p.size.y, layout.line_height * layout.lines.size()), "auto height fits the lines")
	var joined := ""
	for line in layout.lines:
		joined += line["text"]
	check_eq(joined, p.text, "wrapping keeps every character")
	var long_word := _text("abcdefghijklmnopqrstuvwxyz", {"text_resize": "auto_height", "width": 40.0})
	check(long_word.get_text_layout().lines.size() > 1, "a word wider than the box breaks")

	# Fixed boxes keep their size; vertical alignment moves the text.
	var f := _text("Hi", {"text_resize": "fixed", "width": 200.0, "height": 100.0, "text_align_vertical": "bottom"})
	check_eq(f.size, Vector2(200, 100), "fixed text keeps its box")
	var fl := f.get_text_layout()
	check(is_equal_approx(fl.offset_y + fl.content_size.y, 100.0), "bottom alignment")
	f.apply_dict({"text_align": "right"})
	check(is_equal_approx(float(f.get_text_layout().lines[0]["x"]) + float(f.get_text_layout().lines[0]["width"]), 200.0), "right alignment")
	var j := _text("aa bb cc dd ee ff gg hh", {"text_resize": "fixed", "width": 80.0, "height": 100.0, "text_align": "justify"})
	var first_line: Dictionary = j.get_text_layout().lines[0]
	check(is_equal_approx(float(first_line["width"]), 80.0), "justified lines fill the box")

	# Centred auto width text grows both ways.
	var c := _text("Mid", {"text_align": "center", "x": 100.0})
	var center := c.get_bounds().get_center().x
	c.apply_dict({"text": "Middle text"})
	check(absf(c.get_bounds().get_center().x - center) < 0.01, "centred text keeps its centre")

	# Rotated text grows along its own axis: its top-left corner stays put.
	var rt := _text("Turn", {"x": 50.0, "y": 50.0, "rotation": 90.0})
	var corner := rt.get_origin()
	rt.apply_dict({"text": "Turned around"})
	check((rt.get_origin() - corner).length() < 0.01, "rotated text keeps its corner while growing")
	check(rt.get_bounds().size.y > rt.get_bounds().size.x, "a quarter-turned line of text runs vertically")

	# Caret mapping.
	var h := _text("ab\ncd")
	var hl := h.get_text_layout()
	check_eq(hl.index_at(Vector2(-5, 1)), 0, "click left of the first line")
	check_eq(hl.index_at(Vector2(500, hl.line_height * 1.5)), 5, "click right of the second line")
	check(hl.caret_rect(3).position.y > hl.caret_rect(0).position.y, "caret moves down a line")
	check_eq(hl.selection_rects(1, 4).size(), 2, "selection spans two lines")


func _test_text_model() -> void:
	var t := _text("Title", {"font_family": "Inter", "font_weight": 600, "font_italic": true, "font_size": 32.0,
		"letter_spacing": -2.0, "text_align": "center", "line_height": 120.0, "line_height_unit": "percent"})
	var copy := DesignNode.from_dict(t.to_dict())
	check_eq(copy.to_dict(), t.to_dict(), "text round trip keeps every property")
	check(DesignNode.from_dict({"type": "text", "text_align": "diagonal"}).text_align == "left", "bad values fall back")
	var r := _rect(0, 0, 1, 1)
	check(not r.to_dict().has("text"), "shapes do not store text properties")

	var doc := DesignDocument.new()
	doc.add_node(t)
	var path := "user://text_test.gdesign"
	doc.save_to_file(path)
	var loaded := DesignDocument.new()
	check_eq(loaded.load_from_file(path), OK, "text document loads")
	check_eq(loaded.to_dict(), doc.to_dict(), "text survives save and load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var s := _state()
	var n := _text("Undo me")
	s.add_new_nodes([n], "Add")
	n = s.document.get_node_by_id(n.id)
	var w := n.size.x
	s.set_props([n.id], {"font_size": 48.0}, "Size")
	check(n.size.x > w, "bigger font widens auto width text")
	s.undo_redo.undo()
	check(is_equal_approx(n.size.x, w), "undo restores the width")
	s.set_props([n.id], {"auto_name": false, "name": "Heading"}, "Rename")
	s.set_props([n.id], {"text": "Changed"}, "Edit")
	check_eq(n.name, "Heading", "renamed text keeps its name")

	# Resizing: width only wraps, height fixes the box.
	var m := AppState.map_props(n.to_dict(), n.get_bounds(), Rect2(n.position, Vector2(30, n.size.y)))
	check_eq(m["text_resize"], "auto_height", "dragging the width makes auto height")
	m = AppState.map_props(n.to_dict(), n.get_bounds(), Rect2(n.position, n.size * 2.0))
	check_eq(m["text_resize"], "fixed", "dragging the height makes a fixed box")
	s.free()


func _test_text_session() -> void:
	var s := _state()
	var n := _text("hello world")
	s.add_new_nodes([n], "Add")
	n = s.document.get_node_by_id(n.id)
	var session := TextEditSession.new(s, n.id, false)
	session.set_caret(5)
	session.insert(",")
	check_eq(n.text, "hello, world", "insert at caret")
	session.move_horizontal(1, true, false)
	check_eq(session.caret, 12, "word jump goes to the word end")
	session.backspace(true)
	check_eq(n.text, "hello, ", "word backspace")
	session.undo()
	check_eq(n.text, "hello, world", "session undo")
	session.redo()
	check_eq(n.text, "hello, ", "session redo")
	session.undo()
	session.select_word_at(8)
	check_eq(session.get_selected_text(), "world", "select word")
	session.insert("there")
	check_eq(n.text, "hello, there", "typing replaces the selection")
	session.select_all()
	session.insert("A\nB")
	session.move_vertical(-1, false)
	check_eq(session.caret, 1, "up arrow moves to the line above")
	session.finish()
	check_eq(n.text, "A\nB", "finished text kept")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(n.id).text, "hello world", "one undo step for the whole edit")
	s.undo_redo.redo()
	check_eq(s.document.get_node_by_id(n.id).text, "A\nB", "redo the edit")
	var empty := TextEditSession.new(s, n.id, false)
	empty.select_all()
	empty.backspace()
	empty.finish()
	check(not s.document.has_node_id(n.id), "emptied text is deleted")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(n.id).text, "A\nB", "undo brings the text back")
	s.free()


func _test_page_hierarchy() -> void:
	var s := _state()
	var a := _rect(0, 0, 10, 10)
	var b := _rect(20, 20, 10, 10)
	s.add_new_nodes([a, b], "Add")
	s.set_selection([a.id, b.id])
	s.group_selected()
	var group_id: String = s.selection[0]
	check(s.document.get_node_by_id(group_id).is_group(), "grouped on page 1")
	var copy := s.duplicate_page(s.document.pages[0].id)
	check_eq(s.document.current_page.id, copy, "duplicate opened")
	var new_group: DesignNode = s.document.nodes.filter(func(n): return n.is_group())[0]
	check(new_group.id != group_id, "duplicated group has a new id")
	check_eq(s.document.get_children(new_group.id).size(), 2, "duplicated children point at the new group")
	var data := s.document.to_dict()
	var loaded := DesignDocument.new()
	check_eq(loaded.load_dict(data), OK, "pages with groups load")
	for page in loaded.pages:
		loaded.set_current_page(page.id)
		var groups := loaded.nodes.filter(func(n): return n.is_group())
		check_eq(groups.size(), 1, "each page keeps its group")
		check_eq(loaded.get_children(groups[0].id).size(), 2, "each group keeps its children")
	# Ungrouping on page 1 while page 2 is open, then undoing from page 2.
	s.switch_page(s.document.pages[0].id)
	s.set_selection([group_id])
	s.ungroup_selected()
	s.switch_page(copy)
	s.undo_redo.undo()
	check_eq(s.document.current_page.id, s.document.pages[0].id, "undoing a structure edit returns to its page")
	check(s.document.has_node_id(group_id), "ungroup undone on the right page")
	s.free()


func _test_rotate_containers() -> void:
	var s := _state()
	var frame := _node("frame", 0, 0, 100, 100)
	var child := _node("rect", 10, 10, 20, 20, frame.id)
	var group := _node("group", 0, 0, 0, 0)
	var g1 := _node("rect", 200, 0, 50, 50, group.id)
	var g2 := _node("rect", 250, 50, 50, 50, group.id)
	s.add_new_nodes([frame, child, group, g1, g2], "Add")
	var f := s.document.get_node_by_id(frame.id)
	var c := s.document.get_node_by_id(child.id)
	s.set_selection([frame.id])
	s.rotate_selected(-90.0)
	check_near(f.rotation, -90.0, "frame turns")
	check_near(c.rotation, -90.0, "frame child turns with it")
	# Clockwise quarter turn about (50, 50): (20, 20) goes to (80, 20).
	check_near(c.get_center(), Vector2(80, 20), "frame child orbits the frame centre")
	check(f.hit_test(Vector2(50, 50), 0), "turned frame still hit")
	s.undo_redo.undo()
	check_near(c.get_center(), Vector2(20, 20), "frame rotation undone for children")

	s.set_selection([group.id])
	s.rotate_selected(90.0)
	var gr := s.document.get_node_by_id(group.id)
	check_near(gr.rotation, 90.0, "groups keep their angle")
	check_near(s.document.get_node_by_id(g1.id).rotation, 90.0, "group children turn")
	check_near(gr.get_bounds(), Rect2(200, 0, 100, 100), "group refits its turned children")
	s.flip_selected(true)
	check(s.document.get_node_by_id(g1.id).flip_x, "flipping a group flips its children")
	check(not gr.flip_x, "groups store no flip")
	check_near(gr.rotation, -90.0, "flipping a group turns its angle the other way")
	s.free()


# --- UI smoke test ----------------------------------------------------------

func _test_snapping() -> void:
	var a := Rect2(0, 0, 100, 100)
	var b := Rect2(300, 0, 100, 50)
	var sn := Snapping.new([a, b], 6.0)
	# Edges and centres snap to edges and centres.
	check_eq(sn.snap_move(Rect2(103, 200, 50, 50)), Vector2(-3, 0), "left edge snaps to the right edge of A")
	check_eq(sn.snap_move(Rect2(22, 200, 50, 50)), Vector2(3, 0), "centre snaps to A's centre")
	check_eq(sn.snap_move(Rect2(500, 47, 50, 50)), Vector2(0, 3), "top snaps to B's bottom and A's centre")
	check_eq(sn.snap_move(Rect2(500, 200, 50, 50)), Vector2.ZERO, "nothing in reach")
	check_eq(sn.snap_move(Rect2(103, 47, 50, 50), false, true), Vector2(0, 3), "a locked axis does not snap")
	check_eq(sn.snap_point(Vector2(298, 52)), Vector2(300, 50), "points snap on both axes")
	# Guides list every target that lines up, with crosses at the aligned points.
	var guides := sn.guides_for_rect(Rect2(100, 200, 50, 100))
	check_eq(guides.size(), 1, "one guide for the shared edge")
	check_eq(guides[0]["axis"], Snapping.AXIS_X, "a vertical guide")
	check_eq(guides[0]["value"], 100.0, "at x = 100")
	check_eq([guides[0]["from"], guides[0]["to"]], [0.0, 300.0], "spanning both layers")
	check_eq(guides[0]["marks"].size(), 4, "crosses at both layers' corners")
	check_eq(sn.guides_for_rect(Rect2(100, 200, 50, 100), [Snapping.END], []).size(), 0, "parts filter the guides")
	check_eq(sn.guides_for_point(Vector2(400, 25)).size(), 2, "a point on B's right edge and A's centre line")
	# Equal spacing: A and C are 100 apart, so 100 after C is a snap spot.
	var c := Rect2(200, 0, 50, 100)
	var row := Snapping.new([a, c], 6.0)
	check_eq(row.snap_move(Rect2(347, 10, 40, 40)), Vector2(3, 0), "snaps to the same gap after the last layer")
	var hints := row.spacing_hints(Rect2(350, 10, 40, 40), Snapping.AXIS_X)
	check_eq(hints.size(), 2, "both equal gaps are hinted")
	check_eq(hints.map(func(h): return h["value"]), [100.0, 100.0], "each gap is 100")
	check_eq(row.snap_move(Rect2(128, 10, 40, 40)), Vector2(2, 0), "centres in the gap between two layers")
	check_eq(row.spacing_hints(Rect2(130, 10, 40, 40), Snapping.AXIS_X).size(), 2, "both sides hinted in the middle")
	check_eq(row.spacing_hints(Rect2(340, 10, 40, 40), Snapping.AXIS_X).size(), 0, "no hint when the gaps differ")
	check_eq(row.spacing_hints(Rect2(350, 500, 40, 40), Snapping.AXIS_X).size(), 0, "layers in another row do not count")
	var chain := Snapping.new([a, c, Rect2(350, 0, 50, 50)], 6.0)
	check_eq(chain.spacing_hints(Rect2(500, 0, 20, 20), Snapping.AXIS_X).size(), 3, "a chain of equal gaps is hinted")
	# Measuring with Alt.
	var m := Snapping.measure(Rect2(0, 0, 100, 100), Rect2(150, 0, 50, 30))
	check_eq(m["lines"].size(), 1, "one distance to a layer beside the selection")
	check_eq(m["lines"][0]["value"], 50.0, "the gap is 50")
	check_eq(m["extensions"].size(), 1, "dashed extension when the line misses the other layer")
	m = Snapping.measure(Rect2(10, 20, 30, 40), Rect2(0, 0, 100, 100))
	check_eq(m["lines"].map(func(l): return l["value"]), [10.0, 60.0, 20.0, 40.0], "four distances inside a containing layer")
	m = Snapping.measure(Rect2(0, 0, 50, 50), Rect2(100, 100, 50, 50))
	check_eq(m["lines"].size(), 2, "diagonal neighbours get a distance on each axis")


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


func _type(canvas: Control, s: String) -> void:
	for c in s:
		var ev := InputEventKey.new()
		ev.pressed = true
		if c == "\n":
			ev.keycode = KEY_ENTER
		else:
			ev.keycode = OS.find_keycode_from_string(c.to_upper()) if c != " " else KEY_SPACE
			ev.unicode = c.unicode_at(0)
		canvas._gui_input(ev)


func _canvas_key(canvas: Control, keycode: Key, ctrl := false, shift := false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	ev.ctrl_pressed = ctrl
	ev.command_or_control_autoremap = ctrl
	ev.shift_pressed = shift
	canvas._gui_input(ev)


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
	props._stroke_section.add_paint()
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

	# Image tool: click places, drag keeps proportions, click on a shape fills it.
	rect = state.document.get_node_by_id(rect.id)
	canvas.reset_view()
	var image_key := state.document.add_image(_png(80, 40))
	var image_entry := {"hash": image_key, "name": "photo"}
	var img_count := state.document.get_node_count()
	state.begin_place_images([image_entry, image_entry, image_entry])
	var spot := canvas.world_to_screen(Vector2(500, 500))
	_mouse(canvas, spot, true)
	_mouse(canvas, spot, false)
	var placed: DesignNode = state.document.nodes[img_count]
	check_eq(placed.get_bounds(), Rect2(460, 480, 80, 40), "click places the image centred at natural size")
	check_eq(placed.name, "photo", "placed image named")
	check_eq(state.tool, AppState.Tool.IMAGE, "tool stays armed while images remain")
	var spot2 := canvas.world_to_screen(Vector2(700, 500))
	_drag(canvas, spot2, spot2 + Vector2(100, 10))
	var dragged: DesignNode = state.document.nodes[img_count + 1]
	check_eq(dragged.size, Vector2(100, 50), "drag keeps the image's proportions")
	_mouse(canvas, canvas.world_to_screen(rect.get_bounds().get_center()), true)
	_mouse(canvas, canvas.world_to_screen(rect.get_bounds().get_center()), false)
	check(rect.has_image_fill(), "clicking a shape fills it with the image")
	check_eq(state.document.get_node_count(), img_count + 2, "filling a shape adds no layer")
	check_eq(state.tool, AppState.Tool.MOVE, "tool returns to Move when the queue is empty")

	# Design panel: scale modes from the fill popover.
	state.set_selection([rect.id])
	await process_frame
	check_eq(props._fill_section._row_controls[0].kind.text, "Image", "fill row shows Image")
	props._fill_section.picker_requested.emit(props._fill_section, rect.image_paint_index(), Vector2(800, 100))
	check(props._picker._image_page.visible, "picker opens on the image page")
	props._on_image_mode_selected(ImagePaint.MODE_FIT)
	check_eq(rect.image_mode, ImagePaint.MODE_FIT, "mode changed to fit")
	props._on_image_rotate()
	check_eq(rect.image_rotation, 90, "image rotated")
	props._picker.hide()
	_key(main, KEY_Z, true)
	check_eq(rect.image_rotation, 0, "rotation undone")
	props._fill_section.remove_paint(rect.image_paint_index())
	check(not rect.has_fill(), "removing the fill clears the image")
	_key(main, KEY_Z, true)
	check(rect.has_image_fill(), "fill removal undone")

	# Crop on the canvas: double-click, drag the image, Esc.
	state.set_selection([rect.id])
	var center := canvas.world_to_screen(rect.get_bounds().get_center())
	var dbl := InputEventMouseButton.new()
	dbl.button_index = MOUSE_BUTTON_LEFT
	dbl.pressed = true
	dbl.double_click = true
	dbl.position = center
	canvas._gui_input(dbl)
	_mouse(canvas, center, false)
	check(canvas.is_crop_editing(), "double-click enters crop")
	check_eq(rect.image_mode, ImagePaint.MODE_CROP, "crop switches the mode to crop")
	var crop_before := rect.image_crop
	_drag(canvas, center, center + Vector2(20, 0))
	check(not rect.image_crop.is_equal_approx(crop_before), "dragging moves the image inside the layer")
	check_eq(rect.get_bounds(), Rect2(25, 10, 200, 100), "cropping leaves the layer in place")
	_key(main, KEY_Z, true)
	check(rect.image_crop.is_equal_approx(crop_before), "crop drag undone")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	canvas._gui_input(esc)
	check(not canvas.is_crop_editing(), "Esc leaves crop")

	# Cropping a rotated layer moves the image along the layer's own axes.
	var turned_before := rect.to_dict()
	state.document.set_node_props(rect.id, {"rotation": 90.0})
	state.set_selection([rect.id])
	canvas.begin_crop_edit(rect.id)
	var turned_crop := rect.image_crop
	var turned_center := canvas.world_to_screen(rect.get_center())
	_drag(canvas, turned_center, turned_center + Vector2(0, -20))
	check(is_equal_approx(rect.image_crop.position.y, turned_crop.position.y), "dragging up on a 90° layer leaves its local y alone")
	check(not is_equal_approx(rect.image_crop.position.x, turned_crop.position.x), "dragging up on a 90° layer moves the image along its local x")
	canvas.end_crop_edit()
	state.document.set_node_props(rect.id, turned_before)
	check_eq(state.selection, [rect.id], "layer stays selected after crop")

	# The image survives save and reopen.
	check_eq(state.save_file(path), OK, "save with images")
	_key(main, KEY_N, true)
	main.open_path(path)
	var reopened_img := state.document.get_node_by_id(rect.id)
	check(reopened_img != null and state.document.has_image(reopened_img.fill_image), "image fill reopened")
	DirAccess.remove_absolute(path)
	await process_frame

	# Shape tools: arrow, polygon and star.
	state.clear_selection()
	check(_key(main, KEY_L, false, true), "Shift+L selects the arrow tool")
	check_eq(state.tool, AppState.Tool.ARROW, "arrow tool active")
	check_eq(ws._shape_button.icon_name, "arrow", "shape button shows the arrow")
	origin = canvas.world_to_screen(Vector2.ZERO)
	_drag(canvas, origin + Vector2(600, -100), origin + Vector2(680, -100))
	var arrow: DesignNode = state.get_selected_nodes()[0]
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
	check_eq(ws._shape_button.icon_name, "polygon", "shape button shows the polygon")
	_mouse(canvas, origin + Vector2(600, 100), true)
	_mouse(canvas, origin + Vector2(600, 100), false)
	var poly: DesignNode = state.get_selected_nodes()[0]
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
	_drag(canvas, origin + Vector2(800, 100), origin + Vector2(860, 130), true)
	var star: DesignNode = state.get_selected_nodes()[0]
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
	state.delete_nodes([arrow.id, poly.id, star.id])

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
	check_eq(layers._list.get_child_count(), state.document.get_node_count(), "layers panel switches back")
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
func _click(canvas: Control, pos: Vector2, shift := false) -> void:
	_mouse(canvas, pos, true, shift)
	_mouse(canvas, pos, false, shift)


func _test_snapping_ui() -> void:
	_current = "smart guides UI"
	print("• smart guides UI")
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var sc: CanvasView = main.canvas
	var ss: AppState = main.state
	ss.add_new_nodes([_rect(0, 0, 100, 100), _rect(200, 3, 50, 50)], "Sample")
	var anchor: DesignNode = ss.document.nodes[0]
	var mover: DesignNode = ss.document.nodes[1]
	ss.clear_selection()
	var o := sc.world_to_screen(Vector2.ZERO)
	_mouse(sc, o + Vector2(225, 28), true)
	_move(sc, o + Vector2(215, 28))
	_move(sc, o + Vector2(128, 28))
	check_eq(mover.position, Vector2(100, 0), "dragging snaps to the other layer's edges")
	check(sc.get_guides().size() >= 2, "guides show while snapped")
	_mouse(sc, o + Vector2(128, 28), false)
	check(sc.get_guides().is_empty(), "guides go away on release")
	# Ctrl turns snapping off for the drag.
	_mouse(sc, o + Vector2(125, 25), true)
	var ev := InputEventMouseMotion.new()
	ev.ctrl_pressed = true
	for p in [o + Vector2(130, 25), o + Vector2(128, 27)]:
		ev.position = p
		sc._gui_input(ev)
	check_eq(mover.position, Vector2(103, 2), "Ctrl drag does not snap")
	_mouse(sc, o + Vector2(128, 27), false)
	# Drawing snaps the start and end points.
	ss.set_tool(AppState.Tool.RECT)
	_drag(sc, o + Vector2(-3, 203), o + Vector2(98, 298))
	var drawn: DesignNode = ss.document.nodes[2]
	check_eq(drawn.get_bounds(), Rect2(0, 203, 100, 95), "drawing snaps to the left and right edges above")
	# Resizing snaps the dragged edge.
	ss.set_selection([drawn.id])
	var right_edge := sc.world_to_screen(Vector2(100, 250))
	_drag(sc, right_edge, right_edge + Vector2(55, 0))
	check(is_equal_approx(drawn.get_bounds().end.x, 153.0), "the right edge snaps to the layer above (%s)" % drawn.get_bounds().end.x)
	# Alt measures from the selection to the layer under the pointer.
	ss.set_selection([mover.id])
	sc._set_alt_held(true)
	var hover := InputEventMouseMotion.new()
	hover.alt_pressed = true
	hover.position = o + Vector2(50, 50)
	sc._gui_input(hover)
	check(sc.get_measure_target() == anchor, "Alt over a layer measures to it")
	sc._set_alt_held(false)
	check(sc.get_measure_target() == null, "releasing Alt stops measuring")

	# Inside a frame, children snap to the frame's edges and centre.
	ss.set_tool(AppState.Tool.FRAME)
	_drag(sc, o + Vector2(400, 0), o + Vector2(700, 300))
	var frame: DesignNode = ss.document.get_node_by_id(ss.selection[0])
	check(frame.is_frame(), "frame drawn")
	ss.set_tool(AppState.Tool.RECT)
	_drag(sc, o + Vector2(450, 50), o + Vector2(500, 100))
	var child: DesignNode = ss.document.get_node_by_id(ss.selection[0])
	check_eq(child.parent_id, frame.id, "rectangle drawn inside the frame")
	_drag(sc, o + Vector2(475, 75), o + Vector2(548, 148))
	check_eq(child.get_bounds().get_center(), frame.get_bounds().get_center(), "child snaps to the frame's centre")
	sc._set_alt_held(true)
	hover.position = o + Vector2(650, 250)
	sc._gui_input(hover)
	check(sc.get_measure_target() == frame, "Alt inside the parent frame measures to it")
	sc._set_alt_held(false)

	# Grouped layers do not snap to their own group.
	ss.set_selection([anchor.id, mover.id])
	ss.group_selected()
	ss.set_selection([mover.id])
	var snapper := sc._make_snapper([mover.id])
	var group_node: DesignNode = ss.document.get_node_by_id(mover.parent_id)
	check(group_node != null and group_node.is_group(), "layers grouped")
	check(not snapper.targets.has(group_node.get_bounds()), "the group around a dragged layer is not a target")
	check(snapper.targets.has(anchor.get_bounds()), "its sibling still is")

	# The pen snaps to other layers and to its own points.
	var pws: EditorWorkspace = main.new_tab()
	await process_frame
	await process_frame
	var pc: CanvasView = pws.canvas
	var ps: AppState = pws.state
	ps.add_new_nodes([_rect(0, 0, 100, 100)], "Sample")
	ps.clear_selection()
	var po := pc.world_to_screen(Vector2.ZERO)
	_key(main, KEY_P)
	_tap(pc, po + Vector2(103, 200))
	_hover(pc, po + Vector2(198, 102))
	await process_frame
	check_eq(pc.path_tools.hover_target(), Vector2(198, 100), "the pen preview snaps to the rectangle's bottom")
	_tap(pc, po + Vector2(198, 102))
	_tap(pc, po + Vector2(197, 297))
	var pv: DesignNode = ps.document.nodes[1]
	var placed := pv.get_path_world_points()
	check_eq(placed[0], Vector2(100, 200), "first pen point snaps to the rectangle's right edge")
	check_eq(placed[1], Vector2(198, 100), "second point snaps to the bottom edge")
	check_eq(placed[2], Vector2(198, 297), "third point lines up with the second")
	_key(main, KEY_ENTER)
	check(ps.is_editing_path(), "editing the pen path")
	# Dragging a point in point editing snaps it too, with guides.
	var third := pc.world_to_screen(Vector2(198, 297))
	_mouse(pc, third, true)
	_move(pc, third + Vector2(-50, -50))
	_move(pc, third + Vector2(-96, -3))
	check(not pc.path_tools._guides.is_empty(), "guides while dragging a point")
	_mouse(pc, third + Vector2(-96, -3), false)
	check_eq(pv.get_path_world_points()[2], Vector2(100, 294), "the dragged point snaps to the right edge")
	_key(main, KEY_ENTER)
	main._select(0)
	await process_frame

	# Without pixel grid snapping, positions keep fractions.
	check(_key(main, KEY_APOSTROPHE, true, true), "Ctrl+Shift+' handled")
	check(not sc.snap_to_pixel_grid, "snap to pixel grid off")
	main.run_command("toggle_snap_objects")
	check(not sc.snap_to_objects, "snap to objects off")
	sc.zoom_at(o, 2.0)
	ss.set_selection([drawn.id])
	var ap := sc.world_to_screen(drawn.get_bounds().get_center())
	_drag(sc, ap, ap + Vector2(7, 0))
	check_eq(drawn.position.x, 3.5, "half-pixel move without pixel snapping")
	await process_frame
	main.queue_free()
	await process_frame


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


func _test_text_ui() -> void:
	_current = "text UI"
	print("• text UI")
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var origin := canvas.world_to_screen(Vector2.ZERO)

	# T, click, type: an auto width layer named after its text.
	check(_key(main, KEY_T), "T selects the text tool")
	check_eq(state.tool, AppState.Tool.TEXT, "text tool active")
	_mouse(canvas, origin + Vector2(10, 10), true)
	_mouse(canvas, origin + Vector2(10, 10), false)
	check(canvas.is_editing_text(), "click starts editing")
	check_eq(state.document.get_node_count(), 1, "a text layer exists while editing")
	_type(canvas, "Hello")
	var t: DesignNode = state.document.nodes[0]
	check_eq(t.text, "Hello", "typing goes into the layer")
	check_eq(state.tool, AppState.Tool.MOVE, "typing never triggers tool shortcuts")
	_canvas_key(canvas, KEY_ESCAPE)
	check(not canvas.is_editing_text(), "Escape ends editing")
	check_eq(state.selection, [t.id], "the text stays selected")
	check_eq(t.name, "Hello", "layer named after its text")
	check_eq(t.text_resize, "auto_width", "click makes auto width text")
	_key(main, KEY_Z, true)
	check_eq(state.document.get_node_count(), 0, "one undo removes the new text")
	_key(main, KEY_Z, true, true)
	check_eq(state.document.get_node_count(), 1, "redo brings it back")
	t = state.document.nodes[0]

	# Clicking with the text tool and leaving it empty leaves nothing behind.
	_key(main, KEY_T)
	_mouse(canvas, origin + Vector2(300, 300), true)
	_mouse(canvas, origin + Vector2(300, 300), false)
	_canvas_key(canvas, KEY_ESCAPE)
	check_eq(state.document.get_node_count(), 1, "empty text is discarded")

	# Dragging makes a fixed box that wraps.
	_key(main, KEY_T)
	_drag(canvas, origin + Vector2(0, 100), origin + Vector2(60, 200))
	check(canvas.is_editing_text(), "drag starts editing")
	_type(canvas, "wrap these words please")
	var box: DesignNode = state.document.nodes[1]
	check_eq(box.text_resize, "fixed", "drag makes a fixed box")
	check_eq(box.get_bounds(), Rect2(0, 100, 60, 100), "box keeps the dragged size")
	check(box.get_text_layout().lines.size() > 1, "text wraps inside the box")
	# Clicking outside ends editing.
	_mouse(canvas, origin + Vector2(500, -200), true)
	_mouse(canvas, origin + Vector2(500, -200), false)
	check(not canvas.is_editing_text(), "clicking outside ends editing")

	# Double-click edits, typing over a selection, Enter re-enters with all selected.
	var at := canvas.world_to_screen(t.get_bounds().get_center())
	_mouse(canvas, at, true)
	_mouse(canvas, at, false)
	var dbl := InputEventMouseButton.new()
	dbl.button_index = MOUSE_BUTTON_LEFT
	dbl.pressed = true
	dbl.double_click = true
	dbl.position = at
	canvas._gui_input(dbl)
	_mouse(canvas, at, false)
	check(canvas.is_editing_text(), "double-click edits text")
	_canvas_key(canvas, KEY_A, true)
	_type(canvas, "Hi there")
	check_eq(t.text, "Hi there", "select all and type replaces")
	_canvas_key(canvas, KEY_Z, true)
	check_eq(t.text, "Hello", "Ctrl+Z undoes typing while editing")
	_canvas_key(canvas, KEY_Z, true, true)
	_canvas_key(canvas, KEY_ESCAPE)
	check_eq(t.text, "Hi there", "edit kept")
	_key(main, KEY_ENTER)
	check(canvas.is_editing_text(), "Enter edits the selected text")
	check_eq(canvas.text_session.get_selected_text(), "Hi there", "Enter selects all the text")
	_canvas_key(canvas, KEY_ESCAPE)

	# Design panel typography.
	state.set_selection([t.id])
	await process_frame
	var props: PropertiesPanel = main.properties
	check(props._typography_box.get_parent().visible, "typography section shows for text")
	check_eq(props._family_button.text, "Inter", "font family shown")
	check_eq(props._style_button.text, "Regular", "font style shown")
	check_eq(props._line_height_field.text, "Auto", "line height shows Auto")
	var w := t.size.x
	var fs: NumberField = props._fields["font_size"]
	fs.text = "24"
	fs._commit_text()
	check_eq(t.font_size, 24.0, "font size field")
	check(t.size.x > w, "auto width follows the font size")
	props._line_height_field.text = "150%"
	props._line_height_field._commit_text()
	check_eq([t.line_height, t.line_height_unit], [150.0, "percent"], "line height in percent")
	props._line_height_field.text = "auto"
	props._line_height_field._commit_text()
	check_eq(t.line_height_unit, "auto", "line height back to auto")
	props._segments["text_align"]["center"].pressed.emit()
	check_eq(t.text_align, "center", "alignment buttons")
	props._segments["text_resize"]["fixed"].pressed.emit()
	check_eq(t.text_resize, "fixed", "resizing buttons")
	_key(main, KEY_B, true)
	check_eq(t.font_weight, 700, "Ctrl+B makes text bold")
	await process_frame
	check_eq(props._style_button.text, "Bold", "font style follows")
	props._font_picker.family_chosen.emit("DejaVu Sans")
	check_eq(t.font_family, "DejaVu Sans", "font picker sets the family")

	# Side handles change the width and switch auto width to auto height.
	# Text made inside a frame goes into the frame.
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.position = Vector2(600, 0)
	frame.size = Vector2(300, 200)
	state.add_new_nodes([frame], "Add frame")
	_key(main, KEY_T)
	var inside := canvas.world_to_screen(Vector2(650, 50))
	_mouse(canvas, inside, true)
	_mouse(canvas, inside, false)
	_type(canvas, "Inside")
	_canvas_key(canvas, KEY_ESCAPE)
	var framed := state.document.get_node_by_id(state.selection[0])
	check_eq(framed.parent_id, frame.id, "text made inside a frame belongs to it")
	state.set_selection([t.id])
	await process_frame

	props._segments["text_resize"]["auto_width"].pressed.emit()
	var right := canvas.world_to_screen(Vector2(t.get_bounds().end.x, t.get_bounds().get_center().y))
	_drag(canvas, right, right + Vector2(-20, 0))
	check_eq(t.text_resize, "auto_height", "dragging the side makes auto height")
	await process_frame
	main.queue_free()
	await process_frame


func _test_style_runs() -> void:
	var red := {"fill": "ff0000ff"}
	var runs := TextStyles.splice([], 0, 0, 0, 5, {})
	check_eq(runs, [], "plain text keeps no runs")
	runs = TextStyles.apply([], 10, 2, 5, {"font_size": 20.0}, {"font_size": 12.0})
	check_eq(runs, [{"n": 2}, {"n": 3, "font_size": 20.0}, {"n": 5}], "a styled range splits the runs")
	check_eq(TextStyles.at(runs, 3), {"font_size": 20.0}, "style at an index")
	check_eq(TextStyles.values(runs, 10, 0, 10, "font_size", 12.0), [12.0, 20.0], "values over a range")
	check_eq(TextStyles.values(runs, 10, 2, 5, "font_size", 12.0), [20.0], "values inside the styled range")
	var back := TextStyles.apply(runs, 10, 0, 10, {"font_size": 12.0}, {"font_size": 12.0})
	check_eq(back, [], "setting the base value removes overrides")
	var spliced := TextStyles.splice(runs, 10, 3, 4, 3, {"font_size": 20.0})
	check_eq(spliced, [{"n": 2}, {"n": 5, "font_size": 20.0}, {"n": 5}], "typing inside a range extends it")
	check_eq(TextStyles.splice(runs, 10, 0, 10, 0, {}), [], "deleting everything drops the runs")
	var mixed := TextStyles.apply(runs, 10, 0, 3, red, {"fill": "000000ff"})
	check_eq(TextStyles.without_keys(mixed, 10, ["fill"]), runs, "removing one key keeps the others")
	check_eq(TextStyles.sanitize([{"n": 3, "font_weight": 700.0, "bogus": 1}], 5), [{"n": 5, "font_weight": 700}], "sanitize cleans keys and fills the length")
	check_eq(TextStyles.sanitize("junk", 4), [], "bad runs are dropped")
	check_eq(TextStyles.paragraph_range("ab\ncd\nef", 4, 4), Vector2i(3, 6), "paragraph range takes its line break")
	check_eq(TextStyles.paragraph_range("ab\n", 3, 3), Vector2i(2, 3), "an empty last paragraph takes the break before it")
	var cases := PackedStringArray(["upper", "upper", "upper", "title", "title", "title", "title", "lower", "lower"])
	check_eq(TextStyles.apply_case("abc hello", cases), "ABC Hello", "letter case per character")


func _test_mixed_text_model() -> void:
	var t := _text("Hello world")
	var plain_w := t.size.x
	t.apply_dict(t.range_style_props(6, 11, {"font_weight": 700, "fill": "ff0000ff"}))
	check(t.has_mixed_styles(), "a range has its own style")
	check(t.size.x > plain_w, "bold range widens the text")
	check_eq(t.text_style_values("font_weight"), [400, 700], "weights over the whole text")
	check_eq(t.text_style_values("font_weight", 6, 11), [700], "weight of the range")
	check_eq(t.text_style_values("font_weight", 8, 8), [700], "typing inside the range takes its style")
	check_eq(t.text_style_values("font_weight", 0, 0), [400], "typing at the start takes the first style")
	var layout := t.get_text_layout()
	check_eq(layout.lines[0]["spans"].size(), 2, "two spans on the line")
	check(layout.styles[layout.char_style[7]]["color"].is_equal_approx(Color.RED), "range colour resolved")

	# Saving and undo snapshots keep the ranges.
	var copy := DesignNode.from_dict(JSON.parse_string(JSON.stringify(t.to_dict())))
	check_eq(copy.style_runs, t.style_runs, "runs survive a JSON round trip")
	check_eq(copy.to_dict(), t.to_dict(), "styled text round trip")

	# A layer-wide change replaces the ranges' own values.
	t.apply_dict(t.whole_text_style_props({"font_weight": 300}))
	check_eq(t.text_style_values("font_weight"), [300], "whole layer weight")
	check_eq(t.text_style_values("fill"), ["000000ff", "ff0000ff"], "other keys keep their ranges")

	# Bigger characters make their line taller.
	var lines := _text("small\nBIG")
	var h0 := lines.size.y
	lines.apply_dict(lines.range_style_props(6, 9, {"font_size": 36.0}))
	var l2 := lines.get_text_layout()
	check(float(l2.lines[1]["height"]) > float(l2.lines[0]["height"]) * 2.5, "the line takes its tallest style")
	check(lines.size.y > h0 * 1.9, "auto size grows with the tall line")
	check(l2.caret_rect(8).size.y > l2.caret_rect(2).size.y * 2.5, "caret follows the size at the caret")
	check_eq(l2.index_at(Vector2(1, float(l2.lines[1]["top"]) + 2.0)), 6, "clicks find lines of different height")

	# Stepping sizes keeps each range's own size.
	lines.apply_dict(lines.map_style_props(0, 9, "font_size", func(v): return float(v) + 2.0))
	check_eq(lines.text_style_values("font_size"), [14.0, 38.0], "font size steps each range")
	check_eq(lines.font_size, 14.0, "and the base size")


func _test_text_details() -> void:
	var u := _text("Under line", {"text_decoration": "underline"})
	var ul: Dictionary = u.get_text_layout().lines[0]
	check_eq(ul["decorations"].size(), 1, "underline drawn under the line")
	var r: Rect2 = ul["decorations"][0][0]
	check(r.position.y > float(ul["baseline"]) and r.size.x > u.size.x * 0.9, "underline sits below the baseline across the text")
	u.apply_dict({"text_decoration": "strikethrough"})
	var sr: Rect2 = u.get_text_layout().lines[0]["decorations"][0][0]
	check(sr.position.y < float(u.get_text_layout().lines[0]["baseline"]), "strike line crosses the letters")
	u.apply_dict({"text_decoration": "none"})
	u.apply_dict(u.range_style_props(0, 5, {"text_decoration": "underline"}))
	var part: Rect2 = u.get_text_layout().lines[0]["decorations"][0][0]
	check(part.size.x < u.size.x * 0.6, "a range underlines only itself")

	var c := _text("hello world", {"text_case": "upper"})
	check_eq(c.get_text_layout().lines[0]["text"], "HELLO WORLD", "upper case display")
	check_eq(c.text, "hello world", "the typed text is kept")
	var w_upper := c.size.x
	c.apply_dict({"text_case": "title"})
	check_eq(c.get_text_layout().display, "Hello World", "title case")
	check(c.size.x < w_upper, "case changes the width")

	var p := _text("one\ntwo")
	var h := p.size.y
	p.apply_dict({"paragraph_spacing": 10.0})
	check(is_equal_approx(p.size.y, h + 10.0), "paragraph spacing between paragraphs")
	p.apply_dict({"paragraph_indent": 20.0})
	check(is_equal_approx(float(p.get_text_layout().lines[1]["x"]), 20.0), "paragraph indent")

	var list := _text("apples\npears\nplums")
	list.apply_dict(list.range_style_props(0, 0, {"list_type": "number"}))
	var ll := list.get_text_layout()
	check_eq(ll.lines[0]["marker"]["text"], "1.", "first paragraph numbered")
	check(ll.lines[1]["marker"].is_empty(), "list style applies per paragraph")
	list.apply_dict(list.range_style_props(0, list.text.length(), {"list_type": "number"}))
	ll = list.get_text_layout()
	check_eq([ll.lines[0]["marker"]["text"], ll.lines[1]["marker"]["text"], ll.lines[2]["marker"]["text"]], ["1.", "2.", "3."], "numbers count up")
	check(float(ll.lines[0]["x"]) > 0.0, "list items are indented")
	check(float(ll.lines[0]["marker"]["x"]) < float(ll.lines[0]["x"]), "the marker sits before the text")
	list.apply_dict(list.whole_text_style_props({"list_type": "bullet"}))
	check_eq(list.get_text_layout().lines[2]["marker"]["text"], "•", "bulleted list")
	var wrapped := _text("one two three four five six seven", {"text_resize": "fixed", "width": 90.0, "height": 200.0, "list_type": "bullet"})
	var wl := wrapped.get_text_layout()
	check(wl.lines.size() > 1 and wl.lines[1]["marker"].is_empty(), "wrapped lines of an item have no marker")
	check(is_equal_approx(float(wl.lines[1]["x"]), float(wl.lines[0]["x"])), "wrapped lines keep the indent")
	for line in wl.lines:
		check(float(line["x"]) + float(line["width"]) <= 90.01, "indented lines fit the box")


func _test_rich_text_session() -> void:
	var s := _state()
	var n := _text("hello world")
	s.add_new_nodes([n], "Add")
	n = s.document.get_node_by_id(n.id)
	var session := TextEditSession.new(s, n.id, false)
	session.select_range(6, 11)
	session.apply_style({"font_weight": 700})
	check_eq(n.text_style_values("font_weight", 6, 11), [700], "style applies to the selection")
	check_eq(n.text_style_values("font_weight", 0, 5), [400], "the rest is unchanged")
	check_eq(session.style_values("font_weight"), [700], "session reports the selection's style")
	session.set_caret(11)
	session.insert("!")
	check_eq(n.text_style_values("font_weight", 11, 12), [700], "typing continues the style before the caret")
	session.set_caret(5)
	session.apply_style({"font_italic": true})
	check(n.text_style_values("font_italic", 0, n.text.length()) == [false], "a caret change waits for typing")
	check_eq(session.style_values("font_italic"), [true], "the panel shows the typing style")
	session.insert("X")
	check_eq(n.text_style_values("font_italic", 5, 6), [true], "typed text takes the typing style")
	check_eq(n.text_style_values("font_italic", 6, 7), [false], "neighbours keep theirs")
	session.undo()
	check_eq(n.text, "hello world!", "undo typing")
	session.undo()
	session.undo()
	check_eq(n.text, "hello world", "undo back to the start")
	check_eq(n.text_style_values("font_weight"), [400], "undo restores styles")
	session.redo()
	check_eq(n.text_style_values("font_weight", 6, 11), [700], "redo restores styles")

	# Lists: Enter continues the list, Enter on an empty item ends it,
	# Backspace at the start of an item removes its marker.
	session.select_all()
	session.insert("first")
	session.apply_style({"list_type": TextStyles.LIST_BULLET})
	check_eq(n.list_type, "bullet", "list style on a caret applies to its paragraph")
	var enter := InputEventKey.new()
	enter.pressed = true
	enter.keycode = KEY_ENTER
	session.handle_key(enter)
	session.insert("second")
	check_eq(n.get_text_layout().lines[1]["marker"].get("text", ""), "•", "Enter continues the list")
	session.handle_key(enter)
	check_eq(n.get_text_layout().lines[2]["marker"].get("text", ""), "•", "a new empty item")
	session.handle_key(enter)
	check_eq(n.text, "first\nsecond\n", "Enter on an empty item does not add a line")
	check(n.get_text_layout().lines[2]["marker"].is_empty(), "it ends the list")
	session.set_caret(6)
	var bs := InputEventKey.new()
	bs.pressed = true
	bs.keycode = KEY_BACKSPACE
	session.handle_key(bs)
	check_eq(n.text, "first\nsecond\n", "Backspace at an item start keeps the text")
	check(n.get_text_layout().lines[1]["marker"].is_empty(), "and removes the marker")
	session.finish()
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(n.id).text, "hello world", "one undo step for text and styles")
	check_eq(s.document.get_node_by_id(n.id).style_runs, [], "styles undone with it")
	s.undo_redo.redo()
	check_eq(s.document.get_node_by_id(n.id).text, "first\nsecond\n", "redo the edit")
	s.free()


func _test_styled_text_export() -> void:
	var t := _text("AB", {"font_size": 40.0, "fill": "000000ff"})
	t.apply_dict(t.range_style_props(1, 2, {"fill": "ff0000ff"}))
	t.apply_dict({"text_decoration": "underline"})
	var doc := _export_doc([t])
	var svg := _render_svg(doc, t)
	check(svg.to_upper().contains('FILL="#000000"') and svg.to_upper().contains('FILL="#FF0000"'), "one path per colour")
	var img := _render_png(doc, t)
	var reds := 0
	var blacks := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.9 and c.r > 0.8 and c.g < 0.2:
				reds += 1
			elif c.a > 0.9 and c.r < 0.2:
				blacks += 1
	check(reds > 20 and blacks > 20, "both colours rendered (%d red, %d black)" % [reds, blacks])
	var plain := _text("AB", {"font_size": 40.0})
	check(DesignExporter.node_to_svg(plain).begins_with("<path"), "single colour text stays one path")
	var listed := _text("a\nb", {"list_type": "number", "font_size": 20.0})
	var ldoc := _export_doc([listed])
	check(_dark_pixels(_render_png(ldoc, listed)) > _dark_pixels(_render_png(_export_doc([_text("a\nb", {"font_size": 20.0})]), _text("a\nb", {"font_size": 20.0}))), "list markers export")


func _test_rich_text_ui() -> void:
	_current = "rich text UI"
	print("• rich text UI")
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var props: PropertiesPanel = main.properties
	var t := _text("Hello world", {"font_size": 20.0})
	state.add_new_nodes([t], "Add")
	t = state.document.get_node_by_id(t.id)

	# Select part of the text while editing and style it from the panel.
	canvas.begin_text_edit(t.id)
	canvas.text_session.select_range(0, 5)
	await process_frame
	var fs: NumberField = props._fields["font_size"]
	fs.text = "32"
	fs._commit_text()
	check_eq(t.text_style_values("font_size", 0, 5), [32.0], "size field styles the selection")
	check_eq(t.text_style_values("font_size", 5, 11), [20.0], "the rest keeps its size")
	_key(main, KEY_U, true)
	check_eq(t.text_style_values("text_decoration", 0, 5), ["underline"], "Ctrl+U underlines the selection")
	_key(main, KEY_B, true)
	check_eq(t.text_style_values("font_weight", 0, 5), [700], "Ctrl+B bolds the selection")
	var fill_row: PaintSection.PaintRow = props._fill_section._row_controls[0]
	fill_row.hex.text = "FF0000"
	fill_row._commit_hex()
	check_eq(t.text_style_values("fill", 0, 5), ["ff0000ff"], "fill colour for the selection")
	check_eq(t.fill, Color.BLACK, "layer fill unchanged")
	canvas.text_session.select_range(3, 8)
	await process_frame
	check(fs.text.to_lower().contains("mixed"), "mixed sizes show Mixed (%s)" % fs.text)
	check_eq(props._style_button.text, "Mixed", "mixed styles show Mixed")
	check_eq(props._fill_section._row_controls[0].hex.text, "Mixed", "mixed colours show Mixed")
	_canvas_key(canvas, KEY_ESCAPE)
	check(not canvas.is_editing_text(), "editing ended")

	# With the layer selected the panel shows the whole text.
	state.set_selection([t.id])
	await process_frame
	check(fs.text.to_lower().contains("mixed"), "layer with mixed sizes shows Mixed")
	check_eq(props._family_button.text, "Inter", "same family shows its name")
	fs.text = "16"
	fs._commit_text()
	check_eq(t.text_style_values("font_size"), [16.0], "a layer-wide size replaces the ranges")
	check_eq(t.text_style_values("font_weight", 0, 5), [700], "other range styles stay")
	_key(main, KEY_Z, true)
	check_eq(t.text_style_values("font_size", 0, 5), [32.0], "undo brings the range sizes back")
	_key(main, KEY_Z, true)
	check_eq(t.style_runs, [], "undoing the edit removes all styles")
	_key(main, KEY_Z, true, true)
	check_eq(t.text_style_values("fill", 0, 5), ["ff0000ff"], "redo brings them back")

	# Type settings: decoration, case, list and paragraph spacing.
	props._segments["text_case"]["upper"].pressed.emit()
	check_eq(t.text_case, "upper", "case buttons")
	props._segments["list_type"]["number"].pressed.emit()
	check_eq(t.text_style_values("list_type"), ["number"], "list buttons")
	_key(main, KEY_8, true, true)
	check_eq(t.text_style_values("list_type"), ["bullet"], "Ctrl+Shift+8 makes a bulleted list")
	var ps: NumberField = props._fields["paragraph_spacing"]
	ps.text = "12"
	ps._commit_text()
	check_eq(t.paragraph_spacing, 12.0, "paragraph spacing field")
	props._open_type_settings()
	check(props._type_settings.visible, "type settings open")
	props._type_settings.hide()

	# Text in a clipping frame is drawn without errors when it crosses the edge.
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.size = Vector2(40, 40)
	state.add_new_nodes([frame], "Add frame")
	state.document.set_node_props(t.id, {"parent_id": frame.id, "x": 10.0, "y": 10.0})
	canvas.queue_redraw()
	await process_frame
	check(true, "drew text crossing a frame edge")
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


# --- Export -----------------------------------------------------------------

func _decode_png(data: PackedByteArray) -> Image:
	var img := Image.new()
	img.load_png_from_buffer(data)
	return img


## A document holding `nodes` (in order, back to front) and an export of `node`.
func _export_doc(nodes: Array) -> DesignDocument:
	var doc := DesignDocument.new()
	for n in nodes:
		doc.add_node(n)
	return doc


func _render_png(doc: DesignDocument, node: DesignNode, scale := "1x") -> Image:
	var t := DesignExporter.layer_target(doc, node, [DesignExporter.make_setting(scale)])
	return _decode_png(DesignExporter.render(t, DesignExporter.make_setting(scale)))


func _render_svg(doc: DesignDocument, node: DesignNode) -> String:
	var t := DesignExporter.layer_target(doc, node, [DesignExporter.make_setting("1x", "", "SVG")])
	return DesignExporter.render(t, DesignExporter.make_setting("1x", "", "SVG")).get_string_from_utf8()


func _dark_pixels(img: Image) -> int:
	var count := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.v < 0.5:
				count += 1
	return count


func _test_export_settings() -> void:
	check_eq(DesignExporter.normalize_scale("2"), "2x", "bare number is a multiplier")
	check_eq(DesignExporter.normalize_scale(" 0.5X "), "0.5x", "scale is trimmed and lowercased")
	check_eq(DesignExporter.normalize_scale("512W"), "512w", "fixed width")
	check_eq(DesignExporter.normalize_scale("300h"), "300h", "fixed height")
	check_eq(DesignExporter.normalize_scale("abc"), "1x", "junk falls back to 1x")
	check_eq(DesignExporter.normalize_scale("-2x"), "1x", "negative falls back to 1x")
	check_eq(DesignExporter.normalize_format("jpeg"), "JPG", "jpeg is JPG")
	check_eq(DesignExporter.normalize_format("gif"), "PNG", "unknown format is PNG")
	check_eq(DesignExporter.scale_factor("100w", Vector2(50, 10)), 2.0, "width constraint scale")
	check_eq(DesignExporter.scale_factor("5h", Vector2(50, 10)), 0.5, "height constraint scale")
	var first := DesignExporter.next_setting([])
	check_eq(first, {"scale": "1x", "suffix": "", "format": "PNG"}, "first setting is 1x PNG")
	var second := DesignExporter.next_setting([first])
	check_eq(second, {"scale": "2x", "suffix": "@2x", "format": "PNG"}, "next setting steps up")
	check_eq(DesignExporter.next_setting([first, second])["scale"], "3x", "and again")
	check_eq(DesignExporter.normalize_settings("nope"), [], "bad settings list is empty")
	check_eq(DesignExporter.sanitize_file_name("a/b:c"), "a_b_c", "file names are cleaned")


func _test_export_render() -> void:
	var r := _rect(10, 20, 40, 30)
	r.name = "Box"
	r.fill = Color("#ff0000")
	var doc := _export_doc([r])
	var t := DesignExporter.layer_target(doc, r, [DesignExporter.make_setting()])
	check_eq(t["bounds"], Rect2(10, 20, 40, 30), "layer bounds")
	var img := _render_png(doc, r)
	check_eq(img.get_size(), Vector2i(40, 30), "1x PNG size")
	var c := img.get_pixel(20, 15)
	check(c.r > 0.95 and c.g < 0.05 and c.a > 0.95, "PNG pixel is the fill (%s)" % c)
	check_eq(_render_png(doc, r, "2x").get_size(), Vector2i(80, 60), "2x PNG size")
	check_eq(_render_png(doc, r, "20w").get_size(), Vector2i(20, 15), "width-constrained PNG size")

	# Inside strokes stay in the shape; centred ones grow the exported area.
	r.stroke = Color("#0000ff")
	r.stroke_width = 4
	check_eq(DesignExporter.layer_target(doc, r)["bounds"], Rect2(10, 20, 40, 30), "inside stroke keeps the bounds")
	r.stroke_align = Paint.STROKE_OUTSIDE
	check_eq(DesignExporter.layer_target(doc, r)["bounds"], Rect2(6, 16, 48, 38), "outside stroke grows the bounds by its weight")
	r.stroke_align = Paint.STROKE_CENTER
	check_eq(DesignExporter.layer_target(doc, r)["bounds"], Rect2(8, 18, 44, 34), "stroke grows the bounds")
	img = _render_png(doc, r)
	check_eq(img.get_size(), Vector2i(44, 34), "stroked PNG size")
	c = img.get_pixel(1, 17)
	check(c.b > 0.9 and c.a > 0.9, "edge pixel is the stroke (%s)" % c)

	# SVG keeps shape types and is shifted to the exported area.
	var svg := _render_svg(doc, r)
	check(svg.begins_with("<svg"), "SVG starts with <svg")
	check(svg.contains('width="44" height="34" viewBox="0 0 44 34"'), "SVG size and view box")
	check(svg.contains('<g transform="translate(-8 -18)">'), "SVG moves the area to the origin")
	check(svg.contains('<rect x="10" y="20" width="40" height="30" fill="#FF0000" stroke="#0000FF" stroke-width="4"/>'), "SVG rect (%s)" % svg)
	var t2 := DesignExporter.layer_target(doc, r)
	var svg2x := DesignExporter.render(t2, DesignExporter.make_setting("2x", "", "SVG")).get_string_from_utf8()
	check(svg2x.contains('width="88" height="68" viewBox="0 0 44 34"'), "2x SVG scales the size, not the content")
	r.corner_radius = 6
	r.opacity = 0.5
	r.fill = Color(1, 0, 0, 0.25)
	svg = DesignExporter.node_to_svg(r)
	check(svg.contains('rx="6"') and svg.contains('fill-opacity="0.25"') and svg.contains('opacity="0.5"'), "SVG radius and opacity (%s)" % svg)

	# Ellipse corners stay transparent; JPG has no alpha.
	var e := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	e.size = Vector2(40, 40)
	var edoc := _export_doc([e])
	img = _render_png(edoc, e)
	check(img.get_pixel(1, 1).a < 0.05, "ellipse corner is transparent")
	check(img.get_pixel(20, 20).a > 0.95, "ellipse centre is filled")
	var et := DesignExporter.layer_target(edoc, e)
	var jpg := Image.new()
	check_eq(jpg.load_jpg_from_buffer(DesignExporter.render(et, DesignExporter.make_setting("1x", "", "JPG"))), OK, "JPG decodes")
	var corner := jpg.get_pixel(1, 1)
	check(corner.r > 0.9 and corner.g > 0.9 and corner.b > 0.9, "JPG corner is white (%s)" % corner)

	# The page exports every visible layer on its background.
	var pdoc := DesignDocument.new()
	pdoc.background = Color("#00ff00")
	var a := _rect(0, 0, 10, 10)
	a.fill = Color.BLACK
	var b := _rect(30, 0, 10, 10)
	b.fill = Color.BLACK
	var hidden := _rect(100, 100, 10, 10)
	hidden.visible = false
	for n in [a, b, hidden]:
		pdoc.add_node(n)
	var page := DesignExporter.page_target(pdoc, [DesignExporter.make_setting()])
	check_eq(page["name"], "Page 1", "page export is named after the page")
	check_eq(page["bounds"], Rect2(0, 0, 40, 10), "page bounds skip hidden layers")
	img = _decode_png(DesignExporter.render(page, DesignExporter.make_setting()))
	check_eq(img.get_size(), Vector2i(40, 10), "page PNG size")
	c = img.get_pixel(20, 5)
	check(c.g > 0.95 and c.r < 0.05, "gap shows the page background (%s)" % c)

	# File names: name + suffix + extension, made unique.
	var settings := [DesignExporter.make_setting(), DesignExporter.make_setting("2x", "@2x"), DesignExporter.make_setting("1x", "", "SVG")]
	var files := DesignExporter.build_files([DesignExporter.layer_target(edoc, e, settings), DesignExporter.layer_target(edoc, e, [DesignExporter.make_setting()])])
	check_eq(files.map(func(f): return f["file_name"]), ["Ellipse.png", "Ellipse@2x.png", "Ellipse.svg", "Ellipse 2.png"], "export file names")


func _test_export_layer_types() -> void:
	# Frames clip their children; the export covers the frame.
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.name = "Card"
	frame.size = Vector2(20, 20)
	var child := _rect(10, 10, 40, 40)
	child.fill = Color("#ff0000")
	child.parent_id = frame.id
	var doc := _export_doc([frame, child])
	check_eq(DesignExporter.layer_target(doc, frame)["bounds"], Rect2(0, 0, 20, 20), "clipping frame bounds")
	var img := _render_png(doc, frame)
	check_eq(img.get_size(), Vector2i(20, 20), "frame PNG size")
	var c := img.get_pixel(15, 15)
	check(c.r > 0.95 and c.g < 0.05, "child drawn inside the frame (%s)" % c)
	c = img.get_pixel(3, 3)
	check(c.r > 0.95 and c.g > 0.95 and c.b > 0.95 and c.a > 0.95, "frame fill behind (%s)" % c)
	check(_render_svg(doc, frame).contains("clip-path="), "SVG clips the frame")
	frame.clip_content = false
	check_eq(DesignExporter.layer_target(doc, frame)["bounds"], Rect2(0, 0, 50, 50), "unclipped frame includes children")
	frame.clip_content = true

	# Groups export their children only.
	var g1 := _rect(0, 0, 10, 10)
	var g2 := _rect(20, 30, 10, 10)
	var group := DesignNode.create(DesignNode.TYPE_GROUP)
	g1.parent_id = group.id
	g2.parent_id = group.id
	var gdoc := _export_doc([group, g1, g2])
	check_eq(DesignExporter.layer_target(gdoc, group)["bounds"], Rect2(0, 0, 30, 40), "group bounds are its children")
	check(_render_png(gdoc, group).get_pixel(15, 15).a < 0.05, "space between grouped layers is transparent")

	# Rotation and flips.
	var turned := _rect(0, 0, 40, 20)
	turned.rotation = 90
	var tdoc := _export_doc([turned])
	check_eq(_render_png(tdoc, turned).get_size(), Vector2i(20, 40), "rotated layer exports its rotated bounds")
	check(_render_svg(tdoc, turned).contains('transform="matrix('), "SVG keeps the rotation")
	var flipped := _rect(0, 0, 10, 10)
	flipped.flip_x = true
	check(DesignExporter.node_to_svg(flipped).contains("matrix(-1 0 0 1"), "SVG keeps a flip")

	# Vector paths keep their curves.
	var vec := DesignNode.create(DesignNode.TYPE_VECTOR)
	vec.stroke_width = 4
	vec.apply_dict(DesignNode.path_props(PackedVector2Array([Vector2(0, 0), Vector2(40, 0)]), PackedVector2Array([Vector2.ZERO, Vector2(-10, 20)]), PackedVector2Array([Vector2(10, 20), Vector2.ZERO]), false))
	var vdoc := _export_doc([vec])
	var vsvg := _render_svg(vdoc, vec)
	check(vsvg.contains(" C") and vsvg.contains('stroke-width="4"'), "SVG path has the curve (%s)" % vsvg)
	check(_dark_pixels(_render_png(vdoc, vec)) > 20, "vector stroke rasterizes")

	# Text goes out as outlines.
	var text := DesignNode.create(DesignNode.TYPE_TEXT)
	text.apply_dict({"text": "Hi there", "font_size": 32.0})
	var xdoc := _export_doc([text])
	var xsvg := _render_svg(xdoc, text)
	check(not xsvg.contains("<text") and xsvg.contains("<path d=\"M"), "text becomes outlines")
	var timg := _render_png(xdoc, text, "2x")
	check_eq(timg.get_size(), DesignExporter.pixel_size(text.get_bounds(), 2.0), "text PNG size")
	check(_dark_pixels(timg) > 200, "text glyphs rasterize (%d dark pixels)" % _dark_pixels(timg))

	# Polygons and stars.
	var star := DesignNode.create(DesignNode.TYPE_STAR)
	star.size = Vector2(40, 40)
	var poly := DesignNode.create(DesignNode.TYPE_POLYGON)
	poly.size = Vector2(40, 40)
	check(DesignExporter.node_to_svg(star).begins_with("<path d=\"M"), "star exports as a path")
	check(DesignExporter.node_to_svg(poly).begins_with("<path d=\"M"), "polygon exports as a path")
	var sdoc := _export_doc([star])
	var simg := _render_png(sdoc, star)
	check(simg.get_pixel(20, 22).a > 0.9 and simg.get_pixel(2, 38).a < 0.1, "star fills its middle, not its corners")

	# Arrows on lines.
	var arrow := DesignNode.create(DesignNode.TYPE_LINE)
	arrow.position = Vector2(0, 10)
	arrow.size = Vector2(60, 0)
	arrow.stroke_width = 2
	var plain_bounds := DesignExporter.render_bounds(arrow)
	check_eq(plain_bounds, Rect2(0, 9, 60, 2), "line bounds include the stroke")
	arrow.end_cap = DesignNode.CAP_TRIANGLE_ARROW
	check(DesignExporter.render_bounds(arrow).size.y > plain_bounds.size.y, "arrow head grows the bounds")
	check(DesignExporter.node_to_svg(arrow).contains("<polygon"), "SVG draws the arrow head")

	# Image fills are embedded.
	var idoc := DesignDocument.new()
	var src := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	src.fill(Color(0, 0, 1))
	var key := idoc.add_image(src.save_png_to_buffer())
	var pic := _rect(0, 0, 20, 20)
	pic.fill = Color.WHITE
	pic.fill_image = key
	idoc.add_node(pic)
	check(_render_svg(idoc, pic).contains("data:image/png;base64,"), "SVG embeds the image")
	c = _render_png(idoc, pic).get_pixel(10, 10)
	check(c.b > 0.9 and c.r < 0.1 and c.a > 0.9, "PNG shows the image fill (%s)" % c)


func _test_export_model() -> void:
	var s := _state()
	s.add_new_nodes([_rect(0, 0, 10, 10)], "Add")
	var r: DesignNode = s.document.nodes[0]
	s.set_export_settings([r.id], [DesignExporter.make_setting("2x", "@2x", "svg")])
	check_eq(r.export_settings, [{"scale": "2x", "suffix": "@2x", "format": "SVG"}], "settings stored on the layer")
	s.undo_redo.undo()
	check_eq(r.export_settings, [], "undo removes the settings")
	s.undo_redo.redo()
	check_eq(r.export_settings.size(), 1, "redo restores them")
	s.set_page_export_settings([DesignExporter.make_setting()])
	check_eq(s.document.export_settings.size(), 1, "page settings")
	s.undo_redo.undo()
	check_eq(s.document.export_settings.size(), 0, "page settings undo")
	s.undo_redo.redo()

	var copy := DesignDocument.new()
	check_eq(copy.load_dict(JSON.parse_string(JSON.stringify(s.document.to_dict()))), OK, "reload")
	check_eq(copy.export_settings.size(), 1, "page settings survive a save")
	check_eq(copy.nodes[0].export_settings, r.export_settings, "layer settings survive a save")
	check_eq(r.clone_with_new_id().export_settings, r.export_settings, "duplicates keep settings")
	check_eq(s.get_all_export_targets().size(), 2, "page and layer are exportable")
	s.queue_free()


func _test_export_ui() -> void:
	_current = "export UI"
	print("• export UI")
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var state: AppState = main.state
	state.add_new_nodes([_rect(0, 0, 120, 80)], "Add")
	var rect: DesignNode = state.document.nodes[0]
	rect.name = "Rectangle 1"
	state.set_selection([rect.id])
	await process_frame
	var exports: ExportSection = main.properties.export_section
	check(not exports._export_button.visible, "no export button before settings")
	exports.add_setting()
	check_eq(rect.export_settings.size(), 1, "+ adds an export setting")
	await process_frame
	check(exports._export_button.visible, "export button appears")
	check_eq(exports.get_export_button_text(), "Export Rectangle 1", "export button names the layer")
	exports.add_setting()
	check_eq(rect.export_settings[1]["scale"], "2x", "second setting is 2x")
	await process_frame
	check_eq(exports._rows.get_child_count(), 2, "a row per setting")
	var format_button: DropdownButton = exports._rows.get_child(1).get_node("Format")
	format_button.option_chosen.emit("SVG")
	check_eq(rect.export_settings[1]["format"], "SVG", "format menu changes the format")
	await process_frame
	var scale_edit: LineEdit = exports._rows.get_child(0).get_node("Scale")
	scale_edit.text = "3"
	scale_edit.text_submitted.emit("3")
	check_eq(rect.export_settings[0]["scale"], "3x", "typed scale is normalized")
	_key(main, KEY_Z, true)
	check_eq(rect.export_settings[0]["scale"], "1x", "scale change undoes")
	exports.remove_setting(1)
	check_eq(rect.export_settings.size(), 1, "- removes a setting")
	var requested := []
	exports.export_requested.connect(func(t): requested.append_array(t))
	exports.request_export()
	check_eq(requested.size(), 1, "export button requests the selection")
	await process_frame
	check_eq(main._pending_export.size(), 1, "export waits for a save location")
	main._export_file_dialog.hide()
	var out_dir := ProjectSettings.globalize_path("user://export_test")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var files := DesignExporter.build_files(requested)
	check_eq(main.write_export(files, out_dir, true), OK, "export writes files")
	check(FileAccess.file_exists(out_dir.path_join("Rectangle 1.png")), "PNG written to the folder")
	var single := out_dir.path_join("single")
	check_eq(main.write_export(files, single, false), OK, "single export writes a file")
	check(FileAccess.file_exists(single + ".png"), "extension added to a single file")
	for f in DirAccess.get_files_at(out_dir):
		DirAccess.remove_absolute(out_dir.path_join(f))
	DirAccess.remove_absolute(out_dir)
	check(_key(main, KEY_E, true, true), "Ctrl+Shift+E handled")
	var dialog: ExportDialog = main._export_dialog
	await process_frame
	check(dialog.visible, "export dialog opens")
	check_eq(dialog.get_checked_targets().size(), 1, "dialog lists layers with settings")
	dialog.hide()
	state.clear_selection()
	await process_frame
	check_eq(exports.get_export_button_text(), "Export Page 1", "nothing selected exports the page")
	main.queue_free()
	await process_frame


# --- Effects ----------------------------------------------------------------

func _test_effects_model() -> void:
	var shadow := DesignEffect.create(DesignEffect.DROP_SHADOW)
	check_eq(shadow["y"], 4.0, "drop shadow defaults to 4 px down")
	check_eq(shadow["blur"], 4.0, "drop shadow defaults to a blur of 4")
	check_eq(shadow["color"], "00000040", "drop shadow defaults to 25% black")
	check_eq(DesignEffect.create(DesignEffect.LAYER_BLUR).keys().size(), 3, "blurs only carry type, visible and blur")

	check(DesignEffect.normalize({"type": "glow"}).is_empty(), "unknown effect types are dropped")
	check(DesignEffect.normalize("nonsense").is_empty(), "non-dictionaries are dropped")
	var cleaned := DesignEffect.normalize({"type": DesignEffect.INNER_SHADOW, "blur": -5, "x": "3", "show_behind": true})
	check_eq(cleaned["blur"], 0.0, "negative blur clamps to 0")
	check_eq(cleaned["x"], 3.0, "numeric strings are read")
	check_eq(cleaned["show_behind"], false, "only drop shadows can show behind")

	var converted := DesignEffect.change_type(DesignEffect.normalize({"type": DesignEffect.DROP_SHADOW, "x": 7, "blur": 9, "visible": false}), DesignEffect.INNER_SHADOW)
	check_eq(converted["type"], DesignEffect.INNER_SHADOW, "type changed")
	check_eq(converted["x"], 7.0, "shadow values kept when switching shadow kinds")
	check_eq(converted["visible"], false, "visibility kept when switching")
	var blur := DesignEffect.change_type(converted, DesignEffect.BACKGROUND_BLUR)
	check_eq(blur["blur"], 9.0, "blur kept when switching to a blur")
	check(not blur.has("x"), "blurs drop shadow values")

	var hidden := DesignEffect.create()
	hidden["visible"] = false
	check(DesignEffect.active([hidden, DesignEffect.normalize({"type": DesignEffect.LAYER_BLUR, "blur": 0})]).is_empty(), "hidden effects and zero blurs are inactive")
	var b := DesignEffect.visual_bounds([DesignEffect.normalize({"type": DesignEffect.DROP_SHADOW, "x": 10, "y": 0, "blur": 0, "spread": 5})], Rect2(0, 0, 100, 100))
	check_eq(b, Rect2(0, -5, 115, 110), "drop shadow bounds include offset and spread")

	var r := _rect(0, 0, 50, 50)
	r.effects = [DesignEffect.create(DesignEffect.DROP_SHADOW), DesignEffect.create(DesignEffect.BACKGROUND_BLUR)]
	var d := r.to_dict()
	d["effects"][0]["x"] = 99.0
	check_eq(r.effects[0]["x"], 0.0, "to_dict copies effects")
	var copy := DesignNode.from_dict(r.to_dict())
	check_eq(copy.effects, r.effects, "effects round-trip through a dictionary")
	check_eq(r.clone_with_new_id().effects.size(), 2, "duplicates keep effects")

	var doc := DesignDocument.new()
	doc.add_node(r)
	var path := OS.get_cache_dir().path_join("effects_test.gdesign")
	check_eq(doc.save_to_file(path), OK, "document with effects saves")
	var loaded := DesignDocument.new()
	check_eq(loaded.load_from_file(path), OK, "document with effects loads")
	check_eq(loaded.nodes[0].effects, r.effects, "effects survive save and load")
	DirAccess.remove_absolute(path)

	var old := DesignNode.from_dict({"type": "rect", "id": "a"})
	check(old.effects.is_empty(), "files without effects load with none")


func _test_effects_ui() -> void:
	_current = "effects UI"
	print("• effects UI")
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var a := _rect(0, 0, 100, 80)
	var b := _rect(200, 0, 100, 80)
	state.add_new_nodes([a, b], "Add")
	a = state.document.get_node_by_id(a.id)
	b = state.document.get_node_by_id(b.id)
	state.set_selection([a.id])
	await process_frame
	var section: EffectsSection = main.properties.effects_section
	check(section.is_visible_in_tree(), "effects section shown for a selection")
	check_eq(section._rows.get_child_count(), 0, "no effect rows yet")

	section._add_button.pressed.emit()
	check_eq(a.effects.size(), 1, "+ adds an effect")
	check_eq(a.effects[0]["type"], DesignEffect.DROP_SHADOW, "the first effect is a drop shadow")
	await process_frame
	check_eq(section._rows.get_child_count(), 1, "a row per effect")
	section.add_effect()
	section.set_effect_type(0, DesignEffect.LAYER_BLUR)
	check_eq(a.effects[0]["type"], DesignEffect.LAYER_BLUR, "new effects go on top and change type")
	check_eq(a.effects[1]["type"], DesignEffect.DROP_SHADOW, "older effect moves down")

	section.toggle_visible(1)
	check(not a.effects[1]["visible"], "eye hides an effect")
	_key(main, KEY_Z, true)
	check(a.effects[1]["visible"], "hiding an effect undoes")
	_key(main, KEY_Z, true, true)
	check(not a.effects[1]["visible"], "and redoes")
	section.toggle_visible(1)

	# Settings popover.
	await process_frame
	section.open_settings(1)
	await process_frame
	var pop: EffectPopover = section._popover
	check(pop.visible, "settings button opens the popover")
	check(pop._shadow_box.visible and pop._behind.visible, "drop shadow settings show position and show-behind")
	var x: NumberField = pop._fields["x"]
	x.text = "12"
	x._commit_text()
	check_eq(a.effects[1]["x"], 12.0, "typing X moves the shadow")
	var blur_field: NumberField = pop._fields["blur"]
	blur_field.scrub_started.emit()
	blur_field.value_scrubbed.emit(10.0)
	check_eq(a.effects[1]["blur"], 10.0, "scrubbing blur updates live")
	blur_field.value_committed.emit(20.0)
	check_eq(a.effects[1]["blur"], 20.0, "scrub end commits")
	_key(main, KEY_Z, true)
	check_eq(a.effects[1]["blur"], 4.0, "a whole scrub undoes in one step")
	pop._fields["opacity"].text = "50"
	pop._fields["opacity"]._commit_text()
	check_eq(a.effects[1]["color"], "00000080", "opacity sets the shadow colour's alpha")
	pop._hex.text = "ff0000"
	pop._on_hex()
	check_eq(a.effects[1]["color"], "ff000080", "hex keeps the opacity")
	pop._behind.button_pressed = true
	check(a.effects[1]["show_behind"], "show behind transparent areas toggles")
	section.open_settings(0)
	await process_frame
	check(not pop._shadow_box.visible, "blur settings hide shadow values")

	# Canvas renders the effect chains.
	canvas.queue_redraw()
	await process_frame
	await process_frame
	check(canvas.effects._entries.has(a.id), "canvas builds an effect chain for the layer")
	check(not canvas.effects._entries.has(b.id), "layers without effects get no chain")

	# Multi-selection.
	state.set_selection([a.id, b.id])
	await process_frame
	check(not pop.visible, "changing the selection closes the popover")
	check(section._mixed_label.visible, "different effects show as mixed")
	section.add_effect()
	check_eq(a.effects.size(), 1, "+ replaces mixed effects")
	check_eq(a.effects, b.effects, "both layers get the same effects")
	section.set_values(0, {"y": 8.0})
	check(a.effects[0]["y"] == 8.0 and b.effects[0]["y"] == 8.0, "edits apply to every selected layer")
	section.remove_effect(0)
	check(a.effects.is_empty() and b.effects.is_empty(), "minus removes the effect from both")
	_key(main, KEY_Z, true)
	check_eq(b.effects.size(), 1, "removal undoes")

	# Hidden layers and deleted layers drop their chains.
	state.delete_nodes([a.id])
	canvas.queue_redraw()
	await process_frame
	await process_frame
	check(not canvas.effects._entries.has(a.id), "deleted layers free their effect chain")
	main.queue_free()
	await process_frame


func _test_effects_export() -> void:
	var doc := DesignDocument.new()
	var card := _rect(0, 0, 100, 100)
	card.fill = Color.WHITE
	card.effects = [DesignEffect.normalize({"type": DesignEffect.DROP_SHADOW, "y": 10, "blur": 8, "color": "#00000080"})]
	doc.add_node(card)
	var target := DesignExporter.layer_target(doc, card)
	var b: Rect2 = target["bounds"]
	check(b.end.y > 100.0 + 10.0 and b.position.x < 0.0, "export bounds include the shadow (%s)" % b)
	var svg := DesignExporter.to_svg(target)
	check(svg.contains("feGaussianBlur"), "SVG has a blur filter for the shadow")
	check(svg.contains("<mask"), "SVG masks the shadow out behind the layer")
	var img := DesignExporter.render_image(target, 1.0)
	var below := img.get_pixel(int(50 - b.position.x), int(108 - b.position.y))
	check(below.a > 0.2, "PNG shows the shadow under the layer (alpha %s)" % below.a)
	var inside := img.get_pixel(int(50 - b.position.x), int(50 - b.position.y))
	check(inside.is_equal_approx(Color.WHITE), "the layer itself is drawn on top")

	card.effects[0]["visible"] = false
	var plain := DesignExporter.layer_target(doc, card)
	check_eq(plain["bounds"], Rect2(0, 0, 100, 100), "hidden effects add nothing")
	check(not DesignExporter.to_svg(plain).contains("filter"), "hidden effects are left out of the SVG")

	# Every effect kind on a page, with ids kept unique.
	card.effects = [
		DesignEffect.normalize({"type": DesignEffect.INNER_SHADOW, "spread": 3}),
		DesignEffect.normalize({"type": DesignEffect.DROP_SHADOW, "spread": -4}),
		DesignEffect.normalize({"type": DesignEffect.DROP_SHADOW, "spread": 4, "show_behind": true}),
	]
	var glass := _rect(50, 50, 100, 100)
	glass.fill = Color(1, 1, 1, 0.3)
	glass.effects = [DesignEffect.normalize({"type": DesignEffect.BACKGROUND_BLUR, "blur": 10})]
	doc.add_node(glass)
	var blurred := _rect(200, 0, 50, 50)
	blurred.effects = [DesignEffect.normalize({"type": DesignEffect.LAYER_BLUR, "blur": 6})]
	doc.add_node(blurred)
	var page_svg := DesignExporter.to_svg(DesignExporter.page_target(doc))
	var re := RegEx.new()
	re.compile('id="([^"]+)"')
	var ids := {}
	var dupes := 0
	for m in re.search_all(page_svg):
		if ids.has(m.get_string(1)):
			dupes += 1
		ids[m.get_string(1)] = true
	check_eq(dupes, 0, "SVG ids are unique")
	check(Image.new().load_svg_from_string(page_svg) == OK, "page with every effect rasterizes")
	var page_img := DesignExporter.render_image(DesignExporter.page_target(doc), 1.0)
	check(page_img != null, "page PNG renders")
	# Background blur repaints the card under the glass.
	check(page_svg.count('fill="#FFFFFF"') > 3, "background blur repaints what is underneath")
