class_name InspectPanel
extends VBoxContainer
## Dev Mode's right panel: read-only facts about the selection, ready to copy.
##
## With one layer selected it shows the layer's name and component, a box
## model with its offset, border, padding and size, its layout values,
## typography, colours, effects, the styles and variables it uses, CSS for
## it, the image and vector assets inside it, and an export row. Clicking any
## value copies it. With several layers it lists them; with nothing selected
## it lists the page's frames and sections.
##
## Nothing here changes the document: exports use the panel's own scale and
## format, not the layer's saved export settings.

## Select a layer and bring it into view.
signal focus_requested(id: String)
## Export these targets (see DesignExporter).
signal export_requested(targets: Array)
signal go_to_main_requested
## The pointer is over the box model of a layer ("" when it leaves), so the
## canvas can show that layer's padding and gaps.
signal spacing_hovered(id: String)

const EXPORT_SCALES := ["0.5x", "1x", "1.5x", "2x", "3x", "4x"]

var state: AppState
## How the Colors section writes colours (DevInspect.COLOR_FORMATS).
var color_format := DevInspect.COLOR_HEX
## Unit of lengths in generated code.
var unit := DevInspect.UNIT_PX
var export_scale := "1x"
var export_format := DesignExporter.FORMAT_PNG
## The text most recently copied from the panel.
var last_copied := ""
## Current CSS shown in the Code section ("" when there is none).
var code_text := ""

var _refresh_queued := false
var _code_edit: TextEdit
var _box_model: BoxModelView
var _sections := {}


func setup(p_state: AppState) -> void:
	state = p_state
	add_theme_constant_override("separation", 0)
	state.selection_changed.connect(_queue_refresh)
	state.document.changed.connect(_queue_refresh)
	state.document.current_page_changed.connect(_queue_refresh)
	refresh()


func _queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	(func():
		_refresh_queued = false
		if is_visible_in_tree():
			refresh()).call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree() and state:
		refresh()


## The section titled `title`, or null (for tests).
func get_section(title: String) -> Control:
	return _sections.get(title)


func copy_text(text: String) -> void:
	last_copied = text
	DisplayServer.clipboard_set(text)


# --- Building ---------------------------------------------------------------

func refresh() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_sections = {}
	_code_edit = null
	_box_model = null
	code_text = ""
	if state == null:
		return
	var nodes := state.get_selected_nodes()
	if nodes.is_empty():
		_build_page()
	elif nodes.size() == 1:
		_build_layer(nodes[0])
	else:
		_build_multi(nodes)


static func _margins(c: MarginContainer, l: int, t: int, r: int, b: int) -> void:
	c.add_theme_constant_override("margin_left", l)
	c.add_theme_constant_override("margin_top", t)
	c.add_theme_constant_override("margin_right", r)
	c.add_theme_constant_override("margin_bottom", b)


func _section(title: String, header_extra: Array = []) -> VBoxContainer:
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	add_child(outer)
	var margin := MarginContainer.new()
	_margins(margin, 16, 8, 12, 10)
	outer.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	margin.add_child(box)
	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 24)
	header.add_theme_constant_override("separation", 4)
	var label := Label.new()
	label.text = title
	label.theme_type_variation = "SectionLabel"
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(label)
	for c in header_extra:
		header.add_child(c)
	box.add_child(header)
	outer.add_child(HSeparator.new())
	_sections[title] = box
	return box


## A row with a label and a value; clicking the value copies `copy` (or the
## value itself).
func _value_row(parent: Container, key: String, value: String, copy := "") -> Button:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size = Vector2(0, 24)
	var k := Label.new()
	k.text = key
	k.theme_type_variation = "SecondaryLabel"
	k.custom_minimum_size = Vector2(84, 0)
	k.clip_text = true
	row.add_child(k)
	var b := _copy_button(value, copy if copy != "" else value)
	row.add_child(b)
	parent.add_child(row)
	return b


func _copy_button(text: String, copy: String) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.tooltip_text = "Click to copy"
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(0, 0, 0, 0), 4, 6, 3))
	b.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.HOVER, 4, 6, 3))
	b.add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.DEV_SOFT, 4, 6, 3))
	b.add_theme_color_override("font_color", UiTheme.TEXT)
	b.pressed.connect(func(): _flash_copied(b, copy))
	return b


func _flash_copied(b: Button, copy: String) -> void:
	copy_text(copy)
	var shown := b.text
	b.text = "Copied"
	b.add_theme_color_override("font_color", UiTheme.DEV)
	get_tree().create_timer(0.9).timeout.connect(func():
		if is_instance_valid(b):
			b.text = shown
			b.add_theme_color_override("font_color", UiTheme.TEXT))


static func _option(items: Array, selected: Variant, tooltip: String, width := 0.0) -> OptionButton:
	var menu := OptionButton.new()
	menu.focus_mode = FOCUS_NONE
	menu.tooltip_text = tooltip
	menu.custom_minimum_size = Vector2(width, 24)
	menu.fit_to_longest_item = width <= 0.0
	menu.clip_text = width > 0.0
	for item in items:
		menu.add_item(item[1])
		menu.set_item_metadata(menu.item_count - 1, item[0])
		if item[0] == selected:
			menu.select(menu.item_count - 1)
	return menu


func _header(icon: String, title: String, subtitle: String, color := UiTheme.TEXT) -> HBoxContainer:
	var margin := MarginContainer.new()
	_margins(margin, 16, 12, 12, 10)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	margin.add_child(row)
	var ic := _Icon.new(icon, color)
	row.add_child(ic)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	var t := Label.new()
	t.text = title
	t.theme_type_variation = "SectionLabel"
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.name = "Title"
	titles.add_child(t)
	if subtitle != "":
		var s := Label.new()
		s.text = subtitle
		s.theme_type_variation = "SecondaryLabel"
		titles.add_child(s)
	row.add_child(titles)
	add_child(HSeparator.new())
	return row


# --- Nothing selected -------------------------------------------------------

func _build_page() -> void:
	var page := state.document.current_page
	_header("file", page.name if page else "Page", "Page")
	var frames := state.document.get_children("").filter(func(n): return n.is_frame() or n.is_section())
	frames.reverse()
	var box := _section("Frames")
	if frames.is_empty():
		var empty := Label.new()
		empty.text = "No frames on this page."
		empty.theme_type_variation = "SecondaryLabel"
		box.add_child(empty)
	for f in frames:
		box.add_child(_layer_link(f, "%s × %s" % [DevInspect.num(f.size.x), DevInspect.num(f.size.y)]))
	var hint := MarginContainer.new()
	_margins(hint, 16, 10, 12, 10)
	var l := Label.new()
	l.text = "Select a layer to inspect it. Hover other layers to measure the distance to them."
	l.theme_type_variation = "SecondaryLabel"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_child(l)
	add_child(hint)


func _layer_link(node: DesignNode, detail: String) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = "      " + node.name
	b.custom_minimum_size = Vector2(0, 28)
	b.clip_text = true
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(0, 0, 0, 0), 4, 6, 3))
	b.add_theme_stylebox_override("hover", UiTheme.box(UiTheme.HOVER, 4, 6, 3))
	b.add_theme_stylebox_override("pressed", UiTheme.box(UiTheme.DEV_SOFT, 4, 6, 3))
	b.add_theme_color_override("font_color", UiTheme.TEXT)
	var ic := _Icon.new(node.get_icon(), UiTheme.TEXT_SECONDARY)
	ic.position = Vector2(6, 6)
	ic.mouse_filter = MOUSE_FILTER_IGNORE
	b.add_child(ic)
	var d := Label.new()
	d.text = detail
	d.theme_type_variation = "SecondaryLabel"
	d.mouse_filter = MOUSE_FILTER_IGNORE
	d.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
	d.offset_left = -90
	d.offset_right = -6
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	d.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.add_child(d)
	var id := node.id
	b.pressed.connect(func(): focus_requested.emit(id))
	return b


# --- Several layers ---------------------------------------------------------

func _build_multi(nodes: Array) -> void:
	_header("layers", "%d layers" % nodes.size(), "Selection")
	var bounds := state.get_selection_bounds(false)
	var box := _section("Selection")
	_value_row(box, "Width", DevInspect.num(bounds.size.x))
	_value_row(box, "Height", DevInspect.num(bounds.size.y))
	var list := _section("Layers")
	for n in nodes:
		list.add_child(_layer_link(n, DesignNode.type_label(n.type)))
	_build_export(nodes)


# --- One layer --------------------------------------------------------------

func _build_layer(node: DesignNode) -> void:
	var doc := state.document
	var subtitle := DesignNode.type_label(node.type)
	var color := UiTheme.TEXT
	if node.is_instance():
		var main := state.get_main_component(node)
		subtitle = "Instance of %s" % (main.name if main else "a missing component")
		color = UiTheme.COMPONENT
	elif node.is_component():
		subtitle = "Main component"
		color = UiTheme.COMPONENT
	elif node.is_component_set():
		subtitle = "Component set"
		color = UiTheme.COMPONENT
	var row := _header(node.get_icon(), node.name, subtitle, color)
	if node.is_instance() and state.get_main_component(node):
		var go := ToolbarButton.new("go_to_main", "Go to main component", Vector2(28, 28))
		go.pressed.connect(func(): go_to_main_requested.emit())
		row.add_child(go)

	_build_component_props(node)
	_build_layout(node)
	_build_typography(node)
	_build_colors(node)
	_build_effects(node)
	_build_tokens(node)
	_build_code(node)
	_build_assets(node)
	_build_export([node])


func _build_component_props(node: DesignNode) -> void:
	if not node.is_instance():
		return
	var main := state.get_main_component(node)
	if main == null:
		return
	var rows := []
	var set_node := state.get_instance_set(node)
	if set_node:
		var values := state.document.get_variant_values(set_node, main)
		for k in values:
			rows.append([str(k), str(values[k])])
	for def in state.document.get_prop_defs(main):
		var v: Variant = state.get_instance_prop_value(node, def)
		if def["type"] == DesignNode.PROP_INSTANCE_SWAP:
			var comp := state.document.get_node_anywhere(str(v))
			v = comp.name if comp else "—"
		rows.append([str(def["name"]), str(v)])
	if rows.is_empty():
		return
	var box := _section("Properties")
	for r in rows:
		_value_row(box, r[0], r[1])


func _build_layout(node: DesignNode) -> void:
	var doc := state.document
	var box := _section("Layout")
	_box_model = BoxModelView.new()
	_box_model.model = DevInspect.box_model(doc, node)
	var id := node.id
	_box_model.mouse_entered.connect(func(): spacing_hovered.emit(id))
	_box_model.mouse_exited.connect(func(): spacing_hovered.emit(""))
	box.add_child(_box_model)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	box.add_child(spacer)
	var r := DevInspect.relative_rect(doc, node)
	_value_row(box, "Width", DevInspect.num(r.size.x) + "px", DevInspect.length(r.size.x, unit))
	_value_row(box, "Height", DevInspect.num(r.size.y) + "px", DevInspect.length(r.size.y, unit))
	_value_row(box, "Left", DevInspect.num(r.position.x) + "px", DevInspect.length(r.position.x, unit))
	_value_row(box, "Top", DevInspect.num(r.position.y) + "px", DevInspect.length(r.position.y, unit))
	var degrees := node.get_rotation_degrees()
	if not is_zero_approx(degrees):
		_value_row(box, "Rotation", DevInspect.num(degrees) + "°")
	if node.corner_radius > 0.0 and node.type in [DesignNode.TYPE_RECT, DesignNode.TYPE_FRAME, DesignNode.TYPE_POLYGON, DesignNode.TYPE_STAR]:
		_value_row(box, "Radius", DevInspect.num(node.corner_radius) + "px")
	if node.opacity < 0.999:
		_value_row(box, "Opacity", "%d%%" % roundi(node.opacity * 100.0))
	if node.has_auto_layout():
		_value_row(box, "Auto layout", "Horizontal" if node.is_horizontal_layout() else "Vertical")
		_value_row(box, "Gap", "Auto (space between)" if node.layout_gap_auto else DevInspect.num(node.layout_gap) + "px")
		_value_row(box, "Padding", "%s %s %s %s" % [DevInspect.num(node.padding_top), DevInspect.num(node.padding_right), DevInspect.num(node.padding_bottom), DevInspect.num(node.padding_left)])
		if node.layout_wrap:
			_value_row(box, "Wrap gap", "Auto (space between)" if node.layout_counter_gap_auto else DevInspect.num(node.layout_counter_gap) + "px")
		if node.is_horizontal_layout() and node.layout_align_baseline:
			_value_row(box, "Align", "Text baseline")
	for pair in [["min_width", "Min width"], ["max_width", "Max width"], ["min_height", "Min height"], ["max_height", "Max height"]]:
		if float(node.get(pair[0])) >= 0.0:
			_value_row(box, pair[1], DevInspect.num(float(node.get(pair[0]))) + "px")
	var parent := doc.get_parent(node)
	if parent and (parent.has_auto_layout() or node.has_auto_layout()):
		_value_row(box, "Width sizing", node.get_sizing(true).capitalize())
		_value_row(box, "Height sizing", node.get_sizing(false).capitalize())


func _build_typography(node: DesignNode) -> void:
	var rows := DevInspect.typography(state.document, node)
	if rows.is_empty():
		return
	var box := _section("Typography")
	var sample := Label.new()
	sample.text = "Ag"
	var font := FontLibrary.get_font(node.font_family, node.font_weight, node.font_italic)
	if font:
		sample.add_theme_font_override("font", font)
	sample.add_theme_font_size_override("font_size", 28)
	box.add_child(sample)
	for r in rows:
		_value_row(box, r[0], r[1])
	_value_row(box, "Content", node.text.replace("\n", " ").left(60), node.text)


func _build_colors(node: DesignNode) -> void:
	var entries := DevInspect.colors(state.document, node)
	if entries.is_empty():
		return
	var fmt := _option(DevInspect.COLOR_FORMATS.map(func(f): return [f, DevInspect.COLOR_FORMAT_LABELS[f]]), color_format, "Colour format", 60)
	fmt.item_selected.connect(func(i):
		color_format = fmt.get_item_metadata(i)
		_queue_refresh())
	var box := _section("Colors", [fmt])
	for e in entries:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.custom_minimum_size = Vector2(0, 26)
		var sw := _Swatch.new(e)
		row.add_child(sw)
		var text: String = e["label"]
		var copy: String = text
		if e["type"] == Paint.SOLID:
			text = DevInspect.format_color(e["color"], color_format)
			copy = text
		elif not e["stops"].is_empty():
			var parts := PackedStringArray()
			for s in e["stops"]:
				parts.append("%s %d%%" % [DevInspect.format_color(s["color"], color_format), roundi(float(s["position"]) * 100.0)])
			copy = ", ".join(parts)
		var token: String = e["variable"] if e["variable"] != "" else e["style"]
		var b := _copy_button(token if token != "" else text, copy)
		if token != "":
			b.tooltip_text = "%s · %s (click to copy)" % [token, text]
		row.add_child(b)
		var role := Label.new()
		role.text = e["role"]
		role.theme_type_variation = "SecondaryLabel"
		row.add_child(role)
		box.add_child(row)


func _build_effects(node: DesignNode) -> void:
	var effects := DesignEffect.active(node.effects)
	if effects.is_empty():
		return
	var box := _section("Effects")
	for e in effects:
		var et := str(e.get("type", ""))
		var value := ""
		if DesignEffect.is_shadow(et):
			var off := DesignEffect.offset_of(e)
			value = "%s %s %s %s %s" % [DevInspect.num(off.x), DevInspect.num(off.y), DevInspect.num(float(e.get("blur", 0.0))), DevInspect.num(float(e.get("spread", 0.0))), DevInspect.color_css(DesignEffect.color_of(e))]
		else:
			value = "Blur " + DevInspect.num(float(e.get("blur", 0.0)))
		_value_row(box, DesignEffect.label(et), value)


func _build_tokens(node: DesignNode) -> void:
	var styles := DevInspect.used_styles(state.document, node)
	var vars := DevInspect.used_variables(state.document, node)
	if styles.is_empty() and vars.is_empty():
		return
	var box := _section("Styles and variables")
	for s in styles:
		_value_row(box, "%s style" % s["role"], s["name"])
	for v in vars:
		var b := _value_row(box, v["property"], "%s  %s" % [v["name"], v["value"]], "var(--%s)" % DevInspect.css_name(v["name"]))
		b.tooltip_text = "%s · %s (click to copy the CSS variable)" % [v["collection"], v["name"]]


func _build_code(node: DesignNode) -> void:
	var lang := _option([["css", "CSS"]], "css", "Language", 54)
	var units := _option([[DevInspect.UNIT_PX, "px"], [DevInspect.UNIT_REM, "rem"]], unit, "Unit", 52)
	units.item_selected.connect(func(i):
		unit = units.get_item_metadata(i)
		_queue_refresh())
	var copy := ToolbarButton.new("copy", "Copy code", Vector2(24, 24))
	copy.icon_size = 14
	var box := _section("Code", [lang, units, copy])
	code_text = DevInspect.css(state.document, node, {"unit": unit})
	copy.pressed.connect(func(): copy_text(code_text))
	_code_edit = TextEdit.new()
	_code_edit.editable = false
	_code_edit.text = code_text
	_code_edit.scroll_fit_content_height = true
	_code_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_code_edit.context_menu_enabled = true
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["JetBrains Mono", "SF Mono", "Menlo", "Consolas", "DejaVu Sans Mono", "monospace"])
	_code_edit.add_theme_font_override("font", mono)
	_code_edit.add_theme_font_size_override("font_size", 10)
	_code_edit.add_theme_stylebox_override("normal", UiTheme.box(UiTheme.FIELD, 6, 8, 8))
	_code_edit.add_theme_stylebox_override("read_only", UiTheme.box(UiTheme.FIELD, 6, 8, 8))
	_code_edit.add_theme_color_override("font_readonly_color", UiTheme.TEXT)
	box.add_child(_code_edit)


## Image fills and vector shapes inside the layer (and the layer itself).
func get_assets(node: DesignNode) -> Array:
	var out := []
	var ids := [node.id] + state.document.get_descendant_ids(node.id)
	for id in ids:
		var n := state.document.get_node_by_id(id)
		if n == null or not n.visible or out.size() >= 20:
			continue
		if n.has_image_fill() or n.type == DesignNode.TYPE_VECTOR or n.is_boolean():
			out.append(n)
	# Boolean groups export as one asset: leave out shapes inside them.
	return out.filter(func(n): return not out.any(func(o): return o != n and o.is_boolean() and state.document.is_ancestor_of(o.id, n.id)))


func _build_assets(node: DesignNode) -> void:
	var assets := get_assets(node)
	if assets.is_empty():
		return
	var box := _section("Assets")
	for a in assets:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		var link := _layer_link(a, "SVG" if not a.has_image_fill() else "PNG")
		link.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(link)
		var dl := ToolbarButton.new("download", "Export %s" % a.name, Vector2(28, 28))
		dl.icon_size = 14
		var format := DesignExporter.FORMAT_PNG if a.has_image_fill() else DesignExporter.FORMAT_SVG
		var target_node: DesignNode = a
		dl.pressed.connect(func(): export_requested.emit([DesignExporter.layer_target(state.document, target_node, [DesignExporter.make_setting("1x", "", format)])]))
		row.add_child(dl)
		box.add_child(row)


func _build_export(nodes: Array) -> void:
	var box := _section("Export")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var scale := _option(EXPORT_SCALES.map(func(s): return [s, s]), export_scale, "Scale")
	scale.size_flags_horizontal = SIZE_EXPAND_FILL
	scale.item_selected.connect(func(i): export_scale = scale.get_item_metadata(i))
	row.add_child(scale)
	var format := _option(DesignExporter.FORMATS.map(func(f): return [f, f]), export_format, "Format")
	format.size_flags_horizontal = SIZE_EXPAND_FILL
	format.item_selected.connect(func(i): export_format = format.get_item_metadata(i))
	row.add_child(format)
	box.add_child(row)
	var saved := []
	for n in nodes:
		for s in n.export_settings:
			saved.append(s)
	if not saved.is_empty():
		var l := Label.new()
		l.text = "Saved settings: " + ", ".join(saved.map(func(s): return "%s %s" % [s["scale"], s["format"]]))
		l.theme_type_variation = "SecondaryLabel"
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)
	var b := Button.new()
	b.text = "Export %s" % (nodes[0].name if nodes.size() == 1 else "%d layers" % nodes.size())
	b.focus_mode = FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 30)
	b.clip_text = true
	b.add_theme_stylebox_override("normal", UiTheme.bordered(UiTheme.PANEL, UiTheme.BORDER, 5))
	b.add_theme_stylebox_override("hover", UiTheme.bordered(UiTheme.HOVER, UiTheme.BORDER, 5))
	b.pressed.connect(func(): export_requested.emit(get_export_targets(nodes)))
	box.add_child(b)


## Export targets for `nodes` at the panel's scale and format.
func get_export_targets(nodes: Array) -> Array:
	var setting := DesignExporter.make_setting(export_scale, "" if export_scale == "1x" else "@" + export_scale, export_format)
	return nodes.map(func(n): return DesignExporter.layer_target(state.document, n, [setting]))


# --- Small controls ---------------------------------------------------------

class _Icon extends Control:
	var icon := ""
	var color := UiTheme.TEXT

	func _init(p_icon: String, p_color: Color) -> void:
		icon = p_icon
		color = p_color
		custom_minimum_size = Vector2(16, 16)
		size = Vector2(16, 16)
		size_flags_vertical = SIZE_SHRINK_CENTER

	func _draw() -> void:
		Icons.draw(self, icon, Rect2(Vector2.ZERO, Vector2(16, 16)), color)


class _Swatch extends Control:
	var entry := {}

	func _init(p_entry: Dictionary) -> void:
		entry = p_entry
		custom_minimum_size = Vector2(16, 16)
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, Vector2(16, 16))
		# Checkerboard under see-through colours.
		draw_rect(r, Color.WHITE)
		for i in 2:
			for j in 2:
				if (i + j) % 2 == 0:
					draw_rect(Rect2(Vector2(i, j) * 8.0, Vector2(8, 8)), Color(0.85, 0.85, 0.85))
		var stops: Array = entry.get("stops", [])
		if stops.size() >= 2:
			for x in 16:
				var t := (x + 0.5) / 16.0
				draw_rect(Rect2(x, 0, 1, 16), Paint.sample_stops(stops.map(func(s): return {"position": s["position"], "color": (s["color"] as Color).to_html(false), "opacity": (s["color"] as Color).a}), t))
		else:
			draw_rect(r, entry.get("color", Color.WHITE))
		draw_rect(r, Color(0, 0, 0, 0.12), false, 1.0)
