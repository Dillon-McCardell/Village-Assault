class_name CreditsText
extends TextEdit

## License notices for everything the game ships: the font, the Godot engine and
## the libraries inside it. Showing them is a condition of using them.

const FONT_LICENSE_PATH: String = "res://assets/ui/fonts/OFL.txt"

func _ready() -> void:
	editable = false
	wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	context_menu_enabled = false
	# Built when first shown. It is long, and few players open it.
	visibility_changed.connect(_fill)
	_fill()

func _fill() -> void:
	if text.is_empty() and is_visible_in_tree():
		text = build_text()

static func build_text() -> String:
	var parts := PackedStringArray([
		"Village Assault %s" % BuildInfo.get_version(),
		"",
		"JERSEY 10 FONT",
		"",
		FileAccess.get_file_as_string(FONT_LICENSE_PATH),
		"",
		"GODOT ENGINE",
		"",
		Engine.get_license_text(),
		"",
		"LIBRARIES IN GODOT ENGINE",
	])
	for component: Dictionary in Engine.get_copyright_info():
		parts.append("")
		parts.append(str(component["name"]))
		for part: Dictionary in component["parts"]:
			for holder: String in part["copyright"]:
				parts.append("  (c) %s" % holder)
			parts.append("  License: %s" % part["license"])
	var licenses := Engine.get_license_info()
	for license_name: String in licenses:
		parts.append_array(["", "LICENSE: %s" % license_name, "", str(licenses[license_name])])
	return "\n".join(parts)
