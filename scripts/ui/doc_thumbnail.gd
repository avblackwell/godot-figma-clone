class_name DocThumbnail
extends Control
## Small preview of a saved design, drawn from its file.
##
## The first page is rendered the way PNG export renders it, so shadows,
## blurs, masks, blend modes and clipping all show. If that fails, the
## layers are drawn directly in a simpler way.

const MARGIN := 16.0

var document: DesignDocument
var _texture: Texture2D
var _texture_size := Vector2.ZERO
var _texture_rect := Rect2()


func load_file(path: String) -> void:
	document = DesignDocument.new()
	if document.load_from_file(path) != OK:
		document = null
	_texture = null
	_texture_size = Vector2.ZERO
	queue_redraw()


## The rendered preview, made again when the thumbnail's size changes.
## Null when there is nothing to render or rendering failed.
func get_preview() -> Texture2D:
	if document == null or document.get_node_count() == 0 or size.x <= MARGIN * 2.0 or size.y <= MARGIN * 2.0:
		return null
	if _texture_size == size:
		return _texture
	_texture_size = size
	_texture = null
	var target := DesignExporter.page_target(document)
	var bounds: Rect2 = target["bounds"]
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return null
	var fit := minf((size.x - MARGIN * 2.0) / bounds.size.x, (size.y - MARGIN * 2.0) / bounds.size.y)
	# Twice the drawn size, so the preview stays sharp on high-density screens.
	var image := DesignExporter.render_image(target, fit * 2.0)
	if image == null or image.is_empty():
		return null
	_texture = ImageTexture.create_from_image(image)
	var shown := bounds.size * fit
	_texture_rect = Rect2(size * 0.5 - shown * 0.5, shown)
	return _texture


func _draw() -> void:
	var bg := document.background if document else DesignDocument.DEFAULT_BACKGROUND
	draw_style_box(UiTheme.box(bg, 6, 0, 0), Rect2(Vector2.ZERO, size))
	if document == null or document.get_node_count() == 0:
		Icons.draw(self, "file", Rect2(size * 0.5 - Vector2(12, 12), Vector2(24, 24)), UiTheme.TEXT_SECONDARY)
		return
	var preview := get_preview()
	if preview:
		draw_texture_rect(preview, _texture_rect, false)
		return
	_draw_layers()


## The fallback: each layer drawn directly, without effects, masks or blend
## modes.
func _draw_layers() -> void:
	var bounds := document.get_content_bounds()
	var extent := bounds.size.max(Vector2.ONE)
	var scale_factor := minf((size.x - MARGIN * 2) / extent.x, (size.y - MARGIN * 2) / extent.y)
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
		PaintRenderer.draw_node(self, node, scale_factor, document)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
