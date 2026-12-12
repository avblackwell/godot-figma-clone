extends SceneTree
## Renders a sample of text features (nested lists, gradient and image
## fills, a text style on a range, text in a rotated clipping frame) and
## saves a PNG.
##   godot --path . --script res://tools/text_preview.gd -- out.png [zoom] [export]
## Needs a display (use xvfb-run on a headless machine). With "export" it
## writes the page as PNG and SVG next to `out` instead.


func _initialize() -> void:
	_run.call_deferred()


func _text(s: String, x: float, y: float, size: float, weight := 400) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_TEXT)
	n.text = s
	n.position = Vector2(x, y)
	n.font_size = size
	n.font_weight = weight
	n.fill = Color("#1e1e1e")
	n.fit_text()
	return n


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://text.png"
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var state: AppState = main.state
	var nodes := []

	# Nested lists.
	var list := _text("Plan\nResearch\nInterviews\nSurveys\nDesign\nShip", -420, -260, 18)
	list.text_resize = DesignNode.RESIZE_AUTO_WIDTH
	var runs := TextStyles.apply([], list.text.length(), 5, list.text.length(), {"list_type": TextStyles.LIST_NUMBER}, list.base_text_style())
	list.style_runs = runs
	var t := list.text
	var a := t.find("Interviews")
	runs = TextStyles.apply(list.style_runs, t.length(), a, t.find("Design"), {"list_level": 1}, list.base_text_style())
	list.style_runs = runs
	nodes.append(list)
	var bullets := _text("Fonts\nInter\nWeights\nRegular\nBold\nColours", -420, -60, 18)
	bullets.list_type = TextStyles.LIST_BULLET
	var bt := bullets.text
	bullets.style_runs = TextStyles.apply([], bt.length(), bt.find("Inter"), bt.find("Colours"), {"list_level": 1}, bullets.base_text_style())
	bullets.style_runs = TextStyles.apply(bullets.style_runs, bt.length(), bt.find("Regular"), bt.find("Colours"), {"list_level": 2}, bullets.base_text_style())
	nodes.append(bullets)

	# Gradient and image fills.
	var grad := _text("Gradient", -150, -260, 64, 800)
	var g := Paint.gradient(Paint.LINEAR, Color("#ff5f6d"))
	g["stops"] = [{"position": 0.0, "color": "ff5f6d", "opacity": 1.0}, {"position": 1.0, "color": "5b6cff", "opacity": 1.0}]
	grad.fills = [g]
	nodes.append(grad)
	var radial := _text("Radial", -150, -170, 64, 800)
	var rg := Paint.gradient(Paint.RADIAL, Color("#ffd166"))
	rg["stops"] = [{"position": 0.0, "color": "ffd166", "opacity": 1.0}, {"position": 1.0, "color": "06a77d", "opacity": 1.0}]
	radial.fills = [rg]
	# One word keeps a colour of its own.
	radial.text = "Radial ok"
	radial.style_runs = TextStyles.apply([], radial.text.length(), 7, 9, {"fill": "#e63946"}, radial.base_text_style())
	radial.fit_text()
	nodes.append(radial)
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			img.set_pixel(x, y, Color.from_hsv(float(x) / 64.0, 0.8, 0.6 + 0.4 * float(y) / 64.0))
	var key := state.document.add_image(img.save_png_to_buffer())
	var pic := _text("Image", -150, -80, 64, 900)
	pic.fills = [Paint.image(key)]
	nodes.append(pic)

	# A text style on one word.
	var styled := _text("Use a style on one word", -150, 20, 20)
	nodes.append(styled)

	# Text crossing the edge of a rotated clipping frame.
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.position = Vector2(200, -240)
	frame.size = Vector2(200, 160)
	frame.fill = Color("#eef1ff")
	frame.clip_content = true
	frame.rotation = 20.0
	nodes.append(frame)
	var inside := _text("Clipped text runs past the edge", 210, -180, 28, 700)
	inside.parent_id = frame.id
	nodes.append(inside)
	var frame2 := DesignNode.create(DesignNode.TYPE_FRAME)
	frame2.position = Vector2(200, -20)
	frame2.size = Vector2(200, 120)
	frame2.fill = Color("#fff4e6")
	frame2.clip_content = true
	nodes.append(frame2)
	var turned := _text("Turned text, gradient", 190, 20, 28, 700)
	turned.rotation = -25.0
	turned.fills = [g.duplicate(true)]
	turned.parent_id = frame2.id
	nodes.append(turned)

	for i in nodes.size():
		nodes[i].name = "Layer %d" % (i + 1)
	state.add_new_nodes(nodes, "Sample")
	state.set_selection([])
	var style_id := state.create_style("text_style_id", "Accent")
	state.update_style(style_id, {"value": {"font_family": "Inter", "font_weight": 800, "font_italic": true, "font_size": 24.0, "line_height": 0.0,
		"line_height_unit": DesignNode.LINE_HEIGHT_AUTO, "letter_spacing": 0.0, "paragraph_spacing": 0.0, "paragraph_indent": 0.0,
		"text_case": TextStyles.CASE_UPPER, "text_decoration": TextStyles.DECORATION_UNDERLINE}})
	var sn := state.document.get_node_by_id(styled.id)
	var w0 := sn.text.find("one")
	var lib_style := state.document.library.get_style(style_id)
	state.document.set_node_props(sn.id, {"styles": TextStyles.apply(sn.style_runs, sn.text.length(), w0, w0 + 3, DesignLibrary.range_style_props(lib_style), sn.base_text_style())})
	state.set_selection([])
	if args.has("export"):
		var target := DesignExporter.page_target(state.document)
		var files := DesignExporter.build_files([target.merged({"settings": [DesignExporter.make_setting("1x"), DesignExporter.make_setting("1x", "", DesignExporter.FORMAT_SVG)]}, true)])
		for f in files:
			var file := FileAccess.open(out.get_basename() + "." + DesignExporter.extension(f["format"]), FileAccess.WRITE)
			file.store_buffer(f["data"])
		print("saved ", out)
		quit()
		return
	var canvas: CanvasView = main.active().canvas
	if args.size() > 1 and args[1].is_valid_float():
		canvas.set_zoom_centered(float(args[1]))
	else:
		canvas.zoom_to_fit()
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
