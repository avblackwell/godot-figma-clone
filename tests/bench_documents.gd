extends RefCounted
## Builds large documents for the benchmark (tests/benchmark.gd).
##
## A document is a grid of "boards": top-level frames that each hold the
## kinds of layers real files are made of, so every part of the editor gets
## exercised: an auto layout header and a list of auto layout cards (with
## text and an image fill), a deep stack of nested groups, shapes with drop
## shadows and a layer blur, a vector path, a boolean group and instances of
## one shared component. A board is about 60 layers.
##
## The same seed and board count always give the same document.

const BOARD_SIZE := Vector2(640, 420)
const BOARD_GAP := 120.0
const BOARD_COLUMNS := 10

var _rng := RandomNumberGenerator.new()
var _doc: DesignDocument
var _image_key := ""
var _component_id := ""
var _count := 0


## A document with `boards` boards.
func build(boards: int, seed := 1) -> DesignDocument:
	_rng.seed = seed
	_count = 0
	_doc = DesignDocument.new()
	_doc.bake_in_background = false
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			img.set_pixel(x, y, Color(x / 63.0, y / 63.0, 0.6))
	_image_key = _doc.add_image_data(img)
	_doc.begin_batch()
	_component_id = _make_component()
	for i in boards:
		_make_board(i)
	_doc.end_batch()
	_doc.set_order(_doc.get_tree_order())
	return _doc


func _add(node: DesignNode, parent_id := "") -> DesignNode:
	node.parent_id = parent_id
	_count += 1
	if node.name == "":
		node.name = "%s %d" % [DesignNode.type_label(node.type), _count]
	_doc.add_node(node)
	return node


func _shape(type: String, pos: Vector2, size: Vector2, parent_id: String, color := Color.WHITE) -> DesignNode:
	var n := DesignNode.create(type)
	n.position = pos
	n.size = size
	n.fill = color if color != Color.WHITE else Color.from_hsv(_rng.randf(), 0.5, 0.9)
	return _add(n, parent_id)


func _text(pos: Vector2, s: String, parent_id: String, font_size := 14.0) -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_TEXT)
	n.position = pos
	n.text = s
	n.font_size = font_size
	n.fill = Color(0.1, 0.1, 0.12)
	n.auto_name = true
	n.name = s
	_add(n, parent_id)
	n.fit_text()
	return n


func _frame(pos: Vector2, size: Vector2, parent_id: String, name := "") -> DesignNode:
	var n := DesignNode.create(DesignNode.TYPE_FRAME)
	n.position = pos
	n.size = size
	n.name = name
	n.fill = Color.WHITE
	return _add(n, parent_id)


func _auto_layout(frame: DesignNode, horizontal: bool, gap: float, pad: float) -> void:
	_doc.set_node_props(frame.id, {
		"layout_mode": DesignNode.LAYOUT_HORIZONTAL if horizontal else DesignNode.LAYOUT_VERTICAL,
		"layout_gap": gap,
		"padding_left": pad, "padding_right": pad, "padding_top": pad, "padding_bottom": pad,
		"layout_sizing_h": DesignNode.SIZING_HUG,
		"layout_sizing_v": DesignNode.SIZING_HUG,
	})


func _make_component() -> String:
	var comp := _frame(Vector2(-400, 0), Vector2(160, 64), "", "Button")
	comp.component_role = DesignNode.ROLE_COMPONENT
	comp.corner_radius = 8.0
	_shape(DesignNode.TYPE_ELLIPSE, Vector2(-388, 16), Vector2(32, 32), comp.id)
	_text(Vector2(-344, 14), "Button label", comp.id)
	_text(Vector2(-344, 34), "Secondary", comp.id, 11.0)
	var icon := _shape(DesignNode.TYPE_STAR, Vector2(-268, 20), Vector2(20, 20), comp.id)
	icon.effects = [DesignEffect.create(DesignEffect.DROP_SHADOW)]
	return comp.id


func _make_board(i: int) -> void:
	var origin := Vector2(i % BOARD_COLUMNS, i / BOARD_COLUMNS) * (BOARD_SIZE + Vector2(BOARD_GAP, BOARD_GAP))
	var board := _frame(origin, BOARD_SIZE, "", "Board %d" % (i + 1))
	var o := origin
	# Header: a horizontal auto layout row.
	var header := _frame(o + Vector2(20, 20), Vector2(600, 40), board.id, "Header")
	for k in 3:
		_text(o + Vector2(20 + k * 120, 20), "Menu item %d" % (k + 1), header.id)
		_shape(DesignNode.TYPE_RECT, o + Vector2(80 + k * 120, 20), Vector2(24, 24), header.id)
	_auto_layout(header, true, 12.0, 8.0)
	# A list of cards: auto layout inside auto layout.
	var list := _frame(o + Vector2(20, 80), Vector2(260, 300), board.id, "Cards")
	for k in 4:
		var card := _frame(o + Vector2(20, 80 + k * 70), Vector2(240, 60), list.id, "Card %d" % (k + 1))
		var thumb := _shape(DesignNode.TYPE_RECT, o + Vector2(28, 88 + k * 70), Vector2(44, 44), card.id)
		if k == 0:
			thumb.fills = [Paint.image(_image_key)]
		_text(o + Vector2(80, 88 + k * 70), "Card title %d" % (k + 1), card.id, 15.0)
		_text(o + Vector2(80, 108 + k * 70), "Some longer description text", card.id, 11.0)
		_auto_layout(card, true, 8.0, 8.0)
	_auto_layout(list, false, 10.0, 10.0)
	# Nested groups, five deep.
	var parent := board.id
	var groups := []
	for depth in 5:
		var g := DesignNode.create(DesignNode.TYPE_GROUP)
		g.name = "Group %d" % (depth + 1)
		_add(g, parent)
		groups.append(g)
		_shape(DesignNode.TYPE_RECT, o + Vector2(320 + depth * 10, 90 + depth * 10), Vector2(120, 80), g.id)
		parent = g.id
	_shape(DesignNode.TYPE_ELLIPSE, o + Vector2(380, 140), Vector2(60, 60), parent)
	_shape(DesignNode.TYPE_POLYGON, o + Vector2(450, 140), Vector2(60, 60), parent)
	_shape(DesignNode.TYPE_STAR, o + Vector2(520, 140), Vector2(60, 60), parent)
	groups.reverse()
	for g in groups:
		_doc.set_node_props(g.id, {})
	# Shapes with drop shadows, and one with a layer blur.
	for k in 4:
		var s := _shape(DesignNode.TYPE_RECT, o + Vector2(320 + k * 70, 250), Vector2(56, 56), board.id)
		s.corner_radius = 8.0
		s.effects = [DesignEffect.create(DesignEffect.DROP_SHADOW)]
	var blurred := _shape(DesignNode.TYPE_ELLIPSE, o + Vector2(320, 330), Vector2(60, 60), board.id)
	blurred.effects = [DesignEffect.create(DesignEffect.LAYER_BLUR)]
	# A vector path with a stroke.
	var path := DesignNode.create(DesignNode.TYPE_VECTOR)
	path.position = o + Vector2(400, 330)
	path.size = Vector2(80, 60)
	path.path_points = PackedVector2Array([Vector2(0, 60), Vector2(20, 0), Vector2(50, 40), Vector2(80, 10)])
	path.path_in = PackedVector2Array([Vector2.ZERO, Vector2(-10, 10), Vector2.ZERO, Vector2.ZERO])
	path.path_out = PackedVector2Array([Vector2.ZERO, Vector2(10, -10), Vector2.ZERO, Vector2.ZERO])
	path.fills = []
	path.strokes = [Paint.solid(Color(0.2, 0.3, 0.9))]
	path.stroke_width = 2.0
	_add(path, board.id)
	# A boolean group of two shapes.
	var boolean := DesignNode.create_boolean(PathBoolean.OP_SUBTRACT)
	boolean.name = "Boolean %d" % i
	_add(boolean, board.id)
	_shape(DesignNode.TYPE_RECT, o + Vector2(500, 320), Vector2(60, 60), boolean.id)
	_shape(DesignNode.TYPE_ELLIPSE, o + Vector2(520, 340), Vector2(50, 50), boolean.id)
	_doc.set_node_props(boolean.id, {})
	# Every fourth board also has the rarer kinds of painting: a blend mode,
	# a mask, gradient text, a background blur and a turned layer.
	if i % 4 == 0:
		var multiply := _shape(DesignNode.TYPE_ELLIPSE, o + Vector2(560, 250), Vector2(70, 70), board.id)
		multiply.blend_mode = "multiply"
		var mask_group := DesignNode.create(DesignNode.TYPE_GROUP)
		mask_group.name = "Mask group"
		_add(mask_group, board.id)
		var mask := _shape(DesignNode.TYPE_ELLIPSE, o + Vector2(20, 380), Vector2(40, 30), mask_group.id)
		mask.is_mask = true
		_shape(DesignNode.TYPE_RECT, o + Vector2(10, 370), Vector2(60, 50), mask_group.id)
		_doc.set_node_props(mask_group.id, {})
		var fancy := _text(o + Vector2(100, 385), "Gradient text", board.id, 18.0)
		fancy.fills = [Paint.gradient(Paint.LINEAR, Color(0.9, 0.2, 0.4))]
		var glass := _shape(DesignNode.TYPE_RECT, o + Vector2(230, 370), Vector2(80, 40), board.id, Color(1, 1, 1, 0.5))
		glass.effects = [DesignEffect.create(DesignEffect.BACKGROUND_BLUR)]
		var turned := _shape(DesignNode.TYPE_RECT, o + Vector2(560, 360), Vector2(40, 24), board.id)
		turned.rotation = 30.0
		turned.strokes = [Paint.solid(Color.BLACK)]
		turned.stroke_width = 3.0
	# Two instances of the shared component.
	for k in 2:
		var main := _doc.get_node_by_id(_component_id)
		var inst := DesignNode.from_dict(main.to_dict())
		inst.id = DesignNode.generate_id()
		inst.component_role = DesignNode.ROLE_INSTANCE
		inst.component_id = _component_id
		inst.name = "Button"
		inst.position = o + Vector2(460, 20 + 60 + k * 80)
		_add(inst, board.id)
	_doc.queue_component_sync(_component_id)
