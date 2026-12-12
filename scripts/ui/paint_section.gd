class_name PaintSection
extends VBoxContainer
## The Fill or Stroke section of the design panel: one row per paint, top
## paint first, each with a swatch that opens the paint picker, the hex code
## (or the gradient kind), opacity, a visibility toggle and a remove button.
## Drag a row by its grip to reorder. The Stroke section adds the stroke
## position and weight under its rows.
##
## When the selected layers have different stacks the rows are replaced by a
## note, and "+" replaces every stack with one new paint.

## The user asked to open the picker for paint `index` of this section.
signal picker_requested(section: PaintSection, index: int, anchor: Vector2)
## Text colour mode: a colour or opacity edit of the text characters, as
## fn (Color -> Color); `kind` is "scrub" while a field is scrubbed and
## `merge` joins it to the previous edit (picker drags).
signal char_edited(fn: Callable, kind: String, merge: bool)
## The styles button was pressed, or the style row was clicked.
signal style_requested(section: PaintSection, anchor: Vector2)
## The style row's swatch was clicked: edit the style.
signal style_edit_requested(style_id: String, anchor: Vector2)
## The variable name of paint `index` was clicked.
signal paint_variable_requested(section: PaintSection, index: int, anchor: Vector2)

var state: AppState
var key := "fills"
var title := "Fill"
var _add_button: ToolbarButton
var _style_button: ToolbarButton
var _style_row: HBoxContainer
var _style_name: Button
var _style_preview: Control
## Id of the style every shown layer uses for this section, or "".
var style_id := ""
var _mixed_label: Label
var _rows: VBoxContainer
var _options: HBoxContainer
var _align: OptionButton
var _weight: NumberField
var _row_controls: Array = []
var _live_before := {}
var _stack: Array = []
var _nodes: Array = []
## Colours of the text characters the section acts on. When not empty the
## section shows one solid row for them ("Mixed" when they differ) and
## reports colour edits through char_edited instead of changing stacks.
var char_colors: Array = []
var char_mixed := false


func _init(p_state: AppState, p_key: String, p_title: String) -> void:
	state = p_state
	key = p_key
	title = p_title
	add_theme_constant_override("separation", 6)
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 24)
	var label := Label.new()
	label.text = title
	label.theme_type_variation = "SectionLabel"
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(label)
	_style_button = ToolbarButton.new("styles", "Styles and variables", Vector2(24, 24))
	_style_button.pressed.connect(func(): style_requested.emit(self, anchor_for(-1)))
	header.add_child(_style_button)
	_add_button = ToolbarButton.new("plus", "Add " + title.to_lower(), Vector2(24, 24))
	_add_button.pressed.connect(add_paint)
	header.add_child(_add_button)
	add_child(header)

	# A style in place of the paint rows.
	_style_row = HBoxContainer.new()
	_style_row.add_theme_constant_override("separation", 2)
	var style_field := PanelContainer.new()
	style_field.size_flags_horizontal = SIZE_EXPAND_FILL
	style_field.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 1))
	_style_row.add_child(style_field)
	var style_inner := HBoxContainer.new()
	style_inner.add_theme_constant_override("separation", 2)
	style_field.add_child(style_inner)
	_style_preview = Button.new()
	_style_preview.flat = true
	_style_preview.focus_mode = FOCUS_NONE
	_style_preview.custom_minimum_size = Vector2(24, 24)
	_style_preview.tooltip_text = "Edit style"
	_style_preview.draw.connect(func():
		var st := state.document.library.get_style(style_id)
		if not st.is_empty():
			LibraryPicker.draw_style_preview(_style_preview, st, Rect2(4, 4, 16, 16), state.document))
	_style_preview.pressed.connect(func(): style_edit_requested.emit(style_id, anchor_for(-1)))
	style_inner.add_child(_style_preview)
	_style_name = Button.new()
	_style_name.flat = true
	_style_name.focus_mode = FOCUS_NONE
	_style_name.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_style_name.clip_text = true
	_style_name.size_flags_horizontal = SIZE_EXPAND_FILL
	_style_name.pressed.connect(func(): style_requested.emit(self, anchor_for(-1)))
	style_inner.add_child(_style_name)
	var detach := ToolbarButton.new("unlink", "Detach style", Vector2(24, 24))
	detach.pressed.connect(func(): state.detach_style(style_key()))
	_style_row.add_child(detach)
	_style_row.visible = false
	add_child(_style_row)

	_mixed_label = Label.new()
	_mixed_label.text = "Click + to replace mixed content"
	_mixed_label.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
	add_child(_mixed_label)

	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 4)
	add_child(_rows)

	if key == "strokes":
		_options = HBoxContainer.new()
		_options.add_theme_constant_override("separation", 8)
		_align = OptionButton.new()
		_align.focus_mode = FOCUS_NONE
		_align.tooltip_text = "Stroke position"
		_align.size_flags_horizontal = SIZE_EXPAND_FILL
		_align.custom_minimum_size = Vector2(0, 26)
		for a in Paint.STROKE_ALIGNS:
			_align.add_item(Paint.STROKE_ALIGN_LABELS[a])
		_align.item_selected.connect(func(i): _set_all({"stroke_align": Paint.STROKE_ALIGNS[i]}, "Change stroke position"))
		_options.add_child(_align)
		_weight = NumberField.new("", "stroke_width")
		_weight.min_value = 0.0
		_weight.scrub_step = 0.5
		_weight.tooltip_text = "Stroke weight"
		_weight.scrub_started.connect(func(): _live_before = state.snapshot(state.get_editable_ids()))
		_weight.value_scrubbed.connect(func(v):
			for id in _live_before:
				state.document.set_node_props(id, {"stroke_width": maxf(v, 0.0)}))
		_weight.value_committed.connect(_on_weight_committed)
		_options.add_child(_weight)
		add_child(_options)


# --- Refresh ----------------------------------------------------------------

## Shows the stacks of `nodes`. Returns false when there is nothing to show
## (the section hides itself, as Fill does for lines).
func refresh(nodes: Array) -> void:
	_nodes = nodes
	var stacks := nodes.map(func(n): return n.get(key))
	var mixed := false
	for s in stacks:
		if s != stacks[0]:
			mixed = true
			break
	_stack = [] if mixed or stacks.is_empty() else stacks[0]
	char_mixed = false
	if not char_colors.is_empty():
		var c: Color = char_colors[0]
		_stack = [Paint.solid(c, c.a)]
		mixed = false
		char_mixed = char_colors.any(func(o: Color): return o.to_html(false) != c.to_html(false))
	# A style shared by every layer replaces the rows.
	style_id = ""
	if char_colors.is_empty() and not nodes.is_empty():
		var sk := style_key()
		var first := str(nodes[0].get(sk))
		if first != "" and nodes.all(func(n): return n.get(sk) == first) and state.document.library.has_style(first):
			style_id = first
	_style_row.visible = style_id != ""
	if style_id != "":
		_style_name.text = str(state.document.library.get_style(style_id)["name"])
		_style_preview.queue_redraw()
		mixed = false
	_style_button.visible = char_colors.is_empty()
	_mixed_label.visible = mixed
	_rows.visible = not mixed and style_id == ""
	_add_button.disabled = not nodes.any(func(n): return not n.locked)
	_add_button.queue_redraw()
	_sync_rows()
	if _options:
		_options.visible = mixed or not _stack.is_empty()
		var closed := nodes.any(func(n): return n.type != DesignNode.TYPE_LINE)
		_align.visible = closed
		var align: String = nodes[0].stroke_align if not nodes.is_empty() else Paint.STROKE_CENTER
		if nodes.all(func(n): return n.stroke_align == align):
			_align.select(Paint.STROKE_ALIGNS.find(align))
		else:
			_align.select(-1)
			_align.text = "Mixed"
		if nodes.is_empty():
			return
		var w: float = nodes[0].stroke_width
		if nodes.all(func(n): return is_equal_approx(n.stroke_width, w)):
			_weight.set_value(w)
		else:
			_weight.set_mixed()


## The stroke weight field (strokes only), so a variable can be bound to it.
func weight_field() -> NumberField:
	return _weight


## The layer key holding this section's style.
func style_key() -> String:
	return "stroke_style_id" if key == "strokes" else "fill_style_id"


func get_stack() -> Array:
	return _stack


func _sync_rows() -> void:
	var n := _stack.size()
	while _row_controls.size() > n:
		_row_controls.pop_back().queue_free()
	while _row_controls.size() < n:
		var row := PaintRow.new(self)
		_rows.add_child(row)
		_row_controls.append(row)
	for d in n:
		# Rows list the top of the stack first.
		var index := n - 1 - d
		_row_controls[d].show_paint(index, _stack[index])


## Screen position (top-left of the panel column) to open the picker beside.
func anchor_for(index: int) -> Vector2:
	var d := _stack.size() - 1 - index
	var y := get_global_rect().position.y
	if index >= 0 and d >= 0 and d < _row_controls.size():
		y = _row_controls[d].get_global_rect().position.y
	return Vector2(get_global_rect().position.x - 16.0, y)


# --- Editing ----------------------------------------------------------------

func _label() -> String:
	return title.to_lower()


func add_paint() -> void:
	var new_paint: Dictionary
	if key == "fills":
		new_paint = Paint.solid(DesignNode.DEFAULT_FILL) if _stack.is_empty() else Paint.solid(Color.BLACK, 0.2)
	else:
		new_paint = Paint.solid(Color.BLACK)
	var mixed := _mixed_label.visible
	var fn := func(stack: Array) -> Array:
		if mixed:
			return [new_paint]
		stack.append(new_paint)
		return stack
	state.edit_paints(key, fn, "Add " + _label())


func remove_paint(index: int) -> void:
	var fn := func(stack: Array) -> Array:
		if index < stack.size():
			stack.remove_at(index)
		return stack
	state.edit_paints(key, fn, "Remove " + _label())


func toggle_visible(index: int) -> void:
	var fn := func(stack: Array) -> Array:
		if index < stack.size():
			stack[index]["visible"] = not Paint.is_visible(stack[index])
		return stack
	state.edit_paints(key, fn, "Show/hide " + _label())


## Moves the paint at stack index `from` so it ends up at stack index `to`.
func move_paint(from: int, to: int) -> void:
	if from == to:
		return
	var fn := func(stack: Array) -> Array:
		if from < stack.size():
			var p: Variant = stack.pop_at(from)
			stack.insert(clampi(to, 0, stack.size()), p)
		return stack
	state.edit_paints(key, fn, "Reorder " + _label() + "s")


func set_paint(index: int, paint: Dictionary, action: String, merge := false) -> void:
	if not char_colors.is_empty() and paint.get("type") == Paint.SOLID:
		var c := Paint.get_color(paint)
		char_edited.emit(func(_old: Color): return c, "style", merge)
		return
	var fn := func(stack: Array) -> Array:
		if index < stack.size():
			stack[index] = paint
		return stack
	state.edit_paints(key, fn, action, merge)


func set_color(index: int, color: Color) -> void:
	if index >= _stack.size():
		return
	var p: Dictionary = _stack[index].duplicate(true)
	if p["type"] != Paint.SOLID:
		return
	p["color"] = color.to_html(false)
	if not char_colors.is_empty():
		char_edited.emit(func(old: Color): return Color(color, old.a), "style", false)
		return
	set_paint(index, p, "Change " + _label() + " color")


func begin_live() -> void:
	if not char_colors.is_empty():
		return
	_live_before = state.snapshot(state.get_editable_ids())


## Applies `fn(stack)` to every layer from the state saved by begin_live(),
## without an undo step; commit_live() records one.
func live(fn: Callable) -> void:
	if _live_before.is_empty():
		begin_live()
	for id in _live_before:
		var stack: Array = _live_before[id].get(key, []).duplicate(true)
		var result: Variant = fn.call(stack)
		state.document.set_node_props(id, AppState.with_paints(_live_before[id].duplicate(), key, result if result is Array else stack))


func commit_live(action: String) -> void:
	if _live_before.is_empty():
		return
	var before := _live_before
	_live_before = {}
	state.commit_props(action, before, state.snapshot(before.keys()), true)


func set_opacity(index: int, percent: float, scrubbing: bool) -> void:
	if not char_colors.is_empty():
		var a := clampf(percent / 100.0, 0.0, 1.0)
		char_edited.emit(func(old: Color): return Color(old, a), "scrub" if scrubbing else "style", false)
		return
	var fn := func(stack: Array) -> Array:
		if index < stack.size():
			stack[index]["opacity"] = clampf(percent / 100.0, 0.0, 1.0)
		return stack
	live(fn)
	if not scrubbing:
		commit_live("Change " + _label() + " opacity")


func _set_all(props: Dictionary, action: String) -> void:
	var ids := state.get_editable_ids()
	if not ids.is_empty():
		state.set_props(ids, props, action)


func _on_weight_committed(v: float) -> void:
	if not _live_before.is_empty():
		commit_live("Change stroke weight")
	else:
		_set_all({"stroke_width": maxf(v, 0.0)}, "Change stroke weight")


# --- Rows -------------------------------------------------------------------

class PaintRow extends HBoxContainer:
	var section: PaintSection
	var index := 0
	var paint := {}
	var grip: Control
	var field: PanelContainer
	var chip: PaintChip
	var hex: LineEdit
	var kind: Button
	var opacity: NumberField
	var eye: ToolbarButton
	var remove: ToolbarButton
	## Id of the colour variable bound to this paint, or "".
	var variable := ""

	func _init(p_section: PaintSection) -> void:
		section = p_section
		add_theme_constant_override("separation", 0)
		mouse_filter = MOUSE_FILTER_PASS
		# The grip hangs in the panel's left margin (shown on hover), so the
		# paint field lines up with the other fields of the panel.
		var grip_slot := Control.new()
		grip_slot.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(grip_slot)
		grip = Control.new()
		grip.position = Vector2(-13, 1)
		grip.size = Vector2(12, 26)
		grip.mouse_default_cursor_shape = CURSOR_MOVE
		grip.tooltip_text = "Drag to reorder"
		grip.draw.connect(func():
			if get_global_rect().grow_side(SIDE_LEFT, 14).has_point(get_global_mouse_position()):
				Icons.draw(grip, "grip", Rect2(Vector2(-2, 5), Vector2(16, 16)), UiTheme.TEXT_SECONDARY))
		grip.mouse_entered.connect(grip.queue_redraw)
		grip.mouse_exited.connect(grip.queue_redraw)
		grip.set_drag_forwarding(_drag_data, Callable(), Callable())
		grip_slot.add_child(grip)
		set_drag_forwarding(Callable(), _can_drop, _drop)
		mouse_entered.connect(grip.queue_redraw)
		mouse_exited.connect(grip.queue_redraw)

		field = PanelContainer.new()
		field.size_flags_horizontal = SIZE_EXPAND_FILL
		field.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 5, 2, 1))
		add_child(field)
		var inner := HBoxContainer.new()
		inner.add_theme_constant_override("separation", 2)
		field.add_child(inner)
		chip = PaintChip.new(Vector2(24, 24))
		chip.ignore_opacity = true
		chip.pressed.connect(func(): section.picker_requested.emit(section, index, section.anchor_for(index)))
		inner.add_child(chip)
		hex = LineEdit.new()
		hex.size_flags_horizontal = SIZE_EXPAND_FILL
		hex.custom_minimum_size = Vector2(0, 24)
		hex.select_all_on_focus = true
		hex.flat = true
		hex.text_submitted.connect(func(_t): _commit_hex(); hex.release_focus())
		hex.focus_exited.connect(_commit_hex)
		inner.add_child(hex)
		kind = Button.new()
		kind.flat = true
		kind.focus_mode = FOCUS_NONE
		kind.alignment = HORIZONTAL_ALIGNMENT_LEFT
		kind.size_flags_horizontal = SIZE_EXPAND_FILL
		kind.pressed.connect(func():
			if variable != "":
				section.paint_variable_requested.emit(section, index, section.anchor_for(index))
			else:
				chip.pressed.emit())
		inner.add_child(kind)
		opacity = NumberField.new()
		opacity.min_value = 0.0
		opacity.max_value = 100.0
		opacity.suffix = "%"
		opacity.custom_minimum_size = Vector2(52, 24)
		opacity.size_flags_horizontal = SIZE_SHRINK_END
		opacity.scrub_started.connect(section.begin_live)
		opacity.value_scrubbed.connect(func(v): section.set_opacity(index, v, true))
		opacity.value_committed.connect(func(v): section.set_opacity(index, v, false))
		inner.add_child(opacity)
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(4, 0)
		add_child(gap)
		eye = ToolbarButton.new("eye", "Show/hide", Vector2(24, 24))
		eye.pressed.connect(func(): section.toggle_visible(index))
		add_child(eye)
		remove = ToolbarButton.new("minus", "Remove", Vector2(24, 24))
		remove.pressed.connect(func(): section.remove_paint(index))
		add_child(remove)

	func show_paint(p_index: int, p_paint: Dictionary) -> void:
		index = p_index
		paint = p_paint
		chip.paint = paint
		var solid: bool = paint["type"] == Paint.SOLID
		variable = str(paint.get("variable", ""))
		var v := section.state.document.library.get_variable(variable)
		if v.is_empty():
			variable = ""
		hex.visible = solid and variable == ""
		kind.visible = not hex.visible
		if hex.visible and not hex.has_focus():
			hex.text = _hex_text()
		kind.text = str(v["name"]) if variable != "" else Paint.TYPE_LABELS.get(paint["type"], "")
		kind.tooltip_text = "Colour variable: change or detach" if variable != "" else ""
		if variable != "":
			kind.add_theme_stylebox_override("normal", UiTheme.box(Color(0, 0, 0, 0.06), 4, 6, 2))
		else:
			kind.remove_theme_stylebox_override("normal")
		opacity.set_value(float(paint.get("opacity", 1.0)) * 100.0)
		# Text colours have one row without stack controls.
		var chars := not section.char_colors.is_empty()
		grip.visible = not chars
		eye.visible = not chars
		remove.visible = not chars
		var shown := Paint.is_visible(paint)
		eye.icon_name = "eye" if shown else "eye_off"
		eye.queue_redraw()
		modulate = Color.WHITE
		field.modulate = Color(1, 1, 1, 1.0 if shown else 0.45)
		var locked := section.state.get_editable_ids().is_empty()
		for c in [hex, opacity]:
			c.editable = not locked
		chip.disabled = locked

	func _hex_text() -> String:
		return "Mixed" if section.char_mixed else Paint.get_color(paint).to_html(false).to_upper()

	func _commit_hex() -> void:
		var text := hex.text.strip_edges().trim_prefix("#")
		if paint.get("type") == Paint.SOLID and Color.html_is_valid(text):
			var c := Color.html(text)
			if c.to_html(false) != Paint.get_color(paint).to_html(false) or section.char_mixed:
				section.set_color(index, c)
				return
		if paint.get("type") == Paint.SOLID:
			hex.text = _hex_text()

	func _drag_data(_pos: Vector2) -> Variant:
		var preview := Label.new()
		preview.text = kind.text if kind.visible else "#" + hex.text
		set_drag_preview(preview)
		return {"paint_row": section.key, "index": index, "section": section}

	func _can_drop(_pos: Vector2, data: Variant) -> bool:
		return data is Dictionary and data.get("section") == section

	func _drop(pos: Vector2, data: Variant) -> void:
		# Dropping on the top half puts the paint above this row (higher in
		# the stack), on the bottom half below it.
		var from: int = data["index"]
		var above := pos.y < size.y * 0.5
		var to := index + (1 if above else 0)
		if from < to:
			to -= 1
		section.move_paint(from, to)
