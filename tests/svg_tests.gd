extends RefCounted
## Tests for SVG import and the Copy/Paste as commands. Run from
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


func _import(svg: String, doc: DesignDocument = null) -> Array:
	var r := SvgImporter.import_svg(svg, "Test", doc)
	return r["nodes"]


func _of_type(nodes: Array, type: String) -> Array:
	return nodes.filter(func(n): return n.type == type)


func _svg(body: String, attrs := 'width="100" height="100"') -> String:
	return '<svg xmlns="http://www.w3.org/2000/svg" %s>%s</svg>' % [attrs, body]


func run() -> void:
	_test_path_data()
	_test_transforms_and_colors()
	_test_shapes()
	_test_paint()
	_test_structure()
	_test_text_and_images()
	_test_untrusted()
	_test_import_in_editor()
	_test_copy_as()
	_test_paste_modes()
	_test_properties()


func _test_path_data() -> void:
	var paths := SvgPath.parse("M10 10 h10 v10 H10 Z")
	check_eq(paths.size(), 1, "one sub-path")
	check_eq(paths[0]["points"], PackedVector2Array([Vector2(10, 10), Vector2(20, 10), Vector2(20, 20), Vector2(10, 20)]), "H and V lines")
	check(paths[0]["closed"], "Z closes the path")
	paths = SvgPath.parse("M1.5.5-1e1,2L3 4")
	check_eq(paths[0]["points"], PackedVector2Array([Vector2(1.5, 0.5), Vector2(-10, 2), Vector2(3, 4)]), "compact numbers and implicit lines after a move")
	paths = SvgPath.parse("m10 10 l10 0 l0 10 z m5 5 l1 0 l0 1z")
	check_eq(paths.size(), 2, "two relative sub-paths")
	check_eq(paths[1]["points"][0], Vector2(15, 15), "a relative move after Z starts from the closed path's start")
	paths = SvgPath.parse("M0 0 L10 0 L10 10 L0 0 Z")
	check_eq(paths[0]["points"].size(), 3, "a closing vertex on the start point is folded in")
	paths = SvgPath.parse("M0 0 C 0 10 10 10 10 0 S 20 -10 20 0")
	check_eq(paths[0]["points"].size(), 3, "cubic and smooth cubic")
	check_eq(paths[0]["outs"][0], Vector2(0, 10), "first control point as an out handle")
	check_eq(paths[0]["ins"][1], Vector2(0, 10), "second control point as an in handle")
	check_eq(paths[0]["outs"][1], Vector2(0, -10), "smooth cubic mirrors the previous handle")
	paths = SvgPath.parse("M0 0 Q 15 15 30 0 T 60 0")
	check_eq(paths[0]["points"].size(), 3, "quadratic curves become cubic ones")
	check_near(paths[0]["outs"][0], Vector2(10, 10), "quadratic control at two thirds")
	check_near(paths[0]["outs"][1], Vector2(10, -10), "smooth quadratic reflects the control point")
	paths = SvgPath.parse("M0 0 A 10 10 0 0 1 20 0")
	var pts: PackedVector2Array = paths[0]["points"]
	check_near(pts[-1], Vector2(20, 0), "arc ends at its end point")
	check_eq(pts.size(), 3, "a half circle is two curves")
	var mid := PathGeometry.cubic_point(PathGeometry.segment(pts, paths[0]["ins"], paths[0]["outs"], 0), 1.0)
	check_near(mid, Vector2(10, -10), "sweep flag 1 bulges upward on screen", 0.01)
	paths = SvgPath.parse("M0 0a5 5 0 1110 0")
	check_near(paths[0]["points"][-1], Vector2(10, 0), "packed arc flags")
	paths = SvgPath.parse("M0 0 L10 0 L oops 5")
	check_eq(paths[0]["points"].size(), 2, "parsing stops at an error and keeps what came before")
	check(SvgPath.parse("").is_empty() and SvgPath.parse("hello").is_empty() and SvgPath.parse("M5 5").is_empty(), "nothing drawn, no paths")
	var square := SvgPath.parse("M0 0 H10 V10 H0 Z M2 2 H8 V8 H2 Z")
	var oriented := SvgPath.orient_even_odd(square)
	var outer := PathGeometry.flatten(oriented[0]["points"], oriented[0]["ins"], oriented[0]["outs"], true)
	var inner := PathGeometry.flatten(oriented[1]["points"], oriented[1]["ins"], oriented[1]["outs"], true)
	check(Geometry2D.is_polygon_clockwise(outer) != Geometry2D.is_polygon_clockwise(inner), "even-odd holes run the other way")


func _test_transforms_and_colors() -> void:
	check_near(SvgImporter.parse_transform("translate(10 20)") * Vector2.ZERO, Vector2(10, 20), "translate")
	check_near(SvgImporter.parse_transform("translate(10,20) scale(2)") * Vector2(1, 1), Vector2(12, 22), "transforms apply right to left")
	check_near(SvgImporter.parse_transform("rotate(90 10 10)") * Vector2(20, 10), Vector2(10, 20), "rotate about a point (clockwise on screen)")
	check_near(SvgImporter.parse_transform("matrix(1 0 0 1 5 6)") * Vector2.ZERO, Vector2(5, 6), "matrix")
	check_near(SvgImporter.parse_transform("skewX(45)") * Vector2(0, 10), Vector2(10, 10), "skewX")
	check_eq(SvgImporter.parse_transform("bogus(1)"), Transform2D.IDENTITY, "unknown functions are ignored")
	var parts := SvgImporter.decompose(SvgImporter.parse_transform("rotate(30)"))
	check(parts["ok"], "rotation decomposes")
	check_near(parts["rotation"], -30.0, "SVG turns clockwise; the editor counts counter-clockwise")
	check(not SvgImporter.decompose(SvgImporter.parse_transform("skewX(20)"))["ok"], "skew does not decompose")
	check(SvgImporter.decompose(SvgImporter.parse_transform("scale(-1 1)"))["flip"], "a mirror is a flip")
	check_eq(SvgImporter.parse_color("#f00"), Color(1, 0, 0), "short hex")
	check_near(SvgImporter.parse_color("#00ff0080").a, 128.0 / 255.0, "hex with alpha")
	check_eq(SvgImporter.parse_color("rgb(0, 0, 255)"), Color(0, 0, 1), "rgb()")
	check_near(SvgImporter.parse_color("rgba(255,0,0,.5)").a, 0.5, "rgba()")
	check_near(SvgImporter.parse_color("rgb(100%, 0%, 0%)").r, 1.0, "rgb() percentages")
	check_eq(SvgImporter.parse_color("RebeccaPurple"), Color("663399"), "named colours")
	check_near(SvgImporter.parse_color("hsl(120, 100%, 50%)").g, 1.0, "hsl()")
	check_eq(SvgImporter.parse_color("nonsense"), null, "unknown colours are rejected")
	check_eq(SvgImporter.parse_color("#12"), null, "bad hex is rejected")


func _test_shapes() -> void:
	var nodes := _import(_svg('<rect x="10" y="10" width="20" height="10" rx="2"/><circle cx="50" cy="50" r="10"/><line x1="0" y1="0" x2="10" y2="10" stroke="red" stroke-linecap="round"/><polygon points="0,0 10,0 5,10"/><polyline points="0 0 5 5 10 0" fill="none" stroke="black"/>', 'width="200" height="100" viewBox="0 0 100 50"'))
	var frame: DesignNode = nodes[0]
	check(frame.is_frame(), "the import is a frame")
	check_eq(frame.name, "Test", "named after the file")
	check_eq(frame.size, Vector2(200, 100), "frame takes the SVG's size")
	check(frame.fills.is_empty() and frame.clip_content, "frame has no fill and clips")
	var rect: DesignNode = _of_type(nodes, DesignNode.TYPE_RECT)[0]
	check_eq(rect.get_rect(), Rect2(20, 20, 40, 20), "the view box scales the rectangle")
	check_eq(rect.corner_radius, 4.0, "corner radius scales too")
	check_eq(rect.parent_id, frame.id, "layers go into the frame")
	check_eq(rect.fills[0]["color"], "000000", "fill defaults to black")
	check(rect.strokes.is_empty(), "stroke defaults to none")
	var ellipse: DesignNode = _of_type(nodes, DesignNode.TYPE_ELLIPSE)[0]
	check_eq(ellipse.get_rect(), Rect2(80, 80, 40, 40), "circles become ellipses")
	var line: DesignNode = _of_type(nodes, DesignNode.TYPE_LINE)[0]
	check_eq(line.position, Vector2.ZERO, "line start")
	check_eq(line.size, Vector2(20, 20), "line end")
	check_eq(line.end_cap, DesignNode.CAP_ROUND, "round line caps")
	check_eq(line.stroke_width, 2.0, "stroke width scales")
	check_eq(line.stroke_align, Paint.STROKE_CENTER, "SVG strokes are centred")
	var vectors := _of_type(nodes, DesignNode.TYPE_VECTOR)
	check_eq(vectors.size(), 2, "polygons and polylines become vectors")
	check(vectors[0].path_closed and not vectors[1].path_closed, "polygons close and polylines do not")
	check(vectors[1].fills.is_empty(), "fill none")
	# A skewed rectangle cannot be a rectangle layer: it becomes a vector.
	nodes = _import(_svg('<rect width="10" height="10" transform="skewX(30)"/>'))
	check_eq(_of_type(nodes, DesignNode.TYPE_VECTOR).size(), 1, "skewed shapes become vectors")
	# A rotated group turns its shapes.
	nodes = _import(_svg('<g transform="rotate(30 50 50)"><rect x="40" y="45" width="20" height="10"/></g>'))
	rect = _of_type(nodes, DesignNode.TYPE_RECT)[0]
	check_near(rect.rotation, -30.0, "rotation carries over")
	check_near(rect.get_center(), Vector2(50, 50), "rotated about the right point")
	# Even-odd paths keep their holes.
	nodes = _import(_svg('<path fill-rule="evenodd" d="M0 0H100V100H0ZM25 25H75V75H25Z"/>'))
	var donut: DesignNode = _of_type(nodes, DesignNode.TYPE_VECTOR)[0]
	check(donut.has_subpaths(), "two sub-paths")
	var region: Array = donut.get_path_region()["fills"]
	var hits := func(p: Vector2) -> bool:
		return region.any(func(poly): return Geometry2D.is_point_in_polygon(p, poly))
	check(hits.call(Vector2(10, 10)), "the ring is filled")
	check(not hits.call(Vector2(50, 50)), "the hole stays empty")


func _test_paint() -> void:
	var svg := _svg('''<style>.a { fill: #00f } #b { stroke: red; stroke-width: 4 } polygon { fill: green }</style>
		<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="red"/><stop offset="100%" style="stop-color: blue; stop-opacity: .5"/></linearGradient>
		<linearGradient id="g2" href="#g" x2="0" y2="1"/>
		<radialGradient id="r" gradientUnits="userSpaceOnUse" cx="50" cy="50" r="25"><stop offset="0" stop-color="white"/><stop offset="1" stop-color="black"/></radialGradient></defs>
		<rect width="10" height="10"/>
		<rect class="a" width="10" height="10"/>
		<rect class="a" style="fill: yellow" width="10" height="10"/>
		<ellipse id="b" cx="5" cy="5" rx="5" ry="5" fill="url(#g)" fill-opacity="0.5" opacity="0.25"/>
		<ellipse cx="5" cy="5" rx="5" ry="5" fill="url(#g2)"/>
		<rect x="25" y="25" width="50" height="50" fill="url(#r)"/>
		<rect width="10" height="10" fill="url(#missing) #123456"/>
		<g fill="red" color="lime"><rect width="1" height="1"/><rect width="1" height="1" fill="currentColor"/></g>
		<polygon points="0,0 1,0 1,1" fill="red"/>''')
	var nodes := _import(svg)
	var rects := _of_type(nodes, DesignNode.TYPE_RECT)
	check_eq(_of_type(nodes, DesignNode.TYPE_VECTOR)[0].fills[0]["color"], "008000", "style sheet rules beat presentation attributes")
	check_eq(rects[0].fills[0]["color"], "000000", "default fill")
	check_eq(rects[1].fills[0]["color"], "0000ff", "class rules")
	check_eq(rects[2].fills[0]["color"], "ffff00", "the style attribute wins")
	var ellipses := _of_type(nodes, DesignNode.TYPE_ELLIPSE)
	var grad: Dictionary = ellipses[0].fills[0]
	check_eq(grad["type"], Paint.LINEAR, "linear gradient")
	check_eq(grad["stops"].size(), 2, "gradient stops")
	check_near(grad["stops"][1]["opacity"], 0.5, "stop opacity from a style")
	check_near(grad["opacity"], 0.5, "fill opacity on the paint")
	check_near(ellipses[0].opacity, 0.25, "layer opacity")
	check_near(Vector2(grad["handles"][0][0], grad["handles"][0][1]), Vector2(0, 0), "gradient start in the layer's box")
	check_near(Vector2(grad["handles"][1][0], grad["handles"][1][1]), Vector2(1, 0), "gradient end in the layer's box")
	check_eq(ellipses[0].strokes[0]["color"], "ff0000", "id rules")
	check_eq(ellipses[0].stroke_width, 4.0, "stroke width from a rule")
	var inherited: Dictionary = ellipses[1].fills[0]
	check_eq(inherited["stops"].size(), 2, "stops are inherited through href")
	check_near(Vector2(inherited["handles"][1][0], inherited["handles"][1][1]), Vector2(0, 1), "attributes override the inherited gradient")
	var radial: Dictionary = rects[3].fills[0]
	check_eq(radial["type"], Paint.RADIAL, "radial gradient")
	check_near(Vector2(radial["handles"][0][0], radial["handles"][0][1]), Vector2(0.5, 0.5), "user-space centre mapped into the box")
	check_near(Vector2(radial["handles"][1][0], radial["handles"][1][1]), Vector2(1.0, 0.5), "radius mapped into the box")
	check_eq(rects[4].fills[0]["color"], "123456", "fallback colour after a missing reference")
	check_eq(rects[5].fills[0]["color"], "ff0000", "fill is inherited from the group")
	check_eq(rects[6].fills[0]["color"], "00ff00", "currentColor")


func _test_structure() -> void:
	var svg := _svg('''<defs><clipPath id="c"><circle cx="50" cy="50" r="20"/></clipPath>
		<mask id="m"><rect width="100" height="100" fill="white"/></mask>
		<symbol id="s" viewBox="0 0 10 10"><rect width="10" height="10"/></symbol>
		<rect id="loop" width="1" height="1"/></defs>
		<g id="Layer 1" opacity="0.5"><rect width="5" height="5"/></g>
		<g></g>
		<g clip-path="url(#c)"><rect width="100" height="100" fill="green"/></g>
		<rect mask="url(#m)" width="10" height="10"/>
		<use href="#s" x="20" y="20" width="20" height="20"/>
		<use href="#loop" x="5"/>
		<rect display="none" width="5" height="5"/>
		<rect visibility="hidden" width="5" height="5"/>
		<switch><rect width="3" height="3"/><rect width="4" height="4"/></switch>''')
	var nodes := _import(svg)
	var groups := _of_type(nodes, DesignNode.TYPE_GROUP)
	check_eq(groups[0].name, "Layer 1", "groups are named after their id")
	check_near(groups[0].opacity, 0.5, "group opacity")
	check(not nodes.any(func(n): return n.is_group() and not nodes.any(func(c): return c.parent_id == n.id)), "empty groups are dropped")
	var clip_group: DesignNode = groups.filter(func(g): return g.name == "Mask group")[0]
	var clip_kids := nodes.filter(func(n): return n.parent_id == clip_group.id)
	check(clip_kids[0].is_mask and clip_kids[0].mask_type == DesignNode.MASK_VECTOR, "a clip path becomes a vector mask at the bottom of a mask group")
	check_eq(clip_kids[0].get_rect(), Rect2(30, 30, 40, 40), "the mask has the clip shape")
	var lum := nodes.filter(func(n): return n.is_mask and n.mask_type == DesignNode.MASK_LUMINANCE)
	check_eq(lum.size(), 1, "a mask element becomes a luminance mask")
	var used := nodes.filter(func(n): return n.type == DesignNode.TYPE_RECT and n.get_rect() == Rect2(20, 20, 20, 20))
	check_eq(used.size(), 1, "symbols are drawn through use with their view box")
	check(nodes.any(func(n): return n.type == DesignNode.TYPE_RECT and n.get_rect() == Rect2(5, 0, 1, 1)), "use draws referenced shapes")
	check(nodes.any(func(n): return n.type == DesignNode.TYPE_RECT and n.size == Vector2(5, 5) and not n.visible), "visibility hidden keeps a hidden layer")
	check_eq(nodes.filter(func(n): return n.type == DesignNode.TYPE_RECT and n.size == Vector2(5, 5)).size(), 2, "display none is skipped")
	check(nodes.any(func(n): return n.size == Vector2(3, 3)) and not nodes.any(func(n): return n.size == Vector2(4, 4)), "switch draws its first child")
	# Depth-first order: every parent comes before its children.
	var seen := {}
	var ordered := true
	for n in nodes:
		if n.parent_id != "" and not seen.has(n.parent_id):
			ordered = false
		seen[n.id] = true
	check(ordered, "parents come before their children")
	# A view box without a size, and a nested svg.
	nodes = _import('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><svg x="12" y="0" width="12" height="12" viewBox="0 0 24 24"><rect width="24" height="24"/></svg></svg>')
	check_eq(nodes[0].size, Vector2(24, 24), "the view box gives the size")
	check_eq(_of_type(nodes, DesignNode.TYPE_RECT)[0].get_rect(), Rect2(12, 0, 12, 12), "nested svg viewports")


func _test_text_and_images() -> void:
	var doc := DesignDocument.new()
	var img := Image.create(4, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	var data := Marshalls.raw_to_base64(img.save_png_to_buffer())
	var svg := _svg('''<text x="10" y="40" font-family="'Nope', sans-serif" font-size="20" font-weight="bold" fill="#333">Fish &amp;amp; chips <tspan x="10" dy="24">and peas</tspan></text>
		<text x="50" y="80" text-anchor="middle" font-size="10">Mid</text>
		<image x="0" y="0" width="8" height="4" href="data:image/png;base64,%s"/>''' % data)
	var nodes := _import(svg, doc)
	var texts := _of_type(nodes, DesignNode.TYPE_TEXT)
	check_eq(texts.size(), 2, "text layers")
	check_eq(texts[0].text, "Fish &amp; chips\nand peas", "text content, lines from tspans, entities decoded once")
	check_eq(texts[0].font_size, 20.0, "font size")
	check_eq(texts[0].font_weight, 700, "bold")
	check_eq(texts[0].font_family, FontLibrary.DEFAULT_FAMILY, "unknown fonts fall back")
	check_eq(texts[0].fills[0]["color"], "333333", "text colour")
	var layout: TextLayout = texts[0].get_text_layout()
	check_near(texts[0].position.y + float(layout.lines[0]["baseline"]), 40.0, "the first baseline sits on y", 0.01)
	check_near(texts[0].position.x, 10.0, "text starts at x")
	check_near(texts[1].get_center().x, 50.0, "middle anchor centres the text", 0.01)
	check_eq(texts[1].text_align, DesignNode.ALIGN_CENTER, "middle anchor is centre alignment")
	var images := _of_type(nodes, DesignNode.TYPE_RECT)
	check_eq(images.size(), 1, "embedded images")
	check(Paint.is_image(images[0].fills[0]), "an image fill")
	check(doc.has_image(images[0].fills[0]["image"]), "the image is in the document's store")
	check_eq(images[0].size, Vector2(8, 4), "image size")


func _test_untrusted() -> void:
	var doc := DesignDocument.new()
	var nodes := _import(_svg('<image href="https://example.com/a.png" width="10" height="10"/><image href="file:///etc/passwd" width="10" height="10"/><use href="other.svg#x"/><style>@import url(https://example.com/x.css); rect { fill: red }</style><rect width="2" height="2" fill="url(https://example.com/#g)"/><script>alert(1)</script><foreignObject><div>hi</div></foreignObject>'), doc)
	check_eq(nodes.size(), 2, "external references are skipped, nothing else breaks")
	check(doc.images.is_empty(), "nothing loaded from outside")
	check(nodes[1].fills.is_empty(), "an external paint server paints nothing")
	var laughs := '<?xml version="1.0"?><!DOCTYPE svg [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">]><svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><text y="10">&b;</text></svg>'
	nodes = _import(laughs)
	check(nodes.size() <= 2, "custom entities are never expanded")
	if nodes.size() == 2:
		check(nodes[1].text.length() < 10, "entity text stays short")
	check(SvgImporter.import_svg("not xml at all", "x")["nodes"].is_empty(), "garbage is rejected")
	check(SvgImporter.import_svg("<html><body/></html>", "x")["error"] != "", "a non-SVG document is rejected")
	var deep := ""
	for i in 400:
		deep += "<g>"
	deep += '<rect width="1" height="1"/>'
	for i in 400:
		deep += "</g>"
	nodes = _import(_svg(deep))
	check(nodes.size() < 200, "nesting is capped")
	nodes = _import(_svg('<rect x="1e30" width="1e30" height="5"/><path d="M0 0 L1e300 1e300"/><circle r="-5"/>'))
	check(nodes.all(func(n): return absf(n.position.x) <= 1e7 and n.size.x <= 1e7), "huge numbers are clamped")
	var self_use := _svg('<g id="a"><use href="#a"/><rect width="1" height="1"/></g>')
	nodes = _import(self_use)
	check(nodes.size() < 50, "use cycles stop")
	check(SvgImporter.looks_like_svg('<?xml version="1.0"?>\n<svg></svg>'), "markup with a declaration looks like SVG")
	check(not SvgImporter.looks_like_svg("hello <svg>"), "text mentioning svg does not")


func _test_import_in_editor() -> void:
	var s: AppState = t._state()
	var id := s.import_svg(_svg('<g><rect width="10" height="10" fill="red"/><circle cx="50" cy="50" r="10"/></g>'), Vector2(500, 500), "Icon")
	check(id != "", "imported")
	var frame := s.document.get_node_by_id(id)
	check_eq(frame.get_rect(), Rect2(450, 450, 100, 100), "the frame is centred on the point")
	check_eq(s.selection, [id], "the frame is selected")
	check_eq(s.document.get_node_count(), 4, "frame, group and two shapes")
	var group: DesignNode = s.document.get_children(id)[0]
	check(group.is_group(), "the group is kept")
	check_eq(group.get_rect(), Rect2(450, 450, 60, 60), "the group fits its children")
	s.undo_redo.undo()
	check_eq(s.document.get_node_count(), 0, "one undo step removes the import")
	s.undo_redo.redo()
	check_eq(s.document.get_node_count(), 4, "redo brings it back")
	check_eq(s.import_svg("<nope/>", Vector2.ZERO), "", "bad markup imports nothing")
	# Files.
	var path := OS.get_user_data_dir().path_join("svg_test_import.svg")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(_svg('<rect width="10" height="10"/>', 'width="20" height="20"'))
	f.close()
	id = s.import_svg_file(path, Vector2.ZERO)
	check_eq(s.document.get_node_by_id(id).name, "svg_test_import", "file imports are named after the file")
	DirAccess.remove_absolute(path)
	# Pasting markup imports it.
	s.set_clipboard_text(_svg('<rect width="10" height="10"/>'))
	var before := s.document.get_node_count()
	s.paste_from_clipboard(Vector2(1000, 1000))
	check_eq(s.document.get_node_count(), before + 2, "pasted SVG markup becomes layers")
	check_eq(s.document.get_node_by_id(s.selection[0]).get_center(), Vector2(1000, 1000), "centred in the view")
	# Pasting text makes a text layer.
	s.set_clipboard_text("Hello there")
	s.paste_from_clipboard(Vector2(0, 0))
	var text := s.document.get_node_by_id(s.selection[0])
	check_eq(text.type, DesignNode.TYPE_TEXT, "pasted text becomes a text layer")
	check_eq(text.text, "Hello there", "with the pasted text")
	s.free()


func _test_copy_as() -> void:
	var s: AppState = t._state()
	var r := DesignNode.create(DesignNode.TYPE_RECT)
	r.name = "Card"
	r.position = Vector2(10, 20)
	r.size = Vector2(100, 50)
	r.fill = Color("#ff8800")
	r.corner_radius = 8.0
	r.strokes = [Paint.solid(Color.BLACK)]
	r.stroke_width = 2.0
	r.effects = [DesignEffect.create(DesignEffect.DROP_SHADOW)]
	var label := DesignNode.create(DesignNode.TYPE_TEXT)
	label.apply_dict({"text": "Buy now", "font_size": 16.0}, false)
	label.fit_text()
	label.position = Vector2(20, 30)
	s.add_new_nodes([r, label], "Add")
	s.set_selection([r.id, label.id])
	check(s.copy_as_text(), "copy as text with a text layer")
	check_eq(s.get_clipboard_text(), "Buy now", "the text layer's characters")
	s.set_selection([r.id])
	check(not s.copy_as_text(), "nothing to copy as text without text")
	check(s.copy_as_css(), "copy as CSS")
	var css := s.get_clipboard_text()
	check(css.begins_with("/* Card */"), "CSS starts with the layer name")
	for line in ["width: 100px;", "height: 50px;", "left: 10px;", "top: 20px;", "background: #FF8800;", "border: 2px solid #000000;", "box-sizing: border-box;", "border-radius: 8px;", "box-shadow: 0px 4px 4px 0px rgba(0, 0, 0, 0.25);"]:
		check(css.contains(line), "CSS has " + line)
	s.set_selection([label.id])
	s.copy_as_css()
	css = s.get_clipboard_text()
	check(css.contains("font-size: 16px;") and css.contains("color: #000000;") and css.contains("font-family: 'Inter';"), "text CSS")
	# SVG round trip: copy as SVG, paste, same look.
	s.set_selection([r.id])
	check(s.copy_as_svg(), "copy as SVG")
	var svg := s.get_clipboard_text()
	check(svg.begins_with("<svg"), "SVG markup on the clipboard")
	var count := s.document.get_node_count()
	s.paste_from_clipboard(Vector2(500, 500))
	check(s.document.get_node_count() > count, "pasting copied SVG adds layers")
	var pasted := s.document.get_node_by_id(s.selection[0])
	check(pasted.is_frame(), "as an SVG frame")
	var orange := s.document.nodes.filter(func(n): return n.id != r.id and n.type == DesignNode.TYPE_RECT and not n.fills.is_empty() and n.fills[0].get("color") == "ff8800")
	check_eq(orange.size(), 1, "the orange rectangle comes back")
	if orange.size() == 1:
		check_eq(orange[0].size, Vector2(100, 50), "at its size")
		check_near(orange[0].corner_radius, 8.0, "with its corners")
	# Copy as PNG keeps a 2x image that Paste places.
	s.set_selection([r.id])
	check(s.copy_as_png(), "copy as PNG")
	count = s.document.get_node_count()
	s.paste_from_clipboard(Vector2(0, 0))
	check_eq(s.document.get_node_count(), count + 1, "pasting places the PNG")
	var image := s.document.get_node_by_id(s.selection[0])
	check(Paint.is_image(image.fills[0]), "as an image layer")
	check(image.size.x >= 200.0 and image.size.y >= 100.0, "rendered at 2x")
	# Copying layers afterwards wins over the old PNG.
	s.set_selection([r.id])
	s.copy_selected()
	count = s.document.get_node_count()
	s.paste_from_clipboard(Vector2.ZERO)
	check_eq(s.document.get_node_by_id(s.selection[0]).type, DesignNode.TYPE_RECT, "layers paste after a later copy")
	s.free()


func _test_paste_modes() -> void:
	var s: AppState = t._state()
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.position = Vector2(0, 0)
	frame.size = Vector2(400, 400)
	var a := DesignNode.create(DesignNode.TYPE_RECT)
	a.position = Vector2(500, 500)
	a.size = Vector2(20, 20)
	var target := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	target.position = Vector2(100, 100)
	target.size = Vector2(60, 40)
	target.constraint_h = DesignNode.CONSTRAINT_MAX
	var other := DesignNode.create(DesignNode.TYPE_RECT)
	other.position = Vector2(200, 200)
	other.size = Vector2(10, 10)
	s.add_new_nodes([frame, a], "Add")
	target.parent_id = frame.id
	other.parent_id = frame.id
	s.add_new_nodes([target, other], "Add")
	s.set_selection([a.id])
	s.copy_selected()
	# Paste over selection: next to the selected layer, at its corner.
	s.set_selection([target.id])
	s.paste_over_selection(Vector2.ZERO)
	var over := s.document.get_node_by_id(s.selection[0])
	check(over.id != a.id and over.type == DesignNode.TYPE_RECT, "a copy is pasted")
	check_eq(over.position, Vector2(100, 100), "at the selection's top-left corner")
	check_eq(over.parent_id, frame.id, "in the selected layer's container")
	var order: Array = s.document.get_order()
	check_eq(order.find(over.id), order.find(target.id) + 1, "just in front of the selected layer")
	s.undo_redo.undo()
	check(not s.document.has_node_id(over.id), "one undo step")
	# Paste to replace: the target goes, the copy takes its place.
	s.set_selection([target.id])
	var index := s.document.get_children(frame.id).map(func(n): return n.id).find(target.id)
	s.paste_to_replace()
	check(not s.document.has_node_id(target.id), "the selected layer is replaced")
	var swapped := s.document.get_node_by_id(s.selection[0])
	check_eq(swapped.get_center(), Vector2(130, 120), "centred where it was")
	check_eq(swapped.parent_id, frame.id, "in the same container")
	check_eq(s.document.get_children(frame.id).map(func(n): return n.id).find(swapped.id), index, "at the same place in the layer order")
	check_eq(swapped.constraint_h, DesignNode.CONSTRAINT_MAX, "with its constraints")
	s.undo_redo.undo()
	check(s.document.has_node_id(target.id), "one undo step brings it back")
	check(not s.document.has_node_id(swapped.id), "and removes the copy")
	# Several layers are each replaced.
	s.set_selection([target.id, other.id])
	s.paste_to_replace()
	check_eq(s.selection.size(), 2, "one copy per replaced layer")
	check(not s.document.has_node_id(other.id), "both replaced")
	s.free()


func _test_properties() -> void:
	var s: AppState = t._state()
	var src := DesignNode.create(DesignNode.TYPE_RECT)
	src.size = Vector2(10, 10)
	src.fill = Color.RED
	src.strokes = [Paint.solid(Color.BLUE)]
	src.stroke_width = 3.0
	src.corner_radius = 4.0
	src.opacity = 0.5
	src.effects = [DesignEffect.create(DesignEffect.LAYER_BLUR)]
	var dst := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	dst.position = Vector2(50, 50)
	dst.size = Vector2(30, 20)
	var line := DesignNode.create(DesignNode.TYPE_LINE)
	s.add_new_nodes([src, dst, line], "Add")
	src = s.document.get_node_by_id(src.id)
	dst = s.document.get_node_by_id(dst.id)
	line = s.document.get_node_by_id(line.id)
	s.set_selection([src.id])
	check(s.copy_properties(), "copy properties")
	s.set_selection([dst.id, line.id])
	s.paste_properties()
	check_eq(dst.fills[0]["color"], "ff0000", "fills pasted")
	check_eq(dst.strokes[0]["color"], "0000ff", "strokes pasted")
	check_eq(dst.stroke_width, 3.0, "stroke weight pasted")
	check_eq(dst.opacity, 0.5, "opacity pasted")
	check_eq(dst.effects.size(), 1, "effects pasted")
	check_eq(dst.size, Vector2(30, 20), "geometry untouched")
	check_eq(dst.corner_radius, 0.0, "ellipses take no corner radius")
	check(line.fills.is_empty() or line.fills.all(func(p): return not Paint.is_visible(p) or Paint.get_color(p).a == 0.0), "lines take no fill")
	check_eq(line.strokes[0]["color"], "0000ff", "lines take the stroke")
	s.undo_redo.undo()
	check_eq(dst.fills[0]["color"], DesignNode.DEFAULT_FILL.to_html(false), "one undo step")
	s.free()


## The editor: shortcuts, menus and file import.
func run_ui() -> void:
	t._current = "SVG import and Copy/Paste as UI"
	print("• SVG import and Copy/Paste as UI")
	check_eq(Commands.for_event(_ev(KEY_C, true, true)), "copy_as_png", "Ctrl+Shift+C is Copy as PNG")
	check_eq(Commands.for_event(_ev(KEY_V, true, true)), "paste_over_selection", "Ctrl+Shift+V is Paste over selection")
	check_eq(Commands.for_event(_ev(KEY_R, true, true)), "paste_to_replace", "Ctrl+Shift+R is Paste to replace")
	check_eq(Commands.for_event(_ev(KEY_C, true, false, true)), "copy_properties", "Ctrl+Alt+C is Copy properties")
	check_eq(Commands.for_event(_ev(KEY_V, true, false, true)), "paste_properties", "Ctrl+Alt+V is Paste properties")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var state: AppState = main.state
	var path := OS.get_user_data_dir().path_join("svg_ui_drop.svg")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(_svg('<rect width="10" height="10" fill="#0f0"/>', 'width="40" height="30"'))
	f.close()
	main.import_files(PackedStringArray([path]), Vector2.INF)
	var frame := state.document.get_node_by_id(state.selection[0]) if not state.selection.is_empty() else null
	check(frame != null and frame.is_frame() and frame.name == "svg_ui_drop", "File ▸ Import brings SVG files in as layers")
	if frame:
		check_eq(frame.get_center(), Vector2(main.canvas.get_view_center()), "in the middle of the view")
	DirAccess.remove_absolute(path)
	# The context menu has the Copy/Paste as submenu.
	main.active()._show_context_menu(Vector2(100, 100))
	var menu: PopupMenu = main.active()._context_menu
	var labels := []
	for i in menu.item_count:
		labels.append(menu.get_item_text(i))
	check(labels.has("Copy/Paste as"), "right-click menu has Copy/Paste as")
	var sub: PopupMenu = null
	for child in menu.get_children():
		if child is PopupMenu:
			sub = child
	check(sub != null, "as a submenu")
	if sub:
		var sub_labels := []
		for i in sub.item_count:
			sub_labels.append(sub.get_item_text(i))
		for want in ["Copy as CSS", "Copy as SVG", "Copy as PNG", "Copy properties", "Paste properties", "Paste to replace"]:
			check(sub_labels.has(want), "submenu has " + want)
		check(not sub_labels.has("Copy as text"), "Copy as text only shows for text")
	menu.hide()
	# Ctrl+Shift+C then Ctrl+V pastes the PNG.
	var before := state.document.get_node_count()
	check(t._key(main, KEY_C, true, true), "Ctrl+Shift+C handled")
	check(t._key(main, KEY_V, true), "Ctrl+V handled")
	check_eq(state.document.get_node_count(), before + 1, "the copied PNG is pasted")
	main.queue_free()
	await t.process_frame


func _ev(key: Key, ctrl := false, shift := false, alt := false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.pressed = true
	ev.ctrl_pressed = ctrl
	ev.command_or_control_autoremap = ctrl
	ev.shift_pressed = shift
	ev.alt_pressed = alt
	return ev
