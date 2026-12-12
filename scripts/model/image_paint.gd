class_name ImagePaint
extends RefCounted
## Helpers for image fills: decoding and hashing image files, and the geometry
## that maps an image onto a layer for each scale mode.
##
## An image fill is stored on the layer as a hash plus settings (mode,
## rotation, tile scale, crop). The image bytes live once in the document's
## image store, keyed by that hash, so copies of a layer share one image.

const MODE_FILL := "fill"
const MODE_FIT := "fit"
const MODE_CROP := "crop"
const MODE_TILE := "tile"
const MODES := [MODE_FILL, MODE_FIT, MODE_CROP, MODE_TILE]
const MODE_LABELS := {MODE_FILL: "Fill", MODE_FIT: "Fit", MODE_CROP: "Crop", MODE_TILE: "Tile"}

## File types the editor can place, for file dialogs and drag and drop.
const EXTENSIONS := ["png", "jpg", "jpeg", "webp", "bmp", "svg"]

const MIN_TILE_SCALE := 0.01


static func is_image_path(path: String) -> bool:
	return EXTENSIONS.has(path.get_extension().to_lower())


## SHA-1 of the file bytes, as hex. Used as the image's key in the store.
static func hash_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


## Decodes PNG, JPEG, WebP, BMP or SVG bytes. Returns null when the bytes
## are not an image Godot can read.
static func decode(bytes: PackedByteArray) -> Image:
	if bytes.size() < 4:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0x89 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47:
		err = img.load_png_from_buffer(bytes)
	elif bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes.size() >= 12 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		err = img.load_webp_from_buffer(bytes)
	elif bytes[0] == 0x42 and bytes[1] == 0x4D:
		err = img.load_bmp_from_buffer(bytes)
	else:
		var head := bytes.slice(0, mini(bytes.size(), 512)).get_string_from_utf8().strip_edges()
		if head.begins_with("<svg") or (head.begins_with("<?xml") and head.contains("<svg")):
			err = img.load_svg_from_buffer(bytes)
	if err != OK or img.is_empty():
		return null
	return img


## Size of the image as shown after rotating it by `rotation` degrees.
static func rotated_size(image_size: Vector2, rotation: int) -> Vector2:
	return Vector2(image_size.y, image_size.x) if posmod(rotation, 180) == 90 else image_size


## Where the whole (rotated) image sits in document space for a layer with
## bounds `bounds`. For tile mode this is the first tile, at the top-left.
static func image_rect(bounds: Rect2, image_size: Vector2, mode: String, rotation: int, tile_scale: float, crop: Rect2) -> Rect2:
	var isz := rotated_size(image_size, rotation).max(Vector2.ONE)
	match mode:
		MODE_FIT:
			var s := minf(bounds.size.x / isz.x, bounds.size.y / isz.y)
			return Rect2(bounds.get_center() - isz * s * 0.5, isz * s)
		MODE_TILE:
			return Rect2(bounds.position, isz * maxf(tile_scale, MIN_TILE_SCALE))
		MODE_CROP:
			var c := crop
			if c.size.x <= 0.0 or c.size.y <= 0.0:
				c = Rect2(0, 0, 1, 1)
			var shown := bounds.size / c.size
			return Rect2(bounds.position - c.position * shown, shown)
	var s := maxf(bounds.size.x / isz.x, bounds.size.y / isz.y)
	return Rect2(bounds.get_center() - isz * s * 0.5, isz * s)


## The crop rectangle (in image units, 0..1) that makes `shown` (where the
## whole image sits) line up with `bounds`. The inverse of image_rect() for
## crop mode.
static func crop_for(bounds: Rect2, shown: Rect2) -> Rect2:
	if shown.size.x <= 0.0 or shown.size.y <= 0.0:
		return Rect2(0, 0, 1, 1)
	return Rect2((bounds.position - shown.position) / shown.size, bounds.size / shown.size)


## Texture coordinate for document point `p` when the rotated image covers
## `shown`. Values outside 0..1 repeat (used by tile mode).
static func uv_at(p: Vector2, shown: Rect2, rotation: int) -> Vector2:
	var q := (p - shown.position) / shown.size
	match posmod(rotation, 360):
		90:
			return Vector2(q.y, 1.0 - q.x)
		180:
			return Vector2(1.0 - q.x, 1.0 - q.y)
		270:
			return Vector2(1.0 - q.y, q.x)
	return q


## Polygons to draw for an image fill: the layer outline clipped to the image
## (tile mode covers the whole outline). Each entry is [points, uvs].
static func fill_polygons(outline: PackedVector2Array, shown: Rect2, mode: String, rotation: int) -> Array:
	var parts: Array = []
	if mode == MODE_TILE:
		parts = [outline]
	else:
		var r := PackedVector2Array([shown.position, Vector2(shown.end.x, shown.position.y), shown.end, Vector2(shown.position.x, shown.end.y)])
		parts = Geometry2D.intersect_polygons(outline, r)
	var out := []
	for pts in parts:
		# Clipping a simple outline to a rectangle never leaves holes.
		if pts.size() < 3:
			continue
		var uvs := PackedVector2Array()
		for p in pts:
			uvs.append(uv_at(p, shown, rotation))
		out.append([pts, uvs])
	return out



# --- Adjustments ------------------------------------------------------------

## Image adjustments, in the order the fill editor lists them. Each is stored
## in the paint's "filters" dictionary as -1..1 (shown as -100..100), and
## only when it is not 0.
const ADJUSTMENTS := ["exposure", "contrast", "saturation", "temperature", "tint", "highlights", "shadows"]
const ADJUSTMENT_LABELS := {
	"exposure": "Exposure",
	"contrast": "Contrast",
	"saturation": "Saturation",
	"temperature": "Temperature",
	"tint": "Tint",
	"highlights": "Highlights",
	"shadows": "Shadows",
}

## Images placed in a document are scaled down to fit this many pixels on
## their longer side, so files and memory stay reasonable.
const MAX_IMAGE_SIDE := 4096


## A clean filters dictionary: known keys, clamped to -1..1, zeros left out.
static func normalize_filters(raw: Variant) -> Dictionary:
	var out := {}
	if not (raw is Dictionary):
		return out
	for key in ADJUSTMENTS:
		var v := clampf(float(raw.get(key, 0.0)), -1.0, 1.0)
		if absf(v) >= 0.0005:
			out[key] = snappedf(v, 0.001)
	return out


## Whether `filters` changes the image at all.
static func has_adjustments(filters: Variant) -> bool:
	return not normalize_filters(filters).is_empty()


## A short stable key for a set of filters ("" when there are none), used to
## cache adjusted copies of an image.
static func filters_key(filters: Variant) -> String:
	var f := normalize_filters(filters)
	if f.is_empty():
		return ""
	var parts := PackedStringArray()
	for key in ADJUSTMENTS:
		if f.has(key):
			parts.append("%s=%s" % [key.left(2), str(f[key])])
	return ",".join(parts)


## The per-channel part of the adjustments for a channel value `c` (0..1):
## exposure, white balance gain `gain`, contrast, highlights and shadows.
static func _channel_curve(c: float, gain: float, f: Dictionary) -> float:
	var exposure := float(f.get("exposure", 0.0))
	if exposure != 0.0 or gain != 1.0:
		# Exposure and white balance act on linear light, like a camera.
		var lin := pow(c, 2.2) * pow(2.0, exposure * 2.0) * gain
		c = pow(maxf(lin, 0.0), 1.0 / 2.2)
	c = clampf(c, 0.0, 1.0)
	var contrast := float(f.get("contrast", 0.0))
	if contrast != 0.0:
		var k := 1.0 + contrast if contrast > 0.0 else 1.0 + contrast * 0.75
		c = 0.5 + (c - 0.5) * k
		c = clampf(c, 0.0, 1.0)
	var highlights := float(f.get("highlights", 0.0))
	if highlights != 0.0:
		var w := smoothstep(0.35, 1.0, c)
		c += highlights * 0.3 * w * ((1.0 - c) if highlights > 0.0 else c)
	var shadows := float(f.get("shadows", 0.0))
	if shadows != 0.0:
		var w := 1.0 - smoothstep(0.0, 0.65, c)
		c += shadows * 0.45 * w * ((1.0 - c) if shadows > 0.0 else c)
	return clampf(c, 0.0, 1.0)


## Lookup tables (one PackedByteArray of 256 entries per colour channel) for
## the per-channel part of `filters`.
static func channel_tables(filters: Dictionary) -> Array:
	var f := normalize_filters(filters)
	var temperature := float(f.get("temperature", 0.0))
	var tint := float(f.get("tint", 0.0))
	# Warm pushes red up and blue down; tint pushes towards magenta (+) or
	# green (-).
	var gains := [
		(1.0 + 0.5 * temperature) * (1.0 + 0.15 * tint),
		1.0 - 0.35 * tint,
		(1.0 - 0.5 * temperature) * (1.0 + 0.15 * tint),
	]
	var out := []
	for ch in 3:
		var lut := PackedByteArray()
		lut.resize(256)
		for i in 256:
			lut[i] = clampi(roundi(_channel_curve(i / 255.0, gains[ch], f) * 255.0), 0, 255)
		out.append(lut)
	return out


## Adjusted colour for one pixel, the same maths as adjust() (for tests and
## places that need a single colour).
static func adjust_color(c: Color, filters: Dictionary) -> Color:
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, c)
	return adjust(img, filters).get_pixel(0, 0)


## A copy of `src` with `filters` applied (or `src` itself when there are
## none). Alpha is kept as it is.
static func adjust(src: Image, filters: Variant) -> Image:
	var f := normalize_filters(filters)
	if src == null or f.is_empty():
		return src
	var img := src.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	if img.has_mipmaps():
		img.clear_mipmaps()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var per_channel := ADJUSTMENTS.any(func(k): return k != "saturation" and f.has(k))
	if per_channel:
		var luts := channel_tables(f)
		var lr: PackedByteArray = luts[0]
		var lg: PackedByteArray = luts[1]
		var lb: PackedByteArray = luts[2]
		var data := img.get_data()
		var n := data.size()
		var i := 0
		while i < n:
			data[i] = lr[data[i]]
			data[i + 1] = lg[data[i + 1]]
			data[i + 2] = lb[data[i + 2]]
			i += 4
		img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, data)
	var saturation := float(f.get("saturation", 0.0))
	if saturation != 0.0:
		# -100 is greyscale; +100 doubles how far colours sit from grey.
		img.adjust_bcs(1.0, 1.0, 1.0 + saturation)
	return img


## `img` scaled down to fit MAX_IMAGE_SIDE (or `max_side`), or null when it
## already fits.
static func downscaled(img: Image, max_side := MAX_IMAGE_SIDE) -> Image:
	if img == null:
		return null
	var sz := img.get_size()
	var longest := maxi(sz.x, sz.y)
	if longest <= max_side:
		return null
	var k := float(max_side) / longest
	var out := img.duplicate() as Image
	if out.is_compressed():
		out.decompress()
	out.resize(maxi(1, roundi(sz.x * k)), maxi(1, roundi(sz.y * k)), Image.INTERPOLATE_LANCZOS)
	return out
