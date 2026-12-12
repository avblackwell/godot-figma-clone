class_name SvgImporter
extends RefCounted
## Turns SVG markup into editable layers: a frame the size of the SVG holding
## groups, vector paths, rectangles, ellipses, lines, text and images, with
## their fills, strokes, gradients, opacity and transforms.
##
## SVG files come from anywhere, so they are treated as untrusted input. The
## parser never loads anything from outside the markup: external images,
## fonts, style sheets and <use> references to other files are skipped, and
## only `data:` images are read. Scripts, foreign objects and animation are
## ignored. Sizes are capped (bytes, elements, depth, layers, <use> nesting),
## and unknown or broken parts are skipped rather than failing the import.
##
## import_svg() returns {"nodes": [DesignNode], "error": ""}: the frame first,
## then every layer in depth-first order with `parent_id` set, laid out with
## the frame's top-left corner at (0, 0).

const MAX_BYTES := 16 * 1024 * 1024
const MAX_ELEMENTS := 50000
const MAX_DEPTH := 128
const MAX_LAYERS := 20000
const MAX_USE_DEPTH := 8
const MAX_IMAGE_BYTES := 32 * 1024 * 1024
const MAX_COORD := 1e6
const DEFAULT_FONT_SIZE := 16.0
const DEFAULT_SIZE := Vector2(300, 150)

## Properties that children inherit from their parents.
const INHERITED := ["fill", "fill-opacity", "fill-rule", "stroke", "stroke-width", "stroke-opacity",
	"stroke-linecap", "stroke-linejoin", "clip-rule", "color", "visibility", "font-family", "font-size",
	"font-weight", "font-style", "text-anchor", "letter-spacing", "text-decoration"]
## Presentation attributes read from elements, as well as from style sheets.
const PRESENTATION := INHERITED + ["opacity", "display", "clip-path", "mask", "stop-color", "stop-opacity"]
## Elements whose content is never drawn directly.
const SKIPPED := ["defs", "clippath", "mask", "lineargradient", "radialgradient", "pattern", "filter",
	"marker", "style", "title", "desc", "metadata", "script", "foreignobject", "symbol", "animate",
	"animatetransform", "animatemotion", "set", "view", "cursor", "font", "font-face"]
const SHAPES := ["rect", "circle", "ellipse", "line", "polyline", "polygon", "path"]

var _doc: DesignDocument
var _root: Dictionary = {}
var _ids := {}
var _rules: Array = []
var _out: Array = []
var _element_count := 0
var _viewport := DEFAULT_SIZE
var _use_stack: Array = []


## Parses `text` and builds the layers. `name` names the frame. Image data
## found in the markup is added to `document`'s image store (skipped when
## `document` is null).
static func import_svg(text: String, name := "SVG", document: DesignDocument = null) -> Dictionary:
	var importer := SvgImporter.new()
	importer._doc = document
	return importer._import(text, name)


## True when `text` looks like SVG markup (for pasting).
static func looks_like_svg(text: String) -> bool:
	var head := text.strip_edges().left(4096).to_lower()
	if not (head.begins_with("<svg") or head.begins_with("<?xml") or head.begins_with("<!--") or head.begins_with("<!doctype svg")):
		return false
	return head.contains("<svg")


func _import(text: String, name: String) -> Dictionary:
	if text.length() > MAX_BYTES:
		return {"nodes": [], "error": "The SVG is too large."}
	_root = _parse_xml(text)
	if _root.is_empty() or _root["tag"] != "svg":
		return {"nodes": [], "error": "This is not an SVG file."}
	_collect(_root)
	# The viewport: width and height, or the view box, or the default size.
	var vb := _view_box(_root)
	var w := _length(_root["attrs"].get("width", ""), -1.0, DEFAULT_FONT_SIZE, 0.0)
	var h := _length(_root["attrs"].get("height", ""), -1.0, DEFAULT_FONT_SIZE, 0.0)
	if vb.has_area():
		if w <= 0.0 and h <= 0.0:
			w = vb.size.x
			h = vb.size.y
		elif w <= 0.0:
			w = h * vb.size.x / vb.size.y
		elif h <= 0.0:
			h = w * vb.size.y / vb.size.x
	if w <= 0.0:
		w = DEFAULT_SIZE.x
	if h <= 0.0:
		h = DEFAULT_SIZE.y
	_viewport = vb.size if vb.has_area() else Vector2(w, h)
	var frame := DesignNode.create(DesignNode.TYPE_FRAME)
	frame.name = name if name != "" else "SVG"
	frame.position = Vector2.ZERO
	frame.size = Vector2(minf(w, MAX_COORD), minf(h, MAX_COORD)).round().max(Vector2.ONE)
	frame.fills = []
	frame.clip_content = true
	_out.append(frame)
	var ctm := _viewbox_transform(vb, Rect2(Vector2.ZERO, frame.size), str(_root["attrs"].get("preserveAspectRatio", "")))
	var style := _style_for(_root, _initial_style())
	_emit_children(_root, ctm, style, frame.id, 0)
	return {"nodes": _out, "error": ""}


# --- XML ----------------------------------------------------------------------

## The document as nested {"tag", "attrs", "children", "text"} dictionaries,
## or {} when it cannot be read. Tags lose their namespace prefix and are
## lower-cased; text and CDATA become "#text" children.
func _parse_xml(text: String) -> Dictionary:
	var parser := XMLParser.new()
	if parser.open_buffer(text.to_utf8_buffer()) != OK:
		return {}
	var stack: Array = []
	var root := {}
	while parser.read() == OK:
		match parser.get_node_type():
			XMLParser.NODE_ELEMENT:
				_element_count += 1
				if _element_count > MAX_ELEMENTS or stack.size() > MAX_DEPTH:
					break
				var tag := parser.get_node_name()
				if tag.contains(":"):
					var prefix := tag.get_slice(":", 0)
					tag = tag.get_slice(":", 1) if prefix == "svg" else "#foreign"
				var el := {"tag": tag.to_lower(), "attrs": {}, "children": []}
				for i in parser.get_attribute_count():
					var key := parser.get_attribute_name(i)
					el["attrs"][key] = parser.get_attribute_value(i)
				if stack.is_empty():
					if not root.is_empty():
						break
					root = el
				else:
					stack[-1]["children"].append(el)
				if not parser.is_empty():
					stack.append(el)
			XMLParser.NODE_ELEMENT_END:
				if not stack.is_empty():
					stack.pop_back()
			XMLParser.NODE_TEXT, XMLParser.NODE_CDATA:
				if not stack.is_empty():
					# XMLParser decodes the standard and numeric entities;
					# custom entities from a DOCTYPE are never expanded.
					stack[-1]["children"].append({"tag": "#text", "text": parser.get_node_data()})
	return root


## Indexes elements by id and reads <style> sheets.
func _collect(el: Dictionary) -> void:
	var stack := [el]
	while not stack.is_empty():
		var e: Dictionary = stack.pop_back()
		if e["tag"] == "#text":
			continue
		var id := str(e["attrs"].get("id", ""))
		if id != "" and not _ids.has(id):
			_ids[id] = e
		if e["tag"] == "style":
			_read_css(_text_of(e))
		for child in e["children"]:
			stack.append(child)


static func _text_of(el: Dictionary) -> String:
	var out := ""
	for child in el.get("children", []):
		if child["tag"] == "#text":
			out += child["text"]
	return out


# --- CSS --------------------------------------------------------------------------

## Reads rules with simple selectors (tag, .class, #id, tag.class, and
## lists of those). At-rules and combinators are skipped, and nothing is
## ever fetched (@import, url() fonts).
func _read_css(css: String) -> void:
	var clean := ""
	var i := 0
	while i < css.length():
		var start := css.find("/*", i)
		if start < 0:
			clean += css.substr(i)
			break
		clean += css.substr(i, start - i)
		var end := css.find("*/", start + 2)
		if end < 0:
			break
		i = end + 2
	var pos := 0
	while pos < clean.length() and _rules.size() < 5000:
		var open := clean.find("{", pos)
		if open < 0:
			break
		var close := clean.find("}", open)
		if close < 0:
			break
		var selector_text := clean.substr(pos, open - pos).strip_edges()
		var body := clean.substr(open + 1, close - open - 1)
		pos = close + 1
		if selector_text.begins_with("@"):
			# Blocks like @media nest rules; skip to the end of the block.
			var depth := body.count("{")
			while depth > 0 and pos < clean.length():
				var next := clean.find("}", pos)
				if next < 0:
					pos = clean.length()
					break
				depth -= 1
				pos = next + 1
			continue
		var decls := _declarations(body)
		for sel in selector_text.split(","):
			var parsed := _selector(sel.strip_edges())
			if not parsed.is_empty():
				_rules.append({"sel": parsed, "decls": decls, "order": _rules.size()})
	_rules.sort_custom(func(a, b):
		if a["sel"]["spec"] != b["sel"]["spec"]:
			return a["sel"]["spec"] < b["sel"]["spec"]
		return a["order"] < b["order"])


static func _selector(s: String) -> Dictionary:
	var re := RegEx.create_from_string("^([A-Za-z][\\w-]*|\\*)?((?:[.#][\\w-]+)*)$")
	var m := re.search(s)
	if s == "" or m == null:
		return {}
	var out := {"tag": "", "id": "", "classes": [], "spec": 0}
	var tag := m.get_string(1).to_lower()
	if tag != "" and tag != "*":
		out["tag"] = tag
		out["spec"] += 1
	var rest := m.get_string(2)
	var parts := RegEx.create_from_string("([.#])([\\w-]+)")
	for p in parts.search_all(rest):
		if p.get_string(1) == ".":
			out["classes"].append(p.get_string(2))
			out["spec"] += 10
		else:
			out["id"] = p.get_string(2)
			out["spec"] += 100
	return out


static func _declarations(body: String) -> Dictionary:
	var out := {}
	for part in body.split(";"):
		var colon := part.find(":")
		if colon <= 0:
			continue
		var key := part.substr(0, colon).strip_edges().to_lower()
		var value := part.substr(colon + 1).strip_edges()
		value = value.trim_suffix("!important").strip_edges()
		if key != "" and value != "":
			out[key] = value
	return out


func _matches(sel: Dictionary, el: Dictionary) -> bool:
	if sel["tag"] != "" and sel["tag"] != el["tag"]:
		return false
	if sel["id"] != "" and sel["id"] != str(el["attrs"].get("id", "")):
		return false
	if not sel["classes"].is_empty():
		var classes := str(el["attrs"].get("class", "")).split(" ", false)
		for c in sel["classes"]:
			if not classes.has(c):
				return false
	return true


# --- Style --------------------------------------------------------------------

func _initial_style() -> Dictionary:
	return {"fill": "black", "font-size": str(DEFAULT_FONT_SIZE)}


## The computed style of `el`: inherited properties from `parent`, then
## presentation attributes, style sheet rules and the style attribute.
func _style_for(el: Dictionary, parent: Dictionary) -> Dictionary:
	var out := {}
	for key in INHERITED:
		if parent.has(key):
			out[key] = parent[key]
	var attrs: Dictionary = el["attrs"]
	for key in PRESENTATION:
		if attrs.has(key):
			out[key] = str(attrs[key]).strip_edges()
	for rule in _rules:
		if _matches(rule["sel"], el):
			out.merge(rule["decls"], true)
	if attrs.has("style"):
		out.merge(_declarations(str(attrs["style"])), true)
	for key in out.keys():
		if str(out[key]) == "inherit":
			if parent.has(key):
				out[key] = parent[key]
			else:
				out.erase(key)
	# Font sizes in em or % are relative to the parent's size.
	if out.has("font-size"):
		var parent_size := _length(parent.get("font-size", str(DEFAULT_FONT_SIZE)), DEFAULT_FONT_SIZE, DEFAULT_FONT_SIZE, 0.0)
		out["font-size"] = str(_font_size(str(out["font-size"]), parent_size))
	return out


static func _font_size(value: String, parent_size: float) -> float:
	var named := {"xx-small": 9.0, "x-small": 10.0, "small": 13.0, "medium": 16.0, "large": 18.0, "x-large": 24.0, "xx-large": 32.0}
	if named.has(value):
		return named[value]
	if value == "larger":
		return parent_size * 1.2
	if value == "smaller":
		return parent_size / 1.2
	var v := _length(value, parent_size, parent_size, parent_size)
	return v if v > 0.0 else parent_size


# --- Lengths, transforms ----------------------------------------------------------

## A length in pixels. `percent_of` is what 100% is (a negative value makes
## percentages unreadable, giving `fallback`).
static func _length(value: Variant, fallback: float, font_size: float, percent_of: float) -> float:
	var s := str(value).strip_edges().to_lower()
	if s == "":
		return fallback
	var units := {"px": 1.0, "pt": 4.0 / 3.0, "pc": 16.0, "mm": 96.0 / 25.4, "cm": 96.0 / 2.54, "in": 96.0, "q": 96.0 / 101.6}
	var factor := 1.0
	var num := s
	if s.ends_with("%"):
		if percent_of < 0.0:
			return fallback
		num = s.trim_suffix("%")
		factor = percent_of / 100.0
	elif s.ends_with("em") and not s.ends_with("rem"):
		num = s.trim_suffix("em")
		factor = font_size
	elif s.ends_with("rem"):
		num = s.trim_suffix("rem")
		factor = DEFAULT_FONT_SIZE
	elif s.ends_with("ex"):
		num = s.trim_suffix("ex")
		factor = font_size * 0.5
	else:
		for unit in units:
			if s.ends_with(unit):
				num = s.trim_suffix(unit)
				factor = units[unit]
				break
	num = num.strip_edges()
	if not num.is_valid_float():
		return fallback
	var v := num.to_float() * factor
	if is_nan(v) or is_inf(v):
		return fallback
	return clampf(v, -MAX_COORD, MAX_COORD)


func _len_x(el: Dictionary, key: String, fallback := 0.0) -> float:
	return _length(el["attrs"].get(key, ""), fallback, DEFAULT_FONT_SIZE, _viewport.x)


func _len_y(el: Dictionary, key: String, fallback := 0.0) -> float:
	return _length(el["attrs"].get(key, ""), fallback, DEFAULT_FONT_SIZE, _viewport.y)


func _len_d(el: Dictionary, key: String, fallback := 0.0) -> float:
	return _length(el["attrs"].get(key, ""), fallback, DEFAULT_FONT_SIZE, _viewport.length() / sqrt(2.0))


static func _numbers(s: String) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for part in s.replace(",", " ").split(" ", false):
		if part.is_valid_float():
			var v := part.to_float()
			if not is_nan(v) and not is_inf(v):
				out.append(v)
	return out


static func _view_box(el: Dictionary) -> Rect2:
	var n := _numbers(str(el["attrs"].get("viewBox", "")))
	if n.size() != 4 or n[2] <= 0.0 or n[3] <= 0.0:
		return Rect2()
	return Rect2(n[0], n[1], n[2], n[3])


## Maps a view box into `viewport`, honouring preserveAspectRatio.
static func _viewbox_transform(vb: Rect2, viewport: Rect2, aspect: String) -> Transform2D:
	if not vb.has_area():
		return Transform2D(0.0, viewport.position)
	var parts := aspect.strip_edges().split(" ", false)
	var align := parts[0] if parts.size() > 0 else "xMidYMid"
	var slice := parts.size() > 1 and parts[1] == "slice"
	var sx := viewport.size.x / vb.size.x
	var sy := viewport.size.y / vb.size.y
	if align != "none":
		var s := maxf(sx, sy) if slice else minf(sx, sy)
		sx = s
		sy = s
	var tx := viewport.position.x - vb.position.x * sx
	var ty := viewport.position.y - vb.position.y * sy
	if align != "none":
		var extra := viewport.size - vb.size * Vector2(sx, sy)
		if align.contains("xMid"):
			tx += extra.x * 0.5
		elif align.contains("xMax"):
			tx += extra.x
		if align.contains("YMid"):
			ty += extra.y * 0.5
		elif align.contains("YMax"):
			ty += extra.y
	return Transform2D(Vector2(sx, 0), Vector2(0, sy), Vector2(tx, ty))


## Reads a transform list ("translate(10 20) rotate(45)").
static func parse_transform(s: String) -> Transform2D:
	var out := Transform2D.IDENTITY
	var rest := s
	var guard := 0
	while guard < 64:
		guard += 1
		var open := rest.find("(")
		var close := rest.find(")")
		if open < 0 or close < open:
			break
		var fn := rest.substr(0, open).strip_edges().trim_prefix(",").strip_edges().to_lower()
		var args := _numbers(rest.substr(open + 1, close - open - 1))
		rest = rest.substr(close + 1)
		var m := Transform2D.IDENTITY
		match fn:
			"matrix":
				if args.size() != 6:
					return out
				m = Transform2D(Vector2(args[0], args[1]), Vector2(args[2], args[3]), Vector2(args[4], args[5]))
			"translate":
				if args.is_empty():
					return out
				m = Transform2D(0.0, Vector2(args[0], args[1] if args.size() > 1 else 0.0))
			"scale":
				if args.is_empty():
					return out
				m = Transform2D(Vector2(args[0], 0), Vector2(0, args[1] if args.size() > 1 else args[0]), Vector2.ZERO)
			"rotate":
				if args.is_empty():
					return out
				m = Transform2D(deg_to_rad(args[0]), Vector2.ZERO)
				if args.size() >= 3:
					var c := Vector2(args[1], args[2])
					m = Transform2D(0.0, c) * m * Transform2D(0.0, -c)
			"skewx":
				if args.is_empty():
					return out
				m = Transform2D(Vector2(1, 0), Vector2(tan(deg_to_rad(args[0])), 1), Vector2.ZERO)
			"skewy":
				if args.is_empty():
					return out
				m = Transform2D(Vector2(1, tan(deg_to_rad(args[0]))), Vector2(0, 1), Vector2.ZERO)
			_:
				return out
		out = out * m
	return out


func _own_transform(el: Dictionary) -> Transform2D:
	var t := str(el["attrs"].get("transform", ""))
	return parse_transform(t) if t != "" else Transform2D.IDENTITY


## Splits an affine map into a layer's box transform when it has no skew:
## {"ok", "scale": Vector2, "rotation" (degrees, editor convention), "flip"}.
static func decompose(m: Transform2D) -> Dictionary:
	var x := m.x
	var y := m.y
	var sx := x.length()
	var sy := y.length()
	if sx < 1e-9 or sy < 1e-9 or absf(x.dot(y)) > 1e-6 * sx * sy:
		return {"ok": false}
	var det := x.x * y.y - x.y * y.x
	var flip := det < 0.0
	var angle := atan2(-x.y, -x.x) if flip else atan2(x.y, x.x)
	var rotation := DesignNode.normalize_degrees(-rad_to_deg(angle))
	if absf(rotation) < 1e-6:
		rotation = 0.0
	return {"ok": true, "scale": Vector2(sx, sy), "rotation": rotation, "flip": flip}


## Puts a box of `local` (in the element's user space) through `m` onto a
## rectangle or ellipse layer. Returns false when `m` skews the box.
static func place_box(node: DesignNode, local: Rect2, m: Transform2D) -> bool:
	var parts := decompose(m)
	if not parts["ok"]:
		return false
	var s: Vector2 = parts["scale"]
	node.size = local.size * s
	var center := m * local.get_center()
	node.position = center - node.size * 0.5
	node.rotation = parts["rotation"]
	node.flip_x = parts["flip"]
	node.flip_y = false
	return true


# --- Tree -------------------------------------------------------------------------

func _emit_children(el: Dictionary, ctm: Transform2D, style: Dictionary, parent_id: String, depth: int) -> void:
	var children: Array = el["children"]
	if el["tag"] == "switch":
		# A switch draws its first child that applies; take the first element.
		children = children.filter(func(c): return c["tag"] != "#text").slice(0, 1)
	for child in children:
		if _out.size() >= MAX_LAYERS:
			return
		_emit(child, ctm, style, parent_id, depth + 1)


func _emit(el: Dictionary, parent_ctm: Transform2D, parent_style: Dictionary, parent_id: String, depth: int) -> void:
	var tag: String = el["tag"]
	if tag == "#text" or tag == "#foreign" or SKIPPED.has(tag) or depth > MAX_DEPTH:
		return
	var style := _style_for(el, parent_style)
	if str(style.get("display", "")) == "none":
		return
	var ctm := parent_ctm * _own_transform(el)
	var start := _out.size()
	var clip_ref := _url_id(str(style.get("clip-path", "")))
	var mask_ref := _url_id(str(style.get("mask", "")))
	var clip_el: Dictionary = _ids.get(clip_ref, {}) if clip_ref != "" else {}
	var mask_el: Dictionary = _ids.get(mask_ref, {}) if mask_ref != "" else {}
	if not clip_el.is_empty() and clip_el["tag"] != "clippath":
		clip_el = {}
	if not mask_el.is_empty() and mask_el["tag"] != "mask":
		mask_el = {}
	var wrapper: DesignNode = null
	if not clip_el.is_empty() or not mask_el.is_empty():
		wrapper = DesignNode.create(DesignNode.TYPE_GROUP)
		wrapper.name = "Mask group"
		wrapper.parent_id = parent_id
		_out.append(wrapper)
		parent_id = wrapper.id
	var content_start := _out.size()
	match tag:
		"svg":
			_emit_nested_svg(el, ctm, style, parent_id, depth)
		"g", "a", "switch":
			_emit_group(el, ctm, style, parent_id, depth)
		"use":
			_emit_use(el, ctm, style, parent_id, depth)
		"text":
			_add(_text_node(el, ctm, style), el, style, parent_id)
		"image":
			_add(_image_node(el, ctm), el, style, parent_id)
		_:
			if SHAPES.has(tag):
				_add(_shape_node(el, ctm, style), el, style, parent_id)
	if wrapper == null:
		return
	if _out.size() == content_start:
		_out.resize(start)
		return
	var content_bounds := _bounds_from(content_start)
	var mask: DesignNode = null
	var mask_nodes: Array = []
	if not clip_el.is_empty():
		mask = _clip_node(clip_el, ctm, content_bounds)
		if mask != null:
			mask.parent_id = wrapper.id
			mask_nodes = [mask]
	elif not mask_el.is_empty():
		mask_nodes = _mask_nodes(mask_el, ctm, wrapper.id, depth)
	if mask_nodes.is_empty():
		# Nothing to clip with: keep the content in a plain group.
		wrapper.name = "Group"
		return
	var tail := _out.slice(content_start)
	_out.resize(content_start)
	_out.append_array(mask_nodes)
	_out.append_array(tail)


func _emit_group(el: Dictionary, ctm: Transform2D, style: Dictionary, parent_id: String, depth: int) -> void:
	var group := DesignNode.create(DesignNode.TYPE_GROUP)
	group.name = _name_for(el, "Group")
	group.parent_id = parent_id
	group.opacity = _opacity(style)
	var start := _out.size()
	_out.append(group)
	_emit_children(el, ctm, style, group.id, depth)
	if _out.size() == start + 1:
		_out.resize(start)


func _emit_nested_svg(el: Dictionary, ctm: Transform2D, style: Dictionary, parent_id: String, depth: int) -> void:
	var x := _len_x(el, "x")
	var y := _len_y(el, "y")
	var w := _len_x(el, "width", _viewport.x)
	var h := _len_y(el, "height", _viewport.y)
	var inner := ctm * _viewbox_transform(_view_box(el), Rect2(x, y, w, h), str(el["attrs"].get("preserveAspectRatio", "")))
	_emit_group(el, inner, style, parent_id, depth)


func _emit_use(el: Dictionary, ctm: Transform2D, style: Dictionary, parent_id: String, depth: int) -> void:
	var ref := _href_id(el)
	if ref == "" or not _ids.has(ref) or _use_stack.has(ref) or _use_stack.size() >= MAX_USE_DEPTH:
		return
	var target: Dictionary = _ids[ref]
	var shifted := ctm * Transform2D(0.0, Vector2(_len_x(el, "x"), _len_y(el, "y")))
	_use_stack.append(ref)
	if target["tag"] == "symbol":
		var w := _len_x(el, "width", _viewport.x)
		var h := _len_y(el, "height", _viewport.y)
		var inner := shifted * _viewbox_transform(_view_box(target), Rect2(0, 0, w, h), str(target["attrs"].get("preserveAspectRatio", "")))
		var sym_style := _style_for(target, style)
		var group := DesignNode.create(DesignNode.TYPE_GROUP)
		group.name = _name_for(target, "Group")
		group.parent_id = parent_id
		group.opacity = _opacity(sym_style)
		var start := _out.size()
		_out.append(group)
		_emit_children(target, inner, sym_style, group.id, depth)
		if _out.size() == start + 1:
			_out.resize(start)
	elif not SKIPPED.has(target["tag"]):
		_emit(target, shifted, style, parent_id, depth + 1)
	_use_stack.pop_back()


## Adds a leaf layer with its name, opacity and visibility.
func _add(node: DesignNode, el: Dictionary, style: Dictionary, parent_id: String) -> void:
	if node == null:
		return
	if node.type != DesignNode.TYPE_TEXT:
		node.name = _name_for(el, node.name)
	node.parent_id = parent_id
	node.opacity = _opacity(style)
	if str(style.get("visibility", "visible")) in ["hidden", "collapse"]:
		node.visible = false
	_out.append(node)


func _name_for(el: Dictionary, fallback: String) -> String:
	for key in ["data-name", "inkscape:label", "id"]:
		var v := str(el["attrs"].get(key, "")).strip_edges()
		if v != "":
			return v.left(120)
	return fallback


static func _opacity(style: Dictionary) -> float:
	return _unit_value(str(style.get("opacity", "1")), 1.0)


## A number from 0 to 1, also written as a percentage.
static func _unit_value(s: String, fallback: float) -> float:
	s = s.strip_edges()
	if s.ends_with("%"):
		s = s.trim_suffix("%")
		return clampf(s.to_float() / 100.0, 0.0, 1.0) if s.is_valid_float() else fallback
	return clampf(s.to_float(), 0.0, 1.0) if s.is_valid_float() else fallback


static func _url_id(s: String) -> String:
	s = s.strip_edges()
	if not s.begins_with("url("):
		return ""
	var close := s.find(")")
	if close < 0:
		return ""
	var inner := s.substr(4, close - 4).strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
	# Only references into this document; anything else is external.
	return inner.substr(1) if inner.begins_with("#") else ""


static func _href_id(el: Dictionary) -> String:
	var href := str(el["attrs"].get("href", el["attrs"].get("xlink:href", ""))).strip_edges()
	return href.substr(1) if href.begins_with("#") else ""


## Bounds of the layers added from `start` on (leaves only: groups are fitted
## to their children later).
func _bounds_from(start: int) -> Rect2:
	var out := Rect2()
	var first := true
	for i in range(start, _out.size()):
		var node: DesignNode = _out[i]
		if node.is_group():
			continue
		var b := node.get_bounds()
		out = b if first else out.merge(b)
		first = false
	return out


# --- Shapes -------------------------------------------------------------------------

## The element's geometry as a path set in its own user space, with its box.
func _geometry(el: Dictionary) -> Dictionary:
	match el["tag"]:
		"rect":
			var r := Rect2(_len_x(el, "x"), _len_y(el, "y"), _len_x(el, "width"), _len_y(el, "height"))
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return {}
			var rx := _len_x(el, "rx", -1.0)
			var ry := _len_y(el, "ry", -1.0)
			if rx < 0.0 and ry < 0.0:
				rx = 0.0
				ry = 0.0
			elif rx < 0.0:
				rx = ry
			elif ry < 0.0:
				ry = rx
			rx = minf(rx, r.size.x * 0.5)
			ry = minf(ry, r.size.y * 0.5)
			return {"kind": "rect", "box": r, "rx": rx, "ry": ry, "paths": SvgPath.rect(r, rx, ry)}
		"circle", "ellipse":
			var c := Vector2(_len_x(el, "cx"), _len_y(el, "cy"))
			var rx := _len_d(el, "r") if el["tag"] == "circle" else _len_x(el, "rx", -1.0)
			var ry := rx if el["tag"] == "circle" else _len_y(el, "ry", -1.0)
			if rx < 0.0:
				rx = ry
			if ry < 0.0:
				ry = rx
			if rx <= 0.0 or ry <= 0.0:
				return {}
			return {"kind": "ellipse", "box": Rect2(c - Vector2(rx, ry), Vector2(rx, ry) * 2.0), "paths": SvgPath.ellipse(c, rx, ry)}
		"line":
			var a := Vector2(_len_x(el, "x1"), _len_y(el, "y1"))
			var b := Vector2(_len_x(el, "x2"), _len_y(el, "y2"))
			return {"kind": "line", "a": a, "b": b, "box": Rect2(a, Vector2.ZERO).expand(b)}
		"polyline", "polygon":
			var paths := SvgPath.polyline(str(el["attrs"].get("points", "")), el["tag"] == "polygon")
			return {} if paths.is_empty() else {"kind": "path", "paths": paths, "box": SvgPath.bounds(paths)}
		"path":
			var paths := SvgPath.parse(str(el["attrs"].get("d", "")))
			return {} if paths.is_empty() else {"kind": "path", "paths": paths, "box": SvgPath.bounds(paths)}
	return {}


static func _scale_of(m: Transform2D) -> float:
	return sqrt(absf(m.determinant()))


func _shape_node(el: Dictionary, ctm: Transform2D, style: Dictionary) -> DesignNode:
	var geo := _geometry(el)
	if geo.is_empty():
		return null
	var node: DesignNode = null
	match geo["kind"]:
		"line":
			node = DesignNode.create(DesignNode.TYPE_LINE)
			node.name = "Line"
			var a: Vector2 = ctm * geo["a"]
			var b: Vector2 = ctm * geo["b"]
			node.position = a
			node.size = b - a
			var cap := str(style.get("stroke-linecap", "butt"))
			if cap == "round" or cap == "square":
				node.start_cap = cap
				node.end_cap = cap
		"rect":
			var parts := decompose(ctm)
			var ok: bool = parts["ok"]
			if ok and geo["rx"] > 0.0:
				var s: Vector2 = parts["scale"]
				ok = absf(geo["rx"] * s.x - geo["ry"] * s.y) < 0.01
			if ok:
				node = DesignNode.create(DesignNode.TYPE_RECT)
				node.name = "Rectangle"
				place_box(node, geo["box"], ctm)
				node.corner_radius = geo["rx"] * parts["scale"].x
		"ellipse":
			node = DesignNode.create(DesignNode.TYPE_ELLIPSE)
			node.name = "Ellipse"
			if not place_box(node, geo["box"], ctm):
				node = null
	if node == null:
		var paths := SvgPath.transformed(geo["paths"], ctm)
		if str(style.get("fill-rule", "nonzero")) == "evenodd":
			paths = SvgPath.orient_even_odd(paths)
		node = vector_node(paths)
		if node == null:
			return null
	_paint(node, style, ctm, geo["box"], geo["kind"] == "line")
	return node


## A vector layer for a path set in document coordinates.
static func vector_node(paths: Array) -> DesignNode:
	if paths.is_empty():
		return null
	var node := DesignNode.create(DesignNode.TYPE_VECTOR)
	node.name = "Vector"
	var props := DesignNode.path_set_props(paths)
	for key in ["x", "y", "width", "height"]:
		if is_nan(float(props[key])) or absf(float(props[key])) > MAX_COORD * 10.0:
			return null
	node.apply_dict(props, false)
	return node


# --- Paint ----------------------------------------------------------------------------

func _paint(node: DesignNode, style: Dictionary, ctm: Transform2D, local_box: Rect2, is_line: bool) -> void:
	node.fills = []
	if not is_line:
		var fill := _paint_for(str(style.get("fill", "black")), _unit_value(str(style.get("fill-opacity", "1")), 1.0), style, node, ctm, local_box)
		if not fill.is_empty():
			node.fills = [fill]
	node.strokes = []
	var stroke := _paint_for(str(style.get("stroke", "none")), _unit_value(str(style.get("stroke-opacity", "1")), 1.0), style, node, ctm, local_box)
	var width := _length(style.get("stroke-width", "1"), 1.0, DEFAULT_FONT_SIZE, _viewport.length() / sqrt(2.0)) * _scale_of(ctm)
	if not stroke.is_empty() and width > 0.0:
		node.strokes = [stroke]
		node.stroke_width = snappedf(width, 0.001)
	node.stroke_align = Paint.STROKE_CENTER


## A paint for a fill or stroke value, or {} for none.
func _paint_for(value: String, opacity: float, style: Dictionary, node: DesignNode, ctm: Transform2D, local_box: Rect2) -> Dictionary:
	value = value.strip_edges()
	if value == "" or value == "none" or value == "transparent":
		return {}
	if value.begins_with("url("):
		var id := _url_id(value)
		var target: Dictionary = _ids.get(id, {})
		if target.has("tag") and (target["tag"] == "lineargradient" or target["tag"] == "radialgradient"):
			return _gradient(target, opacity, node, ctm, local_box)
		# A fallback colour may follow the reference.
		var close := value.find(")")
		value = value.substr(close + 1).strip_edges() if close >= 0 else ""
		if value == "" or value == "none":
			return {}
	if value == "currentcolor" or value == "currentColor":
		value = str(style.get("color", "black"))
	var c: Variant = parse_color(value)
	if c == null:
		return {}
	return Paint.solid(Color(c.r, c.g, c.b), clampf(c.a * opacity, 0.0, 1.0))


## A gradient attribute, following `href` to the gradients it inherits from.
func _gradient_attr(el: Dictionary, key: String, fallback: String) -> String:
	var e := el
	var seen := {}
	while not e.is_empty() and not seen.has(e):
		seen[e] = true
		if e["attrs"].has(key):
			return str(e["attrs"][key])
		var ref := _href_id(e)
		e = _ids.get(ref, {}) if ref != "" else {}
		if seen.size() > 16:
			break
	return fallback


func _gradient_stops(el: Dictionary) -> Array:
	var e := el
	var seen := {}
	while not e.is_empty() and seen.size() < 16:
		seen[e] = true
		var stops: Array = e["children"].filter(func(c): return c["tag"] == "stop")
		if not stops.is_empty():
			var out := []
			var last := 0.0
			for s in stops:
				var st := _style_for(s, {})
				var offset := _unit_value(str(s["attrs"].get("offset", "0")), 0.0)
				offset = maxf(offset, last)
				last = offset
				var c: Variant = parse_color(str(st.get("stop-color", "black")))
				if c == null:
					c = Color.BLACK
				var op: float = _unit_value(str(st.get("stop-opacity", "1")), 1.0) * c.a
				out.append({"position": offset, "color": Color(c.r, c.g, c.b).to_html(false), "opacity": clampf(op, 0.0, 1.0)})
			return out
		var ref := _href_id(e)
		var next: Dictionary = _ids.get(ref, {}) if ref != "" else {}
		if next.is_empty() or seen.has(next):
			break
		e = next
	return []


func _gradient(el: Dictionary, opacity: float, node: DesignNode, ctm: Transform2D, local_box: Rect2) -> Dictionary:
	var stops := _gradient_stops(el)
	if stops.is_empty():
		return {}
	if stops.size() == 1:
		return Paint.solid(Paint.to_color(stops[0]["color"]), stops[0]["opacity"] * opacity)
	var bbox_units := _gradient_attr(el, "gradientUnits", "objectBoundingBox") != "userSpaceOnUse"
	var space := Transform2D.IDENTITY
	if bbox_units:
		if local_box.size.x <= 0.0 or local_box.size.y <= 0.0:
			return Paint.solid(Paint.to_color(stops[-1]["color"]), stops[-1]["opacity"] * opacity)
		space = Transform2D(Vector2(local_box.size.x, 0), Vector2(0, local_box.size.y), local_box.position)
	var m := ctm * space * parse_transform(_gradient_attr(el, "gradientTransform", ""))
	var coord := func(key: String, fallback: String, axis: int) -> float:
		var raw := _gradient_attr(el, key, fallback)
		if bbox_units:
			return _unit_value(raw, 0.0) if raw.ends_with("%") else (raw.to_float() if raw.is_valid_float() else 0.0)
		var ref := _viewport.x if axis == 0 else (_viewport.y if axis == 1 else _viewport.length() / sqrt(2.0))
		return _length(raw, 0.0, DEFAULT_FONT_SIZE, ref)
	var handles: Array
	var type: String
	if el["tag"] == "lineargradient":
		type = Paint.LINEAR
		var p0 := Vector2(coord.call("x1", "0%", 0), coord.call("y1", "0%", 1))
		var p1 := Vector2(coord.call("x2", "100%", 0), coord.call("y2", "0%", 1))
		var a := m * p0
		var b := m * p1
		var d := b - a
		handles = [a, b, a + Vector2(-d.y, d.x)]
	else:
		type = Paint.RADIAL
		var c := Vector2(coord.call("cx", "50%", 0), coord.call("cy", "50%", 1))
		var r: float = coord.call("r", "50%", 2)
		if r <= 0.0:
			return Paint.solid(Paint.to_color(stops[-1]["color"]), stops[-1]["opacity"] * opacity)
		handles = [m * c, m * (c + Vector2(r, 0)), m * (c + Vector2(0, r))]
	var to_unit := Paint.unit_to_world(node).affine_inverse()
	var unit := []
	for h in handles:
		var u: Vector2 = to_unit * h
		unit.append([u.x, u.y])
	return {"type": type, "stops": stops, "handles": unit, "opacity": clampf(opacity, 0.0, 1.0), "visible": true, "blend": Paint.BLEND_NORMAL}


## Reads a CSS colour: hex, rgb(), rgba(), hsl(), hsla() or a name. Returns
## null when it is not a colour.
static func parse_color(value: String) -> Variant:
	var s := value.strip_edges().to_lower()
	if s == "":
		return null
	if s.begins_with("#"):
		var hex := s.substr(1)
		if not hex.is_valid_hex_number(false):
			return null
		match hex.length():
			3, 4:
				var full := ""
				for ch in hex:
					full += ch + ch
				hex = full
			6, 8:
				pass
			_:
				return null
		var r := hex.substr(0, 2).hex_to_int() / 255.0
		var g := hex.substr(2, 2).hex_to_int() / 255.0
		var b := hex.substr(4, 2).hex_to_int() / 255.0
		var a := hex.substr(6, 2).hex_to_int() / 255.0 if hex.length() == 8 else 1.0
		return Color(r, g, b, a)
	var open := s.find("(")
	if open > 0 and s.ends_with(")"):
		var fn := s.substr(0, open).strip_edges()
		var args := s.substr(open + 1, s.length() - open - 2).replace("/", " ").replace(",", " ").split(" ", false)
		if args.size() < 3:
			return null
		var alpha := _unit_value(args[3], 1.0) if args.size() > 3 else 1.0
		if fn == "rgb" or fn == "rgba":
			var ch := []
			for k in 3:
				var a: String = args[k]
				var v := (a.trim_suffix("%").to_float() * 2.55) if a.ends_with("%") else a.to_float()
				ch.append(clampf(v / 255.0, 0.0, 1.0))
			return Color(ch[0], ch[1], ch[2], alpha)
		if fn == "hsl" or fn == "hsla":
			var hue := fposmod(args[0].trim_suffix("deg").to_float(), 360.0) / 360.0
			var sat := clampf(args[1].trim_suffix("%").to_float() / 100.0, 0.0, 1.0)
			var light := clampf(args[2].trim_suffix("%").to_float() / 100.0, 0.0, 1.0)
			return _hsl(hue, sat, light, alpha)
		return null
	if NAMED_COLORS.has(s):
		return Color(NAMED_COLORS[s])
	return null


static func _hsl(h: float, s: float, l: float, a: float) -> Color:
	var q := l * (1.0 + s) if l < 0.5 else l + s - l * s
	var p := 2.0 * l - q
	var f := func(t: float) -> float:
		t = fposmod(t, 1.0)
		if t < 1.0 / 6.0:
			return p + (q - p) * 6.0 * t
		if t < 0.5:
			return q
		if t < 2.0 / 3.0:
			return p + (q - p) * (2.0 / 3.0 - t) * 6.0
		return p
	return Color(f.call(h + 1.0 / 3.0), f.call(h), f.call(h - 1.0 / 3.0), a)


# --- Text -----------------------------------------------------------------------------

func _text_node(el: Dictionary, ctm: Transform2D, style: Dictionary) -> DesignNode:
	var lines := PackedStringArray([""])
	var first_style := style
	var anchor_pos := Vector2(_len_x(el, "x"), _len_y(el, "y"))
	var have_pos: bool = el["attrs"].has("x") or el["attrs"].has("y")
	var have_style := false
	for child in el["children"]:
		if child["tag"] == "#text":
			_append_text(lines, child["text"])
		elif child["tag"] == "tspan":
			var ts := _style_for(child, style)
			if str(ts.get("display", "")) == "none":
				continue
			var new_line: bool = child["attrs"].has("y") or (child["attrs"].has("dy") and _len_y(child, "dy") != 0.0)
			if new_line and lines[-1].strip_edges() != "":
				lines[-1] = lines[-1].strip_edges()
				lines.append("")
			if not have_pos and (child["attrs"].has("x") or child["attrs"].has("y")):
				anchor_pos = Vector2(_len_x(child, "x", anchor_pos.x), _len_y(child, "y", anchor_pos.y))
				have_pos = true
			if not have_style and lines.size() == 1 and lines[0].strip_edges() == "":
				first_style = ts
				have_style = true
			_append_text(lines, _text_of_deep(child))
	var parts := []
	for line in lines:
		parts.append(line.strip_edges())
	while not parts.is_empty() and parts[-1] == "":
		parts.pop_back()
	var content := "\n".join(parts)
	if content.strip_edges() == "":
		return null
	var node := DesignNode.create(DesignNode.TYPE_TEXT)
	var scale := _scale_of(ctm)
	var font_size := _length(first_style.get("font-size", str(DEFAULT_FONT_SIZE)), DEFAULT_FONT_SIZE, DEFAULT_FONT_SIZE, DEFAULT_FONT_SIZE)
	var weight := _font_weight(str(first_style.get("font-weight", "400")))
	var italic := str(first_style.get("font-style", "normal")) in ["italic", "oblique"]
	var props := {
		"text": content,
		"font_family": _font_family(str(first_style.get("font-family", ""))),
		"font_weight": weight,
		"font_italic": italic,
		"font_size": clampf(snappedf(font_size * scale, 0.01), 1.0, 10000.0),
		"text_resize": DesignNode.RESIZE_AUTO_WIDTH,
	}
	var anchor := str(first_style.get("text-anchor", "start"))
	props["text_align"] = {"middle": DesignNode.ALIGN_CENTER, "end": DesignNode.ALIGN_RIGHT}.get(anchor, DesignNode.ALIGN_LEFT)
	var spacing := str(first_style.get("letter-spacing", "normal"))
	if spacing != "normal":
		props["letter_spacing"] = _length(spacing, 0.0, font_size, font_size) * scale
	var deco := str(first_style.get("text-decoration", ""))
	if deco.contains("underline"):
		props["text_decoration"] = TextStyles.DECORATION_UNDERLINE
	elif deco.contains("line-through"):
		props["text_decoration"] = TextStyles.DECORATION_STRIKETHROUGH
	node.apply_dict(props, false)
	node.fit_text()
	var paint := _paint_for(str(first_style.get("fill", "black")), _unit_value(str(first_style.get("fill-opacity", "1")), 1.0), first_style, node, ctm, Rect2())
	node.fills = [paint] if not paint.is_empty() and paint["type"] == Paint.SOLID else [Paint.solid(Color.BLACK)]
	# Put the first baseline at the anchor point, turned with the transform.
	var layout := node.get_text_layout()
	var baseline := float(layout.lines[0]["baseline"]) if not layout.lines.is_empty() else font_size * scale * 0.8
	var ax: float = float({DesignNode.ALIGN_CENTER: 0.5, DesignNode.ALIGN_RIGHT: 1.0}.get(props["text_align"], 0.0)) * node.size.x
	var p := ctm * anchor_pos
	var parts_xf := decompose(ctm)
	var turn := Transform2D.IDENTITY
	if parts_xf["ok"]:
		node.rotation = parts_xf["rotation"]
		node.flip_x = parts_xf["flip"]
		turn = node.get_transform()
		turn.origin = Vector2.ZERO
	var offset := Vector2(ax, baseline) - node.size * 0.5
	var center := p - turn * offset
	node.position = center - node.size * 0.5
	return node


func _append_text(lines: PackedStringArray, raw: String) -> void:
	var s := raw.replace("\r", " ").replace("\n", " ").replace("\t", " ")
	while s.contains("  "):
		s = s.replace("  ", " ")
	if lines[-1] == "" or lines[-1].ends_with(" "):
		s = s.lstrip(" ")
	lines[-1] = lines[-1] + s


static func _text_of_deep(el: Dictionary) -> String:
	var out := ""
	for child in el.get("children", []):
		if child["tag"] == "#text":
			out += child["text"]
		elif child["tag"] == "tspan":
			out += _text_of_deep(child)
	return out


static func _font_weight(s: String) -> int:
	match s.strip_edges():
		"normal":
			return 400
		"bold", "bolder":
			return 700
		"lighter":
			return 300
	if s.is_valid_int():
		return clampi(snappedi(s.to_int(), 100), 100, 900)
	return 400


static func _font_family(value: String) -> String:
	var families := FontLibrary.get_families()
	for part in value.split(","):
		var name := part.strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'").strip_edges()
		if name == "":
			continue
		for f in families:
			if f.to_lower() == name.to_lower():
				return f
	return FontLibrary.DEFAULT_FAMILY


# --- Images -----------------------------------------------------------------------------

func _image_node(el: Dictionary, ctm: Transform2D) -> DesignNode:
	if _doc == null:
		return null
	var href := str(el["attrs"].get("href", el["attrs"].get("xlink:href", ""))).strip_edges()
	# Only images embedded in the markup: nothing is ever fetched.
	if not href.begins_with("data:"):
		return null
	var comma := href.find(",")
	if comma < 0 or not href.substr(0, comma).contains(";base64"):
		return null
	var data := href.substr(comma + 1).replace(" ", "").replace("\n", "").replace("\r", "").replace("\t", "")
	if data.length() > MAX_IMAGE_BYTES * 4 / 3 + 4:
		return null
	var bytes := Marshalls.base64_to_raw(data)
	if bytes.is_empty() or href.substr(0, comma).contains("svg"):
		return null
	var key := _doc.add_image(bytes)
	if key == "":
		return null
	var natural := _doc.get_image_size(key)
	var w := _len_x(el, "width", natural.x)
	var h := _len_y(el, "height", natural.y)
	if w <= 0.0 or h <= 0.0:
		return null
	var node := DesignNode.create(DesignNode.TYPE_RECT)
	node.name = "Image"
	var box := Rect2(_len_x(el, "x"), _len_y(el, "y"), w, h)
	if not place_box(node, box, ctm):
		var b := ctm * box
		node.position = b.position
		node.size = b.size
	var fit := str(el["attrs"].get("preserveAspectRatio", "")).strip_edges()
	var mode := ImagePaint.MODE_CROP if fit.begins_with("none") else (ImagePaint.MODE_FILL if fit.ends_with("slice") else ImagePaint.MODE_FIT)
	node.fills = [Paint.image(key, mode)]
	node.strokes = []
	return node


# --- Clipping and masks ---------------------------------------------------------------------

## One vector layer, used as a vector mask, with every shape of a <clipPath>.
func _clip_node(clip_el: Dictionary, ctm: Transform2D, content_bounds: Rect2) -> DesignNode:
	var base := ctm * _own_transform(clip_el)
	if str(clip_el["attrs"].get("clipPathUnits", "")) == "objectBoundingBox":
		if not content_bounds.has_area():
			return null
		# The content bounds are in document space already.
		base = Transform2D(Vector2(content_bounds.size.x, 0), Vector2(0, content_bounds.size.y), content_bounds.position) * _own_transform(clip_el)
	var all := []
	var clip_style := _style_for(clip_el, {})
	for child in clip_el["children"]:
		_clip_paths(child, base, clip_style, all, 0)
	if all.is_empty():
		return null
	var node := vector_node(all)
	if node == null:
		return null
	node.name = _name_for(clip_el, "Clip path")
	node.fills = [Paint.solid(Color.BLACK)]
	node.strokes = []
	node.is_mask = true
	node.mask_type = DesignNode.MASK_VECTOR
	return node


func _clip_paths(el: Dictionary, ctm: Transform2D, parent_style: Dictionary, out: Array, depth: int) -> void:
	if el["tag"] == "#text" or depth > 8:
		return
	var style := _style_for(el, parent_style)
	if str(style.get("display", "")) == "none" or str(style.get("visibility", "")) == "hidden":
		return
	var m := ctm * _own_transform(el)
	if el["tag"] == "use":
		var ref := _href_id(el)
		if ref != "" and _ids.has(ref) and not _use_stack.has(ref):
			_use_stack.append(ref)
			_clip_paths(_ids[ref], m * Transform2D(0.0, Vector2(_len_x(el, "x"), _len_y(el, "y"))), style, out, depth + 1)
			_use_stack.pop_back()
		return
	if el["tag"] == "g":
		for child in el["children"]:
			_clip_paths(child, m, style, out, depth + 1)
		return
	if not SHAPES.has(el["tag"]) or el["tag"] == "line":
		return
	var geo := _geometry(el)
	if geo.is_empty():
		return
	var paths := SvgPath.transformed(geo["paths"], m)
	if str(style.get("clip-rule", "nonzero")) == "evenodd":
		paths = SvgPath.orient_even_odd(paths)
	for sp in paths:
		var copy: Dictionary = sp.duplicate()
		copy["closed"] = true
		out.append(copy)


## The layers of a <mask> as a luminance mask: its only layer, or a group of
## them.
func _mask_nodes(mask_el: Dictionary, ctm: Transform2D, parent_id: String, depth: int) -> Array:
	var start := _out.size()
	var holder := DesignNode.create(DesignNode.TYPE_GROUP)
	holder.name = _name_for(mask_el, "Mask")
	holder.parent_id = parent_id
	_out.append(holder)
	var style := _style_for(mask_el, _initial_style())
	_emit_children(mask_el, ctm, style, holder.id, depth)
	var made := _out.slice(start)
	_out.resize(start)
	if made.size() <= 1:
		return []
	var direct := made.filter(func(n): return n.parent_id == holder.id)
	if direct.size() == 1:
		made.pop_front()
		var only: DesignNode = direct[0]
		only.parent_id = parent_id
		only.is_mask = true
		only.mask_type = DesignNode.MASK_LUMINANCE
		return made
	holder.is_mask = true
	holder.mask_type = DesignNode.MASK_LUMINANCE
	return made


const NAMED_COLORS := {
	"aliceblue": "f0f8ff", "antiquewhite": "faebd7", "aqua": "00ffff", "aquamarine": "7fffd4", "azure": "f0ffff",
	"beige": "f5f5dc", "bisque": "ffe4c4", "black": "000000", "blanchedalmond": "ffebcd", "blue": "0000ff",
	"blueviolet": "8a2be2", "brown": "a52a2a", "burlywood": "deb887", "cadetblue": "5f9ea0", "chartreuse": "7fff00",
	"chocolate": "d2691e", "coral": "ff7f50", "cornflowerblue": "6495ed", "cornsilk": "fff8dc", "crimson": "dc143c",
	"cyan": "00ffff", "darkblue": "00008b", "darkcyan": "008b8b", "darkgoldenrod": "b8860b", "darkgray": "a9a9a9",
	"darkgreen": "006400", "darkgrey": "a9a9a9", "darkkhaki": "bdb76b", "darkmagenta": "8b008b", "darkolivegreen": "556b2f",
	"darkorange": "ff8c00", "darkorchid": "9932cc", "darkred": "8b0000", "darksalmon": "e9967a", "darkseagreen": "8fbc8f",
	"darkslateblue": "483d8b", "darkslategray": "2f4f4f", "darkslategrey": "2f4f4f", "darkturquoise": "00ced1", "darkviolet": "9400d3",
	"deeppink": "ff1493", "deepskyblue": "00bfff", "dimgray": "696969", "dimgrey": "696969", "dodgerblue": "1e90ff",
	"firebrick": "b22222", "floralwhite": "fffaf0", "forestgreen": "228b22", "fuchsia": "ff00ff", "gainsboro": "dcdcdc",
	"ghostwhite": "f8f8ff", "gold": "ffd700", "goldenrod": "daa520", "gray": "808080", "grey": "808080", "green": "008000",
	"greenyellow": "adff2f", "honeydew": "f0fff0", "hotpink": "ff69b4", "indianred": "cd5c5c", "indigo": "4b0082",
	"ivory": "fffff0", "khaki": "f0e68c", "lavender": "e6e6fa", "lavenderblush": "fff0f5", "lawngreen": "7cfc00",
	"lemonchiffon": "fffacd", "lightblue": "add8e6", "lightcoral": "f08080", "lightcyan": "e0ffff", "lightgoldenrodyellow": "fafad2",
	"lightgray": "d3d3d3", "lightgreen": "90ee90", "lightgrey": "d3d3d3", "lightpink": "ffb6c1", "lightsalmon": "ffa07a",
	"lightseagreen": "20b2aa", "lightskyblue": "87cefa", "lightslategray": "778899", "lightslategrey": "778899", "lightsteelblue": "b0c4de",
	"lightyellow": "ffffe0", "lime": "00ff00", "limegreen": "32cd32", "linen": "faf0e6", "magenta": "ff00ff", "maroon": "800000",
	"mediumaquamarine": "66cdaa", "mediumblue": "0000cd", "mediumorchid": "ba55d3", "mediumpurple": "9370db", "mediumseagreen": "3cb371",
	"mediumslateblue": "7b68ee", "mediumspringgreen": "00fa9a", "mediumturquoise": "48d1cc", "mediumvioletred": "c71585", "midnightblue": "191970",
	"mintcream": "f5fffa", "mistyrose": "ffe4e1", "moccasin": "ffe4b5", "navajowhite": "ffdead", "navy": "000080", "oldlace": "fdf5e6",
	"olive": "808000", "olivedrab": "6b8e23", "orange": "ffa500", "orangered": "ff4500", "orchid": "da70d6", "palegoldenrod": "eee8aa",
	"palegreen": "98fb98", "paleturquoise": "afeeee", "palevioletred": "db7093", "papayawhip": "ffefd5", "peachpuff": "ffdab9",
	"peru": "cd853f", "pink": "ffc0cb", "plum": "dda0dd", "powderblue": "b0e0e6", "purple": "800080", "rebeccapurple": "663399",
	"red": "ff0000", "rosybrown": "bc8f8f", "royalblue": "4169e1", "saddlebrown": "8b4513", "salmon": "fa8072", "sandybrown": "f4a460",
	"seagreen": "2e8b57", "seashell": "fff5ee", "sienna": "a0522d", "silver": "c0c0c0", "skyblue": "87ceeb", "slateblue": "6a5acd",
	"slategray": "708090", "slategrey": "708090", "snow": "fffafa", "springgreen": "00ff7f", "steelblue": "4682b4", "tan": "d2b48c",
	"teal": "008080", "thistle": "d8bfd8", "tomato": "ff6347", "turquoise": "40e0d0", "violet": "ee82ee", "wheat": "f5deb3",
	"white": "ffffff", "whitesmoke": "f5f5f5", "yellow": "ffff00", "yellowgreen": "9acd32",
}
