class_name DocThumbnail
extends Control
## Small preview of a saved design, drawn from its file.

var document: DesignDocument


func load_file(path: String) -> void:
	document = DesignDocument.new()
	if document.load_from_file(path) != OK:
		document = null
	queue_redraw()


func _draw() -> void:
	var bg := document.background if document else DesignDocument.DEFAULT_BACKGROUND
	draw_style_box(UiTheme.box(bg, 6, 0, 0), Rect2(Vector2.ZERO, size))
	if document == null or document.get_node_count() == 0:
		Icons.draw(self, "file", Rect2(size * 0.5 - Vector2(12, 12), Vector2(24, 24)), UiTheme.TEXT_SECONDARY)
		return
	var bounds := document.get_content_bounds()
	var margin := 16.0
	var extent := bounds.size.max(Vector2.ONE)
	var scale_factor := minf((size.x - margin * 2) / extent.x, (size.y - margin * 2) / extent.y)
	var offset := size * 0.5 - bounds.get_center() * scale_factor
	draw_set_transform(offset, 0.0, Vector2(scale_factor, scale_factor))
	# The list is depth-first, so frames paint before their children.
	for node in document.nodes:
		if node.is_group() or node.is_slice() or node.is_mask or not document.is_effectively_visible(node):
			continue
		if document.get_ancestors(node.id).any(func(a): return a.is_boolean()):
			continue
		if node.is_boolean():
			# The combined shape, in its top solid fill colour.
			var c := Color(node.fill, node.fill.a * node.opacity)
			if c.a > 0.0:
				for poly in document.get_boolean_result(node)["fills"]:
					draw_colored_polygon(poly, c)
			continue
		# Blend modes and frame clipping are left out at thumbnail size.
		PaintRenderer.draw_node(self, node, scale_factor, document)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
