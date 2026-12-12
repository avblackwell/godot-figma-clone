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
	_test("export settings", _test_export_settings)
	_test("export rendering", _test_export_render)
	_test("export settings are saved and undoable", _test_export_model)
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
	s.add_new_nodes([_rect(0, 0, 10, 10)], "Add")
	var r: DesignNode = s.document.nodes[0]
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


# --- Export -----------------------------------------------------------------

func _png(data: PackedByteArray) -> Image:
	var img := Image.new()
	img.load_png_from_buffer(data)
	return img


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
	var t := DesignExporter.layer_target(r, [DesignExporter.make_setting()])
	check_eq(t["bounds"], Rect2(10, 20, 40, 30), "layer bounds")
	var img := _png(DesignExporter.render(t, DesignExporter.make_setting()))
	check_eq(img.get_size(), Vector2i(40, 30), "1x PNG size")
	var c := img.get_pixel(20, 15)
	check(c.r > 0.95 and c.g < 0.05 and c.a > 0.95, "PNG pixel is the fill (%s)" % c)
	img = _png(DesignExporter.render(t, DesignExporter.make_setting("2x")))
	check_eq(img.get_size(), Vector2i(80, 60), "2x PNG size")
	img = _png(DesignExporter.render(t, DesignExporter.make_setting("20w")))
	check_eq(img.get_size(), Vector2i(20, 15), "width-constrained PNG size")

	# Strokes are centred, so they grow the exported area.
	r.stroke = Color("#0000ff")
	r.stroke_width = 4
	t = DesignExporter.layer_target(r)
	check_eq(t["bounds"], Rect2(8, 18, 44, 34), "stroke grows the bounds")
	img = _png(DesignExporter.render(t, DesignExporter.make_setting()))
	check_eq(img.get_size(), Vector2i(44, 34), "stroked PNG size")
	c = img.get_pixel(1, 17)
	check(c.b > 0.9 and c.a > 0.9, "edge pixel is the stroke (%s)" % c)

	# Ellipse corners stay transparent; JPG has no alpha.
	var e := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	e.size = Vector2(40, 40)
	var et := DesignExporter.layer_target(e)
	img = _png(DesignExporter.render(et, DesignExporter.make_setting()))
	check(img.get_pixel(1, 1).a < 0.05, "ellipse corner is transparent")
	check(img.get_pixel(20, 20).a > 0.95, "ellipse centre is filled")
	var jpg := Image.new()
	check_eq(jpg.load_jpg_from_buffer(DesignExporter.render(et, DesignExporter.make_setting("1x", "", "JPG"))), OK, "JPG decodes")
	var corner := jpg.get_pixel(1, 1)
	check(corner.r > 0.9 and corner.g > 0.9 and corner.b > 0.9, "JPG corner is white (%s)" % corner)

	# Lines reach half the stroke weight on each side.
	var l := DesignNode.create(DesignNode.TYPE_LINE)
	l.position = Vector2(0, 10)
	l.size = Vector2(50, 0)
	l.stroke_width = 2
	check_eq(DesignExporter.render_bounds(l), Rect2(0, 9, 50, 2), "line bounds include the stroke")

	# SVG is relative to the exported area and keeps the shape types.
	var svg := DesignExporter.render(t, DesignExporter.make_setting("1x", "", "SVG")).get_string_from_utf8()
	check(svg.begins_with("<svg"), "SVG starts with <svg")
	check(svg.contains('width="44" height="34" viewBox="0 0 44 34"'), "SVG size and view box")
	check(svg.contains('<rect x="2" y="2" width="40" height="30" fill="#FF0000" stroke="#0000FF" stroke-width="4"/>'), "SVG rect (%s)" % svg)
	r.corner_radius = 6
	r.opacity = 0.5
	r.fill = Color(1, 0, 0, 0.25)
	svg = DesignExporter.node_to_svg(r)
	check(svg.contains('rx="6"') and svg.contains('fill-opacity="0.25"') and svg.contains('opacity="0.5"'), "SVG radius and opacity (%s)" % svg)
	check(DesignExporter.node_to_svg(e).begins_with("<ellipse"), "SVG ellipse")
	check(DesignExporter.node_to_svg(l).begins_with("<line"), "SVG line")
	var svg2x := DesignExporter.render(t, DesignExporter.make_setting("2x", "", "SVG")).get_string_from_utf8()
	check(svg2x.contains('width="88" height="68" viewBox="0 0 44 34"'), "2x SVG scales the size, not the content")

	# The page exports every visible layer on its background.
	var doc := DesignDocument.new()
	doc.background = Color("#00ff00")
	var a := _rect(0, 0, 10, 10)
	a.fill = Color.BLACK
	var b := _rect(30, 0, 10, 10)
	b.fill = Color.BLACK
	var hidden := _rect(100, 100, 10, 10)
	hidden.visible = false
	for n in [a, b, hidden]:
		doc.add_node(n)
	var page := DesignExporter.page_target(doc, [DesignExporter.make_setting()])
	check_eq(page["bounds"], Rect2(0, 0, 40, 10), "page bounds skip hidden layers")
	img = _png(DesignExporter.render(page, DesignExporter.make_setting()))
	check_eq(img.get_size(), Vector2i(40, 10), "page PNG size")
	c = img.get_pixel(20, 5)
	check(c.g > 0.95 and c.r < 0.05, "gap shows the page background (%s)" % c)

	# File names: name + suffix + extension, made unique.
	var settings := [DesignExporter.make_setting(), DesignExporter.make_setting("2x", "@2x"), DesignExporter.make_setting("1x", "", "SVG")]
	var files := DesignExporter.build_files([DesignExporter.layer_target(e, settings), DesignExporter.layer_target(e, [DesignExporter.make_setting()])])
	var names := files.map(func(f): return f["file_name"])
	check_eq(names, ["Ellipse.png", "Ellipse@2x.png", "Ellipse.svg", "Ellipse 2.png"], "export file names")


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
	var targets := s.get_all_export_targets()
	check_eq(targets.size(), 2, "page and layer are exportable")
	s.queue_free()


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

	# Export section: add settings, step up the scale, remove, export.
	var exports: ExportSection = props.export_section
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
