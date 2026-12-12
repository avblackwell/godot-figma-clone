class_name UiTheme
extends RefCounted
## Light, compact editor theme built in code: white side panels, soft grey
## fields, dark menus and tooltips, and a blue accent for selection.

const PANEL := Color("#ffffff")
const BORDER := Color("#e6e6e6")
const TEXT := Color("#1e1e1e")
const TEXT_SECONDARY := Color("#8a8a8a")
const HOVER := Color("#f0f0f0")
const FIELD := Color("#f5f5f5")
const ACCENT := Color("#2b8cf2")
const ACCENT_SOFT := Color("#e2f0fe")
const MENU := Color("#1f1f1f")
const MENU_TEXT := Color("#ffffff")
const TAB_BAR := Color("#2c2c2c")
const TAB_ACTIVE := Color("#444444")

const PANEL_WIDTH := 241.0
const ROW_HEIGHT := 32.0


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
	t.set_constant("item_start_padding", "PopupMenu", 10)
	t.set_constant("item_end_padding", "PopupMenu", 10)
	var menu_sep := StyleBoxLine.new()
	menu_sep.color = Color(1, 1, 1, 0.14)
	t.set_stylebox("separator", "PopupMenu", menu_sep)

	t.set_stylebox("panel", "TooltipPanel", box(MENU, 5, 8, 5))
	t.set_color("font_color", "TooltipLabel", MENU_TEXT)

	t.set_stylebox("panel", "PopupPanel", floating(PANEL, 10, 8))
	var window_frame := floating(PANEL, 10, 0)
	window_frame.expand_margin_top = 28
	window_frame.content_margin_top = 28
	t.set_stylebox("embedded_border", "Window", window_frame)
	t.set_stylebox("embedded_unfocused_border", "Window", window_frame)
	t.set_color("title_color", "Window", TEXT)
	t.set_stylebox("panel", "AcceptDialog", box(PANEL, 10, 12, 12))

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

	# File tabs along the top of the window.
	var tab := box(Color(0, 0, 0, 0), 6, 12, 6)
	var tab_active := box(TAB_ACTIVE, 6, 12, 6)
	var tab_hover := box(Color(1, 1, 1, 0.06), 6, 12, 6)
	t.set_stylebox("tab_unselected", "TabBar", tab)
	t.set_stylebox("tab_selected", "TabBar", tab_active)
	t.set_stylebox("tab_hovered", "TabBar", tab_hover)
	t.set_stylebox("tab_focus", "TabBar", StyleBoxEmpty.new())
	t.set_stylebox("tab_disabled", "TabBar", tab)
	t.set_stylebox("button_pressed", "TabBar", box(Color(1, 1, 1, 0.12), 4, 0, 0))
	t.set_stylebox("button_highlight", "TabBar", box(Color(1, 1, 1, 0.12), 4, 0, 0))
	t.set_color("font_selected_color", "TabBar", Color.WHITE)
	t.set_color("font_hovered_color", "TabBar", Color.WHITE)
	t.set_color("font_unselected_color", "TabBar", Color(1, 1, 1, 0.6))
	t.set_color("font_outline_color", "TabBar", Color(0, 0, 0, 0))
	t.set_color("drop_mark_color", "TabBar", ACCENT)
	t.set_constant("h_separation", "TabBar", 6)
	t.set_icon("close", "TabBar", _close_icon())
	return t


## Small light "x" for closing a file tab.
static func _close_icon() -> Texture2D:
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for i in range(4, 12):
		for d in [0, 1]:
			var a := clampi(i + d, 4, 11)
			img.set_pixel(i, a, Color(1, 1, 1, 0.8 if d == 0 else 0.35))
			img.set_pixel(i, 15 - a, Color(1, 1, 1, 0.8 if d == 0 else 0.35))
	return ImageTexture.create_from_image(img)
