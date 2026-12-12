extends SceneTree
## Renders the editor with a small sample design and saves a PNG.
##   godot --path . --script res://tools/screenshot.gd -- out.png
## Needs a display (use xvfb-run on a headless machine).


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://screenshot.png"
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var state: AppState = main.state
	var nodes := []
	var card := DesignNode.create(DesignNode.TYPE_RECT)
	card.name = "Card"
	card.position = Vector2(-220, -150)
	card.size = Vector2(440, 300)
	card.corner_radius = 16
	card.fill = Color("#ffffff")
	card.stroke = Color("#e0e0e0")
	nodes.append(card)
	var header := DesignNode.create(DesignNode.TYPE_RECT)
	header.name = "Header"
	header.position = Vector2(-220, -150)
	header.size = Vector2(440, 64)
	header.corner_radius = 16
	header.fill = Color("#5b6cff")
	nodes.append(header)
	var avatar := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	avatar.name = "Avatar"
	avatar.position = Vector2(-190, -60)
	avatar.size = Vector2(72, 72)
	avatar.fill = Color("#ffb347")
	nodes.append(avatar)
	for i in 3:
		var bar := DesignNode.create(DesignNode.TYPE_RECT)
		bar.name = "Text line %d" % (i + 1)
		bar.position = Vector2(-90, -52 + i * 26)
		bar.size = Vector2(260 - i * 60, 12)
		bar.corner_radius = 6
		bar.fill = Color("#e6e6e6")
		nodes.append(bar)
	var divider := DesignNode.create(DesignNode.TYPE_LINE)
	divider.name = "Divider"
	divider.position = Vector2(-190, 60)
	divider.size = Vector2(380, 0)
	divider.stroke = Color("#d0d0d0")
	nodes.append(divider)
	var button := DesignNode.create(DesignNode.TYPE_RECT)
	button.name = "Button"
	button.position = Vector2(50, 90)
	button.size = Vector2(140, 36)
	button.corner_radius = 8
	button.fill = Color("#1e1e1e")
	nodes.append(button)
	state.add_new_nodes(nodes, "Sample")
	state.set_selection([avatar.id])
	main.active().canvas.show_rulers = true
	main.new_tab()
	main.new_tab()
	main._select(0)
	for i in 6:
		await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	quit()
