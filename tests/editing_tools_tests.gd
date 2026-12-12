extends RefCounted
## Tests for the Scale tool, selection colors and bulk rename. Run from
## run_tests.gd, which passes itself in for check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func check_near(a: Variant, b: Variant, what: String, eps := 0.001) -> void:
	t.check_near(a, b, what, eps)


func _node(type: String, x: float, y: float, w: float, h: float, color := Color.RED) -> DesignNode:
	var n := DesignNode.create(type)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.fill = color
	return n


func _state() -> AppState:
	var s := AppState.new()
	t.root.add_child(s)
	return s


func _add(s: AppState, nodes: Array) -> Array:
	s.add_new_nodes(nodes, "Add")
	return nodes.map(func(n): return s.document.get_node_by_id(n.id))


func run() -> void:
	_test_scale_math()
	_test_scale_layers()
	_test_scale_containers()
	_test_selection_colors()
	_test_selection_color_links()
	_test_bulk_rename_rules()
	_test_bulk_rename_layers()


# --- Scale ------------------------------------------------------------------

func _test_scale_math() -> void:
	var b := Rect2(10, 20, 100, 50)
	check_eq(LayerScaling.anchor_point(b, "top_left"), Vector2(10, 20), "top-left anchor")
	check_eq(LayerScaling.anchor_point(b, "center"), Vector2(60, 45), "centre anchor")
	check_eq(LayerScaling.anchor_point(b, "bottom_right"), Vector2(110, 70), "bottom-right anchor")
	check_eq(LayerScaling.anchor_point(b, "right"), Vector2(110, 45), "right anchor")
	var m := LayerScaling.between(Rect2(0, 0, 100, 100), Rect2(0, 0, 200, 200))
	check_near(m["factor"], 2.0, "factor between boxes")
	check_eq(m["anchor"], Vector2.ZERO, "fixed point between boxes")
	m = LayerScaling.between(Rect2(0, 0, 100, 100), Rect2(-50, -50, 200, 200))
	check_eq(m["anchor"], Vector2(50, 50), "scaling about the centre")


func _test_scale_layers() -> void:
	var s := _state()
	var r := _node(DesignNode.TYPE_RECT, 10, 10, 100, 50)
	r.corner_radius = 8
	r.strokes = [Paint.solid(Color.BLACK)]
	r.stroke_width = 2
	r.effects = [DesignEffect.create(DesignEffect.DROP_SHADOW), DesignEffect.create(DesignEffect.LAYER_BLUR)]
	var txt := DesignNode.create(DesignNode.TYPE_TEXT)
	txt.position = Vector2(10, 100)
	txt.text = "Hello world"
	txt.font_size = 20
	txt.line_height = 24
	txt.line_height_unit = DesignNode.LINE_HEIGHT_PX
	txt.paragraph_spacing = 6
	txt.letter_spacing = 5 # percent of the size: unchanged
	txt.style_runs = TextStyles.apply([], txt.text.length(), 0, 5, {"font_size": 30.0}, txt.base_text_style())
	txt.fit_text()
	var nodes := _add(s, [r, txt])
	r = nodes[0]
	txt = nodes[1]
	var auto_width := txt.text_resize
	var width_before := txt.size.x
	s.set_selection([r.id, txt.id])
	s.scale_selected(2.0, "top_left")
	check_eq(r.position, Vector2(10, 10), "the anchor corner stays put")
	check_eq(r.size, Vector2(200, 100), "the box doubles")
	check_near(r.corner_radius, 16.0, "corner radius scales")
	check_near(r.stroke_width, 4.0, "stroke weight scales")
	check_near(float(r.effects[0]["y"]), 8.0, "shadow offset scales")
	check_near(float(r.effects[0]["blur"]), 8.0, "shadow blur scales")
	check_near(float(r.effects[1]["blur"]), 8.0, "layer blur scales")
	check_eq(txt.position, Vector2(10, 190), "text moves away from the anchor")
	check_near(txt.font_size, 40.0, "font size scales")
	check_near(txt.line_height, 48.0, "pixel line height scales")
	check_near(txt.paragraph_spacing, 12.0, "paragraph spacing scales")
	check_near(txt.letter_spacing, 5.0, "letter spacing (a percentage) stays")
	check_near(float(TextStyles.at(txt.style_runs, 0).get("font_size", 0.0)), 60.0, "styled ranges scale too")
	check_eq(txt.text_resize, auto_width, "text keeps its resizing")
	check(txt.size.x > width_before * 1.8, "auto width text grows with its font")
	s.undo_redo.undo()
	check_eq(r.size, Vector2(100, 50), "one undo step")
	check_near(txt.font_size, 20.0, "undo restores the font size")

	# Scaling about the centre, and by less than one.
	s.set_selection([r.id])
	s.scale_selected(0.5, "center")
	check_eq(r.position, Vector2(35, 22.5), "centre anchor keeps the centre")
	check_eq(r.size, Vector2(50, 25), "half size")
	check_near(r.stroke_width, 1.0, "stroke halves")
	# A factor of one, or nothing selected, changes nothing.
	var version := s.undo_redo.get_version()
	s.scale_selected(1.0)
	s.clear_selection()
	s.scale_selected(3.0)
	check_eq(s.undo_redo.get_version(), version, "no-op scales record nothing")

	# Rotated layers keep their angle and turn about the same place.
	var turned := _node(DesignNode.TYPE_RECT, 0, 0, 40, 20)
	turned = _add(s, [turned])[0]
	s.set_selection([turned.id])
	s.rotate_selected(30.0)
	var corner := turned.get_corners()[2]
	var fixed := turned.get_bounds().position
	s.scale_selected(3.0, "top_left")
	check_near(turned.get_rotation_degrees(), 30.0, "rotation is kept")
	check_eq(turned.size.round(), Vector2(120, 60), "rotated layers scale their own box")
	check(turned.get_corners()[2].distance_to(fixed + (corner - fixed) * 3.0) < 0.01, "corners scale about the anchor")

	# Vector paths scale their points.
	var v := DesignNode.create(DesignNode.TYPE_VECTOR)
	v.apply_dict(DesignNode.path_props(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)]), PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]), PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]), true))
	v = _add(s, [v])[0]
	s.set_selection([v.id])
	s.scale_selected(4.0, "top_left")
	var world := v.get_path_world_points()
	check_eq(world[2], Vector2(40, 40), "path points scale")
	s.free()


func _test_scale_containers() -> void:
	var s := _state()
	var frame := _node(DesignNode.TYPE_FRAME, 0, 0, 200, 100, Color.WHITE)
	frame.layout_mode = DesignNode.LAYOUT_HORIZONTAL
	frame.layout_gap = 10
	frame.padding_left = 8
	frame.padding_top = 8
	frame.padding_right = 8
	frame.padding_bottom = 8
	frame.layout_sizing_h = DesignNode.SIZING_HUG
	frame.layout_sizing_v = DesignNode.SIZING_HUG
	var a := _node(DesignNode.TYPE_RECT, 0, 0, 30, 30)
	var b := _node(DesignNode.TYPE_RECT, 0, 0, 30, 30)
	frame = _add(s, [frame])[0]
	a.parent_id = frame.id
	b.parent_id = frame.id
	_add(s, [a, b])
	s.document.relayout_all()
	check_eq(frame.size, Vector2(86, 46), "hugging frame before")
	s.set_selection([frame.id])
	s.scale_selected(2.0, "top_left")
	a = s.document.get_node_by_id(a.id)
	b = s.document.get_node_by_id(b.id)
	check_near(frame.layout_gap, 20.0, "auto layout gap scales")
	check_near(frame.padding_left, 16.0, "padding scales")
	check_eq(a.size, Vector2(60, 60), "children scale")
	check_eq(frame.size, Vector2(172, 92), "the frame still hugs its children")
	check_eq(frame.layout_sizing_h, DesignNode.SIZING_HUG, "hug is kept")
	check_eq(b.position, Vector2(16 + 60 + 20, 16), "children are laid out with the scaled gap")

	# Groups carry their children.
	var c := _node(DesignNode.TYPE_ELLIPSE, 300, 0, 20, 20)
	var d := _node(DesignNode.TYPE_ELLIPSE, 340, 0, 20, 20)
	_add(s, [c, d])
	s.set_selection([c.id, d.id])
	s.group_selected()
	var group := s.document.get_node_by_id(s.selection[0])
	s.scale_selected(2.0, "top_left")
	check_eq(group.position, Vector2(300, 0), "group anchored")
	check_eq(group.size, Vector2(120, 40), "group doubles")
	check_eq(s.document.get_node_by_id(d.id).position, Vector2(380, 0), "group children move apart")
	s.free()


# --- Selection colors -------------------------------------------------------

func _test_selection_colors() -> void:
	var s := _state()
	var frame := _node(DesignNode.TYPE_FRAME, 0, 0, 300, 300, Color.WHITE)
	frame = _add(s, [frame])[0]
	var a := _node(DesignNode.TYPE_RECT, 0, 0, 10, 10, Color.RED)
	var b := _node(DesignNode.TYPE_RECT, 20, 0, 10, 10, Color.RED)
	b.strokes = [Paint.solid(Color.BLUE)]
	var half := _node(DesignNode.TYPE_RECT, 40, 0, 10, 10, Color.RED)
	half.fills = [Paint.solid(Color.RED, 0.5)]
	var hidden := _node(DesignNode.TYPE_RECT, 60, 0, 10, 10, Color.GREEN)
	hidden.visible = false
	var shadowed := _node(DesignNode.TYPE_ELLIPSE, 80, 0, 10, 10, Color.RED)
	var shadow := DesignEffect.create(DesignEffect.DROP_SHADOW)
	shadow["color"] = Color(0, 0, 1, 1).to_html(true)
	shadowed.effects = [shadow]
	var txt := DesignNode.create(DesignNode.TYPE_TEXT)
	txt.text = "Hi there"
	txt.fill = Color.BLACK
	txt.style_runs = TextStyles.apply([], txt.text.length(), 0, 2, {"fill": Color.RED.to_html(true)}, txt.base_text_style())
	for n in [a, b, half, hidden, shadowed, txt]:
		n.parent_id = frame.id
	_add(s, [a, b, half, hidden, shadowed, txt])
	s.set_selection([frame.id])
	var entries := s.get_selection_colors()
	var keys := entries.map(func(e): return e["key"])
	check_eq(entries.size(), 5, "white, red, blue, half red and black (%s)" % [keys])
	check(not keys.has(SelectionColors.color_key(Color.GREEN)), "hidden layers are left out")
	var red: Dictionary = entries.filter(func(e): return e["key"] == SelectionColors.color_key(Color.RED))[0]
	check_eq(red["count"], 4, "red is used by two fills, the ellipse and a text range")
	check(keys.has(SelectionColors.color_key(Color(1, 0, 0, 0.5))), "a colour at another opacity is its own entry")

	s.replace_selection_color(Color.RED, Color.YELLOW)
	check_eq(s.document.get_node_by_id(a.id).fill, Color.YELLOW, "fills change")
	check_eq(s.document.get_node_by_id(b.id).fill, Color.YELLOW, "every use changes")
	check_eq(s.document.get_node_by_id(half.id).fills[0]["color"], Color.RED.to_html(false), "other opacities stay")
	check_eq(s.document.get_node_by_id(shadowed.id).fill, Color.YELLOW, "nested fills change")
	var run := TextStyles.at(s.document.get_node_by_id(txt.id).style_runs, 0)
	check_eq(DesignNode.parse_color(run["fill"], Color.BLACK), Color.YELLOW, "text range colours change")
	s.replace_selection_color(Color.BLUE, Color(0, 1, 1, 0.4))
	check_eq(s.document.get_node_by_id(b.id).strokes[0]["color"], Color.CYAN.to_html(false), "strokes change")
	check_near(float(s.document.get_node_by_id(b.id).strokes[0]["opacity"]), 0.4, "with the new opacity")
	var sh: Dictionary = s.document.get_node_by_id(shadowed.id).effects[0]
	check_eq(DesignNode.parse_color(sh["color"], Color.BLACK).to_html(false), Color.CYAN.to_html(false), "shadow colours change")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(b.id).strokes[0]["color"], Color.BLUE.to_html(false), "undo restores")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(a.id).fill, Color.RED, "each change is one undo step")

	# Merged edits (picker drags) are one step.
	var version := s.undo_redo.get_version()
	s.replace_selection_color(Color.RED, Color.ORANGE, true)
	s.replace_selection_color(Color.ORANGE, Color.PURPLE, true)
	check_eq(s.document.get_node_by_id(a.id).fill, Color.PURPLE, "follow-on edit")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(a.id).fill, Color.RED, "picker drags undo together")
	check(s.undo_redo.get_version() >= version, "history stays sane")
	s.free()


func _test_selection_color_links() -> void:
	var s := _state()
	var red_style := s.create_style("fill_style_id", "Brand/Red")
	s.update_style(red_style, {"value": [Paint.solid(Color.RED)]})
	var blue_style := s.create_style("fill_style_id", "Brand/Blue")
	s.update_style(blue_style, {"value": [Paint.solid(Color.BLUE)]})
	var a := _node(DesignNode.TYPE_RECT, 0, 0, 10, 10, Color.WHITE)
	var b := _node(DesignNode.TYPE_RECT, 20, 0, 10, 10, Color.WHITE)
	var c := _node(DesignNode.TYPE_RECT, 40, 0, 10, 10, Color.GREEN)
	_add(s, [a, b, c])
	s.set_selection([a.id, b.id])
	s.apply_style(red_style, "fill_style_id")
	s.set_selection([a.id, b.id, c.id])
	var entries := s.get_selection_colors()
	check_eq(entries.size(), 2, "one style entry and one colour")
	check_eq(entries[0]["kind"], SelectionColors.KIND_STYLE, "styles are listed first")
	check_eq(entries[0]["style_id"], red_style, "the style in use")
	check_eq(entries[0]["count"], 2, "used by two layers")
	check_eq(entries[0]["color"], Color.RED, "shows the style's colour")
	# Changing a plain colour leaves styled layers alone.
	s.replace_selection_color(Color.RED, Color.BLACK)
	check_eq(s.document.get_node_by_id(a.id).fill_style_id, red_style, "styled layers keep their style")
	check_eq(s.document.get_node_by_id(a.id).fill, Color.RED, "and their colour")
	s.swap_selection_style(red_style, blue_style)
	check_eq(s.document.get_node_by_id(a.id).fill_style_id, blue_style, "the style is swapped")
	check_eq(s.document.get_node_by_id(b.id).fill, Color.BLUE, "with its colour")
	check_eq(s.document.get_node_by_id(c.id).fill_style_id, "", "unstyled layers stay unstyled")

	# Variables.
	var collection := s.create_collection("Colors")
	var v1 := s.create_variable(collection, DesignLibrary.TYPE_COLOR, "Accent", Color.ORANGE)
	var v2 := s.create_variable(collection, DesignLibrary.TYPE_COLOR, "Muted", Color.GRAY)
	s.set_selection([c.id])
	s.bind_paint_variable("fills", 0, v1)
	s.set_selection([a.id, b.id, c.id])
	entries = s.get_selection_colors()
	var vars := entries.filter(func(e): return e["kind"] == SelectionColors.KIND_VARIABLE)
	check_eq(vars.size(), 1, "the bound variable is listed")
	check_eq(vars[0]["variable_id"], v1, "by its id")
	s.swap_selection_variable(v1, v2)
	var paint: Dictionary = s.document.get_node_by_id(c.id).fills[0]
	check_eq(paint.get("variable"), v2, "the variable is swapped")
	check_eq(paint["color"], Color.GRAY.to_html(false), "with its value")
	s.free()


# --- Bulk rename ------------------------------------------------------------

func _test_bulk_rename_rules() -> void:
	var names := ["Rectangle 1", "Rectangle 2", "Ellipse 1"]
	check_eq(BulkRename.rename(names, "Card"), ["Card", "Card", "Card"], "plain rename")
	check_eq(BulkRename.rename(names, "Card $n"), ["Card 1", "Card 2", "Card 3"], "numbers count up")
	check_eq(BulkRename.rename(names, "Card $N"), ["Card 3", "Card 2", "Card 1"], "$N counts down")
	check_eq(BulkRename.rename(names, "Card $nn", "", 9), ["Card 09", "Card 10", "Card 11"], "padding and start")
	check_eq(BulkRename.rename(names, "$& copy"), ["Rectangle 1 copy", "Rectangle 2 copy", "Ellipse 1 copy"], "current name token")
	check_eq(BulkRename.rename(names, "Box", "Rectangle"), ["Box 1", "Box 2", "Ellipse 1"], "match replaces only the match")
	check_eq(BulkRename.rename(names, "", "Rectangle "), ["1", "2", "Ellipse 1"], "an empty rename removes the match")
	check_eq(BulkRename.rename(names, "Item $n", "Rect"), ["Item 1angle 1", "Item 2angle 2", "Ellipse 1"], "numbering only counts matched layers")
	check_eq(BulkRename.rename(names, "  "), names, "blank names are not given")
	check_eq(BulkRename.rename(names, "$x $"), ["$x $", "$x $", "$x $"], "unknown tokens are kept")


func _test_bulk_rename_layers() -> void:
	var s := _state()
	var nodes := _add(s, [_node(DesignNode.TYPE_RECT, 0, 0, 10, 10), _node(DesignNode.TYPE_RECT, 0, 0, 10, 10), _node(DesignNode.TYPE_RECT, 0, 0, 10, 10)])
	var txt := DesignNode.create(DesignNode.TYPE_TEXT)
	txt.text = "Label"
	txt = _add(s, [txt])[0]
	for i in 3:
		nodes[i].name = "Rectangle %d" % (i + 1)
	var ids := [nodes[0].id, nodes[1].id, nodes[2].id, txt.id]
	# The layers panel lists the frontmost (last added) first.
	check_eq(BulkRename.panel_order(s.document, ids), [txt.id, nodes[2].id, nodes[1].id, nodes[0].id], "panel order")
	var count := s.rename_layers(ids, "Item $n")
	check_eq(count, 4, "four layers renamed")
	check_eq(txt.name, "Item 1", "the top row is number 1")
	check_eq(nodes[0].name, "Item 4", "the bottom row is last")
	s.set_props([txt.id], {"text": "Changed"}, "Edit text")
	check_eq(txt.name, "Item 1", "renamed text stops following its content")
	s.undo_redo.undo()
	s.undo_redo.undo()
	check_eq(nodes[0].name, "Rectangle 1", "one undo step")
	check_eq(s.rename_layers(ids, "Nothing", "Missing"), 0, "nothing matched, nothing renamed")
	s.free()


# --- UI ---------------------------------------------------------------------

func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var props: PropertiesPanel = main.properties
	var o := canvas.world_to_screen(Vector2.ZERO)
	var z := canvas.zoom

	# K picks the Scale tool, shown on the tool bar's move button.
	state.add_new_nodes([_node(DesignNode.TYPE_RECT, 100, 100, 100, 50)], "Add")
	var r: DesignNode = state.document.nodes[state.document.nodes.size() - 1]
	r.stroke_width = 2
	r.strokes = [Paint.solid(Color.BLACK)]
	state.set_selection([r.id])
	check(t._key(main, KEY_K), "K handled")
	check_eq(state.tool, AppState.Tool.SCALE, "K picks the Scale tool")
	await t.process_frame
	check_eq(main.active()._move_button.icon_name, "scale", "the move button shows the Scale tool")
	check(props._scale_box.visible, "the design panel shows the Scale section")
	check_near(props.scale_section.width_field.value, 100.0, "Scale section width")

	# Dragging the bottom-right handle scales from the top-left corner.
	var corner := canvas.world_to_screen(Vector2(200, 150))
	t._drag(canvas, corner, corner + Vector2(100, 0) * z)
	check_eq(r.size.round(), Vector2(200, 100), "drag scales proportionally")
	check_eq(r.position.round(), Vector2(100, 100), "from the opposite corner")
	check_near(r.stroke_width, 4.0, "the stroke scales with it", 0.05)
	check(state.undo_redo.get_current_action_name() == "Scale", "recorded as Scale")
	state.undo_redo.undo()
	check_eq(r.size, Vector2(100, 50), "undo")

	# The Scale section's factor and anchor.
	props.scale_section.anchor = "center"
	props.scale_section.factor_field.value_committed.emit(3.0)
	check_eq(r.size, Vector2(300, 150), "factor field scales")
	check_eq(r.get_center(), Vector2(150, 125), "about the chosen anchor")
	check_near(r.stroke_width, 6.0, "stroke follows the factor")
	await t.process_frame
	check_near(props.scale_section.factor_field.value, 1.0, "the factor resets to 1x")
	props.scale_section.width_field.value_committed.emit(150.0)
	check_eq(r.size, Vector2(150, 75), "typing a width scales proportionally")

	# Escape goes back to Move.
	check(t._key(main, KEY_ESCAPE), "Esc handled")
	check_eq(state.tool, AppState.Tool.MOVE, "Esc returns to Move")
	await t.process_frame
	check(not props._scale_box.visible, "Scale section hides with Move")

	# Selection colors for a frame with children.
	state.add_new_nodes([_node(DesignNode.TYPE_FRAME, 400, 0, 200, 200, Color.WHITE)], "Add")
	var frame: DesignNode = state.document.nodes[state.document.nodes.size() - 1]
	var kids := [_node(DesignNode.TYPE_RECT, 410, 10, 20, 20, Color.RED), _node(DesignNode.TYPE_RECT, 440, 10, 20, 20, Color.RED), _node(DesignNode.TYPE_RECT, 470, 10, 20, 20, Color.BLUE)]
	for i in kids.size():
		kids[i].parent_id = frame.id
		kids[i].name = "Rectangle %d" % (i + 1)
	state.add_new_nodes(kids, "Add")
	state.set_selection([frame.id])
	await t.process_frame
	check(props._selection_colors_box.visible, "Selection colors shows for a frame with children")
	var section: SelectionColorsSection = props.selection_colors
	check_eq(section.get_entries().size(), 3, "white, red and blue")
	var rows := section._rows.get_children()
	check_eq(rows.size(), 3, "a row per colour")
	var red_row = rows.filter(func(row): return row.entry["key"] == SelectionColors.color_key(Color.RED))[0]
	red_row.hex.text = "00FF00"
	red_row._commit_hex()
	check_eq(state.document.get_node_by_id(kids[0].id).fill, Color.GREEN, "editing a hex changes every use")
	check_eq(state.document.get_node_by_id(kids[1].id).fill, Color.GREEN, "both reds")
	await t.process_frame
	var green_row = section._rows.get_children().filter(func(row): return row.entry["key"] == SelectionColors.color_key(Color.GREEN))[0]
	green_row._set_opacity(50.0, false)
	check_near(float(state.document.get_node_by_id(kids[0].id).fills[0]["opacity"]), 0.5, "opacity edits every use")
	# Many colours collapse behind "See all".
	var many := []
	for i in 8:
		var n := _node(DesignNode.TYPE_RECT, 410 + i * 10, 100, 5, 5, Color.from_hsv(i / 8.0, 0.8, 0.8))
		n.parent_id = frame.id
		many.append(n)
	state.add_new_nodes(many, "Add")
	state.set_selection([frame.id])
	await t.process_frame
	check_eq(section._rows.get_child_count(), SelectionColorsSection.COLLAPSED_ROWS, "long lists are cut short")
	check(section._more.visible and section._more.text.begins_with("See all"), "with a See all button")
	section._more.pressed.emit()
	check_eq(section._rows.get_child_count(), section.get_entries().size(), "See all shows every colour")
	# A single layer without children has no Selection colors.
	state.set_selection([kids[2].id])
	await t.process_frame
	check(not props._selection_colors_box.visible, "hidden for one plain layer")

	# Ctrl+R with several layers opens bulk rename.
	state.set_selection(kids.map(func(k): return k.id))
	check(t._key(main, KEY_R, true), "Ctrl+R handled")
	var dialog: BulkRenameDialog = main.active().rename_dialog
	check(dialog != null and dialog.visible, "the rename dialog opens")
	check_eq(dialog.title, "Rename 3 layers", "dialog title")
	dialog.insert_token(BulkRename.CURRENT_NAME)
	dialog.rename_edit.insert_text_at_caret(" / ")
	dialog.insert_token(BulkRename.NUMBER_UP)
	dialog._update()
	var preview := dialog.preview()
	check_eq(preview[0][1], "Rectangle 3 / 1", "preview shows the new names (%s)" % [preview])
	check(not dialog.get_ok_button().disabled, "Rename is enabled")
	dialog._order_button.pressed.emit()
	check(dialog.rename_edit.text.ends_with("$N"), "the order button switches the number token")
	dialog._apply()
	dialog.hide()
	check_eq(state.document.get_node_by_id(kids[0].id).name, "Rectangle 1 / 1", "layers renamed, counting down")
	# Ctrl+R with one layer renames it in the layers panel.
	state.set_selection([frame.id])
	check(t._key(main, KEY_R, true), "Ctrl+R with one layer")
	await t.process_frame
	await t.process_frame
	var row: LayerRow = main.layers.get_row(frame.id)
	check(row != null and row._rename_edit != null, "the layer's name field opens")
	if row and row._rename_edit:
		row._rename_edit.text = "Card"
		row._finish_rename(true)
	check_eq(frame.name, "Card", "renamed in place")
	main.queue_free()
	await t.process_frame
