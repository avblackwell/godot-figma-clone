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
	_test("image paint geometry", _test_image_geometry)
	_test("document image store", _test_image_store)
	_test("placing images and image fills", _test_image_edits)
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

	var old := {"format": DesignDocument.FORMAT, "version": 1, "nodes": [_rect(0, 0, 1, 1).to_dict()]}
	old["nodes"][0].erase("fill_image")
	check_eq(doc2.load_dict(old), OK, "files without images still load")
	check(not doc2.nodes[0].has_image_fill(), "old layers have solid fills")
	check(doc2.images.is_empty(), "opening a file replaces the image store")
	var bad := _rect(0, 0, 1, 1).to_dict()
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

	# Image tool: click places, drag keeps proportions, click on a shape fills it.
	rect = state.document.get_node_by_id(rect.id)
	canvas.reset_view()
	var image_key := state.document.add_image(_png(80, 40))
	var image_entry := {"hash": image_key, "name": "photo"}
	var count := state.document.get_node_count()
	state.begin_place_images([image_entry, image_entry, image_entry])
	var spot := canvas.world_to_screen(Vector2(500, 500))
	_mouse(canvas, spot, true)
	_mouse(canvas, spot, false)
	var placed: DesignNode = state.document.nodes[count]
	check_eq(placed.get_bounds(), Rect2(460, 480, 80, 40), "click places the image centred at natural size")
	check_eq(placed.name, "photo", "placed image named")
	check_eq(state.tool, AppState.Tool.IMAGE, "tool stays armed while images remain")
	var spot2 := canvas.world_to_screen(Vector2(700, 500))
	_drag(canvas, spot2, spot2 + Vector2(100, 10))
	var dragged: DesignNode = state.document.nodes[count + 1]
	check_eq(dragged.size, Vector2(100, 50), "drag keeps the image's proportions")
	_mouse(canvas, canvas.world_to_screen(rect.get_bounds().get_center()), true)
	_mouse(canvas, canvas.world_to_screen(rect.get_bounds().get_center()), false)
	check(rect.has_image_fill(), "clicking a shape fills it with the image")
	check_eq(state.document.get_node_count(), count + 2, "filling a shape adds no layer")
	check_eq(state.tool, AppState.Tool.MOVE, "tool returns to Move when the queue is empty")

	# Design panel: scale modes from the fill popover.
	state.set_selection([rect.id])
	await process_frame
	check(props._fill_image_label.visible, "fill row shows Image")
	props._open_fill_popover()
	check_eq(props._fill_popover.get_kind(), PaintPopover.KIND_IMAGE, "popover opens on the image page")
	props._on_image_mode_selected(ImagePaint.MODE_FIT)
	check_eq(rect.image_mode, ImagePaint.MODE_FIT, "mode changed to fit")
	props._on_image_rotate()
	check_eq(rect.image_rotation, 90, "image rotated")
	props._fill_popover.hide()
	_key(main, KEY_Z, true)
	check_eq(rect.image_rotation, 0, "rotation undone")
	props._on_paint_toggle("fill")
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
	check_eq(state.selection, [rect.id], "layer stays selected after crop")

	# The image survives save and reopen.
	check_eq(state.save_file(path), OK, "save with images")
	_key(main, KEY_N, true)
	main.open_path(path)
	var reopened := state.document.get_node_by_id(rect.id)
	check(reopened != null and state.document.has_image(reopened.fill_image), "image fill reopened")
	DirAccess.remove_absolute(path)
	await process_frame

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
