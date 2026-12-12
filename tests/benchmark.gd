extends SceneTree
## Performance benchmark for large files:
##   godot --headless --path . --script res://tests/benchmark.gd [-- boards=100 runs=5 json=path]
##
## Generates a document of `boards` boards (about 60 layers each, see
## bench_documents.gd), opens it in the editor and times what people do:
## opening and saving, redrawing the canvas zoomed out and zoomed in,
## panning, zooming, hovering, selecting, dragging, editing properties,
## undo and redo, typing, editing a main component, changing auto layout and
## the layers panel. Each figure is the median over `runs` repeats, in
## milliseconds, including the frame that follows the action (when the
## canvas and panels redraw).
##
## Headless runs use Godot's dummy renderer, so the figures are the CPU cost
## of the editor's own code (GDScript), not GPU time.

const BenchDocuments := preload("res://tests/bench_documents.gd")

var boards := 100
var runs := 5
var json_path := ""
var results := {}
var _order := []
var main: Control
var canvas: CanvasView
var state: AppState


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv := arg.split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"boards": boards = int(kv[1])
			"runs": runs = int(kv[1])
			"json": json_path = kv[1]
	_run.call_deferred()


func _run() -> void:
	# The editor sleeps between frames to save power; the benchmark doesn't.
	OS.low_processor_usage_mode = false
	OS.low_processor_usage_mode_sleep_usec = 0
	Engine.max_fps = 0
	root.size = Vector2i(1440, 900)
	RecentFiles.storage_path = "user://bench_recent_files.json"
	var path := ProjectSettings.globalize_path("user://bench_large.gdesign")
	var t := Time.get_ticks_usec()
	var doc: DesignDocument = BenchDocuments.new().build(boards)
	var layers := doc.get_node_count()
	var err := doc.save_to_file(path)
	assert(err == OK)
	print("Generated %d boards, %d layers, %.1f MB in %.1f s" % [boards, layers, FileAccess.get_file_as_bytes(path).size() / 1048576.0, (Time.get_ticks_usec() - t) / 1e6])

	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(2)
	canvas = main.canvas
	state = main.state
	state.document.bake_in_background = false

	await _measure("idle frame", func(): pass)

	# Opening: read the file, then the frames until the editor has settled
	# (layers panel, canvas).
	await _measure("open file", func():
		main.open_path(path)
		state = main.state
		canvas = main.canvas, 1, 3)
	state = main.state
	canvas = main.canvas
	await _frames(3)
	var save_path := ProjectSettings.globalize_path("user://bench_save.gdesign")
	await _measure("save file", func(): state.save_file(save_path), 1)

	# The whole file in view.
	canvas.zoom_to_fit()
	await _frames(2)
	await _measure("redraw layers, whole file in view", _redraw_layers)
	await _measure("pan, whole file in view", func(): _wheel(MOUSE_BUTTON_WHEEL_DOWN))
	await _measure("zoom, whole file in view", func(): _zoom(_flip()))

	# 100% on the first boards: most of the file is off screen.
	canvas.zoom = 1.0
	canvas.pan = Vector2(40, 40)
	canvas._view_updated()
	await _frames(2)
	await _measure("redraw layers at 100%", _redraw_layers)
	await _measure("pan at 100%", func(): _wheel(MOUSE_BUTTON_WHEEL_DOWN if _flip() else MOUSE_BUTTON_WHEEL_UP))
	await _measure("zoom at 100%", func(): _zoom(_flip()))
	canvas.zoom = 1.0
	canvas.pan = Vector2(40, 40)
	canvas._view_updated()
	await _frames(2)

	# Hovering over layers.
	var hover_points := [Vector2(400, 150), Vector2(120, 200), Vector2(560, 300), Vector2(300, 400)]
	var hover_i := [0]
	await _measure("hover over layers", func():
		hover_i[0] += 1
		_motion(hover_points[hover_i[0] % hover_points.size()] + Vector2(40, 40)))

	# Selecting a layer with a click.
	var pick := canvas.world_to_screen(Vector2(348, 278))
	await _measure("click to select", func():
		state.clear_selection()
		_mouse(pick, true)
		_mouse(pick, false))

	# Dragging the selected layer: one motion event per frame.
	_mouse(pick, true)
	var step := [0]
	await _measure("drag a layer (per move)", func():
		step[0] += 1
		_motion(pick + Vector2(4 * step[0], 2 * step[0])), max(runs, 10))
	_mouse(pick + Vector2(4 * step[0], 2 * step[0]), false)
	await _frames(2)

	# Editing a property from the design panel and undoing it.
	var target: DesignNode = state.get_selected_nodes()[0]
	var hue := [0.0]
	await _measure("change fill colour", func():
		hue[0] += 0.1
		state.set_props([target.id], {"fill": Color.from_hsv(fmod(hue[0], 1.0), 0.6, 0.8)}, "Change fill"))
	await _measure("undo", func(): state.undo_redo.undo())
	await _measure("redo", func(): state.undo_redo.redo())

	# Structural edits: group and undo (snapshots the document).
	var siblings := state.document.get_children(target.parent_id).slice(0, 3).map(func(n): return n.id)
	await _measure("group and ungroup", func():
		state.set_selection(siblings)
		state.group_selected()
		state.ungroup_selected())
	await _measure("duplicate a layer", func():
		state.set_selection([target.id])
		state.duplicate_selected())

	# Typing into a text layer.
	var text_node: DesignNode = null
	for n in state.document.nodes:
		if n.type == DesignNode.TYPE_TEXT and n.parent_id != "" and state.document.get_node_by_id(n.parent_id).name == "Header":
			text_node = n
			break
	canvas.begin_text_edit(text_node.id)
	await _frames(2)
	await _measure("type a character", func(): _type("a"))
	canvas.end_text_edit()
	await _frames(2)

	# Auto layout: changing the gap of a list of cards.
	var cards: DesignNode = null
	for n in state.document.nodes:
		if n.name == "Cards":
			cards = n
			break
	var gap := [10.0]
	await _measure("change auto layout gap", func():
		gap[0] = 14.0 if gap[0] == 10.0 else 10.0
		state.set_selection([cards.id])
		state.set_layout_props({"layout_gap": gap[0]}, "Change gap"))

	# Editing the main component updates every instance.
	var comp_child: DesignNode = state.document.get_children(state.document.get_components()[0]["node"].id)[0]
	await _measure("edit main component", func():
		hue[0] += 0.1
		state.set_props([comp_child.id], {"fill": Color.from_hsv(fmod(hue[0], 1.0), 0.6, 0.8)}, "Change fill"))

	# Layers panel: expanding and collapsing a board.
	var board_id: String = state.document.get_child_map()[""][3].id
	await _measure("expand a board in the layers panel", func(): main.layers.toggle_expanded(board_id))
	await _measure("select all, then none", func():
		if state.selection.is_empty():
			state.select_all()
		else:
			state.clear_selection())

	_report(layers)
	quit(0)


var _toggle := false


## Draws every layer again (as after an edit that touches all of them).
func _redraw_layers() -> void:
	if canvas.has_method("redraw_content"):
		canvas.redraw_content()
	else:
		canvas.queue_redraw()


func _flip() -> bool:
	_toggle = not _toggle
	return _toggle


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Times `fn` plus the frames after it (default one) and records the median
## of `repeat` runs.
func _measure(label: String, fn: Callable, repeat := -1, frames := 1) -> void:
	if repeat < 0:
		repeat = runs
	var times := []
	for i in repeat:
		await process_frame
		var t := Time.get_ticks_usec()
		fn.call()
		for f in frames:
			await process_frame
		# The frame's deferred work (redraws, panel rebuilds) runs after
		# process_frame; one more frame boundary makes sure it is counted.
		await process_frame
		times.append((Time.get_ticks_usec() - t) / 1000.0)
	times.sort()
	var median: float = times[times.size() / 2]
	results[label] = snappedf(median, 0.01)
	_order.append(label)
	print("  %-40s %9.2f ms" % [label, median])


func _report(layers: int) -> void:
	print("\n%d layers, median of %d runs (ms, including one frame)" % [layers, runs])
	if json_path != "":
		var f := FileAccess.open(json_path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"boards": boards, "layers": layers, "runs": runs, "order": _order, "results": results}, "  "))


func _mouse(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = canvas.get_global_transform() * pos
	canvas._gui_input(ev)


func _motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = canvas.get_global_transform() * pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if canvas.is_dragging() else 0
	canvas._gui_input(ev)


func _wheel(button: MouseButton) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.factor = 1.0
	ev.position = canvas.size * 0.5
	canvas._gui_input(ev)


func _zoom(zoom_in: bool) -> void:
	canvas.zoom_at(canvas.size * 0.5, canvas.zoom * (1.15 if zoom_in else 1.0 / 1.15))


func _type(s: String) -> void:
	for c in s:
		var ev := InputEventKey.new()
		ev.pressed = true
		ev.keycode = OS.find_keycode_from_string(c.to_upper())
		ev.unicode = c.unicode_at(0)
		canvas._gui_input(ev)
