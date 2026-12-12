class_name TextStyles
extends RefCounted
## Mixed styles inside one text layer.
##
## A text layer's own typography properties are its base style. Ranges of
## characters can override any of the character keys below; the overrides
## are kept as runs, `[{"n": count, key: value, ...}, ...]`, whose counts add
## up to the text's length. A run with no keys besides "n" uses the base
## style, and a layer whose text is all in the base style keeps no runs.
##
## Values are stored the way to_dict() writes them (colours as hex text), so
## runs go into files and undo snapshots unchanged. Paragraph keys (list
## style) are stored on every character of the paragraph, including the line
## break that ends it; see DesignNode.paragraph_style_index().
##
## A range can also use a text style of its own ("text_style_id"): its
## characters then carry that style's values along with the id, so the
## document can bring them up to date when the style changes (see
## DesignLibrary.sync_text_runs()). Changing one of a styled range's values
## by hand detaches the range from its style.

## Keys a range of characters can override.
const CHAR_KEYS := ["font_family", "font_weight", "font_italic", "font_size", "line_height", "line_height_unit",
	"letter_spacing", "fill", "text_decoration", "text_case", "list_type", "list_level", "text_style_id"]
## Keys that only make sense for whole paragraphs.
const PARAGRAPH_KEYS := ["list_type", "list_level"]
## Keys a text style sets on a range of characters (the rest of a text
## style's values, paragraph spacing and indent, belong to the layer).
const STYLE_RANGE_KEYS := ["font_family", "font_weight", "font_italic", "font_size", "line_height", "line_height_unit",
	"letter_spacing", "text_decoration", "text_case"]

const DECORATION_NONE := "none"
const DECORATION_UNDERLINE := "underline"
const DECORATION_STRIKETHROUGH := "strikethrough"
const DECORATIONS := [DECORATION_NONE, DECORATION_UNDERLINE, DECORATION_STRIKETHROUGH]
const CASE_ORIGINAL := "original"
const CASE_UPPER := "upper"
const CASE_LOWER := "lower"
const CASE_TITLE := "title"
const CASES := [CASE_ORIGINAL, CASE_UPPER, CASE_LOWER, CASE_TITLE]
const LIST_NONE := "none"
const LIST_BULLET := "bullet"
const LIST_NUMBER := "number"
const LISTS := [LIST_NONE, LIST_BULLET, LIST_NUMBER]
## Nesting levels of list items (Tab and Shift+Tab), counted from 0.
const MAX_LIST_LEVEL := 7
## Bullets per nesting level (repeating).
const BULLETS := ["•", "◦", "▪"]

static var _empty := {}


## One override dictionary per character (shared, never modify them).
static func expand(runs: Array, length: int) -> Array:
	var out := []
	out.resize(length)
	out.fill(_empty)
	var i := 0
	for run in runs:
		var n: int = run.get("n", 0)
		var ov := _overrides(run)
		for k in n:
			if i >= length:
				return out
			out[i] = ov
			i += 1
	# Characters past the last run (text grew without new runs) take the
	# style of the last one.
	if i > 0 and i < length:
		var last: Dictionary = out[i - 1]
		for k in range(i, length):
			out[k] = last
	return out


## Runs from one override dictionary per character. Equal neighbours merge;
## text all in the base style gives no runs.
static func compress(chars: Array) -> Array:
	var runs := []
	var any := false
	for ov: Dictionary in chars:
		if not ov.is_empty():
			any = true
		if not runs.is_empty() and _overrides(runs[-1]) == ov:
			runs[-1]["n"] += 1
		else:
			var run := ov.duplicate()
			run["n"] = 1
			runs.append(run)
	return runs if any else []


static func _overrides(run: Dictionary) -> Dictionary:
	var ov := run.duplicate()
	ov.erase("n")
	return ov


## Cleans runs read from a file or a snapshot: known keys with valid values
## only, counts that add up to `length`.
static func sanitize(raw: Variant, length: int) -> Array:
	if typeof(raw) != TYPE_ARRAY:
		return []
	var chars := []
	for item in raw:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var n := maxi(0, int(item.get("n", 0)))
		var ov := clean_overrides(item)
		for k in n:
			if chars.size() >= length:
				break
			chars.append(ov)
	while chars.size() < length:
		chars.append(chars[-1] if not chars.is_empty() else _empty)
	return compress(chars)


## Only the character keys of `data`, with values of the right type.
static func clean_overrides(data: Dictionary) -> Dictionary:
	var ov := {}
	for key in CHAR_KEYS:
		if data.has(key) and data[key] != null:
			ov[key] = clean_value(key, data[key])
	return ov


static func clean_value(key: String, value: Variant) -> Variant:
	match key:
		"font_family":
			return str(value)
		"font_weight":
			return clampi(snappedi(int(value), 100), 100, 900)
		"font_italic":
			return bool(value)
		"font_size":
			return clampf(float(value), 1.0, 10000.0)
		"line_height":
			return maxf(0.0, float(value))
		"line_height_unit":
			var u := str(value)
			return u if u in [DesignNode.LINE_HEIGHT_AUTO, DesignNode.LINE_HEIGHT_PX, DesignNode.LINE_HEIGHT_PERCENT] else DesignNode.LINE_HEIGHT_AUTO
		"letter_spacing":
			return float(value)
		"fill":
			return DesignNode.parse_color(value, Color.BLACK).to_html(true)
		"text_decoration":
			return str(value) if DECORATIONS.has(str(value)) else DECORATION_NONE
		"text_case":
			return str(value) if CASES.has(str(value)) else CASE_ORIGINAL
		"list_type":
			return str(value) if LISTS.has(str(value)) else LIST_NONE
		"list_level":
			return clampi(int(value), 0, MAX_LIST_LEVEL)
		"text_style_id":
			return str(value)
	return value


## The marker of a list item: bullets change with the nesting level, and
## numbers count 1., a., i. at the first three levels, then repeat.
static func list_marker(type: String, level: int, number: int) -> String:
	if type == LIST_BULLET:
		return BULLETS[posmod(level, BULLETS.size())]
	if type != LIST_NUMBER:
		return ""
	match posmod(level, 3):
		1:
			return alpha_number(number) + "."
		2:
			return roman_number(number) + "."
	return "%d." % number


## 1 -> a, 26 -> z, 27 -> aa.
static func alpha_number(n: int) -> String:
	var out := ""
	n = maxi(n, 1)
	while n > 0:
		n -= 1
		out = String.chr(97 + n % 26) + out
		n /= 26
	return out


## Lower-case roman numerals (1 -> i, 4 -> iv).
static func roman_number(n: int) -> String:
	n = clampi(n, 1, 3999)
	var out := ""
	for pair in [[1000, "m"], [900, "cm"], [500, "d"], [400, "cd"], [100, "c"], [90, "xc"], [50, "l"], [40, "xl"], [10, "x"], [9, "ix"], [5, "v"], [4, "iv"], [1, "i"]]:
		while n >= int(pair[0]):
			out += str(pair[1])
			n -= int(pair[0])
	return out


## Overrides of the character at `index` (the last one past the end).
static func at(runs: Array, index: int) -> Dictionary:
	var i := 0
	for run in runs:
		i += int(run["n"])
		if index < i:
			return _overrides(run)
	return _overrides(runs[-1]) if not runs.is_empty() else {}


## Replaces characters from..to with `count` characters that take `ov`.
static func splice(runs: Array, length: int, from: int, to: int, count: int, ov: Dictionary) -> Array:
	if runs.is_empty() and ov.is_empty():
		return []
	var chars := expand(runs, length)
	var inserted := []
	inserted.resize(count)
	inserted.fill(ov)
	return compress(chars.slice(0, from) + inserted + chars.slice(to))


## Sets `props` on characters from..to. A value equal to the base style's
## removes the override instead.
static func apply(runs: Array, length: int, from: int, to: int, props: Dictionary, base: Dictionary) -> Array:
	var chars := expand(runs, length)
	var cache := {}
	for i in range(clampi(from, 0, length), clampi(to, 0, length)):
		var ov: Dictionary = chars[i]
		if not cache.has(ov):
			cache[ov] = merge_overrides(ov, props, base)
		chars[i] = cache[ov]
	return compress(chars)


## `ov` with `props` applied (values equal to `base` drop the override).
static func merge_overrides(ov: Dictionary, props: Dictionary, base: Dictionary) -> Dictionary:
	var out := ov.duplicate()
	# Changing a styled value by hand detaches the range from its style (or
	# from the layer's): "" marks a range that uses no style.
	var styled := str(ov.get("text_style_id", base.get("text_style_id", "")))
	if styled != "" and not props.has("text_style_id") \
			and props.keys().any(func(k): return STYLE_RANGE_KEYS.has(k) and not same_value(clean_value(k, props[k]), ov.get(k, base.get(k)))):
		if str(base.get("text_style_id", "")) == "":
			out.erase("text_style_id")
		else:
			out["text_style_id"] = ""
	for key in props:
		if not CHAR_KEYS.has(key):
			continue
		var v: Variant = clean_value(key, props[key])
		if base.has(key) and same_value(base[key], v):
			out.erase(key)
		else:
			out[key] = v
	return out


## Drops the overrides of `keys` everywhere (the base style then applies).
static func without_keys(runs: Array, length: int, keys: Array) -> Array:
	if runs.is_empty():
		return []
	var chars := expand(runs, length)
	for i in chars.size():
		var ov: Dictionary = chars[i]
		if keys.any(func(k): return ov.has(k)):
			var copy := ov.duplicate()
			for k in keys:
				copy.erase(k)
			chars[i] = copy
	return compress(chars)


## Same as without_keys(), leaving out characters that use a text style of
## their own (or none: "text_style_id" is "").
static func without_keys_unstyled(runs: Array, length: int, keys: Array) -> Array:
	if runs.is_empty():
		return []
	var chars := expand(runs, length)
	for i in chars.size():
		var ov: Dictionary = chars[i]
		if ov.has("text_style_id"):
			continue
		if keys.any(func(k): return ov.has(k)):
			var copy := ov.duplicate()
			for k in keys:
				copy.erase(k)
			chars[i] = copy
	return compress(chars)


## Distinct values of `key` over characters from..to, given the base value.
static func values(runs: Array, length: int, from: int, to: int, key: String, base_value: Variant) -> Array:
	var out := []
	if runs.is_empty() or from >= to:
		return [base_value]
	var i := 0
	for run in runs:
		var n: int = run["n"]
		if i + n > from and i < to:
			var v: Variant = run.get(key, base_value)
			if not out.any(func(o): return same_value(o, v)):
				out.append(v)
		i += n
		if i >= to:
			break
	if out.is_empty():
		out.append(base_value)
	return out


static func same_value(a: Variant, b: Variant) -> bool:
	if typeof(a) in [TYPE_FLOAT, TYPE_INT] and typeof(b) in [TYPE_FLOAT, TYPE_INT]:
		return is_equal_approx(float(a), float(b))
	if typeof(a) != typeof(b):
		return str(a) == str(b)
	return a == b


## The characters from..to widened to whole paragraphs (with the line break
## that ends the last one). An empty last paragraph has no characters of its
## own, so it takes in the line break before it.
static func paragraph_range(text: String, from: int, to: int) -> Vector2i:
	var a := from
	while a > 0 and text[a - 1] != "\n":
		a -= 1
	var b := to
	while b < text.length() and text[b] != "\n":
		b += 1
	if b < text.length():
		b += 1
	if a == b and a > 0:
		a -= 1
	return Vector2i(a, b)


## `text` in a letter case. Each character maps to exactly one character,
## so the caret positions stay the same.
static func apply_case(text: String, cases: PackedStringArray) -> String:
	var out := text
	for i in text.length():
		var c := text[i]
		var mode := cases[i] if i < cases.size() else CASE_ORIGINAL
		var to := c
		match mode:
			CASE_UPPER:
				to = c.to_upper()
			CASE_LOWER:
				to = c.to_lower()
			CASE_TITLE:
				if i == 0 or not _is_word_char(text[i - 1]):
					to = c.to_upper()
		if to.length() == 1 and to != c:
			out[i] = to
	return out


static func _is_word_char(c: String) -> bool:
	return c == "'" or c == "’" or c.is_valid_identifier() or c.is_valid_int() or c.unicode_at(0) > 127
