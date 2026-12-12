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
## The variable button (or a bound field) was clicked: the owner opens a
## variable picker for `variable_key`.
signal variable_requested(field: NumberField)

const LABEL_WIDTH := 24.0
## Width of the label area (scrubbing starts there); wider labels set more.
var label_width := LABEL_WIDTH
const VARIABLE_BUTTON := 20.0

var label_text := ""
var icon_name := ""
var value := 0.0
var scrub_step := 1.0
var min_value := -1.0e7
var max_value := 1.0e7
var suffix := ""
var decimals := 2
var mixed := false
## When not "", a value of 0 shows as this word (such as "Auto"), and typing
## the word sets 0.
var zero_text := ""
## Layer property this field can bind a variable to ("" when it cannot).
## Such fields show a variable button on hover.
var variable_key := "":
	set(v):
		variable_key = v
		if is_inside_tree():
			_apply_margins()
## Name of the variable bound to the field, shown in place of the value.
var bound_name := "":
	set(v):
		if bound_name == v:
			return
		bound_name = v
		_refresh_text()
		queue_redraw()
var _hovered := false
var _scrubbing := false
var _scrub_value := 0.0


func _init(p_label := "", p_icon := "") -> void:
	label_text = p_label
	icon_name = p_icon
	custom_minimum_size = Vector2(0, 26)
	size_flags_horizontal = SIZE_EXPAND_FILL
	select_all_on_focus = true
	context_menu_enabled = false
	text_submitted.connect(_on_text_submitted)
	focus_exited.connect(_commit_text)


func _ready() -> void:
	_apply_margins()
	mouse_entered.connect(func():
		_hovered = true
		queue_redraw())
	mouse_exited.connect(func():
		_hovered = false
		queue_redraw())
	_refresh_text()


func _apply_margins() -> void:
	for style_name in ["normal", "focus", "read_only"]:
		remove_theme_stylebox_override(style_name)
		var sb: StyleBox = get_theme_stylebox(style_name).duplicate()
		if label_text != "" or icon_name != "":
			sb.content_margin_left = label_width
		if variable_key != "":
			sb.content_margin_right = VARIABLE_BUTTON
		add_theme_stylebox_override(style_name, sb)


## Area of the variable button at the right end.
func _variable_rect() -> Rect2:
	return Rect2(Vector2(size.x - VARIABLE_BUTTON, 0), Vector2(VARIABLE_BUTTON, size.y))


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
	if bound_name != "":
		text = bound_name
		return
	if zero_text != "" and not mixed and value == 0.0:
		text = zero_text
		return
	text = "Mixed" if mixed else format_number(value, decimals) + suffix


static func format_number(v: float, max_decimals := 2) -> String:
	var rounded := snappedf(v, pow(10.0, -max_decimals))
	if is_equal_approx(rounded, roundf(rounded)):
		return str(int(roundf(rounded)))
	var s := String.num(rounded, max_decimals)
	return s


func _draw() -> void:
	var color := UiTheme.TEXT_SECONDARY if editable else UiTheme.TEXT_SECONDARY.lerp(Color.WHITE, 0.4)
	if bound_name != "":
		# The bound variable as a pill over the value area.
		var left := label_width - 4.0 if (label_text != "" or icon_name != "") else 3.0
		var pill := Rect2(Vector2(left, 3), Vector2(size.x - left - (VARIABLE_BUTTON if variable_key != "" else 3.0), size.y - 6))
		draw_style_box(UiTheme.box(Color(0, 0, 0, 0.06), 4), pill)
	if variable_key != "" and editable and (_hovered or bound_name != ""):
		var r := _variable_rect()
		Icons.draw(self, "unlink" if bound_name != "" and _hovered else "variable", Rect2(r.position + Vector2(2, (r.size.y - 13) * 0.5), Vector2(13, 13)), UiTheme.TEXT if _hovered else color)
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
	if variable_key != "" and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed \
			and (_variable_rect().has_point(event.position) or (bound_name != "" and not (has_label and event.position.x < label_width))):
		variable_requested.emit(self)
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and has_label and event.position.x < label_width:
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
			mouse_default_cursor_shape = CURSOR_HSIZE if event.position.x < label_width else CURSOR_IBEAM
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
	if source == "" or source == "Mixed" or (bound_name != "" and text == bound_name):
		_refresh_text()
		return
	if zero_text != "" and source.to_lower() == zero_text.to_lower():
		source = "0"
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
