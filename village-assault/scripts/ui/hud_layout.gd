extends RefCounted

## The screen area HUD controls lay out in: the real window size, minus the
## debug console strip along the bottom while the debug overlay is on.

const DEBUG_CONSOLE_HEIGHT: float = 160.0

static func get_play_area_size(node: Node) -> Vector2:
	var size := Vector2(
		ProjectSettings.get_setting("display/window/size/viewport_width", 1152),
		ProjectSettings.get_setting("display/window/size/viewport_height", 648)
	)
	if node != null and node.is_inside_tree():
		size = node.get_viewport().get_visible_rect().size
	if UserSettings.debug_overlay_enabled:
		size.y = maxf(0.0, size.y - DEBUG_CONSOLE_HEIGHT)
	return size

## Calls `relayout` whenever the window resizes or the debug console toggles.
static func watch(node: Node, relayout: Callable) -> void:
	node.get_viewport().size_changed.connect(relayout)
	# unbind keeps the node as the target, so freeing it drops the connection.
	UserSettings.debug_overlay_changed.connect(relayout.unbind(1))
