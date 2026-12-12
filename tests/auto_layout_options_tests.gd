extends RefCounted
## Tests for the later auto layout options: min and max sizes, text baseline
## alignment, strokes in the layout, canvas stacking, an Auto gap between
## wrapped rows, and the padding and gap handles on the canvas. Run by
## run_tests.gd.

var t: SceneTree


func _init(runner: SceneTree) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _node(type: String, x: float, y: float, w: float, h: float, parent := "") -> DesignNode:
	var n := DesignNode.create(type)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.parent_id = parent
	return n


func _al_frame(mode: String, props := {}) -> DesignNode:
	var f := _node("frame", 0, 0, 300, 100)
	f.layout_mode = mode
	f.apply_dict(props, false)
	return f


func _add(s: AppState, nodes: Array) -> Array:
	s.add_new_nodes(nodes, "Add")
	return nodes.map(func(n): return s.document.get_node_by_id(n.id))


func run_unit() -> void:
	_test_limits_maths()
	_test_baseline_maths()
	_test_strokes_and_rows()
	_test_document()
	_test_stacking()
	_test_files_and_scaling()


func _test_limits_maths() -> void:
	var f := _al_frame(DesignNode.LAYOUT_HORIZONTAL)
	# A fill child held back by its max leaves the rest to the others.
	var r := AutoLayout.compute(f, [
		{"size": Vector2(10, 10), "fill_h": true, "max": Vector2(50, INF)},
		{"size": Vector2(10, 10), "fill_h": true},
		{"size": Vector2(10, 10), "fill_h": true}])
	check_eq(r["rects"][0].size.x, 50.0, "fill stops at its max width")
	check_eq(r["rects"][1].size.x, 125.0, "other fills share what is left")
	check_eq(r["rects"][2].position.x, 175.0, "and sit after it")
	# A min wider than the share keeps its min.
	r = AutoLayout.compute(f, [
		{"size": Vector2(10, 10), "fill_h": true, "min": Vector2(200, 0)},
		{"size": Vector2(10, 10), "fill_h": true},
		{"size": Vector2(10, 10), "fill_h": true}])
	check_eq(r["rects"][0].size.x, 200.0, "fill grows to its min width")
	check_eq(r["rects"][1].size.x, 50.0, "the rest share the remainder")
	# Fixed children are kept within their limits too.
	r = AutoLayout.compute(f, [{"size": Vector2(10, 10), "min": Vector2(40, 0)}, {"size": Vector2(90, 90), "max": Vector2(INF, 30)}])
	check_eq(r["rects"][0].size, Vector2(40, 10), "a fixed child grows to its min")
	check_eq(r["rects"][1].size, Vector2(90, 30), "and shrinks to its max")
	# Filling across stops at the max height.
	r = AutoLayout.compute(f, [{"size": Vector2(10, 10), "fill_v": true, "max": Vector2(INF, 30)}])
	check_eq(r["rects"][0].size.y, 30.0, "cross-axis fill stops at its max height")

	# The frame's own limits: hugging stops at max and starts at min.
	f = _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_sizing_h": "hug", "layout_sizing_v": "hug", "max_width": 100, "min_height": 50})
	r = AutoLayout.compute(f, [{"size": Vector2(80, 10)}, {"size": Vector2(80, 10)}])
	check_eq(r["size"], Vector2(100, 50), "hug frame within its max width and min height")
	f.max_width = DesignNode.NO_LIMIT
	f.min_width = 400
	r = AutoLayout.compute(f, [{"size": Vector2(80, 10)}])
	check_eq(r["size"].x, 400.0, "hug frame grows to its min width")
	# A fixed frame is held within its limits.
	f = _al_frame(DesignNode.LAYOUT_VERTICAL, {"max_width": 200})
	r = AutoLayout.compute(f, [])
	check_eq(r["size"], Vector2(200, 100), "fixed frame shrinks to its max width")
	# Max below min gives way to the min.
	var n := DesignNode.create(DesignNode.TYPE_FRAME)
	n.min_width = 50
	n.max_width = 20
	check_eq(n.get_size_limits(true), Vector2(50, 50), "max below min gives way to the min")
	check_eq(n.get_size_limits(false), Vector2(0, INF), "no limits on the other axis")
	check(n.has_size_limits(), "has_size_limits")


func _test_baseline_maths() -> void:
	var f := _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_align_baseline": true, "layout_sizing_v": "hug", "layout_gap": 10})
	var r := AutoLayout.compute(f, [
		{"size": Vector2(50, 40), "baseline": 30.0},
		{"size": Vector2(50, 20), "baseline": 10.0},
		{"size": Vector2(20, 20)}])
	check_eq(r["rects"][0].position.y, 0.0, "lowest-sitting baseline at the top")
	check_eq(r["rects"][1].position.y, 20.0, "small text moves down to share the baseline")
	check_eq(r["rects"][2].position.y, 10.0, "layers without text line up by their bottom")
	check_eq(r["size"].y, 40.0, "hugging height fits the aligned row")
	# Fixed height: the aligned row moves as one block.
	f.layout_sizing_v = DesignNode.SIZING_FIXED
	f.layout_align_y = DesignNode.LAYOUT_END
	r = AutoLayout.compute(f, [{"size": Vector2(50, 40), "baseline": 30.0}, {"size": Vector2(50, 20), "baseline": 10.0}])
	check_eq(r["rects"][0].position.y, 60.0, "bottom alignment moves the block down")
	check_eq(r["rects"][1].position.y, 80.0, "keeping the baselines together")
	# Vertical layouts ignore it.
	f.layout_mode = DesignNode.LAYOUT_VERTICAL
	f.layout_align_y = DesignNode.LAYOUT_START
	r = AutoLayout.compute(f, [{"size": Vector2(50, 40), "baseline": 30.0}, {"size": Vector2(50, 20), "baseline": 10.0}])
	check_eq(r["rects"][1].position, Vector2(0, 50), "vertical layout stacks as usual")


func _test_strokes_and_rows() -> void:
	var f := _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_strokes_included": true, "layout_gap": 10, "layout_sizing_h": "hug"})
	f.strokes = [Paint.solid(Color.BLACK)]
	f.stroke_width = 4
	f.stroke_align = Paint.STROKE_INSIDE
	check_eq(AutoLayout.stroke_inset(f), 4.0, "inside stroke reaches into the frame")
	var r := AutoLayout.compute(f, [{"size": Vector2(20, 20), "outset": 2.0}, {"size": Vector2(20, 20), "outset": 2.0}])
	check_eq(r["rects"][0].position, Vector2(6, 6), "frame stroke and child stroke push the first child in")
	check_eq(r["rects"][1].position.x, 6.0 + 20 + 2 + 10 + 2, "child strokes take room in the gap")
	check_eq(r["size"].x, 4.0 + 24 + 10 + 24 + 4, "hug width counts the strokes")
	f.layout_strokes_included = false
	check_eq(AutoLayout.stroke_inset(f), 0.0, "excluded strokes take no room")
	var line := DesignNode.create(DesignNode.TYPE_RECT)
	line.strokes = [Paint.solid(Color.BLACK)]
	line.stroke_width = 6
	line.stroke_align = Paint.STROKE_CENTER
	check_eq(AutoLayout.stroke_outset(line), 3.0, "centre stroke reaches half out")

	# Auto gap between wrapped rows spreads them to both ends.
	f = _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_wrap": true, "layout_counter_gap_auto": true})
	f.size = Vector2(100, 200)
	r = AutoLayout.compute(f, [{"size": Vector2(60, 20)}, {"size": Vector2(60, 20)}, {"size": Vector2(60, 20)}])
	check_eq([r["rects"][0].position.y, r["rects"][1].position.y, r["rects"][2].position.y], [0.0, 90.0, 180.0], "rows spread to fill the height")
	f.layout_counter_gap_auto = false
	f.layout_counter_gap = 5
	r = AutoLayout.compute(f, [{"size": Vector2(60, 20)}, {"size": Vector2(60, 20)}])
	check_eq(r["rects"][1].position.y, 25.0, "fixed row gap as before")


func _test_document() -> void:
	var s := AppState.new()
	t.root.add_child(s)
	var doc := s.document
	var frame := _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_sizing_v": "hug"})
	var a := _node("rect", 0, 0, 40, 40, frame.id)
	var b := _node("rect", 0, 0, 40, 40, frame.id)
	var added := _add(s, [frame, a, b])
	frame = added[0]
	a = added[1]
	b = added[2]
	s.set_selection([a.id])
	check(s.can_limit_size(a), "children in the flow can have limits")
	s.set_sizing(true, DesignNode.SIZING_FILL)
	check_eq(a.size.x, 260.0, "fills the row")
	s.set_size_limit("max_width")
	check_eq(a.max_width, 260.0, "adding a max starts from the current width")
	s.set_size_limit("max_width", 100)
	check_eq(a.size.x, 100.0, "max width limits a fill child")
	check_eq(b.position.x, 100.0, "next child follows")
	s.set_size_limit("min_height", 70)
	check_eq(a.size.y, 70.0, "min height grows a fixed child")
	check_eq(frame.size.y, 70.0, "hug frame grows with it")
	s.undo_redo.undo()
	check_eq(a.min_height, DesignNode.NO_LIMIT, "undo removes the limit")
	check_eq(frame.size.y, 40.0, "and lays out again")
	s.clear_size_limits(true)
	check_eq(a.max_width, DesignNode.NO_LIMIT, "clearing removes min and max width")
	check_eq(a.size.x, 260.0, "fill takes the whole row again")
	s.undo_redo.undo()
	check_eq(a.size.x, 100.0, "clear undone")

	# Manual resizing of a frame with limits stays within them.
	s.set_selection([frame.id])
	s.set_size_limit("min_width", 200)
	s.set_props([frame.id], {"width": 50}, "Resize")
	check_eq(frame.size.x, 200.0, "a frame can't be made narrower than its min width")
	var loose := _add(s, [_node("rect", 500, 0, 10, 10)])[0] as DesignNode
	check(not s.can_limit_size(loose), "layers outside auto layout have no limits")

	# Text baselines line up, nested auto layout frames pass theirs on.
	var row := _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_sizing_h": "hug", "layout_sizing_v": "hug", "layout_align_baseline": true, "layout_gap": 8})
	row.position = Vector2(0, 400)
	var big := _node("text", 0, 0, 10, 10, row.id)
	big.text = "Big"
	big.font_size = 48
	big.text_resize = DesignNode.RESIZE_AUTO_WIDTH
	var inner := _al_frame(DesignNode.LAYOUT_VERTICAL, {"layout_sizing_h": "hug", "layout_sizing_v": "hug", "padding_top": 6})
	inner.parent_id = row.id
	var small := _node("text", 0, 0, 10, 10, inner.id)
	small.text = "small"
	small.font_size = 12
	small.text_resize = DesignNode.RESIZE_AUTO_WIDTH
	var box := _node("rect", 0, 0, 20, 20, row.id)
	added = _add(s, [row, big, inner, small, box])
	row = added[0]
	big = added[1]
	inner = added[2]
	small = added[3]
	box = added[4]
	doc.relayout_all()
	var big_line: float = big.position.y + doc.get_baseline(big)
	check(not is_nan(doc.get_baseline(big)), "text has a baseline")
	check(is_equal_approx(doc.get_baseline(inner), 6.0 + doc.get_baseline(small)), "a frame takes its first text's baseline")
	check(absf(small.position.y + doc.get_baseline(small) - big_line) < 0.01, "nested text shares the big text's baseline")
	check(absf(box.get_bounds().end.y - big_line) < 0.01, "a rectangle sits on the baseline")
	check(is_nan(doc.get_baseline(box)), "rectangles have no baseline")
	s.set_selection([row.id])
	s.set_layout_props({"layout_align_baseline": false}, "Align")
	check_eq(small.position.y, row.position.y + 6.0, "turning it off aligns to the top again")
	s.free()


func _test_stacking() -> void:
	var s := AppState.new()
	t.root.add_child(s)
	var doc := s.document
	var frame := _al_frame(DesignNode.LAYOUT_HORIZONTAL, {"layout_gap": -20})
	var a := _node("rect", 0, 0, 40, 40, frame.id)
	var b := _node("rect", 0, 0, 40, 40, frame.id)
	a.fills = [Paint.solid(Color(1, 0, 0))]
	b.fills = [Paint.solid(Color(0, 0, 1))]
	var added := _add(s, [frame, a, b])
	frame = added[0]
	a = added[1]
	b = added[2]
	check_eq(b.position.x, 20.0, "negative gap overlaps the children")
	var overlap := Vector2(30, 20)
	check_eq(doc.node_at(overlap, 0.0), b, "last child on top by default")
	var kids := doc.get_children(frame.id)
	check_eq(DesignDocument.stacking_order(frame, kids), kids, "layer order by default")
	s.set_selection([frame.id])
	s.set_layout_props({"layout_first_on_top": true}, "Stacking")
	check_eq(doc.node_at(overlap, 0.0), a, "first on top picks the first child")
	check_eq(DesignDocument.stacking_order(frame, kids), [b, a], "drawn in reverse")
	var ops := CanvasContent.collect(doc)
	var drawn := ops.filter(func(op): return op["node"] == a or op["node"] == b).map(func(op): return op["node"])
	check(drawn.rfind(a) > drawn.rfind(b), "canvas draws the first child last")
	var svg := DesignExporter.to_svg(DesignExporter.layer_target(doc, frame, []))
	check(svg.find("#FF0000") > svg.find("#0000FF") and svg.find("#0000FF") != -1, "SVG export writes the first child last")
	s.free()


func _test_files_and_scaling() -> void:
	var n := DesignNode.create(DesignNode.TYPE_FRAME)
	n.layout_mode = DesignNode.LAYOUT_HORIZONTAL
	n.min_width = 10
	n.max_height = 90
	n.layout_strokes_included = true
	n.layout_first_on_top = true
	n.layout_align_baseline = true
	n.layout_counter_gap_auto = true
	var copy := DesignNode.from_dict(JSON.parse_string(JSON.stringify(n.to_dict())))
	for key in ["min_width", "max_width", "min_height", "max_height", "layout_strokes_included", "layout_first_on_top", "layout_align_baseline", "layout_counter_gap_auto"]:
		check_eq(copy.get(key), n.get(key), "file keeps " + key)
	copy.apply_dict({"max_width": null, "min_height": -5}, false)
	check_eq(copy.max_width, DesignNode.NO_LIMIT, "null limit reads as none")
	check_eq(copy.min_height, DesignNode.NO_LIMIT, "negative limit reads as none")
	var scaled := LayerScaling.scale_data(n.to_dict(), 2.0, Vector2.ZERO)
	check_eq(float(scaled["min_width"]), 20.0, "scale tool scales limits")
	check_eq(float(scaled["max_width"]), DesignNode.NO_LIMIT, "and leaves missing ones alone")

	# Dev Mode shows them.
	var doc := DesignDocument.new()
	doc.add_node(n)
	var css := DevInspect.css(doc, n)
	check(css.contains("min-width: 10px;"), "CSS has min-width")
	check(css.contains("max-height: 90px;"), "CSS has max-height")
	check(css.contains("align-items: baseline;"), "CSS aligns baselines")


# --- UI -----------------------------------------------------------------------

func run_ui() -> void:
	t._current = "auto layout options UI"
	print("• auto layout options UI")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var props: PropertiesPanel = main.properties
	var doc := state.document
	var al: AutoLayoutControls = props._auto_layout

	var frame := _node("frame", 100, 100, 300, 120)
	frame.layout_mode = DesignNode.LAYOUT_HORIZONTAL
	frame.apply_dict({"padding_left": 20, "padding_top": 20, "padding_right": 20, "padding_bottom": 20, "layout_gap": 10}, false)
	var a := _node("rect", 0, 0, 60, 60, frame.id)
	var b := _node("rect", 0, 0, 60, 60, frame.id)
	var added := _add(state, [frame, a, b])
	frame = added[0]
	a = added[1]
	b = added[2]
	state.set_selection([frame.id])
	canvas.zoom_to_rect(frame.get_rect().grow(100))
	await t.process_frame

	# Resizing menu offers min and max.
	var entries := al.limit_menu_entries(true)
	check_eq(entries.map(func(e): return e[1]), ["add:min_width", "add:max_width"], "menu offers min and max width")
	al._sizing_menu_pick("add:max_width")
	check_eq(frame.max_width, 300.0, "max width added at the current width")
	await t.process_frame
	check(al.limits_row.visible and al.fields["max_width"].visible, "max width field shown")
	check(not al.fields["min_width"].visible, "unset limits stay hidden")
	var maxf_field: NumberField = al.fields["max_width"]
	maxf_field.text = "250"
	maxf_field._commit_text()
	check_eq(frame.size.x, 250.0, "typing a max narrows the frame")
	entries = al.limit_menu_entries(true)
	check(entries.any(func(e): return e[1] == "clear"), "remove min and max offered")
	al._sizing_menu_pick("clear")
	await t.process_frame
	check(not al.limits_row.visible, "fields hidden after removing")
	t._key(main, KEY_Z, true)
	check_eq(frame.max_width, 250.0, "removal undone")
	state.set_size_limit("max_width", -1.0)
	state.set_props([frame.id], {"width": 300}, "Resize")

	# Settings menu.
	al.open_settings()
	check(al.settings_menu.visible, "settings menu opens")
	check(al.settings_menu.get_item_index(AutoLayoutControls.SETTING_BASELINE) != -1, "baseline offered for horizontal layouts")
	al.choose_setting(AutoLayoutControls.SETTING_STROKES_INCLUDED)
	check(frame.layout_strokes_included, "strokes included")
	al.choose_setting(AutoLayoutControls.SETTING_FIRST_ON_TOP)
	check(frame.layout_first_on_top, "first on top")
	al.choose_setting(AutoLayoutControls.SETTING_BASELINE)
	check(frame.layout_align_baseline, "baseline alignment on")
	check(al.settings_menu.is_item_checked(al.settings_menu.get_item_index(AutoLayoutControls.SETTING_BASELINE)), "menu shows it checked")
	al.choose_setting(AutoLayoutControls.SETTING_BASELINE)
	check(not frame.layout_align_baseline, "and off again")
	al.settings_menu.hide()
	t._key(main, KEY_Z, true)
	t._key(main, KEY_Z, true)
	t._key(main, KEY_Z, true)
	t._key(main, KEY_Z, true)
	check(not frame.layout_strokes_included and not frame.layout_first_on_top, "settings undone one by one")

	# Auto gap between wrapped rows.
	state.set_layout_props({"layout_wrap": true}, "Wrap")
	await t.process_frame
	al._counter_auto.pressed.emit()
	check(frame.layout_counter_gap_auto, "row gap set to Auto")
	await t.process_frame
	check_eq(al.fields["layout_counter_gap"].text, "Auto", "row gap field reads Auto")
	t._key(main, KEY_Z, true)
	t._key(main, KEY_Z, true)

	# Padding handle: hover shades it, dragging changes the padding.
	state.set_selection([frame.id])
	await t.process_frame
	var lh: LayoutHandles = canvas.layout_handles
	check(lh.target() == frame, "handles for the selected auto layout frame")
	var left_band := Vector2(frame.position.x + 10, frame.get_rect().get_center().y)
	var grab := canvas.world_to_screen(left_band)
	check_eq(lh.hit(grab).get("side"), "left", "left padding handle under the pointer")
	t._move(canvas, grab)
	check_eq(lh.hovered.get("side"), "left", "hover shades the left padding")
	var a_x := a.position.x
	t._mouse(canvas, grab, true)
	t._move(canvas, grab + Vector2(15 * canvas.zoom, 0))
	check_eq(frame.padding_left, 35.0, "dragging in grows the padding")
	check_eq(a.position.x, a_x + 15.0, "children follow live")
	t._mouse(canvas, grab + Vector2(15 * canvas.zoom, 0), false)
	check(not lh.is_dragging(), "drag ends")
	check_eq(state.selection, [frame.id], "selection kept")
	t._key(main, KEY_Z, true)
	check_eq(frame.padding_left, 20.0, "padding drag undone in one step")
	# Alt drags the opposite side too; Shift all four.
	t._mouse(canvas, grab, true)
	lh.drag_to(grab + Vector2(-10 * canvas.zoom, 0), true, false)
	check_eq([frame.padding_left, frame.padding_right, frame.padding_top], [10.0, 10.0, 20.0], "Alt sets the opposite padding")
	lh.drag_to(grab + Vector2(-10 * canvas.zoom, 0), false, true)
	check_eq([frame.padding_left, frame.padding_right, frame.padding_top, frame.padding_bottom], [10.0, 10.0, 10.0, 10.0], "Shift sets all padding")
	lh.drag_to(grab + Vector2(-10 * canvas.zoom, 0), false, false)
	check_eq([frame.padding_left, frame.padding_right, frame.padding_top], [10.0, 20.0, 20.0], "letting go of Shift restores the others")
	lh.drag_to(grab + Vector2(-50 * canvas.zoom, 0), false, false)
	check_eq(frame.padding_left, 0.0, "padding can't go below zero")
	t._mouse(canvas, grab, false)
	t._key(main, KEY_Z, true)
	check_eq(frame.padding_left, 20.0, "undone")

	# Gap handle between the two children.
	var gap_center := Vector2(a.get_bounds().end.x + 5, a.get_bounds().get_center().y)
	var gap_screen := canvas.world_to_screen(gap_center)
	check_eq(lh.hit(gap_screen).get("kind"), "gap", "gap handle between children")
	canvas._update_cursor(gap_screen)
	check_eq(canvas.mouse_default_cursor_shape, Control.CURSOR_HSIZE, "resize cursor over the gap handle")
	t._mouse(canvas, gap_screen, true)
	t._move(canvas, gap_screen + Vector2(14 * canvas.zoom, 0))
	t._mouse(canvas, gap_screen + Vector2(14 * canvas.zoom, 0), false)
	check_eq(frame.layout_gap, 24.0, "dragging the gap handle widens the gap")
	check_eq(b.position.x, a.get_bounds().end.x + 24.0, "children move apart")
	# Dragging an Auto gap makes it fixed from what it showed.
	state.set_layout_props({"layout_gap_auto": true}, "Auto")
	var shown_gap := b.position.x - a.get_bounds().end.x
	gap_screen = canvas.world_to_screen(Vector2(a.get_bounds().end.x + shown_gap * 0.5, a.get_bounds().get_center().y))
	t._mouse(canvas, gap_screen, true)
	t._move(canvas, gap_screen + Vector2(-10 * canvas.zoom, 0))
	t._mouse(canvas, gap_screen + Vector2(-10 * canvas.zoom, 0), false)
	check(not frame.layout_gap_auto, "dragging an Auto gap fixes it")
	check_eq(frame.layout_gap, roundf(shown_gap) - 10.0, "starting from the space it had")

	# No handles when the frame isn't the only selection, or for other tools.
	var other := _add(state, [_node("rect", 600, 100, 20, 20)])[0] as DesignNode
	state.set_selection([frame.id, other.id])
	check(lh.target() == null, "no handles with more than one layer selected")
	state.set_selection([frame.id])
	state.set_tool(AppState.Tool.RECT)
	check(lh.target() == null, "no handles while drawing")
	state.set_tool(AppState.Tool.MOVE)
	canvas.queue_redraw()
	await t.process_frame
	main.queue_free()
	await t.process_frame
