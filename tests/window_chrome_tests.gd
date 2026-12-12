extends RefCounted
## Tests for the window header: the tab strip as title bar (insets, window
## buttons, drag space, overflow), the tab menu, the tab right-click
## commands, reopening closed tabs and the window shortcuts. The headless
## display only has the "native" style, so the custom style is tried on a
## tab strip of its own with WindowChrome.forced_style. Run from
## run_tests.gd, which passes itself in for check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _key_event(keycode: Key, ctrl := false, shift := false, alt := false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	ev.ctrl_pressed = ctrl
	ev.command_or_control_autoremap = ctrl
	ev.shift_pressed = shift
	ev.alt_pressed = alt
	return ev


func run() -> void:
	_test_shortcuts()


func run_ui() -> void:
	t._current = "window header UI"
	print("• window header UI")
	await _test_native_header()
	await _test_custom_header()
	await _test_tabs()


func _test_shortcuts() -> void:
	t._current = "window shortcuts"
	print("• window shortcuts")
	check_eq(Commands.for_event(_key_event(KEY_T, true, true)), "reopen_closed_tab", "Ctrl+Shift+T reopens a closed tab")
	check_eq(Commands.for_event(_key_event(KEY_T)), "tool_text", "T is still the text tool")
	if OS.get_name() != "macOS":
		check_eq(Commands.for_event(_key_event(KEY_F11)), "toggle_fullscreen", "F11 toggles full screen")
		check_eq(Commands.shortcut_text("toggle_fullscreen"), "F11", "full screen shortcut text")
	for c in ["reopen_closed_tab", "close_other_tabs", "close_all_tabs", "show_tab_menu", "toggle_fullscreen"]:
		check(Commands.WINDOW_COMMANDS.has(c), "%s works from Home and old versions" % c)
		check(Commands.allowed_in_dev_mode(c), "%s works in Dev Mode" % c)
	check(EditorWorkspace.menu_entries()[0][1].has("reopen_closed_tab"), "File menu has Reopen closed tab")


func _main() -> Control:
	t.root.size = Vector2i(1440, 900)
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	return main


func _test_native_header() -> void:
	var main := _main()
	await t.process_frame
	await t.process_frame
	var chrome: WindowChrome = main.chrome
	var bar: FileTabBar = main._tabs
	check_eq(chrome.style, WindowChrome.STYLE_NATIVE, "headless runs keep the native title bar")
	check(not chrome.shows_window_buttons(), "no drawn window buttons with the native title bar")
	check_eq(bar.left_inset(), 0.0, "no room kept for traffic lights")
	check_eq(bar.content_right(), bar.size.x, "the strip uses its whole width")
	check_eq(chrome.resize_handle_count(), 0, "no resize handles with a native frame")
	var controls := main.get_children().filter(func(c): return c is Control)
	check_eq(controls.back(), chrome, "the chrome sits above the rest of the window")
	main.queue_free()
	await t.process_frame


func _test_custom_header() -> void:
	WindowChrome.forced_style = WindowChrome.STYLE_CUSTOM
	var host := Control.new()
	host.size = Vector2(1000, 600)
	t.root.add_child(host)
	var chrome := WindowChrome.new()
	var bar := FileTabBar.new()
	bar.size = Vector2(1000, FileTabBar.HEIGHT)
	host.add_child(bar)
	host.add_child(chrome)
	bar.chrome = chrome
	await t.process_frame
	WindowChrome.forced_style = ""
	check_eq(chrome.style, WindowChrome.STYLE_CUSTOM, "custom style forced")
	check(chrome.shows_window_buttons(), "custom style draws its own window buttons")
	var controls: WindowControls = bar._controls
	check(controls.visible, "window buttons shown in the strip")
	check_eq(bar.content_right(), 1000.0 - WindowControls.BUTTON_WIDTH * 3, "tabs stop before the window buttons")
	check(bar._menu_rect().end.x <= bar.content_right(), "tab menu button sits left of the window buttons")
	check_eq(chrome.resize_handle_count(), 12, "resize handles along every edge and corner")
	check_eq(controls._get_tooltip(Vector2(WindowControls.BUTTON_WIDTH * 2.5, 10)), "Close", "close is the rightmost button")
	check_eq(controls._get_tooltip(Vector2(WindowControls.BUTTON_WIDTH * 0.5, 10)), "Minimize", "minimize is the leftmost button")
	var closed := [false]
	chrome.close_requested.connect(func(): closed[0] = true)
	controls.press("close")
	check(closed[0], "the close button asks the app to close (which checks for unsaved files)")

	# Empty strip space moves the window; tabs, Home and buttons don't.
	bar.set_tabs([{"title": "A"}, {"title": "B"}], 0)
	check(bar.is_drag_space(Vector2(bar._new_rect().end.x + 20, 20)), "space after the new-tab button moves the window")
	check(not bar.is_drag_space(bar._tab_rect(0).get_center()), "a tab doesn't move the window")
	check(not bar.is_drag_space(bar._home_rect().get_center()), "Home doesn't move the window")
	check(not bar.is_drag_space(Vector2(990, 20)), "window buttons don't move the window")

	# Lots of tabs: they shrink, then scroll to keep the current one in view,
	# and room to drag the window is always left.
	var many := []
	for i in 30:
		many.append({"title": "File %d" % i})
	bar.set_tabs(many, 29)
	check(bar.is_overflowing(), "30 tabs don't all fit")
	check(bar.is_tab_visible(29), "the current tab is scrolled into view")
	check(not bar.is_tab_visible(0), "the first tab is out of view")
	check_eq(bar._tab_width(), FileTabBar.TAB_MIN_WIDTH, "crowded tabs shrink to the minimum width")
	var gap := bar._menu_rect().position.x - bar._new_rect().end.x
	check(gap >= FileTabBar.DRAG_SPACE, "space to drag the window is kept with many tabs (%s)" % gap)
	bar.set_tabs(many, 0)
	check(bar.is_tab_visible(0), "selecting the first tab scrolls back")
	host.queue_free()
	await t.process_frame


func _test_tabs() -> void:
	var main := _main()
	await t.process_frame
	await t.process_frame
	var dir := ProjectSettings.globalize_path("user://window_chrome_tests")
	DirAccess.make_dir_recursive_absolute(dir)
	var paths := []
	for i in 3:
		var ws: EditorWorkspace = main.active() if i == 0 else main.new_tab()
		var path := dir.path_join("tab_%d.%s" % [i, DesignDocument.FILE_EXTENSION])
		check_eq(ws.state.save_file(path), OK, "saved tab %d" % i)
		paths.append(path)
	main.new_tab() # one untitled tab
	check_eq(main.workspaces.size(), 4, "four tabs open")

	# Tab menu lists open tabs, filters by search, and switches tabs.
	main.show_tab_menu()
	var menu: TabMenu = main._tab_menu
	check(menu.visible, "tab menu opens")
	check_eq(menu.rows.size(), 4, "tab menu lists the open tabs")
	menu.search.text = "tab_1"
	menu.search.text_changed.emit(menu.search.text)
	check_eq(menu.rows.size(), 1, "search narrows the list")
	menu.search.text_submitted.emit(menu.search.text)
	check_eq(main.current_index, 1, "Enter switches to the matching tab")
	check(not menu.visible, "the menu closes after choosing")

	# Close, then reopen with Ctrl+Shift+T.
	main.close_tab(1)
	check_eq(main.workspaces.size(), 3, "tab closed")
	check_eq(main.recently_closed.size(), 1, "closed file remembered")
	check(t._key(main, KEY_T, true, true), "Ctrl+Shift+T handled")
	check_eq(main.workspaces.size(), 4, "closed tab reopened")
	check_eq(main.active().state.file_path, paths[1], "the reopened tab has the closed file")
	check(main.recently_closed.is_empty(), "reopened file leaves the closed list")

	# The tab menu offers recently closed files too.
	main.close_tab(0)
	main.show_tab_menu()
	check_eq(menu.rows.back(), ["closed", 0], "closed files are listed after open tabs")
	menu.choose("closed", 0)
	check_eq(main.active().state.file_path, paths[0], "choosing a closed file reopens it")

	# Right-click menu: close other tabs, close all tabs.
	main._show_tab_context(0, Vector2(100, 20))
	check(main._tab_context.visible, "right-click on a tab opens its menu")
	check_eq(main._tab_context.get_item_metadata(1), "close_other_tabs", "menu offers Close other tabs")
	main._tab_context.hide()
	var keep: EditorWorkspace = main.workspaces[0]
	main.close_other_tabs(0)
	check_eq(main.workspaces.size(), 1, "close other tabs leaves one")
	check_eq(main.active(), keep, "the right-clicked tab stays")
	main.run_command("close_all_tabs")
	check(main.workspaces.is_empty(), "close all tabs")
	check(main._home.visible, "Home shows once every tab is closed")
	check_eq(main.recently_closed.size(), 3, "every saved file can come back (the untitled one can't)")
	# Window commands still work from Home.
	check(t._key(main, KEY_T, true, true), "Ctrl+Shift+T works from Home")
	check_eq(main.workspaces.size(), 1, "reopened from Home")

	# Unsaved tabs: one question for the lot.
	var a: EditorWorkspace = main.new_tab()
	a.state.add_new_nodes([DesignNode.create(DesignNode.TYPE_RECT)], "Add")
	main.close_all_tabs()
	check(main._confirm.visible, "closing unsaved tabs asks first")
	check_eq(main.workspaces.size(), 2, "nothing closes before the answer")
	main._confirm.hide()
	main._confirm.confirmed.emit()
	check(main.workspaces.is_empty(), "discard closes them all")

	main.queue_free()
	await t.process_frame
	for p in paths:
		DirAccess.remove_absolute(p)
