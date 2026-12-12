class_name PrototypePanel
extends VBoxContainer
## The Prototype tab of the right panel.
##
## With nothing selected it lists the page's flow starting points and the
## Present mode settings (device and background). With layers selected it
## shows the flow starting point of a top-level frame, the selection's
## interactions (each row opens an InteractionPopover), and scroll behaviour:
## which way a frame scrolls and whether a layer stays fixed while its frame
## scrolls.
##
## Like the Effects section, several selected layers are edited together
## when their interactions match; otherwise + replaces the mixed lists.

## Present mode was asked for, starting at a frame ("" for the default).
signal present_requested(frame_id: String)

var state: AppState
var popover: InteractionPopover
var _title: Label
var _page_box: VBoxContainer
var _flows_list: VBoxContainer
var _flows_empty: Label
var _device_menu: OptionButton
var _bg_swatch: ColorPickerButton
var _bg_hex: LineEdit
var _bg_before := Color()
var _selection_box: VBoxContainer
var _flow_section: Control
var _flow_add: ToolbarButton
var _flow_rows: VBoxContainer
var _flow_name: LineEdit
var _flow_description: LineEdit
var _interaction_add: ToolbarButton
var _interaction_rows: VBoxContainer
var _interaction_mixed: Label
var _interaction_hint: Label
var _scroll_section: Control
var _overflow_row: Control
var _overflow_menu: OptionButton
var _position_row: Control
var _position_menu: OptionButton
var _refresh_queued := false
var _updating := false
## Set when a refresh was skipped while the panel was hidden.
var _stale := false


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)
	var title_row := MarginContainer.new()
	_margins(title_row, 16, 10, 16, 2)
	_title = Label.new()
	_title.theme_type_variation = "SectionLabel"
	title_row.add_child(_title)
	add_child(title_row)
	_build_page()
	_build_selection()
	popover = InteractionPopover.new()
	popover.panel = self
	add_child(popover)
	state.selection_changed.connect(func(): popover.hide(); _queue_refresh())
	state.document.changed.connect(_queue_refresh)
	_refresh()


# --- Building ---------------------------------------------------------------

static func _margins(c: MarginContainer, l: int, t: int, r: int, b: int) -> void:
	c.add_theme_constant_override("margin_left", l)
	c.add_theme_constant_override("margin_top", t)
	c.add_theme_constant_override("margin_right", r)
	c.add_theme_constant_override("margin_bottom", b)


func _section(parent: Container, title: String, header_button: Control = null) -> VBoxContainer:
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	parent.add_child(outer)
	var margin := MarginContainer.new()
	_margins(margin, 16, 8, 12, 10)
	outer.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 24)
	var label := Label.new()
	label.text = title
	label.theme_type_variation = "SectionLabel"
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(label)
	if header_button:
		header.add_child(header_button)
	box.add_child(header)
	outer.add_child(HSeparator.new())
	box.set_meta("outer", outer)
	return box


static func _option(items: Array, tooltip := "") -> OptionButton:
	var menu := OptionButton.new()
	menu.tooltip_text = tooltip
	menu.focus_mode = FOCUS_NONE
	menu.fit_to_longest_item = false
	menu.size_flags_horizontal = SIZE_EXPAND_FILL
	menu.custom_minimum_size = Vector2(0, 28)
	menu.clip_text = true
	for item in items:
		menu.add_item(item[1])
		menu.set_item_metadata(menu.item_count - 1, item[0])
	return menu


static func select_meta(menu: OptionButton, value: Variant) -> void:
	for i in menu.item_count:
		if menu.get_item_metadata(i) == value:
			menu.select(i)
			return
	menu.select(-1)


static func _caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SecondaryLabel"
	return l


func _labeled(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := _caption(text)
	l.custom_minimum_size = Vector2(64, 0)
	row.add_child(l)
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _build_page() -> void:
	_page_box = VBoxContainer.new()
	_page_box.add_theme_constant_override("separation", 0)
	add_child(_page_box)

	var flows := _section(_page_box, "Flows")
	_flows_empty = _caption("Select a top-level frame and click + under Flow starting point to add a flow.")
	_flows_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_flows_empty.custom_minimum_size = Vector2(150, 0)
	flows.add_child(_flows_empty)
	_flows_list = VBoxContainer.new()
	_flows_list.add_theme_constant_override("separation", 2)
	flows.add_child(_flows_list)

	var device := _section(_page_box, "Device")
	var devices := []
	for d in Prototype.DEVICES:
		var label: String = d[1]
		if d[2] != Vector2.ZERO:
			label = "%s  %d × %d" % [d[1], int(d[2].x), int(d[2].y)]
		devices.append([d[0], label])
	_device_menu = _option(devices, "Device frame for Present mode")
	_device_menu.item_selected.connect(func(i):
		if not _updating:
			state.set_prototype_settings({"device": _device_menu.get_item_metadata(i)}, "Change device"))
	device.add_child(_device_menu)

	var bg := _section(_page_box, "Presentation background")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_bg_swatch = ColorPickerButton.new()
	_bg_swatch.custom_minimum_size = Vector2(24, 24)
	_bg_swatch.flat = true
	_bg_swatch.edit_alpha = false
	_bg_swatch.focus_mode = FOCUS_NONE
	_bg_swatch.pressed.connect(func(): _bg_before = state.document.current_page.prototype_background)
	_bg_swatch.color_changed.connect(func(c): state.document.set_prototype_settings({"background": c.to_html(true)}))
	_bg_swatch.popup_closed.connect(_commit_background_drag)
	row.add_child(_bg_swatch)
	_bg_hex = LineEdit.new()
	_bg_hex.size_flags_horizontal = SIZE_EXPAND_FILL
	_bg_hex.select_all_on_focus = true
	_bg_hex.text_submitted.connect(func(_t): _on_bg_hex(); _bg_hex.release_focus())
	_bg_hex.focus_exited.connect(_on_bg_hex)
	row.add_child(_bg_hex)
	bg.add_child(row)


func _build_selection() -> void:
	_selection_box = VBoxContainer.new()
	_selection_box.add_theme_constant_override("separation", 0)
	add_child(_selection_box)

	_flow_add = ToolbarButton.new("plus", "Add flow starting point", Vector2(24, 24))
	_flow_add.pressed.connect(func():
		var nodes := state.get_selected_nodes()
		if nodes.size() == 1:
			state.add_flow_start(nodes[0].id))
	var flow_box := _section(_selection_box, "Flow starting point", _flow_add)
	_flow_section = flow_box.get_meta("outer")
	_flow_rows = VBoxContainer.new()
	_flow_rows.add_theme_constant_override("separation", 6)
	flow_box.add_child(_flow_rows)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 2)
	var play := ToolbarButton.new("play", "Present this flow", Vector2(28, 28))
	play.pressed.connect(func():
		var nodes := state.get_selected_nodes()
		if nodes.size() == 1:
			present_requested.emit(nodes[0].id))
	name_row.add_child(play)
	_flow_name = LineEdit.new()
	_flow_name.size_flags_horizontal = SIZE_EXPAND_FILL
	_flow_name.select_all_on_focus = true
	_flow_name.tooltip_text = "Flow name"
	_flow_name.text_submitted.connect(func(_t): _commit_flow_name(); _flow_name.release_focus())
	_flow_name.focus_exited.connect(_commit_flow_name)
	name_row.add_child(_flow_name)
	var remove := ToolbarButton.new("minus", "Remove flow starting point", Vector2(28, 28))
	remove.pressed.connect(func():
		var nodes := state.get_selected_nodes()
		if nodes.size() == 1:
			state.remove_flow_start(nodes[0].id))
	name_row.add_child(remove)
	_flow_rows.add_child(name_row)
	_flow_description = LineEdit.new()
	_flow_description.placeholder_text = "Add a description"
	_flow_description.select_all_on_focus = true
	_flow_description.text_submitted.connect(func(_t): _commit_flow_description(); _flow_description.release_focus())
	_flow_description.focus_exited.connect(_commit_flow_description)
	_flow_rows.add_child(_flow_description)

	_interaction_add = ToolbarButton.new("plus", "Add interaction", Vector2(24, 24))
	_interaction_add.pressed.connect(add_interaction)
	var box := _section(_selection_box, "Interactions", _interaction_add)
	_interaction_mixed = _caption("Click + to replace mixed interactions")
	box.add_child(_interaction_mixed)
	_interaction_hint = _caption("Click + or drag the node on the canvas to a frame.")
	_interaction_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_interaction_hint.custom_minimum_size = Vector2(150, 0)
	box.add_child(_interaction_hint)
	_interaction_rows = VBoxContainer.new()
	_interaction_rows.add_theme_constant_override("separation", 2)
	box.add_child(_interaction_rows)

	var scroll_box := _section(_selection_box, "Scroll behavior")
	_scroll_section = scroll_box.get_meta("outer")
	var overflows := []
	for o in Prototype.OVERFLOWS:
		overflows.append([o, Prototype.overflow_label(o)])
	_overflow_menu = _option(overflows, "Which way this frame scrolls when its content is bigger")
	_overflow_menu.item_selected.connect(func(i):
		if not _updating:
			state.set_props(_frame_ids(), {"overflow": _overflow_menu.get_item_metadata(i)}, "Change overflow"))
	_overflow_row = _labeled("Overflow", _overflow_menu)
	scroll_box.add_child(_overflow_row)
	_position_menu = _option([[false, "Scroll with parent"], [true, "Fixed"]], "Whether this layer moves when its frame scrolls")
	_position_menu.item_selected.connect(func(i):
		if not _updating:
			state.set_props(_child_ids(), {"scroll_fixed": _position_menu.get_item_metadata(i)}, "Change scroll position"))
	_position_row = _labeled("Position", _position_menu)
	scroll_box.add_child(_position_row)


# --- Reading ----------------------------------------------------------------

func _frame_ids() -> Array:
	return state.get_selected_nodes().filter(func(n): return n.is_frame() and not n.locked).map(func(n): return n.id)


func _child_ids() -> Array:
	return state.get_selected_nodes().filter(func(n):
		return not n.locked and n.parent_id != "" and state.document.get_parent(n).is_frame()).map(func(n): return n.id)


## The interactions shared by the whole selection, or null when they differ.
func shared_interactions() -> Variant:
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		return []
	var first: Array = nodes[0].interactions
	for n in nodes:
		if n.interactions != first:
			return null
	return first


func get_interaction(index: int) -> Dictionary:
	var list: Variant = shared_interactions()
	if list == null or index < 0 or index >= list.size():
		return {}
	return list[index]


## Id -> name for every layer on the page, the variants Change to can
## show, and the variables, collections and modes (for summaries, menus and
## expressions).
func layer_names() -> Dictionary:
	var out := {}
	for n in state.document.nodes:
		out[n.id] = n.name
	for entry in state.document.get_components():
		var comp: DesignNode = entry["node"]
		if state.document.get_component_set_of(comp) != null:
			out[comp.id] = comp.name
	var lib := state.document.library
	for c in lib.collections:
		out[c["id"]] = c["name"]
		for m in c["modes"]:
			out[m["id"]] = m["name"]
	for v in lib.variables:
		out[v["id"]] = v["name"]
	return out


# --- Refresh ----------------------------------------------------------------

func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_refresh_if_shown.call_deferred()


## While the Design tab is showing, the panel waits until it is shown.
func _refresh_if_shown() -> void:
	if is_visible_in_tree() or not is_inside_tree():
		_refresh()
	else:
		_refresh_queued = false
		_stale = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _stale and is_visible_in_tree() and state:
		_stale = false
		_refresh()


func _refresh() -> void:
	_refresh_queued = false
	if state == null:
		return
	_updating = true
	var nodes := state.get_selected_nodes()
	_page_box.visible = nodes.is_empty()
	_selection_box.visible = not nodes.is_empty()
	if nodes.is_empty():
		_title.text = "Prototype"
		_refresh_page()
	else:
		_title.text = nodes[0].name if nodes.size() == 1 else "%d layers" % nodes.size()
		_refresh_selection(nodes)
	_updating = false
	if popover.visible:
		if get_interaction(popover.index).is_empty():
			popover.hide()
		else:
			popover.refresh()


func _refresh_page() -> void:
	var page := state.document.current_page
	select_meta(_device_menu, page.prototype_device)
	_bg_swatch.color = page.prototype_background
	if not _bg_hex.has_focus():
		_bg_hex.text = page.prototype_background.to_html(false).to_upper()
	var flows := state.get_flows()
	_flows_empty.visible = flows.is_empty()
	var shape := ",".join(flows.map(func(f): return "%s:%s" % [f.id, f.flow_name]))
	if _flows_list.get_meta("shape", "") == shape:
		return
	_flows_list.set_meta("shape", shape)
	for c in _flows_list.get_children():
		c.queue_free()
	for f in flows:
		_flows_list.add_child(_flow_list_row(f))


func _flow_list_row(frame: DesignNode) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.custom_minimum_size = Vector2(0, 28)
	var play := ToolbarButton.new("play", "Present %s" % frame.flow_name, Vector2(28, 28))
	var id := frame.id
	play.pressed.connect(func(): present_requested.emit(id))
	row.add_child(play)
	var name_button := Button.new()
	name_button.flat = true
	name_button.focus_mode = FOCUS_NONE
	name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_button.text = frame.flow_name
	name_button.clip_text = true
	name_button.size_flags_horizontal = SIZE_EXPAND_FILL
	name_button.tooltip_text = "Select %s" % frame.name
	name_button.pressed.connect(func(): state.set_selection([id]))
	row.add_child(name_button)
	return row


func _refresh_selection(nodes: Array) -> void:
	var single: DesignNode = nodes[0] if nodes.size() == 1 else null
	var top_frame := single != null and single.is_frame() and state.document.is_top_level(single)
	_flow_section.visible = top_frame
	if top_frame:
		var is_flow := single.flow_name != ""
		_flow_add.visible = not is_flow
		_flow_rows.visible = is_flow
		if not _flow_name.has_focus():
			_flow_name.text = single.flow_name
		if not _flow_description.has_focus():
			_flow_description.text = single.flow_description
	var editable := nodes.any(func(n): return not n.locked)
	_interaction_add.disabled = not editable
	_interaction_add.queue_redraw()
	var list: Variant = shared_interactions()
	_interaction_mixed.visible = list == null
	var shown: Array = list if list != null else []
	_interaction_hint.visible = list != null and shown.is_empty()
	var names := layer_names()
	var shape := "|".join(shown.map(func(i): return Prototype.summary(i, names)))
	if _interaction_rows.get_meta("shape", "") != shape or _interaction_rows.get_child_count() != shown.size():
		_interaction_rows.set_meta("shape", shape)
		for c in _interaction_rows.get_children():
			c.queue_free()
		for i in shown.size():
			_interaction_rows.add_child(_interaction_row(i, shown[i], names, editable))
	var frames := nodes.filter(func(n): return n.is_frame())
	var children := nodes.filter(func(n): return n.parent_id != "" and state.document.get_parent(n) != null and state.document.get_parent(n).is_frame())
	_overflow_row.visible = frames.size() == nodes.size()
	_position_row.visible = children.size() == nodes.size()
	_scroll_section.visible = _overflow_row.visible or _position_row.visible
	if _overflow_row.visible:
		var values := PropertiesPanel._distinct(frames.map(func(n): return n.overflow))
		select_meta(_overflow_menu, values[0] if values.size() == 1 else null)
	if _position_row.visible:
		var values := PropertiesPanel._distinct(children.map(func(n): return n.scroll_fixed))
		select_meta(_position_menu, values[0] if values.size() == 1 else null)


func _interaction_row(index: int, interaction: Dictionary, names: Dictionary, editable: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.custom_minimum_size = Vector2(0, 28)
	var open := Button.new()
	open.flat = true
	open.focus_mode = FOCUS_NONE
	open.alignment = HORIZONTAL_ALIGNMENT_LEFT
	open.clip_text = true
	open.size_flags_horizontal = SIZE_EXPAND_FILL
	open.text = "      " + Prototype.summary(interaction, names)
	open.tooltip_text = Prototype.summary(interaction, names)
	open.disabled = not editable
	open.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.FIELD, 5, 6, 4))
	open.add_theme_stylebox_override("hover", UiTheme.bordered(UiTheme.FIELD, UiTheme.BORDER.darkened(0.08), 5))
	open.draw.connect(func(): Icons.draw(open, "interaction", Rect2(6, (open.size.y - 14) * 0.5, 14, 14), UiTheme.ACCENT))
	open.pressed.connect(func(): open_interaction(index, row))
	row.add_child(open)
	var remove := ToolbarButton.new("minus", "Remove interaction", Vector2(28, 28))
	remove.disabled = not editable
	remove.pressed.connect(func(): state.remove_interaction(index))
	row.add_child(remove)
	return row


# --- Editing ----------------------------------------------------------------

## Adds an On click interaction (replacing mixed lists) and opens it.
func add_interaction() -> void:
	var list: Variant = shared_interactions()
	if list == null:
		state.edit_interactions(func(_l): return [Prototype.create()], "Add interaction")
	else:
		state.add_interaction(Prototype.create())
	var count: int = 1 if list == null else list.size() + 1
	_refresh()
	if count - 1 < _interaction_rows.get_child_count():
		open_interaction(count - 1, _interaction_rows.get_child(count - 1))


func open_interaction(index: int, anchor: Control) -> void:
	popover.open(index, anchor)


func set_interaction(index: int, interaction: Dictionary, action := "Change interaction") -> void:
	state.set_interaction(index, interaction, action)


func _commit_flow_name() -> void:
	var nodes := state.get_selected_nodes()
	if _updating or nodes.size() != 1 or nodes[0].flow_name == "":
		return
	if _flow_name.text.strip_edges() == "":
		_flow_name.text = nodes[0].flow_name
		return
	state.rename_flow(nodes[0].id, _flow_name.text)


func _commit_flow_description() -> void:
	var nodes := state.get_selected_nodes()
	if _updating or nodes.size() != 1 or nodes[0].flow_name == "" or nodes[0].flow_description == _flow_description.text:
		return
	state.set_props([nodes[0].id], {"flow_description": _flow_description.text}, "Change flow description")


func _commit_background_drag() -> void:
	var now := state.document.current_page.prototype_background
	if now == _bg_before:
		return
	state.document.set_prototype_settings({"background": _bg_before.to_html(true)})
	state.set_prototype_settings({"background": now.to_html(true)}, "Change presentation background")


func _on_bg_hex() -> void:
	if _updating:
		return
	var text := _bg_hex.text.strip_edges().trim_prefix("#")
	if not Color.html_is_valid(text):
		_bg_hex.text = state.document.current_page.prototype_background.to_html(false).to_upper()
		return
	state.set_prototype_settings({"background": Color.html(text).to_html(true)}, "Change presentation background")
