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
var pages: PagesPanel:
	get:
		return active().pages
var properties: PropertiesPanel:
	get:
		return active().properties

var _tabs: FileTabBar
var _home: HomeView
var _stack: Control
var _quick_actions: QuickActions
var _file_dialog: FileDialog
var _export_dialog: ExportDialog
var _export_file_dialog: FileDialog
## Files waiting for the user to pick where to save them.
var _pending_export: Array = []
var _image_dialog: FileDialog
## File ▸ Import…: SVG files, images and design files.
var _import_dialog: FileDialog
## The tab that SVG files chosen in the Place image dialog go into (they are
## imported as layers, not placed as images).
var _svg_target: EditorWorkspace
## Called with the chosen image entries when the image dialog closes.
var _image_dialog_target := Callable()
var _confirm: ConfirmationDialog
var _error: AcceptDialog
var _pending_after_confirm := Callable()
## Present mode, while it is open.
var present_view: PresentView


func _ready() -> void:
	theme = UiTheme.build()
	# Every dialog gets the filled main action and outlined Cancel.
	get_tree().node_added.connect(func(n):
		if n is AcceptDialog and is_ancestor_of(n):
			UiTheme.style_dialog(n))
	get_tree().set_auto_accept_quit(false)
	_build_ui()
	_build_dialogs()
	get_window().files_dropped.connect(_on_files_dropped)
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

	_tabs = FileTabBar.new()
	_tabs.home_pressed.connect(show_home)
	_tabs.tab_pressed.connect(_select)
	_tabs.tab_close_pressed.connect(close_tab)
	_tabs.tab_moved.connect(_on_tab_moved)
	_tabs.new_tab_pressed.connect(func(): new_tab())
	root.add_child(_tabs)

	_stack = Control.new()
	_stack.size_flags_vertical = SIZE_EXPAND_FILL
	root.add_child(_stack)
	_home = HomeView.new()
	_home.visible = false
	_home.new_requested.connect(func(): new_tab())
	_home.open_requested.connect(_show_open_dialog)
	_home.file_chosen.connect(open_path)
	_stack.add_child(_home)

	_quick_actions = QuickActions.new()
	_quick_actions.command_chosen.connect(run_command)
	add_child(_quick_actions)


func new_tab() -> EditorWorkspace:
	var ws := EditorWorkspace.new()
	ws.command_sink = run_command
	ws.shortcut_handler = handle_shortcut
	ws.visible = false
	ws.ready.connect(func(): ws.properties.image_chooser = choose_images)
	_stack.add_child(ws)
	workspaces.append(ws)
	ws.title_changed.connect(_refresh_tabs)
	ws.export_requested.connect(start_export)
	ws.present_requested.connect(func(id): present(ws, id))
	ws.duplicate_requested.connect(open_copy)
	_select(workspaces.size() - 1)
	return ws


func _select(index: int) -> void:
	current_index = index
	for i in workspaces.size():
		workspaces[i].visible = i == index
	_home.visible = index == -1
	if index == -1:
		_home.refresh()
	_refresh_tabs()


func show_home() -> void:
	_select(-1)


func _on_tab_moved(from: int, to: int) -> void:
	var ws := workspaces[from]
	workspaces.remove_at(from)
	workspaces.insert(to, ws)
	if current_index == from:
		current_index = to
	elif from < current_index and to >= current_index:
		current_index -= 1
	elif from > current_index and to <= current_index:
		current_index += 1
	_refresh_tabs()


func close_tab(index: int) -> void:
	var ws := workspaces[index]
	var close := func():
		var was_current := index == current_index
		workspaces.remove_at(index)
		ws.queue_free()
		if workspaces.is_empty():
			show_home()
		elif was_current:
			_select(clampi(index, 0, workspaces.size() - 1))
		else:
			_select(current_index - (1 if index < current_index else 0))
	if ws.state.is_dirty():
		_select(index)
		_confirm_discard(close, "%s has unsaved changes. Close it anyway?" % ws.get_title())
	else:
		close.call()


func _refresh_tabs() -> void:
	var items := []
	for ws in workspaces:
		items.append({
			"title": ws.get_title(),
			"dirty": ws.state.is_dirty(),
			"tooltip": ws.state.file_path if ws.state.file_path != "" else ws.get_title(),
		})
	_tabs.set_tabs(items, current_index)
	var ws := active()
	if ws:
		get_window().title = "%s%s – %s" % [ws.get_title(), " •" if ws.state.is_dirty() else "", APP_NAME]
	else:
		get_window().title = "Home – " + APP_NAME


# --- Present mode -----------------------------------------------------------

## Plays the prototype of `ws`'s active page over the whole window.
func present(ws: EditorWorkspace, frame_id := "") -> void:
	close_present()
	ws.canvas.finish_path_session()
	ws.canvas.end_text_edit()
	present_view = PresentView.new()
	add_child(present_view)
	present_view.setup(ws.state, frame_id)
	present_view.closed.connect(close_present)


func close_present() -> void:
	if present_view == null:
		return
	var view := present_view
	present_view = null
	remove_child(view)
	view.queue_free()
	if active():
		active().canvas.grab_focus()


# --- Commands and shortcuts -------------------------------------------------

func run_command(command: String) -> void:
	if active() and active().state.dev_mode and not Commands.allowed_in_dev_mode(command):
		return
	if active() and not command.begins_with("tool_") and not command.begins_with("zoom"):
		active().canvas.finish_path_session()
	match command:
		"new":
			new_tab()
		"open":
			_show_open_dialog()
		"export":
			if active():
				_export_dialog.open(active().view_state())
		"save", "save_as":
			if active() == null:
				return
			if command == "save" and state.file_path != "":
				_save_to(active(), state.file_path)
			else:
				_show_save_dialog()
		"close_tab":
			if active():
				close_tab(current_index)
		"next_tab":
			if not workspaces.is_empty():
				_select((current_index + 1) % workspaces.size())
		"previous_tab":
			if not workspaces.is_empty():
				_select((current_index - 1 + workspaces.size()) % workspaces.size())
		"tool_image":
			if active():
				var ws := active()
				_svg_target = ws
				choose_images(func(entries): ws.state.begin_place_images(entries))
		"import":
			if active() == null or not state.dev_mode:
				_import_dialog.popup_centered_ratio(0.6)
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
			if active():
				active().run_command(command)


## Keyboard shortcuts, for keys the canvas receives and keys no focused
## control used. Returns true when the key was handled.
func handle_shortcut(event: InputEvent) -> bool:
	var k := event as InputEventKey
	if k == null:
		return false
	if present_view:
		return present_view.handle_key(k) if k.pressed else true
	if active() == null:
		var cmd := Commands.for_event(k) if k.pressed else ""
		if cmd in ["new", "open", "next_tab", "previous_tab", "quit", "quick_actions"]:
			run_command(cmd)
			return true
		return false
	if active().preview_state:
		# An old version is on screen: only viewing commands and app
		# commands (save, tabs, quit) apply.
		var app_cmd := Commands.for_event(k) if k.pressed else ""
		if app_cmd in ["new", "open", "save", "save_as", "close_tab", "next_tab", "previous_tab", "quit", "quick_actions", "export"]:
			run_command(app_cmd)
			return true
		return active().preview_key(k)
	if k.keycode == KEY_SPACE and not k.is_command_or_control_pressed():
		canvas.set_space_held(k.pressed)
		return true
	if not k.pressed:
		return false
	if not state.dev_mode and canvas.path_tools.key(k):
		return true
	if not k.is_command_or_control_pressed() and not k.alt_pressed and not state.dev_mode:
		var dirs := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
		if dirs.has(k.keycode):
			active().nudge(dirs[k.keycode] * (10.0 if k.shift_pressed else 1.0))
			return true
	var command := Commands.for_event(k)
	if command == "":
		return false
	if k.echo and not command in ["undo", "redo", "zoom_in", "zoom_out", "text_bigger", "text_smaller"]:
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

	_image_dialog = FileDialog.new()
	_image_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_image_dialog.use_native_dialog = true
	_image_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	_image_dialog.title = "Place image"
	var patterns := ", ".join(ImagePaint.EXTENSIONS.map(func(e): return "*." + e))
	_image_dialog.filters = PackedStringArray(["%s ; Images" % patterns])
	_image_dialog.files_selected.connect(_on_images_selected)
	_image_dialog.canceled.connect(func(): _svg_target = null)
	add_child(_image_dialog)

	_import_dialog = FileDialog.new()
	_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_import_dialog.use_native_dialog = true
	_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	_import_dialog.title = "Import"
	_import_dialog.filters = PackedStringArray(["%s, *.%s ; Images, SVG and design files" % [patterns, DesignDocument.FILE_EXTENSION]])
	_import_dialog.files_selected.connect(func(paths): import_files(paths, Vector2.INF))
	add_child(_import_dialog)

	_confirm = ConfirmationDialog.new()
	_confirm.title = "Unsaved changes"
	_confirm.ok_button_text = "Discard"
	_confirm.confirmed.connect(func():
		var then := _pending_after_confirm
		_pending_after_confirm = Callable()
		if then.is_valid():
			then.call())
	add_child(_confirm)

	_export_dialog = ExportDialog.new()
	_export_dialog.export_confirmed.connect(start_export)
	add_child(_export_dialog)

	_export_file_dialog = FileDialog.new()
	_export_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_export_file_dialog.use_native_dialog = true
	_export_file_dialog.file_selected.connect(func(path): _finish_export(path, false))
	_export_file_dialog.dir_selected.connect(func(dir): _finish_export(dir, true))
	add_child(_export_file_dialog)

	_error = AcceptDialog.new()
	_error.title = "Something went wrong"
	add_child(_error)


func _confirm_discard(then: Callable, message: String) -> void:
	_pending_after_confirm = then
	_confirm.dialog_text = message
	_confirm.popup_centered()


## Opens the image picker; `then` gets the imported entries (see
## AppState.import_image_file) if at least one file could be read.
func choose_images(then: Callable) -> void:
	_image_dialog_target = then
	_image_dialog.popup_centered_ratio(0.6)


func _on_images_selected(paths: PackedStringArray) -> void:
	var then := _image_dialog_target
	var svg_target := _svg_target
	_image_dialog_target = Callable()
	_svg_target = null
	if active() == null:
		return
	if svg_target == active():
		# Place image: SVG files come in as editable layers.
		var svgs := _svg_paths(paths)
		if not svgs.is_empty():
			_import_svgs(active(), svgs, active().canvas.get_view_center())
			paths = PackedStringArray(Array(paths).filter(func(p): return not svgs.has(p)))
			if paths.is_empty():
				return
	var entries := _import_images(active(), paths)
	if not entries.is_empty() and then.is_valid():
		then.call(entries)


func _import_images(ws: EditorWorkspace, paths: PackedStringArray) -> Array:
	var entries := []
	var failed := []
	for path in paths:
		var entry := ws.state.import_image_file(path)
		if entry.is_empty():
			failed.append(path.get_file())
		else:
			entries.append(entry)
	if not failed.is_empty():
		_show_error("Could not read %s as an image." % ", ".join(failed))
	return entries


## Images and SVG files dropped on the window are placed where they were
## dropped (SVG files as editable layers); a dropped design file is opened.
func _on_files_dropped(paths: PackedStringArray) -> void:
	import_files(paths, Vector2.ZERO)


## Opens design files and brings images and SVG files into the active tab
## (a new one if none is open): at the drop point when `at` is
## Vector2.ZERO, in the middle of the view otherwise.
func import_files(paths: PackedStringArray, at: Vector2) -> void:
	var image_paths := PackedStringArray()
	for path in paths:
		if path.get_extension().to_lower() == DesignDocument.FILE_EXTENSION:
			open_path(path)
		else:
			image_paths.append(path)
	if image_paths.is_empty():
		return
	var ws := active() if active() else new_tab()
	if ws.state.dev_mode:
		return
	var center := ws.canvas.get_drop_point() if at == Vector2.ZERO else ws.canvas.get_view_center()
	var svgs := _svg_paths(image_paths)
	if not svgs.is_empty():
		_import_svgs(ws, svgs, center)
	var rest := PackedStringArray(Array(image_paths).filter(func(p): return not svgs.has(p)))
	if rest.is_empty():
		return
	var entries := _import_images(ws, rest)
	if not entries.is_empty():
		ws.state.place_images(entries, center, "Place image")


static func _svg_paths(paths: PackedStringArray) -> PackedStringArray:
	return PackedStringArray(Array(paths).filter(func(p): return p.get_extension().to_lower() == "svg"))


## Imports SVG files side by side, the first centred on `center`.
func _import_svgs(ws: EditorWorkspace, paths: PackedStringArray, center: Vector2) -> void:
	var failed := []
	var made := []
	for path in paths:
		var id := ws.state.import_svg_file(path, center)
		if id == "":
			failed.append(path.get_file())
			continue
		made.append(id)
		var frame := ws.state.document.get_node_by_id(id)
		center.x = frame.position.x + frame.size.x + 40.0 + frame.size.x * 0.5
	if made.size() > 1:
		ws.state.set_selection(made)
	if not failed.is_empty():
		_show_error("Could not read %s as SVG." % ", ".join(failed))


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
			RecentFiles.add(path)
			_select(i)
			return
	var ws := active() if active() and active().is_pristine() else new_tab()
	var err := ws.state.open_file(path)
	if err != OK:
		_show_error("Could not open %s (%s)." % [path.get_file(), error_string(err)])
		return
	RecentFiles.add(path)
	ws.canvas.zoom_to_fit.call_deferred()


## Opens `data` (a document dict) as a new untitled file in its own tab.
func open_copy(data: Dictionary, title: String) -> EditorWorkspace:
	var ws := new_tab()
	if ws.state.load_as_new(data, title) != OK:
		_show_error("Could not open a copy of this version.")
		return ws
	ws.canvas.zoom_to_fit.call_deferred()
	return ws


func _save_to(ws: EditorWorkspace, path: String) -> void:
	var err := ws.state.save_file(path)
	if err != OK:
		_show_error("Could not save %s (%s)." % [path.get_file(), error_string(err)])
		return
	RecentFiles.add(path)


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
