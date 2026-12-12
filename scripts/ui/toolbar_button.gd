class_name ToolbarButton
extends Button
## Square icon button for the floating toolbar and panel headers.

var icon_name := ""
var active := false:
	set(v):
		active = v
		queue_redraw()
var icon_size := 16.0
## Selected look for navigation items: soft background instead of solid accent.
var soft_active := false
## Drawn as one option of a segmented control (white chip when active).
var segment := false


func _init(p_icon := "", p_tooltip := "", p_size := Vector2(32, 32)) -> void:
	icon_name = p_icon
	tooltip_text = p_tooltip
	custom_minimum_size = p_size
	flat = true
	focus_mode = FOCUS_NONE
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var color := UiTheme.TEXT
	if disabled:
		color = Color(UiTheme.TEXT, 0.3)
	elif active and segment:
		draw_style_box(UiTheme.bordered(UiTheme.PANEL, UiTheme.BORDER, 4), r)
	elif active and soft_active:
		draw_style_box(UiTheme.box(UiTheme.HOVER.darkened(0.03), 6), r)
	elif active:
		draw_style_box(UiTheme.box(UiTheme.ACCENT, 6), r)
		color = Color.WHITE
	elif is_hovered() or (toggle_mode and button_pressed):
		draw_style_box(UiTheme.box(UiTheme.HOVER, 6), r)
	var icon_rect := Rect2((size - Vector2(icon_size, icon_size)) * 0.5, Vector2(icon_size, icon_size))
	Icons.draw(self, icon_name, icon_rect, color)
