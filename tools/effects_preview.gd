extends SceneTree
## Renders a sample of every layer effect and saves a PNG.
##   godot --path . --script res://tools/effects_preview.gd -- out.png [zoom]
## Needs a display (use xvfb-run on a headless machine).


func _initialize() -> void:
	_run.call_deferred()


func _shape(t: String, x: float, y: float, w: float, h: float, fill: Color, effects: Array, radius := 12.0) -> DesignNode:
	var n := DesignNode.create(t)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.corner_radius = radius
	n.fill = fill
	n.effects = effects
	return n


func _fx(t: String, values := {}) -> Dictionary:
	var e := DesignEffect.create(t)
	e.merge(values, true)
	return DesignEffect.normalize(e)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://effects.png"
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var state: AppState = main.state
	var nodes := []
	var white := Color("#ffffff")
	nodes.append(_shape(DesignNode.TYPE_RECT, -330, -200, 160, 110, white, [_fx(DesignEffect.DROP_SHADOW, {"y": 8, "blur": 24, "color": "#00000040"})]))
	nodes.append(_shape(DesignNode.TYPE_ELLIPSE, -110, -200, 110, 110, Color("#ffb347"), [_fx(DesignEffect.DROP_SHADOW, {"x": 10, "y": 10, "blur": 0, "spread": 6, "color": "#5b6cffff"})]))
	nodes.append(_shape(DesignNode.TYPE_RECT, 60, -200, 160, 110, Color("#eeeeee"), [_fx(DesignEffect.INNER_SHADOW, {"y": 6, "blur": 12, "color": "#00000080"})]))
	# Stripes behind the glass card.
	for i in 6:
		nodes.append(_shape(DesignNode.TYPE_RECT, -330 + i * 40, 20, 20, 160, Color.from_hsv(i / 6.0, 0.7, 0.95), [], 0))
	nodes.append(_shape(DesignNode.TYPE_RECT, -300, 60, 180, 90, Color(1, 1, 1, 0.3), [_fx(DesignEffect.BACKGROUND_BLUR, {"blur": 16})]))
	nodes.append(_shape(DesignNode.TYPE_ELLIPSE, -60, 40, 120, 120, Color("#5b6cff"), [_fx(DesignEffect.LAYER_BLUR, {"blur": 20})]))
	nodes.append(_shape(DesignNode.TYPE_RECT, 110, 40, 140, 120, Color("#ffffff"), [
		_fx(DesignEffect.INNER_SHADOW, {"x": -4, "y": -4, "blur": 8, "color": "#ff000080"}),
		_fx(DesignEffect.DROP_SHADOW, {"y": 20, "blur": 40, "spread": -10, "color": "#00000066"}),
		_fx(DesignEffect.DROP_SHADOW, {"y": 1, "blur": 2, "color": "#00000040"}),
	], 20))
	var frame := _shape(DesignNode.TYPE_FRAME, 300, -200, 150, 150, Color("#ffffff"), [_fx(DesignEffect.DROP_SHADOW, {"y": 6, "blur": 16, "color": "#0000004d"})], 8)
	nodes.append(frame)
	var child := _shape(DesignNode.TYPE_ELLIPSE, 330, -170, 140, 60, Color("#ff6b6b"), [])
	child.parent_id = frame.id
	nodes.append(child)
	nodes.append(_shape(DesignNode.TYPE_RECT, 300, 30, 150, 110, Color(0.36, 0.42, 1.0, 0.25), [_fx(DesignEffect.DROP_SHADOW, {"y": 10, "blur": 10, "color": "#000000aa"})], 8))
	var label := DesignNode.create(DesignNode.TYPE_TEXT)
	label.text = "Shadows"
	label.font_size = 40
	label.font_weight = 700
	label.position = Vector2(-330, 220)
	label.fill = Color("#1e1e1e")
	label.effects = [_fx(DesignEffect.DROP_SHADOW, {"x": 3, "y": 3, "blur": 0, "color": "#ff6b6bff"})]
	nodes.append(label)
	for i in nodes.size():
		nodes[i].name = "Layer %d" % (i + 1)
	var card: DesignNode = nodes[11]
	card.name = "Card"
	nodes[0].rotation = 15.0
	state.add_new_nodes(nodes, "Sample")
	state.set_selection([])
	if args.has("export"):
		# Writes the page as PNG and SVG next to `out` instead of a screenshot.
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
	if args.has("ui"):
		state.set_selection([card.id])
		for i in 3:
			await process_frame
		var section: EffectsSection = main.active().properties.effects_section
		if not args.has("nopop"):
			section.open_settings(1)
			if args.has("close"):
				for i in 3:
					await process_frame
				section._popover.hide()
	for i in 6:
		await process_frame
	if args.has("dump"):
		var r: EffectsRenderer = canvas.effects
		for id in r._entries:
			var e: Dictionary = r._entries[id]
			var k := 0
			for t in e["outputs"]:
				var im: Image = t.get_image()
				im.save_png("/tmp/fx/out_%s_%d.png" % [state.document.get_node_by_id(id).name, k])
				k += 1
			var chain: Array = e["chain"]
			for j in chain.size():
				chain[j].get_texture().get_image().save_png("/tmp/fx/chain_%s_%d.png" % [state.document.get_node_by_id(id).name, j])
	var img := root.get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	quit()
