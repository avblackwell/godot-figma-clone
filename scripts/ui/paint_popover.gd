class_name PaintPopover
extends PopupPanel
## The fill editor that opens from the fill swatch: a Solid / Image switch,
## a colour picker for solid fills, and for image fills the scale mode
## (Fill, Fit, Crop, Tile), tile scale, rotation and a button to choose a
## different image. It only reports what the user did; PropertiesPanel turns
## that into document edits.

signal color_changed(color: Color)
signal type_selected(kind: String)
signal mode_selected(mode: String)
signal tile_scale_committed(percent: float)
signal rotate_requested
signal choose_requested
signal crop_requested

const KIND_SOLID := "solid"
const KIND_IMAGE := "image"

var picker: ColorPicker
var _solid_tab: Button
var _image_tab: Button
var _solid_page: Control
var _image_page: Control
var _mode: OptionButton
var _scale: NumberField
var _preview: TextureRect
var _empty_label: Label
var _choose: Button
var _crop: Button
var _kind := KIND_SOLID


func _init() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.custom_minimum_size = Vector2(240, 0)
	add_child(box)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 2)
	var group := ButtonGroup.new()
	_solid_tab = _tab("Solid", group)
	_image_tab = _tab("Image", group)
	_solid_tab.pressed.connect(func(): type_selected.emit(KIND_SOLID))
	_image_tab.pressed.connect(func(): type_selected.emit(KIND_IMAGE))
	tabs.add_child(_solid_tab)
	tabs.add_child(_image_tab)
	box.add_child(tabs)

	picker = ColorPicker.new()
	picker.edit_alpha = false
	picker.presets_visible = false
	picker.color_changed.connect(func(c): color_changed.emit(c))
	_solid_page = picker
	box.add_child(picker)

	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	_image_page = page
	box.add_child(page)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_mode = OptionButton.new()
	_mode.focus_mode = Control.FOCUS_NONE
	_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode.tooltip_text = "Image scale mode"
	for m in ImagePaint.MODES:
		_mode.add_item(ImagePaint.MODE_LABELS[m])
	_mode.item_selected.connect(func(i): mode_selected.emit(ImagePaint.MODES[i]))
	row.add_child(_mode)
	_scale = NumberField.new("", "tile_scale")
	_scale.suffix = "%"
	_scale.min_value = ImagePaint.MIN_TILE_SCALE * 100.0
	_scale.max_value = 10000.0
	_scale.custom_minimum_size = Vector2(76, 28)
	_scale.size_flags_horizontal = Control.SIZE_SHRINK_END
	_scale.tooltip_text = "Tile scale"
	_scale.value_committed.connect(func(v): tile_scale_committed.emit(v))
	row.add_child(_scale)
	var rotate := ToolbarButton.new("rotate", "Rotate 90°", Vector2(28, 28))
	rotate.pressed.connect(func(): rotate_requested.emit())
	row.add_child(rotate)
	page.add_child(row)

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.FIELD, 6, 0, 0))
	frame.custom_minimum_size = Vector2(240, 160)
	_preview = TextureRect.new()
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(_preview)
	_empty_label = Label.new()
	_empty_label.text = "No image yet"
	_empty_label.theme_type_variation = "SecondaryLabel"
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	frame.add_child(_empty_label)
	page.add_child(frame)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	_choose = _action("Choose image…")
	_choose.pressed.connect(func(): choose_requested.emit())
	buttons.add_child(_choose)
	_crop = _action("Adjust crop")
	_crop.tooltip_text = "Move and scale the image inside the layer (or double-click the layer)"
	_crop.pressed.connect(func(): crop_requested.emit())
	buttons.add_child(_crop)
	page.add_child(buttons)
	_show_kind(KIND_SOLID)


func _tab(text: String, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.focus_mode = Control.FOCUS_NONE
	return b


func _action(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.FIELD, 5, 8, 5))
	return b


func get_kind() -> String:
	return _kind


## Shows the Solid or Image page without emitting anything.
func show_solid(color: Color) -> void:
	_show_kind(KIND_SOLID)
	picker.color = Color(color, 1.0)


func show_image(texture: Texture2D, mode: String, tile_scale: float, mixed_mode := false) -> void:
	_show_kind(KIND_IMAGE)
	_preview.texture = texture
	_empty_label.visible = texture == null
	_mode.select(-1 if mixed_mode else ImagePaint.MODES.find(mode))
	_scale.visible = mode == ImagePaint.MODE_TILE and not mixed_mode
	_scale.set_value(tile_scale * 100.0)
	_crop.visible = texture != null
	_mode.disabled = texture == null
	_choose.text = "Choose image…" if texture == null else "Replace image…"


func _show_kind(kind: String) -> void:
	_kind = kind
	_solid_tab.set_pressed_no_signal(kind == KIND_SOLID)
	_image_tab.set_pressed_no_signal(kind == KIND_IMAGE)
	_solid_page.visible = kind == KIND_SOLID
	_image_page.visible = kind == KIND_IMAGE
	reset_size.call_deferred()
