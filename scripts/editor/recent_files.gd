class_name RecentFiles
extends RefCounted
## Most recently opened or saved files, kept in user:// between sessions.

const PATH := "user://recent_files.json"
const MAX_ENTRIES := 12

## Overridable for tests.
static var storage_path := PATH


static func list() -> Array:
	if not FileAccess.file_exists(storage_path):
		return []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(storage_path))
	if not (data is Array):
		return []
	return data.filter(func(p): return p is String and FileAccess.file_exists(p))


static func add(path: String) -> void:
	var items := list()
	items.erase(path)
	items.push_front(path)
	items.resize(mini(items.size(), MAX_ENTRIES))
	var file := FileAccess.open(storage_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(items))
