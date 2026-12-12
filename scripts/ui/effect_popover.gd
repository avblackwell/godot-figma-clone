class_name EffectPopover
extends PopupPanel
## Floating settings for one effect, opened from its row in the Effects
## section and placed beside the design panel. Shadows show position, blur,
## spread and colour (and, for drop shadows, whether the shadow shows behind
## see-through parts of the layer); blurs show the blur amount.

const WIDTH := 240.0

var section: EffectsSection
var index := -1
var _title: MenuButton
var _shadow_box: VBoxContainer
var _fields := {}
var _swatch: ColorPickerButton
var _hex: LineEdit
var _behind: CheckBox
var _updating := false


func _init() -> void:
	wrap_controls = true
	transient = true
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(WIDTH, 0)
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	var header := HBoxContainer.new()
	_title = MenuButton.new()
	_title.flat = true
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.tooltip_text = "Effect type"
	_title.add_theme_font_override("font", _bold_font())
	var popup := _title.get_popup()
	for k in DesignEffect.TYPES.size():
		popup.add_radio_check_item(DesignEffect.label(DesignEffect.TYPES[k]), k)
	popup.id_pressed.connect(func(k): section.set_effect_type(index, DesignEffect.TYPES[k]))
	_title.draw.connect(func():
		var font := _title.get_theme_font("font")
		var fs := _title.get_theme_font_size("font_size")
		var x := 6.0 + font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 6.0
		Icons.draw(_title, "chevron_down", Rect2(x, (_title.size.y - 12) * 0.5, 12, 12), UiTheme.TEXT_SECONDARY))
	header.add_child(_title)
	var close := ToolbarButton.new("close", "Close", Vector2(24, 24))
	close.pressed.connect(hide)
	header.add_child(close)
	root.add_child(header)

	_shadow_box = VBoxContainer.new()
	_shadow_box.add_theme_constant_override("separation", 8)
	root.add_child(_shadow_box)
	_shadow_box.add_child(_caption("Position"))
	_shadow_box.add_child(_pair(_number("x", "X"), _number("y", "Y")))

	root.add_child(_caption("Blur"))
	var blur_row := _pair(_number("blur", "", "fx_blur_amount", 0.0), Control.new())
	blur_row.get_child(1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(blur_row)
	# Spread sits with the other shadow values, after blur.
	var spread_caption := _caption("Spread")
	var spread_row := _pair(_number("spread", "", "fx_spread"), Control.new())
	spread_row.get_child(1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fields["spread"].set_meta("rows", [spread_caption, spread_row])
	root.add_child(spread_caption)
	root.add_child(spread_row)

	var color_caption := _caption("Color")
	root.add_child(color_caption)
	var color_row := HBoxContainer.new()
	color_row.add_theme_constant_override("separation", 6)
	_swatch = ColorPickerButton.new()
	_swatch.custom_minimum_size = Vector2(24, 24)
	_swatch.edit_alpha = false
	_swatch.flat = true
	_swatch.focus_mode = Control.FOCUS_NONE
	_swatch.pressed.connect(func(): section.begin_live())
	_swatch.color_changed.connect(_on_color_live)
	_swatch.popup_closed.connect(func(): section.end_live("Change shadow color"))
	color_row.add_child(_swatch)
	_hex = LineEdit.new()
	_hex.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hex.custom_minimum_size = Vector2(0, 26)
	_hex.select_all_on_focus = true
	_hex.text_submitted.connect(func(_t): _on_hex(); _hex.release_focus())
	_hex.focus_exited.connect(_on_hex)
	color_row.add_child(_hex)
	var opacity := _number("opacity", "", "opacity", 0.0, "%")
	opacity.max_value = 100.0
	opacity.custom_minimum_size = Vector2(70, 26)
	opacity.size_flags_horizontal = Control.SIZE_SHRINK_END
	color_row.add_child(opacity)
	root.add_child(color_row)
	_swatch.set_meta("rows", [color_caption, color_row])

	_behind = CheckBox.new()
	_behind.text = "Show behind transparent areas"
	_behind.focus_mode = Control.FOCUS_NONE
	_behind.toggled.connect(func(on):
		if not _updating:
			section.set_values(index, {"show_behind": on}, "Change shadow"))
	root.add_child(_behind)


static func _bold_font() -> Font:
	var bold := FontVariation.new()
	bold.base_font = UiTheme.ui_font()
	bold.variation_embolden = 0.55
	return bold


func _caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SecondaryLabel"
	return l


func _pair(a: Control, b: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(a)
	row.add_child(b)
	return row


func _number(key: String, label: String, icon := "", min_value := -1.0e7, suffix := "") -> NumberField:
	var f := NumberField.new(label, icon)
	f.min_value = min_value
	f.suffix = suffix
	f.scrub_started.connect(func(): section.begin_live())
	f.value_scrubbed.connect(func(v): section.live_values(index, _values_for(key, v)))
	f.value_committed.connect(func(v):
		if _updating:
			return
		if section._live_before.is_empty():
			section.set_values(index, _values_for(key, v), "Change effect " + key)
		else:
			section.live_values(index, _values_for(key, v))
			section.end_live("Change effect " + key))
	_fields[key] = f
	return f


func _values_for(key: String, v: float) -> Dictionary:
	if key == "opacity":
		var c := DesignEffect.color_of(section.get_effect(index))
		c.a = clampf(v / 100.0, 0.0, 1.0)
		return {"color": c.to_html(true)}
	return {key: v}


## Shows the settings of effect `p_index` beside the design panel, level with
## `anchor` (its row).
func open(p_index: int, anchor: Control) -> void:
	index = p_index
	refresh()
	var host := get_parent() as Control
	var panel_left := host.get_global_rect().position.x
	var y := anchor.get_global_rect().position.y if anchor else host.get_global_rect().position.y
	var vp_size := host.get_viewport_rect().size
	var min_size := get_contents_minimum_size()
	var pos := Vector2(panel_left - WIDTH - 40, y - 8)
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vp_size.y - min_size.y - 8.0))
	popup(Rect2i(Vector2i(pos), Vector2i(0, 0)))
	reset_size()


func refresh() -> void:
	var e := section.get_effect(index)
	if e.is_empty():
		hide()
		return
	_updating = true
	var t: String = e["type"]
	var shadow := DesignEffect.is_shadow(t)
	_title.text = DesignEffect.label(t)
	_title.queue_redraw()
	var popup := _title.get_popup()
	for k in DesignEffect.TYPES.size():
		popup.set_item_checked(k, DesignEffect.TYPES[k] == t)
	_shadow_box.visible = shadow
	for c in _fields["spread"].get_meta("rows"):
		c.visible = shadow
	for c in _swatch.get_meta("rows"):
		c.visible = shadow
	_behind.visible = t == DesignEffect.DROP_SHADOW
	_fields["blur"].set_value(float(e["blur"]))
	if shadow:
		_fields["x"].set_value(float(e["x"]))
		_fields["y"].set_value(float(e["y"]))
		_fields["spread"].set_value(float(e["spread"]))
		var c := DesignEffect.color_of(e)
		_swatch.color = Color(c, 1.0)
		if not _hex.has_focus():
			_hex.text = c.to_html(false).to_upper()
		_fields["opacity"].set_value(c.a * 100.0)
		_behind.set_pressed_no_signal(bool(e["show_behind"]))
	_updating = false
	reset_size.call_deferred()


func _on_color_live(color: Color) -> void:
	var old := DesignEffect.color_of(section.get_effect(index))
	section.live_values(index, {"color": Color(color, old.a).to_html(true)})


func _on_hex() -> void:
	if _updating or not visible:
		return
	var text := _hex.text.strip_edges().trim_prefix("#")
	if not Color.html_is_valid(text):
		refresh()
		return
	var old := DesignEffect.color_of(section.get_effect(index))
	var picked := Color.html(text)
	# A typed 8-digit colour sets the opacity too.
	var alpha := picked.a if text.length() == 8 else old.a
	section.set_values(index, {"color": Color(picked, alpha).to_html(true)}, "Change shadow color")
