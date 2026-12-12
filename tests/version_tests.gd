extends RefCounted
## Tests for version history. Run from run_tests.gd, which passes itself in
## for check() and friends.

var t # the test runner (tests/run_tests.gd)
var _now := 1000000.0


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _history() -> VersionHistory:
	var h := VersionHistory.new()
	h.clock = func() -> float: return _now
	return h


func _doc_with(names: Array) -> DesignDocument:
	var doc := DesignDocument.new()
	for n in names:
		var r := DesignNode.create(DesignNode.TYPE_RECT)
		r.name = n
		r.size = Vector2(10, 10)
		doc.add_node(r)
	return doc


func _names(data: Dictionary) -> Array:
	var doc := DesignDocument.new()
	if doc.load_dict(data) != OK:
		return ["<unreadable>"]
	return doc.nodes.map(func(n): return n.name)


func _temp(file: String) -> String:
	var dir := OS.get_user_data_dir().path_join("version_tests")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir.path_join(file)


func run() -> void:
	_test_autosave_windows()
	_test_named_versions()
	_test_images_and_files()
	_test_state_files()
	_test_restore_and_duplicate()
	_test_shortcut()


func _test_autosave_windows() -> void:
	var h := _history()
	var a := _doc_with(["A"]).to_dict()
	var v := h.autosave(a)
	check_eq(h.versions.size(), 1, "the first checkpoint is recorded")
	check_eq(v["kind"], VersionHistory.KIND_AUTO, "as an autosave")
	check_eq(_names(h.get_document(v["id"])), ["A"], "holding the document")
	_now += 60
	h.autosave(a)
	check_eq(h.versions.size(), 1, "an unchanged document adds nothing")
	var page_switched := a.duplicate()
	page_switched["current_page"] = "elsewhere"
	check(not h.differs_from_latest(page_switched), "switching pages is not a change")
	var b := _doc_with(["A", "B"]).to_dict()
	h.autosave(b)
	check_eq(h.versions.size(), 1, "a change inside the 30 minute window replaces the autosave")
	check_eq(_names(h.get_document(h.latest()["id"])), ["A", "B"], "with the newer state")
	check_eq(h.latest()["time"], _now, "and its time")
	_now += VersionHistory.AUTOSAVE_WINDOW
	h.autosave(_doc_with(["C"]).to_dict())
	check_eq(h.versions.size(), 2, "after the window a new autosave starts")
	_now += 10
	h.autosave(_doc_with(["D"]).to_dict(), "Before restoring", true)
	check_eq(h.versions.size(), 3, "forced checkpoints are always added")
	_now += 10
	h.autosave(_doc_with(["E"]).to_dict())
	check_eq(h.versions.size(), 4, "a checkpoint with a note is never replaced")
	check_eq(h.newest_first()[0]["id"], h.latest()["id"], "newest first lists the latest version first")

	var many := _history()
	for i in VersionHistory.MAX_AUTOSAVES + 5:
		_now += VersionHistory.AUTOSAVE_WINDOW
		many.autosave(_doc_with([str(i)]).to_dict())
		if i == 2:
			many.add_named(_doc_with(["kept"]).to_dict(), "Keep me")
	var autos := many.versions.filter(func(x): return x["kind"] == VersionHistory.KIND_AUTO)
	check_eq(autos.size(), VersionHistory.MAX_AUTOSAVES, "old autosaves are dropped past the limit")
	check_eq(_names(many.get_document(autos[0]["id"])), ["5"], "the oldest ones go first")
	check(many.versions.any(func(x): return x["title"] == "Keep me"), "named versions are kept")


func _test_named_versions() -> void:
	var h := _history()
	var v := h.add_named(_doc_with(["A"]).to_dict(), "  Hand-off  ", " Ready for review ")
	check_eq(v["title"], "Hand-off", "titles are trimmed")
	check_eq(v["description"], "Ready for review", "descriptions are trimmed")
	h.add_named(_doc_with(["A"]).to_dict(), "Same again")
	check_eq(h.versions.size(), 2, "a named version is added even if nothing changed")
	var untitled := h.add_named(_doc_with(["A"]).to_dict(), "")
	check_eq(untitled["title"], VersionHistory.format_time(untitled["time"]), "an untitled version is named after its time")
	check(VersionHistory.format_time(0).contains("1970") or VersionHistory.format_time(0).contains("1969"), "times show the year")

	_now += 5
	var auto := h.autosave(_doc_with(["B"]).to_dict())
	h.set_info(auto["id"], "Named later", "")
	check_eq(auto["kind"], VersionHistory.KIND_NAMED, "naming an autosave makes it a named version")
	h.set_info(auto["id"], "Renamed", "With notes")
	check_eq([auto["title"], auto["description"]], ["Renamed", "With notes"], "editing version info")
	h.set_info(auto["id"], "", "")
	check_eq(auto["kind"], VersionHistory.KIND_AUTO, "deleting version info turns it back into an autosave")
	_now += 5
	h.autosave(_doc_with(["C"]).to_dict())
	check_eq(_names(h.get_document(auto["id"])), ["B"], "and it is not replaced by later autosaves")
	check(h.get_document("missing").is_empty(), "a missing version has no document")


func _test_images_and_files() -> void:
	var doc := _doc_with(["Photo"])
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	var key := doc.add_image(img.save_png_to_buffer())
	var paint := Paint.image(key)
	doc.nodes[0].fills = [paint]
	var h := _history()
	var v1 := h.autosave(doc.to_dict())
	check(h.images.has(key), "images go into the shared pool")
	_now += VersionHistory.AUTOSAVE_WINDOW
	h.autosave(_doc_with(["Plain"]).to_dict())
	check_eq(h.images.size(), 1, "the pool holds each image once")
	var restored := DesignDocument.new()
	check_eq(restored.load_dict(h.get_document(v1["id"])), OK, "a version with images loads")
	check(restored.has_image(key), "with its image")
	var latest_doc := h.get_document(h.latest()["id"])
	check((latest_doc["images"] as Dictionary).is_empty(), "versions only carry the images they use")

	var path := _temp("history_roundtrip.history")
	check_eq(h.save_to_file(path), OK, "history saves")
	var back := _history()
	check_eq(back.load_from_file(path), OK, "history loads")
	check_eq(back.versions.size(), 2, "with every version")
	check_eq(back.versions.map(func(x): return x["id"]), h.versions.map(func(x): return x["id"]), "in order")
	check_eq(_names(back.get_document(v1["id"])), ["Photo"], "documents survive the round trip")
	var again := DesignDocument.new()
	again.load_dict(back.get_document(v1["id"]))
	check(again.has_image(key), "and so do images")
	# The pool drops images no version uses when saving.
	back.versions.remove_at(0)
	back.save_to_file(path)
	back.load_from_file(path)
	check(back.images.is_empty(), "unused images are dropped from the file")

	var missing := _history()
	check_eq(missing.load_from_file(_temp("no_such.history")), OK, "a missing history file is an empty history")
	check(missing.is_empty(), "with no versions")
	var bad := FileAccess.open(_temp("bad.history"), FileAccess.WRITE)
	bad.store_string("not json at all")
	bad.close()
	check(missing.load_from_file(_temp("bad.history")) != OK, "a broken history file is rejected")
	check_eq(missing.load_dict({"format": "something else"}), ERR_FILE_UNRECOGNIZED, "other formats are rejected")


func _test_state_files() -> void:
	var path := _temp("design.gdesign")
	var sidecar := VersionHistory.sidecar_path(path)
	DirAccess.remove_absolute(sidecar)
	check_eq(sidecar, path + ".history", "history sits next to the file")
	var s: AppState = t._state()
	s.history.clock = func() -> float: return _now
	s.add_new_nodes([t._rect(0, 0, 50, 50)], "Add")
	check_eq(s.save_file(path), OK, "the file saves")
	check(FileAccess.file_exists(sidecar), "and writes its history")
	check_eq(s.history.versions.size(), 1, "saving records an autosave")
	var text := FileAccess.get_file_as_string(path)
	check(not text.contains(VersionHistory.FORMAT), "the design file itself holds no history")
	s.save_version("First draft", "Just a square")
	check_eq(s.history.versions.size(), 2, "Ctrl+Alt+S adds a named version")

	var other: AppState = t._state()
	check_eq(other.open_file(path), OK, "the file opens")
	check_eq(other.history.versions.size(), 2, "with its history")
	check_eq(other.history.latest()["title"], "First draft", "including named versions")

	# A file with no history (saved before this feature) opens as before.
	DirAccess.remove_absolute(sidecar)
	var old: AppState = t._state()
	check_eq(old.open_file(path), OK, "files without history still open")
	check(old.history.is_empty(), "with an empty history")
	# A broken history file does not stop the file from opening.
	var bad := FileAccess.open(sidecar, FileAccess.WRITE)
	bad.store_string("{broken")
	bad.close()
	var broken: AppState = t._state()
	check_eq(broken.open_file(path), OK, "a broken history does not block opening")
	check(broken.history.is_empty(), "it just starts an empty history")

	# Autosave checkpoints while working.
	var w: AppState = t._state()
	w.history.clock = func() -> float: return _now
	w.autosave_if_due()
	check(w.history.is_empty(), "no checkpoint before any change")
	w.add_new_nodes([t._rect(0, 0, 10, 10)], "Add")
	w.autosave_if_due()
	check_eq(w.history.versions.size(), 1, "the first change is checkpointed")
	w.add_new_nodes([t._rect(20, 0, 10, 10)], "Add")
	_now += 60
	w.autosave_if_due()
	check_eq(w.history.versions.size(), 1, "not again within 30 minutes")
	_now += VersionHistory.AUTOSAVE_WINDOW
	w.autosave_if_due()
	check_eq(w.history.versions.size(), 2, "but after them")
	check_eq(_names(w.history.get_document(w.history.latest()["id"])).size(), 2, "with the latest state")
	for st in [s, other, old, broken, w]:
		st.queue_free()


func _test_restore_and_duplicate() -> void:
	var path := _temp("restore.gdesign")
	DirAccess.remove_absolute(VersionHistory.sidecar_path(path))
	var s: AppState = t._state()
	s.history.clock = func() -> float: return _now
	var r: DesignNode = t._rect(0, 0, 50, 50)
	r.name = "Original"
	s.add_new_nodes([r], "Add")
	s.save_file(path)
	var named := s.save_version("V1")
	s.set_props([r.id], {"x": 200.0}, "Move")
	s.add_new_nodes([t._rect(300, 0, 10, 10)], "Add")
	check(s.undo_redo.has_undo(), "edits are undoable before restoring")
	var before_count := s.history.versions.size()
	_now += 10
	check(s.restore_version(named["id"]), "restoring works")
	check_eq(s.document.nodes.size(), 1, "the document is the version again")
	check_eq(s.document.nodes[0].position, Vector2.ZERO, "with its layers as they were")
	check(s.is_dirty(), "restoring leaves unsaved changes")
	check(not s.undo_redo.has_undo(), "and starts a new undo history")
	var notes: Array = s.history.versions.slice(before_count).map(func(v): return v["note"])
	check_eq(notes, ["Before restoring", "Restored V1"], "the states before and after are kept as autosaves")
	var before_restore: Dictionary = s.history.versions[before_count]
	check_eq(_names(s.history.get_document(before_restore["id"])).size(), 2, "so the restore can be undone from history")
	check(not s.restore_version("missing"), "a missing version is not restored")

	var copy: AppState = t._state()
	check_eq(copy.load_as_new(s.history.get_document(before_restore["id"]), "restore (copy)"), OK, "a version opens as a new file")
	check_eq(copy.get_document_title(), "restore (copy)", "named after the original")
	check_eq(copy.file_path, "", "untitled")
	check(copy.is_dirty(), "with unsaved changes")
	check(copy.history.is_empty(), "and its own history")
	check_eq(copy.document.nodes.size(), 2, "holding the version")
	copy.new_document()
	check_eq(copy.get_document_title(), "Untitled", "a new document is untitled again")
	s.queue_free()
	copy.queue_free()


func _test_shortcut() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_S
	ev.ctrl_pressed = true
	ev.command_or_control_autoremap = true
	ev.alt_pressed = true
	check_eq(Commands.for_event(ev), "save_version", "Ctrl+Alt+S saves to version history")
	check(Commands.label("show_version_history") != "", "Show version history is a command")


# --- UI ---------------------------------------------------------------------

func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = main.state
	var canvas: CanvasView = main.canvas
	var path := _temp("ui.gdesign")
	DirAccess.remove_absolute(VersionHistory.sidecar_path(path))
	var r: DesignNode = t._rect(0, 0, 100, 100)
	r.name = "Box"
	state.add_new_nodes([r], "Add")
	main._save_to(ws, path)
	state.set_props([r.id], {"x": 300.0}, "Move")

	# Ctrl+Alt+S asks for a title and description.
	check(t._key(main, KEY_S, true, false, true), "Ctrl+Alt+S handled")
	check(ws.version_dialog.visible, "the save version dialog opens")
	ws.version_dialog.title_field.text = "Moved box"
	ws.version_dialog.description_field.text = "Further right"
	ws.version_dialog.get_ok_button().pressed.emit()
	check_eq(state.history.latest()["title"], "Moved box", "a named version is saved")
	check_eq(state.history.latest()["description"], "Further right", "with its description")
	check(ws.history_open, "the version history opens")
	await t.process_frame
	check(ws.history_panel.is_visible_in_tree(), "in the right sidebar")
	check(not ws._right_box.visible, "in place of the design panel")
	var entries: Array = ws.history_panel.get_entries()
	check_eq(entries.map(func(e): return e[0]), ["current", "named", "auto"], "current version, then newest first")

	# Clicking an autosave shows it read-only.
	var auto_id: String = entries[2][1]
	var row := ws.history_panel.get_row(auto_id)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	row.gui_input.emit(click)
	await t.process_frame
	check_eq(ws.previewing_id, auto_id, "clicking a version previews it")
	check(ws.preview_canvas != null and ws.preview_canvas.is_visible_in_tree(), "on its own canvas")
	check(not canvas.visible, "in place of the editor's canvas")
	check(not ws._toolbar.visible, "without the tool bar")
	check(ws._preview_bar.is_visible_in_tree(), "with a bar naming the version")
	check_eq(ws.preview_state.document.nodes[0].position, Vector2.ZERO, "showing the box where it was")
	check_eq(ws.history_panel.selected_id, auto_id, "the version is highlighted")
	check(not ws._file_sections[2].visible, "the editor's layers are hidden")
	check(ws._preview_left.is_visible_in_tree(), "the version's pages and layers show instead")

	# Nothing moves while previewing, and the document is untouched.
	var pc := ws.preview_canvas
	var box := ws.preview_state.document.nodes[0]
	var at := pc.world_to_screen(box.get_bounds().get_center())
	t._drag(pc, at, at + Vector2(80, 40))
	check_eq(box.position, Vector2.ZERO, "dragging does not move layers")
	t._tap(pc, at)
	check_eq(ws.preview_state.selection, [box.id], "but clicking selects them")
	check(t._key(main, KEY_DELETE), "keys are handled while previewing")
	check_eq(ws.preview_state.document.nodes.size(), 1, "Delete does nothing")
	check(t._key(main, KEY_C, true), "Ctrl+C works")
	ws.preview_state.set_props([box.id], {"name": "Edited"}, "Rename")
	await t.process_frame
	check_eq(box.name, "Box", "edits to the preview are undone at once")
	check_eq(state.document.nodes[0].position, Vector2(300, 0), "the document is untouched")
	var zoom_before := pc.zoom
	check(t._key(main, KEY_EQUAL, true), "zoom in while previewing")
	check(pc.zoom > zoom_before, "zooms the preview")
	# Esc clears the selection, then returns to the current version.
	t._key(main, KEY_ESCAPE)
	check(ws.preview_state.selection.is_empty(), "Esc clears the selection first")
	t._key(main, KEY_ESCAPE)
	await t.process_frame
	check_eq(ws.previewing_id, "", "then goes back to the current version")
	check(canvas.visible, "the editor's canvas is back")
	check(ws._toolbar.visible, "and the tool bar")
	check(ws.history_panel.visible, "the history stays open")

	# Restore from the preview bar.
	row = ws.history_panel.get_row(auto_id)
	row.gui_input.emit(click)
	await t.process_frame
	(ws._preview_bar.find_child("Restore", true, false) as Button).pressed.emit()
	await t.process_frame
	check_eq(ws.previewing_id, "", "restoring leaves the preview")
	check_eq(state.document.nodes[0].position, Vector2.ZERO, "and brings the version back")
	check(state.is_dirty(), "as unsaved changes")
	check_eq(ws.history_panel.get_entries().map(func(e): return e[0]), ["current", "auto", "named", "auto"], "the restore is listed in the history")
	# Runs of autosaves fold into a group that expands on click.
	state.history.autosave(state.document.to_dict(), "Extra", true)
	ws.history_panel.refresh()
	var grouped: Array = ws.history_panel.get_entries()
	check_eq(grouped.map(func(e): return e[0]), ["current", "group", "named", "auto"], "consecutive autosaves fold into a group")
	ws.history_panel.toggle_group(grouped[1][1])
	check_eq(ws.history_panel.get_entries().map(func(e): return e[0]), ["current", "group", "auto", "auto", "named", "auto"], "which expands")
	ws.history_panel.set_show_autosaves(false)
	check_eq(ws.history_panel.get_entries().map(func(e): return e[0]), ["current", "named"], "the filter can hide autosaves")
	ws.history_panel.set_show_autosaves(true)
	state.history.versions.pop_back()
	ws.history_panel.refresh()

	# Menu actions: name an autosave, duplicate.
	var latest: Dictionary = state.history.latest()
	ws._on_version_action(latest["id"], "edit_info")
	check(ws.version_dialog.visible, "Name this version opens the dialog")
	check_eq(ws.version_dialog.title, "Name this version", "titled for an autosave")
	ws.version_dialog.title_field.text = "Back to square one"
	ws.version_dialog.get_ok_button().pressed.emit()
	check_eq(latest["kind"], VersionHistory.KIND_NAMED, "the autosave is now named")
	ws.history_panel.open_menu(latest["id"], Vector2.ZERO)
	check_eq(ws.history_panel._menu.get_item_text(0), "Edit version info", "named versions offer Edit version info")
	check(ws.history_panel._menu.get_item_index(3) != -1, "and Delete version info")
	ws.history_panel._menu.hide()
	var tabs: int = main.workspaces.size()
	ws._on_version_action(entries[1][1], "duplicate")
	await t.process_frame
	check_eq(main.workspaces.size(), tabs + 1, "Duplicate opens a new tab")
	check_eq(main.active().get_title(), "ui (copy)", "named after the file")
	check_eq(main.active().state.document.nodes[0].position, Vector2(300, 0), "holding that version")
	main.close_tab(main.current_index)
	await t.process_frame
	if main._confirm.visible:
		main._confirm.get_ok_button().pressed.emit()
	await t.process_frame

	# The close button returns to the design panel.
	main._select(main.workspaces.find(ws))
	(ws.history_panel.find_child("Close", true, false) as Button).pressed.emit()
	await t.process_frame
	check(not ws.history_open, "closing the version history")
	check(ws._right_box.visible, "brings back the design panel")
	main.run_command("show_version_history")
	check(ws.history_open, "Show version history opens it again")
	main.queue_free()
	await t.process_frame
