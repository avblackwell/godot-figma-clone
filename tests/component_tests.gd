extends RefCounted
## Tests for components and instances. Run from run_tests.gd, which passes
## itself in for check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _rect(x: float, y: float, w: float, h: float, color := Color.RED) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_RECT)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.fill = color
	return n


## A component "Button" at (0, 0) 100x40 holding a rectangle and a text layer.
## Returns [state, component, rect, text].
func _button() -> Array:
	var s: AppState = t._state()
	var bg := _rect(0, 0, 100, 40, Color.BLUE)
	bg.name = "Background"
	var label := DesignNode.create(DesignNode.TYPE_TEXT)
	label.position = Vector2(10, 10)
	label.apply_dict({"text": "Click"})
	var _added1 := _add(s, [bg, label])
	bg = _added1[0]
	label = _added1[1]
	s.set_selection([bg.id, label.id])
	s.create_component()
	var comp := s.document.get_node_by_id(s.selection[0])
	s.document.set_node_props(comp.id, {"name": "Button"})
	return [s, comp, bg, label]


## Adds layers like the editor does and returns the document's own nodes.
func _add(s: AppState, nodes: Array) -> Array:
	s.add_new_nodes(nodes, "Add")
	return nodes.map(func(n): return s.document.get_node_by_id(n.id))


func _copy_in(s: AppState, inst: DesignNode, source: DesignNode) -> DesignNode:
	for id in s.document.get_descendant_ids(inst.id):
		var n := s.document.get_node_by_id(id)
		if n.source_id == source.id:
			return n
	return null


func run() -> void:
	_test_create()
	_test_instances_follow()
	_test_overrides()
	_test_structure_sync()
	_test_detach_and_reset()
	_test_nested()
	_test_pages_and_files()
	_test_locked_structure()
	_test_transformed_instances()


func _test_create() -> void:
	var r := _button()
	var s: AppState = r[0]
	var comp: DesignNode = r[1]
	check(comp.is_component(), "selection wrapped in a component")
	check(comp.is_frame(), "a component is a frame")
	check_eq(comp.get_bounds(), Rect2(0, 0, 100, 40), "component fits its layers")
	check_eq(r[2].parent_id, comp.id, "layers moved into the component")
	check_eq(comp.get_icon(), "component", "component icon")
	check_eq(comp.fill.a, 0.0, "a wrapping component has no fill")
	check(not s.can_create_component(), "a component cannot become a component again")
	s.undo_redo.undo()
	check(not s.document.has_node_id(comp.id), "create component undone in one step")
	check_eq(r[2].parent_id, "", "layers back on the page")

	# A single layer gives its name to the component.
	s = t._state()
	var star := DesignNode.create(DesignNode.TYPE_STAR)
	star.name = "Icon"
	var _added2 := _add(s, [star])
	star = _added2[0]
	s.create_component()
	var c := s.document.get_node_by_id(s.selection[0])
	check(c.is_component() and c.name == "Icon", "single layer component takes its name")

	# A frame becomes a component in place.
	s = t._state()
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.name = "Card"
	var _added3 := _add(s, [frame])
	frame = _added3[0]
	s.create_component()
	check_eq(s.selection, [frame.id], "frame stays selected")
	check(frame.is_component(), "frame turned into a component")
	check_eq(s.document.get_node_count(), 1, "no wrapper for a frame")
	s.undo_redo.undo()
	check(not frame.is_component(), "undo turns it back into a frame")

	# A group is replaced by a component holding its layers.
	s = t._state()
	var a := _rect(0, 0, 10, 10)
	var b := _rect(20, 0, 10, 10)
	var _added4 := _add(s, [a, b])
	a = _added4[0]
	b = _added4[1]
	s.group_selected()
	var group_id: String = s.selection[0]
	s.document.set_node_props(group_id, {"name": "Pair"})
	s.create_component()
	var gc := s.document.get_node_by_id(s.selection[0])
	check(gc.is_component() and gc.name == "Pair", "group became a component with its name")
	check(not s.document.has_node_id(group_id), "group removed")
	check_eq(a.parent_id, gc.id, "group's layers moved into the component")

	# Create multiple components.
	s = t._state()
	var x := _rect(0, 0, 10, 10)
	var y := _rect(50, 0, 10, 10)
	var _added5 := _add(s, [x, y])
	x = _added5[0]
	y = _added5[1]
	s.create_multiple_components()
	check_eq(s.selection.size(), 2, "two components made")
	check(s.selection.all(func(id): return s.document.get_node_by_id(id).is_component()), "each is a component")

	# Shortcut.
	var ev := InputEventKey.new()
	ev.keycode = KEY_K
	ev.ctrl_pressed = true
	ev.command_or_control_autoremap = true
	ev.alt_pressed = true
	check_eq(Commands.for_event(ev), "create_component", "Ctrl+Alt+K creates a component")
	ev.keycode = KEY_B
	check_eq(Commands.for_event(ev), "detach_instance", "Ctrl+Alt+B detaches")


func _test_instances_follow() -> void:
	var r := _button()
	var s: AppState = r[0]
	var comp: DesignNode = r[1]
	var bg: DesignNode = r[2]
	s.set_selection([comp.id])
	s.copy_selected()
	s.clear_selection()
	s.paste()
	var inst := s.document.get_node_by_id(s.selection[0])
	check(inst.is_instance(), "pasting a main component makes an instance")
	check_eq(inst.component_id, comp.id, "instance points at its main component")
	check_eq(inst.get_icon(), "instance", "instance icon")
	check_eq(s.document.get_descendant_ids(inst.id).size(), 2, "instance holds copies of the layers")
	var bg_copy := _copy_in(s, inst, bg)
	check(bg_copy != null and bg_copy.fill == Color.BLUE, "copy matches its source")
	check(s.document.is_inside_instance(bg_copy.id), "copy is inside the instance")

	# Duplicate also makes an instance.
	s.set_selection([comp.id])
	s.duplicate_selected()
	var dup := s.document.get_node_by_id(s.selection[0])
	check(dup.is_instance() and dup.component_id == comp.id, "duplicating a main component makes an instance")
	check_eq(dup.position, comp.position + Vector2(10, 10), "duplicate is offset")

	# Move the instance and edit the main: the copy follows at its own place.
	s.set_selection([inst.id])
	s.nudge_selected(Vector2(200, 0))
	check_eq(bg_copy.position, Vector2(200, 0), "instance layers move with it")
	s.set_props([bg.id], {"fill": Color.GREEN.to_html(true)}, "Fill")
	check_eq(bg_copy.fill, Color.GREEN, "instance follows a fill change")
	check_eq(bg_copy.position, Vector2(200, 0), "and keeps its place")
	check(bg_copy.overrides.is_empty(), "following is not an override")
	s.set_props([bg.id], {"width": 80.0}, "Resize")
	check_eq(bg_copy.size.x, 80.0, "instance follows a size change")
	s.undo_redo.undo()
	check_eq(bg_copy.size.x, 100.0, "undo on the main syncs the instance back")
	s.undo_redo.undo()
	check_eq(bg_copy.fill, Color.BLUE, "fill change undone in the instance too")
	s.undo_redo.redo()
	check_eq(bg_copy.fill, Color.GREEN, "redo syncs again")

	# The component's own properties reach the instance, but not its place.
	s.set_props([comp.id], {"corner_radius": 6.0}, "Radius")
	check_eq(inst.corner_radius, 6.0, "instance follows the component frame")
	check_eq(inst.position, Vector2(200, 0), "instance keeps its own position")

	# Renaming the component renames instances that were not renamed.
	s.set_props([comp.id], {"name": "Primary"}, "Rename")
	check_eq(inst.name, "Primary", "instance name follows")

	# Create from the component directly (Assets panel).
	var id := s.create_instance(comp.id, Vector2(500, 500))
	var placed := s.document.get_node_by_id(id)
	check(placed.is_instance(), "create_instance places an instance")
	check_eq(placed.get_bounds().get_center(), Vector2(500, 500), "centred on the point")
	check_eq(s.document.get_descendant_ids(id).size(), 2, "with the component's layers")
	s.undo_redo.undo()
	check(not s.document.has_node_id(id), "placing undone")
	check_eq(s.document.get_instances_of(comp.id).size(), 2, "two instances left")


func _test_overrides() -> void:
	var r := _button()
	var s: AppState = r[0]
	var comp: DesignNode = r[1]
	var bg: DesignNode = r[2]
	var label: DesignNode = r[3]
	var inst := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(300, 20)))
	var bg_copy := _copy_in(s, inst, bg)
	var label_copy := _copy_in(s, inst, label)

	s.set_props([bg_copy.id], {"fill": Color.YELLOW.to_html(true)}, "Fill")
	check_eq(bg_copy.overrides, ["fills"], "fill override recorded")
	check(s.has_overrides(inst.id), "instance reports overrides")
	s.set_props([bg.id], {"fill": Color.GREEN.to_html(true), "stroke": Color.BLACK.to_html(true)}, "Paint")
	check_eq(bg_copy.fill, Color.YELLOW, "overridden fill kept when the main changes")
	check_eq(bg_copy.stroke, Color.BLACK, "other properties still follow")
	# Setting the value back to the main's removes the override.
	s.set_props([bg_copy.id], {"fill": Color.GREEN.to_html(true)}, "Fill")
	check(bg_copy.overrides.is_empty(), "matching the main clears the override")
	s.undo_redo.undo()
	check_eq(bg_copy.overrides, ["fills"], "undo brings the override back")
	check_eq(bg_copy.fill, Color.YELLOW, "and its value")

	# Text and visibility overrides.
	s.set_props([label_copy.id], {"text": "Buy now"}, "Edit text")
	check(label_copy.overrides.has("text"), "text override")
	s.set_props([label.id], {"text": "Press", "font_size": 20.0}, "Edit text")
	check_eq(label_copy.text, "Buy now", "overridden text kept")
	check_eq(label_copy.font_size, 20.0, "font size follows")
	check(label_copy.size.x > 0.0, "text box refits")
	s.set_props([label_copy.id], {"visible": false}, "Hide")
	check(label_copy.overrides.has("visible"), "visibility override")

	# Position and size of layers inside an instance are not editable.
	var before_pos := bg_copy.position
	s.set_props([bg_copy.id], {"x": 999.0, "width": 5.0}, "Move")
	check_eq(bg_copy.position, before_pos, "x edit ignored inside an instance")
	check_eq(bg_copy.size.x, bg.size.x, "width edit ignored inside an instance")

	# The instance's own size is an override.
	s.set_props([inst.id], {"width": 160.0}, "Resize")
	check(inst.overrides.has("width"), "instance width override")
	s.set_props([comp.id], {"width": 120.0}, "Resize")
	check_eq(inst.size.x, 160.0, "overridden width kept")

	# Reset all changes.
	s.set_selection([inst.id])
	s.reset_selected_overrides()
	check(not s.has_overrides(inst.id), "reset clears every override")
	check_eq(bg_copy.fill, bg.fill, "fill back to the main's")
	check_eq(label_copy.text, "Press", "text back")
	check(label_copy.visible, "visibility back")
	check_eq(inst.size.x, 120.0, "size back")
	s.undo_redo.undo()
	check_eq(label_copy.text, "Buy now", "reset undone")
	check(s.has_overrides(inst.id), "overrides back after undo")
	# Reset just one layer.
	s.set_selection([bg_copy.id])
	s.reset_selected_overrides()
	check(bg_copy.overrides.is_empty() and bg_copy.fill == bg.fill, "layer reset")
	check_eq(label_copy.text, "Buy now", "other layers keep their overrides")


func _test_structure_sync() -> void:
	var r := _button()
	var s: AppState = r[0]
	var comp: DesignNode = r[1]
	var bg: DesignNode = r[2]
	var label: DesignNode = r[3]
	var inst := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(300, 20)))

	var dot := _rect(90, 0, 10, 10, Color.BLACK)
	var _added6 := _add(s, [dot])
	dot = _added6[0]
	s.move_layers([dot.id], comp.id)
	var dot_copy := _copy_in(s, inst, dot)
	check(dot_copy != null, "new layer in the main appears in instances")
	var dot_copy_id := dot_copy.id
	check_eq(dot_copy.position - inst.position, dot.position - comp.position, "at the same offset")
	s.set_props([dot_copy.id], {"fill": Color.WHITE.to_html(true)}, "Fill")
	s.undo_redo.undo() # fill override
	s.undo_redo.undo() # move into component
	check(not s.document.has_node_id(dot_copy_id), "undo removes the copy")
	s.undo_redo.redo()
	check(s.document.has_node_id(dot_copy_id), "redo recreates it with the same id")
	s.undo_redo.redo()
	check_eq(s.document.get_node_by_id(dot_copy_id).fill, Color.WHITE, "a later step on the copy still applies")

	# Stacking order follows.
	s.set_selection([bg.id])
	s.bring_to_front()
	var kids := s.document.get_children(inst.id).map(func(n): return n.source_id)
	var main_kids := s.document.get_children(comp.id).map(func(n): return n.id)
	check_eq(kids, main_kids, "instance layers keep the main's order")

	# Deleting in the main deletes in instances.
	s.delete_nodes([label.id])
	check(_copy_in(s, inst, label) == null, "deleted layer leaves instances")
	s.undo_redo.undo()
	check(_copy_in(s, inst, label) != null, "and comes back with undo")


func _test_detach_and_reset() -> void:
	var r := _button()
	var s: AppState = r[0]
	var comp: DesignNode = r[1]
	var bg: DesignNode = r[2]
	var inst := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(300, 20)))
	var bg_copy := _copy_in(s, inst, bg)
	s.set_props([bg_copy.id], {"fill": Color.YELLOW.to_html(true)}, "Fill")
	s.set_selection([inst.id])
	s.detach_selected()
	check(not inst.is_instance() and inst.is_frame(), "detached instance is a frame")
	check_eq(bg_copy.source_id, "", "its layers stop pointing at the main")
	check_eq(bg_copy.fill, Color.YELLOW, "overridden look is kept")
	s.set_props([bg.id], {"stroke": Color.BLACK.to_html(true)}, "Stroke")
	check(bg_copy.stroke != Color.BLACK, "detached frame no longer follows")
	s.undo_redo.undo()
	s.undo_redo.undo()
	check(inst.is_instance(), "detach undone")
	s.set_props([bg.id], {"stroke": Color.BLACK.to_html(true)}, "Stroke")
	check_eq(bg_copy.stroke, Color.BLACK, "follows again after undo")
	# Layers inside an instance can be edited freely after detaching.
	s.set_selection([inst.id])
	s.detach_selected()
	s.set_selection([bg_copy.id])
	check_eq(s.get_editable_ids(), [bg_copy.id], "detached layers are editable")

	# go to main component, across pages.
	var other := s.add_page()
	s.set_selection([])
	var far := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(0, 0)))
	check_eq(far.get_bounds().size, comp.get_bounds().size, "instance on another page")
	check_eq(s.document.get_descendant_ids(far.id).size(), 2, "with copies of the main's layers")
	check(s.go_to_main_component(), "go to main component")
	check(s.document.current_page.id != other, "switched to the main's page")
	check_eq(s.selection, [comp.id], "main component selected")


func _test_nested() -> void:
	var s: AppState = t._state()
	var icon := _rect(0, 0, 10, 10, Color.RED)
	var _added7 := _add(s, [icon])
	icon = _added7[0]
	s.create_component()
	var c := s.document.get_node_by_id(s.selection[0])
	# A card component holding an instance of the icon component.
	var inner := s.document.get_node_by_id(s.create_instance(c.id, Vector2(105, 5)))
	var plate := _rect(100, 0, 50, 50, Color.GRAY)
	var _added8 := _add(s, [plate])
	plate = _added8[0]
	s.move_layers([plate.id], "", inner.id, false)
	s.set_selection([plate.id, inner.id])
	s.create_component()
	var card := s.document.get_node_by_id(s.selection[0])
	check(card.is_component(), "component with a nested instance")
	check_eq(inner.parent_id, card.id, "nested instance inside it")
	var outer := s.document.get_node_by_id(s.create_instance(card.id, Vector2(400, 25)))
	var nested_copy := _copy_in(s, outer, inner)
	check(nested_copy != null and nested_copy.is_instance(), "nested instance copied as an instance")
	check_eq(nested_copy.component_id, c.id, "still an instance of the icon")
	var icon_in_outer: DesignNode = null
	for id in s.document.get_descendant_ids(nested_copy.id):
		icon_in_outer = s.document.get_node_by_id(id)
	check(icon_in_outer != null, "nested copy holds the icon")
	s.set_props([icon.id], {"fill": Color.GREEN.to_html(true)}, "Fill")
	check_eq(icon_in_outer.fill, Color.GREEN, "change to the inner main reaches nested instances")
	# An override on the nested instance inside the card main reaches the card's instances.
	var icon_in_card: DesignNode = s.document.get_children(inner.id)[0]
	s.set_props([icon_in_card.id], {"fill": Color.BLUE.to_html(true)}, "Fill")
	check_eq(icon_in_outer.fill, Color.BLUE, "override in the main flows to its instances")
	s.set_props([icon.id], {"fill": Color.WHITE.to_html(true)}, "Fill")
	check_eq(icon_in_outer.fill, Color.BLUE, "and stays overridden")
	# An instance cannot go inside its own main component.
	s.set_selection([])
	var self_inst := s.create_instance(card.id, Vector2(0, 0), card.id)
	check_eq(s.document.get_node_by_id(self_inst).parent_id, "", "instance not placed inside its own main")
	s.move_layers([self_inst], card.id)
	check_eq(s.document.get_node_by_id(self_inst).parent_id, "", "and cannot be moved into it")
	# Detaching the outer instance keeps the nested one working.
	s.set_selection([outer.id])
	s.detach_selected()
	check(nested_copy.is_instance(), "nested instance stays an instance after detach")
	check_eq(nested_copy.source_id, "", "it is now a top-level instance")
	check_eq(icon_in_outer.source_id, icon.id, "its layer now points at the icon main")
	s.set_props([icon.id], {"stroke": Color.BLACK.to_html(true)}, "Stroke")
	check_eq(icon_in_outer.stroke, Color.BLACK, "and keeps following the icon")


func _test_pages_and_files() -> void:
	var r := _button()
	var s: AppState = r[0]
	var comp: DesignNode = r[1]
	var bg: DesignNode = r[2]
	var first := s.document.current_page.id
	var second := s.add_page()
	var inst := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(50, 50)))
	var bg_copy := _copy_in(s, inst, bg)
	s.switch_page(first)
	var heard := []
	s.document.node_changed.connect(func(id): heard.append(id))
	s.set_props([bg.id], {"fill": Color.GREEN.to_html(true)}, "Fill")
	check_eq(bg_copy.fill, Color.GREEN, "instance on another page follows")
	check(not heard.has(bg_copy.id), "no change signals for layers on other pages")
	check_eq(s.document.current_page.id, first, "still on the main's page")

	# Save and load.
	var path := "user://components_test.gdesign"
	check_eq(s.document.save_to_file(path), OK, "saved")
	var doc := DesignDocument.new()
	check_eq(doc.load_from_file(path), OK, "loaded")
	var loaded_comp := doc.get_node_anywhere(comp.id)
	var loaded_inst := doc.get_node_anywhere(inst.id)
	check(loaded_comp.is_component(), "component role saved")
	check(loaded_inst.is_instance() and loaded_inst.component_id == comp.id, "instance link saved")
	var loaded_copy := doc.get_node_anywhere(bg_copy.id)
	check_eq(loaded_copy.source_id, bg.id, "source ids saved")
	doc.set_node_props(bg.id, {"fill": Color.BLACK.to_html(true)})
	check_eq(loaded_copy.fill, Color.BLACK, "instances follow after loading")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# Duplicating a page turns its main components into instances.
	var copy_id := s.duplicate_page(first)
	var copied: Array = s.document.get_page(copy_id).nodes.filter(func(n): return n.parent_id == "")
	check(copied.size() == 1 and copied[0].is_instance() and copied[0].component_id == comp.id, "page copy holds an instance of the main")
	check_eq(s.document.get_components().size(), 1, "still one main component")

	# Cut and paste keeps the main and its instances linked.
	s.switch_page(first)
	s.set_selection([comp.id])
	s.cut_selected()
	check(s.document.get_node_anywhere(comp.id) == null, "main cut")
	s.paste()
	check(s.document.has_node_id(comp.id) and s.document.get_node_by_id(comp.id).is_component(), "pasted main keeps its id")
	s.set_props([bg.id], {"fill": Color.WHITE.to_html(true)}, "Fill")
	check_eq(bg_copy.fill, Color.WHITE, "instances still follow the pasted main")
	check(s.document.get_node_anywhere(bg_copy.id) == bg_copy, "their layers were kept, not rebuilt")


func _test_locked_structure() -> void:
	var r := _button()
	var s: AppState = r[0]
	var comp: DesignNode = r[1]
	var bg: DesignNode = r[2]
	var inst := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(300, 20)))
	var bg_copy := _copy_in(s, inst, bg)
	var count := s.document.get_node_count()
	s.set_selection([bg_copy.id])
	check(s.get_editable_ids().is_empty(), "layers inside an instance cannot be moved")
	s.delete_selected()
	check_eq(s.document.get_node_count(), count, "nor deleted")
	s.group_selected()
	check_eq(bg_copy.parent_id, inst.id, "nor grouped")
	s.move_layers([bg_copy.id], "")
	check_eq(bg_copy.parent_id, inst.id, "nor moved out")
	var loose := _rect(500, 500, 10, 10)
	var _added9 := _add(s, [loose])
	loose = _added9[0]
	s.move_layers([loose.id], inst.id)
	check_eq(loose.parent_id, "", "nothing moves into an instance")
	check(s.frame_at(inst.get_bounds().get_center()) == null, "instances are not drop targets")
	# Clicking picks the whole instance, double-click goes in.
	s.clear_selection()
	var picked := s.pick_at(bg_copy.get_bounds().get_center(), 1.0)
	check_eq(picked, inst, "a click picks the instance")
	s.set_selection([inst.id])
	check_eq(s.pick_child_at(bg_copy.get_bounds().get_center() + Vector2(30, 10), 1.0), bg_copy, "double-click goes inside")
	# Copying a layer out of an instance gives a plain layer.
	s.set_selection([bg_copy.id])
	s.copy_selected()
	s.clear_selection()
	s.paste()
	var pasted := s.document.get_node_by_id(s.selection[0])
	check(pasted.parent_id == "" and pasted.source_id == "", "layer copied out of an instance is plain")


func _test_transformed_instances() -> void:
	var r := _button()
	var s: AppState = r[0]
	var comp: DesignNode = r[1]
	var bg: DesignNode = r[2]
	var inst := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(300, 200)))
	var bg_copy := _copy_in(s, inst, bg)
	s.set_selection([inst.id])
	s.rotate_selected(90.0)
	check(is_equal_approx(bg_copy.rotation, 90.0), "instance layers turn with it")
	var corners_before := bg_copy.get_corners()
	s.set_props([bg.id], {"fill": Color.GREEN.to_html(true)}, "Fill")
	check_eq(bg_copy.fill, Color.GREEN, "rotated instance follows")
	var corners_after := bg_copy.get_corners()
	var same := true
	for i in 4:
		same = same and corners_before[i].distance_to(corners_after[i]) < 0.01
	check(same, "sync keeps layers where the rotated instance shows them")


# --- UI -------------------------------------------------------------------------

func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var canvas: CanvasView = main.canvas
	var state: AppState = main.state
	var o := canvas.world_to_screen(Vector2.ZERO)

	# Draw a rectangle and make it a component with Ctrl+Alt+K.
	state.set_tool(AppState.Tool.RECT)
	t._drag(canvas, o + Vector2(20, 20), o + Vector2(120, 80))
	var rect_id: String = state.selection[0]
	check(t._key(main, KEY_K, true, false, true), "Ctrl+Alt+K handled")
	var comp := state.document.get_node_by_id(state.selection[0])
	check(comp != null and comp.is_component(), "component made from the canvas")
	await t.process_frame
	var row: LayerRow = main.layers.get_row(comp.id)
	check(row != null, "component has a layer row")
	check_eq(main.properties.component_section.get_kind(), "component", "design panel shows the component section")
	check_eq(main.properties._title.text, "Component", "design panel title")

	# Copy and paste makes an instance; nudge it away.
	t._key(main, KEY_C, true)
	t._key(main, KEY_V, true)
	var inst := state.document.get_node_by_id(state.selection[0])
	check(inst.is_instance(), "Ctrl+C, Ctrl+V on a main component pastes an instance")
	state.nudge_selected(Vector2(200, 0))
	await t.process_frame
	check_eq(main.properties.component_section.get_kind(), "instance", "instance section shown")
	check_eq(main.properties._title.text, "Instance", "instance title")

	# A click picks the whole instance; double-click goes in.
	state.clear_selection()
	var inside := canvas.world_to_screen(inst.get_bounds().get_center())
	t._tap(canvas, inside)
	check_eq(state.selection, [inst.id], "click selects the instance")
	t._mouse(canvas, inside, true, false, true)
	t._mouse(canvas, inside, false)
	var child := state.document.get_node_by_id(state.selection[0]) if not state.selection.is_empty() else null
	check(child != null and child.parent_id == inst.id, "double-click selects the layer inside")
	# Dragging a layer inside an instance does not move it.
	var before := child.position
	t._drag(canvas, inside, inside + Vector2(40, 40))
	check_eq(child.position, before, "layers inside an instance stay put")
	check_eq(state.selection, [child.id], "and stay selected")
	await t.process_frame
	check(not main.properties._fields["x"].editable, "X is read-only inside an instance")

	# Assets tab lists the component; dropping it places an instance.
	main.active().run_command("assets")
	await t.process_frame
	var assets: AssetsPanel = main.active().assets
	check(assets.is_visible_in_tree(), "Assets tab shown")
	check(not main.layers.is_visible_in_tree(), "layers hidden while Assets is open")
	assets.rebuild()
	check_eq(assets.get_listed_ids(), [comp.id], "Assets lists the component")
	var drop_at := o + Vector2(500, 300)
	var data := {"type": "design_component", "id": comp.id}
	check(canvas._can_drop_data(drop_at, data), "canvas accepts a component")
	canvas._drop_data(drop_at, data)
	var dropped := state.document.get_node_by_id(state.selection[0])
	check(dropped.is_instance() and dropped.component_id == comp.id, "dropping from Assets places an instance")
	check_eq(dropped.get_bounds().get_center(), canvas.screen_to_world(drop_at).round(), "where it was dropped")
	main.active()._rail_pressed("layers")
	await t.process_frame
	check(main.layers.is_visible_in_tree(), "back to layers")
	check(not assets.is_visible_in_tree(), "Assets hidden again")

	# Edit the main and see instances follow; go to main; detach.
	state.set_props([rect_id], {"fill": Color.RED.to_html(true)}, "Fill")
	var copy: DesignNode = state.document.get_children(dropped.id)[0]
	check_eq(copy.fill, Color.RED, "instances follow edits to the main")
	state.set_selection([dropped.id])
	main.active().run_command("go_to_main")
	check_eq(state.selection, [comp.id], "go to main component selects it")
	state.set_selection([dropped.id])
	check(t._key(main, KEY_B, true, false, true), "Ctrl+Alt+B handled")
	check(not dropped.is_instance(), "Ctrl+Alt+B detaches")
	main.queue_free()
	await t.process_frame
