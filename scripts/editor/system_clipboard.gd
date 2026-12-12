class_name SystemClipboard
extends RefCounted
## Puts a PNG on the operating system's clipboard. Godot can read images
## from the clipboard but not write them, so this hands the image to the
## platform's own clipboard tool: osascript on macOS, PowerShell on Windows,
## and wl-copy or xclip on Linux and the BSDs. The image goes through a file
## in the app's user folder, passed as a plain argument (never through a
## shell command line built from text).


## Returns true when the image reached the clipboard.
static func set_png(png: PackedByteArray) -> bool:
	if png.is_empty() or DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return false
	var path := OS.get_user_data_dir().path_join("clipboard.png")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(png)
	f.close()
	var out := []
	match OS.get_name():
		"macOS":
			var posix := path.replace("\\", "\\\\").replace("\"", "\\\"")
			return OS.execute("osascript", ["-e", "set the clipboard to (read (POSIX file \"%s\") as «class PNGf»)" % posix], out) == 0
		"Windows":
			var win := path.replace("/", "\\").replace("'", "''")
			var script := "Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; " + \
				"$img = [System.Drawing.Image]::FromFile('%s'); [System.Windows.Forms.Clipboard]::SetImage($img); $img.Dispose()" % win
			return OS.execute("powershell", ["-NoProfile", "-STA", "-Command", script], out) == 0
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			if OS.has_environment("WAYLAND_DISPLAY"):
				# wl-copy reads the image from standard input; "$1" is the path.
				if OS.execute("sh", ["-c", "wl-copy --type image/png < \"$1\"", "sh", path], out) == 0:
					return true
			return OS.execute("xclip", ["-selection", "clipboard", "-t", "image/png", "-i", path], out) == 0
	return false
