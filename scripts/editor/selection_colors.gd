class_name SelectionColors
extends RefCounted
## The colours used anywhere in a selection, for the Selection colors section
## of the design panel: solid fills and strokes, the colours of styled text
## ranges and shadow colours, from the selected layers and everything inside
## them. Hidden layers and hidden paints are left out.
##
## Colours that come from a colour style are listed once per style, and
## paints bound to a colour variable once per variable; the rest are listed
## once per colour (hex and opacity). Changing a listed colour changes every
## use of it in the selection; changing a style or variable entry swaps the
## style or variable everywhere it is used.

const KIND_COLOR := "color"
const KIND_STYLE := "style"
const KIND_VARIABLE := "variable"


## One entry per distinct colour, style and variable used in `snap` (a
## snapshot from AppState.snapshot_subtrees()), styles first, then
## variables, then plain colours, each in the order they are first met:
## {"kind", "key", "color": Color, "style_id", "variable_id", "count"}.
static func collect(document: DesignDocument, snap: Dictionary) -> Array:
	var styles := []
	var variables := []
	var colors := []
	var by_key := {}
	var hidden := {}
	for id in snap:
		var d: Dictionary = snap[id]
		if not bool(d.get("visible", true)) or hidden.has(str(d.get("parent_id", ""))):
			hidden[id] = true
			continue
		for stack_key in ["fills", "strokes"]:
			var style_key := "stroke_style_id" if stack_key == "strokes" else "fill_style_id"
			if stack_key == "strokes" and float(d.get("stroke_width", 1.0)) <= 0.0:
				continue
			var style_id := str(d.get(style_key, ""))
			if document.library.has_style(style_id):
				_add(by_key, styles, KIND_STYLE, "s:" + style_id, _style_color(document, style_id), style_id, "")
				continue
			for p in d.get(stack_key, []):
				if not (p is Dictionary) or not bool(p.get("visible", true)) or p.get("type") != Paint.SOLID:
					continue
				var c := paint_color(p)
				var variable_id := str(p.get("variable", ""))
				if variable_id != "" and document.library.has_variable(variable_id):
					_add(by_key, variables, KIND_VARIABLE, "v:" + variable_id, c, "", variable_id)
				else:
					_add(by_key, colors, KIND_COLOR, color_key(c), c, "", "")
		if str(d.get("type", "")) == DesignNode.TYPE_TEXT and d.get("styles") is Array:
			for run in d["styles"]:
				if run is Dictionary and run.has("fill"):
					var c := DesignNode.parse_color(run["fill"], Color.BLACK)
					_add(by_key, colors, KIND_COLOR, color_key(c), c, "", "")
		if not document.library.has_style(str(d.get("effect_style_id", ""))):
			for e in d.get("effects", []):
				if e is Dictionary and bool(e.get("visible", true)) and DesignEffect.is_shadow(str(e.get("type", ""))):
					var c := DesignNode.parse_color(e.get("color", ""), DesignEffect.DEFAULT_SHADOW_COLOR)
					_add(by_key, colors, KIND_COLOR, color_key(c), c, "", "")
	return styles + variables + colors


static func _add(by_key: Dictionary, list: Array, kind: String, key: String, color: Color, style_id: String, variable_id: String) -> void:
	if by_key.has(key):
		by_key[key]["count"] += 1
		return
	var entry := {"kind": kind, "key": key, "color": color, "style_id": style_id, "variable_id": variable_id, "count": 1}
	by_key[key] = entry
	list.append(entry)


## The colour a paint style shows (its top solid paint).
static func _style_color(document: DesignDocument, style_id: String) -> Color:
	var value: Variant = document.library.get_style(style_id).get("value", [])
	if value is Array:
		for i in range(value.size() - 1, -1, -1):
			if value[i] is Dictionary and value[i].get("type") == Paint.SOLID:
				return paint_color(value[i])
	return Color.TRANSPARENT


## A solid paint's colour with its opacity as alpha.
static func paint_color(p: Dictionary) -> Color:
	var c := DesignNode.parse_color(p.get("color", ""), Color.BLACK)
	c.a = clampf(float(p.get("opacity", 1.0)), 0.0, 1.0)
	return c


## Colours that look the same in the panel (hex and whole-percent opacity)
## count as one.
static func color_key(c: Color) -> String:
	return "c:%s/%d" % [c.to_html(false), roundi(c.a * 100.0)]


static func _same(a: Color, b: Color) -> bool:
	return color_key(a) == color_key(b)


## `data` (one layer's snapshot) with every plain use of colour `from`
## changed to `to` (alpha is the opacity). Styled stacks and paints bound to
## variables are left alone.
static func replace_color(data: Dictionary, from: Color, to: Color) -> Dictionary:
	var d := data
	for stack_key in ["fills", "strokes"]:
		var style_key := "stroke_style_id" if stack_key == "strokes" else "fill_style_id"
		if str(d.get(style_key, "")) != "" or not d.has(stack_key):
			continue
		var stack: Array = d[stack_key]
		var changed := false
		var out := []
		for p in stack:
			if p is Dictionary and p.get("type") == Paint.SOLID and str(p.get("variable", "")) == "" and _same(paint_color(p), from):
				var q: Dictionary = p.duplicate()
				q["color"] = to.to_html(false)
				q["opacity"] = to.a
				out.append(q)
				changed = true
			else:
				out.append(p)
		if changed:
			d = d.duplicate() if d == data else d
			d[stack_key] = out
	if str(d.get("type", "")) == DesignNode.TYPE_TEXT and d.get("styles") is Array:
		var runs := []
		var changed := false
		for run in d["styles"]:
			if run is Dictionary and run.has("fill") and _same(DesignNode.parse_color(run["fill"], Color.BLACK), from):
				var r: Dictionary = run.duplicate()
				r["fill"] = to.to_html(true)
				runs.append(r)
				changed = true
			else:
				runs.append(run)
		if changed:
			d = d.duplicate() if d == data else d
			d["styles"] = runs
	if str(d.get("effect_style_id", "")) == "" and d.has("effects"):
		var effects := []
		var changed := false
		for e in d["effects"]:
			if e is Dictionary and DesignEffect.is_shadow(str(e.get("type", ""))) \
					and _same(DesignNode.parse_color(e.get("color", ""), DesignEffect.DEFAULT_SHADOW_COLOR), from):
				var c: Dictionary = e.duplicate()
				c["color"] = to.to_html(true)
				effects.append(c)
				changed = true
			else:
				effects.append(e)
		if changed:
			d = d.duplicate() if d == data else d
			d["effects"] = effects
	return d


## `data` with colour style `from_id` swapped for `to_id` in its fills and
## strokes.
static func replace_style(data: Dictionary, from_id: String, to_style: Dictionary) -> Dictionary:
	var d := data
	for style_key in ["fill_style_id", "stroke_style_id"]:
		if str(d.get(style_key, "")) == from_id:
			d = d.duplicate() if d == data else d
			d.merge(DesignLibrary.style_props(to_style, style_key, d), true)
			d[style_key] = to_style["id"]
	return d


## `data` with paints bound to variable `from_id` bound to `to_id` instead,
## showing `color` (the new variable's value for this layer).
static func replace_variable(data: Dictionary, from_id: String, to_id: String, color: Color) -> Dictionary:
	var d := data
	for stack_key in ["fills", "strokes"]:
		if not d.has(stack_key):
			continue
		var out := []
		var changed := false
		for p in d[stack_key]:
			if p is Dictionary and str(p.get("variable", "")) == from_id:
				var q: Dictionary = p.duplicate()
				q["variable"] = to_id
				q["color"] = color.to_html(false)
				q["opacity"] = color.a
				out.append(q)
				changed = true
			else:
				out.append(p)
		if changed:
			d = d.duplicate() if d == data else d
			d[stack_key] = out
	return d
