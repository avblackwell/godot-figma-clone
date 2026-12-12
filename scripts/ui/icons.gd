class_name Icons
extends RefCounted
## Original line icons drawn with CanvasItem primitives on a 16x16 grid, so
## the app ships no icon image files and icons stay crisp at any UI scale.


static func draw(ci: CanvasItem, icon: String, rect: Rect2, color: Color) -> void:
	var s := minf(rect.size.x, rect.size.y) / 16.0
	var o := rect.position + (rect.size - Vector2(16, 16) * s) * 0.5
	var w := 1.25 * s
	var p := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * s
	match icon:
		"move":
			var pts := PackedVector2Array([p.call(4, 2), p.call(4, 13.5), p.call(6.9, 10.8), p.call(9, 15), p.call(10.8, 14.1), p.call(8.7, 10), p.call(12.5, 10)])
			ci.draw_colored_polygon(pts, color)
		"hand":
			for x in [5.0, 7.5, 10.0]:
				ci.draw_line(p.call(x, 3.5), p.call(x, 9.0), color, w, true)
			ci.draw_line(p.call(12.5, 6.0), p.call(12.5, 10.0), color, w, true)
			ci.draw_line(p.call(2.8, 8.2), p.call(5.0, 11.0), color, w, true)
			var palm := PackedVector2Array([p.call(5, 11), p.call(5.8, 13.6), p.call(7.5, 14.8), p.call(10.5, 14.8), p.call(12.5, 12.5), p.call(12.5, 10)])
			ci.draw_polyline(palm, color, w, true)
		"scale":
			# A small box growing into a bigger one, with an arrow across.
			_stroke_rect(ci, Rect2(p.call(2.5, 8.5), Vector2(5, 5) * s), color, w)
			ci.draw_polyline(PackedVector2Array([p.call(2.5, 6), p.call(2.5, 2.5), p.call(13.5, 2.5), p.call(13.5, 13.5), p.call(10, 13.5)]), color, w, true)
			ci.draw_line(p.call(7, 9), p.call(11, 5), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(8, 5), p.call(11, 5), p.call(11, 8)]), color, w, true)
		"rect":
			_stroke_rect(ci, Rect2(p.call(3, 3), Vector2(10, 10) * s), color, w)
		"ellipse":
			ci.draw_arc(p.call(8, 8), 5.5 * s, 0.0, TAU, 40, color, w, true)
		"line":
			ci.draw_line(p.call(3, 13), p.call(13, 3), color, w, true)
		"arrow":
			ci.draw_line(p.call(3, 13), p.call(12.5, 3.5), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(7, 3.5), p.call(12.5, 3.5), p.call(12.5, 9)]), color, w, true)
		"polygon":
			var tri := PackedVector2Array([p.call(8, 2.8), p.call(13.5, 12.8), p.call(2.5, 12.8), p.call(8, 2.8)])
			ci.draw_polyline(tri, color, w, true)
		"star":
			var star := DesignNode.regular_vertices(true, 5, 0.45)
			var pts := PackedVector2Array()
			for v in star:
				pts.append(p.call(8, 8.6) + v * 6.0 * s)
			pts.append(pts[0])
			ci.draw_polyline(pts, color, w, true)
		"point_count":
			# A small hexagon with a dot at each corner.
			var hex := DesignNode.regular_vertices(false, 6, 1.0)
			var ring := PackedVector2Array()
			for v in hex:
				ring.append(p.call(8, 8) + v * 5.0 * s)
				ci.draw_circle(ring[ring.size() - 1], 1.1 * s, color)
			ring.append(ring[0])
			ci.draw_polyline(ring, color, 0.8 * s, true)
		"star_ratio":
			# Outer and inner circles with a star corner between them.
			ci.draw_arc(p.call(8, 8), 6.0 * s, 0.0, TAU, 32, color, 0.8 * s, true)
			ci.draw_arc(p.call(8, 8), 2.6 * s, 0.0, TAU, 24, color, 0.8 * s, true)
			ci.draw_polyline(PackedVector2Array([p.call(5.6, 6.6), p.call(8, 2), p.call(10.4, 6.6)]), color, w, true)
		"swap":
			ci.draw_line(p.call(3, 5.5), p.call(13, 5.5), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(10.5, 3), p.call(13, 5.5), p.call(10.5, 8)]), color, w, true)
			ci.draw_line(p.call(3, 10.5), p.call(13, 10.5), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(5.5, 8), p.call(3, 10.5), p.call(5.5, 13)]), color, w, true)
		"pen":
			# Nib: a pointed shield with a slit and a hole.
			var nib := PackedVector2Array([p.call(8, 14), p.call(4, 8.5), p.call(5.5, 4.5), p.call(10.5, 4.5), p.call(12, 8.5), p.call(8, 14)])
			ci.draw_polyline(nib, color, w, true)
			ci.draw_line(p.call(8, 14), p.call(8, 9.8), color, w, true)
			ci.draw_arc(p.call(8, 8.6), 1.1 * s, 0.0, TAU, 12, color, w, true)
			ci.draw_line(p.call(5.5, 2.2), p.call(10.5, 2.2), color, w, true)
		"pencil":
			var body := PackedVector2Array([p.call(2.5, 13.5), p.call(3.3, 10.4), p.call(11, 2.7), p.call(13.3, 5), p.call(5.6, 12.7), p.call(2.5, 13.5)])
			ci.draw_polyline(body, color, w, true)
			ci.draw_line(p.call(9.6, 4.1), p.call(11.9, 6.4), color, w, true)
		"vector":
			# A curve between two square end points.
			var curve := PackedVector2Array()
			for i in 13:
				var t := i / 12.0
				var u := 1.0 - t
				var q: Vector2 = Vector2(3, 12) * (u * u * u) + Vector2(4, 3) * (3 * u * u * t) + Vector2(12, 13) * (3 * u * t * t) + Vector2(13, 4) * (t * t * t)
				curve.append(p.call(q.x, q.y))
			ci.draw_polyline(curve, color, w, true)
			ci.draw_rect(Rect2(p.call(1.5, 10.5), Vector2(3, 3) * s), color)
			ci.draw_rect(Rect2(p.call(11.5, 2.5), Vector2(3, 3) * s), color)
		"chevron_right":
			ci.draw_polyline(PackedVector2Array([p.call(6.5, 5), p.call(9.5, 8), p.call(6.5, 11)]), color, w, true)
		"frame":
			# Four corner brackets around a small dot, like a viewfinder.
			for c in [Vector2(3, 3), Vector2(13, 3), Vector2(13, 13), Vector2(3, 13)]:
				var inward := Vector2(signf(8.0 - c.x), signf(8.0 - c.y)) * 3.5
				ci.draw_polyline(PackedVector2Array([p.call(c.x + inward.x, c.y), p.call(c.x, c.y), p.call(c.x, c.y + inward.y)]), color, w, true)
			ci.draw_circle(p.call(8, 8), 1.4 * s, color)
		"group":
			# Two overlapping squares joined by a bracket.
			_stroke_rect(ci, Rect2(p.call(2.5, 2.5), Vector2(7, 7) * s), color, w)
			_stroke_rect(ci, Rect2(p.call(6.5, 6.5), Vector2(7, 7) * s), color, w)
		"boolean_union", "boolean_subtract", "boolean_intersect", "boolean_exclude":
			# A square and a circle combined: the result filled, the parts
			# it leaves out as faint outlines.
			var shapes := _boolean_shapes(icon.trim_prefix("boolean_"))
			var xf := Transform2D(0.0, Vector2(s, s), 0.0, o)
			for poly in shapes["fills"]:
				ci.draw_colored_polygon(xf * poly, color)
			for ring in shapes["rings"]:
				var closed: PackedVector2Array = xf * ring
				closed.append(closed[0])
				ci.draw_polyline(closed, color, w * 0.8, true)
			for ring in shapes["parts"]:
				var closed: PackedVector2Array = xf * ring
				closed.append(closed[0])
				ci.draw_polyline(closed, Color(color, color.a * 0.45), w * 0.7, true)
		"flatten":
			# A curve with square points, pressed flat onto a base line.
			ci.draw_polyline(PackedVector2Array([p.call(3, 9), p.call(6, 4.5), p.call(10, 4.5), p.call(13, 9)]), color, w, true)
			for q in [Vector2(3, 9), Vector2(13, 9)]:
				ci.draw_rect(Rect2(p.call(q.x - 1.3, q.y - 1.3), Vector2(2.6, 2.6) * s), color)
			ci.draw_line(p.call(2.5, 12.5), p.call(13.5, 12.5), color, w, true)
		"chevron_down":
			ci.draw_polyline(PackedVector2Array([p.call(5, 6.5), p.call(8, 9.5), p.call(11, 6.5)]), color, w, true)
		"chevron_right":
			ci.draw_polyline(PackedVector2Array([p.call(6.5, 5), p.call(9.5, 8), p.call(6.5, 11)]), color, w, true)
		"plus":
			ci.draw_line(p.call(8, 3.5), p.call(8, 12.5), color, w, true)
			ci.draw_line(p.call(3.5, 8), p.call(12.5, 8), color, w, true)
		"minus":
			ci.draw_line(p.call(3.5, 8), p.call(12.5, 8), color, w, true)
		"blend":
			# A drop, half filled.
			var drop := PackedVector2Array()
			for i in 25:
				var a := PI * 0.75 + (PI * 1.5) * i / 24.0
				drop.append(p.call(8, 9.5) + Vector2(cos(a), sin(a)) * 4.2 * s)
			drop.insert(0, p.call(8, 2.5))
			drop.append(p.call(8, 2.5))
			ci.draw_polyline(drop, color, w, true)
			var half := PackedVector2Array([p.call(8, 9.5)])
			for i in 13:
				var a := PI * 0.75 + (PI * 0.75) * i / 12.0
				half.append(p.call(8, 9.5) + Vector2(cos(a), sin(a)) * 4.2 * s)
			ci.draw_colored_polygon(half, color)
		"paint_solid":
			ci.draw_rect(Rect2(p.call(3, 3), Vector2(10, 10) * s), color)
		"paint_gradient":
			_stroke_rect(ci, Rect2(p.call(3, 3), Vector2(10, 10) * s), color, w)
			for i in 4:
				ci.draw_rect(Rect2(p.call(3, 3 + i * 2.5), Vector2(10, 2.5) * s), Color(color, 0.85 - i * 0.25))
		"flip":
			ci.draw_line(p.call(2.5, 6), p.call(13.5, 6), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(11, 3.5), p.call(13.5, 6), p.call(11, 8.5)]), color, w, true)
			ci.draw_line(p.call(2.5, 10.5), p.call(13.5, 10.5), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(5, 8), p.call(2.5, 10.5), p.call(5, 13)]), color, w, true)
		"rotate":
			ci.draw_arc(p.call(8, 8.5), 4.8 * s, -PI * 0.35, PI * 1.35, 24, color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(9.6, 2.3), p.call(12.3, 4.3), p.call(10.2, 6.8)]), color, w, true)
		"grip":
			for gx in [6.0, 10.0]:
				for gy in [4.5, 8.0, 11.5]:
					ci.draw_circle(p.call(gx, gy), 1.0 * s, color)
		"eye", "eye_off":
			var upper := PackedVector2Array()
			var lower := PackedVector2Array()
			for i in 13:
				var t := i / 12.0
				var x := 1.5 + 13.0 * t
				var dy := 4.2 * sin(PI * t)
				upper.append(p.call(x, 8.0 - dy))
				lower.append(p.call(x, 8.0 + dy))
			ci.draw_polyline(upper, color, w, true)
			ci.draw_polyline(lower, color, w, true)
			ci.draw_circle(p.call(8, 8), 1.9 * s, color)
			if icon == "eye_off":
				ci.draw_line(p.call(2.5, 13.5), p.call(13.5, 2.5), color, w, true)
		"lock", "unlock":
			ci.draw_rect(Rect2(p.call(4, 7.5), Vector2(8, 6.5) * s), color)
			if icon == "lock":
				ci.draw_arc(p.call(8, 7.5), 2.8 * s, PI, TAU, 16, color, w, true)
			else:
				ci.draw_arc(p.call(10.5, 5.2), 2.8 * s, PI, TAU, 16, color, w, true)
				ci.draw_line(p.call(13.3, 5.2), p.call(13.3, 7.5), color, w, true)
		"menu":
			# The app's own mark: a square and a circle overlapping.
			_stroke_rect(ci, Rect2(p.call(2.5, 2.5), Vector2(7.5, 7.5) * s), color, w)
			ci.draw_circle(p.call(10.5, 10.5), 3.6 * s, color)
		"opacity":
			ci.draw_arc(p.call(8, 8), 5.0 * s, 0.0, TAU, 32, color, w, true)
			var half := PackedVector2Array()
			for i in 17:
				var a := -PI * 0.5 + PI * i / 16.0
				half.append(p.call(8, 8) + Vector2(cos(a), sin(a)) * 5.0 * s)
			ci.draw_colored_polygon(half, color)
		"radius":
			ci.draw_line(p.call(3.5, 13), p.call(3.5, 8), color, w, true)
			ci.draw_arc(p.call(8.5, 8), 5.0 * s, PI, PI * 1.5, 12, color, w, true)
			ci.draw_line(p.call(8.5, 3), p.call(13, 3), color, w, true)
		"image":
			_stroke_rect(ci, Rect2(p.call(2.5, 3.5), Vector2(11, 9) * s), color, w)
			ci.draw_circle(p.call(10.5, 6.3), 1.2 * s, color)
			ci.draw_polyline(PackedVector2Array([p.call(2.5, 11.5), p.call(6, 7.8), p.call(9, 10.5), p.call(10.5, 9.2), p.call(13.5, 11.8)]), color, w, true)
		"rotate":
			ci.draw_arc(p.call(8, 8.5), 4.8 * s, -PI * 0.9, PI * 0.65, 24, color, w, true)
			var tip: Vector2 = p.call(8, 8.5) + Vector2.from_angle(-PI * 0.9) * 4.8 * s
			ci.draw_colored_polygon(PackedVector2Array([tip + Vector2(-2.4, -0.4) * s, tip + Vector2(1.6, -2.6) * s, tip + Vector2(1.2, 1.8) * s]), color)
		"tile_scale":
			for gx in 2:
				for gy in 2:
					_stroke_rect(ci, Rect2(p.call(3 + gx * 5.5, 3 + gy * 5.5), Vector2(4.5, 4.5) * s), color, w * 0.9)
		"text":
			ci.draw_line(p.call(3.5, 3.5), p.call(12.5, 3.5), color, w, true)
			ci.draw_line(p.call(8, 3.5), p.call(8, 13), color, w, true)
			ci.draw_line(p.call(6.2, 13), p.call(9.8, 13), color, w, true)
		"align_left", "align_center", "align_right", "align_justify":
			var widths := [10.0, 6.5, 10.0, 6.5] if icon != "align_justify" else [10.0, 10.0, 10.0, 6.5]
			for i in 4:
				var lw: float = widths[i]
				var x0 := 3.0
				if icon == "align_center":
					x0 = 8.0 - lw * 0.5
				elif icon == "align_right":
					x0 = 13.0 - lw
				var y := 4.0 + i * 2.7
				ci.draw_line(p.call(x0, y), p.call(x0 + lw, y), color, w, true)
		"align_top", "align_middle", "align_bottom":
			var y_edge: float = {"align_top": 3.0, "align_middle": 8.0, "align_bottom": 13.0}[icon]
			if icon != "align_middle":
				ci.draw_line(p.call(3, y_edge), p.call(13, y_edge), color, w, true)
			var dir := 1.0 if icon == "align_top" else -1.0
			if icon == "align_middle":
				ci.draw_line(p.call(8, 2.5), p.call(8, 5.8), color, w, true)
				ci.draw_line(p.call(8, 13.5), p.call(8, 10.2), color, w, true)
				ci.draw_line(p.call(4, 8), p.call(12, 8), color, w, true)
			else:
				ci.draw_line(p.call(8, y_edge + 2.0 * dir), p.call(8, y_edge + 10.0 * dir), color, w, true)
				ci.draw_polyline(PackedVector2Array([p.call(5.5, y_edge + 4.5 * dir), p.call(8, y_edge + 2.0 * dir), p.call(10.5, y_edge + 4.5 * dir)]), color, w, true)
		"auto_width":
			ci.draw_line(p.call(2, 8), p.call(14, 8), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(4.5, 5.5), p.call(2, 8), p.call(4.5, 10.5)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(11.5, 5.5), p.call(14, 8), p.call(11.5, 10.5)]), color, w, true)
		"auto_height":
			ci.draw_line(p.call(8, 2), p.call(8, 14), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(5.5, 4.5), p.call(8, 2), p.call(10.5, 4.5)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(5.5, 11.5), p.call(8, 14), p.call(10.5, 11.5)]), color, w, true)
		"fixed_size":
			_stroke_rect(ci, Rect2(p.call(3, 3), Vector2(10, 10) * s), color, w)
			ci.draw_line(p.call(5.5, 6.5), p.call(10.5, 6.5), color, w, true)
			ci.draw_line(p.call(5.5, 9.5), p.call(9, 9.5), color, w, true)
		"line_height":
			ci.draw_line(p.call(2.5, 2.5), p.call(13.5, 2.5), color, w, true)
			ci.draw_line(p.call(2.5, 13.5), p.call(13.5, 13.5), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(5, 11.5), p.call(8, 4.5), p.call(11, 11.5)]), color, w, true)
			ci.draw_line(p.call(6.2, 9), p.call(9.8, 9), color, w, true)
		"letter_spacing":
			ci.draw_line(p.call(2.5, 3), p.call(2.5, 13), color, w, true)
			ci.draw_line(p.call(13.5, 3), p.call(13.5, 13), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(5, 12), p.call(8, 4.5), p.call(11, 12)]), color, w, true)
			ci.draw_line(p.call(6.2, 9.5), p.call(9.8, 9.5), color, w, true)
		"stroke_width":
			ci.draw_line(p.call(3, 4), p.call(13, 4), color, 0.8 * s, true)
			ci.draw_line(p.call(3, 8), p.call(13, 8), color, 1.6 * s, true)
			ci.draw_line(p.call(3, 12.5), p.call(13, 12.5), color, 2.6 * s, true)

		"rotation":
			# An angle: two rays from a corner with an arc between them.
			ci.draw_polyline(PackedVector2Array([p.call(13, 3.5), p.call(3, 12.5), p.call(13.5, 12.5)]), color, w, true)
			ci.draw_arc(p.call(3, 12.5), 6.0 * s, -PI * 0.23, 0.0, 10, color, w, true)
		"rotate_90":
			# Three quarters of a circle turning clockwise, ending in an arrow head.
			ci.draw_arc(p.call(8, 8.5), 4.5 * s, -PI * 0.5, PI, 24, color, w, true)
			ci.draw_colored_polygon(PackedVector2Array([p.call(3.5, 5.0), p.call(5.7, 9.0), p.call(1.3, 9.0)]), color)
		"flip_horizontal", "flip_vertical":
			# Two mirrored triangles either side of a dashed axis.
			var tri_a := [Vector2(7, 3.5), Vector2(7, 12.5), Vector2(2.5, 12.5)]
			var tri_b := [Vector2(9, 3.5), Vector2(9, 12.5), Vector2(13.5, 12.5)]
			var axis := [Vector2(8, 1.5), Vector2(8, 14.5)]
			var map := func(v: Vector2) -> Vector2:
				return p.call(v.x, v.y) if icon == "flip_horizontal" else p.call(v.y, v.x)
			var a := PackedVector2Array(tri_a.map(map))
			a.append(a[0])
			ci.draw_polyline(a, color, w, true)
			ci.draw_colored_polygon(PackedVector2Array(tri_b.map(map)), color)
			ci.draw_dashed_line(map.call(axis[0]), map.call(axis[1]), color, 0.9 * s, 1.6 * s)
		"align_left", "align_hcenter", "align_right":
			var x: float = {"align_left": 3.0, "align_hcenter": 8.0, "align_right": 13.0}[icon]
			ci.draw_line(p.call(x, 2.5), p.call(x, 13.5), color, w, true)
			var long_x: float = {"align_left": 4.5, "align_hcenter": 3.5, "align_right": 3.0}[icon]
			var short_x: float = {"align_left": 4.5, "align_hcenter": 5.5, "align_right": 7.0}[icon]
			ci.draw_rect(Rect2(p.call(long_x, 4), Vector2(8.5 if icon != "align_hcenter" else 9.0, 2.6) * s), color)
			ci.draw_rect(Rect2(p.call(short_x, 9.4), Vector2(4.5 if icon != "align_hcenter" else 5.0, 2.6) * s), color)
		"align_top", "align_vcenter", "align_bottom":
			var y: float = {"align_top": 3.0, "align_vcenter": 8.0, "align_bottom": 13.0}[icon]
			ci.draw_line(p.call(2.5, y), p.call(13.5, y), color, w, true)
			var long_y: float = {"align_top": 4.5, "align_vcenter": 3.5, "align_bottom": 3.0}[icon]
			var short_y: float = {"align_top": 4.5, "align_vcenter": 5.5, "align_bottom": 7.0}[icon]
			ci.draw_rect(Rect2(p.call(4, long_y), Vector2(2.6, 8.5 if icon != "align_vcenter" else 9.0) * s), color)
			ci.draw_rect(Rect2(p.call(9.4, short_y), Vector2(2.6, 4.5 if icon != "align_vcenter" else 5.0) * s), color)
		"sidebar":
			_stroke_rect(ci, Rect2(p.call(2.5, 3), Vector2(11, 10) * s), color, w)
			ci.draw_line(p.call(6.5, 3), p.call(6.5, 13), color, w, true)
		"layers":
			ci.draw_polyline(PackedVector2Array([p.call(2.5, 5.5), p.call(8, 3), p.call(13.5, 5.5), p.call(8, 8), p.call(2.5, 5.5)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(2.5, 8.5), p.call(8, 11), p.call(13.5, 8.5)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(2.5, 11.5), p.call(8, 14), p.call(13.5, 11.5)]), color, w, true)
		"search":
			ci.draw_arc(p.call(7, 7), 4.2 * s, 0.0, TAU, 28, color, w, true)
			ci.draw_line(p.call(10.1, 10.1), p.call(13.5, 13.5), color, w * 1.2, true)
		"actions":
			for c in [Vector2(5, 5), Vector2(11, 5), Vector2(5, 11)]:
				ci.draw_arc(p.call(c.x, c.y), 2.4 * s, 0.0, TAU, 20, color, w, true)
			ci.draw_line(p.call(11, 8.2), p.call(11, 13.8), color, w, true)
			ci.draw_line(p.call(8.2, 11), p.call(13.8, 11), color, w, true)
		"link", "unlink":
			_stroke_round(ci, Rect2(p.call(2.5, 5.5), Vector2(6, 5) * s), color, w)
			_stroke_round(ci, Rect2(p.call(7.5, 5.5), Vector2(6, 5) * s), color, w)
			if icon == "unlink":
				ci.draw_line(p.call(3, 14), p.call(13, 2), color, w, true)
		"ruler":
			_stroke_rect(ci, Rect2(p.call(2, 5), Vector2(12, 6) * s), color, w)
			for xx in [5.0, 8.0, 11.0]:
				ci.draw_line(p.call(xx, 5), p.call(xx, 7.5), color, w, true)
		"home":
			ci.draw_polyline(PackedVector2Array([p.call(2.5, 7.5), p.call(8, 2.8), p.call(13.5, 7.5)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(4, 6.5), p.call(4, 13.5), p.call(12, 13.5), p.call(12, 6.5)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(6.7, 13.5), p.call(6.7, 9.7), p.call(9.3, 9.7), p.call(9.3, 13.5)]), color, w, true)
		"file":
			_stroke_round(ci, Rect2(p.call(3, 3), Vector2(10, 10) * s), color, w, 2.5 * s)
			ci.draw_circle(p.call(10, 6), 1.3 * s, color)
			ci.draw_line(p.call(5.5, 10.5), p.call(8.5, 7.8), color, w, true)
		"grid_grid":
			_stroke_round(ci, Rect2(p.call(2.5, 2.5), Vector2(11, 11) * s), color, w, 1.5 * s)
			for v in [6.2, 9.8]:
				ci.draw_line(p.call(v, 2.5), p.call(v, 13.5), color, w * 0.8, true)
				ci.draw_line(p.call(2.5, v), p.call(13.5, v), color, w * 0.8, true)
		"grid_columns":
			_stroke_round(ci, Rect2(p.call(2.5, 2.5), Vector2(11, 11) * s), color, w, 1.5 * s)
			for x in [4.6, 8.0, 11.4]:
				ci.draw_rect(Rect2(p.call(x - 0.9, 4.5), Vector2(1.8, 7) * s), Color(color, 0.55))
		"grid_rows":
			_stroke_round(ci, Rect2(p.call(2.5, 2.5), Vector2(11, 11) * s), color, w, 1.5 * s)
			for y in [4.6, 8.0, 11.4]:
				ci.draw_rect(Rect2(p.call(4.5, y - 0.9), Vector2(7, 1.8) * s), Color(color, 0.55))
		"fx_drop_shadow":
			ci.draw_rect(Rect2(p.call(5, 5), Vector2(8.5, 8.5) * s), Color(color, 0.35))
			_stroke_round(ci, Rect2(p.call(2.5, 2.5), Vector2(8.5, 8.5) * s), color, w, 1.5 * s)
		"fx_inner_shadow":
			_stroke_round(ci, Rect2(p.call(2.5, 2.5), Vector2(11, 11) * s), color, w, 2.0 * s)
			ci.draw_polyline(PackedVector2Array([p.call(5, 11), p.call(5, 5), p.call(11, 5)]), Color(color, 0.45), 2.0 * s, true)
		"fx_layer_blur", "fx_blur_amount":
			ci.draw_circle(p.call(8, 8), 2.6 * s, color)
			for i in 8:
				var a := TAU * i / 8.0
				ci.draw_circle(p.call(8, 8) + Vector2(cos(a), sin(a)) * 5.4 * s, 0.9 * s, Color(color, 0.6))
		"fx_background_blur":
			_stroke_round(ci, Rect2(p.call(2.5, 2.5), Vector2(11, 11) * s), color, w, 2.0 * s)
			for yy in [5.5, 8.0, 10.5]:
				for xx in [5.5, 8.0, 10.5]:
					ci.draw_circle(p.call(xx, yy), 0.8 * s, Color(color, 0.6))
		"fx_spread":
			_stroke_round(ci, Rect2(p.call(5.5, 5.5), Vector2(5, 5) * s), color, w, 1.0 * s)
			for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				ci.draw_line(p.call(8, 8) + d * 4.0 * s, p.call(8, 8) + d * 5.8 * s, color, w, true)
		"auto_layout":
			# Two stacked bars inside a frame corner bracket.
			ci.draw_rect(Rect2(p.call(4, 4), Vector2(8, 3) * s), color, false, w)
			ci.draw_rect(Rect2(p.call(4, 9), Vector2(8, 3) * s), color, false, w)
			ci.draw_polyline(PackedVector2Array([p.call(2, 5), p.call(2, 2), p.call(5, 2)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(14, 11), p.call(14, 14), p.call(11, 14)]), color, w, true)
		"layout_vertical":
			ci.draw_rect(Rect2(p.call(4, 2.5), Vector2(8, 4) * s), color, false, w)
			ci.draw_rect(Rect2(p.call(4, 9.5), Vector2(8, 4) * s), color, false, w)
		"layout_horizontal":
			ci.draw_rect(Rect2(p.call(2.5, 4), Vector2(4, 8) * s), color, false, w)
			ci.draw_rect(Rect2(p.call(9.5, 4), Vector2(4, 8) * s), color, false, w)
		"layout_wrap":
			for q in [Vector2(2.5, 2.5), Vector2(9.5, 2.5), Vector2(2.5, 9.5)]:
				ci.draw_rect(Rect2(p.call(q.x, q.y), Vector2(4, 4) * s), color, false, w)
			ci.draw_polyline(PackedVector2Array([p.call(11.5, 8.5), p.call(11.5, 13.5), p.call(9.5, 11.5)]), color, w, true)
		"gap_h", "gap_v":
			# Two blocks with a measured space between them.
			var pts := [[Vector2(2, 3), Vector2(2, 13)], [Vector2(14, 3), Vector2(14, 13)], [Vector2(5, 8), Vector2(11, 8)]]
			for seg in pts:
				var a: Vector2 = seg[0]
				var b: Vector2 = seg[1]
				if icon == "gap_v":
					a = Vector2(a.y, a.x)
					b = Vector2(b.y, b.x)
				ci.draw_line(p.call(a.x, a.y), p.call(b.x, b.y), color, w, true)
		"gap_auto":
			ci.draw_line(p.call(2, 4), p.call(2, 12), color, w, true)
			ci.draw_line(p.call(14, 4), p.call(14, 12), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(6, 6), p.call(4, 8), p.call(6, 10)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(10, 6), p.call(12, 8), p.call(10, 10)]), color, w, true)
			ci.draw_line(p.call(4, 8), p.call(12, 8), color, w, true)
		"gap_auto_v":
			ci.draw_line(p.call(4, 2), p.call(12, 2), color, w, true)
			ci.draw_line(p.call(4, 14), p.call(12, 14), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(6, 6), p.call(8, 4), p.call(10, 6)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(6, 10), p.call(8, 12), p.call(10, 10)]), color, w, true)
			ci.draw_line(p.call(8, 4), p.call(8, 12), color, w, true)
		"padding_h", "padding_v", "padding_left", "padding_top", "padding_right", "padding_bottom":
			# A box with the padded sides drawn solid.
			_stroke_rect(ci, Rect2(p.call(3, 3), Vector2(10, 10) * s), Color(color, 0.45), w * 0.8)
			var sides: Array = {"padding_h": ["l", "r"], "padding_v": ["t", "b"], "padding_left": ["l"], "padding_top": ["t"],
				"padding_right": ["r"], "padding_bottom": ["b"]}[icon]
			for side in sides:
				match side:
					"l":
						ci.draw_line(p.call(3, 3), p.call(3, 13), color, w * 1.6, true)
					"r":
						ci.draw_line(p.call(13, 3), p.call(13, 13), color, w * 1.6, true)
					"t":
						ci.draw_line(p.call(3, 3), p.call(13, 3), color, w * 1.6, true)
					"b":
						ci.draw_line(p.call(3, 13), p.call(13, 13), color, w * 1.6, true)
		"padding_sides":
			_stroke_rect(ci, Rect2(p.call(3, 3), Vector2(10, 10) * s), Color(color, 0.45), w * 0.8)
			for q in [[Vector2(3, 6), Vector2(3, 10)], [Vector2(13, 6), Vector2(13, 10)], [Vector2(6, 3), Vector2(10, 3)], [Vector2(6, 13), Vector2(10, 13)]]:
				ci.draw_line(p.call(q[0].x, q[0].y), p.call(q[1].x, q[1].y), color, w * 1.6, true)
		"absolute":
			# A dashed frame with a solid block pinned in its corner.
			for i in 4:
				var t := i / 4.0
				ci.draw_line(p.call(2 + 12 * t, 2), p.call(2 + 12 * t + 1.6, 2), color, w, true)
				ci.draw_line(p.call(2 + 12 * t, 14), p.call(2 + 12 * t + 1.6, 14), color, w, true)
				ci.draw_line(p.call(2, 2 + 12 * t), p.call(2, 2 + 12 * t + 1.6), color, w, true)
				ci.draw_line(p.call(14, 2 + 12 * t), p.call(14, 2 + 12 * t + 1.6), color, w, true)
			ci.draw_rect(Rect2(p.call(8, 8), Vector2(4, 4) * s), color)
		"section":
			# A box with a title tab along the top-left of its inside.
			_stroke_rect(ci, Rect2(p.call(2.5, 2.5), Vector2(11, 11) * s), color, w)
			ci.draw_rect(Rect2(p.call(4.5, 4.5), Vector2(5, 2) * s), color)
		"slice":
			# A blade cutting across a dashed box.
			for i in 4:
				var t := i / 4.0
				ci.draw_line(p.call(2.5 + 11 * t, 2.5), p.call(2.5 + 11 * t + 1.5, 2.5), color, w * 0.8, true)
				ci.draw_line(p.call(2.5 + 11 * t, 13.5), p.call(2.5 + 11 * t + 1.5, 13.5), color, w * 0.8, true)
				ci.draw_line(p.call(2.5, 2.5 + 11 * t), p.call(2.5, 2.5 + 11 * t + 1.5), color, w * 0.8, true)
				ci.draw_line(p.call(13.5, 2.5 + 11 * t), p.call(13.5, 2.5 + 11 * t + 1.5), color, w * 0.8, true)
			ci.draw_colored_polygon(PackedVector2Array([p.call(5, 11), p.call(10.5, 5.5), p.call(12, 4), p.call(11.2, 6.6), p.call(6, 11.8)]), color)
		"mask":
			# A square window with a disc half shown through it.
			_stroke_rect(ci, Rect2(p.call(2.5, 2.5), Vector2(11, 11) * s), color, w)
			var disc := PackedVector2Array([p.call(8, 8)])
			for i in 13:
				var a := PI * 0.5 + PI * i / 12.0
				disc.append(p.call(8, 8) + Vector2(cos(a), sin(a)) * 3.6 * s)
			ci.draw_colored_polygon(disc, color)
			ci.draw_arc(p.call(8, 8), 3.6 * s, -PI * 0.5, PI * 0.5, 12, color, w * 0.8, true)
		"component":
			# A diamond outline holding a smaller solid diamond.
			var outer := PackedVector2Array([p.call(8, 1.8), p.call(14.2, 8), p.call(8, 14.2), p.call(1.8, 8), p.call(8, 1.8)])
			ci.draw_polyline(outer, color, w, true)
			ci.draw_colored_polygon(PackedVector2Array([p.call(8, 5.2), p.call(10.8, 8), p.call(8, 10.8), p.call(5.2, 8)]), color)
		"component_set":
			# Four small solid diamonds in a square.
			for c in [Vector2(8, 3.6), Vector2(12.4, 8), Vector2(8, 12.4), Vector2(3.6, 8)]:
				var q := PackedVector2Array([p.call(c.x, c.y - 2.4), p.call(c.x + 2.4, c.y), p.call(c.x, c.y + 2.4), p.call(c.x - 2.4, c.y)])
				ci.draw_colored_polygon(q, color)
		"prop_variant":
			# A diamond outline split by a line, for variant properties.
			ci.draw_polyline(PackedVector2Array([p.call(8, 2.5), p.call(13.5, 8), p.call(8, 13.5), p.call(2.5, 8), p.call(8, 2.5)]), color, w, true)
			ci.draw_line(p.call(5.2, 8), p.call(10.8, 8), color, w, true)
		"prop_boolean":
			# A switch: a rounded track with a knob on its right.
			_stroke_round(ci, Rect2(p.call(1.5, 4.5), Vector2(13, 7) * s), color, w, 3.5 * s)
			ci.draw_circle(p.call(11, 8), 2.0 * s, color)
		"bind_prop":
			# A small diamond with a link line, for applying a property.
			ci.draw_polyline(PackedVector2Array([p.call(10.5, 2.5), p.call(14, 6), p.call(10.5, 9.5), p.call(7, 6), p.call(10.5, 2.5)]), color, w, true)
			ci.draw_line(p.call(2.5, 13.5), p.call(8.2, 7.8), color, w, true)
		"instance":
			# A single diamond outline.
			var d := PackedVector2Array([p.call(8, 2.5), p.call(13.5, 8), p.call(8, 13.5), p.call(2.5, 8), p.call(8, 2.5)])
			ci.draw_polyline(d, color, w, true)
		"assets":
			# A 2 x 2 set of pieces: square, circle, triangle and a diamond.
			_stroke_round(ci, Rect2(p.call(2.5, 2.5), Vector2(4.5, 4.5) * s), color, w, 1.2 * s)
			ci.draw_arc(p.call(11.25, 4.75), 2.4 * s, 0.0, TAU, 20, color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(4.75, 9.2), p.call(7.2, 13.5), p.call(2.3, 13.5), p.call(4.75, 9.2)]), color, w, true)
			ci.draw_colored_polygon(PackedVector2Array([p.call(11.25, 8.8), p.call(13.7, 11.25), p.call(11.25, 13.7), p.call(8.8, 11.25)]), color)
		"folder":
			ci.draw_polyline(PackedVector2Array([p.call(2, 12.5), p.call(2, 3.5), p.call(6, 3.5), p.call(7.5, 5), p.call(14, 5), p.call(14, 12.5), p.call(2, 12.5)]), color, w, true)
			ci.draw_line(p.call(2, 7.2), p.call(14, 7.2), color, w * 0.8, true)
		"go_to_main":
			# An arrow pointing into a diamond.
			ci.draw_polyline(PackedVector2Array([p.call(10, 4), p.call(14, 8), p.call(10, 12), p.call(6, 8), p.call(10, 4)]), color, w, true)
			ci.draw_line(p.call(1.5, 8), p.call(8, 8), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(5.5, 5.5), p.call(8, 8), p.call(5.5, 10.5)]), color, w, true)
		"reset":
			# An open circle with an arrow head at its start.
			ci.draw_arc(p.call(8, 8.5), 5.0 * s, -PI * 0.35, PI * 1.45, 28, color, w, true)
			var tip: Vector2 = p.call(8, 8.5) + Vector2(cos(-PI * 0.35), sin(-PI * 0.35)) * 5.0 * s
			ci.draw_polyline(PackedVector2Array([tip + Vector2(-3.2, -0.4) * s, tip, tip + Vector2(-0.2, 3.0) * s]), color, w, true)
		"history":
			# A clock face with a counter-clockwise arrow around it.
			ci.draw_arc(p.call(8, 8), 5.5 * s, -PI * 0.95, PI * 0.8, 32, color, w, true)
			var start: Vector2 = p.call(8, 8) + Vector2(cos(-PI * 0.95), sin(-PI * 0.95)) * 5.5 * s
			ci.draw_polyline(PackedVector2Array([start + Vector2(-0.6, -2.8) * s, start, start + Vector2(2.6, 0.4) * s]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(8, 5), p.call(8, 8.3), p.call(10.3, 9.6)]), color, w, true)
		"more":
			for x in [4.0, 8.0, 12.0]:
				ci.draw_circle(p.call(x, 8), 1.2 * s, color)
		"code":
			# Angle brackets around a slash, for Dev Mode and code.
			ci.draw_polyline(PackedVector2Array([p.call(5, 4.5), p.call(1.8, 8), p.call(5, 11.5)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(11, 4.5), p.call(14.2, 8), p.call(11, 11.5)]), color, w, true)
			ci.draw_line(p.call(9.2, 3.5), p.call(6.8, 12.5), color, w, true)
		"copy":
			# Two overlapping sheets.
			_stroke_round(ci, Rect2(p.call(5.5, 5.5), Vector2(8, 8.5) * s), color, w, 1.5 * s)
			ci.draw_polyline(PackedVector2Array([p.call(3, 10.5), p.call(2.5, 10.5), p.call(2.5, 2.5), p.call(10, 2.5), p.call(10, 3.2)]), color, w, true)
		"download":
			# An arrow down onto a tray.
			ci.draw_line(p.call(8, 2.5), p.call(8, 10), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(4.8, 7), p.call(8, 10.2), p.call(11.2, 7)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(2.5, 10.5), p.call(2.5, 13.5), p.call(13.5, 13.5), p.call(13.5, 10.5)]), color, w, true)
		"box_model":
			# Nested boxes.
			_stroke_rect(ci, Rect2(p.call(2, 2), Vector2(12, 12) * s), color, w)
			_stroke_rect(ci, Rect2(p.call(5, 5), Vector2(6, 6) * s), color, w)
		"close":
			ci.draw_line(p.call(4.5, 4.5), p.call(11.5, 11.5), color, w, true)
			ci.draw_line(p.call(11.5, 4.5), p.call(4.5, 11.5), color, w, true)
		"underline":
			ci.draw_polyline(PackedVector2Array([p.call(4.5, 2.5), p.call(4.5, 8), p.call(5.5, 10.2), p.call(8, 11), p.call(10.5, 10.2), p.call(11.5, 8), p.call(11.5, 2.5)]), color, w, true)
			ci.draw_line(p.call(3, 13.8), p.call(13, 13.8), color, w, true)
		"strikethrough":
			ci.draw_polyline(PackedVector2Array([p.call(11.5, 4), p.call(10, 2.8), p.call(8, 2.5), p.call(5.8, 3), p.call(4.8, 4.5), p.call(5.5, 6.2), p.call(8, 7.2)]), color, w, true)
			ci.draw_polyline(PackedVector2Array([p.call(10.2, 9.5), p.call(11, 11), p.call(10, 12.8), p.call(8, 13.3), p.call(5.8, 13), p.call(4.5, 11.8)]), color, w, true)
			ci.draw_line(p.call(2.5, 8.3), p.call(13.5, 8.3), color, w, true)
		"list_bullet", "list_number":
			for i in 3:
				var y := 4.0 + i * 4.0
				if icon == "list_bullet":
					ci.draw_circle(p.call(3.5, y), 1.1 * s, color)
				else:
					ci.draw_line(p.call(3.5, y - 1.6), p.call(3.5, y + 1.6), color, 0.9 * s, true)
				ci.draw_line(p.call(6.5, y), p.call(13.5, y), color, w, true)
		"type_settings":
			# Three sliders.
			for row in [[4.0, 10.0], [8.0, 5.0], [12.0, 9.0]]:
				ci.draw_line(p.call(2.5, row[0]), p.call(13.5, row[0]), color, 0.9 * s, true)
				ci.draw_circle(p.call(row[1], row[0]), 1.6 * s, color)
		"play":
			# A rounded play triangle.
			var tri := PackedVector2Array([p.call(5, 3), p.call(13, 8), p.call(5, 13)])
			ci.draw_colored_polygon(tri, color)
			ci.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), color, w * 0.8, true)
		"interaction":
			# A pointer tapping, with a small burst.
			ci.draw_line(p.call(8, 2.2), p.call(8, 4.2), color, w * 0.8, true)
			ci.draw_line(p.call(3.6, 4.0), p.call(5.0, 5.4), color, w * 0.8, true)
			ci.draw_line(p.call(12.4, 4.0), p.call(11.0, 5.4), color, w * 0.8, true)
			var hand := PackedVector2Array([p.call(6.5, 7), p.call(6.5, 14), p.call(8.4, 12.3), p.call(9.7, 15), p.call(11.1, 14.3), p.call(9.9, 11.6), p.call(12.4, 11.4), p.call(6.5, 7)])
			ci.draw_polyline(hand, color, w, true)
		"dir_left", "dir_right", "dir_up", "dir_down":
			var dir := {"dir_left": Vector2.LEFT, "dir_right": Vector2.RIGHT, "dir_up": Vector2.UP, "dir_down": Vector2.DOWN}[icon] as Vector2
			var side := Vector2(-dir.y, dir.x)
			var c := p.call(8, 8) as Vector2
			ci.draw_line(c - dir * 5.0 * s, c + dir * 5.0 * s, color, w, true)
			ci.draw_polyline(PackedVector2Array([c + dir * 1.0 * s + side * 4.0 * s, c + dir * 5.0 * s, c + dir * 1.0 * s - side * 4.0 * s]), color, w, true)
		"restart":
			ci.draw_arc(p.call(8, 8.5), 5.0 * s, -PI * 0.35, PI * 1.45, 28, color, w, true)
			var tip := p.call(8, 8.5) as Vector2 + Vector2(cos(-PI * 0.35), sin(-PI * 0.35)) * 5.0 * s
			ci.draw_colored_polygon(PackedVector2Array([tip + Vector2(-3.2, -1.6) * s, tip + Vector2(1.2, -3.6) * s, tip + Vector2(0.6, 1.6) * s]), color)
		"prototype":
			# Two screens joined by a connection.
			_stroke_round(ci, Rect2(p.call(1.5, 3), Vector2(5, 7) * s), color, w, 1.2 * s)
			_stroke_round(ci, Rect2(p.call(9.5, 6), Vector2(5, 7) * s), color, w, 1.2 * s)
			ci.draw_polyline(PackedVector2Array([p.call(6.5, 6), p.call(8, 6), p.call(8, 9.5), p.call(9.5, 9.5)]), color, w * 0.8, true)
		"styles":
			# Four dots in a square: reusable styles.
			for c in [Vector2(5, 5), Vector2(11, 5), Vector2(5, 11), Vector2(11, 11)]:
				ci.draw_circle(p.call(c.x, c.y), 1.6 * s, color)
		"variable":
			# A hexagon with a dot: a variable.
			var hexv := DesignNode.regular_vertices(false, 6, 1.0)
			var ring := PackedVector2Array()
			for v in hexv:
				ring.append(p.call(8, 8) + Vector2(v.y, v.x) * 5.6 * s)
			ring.append(ring[0])
			ci.draw_polyline(ring, color, w, true)
			ci.draw_circle(p.call(8, 8), 1.4 * s, color)
		"variable_modes":
			# A circle split into a filled and an empty half.
			ci.draw_arc(p.call(8, 8), 5.5 * s, 0.0, TAU, 32, color, w, true)
			var half := PackedVector2Array()
			for i in 17:
				var a := PI * 0.5 + PI * i / 16.0
				half.append(p.call(8, 8) + Vector2(cos(a), sin(a)) * 5.5 * s)
			ci.draw_colored_polygon(half, color)
		"var_color":
			ci.draw_circle(p.call(8, 8), 4.5 * s, color)
		"var_number":
			ci.draw_line(p.call(6.5, 3), p.call(5.5, 13), color, w, true)
			ci.draw_line(p.call(10.5, 3), p.call(9.5, 13), color, w, true)
			ci.draw_line(p.call(3, 6.2), p.call(13, 6.2), color, w, true)
			ci.draw_line(p.call(3, 9.8), p.call(13, 9.8), color, w, true)
		"var_string":
			ci.draw_line(p.call(3.5, 3.5), p.call(12.5, 3.5), color, w, true)
			ci.draw_line(p.call(8, 3.5), p.call(8, 13), color, w, true)
		"var_boolean":
			_stroke_round(ci, Rect2(p.call(2, 4.5), Vector2(12, 7) * s), color, w)
			ci.draw_circle(p.call(10.5, 8), 2.0 * s, color)
		"style_text":
			icon = "txt:Ag"
			draw(ci, icon, rect, color)
		"style_effect":
			ci.draw_rect(Rect2(p.call(4.5, 4.5), Vector2(9, 9) * s), Color(color, color.a * 0.35))
			_stroke_rect(ci, Rect2(p.call(2.5, 2.5), Vector2(9, 9) * s), color, w)
		"style_grid":
			_stroke_rect(ci, Rect2(p.call(2.5, 2.5), Vector2(11, 11) * s), color, w)
			for v in [6.17, 9.83]:
				ci.draw_line(p.call(v, 2.5), p.call(v, 13.5), Color(color, color.a * 0.6), w * 0.8, true)
				ci.draw_line(p.call(2.5, v), p.call(13.5, v), Color(color, color.a * 0.6), w * 0.8, true)
		_:
			if icon.begins_with("txt:"):
				# A short text label in place of a drawn icon ("txt:Aa").
				var label := icon.substr(4)
				var font := ThemeDB.fallback_font
				var fs := int(roundf(11.0 * s))
				var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var at := rect.position + Vector2((rect.size.x - tw) * 0.5, (rect.size.y + font.get_ascent(fs) - font.get_descent(fs)) * 0.5)
				ci.draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


static var _boolean_icon_cache := {}


## Shapes for a boolean icon on the 16x16 grid, worked out once per
## operation with the same code that combines layers.
static func _boolean_shapes(op: String) -> Dictionary:
	if not _boolean_icon_cache.has(op):
		var square := [ShapePaths.rect_path(Rect2(2.5, 2.5, 8, 8), 1.0)]
		var circle := [ShapePaths.ellipse_path(Rect2(6.5, 6.5, 7.5, 7.5))]
		var result := PathBoolean.combine([square, circle], op)
		var parts := []
		for ring in PathBoolean.flatten_paths(square + circle):
			parts.append(ring)
		_boolean_icon_cache[op] = {"fills": PathBoolean.fill_polygons(result["rings"]), "rings": result["rings"], "parts": parts}
	return _boolean_icon_cache[op]


static func _stroke_round(ci: CanvasItem, r: Rect2, color: Color, width: float, radius := -1.0) -> void:
	var rad := minf(r.size.x, r.size.y) * 0.5 if radius < 0.0 else radius
	var pts := PackedVector2Array()
	var centers := [r.position + Vector2(rad, rad), Vector2(r.end.x - rad, r.position.y + rad), r.end - Vector2(rad, rad), Vector2(r.position.x + rad, r.end.y - rad)]
	var starts := [PI, PI * 1.5, 0.0, PI * 0.5]
	for k in 4:
		for j in 7:
			var ang: float = starts[k] + PI * 0.5 * j / 6.0
			pts.append(centers[k] + Vector2(cos(ang), sin(ang)) * rad)
	pts.append(pts[0])
	ci.draw_polyline(pts, color, width, true)


static func _stroke_rect(ci: CanvasItem, r: Rect2, color: Color, width: float) -> void:
	var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position])
	ci.draw_polyline(pts, color, width, true)
