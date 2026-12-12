extends RefCounted
## Tests for nested list levels, text styles on ranges, gradient and image
## fills on text, and text cut by rotated clipping frames. Run from
## tests/run_tests.gd, which owns check() and the scene tree.

var t: SceneTree


func _init(runner: SceneTree) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func run() -> void:
	t._test("nested list levels", _test_list_levels)
	t._test("Tab and Shift+Tab in lists", _test_list_keys)
	t._test("text styles on ranges", _test_range_styles)
	t._test("gradient and image fills on text", _test_text_paints)
	t._test("text in rotated clipping frames", _test_rotated_clip)


func _key(code: Key, shift := false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = code
	ev.shift_pressed = shift
	return ev


func _markers(n: DesignNode) -> Array:
	return n.get_text_layout().lines.map(func(l): return l["marker"].get("text", ""))


func _test_list_levels() -> void:
	check_eq(TextStyles.list_marker(TextStyles.LIST_BULLET, 0, 0), "•", "first level bullet")
	check_eq(TextStyles.list_marker(TextStyles.LIST_BULLET, 1, 0), "◦", "second level bullet")
	check_eq(TextStyles.list_marker(TextStyles.LIST_BULLET, 2, 0), "▪", "third level bullet")
	check_eq(TextStyles.list_marker(TextStyles.LIST_BULLET, 3, 0), "•", "bullets repeat")
	check_eq(TextStyles.list_marker(TextStyles.LIST_NUMBER, 0, 3), "3.", "first level numbers")
	check_eq(TextStyles.list_marker(TextStyles.LIST_NUMBER, 1, 2), "b.", "second level letters")
	check_eq(TextStyles.list_marker(TextStyles.LIST_NUMBER, 2, 4), "iv.", "third level roman numerals")
	check_eq(TextStyles.alpha_number(27), "aa", "letters past z")
	check_eq(TextStyles.roman_number(1994), "mcmxciv", "roman numerals")
	check_eq(TextStyles.clean_value("list_level", 99), TextStyles.MAX_LIST_LEVEL, "levels are capped")
	check_eq(TextStyles.clean_value("list_level", -2), 0, "levels start at 0")

	var n: DesignNode = t._text("one\ntwo\nthree\nfour\nfive", {"list_type": "number", "font_size": 20.0})
	var txt := n.text
	n.apply_dict({"styles": TextStyles.apply([], txt.length(), txt.find("two"), txt.find("four"), {"list_level": 1}, n.base_text_style())})
	check_eq(_markers(n), ["1.", "a.", "b.", "2.", "3."], "nested items count on their own and the outer count carries on")
	var lines: Array = n.get_text_layout().lines
	check(float(lines[1]["x"]) > float(lines[0]["x"]), "nested items are indented further")
	check(float(lines[1]["marker"]["x"]) > float(lines[0]["marker"]["x"]), "and so are their markers")
	check(is_equal_approx(float(lines[0]["x"]), float(lines[3]["x"])), "items back at the first level line up")
	# Text outside the list ends every count.
	n.apply_dict({"styles": TextStyles.apply(n.style_runs, txt.length(), txt.find("four"), txt.find("five"), {"list_type": "none"}, n.base_text_style())})
	check_eq(_markers(n), ["1.", "a.", "b.", "", "1."], "a plain paragraph restarts the numbering")
	# A deeper item after coming back out starts again from a.
	var m: DesignNode = t._text("a\nb\nc\nd", {"list_type": "number"})
	m.apply_dict({"styles": TextStyles.apply([], 7, 2, 4, {"list_level": 1}, m.base_text_style())})
	m.apply_dict({"styles": TextStyles.apply(m.style_runs, 7, 6, 7, {"list_level": 1}, m.base_text_style())})
	check_eq(_markers(m), ["1.", "a.", "2.", "a."], "each nested run counts from the start")

	# Files keep the levels.
	var copy := DesignNode.from_dict(n.to_dict())
	check_eq(_markers(copy), _markers(n), "list levels are saved")
	var whole: DesignNode = t._text("x", {"list_type": "bullet", "list_level": 2})
	check_eq(DesignNode.from_dict(whole.to_dict()).list_level, 2, "the layer's own level is saved")
	check_eq(_markers(whole), ["▪"], "a whole-layer level picks its bullet")


func _test_list_keys() -> void:
	var s: AppState = t._state()
	var n: DesignNode = t._text("first\nsecond\nthird", {"list_type": "bullet", "font_size": 16.0})
	s.add_new_nodes([n], "Add")
	n = s.document.get_node_by_id(n.id)
	var session := TextEditSession.new(s, n.id, false)
	session.set_caret(8)
	session.handle_key(_key(KEY_TAB))
	check_eq(n.text, "first\nsecond\nthird", "Tab in a list item types nothing")
	check_eq(_markers(n), ["•", "◦", "•"], "Tab nests the caret's item")
	session.handle_key(_key(KEY_TAB))
	check_eq(_markers(n), ["•", "▪", "•"], "Tab again goes one level deeper")
	session.handle_key(_key(KEY_TAB, true))
	session.handle_key(_key(KEY_TAB, true))
	check_eq(_markers(n), ["•", "•", "•"], "Shift+Tab moves it back out")
	session.handle_key(_key(KEY_TAB, true))
	check_eq(_markers(n), ["•", "•", "•"], "Shift+Tab at the first level does nothing")
	# A selection over several items nests them all, each from its level.
	session.set_caret(8)
	session.handle_key(_key(KEY_TAB))
	session.select_range(2, n.text.length())
	session.handle_key(_key(KEY_TAB))
	check_eq(_markers(n), ["◦", "▪", "◦"], "Tab nests every selected item")
	session.undo()
	check_eq(_markers(n), ["•", "◦", "•"], "nesting is one undo step")
	# Enter on an empty nested item moves it out; at the first level it ends the list.
	session.set_caret(n.text.length())
	session.handle_key(_key(KEY_ENTER))
	session.set_caret(n.text.length())
	session.handle_key(_key(KEY_TAB))
	check_eq(_markers(n)[3], "◦", "a new empty item can be nested")
	session.handle_key(_key(KEY_ENTER))
	check_eq(n.text, "first\nsecond\nthird\n", "Enter on an empty nested item adds no line")
	check_eq(_markers(n)[3], "•", "it moves the item out a level")
	session.handle_key(_key(KEY_ENTER))
	check_eq(_markers(n)[3], "", "then ends the list")
	# Backspace at the start of a nested item moves it out first.
	session.set_caret(6)
	session.handle_key(_key(KEY_BACKSPACE))
	check_eq(_markers(n)[1], "•", "Backspace at a nested item start moves it out")
	check_eq(n.text, "first\nsecond\nthird\n", "and keeps the text")
	session.handle_key(_key(KEY_BACKSPACE))
	check_eq(_markers(n)[1], "", "then removes the marker")
	# Outside a list Tab still types a tab.
	session.set_caret(n.text.length())
	session.handle_key(_key(KEY_TAB))
	check(n.text.ends_with("\t"), "Tab outside a list types a tab")
	session.handle_key(_key(KEY_TAB, true))
	check(n.text.ends_with("\t") and not n.text.ends_with("\t\t"), "Shift+Tab outside a list types nothing")
	session.finish()
	s.free()


func _test_range_styles() -> void:
	var s: AppState = t._state()
	var n: DesignNode = t._text("Hello brave world", {"font_size": 16.0})
	s.add_new_nodes([n], "Add")
	s.set_selection([])
	var sid := s.create_style("text_style_id", "Heading")
	s.update_style(sid, {"value": {"font_family": "Inter", "font_weight": 700, "font_italic": false, "font_size": 32.0, "line_height": 0.0,
		"line_height_unit": DesignNode.LINE_HEIGHT_AUTO, "letter_spacing": 0.0, "paragraph_spacing": 0.0, "paragraph_indent": 0.0,
		"text_case": TextStyles.CASE_ORIGINAL, "text_decoration": TextStyles.DECORATION_NONE}})
	n = s.document.get_node_by_id(n.id)
	var style := s.document.library.get_style(sid)
	var props := DesignLibrary.range_style_props(style)
	check_eq(props["text_style_id"], sid, "range props carry the style id")
	check(not props.has("paragraph_spacing"), "paragraph values stay with the layer")

	var session := TextEditSession.new(s, n.id, false)
	session.select_range(6, 11)
	session.apply_style(props)
	check_eq(n.text_style_values("text_style_id", 6, 11), [sid], "the style applies to the selected characters")
	check_eq(n.text_style_values("font_size", 6, 11), [32.0], "with its values")
	check_eq(n.text_style_values("font_size", 0, 5), [16.0], "the rest keeps its own")
	check_eq(n.text_style_id, "", "the layer's own style is unchanged")
	check_eq(s.get_style_users(sid).size(), 1, "a range counts as a use of the style")
	check(n.has_links(), "a range style links the layer")

	# Editing the style updates the range.
	var value: Dictionary = style["value"].duplicate()
	value["font_size"] = 40.0
	s.update_style(sid, {"value": value})
	check_eq(n.text_style_values("font_size", 6, 11), [40.0], "editing the style updates the range")
	check_eq(n.text_style_values("font_size", 0, 5), [16.0], "and leaves the rest alone")

	# Changing a styled value by hand detaches the range.
	session.select_range(6, 11)
	session.apply_style({"font_weight": 300})
	check_eq(n.text_style_values("text_style_id", 6, 11), [""], "a hand edit detaches the range")
	check_eq(n.text_style_values("font_size", 6, 11), [40.0], "keeping its values")
	session.undo()
	check_eq(n.text_style_values("text_style_id", 6, 11), [sid], "undo reattaches it")
	# Detaching on purpose.
	session.apply_style({"text_style_id": ""})
	check_eq(n.text_style_values("text_style_id", 6, 11), [""], "detach keeps the values without the style")
	session.undo()
	session.finish()

	# A layer that uses a style keeps a range with its own style when the
	# layer's style is synced.
	n = s.document.get_node_by_id(n.id)
	var body := s.document.library.get_style(s.create_style("text_style_id", "Body"))
	s.set_selection([n.id])
	s.apply_style(body["id"], "text_style_id")
	n = s.document.get_node_by_id(n.id)
	check_eq(n.text_style_id, body["id"], "the layer takes a style")
	check_eq(n.text_style_values("text_style_id", 6, 11), [body["id"]], "applying a style to the layer replaces range styles")
	s.undo_redo.undo()
	n = s.document.get_node_by_id(n.id)
	check_eq(n.text_style_values("text_style_id", 6, 11), [sid], "undo brings the range style back")
	s.document.set_node_props(n.id, {"text_style_id": body["id"]})
	var bv: Dictionary = body["value"].duplicate()
	bv["font_size"] = 18.0
	s.update_style(body["id"], {"value": bv})
	check_eq(n.text_style_values("font_size", 0, 5), [18.0], "the layer follows its style")
	check_eq(n.text_style_values("font_size", 6, 11), [40.0], "the range follows its own")

	# Files keep range styles.
	var copy := DesignNode.from_dict(n.to_dict())
	check_eq(copy.text_style_values("text_style_id", 6, 11), [sid], "range styles are saved")
	# Dev Mode lists the range's style.
	var rows: Array = DevInspect.typography(s.document, n)
	check(rows.any(func(r): return r[0] == "Range styles" and str(r[1]).contains("Heading")), "Dev Mode lists range styles")
	check(DevInspect.used_styles(s.document, n).any(func(e): return e["id"] == sid), "and counts them as used styles")
	# A deleted style leaves the range's values.
	s.delete_style(sid)
	check_eq(n.text_style_values("font_size", 6, 11), [40.0], "a deleted style leaves the values")
	s.free()


func _gradient() -> Dictionary:
	var g := Paint.gradient(Paint.LINEAR, Color.RED)
	g["stops"] = [{"position": 0.0, "color": "ff0000", "opacity": 1.0}, {"position": 1.0, "color": "0000ff", "opacity": 1.0}]
	# Left to right.
	g["handles"] = [[0.0, 0.5], [1.0, 0.5], [0.0, 0.0]]
	return g


func _test_text_paints() -> void:
	var n: DesignNode = t._text("MMMM", {"font_size": 60.0, "font_weight": 900})
	check(not n.uses_text_paints(), "one solid fill is plain text")
	check(n.can_hold_image_paint(), "text can take an image fill")
	check(not n.accepts_image_fill(), "but dropped images still make a new layer")
	n.fills = [_gradient()]
	check(n.uses_text_paints(), "a gradient fill paints the characters")
	var c := n.text_display_color()
	check(c.r > 0.3 and c.b > 0.3, "the stand-in colour is the gradient's middle (%s)" % c)
	var two: DesignNode = t._text("x")
	two.fills = [Paint.solid(Color.RED), Paint.solid(Color.BLUE, 0.5)]
	check(two.uses_text_paints(), "stacked fills paint the characters")

	# Canvas: painted text gets a mask surface; own-colour characters follow.
	var doc := DesignDocument.new()
	n.apply_dict({"styles": TextStyles.apply([], 4, 3, 4, {"fill": "00ff00ff"}, n.base_text_style())})
	doc.add_node(n)
	var plain: DesignNode = t._text("plain")
	doc.add_node(plain)
	var ops := CanvasContent.collect(doc)
	var texts := ops.filter(func(o): return o["part"] == "text")
	check_eq(texts.size(), 3, "a mask, the own-colour characters and the plain text")
	check(texts[0].get("paint", false), "the first draws the mask")
	check_eq(int(texts[1].get("mode", 0)), CanvasView.TEXT_OWN, "the second the characters with their own colour")
	var plan := CanvasContent.plan(ops)
	var paint_segments := plan.filter(func(seg): return seg.get("paint", false))
	check_eq(paint_segments.size(), 1, "one paint surface")
	check_eq(paint_segments[0]["items"].size(), 1, "holding only the mask")
	check(texts[0]["pair"]["surface"], "the mask knows it has a surface")
	check(plan.find(paint_segments[0]) < plan.size() - 1, "later layers go on a surface after it")
	# Drawn without the surfaces (effects proxies), both ops fall back.
	var lone := []
	CanvasContent.collect_tree(n, doc.get_child_map(), 1.0, PackedVector2Array(), Paint.BLEND_NORMAL, lone)
	check(not lone[0]["pair"]["surface"], "outside a plan there is no surface")

	# A shadowed frame holding painted text is split around its contents.
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.size = Vector2(300, 100)
	var shadow := DesignEffect.create(DesignEffect.DROP_SHADOW)
	frame.effects = [shadow]
	var fdoc := DesignDocument.new()
	fdoc.add_node(frame)
	var inner: DesignNode = t._text("Hi", {"font_size": 40.0})
	inner.fills = [_gradient()]
	inner.parent_id = frame.id
	fdoc.add_node(inner)
	var renderer := EffectsRenderer.new()
	var fops := CanvasContent.collect(fdoc, false, renderer)
	var parts := fops.map(func(o): return o["part"])
	check_eq(parts, ["effects_under", "fills", "text", "effects_over"], "shadows under, the contents, then inner shadows")
	check(EffectsRenderer.needs_split(frame, fdoc.get_child_map()), "the frame needs splitting")
	frame.effects = [DesignEffect.create(DesignEffect.LAYER_BLUR)]
	check(not EffectsRenderer.needs_split(frame, fdoc.get_child_map()), "but not with a layer blur")
	renderer.free()

	# Export: the gradient paints the glyph path.
	var edoc := DesignDocument.new()
	var g: DesignNode = t._text("MMMM", {"font_size": 60.0, "font_weight": 900})
	g.fills = [_gradient()]
	edoc.add_node(g)
	var svg: String = t._render_svg(edoc, g)
	check(svg.contains("<linearGradient"), "SVG has the gradient")
	check(svg.contains("url(#"), "and the glyphs use it")
	var img: Image = t._render_png(edoc, g)
	var left := Color(0, 0, 0, 0)
	var right := Color(0, 0, 0, 0)
	var y := img.get_height() / 2
	for x in img.get_width():
		var px := img.get_pixel(x, y)
		if px.a > 0.9:
			if left.a == 0.0:
				left = px
			right = px
	check(left.r > left.b, "PNG starts red (%s)" % left)
	check(right.b > right.r, "and ends blue (%s)" % right)
	# Own-colour characters keep their colour in exports.
	g.apply_dict({"styles": TextStyles.apply([], 4, 3, 4, {"fill": "00ff00ff"}, g.base_text_style())})
	svg = t._render_svg(edoc, g)
	check(svg.to_upper().contains('FILL="#00FF00"'), "own-colour characters export in their colour")
	# Image fills.
	var pic := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	pic.fill(Color(0.0, 0.8, 0.2))
	var key := edoc.add_image(pic.save_png_to_buffer())
	var im: DesignNode = t._text("MMMM", {"font_size": 60.0, "font_weight": 900})
	im.fills = [Paint.image(key)]
	edoc.add_node(im)
	svg = t._render_svg(edoc, im)
	check(svg.contains("<image") and svg.contains("clip-path"), "image fills export clipped to the glyphs")
	var greens := 0
	var rendered: Image = t._render_png(edoc, im)
	for yy in rendered.get_height():
		for xx in rendered.get_width():
			var px := rendered.get_pixel(xx, yy)
			if px.a > 0.9 and px.g > 0.6 and px.r < 0.2:
				greens += 1
	check(greens > 100, "the image shows through the characters (%d px)" % greens)
	var css := DevInspect.css(edoc, g)
	check(css.contains("background-clip: text;") and css.contains("linear-gradient"), "Dev Mode CSS clips the gradient to the text")
	check(css.contains("color: transparent;"), "with transparent text colour")
	check(DevInspect.css(edoc, plain).contains("color: "), "plain text keeps its colour")

	# Image paints can be put on text layers from the picker.
	var s: AppState = t._state()
	var tx: DesignNode = t._text("Hi")
	s.add_new_nodes([tx], "Add")
	var k2 := s.document.add_image(pic.save_png_to_buffer())
	s.set_image_fill([tx.id], k2)
	check(Paint.is_image(s.document.get_node_by_id(tx.id).fills[0]), "set_image_fill fills text with an image")
	s.free()


func _test_rotated_clip() -> void:
	check(CanvasView._is_convex(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])), "a square is convex")
	check(not CanvasView._is_convex(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(5, 2), Vector2(10, 10), Vector2(0, 10)])), "a notched shape is not")
	var turned := Transform2D(0.4, Vector2(50, 50)) * PackedVector2Array([Vector2(-40, -40), Vector2(40, -40), Vector2(40, 40), Vector2(-40, 40)])
	check(CanvasView._rect_inside(Rect2(45, 45, 10, 10), turned), "a small box sits inside a turned square")
	check(not CanvasView._rect_inside(Rect2(0, 0, 20, 20), turned), "its corner does not")

	# Export of text crossing a rotated frame's edge stays clipped.
	var doc := DesignDocument.new()
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.size = Vector2(100, 60)
	frame.clip_content = true
	frame.rotation = 30.0
	frame.fill = Color.WHITE
	doc.add_node(frame)
	var txt: DesignNode = t._text("Long clipped line of text", {"font_size": 30.0, "x": 10.0, "y": 10.0})
	txt.parent_id = frame.id
	doc.add_node(txt)
	var svg: String = t._render_svg(doc, frame)
	check(svg.contains("clip-path"), "the frame clips its text in SVG")


func run_ui() -> void:
	t._current = "text polish UI"
	print("• text polish UI")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var props: PropertiesPanel = main.properties
	var n: DesignNode = t._text("one\ntwo", {"font_size": 20.0, "list_type": "bullet"})
	state.add_new_nodes([n], "Add")
	n = state.document.get_node_by_id(n.id)

	# Tab from the keyboard while editing on the canvas.
	canvas.begin_text_edit(n.id)
	canvas.text_session.set_caret(5)
	t._canvas_key(canvas, KEY_TAB)
	check_eq(_markers(n), ["•", "◦"], "Tab on the canvas nests the item")
	t._canvas_key(canvas, KEY_TAB, false, true)
	check_eq(_markers(n), ["•", "•"], "Shift+Tab on the canvas moves it out")

	# A text style picked while characters are selected applies to them.
	state.set_selection([n.id])
	canvas.begin_text_edit(n.id)
	await t.process_frame
	var sid: String = state.edit_library(func(lib: DesignLibrary):
		var st := DesignLibrary.make_style(DesignLibrary.KIND_TEXT, "Big", {"font_family": "Inter", "font_weight": 700, "font_italic": false, "font_size": 36.0,
			"line_height": 0.0, "line_height_unit": DesignNode.LINE_HEIGHT_AUTO, "letter_spacing": 0.0, "paragraph_spacing": 0.0, "paragraph_indent": 0.0,
			"text_case": TextStyles.CASE_ORIGINAL, "text_decoration": TextStyles.DECORATION_NONE})
		lib.styles.append(st)
		return st["id"], "Add style")
	canvas.text_session.select_range(4, 7)
	await t.process_frame
	props._open_style_picker("text_style_id", Vector2.ZERO)
	props._on_library_picked("style", sid)
	await t.process_frame
	check_eq(n.text_style_values("text_style_id", 4, 7), [sid], "the picker applies the style to the selection")
	check_eq(n.text_style_values("font_size", 0, 3), [20.0], "and not to the rest")
	check_eq(n.text_style_id, "", "the layer keeps no style")
	props._refresh_typography([n])
	check(props._text_style_row.visible, "the style row shows for the selected characters")
	check_eq(props._text_style_name.text, "Big", "with the style's name")
	canvas.text_session.select_range(0, 3)
	await t.process_frame
	props._refresh_typography([n])
	check(not props._text_style_row.visible, "characters without the style show their values")
	# Create a style from the selected characters.
	props._pick_context = {"style_key": "text_style_id"}
	props._on_library_create()
	var made := str(n.text_style_values("text_style_id", 0, 3)[0])
	check(made != "" and made != sid and state.document.library.has_style(made), "creating a style while editing applies it to the selection")
	props.library_picker.hide()
	props.style_editor.hide()
	# Detach from the style row.
	canvas.text_session.select_range(4, 7)
	await t.process_frame
	props._pick_context = {"style_key": "text_style_id"}
	props._on_library_detach()
	check_eq(n.text_style_values("text_style_id", 4, 7), [""], "detaching keeps the values without the style")
	check_eq(n.text_style_values("font_size", 4, 7), [36.0], "values stay")
	t._canvas_key(canvas, KEY_ESCAPE)

	# The picker offers images for text fills, and painted text draws.
	state.set_selection([n.id])
	await t.process_frame
	props._open_picker(props._fill_section, 0, Vector2.ZERO)
	check(props._picker.allow_image, "the Image tab is offered for text")
	props._picker.hide()
	var g := Paint.gradient(Paint.LINEAR, Color.RED)
	state.set_props([n.id], {"fills": [g]}, "Gradient")
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.size = Vector2(60, 40)
	frame.rotation = 25.0
	frame.clip_content = true
	frame.effects = [DesignEffect.create(DesignEffect.DROP_SHADOW)]
	state.add_new_nodes([frame], "Frame")
	state.document.set_node_props(n.id, {"parent_id": frame.id, "x": 10.0, "y": 10.0})
	var other: DesignNode = t._text("turned", {"font_size": 24.0, "x": 300.0, "y": 0.0})
	other.rotation = -30.0
	state.add_new_nodes([other], "Add")
	canvas.queue_redraw()
	await t.process_frame
	await t.process_frame
	var content: CanvasContent = canvas._content
	check(content._plan.any(func(seg): return seg.get("paint", false)), "painted text gets its own surface on the canvas")
	var paint_surface: Control = null
	for sfc in content._surfaces:
		if sfc.clip_children == CanvasItem.CLIP_CHILDREN_ONLY:
			paint_surface = sfc
	check(paint_surface != null and paint_surface.get_child_count(true) == 1, "the surface clips a paint child to the glyphs")
	main.queue_free()
	await t.process_frame
