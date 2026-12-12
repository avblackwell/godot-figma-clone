extends SceneTree
## Renders the editor with sample styles and variables and saves PNGs of the
## design panel with nothing selected, a styled selection, the style list
## and the variables window.
##   xvfb-run godot --path . --script res://tools/library_preview.gd -- out_dir


func _initialize() -> void:
	_run.call_deferred()


func _shot(dir: String, name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("saved ", name)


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

	# Variables: a theme with light and dark modes, and spacing numbers.
	var theme := state.create_collection("Theme")
	var light := state.document.library.default_mode(theme)
	state.rename_mode(theme, light, "Light")
	var dark := state.add_mode(theme, "Dark")
	var surface := state.create_variable(theme, DesignLibrary.TYPE_COLOR, "color/surface", Color("#ffffff"))
	state.set_variable_value(surface, dark, Color("#1f2430"))
	var text_color := state.create_variable(theme, DesignLibrary.TYPE_COLOR, "color/text", Color("#1e1e1e"))
	state.set_variable_value(text_color, dark, Color("#f2f2f2"))
	var accent := state.create_variable(theme, DesignLibrary.TYPE_COLOR, "color/accent", Color("#5b6cff"))
	state.set_variable_value(accent, dark, Color("#8f9bff"))
	var radius := state.create_variable(theme, DesignLibrary.TYPE_NUMBER, "radius/card", 16)
	var label := state.create_variable(theme, DesignLibrary.TYPE_STRING, "copy/title", "Good morning")
	state.set_variable_value(label, dark, "Good evening")
	var spacing := state.create_collection("Spacing")
	state.create_variable(spacing, DesignLibrary.TYPE_NUMBER, "space/md", 16)
	state.create_variable(spacing, DesignLibrary.TYPE_NUMBER, "space/lg", 24)
	state.create_variable(theme, DesignLibrary.TYPE_BOOLEAN, "show/badge", true)

	# Two cards, one in each mode.
	var ids := []
	for k in 2:
		var card := DesignNode.create(DesignNode.TYPE_FRAME)
		card.name = "Card " + ("light" if k == 0 else "dark")
		card.position = Vector2(-340 + k * 360, -140)
		card.size = Vector2(320, 200)
		var title := DesignNode.create(DesignNode.TYPE_TEXT)
		title.apply_dict({"text": "Title", "font_size": 24.0, "font_weight": 700})
		title.position = card.position + Vector2(24, 24)
		title.parent_id = card.id
		var button := DesignNode.create(DesignNode.TYPE_RECT)
		button.name = "Button"
		button.position = card.position + Vector2(24, 132)
		button.size = Vector2(140, 40)
		button.parent_id = card.id
		state.add_new_nodes([card, title, button], "Sample")
		ids.append([card.id, title.id, button.id])
	for k in 2:
		state.set_selection([ids[k][0]])
		state.bind_paint_variable("fills", 0, surface)
		state.bind_variable("corner_radius", radius)
		if k == 1:
			state.set_variable_mode(theme, dark)
		state.set_selection([ids[k][1]])
		state.bind_paint_variable("fills", 0, text_color)
		state.bind_variable("text", label)
		state.set_selection([ids[k][2]])
		state.bind_paint_variable("fills", 0, accent)
	# Styles.
	state.set_selection([ids[0][1]])
	state.create_style("text_style_id", "Heading/Large")
	state.set_selection([ids[1][1]])
	state.apply_style(state.document.library.styles[0]["id"], "text_style_id")
	var rect := DesignNode.create(DesignNode.TYPE_RECT)
	rect.name = "Banner"
	rect.position = Vector2(-340, 100)
	rect.size = Vector2(680, 80)
	rect.corner_radius = 12
	rect.fill = Color("#ffb347")
	rect.effects = [DesignEffect.create()]
	state.add_new_nodes([rect], "Sample")
	state.set_selection([rect.id])
	state.create_style("fill_style_id", "Brand/Orange")
	state.create_style("effect_style_id", "Elevation/Card")
	state.set_selection([])
	var dummy := DesignNode.create(DesignNode.TYPE_RECT)
	dummy.fill = Color("#2bb673")
	state.add_new_nodes([dummy], "tmp")
	state.set_selection([dummy.id])
	state.create_style("fill_style_id", "Brand/Green")
	state.delete_nodes([dummy.id])
	state.set_selection([])
	ws.canvas.zoom_to_fit()
	await _shot(dir, "styles-panel")

	state.set_selection([ids[0][2]])
	await _shot(dir, "bound-fill")
	state.set_selection([ids[1][0]])
	await _shot(dir, "bound-frame")
	state.set_selection([rect.id])
	await _shot(dir, "styled-layer")
	ws.properties._open_style_picker("fill_style_id", ws.properties.get_global_rect().position + Vector2(0, 300))
	await _shot(dir, "style-picker")
	ws.properties.library_picker.hide()
	state.set_selection([])
	ws.properties.open_variables()
	await _shot(dir, "variables-window")
	quit()
