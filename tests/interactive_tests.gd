extends RefCounted
## Tests for interactive components (Change to) and variable actions in
## prototypes: several actions per interaction, Set variable, Set variable
## mode, Conditionals and expressions, played by PrototypePlayer and in
## Present mode. Run from run_tests.gd, which passes itself in for check().

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _frame(x: float, y: float, w: float, h: float, frame_name: String) -> DesignNode:
	var f := DesignNode.create(DesignNode.TYPE_FRAME)
	f.position = Vector2(x, y)
	f.size = Vector2(w, h)
	f.name = frame_name
	return f


func _rect(x: float, y: float, w: float, h: float, rect_name: String, color := Color.GRAY, parent := "") -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_RECT)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.name = rect_name
	n.fill = color
	n.parent_id = parent
	return n


func _text(x: float, y: float, value: String, parent := "") -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_TEXT)
	n.position = Vector2(x, y)
	n.apply_dict({"text": value, "auto_name": false})
	n.name = "Label"
	n.parent_id = parent
	return n


## A variant at `at` named `variant_name` with a "Background" rect in
## `color` (and `width`) and a "Label" text layer.
func _variant(s: AppState, variant_name: String, at: Vector2, color: Color, width := 100.0) -> DesignNode:
	var bg := _rect(at.x, at.y, width, 40, "Background", color)
	var label := _text(at.x + 10, at.y + 10, "Click")
	s.add_new_nodes([bg, label], "Add")
	s.set_selection([bg.id, label.id])
	s.create_component()
	var comp := s.document.get_node_by_id(s.selection[0])
	s.document.set_node_props(comp.id, {"name": variant_name})
	return comp


func _set_interactions(s: AppState, id: String, list: Array) -> void:
	s.edit_interactions(func(_l): return list, "Set", false, [id])


## A button set (Default, Hover, On) with an instance on a screen, wired as
## an interactive component: hovering Default shows Hover, clicking Hover
## turns it On, clicking On turns it back to Default. Returns {state, set,
## default, hover, on, screen, inst}.
func _button() -> Dictionary:
	var s: AppState = t._state()
	var d := _variant(s, "Button/State=Default", Vector2(0, 0), Color.GRAY)
	var h := _variant(s, "Button/State=Hover", Vector2(0, 60), Color.BLUE)
	var o := _variant(s, "Button/State=On", Vector2(0, 120), Color.GREEN, 140.0)
	s.set_selection([d.id, h.id, o.id])
	s.combine_as_variants()
	var set_node := s.document.get_node_by_id(s.selection[0])
	for v in [[d, "State=Default"], [h, "State=Hover"], [o, "State=On"]]:
		s.document.set_node_props(v[0].id, {"name": v[1]})
	_set_interactions(s, d.id, [Prototype.create_change_to(h.id, Prototype.WHILE_HOVERING)])
	_set_interactions(s, h.id, [Prototype.create_change_to(o.id)])
	_set_interactions(s, o.id, [Prototype.create_change_to(d.id)])
	var screen := _frame(400, 0, 300, 200, "Screen")
	s.add_new_nodes([screen], "Add")
	var inst_id := s.create_instance(set_node.id, Vector2(500, 50), screen.id)
	return {"state": s, "set": set_node, "default": d, "hover": h, "on": o, "screen": screen,
		"inst": s.document.get_node_by_id(inst_id)}


func _player(s: AppState) -> PrototypePlayer:
	var doc := DesignDocument.new()
	PrototypePlayer.copy_page_into(doc, s.document)
	return PrototypePlayer.new(doc)


func _named(doc: DesignDocument, root: String, layer_name: String) -> DesignNode:
	for id in doc.get_descendant_ids(root):
		var n := doc.get_node_by_id(id)
		if n.name == layer_name:
			return n
	return null


func _center_vp(p: PrototypePlayer, id: String) -> Vector2:
	return p.viewport_rect(id).get_center()


func run() -> void:
	_test_model()
	_test_expressions()
	_test_change_to()
	_test_change_to_timers_and_reset()
	_test_variables()
	_test_conditionals()


func _test_model() -> void:
	var i := Prototype.normalize({"action": Prototype.CHANGE_TO, "destination": "v2", "transition": Prototype.PUSH,
		"more_actions": [{"action": Prototype.SET_VARIABLE, "variable": "x", "value": "{x} + 1"}, "junk"]})
	check_eq(i["action"], Prototype.CHANGE_TO, "Change to is an action")
	check_eq(i["transition"], Prototype.INSTANT, "Change to only takes variant transitions")
	check_eq(i["more_actions"].size(), 1, "further actions are kept, junk dropped")
	check_eq(i["more_actions"][0]["value"], "{x} + 1", "Set variable keeps its expression")
	check_eq(Prototype.actions_of(i).size(), 2, "two actions in order")
	check(not Prototype.first_action(i).has("trigger"), "the first action has no trigger")
	var deep := {"action": Prototype.CONDITIONAL}
	var cursor := deep
	for k in 8:
		var inner := {"action": Prototype.CONDITIONAL}
		cursor["if_actions"] = [inner]
		cursor = inner
	var n := Prototype.normalize(deep)
	var level := 0
	var walk: Dictionary = n
	while walk["action"] == Prototype.CONDITIONAL and not walk["if_actions"].is_empty():
		walk = walk["if_actions"][0]
		level += 1
	check(level <= Prototype.MAX_NESTING, "Conditionals nest only so deep")
	var cond := Prototype.normalize({"action": Prototype.CONDITIONAL, "condition": "{a}",
		"if_actions": [{"action": Prototype.NAVIGATE, "destination": "f1"}],
		"else_actions": [{"action": Prototype.OPEN_OVERLAY, "destination": "f2"}]})
	check_eq(Prototype.all_actions(cond).size(), 3, "all_actions walks into branches")
	var moved := Prototype.remap_destinations(cond, {"f1": "g1", "f2": "g2"})
	check_eq(moved["if_actions"][0]["destination"], "g1", "remapping reaches the if branch")
	check_eq(moved["else_actions"][0]["destination"], "g2", "and the else branch")
	var w := Prototype.with_actions(Prototype.create("a"), [{"action": Prototype.BACK}, {"action": Prototype.CLOSE_OVERLAY}])
	check_eq(w["action"], Prototype.BACK, "with_actions puts the first action in the interaction")
	check_eq(w["trigger"], Prototype.ON_CLICK, "and keeps the trigger")
	check_eq(w["more_actions"][0]["action"], Prototype.CLOSE_OVERLAY, "and the rest after it")
	check_eq(Prototype.summary(i, {"v2": "State=Hover"}), "On click → Change to: State=Hover  +1", "summary counts further actions")
	check_eq(Prototype.action_summary(Prototype.normalize_action({"action": Prototype.SET_VARIABLE, "variable": "x"}), {"x": "count"}), "Set count", "Set variable summary")
	check_eq(Prototype.action_summary(Prototype.normalize_action({"action": Prototype.CONDITIONAL, "condition": "{x} > 2"}), {"x": "count"}), "If {count} > 2", "Conditional summary shows names")
	var picked := ActionEditor.changed_action(Prototype.normalize_action({"action": Prototype.NAVIGATE, "destination": "f"}), {"action": Prototype.CHANGE_TO})
	check_eq(picked["transition"], Prototype.SMART_ANIMATE, "a new Change to smart animates")
	check_eq(picked["destination"], "", "and forgets the frame it pointed at")


func _test_expressions() -> void:
	var vars := {"n": 4.0, "on": true, "name": "Ada", "c": Color.RED}
	var look := func(k): return vars.get(k)
	var ev := func(text): return PrototypeExpression.evaluate(text, look)
	check_eq(ev.call("1 + 2 * 3"), 7.0, "multiplication binds tighter")
	check_eq(ev.call("(1 + 2) * 3"), 9.0, "parentheses")
	check_eq(ev.call("-{n} + 10"), 6.0, "unary minus and variables")
	check_eq(ev.call("{n} / 2"), 2.0, "division")
	check(ev.call("{n} / 0") == null, "dividing by zero fails")
	check_eq(ev.call("\"Hi \" + {name}"), "Hi Ada", "+ joins text")
	check_eq(ev.call("'n=' + {n}"), "n=4", "whole numbers join without decimals")
	check_eq(ev.call("{n} >= 4 and not {on}"), false, "and / not")
	check_eq(ev.call("{n} > 10 || {on}"), true, "|| is or")
	check_eq(ev.call("!{on}"), false, "! is not")
	check_eq(ev.call("{name} == \"Ada\""), true, "text equality")
	check_eq(ev.call("{name} != 'Bob'"), true, "single quotes")
	check_eq(ev.call("{c} == #ff0000"), true, "colour literals compare with colours")
	check_eq(ev.call("true"), true, "true literal")
	check_eq(ev.call(".5 + .5"), 1.0, "leading-dot numbers")
	check(ev.call("{missing} + 1") == null, "unknown variables fail")
	check(ev.call("{name} * 2") == null, "type errors fail")
	check(ev.call("1 +") == null, "syntax errors fail")
	check(ev.call("") == null, "empty fails")
	check(ev.call("(" .repeat(200) + "1" + ")".repeat(200)) == null, "deep nesting is refused")
	check_eq(PrototypeExpression.syntax_error("1 + 2"), "", "no syntax error")
	check(PrototypeExpression.syntax_error("1 + (2") != "", "unclosed parenthesis is an error")
	check(PrototypeExpression.syntax_error("hello") != "", "bare words are an error")
	check_eq(PrototypeExpression.to_display("{a} + \"{a}\"", {"a": "count"}), "{count} + \"{a}\"", "display names skip quoted text")
	check_eq(PrototypeExpression.from_display("{count} + 1", func(n): return "a" if n == "count" else ""), "{a} + 1", "names become ids")
	check_eq(PrototypeExpression.references("{a} + {b}"), ["a", "b"], "references")
	check(PrototypeExpression.truthy(1.0) and not PrototypeExpression.truthy(0.0), "numbers are truthy unless zero")
	check(not PrototypeExpression.truthy("false") and PrototypeExpression.truthy("x"), "text truthiness")


func _test_change_to() -> void:
	var b := _button()
	var s: AppState = b["state"]
	var inst: DesignNode = b["inst"]
	var label := _named(s.document, inst.id, "Label")
	s.document.set_node_props(label.id, {"text": "Buy"})
	check(label.overrides.has("text"), "instance label overridden")
	check_eq(inst.interactions.size(), 1, "the instance carries its variant's interaction")
	check_eq(inst.interactions[0]["action"], Prototype.CHANGE_TO, "a Change to")

	var p := _player(s)
	var doc := p.document
	p.start(b["screen"].id)
	var changes := []
	p.variant_changed.connect(func(c): changes.append(c))
	var at := _center_vp(p, inst.id)
	var chain := p.chain_at(at)
	check(chain.has(inst.id), "the instance is under the pointer")
	p.hover(chain)
	var pinst := doc.get_node_by_id(inst.id)
	check_eq(pinst.component_id, b["hover"].id, "hovering switches to Hover")
	check_eq(changes.size(), 1, "the switch is announced")
	check_eq(changes[0]["interaction"]["transition"], Prototype.SMART_ANIMATE, "with its smart animate")
	check_eq(_named(doc, inst.id, "Label").text, "Buy", "the label override carries over")
	check_eq(_named(doc, inst.id, "Label").id, label.id, "layers with the same name are kept")
	check_eq(_named(doc, inst.id, "Background").fill, Color.BLUE, "Hover's background")
	check_eq(s.document.get_node_by_id(inst.id).component_id, b["default"].id, "the editor's instance is untouched")

	# Smart animate: from the old look to the new one.
	var plan := p.prepare_variant_smart(inst.id, changes[0]["before"], Prototype.SMART_ANIMATE)
	check(plan["pairs"].size() >= 3, "the instance and its layers pair up by name")
	p.apply_variant_smart(plan, 0.0)
	check_eq(_named(doc, inst.id, "Background").fill, Color.GRAY, "starts at the old colour")
	p.apply_variant_smart(plan, 0.5)
	var mid: Color = _named(doc, inst.id, "Background").fill
	check(mid.b > 0.4 and mid.b < 0.9, "half way between")
	p.apply_variant_smart(plan, 1.0)
	check_eq(_named(doc, inst.id, "Background").fill, Color.BLUE, "ends at the new colour")

	# Click Hover: On (wider). Then leaving keeps On (the hover is over but
	# the component has moved on).
	p.press(p.chain_at(at))
	p.release(p.chain_at(at))
	check_eq(pinst.component_id, b["on"].id, "clicking switches to On")
	check_eq(pinst.size.x, 140.0, "the instance takes On's size")
	p.hover([])
	check_eq(pinst.component_id, b["on"].id, "leaving keeps a clicked state")
	p.press(p.chain_at(at))
	p.release(p.chain_at(at))
	check_eq(pinst.component_id, b["default"].id, "clicking On goes back to Default")
	p.hover(p.chain_at(at))
	check_eq(pinst.component_id, b["hover"].id, "hover again")
	p.hover([])
	check_eq(pinst.component_id, b["default"].id, "leaving undoes While hovering")
	check_eq(changes[changes.size() - 1]["to"], b["default"].id, "the way back is announced too")

	# While pressing.
	_set_interactions(s, b["default"].id, [Prototype.create_change_to(b["on"].id, Prototype.WHILE_PRESSING)])
	p = _player(s)
	doc = p.document
	p.start(b["screen"].id)
	pinst = doc.get_node_by_id(inst.id)
	p.press(p.chain_at(at))
	check_eq(pinst.component_id, b["on"].id, "pressing switches")
	p.release(p.chain_at(at))
	check_eq(pinst.component_id, b["default"].id, "releasing switches back")

	# A Change to on a layer that is not in an instance of the set does nothing.
	var lone := doc.get_node_by_id(b["screen"].id)
	check(not p.change_to(lone.id, b["hover"].id), "Change to needs an instance of the set")
	check(not p.change_to(inst.id, "missing"), "and a variant that exists")

	# Variants kept on another page still switch.
	var page2 := s.add_page()
	s.switch_page(page2)
	var screen2 := _frame(0, 0, 300, 200, "Other")
	s.add_new_nodes([screen2], "Add")
	var inst2 := s.create_instance(b["set"].id, Vector2(100, 50), screen2.id)
	var p2 := _player(s)
	p2.start(screen2.id)
	check(p2.change_to(inst2, b["on"].id), "variants on another page")
	check_eq(p2.document.get_node_by_id(inst2).component_id, b["on"].id, "switch there too")
	check_eq(_named(p2.document, inst2, "Background").fill, Color.GREEN, "with the variant's layers")


func _test_change_to_timers_and_reset() -> void:
	var b := _button()
	var s: AppState = b["state"]
	var inst: DesignNode = b["inst"]
	# A carousel: each state moves on after a delay.
	var auto := func(dest: String) -> Dictionary:
		var i := Prototype.create_change_to(dest, Prototype.AFTER_DELAY)
		i["delay"] = 500.0
		return Prototype.normalize(i)
	_set_interactions(s, b["default"].id, [auto.call(b["hover"].id)])
	_set_interactions(s, b["hover"].id, [auto.call(b["on"].id)])
	_set_interactions(s, b["on"].id, [auto.call(b["default"].id)])
	var other := _frame(800, 0, 300, 200, "Other")
	s.add_new_nodes([other], "Add")
	var p := _player(s)
	p.start(b["screen"].id)
	var pinst := p.document.get_node_by_id(inst.id)
	p.tick(400)
	check_eq(pinst.component_id, b["default"].id, "not yet")
	p.tick(100)
	check_eq(pinst.component_id, b["hover"].id, "after the delay, the next state")
	p.tick(500)
	check_eq(pinst.component_id, b["on"].id, "and the next (each variant's own timer)")
	p.tick(500)
	check_eq(pinst.component_id, b["default"].id, "round again")
	p.tick(500)
	check_eq(pinst.component_id, b["hover"].id, "it keeps going")

	# Navigating away and back keeps the state; Reset component state does not.
	p.navigate(other.id, Prototype.normalize({"action": Prototype.NAVIGATE}))
	p.navigate(b["screen"].id, Prototype.normalize({"action": Prototype.NAVIGATE}))
	check_eq(pinst.component_id, b["hover"].id, "state kept across screens")
	p.navigate(other.id, Prototype.normalize({"action": Prototype.NAVIGATE}))
	p.navigate(b["screen"].id, Prototype.normalize({"action": Prototype.NAVIGATE, "reset_components": true}))
	pinst = p.document.get_node_by_id(inst.id)
	check_eq(pinst.component_id, b["default"].id, "Reset component state goes back to the first variant")
	p.tick(500)
	check_eq(pinst.component_id, b["hover"].id, "and its timer starts again")
	p.restart()
	pinst = p.document.get_node_by_id(inst.id)
	check_eq(pinst.component_id, b["default"].id, "restart resets components")


## A screen with a counter: a number variable, a text layer bound to a
## string variable, a rect whose visibility is bound to a boolean and a rect
## whose fill is bound to a colour with Light and Dark modes.
func _counter() -> Dictionary:
	var s: AppState = t._state()
	var coll := s.create_collection("Tokens")
	var light := s.document.library.default_mode(coll)
	var dark := s.add_mode(coll, "Dark")
	var count := s.create_variable(coll, DesignLibrary.TYPE_NUMBER, "count", 0.0)
	var open := s.create_variable(coll, DesignLibrary.TYPE_BOOLEAN, "open", false)
	var label := s.create_variable(coll, DesignLibrary.TYPE_STRING, "label", "Start")
	var tint := s.create_variable(coll, DesignLibrary.TYPE_COLOR, "tint", Color.WHITE)
	s.set_variable_value(tint, dark, Color.BLACK.to_html(true))
	var screen := _frame(0, 0, 300, 300, "Screen")
	var button := _rect(10, 10, 80, 40, "Button", Color.GRAY)
	var text := _text(10, 100, "x")
	var panel := _rect(10, 150, 80, 40, "Panel", Color.RED)
	var swatch := _rect(100, 150, 80, 40, "Swatch", Color.RED)
	s.add_new_nodes([screen], "Add")
	for n in [button, text, panel, swatch]:
		n.parent_id = screen.id
	s.add_new_nodes([button, text, panel, swatch], "Add")
	s.set_selection([text.id])
	s.bind_variable("text", label)
	s.set_selection([panel.id])
	s.bind_variable("visible", open)
	s.set_selection([swatch.id])
	s.bind_paint_variable("fills", 0, tint)
	s.clear_selection()
	return {"state": s, "coll": coll, "light": light, "dark": dark, "count": count, "open": open, "label": label,
		"tint": tint, "screen": screen, "button": button, "text": text, "panel": panel, "swatch": swatch}


func _click(p: PrototypePlayer, id: String) -> void:
	var at := _center_vp(p, id)
	p.press(p.chain_at(at))
	p.release(p.chain_at(at))


func _test_variables() -> void:
	var c := _counter()
	var s: AppState = c["state"]
	check_eq(s.document.get_node_by_id(c["panel"].id).visible, false, "panel starts hidden (bound to false)")
	check_eq(s.document.get_node_by_id(c["text"].id).text, "Start", "text bound to the string variable")
	_set_interactions(s, c["button"].id, [Prototype.normalize({"action": Prototype.SET_VARIABLE, "variable": c["count"], "value": "{%s} + 1" % c["count"],
		"more_actions": [
			{"action": Prototype.SET_VARIABLE, "variable": c["label"], "value": "\"Clicked \" + {%s}" % c["count"]},
			{"action": Prototype.SET_VARIABLE, "variable": c["open"], "value": "not {%s}" % c["open"]},
		]})])
	var p := _player(s)
	var vars := []
	p.variables_changed.connect(func(): vars.append(true))
	p.start(c["screen"].id)
	var doc := p.document
	_click(p, c["button"].id)
	check_eq(p.evaluate(c["button"].id, "{%s}" % c["count"]), 1.0, "Set variable adds one")
	check_eq(doc.get_node_by_id(c["text"].id).text, "Clicked 1", "actions run in order: the text sees the new count")
	check_eq(doc.get_node_by_id(c["panel"].id).visible, true, "toggling a boolean shows the bound layer")
	check(not vars.is_empty(), "variable changes are announced")
	_click(p, c["button"].id)
	check_eq(doc.get_node_by_id(c["text"].id).text, "Clicked 2", "and again")
	check_eq(doc.get_node_by_id(c["panel"].id).visible, false, "toggled back")
	check(p.hotspots().size() >= 1, "the hidden panel does not break hotspots")
	check_eq(s.document.library.get_variable(c["count"])["values"].values()[0], 0.0, "the file's variable is untouched")
	check_eq(s.document.get_node_by_id(c["text"].id).text, "Start", "and so are its layers")

	# Set variable mode switches the page (layers on Auto follow).
	check_eq(doc.get_node_by_id(c["swatch"].id).fill, Color.WHITE, "light swatch")
	check(p.set_variable_mode(c["coll"], c["dark"]), "switch to Dark")
	check_eq(doc.get_node_by_id(c["swatch"].id).fill, Color.BLACK, "the swatch follows the mode")
	check(not p.set_variable_mode(c["coll"], c["dark"]), "already Dark")
	check(not p.set_variable_mode(c["coll"], "nope"), "unknown modes are ignored")
	# A value set while Dark is showing changes only the Dark value.
	check(p.set_variable(c["swatch"].id, c["tint"], "#00ff00"), "set a colour")
	check_eq(doc.get_node_by_id(c["swatch"].id).fill, Color.GREEN, "the swatch turns green")
	p.set_variable_mode(c["coll"], c["light"])
	check_eq(doc.get_node_by_id(c["swatch"].id).fill, Color.WHITE, "Light's value is unchanged")
	# Values that do not fit the type are refused.
	check(not p.set_variable(c["button"].id, c["count"], "\"abc\""), "text into a number is refused")
	check(not p.set_variable(c["button"].id, c["count"], "\"4a\" + 1"), "joined text that is not a number is refused")
	check(p.set_variable(c["button"].id, c["label"], "40 + 2"), "numbers into text become text")
	check_eq(doc.get_node_by_id(c["text"].id).text, "42", "written as a whole number")
	# Navigating keeps values and modes; restart forgets them.
	var other := _frame(400, 0, 100, 100, "Other")
	s.add_new_nodes([other], "Add")
	p.restart()
	check_eq(p.evaluate(c["button"].id, "{%s}" % c["count"]), 0.0, "restart resets variables")
	check_eq(p.document.get_node_by_id(c["text"].id).text, "Start", "and the layers bound to them")


func _test_conditionals() -> void:
	var c := _counter()
	var s: AppState = c["state"]
	var other := _frame(400, 0, 100, 100, "Done")
	s.add_new_nodes([other], "Add")
	var cnt := "{%s}" % c["count"]
	# Each click counts up; on the third the prototype moves on, before that
	# the label says how many are left.
	_set_interactions(s, c["button"].id, [Prototype.normalize({"action": Prototype.SET_VARIABLE, "variable": c["count"], "value": cnt + " + 1",
		"more_actions": [{"action": Prototype.CONDITIONAL, "condition": cnt + " >= 3",
			"if_actions": [{"action": Prototype.NAVIGATE, "destination": other.id}],
			"else_actions": [{"action": Prototype.SET_VARIABLE, "variable": c["label"], "value": "(3 - " + cnt + ") + \" left\""}]}]})])
	var p := _player(s)
	p.start(c["screen"].id)
	_click(p, c["button"].id)
	check_eq(p.document.get_node_by_id(c["text"].id).text, "2 left", "else branch runs")
	check_eq(p.current, c["screen"].id, "still on the screen")
	_click(p, c["button"].id)
	check_eq(p.document.get_node_by_id(c["text"].id).text, "1 left", "else again")
	_click(p, c["button"].id)
	check_eq(p.current, other.id, "if branch navigates on the third click")
	# A broken condition runs neither branch's navigation.
	_set_interactions(s, c["button"].id, [Prototype.normalize({"action": Prototype.CONDITIONAL, "condition": "{nope} > 1",
		"if_actions": [{"action": Prototype.NAVIGATE, "destination": other.id}]})])
	p = _player(s)
	p.start(c["screen"].id)
	_click(p, c["button"].id)
	check_eq(p.current, c["screen"].id, "a condition that fails counts as false")
	# Conditional + Change to: a toggle that remembers its state in a variable.
	var b := _button()
	var bs: AppState = b["state"]
	var coll := bs.create_collection("State")
	var on := bs.create_variable(coll, DesignLibrary.TYPE_BOOLEAN, "isOn", false)
	_set_interactions(bs, b["default"].id, [Prototype.normalize({"action": Prototype.SET_VARIABLE, "variable": on, "value": "not {%s}" % on,
		"more_actions": [{"action": Prototype.CONDITIONAL, "condition": "{%s}" % on,
			"if_actions": [{"action": Prototype.CHANGE_TO, "destination": b["on"].id}]}]})])
	var bp := _player(bs)
	bp.start(b["screen"].id)
	_click(bp, b["inst"].id)
	check_eq(bp.document.get_node_by_id(b["inst"].id).component_id, b["on"].id, "a Conditional can change variants")


# --- UI ---------------------------------------------------------------------

func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = main.state
	var canvas: CanvasView = main.canvas
	var d := _variant(state, "Toggle/State=Off", Vector2(0, 0), Color.GRAY)
	var o := _variant(state, "Toggle/State=On", Vector2(0, 80), Color.GREEN)
	state.set_selection([d.id, o.id])
	state.combine_as_variants()
	var set_node := state.document.get_node_by_id(state.selection[0])
	var coll := state.create_collection("App")
	var taps := state.create_variable(coll, DesignLibrary.TYPE_NUMBER, "taps", 0.0)
	var screen := _frame(400, 0, 300, 200, "Screen")
	state.add_new_nodes([screen], "Add")
	var inst_id := state.create_instance(set_node.id, Vector2(500, 50), screen.id)
	canvas.zoom_to_fit()
	ws.set_right_tab("prototype")
	await t.process_frame

	# Drag a connection from Off onto On: an interactive component.
	state.set_selection([d.id])
	await t.process_frame
	var handle := canvas.prototype_overlay.handle_position(d)
	var onto := canvas.world_to_screen(o.get_bounds().get_center())
	t._mouse(canvas, handle, true)
	t._move(canvas, handle.lerp(onto, 0.5))
	t._move(canvas, onto)
	check_eq(canvas.prototype_overlay.drag_target, o.id, "dragging over a sibling variant targets it")
	t._mouse(canvas, onto, false)
	check_eq(d.interactions.size(), 1, "dropping on a variant connects it")
	check_eq(d.interactions[0]["action"], Prototype.CHANGE_TO, "as Change to")
	check_eq(d.interactions[0]["transition"], Prototype.SMART_ANIMATE, "smart animated")
	check(canvas.prototype_overlay.connections().any(func(cn): return cn["dest"] == o), "the connection is drawn")

	# The popover lists the set's variants and adds actions.
	var panel: PrototypePanel = ws.prototype
	await t.process_frame
	panel.open_interaction(0, panel._interaction_rows.get_child(0))
	var pop := panel.popover
	check(pop.visible, "popover opens")
	check_eq(pop._editors.size(), 1, "one action")
	var dest := pop._dest
	var dest_names := []
	for k in dest.item_count:
		dest_names.append(dest.get_item_text(k))
	check(dest_names.has(o.name) and dest_names.has(d.name), "Change to lists the variants (got %s)" % [dest_names])
	check_eq(pop._transition.item_count, Prototype.VARIANT_TRANSITIONS.size(), "variant transitions only")
	pop.add_action()
	await t.process_frame
	check_eq(pop._editors.size(), 2, "+ adds an action")
	check_eq(d.interactions[0]["more_actions"].size(), 1, "saved as a further action")
	var second: ActionEditor = pop._editors[1]
	PrototypePanel.select_meta(second._action, Prototype.SET_VARIABLE)
	second._action.item_selected.emit(second._action.selected)
	pop.refresh()
	second = pop._editors[1]
	check(second._variable_row.visible, "Set variable shows the variable menu")
	PrototypePanel.select_meta(second._variable, taps)
	second._variable.item_selected.emit(second._variable.selected)
	pop.refresh()
	second = pop._editors[1]
	second._value.text = "{taps} + 1"
	second._commit_value()
	var stored: Dictionary = d.interactions[0]["more_actions"][0]
	check_eq(stored["variable"], taps, "the variable is saved")
	check_eq(stored["value"], "{%s} + 1" % taps, "names typed in braces are saved as ids")
	pop.refresh()
	check_eq(pop._editors[1]._value.text, "{taps} + 1", "and shown as names")
	check(not pop._editors[1]._value_error.visible, "no error for a good expression")
	pop._editors[1]._value.text = "{nobody} +"
	pop._editors[1]._commit_value()
	pop.refresh()
	check(pop._editors[1]._value_error.visible, "a broken expression shows an error")
	await t.process_frame
	check(panel._interaction_rows.get_child(0).get_child(0).text.contains("+1"), "the row counts the further action")
	# A Conditional with an else branch.
	PrototypePanel.select_meta(pop._editors[1]._action, Prototype.CONDITIONAL)
	pop._editors[1]._action.item_selected.emit(pop._editors[1]._action.selected)
	pop.refresh()
	var cond: ActionEditor = pop._editors[1]
	check(cond._condition_box.visible, "Conditional shows its condition")
	cond._condition.text = "{taps} > 2"
	cond._commit_condition()
	pop.refresh()
	cond = pop._editors[1]
	cond._add_branch_action("if_actions")
	pop.refresh()
	cond = pop._editors[1]
	check_eq(cond._if_editors.size(), 1, "an action in the if branch")
	cond._else_add.pressed.emit()
	pop.refresh()
	cond = pop._editors[1]
	check(cond._else_box.visible, "else branch added")
	var inner: ActionEditor = cond._if_editors[0]
	PrototypePanel.select_meta(inner._action, Prototype.SET_VARIABLE_MODE)
	inner._action.item_selected.emit(inner._action.selected)
	var saved_cond: Dictionary = d.interactions[0]["more_actions"][0]
	check_eq(saved_cond["condition"], "{%s} > 2" % taps, "condition saved with ids")
	check_eq(saved_cond["if_actions"][0]["action"], Prototype.SET_VARIABLE_MODE, "nested action saved")
	check_eq(saved_cond["else_actions"].size(), 1, "else action saved")
	pop.remove_action(1)
	check(d.interactions[0]["more_actions"].is_empty(), "removing the further action")
	state.undo_redo.undo()
	check_eq(d.interactions[0]["more_actions"].size(), 1, "undo brings it back")
	pop.hide()

	# Present mode: clicking the instance switches it, animated.
	state.document.get_node_by_id(d.id)
	state.edit_interactions(func(_l): return [Prototype.create_change_to(o.id)], "Set", false, [d.id])
	state.set_selection([screen.id])
	check(t._key(main, KEY_ENTER, true, false, true), "Present mode opens")
	var view: PresentView = main.present_view
	await t.process_frame
	await t.process_frame
	check_eq(view.player.current, screen.id, "presenting the screen")
	var vp := view.player.viewport_rect(inst_id).get_center()
	var at := Vector2(0, PresentView.BAR_HEIGHT) + view.screen_rect().position + vp * view.view_scale()
	t._mouse(view, at, true)
	t._mouse(view, at, false)
	var pinst := view._state.document.get_node_by_id(inst_id)
	check_eq(pinst.component_id, o.id, "click switches variant in Present mode")
	check(view.is_animating(), "the switch smart animates")
	view.advance(0.05)
	var bg := _named(view._state.document, inst_id, "Background")
	check(bg.fill != Color.GREEN, "mid-animation colour")
	view.advance(1.0)
	check(not view.is_animating(), "animation done")
	check_eq(bg.fill, Color.GREEN, "ends at the new variant")
	check_eq(state.document.get_node_by_id(inst_id).component_id, d.id, "the editor's instance is untouched")
	view.restart_prototype()
	check_eq(view._state.document.get_node_by_id(inst_id).component_id, d.id, "restart resets the variant")
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	main.handle_shortcut(ev)
	await t.process_frame
	main.queue_free()
	await t.process_frame
