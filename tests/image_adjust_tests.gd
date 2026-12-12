extends RefCounted
## Tests for image adjustments (exposure, contrast, saturation, temperature,
## tint, highlights, shadows) and for scaling down very large images when
## they are placed. Run from run_tests.gd, which passes itself in for
## check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func run() -> void:
	t._test("image adjustment model", _test_model)
	t._test("image adjustment maths", _test_maths)
	t._test("adjusted image textures", _test_textures)
	t._test("adjusted images in exports", _test_export)
	t._test("large images are scaled down when placed", _test_downscale)


func _png_bytes(w: int, h: int, color: Color) -> PackedByteArray:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img.save_png_to_buffer()


func _lum(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


func _sat(c: Color) -> float:
	return maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))


func _test_model() -> void:
	var p := Paint.image("abc")
	check(not p.has("filters"), "new image paints have no adjustments")
	p["filters"] = {"exposure": 0.5, "contrast": 0.0, "bogus": 1.0, "tint": 7}
	var n := Paint.normalize(p)
	check_eq(n["filters"], {"exposure": 0.5, "tint": 1.0}, "filters keep known non-zero values, clamped")
	check(not Paint.normalize(Paint.image("abc")).has("filters"), "no filters key without adjustments")
	check(not Paint.normalize({"type": "image", "image": "x", "filters": "junk"}).has("filters"), "junk filters dropped")
	check_eq(ImagePaint.filters_key({}), "", "no key without adjustments")
	check(ImagePaint.filters_key({"exposure": 0.2}) != ImagePaint.filters_key({"exposure": 0.3}), "keys differ by value")
	check_eq(ImagePaint.filters_key({"tint": 0.1, "exposure": 0.2}), ImagePaint.filters_key({"exposure": 0.2, "tint": 0.1}), "keys ignore order")

	# Filters survive a save and load of a layer.
	var node := DesignNode.create(DesignNode.TYPE_RECT)
	node.fills = [Paint.normalize(p)]
	var back := DesignNode.from_dict(JSON.parse_string(JSON.stringify(node.to_dict())))
	check_eq(Paint.get_filters(back.fills[0]), {"exposure": 0.5, "tint": 1.0}, "filters saved and loaded")
	# Converting to a colour and back drops them, like the image itself.
	var solid := Paint.convert_to(back.fills[0], Paint.SOLID)
	check(not solid.has("filters"), "solid paints carry no filters")


func _test_maths() -> void:
	var grey := Color8(128, 128, 128)
	check_eq(ImagePaint.adjust_color(grey, {}), grey, "no adjustments leave colours alone")
	check(_lum(ImagePaint.adjust_color(grey, {"exposure": 0.5})) > 0.6, "exposure up brightens")
	check(_lum(ImagePaint.adjust_color(grey, {"exposure": -0.5})) < 0.4, "exposure down darkens")
	var dark := Color(0.25, 0.25, 0.25)
	var light := Color(0.75, 0.75, 0.75)
	var spread := _lum(ImagePaint.adjust_color(light, {"contrast": 0.5})) - _lum(ImagePaint.adjust_color(dark, {"contrast": 0.5}))
	check(spread > 0.6, "contrast up spreads tones apart")
	spread = _lum(ImagePaint.adjust_color(light, {"contrast": -0.5})) - _lum(ImagePaint.adjust_color(dark, {"contrast": -0.5}))
	check(spread < 0.4, "contrast down pulls tones together")
	var red := Color(0.8, 0.3, 0.3)
	check(_sat(ImagePaint.adjust_color(red, {"saturation": -1.0})) < 0.02, "saturation -100 is greyscale")
	check(_sat(ImagePaint.adjust_color(red, {"saturation": 0.5})) > _sat(red) + 0.1, "saturation up is more colourful")
	var warm := ImagePaint.adjust_color(grey, {"temperature": 0.6})
	check(warm.r > warm.b + 0.08, "warm temperature leans red over blue")
	var cool := ImagePaint.adjust_color(grey, {"temperature": -0.6})
	check(cool.b > cool.r + 0.08, "cool temperature leans blue over red")
	var magenta := ImagePaint.adjust_color(grey, {"tint": 0.6})
	check(magenta.g < magenta.r - 0.05 and magenta.g < magenta.b - 0.05, "positive tint leans magenta")
	var green := ImagePaint.adjust_color(grey, {"tint": -0.6})
	check(green.g > green.r + 0.05, "negative tint leans green")
	var hi := Color(0.85, 0.85, 0.85)
	var lo := Color(0.15, 0.15, 0.15)
	check(ImagePaint.adjust_color(hi, {"highlights": -1.0}).r < hi.r - 0.05, "highlights down recovers bright tones")
	check(absf(ImagePaint.adjust_color(lo, {"highlights": -1.0}).r - lo.r) < 0.02, "highlights leave shadows alone")
	check(ImagePaint.adjust_color(lo, {"shadows": 1.0}).r > lo.r + 0.05, "shadows up lifts dark tones")
	check(absf(ImagePaint.adjust_color(hi, {"shadows": 1.0}).r - hi.r) < 0.02, "shadows leave highlights alone")
	var clear := ImagePaint.adjust_color(Color(0.5, 0.5, 0.5, 0.4), {"exposure": 1.0, "saturation": 1.0})
	check(absf(clear.a - 0.4) < 0.01, "alpha is kept")
	var img := Image.create(3, 2, false, Image.FORMAT_RGBA8)
	img.fill(grey)
	var out := ImagePaint.adjust(img, {"exposure": 0.3})
	check(out != img and out.get_size() == img.get_size(), "adjust makes a same-size copy")
	check_eq(img.get_pixel(0, 0), grey, "the source image is untouched")
	check(ImagePaint.adjust(img, {}) == img, "no adjustments return the image itself")


func _test_textures() -> void:
	var doc := DesignDocument.new()
	doc.bake_in_background = false
	var key := doc.add_image(_png_bytes(16, 8, Color(0.5, 0.5, 0.5)))
	var plain := doc.get_image_texture(key)
	var adjusted := doc.get_image_texture(key, false, {"exposure": 0.5})
	check(adjusted != null and adjusted != plain, "adjusted texture is its own")
	check(doc.get_image_texture(key, false, {"exposure": 0.5}) == adjusted, "adjusted textures are cached")
	check(doc.get_image_texture(key, true, {"exposure": 0.5}) != adjusted, "a repeating copy for tiles")
	check(doc.get_image_texture(key, false, {"exposure": 0.0}) == plain, "zero adjustments use the plain texture")
	check(doc.is_adjusted_texture_ready(key, {"exposure": 0.5}), "small images adjust at full size at once")
	var thumb := doc.get_image_thumbnail(key, {"exposure": 0.5})
	check(thumb != null and _lum(thumb.get_image().get_pixel(0, 0)) > 0.6, "thumbnail shows the adjustment")

	# Large images show a small adjusted copy first, then the full one.
	var big := DesignDocument.new()
	var big_key := big.add_image(_png_bytes(1200, 600, Color(0.5, 0.5, 0.5)))
	var updates := [0]
	big.image_textures_updated.connect(func(): updates[0] += 1)
	var first: ImageTexture = big.get_image_thumbnail(big_key, {"contrast": 0.4})
	check(first.get_width() <= DesignDocument.ADJUST_PREVIEW_SIDE, "first a small copy while the full one bakes")
	check(not big.is_adjusted_texture_ready(big_key, {"contrast": 0.4}), "full size not ready yet")
	# A drag asks for many values; only the last waits behind the running bake.
	big.get_image_thumbnail(big_key, {"contrast": 0.5})
	big.get_image_thumbnail(big_key, {"contrast": 0.6})
	big.finish_bakes()
	check(big.is_adjusted_texture_ready(big_key, {"contrast": 0.4}), "full size baked")
	check(big.is_adjusted_texture_ready(big_key, {"contrast": 0.6}), "latest value baked")
	check(not big.is_adjusted_texture_ready(big_key, {"contrast": 0.5}), "values passed over are skipped")
	check_eq(updates[0], 2, "redraw asked for after each bake")
	check_eq(big.get_image_thumbnail(big_key, {"contrast": 0.6}).get_width(), 1200, "full-size texture")


func _test_export() -> void:
	var doc := DesignDocument.new()
	doc.bake_in_background = false
	var key := doc.add_image(_png_bytes(20, 20, Color(0.5, 0.5, 0.5)))
	var node := DesignNode.create(DesignNode.TYPE_RECT)
	node.size = Vector2(20, 20)
	var p := Paint.image(key)
	p["filters"] = {"exposure": 0.6}
	node.fills = [p]
	doc.add_node(node)
	var target := DesignExporter.layer_target(doc, node, [])
	var bright := DesignExporter.render_image(target, 1.0).get_pixel(10, 10)
	check(_lum(bright) > 0.65, "PNG export shows the adjusted image")
	var svg := DesignExporter.to_svg(target)
	check(svg.contains("data:image/png;base64,"), "SVG embeds the adjusted image as PNG")
	node.fills = [Paint.image(key)]
	var plain := DesignExporter.render_image(target, 1.0).get_pixel(10, 10)
	check(absf(_lum(plain) - 0.5) < 0.03, "without adjustments the image is unchanged")
	var bytes := DesignExporter.render(target, DesignExporter.make_setting("1x", "", DesignExporter.FORMAT_JPG))
	check(bytes.size() > 0, "JPG export renders")
	# Two layers with different adjustments of one image export both.
	var dark := DesignNode.create(DesignNode.TYPE_RECT)
	dark.position = Vector2(30, 0)
	dark.size = Vector2(20, 20)
	var q := Paint.image(key)
	q["filters"] = {"exposure": -0.6}
	dark.fills = [q]
	doc.add_node(dark)
	node.fills = [p]
	var page := DesignExporter.render_image(DesignExporter.page_target(doc, []), 1.0)
	check(_lum(page.get_pixel(10, 10)) > 0.65 and _lum(page.get_pixel(40, 10)) < 0.35, "each layer keeps its own adjustment")


func _test_downscale() -> void:
	var doc := DesignDocument.new()
	var side := ImagePaint.MAX_IMAGE_SIDE
	var huge := _png_bytes(side * 2, 64, Color.ORANGE)
	var key := doc.add_image(huge)
	check(key != "", "huge image added")
	check_eq(doc.get_image_size(key), Vector2(side, 32), "scaled to fit the largest side, keeping proportions")
	check_eq(doc.add_image(huge), key, "adding the same file again reuses the scaled copy")
	check_eq(doc.images.size(), 1, "stored once")
	check_eq(ImagePaint.decode(doc.images[key]).get_size(), Vector2i(side, 32), "stored bytes are the smaller image")
	check_eq(key, ImagePaint.hash_bytes(doc.images[key]), "the key matches the stored bytes")
	var small_key := doc.add_image(_png_bytes(100, 50, Color.ORANGE))
	check_eq(doc.get_image_size(small_key), Vector2(100, 50), "images that fit are kept as they are")
	var jpg := Image.create(side + 10, 20, false, Image.FORMAT_RGB8)
	jpg.fill(Color.TEAL)
	var jpg_key := doc.add_image(jpg.save_jpg_to_buffer(0.9))
	var stored: PackedByteArray = doc.images[jpg_key]
	check(stored[0] == 0xFF and stored[1] == 0xD8, "opaque JPEGs stay JPEG")
	# Files reload their images as stored, without scaling again.
	var copy := DesignDocument.new()
	copy.add_encoded_images(doc.encode_images([key]))
	check(copy.has_image(key), "stored image reloads under its key")


func run_ui() -> void:
	t._current = "image adjustments UI"
	print("• image adjustments UI")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = main.state
	var props: PropertiesPanel = ws.properties
	state.document.bake_in_background = false
	var key := state.document.add_image(_png_bytes(40, 20, Color(0.5, 0.5, 0.5)))
	var rect: DesignNode = t._rect(0, 0, 100, 100)
	rect.fills = [Paint.image(key)]
	state.add_new_nodes([rect], "Add")
	state.set_selection([rect.id])
	await t.process_frame
	props._fill_section.picker_requested.emit(props._fill_section, 0, Vector2(800, 100))
	var picker: PaintPicker = props._picker
	check(picker._adjust_box.visible, "adjustments show for an image")
	check_eq(picker._adjust_sliders.size(), 7, "seven adjustment sliders")
	check(picker._adjust_reset.disabled, "nothing to reset yet")

	# Dragging a slider edits live and is one undo step.
	var exposure: AdjustmentSlider = picker._adjust_sliders["exposure"]
	exposure.edit_started.emit()
	exposure._apply(0.2)
	exposure._apply(0.4)
	exposure.edit_finished.emit()
	rect = state.document.get_node_by_id(rect.id)
	check_eq(Paint.get_filters(rect.fills[0]), {"exposure": 0.4}, "slider sets the exposure")
	check_eq(picker._adjust_values["exposure"].text, "40", "value shown beside the slider")
	check(not picker._adjust_reset.disabled, "reset offered")
	var contrast: AdjustmentSlider = picker._adjust_sliders["contrast"]
	contrast.edit_started.emit()
	contrast._apply(-0.3)
	contrast.edit_finished.emit()
	rect = state.document.get_node_by_id(rect.id)
	check_eq(Paint.get_filters(rect.fills[0]), {"exposure": 0.4, "contrast": -0.3}, "adjustments add up")
	state.undo_redo.undo()
	rect = state.document.get_node_by_id(rect.id)
	check_eq(Paint.get_filters(rect.fills[0]), {"exposure": 0.4}, "undo takes back one slider")
	await t.process_frame
	check(is_equal_approx(contrast.value, 0.0), "slider follows undo")
	state.undo_redo.undo()
	rect = state.document.get_node_by_id(rect.id)
	check(not rect.fills[0].has("filters"), "and the whole drag in one step")
	state.undo_redo.redo()
	await t.process_frame

	# Double-click resets one; the reset button clears all.
	var dbl := InputEventMouseButton.new()
	dbl.button_index = MOUSE_BUTTON_LEFT
	dbl.pressed = true
	dbl.double_click = true
	exposure._gui_input(dbl)
	rect = state.document.get_node_by_id(rect.id)
	check(not rect.fills[0].has("filters"), "double-click resets to 0")
	state.undo_redo.undo()
	await t.process_frame
	picker._adjust_reset.pressed.emit()
	rect = state.document.get_node_by_id(rect.id)
	check(not rect.fills[0].has("filters"), "reset clears every adjustment")
	check(picker._adjust_reset.disabled, "reset disabled again")
	picker.hide()
	main.queue_free()
	await t.process_frame
