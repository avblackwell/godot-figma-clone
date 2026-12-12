class_name AssetsPanel
extends VBoxContainer
## The Assets tab of the left panel: every main component in the file,
## grouped by page, with a small preview. Drag a component onto the canvas to
## place an instance, double-click to place one in the middle of the view, or
## right-click for more.

const THUMB := 40.0

var state: AppState
## Called with a component id to place an instance (set by the workspace).
var insert_handler: Callable
## Called with a component id to select its main component.
var go_to_handler: Callable
var _list: VBoxContainer
var _search: LineEdit
var _hint: Label
var _filter := ""
var _menu: PopupMenu
var _menu_id := ""
var _rebuild_timer: Timer
var _thumbs := {}


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)
	var header := MarginContainer.new()
	header.add_theme_constant_override("margin_left", 16)
	header.add_theme_constant_override("margin_top", 10)
	header.add_theme_constant_override("margin_bottom", 6)
	header.add_theme_constant_override("margin_right", 12)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	header.add_child(box)
	var title := Label.new()
	title.text = "Assets"
	title.theme_type_variation = "SectionLabel"
	box.add_child(title)
	_search = LineEdit.new()
	_search.placeholder_text = "Search assets"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(t):
		_filter = t.strip_edges().to_lower()
		rebuild())
	box.add_child(_search)
	add_child(header)

	_hint = Label.new()
	_hint.theme_type_variation = "SecondaryLabel"
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var hint_margin := MarginContainer.new()
	hint_margin.add_theme_constant_override("margin_left", 16)
	hint_margin.add_theme_constant_override("margin_right", 16)
	hint_margin.add_child(_hint)
	add_child(hint_margin)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	scroll.add_child(_list)

	_menu = PopupMenu.new()
	_menu.add_item("Insert instance", 0)
	_menu.add_item(Commands.label("go_to_main"), 1)
	_menu.id_pressed.connect(func(id):
		if id == 0 and insert_handler.is_valid():
			insert_handler.call(_menu_id)
		elif id == 1 and go_to_handler.is_valid():
			go_to_handler.call(_menu_id))
	add_child(_menu)

	_rebuild_timer = Timer.new()
	_rebuild_timer.one_shot = true
	_rebuild_timer.wait_time = 0.25
	_rebuild_timer.timeout.connect(rebuild)
	add_child(_rebuild_timer)
	state.document.changed.connect(_queue_rebuild)
	visibility_changed.connect(func():
		if is_visible_in_tree():
			rebuild())
	rebuild()


func _queue_rebuild() -> void:
	if is_visible_in_tree() and is_inside_tree():
		_rebuild_timer.start()


## Component ids listed right now, in order (for tests).
func get_listed_ids() -> Array:
	var out := []
	for row in _list.get_children():
		if row.has_meta("component_id"):
			out.append(row.get_meta("component_id"))
	return out


func rebuild() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var shown := 0
	var total := 0
	var thumbs := {}
	for page in state.document.pages:
		# A component set is one entry; its variants are not listed apart.
		var comps := page.nodes.filter(func(n): return n.is_component_set() or (n.is_component() and not (page.by_id.has(n.parent_id) and page.by_id[n.parent_id].is_component_set())))
		total += comps.size()
		comps = comps.filter(func(n): return _filter == "" or n.name.to_lower().contains(_filter))
		if comps.is_empty():
			continue
		comps.sort_custom(func(a, b): return a.name.naturalnocasecmp_to(b.name) < 0)
		var section := Label.new()
		section.text = page.name
		section.theme_type_variation = "SecondaryLabel"
		var section_margin := MarginContainer.new()
		section_margin.add_theme_constant_override("margin_left", 16)
		section_margin.add_theme_constant_override("margin_top", 6)
		section_margin.add_theme_constant_override("margin_bottom", 2)
		section_margin.add_child(section)
		_list.add_child(section_margin)
		for comp in comps:
			var key := _thumb_key(page, comp)
			var tex: Texture2D = _thumbs.get(key)
			if tex == null:
				tex = _render_thumb(page, comp)
			thumbs[key] = tex
			_list.add_child(_make_row(comp, tex))
			shown += 1
	_thumbs = thumbs
	if total == 0:
		_hint.text = "Components in this file show up here. Select layers and press %s to make one." % Commands.shortcut_text("create_component")
	elif shown == 0:
		_hint.text = "No components match \"%s\"." % _filter
	else:
		_hint.text = ""
	_hint.get_parent().visible = _hint.text != ""


func _thumb_key(page: DesignPage, comp: DesignNode) -> String:
	var data: Array = state.document.with_page(page, func():
		var out := []
		for id in [comp.id] + state.document.get_descendant_ids(comp.id):
			out.append(state.document.get_node_by_id(id).to_dict())
		return out)
	return JSON.stringify(data).md5_text()


func _render_thumb(page: DesignPage, comp: DesignNode) -> Texture2D:
	var target: Dictionary = state.document.with_page(page, func(): return DesignExporter.layer_target(state.document, comp))
	var bounds: Rect2 = target["bounds"]
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return null
	var scale := minf(THUMB * 2.0 / maxf(bounds.size.x, bounds.size.y), 4.0)
	var img := DesignExporter.render_image(target, scale)
	return ImageTexture.create_from_image(img) if img else null


func _make_row(comp: DesignNode, tex: Texture2D) -> Control:
	var row := AssetRow.new(self, comp.id, comp.name, tex)
	row.icon_name = "component_set" if comp.is_component_set() else "component"
	row.set_meta("component_id", comp.id)
	return row


func row_activated(id: String) -> void:
	if insert_handler.is_valid():
		insert_handler.call(id)


func row_menu(id: String, screen_position: Vector2) -> void:
	_menu_id = id
	_menu.reset_size()
	_menu.popup(Rect2i(Vector2i(screen_position), Vector2i.ZERO))


class AssetRow extends Control:
	var panel: AssetsPanel
	var component_id := ""
	var label := ""
	var thumb: Texture2D
	var _hovered := false
	var icon_name := "component"

	func _init(p_panel: AssetsPanel, id: String, p_label: String, tex: Texture2D) -> void:
		panel = p_panel
		component_id = id
		label = p_label
		thumb = tex
		custom_minimum_size = Vector2(0, THUMB + 12)
		mouse_filter = MOUSE_FILTER_STOP
		tooltip_text = "%s\nDrag onto the canvas or double-click to place an instance" % p_label
		mouse_entered.connect(func(): _hovered = true; queue_redraw())
		mouse_exited.connect(func(): _hovered = false; queue_redraw())

	func _draw() -> void:
		var r := Rect2(Vector2(6, 2), size - Vector2(12, 4))
		if _hovered:
			draw_style_box(UiTheme.box(UiTheme.HOVER, 5), r)
		var tile := Rect2(Vector2(14, 6), Vector2(THUMB, THUMB))
		draw_style_box(UiTheme.bordered(UiTheme.FIELD, UiTheme.BORDER, 4), tile)
		if thumb:
			var ts := Vector2(thumb.get_size())
			var k := minf((THUMB - 6) / ts.x, (THUMB - 6) / ts.y)
			var shown := ts * k
			draw_texture_rect(thumb, Rect2(tile.get_center() - shown * 0.5, shown), false)
		else:
			Icons.draw(self, icon_name, tile.grow(-12), UiTheme.COMPONENT)
		var font := get_theme_font("font", "Label")
		var fs := get_theme_font_size("font_size", "Label")
		var x := tile.end.x + 10
		Icons.draw(self, icon_name, Rect2(Vector2(x, (size.y - 12) * 0.5), Vector2(12, 12)), UiTheme.COMPONENT)
		var y := (size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(x + 18, y), label, HORIZONTAL_ALIGNMENT_LEFT, size.x - x - 30, fs, UiTheme.TEXT)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
				accept_event()
				panel.row_activated(component_id)
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				accept_event()
				panel.row_menu(component_id, get_screen_transform() * event.position)

	func _get_drag_data(_at_position: Vector2) -> Variant:
		var preview := Label.new()
		preview.text = label
		preview.add_theme_color_override("font_color", UiTheme.COMPONENT)
		set_drag_preview(preview)
		return {"type": "design_component", "id": component_id}
