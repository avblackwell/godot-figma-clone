extends RefCounted
## Tests for masks, sections and slices. Run from run_tests.gd, which passes
## itself in for check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _node(type: String, x: float, y: float, w: float, h: float, color := Color.RED) -> DesignNode:
	var n := DesignNode.create(type)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	if type != DesignNode.TYPE_SLICE:
		n.fill = color
	return n


## Adds layers like the editor does and returns the document's own nodes.
func _add(s: AppState, nodes: Array) -> Array:
	s.add_new_nodes(nodes, "Add")
	return nodes.map(func(n): return s.document.get_node_by_id(n.id))


func _alpha_at(img: Image, x: int, y: int) -> float:
	return img.get_pixel(x, y).a


func run() -> void:
	_test_mask_model()
	_test_mask_commands()
	_test_mask_rendering()
	_test_mask_export()
	_test_section_model()
	_test_section_export()
	_test_slice_model()
	_test_slice_export()
	_test_files()


func _test_mask_model() -> void:
	var a := _node(DesignNode.TYPE_ELLIPSE, 0, 0, 100, 100)
	var b := _node(DesignNode.TYPE_RECT, 0, 0, 10, 10)
	var c := _node(DesignNode.TYPE_RECT, 0, 0, 10, 10)
	var d := _node(DesignNode.TYPE_RECT, 0, 0, 10, 10)
	var e := _node(DesignNode.TYPE_RECT, 0, 0, 10, 10)
	a.is_mask = true
	d.is_mask = true
	var map := DesignDocument.mask_map([a, b, c, d, e])
	check_eq(map.get(b.id), a, "a mask masks the layer above it")
	check_eq(map.get(c.id), a, "and every layer above it")
	check(not map.has(a.id) and not map.has(d.id), "masks are not masked themselves")
	check_eq(map.get(e.id), d, "the next mask starts a new scope")
	d.visible = false
	map = DesignDocument.mask_map([a, b, c, d, e])
	check(not map.has(e.id), "a hidden mask masks nothing")
	check(DesignDocument.mask_map([b, a]).is_empty(), "layers below a mask are not masked")
	var section := DesignNode.create(DesignNode.TYPE_SECTION)
	section.apply_dict({"is_mask": true})
	check(not section.is_mask, "sections never become masks")


func _test_mask_commands() -> void:
	var s: AppState = t._state()
	var r := _add(s, [_node(DesignNode.TYPE_ELLIPSE, 0, 0, 100, 100, Color.WHITE), _node(DesignNode.TYPE_RECT, 50, 50, 200, 200)])
	var mask: DesignNode = r[0]
	var photo: DesignNode = r[1]
	s.set_selection([mask.id, photo.id])
	check(s.can_use_as_mask(), "two layers can become a mask group")
	s.toggle_mask()
	var group := s.document.get_node_by_id(s.selection[0])
	check(group != null and group.is_group(), "Use as mask groups the selection")
	check_eq(group.name, "Mask group", "the group is named Mask group")
	check(mask.is_mask and not photo.is_mask, "the bottom layer becomes the mask")
	check_eq(mask.parent_id, group.id, "mask moved into the group")
	check_eq(photo.parent_id, group.id, "masked layer moved into the group")
	check_eq(group.get_bounds(), Rect2(0, 0, 100, 100), "a mask group fits its mask")
	check(s.document.has_mask_child(group.id), "the group knows it holds a mask")
	check_eq(s.document.get_mask_of(photo), mask, "the layer above is masked")
	# Picking: masked layers only count inside the mask.
	check_eq(s.document.node_at(Vector2(60, 60), 0.5), photo, "masked layer picked inside the mask")
	check(s.document.node_at(Vector2(200, 200), 0.5) == null, "masked layer not picked outside the mask")
	s.undo_redo.undo()
	check(not s.document.has_node_id(group.id), "undo removes the mask group")
	check(not mask.is_mask, "undo releases the mask")
	check_eq(mask.parent_id, "", "undo puts the mask back on the page")
	s.undo_redo.redo()
	check(s.document.get_node_by_id(mask.id).is_mask, "redo makes the mask again")
	# Undo and redo rebuild layers; look them up again.
	group = s.document.get_node_by_id(group.id)
	# A single layer becomes a mask in place; the same shortcut releases it.
	s.set_selection([mask.id])
	s.toggle_mask()
	check(not s.document.get_node_by_id(mask.id).is_mask, "Ctrl+Alt+M on a mask releases it")
	check_eq(group.get_bounds(), Rect2(0, 0, 250, 250), "released, the group fits everything again")
	s.toggle_mask()
	check(s.document.get_node_by_id(mask.id).is_mask, "Ctrl+Alt+M on one layer makes it a mask in place")
	check_eq(s.document.get_node_by_id(mask.id).parent_id, group.id, "it stays where it is")
	# Releasing through the group.
	s.set_selection([group.id])
	s.release_mask()
	check(not s.document.get_node_by_id(mask.id).is_mask, "release mask on a mask group releases its mask")
	s.undo_redo.undo()
	check(s.document.get_node_by_id(mask.id).is_mask, "undo of release")
	# Reordering the masked layer below the mask refits the group.
	s.set_selection([s.document.get_node_by_id(photo.id).id])
	s.send_to_back()
	check(s.document.get_mask_of(s.document.get_node_by_id(photo.id)) == null, "a layer below the mask is not masked")
	check_eq(s.document.get_node_by_id(group.id).get_bounds(), Rect2(0, 0, 250, 250), "the group refits after reordering")
	s.queue_free()


func _test_mask_rendering() -> void:
	var s: AppState = t._state()
	var r := _add(s, [_node(DesignNode.TYPE_RECT, 0, 0, 100, 100, Color.WHITE), _node(DesignNode.TYPE_RECT, 50, 50, 200, 200)])
	s.set_selection([r[0].id, r[1].id])
	s.use_as_mask()
	var ops := CanvasContent.collect(s.document)
	check(not ops.any(func(op): return op["node"] == r[0]), "the mask itself is not drawn")
	var masked := ops.filter(func(op): return op["node"] == r[1])
	check_eq(masked.size(), 1, "the masked layer is drawn")
	var clip: PackedVector2Array = masked[0]["clip"]
	var box := Rect2(clip[0], Vector2.ZERO)
	for p in clip:
		box = box.expand(p)
	check_eq(box, Rect2(0, 0, 100, 100), "clipped to the mask's outline")
	s.document.set_node_props(r[0].id, {"opacity": 0.5})
	masked = CanvasContent.collect(s.document).filter(func(op): return op["node"] == r[1])
	t.check_near(float(masked[0]["alpha"]), 0.5, "the mask's opacity fades what it masks")
	s.document.set_node_props(r[0].id, {"opacity": 1.0, "fills": [Paint.solid(Color.WHITE, 0.25)]})
	masked = CanvasContent.collect(s.document).filter(func(op): return op["node"] == r[1])
	t.check_near(float(masked[0]["alpha"]), 0.25, "an alpha mask follows its fill's opacity")
	s.document.set_node_props(r[0].id, {"mask_type": DesignNode.MASK_VECTOR})
	masked = CanvasContent.collect(s.document).filter(func(op): return op["node"] == r[1])
	t.check_near(float(masked[0]["alpha"]), 1.0, "a vector mask uses only its outline")
	s.queue_free()


func _test_mask_export() -> void:
	var s: AppState = t._state()
	# A 100x100 white square masks a red square 200 wide, from x = 0.
	var r := _add(s, [_node(DesignNode.TYPE_RECT, 0, 0, 100, 100, Color.WHITE), _node(DesignNode.TYPE_RECT, 0, 0, 200, 100, Color.RED)])
	s.set_selection([r[0].id, r[1].id])
	s.use_as_mask()
	var group := s.document.get_node_by_id(s.selection[0])
	var target := DesignExporter.layer_target(s.document, group)
	check_eq(target["bounds"], Rect2(0, 0, 100, 100), "a mask group exports at its mask's size")
	var svg := DesignExporter.to_svg(target)
	check(svg.contains("<mask") and svg.contains('mask="url(#'), "SVG uses a mask element")
	check(svg.contains('mask-type="alpha"'), "SVG marks the mask as an alpha mask")
	var img := DesignExporter.render_image(target, 1.0)
	check(img != null, "mask group rasterizes")
	if img:
		check_eq(img.get_size(), Vector2i(100, 100), "raster is the mask's size")
		t.check_near(_alpha_at(img, 50, 50), 1.0, "inside the mask is shown", 0.02)
		check(img.get_pixel(50, 50).r > 0.9, "and keeps its own colour")
	# Showing the page: outside the mask nothing is drawn.
	var page := DesignExporter.page_target(s.document)
	check_eq(page["bounds"], Rect2(0, 0, 100, 100), "page bounds stop at the mask")
	# Half-transparent alpha mask.
	s.document.set_node_props(r[0].id, {"fills": [Paint.solid(Color.BLACK, 0.5)]})
	img = DesignExporter.render_image(DesignExporter.layer_target(s.document, group), 1.0)
	if img:
		t.check_near(_alpha_at(img, 50, 50), 0.5, "an alpha mask passes its fill's opacity (even a dark fill)", 0.03)
	# A vector mask ignores the fill's transparency.
	s.document.set_node_props(r[0].id, {"mask_type": DesignNode.MASK_VECTOR})
	img = DesignExporter.render_image(DesignExporter.layer_target(s.document, group), 1.0)
	if img:
		t.check_near(_alpha_at(img, 50, 50), 1.0, "a vector mask uses its outline", 0.02)
	# A gradient alpha mask fades from opaque to clear.
	var grad := Paint.gradient(Paint.LINEAR, Color.BLACK)
	s.document.set_node_props(r[0].id, {"mask_type": DesignNode.MASK_ALPHA, "fills": [grad]})
	img = DesignExporter.render_image(DesignExporter.layer_target(s.document, group), 1.0)
	if img:
		check(_alpha_at(img, 50, 5) > 0.8 and _alpha_at(img, 50, 95) < 0.2, "a gradient alpha mask fades from top to bottom")
	# An ellipse mask cuts the corners.
	var ellipse := _add(s, [_node(DesignNode.TYPE_ELLIPSE, 300, 0, 100, 100, Color.WHITE), _node(DesignNode.TYPE_RECT, 300, 0, 100, 100, Color.BLUE)])
	s.set_selection([ellipse[0].id, ellipse[1].id])
	s.use_as_mask()
	img = DesignExporter.render_image(DesignExporter.layer_target(s.document, s.document.get_node_by_id(s.selection[0])), 1.0)
	if img:
		check(_alpha_at(img, 2, 2) < 0.05 and _alpha_at(img, 50, 50) > 0.95, "an ellipse mask cuts the corners off")
	s.queue_free()


func _test_section_model() -> void:
	var s: AppState = t._state()
	var section := DesignNode.create(DesignNode.TYPE_SECTION)
	check(section.is_section() and section.is_container(), "a section is a container")
	check(not section.is_frame(), "a section is not a frame")
	check(not section.has_own_rotation(), "sections do not turn")
	check_eq(section.fill, DesignNode.DEFAULT_SECTION_FILL, "sections start with a fill")
	section.position = Vector2(0, 0)
	section.size = Vector2(500, 400)
	section.name = "Section 1"
	var frame := _node(DesignNode.TYPE_FRAME, 50, 50, 100, 100, Color.WHITE)
	var other := _node(DesignNode.TYPE_FRAME, 800, 0, 100, 100, Color.WHITE)
	var nodes := _add(s, [section, frame, other])
	section = nodes[0]
	frame = nodes[1]
	other = nodes[2]
	s.move_layers([frame.id], section.id)
	check_eq(frame.parent_id, section.id, "a frame moves into a section")
	check(s.document.is_top_level(frame), "a frame in a section counts as top level")
	# Sections never go inside frames.
	s.move_layers([section.id], other.id)
	check_eq(section.parent_id, "", "a section cannot move into a frame")
	s.document.set_node_props(section.id, {"parent_id": other.id})
	check_eq(section.parent_id, "", "nor be put in one directly")
	check(s.frame_at(Vector2(60, 60), {}, DesignNode.TYPE_SECTION) == section, "sections are the only drop targets for sections")
	check_eq(s.frame_at(Vector2(60, 60)), frame, "other layers land in the innermost frame")
	check_eq(s.frame_at(Vector2(300, 300)), section, "or in the section around it")
	# Moving carries children; resizing leaves them.
	s.set_selection([section.id])
	s.nudge_selected(Vector2(10, 0))
	check_eq(frame.position, Vector2(60, 50), "moving a section moves what it holds")
	var before := s.snapshot_subtrees([section.id])
	s.apply_live(AppState.resize_subtrees(before, [section.id], Rect2(10, 0, 500, 400), Rect2(10, 0, 800, 600)))
	check_eq(frame.position, Vector2(60, 50), "resizing a section leaves its contents in place")
	check_eq(section.size, Vector2(800, 600), "the section resized")
	s.apply_live(before)
	# Not turned, flipped, grouped into frames or made components.
	s.rotate_selected(30)
	check_eq(section.rotation, 0.0, "rotate does nothing to a section")
	s.set_selection([section.id])
	s.frame_selected()
	check_eq(section.parent_id, "", "Frame selection does not wrap a section")
	check(not s.can_create_component(), "a section cannot become a component")
	s.add_auto_layout()
	check_eq(section.parent_id, "", "auto layout does not wrap a section")
	# Picking: a click on the section's background picks the section; inside
	# its frame, the frame's children.
	check_eq(s.pick_at(Vector2(400, 300), 0.5), section, "the section's background picks the section")
	check_eq(s.pick_at(Vector2(70, 60), 0.5), frame, "an empty frame in a section is picked")
	# Wrap in section.
	s.set_selection([other.id])
	s.wrap_in_section()
	var wrapped := s.document.get_node_by_id(other.parent_id)
	check(wrapped != null and wrapped.is_section(), "Wrap in section makes a section")
	check_eq(wrapped.get_bounds(), other.get_bounds().grow(AppState.SECTION_PADDING), "with room around the layers")
	s.undo_redo.undo()
	check_eq(other.parent_id, "", "undo of wrap in section")
	# Ungroup removes a section, keeping its children.
	s.set_selection([section.id])
	s.ungroup_selected()
	check(not s.document.has_node_id(section.id), "ungroup removes the section")
	check_eq(frame.parent_id, "", "its frames stay on the page")
	s.undo_redo.undo()
	check_eq(s.document.get_node_by_id(frame.id).parent_id, section.id, "undo restores the section")
	# Paste into a selected frame never puts a section inside it.
	s.set_selection([section.id])
	s.copy_selected()
	s.set_selection([other.id])
	s.paste()
	var pasted := s.document.get_node_by_id(s.selection[0])
	check(pasted.is_section() and pasted.parent_id == "", "a section pasted with a frame selected lands on the page")
	s.queue_free()


func _test_section_export() -> void:
	var s: AppState = t._state()
	var section := _node(DesignNode.TYPE_SECTION, 0, 0, 100, 100, Color.GREEN)
	var child := _node(DesignNode.TYPE_RECT, 80, 80, 40, 40, Color.BLUE)
	var nodes := _add(s, [section, child])
	s.move_layers([nodes[1].id], nodes[0].id)
	var target := DesignExporter.layer_target(s.document, nodes[0])
	check_eq(target["bounds"], Rect2(0, 0, 120, 120), "a section does not clip what it holds")
	var img := DesignExporter.render_image(target, 1.0)
	if img:
		check(img.get_pixel(10, 10).g > 0.9, "the section's fill is exported")
		check(img.get_pixel(110, 110).b > 0.9, "its children are exported")
	var ops := CanvasContent.collect(s.document)
	check(ops.size() >= 2 and ops[0]["node"] == nodes[0], "the canvas draws the section's fill first")
	s.queue_free()


func _test_slice_model() -> void:
	var slice := DesignNode.create(DesignNode.TYPE_SLICE)
	check(slice.is_slice() and not slice.is_container(), "a slice is not a container")
	check(slice.fills.is_empty() and slice.strokes.is_empty(), "a slice paints nothing")
	check_eq(slice.export_settings.size(), 1, "a new slice has an export setting")
	slice.position = Vector2(0, 0)
	slice.size = Vector2(100, 100)
	check(slice.hit_test(Vector2(0, 50), 1.0), "a slice is picked at its edge")
	check(not slice.hit_test(Vector2(50, 50), 1.0), "but not in the middle, so layers under it stay clickable")
	check_eq(AppState.node_type_for_tool(AppState.Tool.SLICE), DesignNode.TYPE_SLICE, "the slice tool draws slices")
	check_eq(AppState.node_type_for_tool(AppState.Tool.SECTION), DesignNode.TYPE_SECTION, "the section tool draws sections")
	check_eq(DesignNode.type_label(DesignNode.TYPE_SLICE), "Slice", "slice label")
	check_eq(DesignNode.type_label(DesignNode.TYPE_SECTION), "Section", "section label")


func _test_slice_export() -> void:
	var s: AppState = t._state()
	var red := _node(DesignNode.TYPE_RECT, 0, 0, 100, 100, Color.RED)
	var blue := _node(DesignNode.TYPE_RECT, 100, 0, 100, 100, Color.BLUE)
	var slice := _node(DesignNode.TYPE_SLICE, 50, 0, 100, 50)
	var nodes := _add(s, [red, blue, slice])
	slice = nodes[2]
	var target := DesignExporter.layer_target(s.document, slice)
	check_eq(target["bounds"], Rect2(50, 0, 100, 50), "a slice exports its own box")
	check_eq(target["settings"].size(), 1, "with its own settings")
	var img := DesignExporter.render_image(target, 1.0)
	if img:
		check_eq(img.get_size(), Vector2i(100, 50), "slice raster size")
		check(img.get_pixel(10, 10).r > 0.9, "the left half shows the red layer under it")
		check(img.get_pixel(90, 10).b > 0.9, "the right half the blue one")
	var files := DesignExporter.build_files([target])
	check_eq(files.size(), 1, "one file per setting")
	check_eq(files[0]["file_name"], "Slice.png", "named after the slice")
	var page := DesignExporter.page_target(s.document)
	check_eq(page["bounds"], Rect2(0, 0, 200, 100), "slices add nothing to the page's bounds")
	check(not DesignExporter.to_svg(page).contains("Slice"), "slices are not drawn")
	check(not CanvasContent.collect(s.document).any(func(op): return op["node"] == slice), "the canvas does not paint slices")
	check(s.get_all_export_targets().any(func(tg): return tg["id"] == slice.id), "File ▸ Export lists slices")
	s.queue_free()


func _test_files() -> void:
	var s: AppState = t._state()
	var section := _node(DesignNode.TYPE_SECTION, 0, 0, 400, 400, Color("#eef"))
	section.name = "Flows"
	var mask := _node(DesignNode.TYPE_ELLIPSE, 10, 10, 50, 50)
	var photo := _node(DesignNode.TYPE_RECT, 10, 10, 80, 80)
	var slice := _node(DesignNode.TYPE_SLICE, 0, 0, 64, 64)
	var nodes := _add(s, [section, mask, photo, slice])
	s.set_selection([nodes[1].id, nodes[2].id])
	s.use_as_mask()
	s.document.set_node_props(nodes[1].id, {"mask_type": DesignNode.MASK_LUMINANCE})
	s.move_layers([s.selection[0], nodes[3].id], nodes[0].id)
	var path := "user://region_test.gdesign"
	check_eq(s.document.save_to_file(path), OK, "saved")
	var doc := DesignDocument.new()
	check_eq(doc.load_from_file(path), OK, "loaded")
	var m := doc.get_node_by_id(nodes[1].id)
	check(m.is_mask, "mask saved")
	check_eq(m.mask_type, DesignNode.MASK_LUMINANCE, "mask type saved")
	var sec := doc.get_node_by_id(nodes[0].id)
	check(sec.is_section() and sec.name == "Flows", "section saved")
	check_eq(sec.fill, Color("#eef"), "section fill saved")
	var sl := doc.get_node_by_id(nodes[3].id)
	check(sl.is_slice() and sl.parent_id == sec.id, "slice saved inside the section")
	check_eq(sl.export_settings.size(), 1, "slice export settings saved")
	check_eq(doc.get_node_by_id(m.parent_id).parent_id, sec.id, "mask group saved inside the section")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	s.queue_free()


func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var o := canvas.world_to_screen(Vector2.ZERO)

	# A frame, then a section drawn around it with Shift+S takes it in.
	state.set_tool(AppState.Tool.FRAME)
	t._drag(canvas, o + Vector2(100, 100), o + Vector2(200, 200))
	var frame := state.document.get_node_by_id(state.selection[0])
	check(t._key(main, KEY_S, false, true), "Shift+S handled")
	check_eq(state.tool, AppState.Tool.SECTION, "Shift+S picks the section tool")
	await t.process_frame
	check_eq(main.active()._frame_button.icon_name, "section", "the frame button shows the section tool")
	t._drag(canvas, o + Vector2(50, 50), o + Vector2(400, 300))
	var section := state.document.get_node_by_id(state.selection[0])
	check(section.is_section(), "a section is drawn")
	check_eq(section.name, "Section 1", "named Section 1")
	check_eq(frame.parent_id, section.id, "the section takes in the frame it was drawn around")
	check_eq(state.tool, AppState.Tool.MOVE, "back to Move after drawing")
	await t.process_frame
	check_eq(main.properties._title.text, "Section", "design panel title")
	check(not main.properties._turn_row.visible, "no rotation for sections")
	check(main.layers.get_row(section.id) != null, "the section has a layer row")

	# The title pill selects the section and drags it with its frame.
	state.clear_selection()
	var label := canvas._frame_label_rect(section)
	check(label.has_point(canvas.world_to_screen(section.position) + Vector2(12, 12)), "the title sits inside the top-left corner")
	t._tap(canvas, label.get_center())
	check_eq(state.selection, [section.id], "clicking the title selects the section")
	var frame_start := frame.position
	t._drag(canvas, label.get_center(), label.get_center() + Vector2(40, 0))
	check_eq(frame.position, frame_start + Vector2(40, 0) / canvas.zoom, "dragging the section moves its frame")
	# A click on the section's empty background selects it; a drag there is a
	# marquee.
	state.clear_selection()
	var empty := canvas.world_to_screen(section.position + Vector2(300, 200))
	t._tap(canvas, empty)
	check_eq(state.selection, [section.id], "a click on the background selects the section")
	var section_start := section.position
	state.clear_selection()
	t._drag(canvas, empty, empty + Vector2(30, 30))
	check_eq(section.position, section_start, "dragging the background does not move the section")
	check(state.selection.is_empty(), "it draws a marquee instead")
	# Dragging the frame out of the section moves it onto the page.
	state.set_selection([frame.id])
	var fc := canvas.world_to_screen(frame.get_bounds().get_center())
	t._drag(canvas, fc, canvas.world_to_screen(Vector2(700, 150)))
	check_eq(frame.parent_id, "", "a frame dragged out of a section leaves it")
	fc = canvas.world_to_screen(frame.get_bounds().get_center())
	t._drag(canvas, fc, canvas.world_to_screen(section.get_bounds().get_center()))
	check_eq(frame.parent_id, section.id, "and dragged back in, joins it again")

	# S draws a slice with an export setting.
	check(t._key(main, KEY_S), "S handled")
	check_eq(state.tool, AppState.Tool.SLICE, "S picks the slice tool")
	t._drag(canvas, o + Vector2(600, 400), o + Vector2(700, 460))
	var slice := state.document.get_node_by_id(state.selection[0])
	check(slice.is_slice(), "a slice is drawn")
	check_eq(slice.export_settings.size(), 1, "it starts with one export setting")
	await t.process_frame
	check(main.properties.export_section.is_visible_in_tree(), "the export section shows for a slice")
	check(not main.properties._fill_section.get_parent().visible, "no fill for a slice")

	# Ctrl+Alt+M makes a mask group.
	state.set_tool(AppState.Tool.ELLIPSE)
	t._drag(canvas, o + Vector2(600, 100), o + Vector2(680, 180))
	var ellipse_id: String = state.selection[0]
	state.set_tool(AppState.Tool.RECT)
	t._drag(canvas, o + Vector2(620, 120), o + Vector2(760, 260))
	var rect_id: String = state.selection[0]
	state.set_selection([ellipse_id, rect_id])
	check(t._key(main, KEY_M, true, false, true), "Ctrl+Alt+M handled")
	var group := state.document.get_node_by_id(state.selection[0])
	check(group.is_group() and group.name == "Mask group", "Ctrl+Alt+M makes a mask group")
	check(state.document.get_node_by_id(ellipse_id).is_mask, "the ellipse is the mask")
	await t.process_frame
	if not main.layers.is_expanded(group.id):
		main.layers.toggle_expanded(group.id)
	await t.process_frame
	check(main.layers.get_row(ellipse_id) != null, "mask has a layer row")
	check_eq(state.document.get_node_by_id(ellipse_id).get_icon(), "mask", "the mask's row shows the mask icon")
	state.set_selection([ellipse_id])
	await t.process_frame
	check(main.properties._mask_row.visible, "the design panel shows the mask settings")
	main.properties._mask_type.select(1)
	main.properties._mask_type.item_selected.emit(1)
	check_eq(state.document.get_node_by_id(ellipse_id).mask_type, DesignNode.MASK_VECTOR, "mask type changed from the design panel")
	check(t._key(main, KEY_M, true, false, true), "Ctrl+Alt+M again")
	check(not state.document.get_node_by_id(ellipse_id).is_mask, "releases the mask")
	main.queue_free()
	await t.process_frame
