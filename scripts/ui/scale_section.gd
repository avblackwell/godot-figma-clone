class_name ScaleSection
extends VBoxContainer
## The Scale section at the top of the design panel while the Scale tool (K)
## is in use: the selection's width and height, a scale factor and the anchor
## point that stays put. Changing any of them scales the selection
## proportionally, strokes, radii, effects and text sizes included (see
## LayerScaling). Fields can be typed into (a number, or math such as 3/2) or
## scrubbed by dragging their label.

var state: AppState
var width_field: NumberField
var height_field: NumberField
var factor_field: NumberField
var anchor_picker: AnchorPicker
## The anchor point that stays put, one of LayerScaling.ANCHORS.
var anchor := LayerScaling.DEFAULT_ANCHOR
var _before := {}
var _bounds := Rect2()


func _init(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 6)
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 24)
	var label := Label.new()
	label.text = "Scale"
	label.theme_type_variation = "SectionLabel"
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(label)
	add_child(header)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 6)
	fields.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_child(fields)
	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 8)
	width_field = _field("W", "", 0.0, 1.0)
	width_field.tooltip_text = "Width (scales proportionally)"
	height_field = _field("H", "", 0.0, 1.0)
	height_field.tooltip_text = "Height (scales proportionally)"
	size_row.add_child(width_field)
	size_row.add_child(height_field)
	fields.add_child(size_row)
	factor_field = _field("", "scale", LayerScaling.MIN_FACTOR, 0.01)
	factor_field.suffix = "x"
	factor_field.tooltip_text = "Scale factor"
	fields.add_child(factor_field)
	width_field.value_scrubbed.connect(func(v): _scrub(_factor_for(v, true)))
	width_field.value_committed.connect(func(v): _commit(_factor_for(v, true)))
	height_field.value_scrubbed.connect(func(v): _scrub(_factor_for(v, false)))
	height_field.value_committed.connect(func(v): _commit(_factor_for(v, false)))
	factor_field.value_scrubbed.connect(_scrub)
	factor_field.value_committed.connect(_commit)

	anchor_picker = AnchorPicker.new()
	anchor_picker.picked.connect(func(a):
		anchor = a
		anchor_picker.anchor = a
		anchor_picker.queue_redraw())
	body.add_child(anchor_picker)


func _field(label: String, icon: String, min_value: float, step: float) -> NumberField:
	var f := NumberField.new(label, icon)
	f.min_value = min_value
	f.scrub_step = step
	f.scrub_started.connect(_begin_scrub)
	return f


## Shows the selection's size. The factor reads 1x until it is changed.
func refresh() -> void:
	var b := state.get_selection_bounds()
	width_field.set_value(b.size.x)
	height_field.set_value(b.size.y)
	factor_field.set_value(1.0)
	var editable := not state.get_editable_ids().is_empty()
	for f in [width_field, height_field, factor_field]:
		f.editable = editable
		f.queue_redraw()


func _factor_for(value: float, horizontal: bool) -> float:
	var b := _bounds if not _before.is_empty() else state.get_selection_bounds()
	var current := b.size.x if horizontal else b.size.y
	if current <= 0.0:
		# A flat selection scales by its other side.
		return 1.0
	return value / current


func _begin_scrub() -> void:
	var roots := state.get_editable_ids()
	_before = state.snapshot_subtrees(roots)
	_bounds = state.get_selection_bounds()


func _scrub(factor: float) -> void:
	if _before.is_empty() or factor <= 0.0:
		return
	state.apply_live(LayerScaling.scale_snapshot(_before, factor, LayerScaling.anchor_point(_bounds, anchor)))


func _commit(factor: float) -> void:
	if not _before.is_empty():
		var before := _before
		_before = {}
		if factor > 0.0:
			state.apply_live(LayerScaling.scale_snapshot(before, factor, LayerScaling.anchor_point(_bounds, anchor)))
		state.commit_props("Scale", before, state.snapshot(before.keys()), true)
	elif factor > 0.0:
		state.scale_selected(factor, anchor)
	refresh()


## The 3 × 3 anchor picker: the dot that is chosen is the point of the
## selection that stays where it is while scaling.
class AnchorPicker:
	extends Control

	signal picked(anchor: String)

	var anchor := LayerScaling.DEFAULT_ANCHOR
	var _hover := -1

	func _init() -> void:
		custom_minimum_size = Vector2(58, 58)
		mouse_filter = MOUSE_FILTER_STOP
		tooltip_text = "Scale from"
		mouse_exited.connect(func(): _hover = -1; queue_redraw())

	func _cell_at(p: Vector2) -> int:
		if not Rect2(Vector2.ZERO, size).has_point(p):
			return -1
		var col := clampi(int(p.x / (size.x / 3.0)), 0, 2)
		var row := clampi(int(p.y / (size.y / 3.0)), 0, 2)
		return row * 3 + col

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var cell := _cell_at(event.position)
			if cell != _hover:
				_hover = cell
				queue_redraw()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var cell := _cell_at(event.position)
			if cell >= 0:
				picked.emit(LayerScaling.ANCHORS[cell])
				accept_event()

	func _draw() -> void:
		draw_style_box(UiTheme.box(UiTheme.FIELD, 5), Rect2(Vector2.ZERO, size))
		var chosen := LayerScaling.ANCHORS.find(anchor)
		var cell := size / 3.0
		for i in 9:
			var c := Vector2(float(i % 3) + 0.5, float(i / 3) + 0.5) * cell
			if i == chosen:
				draw_rect(Rect2(c - Vector2(4, 4), Vector2(8, 8)), UiTheme.ACCENT)
			elif i == _hover:
				draw_rect(Rect2(c - Vector2(3, 3), Vector2(6, 6)), UiTheme.TEXT_SECONDARY)
			else:
				draw_circle(c, 1.5, UiTheme.TEXT_SECONDARY)
