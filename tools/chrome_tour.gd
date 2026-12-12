extends SceneTree
## Renders every part of the editor chrome (tab strip, Home, rails and
## panels, tool bar flyouts, menus, popovers, dialogs, Dev Mode, Present
## mode and version history) and saves one PNG per state, for visual review.
##   xvfb-run godot --path . --resolution 1440x900 --script res://tools/chrome_tour.gd -- out_dir


var dir := ""
var main: Control


func _initialize() -> void:
	_run.call_deferred()


func _shot(shot_name: String, frames := 6) -> void:
	for i in frames:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(shot_name + ".png"))
	print("saved ", shot_name)


func _node(type: String, rect: Rect2, node_name: String, color := Color.WHITE, parent := "") -> DesignNode:
	var n := DesignNode.create(type)
	n.position = rect.position
	n.size = rect.size
	n.name = node_name
	n.fill = color
	n.parent_id = parent
	return n


func _close_popups() -> void:
	for w in _windows(root):
		if w is Popup or w is AcceptDialog:
			w.hide()
		elif w is Window and w != root and w.visible and not (w is FileDialog):
			w.hide()


func _windows(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		if c is Window:
			out.append(c)
		out += _windows(c)
	return out


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	dir = args[0] if args.size() > 0 else OS.get_cache_dir().path_join("chrome-tour")
	DirAccess.make_dir_recursive_absolute(dir)
	RecentFiles.storage_path = "user://chrome_tour_recent.json"
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = ws.state

	# A small sign-in screen with a card, a button with auto layout, text.
	var frame := _node(DesignNode.TYPE_FRAME, Rect2(-300, -220, 600, 440), "Sign in")
	var title := _node(DesignNode.TYPE_TEXT, Rect2(-260, -180, 400, 40), "Welcome back", Color("#1e1e1e"), frame.id)
	title.apply_dict({"text": "Welcome back", "font_size": 32.0, "font_weight": 700})
	var body := _node(DesignNode.TYPE_TEXT, Rect2(-260, -130, 400, 24), "Subtitle", Color("#6b6b6b"), frame.id)
	body.apply_dict({"text": "Sign in to pick up where you left off.", "font_size": 16.0})
	var field := _node(DesignNode.TYPE_RECT, Rect2(-260, -70, 520, 48), "Email field", Color("#f3f3f5"), frame.id)
	field.corner_radius = 8
	field.stroke = Color("#d9d9de")
	var button := _node(DesignNode.TYPE_RECT, Rect2(-260, 0, 160, 44), "Button", Color("#5b6cff"), frame.id)
	button.corner_radius = 10
	button.effects = [DesignEffect.create()]
	var avatar := _node(DesignNode.TYPE_ELLIPSE, Rect2(180, 100, 72, 72), "Avatar", Color("#ffb347"), frame.id)
	state.add_new_nodes([frame, title, body, field, button, avatar], "Sample")
	var other := _node(DesignNode.TYPE_FRAME, Rect2(360, -220, 360, 440), "Home")
	state.add_new_nodes([other], "Sample")
	state.set_selection([button.id])
	state.create_component()
	state.set_selection([])
	ws.canvas.zoom_to_fit()

	# 1. Design panel with nothing selected, then a shape, text and frame.
	await _shot("01-design-empty")
	state.set_selection([field.id])
	await _shot("02-design-shape")
	state.set_selection([title.id])
	await _shot("03-design-text")
	state.set_selection([frame.id])
	await _shot("04-design-frame")
	state.set_selection([field.id, avatar.id])
	await _shot("05-design-multi")

	# Popovers.
	state.set_selection([field.id])
	await process_frame
	var props := ws.properties
	props._open_picker(props._fill_section, 0, props.get_global_rect().position + Vector2(0, 360))
	await _shot("06-color-picker")
	_close_popups()
	state.set_selection([button.id])
	await process_frame
	if props.effects_section.shared_effects() is Array:
		props.effects_section.open_settings(0)
		await _shot("07-effect-popover")
		_close_popups()
	state.set_selection([title.id])
	await process_frame
	props._open_type_settings()
	await _shot("08-type-settings")
	_close_popups()
	props._open_style_picker("fill_style_id", props.get_global_rect().position + Vector2(0, 300))
	await _shot("09-style-picker")
	_close_popups()

	# Menus and tool bar flyouts.
	state.set_selection([field.id])
	await process_frame
	var main_menu: PopupMenu = null
	for c in ws.find_children("*", "PopupMenu", true, false):
		if c.item_count > 4 and c.get_item_text(0) == "File":
			main_menu = c
			break
	if main_menu:
		ws._popup_below(main_menu, ws._left_panel)
		await _shot("10-main-menu")
		_close_popups()
	ws._show_context_menu(Vector2(700, 420))
	await _shot("11-context-menu")
	_close_popups()
	ws._shape_button.get_parent().get_child(ws._shape_button.get_index() + 1).pressed.emit()
	await _shot("12-shape-flyout")
	_close_popups()
	ws._zoom_button.pressed.emit()
	await _shot("13-zoom-menu")
	_close_popups()
	main.run_command("quick_actions")
	await _shot("14-quick-actions")
	_close_popups()

	# Left rail panels.
	ws._rail_pressed("find")
	await _shot("15-find")
	ws._rail_pressed("assets")
	await _shot("16-assets")
	ws._rail_pressed("layers")

	# Prototype tab.
	state.set_selection([])
	ws.set_right_tab("prototype")
	await _shot("17-prototype-empty")
	state.set_selection([button.id])
	await _shot("18-prototype-selected")
	ws.set_right_tab("design")

	# Variables window, export and rename dialogs.
	state.set_selection([])
	props.open_variables()
	await _shot("19-variables")
	_close_popups()
	state.set_selection([field.id, avatar.id])
	main.run_command("export")
	await _shot("20-export-dialog")
	_close_popups()
	ws.rename_selection()
	await _shot("21-rename-dialog")
	_close_popups()

	# Version history.
	state.set_selection([])
	ws.show_history(true)
	await _shot("22-version-history")
	ws.show_history(false)

	# Dev Mode.
	state.set_selection([button.id])
	ws.set_dev_mode(true)
	await _shot("23-dev-mode")
	state.set_selection([])
	await _shot("24-dev-mode-empty")
	ws.set_dev_mode(false)

	# Minimized UI.
	ws.set_minimized(true)
	await _shot("25-minimized")
	ws.set_minimized(false)

	# Present mode.
	main.present(ws, frame.id)
	await _shot("26-present", 12)
	main.close_present()

	# Home.
	var cache := OS.get_cache_dir().path_join("chrome-tour")
	DirAccess.make_dir_recursive_absolute(cache)
	state.save_file(cache.path_join("Sign in flow.gdesign"))
	RecentFiles.add(state.file_path)
	main.show_home()
	await _shot("27-home")
	quit()
