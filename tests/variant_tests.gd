extends RefCounted
## Tests for component sets, variants, component properties and instance
## swapping. Run from run_tests.gd, which passes itself in for check().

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


func _text(x: float, y: float, value: String) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_TEXT)
	n.position = Vector2(x, y)
	n.apply_dict({"text": value, "auto_name": false})
	return n


## A main component named `comp_name` at `at` holding a rectangle "Background"
## (in `color`) and a text layer "Label". Returns [component, rect, text].
func _component(s: AppState, comp_name: String, at: Vector2, color: Color, label := "Click") -> Array:
	var bg := _rect(at.x, at.y, 100, 40, color)
	bg.name = "Background"
	var text := _text(at.x + 10, at.y + 10, label)
	text.name = "Label"
	s.add_new_nodes([bg, text], "Add")
	s.set_selection([bg.id, text.id])
	s.create_component()
	var comp := s.document.get_node_by_id(s.selection[0])
	s.document.set_node_props(comp.id, {"name": comp_name})
	return [comp, s.document.get_node_by_id(bg.id), s.document.get_node_by_id(text.id)]


func _copy_named(s: AppState, inst: DesignNode, layer_name: String) -> DesignNode:
	for id in s.document.get_descendant_ids(inst.id):
		var n := s.document.get_node_by_id(id)
		if n.name == layer_name:
			return n
	return null


## A set "Button" with variants Primary (blue, at 0,0) and Secondary (green,
## at 0,100). Returns [state, set, primary, secondary].
func _button_set() -> Array:
	var s: AppState = t._state()
	var a := _component(s, "Button/Primary", Vector2(0, 0), Color.BLUE)
	var b := _component(s, "Button/Secondary", Vector2(0, 100), Color.GREEN)
	s.set_selection([a[0].id, b[0].id])
	s.combine_as_variants()
	var set_node := s.document.get_node_by_id(s.selection[0])
	return [s, set_node, a[0], b[0]]


func run() -> void:
	_test_combine()
	_test_variant_properties()
	_test_add_variant()
	_test_instance_variants()
	_test_boolean_and_text_properties()
	_test_instance_swap_property()
	_test_swap_instance()
	_test_nested_variant_switch()
	_test_copies_and_files()


func _test_combine() -> void:
	var r := _button_set()
	var s: AppState = r[0]
	var set_node: DesignNode = r[1]
	check(set_node.is_component_set(), "combining makes a component set")
	check_eq(set_node.name, "Button", "set named after the shared name")
	check_eq(r[2].parent_id, set_node.id, "variants move into the set")
	check_eq(r[2].name, "Property 1=Primary", "variant named by its value")
	check_eq(r[3].name, "Property 1=Secondary", "second variant named by its value")
	check_eq(set_node.get_bounds(), Rect2(-20, -20, 140, 180), "set wraps the variants with padding")
	check_eq(set_node.get_icon(), "component_set", "set has its own icon")
	check(s.document.get_component_set_of(r[2]) == set_node, "variant knows its set")
	check(not s.can_create_component(), "a set cannot become a component")
	s.undo_redo.undo()
	check(not s.document.has_node_id(set_node.id), "combine undone in one step")
	check_eq(r[2].name, "Button/Primary", "undo restores the component name")
	check_eq(r[2].parent_id, "", "undo takes the component out")

	# Plain names become the values of Property 1.
	var s2: AppState = t._state()
	var x := _component(s2, "Small", Vector2.ZERO, Color.RED)
	var y := _component(s2, "Large", Vector2(200, 0), Color.RED)
	s2.set_selection([x[0].id, y[0].id])
	check(s2.can_combine_as_variants(), "two components can be combined")
	s2.combine_as_variants()
	check_eq(x[0].name, "Property 1=Small", "plain name becomes a value")
	s2.set_selection([x[0].id])
	check(not s2.can_combine_as_variants(), "a variant cannot be combined again")


func _test_variant_properties() -> void:
	var r := _button_set()
	var s: AppState = r[0]
	var set_node: DesignNode = r[1]
	var props := s.document.get_variant_props(set_node)
	check_eq(props, [{"name": "Property 1", "values": ["Primary", "Secondary"]}], "variant properties read from names")
	s.rename_variant_property(set_node.id, "Property 1", "Style")
	check_eq(r[2].name, "Style=Primary", "renaming a property renames every variant")
	var added := s.add_variant_property(set_node.id, "Size")
	check_eq(added, "Size", "property added")
	check_eq(r[3].name, "Style=Secondary, Size=Default", "new property gets Default")
	s.set_variant_value(r[3].id, "Size", "Large")
	check_eq(r[3].name, "Style=Secondary, Size=Large", "one variant's value changed")
	check_eq(r[2].name, "Style=Primary, Size=Default", "other variant untouched")
	s.rename_variant_value(set_node.id, "Size", "Default", "Small")
	check_eq(r[2].name, "Style=Primary, Size=Small", "value renamed everywhere it is used")
	s.remove_variant_property(set_node.id, "Size")
	check_eq(r[3].name, "Style=Secondary", "property removed from names")
	s.undo_redo.undo()
	check_eq(r[3].name, "Style=Secondary, Size=Large", "remove undone")
	var values := s.document.get_variant_values(set_node, r[2])
	var found := s.document.find_variant(set_node, {"Style": "Secondary", "Size": "Small"}, "Style")
	check(found == r[3], "closest variant with the changed value")
	check_eq(values, {"Style": "Primary", "Size": "Small"}, "variant values")


func _test_add_variant() -> void:
	var r := _button_set()
	var s: AppState = r[0]
	var set_node: DesignNode = r[1]
	s.set_selection([r[3].id])
	check(s.can_add_variant(), "add variant on a variant")
	s.add_variant()
	var v := s.document.get_node_by_id(s.selection[0])
	check(v.is_component(), "new variant is a main component")
	check_eq(v.parent_id, set_node.id, "new variant is in the set")
	check_eq(v.name, "Property 1=Variant2", "new variant gets a new value")
	check_eq(v.position, Vector2(0, 160), "placed below the others")
	check(set_node.get_bounds().encloses(v.get_bounds().grow(20)), "set grows around it")
	check_eq(s.document.get_variants(set_node).size(), 3, "three variants")
	s.undo_redo.undo()
	check_eq(s.document.get_variants(set_node).size(), 2, "add variant undone")
	check_eq(set_node.get_bounds(), Rect2(-20, -20, 140, 180), "set size back")

	# Duplicating a variant keeps it a variant.
	s.set_selection([r[2].id])
	s.duplicate_selected()
	var dup := s.document.get_node_by_id(s.selection[0])
	check(dup.is_component() and dup.parent_id == set_node.id, "duplicated variant stays a variant")

	# A standalone component becomes a set.
	var s2: AppState = t._state()
	var c := _component(s2, "Chip", Vector2.ZERO, Color.RED)
	s2.set_selection([c[0].id])
	s2.add_variant()
	var set2 := s2.document.get_component_set_of(c[0])
	check(set2 != null, "add variant on a component makes a set")
	check_eq(set2.name, "Chip", "set keeps the component name")
	check_eq(c[0].name, "Property 1=Default", "first variant is Default")
	check_eq(s2.document.get_variants(set2).size(), 2, "and a second variant")
	s2.undo_redo.undo()
	check(s2.document.get_component_set_of(c[0]) == null and c[0].name == "Chip", "undone in one step")


func _test_instance_variants() -> void:
	var r := _button_set()
	var s: AppState = r[0]
	var set_node: DesignNode = r[1]
	var id := s.create_instance(set_node.id, Vector2(300, 20))
	var inst := s.document.get_node_by_id(id)
	check_eq(inst.component_id, r[2].id, "an instance of a set uses the top-left variant")
	check_eq(inst.name, "Button", "an instance of a variant is named after the set")
	var label := _copy_named(s, inst, "Label")
	s.set_props([label.id], {"text": "Buy"}, "Text")
	check(label.overrides.has("text"), "text override")
	s.set_instance_variant(id, "Property 1", "Secondary")
	check_eq(inst.component_id, r[3].id, "instance switched to the other variant")
	var bg := _copy_named(s, inst, "Background")
	check_eq(bg.fill, Color.GREEN, "layers come from the new variant")
	label = _copy_named(s, inst, "Label")
	check_eq(label.text, "Buy", "matching layer keeps its override")
	check_eq(inst.position, Vector2(250, 0), "instance stays in place")
	s.undo_redo.undo()
	check_eq(inst.component_id, r[2].id, "variant switch undone")
	check_eq(_copy_named(s, inst, "Background").fill, Color.BLUE, "layers back after undo")
	s.undo_redo.redo()
	check_eq(_copy_named(s, inst, "Background").fill, Color.GREEN, "redo switches again")
	# The variant follows edits to its main.
	var main_bg: DesignNode = null
	for each in s.document.get_descendant_ids(r[3].id):
		if s.document.get_node_by_id(each).name == "Background":
			main_bg = s.document.get_node_by_id(each)
	s.set_props([main_bg.id], {"fill": Color.YELLOW.to_html(true)}, "Fill")
	check_eq(_copy_named(s, inst, "Background").fill, Color.YELLOW, "switched instance follows its variant")


func _test_boolean_and_text_properties() -> void:
	var s: AppState = t._state()
	var c := _component(s, "Card", Vector2.ZERO, Color.BLUE)
	var comp: DesignNode = c[0]
	var bg: DesignNode = c[1]
	var label: DesignNode = c[2]
	check(s.get_binding_holder(bg) == comp, "a layer in a component binds to it")
	check_eq(AppState.bindable_keys(label), ["visible", "text"], "text layers bind visibility and text")
	var show := s.create_bound_property(bg.id, "visible")
	var text_pid := s.create_bound_property(label.id, "text")
	check_eq(comp.component_props.size(), 2, "two properties defined")
	check_eq(comp.component_props[0]["type"], DesignNode.PROP_BOOLEAN, "boolean property")
	check_eq(comp.component_props[0]["default"], true, "default is the current visibility")
	check_eq(comp.component_props[1]["default"], "Click", "text default is the current text")
	check_eq(bg.prop_refs, {"visible": show}, "layer bound")

	var inst := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(300, 20)))
	var bg_copy := _copy_named(s, inst, "Background")
	var label_copy := _copy_named(s, inst, "Label")
	check(inst.component_props.is_empty(), "instances hold no definitions")
	s.set_instance_property(inst.id, show, false)
	check(not bg_copy.visible, "boolean property hides the layer")
	check(not bg_copy.overrides.has("visible"), "not stored as a layer override")
	check(s.has_overrides(inst.id), "instance has changes")
	s.set_instance_property(inst.id, text_pid, "Hello")
	check_eq(label_copy.text, "Hello", "text property sets the text")
	check_eq(s.get_instance_prop_value(inst, comp.component_props[1]), "Hello", "value read back")
	s.undo_redo.undo()
	check_eq(label_copy.text, "Click", "text property undone")
	s.undo_redo.redo()

	# A direct edit shows in the property and gives way to a new value.
	s.set_props([label_copy.id], {"text": "Typed"}, "Text")
	check_eq(s.get_instance_prop_value(inst, comp.component_props[1]), "Typed", "direct edit shows as the value")
	s.set_instance_property(inst.id, text_pid, "Again")
	check_eq(label_copy.text, "Again", "new value replaces the direct edit")
	check(not label_copy.overrides.has("text"), "direct edit dropped")

	# Defaults flow to instances that did not pick a value.
	var other := s.document.get_node_by_id(s.create_instance(comp.id, Vector2(500, 20)))
	s.edit_component_property(comp.id, text_pid, {"default": "Go", "name": "Caption"})
	check_eq(label.text, "Go", "new default given to the bound layer")
	check_eq(_copy_named(s, other, "Label").text, "Go", "instance without a value follows the default")
	check_eq(label_copy.text, "Again", "instance with a value keeps it")
	check_eq(comp.component_props[1]["name"], "Caption", "renamed")

	s.remove_component_property(comp.id, show)
	check(bg.prop_refs.is_empty(), "removing a property unbinds its layers")
	check_eq(comp.component_props.size(), 1, "one property left")
	s.undo_redo.undo()
	check_eq(bg.prop_refs, {"visible": show}, "remove undone")
	s.bind_component_property(bg.id, "visible", "")
	check(bg.prop_refs.is_empty(), "unbound")


func _test_instance_swap_property() -> void:
	var s: AppState = t._state()
	var icon_a := _component(s, "Icon A", Vector2(0, 200), Color.RED, "A")
	var icon_b := _component(s, "Icon B", Vector2(200, 200), Color.GREEN, "B")
	var card := _component(s, "Card", Vector2.ZERO, Color.WHITE)
	var nested := s.document.get_node_by_id(s.create_instance(icon_a[0].id, Vector2(60, 20), card[0].id))
	check_eq(nested.parent_id, card[0].id, "icon instance inside the card")
	check(AppState.bindable_keys(nested).has("component_id"), "nested instance can bind a swap property")
	var pid := s.create_bound_property(nested.id, "component_id")
	check_eq(card[0].component_props[0]["type"], DesignNode.PROP_INSTANCE_SWAP, "instance swap property")
	check_eq(card[0].component_props[0]["default"], icon_a[0].id, "default is the current component")

	var inst := s.document.get_node_by_id(s.create_instance(card[0].id, Vector2(500, 20)))
	var nested_copy: DesignNode = null
	for each in s.document.get_descendant_ids(inst.id):
		if s.document.get_node_by_id(each).is_instance():
			nested_copy = s.document.get_node_by_id(each)
	check(nested_copy != null and nested_copy.component_id == icon_a[0].id, "copy of the nested instance")
	s.set_instance_property(inst.id, pid, icon_b[0].id)
	check_eq(nested_copy.component_id, icon_b[0].id, "swap property swaps the nested instance")
	check_eq(_copy_named(s, nested_copy, "Background").fill, Color.GREEN, "its layers come from the new component")
	check_eq(_copy_named(s, nested_copy, "Label").text, "B", "text from the new component")
	check_eq(s.get_instance_prop_value(inst, card[0].component_props[0]), icon_b[0].id, "value read back")
	# The swapped layers follow their new main.
	s.set_props([icon_b[1].id], {"fill": Color.PURPLE.to_html(true)}, "Fill")
	check_eq(_copy_named(s, nested_copy, "Background").fill, Color.PURPLE, "swapped instance follows its main")
	# Edits to the card still reach the instance.
	s.set_props([card[1].id], {"fill": Color.BLACK.to_html(true)}, "Fill")
	var card_bg: DesignNode = null
	for each in s.document.get_children(inst.id):
		if each.name == "Background":
			card_bg = each
	check_eq(card_bg.fill, Color.BLACK, "outer instance still follows")
	check_eq(nested_copy.component_id, icon_b[0].id, "swap kept through outer syncs")
	var count := s.document.get_descendant_ids(nested_copy.id).size()
	check_eq(count, 2, "no leftover layers")
	s.undo_redo.undo() # card fill
	s.undo_redo.undo() # icon B fill
	s.undo_redo.undo() # swap
	check_eq(nested_copy.component_id, icon_a[0].id, "swap undone")
	check_eq(_copy_named(s, nested_copy, "Label").text, "A", "layers back from the first icon")
	check_eq(s.document.get_descendant_ids(nested_copy.id).size(), 2, "no leftover layers after undo")


func _test_swap_instance() -> void:
	var s: AppState = t._state()
	var a := _component(s, "A", Vector2.ZERO, Color.RED, "Alpha")
	var b := _component(s, "B", Vector2(0, 100), Color.GREEN, "Beta")
	var inst := s.document.get_node_by_id(s.create_instance(a[0].id, Vector2(300, 20)))
	s.set_props([_copy_named(s, inst, "Background").id], {"fill": Color.ORANGE.to_html(true)}, "Fill")
	check(s.can_swap_instance(inst, b[0].id), "can swap")
	check(not s.can_swap_instance(inst, inst.id), "cannot swap for a non-component")
	s.swap_instance(inst.id, b[0].id)
	check_eq(inst.component_id, b[0].id, "swapped")
	check_eq(inst.name, "B", "takes the new component's name")
	check_eq(_copy_named(s, inst, "Label").text, "Beta", "text from the new component")
	check_eq(_copy_named(s, inst, "Background").fill, Color.ORANGE, "override on a matching layer kept")
	check_eq(s.document.get_descendant_ids(inst.id).size(), 2, "two layers inside")
	s.undo_redo.undo()
	check_eq(inst.component_id, a[0].id, "swap undone")
	check_eq(_copy_named(s, inst, "Label").text, "Alpha", "layers back")
	# A component cannot be swapped into itself.
	var nested := s.document.get_node_by_id(s.create_instance(b[0].id, Vector2(50, 20), a[0].id))
	check(not s.can_swap_instance(nested, a[0].id), "no swapping an instance for the component it is in")


func _test_nested_variant_switch() -> void:
	var r := _button_set()
	var s: AppState = r[0]
	var set_node: DesignNode = r[1]
	var toolbar := _component(s, "Toolbar", Vector2(400, 0), Color.WHITE)
	var nested := s.document.get_node_by_id(s.create_instance(set_node.id, Vector2(460, 20), toolbar[0].id))
	var inst := s.document.get_node_by_id(s.create_instance(toolbar[0].id, Vector2(800, 20)))
	var copy: DesignNode = null
	for each in s.document.get_descendant_ids(inst.id):
		if s.document.get_node_by_id(each).is_instance():
			copy = s.document.get_node_by_id(each)
	check(copy != null and copy.component_id == r[2].id, "nested variant copy")
	check(s.get_instance_set(copy) == set_node, "nested instance knows its set")
	s.set_instance_variant(copy.id, "Property 1", "Secondary")
	check_eq(copy.component_id, r[3].id, "nested instance switched variant")
	check(copy.overrides.has("component_id"), "kept as a change on the instance")
	var bg := _copy_named(s, copy, "Background")
	check_eq(bg.fill, Color.GREEN, "nested layers from the new variant")
	check_eq(nested.component_id, r[2].id, "main component's own instance untouched")
	s.set_selection([inst.id])
	s.reset_selected_overrides()
	check_eq(copy.component_id, r[2].id, "reset brings the variant back")
	check_eq(_copy_named(s, copy, "Background").fill, Color.BLUE, "and its layers")
	check_eq(s.document.get_descendant_ids(copy.id).size(), 2, "no leftover layers")


func _test_copies_and_files() -> void:
	var r := _button_set()
	var s: AppState = r[0]
	var set_node: DesignNode = r[1]
	var label: DesignNode = null
	for each in s.document.get_descendant_ids(r[2].id):
		if s.document.get_node_by_id(each).name == "Label":
			label = s.document.get_node_by_id(each)
	var pid := s.create_bound_property(label.id, "text")
	check_eq(set_node.component_props.size(), 1, "a variant's properties live on the set")
	check(s.get_props_holder_of(r[2]) == set_node, "variant's holder is the set")
	var inst := s.document.get_node_by_id(s.create_instance(set_node.id, Vector2(300, 0)))
	s.set_instance_property(inst.id, pid, "Saved")
	s.set_instance_variant(inst.id, "Property 1", "Secondary")
	# Copying the set copies its variants as main components.
	s.set_selection([set_node.id])
	s.duplicate_selected()
	var set_copy := s.document.get_node_by_id(s.selection[0])
	check(set_copy.is_component_set(), "copy of a set is a set")
	check_eq(s.document.get_variants(set_copy).size(), 2, "with its variants as main components")
	check_eq(set_copy.component_props.size(), 1, "and its properties")

	var path := "user://variants_test.gdesign"
	check_eq(s.document.save_to_file(path), OK, "saved")
	var doc := DesignDocument.new()
	check_eq(doc.load_from_file(path), OK, "loaded")
	check(doc.get_node_anywhere(set_node.id).is_component_set(), "set role saved")
	check_eq(doc.get_node_anywhere(set_node.id).component_props.size(), 1, "properties saved")
	check_eq(doc.get_node_anywhere(label.id).prop_refs, {"text": pid}, "bindings saved")
	check_eq(doc.get_node_anywhere(inst.id).prop_values, {pid: "Saved"}, "instance values saved")
	check_eq(doc.get_node_anywhere(inst.id).component_id, r[3].id, "variant saved")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var state: AppState = main.state
	var a := _component(state, "Button/Primary", Vector2(0, 0), Color.BLUE)
	var b := _component(state, "Button/Secondary", Vector2(0, 100), Color.GREEN)
	var other := _component(state, "Badge", Vector2(400, 0), Color.RED)
	state.set_selection([a[0].id, b[0].id])
	main.active().run_command("combine_as_variants")
	var set_node := state.document.get_node_by_id(state.selection[0])
	check(set_node != null and set_node.is_component_set(), "Combine as variants command")
	await t.process_frame
	await t.process_frame
	var props: ComponentPropsSection = main.properties.component_props_section
	check_eq(main.properties._title.text, "Component set", "design panel title for a set")
	check_eq(main.properties.component_section.get_kind(), "component_set", "component section shows the set")
	check_eq(props.get_mode(), "holder", "properties section lists the set's properties")
	check(props.visible, "properties section shown")
	main.canvas.queue_redraw()
	await t.process_frame

	# Add variant from the command.
	main.active().run_command("add_variant")
	check_eq(state.document.get_variants(set_node).size(), 3, "Add variant command")
	await t.process_frame

	# A variant shows its values; a layer inside offers to apply properties.
	state.set_selection([a[0].id])
	await t.process_frame
	await t.process_frame
	check_eq(props.get_mode(), "holder", "variant shows properties")
	state.set_selection([a[2].id])
	await t.process_frame
	await t.process_frame
	check_eq(props.get_mode(), "binding", "layer in a variant offers properties")

	# The Assets tab lists the set once.
	main.active().run_command("assets")
	await t.process_frame
	var assets: AssetsPanel = main.active().assets
	assets.rebuild()
	var listed := assets.get_listed_ids()
	check(listed.has(set_node.id), "Assets lists the set")
	check(not listed.has(a[0].id) and not listed.has(b[0].id), "variants are not listed on their own")
	check(listed.has(other[0].id), "standalone component still listed")
	var canvas: CanvasView = main.canvas
	canvas._drop_data(canvas.world_to_screen(Vector2(600, 300)), {"type": "design_component", "id": set_node.id})
	var inst := state.document.get_node_by_id(state.selection[0])
	check(inst.is_instance() and inst.component_id == a[0].id, "dropping a set places its default variant")
	await t.process_frame
	await t.process_frame
	check_eq(props.get_mode(), "instance", "instance shows its properties")
	check_eq(main.properties.component_section._name_button.text, "Button", "instance header shows the set name")
	main.properties.component_section.open_swap_menu()
	var menu: PopupMenu = main.properties.component_section.get_swap_menu()
	check_eq(menu.item_count, 2, "swap menu lists the set and the badge")
	for i in menu.item_count:
		if menu.get_item_text(i) == "Badge":
			menu.index_pressed.emit(i)
	menu.hide()
	check_eq(inst.component_id, other[0].id, "swap menu swaps the instance")
	await t.process_frame
	main.queue_free()
	await t.process_frame
