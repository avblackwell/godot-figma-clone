class_name ConstraintsControls
extends RefCounted
## The constraints row of the design panel's Position section, shown for
## children of ordinary frames (and children taken out of an auto layout
## flow): a diagram to click plus a menu for each axis. Also owns the
## Position header button that takes children of auto layout frames out of
## the flow (absolute position) or puts them back.

const H_OPTIONS := [
	[DesignNode.CONSTRAINT_MIN, "Left"],
	[DesignNode.CONSTRAINT_MAX, "Right"],
	[DesignNode.CONSTRAINT_STRETCH, "Left and right"],
	[DesignNode.CONSTRAINT_CENTER, "Center"],
	[DesignNode.CONSTRAINT_SCALE, "Scale"],
]
const V_OPTIONS := [
	[DesignNode.CONSTRAINT_MIN, "Top"],
	[DesignNode.CONSTRAINT_MAX, "Bottom"],
	[DesignNode.CONSTRAINT_STRETCH, "Top and bottom"],
	[DesignNode.CONSTRAINT_CENTER, "Center"],
	[DesignNode.CONSTRAINT_SCALE, "Scale"],
]

var state: AppState
var row: HBoxContainer
var widget: ConstraintsWidget
var absolute_button: ToolbarButton
var menus: Array = []
var _updating := false


func _init(p_state: AppState) -> void:
	state = p_state
	absolute_button = ToolbarButton.new("absolute", "Absolute position", Vector2(24, 24))
	absolute_button.pressed.connect(func(): state.set_absolute(not absolute_button.active))
	row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	widget = ConstraintsWidget.new()
	widget.picked.connect(func(h, v): state.set_constraint(h, v))
	row.add_child(widget)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	for horizontal in [true, false]:
		var menu := OptionButton.new()
		menu.tooltip_text = "Horizontal constraint" if horizontal else "Vertical constraint"
		menu.focus_mode = Control.FOCUS_NONE
		menu.fit_to_longest_item = false
		menu.clip_text = true
		menu.custom_minimum_size = Vector2(0, 28)
		menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for option in (H_OPTIONS if horizontal else V_OPTIONS):
			menu.add_item(option[1])
			menu.set_item_metadata(menu.item_count - 1, option[0])
		menu.item_selected.connect(func(i):
			if not _updating:
				state.set_constraint(horizontal, str(menu.get_item_metadata(i))))
		column.add_child(menu)
		menus.append(menu)
	row.add_child(column)


## True when every selected layer has constraints that matter: its parent is
## a frame that does not place it with auto layout.
func applies_to(nodes: Array) -> bool:
	if nodes.is_empty():
		return false
	for n in nodes:
		var parent := state.document.get_parent(n)
		if parent == null or not parent.is_frame() or state.document.is_in_flow(n):
			return false
	return true


func refresh(nodes: Array) -> void:
	_updating = true
	var in_auto := not nodes.is_empty() and nodes.all(func(n):
		var parent := state.document.get_parent(n)
		return parent != null and parent.has_auto_layout())
	absolute_button.visible = in_auto
	absolute_button.active = in_auto and nodes.all(func(n): return n.layout_absolute)
	absolute_button.queue_redraw()
	row.visible = applies_to(nodes)
	if row.visible:
		var first: DesignNode = nodes[0]
		widget.set_state(first.constraint_h, first.constraint_v)
		for i in 2:
			var key := "constraint_h" if i == 0 else "constraint_v"
			var value: String = first.get(key)
			var menu: OptionButton = menus[i]
			if nodes.any(func(n): return n.get(key) != value):
				menu.select(-1)
				menu.text = "Mixed"
			else:
				menu.select(DesignNode.CONSTRAINTS.find(value))
	_updating = false
