class_name FontLibrary
extends RefCounted
## Fonts for text layers. Inter ships with the app (SIL Open Font License,
## see assets/fonts/Inter-LICENSE.txt) so documents look the same everywhere;
## any other family is looked up among the fonts installed on the system.
##
## Layout is measured once at REF_SIZE, without hinting and with quarter-pixel
## glyph positions, and scaled to the layer's font size. That keeps
## measurements linear in the font size (fractional sizes such as 13.5 work)
## and independent of zoom. The canvas rasterizes glyphs near their size on
## screen (see render_size) so text stays sharp at every zoom level.

const DEFAULT_FAMILY := "Inter"
## Size fonts are measured and drawn at; everything else is scaled from it.
const REF_SIZE := 64
const INTER_UPRIGHT := "res://assets/fonts/InterVariable.woff2"
const INTER_ITALIC := "res://assets/fonts/InterVariable-Italic.woff2"

## Weight value and style name, as offered in the design panel.
const WEIGHTS := [
	[100, "Thin"],
	[200, "Extra Light"],
	[300, "Light"],
	[400, "Regular"],
	[500, "Medium"],
	[600, "Semi Bold"],
	[700, "Bold"],
	[800, "Extra Bold"],
	[900, "Black"],
]

static var _cache := {}
static var _files := {}
static var _families := PackedStringArray()


## Font for a family, weight (100-900) and italic flag. Cached.
static func get_font(family: String, weight: int, italic: bool) -> Font:
	weight = clampi(snappedi(weight, 100), 100, 900)
	var key := "%s|%d|%s" % [family, weight, italic]
	if _cache.has(key):
		return _cache[key]
	var font: Font
	if family == DEFAULT_FAMILY or family == "":
		var variation := FontVariation.new()
		variation.base_font = _inter_file(italic)
		variation.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		font = variation
	else:
		var system := SystemFont.new()
		system.font_names = PackedStringArray([family])
		system.font_weight = weight
		system.font_italic = italic
		system.hinting = TextServer.HINTING_NONE
		system.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_ONE_QUARTER
		system.allow_system_fallback = true
		system.fallbacks = [get_font(DEFAULT_FAMILY, weight, italic)]
		font = system
	_cache[key] = font
	return font


static func _inter_file(italic: bool) -> FontFile:
	if _files.has(italic):
		return _files[italic]
	var file: FontFile = load(INTER_ITALIC if italic else INTER_UPRIGHT)
	file.hinting = TextServer.HINTING_NONE
	file.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_ONE_QUARTER
	_files[italic] = file
	return file


## Font size to rasterize glyphs at for text that is `screen_size` pixels
## tall on screen. Exact below 24 px; above, sizes snap to twelve steps per
## octave (and stop at 512) so zooming does not fill the glyph cache with a
## new size for every zoom level. The canvas scales the small difference.
static func render_size(screen_size: float) -> int:
	if screen_size < 24.0:
		return maxi(1, roundi(screen_size))
	var stepped := pow(2.0, roundf(log(screen_size) / log(2.0) * 12.0) / 12.0)
	return mini(roundi(stepped), 512)


## Families offered in the font picker: Inter first, then installed fonts.
static func get_families() -> PackedStringArray:
	if _families.is_empty():
		var names := {}
		for f in OS.get_system_fonts():
			if f != DEFAULT_FAMILY and not f.begins_with("."):
				names[f] = true
		var sorted := names.keys()
		sorted.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
		_families.append(DEFAULT_FAMILY)
		for f in sorted:
			_families.append(f)
	return _families


## "Bold", "Semi Bold Italic", "Italic" and so on.
static func style_name(weight: int, italic: bool) -> String:
	var label := "Regular"
	for w in WEIGHTS:
		if w[0] == clampi(snappedi(weight, 100), 100, 900):
			label = w[1]
	if italic:
		return "Italic" if label == "Regular" else label + " Italic"
	return label
