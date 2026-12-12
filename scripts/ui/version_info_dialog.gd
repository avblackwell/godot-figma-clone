class_name VersionInfoDialog
extends ConfirmationDialog
## Asks for a version's title and description: "Save to version history"
## (Ctrl+Alt+S) for a new named version, or "Name this version" / "Edit
## version info" for one in the history.

## `id` is "" for a new version.
signal info_confirmed(id: String, title: String, description: String)

var title_field: LineEdit
var description_field: TextEdit
var _id := ""


func _init() -> void:
	ok_button_text = "Save"
	min_size = Vector2i(360, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var title_label := Label.new()
	title_label.text = "Title"
	title_label.theme_type_variation = "SecondaryLabel"
	box.add_child(title_label)
	title_field = LineEdit.new()
	title_field.placeholder_text = "What changed?"
	title_field.max_length = VersionHistory.TITLE_LIMIT
	box.add_child(title_field)
	var description_label := Label.new()
	description_label.text = "Description"
	description_label.theme_type_variation = "SecondaryLabel"
	box.add_child(description_label)
	description_field = TextEdit.new()
	description_field.placeholder_text = "Describe what changed"
	description_field.custom_minimum_size = Vector2(0, 80)
	description_field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(description_field)
	# Enter in the title field saves, like the Save button.
	register_text_enter(title_field)
	confirmed.connect(func(): info_confirmed.emit(_id, title_field.text, description_field.text))


## Opens the dialog for a new version (`id` "") or to edit version `id`.
func open(id := "", heading := "Save to version history", p_title := "", p_description := "") -> void:
	_id = id
	title = heading
	title_field.text = p_title
	description_field.text = p_description
	popup_centered()
	title_field.grab_focus.call_deferred()
	title_field.select_all()
