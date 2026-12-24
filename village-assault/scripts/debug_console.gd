extends Node

## In-game log console. Lines are always kept in a small in-memory buffer, but
## the TextEdit is only touched while the debug overlay is enabled, so hidden
## logging stays cheap no matter how chatty gameplay systems are.

const MAX_BUFFERED_LINES: int = 200

var _console: TextEdit = null
var _lines: PackedStringArray = PackedStringArray()

func set_label(console: TextEdit) -> void:
	_console = console
	refresh_console()

func get_buffered_lines() -> PackedStringArray:
	return _lines

func log_msg(msg: String) -> void:
	var line: String = "[%.2f] %s" % [Time.get_ticks_msec() * 0.001, msg]
	_lines.append(line)
	if _lines.size() > MAX_BUFFERED_LINES:
		_lines = _lines.slice(_lines.size() - MAX_BUFFERED_LINES)
	if not _is_console_live():
		return
	var last_line := _console.get_line_count() - 1
	_console.insert_text(line + "\n", last_line, _console.get_line(last_line).length())
	while _console.get_line_count() > MAX_BUFFERED_LINES + 1:
		_console.remove_line_at(0)
	_console.scroll_vertical = _console.get_line_count()

## Rewrites the console from the buffer, e.g. when the overlay is turned on.
func refresh_console() -> void:
	if not _is_console_live():
		return
	_console.text = "\n".join(_lines) + ("\n" if not _lines.is_empty() else "")
	_console.scroll_vertical = _console.get_line_count()

func _is_console_live() -> bool:
	return _console != null and is_instance_valid(_console) and UserSettings.debug_overlay_enabled
