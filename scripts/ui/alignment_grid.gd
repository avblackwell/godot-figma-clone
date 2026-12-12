class_name AlignmentGrid
extends Control
## The 3 × 3 alignment box of an auto layout frame: click a cell to place
## the children at that corner, edge or centre. The chosen cell shows small
## bars in the frame's direction; with space between, only the cross axis
## counts, so a whole row (horizontal) or column (vertical) lights up.

signal picked(align_x: String, align_y: String)

const ALIGNS := [DesignNode.LAYOUT_START, DesignNode.LAYOUT_CENTER, DesignNode.LAYOUT_END]

var align_x := DesignNode.LAYOUT_START
var align_y := DesignNode.LAYOUT_START
var horizontal := false
var space_between := false
var mixed := false
var _hover := Vector2i(-1, -1)


func _init() -> void:
	custom_minimum_size = Vector2(68, 68)
	mouse_filter = MOUSE_FILTER_STOP
	tooltip_text = "Alignment"
	mouse_exited.connect(func(): _hover = Vector2i(-1, -1); queue_redraw())


func set_state(x: String, y: String, is_horizontal: bool, between: bool, is_mixed := false) -> void:
	align_x = x
	align_y = y
	horizontal = is_horizontal
	space_between = between
	mixed = is_mixed
	queue_redraw()


func _cell_rect(col: int, row: int) -> Rect2:
	var cell := size / 3.0
	return Rect2(Vector2(col, row) * cell, cell)


func _cell_at(p: Vector2) -> Vector2i:
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return Vector2i(-1, -1)
	return Vector2i(clampi(int(p.x / (size.x / 3.0)), 0, 2), clampi(int(p.y / (size.y / 3.0)), 0, 2))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var cell := _cell_at(event.position)
		if cell != _hover:
			_hover = cell
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := _cell_at(event.position)
		if cell.x >= 0:
			picked.emit(ALIGNS[cell.x], ALIGNS[cell.y])
			accept_event()


func _is_chosen(col: int, row: int) -> bool:
	if mixed:
		return false
	if space_between:
		# Only the cross axis is chosen; the main axis is spread out.
		return ALIGNS[row] == align_y if horizontal else ALIGNS[col] == align_x
	return ALIGNS[col] == align_x and ALIGNS[row] == align_y


func _draw() -> void:
	draw_style_box(UiTheme.box(UiTheme.FIELD, 5), Rect2(Vector2.ZERO, size))
	for row in 3:
		for col in 3:
			var r := _cell_rect(col, row)
			var c := r.get_center()
			if _is_chosen(col, row):
				_draw_bars(c, r.size, UiTheme.ACCENT)
			elif Vector2i(col, row) == _hover:
				_draw_bars(c, r.size, Color(UiTheme.TEXT_SECONDARY, 0.6))
			else:
				draw_circle(c, 1.3, Color(UiTheme.TEXT_SECONDARY, 0.55))


## Three bars of different length standing for children, lined up the way
## they would sit in that cell.
func _draw_bars(c: Vector2, cell: Vector2, color: Color) -> void:
	var unit := minf(cell.x, cell.y) / 22.0
	var lengths := [9.0, 13.0, 7.0]
	for i in 3:
		var along := (i - 1) * 3.2 * unit
		var length: float = lengths[i] * unit
		var start: Vector2
		var end: Vector2
		if horizontal:
			# Vertical bars side by side, lined up at the top, middle or bottom.
			var top := c.y - length * 0.5
			if align_y == DesignNode.LAYOUT_START:
				top = c.y - 6.5 * unit
			elif align_y == DesignNode.LAYOUT_END:
				top = c.y + 6.5 * unit - length
			start = Vector2(c.x + along, top)
			end = Vector2(c.x + along, top + length)
		else:
			var left := c.x - length * 0.5
			if align_x == DesignNode.LAYOUT_START:
				left = c.x - 6.5 * unit
			elif align_x == DesignNode.LAYOUT_END:
				left = c.x + 6.5 * unit - length
			start = Vector2(left, c.y + along)
			end = Vector2(left + length, c.y + along)
		draw_line(start, end, color, maxf(1.5, 1.8 * unit), true)
