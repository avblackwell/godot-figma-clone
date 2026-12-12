class_name DevModeToggle
extends Button
## The Dev Mode switch at the end of the tool bar: a small track with a
## code icon, green and switched right while Dev Mode is on.

var on := false:
	set(v):
		on = v
		queue_redraw()


func _init() -> void:
	flat = true
	focus_mode = FOCUS_NONE
	custom_minimum_size = Vector2(52, 32)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)


func _draw() -> void:
	var track := Rect2(Vector2(4, 7), Vector2(size.x - 8, 18))
	var off := UiTheme.SELECTED.darkened(0.06) if is_hovered() else UiTheme.SELECTED
	var bg := (UiTheme.DEV.darkened(0.08) if is_hovered() else UiTheme.DEV) if on else off
	draw_style_box(UiTheme.box(bg, 9), track)
	var knob_x := track.end.x - 9.0 if on else track.position.x + 9.0
	var knob := Vector2(knob_x, track.get_center().y)
	# A soft rim keeps the white knob visible on the light track.
	draw_circle(knob + Vector2(0, 0.5), 7.5, Color(0, 0, 0, 0.12), true, -1.0, true)
	draw_circle(knob, 7.0, UiTheme.PANEL, true, -1.0, true)
	Icons.draw(self, "code", Rect2(knob - Vector2(5.5, 5.5), Vector2(11, 11)), UiTheme.DEV if on else UiTheme.TEXT)
