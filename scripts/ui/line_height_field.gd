class_name LineHeightField
extends NumberField
## Line height: "Auto", a size in pixels ("24") or a percentage of the font
## size ("150%"). Typing "auto" goes back to the font's own line height;
## scrubbing from Auto starts at the current line height in pixels.

## DesignNode.LINE_HEIGHT_AUTO, _PX or _PERCENT.
var unit := DesignNode.LINE_HEIGHT_AUTO
## Line height in pixels that Auto currently resolves to.
var auto_px := 0.0


func _init(p_label := "", p_icon := "") -> void:
	super(p_label, p_icon)
	min_value = 0.0
	scrub_started.connect(_on_scrub_start)


func set_line_height(v: float, p_unit: String) -> void:
	unit = p_unit
	set_value(v)


func _on_scrub_start() -> void:
	if unit == DesignNode.LINE_HEIGHT_AUTO:
		unit = DesignNode.LINE_HEIGHT_PX
		value = auto_px
		_scrub_value = auto_px


func _refresh_text() -> void:
	if bound_name != "":
		text = bound_name
	elif mixed:
		text = "Mixed"
	elif unit == DesignNode.LINE_HEIGHT_AUTO:
		text = "Auto"
	elif unit == DesignNode.LINE_HEIGHT_PERCENT:
		text = format_number(value, decimals) + "%"
	else:
		text = format_number(value, decimals)


func _commit_text() -> void:
	if _scrubbing:
		return
	var source := text.strip_edges()
	if source == "" or source == "Mixed" or (bound_name != "" and source == bound_name):
		_refresh_text()
		return
	if source.to_lower() == "auto":
		var was := unit
		unit = DesignNode.LINE_HEIGHT_AUTO
		mixed = false
		_refresh_text()
		if was != unit:
			value_committed.emit(value)
		return
	var new_unit := DesignNode.LINE_HEIGHT_PX
	if source.ends_with("%"):
		new_unit = DesignNode.LINE_HEIGHT_PERCENT
		source = source.trim_suffix("%").strip_edges()
	var expr := Expression.new()
	if expr.parse(source) != OK:
		_refresh_text()
		return
	var result: Variant = expr.execute()
	if expr.has_execute_failed() or not (result is float or result is int):
		_refresh_text()
		return
	var new_value := clampf(float(result), min_value, max_value)
	var changed := mixed or new_unit != unit or not is_equal_approx(new_value, value)
	value = new_value
	unit = new_unit
	mixed = false
	_refresh_text()
	if changed:
		value_committed.emit(value)
