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
## (Every toggle in the panels has that look now; see `accent`.)
var soft_active := false
## Drawn as one option of a segmented control (white chip when active).
var segment := false
## Tools in the floating tool bar: a solid accent background when active.
## Other toggles (panel options, rail items) use a soft grey one.
var accent := false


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
	var radius := 6 if size.y >= 30 else UiTheme.RADIUS
	if disabled:
		color = UiTheme.TEXT_TERTIARY
	elif active and segment:
		draw_style_box(UiTheme.bordered(UiTheme.PANEL, UiTheme.BORDER, 4), r)
	elif active and accent:
		draw_style_box(UiTheme.box(UiTheme.ACCENT.darkened(0.06) if is_hovered() else UiTheme.ACCENT, radius), r)
		color = Color.WHITE
	elif active:
		draw_style_box(UiTheme.box(UiTheme.SELECTED, radius), r)
	elif is_hovered() or (toggle_mode and button_pressed):
		draw_style_box(UiTheme.box(UiTheme.HOVER, radius), r)
	var icon_rect := Rect2((size - Vector2(icon_size, icon_size)) * 0.5, Vector2(icon_size, icon_size))
	Icons.draw(self, icon_name, icon_rect, color)
