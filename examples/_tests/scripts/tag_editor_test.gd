extends Node
## 鬼抓人編輯器的測試：讀關卡、存回去再讀一次一樣、畫牆、放門和出生點、上一步、規則頁、試玩。
##   godot --headless --path . res://examples/_tests/tag_editor_test.tscn
## 會在 levels/ 存一個暫時的關卡，測完刪掉。

const LEVEL: String = "res://examples/tag/levels/tag.tscn"
const TEMP: String = "res://examples/tag/levels/_editor_test.tscn"

var _fails: PackedStringArray = []
var _passes: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().create_timer(60.0).timeout.connect(func() -> void: _finish("超過 60 秒，測試卡住了"))
	_test_read()
	_test_round_trip()
	await _test_editor()
	_remove(TEMP)
	LevelEditor.forget_sessions()
	_finish()


## 讀範例關卡
func _test_read() -> void:
	var map: TagMap = TagMap.read(LEVEL)
	_check(map != null and map.size == Vector2i(80, 45), "讀關卡：場地 80×45 格（1280×720）")
	if map == null:
		return
	var level: Node = (load(LEVEL) as PackedScene).instantiate()
	var cells: int = 0
	for rect: Rect2 in (level.get_node("Arena") as TagArena).obstacles:
		cells += int(rect.get_area()) / (TagMap.CELL * TagMap.CELL)
	level.free()
	_check(map.walls.size() == cells, "讀關卡：障礙物變成 %d 格（跟長方形加起來一樣）" % map.walls.size())
	_check(map.doors.size() == 3, "讀關卡：3 扇門")
	var hut: Dictionary = _door_named(map, "DoorHut")
	var left: Dictionary = _door_named(map, "DoorLeft")
	_check(not hut.is_empty() and not hut["vertical"] and hut["length"] == 6 and hut["cell"] == Vector2i(37, 18), "讀關卡：小屋的門是橫的、6 格、在 (37, 18)")
	_check(not left.is_empty() and left["vertical"] and left["length"] == 5 and left["cell"] == Vector2i(19, 11), "讀關卡：左邊的門是直的、5 格、在 (19, 11)")
	_check(map.spawns.size() == 8 and map.spawns[0] == Vector2(870, 360), "讀關卡：8 個出生點，第 1 個在 (870, 360)")
	_check(map.settings.has("TagRules") and map.settings["TagRules"].has("mode") and map.settings["NetRound"]["duration"] == 90.0, "讀關卡：規則的數值（一局 90 秒）")
	_check(map.problem().is_empty(), "讀關卡：沒有問題，可以玩")


## 存成另一關再讀回來；改了再存，其他節點還在
func _test_round_trip() -> void:
	_remove(TEMP)
	var map: TagMap = TagMap.read(LEVEL)
	map.map_name = "_editor_test"
	_check(map.write(TEMP) == OK, "存檔：存成新的關卡")
	var again: TagMap = TagMap.read(TEMP)
	_check(again != null and again.walls == map.walls and again.spawns == map.spawns and again.size == map.size, "存了再讀：牆、出生點、大小都一樣")
	_check(again != null and _doors_key(again) == _doors_key(map), "存了再讀：門一樣（位置、方向、長度、時間）")
	var text: String = FileAccess.get_file_as_string(TEMP)
	_check(text.contains("[editable path=\"PlayerSpawner\"]"), "存檔：出生點的 Editable Children 有開（不然編輯器存檔會弄丟位置）")
	again.set_wall(Vector2i(5, 5), true)
	again.doors.remove_at(0)
	again.spawns.resize(3)
	again.settings["NetRound"]["duration"] = 120.0
	again.doors[0]["values"]["seal_seconds"] = 2.5
	_check(again.write(TEMP) == OK, "存檔：改了再存")
	var third: TagMap = TagMap.read(TEMP)
	_check(third != null and third.walls.has(Vector2i(5, 5)) and third.doors.size() == 2 and third.spawns.size() == 3, "改了再讀：多一格牆、少一扇門、剩 3 個出生點")
	_check(third != null and third.settings["NetRound"]["duration"] == 120.0 and third.doors[0]["values"]["seal_seconds"] == 2.5, "改了再讀：一局 120 秒、門封門要 2.5 秒")
	var level: Node = (load(TEMP) as PackedScene).instantiate()
	_check(level.has_node("HUD/Hint") and level.has_node("TagRules") and level.has_node("Camera2D"), "改了再讀：HUD、規則、鏡頭這些沒管的節點都還在")
	level.free()


func _test_editor() -> void:
	LevelEditor.forget_sessions()
	var editor: LevelEditor = (load("res://examples/tag/map_editor/map_editor.tscn") as PackedScene).instantiate()
	add_child(editor)
	await get_tree().process_frame
	_check(editor.load_map(LEVEL), "編輯器：讀得到範例關卡")
	var map: TagMap = editor.map
	var walls: int = map.walls.size()
	editor.set_tool(0)
	editor.set_shape(LevelEditor.Shape.RECT)
	editor.press(editor.cell_center(Vector2i(2, 2)), false)
	editor.release(editor.cell_center(Vector2i(4, 3)))
	_check(map.walls.size() == walls + 6, "編輯器：拉一個 3×2 的牆")
	editor.press(editor.cell_center(Vector2i(2, 2)), true)
	editor.release(editor.cell_center(Vector2i(2, 3)))
	_check(map.walls.size() == walls + 4, "編輯器：右鍵擦掉 2 格")
	editor.press(editor.cell_center(Vector2i(0, 0)), false)
	editor.release(editor.cell_center(Vector2i(0, 0)))
	_check(not map.walls.has(Vector2i(0, 0)), "編輯器：外牆那一圈不算障礙物（本來就是牆）")
	editor.set_tool(2)                                            # 直的門
	editor.place(Vector2i(19, 31))                                # 左邊牆的缺口
	var door: Dictionary = map.doors[map.doors.size() - 1]
	_check(map.doors.size() == 4 and door["vertical"] and door["cell"] == Vector2i(19, 29), "編輯器：放一扇直的門，點的那格在正中間")
	var panel: TagDoorPanel = editor.get("_door_panel")
	_check(panel.visible and panel.index == 3, "編輯器：放好的門自動選起來，右邊看得到它的數值")
	editor.set_tool(3)                                            # 橫的門放在牆上：牆會打開
	map.set_wall(Vector2i(50, 10), true)
	editor.place(Vector2i(50, 10))
	_check(map.doors.size() == 5 and not map.walls.has(Vector2i(50, 10)), "編輯器：門放在牆上，底下的牆拿掉")
	editor.call("delete_door", 4)
	_check(map.doors.size() == 4 and not panel.visible, "編輯器：刪掉門，面板關起來")
	editor.undo()
	_check(map.doors.size() == 5, "編輯器：上一步，門回來")
	editor.set_tool(4)                                            # 出生點
	_check(editor.place(Vector2i(10, 40)) and map.spawns.size() == 9, "編輯器：多放一個出生點")
	_check(not editor.place(Vector2i(19, 5)), "編輯器：出生點不能放在牆上")
	_check(editor.unplace(Vector2i(10, 40)) and map.spawns.size() == 8, "編輯器：右鍵拿掉出生點")
	var rules: NetSettingsPage = editor.get("_rule_page")
	var mode: int = map.settings["TagRules"]["mode"]
	rules.set_value("TagRules", "mode", 1 if mode != 1 else 0)
	_check(map.settings["TagRules"]["mode"] != mode, "編輯器：規則頁改規則")
	editor.undo()
	_check(map.settings["TagRules"]["mode"] == mode, "編輯器：規則也能上一步")
	var ui: NetUiPage = editor.get("_ui_page")
	editor.set_page(2)                                            # 介面
	await get_tree().process_frame
	_check(ui.items.has("HUD/Hint") and not rules.sections.has("HUD") and not rules.sections["NetRound"].has("show_timer"), "編輯器：提示、計時在「介面」頁，不在「規則」頁")
	_check(ui._copies.has("HUD/Hint") and ui._copies.has("NetRound/NetRoundUI/剩幾秒") and ui._copies.has("NetRound/NetRoundUI/結果"), "介面頁：畫面上有提示、剩幾秒、結果")
	ui.set_setting("HUD", "hint_seconds", 0.0)
	_check(map.settings["HUD"]["hint_seconds"] == 0.0, "介面頁：選提示改秒數")
	editor.undo()
	_check(map.settings["HUD"]["hint_seconds"] == 3.0, "介面頁：改秒數也能上一步")
	var hint_rect: Rect2 = ui._rect_of("HUD/Hint")
	_check(ui.item_at(hint_rect.get_center()) == "HUD/Hint", "介面頁：點得到提示")
	ui._press(hint_rect.get_center())
	ui._move_to(hint_rect.get_center() + Vector2(3, -400), true)
	ui._release()
	var moved: Rect2 = ui._rect_of("HUD/Hint")
	_check(ui.selected == "HUD/Hint" and absf(moved.position.y - (hint_rect.position.y - 400.0)) <= 8.0 and absf(moved.get_center().x - 640.0) < 1.0, "介面頁：拖著往上移（左右對齊正中間）")
	_check(map.ui.has("HUD/Hint") and (map.ui["HUD/Hint"]["offsets"] as Vector4).y < -400.0, "介面頁：移動記在地圖裡")
	editor.undo()
	_check(not map.ui.has("HUD/Hint"), "介面頁：移動也能上一步")
	editor.redo()
	ui.set_prop("NetRound/NetRoundUI/剩幾秒", "font_size", 50)
	ui.set_prop("NetRound/NetRoundUI/剩幾秒", "font_color", Color.YELLOW)
	ui.add_item("text")
	_check(ui.selected == "HUD/文字1" and ui._copies.has("HUD/文字1"), "介面頁：加一段文字（文字1）")
	ui.set_prop("HUD/文字1", "text", "加油！")
	ui.add_item("panel")
	ui.delete_selected()
	_check(not map.ui.has("HUD/面板1") and not ui._copies.has("HUD/面板1"), "介面頁：刪掉自己加的面板")
	ui.select("HUD/Hint")
	ui.delete_selected()
	_check(ui._copies.has("HUD/Hint"), "介面頁：內建的不能刪")
	ui.set_prop("HUD/Fuse", "visible", false)
	var saved_path: String = "res://examples/tag/levels/_介面測試.tscn"
	_check(map.write(saved_path) == OK, "介面頁：存成關卡")
	var saved: Node = (ResourceLoader.load(saved_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	var saved_timer: Label = saved.get_node_or_null("NetRound/NetRoundUI/剩幾秒") as Label
	var saved_text: Label = saved.get_node_or_null("HUD/文字1") as Label
	_check(saved_timer != null and saved_timer.get_theme_font_size("font_size") == 50 and saved_text != null and saved_text.text == "加油！" and not (saved.get_node("HUD/Fuse") as Control).visible and (saved.get_node("HUD/Hint") as Control).offset_top < -400.0, "介面頁：存的關卡裡有改過的介面")
	saved.free()
	var again: TagMap = TagMap.read(saved_path)
	again.settings = TagMap.defaults()
	var rebuilt: Node = again.build(saved_path)
	_check(rebuilt.has_node("HUD/文字1") and rebuilt.has_node("NetRound/NetRoundUI"), "介面頁：重新讀這個關卡，加的文字還在")
	rebuilt.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(saved_path))
	editor.set_page(0)
	_check(editor.start_test(), "編輯器：試玩")
	var spawner: PlayerSpawner = null
	for i: int in 30:
		await get_tree().physics_frame
		var play: Node = editor.get("_play")
		spawner = play.get_node_or_null("PlayerSpawner") as PlayerSpawner if play != null else null
		if spawner != null and spawner.get_player(1) != null:
			break
	var count: int = 0
	if spawner != null:
		for child: Node in spawner.get_children():
			if child is NetPlayer:
				count += 1
	_check(count == 4, "編輯器：試玩有自己＋3 個假人（%d 個）" % count)
	var play_level: Node = editor.get("_play")
	_check(play_level != null and play_level.has_node("DoorLeft") and play_level.get_children().filter(func(n: Node) -> bool: return n is TagDoor).size() == 5, "編輯器：試玩用的是改過的地圖（5 扇門）")
	var play_timer: Label = play_level.get_node_or_null("NetRound/NetRoundUI/剩幾秒") as Label if play_level != null else null
	_check(play_timer != null and play_timer.get_theme_font_size("font_size") == 50 and play_level.has_node("HUD/文字1"), "編輯器：試玩看得到改過的介面")
	editor.stop_test()
	await get_tree().process_frame
	_check(not editor.is_testing(), "編輯器：停止試玩")
	editor.queue_free()
	await get_tree().process_frame


func _door_named(map: TagMap, text: String) -> Dictionary:
	for door: Dictionary in map.doors:
		if door["name"] == text:
			return door
	return {}


func _doors_key(map: TagMap) -> String:
	var parts: PackedStringArray = []
	for door: Dictionary in map.doors:
		parts.append(str([door["name"], door["cell"], door["vertical"], door["length"], door["values"]]))
	parts.sort()
	return "|".join(parts)


func _remove(path: String) -> void:
	for file: String in [path, path + ".uid"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(file))


func _check(ok: bool, text: String) -> void:
	if ok:
		_passes += 1
		print("  PASS ", text)
	else:
		_fails.append(text)
		print("  FAIL ", text)


func _finish(error: String = "") -> void:
	if not error.is_empty():
		_fails.append(error)
	_remove(TEMP)
	if _fails.is_empty():
		print("[鬼抓人編輯器測試] 全部 PASS（%d 項）" % _passes)
	else:
		print("[鬼抓人編輯器測試] %d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)])
	get_tree().quit(0 if _fails.is_empty() else 1)
