extends SceneTree
## Renders the version history with a sample file and saves a PNG; pass a
## second argument to preview the oldest version instead.
##   godot --path . --script res://tools/version_history_preview.gd -- out.png [preview]
## Needs a display (use xvfb-run on a headless machine).

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = main.state
	var clock_t := [Time.get_unix_time_from_system() - 26 * 3600]
	state.history.clock = func(): return clock_t[0]
	var colors := [Color("#5b6cff"), Color("#ffb347"), Color("#3ecf8e")]
	var nodes := []
	for i in 3:
		var r := DesignNode.create(DesignNode.TYPE_RECT if i != 1 else DesignNode.TYPE_ELLIPSE)
		r.name = "Shape %d" % (i + 1)
		r.position = Vector2(-300 + i * 220, -80)
		r.size = Vector2(160, 160)
		r.fill = colors[i]
		r.corner_radius = 16
		nodes.append(r)
	state.add_new_nodes(nodes, "Add")
	state.checkpoint()
	clock_t[0] += 3600
	state.save_version("First layout", "Three shapes in a row")
	clock_t[0] += 3600
	state.set_props([nodes[1].id], {"y": 120.0}, "Move")
	state.checkpoint()
	clock_t[0] += 2400
	state.set_props([nodes[2].id], {"y": 160.0}, "Move")
	state.checkpoint()
	clock_t[0] += 2400
	state.set_props([nodes[0].id], {"width": 200.0}, "Resize")
	state.save_version("Hand-off", "Spacing tweaks before review")
	clock_t[0] += 1800
	state.set_props([nodes[0].id], {"y": -200.0}, "Move")
	ws.show_history(true)
	await process_frame
	await process_frame
	ws.canvas.zoom_to_fit()
	if args.size() > 1:
		var first: Dictionary = state.history.versions[0]
		ws.preview_version(first["id"])
		await process_frame
		ws.preview_state.set_selection([ws.preview_state.document.nodes[0].id])
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(args[0])
	print("saved")
	quit()
