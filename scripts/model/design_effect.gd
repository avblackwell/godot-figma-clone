class_name DesignEffect
extends RefCounted
## Layer effects: drop shadow, inner shadow, layer blur and background blur.
##
## An effect is a plain Dictionary so it serializes, snapshots and undoes like
## every other layer property. A layer keeps its effects in `DesignNode.effects`
## in panel order: the first entry is the top row of the Effects section.
## Several effects of the same kind are drawn bottom row first, so the top
## row ends up on top.
##
## Keys: type, visible, and for shadows color ("#rrggbbaa"), x, y, blur, spread
## and show_behind (drop shadows only: also draw the shadow where the layer is
## see-through). Blurs only use blur. Blur values follow the usual design-tool
## convention: the Gaussian's standard deviation is half the blur value.

const DROP_SHADOW := "drop_shadow"
const INNER_SHADOW := "inner_shadow"
const LAYER_BLUR := "layer_blur"
const BACKGROUND_BLUR := "background_blur"
const TYPES := [DROP_SHADOW, INNER_SHADOW, LAYER_BLUR, BACKGROUND_BLUR]

const DEFAULT_SHADOW_COLOR := Color(0, 0, 0, 0.25)
const MAX_BLUR := 1000.0
const MAX_SPREAD := 1000.0
const MAX_OFFSET := 100000.0


static func label(effect_type: String) -> String:
	match effect_type:
		DROP_SHADOW:
			return "Drop shadow"
		INNER_SHADOW:
			return "Inner shadow"
		LAYER_BLUR:
			return "Layer blur"
		BACKGROUND_BLUR:
			return "Background blur"
	return "Effect"


static func is_shadow(effect_type: String) -> bool:
	return effect_type == DROP_SHADOW or effect_type == INNER_SHADOW


static func create(effect_type := DROP_SHADOW) -> Dictionary:
	if is_shadow(effect_type):
		return {
			"type": effect_type,
			"visible": true,
			"color": DEFAULT_SHADOW_COLOR.to_html(true),
			"x": 0.0,
			"y": 4.0,
			"blur": 4.0,
			"spread": 0.0,
			"show_behind": false,
		}
	return {"type": effect_type, "visible": true, "blur": 4.0}


## Switches an effect to another kind, keeping the values both kinds share.
static func change_type(effect: Dictionary, effect_type: String) -> Dictionary:
	var out := create(effect_type)
	out["visible"] = effect.get("visible", true)
	out["blur"] = effect.get("blur", out["blur"])
	if is_shadow(effect_type) and is_shadow(str(effect.get("type", ""))):
		for key in ["color", "x", "y", "spread"]:
			out[key] = effect[key]
	return normalize(out)


## A clean copy of `raw` with every key present and in range, or an empty
## Dictionary if `raw` is not an effect this version knows.
static func normalize(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var effect_type := str(raw.get("type", ""))
	if not TYPES.has(effect_type):
		return {}
	var out := create(effect_type)
	out["visible"] = bool(raw.get("visible", true))
	out["blur"] = clampf(_num(raw.get("blur"), out["blur"]), 0.0, MAX_BLUR)
	if is_shadow(effect_type):
		out["color"] = DesignNode.parse_color(raw.get("color", ""), DEFAULT_SHADOW_COLOR).to_html(true)
		out["x"] = clampf(_num(raw.get("x"), out["x"]), -MAX_OFFSET, MAX_OFFSET)
		out["y"] = clampf(_num(raw.get("y"), out["y"]), -MAX_OFFSET, MAX_OFFSET)
		out["spread"] = clampf(_num(raw.get("spread"), 0.0), -MAX_SPREAD, MAX_SPREAD)
		out["show_behind"] = effect_type == DROP_SHADOW and bool(raw.get("show_behind", false))
	return out


static func normalize_list(raw: Variant) -> Array:
	var out := []
	if raw is Array:
		for item in raw:
			var e := normalize(item)
			if not e.is_empty():
				out.append(e)
	return out


static func copy_list(effects: Array) -> Array:
	var out := []
	for e in effects:
		out.append(e.duplicate(true))
	return out


static func color_of(effect: Dictionary) -> Color:
	return DesignNode.parse_color(effect.get("color", ""), DEFAULT_SHADOW_COLOR)


static func offset_of(effect: Dictionary) -> Vector2:
	return Vector2(float(effect.get("x", 0.0)), float(effect.get("y", 0.0)))


## Effects that change the picture: visible, and not a no-op such as a blur of 0.
static func active(effects: Array) -> Array:
	return effects.filter(func(e):
		if not e.get("visible", true):
			return false
		var t := str(e["type"])
		if t == LAYER_BLUR or t == BACKGROUND_BLUR:
			return float(e["blur"]) > 0.0
		return color_of(e).a > 0.0)


## How far the effects reach past the layer's own bounds, as a Rect2 in the
## layer's coordinates relative to `bounds`: the area the effects can touch.
## `turn` maps shadow offsets to the page (the layer's rotation and flips).
static func visual_bounds(effects: Array, bounds: Rect2, turn := Transform2D.IDENTITY) -> Rect2:
	var out := bounds
	for e in active(effects):
		var reach := float(e["blur"]) * 1.5 # three standard deviations
		match str(e["type"]):
			DROP_SHADOW:
				var spread := float(e["spread"])
				var r := bounds.grow(spread + reach)
				r.position += turn.basis_xform(offset_of(e))
				if r.size.x > 0.0 and r.size.y > 0.0:
					out = out.merge(r)
			LAYER_BLUR:
				out = out.merge(bounds.grow(reach))
	return out


static func _num(v: Variant, fallback: float) -> float:
	if v is float or v is int:
		return float(v)
	if v is String and v.is_valid_float():
		return v.to_float()
	return fallback
