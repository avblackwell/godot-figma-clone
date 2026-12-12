class_name ExportDialog
extends ConfirmationDialog
## The Export window (Ctrl/Cmd+Shift+E): lists everything in the file that has
## export settings, each with a checkbox, and exports the checked ones.
## When nothing has export settings yet, it offers the selection at 1x PNG.

signal export_confirmed(targets: Array)

var _list: VBoxContainer
var _empty_label: Label
var _targets: Array = []
var _checks: Array = []


func _init() -> void:
	title = "Export"
	min_size = Vector2i(360, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	_empty_label = Label.new()
	_empty_label.text = "Nothing to export yet. Select a layer and add export settings in the Export section of the design panel."
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.custom_minimum_size = Vector2(320, 0)
	box.add_child(_empty_label)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	box.add_child(_list)
	confirmed.connect(_on_confirmed)


## Fills the list from `state` and shows the window.
func open(state: AppState) -> void:
	_targets = state.get_all_export_targets()
	if _targets.is_empty() and not state.selection.is_empty():
		var defaults := [DesignExporter.make_setting()]
		_targets = state.get_selected_nodes().map(func(n): return DesignExporter.layer_target(state.document, n, defaults))
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_checks.clear()
	for target in _targets:
		var check := CheckBox.new()
		check.button_pressed = true
		check.focus_mode = Control.FOCUS_NONE
		check.text = "%s    %s" % [target["name"], describe(target["settings"])]
		check.toggled.connect(func(_on): _update_ok())
		_list.add_child(check)
		_checks.append(check)
	_empty_label.visible = _targets.is_empty()
	get_cancel_button().visible = not _targets.is_empty()
	_update_ok()
	reset_size()
	popup_centered()


## "1x PNG, 2x PNG"
static func describe(settings: Array) -> String:
	return ", ".join(settings.map(func(s): return "%s %s" % [s["scale"], s["format"]]))


func get_checked_targets() -> Array:
	var out := []
	for i in _targets.size():
		if _checks[i].button_pressed:
			out.append(_targets[i])
	return out


func _update_ok() -> void:
	if _targets.is_empty():
		ok_button_text = "OK"
		get_ok_button().disabled = false
		return
	var n := get_checked_targets().size()
	ok_button_text = "Export %d layer%s" % [n, "" if n == 1 else "s"]
	get_ok_button().disabled = n == 0


func _on_confirmed() -> void:
	var targets := get_checked_targets()
	if not targets.is_empty():
		export_confirmed.emit(targets)
