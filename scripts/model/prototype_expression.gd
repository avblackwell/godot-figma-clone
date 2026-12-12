class_name PrototypeExpression
extends RefCounted
## Expressions used by prototype variable actions: the value a Set variable
## action writes and the condition of a Conditional.
##
## Grammar (loosest first):
##   or      and ( "or" | "||" ) and ...
##   and     not ( "and" | "&&" ) not ...
##   not     ( "not" | "!" ) not | compare
##   compare sum [ ( "==" | "!=" | "<" | "<=" | ">" | ">=" ) sum ]
##   sum     product ( ( "+" | "-" ) product )*
##   product unary ( ( "*" | "/" ) unary )*
##   unary   "-" unary | atom
##   atom    number | "text" | 'text' | true | false | #rrggbb[aa]
##           | {variable} | ( or )
##
## Stored expressions name variables by id, `{id}`; the editor shows and
## takes names instead (to_display() and from_display()). "+" joins text
## when either side is text. Every failure (an unknown variable, a type that
## does not fit, dividing by zero, a syntax error) makes evaluate() return
## null, and the action that asked does nothing.

const MAX_LENGTH := 2000
const MAX_DEPTH := 64

var _tokens: Array = []
var _pos := 0
var _lookup: Callable
var _error := ""
var _depth := 0


## The value of `text`, or null when it cannot be worked out. `lookup` maps
## what is inside braces to the variable's value (null when unknown).
static func evaluate(text: String, lookup: Callable) -> Variant:
	var e := PrototypeExpression.new()
	return e._run(text, lookup)


## "" when `text` parses, otherwise what is wrong with it. Variables are not
## looked up.
static func syntax_error(text: String) -> String:
	var e := PrototypeExpression.new()
	e._run(text, func(_k): return 0.0)
	return e._error if e._error != "type" else ""


## True when `value` counts as true for a condition.
static func truthy(value: Variant) -> bool:
	if value is bool:
		return value
	if value is float or value is int:
		return not is_zero_approx(float(value))
	if value is String:
		return value != "" and value.to_lower() != "false"
	return value != null


## `text` with each {id} written as {name} (ids missing from `names` stay).
static func to_display(text: String, names: Dictionary) -> String:
	return _map_refs(text, func(ref): return str(names.get(ref, ref)))


## `text` with each {name} written as {id}: `resolve` maps a name to an id
## ("" when none matches, leaving the name as typed).
static func from_display(text: String, resolve: Callable) -> String:
	return _map_refs(text, func(ref):
		var id := str(resolve.call(ref))
		return id if id != "" else ref)


## The variable references in `text` (what is inside each pair of braces).
static func references(text: String) -> Array:
	var out := []
	_map_refs(text, func(ref): out.append(ref); return ref)
	return out


static func _map_refs(text: String, fn: Callable) -> String:
	var out := ""
	var i := 0
	var quote := ""
	while i < text.length():
		var c := text[i]
		if quote != "":
			out += c
			if c == quote:
				quote = ""
			i += 1
			continue
		if c == "\"" or c == "'":
			quote = c
			out += c
			i += 1
			continue
		if c == "{":
			var end := text.find("}", i + 1)
			if end > i:
				out += "{" + str(fn.call(text.substr(i + 1, end - i - 1).strip_edges())) + "}"
				i = end + 1
				continue
		out += c
		i += 1
	return out


# --- Tokens -----------------------------------------------------------------

func _tokenize(text: String) -> bool:
	_tokens = []
	var i := 0
	while i < text.length():
		var c := text[i]
		if c == " " or c == "\t" or c == "\n" or c == "\r":
			i += 1
			continue
		if c == "\"" or c == "'":
			var end := text.find(c, i + 1)
			if end < 0:
				_error = "A quote is not closed"
				return false
			_tokens.append({"kind": "value", "value": text.substr(i + 1, end - i - 1)})
			i = end + 1
			continue
		if c == "{":
			var end := text.find("}", i + 1)
			if end < 0:
				_error = "A { is not closed"
				return false
			_tokens.append({"kind": "var", "value": text.substr(i + 1, end - i - 1).strip_edges()})
			i = end + 1
			continue
		if c == "#":
			var j := i + 1
			while j < text.length() and "0123456789abcdefABCDEF".contains(text[j]):
				j += 1
			var hex := text.substr(i + 1, j - i - 1)
			if not hex.length() in [3, 4, 6, 8]:
				_error = "Colours are written #rrggbb"
				return false
			_tokens.append({"kind": "value", "value": Color.html(hex)})
			i = j
			continue
		if (c >= "0" and c <= "9") or (c == "." and i + 1 < text.length() and text[i + 1] >= "0" and text[i + 1] <= "9"):
			var j := i
			while j < text.length() and ((text[j] >= "0" and text[j] <= "9") or text[j] == "."):
				j += 1
			var num := text.substr(i, j - i)
			if not num.is_valid_float():
				_error = "%s is not a number" % num
				return false
			_tokens.append({"kind": "value", "value": num.to_float()})
			i = j
			continue
		if _is_letter(c):
			var j := i
			while j < text.length() and (_is_letter(text[j]) or (text[j] >= "0" and text[j] <= "9")):
				j += 1
			var word := text.substr(i, j - i).to_lower()
			match word:
				"true":
					_tokens.append({"kind": "value", "value": true})
				"false":
					_tokens.append({"kind": "value", "value": false})
				"and", "or", "not":
					_tokens.append({"kind": "op", "value": word})
				_:
					_error = "Unknown word \"%s\" (put text in quotes and variables in { })" % text.substr(i, j - i)
					return false
			i = j
			continue
		var two := text.substr(i, 2)
		if two in ["==", "!=", "<=", ">=", "&&", "||"]:
			_tokens.append({"kind": "op", "value": {"&&": "and", "||": "or"}.get(two, two)})
			i += 2
			continue
		if c in ["+", "-", "*", "/", "<", ">", "(", ")", "!"]:
			_tokens.append({"kind": "op", "value": "not" if c == "!" else c})
			i += 1
			continue
		if c == "=":
			_tokens.append({"kind": "op", "value": "=="})
			i += 1
			continue
		_error = "Unexpected \"%s\"" % c
		return false
	return true


static func _is_letter(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_"


# --- Parsing and evaluation -------------------------------------------------

func _run(text: String, lookup: Callable) -> Variant:
	_lookup = lookup
	_error = ""
	if text.length() > MAX_LENGTH:
		_error = "Too long"
		return null
	if text.strip_edges() == "":
		_error = "Empty"
		return null
	if not _tokenize(text):
		return null
	_pos = 0
	var value: Variant = _or()
	if _error == "" and _pos < _tokens.size():
		_error = "Unexpected %s" % str(_tokens[_pos]["value"])
	return value if _error == "" else null


func _peek_op(ops: Array) -> String:
	if _pos < _tokens.size() and _tokens[_pos]["kind"] == "op" and ops.has(_tokens[_pos]["value"]):
		return _tokens[_pos]["value"]
	return ""


func _fail(what: String) -> Variant:
	if _error == "":
		_error = what
	return null


func _or() -> Variant:
	var left: Variant = _and()
	while _error == "" and _peek_op(["or"]) != "":
		_pos += 1
		var right: Variant = _and()
		left = truthy(left) or truthy(right)
	return left


func _and() -> Variant:
	var left: Variant = _not()
	while _error == "" and _peek_op(["and"]) != "":
		_pos += 1
		var right: Variant = _not()
		left = truthy(left) and truthy(right)
	return left


func _not() -> Variant:
	if _peek_op(["not"]) != "":
		_pos += 1
		_depth += 1
		if _depth > MAX_DEPTH:
			return _fail("Too deeply nested")
		var v: Variant = _not()
		_depth -= 1
		return null if _error != "" else not truthy(v)
	return _compare()


func _compare() -> Variant:
	var left: Variant = _sum()
	var op := _peek_op(["==", "!=", "<", "<=", ">", ">="])
	if _error != "" or op == "":
		return left
	_pos += 1
	var right: Variant = _sum()
	if _error != "":
		return null
	if op == "==" or op == "!=":
		var same := _equal(left, right)
		return same if op == "==" else not same
	var a: Variant = left
	var b: Variant = right
	if _is_num(a) and _is_num(b):
		a = float(a)
		b = float(b)
	elif a is String and b is String:
		pass
	else:
		return _fail("type")
	match op:
		"<":
			return a < b
		"<=":
			return a <= b
		">":
			return a > b
	return a >= b


static func _is_num(v: Variant) -> bool:
	return v is float or v is int


static func _equal(a: Variant, b: Variant) -> bool:
	if _is_num(a) and _is_num(b):
		return is_equal_approx(float(a), float(b))
	if a is Color or b is Color:
		return DesignNode.parse_color(a, Color(0, 0, 0, 0)).is_equal_approx(DesignNode.parse_color(b, Color(1, 1, 1, 0)))
	if a is bool or b is bool:
		return truthy(a) == truthy(b) if (a is bool and b is bool) else false
	return str(a) == str(b)


func _sum() -> Variant:
	var left: Variant = _product()
	while _error == "":
		var op := _peek_op(["+", "-"])
		if op == "":
			break
		_pos += 1
		var right: Variant = _product()
		if _error != "":
			return null
		if op == "+" and (left is String or right is String):
			left = _as_text(left) + _as_text(right)
		elif _is_num(left) and _is_num(right):
			left = float(left) + float(right) if op == "+" else float(left) - float(right)
		else:
			return _fail("type")
	return left


static func _as_text(v: Variant) -> String:
	if v is float and is_equal_approx(v, roundf(v)) and absf(v) < 1.0e15:
		return str(int(v))
	if v is Color:
		return "#" + (v as Color).to_html(false)
	return str(v)


func _product() -> Variant:
	var left: Variant = _unary()
	while _error == "":
		var op := _peek_op(["*", "/"])
		if op == "":
			break
		_pos += 1
		var right: Variant = _unary()
		if _error != "":
			return null
		if not (_is_num(left) and _is_num(right)):
			return _fail("type")
		if op == "*":
			left = float(left) * float(right)
		else:
			if is_zero_approx(float(right)):
				return _fail("type")
			left = float(left) / float(right)
	return left


func _unary() -> Variant:
	if _peek_op(["-"]) != "":
		_pos += 1
		_depth += 1
		if _depth > MAX_DEPTH:
			return _fail("Too deeply nested")
		var v: Variant = _unary()
		_depth -= 1
		if _error != "":
			return null
		if not _is_num(v):
			return _fail("type")
		return -float(v)
	return _atom()


func _atom() -> Variant:
	if _pos >= _tokens.size():
		return _fail("Something is missing at the end")
	var tok: Dictionary = _tokens[_pos]
	_pos += 1
	match tok["kind"]:
		"value":
			return tok["value"]
		"var":
			var v: Variant = _lookup.call(str(tok["value"]))
			if v == null:
				return _fail("Unknown variable {%s}" % tok["value"])
			return v
	if tok["value"] == "(":
		_depth += 1
		if _depth > MAX_DEPTH:
			return _fail("Too deeply nested")
		var v: Variant = _or()
		_depth -= 1
		if _error != "":
			return null
		if _peek_op([")"]) == "":
			return _fail("A ( is not closed")
		_pos += 1
		return v
	return _fail("Unexpected %s" % str(tok["value"]))
