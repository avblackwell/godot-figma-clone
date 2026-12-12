extends SceneTree
## Renders the editor with two copies of a generated photo, one adjusted,
## and the image paint editor open on its adjustments.
##   xvfb-run godot --path . --script res://tools/image_adjust_preview.gd -- out_dir


func _initialize() -> void:
	_run.call_deferred()


func _shot(dir: String, name: String) -> void:
	for i in 8:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("saved ", name)


## A small landscape: sky gradient, sun, hills and a lake.
func _photo(w: int, h: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var v := float(y) / h
			var c := Color("#7fb3e6").lerp(Color("#f3c98b"), v * 1.4)
			var sun := Vector2(x, y).distance_to(Vector2(w * 0.7, h * 0.32))
			if sun < h * 0.09:
				c = Color("#fff1c4")
			var hill := h * (0.58 + 0.06 * sin(x * 0.02) + 0.03 * sin(x * 0.051 + 1.0))
			if y > hill:
				c = Color("#3d6b3a").lerp(Color("#1f3a22"), (y - hill) / (h - hill))
			if y > h * 0.78:
				c = Color("#3b6f9e").lerp(Color("#20415f"), (y - h * 0.78) / (h * 0.22))
			img.set_pixel(x, y, c)
	return img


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
	var key := state.document.add_image_data(_photo(480, 320))
	var before := DesignNode.create(DesignNode.TYPE_RECT)
	before.name = "Original"
	before.position = Vector2(-420, -130)
	before.size = Vector2(360, 240)
	before.corner_radius = 12
	before.fills = [Paint.image(key)]
	var after := DesignNode.create(DesignNode.TYPE_RECT)
	after.name = "Adjusted"
	after.position = Vector2(-20, -130)
	after.size = Vector2(360, 240)
	after.corner_radius = 12
	var p := Paint.image(key)
	p["filters"] = {"exposure": 0.15, "contrast": 0.3, "saturation": 0.35, "temperature": 0.4, "highlights": -0.3, "shadows": 0.25}
	after.fills = [p]
	state.add_new_nodes([before, after], "Add")
	main.canvas.zoom_to_fit()
	state.set_selection([after.id])
	await process_frame
	var props := ws.properties
	var row: Control = props._fill_section._row_controls[0].kind
	props._fill_section.picker_requested.emit(props._fill_section, 0, row.get_global_rect().position)
	await _shot(dir, "image-adjustments")
	quit()
