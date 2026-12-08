class_name LevelEditorStyle
extends RefCounted
## 關卡編輯器的按鈕顏色，都寫在這裡。

## 存檔
const SAVE: Color = Color("2e8b57")
## 有東西還沒存檔
const UNSAVED: Color = Color("e0a526")
## 試玩
const PLAY: Color = Color("2f6fc4")
## 會弄掉東西（清空、停止）
const DANGER: Color = Color("b5403a")
## 選中的分頁、工具
const SELECTED: Color = Color("5aa9ff")
## 沒選的分頁、工具
const PLAIN: Color = Color("2d2d2d")
## 勾選框的外框（沒勾的時候也看得到框）
const CHECK_BORDER: Color = Color("9aa0a8")

## 勾選框的圖：{"unchecked", "checked"}（做一次就好）
static var _check_icons: Dictionary = {}


## 整顆按鈕上色
static func paint(button: Button, color: Color) -> void:
	var text: Color = Color.BLACK if color.get_luminance() > 0.55 else Color.WHITE
	button.add_theme_stylebox_override("normal", _box(color))
	button.add_theme_stylebox_override("hover", _box(color.lightened(0.15)))
	button.add_theme_stylebox_override("pressed", _box(color.darkened(0.2)))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, text)


## 只有字上色（一排很多顆的小按鈕，整顆上色會太花）
static func paint_text(button: Button, color: Color) -> void:
	for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(state, color.lightened(0.25))


## 可以按住的按鈕（分頁、工具）：選中的時候有亮藍色外框
static func paint_toggle(button: Button) -> void:
	var box: StyleBoxFlat = _box(SELECTED.darkened(0.65))
	box.border_color = SELECTED
	box.set_border_width_all(2)
	button.add_theme_stylebox_override("normal", _box(PLAIN))        # 每個狀態留白一樣，字才不會被切掉
	button.add_theme_stylebox_override("hover", _box(PLAIN.lightened(0.1)))
	button.add_theme_stylebox_override("disabled", _box(PLAIN.darkened(0.2)))
	for state: String in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, box)


## 存檔按鈕：沒存的時候變黃、多一個＊
static func paint_save(button: Button, unsaved: bool) -> void:
	var text: String = "存檔＊" if unsaved else "存檔"
	if button.text == text and button.has_theme_stylebox_override("normal"):
		return
	button.text = text
	button.custom_minimum_size = Vector2(72, 0)                   # 多了＊也不會變寬，旁邊的按鈕不會跳
	paint(button, UNSAVED if unsaved else SAVE)


## 勾選框：框有淺灰色外框（預設的沒勾時是深灰色，放在深色面板上看不到）；勾起來是藍底白勾
static func paint_check(box: CheckBox) -> void:
	if _check_icons.is_empty():
		_check_icons["unchecked"] = _check_icon(false)
		_check_icons["checked"] = _check_icon(true)
	for state: String in ["unchecked", "unchecked_disabled"]:
		box.add_theme_icon_override(state, _check_icons["unchecked"])
	for state: String in ["checked", "checked_disabled"]:
		box.add_theme_icon_override(state, _check_icons["checked"])


static func _check_icon(on: bool) -> ImageTexture:
	const SIZE: int = 18
	var image: Image = Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(SELECTED.darkened(0.15) if on else Color(0.12, 0.12, 0.14))
	var border: Color = SELECTED if on else CHECK_BORDER
	for i: int in SIZE:
		for edge: Vector2i in [Vector2i(i, 0), Vector2i(i, 1), Vector2i(i, SIZE - 1), Vector2i(i, SIZE - 2), Vector2i(0, i), Vector2i(1, i), Vector2i(SIZE - 1, i), Vector2i(SIZE - 2, i)]:
			image.set_pixelv(edge, border)
	if on:                                                        # 白色的勾：左下短斜線＋右上長斜線
		for t: int in 5:
			for w: int in 2:
				image.set_pixel(4 + t, 8 + t + w, Color.WHITE)
		for t: int in 7:
			for w: int in 2:
				image.set_pixel(8 + t, 12 - t + w - 1, Color.WHITE)
	return ImageTexture.create_from_image(image)


static func _box(color: Color) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(3)
	box.content_margin_left = 6.0
	box.content_margin_right = 6.0
	box.content_margin_top = 4.0
	box.content_margin_bottom = 4.0
	return box
