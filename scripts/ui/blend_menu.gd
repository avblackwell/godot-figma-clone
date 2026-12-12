class_name BlendMenu
extends PopupMenu
## The blend mode menu, for layers (with Pass through) and single paints.
## Hovering an entry previews it; the owner applies the preview live and
## reverts it if the menu closes without a choice.

signal blend_chosen(blend: String)
signal blend_previewed(blend: String)
signal preview_ended

var _modes: Array = []
var _chosen := false


func _init(include_pass_through := false) -> void:
	for b in Paint.BLEND_MENU:
		if b == Paint.BLEND_PASS_THROUGH and not include_pass_through:
			continue
		if b == "":
			if item_count > 0:
				add_separator()
			continue
		add_radio_check_item(Paint.BLEND_LABELS[b], _modes.size())
		set_item_metadata(item_count - 1, b)
		_modes.append(b)
	id_pressed.connect(func(id):
		_chosen = true
		blend_chosen.emit(_modes[id]))
	id_focused.connect(func(id): blend_previewed.emit(_modes[id]))
	popup_hide.connect(func():
		if not _chosen:
			preview_ended.emit())


func open(current: String, at: Vector2) -> void:
	_chosen = false
	for i in item_count:
		if not is_item_separator(i):
			set_item_checked(i, get_item_metadata(i) == current)
	popup(Rect2i(Vector2i(at), Vector2i.ZERO))
