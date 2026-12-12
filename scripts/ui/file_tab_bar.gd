class_name FileTabBar
extends Control
## The dark strip along the top of the window: a Home button, one tab per
## open file, and a new-tab button.
##
## Tabs share the available width (up to TAB_MAX_WIDTH each) and shrink when
## crowded. Hover shows a close button; middle-click closes; drag to reorder.

signal home_pressed
signal tab_pressed(index: int)
signal tab_close_pressed(index: int)
signal tab_moved(from: int, to: int)
signal new_tab_pressed

const HEIGHT := 40.0
const HOME_WIDTH := 48.0
const TAB_MAX_WIDTH := 224.0
const TAB_MIN_WIDTH := 96.0
const NEW_BUTTON := 32.0
const CLOSE_SIZE := 20.0

const BG := Color("#1f1f1f")
const TAB_ACTIVE := Color("#383838")
const TAB_HOVER := Color("#2b2b2b")
const DIVIDER := Color(1, 1, 1, 0.1)
const TEXT_ACTIVE := Color("#ffffff")
const TEXT_INACTIVE := Color(1, 1, 1, 0.6)

## Each tab: {"title": String, "dirty": bool, "tooltip": String}
var tabs: Array = []
## -1 when the Home view is showing.
var current := -1

var _hover_tab := -1
var _hover_close := false
var _hover_home := false
var _hover_new := false
var _press_tab := -1
var _press_pos := Vector2.ZERO
var _dragging := false
var _drag_x := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(0, HEIGHT)
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_NONE
	tooltip_text = " "


func set_tabs(new_tabs: Array, new_current: int) -> void:
	tabs = new_tabs
	current = new_current
	queue_redraw()


# --- Geometry ---------------------------------------------------------------

func _tab_width() -> float:
	if tabs.is_empty():
		return TAB_MAX_WIDTH
	var avail := size.x - HOME_WIDTH - NEW_BUTTON - 16.0
	return clampf(avail / tabs.size(), TAB_MIN_WIDTH, TAB_MAX_WIDTH)


func _tab_rect(i: int) -> Rect2:
	var w := _tab_width()
	return Rect2(HOME_WIDTH + i * w, 0, w, HEIGHT)


func _close_rect(i: int) -> Rect2:
	var r := _tab_rect(i)
	return Rect2(r.end.x - CLOSE_SIZE - 8, (HEIGHT - CLOSE_SIZE) * 0.5, CLOSE_SIZE, CLOSE_SIZE)


func _home_rect() -> Rect2:
	return Rect2(0, 0, HOME_WIDTH, HEIGHT)


func _new_rect() -> Rect2:
	var x := HOME_WIDTH + tabs.size() * _tab_width() + 6
	return Rect2(x, (HEIGHT - NEW_BUTTON) * 0.5, NEW_BUTTON, NEW_BUTTON)


func _tab_at(pos: Vector2) -> int:
	for i in tabs.size():
		if _tab_rect(i).has_point(pos):
			return i
	return -1


func _get_tooltip(at_position: Vector2) -> String:
	if _home_rect().has_point(at_position):
		return "Home"
	if _new_rect().has_point(at_position):
		return "New design file (%s)" % Commands.shortcut_text("new")
	var i := _tab_at(at_position)
	if i >= 0:
		if _close_rect(i).has_point(at_position):
			return "Close tab (%s)" % Commands.shortcut_text("close_tab")
		return tabs[i].get("tooltip", "")
	return ""


# --- Input ------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_on_motion(event.position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_on_press(mb.position, mb.double_click)
			else:
				_on_release(mb.position)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed:
			var i := _tab_at(mb.position)
			if i >= 0:
				tab_close_pressed.emit(i)
		accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and not _dragging:
		_hover_tab = -1
		_hover_close = false
		_hover_home = false
		_hover_new = false
		queue_redraw()


func _on_motion(pos: Vector2) -> void:
	if _press_tab >= 0:
		if not _dragging and absf(pos.x - _press_pos.x) > 6.0:
			_dragging = true
		if _dragging:
			_drag_x = pos.x
			var target := clampi(int((pos.x - HOME_WIDTH) / _tab_width()), 0, tabs.size() - 1)
			if target != _press_tab:
				tab_moved.emit(_press_tab, target)
				_press_tab = target
			queue_redraw()
			return
	var hover := _tab_at(pos)
	var over_close := hover >= 0 and _close_rect(hover).has_point(pos)
	var home := _home_rect().has_point(pos)
	var over_new := _new_rect().has_point(pos)
	if hover != _hover_tab or over_close != _hover_close or home != _hover_home or over_new != _hover_new:
		_hover_tab = hover
		_hover_close = over_close
		_hover_home = home
		_hover_new = over_new
		queue_redraw()


func _on_press(pos: Vector2, _double: bool) -> void:
	if _home_rect().has_point(pos):
		home_pressed.emit()
		return
	if _new_rect().has_point(pos):
		new_tab_pressed.emit()
		return
	var i := _tab_at(pos)
	if i < 0:
		return
	if _close_rect(i).has_point(pos) and (i == current or i == _hover_tab):
		tab_close_pressed.emit(i)
		return
	tab_pressed.emit(i)
	_press_tab = i
	_press_pos = pos


func _on_release(_pos: Vector2) -> void:
	_press_tab = -1
	_dragging = false
	queue_redraw()


# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	var font := get_theme_default_font()
	var fs := 12

	# Home.
	var home := _home_rect()
	if current == -1:
		draw_style_box(UiTheme.box(TAB_ACTIVE, 0), home)
	elif _hover_home:
		draw_style_box(UiTheme.box(TAB_HOVER, 0), home)
	Icons.draw(self, "home", Rect2(home.get_center() - Vector2(8, 8), Vector2(16, 16)), TEXT_ACTIVE if current == -1 or _hover_home else TEXT_INACTIVE)

	for i in tabs.size():
		var r := _tab_rect(i)
		var active := i == current
		var hovered := i == _hover_tab
		if active:
			draw_rect(r, TAB_ACTIVE)
		elif hovered:
			draw_rect(r, TAB_HOVER)
		# Dividers between inactive neighbours.
		var next_active := i + 1 == current
		if not active and not next_active and i < tabs.size() - 1 and not hovered and i + 1 != _hover_tab:
			draw_line(Vector2(r.end.x - 0.5, 12), Vector2(r.end.x - 0.5, HEIGHT - 12), DIVIDER, 1.0)
		var text_color := TEXT_ACTIVE if active else TEXT_INACTIVE
		var icon_rect := Rect2(Vector2(r.position.x + 12, (HEIGHT - 14) * 0.5), Vector2(14, 14))
		Icons.draw(self, "file", icon_rect, text_color)
		var show_close := active or hovered
		var dirty: bool = tabs[i].get("dirty", false)
		var text_x := icon_rect.end.x + 8
		var text_w := r.end.x - text_x - (CLOSE_SIZE + 12)
		var title := _fit(font, fs, str(tabs[i].get("title", "")), text_w)
		var baseline := (HEIGHT - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(text_x, baseline), title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, text_color)
		var cr := _close_rect(i)
		if show_close:
			if hovered and _hover_close:
				draw_style_box(UiTheme.box(Color(1, 1, 1, 0.12), 4, 0, 0), cr)
			Icons.draw(self, "close", cr.grow(-3), text_color)
		elif dirty:
			draw_circle(cr.get_center(), 3.5, TEXT_INACTIVE)

	# New tab.
	var nr := _new_rect()
	if _hover_new:
		draw_style_box(UiTheme.box(TAB_HOVER.lightened(0.05), 6, 0, 0), nr)
	Icons.draw(self, "plus", Rect2(nr.get_center() - Vector2(7, 7), Vector2(14, 14)), TEXT_ACTIVE if _hover_new else TEXT_INACTIVE)


static func _fit(font: Font, fs: int, text: String, max_width: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= max_width:
		return text
	var t := text
	while t.length() > 1 and font.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > max_width:
		t = t.substr(0, t.length() - 1)
	return t + "…"
