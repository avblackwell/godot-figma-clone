class_name Prototype
extends RefCounted
## Prototype interactions: what a layer does when someone uses it in Present
## mode, and how the screen changes.
##
## An interaction is a plain Dictionary kept in `DesignNode.interactions`, so
## it saves, copies and undoes like any other layer property. Keys:
##   trigger      one of TRIGGERS
##   delay        After delay: milliseconds before the action runs
##   key          Key trigger: a Godot keycode (with modifier masks)
##   action       one of ACTIONS
##   destination  layer id: the frame to show (navigate, overlays) or the
##                layer to scroll to
##   transition   one of TRANSITIONS, with direction (DIRECTIONS), duration
##                (ms) and easing (EASINGS)
##   preserve_scroll  keep the destination's scroll position when navigating
##   url          Open link only
##   overlay_position  where an overlay opens (OVERLAY_POSITIONS); "manual"
##                places it at overlay_offset from the layer that opened it
##   close_on_outside  clicking outside the overlay closes it
##   overlay_background  dim the screen behind the overlay with
##                overlay_background_color ("#rrggbbaa")
##   scroll_offset  Scroll to: [x, y] added to the target's position
##   reset_components  Navigate to: the destination's interactive components
##                go back to the variants they started with
##   variable     Set variable: the variable to change
##   value        Set variable: the new value, an expression (see
##                PrototypeExpression; variables are written {id})
##   collection, mode  Set variable mode: the collection and the mode it
##                switches to on the page
##   condition    Conditional: an expression; if_actions run when it is
##                true, else_actions otherwise (each a list of actions)
##   more_actions further actions run after this one, in order
##
## The action keys (everything but trigger, delay, key and more_actions)
## make up one action; an interaction is its trigger plus its first action,
## and more_actions holds the rest. Change to switches the instance the
## layer belongs to (an instance of a variant) to another variant of the
## same component set.
##
## Frames also carry `overflow` (which way they scroll when their content is
## bigger than they are), their children `scroll_fixed` (stay put while the
## frame scrolls), and top-level frames can be flow starting points
## (`flow_name`, `flow_description`). The page holds the device and
## background used by Present mode.

const ON_CLICK := "on_click"
const WHILE_HOVERING := "while_hovering"
const WHILE_PRESSING := "while_pressing"
const KEY := "key"
const MOUSE_ENTER := "mouse_enter"
const MOUSE_LEAVE := "mouse_leave"
const MOUSE_DOWN := "mouse_down"
const MOUSE_UP := "mouse_up"
const AFTER_DELAY := "after_delay"
const TRIGGERS := [ON_CLICK, WHILE_HOVERING, WHILE_PRESSING, KEY, MOUSE_ENTER, MOUSE_LEAVE, MOUSE_DOWN, MOUSE_UP, AFTER_DELAY]

const NONE := "none"
const NAVIGATE := "navigate"
const BACK := "back"
const SCROLL_TO := "scroll_to"
const OPEN_LINK := "open_link"
const OPEN_OVERLAY := "open_overlay"
const SWAP_OVERLAY := "swap_overlay"
const CLOSE_OVERLAY := "close_overlay"
const CHANGE_TO := "change_to"
const SET_VARIABLE := "set_variable"
const SET_VARIABLE_MODE := "set_variable_mode"
const CONDITIONAL := "conditional"
const ACTIONS := [NONE, NAVIGATE, BACK, SCROLL_TO, OPEN_LINK, OPEN_OVERLAY, SWAP_OVERLAY, CLOSE_OVERLAY,
	CHANGE_TO, SET_VARIABLE, SET_VARIABLE_MODE, CONDITIONAL]
## Actions that point at a frame (drawn as connections on the canvas).
const FRAME_ACTIONS := [NAVIGATE, OPEN_OVERLAY, SWAP_OVERLAY]
## Actions drawn as connections: frames, and the variants Change to shows.
const CONNECTION_ACTIONS := [NAVIGATE, OPEN_OVERLAY, SWAP_OVERLAY, CHANGE_TO]
## Actions that run while other actions (Conditional) may hold.
const MAX_NESTING := 4
const MAX_ACTIONS := 32

const INSTANT := "instant"
const DISSOLVE := "dissolve"
const SMART_ANIMATE := "smart_animate"
const MOVE_IN := "move_in"
const MOVE_OUT := "move_out"
const PUSH := "push"
const SLIDE_IN := "slide_in"
const SLIDE_OUT := "slide_out"
const TRANSITIONS := [INSTANT, DISSOLVE, SMART_ANIMATE, MOVE_IN, MOVE_OUT, PUSH, SLIDE_IN, SLIDE_OUT]
## Transitions that move in a direction.
const DIRECTIONAL := [MOVE_IN, MOVE_OUT, PUSH, SLIDE_IN, SLIDE_OUT]
## Transitions an overlay can open with.
const OVERLAY_TRANSITIONS := [INSTANT, DISSOLVE, MOVE_IN, MOVE_OUT, SLIDE_IN, SLIDE_OUT]
## Transitions a variant change can play.
const VARIANT_TRANSITIONS := [INSTANT, DISSOLVE, SMART_ANIMATE]

## The way the moving screen travels: "left" comes in from the right edge.
const LEFT := "left"
const RIGHT := "right"
const UP := "up"
const DOWN := "down"
const DIRECTIONS := [LEFT, RIGHT, UP, DOWN]

const LINEAR := "linear"
const EASE_IN := "ease_in"
const EASE_OUT := "ease_out"
const EASE_IN_OUT := "ease_in_out"
const EASE_IN_BACK := "ease_in_back"
const EASE_OUT_BACK := "ease_out_back"
const EASE_IN_OUT_BACK := "ease_in_out_back"
const GENTLE := "gentle"
const QUICK := "quick"
const BOUNCY := "bouncy"
const SLOW := "slow"
const EASINGS := [LINEAR, EASE_IN, EASE_OUT, EASE_IN_OUT, EASE_IN_BACK, EASE_OUT_BACK, EASE_IN_OUT_BACK, GENTLE, QUICK, BOUNCY, SLOW]
## Springs settle in their own time: the duration field is not used.
const SPRINGS := {GENTLE: [0.6, 1.0], QUICK: [0.8, 0.3], BOUNCY: [0.35, 0.8], SLOW: [0.8, 1.6]}

const OVERLAY_CENTER := "center"
const OVERLAY_TOP_LEFT := "top_left"
const OVERLAY_TOP_CENTER := "top_center"
const OVERLAY_TOP_RIGHT := "top_right"
const OVERLAY_BOTTOM_LEFT := "bottom_left"
const OVERLAY_BOTTOM_CENTER := "bottom_center"
const OVERLAY_BOTTOM_RIGHT := "bottom_right"
const OVERLAY_MANUAL := "manual"
const OVERLAY_POSITIONS := [OVERLAY_CENTER, OVERLAY_TOP_LEFT, OVERLAY_TOP_CENTER, OVERLAY_TOP_RIGHT,
	OVERLAY_BOTTOM_LEFT, OVERLAY_BOTTOM_CENTER, OVERLAY_BOTTOM_RIGHT, OVERLAY_MANUAL]

const OVERFLOW_NONE := "none"
const OVERFLOW_HORIZONTAL := "horizontal"
const OVERFLOW_VERTICAL := "vertical"
const OVERFLOW_BOTH := "both"
const OVERFLOWS := [OVERFLOW_NONE, OVERFLOW_HORIZONTAL, OVERFLOW_VERTICAL, OVERFLOW_BOTH]

const DEFAULT_DURATION := 300.0
const DEFAULT_DELAY := 800.0
const MAX_DURATION := 10000.0
const MAX_DELAY := 600000.0
const DEFAULT_OVERLAY_BACKGROUND := Color(0, 0, 0, 0.4)
const DEFAULT_PRESENT_BACKGROUND := Color("#1e1e1e")

## Device frames Present mode can show the prototype in: [id, label, size].
## "none" shows each frame at its own size.
const DEVICES := [
	["none", "None", Vector2.ZERO],
	["phone", "Phone", Vector2(390, 844)],
	["phone_large", "Large phone", Vector2(430, 932)],
	["phone_small", "Small phone", Vector2(375, 667)],
	["tablet", "Tablet", Vector2(834, 1194)],
	["tablet_large", "Large tablet", Vector2(1024, 1366)],
	["laptop", "Laptop", Vector2(1440, 900)],
	["desktop", "Desktop", Vector2(1920, 1080)],
]


# --- Interactions -----------------------------------------------------------

## A new interaction: On click, navigate to `destination` (or no action).
static func create(destination := "", trigger := ON_CLICK) -> Dictionary:
	return normalize({
		"trigger": trigger,
		"action": NAVIGATE if destination != "" else NONE,
		"destination": destination,
	})


## A new On click, Change to `variant_id` interaction, smart animated.
static func create_change_to(variant_id: String, trigger := ON_CLICK) -> Dictionary:
	return normalize({
		"trigger": trigger, "action": CHANGE_TO, "destination": variant_id,
		"transition": SMART_ANIMATE, "easing": EASE_OUT, "duration": DEFAULT_DURATION,
	})


## A clean copy of `raw` with every key present and in range, or {} if
## `raw` is not an interaction.
static func normalize(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var out := {
		"trigger": _pick(raw.get("trigger", ON_CLICK), TRIGGERS, ON_CLICK),
		"delay": clampf(_num(raw.get("delay", DEFAULT_DELAY)), 0.0, MAX_DELAY),
		"key": int(_num(raw.get("key", 0))),
	}
	out.merge(normalize_action(raw), true)
	out["more_actions"] = normalize_actions(raw.get("more_actions", []), 0, MAX_ACTIONS - 1)
	return out


## A clean copy of one action (the action keys of `raw`). `depth` counts the
## Conditionals around it.
static func normalize_action(raw: Variant, depth := 0) -> Dictionary:
	if not (raw is Dictionary):
		raw = {}
	var action := _pick(raw.get("action", NONE), ACTIONS, NONE)
	if action == CONDITIONAL and depth >= MAX_NESTING:
		action = NONE
	var transitions := TRANSITIONS
	if action == OPEN_OVERLAY or action == SWAP_OVERLAY:
		transitions = OVERLAY_TRANSITIONS
	elif action == CHANGE_TO:
		transitions = VARIANT_TRANSITIONS
	var offset: Variant = raw.get("overlay_offset", [0, 0])
	var scroll_offset: Variant = raw.get("scroll_offset", [0, 0])
	var out := {
		"action": action,
		"destination": str(raw.get("destination", "")) if raw.get("destination") != null else "",
		"transition": _pick(raw.get("transition", INSTANT), transitions, INSTANT),
		"direction": _pick(raw.get("direction", LEFT), DIRECTIONS, LEFT),
		"duration": clampf(_num(raw.get("duration", DEFAULT_DURATION)), 1.0, MAX_DURATION),
		"easing": _pick(raw.get("easing", EASE_OUT), EASINGS, EASE_OUT),
		"preserve_scroll": bool(raw.get("preserve_scroll", false)),
		"reset_components": bool(raw.get("reset_components", false)),
		"url": str(raw.get("url", "")),
		"overlay_position": _pick(raw.get("overlay_position", OVERLAY_CENTER), OVERLAY_POSITIONS, OVERLAY_CENTER),
		"overlay_offset": _pair(offset),
		"close_on_outside": bool(raw.get("close_on_outside", true)),
		"overlay_background": bool(raw.get("overlay_background", false)),
		"overlay_background_color": DesignNode.parse_color(raw.get("overlay_background_color", ""), DEFAULT_OVERLAY_BACKGROUND).to_html(true),
		"scroll_offset": _pair(scroll_offset),
		"variable": _text(raw.get("variable", "")),
		"value": _text(raw.get("value", "")),
		"collection": _text(raw.get("collection", "")),
		"mode": _text(raw.get("mode", "")),
		"condition": _text(raw.get("condition", "")),
		"if_actions": [],
		"else_actions": [],
	}
	if action == CONDITIONAL:
		out["if_actions"] = normalize_actions(raw.get("if_actions", []), depth + 1)
		out["else_actions"] = normalize_actions(raw.get("else_actions", []), depth + 1)
	return out


## Clean copies of a list of actions (at most `limit`).
static func normalize_actions(raw: Variant, depth := 0, limit := MAX_ACTIONS) -> Array:
	var out := []
	if raw is Array:
		for item in raw:
			if out.size() >= limit:
				break
			if item is Dictionary:
				out.append(normalize_action(item, depth))
	return out


## Keys that belong to an interaction's trigger, not to its first action.
const TRIGGER_KEYS := ["trigger", "delay", "key", "more_actions"]


## The action part of interaction `interaction` (its first action).
static func first_action(interaction: Dictionary) -> Dictionary:
	var out := {}
	for k in interaction:
		if not TRIGGER_KEYS.has(k):
			out[k] = interaction[k]
	return out


## The actions an interaction runs, in order: its own, then more_actions.
static func actions_of(interaction: Dictionary) -> Array:
	return [first_action(interaction)] + Array(interaction.get("more_actions", []))


## `interaction` with its actions replaced by `actions` (the first one goes
## into the interaction itself). An empty list leaves no action.
static func with_actions(interaction: Dictionary, actions: Array) -> Dictionary:
	var out := {}
	for k in TRIGGER_KEYS:
		if interaction.has(k):
			out[k] = interaction[k]
	out.merge(normalize_action(actions[0] if not actions.is_empty() else {}), true)
	out["more_actions"] = actions.slice(1)
	return normalize(out)


## Every action in `interaction`, including those inside Conditionals,
## depth first.
static func all_actions(interaction: Dictionary) -> Array:
	var out := []
	_collect(actions_of(interaction), out)
	return out


## Every action of every interaction in `list`.
static func all_actions_of_list(list: Array) -> Array:
	var out := []
	for i in list:
		out.append_array(all_actions(i))
	return out


static func _collect(list: Array, out: Array) -> void:
	for a in list:
		out.append(a)
		if str(a.get("action", "")) == CONDITIONAL:
			_collect(a.get("if_actions", []), out)
			_collect(a.get("else_actions", []), out)


## A copy of `interaction` with every destination found in `ids` (old id ->
## new id) replaced, inside Conditionals too.
static func remap_destinations(interaction: Dictionary, ids: Dictionary) -> Dictionary:
	var out := interaction.duplicate(true)
	_remap_in(out, ids)
	var more: Array = out.get("more_actions", [])
	for a in more:
		_remap_in(a, ids)
	return out


static func _remap_in(action: Dictionary, ids: Dictionary) -> void:
	if ids.has(str(action.get("destination", ""))):
		action["destination"] = ids[str(action["destination"])]
	for key in ["if_actions", "else_actions"]:
		for a in action.get(key, []):
			_remap_in(a, ids)


static func _text(v: Variant) -> String:
	return str(v) if v != null else ""


static func normalize_list(raw: Variant) -> Array:
	var out := []
	if raw is Array:
		for item in raw:
			var i := normalize(item)
			if not i.is_empty():
				out.append(i)
	return out


static func _num(v: Variant) -> float:
	if v is float or v is int:
		return float(v)
	if v is String and (v as String).is_valid_float():
		return float(v)
	return 0.0


static func _pair(v: Variant) -> Array:
	if v is Array and v.size() >= 2:
		return [_num(v[0]), _num(v[1])]
	return [0.0, 0.0]


static func _pick(value: Variant, allowed: Array, fallback: String) -> String:
	var s := str(value)
	return s if allowed.has(s) else fallback


static func needs_destination(action: String) -> bool:
	return action in [NAVIGATE, OPEN_OVERLAY, SWAP_OVERLAY, SCROLL_TO, CHANGE_TO]


## Actions that play an animation.
static func is_animated(action: String) -> bool:
	return action in [NAVIGATE, BACK, SCROLL_TO, OPEN_OVERLAY, SWAP_OVERLAY, CLOSE_OVERLAY, CHANGE_TO]


## The transitions `action` can play.
static func transitions_for(action: String) -> Array:
	if is_overlay_action(action):
		return OVERLAY_TRANSITIONS
	if action == CHANGE_TO:
		return VARIANT_TRANSITIONS
	if action == SCROLL_TO:
		return [INSTANT, SMART_ANIMATE]
	return TRANSITIONS


static func is_overlay_action(action: String) -> bool:
	return action == OPEN_OVERLAY or action == SWAP_OVERLAY


## Interactions whose trigger, once over, undoes their action (going back,
## or closing the overlay they opened).
static func is_momentary(trigger: String) -> bool:
	return trigger == WHILE_HOVERING or trigger == WHILE_PRESSING


static func is_spring(easing: String) -> bool:
	return SPRINGS.has(easing)


## How long a transition runs, in milliseconds. Springs pick their own time.
static func transition_time(interaction: Dictionary) -> float:
	if str(interaction.get("transition", INSTANT)) == INSTANT:
		return 0.0
	var easing := str(interaction.get("easing", EASE_OUT))
	if is_spring(easing):
		return float(SPRINGS[easing][1]) * 1000.0
	return float(interaction.get("duration", DEFAULT_DURATION))


## The transition that undoes `interaction`'s transition (used by Back and
## when a hover ends): moves and slides run the other way.
static func reverse_transition(interaction: Dictionary) -> Dictionary:
	var out := interaction.duplicate()
	var opposite := {LEFT: RIGHT, RIGHT: LEFT, UP: DOWN, DOWN: UP}
	match str(interaction.get("transition", INSTANT)):
		MOVE_IN:
			out["transition"] = MOVE_OUT
		MOVE_OUT:
			out["transition"] = MOVE_IN
		SLIDE_IN:
			out["transition"] = SLIDE_OUT
		SLIDE_OUT:
			out["transition"] = SLIDE_IN
	if DIRECTIONAL.has(str(out["transition"])):
		out["direction"] = opposite.get(str(interaction.get("direction", LEFT)), LEFT)
	return out


## Unit vector a screen moves along for `direction`.
static func direction_vector(direction: String) -> Vector2:
	match direction:
		RIGHT:
			return Vector2.RIGHT
		UP:
			return Vector2.UP
		DOWN:
			return Vector2.DOWN
	return Vector2.LEFT


# --- Easing -----------------------------------------------------------------

## Eases t (0..1) with `easing`. Back easings overshoot; springs settle by 1.
static func ease_value(easing: String, t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	const C1 := 1.70158
	const C2 := C1 * 1.525
	const C3 := C1 + 1.0
	match easing:
		LINEAR:
			return t
		EASE_IN:
			return t * t * t
		EASE_OUT:
			return 1.0 - pow(1.0 - t, 3.0)
		EASE_IN_OUT:
			return 4.0 * t * t * t if t < 0.5 else 1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0
		EASE_IN_BACK:
			return C3 * t * t * t - C1 * t * t
		EASE_OUT_BACK:
			return 1.0 + C3 * pow(t - 1.0, 3.0) + C1 * pow(t - 1.0, 2.0)
		EASE_IN_OUT_BACK:
			if t < 0.5:
				return (pow(2.0 * t, 2.0) * ((C2 + 1.0) * 2.0 * t - C2)) / 2.0
			return (pow(2.0 * t - 2.0, 2.0) * ((C2 + 1.0) * (t * 2.0 - 2.0) + C2) + 2.0) / 2.0
	if SPRINGS.has(easing):
		if t >= 1.0:
			return 1.0
		var damping: float = SPRINGS[easing][0]
		# A damped spring that has settled (within 0.1%) by t = 1.
		var omega := 6.9 / (damping * 1.0)
		var wd := omega * sqrt(maxf(1.0 - damping * damping, 0.0001))
		return 1.0 - exp(-damping * omega * t) * (cos(wd * t) + damping * omega / wd * sin(wd * t))
	return t


# --- Labels -----------------------------------------------------------------

static func trigger_label(trigger: String) -> String:
	match trigger:
		ON_CLICK:
			return "On click"
		WHILE_HOVERING:
			return "While hovering"
		WHILE_PRESSING:
			return "While pressing"
		KEY:
			return "Key/Gamepad"
		MOUSE_ENTER:
			return "Mouse enter"
		MOUSE_LEAVE:
			return "Mouse leave"
		MOUSE_DOWN:
			return "Mouse down"
		MOUSE_UP:
			return "Mouse up"
		AFTER_DELAY:
			return "After delay"
	return trigger


static func action_label(action: String) -> String:
	match action:
		NONE:
			return "None"
		NAVIGATE:
			return "Navigate to"
		BACK:
			return "Back"
		SCROLL_TO:
			return "Scroll to"
		OPEN_LINK:
			return "Open link"
		OPEN_OVERLAY:
			return "Open overlay"
		SWAP_OVERLAY:
			return "Swap overlay"
		CLOSE_OVERLAY:
			return "Close overlay"
		CHANGE_TO:
			return "Change to"
		SET_VARIABLE:
			return "Set variable"
		SET_VARIABLE_MODE:
			return "Set variable mode"
		CONDITIONAL:
			return "Conditional"
	return action


static func transition_label(transition: String) -> String:
	match transition:
		INSTANT:
			return "Instant"
		DISSOLVE:
			return "Dissolve"
		SMART_ANIMATE:
			return "Smart animate"
		MOVE_IN:
			return "Move in"
		MOVE_OUT:
			return "Move out"
		PUSH:
			return "Push"
		SLIDE_IN:
			return "Slide in"
		SLIDE_OUT:
			return "Slide out"
	return transition


static func easing_label(easing: String) -> String:
	match easing:
		LINEAR:
			return "Linear"
		EASE_IN:
			return "Ease in"
		EASE_OUT:
			return "Ease out"
		EASE_IN_OUT:
			return "Ease in and out"
		EASE_IN_BACK:
			return "Ease in back"
		EASE_OUT_BACK:
			return "Ease out back"
		EASE_IN_OUT_BACK:
			return "Ease in and out back"
		GENTLE:
			return "Gentle"
		QUICK:
			return "Quick"
		BOUNCY:
			return "Bouncy"
		SLOW:
			return "Slow"
	return easing


static func direction_label(direction: String) -> String:
	match direction:
		LEFT:
			return "Left"
		RIGHT:
			return "Right"
		UP:
			return "Up"
		DOWN:
			return "Down"
	return direction


static func overlay_position_label(position: String) -> String:
	match position:
		OVERLAY_CENTER:
			return "Centered"
		OVERLAY_TOP_LEFT:
			return "Top left"
		OVERLAY_TOP_CENTER:
			return "Top center"
		OVERLAY_TOP_RIGHT:
			return "Top right"
		OVERLAY_BOTTOM_LEFT:
			return "Bottom left"
		OVERLAY_BOTTOM_CENTER:
			return "Bottom center"
		OVERLAY_BOTTOM_RIGHT:
			return "Bottom right"
		OVERLAY_MANUAL:
			return "Manual"
	return position


static func overflow_label(overflow: String) -> String:
	match overflow:
		OVERFLOW_NONE:
			return "No scrolling"
		OVERFLOW_HORIZONTAL:
			return "Horizontal"
		OVERFLOW_VERTICAL:
			return "Vertical"
		OVERFLOW_BOTH:
			return "Both directions"
	return overflow


static func key_label(key: int) -> String:
	if key == 0:
		return "Press a key"
	return OS.get_keycode_string(key)


static func device_size(device: String) -> Vector2:
	for d in DEVICES:
		if d[0] == device:
			return d[2]
	return Vector2.ZERO


static func device_label(device: String) -> String:
	for d in DEVICES:
		if d[0] == device:
			return d[1]
	return "None"


static func normalize_device(device: Variant) -> String:
	var s := str(device)
	for d in DEVICES:
		if d[0] == s:
			return s
	return "none"


## A one-line summary of an interaction for its row in the Prototype tab,
## e.g. "On click → Screen 2". `names` maps layer, variable, collection and
## mode ids to names. Further actions show as "+1".
static func summary(interaction: Dictionary, names: Dictionary) -> String:
	var trigger := trigger_label(str(interaction["trigger"]))
	var actions := actions_of(interaction).filter(func(a): return a["action"] != NONE)
	if actions.is_empty():
		return trigger
	var text := "%s → %s" % [trigger, action_summary(actions[0], names)]
	if actions.size() > 1:
		text += "  +%d" % (actions.size() - 1)
	return text


## A short description of one action, e.g. "Change to: Hover".
static func action_summary(a: Dictionary, names: Dictionary) -> String:
	var action := str(a["action"])
	var what := action_label(action)
	if needs_destination(action):
		var dest := str(a["destination"])
		what = str(names.get(dest, "None")) if dest != "" else "None"
		if action != NAVIGATE:
			what = "%s: %s" % [action_label(action).replace(" to", "") if action != CHANGE_TO else "Change to", what]
	elif action == OPEN_LINK:
		what = str(a["url"]) if str(a["url"]) != "" else "Open link"
	elif action == SET_VARIABLE:
		var v := str(a["variable"])
		what = "Set %s" % (str(names.get(v, "variable")) if v != "" else "variable")
	elif action == SET_VARIABLE_MODE:
		var m := str(a["mode"])
		what = "Set mode: %s" % (str(names.get(m, "None")) if m != "" else "None")
	elif action == CONDITIONAL:
		what = "If %s" % PrototypeExpression.to_display(str(a["condition"]), names) if str(a["condition"]) != "" else "Conditional"
	return what
