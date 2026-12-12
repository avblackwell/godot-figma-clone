class_name TabMenu
extends PopupPanel
## The tab menu at the right end of the tab strip: a search field over the
## open tabs and the recently closed ones. Clicking an open tab switches to
## it (also the way to reach tabs that don't fit in the strip); clicking a
## closed one opens it again. Enter picks the first match.

signal open_tab_chosen(index: int)
signal closed_tab_chosen(index: int)

const WIDTH := 300.0
const MAX_LIST_HEIGHT := 420.0

var search: LineEdit
var _list: VBoxContainer
var _scroll: ScrollContainer
## [{"title": String, "path": String, "current": bool}]
var _open: Array = []
## [{"title": String, "path": String}]
var _closed: Array = []
## Rows in the list, in order: [kind ("open" or "closed"), index].
var rows: Array = []


func _init() -> void:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(WIDTH, 0)
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	search = LineEdit.new()
	search.placeholder_text = "Search tabs"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_t): _fill())
	search.text_submitted.connect(func(_t): _choose_first())
	box.add_child(search)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 0)
	_scroll.add_child(_list)


## Shows the menu under `anchor` (screen rect of the tab menu button),
## right-aligned with it.
func open(anchor: Rect2, open_tabs: Array, closed_tabs: Array) -> void:
	_open = open_tabs
	_closed = closed_tabs
	search.text = ""
	_fill()
	reset_size()
	var w := maxf(size.x, WIDTH)
	var pos := Vector2(anchor.end.x - w, anchor.end.y + 4)
	popup(Rect2i(Vector2i(pos), Vector2i(int(w), 0)))
	search.grab_focus.call_deferred()


func _matches(title: String) -> bool:
	var q := search.text.strip_edges().to_lower()
	return q == "" or title.to_lower().contains(q)


func _fill() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	rows.clear()
	var any_open := false
	for i in _open.size():
		if not _matches(_open[i]["title"]):
			continue
		if not any_open:
			_list.add_child(_header("Open tabs"))
			any_open = true
		_list.add_child(_row(_open[i], "open", i))
	var any_closed := false
	for i in _closed.size():
		if not _matches(_closed[i]["title"]):
			continue
		if not any_closed:
			_list.add_child(_header("Recently closed"))
			any_closed = true
		_list.add_child(_row(_closed[i], "closed", i))
	if rows.is_empty():
		var empty := Label.new()
		empty.text = "No matching tabs" if search.text != "" else "No open tabs"
		empty.modulate = Color(1, 1, 1, 0.5)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(empty)
	_scroll.custom_minimum_size.y = minf(_list.get_combined_minimum_size().y, MAX_LIST_HEIGHT)
	reset_size()


func _header(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.modulate = Color(1, 1, 1, 0.55)
	return l


func _row(entry: Dictionary, kind: String, index: int) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.custom_minimum_size = Vector2(0, 28)
	b.text = entry["title"]
	var path: String = entry.get("path", "")
	b.tooltip_text = path if path != "" else entry["title"]
	if entry.get("current", false):
		b.text = "✓  " + b.text
	b.pressed.connect(func(): choose(kind, index))
	rows.append([kind, index])
	return b


## Picks a row: switches to an open tab or reopens a closed one.
func choose(kind: String, index: int) -> void:
	hide()
	if kind == "open":
		open_tab_chosen.emit(index)
	else:
		closed_tab_chosen.emit(index)


func _choose_first() -> void:
	if not rows.is_empty():
		choose(rows[0][0], rows[0][1])
