extends Control
## Builds the editor window: layers panel on the left, canvas in the middle
## with a floating tool bar, design panel on the right. Owns menus, keyboard
## shortcuts and file dialogs.

const APP_NAME := "Godot Design Editor"

var state: AppState
var canvas: CanvasView
var layers: LayersPanel
var properties: PropertiesPanel

var _commands := {}
var _left_panel: Control
var _right_panel: Control
var _left_sep: Control
var _right_sep: Control
var _title_label: Label
var _status_label: Label
var _zoom_button: Button
var _move_button: ToolbarButton
var _shape_button: ToolbarButton
var _main_menu: PopupMenu
var _zoom_menu: PopupMenu
var _move_menu: PopupMenu
var _shape_menu: PopupMenu
var _context_menu: PopupMenu
var _file_dialog: FileDialog
var _export_dialog: ExportDialog
var _export_file_dialog: FileDialog
## Files waiting for the user to pick where to save them.
var _pending_export: Array = []
var _confirm: ConfirmationDialog
var _error: AcceptDialog
var _pending_after_confirm := Callable()


func _ready() -> void:
	theme = UiTheme.build()
	state = AppState.new()
	state.name = "AppState"
	add_child(state)
	get_tree().set_auto_accept_quit(false)
	_define_commands()
	_build_ui()
	_build_dialogs()
	state.tool_changed.connect(func(_t): _update_tool_buttons())
	state.file_state_changed.connect(_update_title)
	canvas.view_changed.connect(_update_zoom_label)
	_update_tool_buttons()
	_update_title()
	_update_zoom_label()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		run_command("quit")


# --- Commands ---------------------------------------------------------------

func _define_commands() -> void:
	var cmd := KEY_MASK_CMD_OR_CTRL
	_commands = {
		"new": ["New", cmd | KEY_N],
		"open": ["Open…", cmd | KEY_O],
		"save": ["Save", cmd | KEY_S],
		"save_as": ["Save as…", cmd | KEY_MASK_SHIFT | KEY_S],
		"export": ["Export…", cmd | KEY_MASK_SHIFT | KEY_E],
		"quit": ["Quit", cmd | KEY_Q],
		"undo": ["Undo", cmd | KEY_Z],
		"redo": ["Redo", cmd | KEY_MASK_SHIFT | KEY_Z],
		"copy": ["Copy", cmd | KEY_C],
		"cut": ["Cut", cmd | KEY_X],
		"paste": ["Paste", cmd | KEY_V],
		"duplicate": ["Duplicate", cmd | KEY_D],
		"delete": ["Delete", KEY_DELETE],
		"select_all": ["Select all", cmd | KEY_A],
		"deselect": ["Select none", KEY_ESCAPE],
		"zoom_in": ["Zoom in", cmd | KEY_EQUAL],
		"zoom_out": ["Zoom out", cmd | KEY_MINUS],
		"zoom_fit": ["Zoom to fit", KEY_MASK_SHIFT | KEY_1],
		"zoom_selection": ["Zoom to selection", KEY_MASK_SHIFT | KEY_2],
		"zoom_50": ["Zoom to 50%", 0],
		"zoom_100": ["Zoom to 100%", KEY_MASK_SHIFT | KEY_0],
		"zoom_200": ["Zoom to 200%", 0],
		"toggle_ui": ["Show/Hide UI", cmd | KEY_BACKSLASH],
		"bring_to_front": ["Bring to front", cmd | KEY_MASK_ALT | KEY_BRACKETRIGHT],
		"bring_forward": ["Bring forward", cmd | KEY_BRACKETRIGHT],
		"send_backward": ["Send backward", cmd | KEY_BRACKETLEFT],
		"send_to_back": ["Send to back", cmd | KEY_MASK_ALT | KEY_BRACKETLEFT],
		"toggle_visible": ["Show/Hide", cmd | KEY_MASK_SHIFT | KEY_H],
		"toggle_lock": ["Lock/Unlock", cmd | KEY_MASK_SHIFT | KEY_L],
		"tool_move": ["Move", KEY_V],
		"tool_hand": ["Hand tool", KEY_H],
		"tool_rect": ["Rectangle", KEY_R],
		"tool_ellipse": ["Ellipse", KEY_O],
		"tool_line": ["Line", KEY_L],
	}


func run_command(command: String) -> void:
	if canvas.is_dragging() and command != "quit":
		return
	match command:
		"new":
			_confirm_discard(func(): state.new_document(); canvas.reset_view())
		"open":
			_confirm_discard(_show_open_dialog)
		"save":
			if state.file_path == "":
				_show_save_dialog()
			else:
				_save_to(state.file_path)
		"save_as":
			_show_save_dialog()
		"export":
			_export_dialog.open(state)
		"quit":
			_confirm_discard(func(): get_tree().quit())
		"undo":
			state.undo_redo.undo()
		"redo":
			state.undo_redo.redo()
		"copy":
			state.copy_selected()
		"cut":
			state.cut_selected()
		"paste":
			state.paste()
		"duplicate":
			state.duplicate_selected()
		"delete":
			state.delete_selected()
		"select_all":
			state.select_all()
		"deselect":
			if state.tool != AppState.Tool.MOVE:
				state.set_tool(AppState.Tool.MOVE)
			else:
				state.clear_selection()
		"zoom_in":
			canvas.zoom_in()
		"zoom_out":
			canvas.zoom_out()
		"zoom_fit":
			canvas.zoom_to_fit()
		"zoom_selection":
			canvas.zoom_to_selection()
		"zoom_50":
			canvas.set_zoom_centered(0.5)
		"zoom_100":
			canvas.set_zoom_centered(1.0)
		"zoom_200":
			canvas.set_zoom_centered(2.0)
		"toggle_ui":
			var show := not _left_panel.visible
			for c in [_left_panel, _right_panel, _left_sep, _right_sep]:
				c.visible = show
		"bring_to_front":
			state.bring_to_front()
		"bring_forward":
			state.bring_forward()
		"send_backward":
			state.send_backward()
		"send_to_back":
			state.send_to_back()
		"toggle_visible":
			state.toggle_visible_selected()
		"toggle_lock":
			state.toggle_locked_selected()
		"tool_move":
			state.set_tool(AppState.Tool.MOVE)
		"tool_hand":
			state.set_tool(AppState.Tool.HAND)
		"tool_rect":
			state.set_tool(AppState.Tool.RECT)
		"tool_ellipse":
			state.set_tool(AppState.Tool.ELLIPSE)
		"tool_line":
			state.set_tool(AppState.Tool.LINE)


## Keyboard shortcuts. Called for keys the canvas receives and for keys no
## focused control used. Returns true when the key was handled.
func handle_shortcut(event: InputEvent) -> bool:
	var k := event as InputEventKey
	if k == null:
		return false
	if k.keycode == KEY_SPACE and not k.is_command_or_control_pressed():
		canvas.set_space_held(k.pressed)
		return true
	if not k.pressed:
		return false
	var cmd := k.is_command_or_control_pressed()
	var shift := k.shift_pressed
	var alt := k.alt_pressed
	var command := ""
	if cmd:
		match k.keycode:
			KEY_Z:
				command = "redo" if shift else "undo"
			KEY_Y:
				command = "redo"
			KEY_S:
				command = "save_as" if shift else "save"
			KEY_O:
				command = "open"
			KEY_E:
				command = "export" if shift else ""
			KEY_N:
				command = "new"
			KEY_Q:
				command = "quit"
			KEY_C:
				command = "copy"
			KEY_X:
				command = "cut"
			KEY_V:
				command = "paste"
			KEY_D:
				command = "duplicate"
			KEY_A:
				command = "select_all"
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				command = "zoom_in"
			KEY_MINUS, KEY_KP_SUBTRACT:
				command = "zoom_out"
			KEY_0:
				command = "zoom_100"
			KEY_BACKSLASH:
				command = "toggle_ui"
			KEY_BRACKETRIGHT:
				command = "bring_to_front" if alt else "bring_forward"
			KEY_BRACKETLEFT:
				command = "send_to_back" if alt else "send_backward"
			KEY_H:
				command = "toggle_visible" if shift else ""
			KEY_L:
				command = "toggle_lock" if shift else ""
	else:
		match k.keycode:
			KEY_V:
				command = "tool_move"
			KEY_H:
				command = "tool_hand"
			KEY_R:
				command = "tool_rect"
			KEY_O:
				command = "tool_ellipse"
			KEY_L:
				command = "tool_line"
			KEY_DELETE, KEY_BACKSPACE:
				command = "delete"
			KEY_ESCAPE:
				command = "deselect"
			KEY_1:
				command = "zoom_fit" if shift else ""
			KEY_2:
				command = "zoom_selection" if shift else ""
			KEY_0:
				command = "zoom_100" if shift else ""
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				command = "zoom_in"
			KEY_MINUS, KEY_KP_SUBTRACT:
				command = "zoom_out"
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
				if not canvas.is_dragging():
					var step := 10.0 if shift else 1.0
					var dir := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
					state.nudge_selected(dir[k.keycode] * step)
				return true
	if command == "":
		return false
	if k.echo and not command in ["undo", "redo", "zoom_in", "zoom_out"]:
		return true
	run_command(command)
	return true


func _unhandled_key_input(event: InputEvent) -> void:
	if handle_shortcut(event):
		get_viewport().set_input_as_handled()


# --- UI ---------------------------------------------------------------------

func _build_ui() -> void:
	var body := HBoxContainer.new()
	body.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	body.add_theme_constant_override("separation", 0)
	add_child(body)

	# Left: file header + layers.
	var left := PanelContainer.new()
	left.custom_minimum_size = Vector2(UiTheme.PANEL_WIDTH, 0)
	body.add_child(left)
	_left_panel = left
	var left_box := VBoxContainer.new()
	left_box.add_theme_constant_override("separation", 0)
	left.add_child(left_box)
	left_box.add_child(_build_file_header())
	left_box.add_child(HSeparator.new())
	layers = LayersPanel.new()
	layers.size_flags_vertical = SIZE_EXPAND_FILL
	left_box.add_child(layers)
	_left_sep = VSeparator.new()
	body.add_child(_left_sep)

	# Centre: canvas with the floating tool bar.
	var center := Control.new()
	center.size_flags_horizontal = SIZE_EXPAND_FILL
	center.clip_contents = true
	body.add_child(center)
	canvas = CanvasView.new()
	canvas.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	center.add_child(canvas)
	var toolbar := _build_toolbar()
	center.add_child(toolbar)
	toolbar.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM, PRESET_MODE_MINSIZE, 16)
	toolbar.grow_horizontal = GROW_DIRECTION_BOTH
	toolbar.grow_vertical = GROW_DIRECTION_BEGIN

	# Right: zoom + design panel.
	_right_sep = VSeparator.new()
	body.add_child(_right_sep)
	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(UiTheme.PANEL_WIDTH, 0)
	body.add_child(right)
	_right_panel = right
	var right_box := VBoxContainer.new()
	right_box.add_theme_constant_override("separation", 0)
	right.add_child(right_box)
	right_box.add_child(_build_right_header())
	right_box.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_box.add_child(scroll)
	properties = PropertiesPanel.new()
	properties.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(properties)

	canvas.setup(state)
	canvas.shortcut_handler = handle_shortcut
	canvas.context_menu_requested.connect(_show_context_menu)
	layers.setup(state)
	properties.setup(state)
	properties.export_section.export_requested.connect(start_export)

	_context_menu = PopupMenu.new()
	_context_menu.index_pressed.connect(func(i): run_command(_context_menu.get_item_metadata(i)))
	add_child(_context_menu)


func _build_file_header() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)
	var menu_button := ToolbarButton.new("menu", "Main menu")
	row.add_child(menu_button)
	_main_menu = PopupMenu.new()
	for entry in [
		["File", ["new", "open", "-", "save", "save_as", "-", "export", "-", "quit"]],
		["Edit", ["undo", "redo", "-", "copy", "cut", "paste", "duplicate", "delete", "-", "select_all", "deselect"]],
		["View", ["zoom_in", "zoom_out", "zoom_fit", "zoom_selection", "zoom_100", "-", "toggle_ui"]],
		["Object", ["bring_to_front", "bring_forward", "send_backward", "send_to_back", "-", "toggle_visible", "toggle_lock"]],
	]:
		var sub := _make_menu(entry[1])
		_main_menu.add_submenu_node_item(entry[0], sub)
	menu_button.add_child(_main_menu)
	menu_button.pressed.connect(func(): _popup_below(_main_menu, menu_button))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	_title_label = Label.new()
	_title_label.theme_type_variation = "SectionLabel"
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	titles.add_child(_title_label)
	_status_label = Label.new()
	_status_label.theme_type_variation = "SecondaryLabel"
	titles.add_child(_status_label)
	row.add_child(titles)
	return margin


func _build_right_header() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	var row := HBoxContainer.new()
	margin.add_child(row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(spacer)
	_zoom_button = Button.new()
	_zoom_button.focus_mode = FOCUS_NONE
	_zoom_button.custom_minimum_size = Vector2(64, 32)
	_zoom_button.tooltip_text = "Zoom and view options"
	row.add_child(_zoom_button)
	_zoom_menu = _make_menu(["zoom_in", "zoom_out", "-", "zoom_fit", "zoom_selection", "-", "zoom_50", "zoom_100", "zoom_200"])
	_zoom_button.add_child(_zoom_menu)
	_zoom_button.pressed.connect(func(): _popup_below(_zoom_menu, _zoom_button))
	return margin


func _build_toolbar() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.floating(UiTheme.PANEL, 12, 6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	panel.add_child(row)

	_move_button = ToolbarButton.new("move", "Move (V)")
	_move_button.pressed.connect(func():
		state.set_tool(state.tool if state.tool in [AppState.Tool.MOVE, AppState.Tool.HAND] else AppState.Tool.MOVE))
	row.add_child(_move_button)
	var move_more := ToolbarButton.new("chevron_down", "Move tools", Vector2(16, 32))
	move_more.icon_size = 12
	row.add_child(move_more)
	_move_menu = _make_menu(["tool_move", "tool_hand"])
	move_more.add_child(_move_menu)
	move_more.pressed.connect(func(): _popup_above(_move_menu, _move_button))

	_shape_button = ToolbarButton.new("rect", "Rectangle (R)")
	_shape_button.pressed.connect(func(): state.set_tool(state.last_shape_tool))
	row.add_child(_shape_button)
	var shape_more := ToolbarButton.new("chevron_down", "Shape tools", Vector2(16, 32))
	shape_more.icon_size = 12
	row.add_child(shape_more)
	_shape_menu = _make_menu(["tool_rect", "tool_line", "tool_ellipse"])
	shape_more.add_child(_shape_menu)
	shape_more.pressed.connect(func(): _popup_above(_shape_menu, _shape_button))
	return panel


func _make_menu(commands: Array) -> PopupMenu:
	var menu := PopupMenu.new()
	for c in commands:
		if c == "-":
			menu.add_separator()
			continue
		menu.add_item(_commands[c][0], -1, _commands[c][1])
		menu.set_item_metadata(menu.item_count - 1, c)
	menu.index_pressed.connect(func(i): run_command(menu.get_item_metadata(i)))
	return menu


func _popup_below(menu: PopupMenu, anchor: Control) -> void:
	menu.reset_size()
	var pos := anchor.get_screen_position() + Vector2(0, anchor.size.y + 4)
	menu.popup(Rect2i(Vector2i(pos), Vector2i.ZERO))


func _popup_above(menu: PopupMenu, anchor: Control) -> void:
	menu.reset_size()
	var pos := anchor.get_screen_position() - Vector2(0, menu.get_contents_minimum_size().y + 8)
	menu.popup(Rect2i(Vector2i(pos), Vector2i.ZERO))


func _show_context_menu(screen_position: Vector2) -> void:
	_context_menu.clear()
	var items := ["paste", "-", "select_all", "-", "zoom_fit"]
	if not state.selection.is_empty():
		items = ["copy", "cut", "paste", "duplicate", "delete", "-", "bring_to_front", "bring_forward", "send_backward", "send_to_back", "-", "toggle_visible", "toggle_lock"]
	for c in items:
		if c == "-":
			_context_menu.add_separator()
		else:
			_context_menu.add_item(_commands[c][0], -1, _commands[c][1])
			_context_menu.set_item_metadata(_context_menu.item_count - 1, c)
	_context_menu.reset_size()
	_context_menu.popup(Rect2i(Vector2i(screen_position), Vector2i.ZERO))


func _update_tool_buttons() -> void:
	var t := state.tool
	_move_button.icon_name = "hand" if t == AppState.Tool.HAND else "move"
	_move_button.tooltip_text = "Hand tool (H)" if t == AppState.Tool.HAND else "Move (V)"
	_move_button.active = t == AppState.Tool.MOVE or t == AppState.Tool.HAND
	var shape := state.last_shape_tool
	_shape_button.icon_name = AppState.node_type_for_tool(shape)
	_shape_button.tooltip_text = {AppState.Tool.RECT: "Rectangle (R)", AppState.Tool.ELLIPSE: "Ellipse (O)", AppState.Tool.LINE: "Line (L)"}[shape]
	_shape_button.active = AppState.is_shape_tool(t)


func _update_zoom_label() -> void:
	_zoom_button.text = "%d%%" % roundi(canvas.zoom * 100.0)


func _update_title() -> void:
	_title_label.text = state.get_document_title()
	_status_label.text = "Unsaved changes" if state.is_dirty() else ("Saved" if state.file_path != "" else "Not saved yet")
	get_window().title = "%s%s – %s" % [state.get_document_title(), " •" if state.is_dirty() else "", APP_NAME]


# --- Files ------------------------------------------------------------------

func _build_dialogs() -> void:
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.use_native_dialog = true
	_file_dialog.filters = PackedStringArray(["*.%s ; Design files" % DesignDocument.FILE_EXTENSION])
	_file_dialog.file_selected.connect(_on_file_selected)
	add_child(_file_dialog)

	_export_dialog = ExportDialog.new()
	_export_dialog.export_confirmed.connect(start_export)
	add_child(_export_dialog)

	_export_file_dialog = FileDialog.new()
	_export_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_export_file_dialog.use_native_dialog = true
	_export_file_dialog.file_selected.connect(func(path): _finish_export(path, false))
	_export_file_dialog.dir_selected.connect(func(dir): _finish_export(dir, true))
	add_child(_export_file_dialog)

	_confirm = ConfirmationDialog.new()
	_confirm.title = "Unsaved changes"
	_confirm.dialog_text = "You have unsaved changes. Discard them?"
	_confirm.ok_button_text = "Discard"
	_confirm.confirmed.connect(func():
		var then := _pending_after_confirm
		_pending_after_confirm = Callable()
		if then.is_valid():
			then.call())
	add_child(_confirm)

	_error = AcceptDialog.new()
	_error.title = "Something went wrong"
	add_child(_error)


func _confirm_discard(then: Callable) -> void:
	if not state.is_dirty():
		then.call()
		return
	_pending_after_confirm = then
	_confirm.popup_centered()


func _show_open_dialog() -> void:
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.title = "Open design"
	_file_dialog.popup_centered_ratio(0.6)


func _show_save_dialog() -> void:
	_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_file_dialog.title = "Save design"
	_file_dialog.current_file = state.get_document_title() + "." + DesignDocument.FILE_EXTENSION
	_file_dialog.popup_centered_ratio(0.6)


func _on_file_selected(path: String) -> void:
	if _file_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE:
		if path.get_extension() != DesignDocument.FILE_EXTENSION:
			path += "." + DesignDocument.FILE_EXTENSION
		_save_to(path)
	else:
		open_path(path)


func open_path(path: String) -> void:
	var err := state.open_file(path)
	if err != OK:
		_show_error("Could not open %s (%s)." % [path.get_file(), error_string(err)])
		return
	canvas.zoom_to_fit()


func _save_to(path: String) -> void:
	var err := state.save_file(path)
	if err != OK:
		_show_error("Could not save %s (%s)." % [path.get_file(), error_string(err)])


# --- Export -----------------------------------------------------------------

## Renders `targets` (see DesignExporter) and asks where to save them: a file
## name for a single file, a folder for several.
func start_export(targets: Array) -> void:
	_pending_export = DesignExporter.build_files(targets)
	if _pending_export.is_empty():
		return
	if _pending_export.size() == 1:
		var file: Dictionary = _pending_export[0]
		var ext := DesignExporter.extension(file["format"])
		_export_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		_export_file_dialog.title = "Export"
		_export_file_dialog.filters = PackedStringArray(["*.%s ; %s files" % [ext, file["format"]]])
		_export_file_dialog.current_file = file["file_name"]
	else:
		_export_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		_export_file_dialog.title = "Export %d files to folder" % _pending_export.size()
		_export_file_dialog.filters = PackedStringArray()
	_export_file_dialog.popup_centered_ratio(0.6)


func _finish_export(path: String, is_dir: bool) -> void:
	var files := _pending_export
	_pending_export = []
	var err := write_export(files, path, is_dir)
	if err != OK:
		_show_error("Could not export to %s (%s)." % [path, error_string(err)])


## Writes rendered export files. With is_dir, each file keeps its own name
## inside `path`; otherwise the single file is written to `path`.
func write_export(files: Array, path: String, is_dir: bool) -> Error:
	for file in files:
		var target := path.path_join(file["file_name"]) if is_dir else path
		if not is_dir and target.get_extension().to_lower() != DesignExporter.extension(file["format"]):
			target += "." + DesignExporter.extension(file["format"])
		var f := FileAccess.open(target, FileAccess.WRITE)
		if f == null:
			return FileAccess.get_open_error()
		f.store_buffer(file["data"])
		f.close()
		if not is_dir:
			break
	return OK


func _show_error(message: String) -> void:
	_error.dialog_text = message
	_error.popup_centered()
