class_name DesignLibrary
extends RefCounted
## A document's local styles and variables.
##
## Styles are named, reusable values that layers point at by id:
##
##   {"id", "kind": "paint" | "text" | "effect" | "grid", "name", "description", "value"}
##
## A paint style's value is a paint stack (see Paint), used for fills or
## strokes; a text style's value holds the TEXT_KEYS below; an effect style's
## value is an effect list (see DesignEffect); a grid style's value is a
## layout grid list (see LayoutGrid), used by frames. A layer keeps the
## style's values in its own properties as well as the style's id
## (`fill_style_id`, `stroke_style_id`, `text_style_id`, `effect_style_id`,
## `grid_style_id`),
## so drawing and export need nothing new: when a style changes, the document
## writes the new values into every layer that uses it.
##
## Variables are named values organised in collections, each with one or
## more modes (the first mode is the default):
##
##   collection {"id", "name", "modes": [{"id", "name"}, ...]}
##   variable {"id", "collection", "name", "type", "description",
##             "values": {mode_id: value or {"alias": variable_id}}}
##
## Colour values are stored as "rrggbbaa" text, numbers as floats, strings
## as text and booleans as bools. A value can instead point at another
## variable of the same type (an alias), resolved in that variable's own
## collection mode.
##
## Layers bind variables to properties through `bound_variables`
## (property key -> variable id); solid paints carry a "variable" key. Which
## mode a layer sees for a collection is the one set on the nearest of the
## layer, its ancestors and its page (`variable_modes`, collection id ->
## mode id), or else the collection's first mode. As with styles, the
## resolved value is written into the layer's own property.
##
## Style and variable names may contain "/" to group them, as in "Brand/Blue".

const KIND_PAINT := "paint"
const KIND_TEXT := "text"
const KIND_EFFECT := "effect"
const KIND_GRID := "grid"
const KINDS := [KIND_PAINT, KIND_TEXT, KIND_EFFECT, KIND_GRID]

const TYPE_COLOR := "color"
const TYPE_NUMBER := "number"
const TYPE_STRING := "string"
const TYPE_BOOLEAN := "boolean"
const TYPES := [TYPE_COLOR, TYPE_NUMBER, TYPE_STRING, TYPE_BOOLEAN]

## Properties a text style sets.
const TEXT_KEYS := ["font_family", "font_weight", "font_italic", "font_size", "line_height", "line_height_unit",
	"letter_spacing", "paragraph_spacing", "paragraph_indent", "text_case", "text_decoration"]
## The layer key holding each kind of style; paint styles use the fill and
## stroke keys.
const STYLE_KEYS := ["fill_style_id", "stroke_style_id", "text_style_id", "effect_style_id", "grid_style_id"]

## Layer properties a variable can be bound to, with the variable type each
## takes. Paints are bound per paint (the "variable" key of a solid paint).
const BINDABLE := {
	"width": TYPE_NUMBER,
	"height": TYPE_NUMBER,
	"corner_radius": TYPE_NUMBER,
	"stroke_width": TYPE_NUMBER,
	"opacity": TYPE_NUMBER,
	"layout_gap": TYPE_NUMBER,
	"layout_counter_gap": TYPE_NUMBER,
	"padding_left": TYPE_NUMBER,
	"padding_top": TYPE_NUMBER,
	"padding_right": TYPE_NUMBER,
	"padding_bottom": TYPE_NUMBER,
	"min_width": TYPE_NUMBER,
	"max_width": TYPE_NUMBER,
	"min_height": TYPE_NUMBER,
	"max_height": TYPE_NUMBER,
	"font_size": TYPE_NUMBER,
	"line_height": TYPE_NUMBER,
	"letter_spacing": TYPE_NUMBER,
	"paragraph_spacing": TYPE_NUMBER,
	"text": TYPE_STRING,
	"font_family": TYPE_STRING,
	"visible": TYPE_BOOLEAN,
}
const MAX_ALIAS_DEPTH := 16

var styles: Array = []
var collections: Array = []
var variables: Array = []


# --- Files and snapshots ----------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"styles": styles.duplicate(true),
		"collections": collections.duplicate(true),
		"variables": variables.duplicate(true),
	}


## Replaces the library with `data` (from to_dict()), dropping entries it
## cannot read.
func load_dict(data: Variant) -> void:
	styles = []
	collections = []
	variables = []
	if not (data is Dictionary):
		return
	var seen := {}
	for raw in _array(data.get("styles")):
		var s := normalize_style(raw)
		if not s.is_empty() and not seen.has(s["id"]):
			seen[s["id"]] = true
			styles.append(s)
	for raw in _array(data.get("collections")):
		var c := normalize_collection(raw)
		if not c.is_empty() and not seen.has(c["id"]):
			seen[c["id"]] = true
			collections.append(c)
	for raw in _array(data.get("variables")):
		var v := normalize_variable(raw)
		if v.is_empty() or seen.has(v["id"]) or get_collection(v["collection"]).is_empty():
			continue
		seen[v["id"]] = true
		variables.append(v)


func is_empty() -> bool:
	return styles.is_empty() and collections.is_empty() and variables.is_empty()


static func _array(v: Variant) -> Array:
	return v if v is Array else []


static func normalize_style(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var kind := str(raw.get("kind", ""))
	if not KINDS.has(kind) or str(raw.get("id", "")) == "":
		return {}
	return {
		"id": str(raw["id"]),
		"kind": kind,
		"name": str(raw.get("name", "Style")),
		"description": str(raw.get("description", "")),
		"value": normalize_style_value(kind, raw.get("value")),
	}


static func normalize_style_value(kind: String, value: Variant) -> Variant:
	match kind:
		KIND_PAINT:
			return Paint.normalize_list(value)
		KIND_EFFECT:
			return DesignEffect.normalize_list(value)
		KIND_GRID:
			return LayoutGrid.normalize_list(value)
	var out := {}
	if value is Dictionary:
		# Read through a scratch text layer so values are checked the same way.
		var scratch := DesignNode.create(DesignNode.TYPE_TEXT)
		scratch.apply_dict(value)
		var d := scratch.to_dict()
		for k in TEXT_KEYS:
			out[k] = d[k]
	return out


static func normalize_collection(raw: Variant) -> Dictionary:
	if not (raw is Dictionary) or str(raw.get("id", "")) == "":
		return {}
	var modes := []
	var ids := {}
	for m in _array(raw.get("modes")):
		if m is Dictionary and str(m.get("id", "")) != "" and not ids.has(str(m["id"])):
			ids[str(m["id"])] = true
			modes.append({"id": str(m["id"]), "name": str(m.get("name", "Mode"))})
	if modes.is_empty():
		modes.append({"id": DesignNode.generate_id(), "name": "Mode 1"})
	return {"id": str(raw["id"]), "name": str(raw.get("name", "Collection")), "modes": modes}


static func normalize_variable(raw: Variant) -> Dictionary:
	if not (raw is Dictionary) or str(raw.get("id", "")) == "":
		return {}
	var type := str(raw.get("type", ""))
	if not TYPES.has(type):
		return {}
	var values := {}
	var raw_values: Variant = raw.get("values", {})
	if raw_values is Dictionary:
		for mode in raw_values:
			values[str(mode)] = clean_value(type, raw_values[mode])
	return {
		"id": str(raw["id"]),
		"collection": str(raw.get("collection", "")),
		"name": str(raw.get("name", "Variable")),
		"type": type,
		"description": str(raw.get("description", "")),
		"values": values,
	}


## `value` as stored for a variable of `type` (aliases are kept as they are).
static func clean_value(type: String, value: Variant) -> Variant:
	if value is Dictionary and value.has("alias"):
		return {"alias": str(value["alias"])}
	match type:
		TYPE_COLOR:
			if value is Color:
				return value.to_html(true)
			return DesignNode.parse_color(value, Color.BLACK).to_html(true)
		TYPE_NUMBER:
			if value is String:
				return value.to_float()
			return float(value) if (value is float or value is int or value is bool) else 0.0
		TYPE_BOOLEAN:
			if value is String:
				return value.to_lower() == "true"
			return bool(value) if value != null else false
	return str(value) if value != null else ""


static func default_value(type: String) -> Variant:
	match type:
		TYPE_COLOR:
			return "ffffffff"
		TYPE_NUMBER:
			return 0.0
		TYPE_BOOLEAN:
			return true
	return ""


static func type_label(type: String) -> String:
	return {TYPE_COLOR: "Color", TYPE_NUMBER: "Number", TYPE_STRING: "String", TYPE_BOOLEAN: "Boolean"}.get(type, "Variable")


static func kind_label(kind: String) -> String:
	return {KIND_PAINT: "Color", KIND_TEXT: "Text", KIND_EFFECT: "Effect", KIND_GRID: "Grid"}.get(kind, "Style")


## The style kind a layer key holds.
static func kind_for_key(style_key: String) -> String:
	match style_key:
		"text_style_id":
			return KIND_TEXT
		"effect_style_id":
			return KIND_EFFECT
		"grid_style_id":
			return KIND_GRID
	return KIND_PAINT


## The layer key that holds a style of `kind` (fills for paint styles).
static func key_for_kind(kind: String) -> String:
	match kind:
		KIND_TEXT:
			return "text_style_id"
		KIND_EFFECT:
			return "effect_style_id"
		KIND_GRID:
			return "grid_style_id"
	return "fill_style_id"


## True when a layer of `type` can use styles held in `style_key`: text
## styles are for text layers and grid styles for frames.
static func key_applies(style_key: String, type: String) -> bool:
	match style_key:
		"text_style_id":
			return type == DesignNode.TYPE_TEXT
		"grid_style_id":
			return type == DesignNode.TYPE_FRAME
	return true


## The last part of a "Group/Name" name.
static func leaf_name(full: String) -> String:
	var parts := full.split("/")
	return parts[parts.size() - 1].strip_edges()


## The group part of a "Group/Name" name ("" when it has none).
static func group_name(full: String) -> String:
	var i := full.rfind("/")
	return full.substr(0, i).strip_edges() if i >= 0 else ""


# --- Styles -----------------------------------------------------------------

func get_style(id: String) -> Dictionary:
	for s in styles:
		if s["id"] == id:
			return s
	return {}


func has_style(id: String) -> bool:
	return id != "" and not get_style(id).is_empty()


## Styles of one kind, in library order.
func styles_of(kind: String) -> Array:
	return styles.filter(func(s): return s["kind"] == kind)


static func make_style(kind: String, style_name: String, value: Variant) -> Dictionary:
	return {
		"id": DesignNode.generate_id(),
		"kind": kind,
		"name": style_name,
		"description": "",
		"value": normalize_style_value(kind, value),
	}


## The value a style of `kind` takes from a layer's data (to_dict()).
## `style_key` picks fills or strokes for paint styles.
static func style_value_from(data: Dictionary, kind: String, style_key := "fill_style_id") -> Variant:
	match kind:
		KIND_PAINT:
			var stack: Array = data.get("strokes" if style_key == "stroke_style_id" else "fills", [])
			return stack.duplicate(true)
		KIND_EFFECT:
			return DesignEffect.copy_list(data.get("effects", []))
		KIND_GRID:
			return LayoutGrid.copy_list(data.get("layout_grids", []))
	var out := {}
	for k in TEXT_KEYS:
		if data.has(k):
			out[k] = data[k]
	return normalize_style_value(KIND_TEXT, out)


## Props that apply style `style` to a layer whose data is `data`, for the
## layer key `style_key`. Text styles take over the layer's base style and
## clear the same keys from its styled ranges; with `keep_ranges` (bringing
## a layer up to date with its styles), ranges that use a text style of
## their own, or none, keep their values.
static func style_props(style: Dictionary, style_key: String, data: Dictionary, keep_ranges := false) -> Dictionary:
	match str(style["kind"]):
		KIND_PAINT:
			return {("strokes" if style_key == "stroke_style_id" else "fills"): style["value"].duplicate(true)}
		KIND_EFFECT:
			return {"effects": DesignEffect.copy_list(style["value"])}
		KIND_GRID:
			return {"layout_grids": LayoutGrid.copy_list(style["value"])}
	var props: Dictionary = style["value"].duplicate(true)
	if data.has("styles") and not (data["styles"] as Array).is_empty():
		var n := str(data.get("text", "")).length()
		if keep_ranges:
			props["styles"] = TextStyles.without_keys_unstyled(data["styles"], n, TEXT_KEYS)
		else:
			props["styles"] = TextStyles.without_keys(data["styles"], n, TEXT_KEYS + ["text_style_id"])
	return props


## Character overrides that put a range of text in text style `style`.
static func range_style_props(style: Dictionary) -> Dictionary:
	var props := {"text_style_id": str(style["id"])}
	var value: Dictionary = style["value"]
	for k in TextStyles.STYLE_RANGE_KEYS:
		if value.has(k):
			props[k] = value[k]
	return props


## `runs` with every range that uses a text style of its own given that
## style's current values. Ranges whose style is gone keep their values.
func sync_text_runs(runs: Array, length: int, base: Dictionary) -> Array:
	if runs.is_empty() or not runs.any(func(r): return str(r.get("text_style_id", "")) != ""):
		return runs
	var chars := TextStyles.expand(runs, length)
	var cache := {}
	for i in chars.size():
		var ov: Dictionary = chars[i]
		var sid := str(ov.get("text_style_id", ""))
		if sid == "":
			continue
		if not cache.has(ov):
			var style := get_style(sid)
			cache[ov] = TextStyles.merge_overrides(ov, range_style_props(style), base) if not style.is_empty() and style["kind"] == KIND_TEXT else ov
		chars[i] = cache[ov]
	return TextStyles.compress(chars)


## Paints with their colours but without variable bindings.
static func strip_paint_variables(stack: Array) -> Array:
	var out := []
	for p in stack:
		var q: Dictionary = p.duplicate(true)
		q.erase("variable")
		out.append(q)
	return out


# --- Variables --------------------------------------------------------------

func get_collection(id: String) -> Dictionary:
	for c in collections:
		if c["id"] == id:
			return c
	return {}


func get_variable(id: String) -> Dictionary:
	for v in variables:
		if v["id"] == id:
			return v
	return {}


func has_variable(id: String) -> bool:
	return id != "" and not get_variable(id).is_empty()


func variables_in(collection_id: String) -> Array:
	return variables.filter(func(v): return v["collection"] == collection_id)


func variables_of_type(type: String) -> Array:
	return variables.filter(func(v): return v["type"] == type)


func default_mode(collection_id: String) -> String:
	var c := get_collection(collection_id)
	return str(c["modes"][0]["id"]) if not c.is_empty() else ""


func has_mode(collection_id: String, mode_id: String) -> bool:
	var c := get_collection(collection_id)
	return not c.is_empty() and c["modes"].any(func(m): return m["id"] == mode_id)


func mode_name(collection_id: String, mode_id: String) -> String:
	var c := get_collection(collection_id)
	if c.is_empty():
		return ""
	for m in c["modes"]:
		if m["id"] == mode_id:
			return str(m["name"])
	return ""


## Collections that have more than one mode (the ones a layer can switch).
func collections_with_modes() -> Array:
	return collections.filter(func(c): return c["modes"].size() > 1)


## The value of `variable_id`, following aliases. `mode_for` maps a
## collection id to the mode id to read (return "" for the default mode).
## Returns null when the variable (or an alias in the chain) is missing or
## the chain loops.
func resolve(variable_id: String, mode_for: Callable) -> Variant:
	var id := variable_id
	for _step in MAX_ALIAS_DEPTH:
		var v := get_variable(id)
		if v.is_empty():
			return null
		var mode := str(mode_for.call(v["collection"]))
		if mode == "" or not has_mode(v["collection"], mode):
			mode = default_mode(v["collection"])
		var values: Dictionary = v["values"]
		var value: Variant = values.get(mode, values.get(default_mode(v["collection"]), default_value(v["type"])))
		if value is Dictionary and value.has("alias"):
			id = str(value["alias"])
			continue
		return value
	return null


## The raw value of a variable in one mode (an alias stays an alias).
func raw_value(variable_id: String, mode_id: String) -> Variant:
	var v := get_variable(variable_id)
	if v.is_empty():
		return null
	var values: Dictionary = v["values"]
	return values.get(mode_id, values.get(default_mode(v["collection"]), default_value(v["type"])))


## True when making `variable_id` an alias of `target_id` would loop.
func alias_loops(variable_id: String, target_id: String) -> bool:
	var pending := [target_id]
	var seen := {}
	while not pending.is_empty():
		var id: String = pending.pop_back()
		if id == variable_id:
			return true
		if seen.has(id):
			continue
		seen[id] = true
		var v := get_variable(id)
		if v.is_empty():
			continue
		for value in v["values"].values():
			if value is Dictionary and value.has("alias"):
				pending.append(str(value["alias"]))
	return false


## A colour variable's value as a Color.
static func to_color(value: Variant) -> Color:
	return DesignNode.parse_color(value, Color.BLACK)


## A resolved variable value written as the layer property `key` expects.
static func prop_value(key: String, value: Variant) -> Variant:
	match key:
		"opacity":
			return clampf(float(value) / 100.0, 0.0, 1.0)
		"text", "font_family":
			return str(value)
		"visible":
			return bool(value)
	return float(value)


## The variable value that a layer property's current value stands for (the
## reverse of prop_value(), used when creating a variable from a field).
static func value_from_prop(key: String, value: Variant) -> Variant:
	if key == "opacity":
		return float(value) * 100.0
	return value


## Variable type that a layer key takes ("" when it cannot be bound).
static func type_for_key(key: String) -> String:
	return BINDABLE.get(key, "")


## True for layer data that refers to styles or variables at all.
static func data_has_links(data: Dictionary) -> bool:
	for k in STYLE_KEYS:
		if str(data.get(k, "")) != "":
			return true
	var bound: Variant = data.get("bound_variables", {})
	if bound is Dictionary and not bound.is_empty():
		return true
	for key in ["fills", "strokes"]:
		for p in data.get(key, []):
			if p is Dictionary and str(p.get("variable", "")) != "":
				return true
	var runs: Variant = data.get("styles", [])
	if runs is Array:
		for r in runs:
			if r is Dictionary and str(r.get("text_style_id", "")) != "":
				return true
	return false


## The styles and variables layer data refers to, as one comparable value.
static func link_signature(data: Dictionary) -> Array:
	var out := []
	for k in STYLE_KEYS:
		out.append(str(data.get(k, "")))
	out.append(data.get("bound_variables", {}))
	for key in ["fills", "strokes"]:
		for p in data.get(key, []):
			out.append(str(p.get("variable", "")) if p is Dictionary else "")
		out.append("|")
	return out


## A copy of layer data in which values that come from variables are
## replaced by the variable ids, so two layers bound to the same variables
## compare equal whatever mode they resolve in.
static func unresolved(data: Dictionary) -> Dictionary:
	var bound: Variant = data.get("bound_variables", {})
	var has_paint_vars := false
	for key in ["fills", "strokes"]:
		for p in data.get(key, []):
			if p is Dictionary and str(p.get("variable", "")) != "":
				has_paint_vars = true
	if not has_paint_vars and (not (bound is Dictionary) or bound.is_empty()):
		return data
	var out := data.duplicate()
	if bound is Dictionary:
		for k in bound:
			if out.has(k):
				out[k] = "@" + str(bound[k])
	for key in ["fills", "strokes"]:
		if not out.has(key):
			continue
		var stack := []
		for p in out[key]:
			if p is Dictionary and str(p.get("variable", "")) != "":
				var q: Dictionary = p.duplicate()
				q["color"] = "@" + str(p["variable"])
				q["opacity"] = 1.0
				stack.append(q)
			else:
				stack.append(p)
		out[key] = stack
	return out
