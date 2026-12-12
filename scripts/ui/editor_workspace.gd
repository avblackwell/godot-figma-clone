class_name EditorWorkspace
extends Control
## One open document: navigation rail, layers panel, canvas with the floating
## tool bar, and the design panel. Each file tab owns one workspace, with its
## own document, selection, undo history and view.

## The document name or unsaved-changes state changed.
signal title_changed
## The Export section asked to export these targets (see DesignExporter).
signal export_requested(targets: Array)
## Present mode was asked for, starting at `frame_id` ("" for the default).
signal present_requested(frame_id: String)
## Asks the app to open `data` (a document dict) in a new tab named `title`.
signal duplicate_requested(data: Dictionary, title: String)

const RAIL_WIDTH := 48.0
## The tools under the tool bar's move button.
const MOVE_TOOLS := [AppState.Tool.MOVE, AppState.Tool.HAND, AppState.Tool.SCALE]

var state: AppState
var canvas: CanvasView
var layers: LayersPanel
var pages: PagesPanel
var assets: AssetsPanel
var properties: PropertiesPanel
var prototype: PrototypePanel
## Dev Mode's right panel (see set_dev_mode()).
var inspect: InspectPanel
## "design" or "prototype": the tab the right panel shows.
var right_tab := "design"
## Runs a command by name (set by the window, which also handles app-level
## commands such as opening files and switching tabs).
var command_sink: Callable
## Receives key events from the canvas.
var shortcut_handler: Callable
var minimized := false
var ui_hidden := false

var _rail: Control
var _rail_sep: Control
var _rail_layers: ToolbarButton
var _rail_find: ToolbarButton
var _rail_assets: ToolbarButton
var _file_sections: Array = []
var _left_panel: Control
var _left_sep: Control
var _left_splitter: PanelSplitter
var _right_panel: Control
var _right_sep: Control
var _right_splitter: PanelSplitter
var _design_scroll: ScrollContainer
var _prototype_scroll: ScrollContainer
var _design_tab: Button
var _prototype_tab: Button
var _inspect_tab: Button
var _inspect_scroll: ScrollContainer
var _present_button: ToolbarButton
var _dev_toggle: DevModeToggle
## Tool bar controls that only make sense while editing.
var _edit_tools: Array = []
var _mini_bar: Control
var _mini_title: Label
var _toolbar: Control
var _title_label: Label
var _subtitle_label: Label
var _zoom_button: Button
var _move_button: ToolbarButton
var _shape_button: ToolbarButton
var _shape_menu: PopupMenu
var _pen_button: ToolbarButton
## The drawing tool the toolbar's pen button shows (last one used).
var _last_pen_tool: int = AppState.Tool.PEN
var _text_button: ToolbarButton
var _frame_button: ToolbarButton
var _frame_menu: PopupMenu
var _view_menu: PopupMenu
var _context_menu: PopupMenu
var _center: Control
var _left_box: VBoxContainer
var _right_box: VBoxContainer

## Version history: the panel in the right sidebar, the dialog for a
## version's title and description, and the read-only preview of an old
## version. The preview has its own AppState holding a copy of the version,
## shown by its own canvas, pages and layers in place of the editor's, so
## nothing done while previewing can reach the document.
var history_panel: VersionHistoryPanel
var version_dialog: VersionInfoDialog
var history_open := false
## The version being previewed, "" when showing the current document.
var previewing_id := ""
var preview_state: AppState
var preview_canvas: CanvasView
var _preview_left: VBoxContainer
var _preview_bar: PanelContainer
var _preview_title: Label

## Commands that work while previewing an old version.
const PREVIEW_COMMANDS := ["copy", "select_all", "deselect", "zoom_in", "zoom_out", "zoom_fit", "zoom_selection", "zoom_50", "zoom_100", "zoom_200", "toggle_minimize", "toggle_ui", "previous_page", "next_page", "show_version_history", "select_parent", "select_children"]
## The bulk rename dialog (made the first time it is needed).
var rename_dialog: BulkRenameDialog


func _init() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	state = AppState.new()
	state.name = "AppState"
	add_child(state)


func _ready() -> void:
	_build()
	state.tool_changed.connect(func(_t): _update_tool_buttons())
	state.file_state_changed.connect(_on_file_state_changed)
	state.selection_changed.connect(_update_panels)
	canvas.view_changed.connect(_update_zoom_label)
	_update_tool_buttons()
	_on_file_state_changed()
	_update_zoom_label()


func _send(command: String) -> void:
	if command_sink.is_valid():
		command_sink.call(command)
	else:
		run_command(command)


func get_title() -> String:
	return state.get_document_title()


## True for a fresh, untouched, untitled document (reused when opening a file).
func is_pristine() -> bool:
	return state.file_path == "" and not state.is_dirty() and state.document.get_page_count() == 1 and state.document.get_node_count() == 0


# --- Commands ---------------------------------------------------------------

func run_command(command: String) -> void:
	if preview_state:
		_run_preview_command(command)
		return
	if canvas.is_dragging():
		return
	if state.dev_mode and not Commands.allowed_in_dev_mode(command):
		return
	if command == "toggle_dev_mode":
		set_dev_mode(not state.dev_mode)
		return
	if not command.begins_with("tool_") and not command.begins_with("zoom"):
		canvas.finish_path_session()
	if state.is_editing_path():
		match command:
			"delete":
				state.delete_points()
				return
			"select_all":
				canvas.path_tools.select_all_points()
				return
			"deselect":
				state.exit_path_edit()
				return
	if canvas.is_editing_text() and _run_text_edit_command(command):
		return
	match command:
		"undo":
			state.undo_redo.undo()
		"redo":
			state.undo_redo.redo()
		"copy":
			state.copy_selected()
		"cut":
			state.cut_selected()
		"paste":
			# Layers copied in the editor win; otherwise an image, SVG
			# markup or text on the system clipboard is placed in the middle
			# of the view.
			state.paste_from_clipboard(canvas.get_view_center())
		"paste_over_selection":
			state.paste_over_selection(canvas.get_view_center())
		"paste_to_replace":
			state.paste_to_replace()
		"copy_as_text":
			state.copy_as_text()
		"copy_as_css":
			state.copy_as_css()
		"copy_as_svg":
			state.copy_as_svg()
		"copy_as_png":
			state.copy_as_png()
		"copy_properties":
			state.copy_properties()
		"paste_properties":
			state.paste_properties()
		"duplicate":
			state.duplicate_selected()
		"delete":
			if not state.remove_selected_guide():
				state.delete_selected()
		"select_all":
			state.select_all()
		"deselect":
			if layers.is_searching():
				layers.show_search(false)
			elif state.tool != AppState.Tool.MOVE:
				state.set_tool(AppState.Tool.MOVE)
			elif not state.select_parent():
				# Esc steps out of frames and groups before clearing.
				state.clear_selection()
		"frame_selection":
			state.frame_selected()
		"group":
			state.group_selected()
		"ungroup":
			state.ungroup_selected()
		"boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude":
			state.boolean_selected(command.trim_prefix("boolean_"))
		"flatten":
			state.flatten_selected()
		"add_auto_layout":
			state.add_auto_layout()
		"remove_auto_layout":
			state.remove_auto_layout()
		"select_children":
			var picked := state.get_selected_nodes()
			if picked.size() == 1 and picked[0].type == DesignNode.TYPE_TEXT and not state.dev_mode:
				canvas.begin_text_edit(picked[0].id, true)
			else:
				state.select_children()
		"select_parent":
			state.select_parent()
		"tool_frame":
			state.set_tool(AppState.Tool.FRAME)
		"tool_section":
			state.set_tool(AppState.Tool.SECTION)
		"tool_slice":
			state.set_tool(AppState.Tool.SLICE)
		"use_as_mask":
			state.toggle_mask()
		"release_mask":
			state.release_mask()
		"wrap_in_section":
			state.wrap_in_section()
		"find":
			_show_left("find")
		"assets":
			_show_left("assets")
		"variables":
			properties.open_variables()
		"create_component":
			state.create_component()
		"create_multiple_components":
			state.create_multiple_components()
		"combine_as_variants":
			state.combine_as_variants()
		"add_variant":
			state.add_variant()
		"detach_instance":
			state.detach_selected()
		"reset_overrides":
			state.reset_selected_overrides()
		"go_to_main":
			go_to_main_component()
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
		"toggle_rulers":
			canvas.show_rulers = not canvas.show_rulers
			_update_view_menu()
		"toggle_outlines":
			canvas.outline_mode = not canvas.outline_mode
			_update_view_menu()
		"toggle_layout_grids":
			canvas.show_layout_grids = not canvas.show_layout_grids
			_update_view_menu()
		"toggle_lock_guides":
			state.set_guides_locked(not state.document.current_page.guides_locked)
			_update_view_menu()
		"remove_all_guides":
			state.remove_all_guides()
		"toggle_pixel_grid":
			canvas.show_pixel_grid = not canvas.show_pixel_grid
			_update_view_menu()
		"toggle_snap_pixel":
			canvas.snap_to_pixel_grid = not canvas.snap_to_pixel_grid
			_update_view_menu()
		"toggle_snap_objects":
			canvas.snap_to_objects = not canvas.snap_to_objects
			_update_view_menu()
		"toggle_minimize":
			set_minimized(not minimized)
		"toggle_ui":
			ui_hidden = not ui_hidden
			_update_panels()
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
		"flip_horizontal":
			state.flip_selected(true)
		"flip_vertical":
			state.flip_selected(false)
		"rotate_90":
			state.rotate_selected(-90.0, "Rotate 90° right")
		"align_left", "align_hcenter", "align_right", "align_top", "align_vcenter", "align_bottom":
			state.align_selection(command.trim_prefix("align_"))
		"tool_move":
			state.set_tool(AppState.Tool.MOVE)
		"tool_hand":
			state.set_tool(AppState.Tool.HAND)
		"tool_scale":
			state.set_tool(AppState.Tool.SCALE)
		"rename":
			rename_selection()
		"tool_rect":
			state.set_tool(AppState.Tool.RECT)
		"tool_ellipse":
			state.set_tool(AppState.Tool.ELLIPSE)
		"tool_line":
			state.set_tool(AppState.Tool.LINE)
		"tool_arrow":
			state.set_tool(AppState.Tool.ARROW)
		"tool_polygon":
			state.set_tool(AppState.Tool.POLYGON)
		"tool_star":
			state.set_tool(AppState.Tool.STAR)
		"tool_pen":
			state.set_tool(AppState.Tool.PEN)
		"tool_pencil":
			state.set_tool(AppState.Tool.PENCIL)
		"tool_text":
			state.set_tool(AppState.Tool.TEXT)
		"edit_text":
			var nodes := state.get_selected_nodes()
			if nodes.size() == 1 and nodes[0].type == DesignNode.TYPE_TEXT:
				canvas.begin_text_edit(nodes[0].id, true)
		"text_bold":
			properties.toggle_bold()
		"text_italic":
			properties.toggle_italic()
		"text_underline":
			properties.toggle_decoration(TextStyles.DECORATION_UNDERLINE)
		"text_strikethrough":
			properties.toggle_decoration(TextStyles.DECORATION_STRIKETHROUGH)
		"text_bullet_list":
			properties.toggle_list(TextStyles.LIST_BULLET)
		"text_number_list":
			properties.toggle_list(TextStyles.LIST_NUMBER)
		"text_bigger":
			properties.step_font_size(1)
		"text_smaller":
			properties.step_font_size(-1)

		"present":
			present_requested.emit("")
		"save_version":
			open_save_version_dialog()
		"show_version_history":
			show_history(true)
		"show_design":
			set_right_tab("design")
		"show_prototype":
			set_right_tab("prototype")
		"add_page":
			pages.add_page()
		"previous_page":
			state.switch_page_by_offset(-1)
		"next_page":
			state.switch_page_by_offset(1)


## Menu commands that act on the text being edited instead of on layers.
func _run_text_edit_command(command: String) -> bool:
	var session := canvas.text_session
	match command:
		"undo":
			session.undo()
		"redo":
			session.redo()
		"copy":
			session.copy()
		"cut":
			session.cut()
		"paste", "paste_over_selection":
			session.paste()
		"select_all":
			session.select_all()
		"delete":
			session.delete_forward()
		"deselect":
			canvas.end_text_edit()
		_:
			return false
	return true


func nudge(delta: Vector2) -> void:
	if not canvas.is_dragging():
		state.nudge_selected(delta)


# --- Layout -----------------------------------------------------------------

func _build() -> void:
	var body := HBoxContainer.new()
	body.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	body.add_theme_constant_override("separation", 0)
	add_child(body)

	# Navigation rail.
	var rail := PanelContainer.new()
	rail.custom_minimum_size = Vector2(RAIL_WIDTH, 0)
	body.add_child(rail)
	_rail = rail
	var rail_margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		rail_margin.add_theme_constant_override("margin_" + side, 8)
	rail.add_child(rail_margin)
	var rail_box := VBoxContainer.new()
	rail_box.add_theme_constant_override("separation", 4)
	rail_margin.add_child(rail_box)
	_rail_layers = ToolbarButton.new("layers", "Layers")
	_rail_layers.soft_active = true
	_rail_layers.pressed.connect(func(): _rail_pressed("layers"))
	rail_box.add_child(_rail_layers)
	_rail_find = ToolbarButton.new("search", "Find layers (%s)" % Commands.shortcut_text("find"))
	_rail_find.soft_active = true
	_rail_find.pressed.connect(func(): _rail_pressed("find"))
	rail_box.add_child(_rail_find)
	_rail_assets = ToolbarButton.new("assets", "Assets")
	_rail_assets.soft_active = true
	_rail_assets.pressed.connect(func(): _rail_pressed("assets"))
	rail_box.add_child(_rail_assets)
	_rail_sep = VSeparator.new()
	body.add_child(_rail_sep)

	# Left panel: file header, pages, layers.
	var left := PanelContainer.new()
	left.custom_minimum_size = Vector2(UiTheme.PANEL_WIDTH, 0)
	body.add_child(left)
	_left_panel = left
	var left_box := VBoxContainer.new()
	left_box.add_theme_constant_override("separation", 0)
	left.add_child(left_box)
	_left_box = left_box
	left_box.add_child(_build_file_header())
	left_box.add_child(HSeparator.new())
	pages = PagesPanel.new()
	left_box.add_child(pages)
	var pages_sep := HSeparator.new()
	left_box.add_child(pages_sep)
	layers = LayersPanel.new()
	layers.size_flags_vertical = SIZE_EXPAND_FILL
	left_box.add_child(layers)
	_file_sections = [pages, pages_sep, layers]
	assets = AssetsPanel.new()
	assets.size_flags_vertical = SIZE_EXPAND_FILL
	assets.visible = false
	left_box.add_child(assets)
	_left_sep = VSeparator.new()
	body.add_child(_left_sep)

	# Centre: canvas, floating tool bar, minimized header, splitters.
	var center := Control.new()
	center.size_flags_horizontal = SIZE_EXPAND_FILL
	center.clip_contents = true
	body.add_child(center)
	_center = center
	canvas = CanvasView.new()
	canvas.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	center.add_child(canvas)
	_toolbar = _build_toolbar()
	center.add_child(_toolbar)
	_toolbar.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM, PRESET_MODE_MINSIZE, 16)
	_toolbar.grow_horizontal = GROW_DIRECTION_BOTH
	_toolbar.grow_vertical = GROW_DIRECTION_BEGIN
	_mini_bar = _build_mini_bar()
	center.add_child(_mini_bar)
	_mini_bar.position = Vector2(12, 12)
	_left_splitter = PanelSplitter.new(left, 1)
	center.add_child(_left_splitter)
	_left_splitter.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
	_left_splitter.offset_right = 6
	_right_splitter = PanelSplitter.new(null, -1)
	center.add_child(_right_splitter)
	_right_splitter.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
	_right_splitter.offset_left = -6

	# Right panel: header with zoom, then the design panel.
	_right_sep = VSeparator.new()
	body.add_child(_right_sep)
	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(UiTheme.PANEL_WIDTH, 0)
	body.add_child(right)
	_right_panel = right
	_right_splitter.target = right
	var right_box := VBoxContainer.new()
	right_box.add_theme_constant_override("separation", 0)
	right.add_child(right_box)
	_right_box = right_box
	history_panel = VersionHistoryPanel.new()
	history_panel.visible = false
	right.add_child(history_panel)
	right_box.add_child(_build_right_header())
	right_box.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_box.add_child(scroll)
	_design_scroll = scroll
	properties = PropertiesPanel.new()
	properties.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(properties)
	_prototype_scroll = ScrollContainer.new()
	_prototype_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_prototype_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_prototype_scroll.visible = false
	right_box.add_child(_prototype_scroll)
	prototype = PrototypePanel.new()
	prototype.size_flags_horizontal = SIZE_EXPAND_FILL
	_prototype_scroll.add_child(prototype)
	_inspect_scroll = ScrollContainer.new()
	_inspect_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_inspect_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inspect_scroll.visible = false
	right_box.add_child(_inspect_scroll)
	inspect = InspectPanel.new()
	inspect.size_flags_horizontal = SIZE_EXPAND_FILL
	_inspect_scroll.add_child(inspect)

	canvas.setup(state)
	canvas.shortcut_handler = func(e): return shortcut_handler.call(e) if shortcut_handler.is_valid() else false
	canvas.context_menu_requested.connect(_show_context_menu)
	layers.setup(state)
	pages.setup(state)
	assets.setup(state)
	assets.insert_handler = func(id):
		if not state.dev_mode:
			state.create_instance(id, canvas.get_view_center())
	assets.go_to_handler = func(id):
		var page := state.document.find_page_of(id)
		if page:
			state.switch_page(page.id)
			state.set_selection([id])
			canvas.zoom_to_selection()
	properties.setup(state)
	properties.go_to_main_requested.connect(go_to_main_component)
	properties.export_section.export_requested.connect(func(t): export_requested.emit(t))
	properties.crop_requested.connect(canvas.begin_crop_edit)
	prototype.setup(state)
	prototype.present_requested.connect(func(id): present_requested.emit(id))
	history_panel.setup(state)
	history_panel.version_selected.connect(preview_version)
	history_panel.save_requested.connect(open_save_version_dialog)
	history_panel.close_requested.connect(func(): show_history(false))
	history_panel.action_requested.connect(_on_version_action)
	state.file_state_changed.connect(func():
		if history_open:
			history_panel.refresh())
	version_dialog = VersionInfoDialog.new()
	version_dialog.info_confirmed.connect(_on_version_info)
	add_child(version_dialog)
	inspect.setup(state)
	inspect.focus_requested.connect(func(id):
		state.set_selection([id])
		canvas.zoom_to_selection())
	inspect.export_requested.connect(func(t): export_requested.emit(t))
	inspect.go_to_main_requested.connect(go_to_main_component)
	inspect.spacing_hovered.connect(func(id): canvas.spacing_overlay_id = id)
	state.dev_mode_changed.connect(_on_dev_mode_changed)

	_context_menu = Commands.make_menu([], _send)
	add_child(_context_menu)
	_update_panels()


func _header_margin() -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	return margin


## The main menu's submenus: [title, commands] each. The macOS menu bar
## shows the same ones (see main.gd).
static func menu_entries() -> Array:
	return [
		["File", ["new", "open", "-", "save", "save_as", "-", "save_version", "show_version_history", "-", "tool_image", "import", "export", "-", "close_tab", "reopen_closed_tab", "quit"]],
		["Edit", ["undo", "redo", "-", "copy", "cut", "paste", "paste_over_selection", "duplicate", "delete", "-", Commands.copy_paste_as(), "-", "select_all", "deselect", "find", "rename", "-", "variables"]],
		["View", ["zoom_in", "zoom_out", "zoom_fit", "zoom_selection", "zoom_100", "-", "previous_page", "next_page", "-", "toggle_rulers", "toggle_outlines", "toggle_pixel_grid", "toggle_layout_grids", "-", "toggle_lock_guides", "remove_all_guides", "-", "toggle_snap_pixel", "toggle_snap_objects", "-", "toggle_minimize", "toggle_ui", "toggle_fullscreen", "-", "show_design", "show_prototype", "present"]],
		["Text", ["tool_text", "-", "text_bold", "text_italic", "text_underline", "text_strikethrough", "-", "text_bullet_list", "text_number_list", "-", "text_bigger", "text_smaller"]],
		["Object", ["frame_selection", "group", "ungroup", "wrap_in_section", "-", "use_as_mask", "release_mask", "-", "boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude", "flatten", "-", "create_component", "create_multiple_components", "combine_as_variants", "add_variant", "go_to_main", "reset_overrides", "detach_instance", "-", "add_auto_layout", "remove_auto_layout", "-", "select_children", "select_parent", "-", "align_left", "align_hcenter", "align_right", "align_top", "align_vcenter", "align_bottom", "-", "bring_to_front", "bring_forward", "send_backward", "send_to_back", "-", "flip_horizontal", "flip_vertical", "rotate_90", "-", "toggle_visible", "toggle_lock"]],
	]


func _main_menu() -> PopupMenu:
	var menu := PopupMenu.new()
	for entry in menu_entries():
		menu.add_submenu_node_item(entry[0], Commands.make_menu(entry[1], _send))
	menu.add_separator()
	menu.add_item(Commands.label("quick_actions"), -1, Commands.accel("quick_actions"))
	menu.set_item_metadata(menu.item_count - 1, "quick_actions")
	menu.index_pressed.connect(func(i):
		var c = menu.get_item_metadata(i)
		if c is String:
			_send(c))
	return menu


func _build_file_header() -> Control:
	var margin := _header_margin()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	margin.add_child(row)
	var menu_button := ToolbarButton.new("menu", "Main menu")
	row.add_child(menu_button)
	var main_menu := _main_menu()
	menu_button.add_child(main_menu)
	menu_button.pressed.connect(func(): _popup_below(main_menu, menu_button))

	var title_button := Button.new()
	title_button.flat = true
	title_button.focus_mode = FOCUS_NONE
	title_button.size_flags_horizontal = SIZE_EXPAND_FILL
	# Same height as the right panel's header, so their bottom lines meet.
	title_button.custom_minimum_size = Vector2(0, 32)
	title_button.tooltip_text = "File actions"
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.mouse_filter = MOUSE_FILTER_IGNORE
	titles.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	titles.offset_left = 6
	titles.offset_right = -4
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	var title_row := HBoxContainer.new()
	title_row.mouse_filter = MOUSE_FILTER_IGNORE
	title_row.add_theme_constant_override("separation", 2)
	_title_label = Label.new()
	_title_label.theme_type_variation = "SectionLabel"
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_title_label.mouse_filter = MOUSE_FILTER_IGNORE
	title_row.add_child(_title_label)
	titles.add_child(title_row)
	_subtitle_label = Label.new()
	_subtitle_label.theme_type_variation = "SecondaryLabel"
	_subtitle_label.mouse_filter = MOUSE_FILTER_IGNORE
	_subtitle_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	titles.add_child(_subtitle_label)
	title_button.add_child(titles)
	var file_menu := Commands.make_menu(["new", "open", "-", "save", "save_as", "-", "save_version", "show_version_history", "-", "export", "-", "close_tab"], _send)
	title_button.add_child(file_menu)
	title_button.pressed.connect(func(): _popup_below(file_menu, title_button))
	row.add_child(title_button)

	var minimize := ToolbarButton.new("sidebar", "Minimize UI (%s)" % Commands.shortcut_text("toggle_minimize"))
	minimize.pressed.connect(func(): set_minimized(true))
	row.add_child(minimize)
	return margin


func _build_right_header() -> Control:
	var margin := _header_margin()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	margin.add_child(row)
	_design_tab = _tab_button("Design", "design")
	row.add_child(_design_tab)
	_prototype_tab = _tab_button("Prototype", "prototype")
	row.add_child(_prototype_tab)
	_inspect_tab = _tab_button("Inspect", "inspect")
	_style_tab(_inspect_tab, true)
	_inspect_tab.visible = false
	row.add_child(_inspect_tab)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(spacer)
	var present := ToolbarButton.new("play", "Present (%s)" % Commands.shortcut_text("present"), Vector2(28, 32))
	present.pressed.connect(func(): _send("present"))
	row.add_child(present)
	_present_button = present
	_zoom_button = Button.new()
	_zoom_button.focus_mode = FOCUS_NONE
	_zoom_button.custom_minimum_size = Vector2(60, 32)
	_zoom_button.tooltip_text = "Zoom and view options"
	_zoom_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	for state_name in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb: StyleBoxFlat = UiTheme.box(Color(0, 0, 0, 0) if state_name == "normal" else UiTheme.HOVER, 6, 8, 4)
		sb.content_margin_right = 22
		_zoom_button.add_theme_stylebox_override(state_name, sb)
	_zoom_button.draw.connect(func():
		Icons.draw(_zoom_button, "chevron_down", Rect2(_zoom_button.size.x - 20, (_zoom_button.size.y - 12) * 0.5, 12, 12), UiTheme.TEXT_SECONDARY))
	row.add_child(_zoom_button)
	_view_menu = PopupMenu.new()
	_view_menu.hide_on_checkable_item_selection = false
	_view_menu.index_pressed.connect(func(i):
		var c = _view_menu.get_item_metadata(i)
		if c is String:
			_send(c))
	_zoom_button.add_child(_view_menu)
	_update_view_menu()
	_zoom_button.pressed.connect(func(): _popup_below(_view_menu, _zoom_button, true))
	return margin


func _tab_button(text: String, tab: String) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 32)
	b.theme_type_variation = "SectionLabel"
	b.pressed.connect(func(): set_right_tab(tab))
	_style_tab(b, tab == right_tab)
	return b


func _style_tab(b: Button, active: bool) -> void:
	var on := UiTheme.box(UiTheme.HOVER, 6, 8, 6)
	var off := UiTheme.box(Color(0, 0, 0, 0), 6, 8, 6)
	var hover := off
	b.add_theme_stylebox_override("normal", on if active else off)
	b.add_theme_stylebox_override("hover", on if active else hover)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)
	b.add_theme_color_override("font_color", UiTheme.TEXT if active else UiTheme.TEXT_SECONDARY)
	b.add_theme_color_override("font_hover_color", UiTheme.TEXT)


## Shows the Design or Prototype tab of the right panel. The canvas shows
## prototype connections while the Prototype tab is open.
func set_right_tab(tab: String) -> void:
	if tab == "inspect":
		return
	right_tab = "prototype" if tab == "prototype" else "design"
	if _design_scroll == null:
		return
	if state.dev_mode:
		# Dev Mode keeps the Inspect tab; the choice applies when it ends.
		return
	_design_scroll.visible = right_tab == "design"
	_prototype_scroll.visible = right_tab == "prototype"
	_style_tab(_design_tab, right_tab == "design")
	_style_tab(_prototype_tab, right_tab == "prototype")
	canvas.prototype_mode = right_tab == "prototype"


## Turns Dev Mode on or off: a read-only view of the file where the right
## panel inspects the selection (InspectPanel), clicks pick the layer under
## the pointer, hovering measures distances, and editing is switched off.
func set_dev_mode(on: bool) -> void:
	state.set_dev_mode(on)


func _on_dev_mode_changed() -> void:
	var on := state.dev_mode
	if on and history_open:
		# Version history (which can restore) belongs to the design view.
		show_history(false)
	if on:
		canvas.end_text_edit()
		canvas.end_crop_edit()
		canvas.finish_path_session()
		if _left_mode == "assets":
			_show_left("layers")
	canvas.dev_mode = on
	canvas.spacing_overlay_id = ""
	_design_tab.visible = not on
	_prototype_tab.visible = not on
	_inspect_tab.visible = on
	_inspect_scroll.visible = on
	if on:
		_design_scroll.visible = false
		_prototype_scroll.visible = false
		canvas.prototype_mode = false
		inspect.refresh()
	else:
		set_right_tab(right_tab)
	for c in _edit_tools:
		c.visible = not on
	_dev_toggle.on = on
	# Shrink or grow the tool bar around the tools it now shows.
	_toolbar.reset_size()
	_toolbar.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM, PRESET_MODE_MINSIZE, 16)
	_update_panels()
	canvas.queue_redraw()


func _update_view_menu() -> void:
	if _view_menu == null:
		return
	Commands.fill_menu(_view_menu, ["zoom_in", "zoom_out", "zoom_fit", "zoom_selection", "-", "zoom_50", "zoom_100", "zoom_200", "-", "toggle_pixel_grid", "toggle_layout_grids", "toggle_rulers", "toggle_outlines", "-", "toggle_snap_pixel", "toggle_snap_objects"])
	var checks := {"toggle_layout_grids": canvas.show_layout_grids if canvas else true, "toggle_snap_pixel": canvas.snap_to_pixel_grid if canvas else true, "toggle_snap_objects": canvas.snap_to_objects if canvas else true, "toggle_pixel_grid": canvas.show_pixel_grid if canvas else true, "toggle_rulers": canvas.show_rulers if canvas else false, "toggle_outlines": canvas.outline_mode if canvas else false}
	for i in _view_menu.item_count:
		var c = _view_menu.get_item_metadata(i)
		if c is String and checks.has(c):
			_view_menu.set_item_as_checkable(i, true)
			_view_menu.set_item_checked(i, checks[c])


func _build_toolbar() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.floating(UiTheme.PANEL, 13, 6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	panel.add_child(row)

	_move_button = ToolbarButton.new("move", "Move (V)")
	_move_button.accent = true
	_move_button.pressed.connect(func():
		state.set_tool(state.tool if state.tool in MOVE_TOOLS else AppState.Tool.MOVE))
	row.add_child(_move_button)
	var move_more := ToolbarButton.new("chevron_down", "Move tools", Vector2(16, 32))
	move_more.icon_size = 12
	row.add_child(move_more)
	var move_menu := Commands.make_menu(["tool_move", "tool_hand", "tool_scale"], _send)
	move_more.add_child(move_menu)
	move_more.pressed.connect(func(): _popup_above(move_menu, _move_button))

	_frame_button = ToolbarButton.new("frame", "Frame (F)")
	_frame_button.accent = true
	_frame_button.pressed.connect(func(): state.set_tool(state.last_region_tool))
	row.add_child(_frame_button)
	var frame_more := ToolbarButton.new("chevron_down", "Region tools", Vector2(16, 32))
	frame_more.icon_size = 12
	row.add_child(frame_more)
	_frame_menu = Commands.make_menu(["tool_frame", "tool_section", "tool_slice"], _send)
	for i in _frame_menu.item_count:
		_frame_menu.set_item_as_radio_checkable(i, true)
	var frame_menu := _frame_menu
	frame_more.add_child(frame_menu)
	frame_more.pressed.connect(func(): _popup_above(frame_menu, _frame_button))

	_shape_button = ToolbarButton.new("rect", "Rectangle (R)")
	_shape_button.accent = true
	_shape_button.pressed.connect(func(): state.set_tool(state.last_shape_tool))
	row.add_child(_shape_button)
	var shape_more := ToolbarButton.new("chevron_down", "Shape tools", Vector2(16, 32))
	shape_more.icon_size = 12
	row.add_child(shape_more)
	_shape_menu = Commands.make_menu(["tool_rect", "tool_line", "tool_arrow", "tool_ellipse", "tool_polygon", "tool_star"], _send)
	# The menu marks the shape the button currently shows.
	for i in _shape_menu.item_count:
		_shape_menu.set_item_as_radio_checkable(i, true)
	_shape_menu.add_separator()
	_shape_menu.add_item(Commands.label("tool_image"), -1, Commands.accel("tool_image"))
	_shape_menu.set_item_metadata(_shape_menu.item_count - 1, "tool_image")
	var shape_menu := _shape_menu
	shape_more.add_child(shape_menu)
	shape_more.pressed.connect(func(): _popup_above(shape_menu, _shape_button))

	_pen_button = ToolbarButton.new("pen", "Pen (P)")
	_pen_button.accent = true
	_pen_button.pressed.connect(func(): state.set_tool(_last_pen_tool))
	row.add_child(_pen_button)
	var pen_more := ToolbarButton.new("chevron_down", "Drawing tools", Vector2(16, 32))
	pen_more.icon_size = 12
	row.add_child(pen_more)
	var pen_menu := Commands.make_menu(["tool_pen", "tool_pencil"], _send)
	pen_more.add_child(pen_menu)
	pen_more.pressed.connect(func(): _popup_above(pen_menu, _pen_button))
	_text_button = ToolbarButton.new("text", "Text (T)")
	_text_button.accent = true
	_text_button.pressed.connect(func(): state.set_tool(AppState.Tool.TEXT))
	row.add_child(_text_button)

	_edit_tools = [_frame_button, frame_more, _shape_button, shape_more, _pen_button, pen_more, _text_button]

	var sep := VSeparator.new()
	sep.custom_minimum_size = Vector2(9, 0)
	row.add_child(sep)
	var actions := ToolbarButton.new("actions", "Actions (%s)" % Commands.shortcut_text("quick_actions"))
	actions.pressed.connect(func(): _send("quick_actions"))
	row.add_child(actions)
	var sep2 := VSeparator.new()
	sep2.custom_minimum_size = Vector2(9, 0)
	row.add_child(sep2)
	_dev_toggle = DevModeToggle.new()
	_dev_toggle.tooltip_text = "Dev Mode (%s)" % Commands.shortcut_text("toggle_dev_mode")
	_dev_toggle.pressed.connect(func(): _send("toggle_dev_mode"))
	row.add_child(_dev_toggle)
	return panel


func _build_mini_bar() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.floating(UiTheme.PANEL, 10, 4))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	panel.add_child(row)
	var menu_button := ToolbarButton.new("menu", "Main menu")
	var main_menu := _main_menu()
	menu_button.add_child(main_menu)
	menu_button.pressed.connect(func(): _popup_below(main_menu, menu_button))
	row.add_child(menu_button)
	_mini_title = Label.new()
	_mini_title.theme_type_variation = "SectionLabel"
	_mini_title.custom_minimum_size = Vector2(80, 0)
	row.add_child(_mini_title)
	var expand := ToolbarButton.new("sidebar", "Show UI (%s)" % Commands.shortcut_text("toggle_minimize"))
	expand.pressed.connect(func(): set_minimized(false))
	row.add_child(expand)
	panel.visible = false
	return panel


func _popup_below(menu: PopupMenu, anchor: Control, align_right := false) -> void:
	menu.reset_size()
	var pos := anchor.get_screen_position() + Vector2(0, anchor.size.y + 4)
	if align_right:
		pos.x += anchor.size.x - menu.get_contents_minimum_size().x
	menu.popup(Rect2i(Vector2i(pos), Vector2i.ZERO))


func _popup_above(menu: PopupMenu, anchor: Control) -> void:
	menu.reset_size()
	var pos := anchor.get_screen_position() - Vector2(0, menu.get_contents_minimum_size().y + 12)
	menu.popup(Rect2i(Vector2i(pos), Vector2i.ZERO))


func _show_context_menu(screen_position: Vector2) -> void:
	var items := ["paste", "-", "select_all", "-", "zoom_fit"]
	if state.dev_mode:
		items = ["select_all", "-", "zoom_fit"]
		if not state.selection.is_empty():
			var copy_as := ["copy_as_text"] if state.can_copy_as_text() else []
			items = ["copy", ["Copy as", copy_as + ["copy_as_css", "copy_as_svg", "copy_as_png"]], "-", "select_parent", "zoom_selection", "-", "zoom_fit"]
	elif not state.selection.is_empty():
		items = ["copy", "cut", "paste"]
		if state.clipboard_has_layers():
			items.append("paste_over_selection")
		items += [Commands.copy_paste_as(state.can_copy_as_text()), "-", "duplicate", "delete", "rename", "-", "frame_selection", "group"]
		if state.get_selected_nodes().any(func(n): return n.is_container()):
			items.append("ungroup")
		if state.can_use_as_mask():
			items.append("release_mask" if state.get_selected_nodes().all(func(n): return n.is_mask) else "use_as_mask")
		items.append("wrap_in_section")
		items.append("add_auto_layout")
		if state.get_selected_nodes().any(func(n): return n.has_auto_layout()):
			items.append("remove_auto_layout")
		var selected := state.get_selected_nodes()
		var linked := []
		if state.can_create_component():
			linked.append("create_component")
		if state.can_combine_as_variants() and selected.size() > 1:
			linked.append("combine_as_variants")
		if state.can_add_variant():
			linked.append("add_variant")
		if selected.size() == 1 and state.get_main_component(selected[0]) != null and selected[0].is_instance():
			linked.append("go_to_main")
		if selected.any(func(n): return state.has_overrides(n.id) and (n.is_instance() or state.document.is_inside_instance(n.id))):
			linked.append("reset_overrides")
		if selected.any(func(n): return n.is_instance() and not state.document.is_inside_instance(n.id)):
			linked.append("detach_instance")
		if not linked.is_empty():
			items += ["-"] + linked
		items.append("-")
		if state.can_boolean():
			items += ["boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude"]
		items.append("flatten")
		items += ["-", "bring_to_front", "bring_forward", "send_backward", "send_to_back", "-", "flip_horizontal", "flip_vertical", "-", "toggle_visible", "toggle_lock"]
	Commands.fill_menu(_context_menu, items, _send)
	_context_menu.reset_size()
	_context_menu.popup(Rect2i(Vector2i(screen_position), Vector2i.ZERO))


# --- Panels -----------------------------------------------------------------

var _left_mode := "layers"
var _left_collapsed := false


func _rail_pressed(mode: String) -> void:
	if mode == _left_mode and not _left_collapsed:
		# Clicking the active item collapses the panel, like other rails.
		_left_collapsed = true
		if layers.is_searching():
			layers.show_search(false)
	else:
		_show_left(mode)
		return
	_update_panels()


func _show_left(mode: String) -> void:
	_left_mode = mode
	_left_collapsed = false
	if minimized:
		set_minimized(false)
	layers.show_search(mode == "find")
	_update_panels()


## Ctrl+R: renames one selected layer in place in the layers panel, or
## opens the bulk rename dialog for several.
func rename_selection() -> void:
	var ids := state.selection.filter(func(id): return state.document.get_node_by_id(id) != null)
	if ids.is_empty():
		return
	if ids.size() == 1:
		if _left_collapsed or _left_mode != "layers":
			_show_left("layers")
		layers.start_rename.call_deferred(ids[0])
		return
	if rename_dialog == null:
		rename_dialog = BulkRenameDialog.new(state)
		add_child(rename_dialog)
	rename_dialog.open(ids)


## Selects the main component of the selected instance (opening its page)
## and brings it into view.
func go_to_main_component() -> void:
	if state.go_to_main_component():
		canvas.zoom_to_selection()


func set_minimized(on: bool) -> void:
	minimized = on
	_update_panels()


func _update_panels() -> void:
	if _rail == null:
		return
	var docked := not minimized and not ui_hidden
	_rail.visible = docked
	_rail_sep.visible = docked
	_left_panel.visible = docked and not _left_collapsed
	_left_sep.visible = _left_panel.visible
	_left_splitter.visible = _left_panel.visible
	# While minimized, the design panel comes back whenever something is selected.
	var show_right := not ui_hidden and (not minimized or not state.selection.is_empty())
	_right_panel.visible = show_right
	_right_sep.visible = show_right
	_right_splitter.visible = show_right
	_mini_bar.visible = minimized and not ui_hidden
	_toolbar.visible = not ui_hidden and preview_state == null
	if _preview_bar:
		_preview_bar.visible = not ui_hidden
	_right_box.visible = not history_open
	history_panel.visible = history_open
	_rail_layers.active = docked and not _left_collapsed and _left_mode == "layers"
	_rail_find.active = docked and not _left_collapsed and _left_mode == "find"
	_rail_assets.active = docked and not _left_collapsed and _left_mode == "assets"
	for section in _file_sections:
		section.visible = _left_mode != "assets" and preview_state == null
	assets.visible = _left_mode == "assets" and preview_state == null


func _update_tool_buttons() -> void:
	var t := state.tool
	# The move button shows the move tool in use (Move, Hand or Scale).
	var move_tool := t if t in MOVE_TOOLS else AppState.Tool.MOVE
	var move_command := "tool_" + AppState.tool_icon(move_tool)
	_move_button.icon_name = AppState.tool_icon(move_tool)
	_move_button.tooltip_text = "%s (%s)" % [Commands.label(move_command), Commands.shortcut_text(move_command)]
	_move_button.active = t in MOVE_TOOLS
	var shape := state.last_shape_tool
	var shape_command := "tool_" + AppState.tool_icon(shape)
	_shape_button.icon_name = AppState.tool_icon(shape)
	var keys := Commands.shortcut_text(shape_command)
	_shape_button.tooltip_text = Commands.label(shape_command) + (" (%s)" % keys if keys != "" else "")
	for i in _shape_menu.item_count:
		_shape_menu.set_item_checked(i, _shape_menu.get_item_metadata(i) == shape_command)
	if t == AppState.Tool.PEN or t == AppState.Tool.PENCIL:
		_last_pen_tool = t
	var pencil := _last_pen_tool == AppState.Tool.PENCIL
	_pen_button.icon_name = "pencil" if pencil else "pen"
	_pen_button.tooltip_text = "Pencil (Shift+P)" if pencil else "Pen (P)"
	_pen_button.active = t == AppState.Tool.PEN or t == AppState.Tool.PENCIL
	_shape_button.active = t in AppState.SHAPE_TOOLS or t == AppState.Tool.IMAGE
	var region := state.last_region_tool
	var region_command := "tool_" + AppState.tool_icon(region)
	_frame_button.icon_name = AppState.tool_icon(region)
	_frame_button.tooltip_text = "%s (%s)" % [Commands.label(region_command), Commands.shortcut_text(region_command)]
	for i in _frame_menu.item_count:
		_frame_menu.set_item_checked(i, _frame_menu.get_item_metadata(i) == region_command)
	_frame_button.active = t in AppState.REGION_TOOLS
	_text_button.active = t == AppState.Tool.TEXT


func _update_zoom_label() -> void:
	_zoom_button.text = "%d%%" % roundi((preview_canvas if preview_canvas else canvas).zoom * 100.0)


func _on_file_state_changed() -> void:
	_title_label.text = state.get_document_title()
	_mini_title.text = state.get_document_title()
	var where := "Local file" if state.file_path == "" else state.file_path.get_base_dir().get_file()
	_subtitle_label.text = where
	_subtitle_label.tooltip_text = state.file_path
	title_changed.emit()


# --- Version history --------------------------------------------------------

## Opens or closes the version history in the right sidebar. Closing it
## returns to the current version.
func show_history(on: bool) -> void:
	if not on:
		exit_preview()
	history_open = on
	if on:
		if minimized:
			set_minimized(false)
		history_panel.select(previewing_id)
	_update_panels()


## Ctrl+Alt+S: asks for a title and description, then saves a named version.
func open_save_version_dialog() -> void:
	version_dialog.open("", "Save to version history")


func _on_version_info(id: String, title: String, description: String) -> void:
	if id == "":
		state.save_version(title, description)
		if not history_open:
			show_history(true)
	else:
		state.set_version_info(id, title, description)
		_update_preview_title()


func _on_version_action(id: String, action: String) -> void:
	var v := state.history.get_version(id)
	if v.is_empty():
		return
	match action:
		"edit_info":
			var named: bool = v["kind"] == VersionHistory.KIND_NAMED
			version_dialog.open(id, "Edit version info" if named else "Name this version", v["title"] if named else "", v["description"])
		"restore":
			restore_version(id)
		"duplicate":
			duplicate_version(id)
		"delete_info":
			state.set_version_info(id, "", "")
			_update_preview_title()


## Replaces the document with version `id` and returns to editing it.
func restore_version(id: String) -> void:
	exit_preview()
	if state.restore_version(id):
		history_panel.select("")
		canvas._restore_page_view()


## Opens version `id` as a new untitled file in its own tab.
func duplicate_version(id: String) -> void:
	var data := state.history.get_document(id)
	if not data.is_empty():
		duplicate_requested.emit(data, "%s (copy)" % state.get_document_title())


## Shows version `id` read-only on the canvas ("" returns to the current
## version).
func preview_version(id: String) -> void:
	if id == "" or state.history.get_version(id).is_empty():
		exit_preview()
		history_panel.select("")
		return
	var data := state.history.get_document(id)
	if data.is_empty():
		return
	canvas.finish_path_session()
	canvas.end_text_edit()
	_close_preview()
	preview_state = AppState.new()
	preview_state.name = "PreviewState"
	preview_state._autosave_timer.autostart = false
	add_child(preview_state)
	preview_state._autosave_timer.stop()
	if preview_state.document.load_dict(data) != OK:
		_close_preview()
		return
	# Keep the view: open the same page, where it was, if the version has it.
	for page in preview_state.document.pages:
		var mine := state.document.get_page(page.id)
		if mine and mine.has_view:
			page.has_view = true
			page.view_zoom = mine.view_zoom
			page.view_pan = mine.view_pan
	if preview_state.document.get_page(state.document.current_page.id):
		preview_state.document.set_current_page(state.document.current_page.id)
	# Anything that would edit the copy is undone at once.
	var guard := preview_state.undo_redo
	guard.version_changed.connect(func():
		if guard.has_undo():
			_revert_preview_edit.call_deferred())
	previewing_id = id

	preview_canvas = CanvasView.new()
	preview_canvas.name = "PreviewCanvas"
	preview_canvas.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	preview_canvas.view_only = true
	preview_canvas._centered = true
	preview_canvas.setup(preview_state)
	preview_canvas.shortcut_handler = func(e): return shortcut_handler.call(e) if shortcut_handler.is_valid() else preview_key(e)
	_center.add_child(preview_canvas)
	_center.move_child(preview_canvas, canvas.get_index() + 1)
	canvas.visible = false
	preview_canvas._restore_page_view()
	preview_canvas.view_changed.connect(_update_zoom_label)

	_preview_left = VBoxContainer.new()
	_preview_left.size_flags_vertical = SIZE_EXPAND_FILL
	_preview_left.add_theme_constant_override("separation", 0)
	var preview_pages := PagesPanel.new()
	_preview_left.add_child(preview_pages)
	_preview_left.add_child(HSeparator.new())
	var preview_layers := LayersPanel.new()
	preview_layers.size_flags_vertical = SIZE_EXPAND_FILL
	_preview_left.add_child(preview_layers)
	_left_box.add_child(_preview_left)
	preview_pages.setup(preview_state)
	preview_layers.setup(preview_state)

	_build_preview_bar()
	history_open = true
	history_panel.select(id)
	_update_panels()
	preview_canvas.grab_focus.call_deferred()


func _revert_preview_edit() -> void:
	if preview_state == null:
		return
	var guard := preview_state.undo_redo
	while guard.has_undo():
		guard.undo()
	guard.clear_history()


## Leaves the preview and shows the current document again.
func exit_preview() -> void:
	if preview_state == null:
		return
	_close_preview()
	history_panel.select("")
	_update_panels()
	canvas.grab_focus.call_deferred()


func _close_preview() -> void:
	previewing_id = ""
	canvas.visible = true
	for item in [preview_canvas, _preview_left, _preview_bar, preview_state]:
		if item and is_instance_valid(item):
			item.get_parent().remove_child(item)
			item.queue_free()
	preview_canvas = null
	_preview_left = null
	_preview_bar = null
	_preview_title = null
	preview_state = null
	if _zoom_button:
		_update_zoom_label()


func _build_preview_bar() -> void:
	_preview_bar = PanelContainer.new()
	_preview_bar.name = "PreviewBar"
	_preview_bar.add_theme_stylebox_override("panel", UiTheme.floating(UiTheme.PANEL, 13, 6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_preview_bar.add_child(row)
	var icon := ToolbarButton.new("history", "", Vector2(28, 32))
	icon.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(icon)
	_preview_title = Label.new()
	_preview_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_preview_title.custom_minimum_size = Vector2(120, 0)
	row.add_child(_preview_title)
	var restore := Button.new()
	restore.name = "Restore"
	restore.text = "Restore"
	restore.focus_mode = FOCUS_NONE
	restore.tooltip_text = "Restore this version"
	for st in ["normal", "hover", "pressed"]:
		restore.add_theme_stylebox_override(st, UiTheme.box(UiTheme.ACCENT.darkened(0.08 if st != "normal" else 0.0), 6, 12, 6))
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		restore.add_theme_color_override(c, Color.WHITE)
	restore.pressed.connect(func(): restore_version(previewing_id))
	row.add_child(restore)
	var done := Button.new()
	done.name = "Done"
	done.text = "Back to current"
	done.focus_mode = FOCUS_NONE
	done.tooltip_text = "Edit the current version (Esc)"
	done.pressed.connect(func():
		exit_preview())
	row.add_child(done)
	_center.add_child(_preview_bar)
	_preview_bar.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM, PRESET_MODE_MINSIZE, 16)
	_preview_bar.grow_horizontal = GROW_DIRECTION_BOTH
	_preview_bar.grow_vertical = GROW_DIRECTION_BEGIN
	_update_preview_title()


func _update_preview_title() -> void:
	if _preview_title == null:
		return
	var v := state.history.get_version(previewing_id)
	if v.is_empty():
		return
	_preview_title.text = state.version_label(v)
	_preview_title.tooltip_text = VersionHistory.format_time(float(v["time"]))


## Keys while previewing: Space pans, view commands and copy work, Esc
## clears the selection and then returns to the current version.
func preview_key(k: InputEventKey) -> bool:
	if preview_canvas == null:
		return false
	if k.keycode == KEY_SPACE and not k.is_command_or_control_pressed():
		preview_canvas.set_space_held(k.pressed)
		return true
	if not k.pressed:
		return false
	var command := Commands.for_event(k)
	if command == "":
		return false
	_run_preview_command(command)
	return true


func _run_preview_command(command: String) -> void:
	if not command in PREVIEW_COMMANDS:
		return
	var ps := preview_state
	match command:
		"copy":
			ps.copy_selected()
		"select_all":
			ps.select_all()
		"select_parent":
			ps.select_parent()
		"select_children":
			ps.select_children()
		"deselect":
			if not ps.selection.is_empty():
				ps.clear_selection()
			else:
				exit_preview()
		"zoom_in":
			preview_canvas.zoom_in()
		"zoom_out":
			preview_canvas.zoom_out()
		"zoom_fit":
			preview_canvas.zoom_to_fit()
		"zoom_selection":
			preview_canvas.zoom_to_selection()
		"zoom_50":
			preview_canvas.set_zoom_centered(0.5)
		"zoom_100":
			preview_canvas.set_zoom_centered(1.0)
		"zoom_200":
			preview_canvas.set_zoom_centered(2.0)
		"toggle_minimize":
			set_minimized(not minimized)
		"toggle_ui":
			ui_hidden = not ui_hidden
			_update_panels()
		"previous_page":
			ps.switch_page_by_offset(-1)
		"next_page":
			ps.switch_page_by_offset(1)
		"show_version_history":
			show_history(true)


## The state that exports and copies come from: the previewed version while
## one is shown, otherwise the document.
func view_state() -> AppState:
	return preview_state if preview_state else state
