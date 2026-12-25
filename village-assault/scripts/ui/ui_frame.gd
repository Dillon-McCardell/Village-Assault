extends RefCounted

## Puts a themed wooden panel behind `column` and keeps it fitted, so a plain VBox reads as a framed window without changing node
## paths that scripts and tests rely on.
static func frame_behind(column: Control, padding: float = 18.0) -> Panel:
	var panel := Panel.new()
	panel.name = "%sFrame" % column.name
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Containers re-layout their children, so attach the frame to the nearest
	# non-container ancestor, just behind the branch that holds the column.
	var branch: Node = column
	while branch.get_parent() is Container:
		branch = branch.get_parent()
	var host := branch.get_parent()
	host.add_child(panel)
	host.move_child(panel, branch.get_index())
	var fit := func() -> void:
		if not is_instance_valid(panel) or not is_instance_valid(column):
			return
		# Hug the content: columns often reserve more height than they fill.
		var rect := Rect2(
			column.global_position,
			Vector2(column.size.x, minf(column.size.y, column.get_combined_minimum_size().y))
		).grow(padding)
		panel.global_position = rect.position
		panel.size = rect.size
		panel.visible = column.visible
	column.item_rect_changed.connect(fit)
	column.visibility_changed.connect(fit)
	fit.call_deferred()
	return panel
