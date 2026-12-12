class_name LayoutGrid
extends RefCounted
## Layout grids on frames (called layout guides in the design panel): a
## uniform square grid, or columns or rows. A frame keeps any number of them
## in `DesignNode.layout_grids`, top row of the panel first.
##
## A grid is a plain Dictionary so it serializes, snapshots and undoes like
## every other layer property. Keys:
##   pattern  GRID, COLUMNS or ROWS
##   visible  shown on the canvas (and snapped to)
##   color    "#rrggbbaa"
##   size     GRID: the side of each square
##   count    COLUMNS / ROWS: how many; 0 is Auto (as many as fit, fixed
##            alignments only)
##   align    STRETCH (the bands share the frame), MIN (left / top),
##            CENTER or MAX (right / bottom)
##   section  width of a column or height of a row (fixed alignments)
##   gutter   space between bands
##   margin   STRETCH: space between the bands and the frame's sides
##   offset   MIN / MAX: space between the bands and that side

const GRID := "grid"
const COLUMNS := "columns"
const ROWS := "rows"
const PATTERNS := [GRID, COLUMNS, ROWS]
const STRETCH := "stretch"
const MIN := "min"
const CENTER := "center"
const MAX := "max"
const ALIGNS := [STRETCH, MIN, CENTER, MAX]

const DEFAULT_COLOR := Color(1, 0, 0, 0.1)
const DEFAULT_SIZE := 10.0
const DEFAULT_COUNT := 5
const DEFAULT_GUTTER := 20.0
const DEFAULT_SECTION := 60.0
const MAX_COUNT := 1000
const MAX_VALUE := 100000.0
## Uniform grids with more lines than this across a frame are not snapped to.
const MAX_SNAP_LINES := 4000


static func label(pattern: String) -> String:
	match pattern:
		COLUMNS:
			return "Columns"
		ROWS:
			return "Rows"
	return "Grid"


## The name of an alignment for columns (horizontal) or rows.
static func align_label(align: String, horizontal: bool) -> String:
	match align:
		MIN:
			return "Left" if horizontal else "Top"
		CENTER:
			return "Center"
		MAX:
			return "Right" if horizontal else "Bottom"
	return "Stretch"


## The text of a grid's row in the panel, such as "5 columns (20px)".
static func summary(grid: Dictionary) -> String:
	var p := str(grid.get("pattern", GRID))
	if p == GRID:
		return "Grid %spx" % NumberField.format_number(float(grid.get("size", DEFAULT_SIZE)))
	var count := int(grid.get("count", DEFAULT_COUNT))
	var noun := label(p).to_lower()
	if count == 0:
		return "Auto %s" % noun
	if count == 1:
		noun = noun.trim_suffix("s")
	return "%d %s" % [count, noun]


static func create(pattern := GRID) -> Dictionary:
	return {
		"pattern": pattern if PATTERNS.has(pattern) else GRID,
		"visible": true,
		"color": DEFAULT_COLOR.to_html(true),
		"size": DEFAULT_SIZE,
		"count": DEFAULT_COUNT,
		"align": STRETCH,
		"section": DEFAULT_SECTION,
		"gutter": DEFAULT_GUTTER,
		"margin": 0.0,
		"offset": 0.0,
	}


## A clean copy of `raw` with every key present and in range, or an empty
## Dictionary if `raw` is not a layout grid.
static func normalize(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var pattern := str(raw.get("pattern", ""))
	if not PATTERNS.has(pattern):
		return {}
	var out := create(pattern)
	out["visible"] = bool(raw.get("visible", true))
	out["color"] = DesignNode.parse_color(raw.get("color", ""), DEFAULT_COLOR).to_html(true)
	out["size"] = clampf(_num(raw, "size", DEFAULT_SIZE), 1.0, MAX_VALUE)
	out["count"] = clampi(int(_num(raw, "count", DEFAULT_COUNT)), 0, MAX_COUNT)
	var align := str(raw.get("align", STRETCH))
	out["align"] = align if ALIGNS.has(align) else STRETCH
	out["section"] = clampf(_num(raw, "section", DEFAULT_SECTION), 1.0, MAX_VALUE)
	out["gutter"] = clampf(_num(raw, "gutter", DEFAULT_GUTTER), 0.0, MAX_VALUE)
	out["margin"] = clampf(_num(raw, "margin", 0.0), 0.0, MAX_VALUE)
	out["offset"] = clampf(_num(raw, "offset", 0.0), 0.0, MAX_VALUE)
	# Stretched bands need a count to share the space between.
	if out["align"] == STRETCH and out["count"] == 0:
		out["count"] = DEFAULT_COUNT
	return out


static func _num(raw: Dictionary, key: String, fallback: float) -> float:
	var v: Variant = raw.get(key, fallback)
	if v is float or v is int:
		return float(v) if is_finite(float(v)) else fallback
	if v is String and v.is_valid_float():
		return v.to_float()
	return fallback


static func normalize_list(raw: Variant) -> Array:
	var out := []
	if raw is Array:
		for item in raw:
			var g := normalize(item)
			if not g.is_empty():
				out.append(g)
	return out


static func copy_list(list: Array) -> Array:
	return list.duplicate(true)


static func color_of(grid: Dictionary) -> Color:
	return DesignNode.parse_color(grid.get("color", ""), DEFAULT_COLOR)


## Switches a grid to another pattern. Columns and rows keep their settings
## between each other; switching to or from the uniform grid starts fresh,
## keeping only the colour and visibility.
static func change_pattern(grid: Dictionary, pattern: String) -> Dictionary:
	var old := str(grid.get("pattern", GRID))
	if old == pattern:
		return normalize(grid)
	var out: Dictionary
	if old != GRID and pattern != GRID:
		out = grid.duplicate()
		out["pattern"] = pattern
	else:
		out = create(pattern)
		out["visible"] = grid.get("visible", true)
		out["color"] = grid.get("color", out["color"])
	return normalize(out)


## Switches columns or rows between stretched and fixed alignments. Going
## from stretch to fixed keeps the width each band had in a frame of
## `extent`, as design tools do, so the bands do not jump.
static func change_align(grid: Dictionary, align: String, extent: float) -> Dictionary:
	var out := grid.duplicate()
	if str(grid.get("align", STRETCH)) == STRETCH and align != STRETCH:
		var bands := spans(grid, extent)
		if not bands.is_empty():
			out["section"] = maxf(1.0, roundf(bands[0].y - bands[0].x))
		out["offset"] = grid.get("margin", 0.0)
	elif align == STRETCH and str(grid.get("align", STRETCH)) != STRETCH:
		out["margin"] = grid.get("offset", 0.0) if str(grid.get("align")) != CENTER else 0.0
		if int(out.get("count", DEFAULT_COUNT)) == 0:
			out["count"] = DEFAULT_COUNT
	out["align"] = align
	return normalize(out)


## Columns (or rows) across a frame `extent` wide (or tall), as [start, end]
## pairs from the frame's left (or top) edge. Empty for uniform grids.
static func spans(grid: Dictionary, extent: float) -> Array:
	var out := []
	var pattern := str(grid.get("pattern", GRID))
	if pattern == GRID or extent <= 0.0:
		return out
	var count := int(grid.get("count", DEFAULT_COUNT))
	var gutter := float(grid.get("gutter", DEFAULT_GUTTER))
	var align := str(grid.get("align", STRETCH))
	if align == STRETCH:
		if count <= 0:
			return out
		var margin := float(grid.get("margin", 0.0))
		var w := (extent - margin * 2.0 - gutter * (count - 1)) / count
		if w <= 0.0:
			return out
		for i in count:
			var a := margin + i * (w + gutter)
			out.append(Vector2(a, a + w))
		return out
	var section := float(grid.get("section", DEFAULT_SECTION))
	var offset := 0.0 if align == CENTER else float(grid.get("offset", 0.0))
	if count <= 0:
		# Auto: as many as fit in the room left after the offset.
		count = int(floorf((extent - offset + gutter) / (section + gutter)))
		count = clampi(count, 0, MAX_COUNT)
	var total := section * count + gutter * maxi(count - 1, 0)
	var start := offset
	if align == CENTER:
		start = (extent - total) * 0.5
	elif align == MAX:
		start = extent - offset - total
	for i in count:
		var a := start + i * (section + gutter)
		out.append(Vector2(a, a + section))
	return out


## The axis a grid's bands run across: 0 for columns (they split x), 1 for
## rows, -1 for the uniform grid.
static func axis_of(grid: Dictionary) -> int:
	match str(grid.get("pattern", GRID)):
		COLUMNS:
			return 0
		ROWS:
			return 1
	return -1


## Lines of a uniform grid in a frame of `frame_size`, as offsets from the
## frame's top-left corner: [xs, ys], not counting the frame's own edges.
static func grid_lines(grid: Dictionary, frame_size: Vector2) -> Array:
	var out := [[], []]
	if str(grid.get("pattern", GRID)) != GRID:
		return out
	var step := float(grid.get("size", DEFAULT_SIZE))
	for axis in 2:
		var n := int(floorf(frame_size[axis] / step))
		if n > MAX_SNAP_LINES:
			continue
		for i in range(1, n + 1):
			var v := i * step
			if v < frame_size[axis] - 0.0001:
				out[axis].append(v)
	return out


## Values (offsets from the frame's top-left corner) that layers inside a
## frame of `frame_size` snap to, for the visible grids in `grids`: [xs, ys].
## Uniform grids give their lines, columns and rows both edges of each band.
static func snap_lines(grids: Array, frame_size: Vector2) -> Array:
	var out := [[], []]
	for g in grids:
		if not bool(g.get("visible", true)):
			continue
		var axis := axis_of(g)
		if axis == -1:
			var lines := grid_lines(g, frame_size)
			out[0].append_array(lines[0])
			out[1].append_array(lines[1])
			continue
		for s in spans(g, frame_size[axis]):
			out[axis].append(s.x)
			out[axis].append(s.y)
	return out
