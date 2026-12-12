class_name BulkRename
extends RefCounted
## Renaming several layers at once (Ctrl/Cmd+R with more than one layer
## selected).
##
## "Rename to" is the new name, and can hold tokens:
##   $&   the layer's current name
##   $n   a number counting up from "Start from" (1, 2, 3…)
##   $N   a number counting down to "Start from" (…3, 2, 1)
## Repeating the letter pads the number with zeros: $nn gives 01, 02…
##
## With "Match" empty, each name is replaced by the expanded "Rename to".
## With "Match" set, only the parts of each name equal to it are replaced
## (an empty "Rename to" removes them), and layers whose name does not
## contain it keep their name and are left out of the numbering.
##
## Layers are numbered in the order the layers panel lists them: top first.

const CURRENT_NAME := "$&"
const NUMBER_UP := "$n"
const NUMBER_DOWN := "$N"

static var _token_regex: RegEx


## New names for `names` (in numbering order), one per entry.
static func rename(names: Array, rename_to: String, match_text := "", start := 1) -> Array:
	var renamed := []
	for n in names:
		renamed.append(match_text == "" or str(n).contains(match_text))
	var count := renamed.count(true)
	var out := []
	var index := 0
	for i in names.size():
		var current := str(names[i])
		if not renamed[i]:
			out.append(current)
			continue
		var value := expand(rename_to, current, start + index, start + count - 1 - index)
		index += 1
		var result := value if match_text == "" else current.replace(match_text, value)
		out.append(result if result.strip_edges() != "" else current)
	return out


## `pattern` with its tokens filled in for one layer.
static func expand(pattern: String, current: String, up: int, down: int) -> String:
	if _token_regex == null:
		_token_regex = RegEx.create_from_string("\\$(&|n+|N+)")
	var out := ""
	var last := 0
	for m in _token_regex.search_all(pattern):
		out += pattern.substr(last, m.get_start() - last)
		var token := m.get_string(1)
		if token == "&":
			out += current
		else:
			var value := up if token[0] == "n" else down
			out += str(value).pad_zeros(token.length())
		last = m.get_end()
	return out + pattern.substr(last)


## `ids` in the order the layers panel lists them (frontmost first, each
## container before what it holds).
static func panel_order(document: DesignDocument, ids: Array) -> Array:
	var wanted := {}
	for id in ids:
		wanted[id] = true
	var out := []
	_walk(document.get_child_map(), "", wanted, out)
	return out


static func _walk(child_map: Dictionary, parent_id: String, wanted: Dictionary, out: Array) -> void:
	var children: Array = child_map.get(parent_id, [])
	for i in range(children.size() - 1, -1, -1):
		var node: DesignNode = children[i]
		if wanted.has(node.id):
			out.append(node.id)
		_walk(child_map, node.id, wanted, out)
