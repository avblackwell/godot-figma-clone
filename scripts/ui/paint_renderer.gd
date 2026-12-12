class_name PaintRenderer
extends RefCounted
## Draws a layer's fill and stroke stacks onto any CanvasItem.
##
## Solid paints are plain coloured polygons. Linear, radial and diamond
## gradients are drawn as textured polygons: the gradient is baked once per
## set of stops into a small texture, and each vertex gets the texture
## coordinate of its place in gradient space, so moving the handles costs
## nothing. Angular gradients depend only on the angle around the centre, so
## they are drawn as a fan of thin wedges clipped to the shape, with each
## vertex coloured by its angle.
##
## Strokes are drawn as a band between two offset copies of the outline
## (mitred at corners), which is what makes inside, centre and outside
## positions possible and lets strokes use gradients too.

const TEXTURE_SIZE := 256
const ANGULAR_WEDGES := 180
const MITER_LIMIT := 4.0
const CACHE_LIMIT := 64

static var _textures := {}


# --- Layers -----------------------------------------------------------------

## Draws `node`'s paints without clipping or blend modes, for thumbnails.
## The canvas draws through CanvasView._draw_fill() and _draw_stroke(),
## which add clipping, vector fill rules and line caps.
static func draw_node(ci: CanvasItem, node: DesignNode, zoom := 1.0, doc: DesignDocument = null) -> void:
	var alpha := clampf(node.opacity, 0.0, 1.0)
	var u2w := Paint.unit_to_world(node)
	var pts: PackedVector2Array
	var closed := true
	if node.type == DesignNode.TYPE_LINE:
		pts = PackedVector2Array([node.position, node.get_end()])
		closed = false
	elif node.is_vector():
		pts = node.get_transform() * node.get_path_polyline()
		closed = node.path_closed
	else:
		pts = node.get_outline()
	if pts.size() < 2:
		return
	if node.has_fill() and node.type != DesignNode.TYPE_TEXT and pts.size() >= 3 and not Geometry2D.triangulate_polygon(pts).is_empty():
		for paint in node.fills:
			if not Paint.is_visible(paint):
				continue
			if Paint.is_image(paint):
				if doc:
					draw_image(ci, paint, pts, node, doc, alpha)
			else:
				draw_fill(ci, paint, pts, u2w, alpha)
	if node.has_visible_stroke():
		var band := stroke_band(pts, closed, node.stroke_align if closed else Paint.STROKE_CENTER, maxf(node.stroke_width, 1.0 / zoom))
		for paint in node.strokes:
			if Paint.is_visible(paint):
				draw_band(ci, paint, band, closed, u2w, alpha)


# --- Fills ------------------------------------------------------------------

## Fills polygon `pts` (document space) with `paint`. `u2w` maps the layer's
## unit square to the document. A positive `hairline` adds an antialiased
## edge of that width when the paint is an opaque solid.
static func draw_fill(ci: CanvasItem, paint: Dictionary, pts: PackedVector2Array, u2w: Transform2D, alpha := 1.0, hairline := 0.0) -> void:
	var opacity := float(paint.get("opacity", 1.0)) * alpha
	if opacity <= 0.0 or pts.size() < 3:
		return
	var type := str(paint.get("type", Paint.SOLID))
	match type:
		Paint.SOLID:
			var c := Paint.get_color(paint)
			c.a = opacity
			ci.draw_colored_polygon(pts, c)
			if hairline > 0.0 and c.a >= 0.99:
				# Polygons are not antialiased; a hairline of the fill smooths the edge.
				ci.draw_polyline(_closed(pts), c, hairline, true)
		Paint.ANGULAR:
			_draw_angular(ci, paint, pts, u2w, opacity)
		_:
			var w2g := Paint.unit_to_gradient(paint) * u2w.affine_inverse()
			var uvs := PackedVector2Array()
			for p in pts:
				uvs.append(texture_uv(type, w2g * p))
			ci.draw_colored_polygon(pts, Color(1, 1, 1, opacity), uvs, gradient_texture(paint))


## Texture coordinate for gradient-space point `g` in the baked texture.
static func texture_uv(type: String, g: Vector2) -> Vector2:
	match type:
		Paint.RADIAL:
			return Vector2(0.5, 0.5) + g * 0.5
		Paint.DIAMOND:
			# |x| + |y| is a square turned 45 degrees.
			return Vector2(0.5, 0.5) + Vector2(g.x + g.y, g.x - g.y) * 0.5
	return Vector2(g.x, 0.5)


static func gradient_texture(paint: Dictionary) -> Texture2D:
	var type := str(paint.get("type", Paint.LINEAR))
	var key := type + JSON.stringify(paint.get("stops", []))
	if _textures.has(key):
		return _textures[key]
	if _textures.size() >= CACHE_LIMIT:
		_textures.erase(_textures.keys()[0])
	var gradient := Paint.make_gradient(paint)
	var tex: Texture2D
	if type == Paint.LINEAR:
		var t1 := GradientTexture1D.new()
		t1.width = TEXTURE_SIZE
		t1.gradient = gradient
		tex = t1
	else:
		var t2 := GradientTexture2D.new()
		t2.width = TEXTURE_SIZE
		t2.height = TEXTURE_SIZE
		t2.fill = GradientTexture2D.FILL_RADIAL if type == Paint.RADIAL else GradientTexture2D.FILL_SQUARE
		t2.fill_from = Vector2(0.5, 0.5)
		t2.fill_to = Vector2(1.0, 0.5)
		t2.gradient = gradient
		tex = t2
	_textures[key] = tex
	return tex


static func _draw_angular(ci: CanvasItem, paint: Dictionary, pts: PackedVector2Array, u2w: Transform2D, opacity: float) -> void:
	var g2w := u2w * Paint.unit_to_gradient(paint).affine_inverse()
	var w2g := g2w.affine_inverse()
	var reach := 0.0
	for p in pts:
		reach = maxf(reach, (w2g * p).length())
	reach = reach * 1.5 + 1.0
	var stops: Array = paint.get("stops", [])
	var step := TAU / ANGULAR_WEDGES
	for i in ANGULAR_WEDGES:
		var a0 := i * step
		var a1 := a0 + step
		var wedge := PackedVector2Array([
			g2w * Vector2.ZERO,
			g2w * (Vector2(cos(a0), sin(a0)) * reach),
			g2w * (Vector2(cos(a1), sin(a1)) * reach),
		])
		if Geometry2D.is_polygon_clockwise(wedge) != Geometry2D.is_polygon_clockwise(pts):
			wedge.reverse()
		for piece in Geometry2D.intersect_polygons(pts, wedge):
			if Geometry2D.is_polygon_clockwise(piece) != Geometry2D.is_polygon_clockwise(pts):
				continue # a hole
			var colors := PackedColorArray()
			for p in piece:
				var g := w2g * p
				var rel := 0.5 * step
				if g.length_squared() > 1e-10:
					rel = clampf(wrapf(atan2(g.y, g.x) - a0, -PI, PI), 0.0, step)
				var c := Paint.sample_stops(stops, (a0 + rel) / TAU)
				c.a *= opacity
				colors.append(c)
			ci.draw_polygon(piece, colors)


## Draws an image paint over polygon `pts` (document space), laid out in
## the layer's own unrotated box and turned and flipped with the layer.
static func draw_image(ci: CanvasItem, paint: Dictionary, pts: PackedVector2Array, node: DesignNode, doc: DesignDocument, alpha := 1.0) -> void:
	var opacity := float(paint.get("opacity", 1.0)) * alpha
	if opacity <= 0.0:
		return
	var hash := str(paint.get("image", ""))
	var mode := str(paint.get("mode", ImagePaint.MODE_FILL))
	var tex: Texture2D = doc.get_image_texture(hash, mode == ImagePaint.MODE_TILE, Paint.get_filters(paint)) if hash != "" else null
	if tex == null:
		# Missing image: a neutral placeholder so the layer stays visible.
		ci.draw_colored_polygon(pts, Color(0.85, 0.85, 0.85, opacity))
		return
	var xf := node.get_transform()
	var local := xf.affine_inverse() * pts
	var rotation := int(paint.get("rotation", 0))
	var shown := image_rect(paint, node, doc)
	var colors := PackedColorArray([Color(1, 1, 1, opacity)])
	for part in ImagePaint.fill_polygons(local, shown, mode, rotation):
		ci.draw_polygon(xf * part[0], colors, part[1], tex)


## Where an image paint's whole image sits, in the layer's unrotated box.
static func image_rect(paint: Dictionary, node: DesignNode, doc: DesignDocument) -> Rect2:
	var isz := doc.get_image_size(str(paint.get("image", "")))
	return ImagePaint.image_rect(node.get_rect(), isz, str(paint.get("mode", ImagePaint.MODE_FILL)), int(paint.get("rotation", 0)), float(paint.get("scale", 1.0)), Paint.get_crop(paint))


# --- Strokes ----------------------------------------------------------------

## The two edges of a stroke of width `w` along `pts`: {"outer", "inner"},
## matched point for point. For closed outlines "outer" is outside the shape.
static func stroke_band(pts: PackedVector2Array, closed: bool, align: String, w: float) -> Dictionary:
	var out_d := w * 0.5
	var in_d := w * 0.5
	if closed and align == Paint.STROKE_INSIDE:
		out_d = 0.0
		in_d = w
	elif closed and align == Paint.STROKE_OUTSIDE:
		out_d = w
		in_d = 0.0
	var n := pts.size()
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	if n < 2:
		return {"outer": outer, "inner": inner}
	# Edge normals pointing out of the shape (left of travel for open paths).
	var sign := 1.0
	if closed and not Geometry2D.is_polygon_clockwise(pts):
		sign = -1.0
	var normals := PackedVector2Array()
	var edge_count := n if closed else n - 1
	for i in edge_count:
		var d := pts[(i + 1) % n] - pts[i]
		var nrm := Vector2(-d.y, d.x).normalized() * sign if d.length_squared() > 1e-12 else Vector2.ZERO
		normals.append(nrm)
	for i in n:
		var m: Vector2
		var scale := 1.0
		if not closed and i == 0:
			m = normals[0]
		elif not closed and i == n - 1:
			m = normals[edge_count - 1]
		else:
			var n0 := normals[(i - 1 + edge_count) % edge_count]
			var n1 := normals[i % edge_count]
			m = (n0 + n1).normalized()
			if m == Vector2.ZERO:
				m = n1
			var c := m.dot(n1)
			scale = minf(1.0 / c, MITER_LIMIT) if c > 1e-6 else MITER_LIMIT
		outer.append(pts[i] + m * out_d * scale)
		inner.append(pts[i] - m * in_d * scale)
	return {"outer": outer, "inner": inner}


## Fills a band made by stroke_band() with `paint`, clipped to `clip` if
## it is not empty.
static func draw_band(ci: CanvasItem, paint: Dictionary, band: Dictionary, closed: bool, u2w: Transform2D, alpha := 1.0, hairline := 0.0, clip := PackedVector2Array()) -> void:
	var opacity := float(paint.get("opacity", 1.0)) * alpha
	var outer: PackedVector2Array = band["outer"]
	var inner: PackedVector2Array = band["inner"]
	var n := outer.size()
	if opacity <= 0.0 or n < 2:
		return
	if not clip.is_empty():
		_draw_band_clipped(ci, paint, band, closed, u2w, alpha, clip)
		return
	var points := PackedVector2Array()
	points.append_array(outer)
	points.append_array(inner)
	var indices := PackedInt32Array()
	var segs := n if closed else n - 1
	for i in segs:
		var j := (i + 1) % n
		indices.append_array([i, j, n + j, i, n + j, n + i])
	var type := str(paint.get("type", Paint.SOLID))
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var texture := RID()
	if type == Paint.SOLID:
		var c := Paint.get_color(paint)
		c.a = opacity
		colors.append(c)
		RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), indices, points, colors)
		if hairline > 0.0 and c.a >= 0.99:
			ci.draw_polyline(_closed(outer) if closed else outer, c, hairline, true)
			ci.draw_polyline(_closed(inner) if closed else inner, c, hairline, true)
		return
	var w2u := u2w.affine_inverse()
	if type == Paint.ANGULAR:
		for p in points:
			colors.append(Paint.sample(paint, w2u * p) * Color(1, 1, 1, alpha))
	else:
		var w2g := Paint.unit_to_gradient(paint) * w2u
		for p in points:
			uvs.append(texture_uv(type, w2g * p))
		colors.append(Color(1, 1, 1, opacity))
		texture = gradient_texture(paint).get_rid()
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), indices, points, colors, uvs, PackedInt32Array(), PackedFloat32Array(), texture)


## Clips each quad of the band and fills the pieces. Gradients stay exact
## because every vertex gets the paint's value at its own position.
static func _draw_band_clipped(ci: CanvasItem, paint: Dictionary, band: Dictionary, closed: bool, u2w: Transform2D, alpha: float, clip: PackedVector2Array) -> void:
	var outer: PackedVector2Array = band["outer"]
	var inner: PackedVector2Array = band["inner"]
	var n := outer.size()
	var segs := n if closed else n - 1
	for i in segs:
		var j := (i + 1) % n
		var quad := PackedVector2Array([outer[i], outer[j], inner[j], inner[i]])
		if Geometry2D.triangulate_polygon(quad).is_empty():
			continue
		for piece in Geometry2D.intersect_polygons(quad, clip):
			if piece.size() >= 3 and not Geometry2D.is_polygon_clockwise(piece) == Geometry2D.is_polygon_clockwise(quad):
				continue
			if piece.size() >= 3:
				draw_fill(ci, paint, piece, u2w, alpha)


static func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := pts.duplicate()
	if out.size() > 0:
		out.append(pts[0])
	return out
