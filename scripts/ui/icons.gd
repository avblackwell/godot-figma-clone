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
		"rect":
			_stroke_rect(ci, Rect2(p.call(3, 3), Vector2(10, 10) * s), color, w)
		"ellipse":
			ci.draw_arc(p.call(8, 8), 5.5 * s, 0.0, TAU, 40, color, w, true)
		"line":
			ci.draw_line(p.call(3, 13), p.call(13, 3), color, w, true)
		"chevron_down":
			ci.draw_polyline(PackedVector2Array([p.call(5, 6.5), p.call(8, 9.5), p.call(11, 6.5)]), color, w, true)
		"plus":
			ci.draw_line(p.call(8, 3.5), p.call(8, 12.5), color, w, true)
			ci.draw_line(p.call(3.5, 8), p.call(12.5, 8), color, w, true)
		"minus":
			ci.draw_line(p.call(3.5, 8), p.call(12.5, 8), color, w, true)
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
		"stroke_width":
			ci.draw_line(p.call(3, 4), p.call(13, 4), color, 0.8 * s, true)
			ci.draw_line(p.call(3, 8), p.call(13, 8), color, 1.6 * s, true)
			ci.draw_line(p.call(3, 12.5), p.call(13, 12.5), color, 2.6 * s, true)


static func _stroke_rect(ci: CanvasItem, r: Rect2, color: Color, width: float) -> void:
	var pts := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position])
	ci.draw_polyline(pts, color, width, true)
