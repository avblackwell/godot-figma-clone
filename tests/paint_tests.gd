extends RefCounted
## Tests for fill and stroke stacks, gradients, stroke position and blend
## modes. Run from tests/run_tests.gd, which owns check() and the scene tree.

var t: SceneTree


func _init(runner: SceneTree) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func near(a: Color, b: Color, what: String, tol := 0.02) -> void:
	var ok := absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol and absf(a.a - b.a) <= tol
	check(ok, "%s (got %s, expected %s)" % [what, a, b])


func run() -> void:
	t._test("paint model and old files", _test_model)
	t._test("gradient sampling", _test_sampling)
	t._test("stroke position geometry", _test_stroke_band)
	t._test("blend mode surfaces", _test_plan)
	t._test("paint stack undo", _test_undo)
	t._test("paint export", _test_export)
	await _test_ui()


func _rect() -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_RECT)
	n.position = Vector2(0, 0)
	n.size = Vector2(100, 50)
	return n


func _test_model() -> void:
	var n := _rect()
	check_eq(n.fills.size(), 1, "new shapes have one fill")
	check_eq(n.fills[0]["type"], Paint.SOLID, "the default fill is solid")
	check_eq(n.stroke_align, Paint.STROKE_INSIDE, "new shapes stroke inside")
	check_eq(DesignNode.create(DesignNode.TYPE_LINE).stroke_align, Paint.STROKE_CENTER, "lines stroke on centre")
	check_eq(DesignNode.create(DesignNode.TYPE_LINE).fills, [], "lines have no fill")

	# A layer saved before paint stacks existed.
	var old := {"type": "rect", "x": 0, "y": 0, "width": 10, "height": 10, "fill": "ff000080", "stroke": "00000000", "stroke_width": 2}
	var loaded := DesignNode.from_dict(old)
	check_eq(loaded.fills.size(), 1, "old fill becomes one paint")
	check_eq(loaded.fills[0]["color"], "ff0000", "old fill colour kept")
	check(absf(float(loaded.fills[0]["opacity"]) - 0.5) < 0.01, "old fill alpha becomes paint opacity")
	check_eq(loaded.strokes, [], "a transparent old stroke means no stroke")
	check_eq(loaded.stroke_align, Paint.STROKE_CENTER, "old files keep centred strokes")
	check_eq(loaded.blend_mode, Paint.BLEND_NORMAL, "old files blend normally")

	# Shorthands.
	n.fill = Color(0, 0, 1, 1)
	check_eq(n.fills.size(), 1, "setting fill keeps one paint")
	check_eq(n.fill, Color(0, 0, 1, 1), "fill reads back")
	n.fill = Color(0, 0, 0, 0)
	check_eq(n.fills, [], "a transparent fill clears the stack")
	n.fills = [Paint.solid(Color.RED), Paint.solid(Color.GREEN, 0.5)]
	check_eq(n.fill, Color(0, 1, 0, 0.5), "fill reads the top paint")
	n.fills[1]["visible"] = false
	check_eq(n.fill, Color(1, 0, 0, 1), "hidden paints are skipped")

	# Round trip.
	var g := Paint.gradient(Paint.RADIAL, Color("#336699"))
	g["blend"] = "multiply"
	n.fills = [Paint.solid(Color.WHITE), g]
	n.strokes = [Paint.gradient(Paint.ANGULAR, Color.BLACK)]
	n.stroke_align = Paint.STROKE_OUTSIDE
	n.blend_mode = "screen"
	var json: Dictionary = JSON.parse_string(JSON.stringify(n.to_dict()))
	var back := DesignNode.from_dict(json)
	check_eq(back.fills, n.fills, "fills survive JSON")
	check_eq(back.strokes, n.strokes, "strokes survive JSON")
	check_eq(back.stroke_align, Paint.STROKE_OUTSIDE, "stroke position survives JSON")
	check_eq(back.blend_mode, "screen", "layer blend survives JSON")

	# Bad data is cleaned, not fatal.
	var bad := Paint.normalize_list([{"type": "plaid"}, "x", {"type": "linear", "stops": [{"position": 2, "color": "zz"}]}, {"blend": "nope"}])
	check_eq(bad.size(), 2, "unknown paint types are dropped")
	check_eq(bad[0]["stops"].size(), 2, "a one-stop gradient gets a second stop")
	check_eq(float(bad[0]["stops"][1]["position"]), 1.0, "stop positions are clamped")
	check_eq(bad[1]["blend"], Paint.BLEND_NORMAL, "unknown blend modes become normal")
	check_eq(Paint.normalize_blend("pass_through", false), Paint.BLEND_NORMAL, "paints cannot pass through")

	# Converting between types.
	var solid := Paint.solid(Color("#ff8800"), 0.6)
	var lin := Paint.convert_to(solid, Paint.LINEAR)
	check_eq(lin["stops"][0]["color"], "ff8800", "solid colour becomes the first stop")
	check_eq(float(lin["opacity"]), 0.6, "opacity carries over to the gradient")
	var rad := Paint.convert_to(lin, Paint.RADIAL)
	check_eq(rad["stops"], lin["stops"], "changing gradient kind keeps the stops")
	check_eq(Paint.convert_to(rad, Paint.SOLID)["color"], "ff8800", "back to solid takes the first stop")

	# Document files.
	var doc := DesignDocument.new()
	doc.add_node(n)
	var path := "user://paint_test.gdesign"
	check_eq(doc.save_to_file(path), OK, "document with gradients saves")
	var doc2 := DesignDocument.new()
	check_eq(doc2.load_from_file(path), OK, "and loads")
	check_eq(doc2.nodes[0].fills, n.fills, "fills come back from the file")


func _test_sampling() -> void:
	var lin := Paint.gradient(Paint.LINEAR, Color.RED)
	lin["stops"] = [{"position": 0.0, "color": "ff0000", "opacity": 1.0}, {"position": 1.0, "color": "0000ff", "opacity": 1.0}]
	lin["handles"] = [[0.0, 0.5], [1.0, 0.5], [0.0, 1.0]]
	near(Paint.sample(lin, Vector2(0, 0.3)), Color.RED, "linear start")
	near(Paint.sample(lin, Vector2(1, 0.9)), Color.BLUE, "linear end")
	near(Paint.sample(lin, Vector2(0.5, 0.1)), Color(0.5, 0, 0.5), "linear middle")
	near(Paint.sample(lin, Vector2(-1, 0.5)), Color.RED, "linear pads before the start")

	var rad := lin.duplicate(true)
	rad["type"] = Paint.RADIAL
	rad["handles"] = [[0.5, 0.5], [1.0, 0.5], [0.5, 1.0]]
	near(Paint.sample(rad, Vector2(0.5, 0.5)), Color.RED, "radial centre")
	near(Paint.sample(rad, Vector2(0.5, 1.0)), Color.BLUE, "radial edge on the second axis")
	near(Paint.sample(rad, Vector2(0.75, 0.5)), Color(0.5, 0, 0.5), "radial halfway")

	var dia := rad.duplicate(true)
	dia["type"] = Paint.DIAMOND
	near(Paint.sample(dia, Vector2(0.75, 0.75)), Color.BLUE, "diamond reaches the end on the diagonal at half the axes")

	var ang := rad.duplicate(true)
	ang["type"] = Paint.ANGULAR
	near(Paint.sample(ang, Vector2(0.75, 0.5001)), Color.RED, "angular starts along the main axis")
	near(Paint.sample(ang, Vector2(0.25, 0.5)), Color(0.5, 0, 0.5), "angular is halfway opposite the start")

	# The texture coordinates used for drawing agree with sampling.
	check_eq(PaintRenderer.texture_uv(Paint.RADIAL, Vector2(1, 0)), Vector2(1, 0.5), "radial edge is the texture edge")
	check_eq(PaintRenderer.texture_uv(Paint.DIAMOND, Vector2(0.5, 0.5)), Vector2(1, 0.5), "diamond diagonal is the texture edge")

	var p := {"stops": lin["stops"].duplicate(true)}
	var i := Paint.add_stop(p, 0.5)
	check_eq(i, 1, "an added stop lands between the others")
	check_eq(p["stops"][1]["color"], Color(0.5, 0, 0.5).to_html(false), "an added stop takes the colour there")


func _test_stroke_band() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 50), Vector2(0, 50)])
	var inside := PaintRenderer.stroke_band(pts, true, Paint.STROKE_INSIDE, 10)
	check_eq(inside["outer"], pts, "inside strokes start at the outline")
	check(inside["inner"][0].distance_to(Vector2(10, 10)) < 0.01, "inside strokes reach in by the weight")
	var outside := PaintRenderer.stroke_band(pts, true, Paint.STROKE_OUTSIDE, 10)
	check(outside["outer"][2].distance_to(Vector2(110, 60)) < 0.01, "outside strokes reach out by the weight")
	check_eq(outside["inner"], pts, "outside strokes end at the outline")
	var reversed := pts.duplicate()
	reversed.reverse()
	var rev := PaintRenderer.stroke_band(reversed, true, Paint.STROKE_OUTSIDE, 10)
	check(rev["outer"][0].distance_to(Vector2(-10, 60)) < 0.01, "winding does not flip the outside")
	var center := PaintRenderer.stroke_band(pts, true, Paint.STROKE_CENTER, 10)
	check(center["outer"][0].distance_to(Vector2(-5, -5)) < 0.01 and center["inner"][0].distance_to(Vector2(5, 5)) < 0.01, "centre strokes straddle the outline")
	var line := PaintRenderer.stroke_band(PackedVector2Array([Vector2(0, 0), Vector2(10, 0)]), false, Paint.STROKE_INSIDE, 4)
	check_eq(absf(line["outer"][0].y - line["inner"][0].y), 4.0, "open paths always stroke on centre")


func _plan(nodes: Array, outline := false) -> Array:
	var doc := DesignDocument.new()
	for n in nodes:
		doc.add_node(n)
	return CanvasContent.plan(CanvasContent.collect(doc, outline))


func _test_plan() -> void:
	var a := _rect()
	var b := _rect()
	var c := _rect()
	check_eq(_plan([a, b, c]).size(), 1, "normal layers share one surface")
	b.blend_mode = "multiply"
	var plan := _plan([a, b, c])
	check_eq(plan.size(), 3, "a blended layer gets its own surface")
	check_eq(plan[1]["blend"], "multiply", "with its blend mode")
	check_eq(plan[2]["items"][0]["node"], c, "layers above go back to normal")
	b.blend_mode = Paint.BLEND_NORMAL
	var top := Paint.solid(Color.RED)
	top["blend"] = "screen"
	b.fills = [Paint.solid(Color.WHITE), top]
	plan = _plan([a, b, c])
	check_eq(plan.size(), 3, "a blended fill splits only that fill out")
	check_eq([plan[0]["items"][1]["node"], plan[0]["items"][1]["index"]], [b, 0], "the layer's normal fill stays on the shared surface")
	check_eq([plan[1]["items"][0]["node"], plan[1]["items"][0]["index"]], [b, 1], "the blended fill gets the next surface")
	check_eq(_plan([a, b, c], true).size(), 1, "outline mode never blends")

	# Frames: children inherit a frame's blend mode, Pass through does not.
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.size = Vector2(100, 100)
	check_eq(frame.blend_mode, Paint.BLEND_PASS_THROUGH, "frames pass through by default")
	var child := _rect()
	child.parent_id = frame.id
	check_eq(_plan([frame, child]).size(), 1, "a pass-through frame adds no surfaces")
	frame.blend_mode = "darken"
	var ops := CanvasContent.collect(_doc([frame, child]))
	check(ops.all(func(op): return op["blend"] == "darken"), "a blended frame blends its children")
	check(ops.any(func(op): return op["node"] == child and not op["clip"].is_empty()), "frame children are clipped")

	check(CanvasContent.blend_material("multiply") != null, "blend shader material builds")
	check(CanvasContent.blend_material("normal") == null, "normal needs no shader")


func _doc(nodes: Array) -> DesignDocument:
	var doc := DesignDocument.new()
	for n in nodes:
		doc.add_node(n)
	return doc


func _test_undo() -> void:
	var s := AppState.new()
	t.root.add_child(s)
	var n := _rect()
	s.add_new_nodes([n], "Add")
	n = s.document.get_node_by_id(n.id)
	var add := func(stack: Array) -> Array:
		stack.append(Paint.solid(Color.BLUE))
		return stack
	s.edit_paints("fills", add, "Add fill")
	check_eq(n.fills.size(), 2, "edit_paints adds a fill")
	s.undo_redo.undo()
	check_eq(n.fills.size(), 1, "and undoes it")
	s.undo_redo.redo()
	check_eq(n.fills.size(), 2, "and redoes it")
	var shade := func(alpha: float) -> Callable:
		return func(stack: Array) -> Array:
			stack[1]["opacity"] = alpha
			return stack
	s.edit_paints("fills", shade.call(0.5), "Edit fill", false)
	s.edit_paints("fills", shade.call(0.3), "Edit fill", true)
	s.edit_paints("fills", shade.call(0.2), "Edit fill", true)
	check_eq(float(n.fills[1]["opacity"]), 0.2, "merged edits apply")
	s.undo_redo.undo()
	check_eq(float(n.fills[1]["opacity"]), 1.0, "merged edits undo in one step")
	s.set_props([n.id], {"fill": Color.RED.to_html(true)}, "Set fill")
	check_eq(n.fills.size(), 1, "a single-colour fill replaces the stack")
	s.undo_redo.undo()
	check_eq(n.fills.size(), 2, "and undoes back to the stack")
	s.queue_free()


# --- UI ---------------------------------------------------------------------

func _test_ui() -> void:
	t._current = "paint UI"
	print("• paint UI")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var state: AppState = main.state
	var canvas: CanvasView = main.canvas
	var props: PropertiesPanel = main.properties
	var n := _rect()
	n.size = Vector2(200, 100)
	state.add_new_nodes([n], "Add")
	n = state.document.get_node_by_id(n.id)
	await t.process_frame
	var fills: PaintSection = props._fill_section
	var strokes: PaintSection = props._stroke_section
	check_eq(fills._row_controls.size(), 1, "one fill row")

	fills.add_paint()
	await t.process_frame
	check_eq(n.fills.size(), 2, "+ adds a fill")
	check_eq(fills._row_controls.size(), 2, "and a row")
	check_eq(fills._row_controls[0].index, 1, "the top row is the top paint")
	fills.toggle_visible(1)
	check(not Paint.is_visible(n.fills[1]), "the eye hides a fill")
	fills.move_paint(1, 0)
	check(not Paint.is_visible(n.fills[0]), "reordering moves the paint")
	fills.remove_paint(0)
	check_eq(n.fills.size(), 1, "- removes a fill")

	strokes.add_paint()
	await t.process_frame
	check_eq(n.strokes.size(), 1, "+ adds a stroke")
	check(strokes._options.visible, "stroke position and weight show")
	strokes._align.item_selected.emit(2)
	check_eq(n.stroke_align, Paint.STROKE_OUTSIDE, "stroke position menu")
	strokes._weight.text = "6"
	strokes._weight._commit_text()
	check_eq(n.stroke_width, 6.0, "stroke weight field")

	# Paint picker: switch to a gradient and recolour a stop in one session.
	var version := state.undo_redo.get_version()
	fills.picker_requested.emit(fills, 0, fills.anchor_for(0))
	await t.process_frame
	var picker: PaintPicker = props._picker
	check(picker.visible, "the swatch opens the picker")
	check_eq(state.paint_focus.get("key"), "fills", "the picker focuses the fill")
	picker._change_type(Paint.RADIAL)
	check_eq(n.fills[0]["type"], Paint.RADIAL, "picker turns the fill into a gradient")
	picker._on_picker_color(Color.GREEN)
	check_eq(n.fills[0]["stops"][0]["color"], "00ff00", "picker colours the selected stop")
	await t.process_frame
	check_eq(state.undo_redo.get_version(), version + 1, "one picker session is one undo step")

	# Gradient handles on the canvas.
	await t.process_frame
	var handles: GradientHandles = canvas._gradient
	check(not handles.target().is_empty(), "the open gradient has canvas handles")
	var u2w := Paint.unit_to_world(n)
	var end_screen := canvas.world_to_screen(u2w * Paint.get_handles(n.fills[0])[1])
	var to := end_screen + Vector2(30, 0)
	t._drag(canvas, end_screen, to)
	var moved := canvas.world_to_screen(u2w * Paint.get_handles(n.fills[0])[1])
	check(moved.distance_to(to) < 0.5, "dragging the end handle moves it (%s vs %s)" % [moved, to])
	check_eq(n.get_bounds(), Rect2(0, 0, 200, 100), "dragging a handle does not move the layer")
	var h := Paint.get_handles(n.fills[0])
	var mid := canvas.world_to_screen(u2w * h[0].lerp(h[1], 0.5))
	t._mouse(canvas, mid, true)
	t._mouse(canvas, mid, false)
	check_eq(n.fills[0]["stops"].size(), 3, "clicking the gradient line adds a stop")
	check_eq(state.paint_focus.get("stop"), 1, "and selects it")
	var del := InputEventKey.new()
	del.keycode = KEY_DELETE
	del.pressed = true
	canvas._gui_input(del)
	check_eq(n.fills[0]["stops"].size(), 2, "Delete removes the selected stop")
	check_eq(state.document.get_node_count(), 1, "but not the layer")

	# Layer blend mode menu.
	props._open_blend_menu()
	props._preview_blend("multiply")
	check_eq(n.blend_mode, "multiply", "hovering a blend mode previews it")
	props._end_blend_preview()
	check_eq(n.blend_mode, Paint.BLEND_NORMAL, "closing the menu reverts the preview")
	props._open_blend_menu()
	props._choose_blend("overlay")
	check_eq(n.blend_mode, "overlay", "choosing a blend mode sets it")
	await t.process_frame
	canvas.queue_redraw()
	await t.process_frame
	check(canvas._content.get_surface_count() >= 2, "the canvas splits out the blended layer")

	state.clear_selection()
	await t.process_frame
	check(not picker.visible, "clearing the selection closes the picker")

	# Text with characters of their own colour: one row for the colours.
	var txt := DesignNode.create(DesignNode.TYPE_TEXT)
	txt.apply_dict({"text": "Hello world", "fill": "000000ff"})
	txt.apply_dict(txt.range_style_props(0, 5, {"fill": "ff0000ff"}))
	state.add_new_nodes([txt], "Add")
	txt = state.document.get_node_by_id(txt.id)
	await t.process_frame
	check_eq(fills._row_controls.size(), 1, "text colours have one row")
	check_eq(fills._row_controls[0].hex.text, "Mixed", "differing character colours show Mixed")
	fills.set_opacity(0, 50.0, false)
	check_eq(txt.text_style_values("fill"), ["ff000080", "00000080"], "opacity keeps each range's colour")
	fills.set_color(0, Color.BLUE)
	check_eq(txt.text_style_values("fill"), ["0000ff80"], "a colour applies to every character")
	state.undo_redo.undo()
	check_eq(txt.text_style_values("fill").size(), 2, "one undo step brings the ranges back")
	fills.char_colors = []
	fills.add_paint()
	check_eq(txt.text_style_values("fill").size(), 1, "new layer fills replace character colours")
	main.queue_free()
	await t.process_frame


func _png(nodes: Array, node: DesignNode = null) -> Image:
	var doc := DesignDocument.new()
	for n in nodes:
		doc.add_node(n)
	var target := DesignExporter.layer_target(doc, node, []) if node else DesignExporter.page_target(doc, [])
	return DesignExporter.render_image(target, 1.0)


func _svg(node: DesignNode) -> String:
	var doc := DesignDocument.new()
	doc.add_node(node)
	return DesignExporter.to_svg(DesignExporter.layer_target(doc, node, []))


func _test_export() -> void:
	var red := Color(1, 0, 0)
	var blue := Color(0, 0, 1)
	# Linear gradient from the left edge (red) to the right edge (blue).
	var n := _rect()
	var lin := Paint.gradient(Paint.LINEAR, red)
	lin["stops"] = [{"position": 0.0, "color": "ff0000", "opacity": 1.0}, {"position": 1.0, "color": "0000ff", "opacity": 1.0}]
	lin["handles"] = [[0.0, 0.5], [1.0, 0.5], [0.0, 1.0]]
	n.fills = [lin]
	var img := _png([n], n)
	near(img.get_pixel(1, 25), red, "linear gradient starts at its first handle", 0.06)
	near(img.get_pixel(98, 25), blue, "and ends at its second", 0.06)
	near(img.get_pixel(50, 25), Color(0.5, 0, 0.5), "halfway is in between", 0.08)
	check(_svg(n).contains("<linearGradient"), "SVG has a linear gradient")

	# Radial: the centre is the first stop.
	var rad := lin.duplicate(true)
	rad["type"] = Paint.RADIAL
	rad["handles"] = Paint.default_handles(Paint.RADIAL)
	n.fills = [rad]
	img = _png([n], n)
	near(img.get_pixel(50, 25), red, "radial centre", 0.06)
	near(img.get_pixel(50, 49), blue, "radial edge", 0.1)
	check(_svg(n).contains("<radialGradient"), "SVG has a radial gradient")

	# Angular and diamond become images in a pattern.
	var ang := lin.duplicate(true)
	ang["type"] = Paint.ANGULAR
	ang["handles"] = Paint.default_handles(Paint.ANGULAR)
	n.fills = [ang]
	img = _png([n], n)
	near(img.get_pixel(51, 48), red, "angular starts along its main axis", 0.1)
	near(img.get_pixel(50, 1), Color(0.5, 0, 0.5), "half way round", 0.1)
	near(img.get_pixel(98, 25), Color(0.75, 0, 0.25), "a quarter turn", 0.1)
	check(_svg(n).contains("<pattern"), "angular gradient is a pattern")
	var dia := ang.duplicate(true)
	dia["type"] = Paint.DIAMOND
	n.fills = [dia]
	img = _png([n], n)
	near(img.get_pixel(50, 25), red, "diamond centre", 0.06)
	near(img.get_pixel(1, 1), blue, "diamond corner", 0.06)

	# Stacked fills and fill blend modes.
	n.fills = [Paint.solid(red), Paint.solid(blue, 0.5)]
	img = _png([n], n)
	near(img.get_pixel(50, 25), Color(0.5, 0, 0.5), "fills stack bottom to top", 0.06)
	var green := Paint.solid(Color(0, 1, 0))
	green["blend"] = "multiply"
	n.fills = [Paint.solid(Color(1, 1, 0)), green]
	img = _png([n], n)
	near(img.get_pixel(50, 25), Color(0, 1, 0), "a fill's blend mode", 0.06)
	check(_svg(n).contains("mix-blend-mode:multiply"), "SVG names the blend mode")
	green["opacity"] = 0.5
	n.fills = [Paint.solid(Color(1, 1, 0)), green]
	near(_png([n], n).get_pixel(50, 25), Color(0.5, 1, 0), "a blended fill keeps its opacity", 0.06)

	# Stroke position.
	n.fills = [Paint.solid(red)]
	n.strokes = [Paint.solid(blue)]
	n.stroke_width = 4
	n.stroke_align = Paint.STROKE_INSIDE
	img = _png([n], n)
	check_eq(img.get_size(), Vector2i(100, 50), "inside stroke keeps the size")
	near(img.get_pixel(2, 25), blue, "inside stroke is inside the edge")
	near(img.get_pixel(6, 25), red, "with the fill within")
	n.stroke_align = Paint.STROKE_OUTSIDE
	img = _png([n], n)
	check_eq(img.get_size(), Vector2i(108, 58), "outside stroke grows the image")
	near(img.get_pixel(2, 29), blue, "outside stroke is outside the edge")
	near(img.get_pixel(5, 29), red, "the fill keeps its edge")
	n.stroke_align = Paint.STROKE_CENTER
	n.strokes = [lin.duplicate(true)]
	img = _png([n], n)
	near(img.get_pixel(1, 27), red, "a gradient stroke", 0.08)
	near(img.get_pixel(100, 27), blue, "follows the layer's handles", 0.08)

	# Layer blend modes act on the layers below.
	var base := _rect()
	base.fills = [Paint.solid(red)]
	var top := _rect()
	top.fills = [Paint.solid(blue)]
	top.blend_mode = "screen"
	img = _png([base, top])
	near(img.get_pixel(50, 25), Color(1, 0, 1), "a layer's blend mode")

	# Lines draw each stroke paint.
	var line := DesignNode.create(DesignNode.TYPE_LINE)
	line.position = Vector2(0, 10)
	line.size = Vector2(100, 0)
	line.stroke_width = 6
	var ls := lin.duplicate(true)
	line.strokes = [ls]
	img = _png([line], line)
	near(img.get_pixel(2, img.get_height() / 2), red, "line gradient start", 0.08)
	near(img.get_pixel(97, img.get_height() / 2), blue, "line gradient end", 0.08)
	var doc := DesignDocument.new()
	var filled := _rect()
	filled.fills = [lin.duplicate(true)]
	doc.add_node(filled)
	doc.add_node(line)
	var svg := DesignExporter.to_svg(DesignExporter.page_target(doc, []))
	check(svg.contains('id="grad1"') and svg.contains('id="grad2"') and svg.count('id="grad1"') == 1, "gradient ids are unique in a file")
