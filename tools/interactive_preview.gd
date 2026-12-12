extends SceneTree
## Renders the Prototype tab with an interactive toggle and saves PNGs: the
## interaction editor with Change to, Set variable and a Conditional, and
## Present mode after the toggle was switched.
##   xvfb-run godot --path . --script res://tools/interactive_preview.gd -- out_dir


func _initialize() -> void:
	_run.call_deferred()


func _shot(dir: String, shot_name: String) -> void:
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png(dir.path_join(shot_name + ".png"))
	print("saved ", shot_name)


func _variant(state: AppState, variant_name: String, at: Vector2, track: Color, knob_x: float) -> DesignNode:
	var bg := DesignNode.create(DesignNode.TYPE_RECT)
	bg.name = "Track"
	bg.position = at
	bg.size = Vector2(56, 32)
	bg.corner_radius = 16
	bg.fill = track
	var knob := DesignNode.create(DesignNode.TYPE_ELLIPSE)
	knob.name = "Knob"
	knob.position = at + Vector2(knob_x, 4)
	knob.size = Vector2(24, 24)
	knob.fill = Color.WHITE
	state.add_new_nodes([bg, knob], "Add")
	state.set_selection([bg.id, knob.id])
	state.create_component()
	var comp := state.document.get_node_by_id(state.selection[0])
	state.document.set_node_props(comp.id, {"name": variant_name})
	return comp


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := args[0] if args.size() > 0 else OS.get_cache_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	root.size = Vector2i(1440, 900)
	var main: Control = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ws: EditorWorkspace = main.active()
	var state: AppState = ws.state

	var off := _variant(state, "Toggle/State=Off", Vector2(-300, -120), Color("#c9ccd3"), 4)
	var on := _variant(state, "Toggle/State=On", Vector2(-300, -40), Color("#2fb36b"), 28)
	state.set_selection([off.id, on.id])
	state.combine_as_variants()
	var set_node := state.document.get_node_by_id(state.selection[0])
	state.document.set_node_props(off.id, {"name": "State=Off"})
	state.document.set_node_props(on.id, {"name": "State=On"})
	var coll := state.create_collection("App")
	var taps := state.create_variable(coll, DesignLibrary.TYPE_NUMBER, "taps", 0.0)
	var screen := DesignNode.create(DesignNode.TYPE_FRAME)
	screen.name = "Settings"
	screen.position = Vector2(-100, -160)
	screen.size = Vector2(320, 240)
	state.add_new_nodes([screen], "Add")
	var inst := state.create_instance(set_node.id, Vector2(60, -60), screen.id)
	var done := DesignNode.create(DesignNode.TYPE_FRAME)
	done.name = "All set"
	done.position = Vector2(260, -160)
	done.size = Vector2(320, 240)
	state.add_new_nodes([done], "Add")
	var cnt := "{%s}" % taps
	state.edit_interactions(func(_l): return [Prototype.normalize({
		"trigger": Prototype.ON_CLICK, "action": Prototype.CHANGE_TO, "destination": on.id,
		"transition": Prototype.SMART_ANIMATE, "easing": Prototype.EASE_OUT, "duration": 300,
		"more_actions": [
			{"action": Prototype.SET_VARIABLE, "variable": taps, "value": cnt + " + 1"},
			{"action": Prototype.CONDITIONAL, "condition": cnt + " >= 3",
				"if_actions": [{"action": Prototype.NAVIGATE, "destination": done.id}],
				"else_actions": [{"action": Prototype.NONE}]},
		]})], "Set", false, [off.id])
	ws.canvas.zoom_to_fit()
	ws.set_right_tab("prototype")
	state.set_selection([off.id])
	await process_frame
	await process_frame
	var panel: PrototypePanel = ws.prototype
	panel.open_interaction(0, panel._interaction_rows.get_child(0))
	await _shot(dir, "interaction-actions")
	panel.popover.hide()

	state.set_selection([screen.id])
	main.present(ws)
	await process_frame
	var view: PresentView = main.present_view
	view.player.change_to(inst, on.id, Prototype.normalize_action({"action": Prototype.CHANGE_TO, "transition": Prototype.SMART_ANIMATE}))
	view.advance(0.12)
	await _shot(dir, "present-toggle")
	quit()
