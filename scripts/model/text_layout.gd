class_name TextLayout
extends RefCounted
## Lines and caret positions for a text layer, in the layer's own
## coordinates (origin at the layer's top-left corner).
##
## Each line keeps the range of characters it shows and the x position of
## every caret stop on it, so drawing, hit testing, caret placement and
## selection all read from the same numbers. Lines wrap at spaces (or inside
## a word that is wider than the box) unless the layer is auto width, where
## only line breaks start a new line.
##
## Characters can have their own style (see TextStyles). Every distinct
## style used is resolved once into `styles`; `char_style[i]` is the style of
## character i. A line is as tall as its tallest style, and its baseline sits
## low enough for the largest ascent. Lists indent their paragraphs and get
## a marker (bullet or number) on their first line. Nested list items
## (list levels) indent one step further per level, with their own bullets
## and their own count (1., a., i.).

## Each line: {start, end, text, x, top, height, baseline, width, carets,
## justify, spans, decorations, marker}.
## `end` excludes the line break; `carets[k]` is the x of the caret before
## character start + k, measured from the line's own left edge (`x`).
## `spans` are [from, to, style] runs of one style within `text`;
## `decorations` are [Rect2, style] underlines and strike lines in node
## coordinates; `marker` is {} or {text, x, style} for a list item.
var lines: Array = []
## Size of the text itself.
var content_size := Vector2.ZERO
## Vertical offset of the first line inside the box (vertical alignment).
var offset_y := 0.0
## Metrics of the layer's base style.
var line_height := 0.0
var ascent := 0.0
var descent := 0.0
var font: Font
## Draw at FontLibrary.REF_SIZE scaled by this factor.
var scale := 1.0
var letter_spacing := 0.0
var text := ""
## `text` with letter case applied (same length).
var display := ""
## Resolved styles: {font, scale, size, ascent, descent, line_height,
## letter_spacing, color, own_fill, decoration, list, level, case}.
var styles: Array = []
var char_style := PackedInt32Array()
var base_style := 0

var _node: DesignNode


static func build(node: DesignNode) -> TextLayout:
	var layout := TextLayout.new()
	layout._build(node)
	return layout


func _build(node: DesignNode) -> void:
	_node = node
	text = node.text
	_resolve_styles(node)
	var base: Dictionary = styles[base_style]
	font = base["font"]
	scale = base["scale"]
	ascent = base["ascent"]
	descent = base["descent"]
	letter_spacing = base["letter_spacing"]
	line_height = base["line_height"]
	var cases := PackedStringArray()
	for i in text.length():
		cases.append(styles[char_style[i]]["case"])
	display = TextStyles.apply_case(text, cases)

	var wrap := node.text_resize != DesignNode.RESIZE_AUTO_WIDTH
	var box_w_fixed := node.size.x
	var justify := node.text_align == DesignNode.ALIGN_JUSTIFY
	var start := 0
	## Item counts of numbered lists, per level.
	var counts := []
	counts.resize(TextStyles.MAX_LIST_LEVEL + 1)
	counts.fill(0)
	var paragraphs := text.split("\n")
	var y := 0.0
	for pi in paragraphs.size():
		var n := paragraphs[pi].length()
		var pstyle := _paragraph_style(start)
		var list: String = styles[pstyle]["list"]
		var level: int = styles[pstyle]["level"] if list != TextStyles.LIST_NONE else 0
		var marker := ""
		# A deeper item starts its own count; a shallower one ends the
		# counts below it, and text outside a list ends them all.
		for l in range(level + 1, counts.size()):
			counts[l] = 0
		if list == TextStyles.LIST_NUMBER:
			counts[level] += 1
			marker = TextStyles.list_marker(list, level, counts[level])
		elif list == TextStyles.LIST_BULLET:
			counts[level] = 0
			marker = TextStyles.list_marker(list, level, 0)
		else:
			counts.fill(0)
		var indent := 0.0
		var first_indent := 0.0
		if marker != "":
			var em: float = styles[pstyle]["size"]
			indent = maxf(em * 1.5, ceilf(_measure_with(pstyle, marker) + em * 0.5)) + level_step(pstyle) * level
		else:
			first_indent = node.paragraph_indent
		var first_line := lines.size()
		_add_paragraph(start, n, wrap, box_w_fixed - indent, first_indent, justify)
		for li in range(first_line, lines.size()):
			var line: Dictionary = lines[li]
			line["indent"] = indent + (first_indent if li == first_line else 0.0)
			if li == first_line and marker != "":
				line["marker"] = {"text": marker, "style": pstyle, "indent": indent - level_step(pstyle) * level}
			_measure_line(line, pstyle)
			line["top"] = y
			y += float(line["height"])
		if pi < paragraphs.size() - 1:
			y += node.paragraph_spacing
		start += n + 1

	var widest := 0.0
	for line in lines:
		widest = maxf(widest, float(line["width"]) + float(line["indent"]))
	content_size = Vector2(widest, y)

	var box_w := widest if not wrap else node.size.x
	var box_h := content_size.y if node.text_resize != DesignNode.RESIZE_FIXED else node.size.y
	match node.text_align_vertical:
		DesignNode.ALIGN_CENTER:
			offset_y = (box_h - content_size.y) * 0.5
		DesignNode.ALIGN_BOTTOM:
			offset_y = box_h - content_size.y
		_:
			offset_y = 0.0
	for line in lines:
		line["top"] = float(line["top"]) + offset_y
		line["baseline"] = float(line["top"]) + float(line["above"])
		var indent: float = line["indent"]
		var room := box_w - indent
		match node.text_align:
			DesignNode.ALIGN_CENTER:
				line["x"] = indent + (room - float(line["width"])) * 0.5
			DesignNode.ALIGN_RIGHT:
				line["x"] = indent + room - float(line["width"])
			_:
				line["x"] = indent
	if wrap and justify:
		apply_justify(box_w)
	for line in lines:
		_finish_line(line)


## Resolves every distinct style in the text.
func _resolve_styles(node: DesignNode) -> void:
	var keys := {}
	base_style = _add_style(node, {}, keys)
	char_style.resize(text.length())
	if node.style_runs.is_empty():
		char_style.fill(base_style)
		return
	var i := 0
	for run in node.style_runs:
		var ov: Dictionary = run.duplicate()
		ov.erase("n")
		var s := _add_style(node, ov, keys)
		for k in int(run["n"]):
			if i < text.length():
				char_style[i] = s
				i += 1
	while i < text.length():
		char_style[i] = char_style[i - 1] if i > 0 else base_style
		i += 1


func _add_style(node: DesignNode, ov: Dictionary, keys: Dictionary) -> int:
	var key := str(ov)
	if keys.has(key):
		return keys[key]
	var family := str(ov.get("font_family", node.font_family))
	var weight := int(ov.get("font_weight", node.font_weight))
	var italic := bool(ov.get("font_italic", node.font_italic))
	var fs := maxf(float(ov.get("font_size", node.font_size)), 0.01)
	var f := FontLibrary.get_font(family, weight, italic)
	var k := fs / FontLibrary.REF_SIZE
	var a := f.get_ascent(FontLibrary.REF_SIZE) * k
	var d := f.get_descent(FontLibrary.REF_SIZE) * k
	var lh := a + d
	var lh_value := float(ov.get("line_height", node.line_height))
	match str(ov.get("line_height_unit", node.line_height_unit)):
		DesignNode.LINE_HEIGHT_PX:
			lh = maxf(lh_value, 0.0)
		DesignNode.LINE_HEIGHT_PERCENT:
			lh = fs * maxf(lh_value, 0.0) / 100.0
	var style := {
		"font": f,
		"scale": k,
		"size": fs,
		"ascent": a,
		"descent": d,
		"line_height": lh,
		"letter_spacing": float(ov.get("letter_spacing", node.letter_spacing)) / 100.0 * fs,
		"color": DesignNode.parse_color(ov.get("fill", null), node.fill) if ov.has("fill") else node.text_display_color(),
		## True when the characters have a colour of their own (otherwise
		## they take the layer's fills).
		"own_fill": ov.has("fill"),
		"decoration": str(ov.get("text_decoration", node.text_decoration)),
		"case": str(ov.get("text_case", node.text_case)),
		"list": str(ov.get("list_type", node.list_type)),
		"level": clampi(int(ov.get("list_level", node.list_level)), 0, TextStyles.MAX_LIST_LEVEL),
		"underline_position": f.get_underline_position(FontLibrary.REF_SIZE) * k,
		"underline_thickness": maxf(f.get_underline_thickness(FontLibrary.REF_SIZE) * k, fs / 16.0),
	}
	styles.append(style)
	keys[key] = styles.size() - 1
	return styles.size() - 1


## How much further each list level is indented.
func level_step(style: int) -> float:
	return float(styles[style]["size"]) * 1.5


## Style of a paragraph starting at `start`: its first character, its line
## break when it is empty, or the line break before an empty last paragraph.
func _paragraph_style(start: int) -> int:
	if start < text.length():
		return char_style[start]
	if start > 0:
		return char_style[start - 1]
	return base_style


## Width of display characters a..b (absolute indices), style by style.
func _width(a: int, b: int) -> float:
	var w := 0.0
	var i := a
	while i < b:
		var s := char_style[i]
		var j := i + 1
		while j < b and char_style[j] == s:
			j += 1
		w += _measure_with(s, display.substr(i, j - i))
		i = j
	return w


func _measure_with(style: int, s: String) -> float:
	if s == "":
		return 0.0
	var st: Dictionary = styles[style]
	var f: Font = st["font"]
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, FontLibrary.REF_SIZE).x * float(st["scale"])
	return w + float(st["letter_spacing"]) * s.length()


## Width of `s` drawn in the layer's base style.
func measure(s: String) -> float:
	return _measure_with(base_style, s)


## Width of the visible characters a..b (trailing spaces left out).
func _visible_width(a: int, b: int) -> float:
	var e := b
	while e > a and display[e - 1] == " ":
		e -= 1
	return _width(a, e)


func _add_paragraph(offset: int, n: int, wrap: bool, width: float, first_indent: float, justify: bool) -> void:
	if n == 0 or not wrap:
		_add_line(offset, offset + n, false)
		return
	var pos := 0
	var limit := width - first_indent
	while pos < n:
		var j := pos
		var last_break := -1
		while j < n:
			if j > pos and _visible_width(offset + pos, offset + j + 1) > limit:
				break
			j += 1
			if display[offset + j - 1] == " ":
				last_break = j
		if j >= n:
			_add_line(offset + pos, offset + n, false)
			break
		var e := last_break if last_break > pos else j
		_add_line(offset + pos, offset + e, justify)
		pos = e
		limit = width


func _add_line(from: int, to: int, justify: bool) -> void:
	var carets := PackedFloat32Array([0.0])
	for k in range(from + 1, to + 1):
		carets.append(_width(from, k))
	var spans := []
	var i := from
	while i < to:
		var s := char_style[i]
		var j := i + 1
		while j < to and char_style[j] == s:
			j += 1
		spans.append([i - from, j - from, s])
		i = j
	lines.append({
		"start": from,
		"end": to,
		"text": display.substr(from, to - from),
		"x": 0.0,
		"top": 0.0,
		"height": 0.0,
		"above": 0.0,
		"baseline": 0.0,
		"width": _visible_width(from, to),
		"carets": carets,
		"justify": justify,
		"spans": spans,
		"indent": 0.0,
		"marker": {},
		"decorations": [],
	})


## Height and baseline of a line from the styles on it (an empty line uses
## its paragraph's style).
func _measure_line(line: Dictionary, paragraph_style: int) -> void:
	var used := {}
	for span in line["spans"]:
		used[span[2]] = true
	if used.is_empty():
		var e: int = line["end"]
		used[char_style[e] if e < text.length() else paragraph_style] = true
	var height := 0.0
	var above := -INF
	var asc := 0.0
	for s in used:
		var st: Dictionary = styles[s]
		var lh: float = st["line_height"]
		var a: float = st["ascent"]
		height = maxf(height, lh)
		above = maxf(above, (lh - (a + float(st["descent"]))) * 0.5 + a)
		asc = maxf(asc, a)
	line["height"] = height
	line["above"] = above
	line["ascent"] = asc


## Underlines, strike lines and the list marker's place, once the line's
## position is known.
func _finish_line(line: Dictionary) -> void:
	var t: String = line["text"]
	var visible_len := t.rstrip(" ").length()
	var carets: PackedFloat32Array = line["carets"]
	var x0: float = line["x"]
	var baseline: float = line["baseline"]
	var decorations := []
	for span in line["spans"]:
		var st: Dictionary = styles[span[2]]
		if st["decoration"] == TextStyles.DECORATION_NONE:
			continue
		var a: int = span[0]
		var b: int = mini(span[1], visible_len)
		if b <= a:
			continue
		var left := x0 + carets[a]
		var right := x0 + carets[b] - (float(st["letter_spacing"]) if b == visible_len else 0.0)
		var thick: float = st["underline_thickness"]
		var y := baseline + float(st["underline_position"]) - thick * 0.5
		if st["decoration"] == TextStyles.DECORATION_STRIKETHROUGH:
			y = baseline - float(st["size"]) * 0.3 - thick * 0.5
		if right > left:
			decorations.append([Rect2(left, y, right - left, thick), span[2]])
	line["decorations"] = decorations
	var marker: Dictionary = line["marker"]
	if not marker.is_empty():
		marker["x"] = x0 - float(marker["indent"])


## Stretches the spaces of justified lines (all but the last line of each
## paragraph) to fill `box_width`.
func apply_justify(box_width: float) -> void:
	for line in lines:
		if not line["justify"]:
			continue
		var s: String = line["text"]
		var visible_len := s.rstrip(" ").length()
		var spaces := s.substr(0, visible_len).count(" ")
		if spaces == 0:
			continue
		var room := box_width - float(line["indent"])
		var extra: float = (room - line["width"]) / spaces
		var carets: PackedFloat32Array = line["carets"]
		var seen := 0
		for k in range(1, carets.size()):
			if k - 1 < visible_len and s[k - 1] == " ":
				seen += 1
			carets[k] += extra * seen
		line["carets"] = carets
		line["width"] = room
		line["x"] = line["indent"]


## True when line `line` has to be drawn glyph by glyph (letter spacing,
## justification or tabs).
func needs_per_char(line: Dictionary, style: int) -> bool:
	return float(styles[style]["letter_spacing"]) != 0.0 or line["justify"] or String(line["text"]).contains("\t")


## Index of the line that shows the caret before character `index`.
func line_for_index(index: int) -> int:
	for i in range(lines.size() - 1, -1, -1):
		if lines[i]["start"] <= index:
			return i
	return 0


## Style of the text a caret before `index` belongs to.
func style_at_caret(index: int) -> int:
	if text.is_empty():
		return base_style
	var line: Dictionary = lines[line_for_index(index)]
	if index > int(line["start"]) and index - 1 < text.length():
		return char_style[index - 1]
	if index < text.length() and index < int(line["end"]):
		return char_style[index]
	if index > 0:
		return char_style[index - 1]
	return char_style[0]


## Caret box for the caret before character `index` (node coordinates).
func caret_rect(index: int) -> Rect2:
	var i := line_for_index(index)
	var line: Dictionary = lines[i]
	var k := clampi(index - int(line["start"]), 0, line["carets"].size() - 1)
	var x: float = line["x"] + line["carets"][k]
	var st: Dictionary = styles[style_at_caret(index)]
	var a: float = st["ascent"]
	return Rect2(x, float(line["baseline"]) - a, 0.0, a + float(st["descent"]))


## Index of the line at height `y` (node coordinates).
func line_at_y(y: float) -> int:
	for i in lines.size():
		if y < float(lines[i]["top"]) + float(lines[i]["height"]):
			return i
	return lines.size() - 1


## Caret index nearest to `p` (node coordinates).
func index_at(p: Vector2) -> int:
	if lines.is_empty():
		return 0
	var i := line_at_y(p.y)
	var line: Dictionary = lines[i]
	var carets: PackedFloat32Array = line["carets"]
	var local := p.x - float(line["x"])
	var best := 0
	var best_d := INF
	# A soft-wrapped line ends where the next begins; stop before its
	# trailing spaces so clicking past the end stays on this line.
	var last := carets.size() - 1
	if i < lines.size() - 1 and int(lines[i + 1]["start"]) == int(line["end"]):
		last = maxi(0, String(line["text"]).rstrip(" ").length())
	for k in last + 1:
		var d := absf(carets[k] - local)
		if d < best_d:
			best_d = d
			best = k
	return int(line["start"]) + best


## Highlight rectangles for characters from..to (node coordinates).
func selection_rects(from: int, to: int) -> Array:
	var out := []
	var a := mini(from, to)
	var b := maxi(from, to)
	if a == b:
		return out
	for line in lines:
		var ls: int = line["start"]
		var le: int = line["end"]
		if b < ls or a > le:
			continue
		var s := clampi(a, ls, le) - ls
		var e := clampi(b, ls, le) - ls
		var x0: float = line["x"] + line["carets"][s]
		var x1: float = line["x"] + line["carets"][e]
		# Selecting across a line break shows a little of the break.
		if b > le and le < text.length() and text[le] == "\n":
			x1 += float(line["height"]) * 0.25
		if x1 > x0:
			out.append(Rect2(x0, line["top"], x1 - x0, line["height"]))
	return out


## Spans of a line clipped to its visible characters, grouped for drawing:
## [from, to, style] with from < to.
func draw_spans(line: Dictionary) -> Array:
	var t: String = line["text"]
	var out := []
	for span in line["spans"]:
		var a: int = span[0]
		var b: int = span[1]
		var piece := t.substr(a, b - a)
		if piece.strip_edges() == "":
			continue
		out.append(span)
	return out
