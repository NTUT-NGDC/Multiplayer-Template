class_name NetLabel
extends RefCounted
## 積木頭上的字（用專案的字型、黑色外框）。積木內部用。


## 在 parent 底下放一個置中的 Label，左上角在 at、寬 width
static func make(parent: Node, at: Vector2, width: float) -> Label:
	var label: Label = Label.new()
	label.position = at
	label.size = Vector2(width, 26)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label
