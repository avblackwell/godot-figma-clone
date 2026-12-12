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
	margin.add_theme_constant_override("margin_top", 32)
	margin.add_theme_constant_override("margin_bottom", 40)
	scroll.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	margin.add_child(box)

	# Start something: a new file or one from disk.
	box.add_child(_heading("Start"))
	_spacer(box, 12)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 16)
	actions.add_theme_constant_override("v_separation", 16)
	actions.add_child(_action_tile("plus", "New design file", "Blank canvas in a new tab", true, func(): new_requested.emit()))
	actions.add_child(_action_tile("folder", "Open file…", "A design file on your computer", false, func(): open_requested.emit()))
	box.add_child(actions)

	_spacer(box, 36)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	var title := _heading("Recent files")
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	box.add_child(header)
	_spacer(box, 12)
	_empty = Label.new()
	_empty.theme_type_variation = "SecondaryLabel"
	_empty.text = "Files you open or save show up here."
	box.add_child(_empty)
	_grid = HFlowContainer.new()
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 16)
	box.add_child(_grid)
	refresh()


func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SectionLabel"
	l.add_theme_font_size_override("font_size", 14)
	return l


func _spacer(parent: Control, height: float) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	parent.add_child(c)


## A wide button with an icon square, a title and a line of description.
func _action_tile(icon_name: String, title: String, description: String, primary: bool, action: Callable) -> Button:
	var tile := Button.new()
	tile.custom_minimum_size = Vector2(CARD_SIZE.x, 64)
	tile.focus_mode = FOCUS_NONE
	tile.add_theme_stylebox_override("normal", UiTheme.bordered(UiTheme.PANEL, UiTheme.BORDER, 8))
	tile.add_theme_stylebox_override("hover", UiTheme.bordered(UiTheme.HOVER, UiTheme.BORDER, 8))
	tile.add_theme_stylebox_override("pressed", UiTheme.bordered(UiTheme.SELECTED, UiTheme.BORDER, 8))
	tile.add_theme_stylebox_override("hover_pressed", UiTheme.bordered(UiTheme.SELECTED, UiTheme.BORDER, 8))
	tile.pressed.connect(action)
	var badge := Control.new()
	badge.mouse_filter = MOUSE_FILTER_IGNORE
	badge.position = Vector2(12, 14)
	badge.size = Vector2(36, 36)
	badge.draw.connect(func():
		var bg := UiTheme.ACCENT if primary else UiTheme.FIELD
		badge.draw_style_box(UiTheme.box(bg, 8), Rect2(Vector2.ZERO, badge.size))
		Icons.draw(badge, icon_name, Rect2(Vector2(10, 10), Vector2(16, 16)), Color.WHITE if primary else UiTheme.TEXT))
	tile.add_child(badge)
	var name_label := Label.new()
	name_label.text = title
	name_label.theme_type_variation = "SectionLabel"
	name_label.position = Vector2(60, 13)
	name_label.size = Vector2(CARD_SIZE.x - 72, 18)
	name_label.mouse_filter = MOUSE_FILTER_IGNORE
	tile.add_child(name_label)
	var info := Label.new()
	info.text = description
	info.theme_type_variation = "SecondaryLabel"
	info.position = Vector2(60, 33)
	info.size = Vector2(CARD_SIZE.x - 72, 16)
	info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.mouse_filter = MOUSE_FILTER_IGNORE
	tile.add_child(info)
	return tile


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
	card.add_theme_stylebox_override("hover_pressed", UiTheme.bordered(UiTheme.PANEL, UiTheme.ACCENT, 8, 2))
	card.pressed.connect(func(): file_chosen.emit(path))
	# The preview fills the top of the card on a grey ground, with a hairline
	# above the name, as file cards in browser design tools do.
	var preview_height := CARD_SIZE.y - 56
	var ground := Panel.new()
	ground.mouse_filter = MOUSE_FILTER_IGNORE
	ground.position = Vector2(1, 1)
	ground.size = Vector2(CARD_SIZE.x - 2, preview_height - 1)
	var ground_style := UiTheme.box(UiTheme.FIELD, 0, 0, 0)
	ground_style.corner_radius_top_left = 7
	ground_style.corner_radius_top_right = 7
	ground_style.border_color = UiTheme.BORDER
	ground_style.border_width_bottom = 1
	ground.add_theme_stylebox_override("panel", ground_style)
	card.add_child(ground)
	var thumb := DocThumbnail.new()
	thumb.mouse_filter = MOUSE_FILTER_IGNORE
	thumb.position = Vector2(16, 12)
	thumb.size = Vector2(CARD_SIZE.x - 32, preview_height - 24)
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
