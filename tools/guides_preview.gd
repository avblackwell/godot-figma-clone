extends SceneTree
## Renders the editor with layout grids and ruler guides and saves PNGs of
## the canvas with the Layout guide section, and of a grid's settings.
##   xvfb-run godot --path . --script res://tools/guides_preview.gd -- out_dir


func _initialize() -> void:
	_run.call_deferred()


func _shot(dir: String, name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("saved ", name)


func _frame(name: String, x: float, y: float, w: float, h: float, grids: Array) -> DesignNode:
	var f := DesignNode.create(DesignNode.TYPE_FRAME)
	f.name = name
	f.position = Vector2(x, y)
	f.size = Vector2(w, h)
	f.layout_grids = LayoutGrid.normalize_list(grids)
	return f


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
	var desktop := _frame("Desktop", 0, 0, 640, 420, [
		{"pattern": "columns", "count": 12, "gutter": 16, "margin": 32},
		{"pattern": "rows", "count": 0, "align": "min", "section": 8, "gutter": 0, "offset": 0, "color": "#0080ff10", "visible": false},
	])
	var phone := _frame("Phone", 700, 0, 240, 420, [
		{"pattern": "grid", "size": 8, "color": "#ff000019"},
		{"pattern": "columns", "count": 4, "gutter": 12, "margin": 16, "color": "#2a6cf020"},
	])
	var card := DesignNode.create(DesignNode.TYPE_RECT)
	card.position = Vector2(32, 96)
	card.size = Vector2(296, 160)
	card.corner_radius = 12
	card.fill = Color("#ffb347")
	card.parent_id = desktop.id
	state.add_new_nodes([desktop, phone, card], "Sample")
	state.add_guide(desktop.id, RulerGuide.AXIS_Y, 64)
	state.add_guide("", RulerGuide.AXIS_X, 680)
	state.add_guide("", RulerGuide.AXIS_Y, 460)
	ws.canvas.show_rulers = true
	ws.canvas.zoom_to_fit()
	ws.canvas.zoom_at(ws.canvas.size * 0.5, ws.canvas.zoom * 0.85)
	state.set_selection([desktop.id])
	await _shot(dir, "layout-grids")
	ws.properties.layout_grid_section.open_settings(0)
	await _shot(dir, "grid-settings")
	ws.properties.layout_grid_section._popover.hide()
	state.select_guide({"owner": "", "index": 0})
	await _shot(dir, "guide-picked")
	quit()
