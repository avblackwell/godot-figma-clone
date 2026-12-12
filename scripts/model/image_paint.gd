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

