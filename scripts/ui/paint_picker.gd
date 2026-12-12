class_name PaintPicker
extends Window
## The paint editor that opens from a fill or stroke swatch. It floats next
## to the design panel and stays open while you work on the canvas (so the
## gradient handles there can be dragged) until it is closed, Escape is
## pressed or the selection changes.
##
## From the top: the blend mode of the paint, the paint type (Solid,
## Gradient or Image), then for colours: the gradient kind with flip and
## rotate, the stop strip, a colour picker for the solid colour or the
## selected stop, hex and opacity, and a list of stops; for images: the scale
## mode, tile scale, rotation, a preview, buttons to replace the image or
## adjust its crop, and sliders for exposure, contrast, saturation,
## temperature, tint, highlights and shadows (which, like colours, edit the
## paint itself). Colour changes come out as a whole new paint through
## paint_changed; image settings come out as their own signals, since some
## depend on each layer's size. PropertiesPanel turns both into edits.

signal paint_changed(paint: Dictionary)
## The selected gradient stop changed (by click or because stops moved).
signal stop_focused(index: int)
signal image_mode_selected(mode: String)
signal image_scale_committed(percent: float)
signal image_rotate_requested
signal image_choose_requested
signal image_crop_requested
## An adjustment slider started a change: the next paint_changed begins a
## new undo step, and the ones after it while dragging merge into it.
signal adjust_started

const WIDTH := 248

var paint := {}
var stop := 0
## Whether the Image tab is offered (fills of layers that can hold images).
var allow_image := true:
	set(v):
		allow_image = v
		if _image_tab:
			_image_tab.visible = v
var _box: VBoxContainer
var _blend_button: ToolbarButton
var _blend_menu: BlendMenu
var _solid_tab: ToolbarButton
var _gradient_tab: ToolbarButton
var _image_tab: ToolbarButton
var _color_page: VBoxContainer
var _image_page: VBoxContainer
var _image_mode: OptionButton
var _image_scale: NumberField
var _image_preview: TextureRect
var _image_empty: Label
var _image_choose: Button
var _image_crop: Button
var _adjust_box: VBoxContainer
var _adjust_reset: ToolbarButton
## Adjustment key -> AdjustmentSlider / value Label.
var _adjust_sliders := {}
var _adjust_values := {}
var _gradient_row: HBoxContainer
var _kind: OptionButton
var _bar: GradientBar
var _picker: ColorPicker
var _hex: LineEdit
var _alpha: NumberField
var _stops_box: VBoxContainer
var _stop_rows: VBoxContainer
var _updating := false


func _init() -> void:
	title = "Paint"
	borderless = true
	transient = true
	unresizable = true
	wrap_controls = true
	visible = false
	min_size = Vector2i(WIDTH, 0)
	UiTheme.round_window(self)

	var panel := PanelContainer.new()
	# The picker is its own window, which would cut a shadow off square at
	# its edges: a slightly stronger outline stands in for it.
	var frame_style := UiTheme.floating(UiTheme.PANEL, UiTheme.POPOVER_RADIUS, 0.0)
	frame_style.shadow_size = 0
	frame_style.border_color = Color(0, 0, 0, 0.14)
	panel.add_theme_stylebox_override("panel", frame_style)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 0)
	_box.custom_minimum_size = Vector2(WIDTH, 0)
	panel.add_child(_box)

	var header := _row(_box, 12, 8, 6, 6)
	var tab := Label.new()
	tab.text = "Custom"
	tab.theme_type_variation = "SectionLabel"
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(tab)
	_blend_button = ToolbarButton.new("blend", "Blend mode", Vector2(24, 24))
	_blend_button.pressed.connect(func(): _blend_menu.open(str(paint.get("blend", Paint.BLEND_NORMAL)), Vector2(position) + _blend_button.get_global_rect().end))
	header.add_child(_blend_button)
	var close := ToolbarButton.new("close", "Close", Vector2(24, 24))
	close.pressed.connect(hide)
	header.add_child(close)
	_blend_menu = BlendMenu.new(false)
	_blend_menu.blend_chosen.connect(func(b): _set_key("blend", b))
	add_child(_blend_menu)
	_box.add_child(HSeparator.new())

	var types := _row(_box, 10, 8, 10, 4)
	types.add_theme_constant_override("separation", 2)
	_solid_tab = ToolbarButton.new("paint_solid", "Solid", Vector2(28, 28))
	_solid_tab.soft_active = true
	_solid_tab.pressed.connect(func(): _change_type(Paint.SOLID))
	types.add_child(_solid_tab)
	_gradient_tab = ToolbarButton.new("paint_gradient", "Gradient", Vector2(28, 28))
	_gradient_tab.soft_active = true
	_gradient_tab.pressed.connect(func():
		if not Paint.is_gradient(paint):
			_change_type(Paint.LINEAR))
	types.add_child(_gradient_tab)
	_image_tab = ToolbarButton.new("image", "Image", Vector2(28, 28))
	_image_tab.soft_active = true
	_image_tab.pressed.connect(func(): _change_type(Paint.IMAGE))
	types.add_child(_image_tab)

	_color_page = VBoxContainer.new()
	_color_page.add_theme_constant_override("separation", 0)
	_box.add_child(_color_page)
	_build_image_page()

	_gradient_row = _row(_color_page, 12, 4, 10, 4)
	_kind = OptionButton.new()
	_kind.focus_mode = Control.FOCUS_NONE
	_kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kind.tooltip_text = "Gradient type"
	for t in Paint.GRADIENT_TYPES:
		_kind.add_item(Paint.TYPE_LABELS[t])
	_kind.item_selected.connect(func(i): _change_type(Paint.GRADIENT_TYPES[i]))
	_gradient_row.add_child(_kind)
	var flip := ToolbarButton.new("flip", "Flip gradient", Vector2(26, 26))
	flip.pressed.connect(_flip)
	_gradient_row.add_child(flip)
	var rotate := ToolbarButton.new("rotate", "Rotate 90°", Vector2(26, 26))
	rotate.pressed.connect(_rotate)
	_gradient_row.add_child(rotate)

	var bar_row := _margin(_color_page, 12, 6, 12, 2)
	_bar = GradientBar.new()
	_bar.stops_changed.connect(_on_bar_stops)
	_bar.stop_selected.connect(_focus_stop)
	bar_row.add_child(_bar)

	var picker_row := _margin(_color_page, 12, 6, 12, 4)
	_picker = ColorPicker.new()
	_picker.edit_alpha = false
	_picker.presets_visible = false
	_picker.color_modes_visible = false
	_picker.sliders_visible = false
	_picker.hex_visible = false
	_picker.can_add_swatches = false
	_picker.add_theme_constant_override("sv_width", WIDTH - 24 - 30)
	_picker.add_theme_constant_override("sv_height", 150)
	_picker.color_changed.connect(_on_picker_color)
	picker_row.add_child(_picker)

	var hex_row := _row(_color_page, 12, 2, 12, 10)
	_hex = LineEdit.new()
	_hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hex.custom_minimum_size = Vector2(0, 26)
	_hex.select_all_on_focus = true
	_hex.text_submitted.connect(func(_t): _on_hex(); _hex.release_focus())
	_hex.focus_exited.connect(_on_hex)
	hex_row.add_child(_hex)
	_alpha = _percent_field()
	_alpha.value_scrubbed.connect(_on_alpha)
	_alpha.value_committed.connect(_on_alpha)
	hex_row.add_child(_alpha)

	_stops_box = VBoxContainer.new()
	_stops_box.add_theme_constant_override("separation", 0)
	_color_page.add_child(_stops_box)
	_stops_box.add_child(HSeparator.new())
	var stops_header := _row(_stops_box, 12, 6, 6, 2)
	var stops_label := Label.new()
	stops_label.text = "Stops"
	stops_label.theme_type_variation = "SectionLabel"
	stops_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stops_header.add_child(stops_label)
	var add := ToolbarButton.new("plus", "Add stop", Vector2(24, 24))
	add.pressed.connect(_add_stop)
	stops_header.add_child(add)
	var list_margin := _margin(_stops_box, 12, 2, 6, 10)
	_stop_rows = VBoxContainer.new()
	_stop_rows.add_theme_constant_override("separation", 4)
	list_margin.add_child(_stop_rows)

	close_requested.connect(hide)
	window_input.connect(_on_window_input)


func _build_image_page() -> void:
	_image_page = VBoxContainer.new()
	_image_page.add_theme_constant_override("separation", 0)
	_box.add_child(_image_page)
	var row := _row(_image_page, 12, 4, 10, 6)
	_image_mode = OptionButton.new()
	_image_mode.focus_mode = Control.FOCUS_NONE
	_image_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_image_mode.tooltip_text = "Image scale mode"
	for m in ImagePaint.MODES:
		_image_mode.add_item(ImagePaint.MODE_LABELS[m])
	_image_mode.item_selected.connect(func(i): image_mode_selected.emit(ImagePaint.MODES[i]))
	row.add_child(_image_mode)
	_image_scale = NumberField.new("", "tile_scale")
	_image_scale.suffix = "%"
	_image_scale.min_value = ImagePaint.MIN_TILE_SCALE * 100.0
	_image_scale.max_value = 10000.0
	_image_scale.custom_minimum_size = Vector2(76, 26)
	_image_scale.size_flags_horizontal = Control.SIZE_SHRINK_END
	_image_scale.tooltip_text = "Tile scale"
	_image_scale.value_committed.connect(func(v): image_scale_committed.emit(v))
	row.add_child(_image_scale)
	var rotate := ToolbarButton.new("rotate", "Rotate 90°", Vector2(26, 26))
	rotate.pressed.connect(func(): image_rotate_requested.emit())
	row.add_child(rotate)

	var frame_margin := _margin(_image_page, 12, 2, 12, 6)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 6, 0, 0))
	frame.custom_minimum_size = Vector2(WIDTH - 24, 150)
	_image_preview = TextureRect.new()
	_image_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(_image_preview)
	_image_empty = Label.new()
	_image_empty.text = "No image yet"
	_image_empty.theme_type_variation = "SecondaryLabel"
	_image_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_image_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	frame.add_child(_image_empty)
	frame_margin.add_child(frame)

	var buttons := _row(_image_page, 12, 0, 12, 12)
	_image_choose = _action("Choose image…")
	_image_choose.pressed.connect(func(): image_choose_requested.emit())
	buttons.add_child(_image_choose)
	_image_crop = _action("Adjust crop")
	_image_crop.tooltip_text = "Move and scale the image inside the layer (or double-click the layer)"
	_image_crop.pressed.connect(func(): image_crop_requested.emit())
	buttons.add_child(_image_crop)
	_build_adjustments()


func _build_adjustments() -> void:
	_adjust_box = VBoxContainer.new()
	_adjust_box.add_theme_constant_override("separation", 0)
	_image_page.add_child(_adjust_box)
	_adjust_box.add_child(HSeparator.new())
	var header := _row(_adjust_box, 12, 6, 6, 2)
	var title_label := Label.new()
	title_label.text = "Adjustments"
	title_label.theme_type_variation = "SectionLabel"
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)
	_adjust_reset = ToolbarButton.new("reset", "Reset adjustments", Vector2(24, 24))
	_adjust_reset.pressed.connect(func():
		adjust_started.emit()
		paint.erase("filters")
		_emit()
		_show_adjustments())
	header.add_child(_adjust_reset)
	var list := _margin(_adjust_box, 12, 0, 12, 10)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	list.add_child(rows)
	for key in ImagePaint.ADJUSTMENTS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var label := Label.new()
		label.text = ImagePaint.ADJUSTMENT_LABELS[key]
		label.custom_minimum_size = Vector2(78, 0)
		row.add_child(label)
		var slider := AdjustmentSlider.new()
		slider.edit_started.connect(func(): adjust_started.emit())
		slider.value_changed.connect(_on_adjust.bind(key))
		row.add_child(slider)
		var value := Label.new()
		value.theme_type_variation = "SecondaryLabel"
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.custom_minimum_size = Vector2(30, 0)
		row.add_child(value)
		rows.add_child(row)
		_adjust_sliders[key] = slider
		_adjust_values[key] = value


func _show_adjustments() -> void:
	var filters := Paint.get_filters(paint)
	for key in ImagePaint.ADJUSTMENTS:
		var v := float(filters.get(key, 0.0))
		_adjust_sliders[key].set_value(v)
		_adjust_values[key].text = str(roundi(v * 100.0))
	_adjust_reset.disabled = filters.is_empty()


func _on_adjust(v: float, key: String) -> void:
	var filters := Paint.get_filters(paint)
	filters[key] = v
	filters = ImagePaint.normalize_filters(filters)
	if filters.is_empty():
		paint.erase("filters")
	else:
		paint["filters"] = filters
	_adjust_values[key].text = str(roundi(v * 100.0))
	_adjust_reset.disabled = filters.is_empty()
	_emit()


func _action(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.FIELD, 5, 8, 5))
	return b


func _row(parent: Control, l: int, t: int, r: int, b: int) -> HBoxContainer:
	var m := _margin(parent, l, t, r, b)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	m.add_child(row)
	return row


func _margin(parent: Control, l: int, t: int, r: int, b: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t)
	m.add_theme_constant_override("margin_right", r)
	m.add_theme_constant_override("margin_bottom", b)
	parent.add_child(m)
	return m


func _percent_field() -> NumberField:
	var f := NumberField.new("", "opacity")
	f.min_value = 0.0
	f.max_value = 100.0
	f.suffix = "%"
	f.custom_minimum_size = Vector2(70, 26)
	f.size_flags_horizontal = Control.SIZE_SHRINK_END
	return f


func _on_window_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		hide()
		set_input_as_handled()


# --- Showing ----------------------------------------------------------------

## Opens the picker for `p_paint` with its top-right corner at `anchor`
## (screen position), kept inside the window.
func open(p_paint: Dictionary, p_stop: int, anchor: Vector2, image_info := {}) -> void:
	show_paint(p_paint, p_stop, image_info)
	reset_size()
	var host := get_parent().get_viewport().get_visible_rect().size if get_parent() else Vector2(1280, 800)
	var pos := anchor - Vector2(size.x + 8, 0)
	pos.y = clampf(pos.y, 8.0, maxf(8.0, host.y - size.y - 8.0))
	pos.x = maxf(8.0, pos.x)
	position = Vector2i(pos)
	show()


## Shows `p_paint` without moving the picker (after undo, canvas edits...).
## `image_info` carries {"texture"} for image paints.
func show_paint(p_paint: Dictionary, p_stop: int, image_info := {}) -> void:
	paint = p_paint.duplicate(true)
	var gradient := Paint.is_gradient(paint)
	var image := Paint.is_image(paint)
	stop = clampi(p_stop, 0, paint.get("stops", []).size() - 1) if gradient else 0
	_updating = true
	_solid_tab.active = paint.get("type") == Paint.SOLID
	_gradient_tab.active = gradient
	_image_tab.active = image
	_image_tab.visible = allow_image or image
	_color_page.visible = not image
	_image_page.visible = image
	if image:
		var tex: Texture2D = image_info.get("texture")
		var mode := str(paint.get("mode", ImagePaint.MODE_FILL))
		_image_preview.texture = tex
		_image_empty.visible = tex == null
		_image_mode.select(ImagePaint.MODES.find(mode))
		_image_mode.disabled = tex == null
		_image_scale.visible = mode == ImagePaint.MODE_TILE
		_image_scale.set_value(float(paint.get("scale", 1.0)) * 100.0)
		_image_crop.visible = tex != null
		_image_choose.text = "Choose image…" if tex == null else "Replace image…"
		_adjust_box.visible = tex != null
		_show_adjustments()
		_updating = false
		reset_size.call_deferred()
		return
	_gradient_row.visible = gradient
	_bar.get_parent().visible = gradient
	_stops_box.visible = gradient
	if gradient:
		_kind.select(Paint.GRADIENT_TYPES.find(paint["type"]))
		_bar.set_stops(paint["stops"], stop)
		_rebuild_stop_rows()
	var c := _current_color()
	if not _picker.has_focus():
		_picker.color = Color(c, 1.0)
	if not _hex.has_focus():
		_hex.text = c.to_html(false).to_upper()
	_alpha.set_value(c.a * 100.0)
	_updating = false
	reset_size.call_deferred()


## Colour being edited: the solid colour (alpha = paint opacity) or the
## selected stop (alpha = stop opacity).
func _current_color() -> Color:
	if Paint.is_gradient(paint):
		var s: Dictionary = paint["stops"][stop]
		return Color(Paint.to_color(s["color"]), float(s["opacity"]))
	return Color(Paint.get_color(paint), float(paint.get("opacity", 1.0)))


func _rebuild_stop_rows() -> void:
	for c in _stop_rows.get_children():
		c.queue_free()
	for i in paint["stops"].size():
		var s: Dictionary = paint["stops"][i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var pos := NumberField.new()
		pos.min_value = 0.0
		pos.max_value = 100.0
		pos.suffix = "%"
		pos.custom_minimum_size = Vector2(52, 26)
		pos.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		pos.set_value(float(s["position"]) * 100.0)
		pos.value_committed.connect(_on_stop_position.bind(i))
		row.add_child(pos)
		var chip := PaintChip.new(Vector2(26, 26))
		chip.paint = Paint.solid(Paint.to_color(s["color"]), float(s["opacity"]))
		chip.tooltip_text = "Select stop"
		chip.pressed.connect(_focus_stop.bind(i))
		row.add_child(chip)
		var hex := Label.new()
		hex.text = Paint.to_color(s["color"]).to_html(false).to_upper()
		hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if i == stop:
			hex.add_theme_color_override("font_color", UiTheme.ACCENT)
		row.add_child(hex)
		var pct := Label.new()
		pct.text = "%d%%" % roundi(float(s["opacity"]) * 100.0)
		row.add_child(pct)
		var remove := ToolbarButton.new("minus", "Remove stop", Vector2(24, 24))
		remove.disabled = paint["stops"].size() <= 2
		remove.pressed.connect(_remove_stop.bind(i))
		row.add_child(remove)
		_stop_rows.add_child(row)


# --- Editing ----------------------------------------------------------------

func _emit() -> void:
	paint_changed.emit(paint.duplicate(true))


func _set_key(key: String, value: Variant) -> void:
	paint[key] = value
	_emit()


func _change_type(type: String) -> void:
	if paint.get("type") == type:
		return
	paint = Paint.convert_to(paint, type)
	if type == Paint.IMAGE:
		# The panel fills in an image (or asks for one) and shows the result.
		_emit()
		return
	stop = 0
	_emit()
	show_paint(paint, stop)


func _flip() -> void:
	for s in paint["stops"]:
		s["position"] = 1.0 - float(s["position"])
	Paint.sort_stops(paint["stops"])
	stop = paint["stops"].size() - 1 - stop
	_emit()
	show_paint(paint, stop)


## Turns the gradient 90° clockwise around its start (or centre).
func _rotate() -> void:
	var h := Paint.get_handles(paint)
	var rot := func(v: Vector2) -> Vector2: return h[0] + Vector2(-(v - h[0]).y, (v - h[0]).x)
	if paint["type"] == Paint.LINEAR:
		# Linear gradients turn around their middle, which keeps them in the box.
		var mid := (h[0] + h[1]) * 0.5
		var r := func(v: Vector2) -> Vector2: return mid + Vector2(-(v - mid).y, (v - mid).x)
		h = PackedVector2Array([r.call(h[0]), r.call(h[1]), r.call(h[2])])
	else:
		h = PackedVector2Array([h[0], rot.call(h[1]), rot.call(h[2])])
	paint["handles"] = Paint.handles_to_array(h)
	_emit()


func _focus_stop(i: int) -> void:
	stop = i
	stop_focused.emit(i)
	show_paint(paint, stop)


func _on_bar_stops(stops: Array, selected: int) -> void:
	paint["stops"] = stops
	var changed := selected != stop
	stop = selected
	_emit()
	if changed:
		stop_focused.emit(stop)
	show_paint(paint, stop)


func _apply_color(c: Color, keep_alpha: bool) -> void:
	if Paint.is_gradient(paint):
		var s: Dictionary = paint["stops"][stop]
		s["color"] = c.to_html(false)
		if not keep_alpha:
			s["opacity"] = c.a
	else:
		paint["color"] = c.to_html(false)
		if not keep_alpha:
			paint["opacity"] = c.a
	_emit()


func _on_picker_color(c: Color) -> void:
	if _updating:
		return
	_apply_color(c, true)
	_updating = true
	if not _hex.has_focus():
		_hex.text = c.to_html(false).to_upper()
	if Paint.is_gradient(paint):
		_bar.set_stops(paint["stops"], stop)
		_rebuild_stop_rows()
	_updating = false


func _on_hex() -> void:
	if _updating:
		return
	var text := _hex.text.strip_edges().trim_prefix("#")
	if Color.html_is_valid(text) and Color.html(text).to_html(false) != _current_color().to_html(false):
		_apply_color(Color.html(text), true)
	show_paint(paint, stop)


func _on_alpha(v: float) -> void:
	if _updating:
		return
	var c := _current_color()
	c.a = clampf(v / 100.0, 0.0, 1.0)
	_apply_color(c, false)
	if Paint.is_gradient(paint):
		_updating = true
		_bar.set_stops(paint["stops"], stop)
		_updating = false


func _add_stop() -> void:
	var stops: Array = paint["stops"]
	# Halfway between the selected stop and its neighbour, like a click there.
	var a := float(stops[stop]["position"])
	var b := float(stops[stop + 1]["position"]) if stop + 1 < stops.size() else float(stops[maxi(stop - 1, 0)]["position"])
	stop = Paint.add_stop(paint, (a + b) * 0.5)
	_emit()
	stop_focused.emit(stop)
	show_paint(paint, stop)


func _remove_stop(i: int) -> void:
	if paint["stops"].size() <= 2:
		return
	paint["stops"].remove_at(i)
	stop = clampi(stop if stop < i else stop - 1, 0, paint["stops"].size() - 1)
	_emit()
	stop_focused.emit(stop)
	show_paint(paint, stop)


func _on_stop_position(v: float, i: int) -> void:
	if _updating or i >= paint["stops"].size():
		return
	var s: Dictionary = paint["stops"][i]
	s["position"] = clampf(v / 100.0, 0.0, 1.0)
	var selected: Dictionary = paint["stops"][stop]
	Paint.sort_stops(paint["stops"])
	stop = paint["stops"].find(selected)
	_emit()
	show_paint.call_deferred(paint, stop)
