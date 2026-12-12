class_name ShapePaths
extends RefCounted
## Turns layers into bezier path sets (see PathBoolean): the exact outline of
## rectangles (with their rounded corners), ellipses, polygons and stars,
## vector layers, lines and text glyphs. Boolean groups combine these, and
## Flatten and point editing turn shapes into vector layers with them.
##
## local_paths() gives the outline in the layer's unrotated frame (document
## coordinates before its rotation and flips); world_paths() applies them.
## Containers are handled by DesignDocument.get_paths(), which knows their
## children.

## Handle length for a quarter circle of radius 1.
const KAPPA := 0.5522847498


static func world_paths(node: DesignNode) -> Array:
	return PathBoolean.transform_paths(local_paths(node), node.get_transform())


static func local_paths(node: DesignNode) -> Array:
	var r := node.get_rect()
	match node.type:
		DesignNode.TYPE_RECT, DesignNode.TYPE_FRAME:
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return []
			return [rect_path(r, node.corner_radius)]
		DesignNode.TYPE_ELLIPSE:
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return []
			return [ellipse_path(r)]
		DesignNode.TYPE_POLYGON, DesignNode.TYPE_STAR:
			if r.size.x <= 0.0 and r.size.y <= 0.0:
				return []
			return [rounded_polygon_path(node.get_vertices(), node.corner_radius)]
		DesignNode.TYPE_VECTOR:
			return node.get_path_set().filter(func(sp): return sp["points"].size() >= 2)
		DesignNode.TYPE_LINE:
			if node.size == Vector2.ZERO:
				return []
			return [PathBoolean.make_subpath(PackedVector2Array([node.position, node.get_end()]), PackedVector2Array(), PackedVector2Array(), false)]
		DesignNode.TYPE_TEXT:
			return text_paths(node)
	return []


## A rectangle clockwise from its top-left corner, with quarter-circle
## corners when `radius` > 0.
static func rect_path(r: Rect2, radius: float) -> Dictionary:
	radius = minf(radius, minf(r.size.x, r.size.y) * 0.5)
	var x0 := r.position.x
	var y0 := r.position.y
	var x1 := r.end.x
	var y1 := r.end.y
	if radius <= 0.0:
		return PathBoolean.make_subpath(PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]))
	var h := radius * KAPPA
	var pts := PackedVector2Array([
		Vector2(x0 + radius, y0), Vector2(x1 - radius, y0), Vector2(x1, y0 + radius), Vector2(x1, y1 - radius),
		Vector2(x1 - radius, y1), Vector2(x0 + radius, y1), Vector2(x0, y1 - radius), Vector2(x0, y0 + radius)])
	var ins := PackedVector2Array([
		Vector2(-h, 0), Vector2.ZERO, Vector2(0, -h), Vector2.ZERO,
		Vector2(h, 0), Vector2.ZERO, Vector2(0, h), Vector2.ZERO])
	var outs := PackedVector2Array([
		Vector2.ZERO, Vector2(h, 0), Vector2.ZERO, Vector2(0, h),
		Vector2.ZERO, Vector2(-h, 0), Vector2.ZERO, Vector2(0, -h)])
	return merge_repeats(PathBoolean.make_subpath(pts, ins, outs, true))


## An ellipse filling `r`: four arcs, clockwise from the right.
static func ellipse_path(r: Rect2) -> Dictionary:
	var c := r.get_center()
	var rx := r.size.x * 0.5
	var ry := r.size.y * 0.5
	var hx := rx * KAPPA
	var hy := ry * KAPPA
	var pts := PackedVector2Array([c + Vector2(rx, 0), c + Vector2(0, ry), c + Vector2(-rx, 0), c + Vector2(0, -ry)])
	var ins := PackedVector2Array([Vector2(0, -hy), Vector2(hx, 0), Vector2(0, hy), Vector2(-hx, 0)])
	var outs := PackedVector2Array([Vector2(0, hy), Vector2(-hx, 0), Vector2(0, -hy), Vector2(hx, 0)])
	return PathBoolean.make_subpath(pts, ins, outs, true)


## A closed polygon whose corners are rounded with circular arcs of up to
## `radius`, matching DesignNode.round_corners().
static func rounded_polygon_path(verts: PackedVector2Array, radius: float) -> Dictionary:
	var n := verts.size()
	if radius <= 0.0 or n < 3:
		return PathBoolean.make_subpath(verts)
	var pts := PackedVector2Array()
	var ins := PackedVector2Array()
	var outs := PackedVector2Array()
	for i in n:
		var p := verts[i]
		var u := verts[(i - 1 + n) % n] - p
		var v := verts[(i + 1) % n] - p
		var lu := u.length()
		var lv := v.length()
		if lu < 0.0001 or lv < 0.0001:
			pts.append(p)
			ins.append(Vector2.ZERO)
			outs.append(Vector2.ZERO)
			continue
		u /= lu
		v /= lv
		var theta := acos(clampf(u.dot(v), -1.0, 1.0))
		if theta < 0.0001 or theta > PI - 0.0001:
			pts.append(p)
			ins.append(Vector2.ZERO)
			outs.append(Vector2.ZERO)
			continue
		var half := theta * 0.5
		var t := minf(radius / tan(half), minf(lu, lv) * 0.5)
		var rr := t * tan(half)
		# Handle length of a circular arc turning by (PI - theta).
		var h := 4.0 / 3.0 * tan((PI - theta) / 4.0) * rr
		pts.append(p + u * t)
		ins.append(Vector2.ZERO)
		outs.append(-u * h)
		pts.append(p + v * t)
		ins.append(-v * h)
		outs.append(Vector2.ZERO)
	return merge_repeats(PathBoolean.make_subpath(pts, ins, outs, true))


## Joins neighbouring vertices that sit on the same spot (keeping the first
## one's incoming and the second one's outgoing handle).
static func merge_repeats(sp: Dictionary) -> Dictionary:
	var pts: PackedVector2Array = sp["points"]
	var ins: PackedVector2Array = sp["ins"]
	var outs: PackedVector2Array = sp["outs"]
	var i := 0
	while pts.size() > 2 and i < pts.size():
		var j := (i + 1) % pts.size()
		if pts[i].distance_squared_to(pts[j]) < 1e-10 and (j != 0 or sp["closed"]):
			outs[i] = outs[j]
			pts.remove_at(j)
			ins.remove_at(j)
			outs.remove_at(j)
			if j < i:
				i -= 1
			continue
		i += 1
	return {"points": pts, "ins": ins, "outs": outs, "closed": sp["closed"]}


# --- Text -------------------------------------------------------------------

## Glyph outlines of a text layer, placed where the layout draws them.
static func text_paths(node: DesignNode) -> Array:
	var out := []
	if node.text == "":
		return out
	var layout := node.get_text_layout()
	var ts := TextServerManager.get_primary_interface()
	for line in layout.lines:
		var t: String = line["text"]
		if t.strip_edges() == "":
			continue
		var origin := node.position + Vector2(float(line["x"]), float(line["baseline"]))
		var carets: PackedFloat32Array = line["carets"]
		var per_char: bool = layout.letter_spacing != 0.0 or line["justify"] or t.contains("\t")
		if not per_char:
			_glyph_paths(ts, layout.font, t, origin, layout.scale, out)
			continue
		for i in t.length():
			var c := t[i]
			if c != " " and c != "\t":
				_glyph_paths(ts, layout.font, c, origin + Vector2(carets[i], 0.0), layout.scale, out)
	return out


static func _glyph_paths(ts: TextServer, font: Font, text: String, origin: Vector2, k: float, out: Array) -> void:
	var size := FontLibrary.REF_SIZE
	var shaped := ts.create_shaped_text()
	ts.shaped_text_add_string(shaped, text, font.get_rids(), size)
	var pen := 0.0
	for g in ts.shaped_text_get_glyphs(shaped):
		var font_rid: RID = g["font_rid"]
		if font_rid.is_valid():
			var offset: Vector2 = g["offset"]
			var at: Vector2 = origin + (Vector2(pen, 0.0) + offset) * k
			var contours: Dictionary = ts.font_get_glyph_contours(font_rid, size, g["index"])
			if not contours.is_empty():
				_contours(contours["points"], contours["contours"], at, k, out)
		pen += float(g["advance"]) * int(g.get("repeat", 1))
	ts.free_rid(shaped)


## Glyph contours (on-curve points with quadratic or cubic controls) as
## cubic sub-paths. Quadratic pieces are raised to cubics exactly.
static func _contours(points: PackedVector3Array, ends: PackedInt32Array, at: Vector2, k: float, out: Array) -> void:
	var start := 0
	for end in ends:
		var pts := []
		var tags := []
		for i in range(start, end + 1):
			pts.append(at + Vector2(points[i].x, points[i].y) * k)
			tags.append(int(points[i].z))
		start = end + 1
		var n := pts.size()
		if n < 2:
			continue
		var first := tags.find(TextServer.CONTOUR_CURVE_TAG_ON)
		var begin: Vector2
		if first < 0:
			begin = (pts[0] + pts[1]) * 0.5
			first = 0
		else:
			begin = pts[first]
			first += 1
		# Plain arrays: the lambda below changes them in place.
		var v := [begin]
		var ins := [Vector2.ZERO]
		var outs := [Vector2.ZERO]
		var add := func(c1: Vector2, c2: Vector2, e: Vector2) -> void:
			var last := v.size() - 1
			outs[last] = c1 - (v[last] as Vector2)
			v.append(e)
			ins.append(c2 - e)
			outs.append(Vector2.ZERO)
		var i := 0
		while i < n:
			var idx := (first + i) % n
			var p: Vector2 = pts[idx]
			var cur: Vector2 = v[v.size() - 1]
			match tags[idx]:
				TextServer.CONTOUR_CURVE_TAG_ON:
					add.call(cur, p, p)
					i += 1
				TextServer.CONTOUR_CURVE_TAG_OFF_CUBIC:
					var c2: Vector2 = pts[(idx + 1) % n]
					var e: Vector2 = pts[(idx + 2) % n] if i + 2 < n else begin
					add.call(p, c2, e)
					i += 3
				_:
					var next_i := (idx + 1) % n
					var e: Vector2
					if i + 1 >= n:
						e = begin
					elif tags[next_i] == TextServer.CONTOUR_CURVE_TAG_ON:
						e = pts[next_i]
						i += 1
					else:
						e = (p + pts[next_i]) * 0.5
					add.call(cur + (p - cur) * (2.0 / 3.0), e + (p - e) * (2.0 / 3.0), e)
					i += 1
		# The last piece ends on the first vertex: fold it in.
		if v.size() > 1 and (v[v.size() - 1] as Vector2).distance_squared_to(v[0]) < 1e-8:
			ins[0] = ins[ins.size() - 1]
			v.remove_at(v.size() - 1)
			ins.remove_at(ins.size() - 1)
			outs.remove_at(outs.size() - 1)
		if v.size() >= 2:
			out.append(merge_repeats({"points": PackedVector2Array(v), "ins": PackedVector2Array(ins), "outs": PackedVector2Array(outs), "closed": true}))
