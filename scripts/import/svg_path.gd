class_name SvgPath
extends RefCounted
## Reads SVG path data (the `d` attribute) and the simple shapes into path
## sets: [{"points", "ins", "outs", "closed"}], the format PathBoolean and
## DesignNode.path_set_props() use. Handles are offsets from their vertex.
##
## Every command is supported: moves, lines, cubic and quadratic curves with
## their smooth forms, elliptical arcs (turned into cubic curves) and close.
## Parsing stops quietly at the first error, keeping what came before, as SVG
## renderers do. Paths from files are untrusted, so the number of commands is
## capped and non-finite numbers end the path.

const MAX_COMMANDS := 100000
## Bezier handle length for a quarter circle of radius 1.
const KAPPA := 0.5522847498307936

var _s := ""
var _i := 0
var _paths: Array = []
var _pts := PackedVector2Array()
var _ins := PackedVector2Array()
var _outs := PackedVector2Array()
var _closed := false
var _start := Vector2.ZERO


static func parse(d: String) -> Array:
	var reader := SvgPath.new()
	reader._s = d
	reader._run()
	return reader._paths


## A path set for a rectangle with corner radii `rx`, `ry` (already limited
## to half the sides), clockwise from the top-left like the editor's shapes.
static func rect(r: Rect2, rx := 0.0, ry := 0.0) -> Array:
	rx = clampf(rx, 0.0, r.size.x * 0.5)
	ry = clampf(ry, 0.0, r.size.y * 0.5)
	var p := r.position
	var e := r.end
	if rx <= 0.0 or ry <= 0.0:
		return [{"points": PackedVector2Array([p, Vector2(e.x, p.y), e, Vector2(p.x, e.y)]),
			"ins": PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]),
			"outs": PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]), "closed": true}]
	var kx := rx * KAPPA
	var ky := ry * KAPPA
	var pts := PackedVector2Array([
		Vector2(p.x + rx, p.y), Vector2(e.x - rx, p.y), Vector2(e.x, p.y + ry), Vector2(e.x, e.y - ry),
		Vector2(e.x - rx, e.y), Vector2(p.x + rx, e.y), Vector2(p.x, e.y - ry), Vector2(p.x, p.y + ry)])
	var ins := PackedVector2Array([
		Vector2(-kx, 0), Vector2.ZERO, Vector2(0, -ky), Vector2.ZERO,
		Vector2(kx, 0), Vector2.ZERO, Vector2(0, ky), Vector2.ZERO])
	var outs := PackedVector2Array([
		Vector2.ZERO, Vector2(kx, 0), Vector2.ZERO, Vector2(0, ky),
		Vector2.ZERO, Vector2(-kx, 0), Vector2.ZERO, Vector2(0, -ky)])
	return [{"points": pts, "ins": ins, "outs": outs, "closed": true}]


## A path set for an ellipse centred on `c`, four curves from the top.
static func ellipse(c: Vector2, rx: float, ry: float) -> Array:
	var kx := rx * KAPPA
	var ky := ry * KAPPA
	return [{
		"points": PackedVector2Array([c + Vector2(0, -ry), c + Vector2(rx, 0), c + Vector2(0, ry), c + Vector2(-rx, 0)]),
		"ins": PackedVector2Array([Vector2(-kx, 0), Vector2(0, -ky), Vector2(kx, 0), Vector2(0, ky)]),
		"outs": PackedVector2Array([Vector2(kx, 0), Vector2(0, ky), Vector2(-kx, 0), Vector2(0, -ky)]),
		"closed": true,
	}]


## A path set from a `points` attribute (polyline or polygon).
static func polyline(points_attr: String, closed: bool) -> Array:
	var reader := SvgPath.new()
	reader._s = points_attr
	var pts := PackedVector2Array()
	while pts.size() < MAX_COMMANDS:
		var x := reader._number()
		var y := reader._number()
		if is_nan(x) or is_nan(y):
			break
		pts.append(Vector2(x, y))
	if pts.size() < 2:
		return []
	var zeros := PackedVector2Array()
	zeros.resize(pts.size())
	return [{"points": pts, "ins": zeros, "outs": zeros.duplicate(), "closed": closed}]


## `paths` with every point and handle mapped through `xf`.
static func transformed(paths: Array, xf: Transform2D) -> Array:
	var out := []
	for sp in paths:
		var pts := PackedVector2Array()
		var ins := PackedVector2Array()
		var outs := PackedVector2Array()
		for i in sp["points"].size():
			pts.append(xf * sp["points"][i])
			ins.append(xf.basis_xform(sp["ins"][i]))
			outs.append(xf.basis_xform(sp["outs"][i]))
		out.append({"points": pts, "ins": ins, "outs": outs, "closed": sp["closed"]})
	return out


## Bounds of the curves in `paths` (an empty Rect2 for no points).
static func bounds(paths: Array) -> Rect2:
	var out := Rect2()
	var first := true
	for sp in paths:
		var b := PathGeometry.bounds(sp["points"], sp["ins"], sp["outs"], sp["closed"])
		out = b if first else out.merge(b)
		first = false
	return out


## Turns sub-paths so the non-zero rule fills what the even-odd rule would,
## for the usual case of contours that do not cross: outlines nested an even
## number of times run one way and holes the other.
static func orient_even_odd(paths: Array) -> Array:
	if paths.size() < 2:
		return paths
	var polys := []
	for sp in paths:
		polys.append(PathGeometry.flatten(sp["points"], sp["ins"], sp["outs"], true))
	var out := []
	for i in paths.size():
		var sp: Dictionary = paths[i]
		var poly: PackedVector2Array = polys[i]
		if poly.size() < 3:
			out.append(sp)
			continue
		var depth := 0
		for j in polys.size():
			if j != i and polys[j].size() >= 3 and Geometry2D.is_point_in_polygon(poly[0], polys[j]):
				depth += 1
		var clockwise := Geometry2D.is_polygon_clockwise(poly)
		out.append(reversed(sp) if clockwise != (depth % 2 == 0) else sp)
	return out


## A sub-path drawn the other way round.
static func reversed(sp: Dictionary) -> Dictionary:
	var n: int = sp["points"].size()
	var pts := PackedVector2Array()
	var ins := PackedVector2Array()
	var outs := PackedVector2Array()
	for k in n:
		var i := n - 1 - k
		pts.append(sp["points"][i])
		ins.append(sp["outs"][i])
		outs.append(sp["ins"][i])
	return {"points": pts, "ins": ins, "outs": outs, "closed": sp["closed"]}


# --- Path data ----------------------------------------------------------------

func _run() -> void:
	var cur := Vector2.ZERO
	var start := Vector2.ZERO
	var last_ctrl := Vector2.ZERO
	var last_cmd := ""
	var cmd := ""
	var count := 0
	while count < MAX_COMMANDS:
		_skip_separators()
		if _i >= _s.length():
			break
		var ch := _s[_i]
		if _is_command(ch):
			cmd = ch
			_i += 1
		elif cmd == "" or cmd == "z" or cmd == "Z":
			break
		elif cmd == "m":
			cmd = "l"
		elif cmd == "M":
			cmd = "L"
		count += 1
		var rel := cmd == cmd.to_lower()
		var base := cur if rel else Vector2.ZERO
		match cmd.to_upper():
			"M":
				var p := _point()
				if _bad(p):
					break
				_finish()
				cur = base + p
				start = cur
				_begin(cur)
			"L":
				var p := _point()
				if _bad(p):
					break
				cur = base + p
				_line(cur)
			"H":
				var x := _number()
				if is_nan(x):
					break
				cur = Vector2((cur.x if rel else 0.0) + x, cur.y)
				_line(cur)
			"V":
				var y := _number()
				if is_nan(y):
					break
				cur = Vector2(cur.x, (cur.y if rel else 0.0) + y)
				_line(cur)
			"C":
				var c1 := _point()
				var c2 := _point()
				var p := _point()
				if _bad(c1) or _bad(c2) or _bad(p):
					break
				_cubic(base + c1, base + c2, base + p)
				last_ctrl = base + c2
				cur = base + p
			"S":
				var c2 := _point()
				var p := _point()
				if _bad(c2) or _bad(p):
					break
				var c1 := cur * 2.0 - last_ctrl if last_cmd in ["C", "S"] else cur
				_cubic(c1, base + c2, base + p)
				last_ctrl = base + c2
				cur = base + p
			"Q":
				var q := _point()
				var p := _point()
				if _bad(q) or _bad(p):
					break
				_quad(cur, base + q, base + p)
				last_ctrl = base + q
				cur = base + p
			"T":
				var p := _point()
				if _bad(p):
					break
				var q := cur * 2.0 - last_ctrl if last_cmd in ["Q", "T"] else cur
				_quad(cur, q, base + p)
				last_ctrl = q
				cur = base + p
			"A":
				var rx := _number()
				var ry := _number()
				var angle := _number()
				var large := _flag()
				var sweep := _flag()
				var p := _point()
				if is_nan(rx) or is_nan(ry) or is_nan(angle) or large < 0 or sweep < 0 or _bad(p):
					break
				_arc(cur, absf(rx), absf(ry), angle, large == 1, sweep == 1, base + p)
				cur = base + p
			"Z":
				_close()
				cur = start
		last_cmd = cmd.to_upper()
	_finish()


func _is_command(ch: String) -> bool:
	return "MmLlHhVvCcSsQqTtAaZz".contains(ch)


func _bad(p: Vector2) -> bool:
	return is_nan(p.x) or is_nan(p.y)


func _skip_separators() -> void:
	while _i < _s.length():
		var c := _s.unicode_at(_i)
		if c == 32 or c == 9 or c == 10 or c == 13 or c == 12 or c == 44:
			_i += 1
		else:
			break


func _point() -> Vector2:
	var x := _number()
	var y := _number()
	return Vector2(x, y)


## The next number, or NAN. Accepts the compact forms SVG allows: "1.5.5" is
## two numbers, "1-2" too, and exponents.
func _number() -> float:
	_skip_separators()
	var n := _s.length()
	var j := _i
	if j < n and (_s[j] == "+" or _s[j] == "-"):
		j += 1
	var digits := 0
	while j < n and _s.unicode_at(j) >= 48 and _s.unicode_at(j) <= 57:
		j += 1
		digits += 1
	if j < n and _s[j] == ".":
		j += 1
		while j < n and _s.unicode_at(j) >= 48 and _s.unicode_at(j) <= 57:
			j += 1
			digits += 1
	if digits == 0:
		return NAN
	if j < n and (_s[j] == "e" or _s[j] == "E"):
		var k := j + 1
		if k < n and (_s[k] == "+" or _s[k] == "-"):
			k += 1
		var exp_digits := 0
		while k < n and _s.unicode_at(k) >= 48 and _s.unicode_at(k) <= 57:
			k += 1
			exp_digits += 1
		if exp_digits > 0:
			j = k
	var v := _s.substr(_i, j - _i).to_float()
	_i = j
	if is_inf(v) or is_nan(v):
		return NAN
	return clampf(v, -1e7, 1e7)


## An arc flag: a single "0" or "1", which may run into the next number.
func _flag() -> int:
	_skip_separators()
	if _i < _s.length() and (_s[_i] == "0" or _s[_i] == "1"):
		_i += 1
		return 1 if _s[_i - 1] == "1" else 0
	return -1


# --- Building -----------------------------------------------------------------

func _begin(p: Vector2) -> void:
	_start = p
	_pts = PackedVector2Array([p])
	_ins = PackedVector2Array([Vector2.ZERO])
	_outs = PackedVector2Array([Vector2.ZERO])
	_closed = false


func _ensure_started() -> void:
	# A drawing command right after Z starts a new sub-path at the old start.
	if _pts.is_empty():
		_begin(_start)


func _line(p: Vector2) -> void:
	_ensure_started()
	_pts.append(p)
	_ins.append(Vector2.ZERO)
	_outs.append(Vector2.ZERO)


func _cubic(c1: Vector2, c2: Vector2, p: Vector2) -> void:
	_ensure_started()
	var last := _pts.size() - 1
	_outs[last] = c1 - _pts[last]
	_pts.append(p)
	_ins.append(c2 - p)
	_outs.append(Vector2.ZERO)


func _quad(p0: Vector2, q: Vector2, p: Vector2) -> void:
	_cubic(p0 + (q - p0) * (2.0 / 3.0), p + (q - p) * (2.0 / 3.0), p)


## Endpoint arc (SVG implementation notes, F.6.5) as cubic curves of at most
## 90° each.
func _arc(p0: Vector2, rx: float, ry: float, angle_deg: float, large: bool, sweep: bool, p1: Vector2) -> void:
	if p0.is_equal_approx(p1):
		return
	if rx < 1e-9 or ry < 1e-9:
		_line(p1)
		return
	var phi := deg_to_rad(fmod(angle_deg, 360.0))
	var cs := cos(phi)
	var sn := sin(phi)
	var d := (p0 - p1) * 0.5
	var x1 := cs * d.x + sn * d.y
	var y1 := -sn * d.x + cs * d.y
	var lam := (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
	if lam > 1.0:
		var s := sqrt(lam)
		rx *= s
		ry *= s
	var num := rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
	var den := rx * rx * y1 * y1 + ry * ry * x1 * x1
	var coef := sqrt(maxf(num / den, 0.0)) if den > 0.0 else 0.0
	if large == sweep:
		coef = -coef
	var cxp := coef * rx * y1 / ry
	var cyp := -coef * ry * x1 / rx
	var mid := (p0 + p1) * 0.5
	var c := Vector2(cs * cxp - sn * cyp + mid.x, sn * cxp + cs * cyp + mid.y)
	var u := Vector2((x1 - cxp) / rx, (y1 - cyp) / ry)
	var v := Vector2((-x1 - cxp) / rx, (-y1 - cyp) / ry)
	var theta := atan2(u.y, u.x)
	var delta := atan2(u.x * v.y - u.y * v.x, u.dot(v))
	if not sweep and delta > 0.0:
		delta -= TAU
	elif sweep and delta < 0.0:
		delta += TAU
	var segments := maxi(1, ceili(absf(delta) / (PI * 0.5) - 1e-6))
	var step := delta / segments
	var k := 4.0 / 3.0 * tan(step / 4.0)
	var at := func(t: float) -> Vector2:
		var px := rx * cos(t)
		var py := ry * sin(t)
		return c + Vector2(cs * px - sn * py, sn * px + cs * py)
	var deriv := func(t: float) -> Vector2:
		var dx := -rx * sin(t)
		var dy := ry * cos(t)
		return Vector2(cs * dx - sn * dy, sn * dx + cs * dy)
	var t := theta
	for i in segments:
		var t2 := t + step
		var a: Vector2 = at.call(t)
		var b: Vector2 = p1 if i == segments - 1 else at.call(t2)
		_cubic(a + deriv.call(t) * k, b - deriv.call(t2) * k, b)
		t = t2


func _close() -> void:
	if _pts.is_empty():
		return
	var n := _pts.size()
	if n > 1 and _pts[n - 1].is_equal_approx(_pts[0]):
		# The closing vertex repeats the first one: fold it in.
		_ins[0] = _ins[n - 1]
		_pts.resize(n - 1)
		_ins.resize(n - 1)
		_outs.resize(n - 1)
	_closed = true
	_finish()


func _finish() -> void:
	if _pts.size() >= 2:
		_paths.append({"points": _pts, "ins": _ins, "outs": _outs, "closed": _closed})
	_pts = PackedVector2Array()
	_ins = PackedVector2Array()
	_outs = PackedVector2Array()
	_closed = false
