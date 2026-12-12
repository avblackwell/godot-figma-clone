extends RefCounted
## Tests for prototyping: interactions on layers, flows, the Prototype tab,
## connections on the canvas, and Present mode. Run from run_tests.gd, which
## passes itself in for check() and friends.

var t # the test runner (tests/run_tests.gd)


func _init(runner) -> void:
	t = runner


func check(cond: bool, what: String) -> void:
	t.check(cond, what)


func check_eq(a: Variant, b: Variant, what: String) -> void:
	t.check_eq(a, b, what)


func _frame(x: float, y: float, w: float, h: float, name: String) -> DesignNode:
	var f := DesignNode.create(DesignNode.TYPE_FRAME)
	f.position = Vector2(x, y)
	f.size = Vector2(w, h)
	f.name = name
	return f


func _rect(x: float, y: float, w: float, h: float, name := "Rect", parent := "") -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_RECT)
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	n.name = name
	n.parent_id = parent
	return n


## A page with three screens in a row (Home, Details, Menu) and a button on
## Home. Returns [state, home, details, menu, button].
func _screens() -> Array:
	var s: AppState = t._state()
	var home := _frame(0, 0, 400, 300, "Home")
	var details := _frame(500, 0, 400, 300, "Details")
	var menu := _frame(0, 400, 200, 100, "Menu")
	var button := _rect(20, 20, 100, 40, "Button", home.id)
	for n in [home, button, details, menu]:
		s.document.add_node(n)
	return [s, home, details, menu, button]


func _player(s: AppState, device := Vector2.ZERO) -> PrototypePlayer:
	var doc := DesignDocument.new()
	PrototypePlayer.copy_page_into(doc, s.document)
	return PrototypePlayer.new(doc, device)


func run() -> void:
	_test_model()
	_test_files_and_copies()
	_test_editing()
	_test_player_navigation()
	_test_player_overlays()
	_test_player_triggers()
	_test_player_scroll()
	_test_smart_animate()


func _test_model() -> void:
	var i := Prototype.create("abc")
	check_eq(i["trigger"], Prototype.ON_CLICK, "new interactions run on click")
	check_eq(i["action"], Prototype.NAVIGATE, "with a destination they navigate")
	check_eq(i["transition"], Prototype.INSTANT, "instantly")
	check_eq(Prototype.create()["action"], Prototype.NONE, "without one they do nothing yet")
	var bad := Prototype.normalize({"trigger": "nope", "action": "fly", "duration": -5, "easing": "zigzag", "direction": "sideways"})
	check_eq(bad["trigger"], Prototype.ON_CLICK, "unknown trigger falls back")
	check_eq(bad["action"], Prototype.NONE, "unknown action falls back")
	check_eq(bad["duration"], 1.0, "duration is at least 1 ms")
	check_eq(bad["easing"], Prototype.EASE_OUT, "unknown easing falls back")
	check_eq(bad["direction"], Prototype.LEFT, "unknown direction falls back")
	check(Prototype.normalize("x").is_empty(), "non-dictionaries are not interactions")
	var overlay := Prototype.normalize({"action": Prototype.OPEN_OVERLAY, "transition": Prototype.PUSH})
	check_eq(overlay["transition"], Prototype.INSTANT, "overlays cannot push")
	check_eq(Prototype.normalize_list([i, "junk", {}]).size(), 2, "lists keep only interactions")

	var rev := Prototype.reverse_transition(Prototype.normalize({"transition": Prototype.MOVE_IN, "direction": Prototype.LEFT}))
	check_eq(rev["transition"], Prototype.MOVE_OUT, "move in reverses to move out")
	check_eq(rev["direction"], Prototype.RIGHT, "in the other direction")
	var push := Prototype.reverse_transition(Prototype.normalize({"transition": Prototype.PUSH, "direction": Prototype.UP}))
	check_eq([push["transition"], push["direction"]], [Prototype.PUSH, Prototype.DOWN], "push reverses its direction")

	for e in Prototype.EASINGS:
		t.check_near(Prototype.ease_value(e, 0.0), 0.0, "%s starts at 0" % e, 0.01)
		t.check_near(Prototype.ease_value(e, 1.0), 1.0, "%s ends at 1" % e, 0.01)
	check(Prototype.ease_value(Prototype.EASE_OUT_BACK, 0.7) > 1.0, "back easing overshoots")
	check(Prototype.ease_value(Prototype.BOUNCY, 0.17) > 1.0, "bouncy spring overshoots")
	check(Prototype.ease_value(Prototype.EASE_IN, 0.5) < 0.5 and Prototype.ease_value(Prototype.EASE_OUT, 0.5) > 0.5, "ease in is slow first, ease out fast first")
	check_eq(Prototype.transition_time(Prototype.normalize({"transition": Prototype.DISSOLVE, "duration": 450})), 450.0, "transition time is the duration")
	check_eq(Prototype.transition_time(Prototype.normalize({"transition": Prototype.INSTANT, "duration": 450})), 0.0, "instant takes no time")
	check_eq(Prototype.transition_time(Prototype.normalize({"transition": Prototype.DISSOLVE, "easing": Prototype.SLOW})), 1600.0, "springs pick their own time")
	var names := {"abc": "Details"}
	check_eq(Prototype.summary(i, names), "On click → Details", "summary names the destination")
	check_eq(Prototype.summary(Prototype.normalize({"action": Prototype.BACK, "trigger": Prototype.KEY}), names), "Key/Gamepad → Back", "summary of Back")
	check_eq(Prototype.summary(Prototype.normalize({"action": Prototype.OPEN_OVERLAY, "destination": "abc"}), names), "On click → Open overlay: Details", "summary of an overlay")
	check_eq(Prototype.device_size("phone"), Vector2(390, 844), "device sizes")
	check_eq(Prototype.normalize_device("watch"), "none", "unknown device falls back to none")

	var order := PrototypePlayer.reading_order([_frame(500, 10, 100, 100, "B"), _frame(0, 400, 100, 100, "C"), _frame(0, 0, 100, 100, "A")])
	check_eq(order.map(func(n): return n.name), ["A", "B", "C"], "reading order: rows, then left to right")


func _test_files_and_copies() -> void:
	var setup := _screens()
	var s: AppState = setup[0]
	var home: DesignNode = setup[1]
	var details: DesignNode = setup[2]
	var button: DesignNode = setup[4]
	s.document.set_node_props(button.id, {"interactions": [Prototype.create(details.id)]})
	s.document.set_node_props(home.id, {"flow_name": "Onboarding", "flow_description": "First run", "overflow": Prototype.OVERFLOW_VERTICAL})
	s.document.set_node_props(button.id, {"scroll_fixed": true})
	s.document.set_prototype_settings({"device": "tablet", "background": "#112233ff"})
	var data := s.document.to_dict()
	var doc := DesignDocument.new()
	check_eq(doc.load_dict(JSON.parse_string(JSON.stringify(data))), OK, "document with prototype data loads")
	var b := doc.get_node_by_id(button.id)
	check_eq(b.interactions.size(), 1, "interactions saved")
	check_eq(b.interactions[0]["destination"], details.id, "destination saved")
	check(b.scroll_fixed, "fixed position saved")
	var h := doc.get_node_by_id(home.id)
	check_eq([h.flow_name, h.flow_description, h.overflow], ["Onboarding", "First run", Prototype.OVERFLOW_VERTICAL], "flow and overflow saved")
	check_eq(doc.current_page.prototype_device, "tablet", "device saved")
	check_eq(doc.current_page.prototype_background, Color("#112233"), "presentation background saved")
	var rect := DesignNode.create(DesignNode.TYPE_RECT)
	rect.apply_dict({"overflow": Prototype.OVERFLOW_BOTH, "flow_name": "No"})
	check_eq([rect.overflow, rect.flow_name], [Prototype.OVERFLOW_NONE, ""], "only frames scroll or start flows")

	# Duplicating a page points its interactions at the copies.
	var copy := s.document.current_page.duplicate_page("Copy")
	var copied_button: DesignNode = copy.nodes.filter(func(n): return n.name == "Button")[0]
	var copied_details: DesignNode = copy.nodes.filter(func(n): return n.name == "Details")[0]
	check_eq(copied_button.interactions[0]["destination"], copied_details.id, "duplicated pages keep their connections")
	check_eq(copy.prototype_device, "tablet", "duplicated pages keep the device")

	# Duplicating a frame: links inside it follow the copy, links out stay.
	var inner := _rect(200, 200, 20, 20, "Target", home.id)
	s.document.add_node(inner)
	s.document.set_node_props(home.id, {"interactions": [Prototype.normalize({"action": Prototype.SCROLL_TO, "destination": inner.id}), Prototype.create(details.id)]})
	s.set_selection([home.id])
	s.duplicate_selected()
	var dup := s.document.get_node_by_id(s.selection[0])
	check(dup.id != home.id, "frame duplicated")
	check(dup.interactions[0]["destination"] != inner.id and s.document.get_node_by_id(dup.interactions[0]["destination"]).parent_id == dup.id, "scroll target follows the copy")
	check_eq(dup.interactions[1]["destination"], details.id, "navigation still goes to the same frame")
	check_eq(dup.flow_name, "", "copies are not flow starting points")


func _test_editing() -> void:
	var setup := _screens()
	var s: AppState = setup[0]
	var home: DesignNode = setup[1]
	var details: DesignNode = setup[2]
	var menu: DesignNode = setup[3]
	var button: DesignNode = setup[4]
	s.set_selection([button.id])
	s.add_interaction(Prototype.create(details.id))
	check_eq(button.interactions.size(), 1, "interaction added")
	var changed: Dictionary = button.interactions[0].duplicate()
	changed["transition"] = Prototype.DISSOLVE
	s.set_interaction(0, changed)
	check_eq(button.interactions[0]["transition"], Prototype.DISSOLVE, "interaction changed")
	s.undo_redo.undo()
	check_eq(button.interactions[0]["transition"], Prototype.INSTANT, "undo restores it")
	s.remove_interaction(0)
	check(button.interactions.is_empty(), "interaction removed")
	s.undo_redo.undo()
	check_eq(button.interactions.size(), 1, "undo brings it back")

	# Dragging a connection reuses the click connection, or adds one.
	check(s.connect_layers(button.id, menu.id), "connected")
	check_eq(button.interactions.size(), 1, "the click connection was reused")
	check_eq(button.interactions[0]["destination"], menu.id, "and points at the new frame")
	var text := DesignNode.create(DesignNode.TYPE_TEXT)
	text.parent_id = home.id
	s.document.add_node(text)
	check(s.connect_layers(text.id, details.id), "connected a layer without interactions")
	check_eq(text.interactions[0]["action"], Prototype.NAVIGATE, "as a navigation")
	check(not s.connect_layers(button.id, button.id), "a layer cannot connect to itself")
	check(not s.connect_layers(button.id, text.id), "only frames are destinations")

	# Flows.
	s.add_flow_start(home.id)
	check_eq(home.flow_name, "Flow 1", "flow named")
	s.add_flow_start(details.id)
	check_eq(details.flow_name, "Flow 2", "next flow numbered")
	s.add_flow_start(button.id)
	check_eq(button.flow_name, "", "only top-level frames start flows")
	check_eq(s.get_flows().map(func(n): return n.id), [home.id, details.id], "flows listed in layer order")
	s.rename_flow(details.id, "Checkout")
	check_eq(details.flow_name, "Checkout", "flow renamed")
	s.remove_flow_start(home.id)
	check_eq(s.get_flows().size(), 1, "flow removed")
	s.undo_redo.undo()
	check_eq(s.get_flows().size(), 2, "undo restores the flow")

	# Where presenting starts.
	s.set_selection([button.id])
	check_eq(s.present_start_frame(), home.id, "presenting starts at the selection's frame")
	s.clear_selection()
	check_eq(s.present_start_frame(), home.id, "else at the first flow")
	# Frames directly inside a section are screens too.
	var section := DesignNode.create(DesignNode.TYPE_SECTION)
	section.position = Vector2(-1000, 0)
	section.size = Vector2(800, 800)
	s.document.add_node(section)
	var inner := _frame(-900, 100, 300, 300, "In section")
	inner.parent_id = section.id
	s.document.add_node(inner)
	var inner_child := _rect(-880, 120, 20, 20, "Dot", inner.id)
	s.document.add_node(inner_child)
	check_eq(s.top_frame_of(inner_child.id), inner, "a frame in a section is a top-level frame")
	check(s.get_screens().has(inner), "and one of the screens")
	s.add_flow_start(inner.id)
	check(inner.flow_name != "", "it can start a flow")
	var sp := _player(s)
	sp.start(inner.id)
	check_eq(sp.chain_at(Vector2(25, 25)), [inner_child.id, inner.id], "Present mode picks inside it")
	s.remove_flow_start(inner.id)
	s.set_prototype_settings({"device": "phone"})
	check_eq(s.document.current_page.prototype_device, "phone", "device set")
	s.undo_redo.undo()
	check_eq(s.document.current_page.prototype_device, "none", "device change undoes")


func _test_player_navigation() -> void:
	var setup := _screens()
	var s: AppState = setup[0]
	var home: DesignNode = setup[1]
	var details: DesignNode = setup[2]
	var menu: DesignNode = setup[3]
	var button: DesignNode = setup[4]
	s.document.set_node_props(button.id, {"interactions": [Prototype.create(details.id)]})
	var p := _player(s)
	var changes := []
	p.screen_changed.connect(func(c): changes.append(c))
	p.start(home.id)
	check_eq(p.current, home.id, "starts on the first frame")
	check_eq(p.viewport_size(), Vector2(400, 300), "no device: the frame's size")
	var chain := p.chain_at(Vector2(30, 30))
	check_eq(chain, [button.id, home.id], "picking finds the button inside the frame")
	check_eq(p.chain_at(Vector2(300, 250)), [home.id], "and the frame elsewhere")
	check(p.chain_at(Vector2(600, 30)).is_empty(), "nothing outside the screen")
	p.press(chain)
	check_eq(p.current, home.id, "a press alone does not click")
	p.release(chain)
	check_eq(p.current, details.id, "click navigates")
	check_eq(changes[changes.size() - 1]["kind"], "navigate", "screen change reported")
	check(p.back(), "back works")
	check_eq(p.current, home.id, "back returns home")
	check(not p.back(), "nothing further back")
	# Arrow keys step through frames in reading order.
	check(p.step(1), "next frame")
	check_eq(p.current, details.id, "Details is next in reading order")
	p.step(1)
	check_eq(p.current, menu.id, "Menu is on the next row")
	check(not p.step(1), "no frame after the last")
	p.restart()
	check_eq([p.current, p.history.size()], [home.id, 0], "restart returns to the start with no history")
	# Releasing elsewhere is not a click; clicking nothing asks for hints.
	var hints := [0]
	p.hint_requested.connect(func(): hints[0] += 1)
	p.press(chain)
	p.release([home.id])
	check_eq(p.current, home.id, "release off the button does not click")
	check_eq(hints[0], 1, "a click on nothing shows the hotspots")
	check_eq(p.hotspots().size(), 1, "one hotspot on the screen")
	check_eq(p.hotspots()[0], Rect2(20, 20, 100, 40), "at the button")
	# The editor's document is never touched.
	check_eq(s.document.get_node_by_id(button.id).position, Vector2(20, 20), "playing leaves the document alone")


func _test_player_overlays() -> void:
	var setup := _screens()
	var s: AppState = setup[0]
	var home: DesignNode = setup[1]
	var details: DesignNode = setup[2]
	var menu: DesignNode = setup[3]
	var button: DesignNode = setup[4]
	var close := _rect(10, 410, 20, 20, "Close", menu.id)
	s.document.add_node(close)
	s.document.set_node_props(close.id, {"interactions": [Prototype.normalize({"action": Prototype.CLOSE_OVERLAY})]})
	s.document.set_node_props(button.id, {"interactions": [Prototype.normalize({"action": Prototype.OPEN_OVERLAY, "destination": menu.id, "overlay_position": Prototype.OVERLAY_BOTTOM_CENTER})]})
	var p := _player(s)
	p.start(home.id)
	p.press(p.chain_at(Vector2(30, 30)))
	p.release(p.chain_at(Vector2(30, 30)))
	check_eq(p.overlays.size(), 1, "overlay opened")
	check_eq(p.overlays[0]["position"], Vector2(100, 200), "at the bottom centre of the screen")
	check_eq(p.visible_roots(), [home.id, menu.id], "screen and overlay both showing")
	var on_close := p.chain_at(Vector2(110 + 5, 200 + 15))
	check_eq(on_close[0], close.id, "points map into the overlay")
	p.press(on_close)
	p.release(on_close)
	check(p.overlays.is_empty(), "Close overlay closes it")
	# Manual position, relative to the layer that opened it.
	var manual := Prototype.normalize({"action": Prototype.OPEN_OVERLAY, "destination": menu.id, "overlay_position": Prototype.OVERLAY_MANUAL, "overlay_offset": [0, 45]})
	check(p.perform(button.id, manual), "manual overlay opens")
	check_eq(p.overlays[0]["position"], Vector2(20, 65), "below the button")
	check(not p.open_overlay(menu.id, manual, button.id), "the same overlay never opens twice")
	# Swap, then Back closes the overlay before leaving the screen.
	check(p.swap_overlay(details.id, Prototype.normalize({"action": Prototype.SWAP_OVERLAY, "destination": details.id})), "swapped")
	check_eq(p.visible_roots(), [home.id, details.id], "overlay replaced")
	p.back()
	check(p.overlays.is_empty() and p.current == home.id, "back closes the overlay first")
	# Navigating from an overlay closes it.
	p.open_overlay(menu.id, manual, button.id)
	p.navigate(details.id, Prototype.create(details.id))
	check(p.overlays.is_empty(), "navigation closes overlays")
	check_eq(p.current, details.id, "and changes the screen")


func _test_player_triggers() -> void:
	var setup := _screens()
	var s: AppState = setup[0]
	var home: DesignNode = setup[1]
	var details: DesignNode = setup[2]
	var menu: DesignNode = setup[3]
	var button: DesignNode = setup[4]
	s.document.set_node_props(button.id, {"interactions": [
		Prototype.normalize({"trigger": Prototype.WHILE_HOVERING, "action": Prototype.OPEN_OVERLAY, "destination": menu.id}),
	]})
	s.document.set_node_props(home.id, {"interactions": [
		Prototype.normalize({"trigger": Prototype.KEY, "key": KEY_D, "action": Prototype.NAVIGATE, "destination": details.id}),
	]})
	s.document.set_node_props(details.id, {"interactions": [
		Prototype.normalize({"trigger": Prototype.AFTER_DELAY, "delay": 500, "action": Prototype.BACK}),
	]})
	var p := _player(s)
	p.start(home.id)
	p.hover(p.chain_at(Vector2(30, 30)))
	check_eq(p.overlays.size(), 1, "hovering opens the overlay")
	p.hover(p.chain_at(Vector2(300, 250)))
	check(p.overlays.is_empty(), "leaving closes it again")
	check(not p.key(KEY_X), "other keys do nothing")
	check(p.key(KEY_D), "the key runs its interaction")
	check_eq(p.current, details.id, "key navigated")
	p.tick(400)
	check_eq(p.current, details.id, "not yet after 400 ms")
	p.tick(150)
	check_eq(p.current, home.id, "After delay went back at 500 ms")
	p.tick(1000)
	check_eq(p.current, home.id, "and only once")
	p.key(KEY_D)
	p.tick(600)
	check_eq(p.current, home.id, "the delay runs again on each visit")

	# While pressing, mouse enter / leave, open link.
	s.document.set_node_props(button.id, {"interactions": [
		Prototype.normalize({"trigger": Prototype.WHILE_PRESSING, "action": Prototype.NAVIGATE, "destination": details.id}),
	]})
	var enter := _rect(200, 200, 50, 50, "Enter", home.id)
	s.document.add_node(enter)
	s.document.set_node_props(enter.id, {"interactions": [
		Prototype.normalize({"trigger": Prototype.MOUSE_LEAVE, "action": Prototype.OPEN_LINK, "url": "example.com"}),
	]})
	p = _player(s)
	var links := []
	p.link_requested.connect(func(u): links.append(u))
	p.start(home.id)
	p.press(p.chain_at(Vector2(30, 30)))
	check_eq(p.current, details.id, "pressing navigates while held")
	p.release(p.chain_at(Vector2(30, 30)))
	check_eq(p.current, home.id, "and returns on release")
	p.hover(p.chain_at(Vector2(210, 210)))
	check(links.is_empty(), "entering does not fire Mouse leave")
	p.hover(p.chain_at(Vector2(10, 280)))
	check_eq(links, ["https://example.com"], "leaving opens the link (with a scheme added)")


func _test_player_scroll() -> void:
	var s: AppState = t._state()
	var screen := _frame(0, 0, 300, 1000, "Long")
	var header := _rect(0, 0, 300, 60, "Header", screen.id)
	var target := _rect(0, 800, 300, 100, "Target", screen.id)
	var list := _frame(0, 100, 300, 200, "List")
	list.parent_id = screen.id
	list.overflow = Prototype.OVERFLOW_VERTICAL
	var item := _rect(0, 100, 300, 600, "Items", list.id)
	for n in [screen, header, target, list, item]:
		s.document.add_node(n)
	s.document.set_node_props(header.id, {"scroll_fixed": true})
	var p := _player(s, Vector2(300, 600))
	p.start(screen.id)
	check_eq(p.viewport_size(), Vector2(300, 600), "the device sets the screen size")
	check_eq(p.scroll_range(screen.id), Vector2(0, 400), "a tall top-level frame scrolls within the device")
	check_eq(p.scroll_range(list.id), Vector2(0, 400), "a nested frame scrolls its content")
	check(p.scroll_by([item.id, list.id, screen.id], Vector2(0, 100)), "scrolling the list")
	check_eq(p.get_scroll(list.id), Vector2(0, 100), "list scrolled")
	check_eq(p.document.get_node_by_id(item.id).position.y, 0.0, "its content moved up")
	check_eq(p.get_scroll(screen.id), Vector2.ZERO, "the screen did not move")
	p.scroll_by([item.id, list.id, screen.id], Vector2(0, 1000))
	check_eq(p.get_scroll(list.id), Vector2(0, 400), "scrolling stops at the end")
	check(p.scroll_by([item.id, list.id, screen.id], Vector2(0, 50)), "then the screen scrolls")
	check_eq(p.get_scroll(screen.id), Vector2(0, 50), "screen scrolled")
	check_eq(p.document.get_node_by_id(header.id).position.y, 0.0, "fixed layers stay put")
	check_eq(p.document.get_node_by_id(target.id).position.y, 750.0, "other layers move")
	check(not p.scroll_by([screen.id], Vector2(50, 0)), "no horizontal scrolling unless asked")
	var to := Prototype.normalize({"action": Prototype.SCROLL_TO, "destination": target.id, "scroll_offset": [0, 60]})
	check(p.perform(header.id, to), "scroll to")
	check_eq(p.get_scroll(screen.id), Vector2(0, 400), "scrolled as far as the target allows")
	check_eq(p.document.get_node_by_id(target.id).position.y, 400.0, "target moved into view")
	p.reset_scroll_in(screen.id)
	check_eq(p.get_scroll(list.id), Vector2.ZERO, "reset clears nested scrolling")
	check_eq(p.document.get_node_by_id(item.id).position.y, 100.0, "and puts the content back")
	check_eq(p.document.get_node_by_id(target.id).position.y, 800.0, "everywhere")
	var p2 := _player(s)
	p2.start(screen.id)
	check_eq(p2.scroll_range(screen.id), Vector2.ZERO, "without a device, the whole frame is the screen")


func _test_smart_animate() -> void:
	var s: AppState = t._state()
	var a := _frame(0, 0, 200, 200, "A")
	var b := _frame(300, 0, 200, 200, "B")
	var card_a := _rect(10, 10, 50, 50, "Card", a.id)
	card_a.fill = Color.RED
	var only_a := _rect(100, 100, 20, 20, "Gone", a.id)
	var card_b := _rect(400, 100, 100, 80, "Card", b.id)
	card_b.fill = Color.BLUE
	var only_b := _rect(310, 150, 20, 20, "New", b.id)
	for n in [a, card_a, only_a, b, card_b, only_b]:
		s.document.add_node(n)
	var p := _player(s)
	p.start(a.id)
	check_eq(p.smart_pairs(a.id, b.id), [{"from": card_a.id, "to": card_b.id}], "layers pair by name")
	var plan := p.prepare_smart(a.id, b.id)
	check_eq(plan["appearing"], [only_b.id], "new layers fade in")
	check_eq(plan["leaving"], [only_a.id], "old layers fade out")
	p.apply_smart(plan, 0.0)
	var cb := p.document.get_node_by_id(card_b.id)
	check_eq(cb.position, Vector2(310, 10), "at 0 the card is where it was on A (relative to B)")
	check_eq(cb.size, Vector2(50, 50), "with A's size")
	check_eq(p.document.get_node_by_id(only_b.id).opacity, 0.0, "new layer hidden")
	p.apply_smart(plan, 0.5)
	check_eq(cb.position, Vector2(355, 55), "halfway")
	check(absf(cb.fill.r - 0.5) < 0.01 and absf(cb.fill.b - 0.5) < 0.01 and cb.fill.g < 0.01, "colours blend")
	p.hide_paired_sources(plan)
	check(not p.document.get_node_by_id(card_a.id).visible, "paired source layers hide")
	check(p.document.get_node_by_id(a.id).fills.is_empty(), "the source frame's fill hides")
	p.restore(a.id)
	p.restore(b.id)
	check_eq(cb.position, Vector2(400, 100), "restored")
	check(p.document.get_node_by_id(card_a.id).visible, "source restored")
	check_eq(p.document.get_node_by_id(only_b.id).opacity, 1.0, "opacity restored")


# --- UI ---------------------------------------------------------------------

func run_ui() -> void:
	var main: Control = load("res://main.tscn").instantiate()
	t.root.add_child(main)
	await t.process_frame
	await t.process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = main.state
	var canvas: CanvasView = main.canvas
	var home := _frame(0, 0, 400, 300, "Home")
	var details := _frame(500, 0, 400, 300, "Details")
	var button := _rect(20, 20, 100, 40, "Button", home.id)
	state.add_new_nodes([home, button, details], "Add")
	home = state.document.get_node_by_id(home.id)
	button = state.document.get_node_by_id(button.id)
	details = state.document.get_node_by_id(details.id)
	canvas.zoom_to_fit()

	state.clear_selection()
	# Tabs.
	check_eq(ws.right_tab, "design", "Design tab first")
	check(t._key(main, KEY_9, false, false, true), "Alt+9 handled")
	check_eq(ws.right_tab, "prototype", "Alt+9 shows the Prototype tab")
	check(canvas.prototype_mode, "canvas shows prototype connections")
	await t.process_frame
	var panel: PrototypePanel = ws.prototype
	check(panel.is_visible_in_tree(), "Prototype tab visible")
	check(not ws.properties.is_visible_in_tree(), "Design tab hidden")
	check(panel._page_box.visible, "page settings with nothing selected")

	# Drag the connection handle from the button onto Details.
	state.set_selection([button.id])
	await t.process_frame
	var handle := canvas.prototype_overlay.handle_position(button)
	var onto := canvas.world_to_screen(details.get_bounds().get_center())
	t._mouse(canvas, handle, true)
	t._move(canvas, handle.lerp(onto, 0.5))
	t._move(canvas, onto)
	check_eq(canvas.prototype_overlay.drag_target, details.id, "dragging over a frame targets it")
	t._mouse(canvas, onto, false)
	check_eq(button.interactions.size(), 1, "dropping on a frame connects it")
	check_eq(button.interactions[0]["destination"], details.id, "to Details")
	check_eq(button.position, Vector2(20, 20), "the button did not move")
	check_eq(canvas.prototype_overlay.connections().size(), 1, "one connection drawn")
	canvas.queue_redraw()
	await t.process_frame

	# The panel lists it; the popover edits it.
	await t.process_frame
	check_eq(panel._interaction_rows.get_child_count(), 1, "interaction row listed")
	panel.open_interaction(0, panel._interaction_rows.get_child(0))
	check(panel.popover.visible, "popover opens")
	var tr: OptionButton = panel.popover._transition
	for k in tr.item_count:
		if tr.get_item_metadata(k) == Prototype.PUSH:
			tr.select(k)
			tr.item_selected.emit(k)
	check_eq(button.interactions[0]["transition"], Prototype.PUSH, "popover sets the transition")
	await t.process_frame
	check(panel.popover._direction_row.get_parent().visible, "direction shown for push")
	panel.popover.hide()

	# Flow starting point on the frame.
	state.set_selection([home.id])
	await t.process_frame
	check(panel._flow_section.visible, "top-level frames show the flow section")
	panel._flow_add.pressed.emit()
	check_eq(home.flow_name, "Flow 1", "flow added from the panel")
	await t.process_frame
	check(panel._flow_rows.visible, "flow row shown")
	check(canvas.prototype_overlay.tag_rect(home).size.x > 0.0, "flow tag drawn above the frame")

	# Present: the flow starts; clicking the button pushes to Details.
	state.clear_selection()
	check(t._key(main, KEY_ENTER, true, false, true), "Ctrl+Alt+Enter handled")
	var view: PresentView = main.present_view
	check(view != null, "Present mode opened")
	await t.process_frame
	await t.process_frame
	check_eq(view.player.current, home.id, "presenting starts at the flow")
	check_eq(view._layers.size(), 1, "one screen drawn")
	var scale := view.view_scale()
	check(scale > 0.0 and scale <= 1.0, "scaled down to fit at most")
	var at := Vector2(0, PresentView.BAR_HEIGHT) + view.screen_rect().position + Vector2(30, 30) * scale
	check_eq(view.to_viewport(at).round(), Vector2(30, 30), "screen points map to the frame")
	t._mouse(view, at, true)
	t._mouse(view, at, false)
	check_eq(view.player.current, details.id, "click navigates in Present mode")
	check(view.is_animating(), "push transition plays")
	view.advance(0.15)
	check(view._screen.get_child_count() >= 3, "both screens on stage during the push")
	view.advance(1.0)
	check(not view.is_animating(), "transition finished")
	check_eq(view._layers.size(), 1, "one screen left")
	var ev := InputEventKey.new()
	ev.keycode = KEY_LEFT
	ev.pressed = true
	view.handle_key(ev)
	view.advance(1.0)
	check_eq(view.player.current, home.id, "Left goes back")
	ev.keycode = KEY_RIGHT
	view.handle_key(ev)
	check_eq(view.player.current, details.id, "Right goes to the next frame")
	check(state.document.get_node_by_id(button.id).position == Vector2(20, 20), "the editor document is untouched")
	ev.keycode = KEY_ESCAPE
	check(main.handle_shortcut(ev), "Esc handled")
	await t.process_frame
	check(main.present_view == null, "Esc leaves Present mode")
	ws.set_right_tab("design")
	check(not canvas.prototype_mode, "Design tab hides connections")
	main.queue_free()
	await t.process_frame
