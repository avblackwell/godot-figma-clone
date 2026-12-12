class_name DropdownField
extends Button
## A field-styled button showing the current choice with a chevron, which
## opens a menu or picker (font family and font style in the design panel).


func _init(p_tooltip := "") -> void:
	tooltip_text = p_tooltip
	custom_minimum_size = Vector2(0, 28)
	size_flags_horizontal = SIZE_EXPAND_FILL
	focus_mode = FOCUS_NONE
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	clip_text = true
	var normal := UiTheme.box(UiTheme.FIELD, 5, 8, 5)
	normal.content_margin_right = 24
	var hover := UiTheme.bordered(UiTheme.FIELD, UiTheme.BORDER.darkened(0.08), 5)
	hover.content_margin_left = 8
	hover.content_margin_right = 24
	add_theme_stylebox_override("normal", normal)
	add_theme_stylebox_override("hover", hover)
	add_theme_stylebox_override("pressed", hover)
	add_theme_stylebox_override("hover_pressed", hover)
	add_theme_stylebox_override("disabled", normal)


func _draw() -> void:
	Icons.draw(self, "chevron_down", Rect2(Vector2(size.x - 20, (size.y - 12) * 0.5), Vector2(12, 12)), UiTheme.TEXT_SECONDARY)
