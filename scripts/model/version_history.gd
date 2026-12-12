class_name VersionHistory
extends RefCounted
## A document's version history: autosave checkpoints taken while working and
## named versions with a title and description, newest last.
##
## History lives in a sidecar file next to the document (`Design.gdesign`
## keeps its history in `Design.gdesign.history`), so design files stay as
## small as before and files saved without history open unchanged. In the
## sidecar each version is the document's JSON without its images,
## compressed with Zstandard; images are kept once, in a pool shared by all
## versions, keyed by the same hash the document uses.
##
## Autosaves follow the editor's rhythm: one checkpoint per 30 minute window
## of work. A checkpoint taken while the newest autosave's window is still
## open replaces that autosave, so saving often does not fill the history.
## Named versions are always kept; the oldest autosaves are dropped beyond
## MAX_AUTOSAVES.

const FORMAT := "godot-design-history"
const FORMAT_VERSION := 1
const SUFFIX := ".history"
const KIND_AUTO := "auto"
const KIND_NAMED := "named"
## Seconds an autosave stays open to newer checkpoints.
const AUTOSAVE_WINDOW := 30 * 60
const MAX_AUTOSAVES := 200
const TITLE_LIMIT := 64
const DESCRIPTION_LIMIT := 1000

## Each version: {"id", "kind", "title", "description", "time" (unix
## seconds of the state it holds), "window" (unix seconds the autosave
## window opened), "note" (such as "Before restoring"), "digest", "size"
## (bytes of uncompressed JSON), "data" (compressed JSON bytes),
## "image_keys" (the pool images it uses)}.
var versions: Array = []
## Image hash -> base64 of the image file, for every image any version uses.
var images := {}
## Returns the current time in unix seconds; tests replace it.
var clock: Callable = func() -> float: return Time.get_unix_time_from_system()


static func sidecar_path(document_path: String) -> String:
	return document_path + SUFFIX


func is_empty() -> bool:
	return versions.is_empty()


func now() -> float:
	return float(clock.call())


## Versions newest first, as the history panel lists them.
func newest_first() -> Array:
	var out := versions.duplicate()
	out.reverse()
	return out


func get_version(id: String) -> Dictionary:
	for v in versions:
		if v["id"] == id:
			return v
	return {}


func latest() -> Dictionary:
	return versions[-1] if not versions.is_empty() else {}


## A fingerprint of what a document dict holds, ignoring which page was open.
static func digest_of(doc: Dictionary) -> String:
	var copy := doc.duplicate()
	copy.erase("current_page")
	return JSON.stringify(copy).md5_text()


## True if `doc` holds something other than the newest version.
func differs_from_latest(doc: Dictionary) -> bool:
	return versions.is_empty() or latest()["digest"] != digest_of(doc)


## Records an autosave of `doc` (a DesignDocument.to_dict()), replacing the
## newest autosave if its window is still open. Does nothing if `doc` is
## the newest version already, unless `force` (used for the checkpoints
## around a restore). Returns the version that holds `doc`, or {}.
func autosave(doc: Dictionary, note := "", force := false) -> Dictionary:
	if not force and not differs_from_latest(doc):
		return latest()
	var t := now()
	var last := latest()
	if not force and not last.is_empty() and last["kind"] == KIND_AUTO and last.get("note", "") == "" \
			and t - float(last["window"]) < AUTOSAVE_WINDOW:
		_store(last, doc)
		last["time"] = t
		return last
	var v := _make(KIND_AUTO, doc, t)
	v["note"] = note
	versions.append(v)
	_prune()
	return v


## Records `doc` as a named version.
func add_named(doc: Dictionary, title: String, description := "") -> Dictionary:
	var v := _make(KIND_NAMED, doc, now())
	v["title"] = clean_title(title)
	v["description"] = description.strip_edges().left(DESCRIPTION_LIMIT)
	if v["title"] == "":
		v["title"] = default_title(v)
	versions.append(v)
	return v


## Names an autosave or edits a named version. With an empty title and
## description, a named version goes back to being an autosave.
func set_info(id: String, title: String, description: String) -> void:
	var v := get_version(id)
	if v.is_empty():
		return
	title = clean_title(title)
	description = description.strip_edges().left(DESCRIPTION_LIMIT)
	if title == "" and description == "":
		v["kind"] = KIND_AUTO
		v["title"] = ""
		v["description"] = ""
		# A former named version opens no autosave window.
		v["window"] = 0.0
		return
	v["kind"] = KIND_NAMED
	v["title"] = title if title != "" else default_title(v)
	v["description"] = description


static func clean_title(title: String) -> String:
	return title.strip_edges().replace("\n", " ").left(TITLE_LIMIT)


## The name shown for a version with no title: its date and time.
static func default_title(v: Dictionary) -> String:
	return format_time(float(v["time"]))


## "Dec 12, 2026, 8:31 PM" in local time.
static func format_time(unix: float) -> String:
	var local := int(unix) + int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d := Time.get_datetime_dict_from_unix_time(local)
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var hour := int(d["hour"]) % 12
	if hour == 0:
		hour = 12
	return "%s %d, %d, %d:%02d %s" % [months[int(d["month"]) - 1], d["day"], d["year"], hour, d["minute"], "AM" if int(d["hour"]) < 12 else "PM"]


## The document dict a version holds, images included, ready for
## DesignDocument.load_dict(). {} if the version is missing or unreadable.
func get_document(id: String) -> Dictionary:
	var v := get_version(id)
	if v.is_empty():
		return {}
	var bytes: PackedByteArray = v["data"]
	var raw := bytes.decompress(int(v["size"]), FileAccess.COMPRESSION_ZSTD)
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not (parsed is Dictionary):
		return {}
	var used := {}
	for key in v["image_keys"]:
		if images.has(key):
			used[key] = images[key]
	parsed["images"] = used
	return parsed


func _make(kind: String, doc: Dictionary, t: float) -> Dictionary:
	var v := {
		"id": DesignNode.generate_id(),
		"kind": kind,
		"title": "",
		"description": "",
		"time": t,
		"window": t,
		"note": "",
	}
	_store(v, doc)
	return v


func _store(v: Dictionary, doc: Dictionary) -> void:
	var body := doc.duplicate()
	var doc_images: Variant = body.get("images", {})
	body.erase("images")
	var keys := []
	if doc_images is Dictionary:
		for key in doc_images:
			keys.append(str(key))
			if not images.has(str(key)):
				images[str(key)] = doc_images[key]
	v["image_keys"] = keys
	var raw := JSON.stringify(body).to_utf8_buffer()
	v["size"] = raw.size()
	v["data"] = raw.compress(FileAccess.COMPRESSION_ZSTD)
	v["digest"] = digest_of(doc)


func _prune() -> void:
	var autos := versions.filter(func(v): return v["kind"] == KIND_AUTO)
	var extra := autos.size() - MAX_AUTOSAVES
	if extra <= 0:
		return
	var drop := {}
	for i in extra:
		drop[autos[i]["id"]] = true
	versions = versions.filter(func(v): return not drop.has(v["id"]))


## Image keys no version uses any more.
func _unused_images() -> Array:
	var used := {}
	for v in versions:
		for key in v["image_keys"]:
			used[key] = true
	return images.keys().filter(func(k): return not used.has(k))


# --- Files ------------------------------------------------------------------

func to_dict() -> Dictionary:
	for key in _unused_images():
		images.erase(key)
	var list := []
	for v in versions:
		var d: Dictionary = v.duplicate()
		d["data"] = Marshalls.raw_to_base64(v["data"])
		list.append(d)
	return {"format": FORMAT, "version": FORMAT_VERSION, "versions": list, "images": images.duplicate()}


## Replaces the history with `data`. Unreadable entries are skipped.
func load_dict(data: Variant) -> Error:
	if not (data is Dictionary) or str(data.get("format", "")) != FORMAT:
		return ERR_FILE_UNRECOGNIZED
	if int(data.get("version", 0)) < 1 or int(data.get("version", 0)) > FORMAT_VERSION:
		return ERR_FILE_UNRECOGNIZED
	var list: Variant = data.get("versions", [])
	var pool: Variant = data.get("images", {})
	if not (list is Array) or not (pool is Dictionary):
		return ERR_INVALID_DATA
	versions = []
	for item in list:
		if not (item is Dictionary) or not item.has("data") or not item.has("size"):
			continue
		var v := {
			"id": str(item.get("id", DesignNode.generate_id())),
			"kind": KIND_NAMED if str(item.get("kind", "")) == KIND_NAMED else KIND_AUTO,
			"title": str(item.get("title", "")),
			"description": str(item.get("description", "")),
			"time": float(item.get("time", 0)),
			"window": float(item.get("window", item.get("time", 0))),
			"note": str(item.get("note", "")),
			"digest": str(item.get("digest", "")),
			"size": int(item["size"]),
			"image_keys": Array(item.get("image_keys", [])) if item.get("image_keys", []) is Array else [],
			"data": Marshalls.base64_to_raw(str(item["data"])),
		}
		versions.append(v)
	images = {}
	for key in pool:
		images[str(key)] = str(pool[key])
	return OK


func save_to_file(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(to_dict()))
	file.close()
	return OK


## Reads the history in `path`. A missing file is an empty history.
func load_from_file(path: String) -> Error:
	versions = []
	images = {}
	if not FileAccess.file_exists(path):
		return OK
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return ERR_PARSE_ERROR
	return load_dict(json.data)
