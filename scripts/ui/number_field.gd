class_name NumberField
extends LineEdit
## Compact numeric field with a label or icon on the left. Drag the label
## sideways to scrub the value (hold Shift for 10x steps), or type a value or a
## math expression such as "120/2" and press Enter.

signal scrub_started
## Emitted continuously while scrubbing.
signal value_scrubbed(value: float)
## Emitted when a typed value is submitted or when a scrub ends.
signal value_committed(value: float)

const LABEL_WIDTH := 24.0

var label_text := ""
var icon_name := ""
var value := 0.0
var scrub_step := 1.0
var min_value := -1.0e7
var max_value := 1.0e7
var suffix := ""
var decimals := 2
var mixed := false
var _scrubbing := false
var _scrub_value := 0.0


func _init(p_label := "", p_icon := "") -> void:
	label_text = p_label
	icon_name = p_icon
	custom_minimum_size = Vector2(0, 28)
	size_flags_horizontal = SIZE_EXPAND_FILL
	select_all_on_focus = true
	context_menu_enabled = false
	text_submitted.connect(_on_text_submitted)
	focus_exited.connect(_commit_text)


func _ready() -> void:
	if label_text != "" or icon_name != "":
		for style_name in ["normal", "focus", "read_only"]:
			var sb: StyleBox = get_theme_stylebox(style_name).duplicate()
			sb.content_margin_left = LABEL_WIDTH
			add_theme_stylebox_override(style_name, sb)
	_refresh_text()


func set_value(v: float) -> void:
	value = clampf(v, min_value, max_value)
	mixed = false
	if not has_focus() or _scrubbing:
		_refresh_text()


func set_mixed() -> void:
	mixed = true
	if not has_focus():
		_refresh_text()


func _refresh_text() -> void:
	text = "Mixed" if mixed else format_number(value, decimals) + suffix


static func format_number(v: float, max_decimals := 2) -> String:
	var rounded := snappedf(v, pow(10.0, -max_decimals))
	if is_equal_approx(rounded, roundf(rounded)):
		return str(int(roundf(rounded)))
	var s := String.num(rounded, max_decimals)
	return s


func _draw() -> void:
	var color := UiTheme.TEXT_SECONDARY if editable else UiTheme.TEXT_SECONDARY.lerp(Color.WHITE, 0.4)
	if icon_name != "":
		Icons.draw(self, icon_name, Rect2(Vector2(6, (size.y - 13) * 0.5), Vector2(13, 13)), color)
	elif label_text != "":
		var font := get_theme_font("font")
		var fs := get_theme_font_size("font_size")
		var y := (size.y - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(8, y), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _gui_input(event: InputEvent) -> void:
	if not editable:
		return
	var has_label := label_text != "" or icon_name != ""
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and has_label and event.position.x < LABEL_WIDTH:
			_scrubbing = true
			_scrub_value = value
			scrub_started.emit()
			accept_event()
		elif not event.pressed and _scrubbing:
			_scrubbing = false
			release_focus()
			value_committed.emit(value)
			accept_event()
	elif event is InputEventMouseMotion:
		if _scrubbing:
			_scrub_value += event.relative.x * scrub_step * (10.0 if event.shift_pressed else 1.0)
			set_value(snappedf(_scrub_value, scrub_step))
			value_scrubbed.emit(value)
			accept_event()
		elif has_label:
			mouse_default_cursor_shape = CURSOR_HSIZE if event.position.x < LABEL_WIDTH else CURSOR_IBEAM
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_refresh_text()
		release_focus()
		accept_event()


func _on_text_submitted(_t: String) -> void:
	_commit_text()
	release_focus()


func _commit_text() -> void:
	if _scrubbing:
		return
	var source := text.strip_edges().trim_suffix(suffix).strip_edges()
	if source == "" or source == "Mixed":
		_refresh_text()
		return
	var expr := Expression.new()
	if expr.parse(source) != OK:
		_refresh_text()
		return
	var result: Variant = expr.execute()
	if expr.has_execute_failed() or not (result is float or result is int):
		_refresh_text()
		return
	var new_value := clampf(float(result), min_value, max_value)
	var changed := mixed or not is_equal_approx(new_value, value)
	value = new_value
	mixed = false
	_refresh_text()
	if changed:
		value_committed.emit(value)
