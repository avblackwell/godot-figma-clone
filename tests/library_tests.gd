extends RefCounted
## Tests for styles and variables. Run from run_tests.gd, which passes itself
## in for check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func run_unit() -> void:
	t._test("styles: create, apply, edit, detach", _test_styles)
	t._test("text and effect styles", _test_text_effect_styles)
	t._test("variables: collections, modes, aliases", _test_variable_model)
	t._test("variables bound to layers", _test_bindings)
	t._test("variable modes on frames and pages", _test_modes)
	t._test("styles and variables in files", _test_library_files)
	t._test("styles and variables in components", _test_library_components)


func _rect(s: AppState, color := Color.RED) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_RECT)
	n.position = Vector2(0, 0)
	n.size = Vector2(100, 50)
	n.fill = color
	s.add_new_nodes([n], "Add")
	return s.document.get_node_by_id(n.id)


func _test_styles() -> void:
	var s: AppState = t._state()
	var a := _rect(s, Color.RED)
	var b := _rect(s, Color.BLUE)
	s.set_selection([a.id])
	var sid := s.create_style("fill_style_id", "Brand/Red")
	check(sid != "", "create_style returns an id")
	check_eq(s.document.library.styles.size(), 1, "the style is in the library")
	check_eq(a.fill_style_id, sid, "the layer it came from uses the new style")
	check_eq(s.document.library.get_style(sid)["value"][0]["color"], "ff0000", "the style takes the layer's fill")
	check_eq(s.next_style_name(DesignLibrary.KIND_PAINT), "Color 1", "new styles get numbered names")

	# Apply to another layer.
	s.set_selection([b.id])
	s.apply_style(sid, "fill_style_id")
	check_eq(b.fill_style_id, sid, "apply_style links the layer")
	check_eq(b.fill, Color.RED, "apply_style sets the style's fill")

	# Edit once, every use updates.
	s.update_style(sid, {"value": [Paint.solid(Color.GREEN)]})
	check_eq(a.fill, Color.GREEN, "editing the style updates the first layer")
	check_eq(b.fill, Color.GREEN, "editing the style updates the second layer")
	s.undo_redo.undo()
	check_eq(a.fill, Color.RED, "undoing the style edit restores the layers")
	s.undo_redo.redo()
	check_eq(b.fill, Color.GREEN, "redo applies the edit again")

	# Rename and describe.
	s.update_style(sid, {"name": "Brand/Primary", "description": "Main colour"}, "Rename style")
	check_eq(s.document.library.get_style(sid)["name"], "Brand/Primary", "styles can be renamed")
	check_eq(DesignLibrary.group_name("Brand/Primary"), "Brand", "group name")
	check_eq(DesignLibrary.leaf_name("Brand/Primary"), "Primary", "leaf name")

	# Changing the fill by hand detaches the style.
	s.set_selection([b.id])
	s.edit_paints("fills", func(stack):
		stack[0]["color"] = "0000ff"
		return stack, "Change fill")
	check_eq(b.fill_style_id, "", "a hand edit of the fill detaches the style")
	check_eq(a.fill_style_id, sid, "other layers keep the style")
	s.undo_redo.undo()
	check_eq(b.fill_style_id, sid, "undo re-attaches the style")

	# Detach keeps the values.
	s.detach_style("fill_style_id")
	check_eq(b.fill_style_id, "", "detach clears the link")
	check_eq(b.fill, Color.GREEN, "detach keeps the colour")
	s.update_style(sid, {"value": [Paint.solid(Color.YELLOW)]})
	check_eq(b.fill, Color.GREEN, "detached layers no longer follow the style")
	check_eq(a.fill, Color.YELLOW, "linked layers still do")

	# Stroke styles.
	s.set_selection([a.id])
	s.apply_style(sid, "stroke_style_id")
	check_eq(a.stroke_style_id, sid, "paint styles apply to strokes too")
	check_eq(a.stroke, Color.YELLOW, "the stroke takes the style's colour")

	# Duplicate, users, delete.
	var copy := s.duplicate_style(sid)
	check_eq(s.document.library.get_style(copy)["name"], "Brand/Primary copy", "duplicated styles are named as copies")
	check_eq(s.get_style_users(sid).size(), 1, "users of a style are found")
	s.delete_style(sid)
	check(not s.document.library.has_style(sid), "styles can be deleted")
	check_eq(a.fill, Color.YELLOW, "layers keep the values of a deleted style")
	s.undo_redo.undo()
	check(s.document.library.has_style(sid), "undo brings a deleted style back")

	# A style made with nothing selected.
	s.set_selection([])
	var lone := s.create_style("effect_style_id")
	check_eq(s.document.library.get_style(lone)["value"].size(), 1, "an effect style made from nothing has a drop shadow")


func _test_text_effect_styles() -> void:
	var s: AppState = t._state()
	var text := DesignNode.create(DesignNode.TYPE_TEXT)
	text.apply_dict({"text": "Hello", "font_size": 24.0, "font_weight": 700})
	s.add_new_nodes([text], "Add")
	text = s.document.get_node_by_id(text.id)
	s.set_selection([text.id])
	var tid := s.create_style("text_style_id", "Heading")
	var value: Dictionary = s.document.library.get_style(tid)["value"]
	check_eq(value["font_size"], 24.0, "text styles keep the font size")
	check_eq(value["font_weight"], 700, "text styles keep the weight")
	check(not value.has("text"), "text styles do not keep the content")

	var other := DesignNode.create(DesignNode.TYPE_TEXT)
	other.apply_dict({"text": "World", "font_size": 12.0})
	s.add_new_nodes([other], "Add")
	other = s.document.get_node_by_id(other.id)
	# A styled range in the other layer.
	s.document.set_node_props(other.id, {"styles": [{"n": 2, "font_size": 40.0}, {"n": 3}]})
	s.set_selection([other.id])
	s.apply_style(tid, "text_style_id")
	check_eq(other.font_size, 24.0, "applying a text style sets the size")
	check_eq(other.text_style_values("font_size"), [24.0], "styled ranges lose the keys the style sets")
	var w := other.size.x
	s.update_style(tid, {"value": value.merged({"font_size": 48.0}, true)})
	check_eq(other.font_size, 48.0, "editing a text style updates its layers")
	check(other.size.x > w, "auto width text grows with the style")
	s.set_props([other.id], {"letter_spacing": 5.0}, "Change spacing")
	check_eq(other.text_style_id, "", "changing a style property detaches the text style")
	check_eq(text.text_style_id, tid, "other layers keep it")
	s.undo_redo.undo()
	s.set_props([other.id], {"text_align": DesignNode.ALIGN_CENTER}, "Align")
	check_eq(other.text_style_id, tid, "alignment is not part of a text style")

	# Effect styles.
	var r := _rect(s)
	s.set_selection([r.id])
	s.set_props([r.id], {"effects": [DesignEffect.create()]}, "Add effect")
	var eid := s.create_style("effect_style_id", "Shadow")
	var r2 := _rect(s)
	s.set_selection([r2.id])
	s.apply_style(eid, "effect_style_id")
	check_eq(r2.effects.size(), 1, "effect styles add their effects")
	var big := DesignEffect.create()
	big["blur"] = 30.0
	s.update_style(eid, {"value": [big]})
	check_eq(float(r.effects[0]["blur"]), 30.0, "editing an effect style updates every layer")
	check_eq(float(r2.effects[0]["blur"]), 30.0, "editing an effect style updates every layer (2)")


func _library_with_colors(s: AppState) -> Dictionary:
	var cid := s.create_collection("Theme")
	var light := s.document.library.default_mode(cid)
	s.rename_mode(cid, light, "Light")
	var dark := s.add_mode(cid, "Dark")
	var bg := s.create_variable(cid, DesignLibrary.TYPE_COLOR, "bg", Color.WHITE)
	s.set_variable_value(bg, dark, Color.BLACK)
	return {"collection": cid, "light": light, "dark": dark, "bg": bg}


func _test_variable_model() -> void:
	var s: AppState = t._state()
	var lib := _library_with_colors(s)
	var L: DesignLibrary = s.document.library
	check_eq(L.collections.size(), 1, "collection created")
	check_eq(L.get_collection(lib["collection"])["modes"].size(), 2, "two modes")
	check_eq(L.mode_name(lib["collection"], lib["light"]), "Light", "modes can be renamed")
	check_eq(L.resolve(lib["bg"], func(_c): return ""), "ffffffff", "the default mode's value")
	check_eq(L.resolve(lib["bg"], func(_c): return lib["dark"]), "000000ff", "another mode's value")

	# New modes start with the first mode's values.
	var dim := s.add_mode(lib["collection"], "Dim")
	check_eq(L.raw_value(lib["bg"], dim), "ffffffff", "a new mode copies the default values")
	s.delete_mode(lib["collection"], dim)
	check(not L.has_mode(lib["collection"], dim), "modes can be deleted")
	check(not L.get_variable(lib["bg"])["values"].has(dim), "deleting a mode drops its values")

	# Aliases.
	var surface := s.create_variable(lib["collection"], DesignLibrary.TYPE_COLOR, "surface")
	s.set_variable_value(surface, lib["light"], {"alias": lib["bg"]})
	check_eq(L.resolve(surface, func(_c): return ""), "ffffffff", "an alias resolves to its target")
	s.set_variable_value(lib["bg"], lib["light"], {"alias": surface})
	check_eq(L.raw_value(lib["bg"], lib["light"]), "ffffffff", "aliases that would loop are refused")
	var num := s.create_variable(lib["collection"], DesignLibrary.TYPE_NUMBER, "gap", 8)
	s.set_variable_value(surface, lib["dark"], {"alias": num})
	check_eq(L.raw_value(surface, lib["dark"]), "ffffffff", "aliases to another type are refused")

	# Names, duplicates, deletes and undo.
	check_eq(L.get_variable(num)["name"], "gap", "variable name")
	s.update_variable(num, {"name": "spacing/gap"}, "Rename variable")
	check_eq(L.get_variable(num)["name"], "spacing/gap", "variables can be renamed")
	var copy := s.duplicate_variable(num)
	check_eq(L.get_variable(copy)["name"], "spacing/gap copy", "variables can be duplicated")
	s.delete_variable(copy)
	check(not L.has_variable(copy), "variables can be deleted")
	s.undo_redo.undo()
	check(L.has_variable(copy), "undo brings a deleted variable back")
	s.make_default_mode(lib["collection"], lib["dark"])
	check_eq(L.default_mode(lib["collection"]), lib["dark"], "any mode can become the default")
	s.delete_collection(lib["collection"])
	check(L.collections.is_empty() and L.variables.is_empty(), "deleting a collection deletes its variables")
	s.undo_redo.undo()
	check_eq(L.variables.size(), 4, "undo brings them back")
	check_eq(DesignLibrary.clean_value(DesignLibrary.TYPE_NUMBER, "12.5"), 12.5, "numbers are parsed")
	check_eq(DesignLibrary.clean_value(DesignLibrary.TYPE_BOOLEAN, "true"), true, "booleans are parsed")


func _test_bindings() -> void:
	var s: AppState = t._state()
	var lib := _library_with_colors(s)
	var r := _rect(s)
	s.set_selection([r.id])
	s.bind_paint_variable("fills", 0, lib["bg"])
	check_eq(r.fills[0].get("variable"), lib["bg"], "the paint is bound")
	check_eq(r.fill, Color.WHITE, "the bound paint shows the variable's colour")
	s.set_variable_value(lib["bg"], lib["light"], Color.ORANGE)
	check_eq(r.fill, Color.ORANGE, "changing the variable updates the layer")
	s.undo_redo.undo()
	check_eq(r.fill, Color.WHITE, "undo puts the old colour back")

	# Numbers.
	var cid: String = lib["collection"]
	var radius := s.create_variable(cid, DesignLibrary.TYPE_NUMBER, "radius", 12)
	var width := s.create_variable(cid, DesignLibrary.TYPE_NUMBER, "width", 240)
	var op := s.create_variable(cid, DesignLibrary.TYPE_NUMBER, "opacity", 50)
	s.bind_variable("corner_radius", radius)
	s.bind_variable("width", width)
	s.bind_variable("opacity", op)
	check_eq(r.corner_radius, 12.0, "corner radius follows its variable")
	check_eq(r.size.x, 240.0, "width follows its variable")
	check_eq(r.opacity, 0.5, "opacity variables are percentages")
	s.bind_variable("width", lib["bg"])
	check_eq(r.bound_variables["width"], width, "a colour cannot be bound to a width")
	s.set_variable_value(radius, lib["dark"], 4)
	s.set_variable_value(radius, lib["light"], 20)
	check_eq(r.corner_radius, 20.0, "number variables update the layer")

	# Typing a value detaches.
	s.set_props([r.id], {"corner_radius": 3.0}, "Change radius")
	check(not r.bound_variables.has("corner_radius"), "typing a value detaches the variable")
	check_eq(r.corner_radius, 3.0, "and keeps the typed value")
	check(r.bound_variables.has("width"), "other bindings stay")
	s.unbind_variable("width")
	check(not r.bound_variables.has("width"), "unbind removes the binding")
	check_eq(r.size.x, 240.0, "unbind keeps the value")
	s.set_variable_value(width, lib["light"], 50)
	check_eq(r.size.x, 240.0, "unbound layers no longer follow")

	# A paint colour edit detaches the paint variable.
	s.edit_paints("fills", func(stack):
		stack[0]["color"] = "123456"
		return stack, "Change fill")
	check(not r.fills[0].has("variable"), "editing a bound colour detaches it")
	s.undo_redo.undo()
	check_eq(r.fills[0].get("variable"), lib["bg"], "undo re-binds it")
	s.bind_paint_variable("fills", 0, "")
	check(not r.fills[0].has("variable"), "a paint variable can be detached")

	# Strings and booleans.
	var text := DesignNode.create(DesignNode.TYPE_TEXT)
	text.apply_dict({"text": "Hi"})
	s.add_new_nodes([text], "Add")
	text = s.document.get_node_by_id(text.id)
	var label := s.create_variable(cid, DesignLibrary.TYPE_STRING, "label", "Sign in")
	var shown := s.create_variable(cid, DesignLibrary.TYPE_BOOLEAN, "shown", true)
	s.set_selection([text.id])
	s.bind_variable("text", label)
	s.bind_variable("visible", shown)
	check_eq(text.text, "Sign in", "text follows a string variable")
	s.set_variable_value(label, lib["dark"], "Log in")
	s.set_variable_value(shown, lib["dark"], false)
	check_eq(text.text, "Sign in", "the default mode is used")

	# Gap and padding of auto layout frames.
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.size = Vector2(200, 100)
	frame.layout_mode = DesignNode.LAYOUT_HORIZONTAL
	s.add_new_nodes([frame], "Add")
	var gap := s.create_variable(cid, DesignLibrary.TYPE_NUMBER, "gap", 16)
	s.set_selection([frame.id])
	s.bind_variable("layout_gap", gap)
	s.bind_variable("padding_left", gap)
	frame = s.document.get_node_by_id(frame.id)
	check_eq(frame.layout_gap, 16.0, "gap follows a variable")
	check_eq(frame.padding_left, 16.0, "padding follows a variable")


func _test_modes() -> void:
	var s: AppState = t._state()
	var lib := _library_with_colors(s)
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.size = Vector2(300, 300)
	var r := DesignNode.create(DesignNode.TYPE_RECT)
	r.position = Vector2(10, 10)
	r.parent_id = frame.id
	s.add_new_nodes([frame, r], "Add")
	frame = s.document.get_node_by_id(frame.id)
	r = s.document.get_node_by_id(r.id)
	s.set_selection([r.id])
	s.bind_paint_variable("fills", 0, lib["bg"])
	check_eq(r.fill, Color.WHITE, "default mode")

	# Frame mode.
	s.set_selection([frame.id])
	s.set_variable_mode(lib["collection"], lib["dark"])
	check_eq(frame.variable_modes.get(lib["collection"]), lib["dark"], "the frame's mode is set")
	check_eq(r.fill, Color.BLACK, "children use the frame's mode")
	s.undo_redo.undo()
	check_eq(r.fill, Color.WHITE, "undo restores the mode")
	s.undo_redo.redo()
	check_eq(r.fill, Color.BLACK, "redo applies it again")

	# Moving a layer out of the frame changes its mode.
	s.move_layers([r.id], "", "", true)
	check_eq(r.parent_id, "", "moved to the page")
	check_eq(r.fill, Color.WHITE, "outside the frame the default mode applies")
	s.undo_redo.undo()
	check_eq(r.fill, Color.BLACK, "back inside it is dark again")

	# Page mode, and Auto on the frame.
	s.set_selection([frame.id])
	s.set_variable_mode(lib["collection"], "")
	check_eq(r.fill, Color.WHITE, "Auto inherits again")
	s.set_page_variable_mode(lib["collection"], lib["dark"])
	check_eq(s.document.current_page.variable_modes.get(lib["collection"]), lib["dark"], "the page mode is set")
	check_eq(r.fill, Color.BLACK, "layers inherit the page's mode")
	s.undo_redo.undo()
	check_eq(r.fill, Color.WHITE, "undo restores the page mode")

	# Deleting a mode in use falls back to the default.
	s.set_variable_mode(lib["collection"], lib["dark"])
	s.delete_mode(lib["collection"], lib["dark"])
	check_eq(r.fill, Color.WHITE, "a deleted mode falls back to the default")
	s.undo_redo.undo()
	check_eq(r.fill, Color.BLACK, "and comes back with undo")


func _test_library_files() -> void:
	var s: AppState = t._state()
	var lib := _library_with_colors(s)
	var r := _rect(s)
	s.set_selection([r.id])
	var sid := s.create_style("fill_style_id", "Card")
	var r2 := _rect(s)
	s.set_selection([r2.id])
	s.bind_paint_variable("fills", 0, lib["bg"])
	s.set_page_variable_mode(lib["collection"], lib["dark"])
	var data := s.document.to_dict()
	var copy := DesignDocument.new()
	check_eq(copy.load_dict(JSON.parse_string(JSON.stringify(data))), OK, "a document with a library loads")
	check_eq(copy.library.styles.size(), 1, "styles are saved")
	check_eq(copy.library.variables.size(), 1, "variables are saved")
	check_eq(copy.library.get_collection(lib["collection"])["modes"].size(), 2, "modes are saved")
	check_eq(copy.get_node_by_id(r.id).fill_style_id, sid, "style links are saved")
	check_eq(copy.get_node_by_id(r2.id).fill, Color.BLACK, "bound values resolve after loading")
	check_eq(copy.current_page.variable_modes.get(lib["collection"]), lib["dark"], "page modes are saved")

	# Older files have no library.
	data.erase("library")
	var old := DesignDocument.new()
	check_eq(old.load_dict(data), OK, "files without a library load")
	check(old.library.is_empty(), "and get an empty library")
	# Bad entries are dropped.
	var bad := DesignLibrary.new()
	bad.load_dict({"styles": [{"id": "x", "kind": "nope"}, 3], "variables": [{"id": "v", "type": "color", "collection": "missing"}]})
	check(bad.is_empty(), "unreadable styles and orphan variables are dropped")


func _test_library_components() -> void:
	var s: AppState = t._state()
	var lib := _library_with_colors(s)
	var r := _rect(s)
	s.set_selection([r.id])
	s.bind_paint_variable("fills", 0, lib["bg"])
	s.create_component()
	var comp := s.document.get_node_by_id(s.selection[0])
	var inst_id := s.create_instance(comp.id, Vector2(400, 0))
	var inst := s.document.get_node_by_id(inst_id)
	var copy: DesignNode
	for id in s.document.get_descendant_ids(inst_id):
		copy = s.document.get_node_by_id(id)
	check_eq(copy.fill, Color.WHITE, "the instance copy starts in the default mode")
	s.set_selection([inst_id])
	s.set_variable_mode(lib["collection"], lib["dark"])
	check_eq(copy.fill, Color.BLACK, "an instance can switch modes")
	check(not copy.overrides.has("fills"), "a mode switch is not a fill override")
	s.set_variable_value(lib["bg"], lib["dark"], Color.NAVY_BLUE)
	check_eq(copy.fill, Color.NAVY_BLUE, "the instance follows the variable")
	# A change to the main component still reaches the instance.
	s.document.set_node_props(r.id, {"corner_radius": 9.0})
	check_eq(copy.corner_radius, 9.0, "main component changes still sync")
	check_eq(copy.fill, Color.NAVY_BLUE, "and the instance keeps its mode")
	check(inst.variable_modes.has(lib["collection"]), "the instance keeps its mode setting")
