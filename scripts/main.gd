extends Control
## The app window: file tabs along the top, one EditorWorkspace per tab
## below. Handles app-level commands (new, open, save, tabs, quit), keyboard
## routing, quick actions and file dialogs.

const APP_NAME := "Godot Design Editor"

var workspaces: Array[EditorWorkspace] = []
var current_index := -1

## The active tab's pieces, for convenience (and tests).
var state: AppState:
	get:
		return active().state
var canvas: CanvasView:
	get:
		return active().canvas
var layers: LayersPanel:
	get:
		return active().layers
var properties: PropertiesPanel:
	get:
		return active().properties

var _tabs: TabBar
var _stack: Control
var _quick_actions: QuickActions
var _file_dialog: FileDialog
var _confirm: ConfirmationDialog
var _error: AcceptDialog
var _pending_after_confirm := Callable()


func _ready() -> void:
	theme = UiTheme.build()
	get_tree().set_auto_accept_quit(false)
	_build_ui()
	_build_dialogs()
	new_tab()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		run_command("quit")


func active() -> EditorWorkspace:
	return workspaces[current_index] if current_index >= 0 and current_index < workspaces.size() else null


# --- Tabs -------------------------------------------------------------------

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	var bar := PanelContainer.new()
	var bar_style := UiTheme.box(UiTheme.TAB_BAR, 0, 8, 5)
	bar.add_theme_stylebox_override("panel", bar_style)
	root.add_child(bar)
	var bar_row := HBoxContainer.new()
	bar_row.add_theme_constant_override("separation", 6)
	bar.add_child(bar_row)
	_tabs = TabBar.new()
	_tabs.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ACTIVE_ONLY
	_tabs.drag_to_rearrange_enabled = true
	_tabs.clip_tabs = true
	_tabs.max_tab_width = 220
	_tabs.focus_mode = FOCUS_NONE
	_tabs.size_flags_horizontal = SIZE_EXPAND_FILL
	_tabs.tab_changed.connect(_on_tab_changed)
	_tabs.tab_close_pressed.connect(close_tab)
	_tabs.active_tab_rearranged.connect(_on_tab_moved)
	bar_row.add_child(_tabs)
	var add := Button.new()
	add.text = "+"
	add.flat = true
	add.focus_mode = FOCUS_NONE
	add.tooltip_text = "New design file (%s)" % Commands.shortcut_text("new")
	add.custom_minimum_size = Vector2(28, 28)
	add.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	add.add_theme_color_override("font_hover_color", Color.WHITE)
	add.add_theme_stylebox_override("hover", UiTheme.box(Color(1, 1, 1, 0.1), 6))
	add.add_theme_font_size_override("font_size", 16)
	add.pressed.connect(func(): new_tab())
	bar_row.add_child(add)

	_stack = Control.new()
	_stack.size_flags_vertical = SIZE_EXPAND_FILL
	root.add_child(_stack)

	_quick_actions = QuickActions.new()
	_quick_actions.command_chosen.connect(run_command)
	add_child(_quick_actions)


func new_tab() -> EditorWorkspace:
	var ws := EditorWorkspace.new()
	ws.command_sink = run_command
	ws.shortcut_handler = handle_shortcut
	ws.visible = false
	_stack.add_child(ws)
	workspaces.append(ws)
	_tabs.add_tab(ws.get_title())
	ws.title_changed.connect(_on_workspace_title_changed.bind(ws))
	_select(workspaces.size() - 1)
	return ws


func _select(index: int) -> void:
	if _tabs.current_tab != index:
		_tabs.current_tab = index # emits tab_changed
	else:
		_on_tab_changed(index)


func _on_tab_changed(index: int) -> void:
	current_index = index
	for i in workspaces.size():
		workspaces[i].visible = i == index
	_update_window_title()


func _on_tab_moved(to_index: int) -> void:
	var ws := workspaces[current_index]
	workspaces.remove_at(current_index)
	workspaces.insert(to_index, ws)
	current_index = to_index


func close_tab(index: int) -> void:
	var ws := workspaces[index]
	var close := func():
		workspaces.remove_at(index)
		_tabs.remove_tab(index)
		ws.queue_free()
		if workspaces.is_empty():
			new_tab()
		else:
			_select(clampi(_tabs.current_tab, 0, workspaces.size() - 1))
	if ws.state.is_dirty():
		_select(index)
		_confirm_discard(close, "%s has unsaved changes. Close it anyway?" % ws.get_title())
	else:
		close.call()


func _on_workspace_title_changed(ws: EditorWorkspace) -> void:
	var i := workspaces.find(ws)
	if i < 0:
		return
	_tabs.set_tab_title(i, ws.get_title() + ("  •" if ws.state.is_dirty() else ""))
	_tabs.set_tab_tooltip(i, ws.state.file_path if ws.state.file_path != "" else ws.get_title())
	if i == current_index:
		_update_window_title()


func _update_window_title() -> void:
	var ws := active()
	if ws:
		get_window().title = "%s%s – %s" % [ws.get_title(), " •" if ws.state.is_dirty() else "", APP_NAME]


# --- Commands and shortcuts -------------------------------------------------

func run_command(command: String) -> void:
	match command:
		"new":
			new_tab()
		"open":
			_show_open_dialog()
		"save":
			if state.file_path == "":
				_show_save_dialog()
			else:
				_save_to(active(), state.file_path)
		"save_as":
			_show_save_dialog()
		"close_tab":
			close_tab(current_index)
		"next_tab":
			_select((current_index + 1) % workspaces.size())
		"previous_tab":
			_select((current_index - 1 + workspaces.size()) % workspaces.size())
		"quick_actions":
			_quick_actions.open_centered_in(Rect2(get_screen_position(), size))
		"quit":
			var dirty := workspaces.filter(func(w): return w.state.is_dirty())
			if dirty.is_empty():
				get_tree().quit()
			else:
				var msg := "%s has unsaved changes. Quit anyway?" % dirty[0].get_title() if dirty.size() == 1 else "%d files have unsaved changes. Quit anyway?" % dirty.size()
				_confirm_discard(func(): get_tree().quit(), msg)
		_:
			active().run_command(command)


## Keyboard shortcuts, for keys the canvas receives and keys no focused
## control used. Returns true when the key was handled.
func handle_shortcut(event: InputEvent) -> bool:
	var k := event as InputEventKey
	if k == null:
		return false
	if k.keycode == KEY_SPACE and not k.is_command_or_control_pressed():
		canvas.set_space_held(k.pressed)
		return true
	if not k.pressed:
		return false
	if not k.is_command_or_control_pressed() and not k.alt_pressed:
		var dirs := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
		if dirs.has(k.keycode):
			active().nudge(dirs[k.keycode] * (10.0 if k.shift_pressed else 1.0))
			return true
	var command := Commands.for_event(k)
	if command == "":
		return false
	if k.echo and not command in ["undo", "redo", "zoom_in", "zoom_out"]:
		return true
	run_command(command)
	return true


func _unhandled_key_input(event: InputEvent) -> void:
	if handle_shortcut(event):
		get_viewport().set_input_as_handled()


# --- Files ------------------------------------------------------------------

func _build_dialogs() -> void:
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.use_native_dialog = true
	_file_dialog.filters = PackedStringArray(["*.%s ; Design files" % DesignDocument.FILE_EXTENSION])
	_file_dialog.file_selected.connect(_on_file_selected)
	add_child(_file_dialog)

	_confirm = ConfirmationDialog.new()
	_confirm.title = "Unsaved changes"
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


func _confirm_discard(then: Callable, message: String) -> void:
	_pending_after_confirm = then
	_confirm.dialog_text = message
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
		_save_to(active(), path)
	else:
		open_path(path)


## Opens a file in a new tab (or in the current tab if it's untouched), or
## switches to the tab that already has it open.
func open_path(path: String) -> void:
	for i in workspaces.size():
		if workspaces[i].state.file_path == path:
			_select(i)
			return
	var ws := active() if active() and active().is_pristine() else new_tab()
	var err := ws.state.open_file(path)
	if err != OK:
		_show_error("Could not open %s (%s)." % [path.get_file(), error_string(err)])
		return
	ws.canvas.zoom_to_fit()


func _save_to(ws: EditorWorkspace, path: String) -> void:
	var err := ws.state.save_file(path)
	if err != OK:
		_show_error("Could not save %s (%s)." % [path.get_file(), error_string(err)])


func _show_error(message: String) -> void:
	_error.dialog_text = message
	_error.popup_centered()
