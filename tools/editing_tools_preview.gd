extends SceneTree
## Renders the editor with a sample card and saves PNGs of the Scale tool
## with its section, the Selection colors section and the bulk rename
## dialog.
##   xvfb-run godot --path . --script res://tools/editing_tools_preview.gd -- out_dir


func _initialize() -> void:
	_run.call_deferred()


func _shot(dir: String, name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("saved ", name)


func _rect(name: String, parent: DesignNode, at: Vector2, size: Vector2, color: Color, radius := 0.0) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_RECT)
	n.name = name
	n.position = parent.position + at
	n.size = size
	n.fill = color
	n.corner_radius = radius
	n.parent_id = parent.id
	return n


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := args[0] if args.size() > 0 else OS.get_cache_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	root.size = Vector2i(1440, 900)
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = ws.state

	var card := DesignNode.create(DesignNode.TYPE_FRAME)
	card.name = "Profile card"
	card.position = Vector2(-180, -130)
	card.size = Vector2(360, 260)
	card.corner_radius = 16
	card.fill = Color("#ffffff")
	card.strokes = [Paint.solid(Color("#e3e3e8"))]
	card.effects = [DesignEffect.create()]
	var avatar := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	avatar.name = "Avatar"
	avatar.position = card.position + Vector2(24, 24)
	avatar.size = Vector2(64, 64)
	avatar.fill = Color("#5b6cff")
	avatar.parent_id = card.id
	var title := DesignNode.create(DesignNode.TYPE_TEXT)
	title.apply_dict({"text": "Ada Lovelace", "font_size": 22.0, "font_weight": 700, "fill": Color("#1e1e1e")})
	title.position = card.position + Vector2(104, 34)
	title.parent_id = card.id
	var subtitle := DesignNode.create(DesignNode.TYPE_TEXT)
	subtitle.apply_dict({"text": "Analyst · London", "font_size": 14.0, "fill": Color("#7a7a85")})
	subtitle.position = card.position + Vector2(104, 66)
	subtitle.parent_id = card.id
	var bars := [
		_rect("Bar", card, Vector2(24, 120), Vector2(312, 12), Color("#eef0ff"), 6),
		_rect("Bar", card, Vector2(24, 120), Vector2(200, 12), Color("#5b6cff"), 6),
		_rect("Bar", card, Vector2(24, 148), Vector2(312, 12), Color("#fff1e0"), 6),
		_rect("Bar", card, Vector2(24, 148), Vector2(120, 12), Color("#ff9f1c"), 6),
	]
	var button := _rect("Button", card, Vector2(24, 196), Vector2(140, 40), Color("#5b6cff"), 8)
	var button2 := _rect("Button", card, Vector2(176, 196), Vector2(140, 40), Color("#ffffff"), 8)
	button2.strokes = [Paint.solid(Color("#5b6cff"))]
	state.add_new_nodes([card, avatar, title, subtitle] + bars + [button, button2], "Sample")
	ws.canvas.zoom_to_fit()
	ws.canvas.set_zoom_centered(1.4)

	# The Scale tool with the card selected.
	state.set_selection([card.id])
	state.set_tool(AppState.Tool.SCALE)
	await _shot(dir, "scale-tool")

	# Selection colors.
	state.set_tool(AppState.Tool.MOVE)
	state.set_selection([card.id])
	await _shot(dir, "selection-colors")

	# Bulk rename.
	state.set_selection(bars.map(func(b): return b.id))
	ws.rename_selection()
	var dialog := ws.rename_dialog
	dialog.match_edit.text = "Bar"
	dialog.rename_edit.text = "Progress $n"
	dialog._update()
	await _shot(dir, "bulk-rename")
	quit()
