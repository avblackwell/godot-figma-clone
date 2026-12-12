extends RefCounted
## Tests for Dev Mode: the inspect data and CSS (DevInspect), and the
## read-only inspect view in the editor. Run from run_tests.gd, which passes
## itself in for check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _has(text: String, part: String, what: String) -> void:
	check(text.contains(part), "%s: %s in\n%s" % [what, part, text])


func _lacks(text: String, part: String, what: String) -> void:
	check(not text.contains(part), "%s: no %s in\n%s" % [what, part, text])


func _state() -> AppState:
	var s := AppState.new()
	t.root.add_child(s)
	return s


func _node(type: String, x: float, y: float, w: float, h: float, name: String, parent := "") -> DesignNode:
	var n := DesignNode.create(type)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.name = name
	n.parent_id = parent
	return n


func run() -> void:
	_test_values()
	_test_layout_css()
	_test_paint_css()
	_test_text_css()
	_test_tokens()


func _test_values() -> void:
	check_eq(DevInspect.num(12.0), "12", "whole numbers")
	check_eq(DevInspect.num(0.125), "0.13", "two decimals")
	check_eq(DevInspect.num(1.50), "1.5", "no trailing zeros")
	check_eq(DevInspect.length(24, DevInspect.UNIT_REM), "1.5rem", "rem at 16px")
	check_eq(DevInspect.color_css(Color("#ff0000")), "#FF0000", "opaque colours as hex")
	check_eq(DevInspect.color_css(Color(0, 0, 0, 0.25)), "rgba(0, 0, 0, 0.25)", "see-through colours as rgba")
	check_eq(DevInspect.format_color(Color("#336699"), DevInspect.COLOR_RGB), "rgb(51, 102, 153)", "rgb format")
	check_eq(DevInspect.format_color(Color("#ff0000"), DevInspect.COLOR_HSL), "hsl(0, 100%, 50%)", "hsl format")
	check_eq(DevInspect.format_color(Color(1, 1, 1, 0.5)), "#FFFFFF · 50%", "hex with opacity")
	check_eq(DevInspect.css_name("Brand/Primary blue"), "brand-primary-blue", "css variable names")


func _test_layout_css() -> void:
	var s := _state()
	var page_frame := _node(DesignNode.TYPE_FRAME, 100, 100, 400, 300, "Card")
	var row := _node(DesignNode.TYPE_FRAME, 120, 140, 200, 60, "Row", page_frame.id)
	row.layout_mode = DesignNode.LAYOUT_HORIZONTAL
	row.padding_left = 16
	row.padding_right = 16
	row.padding_top = 8
	row.padding_bottom = 8
	row.layout_gap = 10
	row.layout_align_y = DesignNode.LAYOUT_CENTER
	var a := _node(DesignNode.TYPE_RECT, 0, 0, 40, 40, "A", row.id)
	var b := _node(DesignNode.TYPE_ELLIPSE, 0, 0, 30, 30, "B", row.id)
	var loose := _node(DesignNode.TYPE_RECT, 130, 250, 50, 20, "Loose", page_frame.id)
	loose.rotation = 45
	loose.opacity = 0.5
	s.add_new_nodes([page_frame, row, a, b, loose], "Add")
	var doc := s.document
	a = doc.get_node_by_id(a.id)
	b = doc.get_node_by_id(b.id)

	var top_css := DevInspect.css(doc, page_frame)
	_has(top_css, "/* Card */", "comment with the name")
	_has(top_css, "position: relative;", "top-level frames are relative")
	_lacks(top_css, "left:", "top-level frames have no offset")
	_has(top_css, "background: #FFFFFF;", "frame fill")

	var row_css := DevInspect.css(doc, row)
	_has(row_css, "position: absolute;", "child of a plain frame")
	_has(row_css, "left: 20px;", "left from the frame")
	_has(row_css, "top: 40px;", "top from the frame")
	_has(row_css, "display: flex;", "auto layout")
	_has(row_css, "flex-direction: row;", "horizontal")
	_has(row_css, "padding: 8px 16px;", "padding shorthand")
	_has(row_css, "gap: 10px;", "gap")
	_has(row_css, "align-items: center;", "cross axis alignment")
	_has(row_css, "justify-content: flex-start;", "main axis alignment")

	var a_css := DevInspect.css(doc, a)
	_lacks(a_css, "position:", "flow children are not positioned")
	_has(a_css, "flex: none;", "flow child")
	_has(a_css, "order: 0;", "first in the flow")
	_has(DevInspect.css(doc, b), "order: 1;", "second in the flow")
	_has(DevInspect.css(doc, b), "border-radius: 50%;", "ellipse")
	check_eq(DevInspect.relative_rect(doc, b).position, Vector2(16 + 40 + 10, 8 + 7), "flow position from the frame")

	var loose_css := DevInspect.css(doc, loose)
	_has(loose_css, "transform: rotate(-45deg);", "rotation turns the other way in CSS")
	_has(loose_css, "opacity: 0.5;", "opacity")
	_has(DevInspect.css(doc, row, {"unit": DevInspect.UNIT_REM}), "width: 12.5rem;", "rem lengths")

	var model := DevInspect.box_model(doc, row)
	check_eq(model["padding"], [8.0, 16.0, 8.0, 16.0], "box model padding top, right, bottom, left")
	check_eq(model["gap"], 10.0, "box model gap")
	check_eq([model["left"], model["top"], model["width"], model["height"]], [20.0, 40.0, 200.0, 60.0], "box model offset and size")
	row.layout_gap_auto = true
	_has(DevInspect.css(doc, row), "justify-content: space-between;", "auto gap")
	check_eq(DevInspect.box_model(doc, row)["gap"], -1.0, "auto gap in the box model")
	s.queue_free()


func _test_paint_css() -> void:
	var s := _state()
	var r := _node(DesignNode.TYPE_RECT, 0, 0, 100, 50, "Box")
	r.corner_radius = 6
	r.fills = [Paint.solid(Color("#00ff00")), Paint.gradient(Paint.LINEAR, Color("#000000"))]
	r.strokes = [Paint.solid(Color("#0000ff"))]
	r.stroke_width = 2
	r.effects = [DesignEffect.create(DesignEffect.DROP_SHADOW), DesignEffect.create(DesignEffect.LAYER_BLUR)]
	s.add_new_nodes([r], "Add")
	var css := DevInspect.css(s.document, r)
	_has(css, "background: linear-gradient(180deg, #000000 0%, rgba(0, 0, 0, 0) 100%), #00FF00;", "fills listed top first, colour last")
	_has(css, "border: 2px solid #0000FF;", "inside stroke as a border")
	_has(css, "box-sizing: border-box;", "inside stroke keeps the size")
	_has(css, "border-radius: 6px;", "corner radius")
	_has(css, "box-shadow: 0px 4px 4px 0px rgba(0, 0, 0, 0.25);", "drop shadow")
	_has(css, "filter: blur(2px);", "layer blur is half the blur value")
	r.stroke_align = Paint.STROKE_OUTSIDE
	_has(DevInspect.css(s.document, r), "outline: 2px solid #0000FF;", "outside stroke as an outline")

	var colors := DevInspect.colors(s.document, r)
	check_eq(colors.size(), 3, "two fills and a stroke")
	check_eq(colors[0]["label"], "Linear gradient", "top fill first")
	check_eq(colors[0]["stops"].size(), 2, "gradient stops listed")
	check_eq(colors[1]["label"], "#00FF00", "solid fill")
	check_eq(colors[2]["role"], "Stroke", "stroke listed")

	var g := _node(DesignNode.TYPE_RECT, 0, 0, 100, 100, "Radial")
	g.fills = [Paint.gradient(Paint.RADIAL, Color("#ff0000"))]
	s.add_new_nodes([g], "Add")
	_has(DevInspect.css(s.document, g), "radial-gradient(50px 50px at 50% 50%, #FF0000 0%, rgba(255, 0, 0, 0) 100%)", "radial gradient")
	s.queue_free()


func _test_text_css() -> void:
	var s := _state()
	var tx := DesignNode.create(DesignNode.TYPE_TEXT)
	tx.text = "Hello"
	tx.name = "Title"
	tx.font_size = 20
	tx.font_weight = 700
	tx.letter_spacing = 2
	tx.line_height = 150
	tx.line_height_unit = DesignNode.LINE_HEIGHT_PERCENT
	tx.text_case = TextStyles.CASE_UPPER
	tx.text_align = DesignNode.ALIGN_CENTER
	tx.fill = Color("#112233")
	s.add_new_nodes([tx], "Add")
	var css := DevInspect.css(s.document, tx)
	_has(css, "font-family: 'Inter';", "font family")
	_has(css, "font-weight: 700;", "weight")
	_has(css, "font-size: 20px;", "size")
	_has(css, "line-height: 30px;", "line height in px")
	_has(css, "letter-spacing: 0.02em;", "letter spacing in em")
	_has(css, "text-transform: uppercase;", "case")
	_has(css, "text-align: center;", "alignment")
	_has(css, "color: #112233;", "text colour")
	_lacks(css, "background:", "text has no background")
	var rows := DevInspect.typography(s.document, tx)
	check(rows.any(func(r): return r[0] == "Weight" and str(r[1]).begins_with("Bold")), "typography weight")
	check(rows.any(func(r): return r[0] == "Line height" and r[1] == "30px (150%)"), "typography line height")
	tx.line_height_unit = DesignNode.LINE_HEIGHT_AUTO
	check(DevInspect.line_height_px(tx) > 20.0, "auto line height is taller than the font size")
	s.queue_free()


func _test_tokens() -> void:
	var s := _state()
	var r := _node(DesignNode.TYPE_RECT, 0, 0, 80, 40, "Button")
	s.add_new_nodes([r], "Add")
	s.set_selection([r.id])
	var cid := s.create_collection("Tokens")
	var brand := s.create_variable(cid, DesignLibrary.TYPE_COLOR, "Brand/Primary", Color("#ff8800"))
	var radius := s.create_variable(cid, DesignLibrary.TYPE_NUMBER, "radius/md", 8)
	s.bind_paint_variable("fills", 0, brand)
	s.bind_variable("corner_radius", radius)
	r = s.document.get_node_by_id(r.id)
	var css := DevInspect.css(s.document, r)
	_has(css, "background: var(--brand-primary, #FF8800);", "bound fill keeps the variable")
	_has(css, "border-radius: var(--radius-md, 8px);", "bound radius keeps the variable")
	var vars := DevInspect.used_variables(s.document, r)
	check_eq(vars.size(), 2, "two variables used")
	check(vars.any(func(v): return v["name"] == "radius/md" and v["value"] == "8" and v["collection"] == "Tokens"), "number variable with its value")
	check(vars.any(func(v): return v["name"] == "Brand/Primary" and v["property"] == "Fill" and v["value"] == "#FF8800"), "colour variable with its value")
	var colors := DevInspect.colors(s.document, r)
	check_eq(colors[0]["variable"], "Brand/Primary", "colour names its variable")

	r.effects = [DesignEffect.create()]
	var sid := s.create_style("effect_style_id", "Elevation/1")
	r = s.document.get_node_by_id(r.id)
	var styles := DevInspect.used_styles(s.document, r)
	check(styles.any(func(st): return st["id"] == sid and st["name"] == "Elevation/1" and st["role"] == "Effect"), "effect style listed")
	s.queue_free()


# --- Editor -----------------------------------------------------------------

func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = main.state
	var canvas: CanvasView = main.canvas
	var frame := _node(DesignNode.TYPE_FRAME, 0, 0, 400, 300, "Screen")
	var bar := _node(DesignNode.TYPE_FRAME, 20, 20, 200, 60, "Bar", frame.id)
	bar.layout_mode = DesignNode.LAYOUT_HORIZONTAL
	bar.padding_left = 12
	bar.padding_right = 12
	bar.padding_top = 10
	bar.padding_bottom = 10
	bar.layout_gap = 8
	var icon := _node(DesignNode.TYPE_RECT, 0, 0, 40, 40, "Icon", bar.id)
	var dot := _node(DesignNode.TYPE_ELLIPSE, 0, 0, 40, 40, "Dot", bar.id)
	var card := _node(DesignNode.TYPE_RECT, 40, 150, 120, 80, "Card", frame.id)
	state.add_new_nodes([frame, bar, icon, dot, card], "Add")
	icon = state.document.get_node_by_id(icon.id)
	card = state.document.get_node_by_id(card.id)
	canvas.zoom_to_fit()
	await t.process_frame
	state.set_selection([card.id])
	state.set_props([card.id], {"name": "Card"}, "Rename")
	var before := JSON.stringify(state.document.to_dict())

	# Shift+D turns Dev Mode on.
	check(t._key(main, KEY_D, false, true), "Shift+D handled")
	await t.process_frame
	check(state.dev_mode, "Dev Mode on")
	check(ws.inspect.is_visible_in_tree(), "inspect panel shown")
	check(not ws.properties.is_visible_in_tree(), "design panel hidden")
	check(not ws._text_button.visible and not ws._frame_button.visible, "drawing tools hidden")
	check(ws._dev_toggle.on, "tool bar toggle on")
	check(canvas.dev_mode, "canvas in Dev Mode")

	# Nothing edits the file.
	t._key(main, KEY_R)
	check_eq(state.tool, AppState.Tool.MOVE, "R does not pick the rectangle tool")
	state.set_tool(AppState.Tool.TEXT)
	check_eq(state.tool, AppState.Tool.MOVE, "drawing tools refused")
	t._key(main, KEY_DELETE)
	t._key(main, KEY_G, true)
	t._key(main, KEY_D, true)
	t._key(main, KEY_Z, true)
	t._key(main, KEY_RIGHT)
	t._key(main, KEY_A, false, true)
	main.run_command("paste")
	ws.run_command("flatten")
	check(state.document.get_node_by_id(card.id) != null, "Delete does nothing")
	check_eq(state.document.get_node_by_id(card.id).name, "Card", "undo does nothing")

	# Clicking picks the innermost layer and dragging does not move it.
	var at := canvas.world_to_screen(Vector2(20 + 12 + 20, 20 + 10 + 20))
	t._mouse(canvas, at, true)
	t._move(canvas, at + Vector2(40, 40))
	t._move(canvas, at + Vector2(80, 80))
	t._mouse(canvas, at + Vector2(80, 80), false)
	check_eq(state.selection, [icon.id], "click selects the layer inside the auto layout frame")
	check_eq(icon.position, Vector2(32, 30), "dragging does not move it")
	var layer_row: LayerRow = ws.layers.get_row(icon.id)
	if layer_row:
		check(layer_row._get_drag_data(Vector2.ZERO) == null, "layers do not drag in Dev Mode")
	check_eq(JSON.stringify(state.document.to_dict()), before, "the document is unchanged")

	# The inspect panel.
	await t.process_frame
	await t.process_frame
	var panel := ws.inspect
	for title in ["Layout", "Colors", "Code", "Export"]:
		check(panel.get_section(title) != null, "%s section shown" % title)
	_has(panel.code_text, "flex: none;", "code for the selected layer")
	_has(panel.code_text, "width: 40px;", "code has the size")
	panel.copy_text("")
	var copy_buttons := panel.get_section("Code").find_children("*", "ToolbarButton", true, false)
	check_eq(copy_buttons.size(), 1, "copy button in the Code header")
	copy_buttons[0].pressed.emit()
	check_eq(panel.last_copied, panel.code_text, "copy button copies the code")
	var value_buttons := panel.get_section("Layout").find_children("*", "Button", true, false).filter(func(b): return b.text == "40px")
	check(not value_buttons.is_empty(), "width row shown")
	if not value_buttons.is_empty():
		value_buttons[0].pressed.emit()
		check_eq(panel.last_copied, "40px", "clicking a value copies it")

	# Box model of the auto layout frame, and its spacing on the canvas.
	state.set_selection([bar.id])
	await t.process_frame
	await t.process_frame
	check(panel._box_model != null and panel._box_model.model["auto_layout"], "box model for the frame")
	panel._box_model.mouse_entered.emit()
	check_eq(canvas.spacing_overlay_id, bar.id, "hovering the box model shades its spacing")
	check_eq(canvas.get_spacing_overlay().size(), 5, "four padding bands and one gap")
	panel._box_model.mouse_exited.emit()
	check_eq(canvas.spacing_overlay_id, "", "leaving clears it")

	# Hovering another layer measures to it without Alt.
	state.set_selection([card.id])
	t._move(canvas, canvas.world_to_screen(Vector2(50, 50)))
	var target := canvas.get_measure_target()
	check(target != null and target.id == icon.id, "hover measures to the layer under the pointer")
	var m := Snapping.measure(card.get_bounds(), icon.get_bounds())
	check(not m["lines"].is_empty(), "distance lines between them")

	# Export with the panel's own settings, leaving the layer's untouched.
	var exported := []
	ws.export_requested.connect(func(targets): exported.append_array(targets))
	await t.process_frame
	await t.process_frame
	panel.export_scale = "2x"
	panel.export_format = DesignExporter.FORMAT_SVG
	var export_button: Button = panel.get_section("Export").find_children("*", "Button", true, false).filter(func(b): return b.text.begins_with("Export "))[0]
	export_button.pressed.emit()
	check_eq(exported.size(), 1, "export asked for")
	if exported.size() == 1:
		check_eq(exported[0]["settings"][0]["scale"], "2x", "panel scale")
		check_eq(exported[0]["settings"][0]["format"], DesignExporter.FORMAT_SVG, "panel format")
	check(card.export_settings.is_empty(), "layer export settings untouched")

	# Nothing selected: the page's frames, which select on click.
	state.clear_selection()
	await t.process_frame
	await t.process_frame
	var frames := panel.get_section("Frames")
	check(frames != null and frames.get_child_count() == 2, "frames listed")
	if frames and frames.get_child_count() == 2:
		(frames.get_child(1) as Button).pressed.emit()
		check_eq(state.selection, [frame.id], "clicking a frame selects it")
	check_eq(JSON.stringify(state.document.to_dict()), before, "the document is still unchanged")

	# Shift+D again returns to editing.
	t._key(main, KEY_D, false, true)
	await t.process_frame
	check(not state.dev_mode, "Dev Mode off")
	check(ws.properties.is_visible_in_tree(), "design panel back")
	check(ws._text_button.visible, "drawing tools back")
	t._key(main, KEY_R)
	check_eq(state.tool, AppState.Tool.RECT, "tools work again")
	state.set_tool(AppState.Tool.MOVE)
	main.queue_free()
	await t.process_frame
