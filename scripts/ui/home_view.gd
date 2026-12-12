class_name HomeView
extends Control
## The Home tab: start a new file, open one, or pick a recent file.

signal new_requested
signal open_requested
signal file_chosen(path: String)

const CARD_SIZE := Vector2(232, 196)

var _grid: HFlowContainer
var _empty: Label


func _init() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _ready() -> void:
	var bg := Panel.new()
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(bg)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	margin.add_theme_constant_override("margin_top", 36)
	margin.add_theme_constant_override("margin_bottom", 36)
	scroll.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 20)
	margin.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "Recent files"
	title.theme_type_variation = "SectionLabel"
	title.add_theme_font_size_override("font_size", 18)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	var open := Button.new()
	open.text = "Open file…"
	open.focus_mode = FOCUS_NONE
	open.add_theme_stylebox_override("normal", UiTheme.bordered(UiTheme.PANEL, UiTheme.BORDER, 6))
	open.pressed.connect(func(): open_requested.emit())
	header.add_child(open)
	var create := Button.new()
	create.text = "New design file"
	create.focus_mode = FOCUS_NONE
	for state_name in ["normal", "hover", "pressed"]:
		create.add_theme_stylebox_override(state_name, UiTheme.box(UiTheme.ACCENT if state_name == "normal" else UiTheme.ACCENT.darkened(0.1), 6, 12, 6))
	for color_name in ["font_color", "font_hover_color", "font_pressed_color"]:
		create.add_theme_color_override(color_name, Color.WHITE)
	create.pressed.connect(func(): new_requested.emit())
	header.add_child(create)
	box.add_child(header)

	_empty = Label.new()
	_empty.theme_type_variation = "SecondaryLabel"
	_empty.text = "Files you open or save show up here."
	box.add_child(_empty)
	_grid = HFlowContainer.new()
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 16)
	box.add_child(_grid)
	refresh()


func refresh() -> void:
	if _grid == null:
		return
	for child in _grid.get_children():
		child.queue_free()
	var files := RecentFiles.list()
	_empty.visible = files.is_empty()
	for path in files:
		_grid.add_child(_card(path))


func _card(path: String) -> Control:
	var card := Button.new()
	card.custom_minimum_size = CARD_SIZE
	card.focus_mode = FOCUS_NONE
	card.tooltip_text = path
	card.add_theme_stylebox_override("normal", UiTheme.bordered(UiTheme.PANEL, UiTheme.BORDER, 8))
	card.add_theme_stylebox_override("hover", UiTheme.bordered(UiTheme.PANEL, UiTheme.ACCENT, 8, 2))
	card.add_theme_stylebox_override("pressed", UiTheme.bordered(UiTheme.PANEL, UiTheme.ACCENT, 8, 2))
	card.pressed.connect(func(): file_chosen.emit(path))
	var thumb := DocThumbnail.new()
	thumb.mouse_filter = MOUSE_FILTER_IGNORE
	thumb.position = Vector2(8, 8)
	thumb.size = Vector2(CARD_SIZE.x - 16, CARD_SIZE.y - 60)
	thumb.load_file(path)
	card.add_child(thumb)
	var title_label := Label.new()
	title_label.text = path.get_file().get_basename()
	title_label.theme_type_variation = "SectionLabel"
	title_label.position = Vector2(12, CARD_SIZE.y - 46)
	title_label.size = Vector2(CARD_SIZE.x - 24, 18)
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(title_label)
	var where := Label.new()
	where.text = path.get_base_dir()
	where.theme_type_variation = "SecondaryLabel"
	where.position = Vector2(12, CARD_SIZE.y - 27)
	where.size = Vector2(CARD_SIZE.x - 24, 16)
	where.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	where.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(where)
	return card
