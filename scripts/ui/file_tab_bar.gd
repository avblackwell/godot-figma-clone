class_name FileTabBar
extends Control
## The dark strip along the top of the window, which is also its title bar:
## a Home button, one tab per open file, a new-tab button, the tab menu and,
## on Windows and Linux, the window buttons (see WindowChrome).
##
## Tabs share the available width (up to TAB_MAX_WIDTH each) and shrink when
## crowded, down to TAB_MIN_WIDTH; past that the strip shows the tabs around
## the current one and the tab menu lists them all. Some empty space is
## always kept free so the window can be dragged by it. Hover shows a close
## button; middle-click closes; right-click opens the tab's menu; drag to
## reorder. Pressing empty space moves the window, and double-clicking it
## maximizes the window (or does what macOS is set to do).

signal home_pressed
signal tab_pressed(index: int)
signal tab_close_pressed(index: int)
signal tab_moved(from: int, to: int)
signal new_tab_pressed
## Right-click on a tab; `at` is in screen coordinates.
signal tab_context_requested(index: int, at: Vector2)
## The tab menu button; `anchor` is its rect in screen coordinates.
signal tab_menu_requested(anchor: Rect2)

const HEIGHT := 40.0
const HOME_WIDTH := 48.0
const TAB_MAX_WIDTH := 224.0
const TAB_MIN_WIDTH := 96.0
const NEW_BUTTON := 32.0
const CLOSE_SIZE := 20.0
const MENU_BUTTON := 32.0
## Empty strip space always kept free for dragging the window.
const DRAG_SPACE := 48.0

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
var _hover_menu := false
## A press on empty strip space that may become a window drag.
var _press_empty := false
## The first tab shown when they don't all fit.
var _first := 0
## Null when running without one (tests): plain strip, no window behaviour.
var chrome: WindowChrome:
	set(value):
		chrome = value
		if chrome:
			chrome.changed.connect(_on_chrome_changed)
		_on_chrome_changed()
var _controls: WindowControls
var _press_tab := -1
var _press_pos := Vector2.ZERO
var _dragging := false
var _drag_x := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(0, HEIGHT)
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_NONE
	tooltip_text = " "


func _ready() -> void:
	_controls = WindowControls.new()
	_controls.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
	_controls.offset_left = -WindowControls.BUTTON_WIDTH * WindowControls.BUTTONS.size()
	_controls.visible = false
	add_child(_controls)
	_on_chrome_changed()
	resized.connect(_scroll_to_current)


func set_tabs(new_tabs: Array, new_current: int) -> void:
	tabs = new_tabs
	current = new_current
	_scroll_to_current()
	queue_redraw()


func _on_chrome_changed() -> void:
	if _controls:
		_controls.chrome = chrome
		_controls.visible = chrome != null and chrome.shows_window_buttons()
		_controls.queue_redraw()
	_scroll_to_current()
	queue_redraw()


# --- Geometry ---------------------------------------------------------------

## Where the strip's own content starts (after the macOS window buttons).
func left_inset() -> float:
	return chrome.left_inset() if chrome else 0.0


## Where the strip's own content ends (before the window buttons).
func content_right() -> float:
	var r := size.x
	if _controls and _controls.visible:
		r -= _controls.custom_minimum_size.x
	elif chrome:
		r -= chrome.right_inset()
	return r


func _tabs_left() -> float:
	return left_inset() + HOME_WIDTH


## Width the tabs may use: what's left after Home, the new-tab button, the
## tab menu and the space kept free for dragging the window.
func _tabs_space() -> float:
	return maxf(0.0, content_right() - _tabs_left() - (NEW_BUTTON + 12) - (MENU_BUTTON + 8) - DRAG_SPACE)


func _tab_width() -> float:
	if tabs.is_empty():
		return TAB_MAX_WIDTH
	return clampf(_tabs_space() / tabs.size(), TAB_MIN_WIDTH, TAB_MAX_WIDTH)


## How many tabs fit in the strip at once.
func visible_tab_count() -> int:
	if tabs.is_empty():
		return 0
	return clampi(int(floor(_tabs_space() / _tab_width())), 1, tabs.size())


## True when some tabs are out of view (reach them from the tab menu).
func is_overflowing() -> bool:
	return visible_tab_count() < tabs.size()


func is_tab_visible(i: int) -> bool:
	return i >= _first and i < _first + visible_tab_count()


func _scroll_to_current() -> void:
	var n := visible_tab_count()
	_first = clampi(_first, 0, maxi(0, tabs.size() - n))
	if current >= 0:
		if current < _first:
			_first = current
		elif current >= _first + n:
			_first = current - n + 1


func _tab_rect(i: int) -> Rect2:
	var w := _tab_width()
	return Rect2(_tabs_left() + (i - _first) * w, 0, w, HEIGHT)


func _close_rect(i: int) -> Rect2:
	var r := _tab_rect(i)
	return Rect2(r.end.x - CLOSE_SIZE - 8, (HEIGHT - CLOSE_SIZE) * 0.5, CLOSE_SIZE, CLOSE_SIZE)


func _home_rect() -> Rect2:
	return Rect2(left_inset(), 0, HOME_WIDTH, HEIGHT)


func _new_rect() -> Rect2:
	var x := _tabs_left() + visible_tab_count() * _tab_width() + 6
	return Rect2(x, (HEIGHT - NEW_BUTTON) * 0.5, NEW_BUTTON, NEW_BUTTON)


func _menu_rect() -> Rect2:
	return Rect2(content_right() - MENU_BUTTON - 6, (HEIGHT - MENU_BUTTON) * 0.5, MENU_BUTTON, MENU_BUTTON)


func menu_button_screen_rect() -> Rect2:
	var r := _menu_rect()
	return Rect2(get_screen_position() + r.position, r.size)


func _tab_at(pos: Vector2) -> int:
	for i in range(_first, _first + visible_tab_count()):
		if _tab_rect(i).has_point(pos):
			return i
	return -1


## True where a press moves the window: strip space with nothing on it.
func is_drag_space(pos: Vector2) -> bool:
	if pos.x < left_inset() or pos.x >= content_right():
		return false
	return not (_home_rect().has_point(pos) or _new_rect().has_point(pos) or _menu_rect().has_point(pos) or _tab_at(pos) >= 0)


func _get_tooltip(at_position: Vector2) -> String:
	if _home_rect().has_point(at_position):
		return "Home"
	if _new_rect().has_point(at_position):
		return "New design file (%s)" % Commands.shortcut_text("new")
	if _menu_rect().has_point(at_position):
		return "Search tabs"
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
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var i := _tab_at(mb.position)
			if i >= 0:
				tab_context_requested.emit(i, get_screen_position() + mb.position)
		accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and not _dragging:
		_hover_tab = -1
		_hover_close = false
		_hover_home = false
		_hover_new = false
		_hover_menu = false
		queue_redraw()


func _on_motion(pos: Vector2) -> void:
	if _press_empty:
		if pos.distance_to(_press_pos) > 3.0:
			_press_empty = false
			chrome.begin_window_drag()
		return
	if _press_tab >= 0:
		if not _dragging and absf(pos.x - _press_pos.x) > 6.0:
			_dragging = true
		if _dragging:
			_drag_x = pos.x
			var target := clampi(_first + int((pos.x - _tabs_left()) / _tab_width()), 0, tabs.size() - 1)
			if target != _press_tab:
				tab_moved.emit(_press_tab, target)
				_press_tab = target
			queue_redraw()
			return
	var hover := _tab_at(pos)
	var over_close := hover >= 0 and _close_rect(hover).has_point(pos)
	var home := _home_rect().has_point(pos)
	var over_new := _new_rect().has_point(pos)
	var over_menu := _menu_rect().has_point(pos)
	if hover != _hover_tab or over_close != _hover_close or home != _hover_home or over_new != _hover_new or over_menu != _hover_menu:
		_hover_tab = hover
		_hover_close = over_close
		_hover_home = home
		_hover_new = over_new
		_hover_menu = over_menu
		queue_redraw()


func _on_press(pos: Vector2, double: bool) -> void:
	if _home_rect().has_point(pos):
		home_pressed.emit()
		return
	if _new_rect().has_point(pos):
		new_tab_pressed.emit()
		return
	if _menu_rect().has_point(pos):
		tab_menu_requested.emit(menu_button_screen_rect())
		return
	var i := _tab_at(pos)
	if i < 0:
		if chrome and is_drag_space(pos):
			if double:
				_press_empty = false
				chrome.header_double_clicked()
			else:
				# The window drag starts once the pointer moves, so a
				# double-click still arrives as one.
				_press_empty = true
				_press_pos = pos
		return
	if _close_rect(i).has_point(pos) and (i == current or i == _hover_tab):
		tab_close_pressed.emit(i)
		return
	tab_pressed.emit(i)
	_press_tab = i
	_press_pos = pos


func _on_release(_pos: Vector2) -> void:
	_press_empty = false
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

	for i in range(_first, _first + visible_tab_count()):
		var r := _tab_rect(i)
		var active := i == current
		var hovered := i == _hover_tab
		if active:
			draw_rect(r, TAB_ACTIVE)
		elif hovered:
			draw_rect(r, TAB_HOVER)
		# Dividers between inactive neighbours.
		var next_active := i + 1 == current
		if not active and not next_active and i < _first + visible_tab_count() - 1 and not hovered and i + 1 != _hover_tab:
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

	# Tab menu: open and recently closed tabs, with search. A count shows
	# how many tabs are out of view.
	var mr := _menu_rect()
	if _hover_menu:
		draw_style_box(UiTheme.box(TAB_HOVER.lightened(0.05), 6, 0, 0), mr)
	var menu_color := TEXT_ACTIVE if _hover_menu else TEXT_INACTIVE
	var hidden := tabs.size() - visible_tab_count()
	if hidden > 0:
		var count := str(hidden)
		var cw := font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var tx := mr.position.x - cw - 2
		draw_string(font, Vector2(tx, (HEIGHT - font.get_height(11)) * 0.5 + font.get_ascent(11)), count, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, menu_color)
	Icons.draw(self, "chevron_down", Rect2(mr.get_center() - Vector2(7, 7), Vector2(14, 14)), menu_color)


static func _fit(font: Font, fs: int, text: String, max_width: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= max_width:
		return text
	var t := text
	while t.length() > 1 and font.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > max_width:
		t = t.substr(0, t.length() - 1)
	return t + "…"
