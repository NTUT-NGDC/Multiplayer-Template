class_name CoopThingPanel
extends PanelContainer
## 地圖頁右邊的面板：點到的那個機關（門、壓力板、巡邏怪……），改它的數值。

## 要改之前（編輯器記上一步）
signal will_change()
signal delete_pressed()

var map: CoopMap
## 第幾個機關（沒選＝-1）
var index: int = -1
var say: Callable = func(_text: String) -> void: pass

var _title: Label
var _note: Label
var _grid: GridContainer
var _delete: Button


func _ready() -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	box.add_child(_title)
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_font_size_override("font_size", 14)
	_note.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	box.add_child(_note)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(_grid)
	_delete = Button.new()
	_delete.focus_mode = Control.FOCUS_NONE
	_delete.pressed.connect(func() -> void: delete_pressed.emit())
	LevelEditorStyle.paint(_delete, LevelEditorStyle.DANGER)
	box.add_child(_delete)


func commit() -> void:
	LevelEditorForm.commit(self)


## 換了機關、上一步：重新讀
func refresh() -> void:
	visible = map != null and index >= 0 and index < map.things.size()
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	if not visible:
		return
	var thing: Dictionary = map.things[index]
	var kind: String = thing["kind"]
	_title.text = "%s：%s" % [CoopMap.NAMES[kind], thing["name"]]
	_note.text = _note_of(kind)
	_delete.text = "刪掉這個%s" % CoopMap.NAMES[kind]
	_delete.visible = kind != "goal"
	if kind == "gate":
		LevelEditorForm.add(_grid, LevelEditorForm.options("vertical", "方向", ["橫的", "直的"], "直的門擋左右、橫的門擋上下（像地板上的活門）", [false, true]), thing["vertical"], _set_shape, 150, 15)
		LevelEditorForm.add(_grid, LevelEditorForm.number("length", "長度", 2, 30, 1, " 格", "門有幾格長（一格 16 px）", true), thing["length"], _set_shape, 150, 15)
	for field: Dictionary in CoopMap.thing_fields(kind):
		LevelEditorForm.add(_grid, field, thing["values"][field["name"]], _set_value, 150, 15)


static func _note_of(kind: String) -> String:
	match kind:
		"gate": return "同一組（顏色一樣）的壓力板有人站就打開"
		"plate": return "有人站上去，同一組的門就打開。點地面上面那一格放"
		"checkpoint": return "有人碰到就插起來；之後沒有隊友可以踩時，從這裡復活"
		"enemy": return "左右走，撞牆或走到邊緣就回頭；碰到的人會死掉等復活"
		"goal": return "全部的人都進來就過關（需要幾個人填 0＝全部）"
	return NetGadgets.note(kind)


## 改方向、長度：中心不動
func _set_shape(field: String, value: Variant) -> void:
	var thing: Dictionary = map.things[index]
	if thing[field] == value:
		return
	will_change.emit()
	var middle: Vector2i = CoopMap.anchor_cell(thing)
	thing[field] = value
	map.move_thing(thing, middle)
	map.open_doorway(thing)
	map.emit_changed()


func _set_value(field: String, value: Variant) -> void:
	var thing: Dictionary = map.things[index]
	if thing["values"][field] == value:
		return
	will_change.emit()
	var middle: Vector2i = CoopMap.anchor_cell(thing)                # 彈跳板換方向會變直的：點的那一格不動
	thing["values"][field] = value
	map.move_thing(thing, middle)
	map.emit_changed()
