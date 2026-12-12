class_name Commands
extends RefCounted
## Every user-facing command: its label, shortcut and where it shows up.
## Menus, the quick-actions search and keyboard handling all read from here.

static var _table := {}


static func table() -> Dictionary:
	if _table.is_empty():
		var c := KEY_MASK_CMD_OR_CTRL
		var s := KEY_MASK_SHIFT
		var a := KEY_MASK_ALT
		_table = {
			"new": ["New design file", c | KEY_N],
			"open": ["Open…", c | KEY_O],
			"save": ["Save", c | KEY_S],
			"save_as": ["Save as…", c | s | KEY_S],
			"save_version": ["Save to version history…", c | a | KEY_S],
			"show_version_history": ["Show version history", 0],
			"export": ["Export…", c | s | KEY_E],
			"close_tab": ["Close tab", c | KEY_W],
			"next_tab": ["Next tab", c | KEY_TAB],
			"previous_tab": ["Previous tab", c | s | KEY_TAB],
			"reopen_closed_tab": ["Reopen closed tab", c | s | KEY_T],
			"close_other_tabs": ["Close other tabs", 0],
			"close_all_tabs": ["Close all tabs", 0],
			"show_tab_menu": ["Search tabs…", 0],
			"toggle_fullscreen": ["Full screen", (KEY_MASK_CTRL | KEY_MASK_META | KEY_F) if is_mac() else KEY_F11],
			"minimize_window": ["Minimize", (KEY_MASK_META | KEY_M) if is_mac() else 0],
			"zoom_window": ["Zoom" if is_mac() else "Maximize", 0],
			"quit": ["Quit", c | KEY_Q],
			"undo": ["Undo", c | KEY_Z],
			"redo": ["Redo", c | s | KEY_Z],
			"copy": ["Copy", c | KEY_C],
			"cut": ["Cut", c | KEY_X],
			"paste": ["Paste", c | KEY_V],
			"paste_over_selection": ["Paste over selection", c | s | KEY_V],
			"paste_to_replace": ["Paste to replace", c | s | KEY_R],
			"copy_as_text": ["Copy as text", 0],
			"copy_as_css": ["Copy as CSS", 0],
			"copy_as_svg": ["Copy as SVG", 0],
			"copy_as_png": ["Copy as PNG", c | s | KEY_C],
			"copy_properties": ["Copy properties", c | a | KEY_C],
			"paste_properties": ["Paste properties", c | a | KEY_V],
			"import": ["Import…", 0],
			"duplicate": ["Duplicate", c | KEY_D],
			"delete": ["Delete", KEY_DELETE],
			"select_all": ["Select all", c | KEY_A],
			"rename": ["Rename selection", c | KEY_R],
			"deselect": ["Select none", KEY_ESCAPE],
			"find": ["Find layers…", c | KEY_F],
			"quick_actions": ["Quick actions…", c | KEY_K],
			"zoom_in": ["Zoom in", c | KEY_EQUAL],
			"zoom_out": ["Zoom out", c | KEY_MINUS],
			"zoom_fit": ["Zoom to fit", s | KEY_1],
			"zoom_selection": ["Zoom to selection", s | KEY_2],
			"zoom_50": ["Zoom to 50%", 0],
			"zoom_100": ["Zoom to 100%", s | KEY_0],
			"zoom_200": ["Zoom to 200%", 0],
			"toggle_rulers": ["Rulers", s | KEY_R],
			"toggle_outlines": ["Outlines", c | KEY_Y],
			"toggle_layout_grids": ["Layout guides", s | KEY_G],
			"toggle_lock_guides": ["Lock guides", 0],
			"remove_all_guides": ["Remove all guides", 0],
			"toggle_pixel_grid": ["Pixel grid", s | KEY_APOSTROPHE],
			"toggle_snap_pixel": ["Snap to pixel grid", c | s | KEY_APOSTROPHE],
			"toggle_snap_objects": ["Snap to objects", 0],
			"toggle_minimize": ["Minimize UI", s | KEY_BACKSLASH],
			"toggle_ui": ["Show/Hide UI", c | KEY_BACKSLASH],
			"bring_to_front": ["Bring to front", c | a | KEY_BRACKETRIGHT],
			"bring_forward": ["Bring forward", c | KEY_BRACKETRIGHT],
			"send_backward": ["Send backward", c | KEY_BRACKETLEFT],
			"send_to_back": ["Send to back", c | a | KEY_BRACKETLEFT],
			"toggle_visible": ["Show/Hide selection", c | s | KEY_H],
			"toggle_lock": ["Lock/Unlock selection", c | s | KEY_L],
			"flip_horizontal": ["Flip horizontal", s | KEY_H],
			"flip_vertical": ["Flip vertical", s | KEY_V],
			"rotate_90": ["Rotate 90° right", 0],
			"frame_selection": ["Frame selection", c | a | KEY_G],
			"group": ["Group selection", c | KEY_G],
			"ungroup": ["Ungroup", c | s | KEY_G],
			"boolean_union": ["Union selection", a | s | KEY_U],
			"boolean_subtract": ["Subtract selection", a | s | KEY_S],
			"boolean_intersect": ["Intersect selection", a | s | KEY_I],
			"boolean_exclude": ["Exclude selection", a | s | KEY_E],
			"flatten": ["Flatten", c | KEY_E],
			"add_auto_layout": ["Add auto layout", s | KEY_A],
			"remove_auto_layout": ["Remove auto layout", a | s | KEY_A],
			"create_component": ["Create component", c | a | KEY_K],
			"create_multiple_components": ["Create multiple components", 0],
			"combine_as_variants": ["Combine as variants", 0],
			"add_variant": ["Add variant", 0],
			"detach_instance": ["Detach instance", c | a | KEY_B],
			"reset_overrides": ["Reset all changes", 0],
			"go_to_main": ["Go to main component", 0],
			"assets": ["Assets", 0],
			"variables": ["Open variables", 0],
			"select_children": ["Select children", KEY_ENTER],
			"select_parent": ["Select parent", s | KEY_ENTER],
			"align_left": ["Align left", a | KEY_A],
			"align_hcenter": ["Align horizontal centers", a | KEY_H],
			"align_right": ["Align right", a | KEY_D],
			"align_top": ["Align top", a | KEY_W],
			"align_vcenter": ["Align vertical centers", a | KEY_V],
			"align_bottom": ["Align bottom", a | KEY_S],
			"tool_move": ["Move", KEY_V],
			"tool_hand": ["Hand tool", KEY_H],
			"tool_scale": ["Scale", KEY_K],
			"tool_rect": ["Rectangle", KEY_R],
			"tool_ellipse": ["Ellipse", KEY_O],
			"tool_line": ["Line", KEY_L],
			"tool_image": ["Place image…", c | s | KEY_K],
			"tool_arrow": ["Arrow", s | KEY_L],
			"tool_polygon": ["Polygon", 0],
			"tool_star": ["Star", 0],
			"tool_pen": ["Pen", KEY_P],
			"tool_pencil": ["Pencil", s | KEY_P],
			"tool_frame": ["Frame", KEY_F],
			"tool_section": ["Section", s | KEY_S],
			"tool_slice": ["Slice", KEY_S],
			"use_as_mask": ["Use as mask", c | a | KEY_M],
			"release_mask": ["Release mask", 0],
			"wrap_in_section": ["Wrap in section", 0],
			"add_page": ["Add page", 0],
			"previous_page": ["Previous page", KEY_PAGEUP],
			"next_page": ["Next page", KEY_PAGEDOWN],
			"tool_text": ["Text", KEY_T],
			"edit_text": ["Edit text", KEY_ENTER],
			"text_bold": ["Bold", c | KEY_B],
			"text_italic": ["Italic", c | KEY_I],
			"text_underline": ["Underline", c | KEY_U],
			"text_strikethrough": ["Strikethrough", c | s | KEY_X],
			"text_bullet_list": ["Bulleted list", c | s | KEY_8],
			"text_number_list": ["Numbered list", c | s | KEY_7],
			"text_bigger": ["Increase font size", c | s | KEY_PERIOD],
			"text_smaller": ["Decrease font size", c | s | KEY_COMMA],
			"present": ["Present", c | a | KEY_ENTER],
			"show_design": ["Show design panel", a | KEY_8],
			"show_prototype": ["Show prototype panel", a | KEY_9],
			"toggle_dev_mode": ["Dev Mode", s | KEY_D],
		}
	return _table


## Commands that leave the document as it is, the only ones Dev Mode runs.
## Commands about tabs and the window, which work whatever the tab shows
## (Home, Dev Mode, an old version).
const WINDOW_COMMANDS := ["new", "open", "close_tab", "next_tab", "previous_tab", "reopen_closed_tab",
	"close_other_tabs", "close_all_tabs", "show_tab_menu", "toggle_fullscreen", "minimize_window", "zoom_window",
	"quit", "quick_actions"]

const DEV_MODE_COMMANDS := ["reopen_closed_tab", "close_other_tabs", "close_all_tabs", "show_tab_menu",
	"toggle_fullscreen", "minimize_window", "zoom_window",
	"new", "open", "save", "save_as", "export", "close_tab", "next_tab", "previous_tab",
	"quit", "copy", "select_all", "deselect", "find", "quick_actions", "zoom_in", "zoom_out", "zoom_fit",
	"zoom_selection", "zoom_50", "zoom_100", "zoom_200", "toggle_rulers", "toggle_outlines", "toggle_pixel_grid",
	"toggle_snap_pixel", "toggle_snap_objects", "toggle_minimize", "toggle_ui", "tool_move", "tool_hand",
	"previous_page", "next_page", "select_children", "select_parent", "go_to_main", "assets", "present",
	"toggle_dev_mode", "copy_as_text", "copy_as_css", "copy_as_svg", "copy_as_png"]


static func allowed_in_dev_mode(command: String) -> bool:
	return DEV_MODE_COMMANDS.has(command)


static func label(command: String) -> String:
	return table()[command][0]


static func accel(command: String) -> int:
	return table()[command][1]


static func shortcut_text(command: String) -> String:
	var key := accel(command)
	if key == 0:
		return ""
	var ev := InputEventKey.new()
	ev.keycode = key & KEY_CODE_MASK
	ev.command_or_control_autoremap = (key & KEY_MASK_CMD_OR_CTRL) != 0
	ev.shift_pressed = (key & KEY_MASK_SHIFT) != 0
	ev.alt_pressed = (key & KEY_MASK_ALT) != 0
	if not ev.command_or_control_autoremap:
		ev.ctrl_pressed = (key & KEY_MASK_CTRL) != 0
		ev.meta_pressed = (key & KEY_MASK_META) != 0
	var text := ev.as_text_keycode()
	# Show punctuation keys as the characters printed on them.
	var parts := text.split("+")
	var last := parts[parts.size() - 1]
	if KEY_SYMBOLS.has(last):
		parts[parts.size() - 1] = KEY_SYMBOLS[last]
	return "+".join(parts)


const KEY_SYMBOLS := {
	"BracketLeft": "[", "BracketRight": "]", "Equal": "=", "Minus": "-",
	"Apostrophe": "'", "Backslash": "\\", "Slash": "/", "Comma": ",",
	"Period": ".", "Semicolon": ";", "QuoteLeft": "`",
}


static func is_mac() -> bool:
	return OS.get_name() == "macOS"


## The Copy/Paste as submenu, as an entry for make_menu() and fill_menu().
static func copy_paste_as(with_text := true) -> Array:
	var items := ["copy_as_text"] if with_text else []
	return ["Copy/Paste as", items + ["copy_as_css", "copy_as_svg", "copy_as_png", "-", "copy_properties", "paste_properties", "-", "paste_to_replace"]]


## A popup menu of `commands` ("-" for a separator, [label, commands] for a
## submenu) that calls `handler` with the command name.
static func make_menu(commands: Array, handler: Callable) -> PopupMenu:
	var menu := PopupMenu.new()
	fill_menu(menu, commands, handler)
	menu.index_pressed.connect(func(i):
		var c = menu.get_item_metadata(i)
		if c is String:
			handler.call(c))
	return menu


static func fill_menu(menu: PopupMenu, commands: Array, handler := Callable()) -> void:
	menu.clear()
	for child in menu.get_children():
		if child is PopupMenu:
			menu.remove_child(child)
			child.queue_free()
	for c in commands:
		if c is Array:
			if handler.is_valid():
				menu.add_submenu_node_item(c[0], make_menu(c[1], handler))
			continue
		if c == "-":
			menu.add_separator()
			continue
		menu.add_item(label(c), -1, accel(c))
		menu.set_item_metadata(menu.item_count - 1, c)


## Maps a key event to a command name, or "" if it is not a shortcut.
## Arrow-key nudging is handled separately by the workspace.
static func for_event(k: InputEventKey) -> String:
	var cmd := k.is_command_or_control_pressed()
	var shift := k.shift_pressed
	var alt := k.alt_pressed
	var code := k.keycode
	if is_mac() and k.ctrl_pressed and k.meta_pressed and code == KEY_F and not shift and not alt:
		return "toggle_fullscreen"
	if code == KEY_F11 and not is_mac() and not cmd and not shift and not alt:
		return "toggle_fullscreen"
	if cmd:
		match code:
			KEY_Z:
				return "redo" if shift else "undo"
			KEY_Y:
				return "toggle_outlines"
			KEY_S:
				if alt:
					return "save_version"
				return "save_as" if shift else "save"
			KEY_M:
				if alt:
					return "use_as_mask"
				return "minimize_window" if is_mac() and not shift else ""
			KEY_O:
				return "open"
			KEY_E:
				return "export" if shift else "flatten"
			KEY_N:
				return "new"
			KEY_W:
				return "close_tab"
			KEY_TAB:
				return "previous_tab" if shift else "next_tab"
			KEY_T:
				return "reopen_closed_tab" if shift and not alt else ""
			KEY_Q:
				return "quit"
			KEY_C:
				if shift:
					return "copy_as_png"
				return "copy_properties" if alt else "copy"
			KEY_X:
				return "text_strikethrough" if shift else "cut"
			KEY_U:
				return "text_underline"
			KEY_8, KEY_ASTERISK:
				return "text_bullet_list" if shift else ""
			KEY_7, KEY_AMPERSAND:
				return "text_number_list" if shift else ""
			KEY_V:
				if shift:
					return "paste_over_selection"
				return "paste_properties" if alt else "paste"
			KEY_D:
				return "duplicate"
			KEY_A:
				return "select_all"
			KEY_F:
				return "find"
			KEY_R:
				if shift:
					return "" if alt else "paste_to_replace"
				return "" if alt else "rename"
			KEY_K:
				if alt:
					return "create_component"
				return "tool_image" if shift else "quick_actions"
			KEY_SLASH:
				return "quick_actions"
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				return "zoom_in"
			KEY_MINUS, KEY_KP_SUBTRACT:
				return "zoom_out"
			KEY_0:
				return "zoom_100"
			KEY_BACKSLASH:
				return "toggle_ui"
			KEY_BRACKETRIGHT:
				return "bring_to_front" if alt else "bring_forward"
			KEY_BRACKETLEFT:
				return "send_to_back" if alt else "send_backward"
			KEY_H:
				return "toggle_visible" if shift else ""
			KEY_L:
				return "toggle_lock" if shift else ""
			KEY_B:
				return "detach_instance" if alt else "text_bold"
			KEY_I:
				return "text_italic"
			KEY_PERIOD, KEY_GREATER:
				return "text_bigger" if shift else ""
			KEY_COMMA, KEY_LESS:
				return "text_smaller" if shift else ""
			KEY_G:
				return "frame_selection" if alt else ("ungroup" if shift else "group")
			KEY_APOSTROPHE, KEY_QUOTEDBL:
				return "toggle_snap_pixel" if shift else ""
			KEY_ENTER, KEY_KP_ENTER:
				return "present" if alt else ""
		return ""
	if alt and shift:
		match code:
			KEY_U:
				return "boolean_union"
			KEY_S:
				return "boolean_subtract"
			KEY_I:
				return "boolean_intersect"
			KEY_E:
				return "boolean_exclude"
	if alt:
		match code:
			KEY_8:
				return "show_design"
			KEY_9:
				return "show_prototype"
			KEY_A:
				return "remove_auto_layout" if shift else "align_left"
			KEY_H:
				return "align_hcenter"
			KEY_D:
				return "align_right"
			KEY_W:
				return "align_top"
			KEY_V:
				return "align_vcenter"
			KEY_S:
				return "align_bottom"
		return ""
	match code:
		KEY_D:
			return "toggle_dev_mode" if shift else ""
		KEY_V:
			return "flip_vertical" if shift else "tool_move"
		KEY_H:
			return "flip_horizontal" if shift else "tool_hand"
		KEY_R:
			return "toggle_rulers" if shift else "tool_rect"
		KEY_G:
			return "toggle_layout_grids" if shift else ""
		KEY_O:
			return "tool_ellipse"
		KEY_L:
			return "tool_arrow" if shift else "tool_line"
		KEY_P:
			return "tool_pencil" if shift else "tool_pen"
		KEY_T:
			return "tool_text"
		KEY_K:
			return "" if shift else "tool_scale"
		KEY_A:
			return "add_auto_layout" if shift else "tool_frame"
		KEY_F:
			return "tool_frame"
		KEY_S:
			return "tool_section" if shift else "tool_slice"
		KEY_ENTER, KEY_KP_ENTER:
			# On a text layer the workspace turns this into editing the text.
			return "select_parent" if shift else "select_children"
		KEY_DELETE, KEY_BACKSPACE:
			return "delete"
		KEY_PAGEUP:
			return "previous_page"
		KEY_PAGEDOWN:
			return "next_page"
		KEY_ESCAPE:
			return "deselect"
		KEY_1:
			return "zoom_fit" if shift else ""
		KEY_2:
			return "zoom_selection" if shift else ""
		KEY_0:
			return "zoom_100" if shift else ""
		KEY_BACKSLASH:
			return "toggle_minimize" if shift else ""
		KEY_APOSTROPHE, KEY_QUOTEDBL:
			return "toggle_pixel_grid" if shift else ""
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
			return "zoom_in"
		KEY_MINUS, KEY_KP_SUBTRACT:
			return "zoom_out"
	return ""
