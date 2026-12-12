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

## Each line: {start, end, text, x, top, baseline, width, carets}.
## `end` excludes the line break; `carets[k]` is the x of the caret before
## character start + k, measured from the line's own left edge.
var lines: Array = []
## Size of the text itself.
var content_size := Vector2.ZERO
## Vertical offset of the first line inside the box (vertical alignment).
var offset_y := 0.0
var line_height := 0.0
var ascent := 0.0
var descent := 0.0
var font: Font
## Draw at FontLibrary.REF_SIZE scaled by this factor.
var scale := 1.0
var letter_spacing := 0.0
var text := ""


static func build(node: DesignNode) -> TextLayout:
	var layout := TextLayout.new()
	layout._build(node)
	return layout


func _build(node: DesignNode) -> void:
	text = node.text
	font = FontLibrary.get_font(node.font_family, node.font_weight, node.font_italic)
	var fs := maxf(node.font_size, 0.01)
	scale = fs / FontLibrary.REF_SIZE
	ascent = font.get_ascent(FontLibrary.REF_SIZE) * scale
	descent = font.get_descent(FontLibrary.REF_SIZE) * scale
	letter_spacing = node.letter_spacing / 100.0 * fs
	match node.line_height_unit:
		DesignNode.LINE_HEIGHT_PX:
			line_height = maxf(node.line_height, 0.0)
		DesignNode.LINE_HEIGHT_PERCENT:
			line_height = fs * maxf(node.line_height, 0.0) / 100.0
		_:
			line_height = ascent + descent

	var wrap := node.text_resize != DesignNode.RESIZE_AUTO_WIDTH
	var wrap_width := node.size.x
	var start := 0
	for paragraph in text.split("\n"):
		_add_paragraph(paragraph, start, wrap, wrap_width, node.text_align == DesignNode.ALIGN_JUSTIFY)
		start += paragraph.length() + 1

	var widest := 0.0
	for line in lines:
		widest = maxf(widest, line["width"])
	content_size = Vector2(widest, line_height * lines.size())

	var box_w := widest if not wrap else node.size.x
	var box_h := content_size.y if node.text_resize != DesignNode.RESIZE_FIXED else node.size.y
	match node.text_align_vertical:
		DesignNode.ALIGN_CENTER:
			offset_y = (box_h - content_size.y) * 0.5
		DesignNode.ALIGN_BOTTOM:
			offset_y = box_h - content_size.y
		_:
			offset_y = 0.0
	var half_leading := (line_height - (ascent + descent)) * 0.5
	for i in lines.size():
		var line: Dictionary = lines[i]
		line["top"] = offset_y + i * line_height
		line["baseline"] = line["top"] + half_leading + ascent
		match node.text_align:
			DesignNode.ALIGN_CENTER:
				line["x"] = (box_w - line["width"]) * 0.5
			DesignNode.ALIGN_RIGHT:
				line["x"] = box_w - line["width"]
			_:
				line["x"] = 0.0
	if wrap and node.text_align == DesignNode.ALIGN_JUSTIFY:
		apply_justify(box_w)


## Width of `s` drawn with this layout's font, size and letter spacing.
func measure(s: String) -> float:
	if s == "":
		return 0.0
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, FontLibrary.REF_SIZE).x * scale
	return w + letter_spacing * s.length()


func _add_paragraph(p: String, offset: int, wrap: bool, width: float, justify: bool) -> void:
	var n := p.length()
	if n == 0 or not wrap:
		_add_line(p, offset, 0, n, false)
		return
	var pos := 0
	while pos < n:
		var j := pos
		var last_break := -1
		while j < n:
			if j > pos and measure(p.substr(pos, j + 1 - pos).rstrip(" ")) > width:
				break
			j += 1
			if p[j - 1] == " ":
				last_break = j
		if j >= n:
			_add_line(p, offset, pos, n, false)
			break
		var e := last_break if last_break > pos else j
		_add_line(p, offset, pos, e, justify)
		pos = e


func _add_line(p: String, offset: int, from: int, to: int, justify: bool) -> void:
	var s := p.substr(from, to - from)
	var visible := s.rstrip(" ")
	var carets := PackedFloat32Array([0.0])
	for k in range(1, s.length() + 1):
		carets.append(measure(s.substr(0, k)))
	var width := measure(visible)
	lines.append({
		"start": offset + from,
		"end": offset + to,
		"text": s,
		"x": 0.0,
		"top": 0.0,
		"baseline": 0.0,
		"width": width,
		"carets": carets,
		"justify": justify,
	})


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
		var extra: float = (box_width - line["width"]) / spaces
		var carets: PackedFloat32Array = line["carets"]
		var seen := 0
		for k in range(1, carets.size()):
			if k - 1 < visible_len and s[k - 1] == " ":
				seen += 1
			carets[k] += extra * seen
		line["carets"] = carets
		line["width"] = box_width
		line["x"] = 0.0


## Index of the line that shows the caret before character `index`.
func line_for_index(index: int) -> int:
	for i in range(lines.size() - 1, -1, -1):
		if lines[i]["start"] <= index:
			return i
	return 0


## Caret box for the caret before character `index` (node coordinates).
func caret_rect(index: int) -> Rect2:
	var i := line_for_index(index)
	var line: Dictionary = lines[i]
	var k := clampi(index - int(line["start"]), 0, line["carets"].size() - 1)
	var x: float = line["x"] + line["carets"][k]
	return Rect2(x, line["baseline"] - ascent, 0.0, ascent + descent)


## Caret index nearest to `p` (node coordinates).
func index_at(p: Vector2) -> int:
	if lines.is_empty():
		return 0
	var i := clampi(floori((p.y - offset_y) / maxf(line_height, 0.001)), 0, lines.size() - 1)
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
			x1 += line_height * 0.25
		if x1 > x0:
			out.append(Rect2(x0, line["top"], x1 - x0, line_height))
	return out
