class_name AutoLayout
extends RefCounted
## The maths behind auto layout and constraints, kept free of the document so
## it can be tested on its own. DesignDocument feeds it a frame and its
## children's sizes and applies the result.
##
## Auto layout places a frame's in-flow children (visible, not absolutely
## positioned) one after another along the frame's direction, in layer order
## (back to front is first to last), inside its padding and `layout_gap`
## apart. Each axis of the frame is either fixed or hugs its contents; each
## child is fixed (or hugs, for frames and text that hug) or fills the space
## the frame has left. With `layout_gap_auto` the children are spread so the
## first and last touch the padding (space between). With `layout_wrap`
## children that do not fit start a new row (or column), `layout_counter_gap`
## apart (or, with `layout_counter_gap_auto`, spread to both ends).
##
## Every size is kept within the layer's min and max (see
## DesignNode.get_size_limits()). Horizontal layouts can line children up on
## their first text baseline instead of by their boxes. When the frame's
## strokes are included in the layout, its own stroke adds to the padding and
## each child's stroke takes room around it.
##
## Constraints say how a child of an ordinary frame follows the frame when
## the frame is resized: keep its distance to the left / top (min) or right /
## bottom (max) side, to both sides (stretch), stay centred, or scale.


## Lays out `items` in `frame`. Each item is {"size": Vector2, "fill_h":
## bool, "fill_v": bool} and may add "min" and "max" (Vector2, the layer's
## size limits; max INF for none), "baseline" (the first text baseline from
## the layer's top, NAN when it has none) and "outset" (how far its stroke
## reaches outside it, when strokes are included in the layout). Returns
## {"size": the frame's new size, "rects": one Rect2 per item, relative to
## the frame's top-left corner}.
static func compute(frame: DesignNode, items: Array) -> Dictionary:
	var horizontal := frame.is_horizontal_layout()
	var a := 0 if horizontal else 1
	var c := 1 - a
	var inset := stroke_inset(frame)
	var pad_start := Vector2(frame.padding_left, frame.padding_top) + Vector2(inset, inset)
	var pad_end := Vector2(frame.padding_right, frame.padding_bottom) + Vector2(inset, inset)
	var pads := pad_start + pad_end
	var hug := [frame.get_sizing(true) == DesignNode.SIZING_HUG, frame.get_sizing(false) == DesignNode.SIZING_HUG]
	var limits := [frame.get_size_limits(true), frame.get_size_limits(false)]
	var frame_size := frame.size
	for axis in 2:
		if not hug[axis]:
			frame_size[axis] = clampf(frame_size[axis], limits[axis].x, limits[axis].y)
	var n := items.size()
	if n == 0:
		for axis in 2:
			if hug[axis]:
				frame_size[axis] = clampf(frame_size[axis], limits[axis].x, limits[axis].y)
		return {"size": frame_size, "rects": []}
	# Everything below works on outer boxes: the layer plus the part of its
	# stroke that counts in the layout.
	var sizes := []
	var mins := []
	var maxs := []
	var outsets := []
	var fill := []
	for item in items:
		var o := float(item.get("outset", 0.0))
		var lo: Vector2 = item.get("min", Vector2.ZERO)
		var hi: Vector2 = item.get("max", Vector2(INF, INF))
		var s: Vector2 = (item["size"] as Vector2).abs()
		s = s.clamp(lo, hi)
		outsets.append(o)
		sizes.append(s + Vector2(o, o) * 2.0)
		mins.append(lo + Vector2(o, o) * 2.0)
		maxs.append(hi + Vector2(o, o) * 2.0)
		# Filling makes no sense along an axis where the frame hugs.
		fill.append([bool(item.get("fill_h", false)) and not hug[0], bool(item.get("fill_v", false)) and not hug[1]])
	var gap := frame.layout_gap
	var wrap: bool = frame.layout_wrap and not hug[a]
	var baseline: bool = horizontal and frame.layout_align_baseline

	# Fill items on the main axis share the room the others leave. An item
	# that its min or max stops from taking its share keeps that size, and
	# the rest share what is left (as flexbox does).
	if not wrap and not hug[a]:
		var avail := frame_size[a] - pads[a]
		var gaps := 0.0 if frame.layout_gap_auto else gap * (n - 1)
		var room := avail - gaps
		var open := []
		for i in n:
			if fill[i][a]:
				open.append(i)
			else:
				room -= sizes[i][a]
		while not open.is_empty():
			var share := maxf(0.0, room / open.size())
			var frozen := open.filter(func(i): return share < mins[i][a])
			if frozen.is_empty():
				frozen = open.filter(func(i): return share > maxs[i][a])
			if frozen.is_empty():
				for i in open:
					sizes[i][a] = share
				break
			for i in frozen:
				sizes[i][a] = clampf(share, mins[i][a], maxs[i][a])
				room -= sizes[i][a]
				open.erase(i)

	# Rows (or columns): every item on one line unless wrapping.
	var lines := []
	if wrap:
		var avail_main := frame_size[a] - pads[a]
		var line := []
		var used := 0.0
		for i in n:
			var s: float = sizes[i][a]
			if not line.is_empty() and used + gap + s > avail_main + 0.001:
				lines.append(line)
				line = []
				used = 0.0
			used += (gap if not line.is_empty() else 0.0) + s
			line.append(i)
		lines.append(line)
	else:
		lines.append(range(n))

	# How far each line reaches across, and with baseline alignment where
	# the shared baseline sits in it.
	var line_cross := []
	var line_base := []
	for line in lines:
		var m := 0.0
		var top := 0.0
		if baseline:
			for i in line:
				if not fill[i][c] or wrap:
					top = maxf(top, _baseline_of(items[i], sizes[i], outsets[i]))
			for i in line:
				if not fill[i][c] or wrap:
					m = maxf(m, top - _baseline_of(items[i], sizes[i], outsets[i]) + sizes[i][c])
		else:
			for i in line:
				if not fill[i][c] or wrap:
					m = maxf(m, sizes[i][c])
		line_cross.append(m)
		line_base.append(top)

	# Hugging axes take the size of the content, within the frame's limits.
	var counter_auto: bool = wrap and frame.layout_counter_gap_auto and not hug[c] and lines.size() > 1
	var counter_gap := frame.layout_counter_gap
	if hug[a]:
		var longest := 0.0
		for line in lines:
			longest = maxf(longest, _line_length(line, sizes, a, gap))
		frame_size[a] = clampf(pads[a] + longest, limits[a].x, limits[a].y)
	if hug[c]:
		var block := 0.0
		for v in line_cross:
			block += v
		block += counter_gap * (lines.size() - 1) if wrap else 0.0
		frame_size[c] = clampf(pads[c] + block, limits[c].x, limits[c].y)
	frame_size = frame_size.max(Vector2.ZERO)

	var avail_main := frame_size[a] - pads[a]
	var avail_cross := frame_size[c] - pads[c]
	var align_main := frame.layout_align_x if horizontal else frame.layout_align_y
	var align_cross := frame.layout_align_y if horizontal else frame.layout_align_x
	var rects := []
	rects.resize(n)
	var cross_cursor: float = pad_start[c]
	if wrap:
		var block := 0.0
		for v in line_cross:
			block += v
		if counter_auto:
			counter_gap = maxf(0.0, (avail_cross - block) / (lines.size() - 1))
		else:
			cross_cursor += offset(align_cross, avail_cross - block - counter_gap * (lines.size() - 1))
	for li in lines.size():
		var line: Array = lines[li]
		var k := line.size()
		var content := 0.0
		for i in line:
			content += sizes[i][a]
		var g := gap
		var cursor: float = pad_start[a]
		if frame.layout_gap_auto and not hug[a] and k > 1:
			g = maxf(0.0, (avail_main - content) / (k - 1))
		elif not frame.layout_gap_auto:
			cursor += offset(align_main, avail_main - (content + g * (k - 1)))
		var cross_room: float = line_cross[li] if wrap else avail_cross
		# Baseline-aligned lines move as one block within the room.
		var base_shift := offset(align_cross, cross_room - line_cross[li]) if baseline and not wrap else 0.0
		for i in line:
			var s: Vector2 = sizes[i]
			var cross_pos := cross_cursor
			if fill[i][c]:
				s[c] = clampf(maxf(0.0, cross_room), mins[i][c], maxs[i][c])
			elif baseline:
				cross_pos += base_shift + line_base[li] - _baseline_of(items[i], s, outsets[i])
			else:
				cross_pos += offset(align_cross, cross_room - s[c])
			var pos := Vector2.ZERO
			pos[a] = cursor
			pos[c] = cross_pos
			var o: float = outsets[i]
			rects[i] = Rect2(pos + Vector2(o, o), (s - Vector2(o, o) * 2.0).max(Vector2.ZERO))
			cursor += s[a] + g
		cross_cursor += cross_room + counter_gap
	return {"size": frame_size, "rects": rects}


## Where an item's baseline sits from the top of its outer box. Layers
## without text line up by their bottom edge.
static func _baseline_of(item: Dictionary, outer: Vector2, outset: float) -> float:
	var b := float(item.get("baseline", NAN))
	if is_nan(b):
		return outer.y
	return b + outset


## How far the frame's own stroke reaches inside it, when its strokes are
## included in the layout (and so push the children in).
static func stroke_inset(frame: DesignNode) -> float:
	if not frame.layout_strokes_included or not frame.has_visible_stroke():
		return 0.0
	match frame.stroke_align:
		Paint.STROKE_INSIDE:
			return frame.stroke_width
		Paint.STROKE_CENTER:
			return frame.stroke_width * 0.5
	return 0.0


## How far a layer's stroke reaches outside its box.
static func stroke_outset(node: DesignNode) -> float:
	if not node.has_visible_stroke():
		return 0.0
	match node.stroke_align:
		Paint.STROKE_OUTSIDE:
			return node.stroke_width
		Paint.STROKE_CENTER:
			return node.stroke_width * 0.5
	return 0.0


static func _line_length(line: Array, sizes: Array, axis: int, gap: float) -> float:
	var total := 0.0
	for i in line:
		total += sizes[i][axis]
	return total + gap * maxi(0, line.size() - 1)


## How far into `free` space an item with alignment `align` starts.
static func offset(align: String, free: float) -> float:
	match align:
		DesignNode.LAYOUT_CENTER:
			return free * 0.5
		DesignNode.LAYOUT_END:
			return free
	return 0.0


## Where a child with box `child` goes when its frame's box changes from
## `from` to `to`, following its constraints.
static func constrain(child: Rect2, from: Rect2, to: Rect2, h: String, v: String) -> Rect2:
	var x := _constrain_axis(child.position.x, child.size.x, from.position.x, from.size.x, to.position.x, to.size.x, h)
	var y := _constrain_axis(child.position.y, child.size.y, from.position.y, from.size.y, to.position.y, to.size.y, v)
	return Rect2(x.x, y.x, x.y, y.y)


## One axis of constrain(): returns (position, size).
static func _constrain_axis(pos: float, size: float, f0: float, fs: float, t0: float, ts: float, mode: String) -> Vector2:
	var before := pos - f0
	var after := (f0 + fs) - (pos + size)
	match mode:
		DesignNode.CONSTRAINT_MAX:
			return Vector2(t0 + ts - after - size, size)
		DesignNode.CONSTRAINT_STRETCH:
			return Vector2(t0 + before, maxf(0.0, ts - before - after))
		DesignNode.CONSTRAINT_CENTER:
			var off := (pos + size * 0.5) - (f0 + fs * 0.5)
			return Vector2(t0 + ts * 0.5 + off - size * 0.5, size)
		DesignNode.CONSTRAINT_SCALE:
			var k := ts / fs if fs > 0.0 else 1.0
			return Vector2(t0 + before * k, size * k)
	return Vector2(t0 + before, size)


## Settings for turning on auto layout around `nodes`, guessed from how they
## are arranged: the direction they spread in, the average space between
## them and, when `box` is given (an existing frame), the space between them
## and its sides. Children of a new auto layout frame hug it.
static func guess_props(nodes: Array, box := Rect2()) -> Dictionary:
	var horizontal := false
	var gap := 10.0
	var pad := [0.0, 0.0, 0.0, 0.0]
	if not nodes.is_empty():
		var union: Rect2 = nodes[0].get_bounds()
		var widest := 0.0
		var tallest := 0.0
		for node in nodes:
			var b: Rect2 = node.get_bounds()
			union = union.merge(b)
			widest = maxf(widest, b.size.x)
			tallest = maxf(tallest, b.size.y)
		if nodes.size() > 1:
			horizontal = union.size.x - widest > union.size.y - tallest
			var a := 0 if horizontal else 1
			var sorted := sort_along(nodes, horizontal)
			var total := 0.0
			for i in range(1, sorted.size()):
				var prev: Rect2 = sorted[i - 1].get_bounds()
				var next: Rect2 = sorted[i].get_bounds()
				total += next.position[a] - prev.end[a]
			gap = maxf(0.0, roundf(total / (sorted.size() - 1)))
		if box != Rect2():
			pad = [
				maxf(0.0, roundf(union.position.x - box.position.x)),
				maxf(0.0, roundf(union.position.y - box.position.y)),
				maxf(0.0, roundf(box.end.x - union.end.x)),
				maxf(0.0, roundf(box.end.y - union.end.y)),
			]
	return {
		"layout_mode": DesignNode.LAYOUT_HORIZONTAL if horizontal else DesignNode.LAYOUT_VERTICAL,
		"layout_gap": gap,
		"padding_left": pad[0],
		"padding_top": pad[1],
		"padding_right": pad[2],
		"padding_bottom": pad[3],
		"layout_sizing_h": DesignNode.SIZING_HUG,
		"layout_sizing_v": DesignNode.SIZING_HUG,
	}


## `nodes` ordered by where they sit along the x (horizontal) or y axis.
static func sort_along(nodes: Array, horizontal: bool) -> Array:
	var a := 0 if horizontal else 1
	var out := nodes.duplicate()
	out.sort_custom(func(p, q): return p.get_bounds().get_center()[a] < q.get_bounds().get_center()[a])
	return out
