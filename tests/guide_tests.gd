extends RefCounted
## Tests for layout grids and ruler guides. Run from run_tests.gd, which
## passes itself in for check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _frame(x: float, y: float, w: float, h: float) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_FRAME)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	return n


func run() -> void:
	_test_grid_model()
	_test_grid_geometry()
	_test_grid_files()
	_test_guide_model()
	_test_guide_edits()
	_test_snapping()


func _test_grid_model() -> void:
	var g := LayoutGrid.create()
	check_eq(g["pattern"], LayoutGrid.GRID, "a new layout guide is a uniform grid")
	check_eq(float(g["size"]), 10.0, "of 10 px")
	check(LayoutGrid.color_of(g).is_equal_approx(Color(1, 0, 0, 0.1)) or absf(LayoutGrid.color_of(g).a - 0.1) < 0.01, "red at 10%")
	check(LayoutGrid.normalize({"pattern": "dots"}).is_empty(), "unknown patterns are dropped")
	check(LayoutGrid.normalize("nope").is_empty(), "non-dictionaries are dropped")
	var bad := LayoutGrid.normalize({"pattern": "columns", "count": -4, "gutter": -1, "align": "weird", "size": 0})
	check_eq(int(bad["count"]), 5, "a stretch count below one becomes the default")
	check_eq(float(bad["gutter"]), 0.0, "gutter is never negative")
	check_eq(bad["align"], LayoutGrid.STRETCH, "unknown alignments become stretch")
	check_eq(float(bad["size"]), 1.0, "grid size is at least 1")
	var auto := LayoutGrid.normalize({"pattern": "rows", "count": 0, "align": "min"})
	check_eq(int(auto["count"]), 0, "fixed rows can have an Auto count")
	check_eq(LayoutGrid.summary(LayoutGrid.create()), "Grid 10px", "grid summary")
	check_eq(LayoutGrid.summary(LayoutGrid.create(LayoutGrid.COLUMNS)), "5 columns", "column summary")
	check_eq(LayoutGrid.summary(auto), "Auto rows", "auto summary")
	check_eq(LayoutGrid.summary(LayoutGrid.normalize({"pattern": "rows", "count": 1})), "1 row", "singular summary")
	# Switching patterns.
	var cols := LayoutGrid.normalize({"pattern": "columns", "count": 12, "gutter": 16, "color": "#0000ff33"})
	var rows := LayoutGrid.change_pattern(cols, LayoutGrid.ROWS)
	check_eq(rows["pattern"], LayoutGrid.ROWS, "columns switch to rows")
	check_eq(int(rows["count"]), 12, "keeping the count")
	check_eq(float(rows["gutter"]), 16.0, "and the gutter")
	var grid := LayoutGrid.change_pattern(cols, LayoutGrid.GRID)
	check_eq(float(grid["size"]), 10.0, "a grid starts fresh")
	check_eq(grid["color"], cols["color"], "but keeps the colour")
	check_eq(LayoutGrid.axis_of(cols), 0, "columns split x")
	check_eq(LayoutGrid.axis_of(rows), 1, "rows split y")
	check_eq(LayoutGrid.axis_of(grid), -1, "grids split neither")


func _test_grid_geometry() -> void:
	var stretch := LayoutGrid.normalize({"pattern": "columns", "count": 5, "gutter": 20, "margin": 0})
	var s := LayoutGrid.spans(stretch, 500.0)
	check_eq(s.size(), 5, "five stretched columns")
	check_eq(s[0], Vector2(0, 84), "first column fills its share")
	check_eq(s[1], Vector2(104, 188), "second column after the gutter")
	check_eq(s[4].y, 500.0, "last column reaches the edge")
	var margin := LayoutGrid.spans(LayoutGrid.normalize({"pattern": "columns", "count": 2, "gutter": 10, "margin": 20}), 210.0)
	check_eq(margin, [Vector2(20, 100), Vector2(110, 190)], "margins on both sides")
	check(LayoutGrid.spans(LayoutGrid.normalize({"pattern": "columns", "count": 10, "gutter": 100}), 50.0).is_empty(), "no room, no columns")
	var fixed := {"pattern": "columns", "count": 3, "section": 60, "gutter": 20, "offset": 10}
	fixed["align"] = "min"
	check_eq(LayoutGrid.spans(LayoutGrid.normalize(fixed), 500.0), [Vector2(10, 70), Vector2(90, 150), Vector2(170, 230)], "left columns from the offset")
	fixed["align"] = "center"
	check_eq(LayoutGrid.spans(LayoutGrid.normalize(fixed), 500.0)[0], Vector2(140, 200), "centred columns ignore the offset")
	fixed["align"] = "max"
	check_eq(LayoutGrid.spans(LayoutGrid.normalize(fixed), 500.0)[2], Vector2(430, 490), "right columns end at the offset")
	fixed["align"] = "min"
	fixed["count"] = 0
	fixed["offset"] = 0
	check_eq(LayoutGrid.spans(LayoutGrid.normalize(fixed), 500.0).size(), 6, "Auto fits as many as there is room for")
	var lines := LayoutGrid.grid_lines(LayoutGrid.create(), Vector2(35, 20))
	check_eq(lines[0], [10.0, 20.0, 30.0], "grid lines across x")
	check_eq(lines[1], [10.0], "grid lines across y, not on the edge")
	var snap := LayoutGrid.snap_lines([stretch, LayoutGrid.normalize({"pattern": "grid", "visible": false})], Vector2(500, 300))
	check_eq(snap[0].size(), 10, "both edges of each column snap")
	check(snap[1].is_empty(), "hidden grids do not snap")
	# Stretch to fixed keeps the width the columns had.
	var to_fixed := LayoutGrid.change_align(LayoutGrid.normalize({"pattern": "columns", "count": 5, "gutter": 20, "margin": 8}), LayoutGrid.MIN, 500.0)
	check_eq(to_fixed["align"], LayoutGrid.MIN, "switched to left")
	check_eq(float(to_fixed["section"]), roundf((500.0 - 16.0 - 80.0) / 5.0), "keeps the column width")
	check_eq(float(to_fixed["offset"]), 8.0, "the margin becomes the offset")
	var back := LayoutGrid.change_align(to_fixed, LayoutGrid.STRETCH, 500.0)
	check_eq(float(back["margin"]), 8.0, "and back again")


func _test_grid_files() -> void:
	var f := _frame(0, 0, 400, 300)
	f.layout_grids = [LayoutGrid.create(), LayoutGrid.normalize({"pattern": "columns", "count": 12})]
	var copy := DesignNode.from_dict(f.to_dict())
	check_eq(copy.layout_grids, f.layout_grids, "layout grids survive a round trip")
	var rect := DesignNode.create(DesignNode.TYPE_RECT)
	rect.apply_dict({"layout_grids": [LayoutGrid.create()], "guides": [RulerGuide.make(0, 5)]})
	check(rect.layout_grids.is_empty() and rect.guides.is_empty(), "only frames hold layout grids and guides")
	var old := f.to_dict()
	old.erase("layout_grids")
	old.erase("guides")
	var from_old := DesignNode.from_dict(old)
	check(from_old.layout_grids.is_empty() and from_old.guides.is_empty(), "files from before layout grids open without them")

	var s: AppState = t._state()
	s.add_new_nodes([f], "Add")
	var node := s.document.get_node_by_id(f.id)
	var before := s.snapshot([f.id])
	var after := before.duplicate(true)
	after[f.id]["layout_grids"] = []
	s.commit_props("Remove layout guide", before, after)
	check(node.layout_grids.is_empty(), "grids can be removed")
	s.undo_redo.undo()
	check_eq(node.layout_grids.size(), 2, "and undo brings them back")
	var copies := s.insert_copies([f.id], Vector2(500, 0))
	check_eq(s.document.get_node_by_id(copies[0]).layout_grids.size(), 2, "a copied frame keeps its layout grids")
	s.set_selection([f.id])
	s.create_component()
	var inst_id := s.create_instance(f.id, Vector2(1200, 0))
	check_eq(s.document.get_node_by_id(inst_id).layout_grids, node.layout_grids, "instances get their component's layout grids")
	s.set_props([f.id], {"layout_grids": [LayoutGrid.create(LayoutGrid.ROWS)]}, "Change")
	check_eq(s.document.get_node_by_id(inst_id).layout_grids, node.layout_grids, "and follow changes to them")
	s.queue_free()


func _test_guide_model() -> void:
	check(RulerGuide.normalize({"axis": 2, "offset": 3}).is_empty(), "a guide needs a real axis")
	check(RulerGuide.normalize({"axis": 0}).is_empty(), "and an offset")
	check_eq(RulerGuide.normalize({"axis": 1, "offset": 12.5}), {"axis": 1, "offset": 12.5}, "valid guides are kept")
	var page := DesignPage.create("Page 1")
	page.guides = [RulerGuide.make(0, 100), RulerGuide.make(1, -40)]
	page.guides_locked = true
	var back := DesignPage.from_dict(page.to_dict(), {})
	check_eq(back.guides, page.guides, "page guides are saved")
	check(back.guides_locked, "and so is their lock")
	var dup := page.duplicate_page("Copy")
	check_eq(dup.guides, page.guides, "a duplicated page keeps its guides")
	var old := page.to_dict()
	old.erase("guides")
	old.erase("guides_locked")
	var from_old := DesignPage.from_dict(old, {})
	check(from_old.guides.is_empty() and not from_old.guides_locked, "older files open with no guides")


func _test_guide_edits() -> void:
	var s: AppState = t._state()
	var f := _frame(100, 100, 300, 200)
	s.add_new_nodes([f], "Add")
	var frame := s.document.get_node_by_id(f.id)
	var pick := s.add_guide("", RulerGuide.AXIS_X, 50)
	check_eq(s.document.current_page.guides, [RulerGuide.make(0, 50)], "a page guide is added")
	check_eq(pick, {"owner": "", "index": 0}, "and picked")
	check(s.selection.is_empty(), "picking a guide drops the layer selection")
	s.set_selection([frame.id])
	check(s.selected_guide.is_empty(), "selecting a layer drops the guide pick")
	pick = s.move_guide("", 0, frame.id, 30)
	check(s.document.current_page.guides.is_empty(), "moved off the page")
	check_eq(frame.guides, [RulerGuide.make(0, 30)], "onto the frame, from its left edge")
	check_eq(pick["owner"], frame.id, "the moved guide stays picked")
	s.undo_redo.undo()
	check_eq(s.document.current_page.guides.size(), 1, "undo puts it back on the page")
	check(frame.guides.is_empty(), "and off the frame")
	s.undo_redo.redo()
	check_eq(frame.guides.size(), 1, "redo moves it again")
	s.add_guide(frame.id, RulerGuide.AXIS_Y, 20)
	check_eq(frame.guides.size(), 2, "a second frame guide")
	s.select_guide({"owner": frame.id, "index": 1})
	check(s.remove_selected_guide(), "the picked guide is removed")
	check_eq(frame.guides, [RulerGuide.make(0, 30)], "only that one")
	check(not s.remove_selected_guide(), "nothing is picked after removing")
	s.add_guide("", RulerGuide.AXIS_Y, 5)
	s.remove_all_guides()
	check(frame.guides.is_empty() and s.document.current_page.guides.is_empty(), "remove all guides clears page and frames")
	s.undo_redo.undo()
	check_eq(frame.guides.size() + s.document.current_page.guides.size(), 2, "as one undo step")
	# Frame guides travel with the frame.
	s.set_props([frame.id], {"x": 150.0}, "Move")
	check_eq(frame.guides[0]["offset"], 30.0, "frame guides keep their offset when the frame moves")
	# Locking.
	check(not s.guides_locked_for(""), "guides start unlocked")
	s.set_guides_locked(true)
	check(s.guides_locked_for("") and s.guides_locked_for(frame.id), "locking the page's guides locks them all")
	s.undo_redo.undo()
	check(not s.guides_locked_for(""), "locking is undoable")
	s.set_props([frame.id], {"locked": true}, "Lock")
	check(s.guides_locked_for(frame.id) and not s.guides_locked_for(""), "a locked frame locks its own guides")
	# Files.
	var path := "user://guide_test.gdesign"
	check_eq(s.save_file(path), OK, "saved")
	var s2: AppState = t._state()
	check_eq(s2.open_file(path), OK, "opened")
	check_eq(s2.document.current_page.guides.size(), 1, "page guides load")
	check_eq(s2.document.get_node_by_id(frame.id).guides.size(), 1, "frame guides load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# Switching pages drops the pick.
	s.select_guide({"owner": "", "index": 0})
	s.switch_page(s.document.get_page(s.add_page()).id)
	check(s.selected_guide.is_empty(), "the guide pick stays on its page")
	s.queue_free()
	s2.queue_free()


func _test_snapping() -> void:
	var snap := Snapping.new([], 5.0)
	snap.add_lines(Snapping.AXIS_X, [100.0])
	check_eq(snap.snap_move(Rect2(97, 0, 20, 10)).x, 3.0, "a left edge snaps to a guide")
	check_eq(snap.snap_move(Rect2(88, 0, 10, 10)).x, 2.0, "and so does a right edge")
	check_eq(snap.snap_point(Vector2(102, 7)), Vector2(100, 7), "points snap to guides")
	var g := snap.guides_for_rect(Rect2(100, 0, 10, 10))
	check_eq(g.size(), 1, "an edge on a guide shows a smart guide")
	check(snap.guides_for_rect(Rect2(120, 0, 10, 10)).is_empty(), "but not off it")


func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var f := _frame(100, 100, 400, 300)
	state.add_new_nodes([f], "Add")
	var frame := state.document.get_node_by_id(f.id)
	state.set_selection([frame.id])
	await t.process_frame
	var section: LayoutGridSection = main.properties.layout_grid_section
	check(section.is_visible_in_tree(), "the Layout guide section shows for a frame")
	section._add_button.pressed.emit()
	check_eq(frame.layout_grids.size(), 1, "+ adds a layout guide")
	check_eq(frame.layout_grids[0]["pattern"], LayoutGrid.GRID, "a uniform grid")
	await t.process_frame
	check_eq(section._rows.get_child_count(), 1, "one row")
	section.open_settings(0)
	await t.process_frame
	var pop: LayoutGridPopover = section._popover
	check(pop.visible, "the row opens its settings")
	check(pop._grid_box.visible and not pop._bands_box.visible, "grid settings show the size")
	section.set_pattern(0, LayoutGrid.COLUMNS)
	await t.process_frame
	check_eq(frame.layout_grids[0]["pattern"], LayoutGrid.COLUMNS, "switched to columns")
	check(pop._bands_box.visible and not pop._grid_box.visible, "column settings show")
	check(pop._fields["margin"].get_meta("cell").visible, "stretch shows margin")
	check(not pop._fields["section"].get_meta("cell").visible, "but no width")
	pop._fields["count"].text = "12"
	pop._fields["count"].text_submitted.emit("12")
	check_eq(int(frame.layout_grids[0]["count"]), 12, "count typed in the popover")
	section.set_align(0, LayoutGrid.MIN)
	await t.process_frame
	check(pop._fields["section"].get_meta("cell").visible and pop._fields["offset"].get_meta("cell").visible, "left columns show width and offset")
	pop._fields["count"].text = "auto"
	pop._fields["count"].text_submitted.emit("auto")
	check_eq(int(frame.layout_grids[0]["count"]), 0, "typing Auto sets an Auto count")
	check_eq(pop._fields["count"].text, "Auto", "and the field says Auto")
	section.toggle_visible(0)
	check(not frame.layout_grids[0]["visible"], "the eye hides a layout guide")
	section.toggle_visible(0)
	pop.hide()
	# Shift+G hides and shows all layout guides.
	check(canvas.show_layout_grids, "layout guides show at first")
	check(t._key(main, KEY_G, false, true), "Shift+G handled")
	check(not canvas.show_layout_grids, "Shift+G hides them")
	t._key(main, KEY_G, false, true)
	check(canvas.show_layout_grids, "and shows them again")
	canvas.queue_redraw()
	await t.process_frame

	# Guides need the rulers.
	state.clear_selection()
	check(not canvas.guides_visible(), "no guides without rulers")
	check_eq(canvas.guide_overlay.ruler_axis_at(Vector2(200, 10)), -1, "rulers hidden: no ruler to drag from")
	t._key(main, KEY_R, false, true)
	check(canvas.guides_visible(), "Shift+R shows rulers and guides")
	canvas.zoom = 1.0
	canvas.pan = Vector2(50, 50)
	var empty_world := Vector2(650, 600)
	var to := canvas.world_to_screen(empty_world)
	t._drag(canvas, Vector2(to.x, 10), to)
	var page: Array = state.document.current_page.guides
	check_eq(page.size(), 1, "dragging out of the top ruler adds a guide")
	check_eq(int(page[0]["axis"]), RulerGuide.AXIS_Y, "a horizontal guide")
	check_eq(float(page[0]["offset"]), roundf(empty_world.y), "where it was dropped")
	# Onto the frame: the guide belongs to the frame.
	var in_frame := canvas.world_to_screen(Vector2(173, 250))
	t._drag(canvas, Vector2(10, in_frame.y), in_frame)
	check_eq(frame.guides.size(), 1, "dropped on a frame, the guide is the frame's")
	check_eq(frame.guides[0], RulerGuide.make(RulerGuide.AXIS_X, 73), "measured from the frame's left edge")
	await t.process_frame
	# Click to pick, Delete to remove.
	var on_guide := canvas.world_to_screen(Vector2(173, 200))
	check_eq(canvas.guide_overlay.guide_at(on_guide), {"owner": frame.id, "index": 0}, "the guide is under the pointer")
	t._tap(canvas, on_guide)
	check_eq(state.selected_guide, {"owner": frame.id, "index": 0}, "a click picks the guide")
	check(t._key(main, KEY_DELETE), "Delete handled")
	check(frame.guides.is_empty(), "Delete removes the picked guide")
	check(state.document.has_node_id(frame.id), "and leaves the frame alone")
	t.check(state.undo_redo.undo(), "undo")
	check_eq(frame.guides.size(), 1, "undo brings it back")
	# Dragging moves it; Alt-drag copies it.
	t._drag(canvas, on_guide, on_guide + Vector2(40, 0))
	check_eq(float(frame.guides[0]["offset"]), 73.0 + 40.0 / canvas.zoom, "dragging moves the guide")
	var moved := canvas.world_to_screen(Vector2(frame.position.x + float(frame.guides[0]["offset"]), 200))
	t._mouse(canvas, moved, true, false, false, false, true)
	t._move(canvas, moved + Vector2(20, 0))
	t._move(canvas, moved + Vector2(40, 0))
	t._mouse(canvas, moved + Vector2(40, 0), false)
	check_eq(frame.guides.size(), 2, "Alt-drag copies a guide")
	# Dragged back onto the ruler, a guide is removed.
	var g0 := canvas.world_to_screen(Vector2(0, float(page[0]["offset"])))
	var grab := Vector2(canvas.size.x - 40, g0.y)
	t._drag(canvas, grab, Vector2(canvas.size.x - 40, 8))
	check(state.document.current_page.guides.is_empty(), "dragging a guide onto the ruler removes it")
	# Layers snap to guides.
	state.add_guide("", RulerGuide.AXIS_X, 900)
	var r: DesignNode = t._rect(850, 500, 40, 40)
	state.add_new_nodes([r], "Add")
	var rect := state.document.get_node_by_id(r.id)
	state.set_selection([rect.id])
	var c := canvas.world_to_screen(rect.get_bounds().get_center())
	t._drag(canvas, c, c + Vector2(8, 0) * canvas.zoom)
	check_eq(rect.position.x, 860.0, "a moved layer snaps its right edge to a guide")
	# Locking guides stops them moving.
	main.run_command("toggle_lock_guides")
	check(state.document.current_page.guides_locked, "Lock guides from the View menu")
	var locked_at := canvas.world_to_screen(Vector2(900, 300))
	check(canvas.guide_overlay.guide_at(locked_at).is_empty(), "locked guides cannot be picked")
	main.run_command("toggle_lock_guides")
	check(not canvas.guide_overlay.guide_at(locked_at).is_empty(), "unlocked again")
	# Hiding the rulers hides guides (and stops snapping to them).
	t._key(main, KEY_R, false, true)
	check(canvas.guide_overlay.guide_at(locked_at).is_empty(), "no guides while rulers are hidden")
	main.queue_free()
	await t.process_frame
