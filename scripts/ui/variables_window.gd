class_name VariablesWindow
extends Window
## The variables window: collections on the left, and for the chosen
## collection a table with one row per variable and one column per mode.
##
## Click + Create variable to add a colour, number, string or boolean
## variable; click a name to rename it; edit a value in place (colour
## swatches open a picker). Right-click a variable for Duplicate and Delete,
## a value to make it an alias of another variable, and a mode's header to
## rename it, make it the default or delete it. + beside the last mode adds
## one. Collections are added with + and renamed or deleted from their
## right-click menu. Every change is one undo step.

const NAME_WIDTH := 200.0
const MODE_WIDTH := 170.0

var state: AppState
var collection_id := ""
var _collections: VBoxContainer
var _title: Label
var _table: VBoxContainer
var _empty: Label
var _create_menu: MenuButton
var _menu: PopupMenu
var _menu_target := {}
var _rename_dialog: AcceptDialog
var _rename_edit: LineEdit
var _rename_apply: Callable
var _refresh_queued := false


func _init(p_state: AppState) -> void:
	state = p_state
	title = "Variables"
	visible = false
	transient = true
	exclusive = false
	wrap_controls = false
	size = Vector2i(840, 460)
	min_size = Vector2i(520, 280)
	close_requested.connect(hide)
	UiTheme.round_window(self)

	var bg := PanelContainer.new()
	bg.add_theme_stylebox_override("panel", UiTheme.window_body())
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 0)
	bg.add_child(split)

	# Collections.
	var side := PanelContainer.new()
	side.custom_minimum_size = Vector2(180, 0)
	var side_style := UiTheme.box(UiTheme.FIELD, 0, 10, 10)
	side_style.corner_radius_bottom_left = UiTheme.POPOVER_RADIUS
	side.add_theme_stylebox_override("panel", side_style)
	split.add_child(side)
	var side_box := VBoxContainer.new()
	side_box.add_theme_constant_override("separation", 4)
	side.add_child(side_box)
	var side_head := HBoxContainer.new()
	var side_title := Label.new()
	side_title.text = "Collections"
	side_title.theme_type_variation = "SectionLabel"
	side_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_head.add_child(side_title)
	var add_collection := ToolbarButton.new("plus", "Create collection", Vector2(24, 24))
	add_collection.pressed.connect(func(): collection_id = state.create_collection())
	side_head.add_child(add_collection)
	side_box.add_child(side_head)
	_collections = VBoxContainer.new()
	_collections.add_theme_constant_override("separation", 0)
	side_box.add_child(_collections)

	# Table.
	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 0)
	split.add_child(main)
	var head := MarginContainer.new()
	for side_name in ["left", "right"]:
		head.add_theme_constant_override("margin_" + side_name, 12)
	head.add_theme_constant_override("margin_top", 8)
	head.add_theme_constant_override("margin_bottom", 8)
	main.add_child(head)
	_title = Label.new()
	_title.theme_type_variation = "SectionLabel"
	head.add_child(_title)
	main.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(scroll)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_top", 4)
	scroll.add_child(pad)
	_table = VBoxContainer.new()
	_table.add_theme_constant_override("separation", 0)
	pad.add_child(_table)
	_empty = Label.new()
	_empty.theme_type_variation = "SecondaryLabel"
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	main.add_child(_empty)
	main.add_child(HSeparator.new())
	var foot := MarginContainer.new()
	foot.add_theme_constant_override("margin_left", 8)
	foot.add_theme_constant_override("margin_top", 4)
	foot.add_theme_constant_override("margin_bottom", 6)
	main.add_child(foot)
	_create_menu = MenuButton.new()
	_create_menu.text = "+  Create variable"
	_create_menu.flat = true
	_create_menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for i in DesignLibrary.TYPES.size():
		_create_menu.get_popup().add_item(DesignLibrary.type_label(DesignLibrary.TYPES[i]), i)
	_create_menu.get_popup().id_pressed.connect(func(i): create_variable(DesignLibrary.TYPES[i]))
	foot.add_child(_create_menu)

	_menu = PopupMenu.new()
	_menu.id_pressed.connect(_on_menu)
	add_child(_menu)
	_rename_dialog = AcceptDialog.new()
	_rename_dialog.title = "Rename"
	_rename_edit = LineEdit.new()
	_rename_edit.custom_minimum_size = Vector2(220, 0)
	_rename_dialog.add_child(_rename_edit)
	_rename_dialog.register_text_enter(_rename_edit)
	_rename_dialog.confirmed.connect(func():
		if _rename_apply.is_valid():
			_rename_apply.call(_rename_edit.text))
	add_child(_rename_dialog)
	state.document.library_changed.connect(_queue_refresh)


func open() -> void:
	refresh()
	if not visible:
		var host := get_parent().get_viewport().get_visible_rect().size if get_parent() else Vector2(1280, 800)
		position = Vector2i(((host - Vector2(size)) * 0.5).max(Vector2(8, 8)))
	show()
	grab_focus()


func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_deferred_refresh.call_deferred()


func _deferred_refresh() -> void:
	_refresh_queued = false
	if visible:
		refresh()


## Creates a variable of `type` in the open collection (and a collection
## first when there is none). Returns its id.
func create_variable(type: String) -> String:
	if state.document.library.get_collection(collection_id).is_empty():
		collection_id = state.create_collection()
	return state.create_variable(collection_id, type)


func refresh() -> void:
	var lib := state.document.library
	if lib.get_collection(collection_id).is_empty():
		collection_id = str(lib.collections[0]["id"]) if not lib.collections.is_empty() else ""
	# Collections list.
	for c in _collections.get_children():
		_collections.remove_child(c)
		c.queue_free()
	for c in lib.collections:
		var b := Button.new()
		b.text = str(c["name"])
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size = Vector2(0, 28)
		var on: bool = c["id"] == collection_id
		b.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.ACCENT_SOFT if on else Color(0, 0, 0, 0), 5))
		b.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.ACCENT_SOFT if on else UiTheme.HOVER, 5))
		b.add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.ACCENT_SOFT, 5))
		var cid: String = c["id"]
		b.pressed.connect(func():
			collection_id = cid
			refresh())
		b.gui_input.connect(func(e): _context(e, b, {"collection": cid}, [["Rename", 10], ["Delete collection", 11]]))
		_collections.add_child(b)

	for c in _table.get_children():
		_table.remove_child(c)
		c.queue_free()
	var col := lib.get_collection(collection_id)
	_title.text = str(col.get("name", "Variables"))
	_empty.visible = col.is_empty() or lib.variables_in(collection_id).is_empty()
	_empty.text = "No collections yet. Create a variable to start one." if col.is_empty() else "No variables in this collection yet."
	if col.is_empty():
		return
	_table.add_child(_header_row(col))
	var vars := lib.variables_in(collection_id)
	var groups := []
	for v in vars:
		var g := DesignLibrary.group_name(v["name"])
		if not groups.has(g):
			groups.append(g)
	for g in groups:
		if g != "":
			var gl := Label.new()
			gl.text = g
			gl.theme_type_variation = "SectionLabel"
			gl.custom_minimum_size = Vector2(0, 30)
			gl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			_table.add_child(gl)
		for v in vars:
			if DesignLibrary.group_name(v["name"]) == g:
				_table.add_child(_variable_row(col, v))


func _cell(width: float) -> HBoxContainer:
	var c := HBoxContainer.new()
	c.custom_minimum_size = Vector2(width, 32)
	c.add_theme_constant_override("separation", 4)
	return c


func _header_row(col: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	var name_cell := _cell(NAME_WIDTH)
	var l := Label.new()
	l.text = "Name"
	l.theme_type_variation = "SecondaryLabel"
	name_cell.add_child(l)
	row.add_child(name_cell)
	for i in col["modes"].size():
		var m: Dictionary = col["modes"][i]
		var cell := _cell(MODE_WIDTH)
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = str(m["name"]) + ("  (default)" if i == 0 and col["modes"].size() > 1 else "")
		b.tooltip_text = "Right-click for mode options"
		b.add_theme_color_override("font_color", UiTheme.TEXT_SECONDARY)
		var mid: String = m["id"]
		var items := [["Rename mode", 20]]
		if i > 0:
			items.append(["Make default", 21])
		if col["modes"].size() > 1:
			items.append(["Delete mode", 22])
		b.gui_input.connect(func(e): _context(e, b, {"mode": mid}, items))
		b.pressed.connect(func(): _ask_rename(str(m["name"]), func(t): state.rename_mode(collection_id, mid, t)))
		cell.add_child(b)
		row.add_child(cell)
	var add := ToolbarButton.new("plus", "Add mode", Vector2(28, 28))
	add.pressed.connect(func(): state.add_mode(collection_id))
	row.add_child(add)
	return row


func _variable_row(col: Dictionary, v: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	row.set_meta("variable_id", v["id"])
	var vid: String = v["id"]
	var name_cell := _cell(NAME_WIDTH)
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(18, 32)
	icon.draw.connect(func(): Icons.draw(icon, "var_" + str(v["type"]), Rect2(0, 9, 14, 14), UiTheme.TEXT_SECONDARY))
	name_cell.add_child(icon)
	var name_edit := LineEdit.new()
	name_edit.flat = true
	name_edit.text = DesignLibrary.leaf_name(v["name"])
	name_edit.tooltip_text = str(v["name"]) + "\nUse “/” in a name to group variables.\nRight-click for more."
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.select_all_on_focus = true
	name_edit.context_menu_enabled = false
	var full := str(v["name"])
	var commit_name := func(t: String):
		t = t.strip_edges()
		if t == "":
			return
		var g := DesignLibrary.group_name(full)
		var new_name := t if t.contains("/") or g == "" else g + "/" + t
		if new_name != full:
			state.update_variable(vid, {"name": new_name}, "Rename variable")
	name_edit.text_submitted.connect(func(t):
		commit_name.call(t)
		name_edit.release_focus())
	name_edit.focus_exited.connect(func(): commit_name.call(name_edit.text))
	name_edit.gui_input.connect(func(e): _context(e, name_edit, {"variable": vid}, [["Duplicate variable", 30], ["Delete variable", 31]]))
	name_cell.add_child(name_edit)
	row.add_child(name_cell)
	for m in col["modes"]:
		var cell := _cell(MODE_WIDTH)
		_value_editor(cell, v, str(m["id"]))
		row.add_child(cell)
	return row


## Fills `cell` with an editor for variable `v`'s value in mode `mode`.
func _value_editor(cell: HBoxContainer, v: Dictionary, mode: String) -> void:
	var lib := state.document.library
	var vid: String = v["id"]
	var raw: Variant = lib.raw_value(vid, mode)
	var target := {"variable": vid, "value_mode": mode}
	var alias_items := [["Make alias of…", 40]]
	if raw is Dictionary:
		alias_items.append(["Remove alias", 41])
	if raw is Dictionary and raw.has("alias"):
		var other := lib.get_variable(str(raw["alias"]))
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.text = str(other.get("name", "Missing variable"))
		b.tooltip_text = "Alias. Click to change or remove."
		b.add_theme_stylebox_override("normal", UiTheme.box(Color(0, 0, 0, 0.06), 4, 6, 2))
		b.pressed.connect(func(): _open_menu(b, target, alias_items))
		cell.add_child(b)
		return
	match str(v["type"]):
		DesignLibrary.TYPE_COLOR:
			var c := DesignLibrary.to_color(raw)
			var swatch := ColorPickerButton.new()
			swatch.color = c
			swatch.custom_minimum_size = Vector2(24, 24)
			swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			swatch.focus_mode = Control.FOCUS_NONE
			swatch.color_changed.connect(func(nc): state.set_variable_value(vid, mode, nc, true))
			cell.add_child(swatch)
			var hex := _value_line(cell, c.to_html(c.a < 1.0).to_upper(), func(t):
				var s: String = t.strip_edges().trim_prefix("#")
				if Color.html_is_valid(s):
					state.set_variable_value(vid, mode, Color.html(s)))
			hex.gui_input.connect(func(e): _context(e, hex, target, alias_items))
		DesignLibrary.TYPE_NUMBER:
			var e := _value_line(cell, NumberField.format_number(float(raw), 3), func(t):
				var expr := Expression.new()
				if expr.parse(t) == OK:
					var r: Variant = expr.execute()
					if not expr.has_execute_failed() and (r is float or r is int):
						state.set_variable_value(vid, mode, float(r)))
			e.gui_input.connect(func(ev): _context(ev, e, target, alias_items))
		DesignLibrary.TYPE_STRING:
			var e := _value_line(cell, str(raw), func(t): state.set_variable_value(vid, mode, t))
			e.gui_input.connect(func(ev): _context(ev, e, target, alias_items))
		_:
			var check := CheckBox.new()
			check.button_pressed = bool(raw)
			check.text = "true" if bool(raw) else "false"
			check.focus_mode = Control.FOCUS_NONE
			check.toggled.connect(func(on): state.set_variable_value(vid, mode, on))
			check.gui_input.connect(func(ev): _context(ev, check, target, alias_items))
			cell.add_child(check)


func _value_line(cell: HBoxContainer, text: String, on_commit: Callable) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.flat = true
	e.select_all_on_focus = true
	e.context_menu_enabled = false
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var start := text
	e.text_submitted.connect(func(t):
		e.release_focus())
	e.focus_exited.connect(func():
		if e.text != start:
			on_commit.call(e.text))
	cell.add_child(e)
	return e


# --- Menus --------------------------------------------------------------------

func _context(event: InputEvent, anchor: Control, target: Dictionary, items: Array) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_open_menu(anchor, target, items)
		anchor.accept_event()


func _open_menu(anchor: Control, target: Dictionary, items: Array) -> void:
	_menu_target = target
	_menu.clear()
	for it in items:
		_menu.add_item(it[0], it[1])
	_menu.reset_size()
	var r := anchor.get_global_rect()
	_menu.popup(Rect2i(Vector2i(r.position + Vector2(0, r.size.y)), Vector2i.ZERO))


func _ask_rename(current: String, apply: Callable) -> void:
	_rename_apply = apply
	_rename_edit.text = current
	_rename_dialog.popup_centered()
	_rename_edit.grab_focus()
	_rename_edit.select_all()


## Variables a value of `variable_id` can point at: same type, not looping.
func alias_targets(variable_id: String) -> Array:
	var lib := state.document.library
	var v := lib.get_variable(variable_id)
	return lib.variables_of_type(str(v.get("type", ""))).filter(func(o): return o["id"] != variable_id and not lib.alias_loops(variable_id, o["id"]))


func _on_menu(id: int) -> void:
	var t := _menu_target
	var lib := state.document.library
	match id:
		10:
			var c := lib.get_collection(str(t["collection"]))
			_ask_rename(str(c.get("name", "")), func(txt): state.rename_collection(t["collection"], txt))
		11:
			state.delete_collection(t["collection"])
		20:
			_ask_rename(lib.mode_name(collection_id, t["mode"]), func(txt): state.rename_mode(collection_id, t["mode"], txt))
		21:
			state.make_default_mode(collection_id, t["mode"])
		22:
			state.delete_mode(collection_id, t["mode"])
		30:
			state.duplicate_variable(t["variable"])
		31:
			state.delete_variable(t["variable"])
		40:
			# Second menu: the variables to point at.
			var targets := alias_targets(t["variable"])
			_menu.clear()
			if targets.is_empty():
				_menu.add_item("No other variables of this type", 99)
				_menu.set_item_disabled(0, true)
			for i in targets.size():
				var c := lib.get_collection(targets[i]["collection"])
				_menu.add_item("%s  ·  %s" % [targets[i]["name"], c.get("name", "")], 100 + i)
				_menu.set_item_metadata(i, targets[i]["id"])
			_menu.reset_size()
			_menu.popup.call_deferred(Rect2i(Vector2i(_menu.position), Vector2i.ZERO))
		41:
			var v := lib.get_variable(t["variable"])
			state.set_variable_value(t["variable"], t["value_mode"], lib.resolve(t["variable"], func(c): return t["value_mode"] if c == v["collection"] else ""))
		_:
			if id >= 100:
				state.set_variable_value(t["variable"], t["value_mode"], {"alias": str(_menu.get_item_metadata(_menu.get_item_index(id)))})
