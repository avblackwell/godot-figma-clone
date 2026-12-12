class_name LocalStylesSection
extends VBoxContainer
## The design panel's Variables and Styles sections, shown when nothing is
## selected: a button that opens the variables window, then the file's text,
## colour and effect styles, grouped by name. Click a style to edit it,
## right-click for Edit, Duplicate and Delete, and use + to add a style.

signal variables_requested
signal edit_requested(style_id: String, anchor: Vector2)

const ORDER := [DesignLibrary.KIND_TEXT, DesignLibrary.KIND_PAINT, DesignLibrary.KIND_EFFECT]

var state: AppState
var _variables_button: Button
var _lists := {}
var _menu: PopupMenu
var _menu_style := ""
var _refresh_queued := false


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)
	var vbox := _section("Variables")
	_variables_button = Button.new()
	_variables_button.focus_mode = FOCUS_NONE
	_variables_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_variables_button.flat = true
	_variables_button.custom_minimum_size = Vector2(0, 28)
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = 26
	_variables_button.add_theme_stylebox_override("normal", sb)
	var hover := UiTheme.box(UiTheme.HOVER, 5)
	hover.content_margin_left = 26
	_variables_button.add_theme_stylebox_override("hover", hover)
	_variables_button.add_theme_stylebox_override("pressed", hover)
	_variables_button.draw.connect(func(): Icons.draw(_variables_button, "variable", Rect2(4, 6, 16, 16), UiTheme.TEXT))
	_variables_button.pressed.connect(func(): variables_requested.emit())
	vbox.add_child(_variables_button)

	var styles_box := _section("Styles")
	for kind in ORDER:
		var head := HBoxContainer.new()
		var label := Label.new()
		label.text = DesignLibrary.kind_label(kind) + " styles"
		label.theme_type_variation = "SecondaryLabel"
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		head.add_child(label)
		var add := ToolbarButton.new("plus", "Create %s style" % DesignLibrary.kind_label(kind).to_lower(), Vector2(24, 24))
		add.pressed.connect(func():
			var key: String = {DesignLibrary.KIND_TEXT: "text_style_id", DesignLibrary.KIND_EFFECT: "effect_style_id"}.get(kind, "fill_style_id")
			var id := state.create_style(key)
			_open_editor.call_deferred(id))
		head.add_child(add)
		styles_box.add_child(head)
		var list := VBoxContainer.new()
		list.add_theme_constant_override("separation", 0)
		styles_box.add_child(list)
		_lists[kind] = list

	_menu = PopupMenu.new()
	_menu.add_item("Edit style", 0)
	_menu.add_item("Duplicate style", 1)
	_menu.add_separator()
	_menu.add_item("Delete style", 2)
	_menu.id_pressed.connect(_on_menu)
	add_child(_menu)
	state.document.library_changed.connect(_queue_refresh)
	refresh()


func _section(title: String) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	margin.add_child(box)
	var header := Label.new()
	header.text = title
	header.theme_type_variation = "SectionLabel"
	header.custom_minimum_size = Vector2(0, 24)
	header.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(header)
	add_child(HSeparator.new())
	return box


func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		refresh.call_deferred()


## Style ids listed for `kind`, in order, for tests.
func get_listed(kind: String) -> Array:
	var out := []
	for row in _lists[kind].get_children():
		if row.has_meta("style_id"):
			out.append(row.get_meta("style_id"))
	return out


func refresh() -> void:
	_refresh_queued = false
	var lib := state.document.library
	var count := lib.variables.size()
	_variables_button.text = "Local variables" if count == 0 else "Local variables · %d" % count
	for kind in ORDER:
		var list: VBoxContainer = _lists[kind]
		for c in list.get_children():
			list.remove_child(c)
			c.queue_free()
		var styles := lib.styles_of(kind)
		if styles.is_empty():
			var none := Label.new()
			none.text = "None yet"
			none.theme_type_variation = "SecondaryLabel"
			none.custom_minimum_size = Vector2(0, 22)
			list.add_child(none)
			continue
		var groups := []
		for st in styles:
			var g := DesignLibrary.group_name(st["name"])
			if not groups.has(g):
				groups.append(g)
		for g in groups:
			if g != "":
				var gl := Label.new()
				gl.text = g
				gl.theme_type_variation = "SecondaryLabel"
				gl.custom_minimum_size = Vector2(0, 22)
				list.add_child(gl)
			for st in styles:
				if DesignLibrary.group_name(st["name"]) == g:
					list.add_child(_row(st, g != ""))


func _row(st: Dictionary, indented: bool) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.text = DesignLibrary.leaf_name(st["name"])
	b.tooltip_text = str(st["name"]) + ("\n" + str(st["description"]) if str(st["description"]) != "" else "")
	b.custom_minimum_size = Vector2(0, 28)
	var pad := 38 if indented else 26
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = pad
	b.add_theme_stylebox_override("normal", sb)
	var hover := UiTheme.box(UiTheme.HOVER, 5)
	hover.content_margin_left = pad
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.set_meta("style_id", st["id"])
	var id: String = st["id"]
	b.draw.connect(func():
		var cur := state.document.library.get_style(id)
		if not cur.is_empty():
			LibraryPicker.draw_style_preview(b, cur, Rect2(pad - 22, 6, 16, 16), state.document))
	b.pressed.connect(func(): _open_editor(id))
	b.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
			_menu_style = id
			_menu.reset_size()
			_menu.popup(Rect2i(Vector2i(b.get_screen_position() + e.position), Vector2i.ZERO)))
	return b


func _open_editor(id: String) -> void:
	if id == "":
		return
	var y := get_global_rect().position.y
	for kind in ORDER:
		for row in _lists[kind].get_children():
			if row.get_meta("style_id", "") == id:
				y = row.get_global_rect().position.y
	edit_requested.emit(id, Vector2(get_global_rect().position.x, y))


func _on_menu(item: int) -> void:
	match item:
		0:
			_open_editor(_menu_style)
		1:
			state.duplicate_style(_menu_style)
		2:
			state.delete_style(_menu_style)
