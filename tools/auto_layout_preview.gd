extends SceneTree
## Renders the editor with the later auto layout options and saves PNGs: a
## padding handle being dragged, a gap handle under the pointer, min / max
## fields in the design panel, the auto layout settings menu and a row of
## text lined up on its baseline.
##   xvfb-run godot --path . --script res://tools/auto_layout_preview.gd -- out_dir


func _initialize() -> void:
	_run.call_deferred()


func _shot(dir: String, name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("saved ", name)


func _rect(parent: String, w: float, h: float, color: String) -> DesignNode:
	var r := DesignNode.create(DesignNode.TYPE_RECT)
	r.size = Vector2(w, h)
	r.corner_radius = 8
	r.fill = Color(color)
	r.parent_id = parent
	return r


func _text(parent: String, s: String, size: float) -> DesignNode:
	var t := DesignNode.create(DesignNode.TYPE_TEXT)
	t.text = s
	t.font_size = size
	t.text_resize = DesignNode.RESIZE_AUTO_WIDTH
	t.parent_id = parent
	return t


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
	var canvas: CanvasView = ws.canvas

	var card := DesignNode.create(DesignNode.TYPE_FRAME)
	card.name = "Card"
	card.position = Vector2(0, 0)
	card.size = Vector2(420, 160)
	card.fill = Color("#f4f4f6")
	card.apply_dict({"layout_mode": "horizontal", "layout_gap": 24, "padding_left": 32, "padding_top": 24,
		"padding_right": 32, "padding_bottom": 24, "layout_sizing_v": "hug", "max_width": 480, "min_height": 120}, false)
	var a := _rect(card.id, 80, 80, "#7b61ff")
	var b := _rect(card.id, 80, 80, "#ffb347")
	b.layout_sizing_h = DesignNode.SIZING_FILL
	b.max_width = 160
	var c := _rect(card.id, 80, 80, "#34c3a0")

	var row := DesignNode.create(DesignNode.TYPE_FRAME)
	row.name = "Price"
	row.position = Vector2(0, 220)
	row.fill = Color("#ffffff")
	row.apply_dict({"layout_mode": "horizontal", "layout_gap": 8, "padding_left": 16, "padding_top": 12, "padding_right": 16,
		"padding_bottom": 12, "layout_sizing_h": "hug", "layout_sizing_v": "hug", "layout_align_baseline": true}, false)
	var big := _text(row.id, "$49", 48)
	var small := _text(row.id, "per month", 14)
	state.add_new_nodes([card, a, b, c, row, big, small], "Sample")
	state.document.relayout_all()
	card = state.document.get_node_by_id(card.id)
	a = state.document.get_node_by_id(a.id)
	b = state.document.get_node_by_id(b.id)
	row = state.document.get_node_by_id(row.id)
	for i in 3:
		await process_frame
	canvas.zoom_to_rect(Rect2(-40, -40, 560, 380))
	await process_frame

	state.set_selection([card.id])
	var lh := canvas.layout_handles
	var left := canvas.world_to_screen(Vector2(card.position.x + 16, card.get_rect().get_center().y))
	lh.press(left)
	lh.drag_to(left + Vector2(12 * canvas.zoom, 0))
	await _shot(dir, "padding-drag")
	lh.release()
	var gap := canvas.world_to_screen(Vector2(a.get_bounds().end.x + card.layout_gap * 0.5, a.get_bounds().get_center().y))
	lh._hover(gap)
	await _shot(dir, "gap-hover")
	lh.hovered = {}
	state.set_selection([b.id])
	await _shot(dir, "min-max")
	state.set_selection([card.id])
	ws.properties._auto_layout.open_settings()
	await _shot(dir, "settings-menu")
	ws.properties._auto_layout.settings_menu.hide()
	state.set_selection([row.id])
	await _shot(dir, "baseline")
	quit()
