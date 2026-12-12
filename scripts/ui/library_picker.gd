class_name LibraryPicker
extends PopupPanel
## The floating list for picking a style or a variable: opened from a
## section's styles button (styles of one kind, plus colour variables for
## fills and strokes) or from a field's variable button (variables of one
## type). Styles and variables are grouped by the part of their name before
## the last "/", and a search box filters them. A + in the header creates a
## style from the selection, and a Detach row shows when something is linked.

## A style or variable was chosen: kind is "style" or "variable".
signal picked(kind: String, id: String)
signal create_requested
signal detach_requested

const WIDTH := 240.0

var state: AppState
var _title: Label
var _create: ToolbarButton
var _search: LineEdit
var _list: VBoxContainer
var _scroll: ScrollContainer
## What the picker lists: {"style_kind": String, "variable_type": String,
## "current": id, "linked": bool, "title": String, "can_create": bool}.
var _options := {}


func _init(p_state: AppState) -> void:
	state = p_state
	wrap_controls = true
	transient = true
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(WIDTH, 0)
	root.add_theme_constant_override("separation", 6)
	add_child(root)
	var header := HBoxContainer.new()
	_title = Label.new()
	_title.theme_type_variation = "SectionLabel"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_create = ToolbarButton.new("plus", "Create style", Vector2(24, 24))
	_create.pressed.connect(func():
		hide()
		create_requested.emit())
	header.add_child(_create)
	var close := ToolbarButton.new("close", "Close", Vector2(24, 24))
	close.pressed.connect(hide)
	header.add_child(close)
	root.add_child(header)
	_search = LineEdit.new()
	_search.placeholder_text = "Search"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t): _rebuild())
	root.add_child(_search)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(WIDTH, 60)
	root.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	_scroll.add_child(_list)


## Opens the picker at `anchor` (screen position of its top-right corner)
## with the options described on `_options`.
func open(options: Dictionary, anchor: Vector2) -> void:
	_options = options
	_title.text = str(options.get("title", "Styles"))
	_create.visible = bool(options.get("can_create", false))
	_search.text = ""
	_rebuild()
	reset_size()
	var at := anchor - Vector2(WIDTH + 24.0, 0)
	popup(Rect2i(Vector2i(at), Vector2i.ZERO))
	_search.grab_focus.call_deferred()


## Rows shown now as [kind, id] pairs, for tests.
func get_entries() -> Array:
	var out := []
	for row in _list.get_children():
		if row.has_meta("entry"):
			out.append(row.get_meta("entry"))
	return out


func choose(kind: String, id: String) -> void:
	hide()
	if kind == "detach":
		detach_requested.emit()
	else:
		picked.emit(kind, id)


func _rebuild() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	var query := _search.text.strip_edges().to_lower()
	var lib := state.document.library
	if bool(_options.get("linked", false)):
		_add_row("detach", "", "Detach", "unlink", null)
	var style_kind := str(_options.get("style_kind", ""))
	var shown := 0
	if style_kind != "":
		var styles := lib.styles_of(style_kind).filter(func(st): return query == "" or str(st["name"]).to_lower().contains(query))
		if not styles.is_empty():
			_add_heading("Styles")
		shown += _add_grouped(styles, func(st): _add_row("style", st["id"], DesignLibrary.leaf_name(st["name"]), "", st))
	var var_type := str(_options.get("variable_type", ""))
	if var_type != "":
		var vars := lib.variables_of_type(var_type).filter(func(v): return query == "" or str(v["name"]).to_lower().contains(query))
		for c in lib.collections:
			var in_c := vars.filter(func(v): return v["collection"] == c["id"])
			if in_c.is_empty():
				continue
			_add_heading(str(c["name"]))
			shown += _add_grouped(in_c, func(v): _add_row("variable", v["id"], DesignLibrary.leaf_name(v["name"]), "", v))
	if shown == 0:
		var empty := Label.new()
		empty.theme_type_variation = "SecondaryLabel"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.custom_minimum_size = Vector2(WIDTH - 16, 0)
		if query != "":
			empty.text = "Nothing matches “%s”." % _search.text
		elif style_kind != "":
			empty.text = "No styles yet. Click + to create one from the selection."
		else:
			empty.text = "No %s variables yet. Open the variables window to add some." % DesignLibrary.type_label(var_type).to_lower()
		_list.add_child(empty)
	_scroll.custom_minimum_size.y = clampf(_list.get_combined_minimum_size().y, 40.0, 320.0)


## Adds entries grouped by name ("Group/Name"); returns how many.
func _add_grouped(entries: Array, add: Callable) -> int:
	var groups := []
	for e in entries:
		var g := DesignLibrary.group_name(e["name"])
		if not groups.has(g):
			groups.append(g)
	for g in groups:
		if g != "":
			_add_heading(g, true)
		for e in entries:
			if DesignLibrary.group_name(e["name"]) == g:
				add.call(e)
	return entries.size()


func _add_heading(text: String, sub := false) -> void:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SecondaryLabel"
	l.custom_minimum_size = Vector2(0, 22)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if sub:
		l.text = "  " + text
	_list.add_child(l)


func _add_row(kind: String, id: String, text: String, icon: String, entry: Variant) -> void:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = text
	b.clip_text = true
	b.custom_minimum_size = Vector2(0, 28)
	b.add_theme_constant_override("h_separation", 8)
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = 34
	b.add_theme_stylebox_override("normal", sb)
	var hover := UiTheme.box(UiTheme.HOVER, 5)
	hover.content_margin_left = 34
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	if id != "" and id == str(_options.get("current", "")):
		var on := UiTheme.box(UiTheme.ACCENT_SOFT, 5)
		on.content_margin_left = 34
		b.add_theme_stylebox_override("normal", on)
	b.set_meta("entry", [kind, id])
	b.tooltip_text = str(entry["name"]) if entry is Dictionary else text
	if entry is Dictionary and str(entry.get("description", "")) != "":
		b.tooltip_text += "\n" + str(entry["description"])
	b.draw.connect(func():
		var r := Rect2(Vector2(8, (b.size.y - 18) * 0.5), Vector2(18, 18))
		if kind == "style":
			draw_style_preview(b, entry, r, state.document)
		elif kind == "variable":
			draw_variable_preview(b, entry, r, state.document)
		else:
			Icons.draw(b, icon, r, UiTheme.TEXT_SECONDARY))
	b.pressed.connect(choose.bind(kind, id))
	_list.add_child(b)


## Draws a small preview of a style: its paint, "Ag" for text styles, or a
## shadow square for effect styles, a small grid for grid styles.
static func draw_style_preview(ci: CanvasItem, style: Dictionary, r: Rect2, _doc: DesignDocument) -> void:
	match str(style.get("kind", "")):
		DesignLibrary.KIND_PAINT:
			PaintChip.draw_checker(ci, r)
			var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
			for p in style.get("value", []):
				if Paint.is_visible(p) and not Paint.is_image(p):
					PaintRenderer.draw_fill(ci, p, pts, Transform2D(Vector2(r.size.x, 0), Vector2(0, r.size.y), r.position))
			ci.draw_rect(r, Color(0, 0, 0, 0.12), false, 1.0)
		DesignLibrary.KIND_TEXT:
			Icons.draw(ci, "txt:Ag", r, UiTheme.TEXT)
		DesignLibrary.KIND_GRID:
			Icons.draw(ci, "style_grid", r, UiTheme.TEXT)
		_:
			Icons.draw(ci, "style_effect", r, UiTheme.TEXT)


## Draws a variable's value in the default mode: a swatch for colours, an
## icon for other types.
static func draw_variable_preview(ci: CanvasItem, variable: Dictionary, r: Rect2, doc: DesignDocument) -> void:
	if str(variable.get("type", "")) == DesignLibrary.TYPE_COLOR:
		var value: Variant = doc.library.resolve(variable["id"], func(_c): return "")
		var c := DesignLibrary.to_color(value) if value != null else Color.TRANSPARENT
		var sq := r.grow(-2)
		PaintChip.draw_checker(ci, sq)
		ci.draw_rect(sq, c)
		ci.draw_rect(sq, Color(0, 0, 0, 0.12), false, 1.0)
	else:
		Icons.draw(ci, "var_" + str(variable.get("type", "number")), r, UiTheme.TEXT_SECONDARY)
