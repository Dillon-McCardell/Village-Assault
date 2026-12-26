class_name UpdateChecker
extends HTTPRequest

## Asks GitHub once per launch whether a newer release exists. It never downloads
## or opens anything by itself, and says nothing when the check fails.

signal update_found(version: String)

const LATEST_RELEASE_URL: String = "https://api.github.com/repos/Dillon-McCardell/Village-Assault/releases/latest"
## The only page the game ever opens. Never open an address from the response.
const DOWNLOAD_PAGE_URL: String = "https://github.com/Dillon-McCardell/Village-Assault/releases/latest"

## Kept between visits to the main menu.
static var _checked: bool = false
static var _found_version: String = ""

func _ready() -> void:
	timeout = 8.0
	body_size_limit = 1024 * 1024
	request_completed.connect(_on_request_completed)
	if not _found_version.is_empty():
		update_found.emit.call_deferred(_found_version)
	elif BuildInfo.is_release() and not _checked and DisplayServer.get_name() != "headless":
		_checked = true
		request(LATEST_RELEASE_URL, ["Accept: application/vnd.github+json"])

func _on_request_completed(
	result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray
) -> void:
	if result != RESULT_SUCCESS or response_code != 200:
		return
	var version := read_newer_version(body.get_string_from_utf8(), BuildInfo.get_version())
	if version.is_empty():
		return
	_found_version = version
	update_found.emit(version)

## The release's version when it is newer than `current`, otherwise empty.
static func read_newer_version(response: String, current: String) -> String:
	var json := JSON.new()
	if json.parse(response) != OK or not json.data is Dictionary:
		return ""
	var tag := str((json.data as Dictionary).get("tag_name", ""))
	return tag.trim_prefix("v") if BuildInfo.is_newer(tag, current) else ""
