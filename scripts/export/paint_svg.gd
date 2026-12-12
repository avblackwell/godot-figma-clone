class_name PaintSvg
extends RefCounted
## SVG for paints (see Paint): solid colours, linear and radial gradients as
## SVG gradients, and angular and diamond gradients (which SVG has no
## element for) as an image in a pattern. Gradients are placed with the
## paint's handles, so they line up with the canvas.
##
## `u2s` maps the layer's unit square to the coordinate space of the element
## the paint is used on.

## Most pixels along one side of a rasterized gradient.
const MAX_RASTER := 512
## Colours sampled along a rasterized gradient.
const LUT_SIZE := 256


## CSS mix-blend-mode name for a blend mode, or "" for Normal and Pass
## through.
static func css_blend(blend: String) -> String:
	if not Paint.needs_blending(blend):
		return ""
	return blend.replace("_", "-")


## A style attribute with the blend mode, or "".
static func blend_style(blend: String) -> String:
	var css := css_blend(blend)
	return ' style="mix-blend-mode:%s"' % css if css != "" else ""


## Paint attributes for `attr` ("fill" or "stroke"): a colour and opacity,
## or a url() to a gradient or pattern whose definition is appended to
## `defs`. `area` (element space) is what a rasterized gradient covers.
## Without `with_opacity` the paint's opacity is left to the caller.
static func paint_attrs(paint: Dictionary, attr: String, u2s: Transform2D, area: Rect2, ctx: Dictionary, defs: PackedStringArray, with_opacity := true) -> String:
	var opacity := clampf(float(paint.get("opacity", 1.0)), 0.0, 1.0) if with_opacity else 1.0
	var type: String = paint.get("type", Paint.SOLID)
	if type == Paint.SOLID:
		var c := Paint.get_color(paint)
		return ' %s="%s"%s' % [attr, hex(c), opacity_attr(attr + "-opacity", opacity)]
	var id := ""
	if type == Paint.LINEAR or type == Paint.RADIAL:
		id = _gradient_def(paint, u2s, ctx, defs)
	else:
		id = _raster_def(paint, u2s, area, ctx, defs)
	if id == "":
		return ' %s="none"' % attr
	return ' %s="url(#%s)"%s' % [attr, id, opacity_attr(attr + "-opacity", opacity)]


## A linear or radial gradient drawn in gradient space (start or centre at
## the origin, main axis along x) and placed with a gradientTransform.
static func _gradient_def(paint: Dictionary, u2s: Transform2D, ctx: Dictionary, defs: PackedStringArray) -> String:
	var g2s := u2s * Paint.unit_to_gradient(paint).affine_inverse()
	var id := next_id(ctx, "grad")
	var matrix := 'gradientTransform="matrix(%s %s %s %s %s %s)"' % [num(g2s.x.x), num(g2s.x.y), num(g2s.y.x), num(g2s.y.y), num(g2s.origin.x), num(g2s.origin.y)]
	var stops := PackedStringArray()
	for s in paint.get("stops", []):
		stops.append('<stop offset="%s" stop-color="%s"%s/>' % [num(clampf(float(s["position"]), 0.0, 1.0)), hex(Paint.to_color(s["color"])), opacity_attr("stop-opacity", float(s["opacity"]))])
	if paint["type"] == Paint.LINEAR:
		defs.append('<linearGradient id="%s" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="1" y2="0" %s>%s</linearGradient>' % [id, matrix, "".join(stops)])
	else:
		defs.append('<radialGradient id="%s" gradientUnits="userSpaceOnUse" cx="0" cy="0" r="1" %s>%s</radialGradient>' % [id, matrix, "".join(stops)])
	return id


## An angular or diamond gradient rendered into a PNG over `area`, used as a
## pattern the size of that area.
static func _raster_def(paint: Dictionary, u2s: Transform2D, area: Rect2, ctx: Dictionary, defs: PackedStringArray) -> String:
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		return ""
	var img := raster(paint, u2s, area, float(ctx.get("scale", 1.0)))
	if img == null:
		return ""
	var id := next_id(ctx, "grad")
	var href := "data:image/png;base64," + Marshalls.raw_to_base64(img.save_png_to_buffer())
	defs.append('<pattern id="%s" patternUnits="userSpaceOnUse" x="%s" y="%s" width="%s" height="%s"><image href="%s" width="%s" height="%s" preserveAspectRatio="none"/></pattern>' % [
		id, num(area.position.x), num(area.position.y), num(area.size.x), num(area.size.y), href, num(area.size.x), num(area.size.y)])
	return id


## The paint's colours (without its own opacity) over `area` of element
## space, at about `scale` pixels per unit (at most MAX_RASTER a side).
static func raster(paint: Dictionary, u2s: Transform2D, area: Rect2, scale := 1.0) -> Image:
	var k := clampf(scale * 2.0, 0.01, 8.0)
	var w := clampi(ceili(area.size.x * k), 1, MAX_RASTER)
	var h := clampi(ceili(area.size.y * k), 1, MAX_RASTER)
	var s2u := u2s.affine_inverse()
	var to_g := Paint.unit_to_gradient(paint) * s2u
	var type: String = paint.get("type", Paint.ANGULAR)
	var lut := PackedColorArray()
	for i in LUT_SIZE:
		lut.append(Paint.sample_stops(paint.get("stops", []), float(i) / float(LUT_SIZE - 1)))
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var step := Vector2(area.size.x / w, area.size.y / h)
	for y in h:
		for x in w:
			var p := area.position + Vector2((x + 0.5) * step.x, (y + 0.5) * step.y)
			var t := clampf(Paint.gradient_t(type, to_g * p), 0.0, 1.0)
			img.set_pixel(x, y, lut[roundi(t * (LUT_SIZE - 1))])
	return img


## `element` (an unclosed tag, e.g. '<rect x="0"') painted with `paint` on
## `attr`. A blended paint goes in a group that carries its blend mode and
## opacity, which rasterizers apply more reliably than a blended element's
## own opacity.
static func painted(element: String, paint: Dictionary, attr: String, u2s: Transform2D, area: Rect2, ctx: Dictionary, defs: PackedStringArray, extra := "") -> String:
	var blend := blend_style(paint.get("blend", Paint.BLEND_NORMAL))
	if blend == "":
		return element + paint_attrs(paint, attr, u2s, area, ctx, defs) + extra + "/>"
	var opacity := opacity_attr("opacity", clampf(float(paint.get("opacity", 1.0)), 0.0, 1.0))
	return "<g%s%s>%s%s%s/></g>" % [opacity, blend, element, paint_attrs(paint, attr, u2s, area, ctx, defs, false), extra]


static func next_id(ctx: Dictionary, prefix: String) -> String:
	ctx[prefix] = int(ctx.get(prefix, 0)) + 1
	return "%s%d" % [prefix, ctx[prefix]]


static func opacity_attr(attr: String, value: float) -> String:
	return ' %s="%s"' % [attr, num(value)] if value < 0.9995 else ""


static func hex(c: Color) -> String:
	return "#" + c.to_html(false).to_upper()


## Short number text: at most 3 decimals, no trailing zeros, no "-0".
static func num(v: float) -> String:
	var r := snappedf(v, 0.001)
	if is_zero_approx(r):
		return "0"
	var text := String.num(r, 3)
	if text.contains("."):
		text = text.rstrip("0").rstrip(".")
	return text
