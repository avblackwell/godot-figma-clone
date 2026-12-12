class_name LayerScaling
extends RefCounted
## Proportional scaling, as done by the Scale tool (K) and the Scale section
## of the design panel. Unlike resizing, scaling makes everything about a
## layer bigger or smaller together: its box and children, and also stroke
## weights, corner radii, effect offsets, blurs and spreads, font sizes and
## pixel line heights, paragraph spacing and indents, auto layout gaps and
## padding, and the scale of tiled images. A scaled layer looks the same,
## just at another size.
##
## Works on snapshots from AppState.snapshot_subtrees(), so the same code
## serves live canvas drags (from the snapshot taken at the press) and
## one-shot edits from the design panel.

## Anchor points of the 3 × 3 picker, in reading order.
const ANCHORS := ["top_left", "top", "top_right", "left", "center", "right", "bottom_left", "bottom", "bottom_right"]
const DEFAULT_ANCHOR := "top_left"
## The smallest factor a scale can use, so layers never collapse to nothing.
const MIN_FACTOR := 0.001
## Text sizes are kept at or above this, as the Typography section does.
const MIN_FONT_SIZE := 1.0

## Layer keys measured in pixels that scale with the layer.
const LENGTH_KEYS := ["corner_radius", "stroke_width", "layout_gap", "layout_counter_gap",
	"padding_left", "padding_top", "padding_right", "padding_bottom", "paragraph_spacing", "paragraph_indent"]


## The point of `bounds` that anchor `anchor` names (see ANCHORS).
static func anchor_point(bounds: Rect2, anchor: String) -> Vector2:
	var i := maxi(ANCHORS.find(anchor), 0)
	return bounds.position + bounds.size * Vector2(float(i % 3) * 0.5, float(i / 3) * 0.5)


## Every layer in `before` (a snapshot from AppState.snapshot_subtrees())
## scaled by `factor` about `anchor` (document coordinates).
static func scale_snapshot(before: Dictionary, factor: float, anchor: Vector2) -> Dictionary:
	var out := {}
	for id in before:
		out[id] = scale_data(before[id], factor, anchor)
	return out


## One layer's snapshot data scaled by `factor` about `anchor`. Scaling is a
## similarity, so every point of the layer, including its own top-left
## corner whether or not it is rotated, moves the same way.
static func scale_data(data: Dictionary, factor: float, anchor: Vector2) -> Dictionary:
	var k := maxf(factor, MIN_FACTOR)
	var d: Dictionary = data.duplicate(true)
	var pos := anchor + (Vector2(float(d.get("x", 0.0)), float(d.get("y", 0.0))) - anchor) * k
	d["x"] = pos.x
	d["y"] = pos.y
	d["width"] = float(d.get("width", 0.0)) * k
	d["height"] = float(d.get("height", 0.0)) * k
	for key in LENGTH_KEYS:
		if d.has(key):
			d[key] = float(d[key]) * k
	for key in ["min_width", "max_width", "min_height", "max_height"]:
		if d.has(key) and float(d[key]) >= 0.0:
			d[key] = float(d[key]) * k
	if d.has("points"):
		var scaled := []
		for v in d["points"]:
			var row := []
			for c in v:
				row.append(float(c) * k)
			scaled.append(row)
		d["points"] = scaled
	if d.has("effects"):
		d["effects"] = scale_effects(d["effects"], k)
	for key in ["fills", "strokes"]:
		if d.has(key):
			d[key] = _scale_paints(d[key], k)
	if str(d.get("type", "")) == DesignNode.TYPE_TEXT:
		_scale_text(d, k)
	return d


## Effects with their offsets, blurs and spreads scaled.
static func scale_effects(effects: Array, k: float) -> Array:
	var out := []
	for e in effects:
		var c: Dictionary = e.duplicate()
		for key in ["x", "y", "spread"]:
			if c.has(key):
				c[key] = float(c[key]) * k
		if c.has("blur"):
			c["blur"] = minf(float(c["blur"]) * k, DesignEffect.MAX_BLUR)
		out.append(c)
	return out


## Tiled images keep the same number of tiles across the layer.
static func _scale_paints(stack: Array, k: float) -> Array:
	var out := []
	for p in stack:
		if p is Dictionary and p.get("type") == Paint.IMAGE and p.get("mode") == ImagePaint.MODE_TILE:
			var c: Dictionary = p.duplicate(true)
			c["scale"] = maxf(ImagePaint.MIN_TILE_SCALE, float(c.get("scale", 1.0)) * k)
			out.append(c)
		else:
			out.append(p)
	return out


static func _scale_text(d: Dictionary, k: float) -> void:
	var base_unit := str(d.get("line_height_unit", DesignNode.LINE_HEIGHT_AUTO))
	if d.has("font_size"):
		d["font_size"] = maxf(float(d["font_size"]) * k, MIN_FONT_SIZE)
	if base_unit == DesignNode.LINE_HEIGHT_PX and d.has("line_height"):
		d["line_height"] = float(d["line_height"]) * k
	if d.get("styles") is Array:
		var runs := []
		for run in d["styles"]:
			var r: Dictionary = run.duplicate()
			if r.has("font_size"):
				r["font_size"] = maxf(float(r["font_size"]) * k, MIN_FONT_SIZE)
			if r.has("line_height") and str(r.get("line_height_unit", base_unit)) == DesignNode.LINE_HEIGHT_PX:
				r["line_height"] = float(r["line_height"]) * k
			runs.append(r)
		d["styles"] = runs


## The uniform factor and fixed point that take box `from` to box `to`
## (both the same shape): {"factor": float, "anchor": Vector2}. With a
## factor of 1 the anchor is the box's centre.
static func between(from: Rect2, to: Rect2) -> Dictionary:
	var k := 1.0
	if from.size.x > 0.0:
		k = to.size.x / from.size.x
	elif from.size.y > 0.0:
		k = to.size.y / from.size.y
	if absf(1.0 - k) < 1e-9:
		return {"factor": 1.0, "anchor": from.get_center()}
	return {"factor": k, "anchor": (to.position - from.position * k) / (1.0 - k)}
