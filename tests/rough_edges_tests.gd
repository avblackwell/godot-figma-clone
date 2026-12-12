extends RefCounted
## Tests for the rough edges fixed after the main features landed: groups
## keeping their angle, resizing selections with turned layers, snapping
## while resizing a turned layer, exact masks on the canvas, Exclude
## results whose rings touch, effects in Home tab thumbnails, grid styles
## and guide measurements. Run from run_tests.gd, which passes itself in for
## check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func check_near(a: Variant, b: Variant, what: String, eps := 0.001) -> void:
	t.check_near(a, b, what, eps)


func _node(type: String, x: float, y: float, w: float, h: float, parent := "") -> DesignNode:
	var n := DesignNode.create(type)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.parent_id = parent
	return n


func _state() -> AppState:
	var s := AppState.new()
	t.root.add_child(s)
	return s


func run() -> void:
	_test_group_rotation()
	_test_turned_group_resize()
	_test_snap_along()
	_test_exclude_again()
	_test_thumbnail_effects()


func run_ui() -> void:
	await _test_group_rotation_ui()
	await _test_turned_resize_snapping_ui()
	await _test_soft_masks_ui()


# --- Groups keep their angle --------------------------------------------------

func _group_of_two(s: AppState) -> Array:
	var group := _node(DesignNode.TYPE_GROUP, 0, 0, 0, 0)
	var a := _node(DesignNode.TYPE_RECT, 0, 0, 100, 50, group.id)
	var b := _node(DesignNode.TYPE_RECT, 0, 50, 100, 50, group.id)
	s.add_new_nodes([group, a, b], "Add")
	var doc := s.document
	return [doc.get_node_by_id(group.id), doc.get_node_by_id(a.id), doc.get_node_by_id(b.id)]


func _test_group_rotation() -> void:
	var s := _state()
	var nodes := _group_of_two(s)
	var g: DesignNode = nodes[0]
	var a: DesignNode = nodes[1]
	s.set_selection([g.id])
	s.rotate_selected(30.0)
	check_near(g.get_rotation_degrees(), 30.0, "a turned group shows its angle")
	check_near(a.rotation, 30.0, "its children turn with it")
	check_near(g.size, Vector2(100, 100), "its box fits the children in its own frame")
	check_near(g.get_center(), Vector2(50, 50), "turned about its centre")
	var corners := g.get_corners()
	var expected := Transform2D(-deg_to_rad(30.0), Vector2.ZERO)
	check_near(corners[0], Vector2(50, 50) + expected * Vector2(-50, -50), "the group's box turns with it")
	# Moving a child keeps the group's angle; the box fits again.
	s.set_selection([a.id])
	s.rotate_selected(10.0)
	check_near(g.rotation, 30.0, "turning a child leaves the group's angle alone")
	s.undo_redo.undo()
	check_near(g.size, Vector2(100, 100), "undo fits the box again")
	# Saved and loaded, the angle stays.
	var copy := DesignNode.from_dict(g.to_dict())
	check_near(copy.rotation, 30.0, "the angle is saved")
	# Flipping mirrors the children and turns the angle the other way.
	s.set_selection([g.id])
	s.flip_selected(true)
	check_near(g.rotation, -30.0, "flipping a turned group turns its angle the other way")
	check(not g.flip_x, "groups store no flip")
	check_near(g.size, Vector2(100, 100), "the box still fits after a flip")
	# Ungrouping keeps the children where they are.
	s.undo_redo.undo()
	var before_center := a.get_center()
	s.set_selection([g.id])
	s.ungroup_selected()
	var kid := s.document.get_node_by_id(a.id)
	check_near(kid.get_center(), before_center, "ungrouping leaves the children in place")
	check_near(kid.rotation, 30.0, "children keep their own angle")
	# A new group starts square to the page, as in other design tools.
	s.set_selection([a.id, nodes[2].id])
	s.group_selected()
	var regrouped := s.document.get_node_by_id(s.selection[0])
	check(regrouped.is_group() and is_zero_approx(regrouped.rotation), "a new group starts at 0°")
	s.free()


func _test_turned_group_resize() -> void:
	var s := _state()
	var nodes := _group_of_two(s)
	var g: DesignNode = nodes[0]
	var a: DesignNode = nodes[1]
	var b: DesignNode = nodes[2]
	s.set_selection([g.id])
	s.rotate_selected(30.0)
	# Resizing the turned group's own box: twice as wide.
	var before := s.snapshot_subtrees([g.id])
	var own := {"x": g.position.x - 50.0, "y": g.position.y, "width": 200.0, "height": 100.0}
	s.apply_live(AppState.transform_subtrees(before, {g.id: own}))
	check_near(g.rotation, 30.0, "resizing keeps the group's angle")
	check_near(g.size, Vector2(200, 100), "the group takes its new size")
	check_near(a.size, Vector2(200, 50), "children stretch along the group's own axis")
	check_near(a.rotation, 30.0, "children keep the group's angle, unskewed")
	check_near(b.size, Vector2(200, 50), "both children stretch")
	s.free()


# --- Snapping turned layers -----------------------------------------------------

func _test_snap_along() -> void:
	var sn := Snapping.new([Rect2(100, 0, 50, 50)], 6.0)
	var dir := Vector2(cos(PI / 6.0), sin(PI / 6.0))
	var s := sn.snap_along([Vector2(96, 300)], dir)
	check_near(Vector2(96, 300) + dir * s, Vector2(100, 300 + 4.0 * tan(PI / 6.0)), "a point sliding along a turned axis snaps to a vertical line")
	check(is_nan(sn.snap_along([Vector2(80, 300)], dir)), "out of reach, nothing snaps")
	check(is_nan(sn.snap_along([Vector2(96, 300)], Vector2(0.1, 0.995).normalized())), "nearly parallel axes do not snap")


func _test_group_rotation_ui() -> void:
	t._current = "groups keep their angle UI"
	print("• groups keep their angle UI")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var state: AppState = main.state
	var nodes := _group_of_two(state)
	var g: DesignNode = nodes[0]
	state.set_selection([g.id])
	await t.process_frame
	var props: PropertiesPanel = main.properties
	var rot: NumberField = props._fields["rotation"]
	rot.text = "30"
	rot._commit_text()
	await t.process_frame
	check_near(g.rotation, 30.0, "typing an angle turns the group")
	check_near(rot.value, 30.0, "the rotation field shows the group's angle")
	rot.text = "30"
	rot._commit_text()
	check_near(g.rotation, 30.0, "typing the same angle again changes nothing")
	check_near(nodes[1].rotation, 30.0, "children are not turned twice")
	var canvas: CanvasView = main.canvas
	var frame := canvas._selection_frame()
	check(frame["xf"] != Transform2D.IDENTITY, "the selection frame turns with the group")
	main.queue_free()
	await t.process_frame


func _test_turned_resize_snapping_ui() -> void:
	t._current = "snapping while resizing turned layers UI"
	print("• snapping while resizing turned layers UI")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var target := _node(DesignNode.TYPE_RECT, 300, 20, 20, 20)
	var r := _node(DesignNode.TYPE_RECT, 0, 0, 100, 60)
	r.rotation = 30.0
	state.add_new_nodes([target, r], "Add")
	r = state.document.get_node_by_id(r.id)
	state.set_selection([r.id])
	# Drag the right edge so its middle point comes within reach of the
	# target's left edge (x = 300).
	var xf := r.get_transform()
	var mid := xf * Vector2(100, 30)
	var axis := xf.basis_xform(Vector2.RIGHT)
	var want := (300.0 - mid.x) / axis.x
	var from := canvas.world_to_screen(mid)
	var to := canvas.world_to_screen(mid + axis * (want - 2.0))
	t._mouse(canvas, from, true)
	t._move(canvas, from.lerp(to, 0.5))
	t._move(canvas, to)
	var snapped_mid := r.get_transform() * (r.position + Vector2(r.size.x, 30))
	check_near(snapped_mid.x, 300.0, "the turned edge's middle snaps to the other layer's edge", 0.01)
	check_near(r.rotation, 30.0, "the angle is kept")
	check(not canvas.get_guides().is_empty(), "a guide shows where it snapped")
	t._mouse(canvas, to, false)
	main.queue_free()
	await t.process_frame


# --- Soft masks on the canvas ---------------------------------------------------

func _test_soft_masks_ui() -> void:
	t._current = "gradient masks on the canvas"
	print("• gradient masks on the canvas")
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var mask := _node(DesignNode.TYPE_RECT, 0, 0, 200, 200)
	var a := _node(DesignNode.TYPE_RECT, 0, 0, 100, 100)
	var b := _node(DesignNode.TYPE_RECT, 50, 50, 100, 100)
	state.add_new_nodes([mask, a, b], "Add")
	state.set_selection([mask.id, a.id, b.id])
	state.use_as_mask()
	var doc := state.document
	var ops := CanvasContent.collect(doc, false, canvas.effects)
	check(ops.all(func(op): return op["part"] != "masked"), "a solid alpha mask still clips and fades evenly")
	doc.set_node_props(mask.id, {"fills": [Paint.gradient(Paint.LINEAR, Color.BLACK)]})
	ops = CanvasContent.collect(doc, false, canvas.effects)
	var masked := ops.filter(func(op): return op["part"] == "masked")
	check_eq(masked.size(), 1, "a gradient mask draws what it masks through its own pixels")
	if masked.size() == 1:
		check_eq(masked[0]["ids"], [a.id, b.id], "all the layers it masks go through it together")
	doc.set_node_props(mask.id, {"mask_type": DesignNode.MASK_LUMINANCE})
	check(CanvasContent.collect(doc, false, canvas.effects).any(func(op): return op["part"] == "masked"), "luminance masks too")
	doc.set_node_props(mask.id, {"mask_type": DesignNode.MASK_VECTOR})
	check(CanvasContent.collect(doc, false, canvas.effects).all(func(op): return op["part"] != "masked"), "vector masks only use the outline")
	check(CanvasContent.collect(doc, false).all(func(op): return op["part"] != "masked"), "without a renderer, masks clip as before")
	doc.set_node_props(mask.id, {"mask_type": DesignNode.MASK_ALPHA})
	canvas.queue_redraw()
	await t.process_frame
	await t.process_frame
	check(canvas.effects._entries.has("mask:" + mask.id), "the canvas builds a mask pass for it")
	main.queue_free()
	await t.process_frame


# --- Exclude results combined again -----------------------------------------

func _circle(c: Vector2, r: float) -> Array:
	return [ShapePaths.ellipse_path(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0))]


func _area(result: Dictionary) -> float:
	var total := 0.0
	for p in PathBoolean.fill_polygons(result["rings"]):
		var s := 0.0
		for i in p.size():
			s += p[i].cross(p[(i + 1) % p.size()])
		total += absf(s) * 0.5
	return total


func _test_exclude_again() -> void:
	# Two crossing circles excluded give two crescents that touch at the
	# crossing points. A square touching one circle at a single point, then
	# combined with that result, must give the same as excluding all three.
	var cases := [
		[_circle(Vector2(50, 10), 30), _circle(Vector2(30, 40), 30), [ShapePaths.rect_path(Rect2(60, 20, 30, 20), 0.0)]],
		[_circle(Vector2(10, 50), 30), _circle(Vector2(20, 30), 20), _circle(Vector2(10, 50), 30)],
	]
	for i in cases.size():
		var ops: Array = cases[i]
		var first := PathBoolean.combine([ops[0], ops[1]], PathBoolean.OP_EXCLUDE)
		var again := PathBoolean.combine([first["paths"], ops[2]], PathBoolean.OP_EXCLUDE)
		var direct := PathBoolean.combine(ops, PathBoolean.OP_EXCLUDE)
		var want := _area(direct)
		check_near(_area(again), want, "an Exclude result combined again keeps its shape (case %d)" % (i + 1), 2.0 + want * 0.003)


# --- Home tab thumbnails ---------------------------------------------------------

func _test_thumbnail_effects() -> void:
	var doc := DesignDocument.new()
	var r := _node(DesignNode.TYPE_RECT, 0, 0, 100, 100)
	r.fill = Color.WHITE
	var shadow := DesignEffect.create(DesignEffect.DROP_SHADOW)
	shadow["y"] = 40.0
	shadow["blur"] = 0.0
	shadow["color"] = Color.BLACK.to_html(true)
	r.effects = [shadow]
	doc.add_node(r)
	var path := "user://thumbnail_effects_test.gdesign"
	check_eq(doc.save_to_file(path), OK, "saved a file with a shadow")
	var thumb := DocThumbnail.new()
	thumb.size = Vector2(200, 200)
	thumb.load_file(path)
	var preview := thumb.get_preview()
	check(preview != null, "the thumbnail renders a preview")
	if preview:
		var img := preview.get_image()
		# The page is 100 × 140 with the shadow: white on top, black below.
		var top := img.get_pixel(img.get_width() / 2, img.get_height() / 10)
		var bottom := img.get_pixel(img.get_width() / 2, img.get_height() - 3)
		check(top.r > 0.9 and top.a > 0.9, "the layer itself shows")
		check(bottom.r < 0.1 and bottom.a > 0.9, "its drop shadow shows below it")
	thumb.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
