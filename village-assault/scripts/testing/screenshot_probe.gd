class_name ScreenshotProbe
extends RefCounted

const MAX_RESTORE_FRAMES: int = 120

## Visual debugging helper for scene tests and probes. Captures a rendered
## frame of the given viewport to a PNG so rendering issues (fog, tile
## layers, overlays) can be inspected instead of inferred from state.
##
## Usage from a GdUnit scene test (requires a rendered run, not --headless):
##   var saved := await ScreenshotProbe.capture(game.get_viewport(), "/tmp/probe.png")
## Returns the absolute saved path, or "" when rendering is unavailable.
static func capture(viewport: Viewport, path: String) -> String:
	if viewport == null or DisplayServer.get_name() == "headless":
		return ""
	# A minimized window never draws, so frame_post_draw would never fire.
	if not DisplayServer.window_can_draw():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		var tree := viewport.get_tree()
		for _i in range(MAX_RESTORE_FRAMES):
			if DisplayServer.window_can_draw():
				break
			await tree.process_frame
		if not DisplayServer.window_can_draw():
			push_warning("ScreenshotProbe: window cannot draw (minimized?); skipped %s" % path)
			return ""
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var absolute := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	if image.save_png(absolute) != OK:
		return ""
	return absolute

## Frames a world position before capturing, so probes can aim at the exact
## tiles under investigation. Zoom 4.0 makes individual 16px tiles legible.
static func capture_world_position(
	game: Node,
	world_position: Vector2,
	path: String,
	zoom: float = 4.0
) -> String:
	var camera := game.get_node_or_null("Camera2D") as Camera2D
	if camera != null:
		camera.position = world_position
		camera.zoom = Vector2(zoom, zoom)
	return await capture(game.get_viewport(), path)
