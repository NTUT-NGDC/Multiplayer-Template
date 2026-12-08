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

	# 彈跳板、傳送門
	var pad: Dictionary = third.things[third.add_thing("bounce", Vector2i(30, 20))]
	pad["values"]["direction"] = Vector2(0, 1)
	pad["values"]["strength"] = 700.0
	pad["values"]["length"] = 3
	third.add_thing("portal", Vector2i(10, 10))
	_check("傳送門" in third.problem(), "傳送門只放一個：提醒")
	third.add_thing("portal", Vector2i(60, 30))
	third.things[2]["values"]["radius"] = 21.0                    # 小
	_check(third.problem().is_empty() and third.things[1]["values"]["group"] == third.things[2]["values"]["group"], "傳送門：第二個自動同一組，沒有問題")
	_check(third.write(TEMP) == OK, "存檔：有彈跳板、傳送門")
	var fourth: TagMap = TagMap.read(TEMP)
	_check(fourth != null and str(fourth.things) == str(third.things), "存了再讀：彈跳板（往下、力道 700）、傳送門都一樣")
	level = (load(TEMP) as PackedScene).instantiate()
	var bounce: BouncePad = level.get_node_or_null("Bounce1") as BouncePad
	_check(bounce != null and bounce.direction == Vector2(0, 1) and bounce.strength == 700.0 and bounce.position == TagMap.thing_rect(pad).get_center(), "關卡：彈跳板的方向、力道、位置")
	_check(bounce != null and bounce.size == Vector2(48, 16), "關卡：彈跳板 3 格長（48×16）")
	_check((level.get_node_or_null("Portal2") as Portal) != null and (level.get_node("Portal2") as Portal).radius == 21.0 and NetGadgets.footprint("portal", fourth.things[2]["values"]) == Vector2i(3, 3), "關卡：小的傳送門（占 3×3 格）")
	_check((level.get_node_or_null("Portal1") as Portal) != null and (level.get_node("Portal1") as Portal).group == (level.get_node("Portal2") as Portal).group, "關卡：兩個傳送門同一組")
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
	editor.set_tool(5)                                            # 彈跳板
	editor.place(Vector2i(40, 20))
	var gadgets: NetGadgetPanel = editor.get("_thing_panel")
	_check(map.things.size() == 1 and map.things[0]["kind"] == "bounce" and gadgets.visible and not panel.visible, "編輯器：放彈跳板，右邊換成彈跳板的面板")
	gadgets.call("_set_value", "direction", Vector2(-1, 0))
	_check(TagMap.anchor_cell(map.things[0]) == Vector2i(40, 20) and NetGadgets.footprint("bounce", map.things[0]["values"]) == Vector2i(1, 5), "編輯器：彈跳板改往左，變直的，中間不動")
	gadgets.call("_set_value", "length", 7)
	_check(TagMap.anchor_cell(map.things[0]) == Vector2i(40, 20) and NetGadgets.footprint("bounce", map.things[0]["values"]) == Vector2i(1, 7), "編輯器：彈跳板改 7 格長，中間不動")
	editor.set_tool(1)                                            # 選取：拖著移動
	editor.place(Vector2i(40, 21))
	var dragging: Dictionary = editor.get("_dragging")
	_check(dragging.get("kind") == "thing" and dragging.get("index") == 0 and gadgets.visible, "編輯器：選取工具點到彈跳板，選起來、可以拖")
	editor.set_tool(6)                                            # 傳送門
	editor.place(Vector2i(10, 10))
	editor.place(Vector2i(70, 35))
	_check(map.things.size() == 3 and map.things[1]["values"]["group"] == 1 and map.things[2]["values"]["group"] == 1 and map.problem().is_empty(), "編輯器：放兩個傳送門，自動接起來")
	_check(editor.unplace(Vector2i(70, 35)) and map.things.size() == 2 and "傳送門" in map.problem(), "編輯器：右鍵拿掉一個傳送門，提醒只剩一個")
	editor.undo()
	_check(map.things.size() == 3, "編輯器：上一步，傳送門回來")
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
	ui.select("HUD/文字1")
	var text_rect: Rect2 = ui._rect_of("HUD/文字1")
	ui._press(text_rect.position)                                 # 左上角的把手
	ui._move_to(text_rect.position + Vector2(-40, -24), true)
	ui._release()
	var grown: Rect2 = ui._rect_of("HUD/文字1")
	_check(grown.position.is_equal_approx(text_rect.position + Vector2(-40, -24)) and grown.end.is_equal_approx(text_rect.end), "介面頁：拖左上角改大小（右下角不動）")
	ui._press(Vector2(grown.position.x, grown.get_center().y))     # 左邊中間的把手
	ui._move_to(Vector2(grown.end.x + 200, grown.get_center().y + 50), true)
	ui._release()
	var squeezed: Rect2 = ui._rect_of("HUD/文字1")
	_check(is_equal_approx(squeezed.size.x, 16.0) and is_equal_approx(squeezed.position.y, grown.position.y) and is_equal_approx(squeezed.end.x, grown.end.x), "介面頁：拖左邊只改寬度，最窄 16")
	editor.undo()
	_check(ui._rect_of("HUD/文字1").is_equal_approx(grown), "介面頁：改大小也能上一步")
	_check(NetUiLayout.image_files().has("res://icon.svg") and NetUiLayout.font_files().has("res://core/fonts/Cubic_11.woff2"), "介面頁：找得到專案裡的圖片、字型")
	ui.add_item("image")
	var picture: TextureRect = ui._copies.get("HUD/圖片1") as TextureRect
	_check(ui.selected == "HUD/圖片1" and picture != null and picture.texture != null and picture.texture.resource_path == "res://icon.svg", "介面頁：加一張圖片（圖片1）")
	ui.set_prop("HUD/圖片1", "tint", Color(1, 0.5, 0.5))
	ui.set_prop("HUD/圖片1", "keep_aspect", false)
	_check(picture.self_modulate == Color(1, 0.5, 0.5) and picture.stretch_mode == TextureRect.STRETCH_SCALE, "介面頁：圖片可以染色、拉滿")
	ui.select("")
	ui.set_theme_prop("font_size", 30)
	ui.set_theme_prop("panel_color", Color(0.5, 0.1, 0.1, 0.9))
	var result_copy: Control = ui._copies["NetRound/NetRoundUI/結果"]
	var hint_copy: Control = ui._copies["HUD/Hint"]
	_check(map.ui.has("_theme") and result_copy.theme != null and result_copy.theme.has_meta(NetUiLayout.THEME_MARK) and (result_copy.theme.get_stylebox("panel", "PanelContainer") as StyleBoxFlat).bg_color == Color(0.5, 0.1, 0.1, 0.9), "介面頁：整體主題改面板底色，結果框跟著換")
	_check(hint_copy.theme != null and hint_copy.theme.default_font_size == 30 and ui._theme_now["font_size"] == 30, "介面頁：整體主題改字的大小，沒設主題的提示也跟著換")
	editor.undo()
	_check(ui._theme_now["font_size"] == 30 and (ui._theme_now["panel_color"] as Color) != Color(0.5, 0.1, 0.1, 0.9), "介面頁：整體主題也能上一步")
	editor.redo()
	ui.set_prop("HUD/Fuse", "visible", false)
	var saved_path: String = "res://examples/tag/levels/_介面測試.tscn"
	_check(map.write(saved_path) == OK, "介面頁：存成關卡")
	var saved: Node = (ResourceLoader.load(saved_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	var saved_timer: Label = saved.get_node_or_null("NetRound/NetRoundUI/剩幾秒") as Label
	var saved_text: Label = saved.get_node_or_null("HUD/文字1") as Label
	_check(saved_timer != null and saved_timer.get_theme_font_size("font_size") == 50 and saved_text != null and saved_text.text == "加油！" and not (saved.get_node("HUD/Fuse") as Control).visible and (saved.get_node("HUD/Hint") as Control).offset_top < -400.0, "介面頁：存的關卡裡有改過的介面")
	var saved_picture: TextureRect = saved.get_node_or_null("HUD/圖片1") as TextureRect
	_check(saved_picture != null and saved_picture.texture != null and saved_picture.self_modulate == Color(1, 0.5, 0.5), "介面頁：存的關卡裡有加的圖片")
	_check(saved_timer != null and saved_timer.theme != null and saved_timer.theme.has_meta(NetUiLayout.THEME_MARK) and saved_timer.theme.default_font_size == 30 and (saved.get_node("HUD/Hint") as Control).theme == saved_timer.theme, "介面頁：存的關卡用改過的整體主題")
	saved.free()
	var again: TagMap = TagMap.read(saved_path)
	again.settings = TagMap.defaults()
	var rebuilt: Node = again.build(saved_path)
	_check(rebuilt.has_node("HUD/文字1") and rebuilt.has_node("NetRound/NetRoundUI"), "介面頁：重新讀這個關卡，加的文字還在")
	var kept: Dictionary = NetUiLayout.theme_values(NetUiLayout.current_theme(rebuilt))
	_check(kept["font_size"] == 30 and kept["panel_color"] == Color(0.5, 0.1, 0.1, 0.9), "介面頁：重新讀這個關卡，整體主題還在")
	again.ui = {"_theme": {"_reset": true}}
	var reset: Node = again.build(saved_path)
	_check(NetUiLayout.theme_values(NetUiLayout.current_theme(reset))["font_size"] == 20 and (reset.get_node("NetRound/NetRoundUI/剩幾秒") as Control).theme.default_font_size == 20, "介面頁：主題回到預設")
	reset.free()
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
	_check(play_timer != null and play_timer.get_theme_font_size("font_size") == 50 and play_level.has_node("HUD/文字1") and play_level.has_node("HUD/圖片1") and (play_level.get_node("HUD/Hint") as Control).theme.default_font_size == 30, "編輯器：試玩看得到改過的介面（含圖片、整體主題）")
	var play_portal: Portal = play_level.get_node_or_null("Portal1") as Portal if play_level != null else null
	_check(play_portal != null and play_portal.destination() == play_level.get_node_or_null("Portal2") and play_level.get_node_or_null("Bounce1") is BouncePad, "編輯器：試玩有彈跳板，傳送門接到另一個")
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
