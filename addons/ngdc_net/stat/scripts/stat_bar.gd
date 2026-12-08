class_name StatBar
extends ProgressBar
## 數值條：顯示一個 Stat（例如「氧氣 80/100」）。把 stat_bar.tscn 拖進 HUD，在檢查器指定 Stat。
## 條的底色、字的樣子在 stat_bar.tscn 和 ui/net_theme.tres 改。

## 要顯示哪個 Stat
@export var stat: Stat
## 條的顏色
@export var bar_color: Color = Color(0.3, 0.75, 1.0)
## 顯示數字
@export var show_number: bool = true

var _text: Label


func _ready() -> void:
	custom_minimum_size = Vector2(maxf(custom_minimum_size.x, 240), maxf(custom_minimum_size.y, 26))
	show_percentage = false
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = bar_color
	fill.set_corner_radius_all(6)
	add_theme_stylebox_override("fill", fill)
	_text = get_node_or_null("數字") as Label
	if _text == null:
		_text = Label.new()
		_text.name = "數字"
		_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_text.add_theme_color_override("font_outline_color", Color.BLACK)
		_text.add_theme_constant_override("outline_size", 4)
		add_child(_text)
	if stat == null:
		push_warning("[StatBar] 還沒指定 Stat")
		return
	min_value = stat.min_value
	max_value = stat.max_value
	stat.changed.connect(func(_v: float) -> void: _refresh())
	_refresh()


func _refresh() -> void:
	value = stat.value
	_text.text = "%s %d/%d" % [stat.label, roundi(stat.value), roundi(stat.max_value)] if show_number else stat.label
