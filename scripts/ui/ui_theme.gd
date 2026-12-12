class_name UiTheme
extends RefCounted
## Light, compact editor theme built in code: white side panels, soft grey
## fields, dark menus and tooltips, and a blue accent for selection.

const PANEL := Color("#ffffff")
const BORDER := Color("#e6e6e6")
const TEXT := Color("#1e1e1e")
const TEXT_SECONDARY := Color("#8a8a8a")
## Placeholder text, disabled labels and the lightest icons.
const TEXT_TERTIARY := Color("#b3b3b3")
const HOVER := Color("#f0f0f0")
## Background of a toggled option in the panels (and the open rail item).
const SELECTED := Color("#e6e6e6")
const FIELD := Color("#f5f5f5")
const ACCENT := Color("#2b8cf2")
const ACCENT_SOFT := Color("#e2f0fe")
## Components and instances: their icons, names and canvas outlines.
## Dev Mode's own accent (its toggle and inspect highlights).
const DEV := Color("#14a36b")
const DEV_SOFT := Color("#e3f6ed")
## Padding and gaps in Dev Mode's box model and canvas overlay.
const SPACING := Color("#e2557a")
const COMPONENT := Color("#8a4fe8")
const COMPONENT_SOFT := Color("#efe6fd")
const MENU := Color("#1f1f1f")
const MENU_TEXT := Color("#ffffff")

const PANEL_WIDTH := 241.0
const ROW_HEIGHT := 32.0
## Height of fields, dropdowns and buttons inside the panels.
const FIELD_HEIGHT := 28.0
## Corner radius shared by fields, buttons and list rows.
const RADIUS := 5
## Corner radius of popovers, dialogs and menus.
const POPOVER_RADIUS := 12
## Hover border on fields and dropdowns.
const FIELD_HOVER_BORDER := Color("#d9d9d9")


static func box(bg: Color, radius := 5, margin_x := 8.0, margin_y := 4.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin_x
	sb.content_margin_right = margin_x
	sb.content_margin_top = margin_y
	sb.content_margin_bottom = margin_y
	sb.anti_aliasing = true
	return sb


static func bordered(bg: Color, border: Color, radius := 5, width := 1) -> StyleBoxFlat:
	var sb := box(bg, radius)
	sb.border_color = border
	sb.set_border_width_all(width)
	return sb


static func floating(bg: Color, radius := 12, margin := 6.0) -> StyleBoxFlat:
	var sb := box(bg, radius, margin, margin)
	sb.shadow_color = Color(0, 0, 0, 0.16)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 3)
	sb.border_color = Color(0, 0, 0, 0.06)
	sb.set_border_width_all(1)
	return sb


## Background for the contents of a floating window: rounded at the bottom
## to match the window frame, with a hairline under the title bar.
static func window_body(bg := PANEL) -> StyleBoxFlat:
	var sb := box(bg, 0, 0, 0)
	sb.corner_radius_bottom_left = POPOVER_RADIUS
	sb.corner_radius_bottom_right = POPOVER_RADIUS
	sb.border_color = BORDER
	sb.border_width_top = 1
	sb.content_margin_top = 1
	return sb


## Lets a floating window's rounded frame show through at its corners.
static func round_window(w: Window) -> void:
	w.transparent_bg = true
	w.transparent = true


## A texture from an SVG string, for theme icons (check boxes, menu marks,
## dropdown arrows) that Godot draws itself.
static func svg_texture(svg: String, scale := 1.0) -> ImageTexture:
	var img := Image.new()
	img.load_svg_from_string(svg, scale)
	return ImageTexture.create_from_image(img)


static func _hex(c: Color) -> String:
	return "#" + c.to_html(false)


static func _check_svg(fill: Color, border: Color, mark: Color, checked: bool) -> String:
	var body := '<rect x="2.5" y="2.5" width="11" height="11" rx="2.5" fill="%s" stroke="%s"/>' % [_hex(fill), _hex(border)]
	if checked:
		body += '<path d="M5 8.2l2 2L11 6" fill="none" stroke="%s" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/>' % _hex(mark)
	return '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">%s</svg>' % body


static func _mark_svg(color: Color, opacity := 1.0) -> String:
	return '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><path d="M3.5 8.5l3 3L12.5 5" fill="none" stroke="%s" stroke-opacity="%s" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>' % [_hex(color), opacity]


static func _chevron_svg(color: Color, right := false) -> String:
	var d := "M6 4.5l3.5 3.5L6 11.5" if right else "M4.5 6.5L8 10l3.5-3.5"
	return '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><path d="%s" fill="none" stroke="%s" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round"/></svg>' % [d, _hex(color)]


static func _close_svg(color: Color) -> String:
	return '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><path d="M4.5 4.5l7 7M11.5 4.5l-7 7" fill="none" stroke="%s" stroke-width="1.25" stroke-linecap="round"/></svg>' % _hex(color)


static func _switch_svg(on: bool, alpha := 1.0) -> String:
	var track := ACCENT if on else Color("#d4d4d4")
	var knob_x := 18.0 if on else 8.0
	return '<svg xmlns="http://www.w3.org/2000/svg" width="26" height="16" opacity="%s"><rect x="1" y="2" width="24" height="12" rx="6" fill="%s"/><circle cx="%s" cy="8" r="4.5" fill="#ffffff"/></svg>' % [alpha, _hex(track), knob_x]


static func _empty_texture(w: int, h: int) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(img)


## Field look for dropdowns: grey fill, a darker border on hover.
static func field_box(hover := false, margin_right := 8.0) -> StyleBoxFlat:
	var sb := bordered(FIELD, FIELD_HOVER_BORDER, RADIUS) if hover else box(FIELD, RADIUS, 8, 4)
	sb.content_margin_left = 8
	sb.content_margin_right = margin_right
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


## Primary (filled accent) and secondary (outlined) text buttons, used for
## the main and other actions of dialogs, popovers and the Home tab.
static func _button_variations(t: Theme) -> void:
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", box(ACCENT, RADIUS, 12, 6))
	t.set_stylebox("hover", "PrimaryButton", box(ACCENT.darkened(0.08), RADIUS, 12, 6))
	t.set_stylebox("pressed", "PrimaryButton", box(ACCENT.darkened(0.16), RADIUS, 12, 6))
	t.set_stylebox("hover_pressed", "PrimaryButton", box(ACCENT.darkened(0.16), RADIUS, 12, 6))
	t.set_stylebox("disabled", "PrimaryButton", box(Color(ACCENT, 0.4), RADIUS, 12, 6))
	t.set_stylebox("focus", "PrimaryButton", _focus_ring())
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(key, "PrimaryButton", Color.WHITE)
	t.set_color("font_disabled_color", "PrimaryButton", Color(1, 1, 1, 0.85))

	t.set_type_variation("SecondaryButton", "Button")
	var outline := bordered(PANEL, BORDER.darkened(0.06), RADIUS)
	outline.content_margin_left = 12
	outline.content_margin_right = 12
	outline.content_margin_top = 6
	outline.content_margin_bottom = 6
	var outline_hover := outline.duplicate()
	outline_hover.bg_color = HOVER
	t.set_stylebox("normal", "SecondaryButton", outline)
	t.set_stylebox("hover", "SecondaryButton", outline_hover)
	t.set_stylebox("pressed", "SecondaryButton", outline_hover)
	t.set_stylebox("hover_pressed", "SecondaryButton", outline_hover)
	t.set_stylebox("disabled", "SecondaryButton", outline)
	t.set_stylebox("focus", "SecondaryButton", _focus_ring())

	# Small grey buttons inside forms (insert-a-token chips and the like).
	t.set_type_variation("ChipButton", "Button")
	t.set_stylebox("normal", "ChipButton", box(FIELD, RADIUS, 8, 3))
	t.set_stylebox("hover", "ChipButton", box(SELECTED, RADIUS, 8, 3))
	t.set_stylebox("pressed", "ChipButton", box(SELECTED.darkened(0.05), RADIUS, 8, 3))
	t.set_stylebox("hover_pressed", "ChipButton", box(SELECTED.darkened(0.05), RADIUS, 8, 3))
	t.set_stylebox("disabled", "ChipButton", box(FIELD, RADIUS, 8, 3))


## Keyboard focus ring for buttons that can take focus (dialog buttons).
static func _focus_ring() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = ACCENT
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(RADIUS + 1)
	sb.set_expand_margin_all(1)
	sb.anti_aliasing = true
	return sb


## Gives a dialog's buttons the primary and secondary looks (the main action
## filled, Cancel outlined) and roomier spacing.
static func style_dialog(dialog: AcceptDialog) -> void:
	round_window(dialog)
	dialog.get_ok_button().theme_type_variation = "PrimaryButton"
	dialog.get_ok_button().custom_minimum_size = Vector2(72, FIELD_HEIGHT + 4)
	if dialog is ConfirmationDialog:
		var cancel: Button = dialog.get_cancel_button()
		cancel.theme_type_variation = "SecondaryButton"
		cancel.custom_minimum_size = Vector2(72, FIELD_HEIGHT + 4)


static func ui_font() -> Font:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Inter", "Segoe UI", "SF Pro Text", "Helvetica Neue", "Roboto", "Noto Sans", "Cantarell", "Arial", "sans-serif"])
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return font


static func build() -> Theme:
	var t := Theme.new()
	var font := ui_font()
	t.default_font = font
	t.default_font_size = 11

	var bold := FontVariation.new()
	bold.base_font = font
	bold.variation_embolden = 0.55
	t.set_type_variation("SectionLabel", "Label")
	t.set_font("font", "SectionLabel", bold)
	t.set_font_size("font_size", "SectionLabel", 11)
	t.set_type_variation("SecondaryLabel", "Label")
	t.set_color("font_color", "SecondaryLabel", TEXT_SECONDARY)
	t.set_font_size("font_size", "SecondaryLabel", 11)

	t.set_color("font_color", "Label", TEXT)

	var field := box(FIELD, 5, 8, 4)
	var field_focus := bordered(PANEL, ACCENT, 5)
	field_focus.content_margin_left = 8
	field_focus.content_margin_right = 8
	field_focus.content_margin_top = 4
	field_focus.content_margin_bottom = 4
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field_focus)
	t.set_stylebox("read_only", "LineEdit", field)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_uneditable_color", "LineEdit", TEXT_SECONDARY)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_SECONDARY)
	t.set_color("caret_color", "LineEdit", TEXT)
	t.set_color("selection_color", "LineEdit", ACCENT_SOFT.darkened(0.08))
	# Let fields shrink to the panel's columns instead of forcing it wider.
	t.set_constant("minimum_character_width", "LineEdit", 0)
	t.set_stylebox("normal", "TextEdit", field)
	t.set_stylebox("focus", "TextEdit", field_focus)
	t.set_stylebox("read_only", "TextEdit", field)
	t.set_color("font_color", "TextEdit", TEXT)
	t.set_color("font_readonly_color", "TextEdit", TEXT)
	t.set_color("font_placeholder_color", "TextEdit", TEXT_SECONDARY)
	t.set_color("caret_color", "TextEdit", TEXT)
	t.set_color("selection_color", "TextEdit", ACCENT_SOFT.darkened(0.08))

	var flat := box(Color(0, 0, 0, 0), 5, 6, 4)
	for type_name in ["Button", "MenuButton", "CheckBox"]:
		t.set_stylebox("normal", type_name, flat)
		t.set_stylebox("hover", type_name, box(HOVER, 5, 6, 4))
		t.set_stylebox("pressed", type_name, box(ACCENT_SOFT, 5, 6, 4))
		t.set_stylebox("hover_pressed", type_name, box(ACCENT_SOFT, 5, 6, 4))
		t.set_stylebox("disabled", type_name, flat)
		t.set_stylebox("focus", type_name, StyleBoxEmpty.new())
		t.set_color("font_color", type_name, TEXT)
		t.set_color("font_hover_color", type_name, TEXT)
		t.set_color("font_pressed_color", type_name, TEXT)
		t.set_color("font_hover_pressed_color", type_name, TEXT)
		t.set_color("font_focus_color", type_name, TEXT)
		t.set_color("font_disabled_color", type_name, TEXT_SECONDARY)

	t.set_color("icon_normal_color", "Button", TEXT)
	t.set_color("icon_disabled_color", "Button", TEXT_TERTIARY)
	t.set_color("font_disabled_color", "Button", TEXT_TERTIARY)
	_button_variations(t)

	# Dropdowns: grey fields with a chevron, like the font and style pickers.
	var chevron := svg_texture(_chevron_svg(TEXT_SECONDARY))
	t.set_stylebox("normal", "OptionButton", field_box(false, 2))
	t.set_stylebox("hover", "OptionButton", field_box(true, 2))
	t.set_stylebox("pressed", "OptionButton", field_box(true, 2))
	t.set_stylebox("hover_pressed", "OptionButton", field_box(true, 2))
	t.set_stylebox("disabled", "OptionButton", field_box(false, 2))
	t.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	t.set_icon("arrow", "OptionButton", chevron)
	t.set_constant("arrow_margin", "OptionButton", 6)
	t.set_constant("modulate_arrow", "OptionButton", 0)
	t.set_color("font_color", "OptionButton", TEXT)
	t.set_color("font_hover_color", "OptionButton", TEXT)
	t.set_color("font_pressed_color", "OptionButton", TEXT)
	t.set_color("font_hover_pressed_color", "OptionButton", TEXT)
	t.set_color("font_focus_color", "OptionButton", TEXT)
	t.set_color("font_disabled_color", "OptionButton", TEXT_TERTIARY)

	# Check boxes and switches: drawn marks, no background behind the label.
	var none := box(Color(0, 0, 0, 0), RADIUS, 0, 2)
	for state_name in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(state_name, "CheckBox", none)
		t.set_stylebox(state_name, "CheckButton", none)
	t.set_stylebox("focus", "CheckButton", StyleBoxEmpty.new())
	t.set_icon("unchecked", "CheckBox", svg_texture(_check_svg(PANEL, Color("#bdbdbd"), PANEL, false)))
	t.set_icon("checked", "CheckBox", svg_texture(_check_svg(ACCENT, ACCENT, Color.WHITE, true)))
	t.set_icon("unchecked_disabled", "CheckBox", svg_texture(_check_svg(FIELD, BORDER, FIELD, false)))
	t.set_icon("checked_disabled", "CheckBox", svg_texture(_check_svg(Color(ACCENT, 0.4).blend(Color(1, 1, 1, 0.6)), Color(ACCENT, 0.4).blend(Color(1, 1, 1, 0.6)), Color.WHITE, true)))
	t.set_icon("radio_unchecked", "CheckBox", t.get_icon("unchecked", "CheckBox"))
	t.set_icon("radio_checked", "CheckBox", t.get_icon("checked", "CheckBox"))
	t.set_constant("h_separation", "CheckBox", 8)
	t.set_icon("unchecked", "CheckButton", svg_texture(_switch_svg(false)))
	t.set_icon("checked", "CheckButton", svg_texture(_switch_svg(true)))
	t.set_icon("unchecked_disabled", "CheckButton", svg_texture(_switch_svg(false, 0.5)))
	t.set_icon("checked_disabled", "CheckButton", svg_texture(_switch_svg(true, 0.5)))
	for type_name in ["CheckBox", "CheckButton"]:
		t.set_color("font_pressed_color", type_name, TEXT)
		t.set_color("font_hover_pressed_color", type_name, TEXT)

	t.set_stylebox("panel", "PanelContainer", box(PANEL, 0, 0, 0))
	t.set_stylebox("panel", "Panel", box(PANEL, 0, 0, 0))

	var menu := box(MENU, 8, 6, 6)
	menu.shadow_color = Color(0, 0, 0, 0.25)
	menu.shadow_size = 10
	t.set_stylebox("panel", "PopupMenu", menu)
	t.set_stylebox("hover", "PopupMenu", box(ACCENT, 4, 6, 2))
	t.set_color("font_color", "PopupMenu", MENU_TEXT)
	t.set_color("font_hover_color", "PopupMenu", MENU_TEXT)
	t.set_color("font_accelerator_color", "PopupMenu", Color(1, 1, 1, 0.5))
	t.set_color("font_disabled_color", "PopupMenu", Color(1, 1, 1, 0.35))
	t.set_color("font_separator_color", "PopupMenu", Color(1, 1, 1, 0.5))
	t.set_constant("v_separation", "PopupMenu", 8)
	var menu_sep := StyleBoxLine.new()
	menu_sep.color = Color(1, 1, 1, 0.14)
	t.set_stylebox("separator", "PopupMenu", menu_sep)
	t.set_stylebox("labeled_separator_left", "PopupMenu", menu_sep)
	t.set_stylebox("labeled_separator_right", "PopupMenu", menu_sep)
	# Selected options get a check mark; unselected ones keep the room for it
	# so labels stay lined up.
	var mark := svg_texture(_mark_svg(MENU_TEXT))
	var blank := _empty_texture(16, 16)
	t.set_icon("checked", "PopupMenu", mark)
	t.set_icon("radio_checked", "PopupMenu", mark)
	t.set_icon("unchecked", "PopupMenu", blank)
	t.set_icon("radio_unchecked", "PopupMenu", blank)
	t.set_icon("checked_disabled", "PopupMenu", svg_texture(_mark_svg(MENU_TEXT, 0.35)))
	t.set_icon("radio_checked_disabled", "PopupMenu", svg_texture(_mark_svg(MENU_TEXT, 0.35)))
	t.set_icon("unchecked_disabled", "PopupMenu", blank)
	t.set_icon("radio_unchecked_disabled", "PopupMenu", blank)
	t.set_icon("submenu", "PopupMenu", svg_texture(_chevron_svg(Color(1, 1, 1, 0.6), true)))
	t.set_constant("h_separation", "PopupMenu", 6)
	t.set_constant("item_start_padding", "PopupMenu", 8)
	t.set_constant("item_end_padding", "PopupMenu", 8)
	t.set_constant("separator_outline_size", "PopupMenu", 0)

	t.set_stylebox("panel", "TooltipPanel", box(MENU, 5, 8, 5))
	t.set_color("font_color", "TooltipLabel", MENU_TEXT)

	t.set_stylebox("panel", "PopupPanel", floating(PANEL, POPOVER_RADIUS, 8))
	# Dialogs and floating windows: a white card with a 40 px title bar.
	var window_frame := floating(PANEL, POPOVER_RADIUS, 0)
	window_frame.expand_margin_top = 40
	window_frame.content_margin_top = 40
	window_frame.shadow_size = 24
	window_frame.shadow_offset = Vector2(0, 8)
	window_frame.shadow_color = Color(0, 0, 0, 0.18)
	t.set_stylebox("embedded_border", "Window", window_frame)
	t.set_stylebox("embedded_unfocused_border", "Window", window_frame)
	t.set_color("title_color", "Window", TEXT)
	t.set_font("title_font", "Window", bold)
	t.set_font_size("title_font_size", "Window", 12)
	t.set_constant("title_height", "Window", 40)
	t.set_constant("close_h_offset", "Window", 28)
	t.set_constant("close_v_offset", "Window", 28)
	t.set_icon("close", "Window", svg_texture(_close_svg(TEXT_SECONDARY)))
	t.set_icon("close_pressed", "Window", svg_texture(_close_svg(TEXT)))
	var dialog_body := window_body()
	dialog_body.content_margin_left = 16
	dialog_body.content_margin_right = 16
	dialog_body.content_margin_top = 12
	dialog_body.content_margin_bottom = 16
	t.set_stylebox("panel", "AcceptDialog", dialog_body)
	t.set_constant("buttons_separation", "AcceptDialog", 8)
	t.set_constant("buttons_min_height", "AcceptDialog", int(FIELD_HEIGHT + 4))
	t.set_constant("buttons_min_width", "AcceptDialog", 72)

	var sep := StyleBoxLine.new()
	sep.color = BORDER
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 1)
	var vsep := StyleBoxLine.new()
	vsep.color = BORDER
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)

	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	var grabber := box(Color(0, 0, 0, 0.18), 3, 0, 0)
	t.set_stylebox("scroll", "VScrollBar", box(Color(0, 0, 0, 0), 3, 3, 0))
	t.set_stylebox("grabber", "VScrollBar", grabber)
	t.set_stylebox("grabber_highlight", "VScrollBar", box(Color(0, 0, 0, 0.3), 3, 0, 0))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(Color(0, 0, 0, 0.4), 3, 0, 0))
	t.set_stylebox("scroll", "HScrollBar", box(Color(0, 0, 0, 0), 3, 0, 3))
	t.set_stylebox("grabber", "HScrollBar", grabber)
	t.set_stylebox("grabber_highlight", "HScrollBar", box(Color(0, 0, 0, 0.3), 3, 0, 0))
	t.set_stylebox("grabber_pressed", "HScrollBar", box(Color(0, 0, 0, 0.4), 3, 0, 0))

	# Lists (font picker, quick actions): rows with a soft blue selection.
	var row_selected := box(ACCENT_SOFT, RADIUS, 4, 2)
	var row_hover := box(HOVER, RADIUS, 4, 2)
	t.set_stylebox("panel", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("hovered", "ItemList", row_hover)
	t.set_stylebox("selected", "ItemList", row_selected)
	t.set_stylebox("selected_focus", "ItemList", row_selected)
	t.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", TEXT)
	t.set_color("font_hovered_color", "ItemList", TEXT)
	t.set_color("font_selected_color", "ItemList", TEXT)
	t.set_color("guide_color", "ItemList", Color(0, 0, 0, 0))
	t.set_stylebox("panel", "Tree", StyleBoxEmpty.new())
	t.set_stylebox("focus", "Tree", StyleBoxEmpty.new())
	t.set_stylebox("hovered", "Tree", row_hover)
	t.set_stylebox("selected", "Tree", row_selected)
	t.set_stylebox("selected_focus", "Tree", row_selected)
	t.set_stylebox("cursor", "Tree", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "Tree", StyleBoxEmpty.new())
	t.set_color("font_color", "Tree", TEXT)
	t.set_color("font_hovered_color", "Tree", TEXT)
	t.set_color("font_selected_color", "Tree", TEXT)
	t.set_color("guide_color", "Tree", Color(0, 0, 0, 0))
	t.set_color("parent_hl_line_color", "Tree", Color(0, 0, 0, 0))
	t.set_color("children_hl_line_color", "Tree", Color(0, 0, 0, 0))
	t.set_color("relationship_line_color", "Tree", Color(0, 0, 0, 0))
	t.set_constant("draw_guides", "Tree", 0)
	t.set_constant("draw_relationship_lines", "Tree", 0)

	return t

