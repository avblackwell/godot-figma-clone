extends SceneTree
## Renders the editor in Dev Mode and saves PNGs: a selected button with its
## inspect panel and a distance measurement, the auto layout spacing overlay,
## a text layer, and the page overview with nothing selected.
##   xvfb-run godot --path . --script res://tools/dev_mode_preview.gd -- out_dir


func _initialize() -> void:
	_run.call_deferred()


func _shot(dir: String, name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("saved ", name)


func _node(type: String, rect: Rect2, name: String, parent := "") -> DesignNode:
	var n := DesignNode.create(type)
	n.position = rect.position
	n.size = rect.size
	n.name = name
	n.parent_id = parent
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

	var tokens := state.create_collection("Tokens")
	var accent := state.create_variable(tokens, DesignLibrary.TYPE_COLOR, "color/accent", Color("#5b6cff"))
	var radius := state.create_variable(tokens, DesignLibrary.TYPE_NUMBER, "radius/button", 8)

	var screen := _node(DesignNode.TYPE_FRAME, Rect2(-220, -200, 440, 400), "Sign in")
	var heading := DesignNode.create(DesignNode.TYPE_TEXT)
	heading.apply_dict({"text": "Welcome back", "font_size": 28.0, "font_weight": 700})
	heading.position = Vector2(-188, -168)
	heading.parent_id = screen.id
	var body := DesignNode.create(DesignNode.TYPE_TEXT)
	body.apply_dict({"text": "Sign in to pick up where you left off.", "font_size": 14.0, "fill": "#6b6b6b"})
	body.position = Vector2(-188, -122)
	body.parent_id = screen.id
	var field := _node(DesignNode.TYPE_RECT, Rect2(-188, -70, 376, 44), "Email field", screen.id)
	field.fill = Color("#f3f3f5")
	field.strokes = [Paint.solid(Color("#d6d6db"))]
	field.corner_radius = 6
	var button := _node(DesignNode.TYPE_FRAME, Rect2(-188, 0, 160, 44), "Button", screen.id)
	button.layout_mode = DesignNode.LAYOUT_HORIZONTAL
	button.layout_sizing_h = DesignNode.SIZING_HUG
	button.layout_sizing_v = DesignNode.SIZING_HUG
	button.padding_left = 20
	button.padding_right = 20
	button.padding_top = 12
	button.padding_bottom = 12
	button.layout_gap = 8
	button.layout_align_y = DesignNode.LAYOUT_CENTER
	button.effects = [{"type": DesignEffect.DROP_SHADOW, "visible": true, "color": Color(0.2, 0.25, 0.8, 0.3).to_html(true), "x": 0.0, "y": 4.0, "blur": 12.0, "spread": 0.0, "show_behind": false}]
	var icon := _node(DesignNode.TYPE_ELLIPSE, Rect2(0, 0, 16, 16), "Icon", button.id)
	icon.fill = Color.WHITE
	var label := DesignNode.create(DesignNode.TYPE_TEXT)
	label.apply_dict({"text": "Continue", "font_size": 15.0, "font_weight": 600, "fill": "#ffffff"})
	label.parent_id = button.id
	state.add_new_nodes([screen, heading, body, field, button, icon, label], "Add")
	state.set_selection([button.id])
	state.bind_paint_variable("fills", 0, accent)
	state.bind_variable("corner_radius", radius)
	state.clear_selection()

	ws.canvas.zoom_to_rect(Rect2(-300, -260, 600, 520))
	await process_frame
	await _shot(dir, "dev-mode-off")

	ws.set_dev_mode(true)
	state.clear_selection()
	await _shot(dir, "dev-mode-page")

	state.set_selection([button.id])
	var ev := InputEventMouseMotion.new()
	ev.position = ws.canvas.world_to_screen(Vector2(0, -48))
	ws.canvas._gui_input(ev)
	await _shot(dir, "dev-mode-button")

	ws.canvas.spacing_overlay_id = button.id
	await _shot(dir, "dev-mode-spacing")
	ws.canvas.spacing_overlay_id = ""

	state.set_selection([heading.id])
	await _shot(dir, "dev-mode-text")
	quit()
