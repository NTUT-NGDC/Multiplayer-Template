extends Node
## 一起過關編輯器的測試：讀關卡、存回去再讀一次一樣、畫地形、放機關和出生點、上一步、規則頁、試玩。
##   godot --headless --path . res://examples/_tests/coop_editor_test.tscn
## 會在 levels/ 存一個暫時的關卡，測完刪掉。

const LEVEL: String = "res://examples/coop/levels/coop.tscn"
const TEMP: String = "res://examples/coop/levels/_editor_test.tscn"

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
	var map: CoopMap = CoopMap.read(LEVEL)
	_check(map != null and map.size == Vector2i(240, 45), "讀關卡：240×45 格（三個畫面寬）")
	if map == null:
		return
	var level: Node = (load(LEVEL) as PackedScene).instantiate()
	var cells: int = 0
	for rect: Rect2 in (level.get_node("Ground") as CoopGround).blocks:
		cells += int(rect.get_area()) / (CoopMap.CELL * CoopMap.CELL)
	level.free()
	_check(map.walls.size() == cells, "讀關卡：地形變成 %d 格（跟長方形加起來一樣）" % map.walls.size())
	var counts: Dictionary = {}
	for thing: Dictionary in map.things:
		counts[thing["kind"]] = int(counts.get(thing["kind"], 0)) + 1
	_check(counts == {"gate": 2, "plate": 3, "checkpoint": 3, "enemy": 2, "goal": 1}, "讀關卡：2 道門、3 塊壓力板、3 支重生旗、2 隻巡邏怪、1 個終點 %s" % counts)
	var gate: Dictionary = _thing_named(map, "Gate2")
	_check(not gate.is_empty() and gate["vertical"] and gate["length"] == 10 and gate["cell"] == Vector2i(100, 30) and gate["values"]["group"] == 2, "讀關卡：第 2 道門是直的、10 格、在 (100, 30)、第 2 組")
	var plate: Dictionary = _thing_named(map, "Plate1")
	_check(not plate.is_empty() and plate["cell"] == Vector2i(40, 30), "讀關卡：高牆上的壓力板在 (40, 30)")
	_check(_thing_named(map, "Enemy2").get("values", {}).get("start_direction", -1) == 0, "讀關卡：第 2 隻巡邏怪一開始往左")
	_check(map.spawns.size() == 4 and map.spawns[0] == Vector2(72, 616), "讀關卡：4 個出生點，第 1 個在 (72, 616)")
	_check(map.settings.has("Chain") and map.settings["Chain"]["enabled"] == false and map.settings["NetRound"]["duration"] == 180.0, "讀關卡：規則的數值（鏈子關著、一局 180 秒）")
	_check(map.problem().is_empty(), "讀關卡：沒有問題，可以玩")


## 存成另一關再讀回來；改了再存，其他節點還在
func _test_round_trip() -> void:
	_remove(TEMP)
	var map: CoopMap = CoopMap.read(LEVEL)
	map.map_name = "_editor_test"
	_check(map.write(TEMP) == OK, "存檔：存成新的關卡")
	var again: CoopMap = CoopMap.read(TEMP)
	_check(again != null and again.walls == map.walls and again.spawns == map.spawns and again.size == map.size, "存了再讀：地形、出生點、大小都一樣")
	_check(again != null and _things_key(again) == _things_key(map), "存了再讀：機關一樣（位置、種類、數值）")
	var text: String = FileAccess.get_file_as_string(TEMP)
	_check(text.contains("[editable path=\"PlayerSpawner\"]"), "存檔：出生點的 Editable Children 有開")
	again.set_wall(Vector2i(5, 5), true)
	again.things.remove_at(again.things.find(_thing_named(again, "Enemy1")))
	again.spawns.resize(2)
	again.settings["Chain"]["enabled"] = true
	_thing_named(again, "Plate2")["values"]["needed"] = 2
	_check(again.write(TEMP) == OK, "存檔：改了再存")
	var third: CoopMap = CoopMap.read(TEMP)
	_check(third != null and third.walls.has(Vector2i(5, 5)) and _thing_named(third, "Enemy1").is_empty() and third.spawns.size() == 2, "改了再讀：多一格地形、少一隻怪、剩 2 個出生點")
	_check(third != null and third.settings["Chain"]["enabled"] == true and _thing_named(third, "Plate2")["values"]["needed"] == 2, "改了再讀：鏈子打開、壓力板要 2 個人")
	var level: Node = (load(TEMP) as PackedScene).instantiate()
	_check(level.has_node("HUD/Hint") and level.has_node("CoopRules") and level.has_node("Camera2D"), "改了再讀：HUD、規則、鏡頭這些沒管的節點都還在")
	_check((level.get_node("CoopRules") as CoopRules).goal == level.get_node("Goal"), "改了再讀：規則還接著終點")
	var board: ScoreBoard = level.get_node_or_null("ScoreBoard") as ScoreBoard
	_check(board != null and not board.show_board and not board.announce_on_time_up and third.settings["ScoreBoard"]["show_board"] == false, "計分板：關卡裡有，但預設不顯示、時間到不宣布")
	level.free()

	# 金幣、彈跳板、傳送門
	var coin: Dictionary = third.things[third.add_thing("coin", Vector2i(30, 39))]
	coin["values"]["radius"] = 24.0                               # 大
	coin["values"]["shape"] = 0                                   # 圓
	var pad: Dictionary = third.things[third.add_thing("bounce", Vector2i(40, 39))]
	pad["values"]["direction"] = Vector2(-1, 0)
	pad["values"]["length"] = 8
	for at: Vector2i in [Vector2i(50, 30), Vector2i(70, 30)]:
		var portal: Dictionary = third.things[third.add_thing("portal", at)]
		portal["values"]["group"] = NetGadgets.free_portal_group(third.things.filter(func(t: Dictionary) -> bool: return t != portal))
		portal["values"]["radius"] = 42.0                         # 大
	_check(third.problem().is_empty(), "傳送門：連著放兩個，自動同一組，沒有問題")
	_check(third.write(TEMP) == OK, "存檔：有金幣、彈跳板、傳送門")
	var fourth: CoopMap = CoopMap.read(TEMP)
	_check(fourth != null and _things_key(fourth) == _things_key(third), "存了再讀：金幣、彈跳板（往左）、傳送門都一樣")
	level = (load(TEMP) as PackedScene).instantiate()
	var bounce: BouncePad = level.get_node_or_null("Bounce1") as BouncePad
	var gate_a: Portal = level.get_node_or_null("Portal1") as Portal
	var coin_node: Pickup = level.get_node_or_null("Coin1") as Pickup
	_check(coin_node != null and coin_node.radius == 24.0 and coin_node.shape == 0 and CoopMap.footprint(coin) == Vector2i(3, 3), "關卡：大的圓形金幣（占 3×3 格）")
	_check(bounce != null and bounce.size == Vector2(16, 128) and bounce.direction == Vector2(-1, 0), "關卡：往左、8 格長的彈跳板（直的 16×128）")
	_check(fourth != null and _thing_named(fourth, "Bounce1")["values"]["length"] == 8 and _thing_named(fourth, "Coin1")["values"]["radius"] == 24.0, "存了再讀：彈跳板長度、金幣大小讀得回來")
	_check(gate_a != null and gate_a.radius == 42.0 and CoopMap.footprint(_thing_named(fourth, "Portal1")) == Vector2i(6, 6), "關卡：大的傳送門（占 6×6 格）")
	_check(gate_a != null and gate_a.group == 1 and (level.get_node("Portal2") as Portal).group == 1 and gate_a.color == NetGadgets.group_color(1), "關卡：兩個傳送門都是第 1 組、同一個顏色")
	level.free()
	fourth.things.remove_at(fourth.things.find(_thing_named(fourth, "Portal2")))
	_check("傳送門" in fourth.problem(), "傳送門只有一個：提醒（%s）" % fourth.problem())

	# 箱子、大箱子
	var box_map: CoopMap = CoopMap.read(LEVEL)
	box_map.add_thing("box", Vector2i(20, 39))
	var big_idx: int = box_map.add_thing("big_box", Vector2i(32, 39))
	box_map.things[big_idx]["values"]["players_needed"] = 3
	box_map.things[big_idx]["values"]["label"] = "冰箱"
	_check(box_map.write(TEMP) == OK, "存檔：加上箱子、大箱子")
	var read_back: CoopMap = CoopMap.read(TEMP)
	var rb_box: Dictionary = _thing_named(read_back, "Box1") if read_back != null else {}
	var rb_big: Dictionary = _thing_named(read_back, "BigBox1") if read_back != null else {}
	_check(
		not rb_box.is_empty() and not rb_big.is_empty()
		and rb_big["values"]["players_needed"] == 3 and rb_big["values"]["label"] == "冰箱"
		and CoopMap.footprint(rb_box) == Vector2i(3, 3) and CoopMap.footprint(rb_big) == Vector2i(8, 4),
		"存了再讀：箱子、大箱子都在，數值與格數對"
	)
	var box_level: Node = (ResourceLoader.load(TEMP, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	var b_node: Carryable = box_level.get_node_or_null("Box1") as Carryable
	var big_node: Carryable = box_level.get_node_or_null("BigBox1") as Carryable
	_check(
		b_node != null and b_node.side_view and b_node.players_needed == 1
		and big_node != null and big_node.side_view and big_node.players_needed == 3 and big_node.label == "冰箱",
		"關卡：Box1、BigBox1 是 Carryable，side_view、人數、字都對"
	)
	box_level.free()


func _test_editor() -> void:
	LevelEditor.forget_sessions()
	var editor: LevelEditor = (load("res://examples/coop/map_editor/map_editor.tscn") as PackedScene).instantiate()
	add_child(editor)
	await get_tree().process_frame
	_check(editor.load_map(LEVEL), "編輯器：讀得到範例關卡")
	var map: CoopMap = editor.map
	var walls: int = map.walls.size()
	editor.set_tool(0)
	editor.set_shape(LevelEditor.Shape.RECT)
	editor.press(editor.cell_center(Vector2i(20, 10)), false)
	editor.release(editor.cell_center(Vector2i(22, 11)))
	_check(map.walls.size() == walls + 6, "編輯器：拉一個 3×2 的地形")
	editor.press(editor.cell_center(Vector2i(20, 10)), true)
	editor.release(editor.cell_center(Vector2i(20, 11)))
	_check(map.walls.size() == walls + 4, "編輯器：右鍵擦掉 2 格")
	var count: int = map.things.size()
	editor.set_tool(6)                                            # 直的門
	editor.place(Vector2i(60, 36))
	var gate: Dictionary = map.things[map.things.size() - 1]
	_check(map.things.size() == count + 1 and gate["kind"] == "gate" and gate["vertical"] and gate["values"]["group"] == 3, "編輯器：放一扇直的門，自動用還沒用過的第 3 組")
	editor.set_tool(5)                                            # 壓力板
	editor.place(Vector2i(55, 39))
	var plate: Dictionary = map.things[map.things.size() - 1]
	_check(plate["kind"] == "plate" and plate["values"]["group"] == 3 and plate["cell"] == Vector2i(53, 39), "編輯器：接著放的壓力板也是第 3 組，點的那格在底下正中間")
	var panel: CoopThingPanel = editor.get("_thing_panel")
	_check(panel.visible and panel.index == map.things.size() - 1, "編輯器：放好的機關自動選起來，右邊看得到它的數值")
	editor.set_tool(7)                                            # 橫的門放在地形上：地形會打開
	editor.place(Vector2i(30, 41))
	_check(not map.walls.has(Vector2i(30, 41)), "編輯器：門放在地形上，底下的地形拿掉")
	_check(editor.call("delete_thing", map.things.size() - 1) and map.things.size() == count + 2 and not panel.visible, "編輯器：刪掉門，面板關起來")
	editor.undo()
	_check(map.things.size() == count + 3, "編輯器：上一步，門回來")
	editor.set_tool(3)                                            # 終點：只能有一個，點了就搬過去
	editor.place(Vector2i(200, 39))
	_check(map.things.filter(func(t: Dictionary) -> bool: return t["kind"] == "goal").size() == 1 and CoopMap.anchor_cell(map.goal()) == Vector2i(200, 39), "編輯器：終點只有一個，點哪裡就搬過去")
	_check(not editor.call("delete_thing", map.things.find(map.goal())), "編輯器：終點不能刪")
	editor.set_tool(2)                                            # 出生點
	_check(not editor.place(Vector2i(20, 38)), "編輯器：出生點最多 4 個")
	_check(editor.unplace(Vector2i(13, 38)) and map.spawns.size() == 3, "編輯器：右鍵拿掉出生點")
	_check(not editor.place(Vector2i(20, 42)), "編輯器：出生點不能放在地形裡")
	editor.set_tool(9)                                            # 金幣
	editor.place(Vector2i(80, 38))
	_check(map.things[-1]["kind"] == "coin" and panel.visible and panel.index == map.things.size() - 1, "編輯器：放金幣，右邊看得到數值")
	var coin_anchor: Vector2i = CoopMap.anchor_cell(map.things[-1])
	panel.call("_set_value", "radius", 24.0)
	_check(CoopMap.footprint(map.things[-1]) == Vector2i(3, 3) and CoopMap.anchor_cell(map.things[-1]) == coin_anchor, "編輯器：金幣改成大的，占 3×3 格，點的那格不動")
	panel.call("_set_value", "radius", 8.0)
	_check(CoopMap.footprint(map.things[-1]) == Vector2i(1, 1), "編輯器：金幣改成小的，占 1 格")
	editor.set_tool(10)                                           # 彈跳板
	editor.place(Vector2i(90, 39))
	var pad_index: int = map.things.size() - 1
	panel.call("_set_value", "direction", Vector2(1, 0))
	_check(CoopMap.footprint(map.things[pad_index]) == Vector2i(1, 5) and CoopMap.anchor_cell(map.things[pad_index]) == Vector2i(90, 39), "編輯器：彈跳板改往右，變直的，點的那格不動")
	panel.call("_set_value", "length", 9)
	_check(CoopMap.footprint(map.things[pad_index]) == Vector2i(1, 9) and CoopMap.anchor_cell(map.things[pad_index]) == Vector2i(90, 39), "編輯器：彈跳板改 9 格長，點的那格不動")
	editor.set_tool(11)                                           # 傳送門
	editor.place(Vector2i(70, 30))
	_check("傳送門" in map.problem(), "編輯器：只放一個傳送門會提醒")
	editor.place(Vector2i(110, 30))
	var portals: Array = map.things.filter(func(t: Dictionary) -> bool: return t["kind"] == "portal")
	_check(portals.size() == 2 and portals[0]["values"]["group"] == portals[1]["values"]["group"] and NetGadgets.problem(map.things) == "", "編輯器：放第二個傳送門，自動接起來")
	var rules: NetSettingsPage = editor.get("_rule_page")
	rules.set_value("Chain", "enabled", true)
	_check(map.settings["Chain"]["enabled"] == true, "編輯器：規則頁打開鏈子")
	editor.undo()
	_check(map.settings["Chain"]["enabled"] == false, "編輯器：規則也能上一步")
	rules.set_value("PlayerSpawner", "test_dummies", 1)    # 範例關卡沒有假人，這裡開一個
	var ui: NetUiPage = editor.get("_ui_page")
	editor.set_page(2)                                            # 介面
	await get_tree().process_frame
	_check(ui.items.has("HUD/Hint") and ui.map_fields.has("Ground") and not rules.sections.has("Ground"), "編輯器：提示、顏色在「介面」頁，不在「規則」頁")
	_check(ui._copies.has("ScoreBoard/畫面/排行") and rules.sections.has("ScoreBoard") and not rules.sections["ScoreBoard"].has("show_board"), "編輯器：排行榜在介面頁（顯示），幾分就贏在規則頁")
	ui.select("HUD/Hint")
	ui.set_setting("HUD/Hint", "message", "測試提示")
	_check(ui.selected == "HUD/Hint" and (ui._copies["HUD/Hint"] as Label).text == "測試提示", "介面頁：改提示的字，畫面跟著變")
	ui.set_prop("NetRound/NetRoundUI/結果", "panel_color", Color(0.5, 0.1, 0.1))
	ui.add_item("text")
	ui.set_prop("HUD/文字1", "text", "一起加油")
	editor.set_page(0)
	_check(editor.start_test(), "編輯器：試玩")
	var spawner: PlayerSpawner = null
	for i: int in 30:
		await get_tree().physics_frame
		var play: Node = editor.get("_play")
		spawner = play.get_node_or_null("PlayerSpawner") as PlayerSpawner if play != null else null
		if spawner != null and spawner.get_player(1) != null:
			break
	var players: int = 0
	if spawner != null:
		for child: Node in spawner.get_children():
			if child is NetPlayer:
				players += 1
	_check(players == 2, "編輯器：試玩有自己＋1 個假人（%d 個）" % players)
	var play_level: Node = editor.get("_play")
	_check(play_level != null and play_level.get_children().filter(func(n: Node) -> bool: return n is CoopGate).size() == 4, "編輯器：試玩用的是改過的地圖（4 道門）")
	_check(play_level != null and (play_level.get_node("HUD/Hint") as Label).text == "測試提示", "編輯器：介面頁改的提示字，試玩時看得到")
	var play_portal: Portal = play_level.get_node_or_null("Portal1") as Portal if play_level != null else null
	_check(play_portal != null and play_portal.destination() == play_level.get_node_or_null("Portal2") and play_level.get_node_or_null("Coin1") is Pickup and play_level.get_node_or_null("Bounce1") is BouncePad, "編輯器：試玩有金幣、彈跳板，傳送門接到另一個")
	_check(play_level != null and not (play_level.get_node("ScoreBoard/畫面/排行") as CanvasItem).visible, "編輯器：試玩時排行榜預設不顯示")
	var result_panel: PanelContainer = play_level.get_node_or_null("NetRound/NetRoundUI/結果") as PanelContainer if play_level != null else null
	_check(result_panel != null and (result_panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == Color(0.5, 0.1, 0.1) and (play_level.get_node("HUD/文字1") as Label).text == "一起加油", "編輯器：試玩看得到改過的結果框、加的文字")
	editor.stop_test()
	await get_tree().process_frame
	_check(not editor.is_testing(), "編輯器：停止試玩")
	_check(editor.call("_can_delete_map", NetConfig.current().first_map()) != "", "編輯器：開房時用的那張不能刪")
	editor.set_tool(13)                                           # 大箱子
	editor.place(Vector2i(85, 39))
	var grid: GridContainer = panel.get("_grid")
	var labels_text: Array[String] = []
	for child: Node in grid.get_children():
		if child is Label:
			labels_text.append((child as Label).text)
	_check(
		map.things[-1]["kind"] == "big_box" and panel.visible
		and labels_text.has("要幾個人才抬得動") and labels_text.has("箱子上的字"),
		"編輯器：放一個大箱子，右邊面板看得到「要幾個人才抬得動」和「箱子上的字」（%s）" % str(labels_text)
	)
	editor.new_map()
	(editor.get("_name_edit") as LineEdit).text = "_刪除測試"
	var saved: String = editor.save_map()
	var config: NetConfig = NetConfig.current()                   # 「開房時用這張」會改 net_config.tres：先記下來，測完改回去
	var config_text: String = FileAccess.get_file_as_string(NetConfig.PATH)
	var old_maps: Array[String] = config.maps.duplicate()
	var old_first: String = config.first_map()
	editor.call("use_for_hosting")
	_check(config.first_map() == saved and config.map_paths().has(old_first) and FileAccess.get_file_as_string(NetConfig.PATH).contains(saved), "編輯器：開房時用這張，排到第一張、原本的還在清單裡")
	_check(editor.call("_can_delete_map", saved) != "", "編輯器：開房時用的那張不能刪")
	var restore: FileAccess = FileAccess.open(NetConfig.PATH, FileAccess.WRITE)
	restore.store_string(config_text)
	restore.close()
	config.maps = old_maps
	_check(not saved.is_empty() and editor.delete_map() and not FileAccess.file_exists(saved) and not editor.map_files().has(saved), "編輯器：刪除地圖（%s）" % saved.get_file())
	_remove(saved)
	editor.queue_free()
	await get_tree().process_frame


func _thing_named(map: CoopMap, text: String) -> Dictionary:
	for thing: Dictionary in map.things:
		if thing["name"] == text:
			return thing
	return {}


func _things_key(map: CoopMap) -> String:
	var parts: PackedStringArray = []
	for thing: Dictionary in map.things:
		parts.append(str([thing["name"], thing["kind"], thing["cell"], thing.get("vertical"), thing.get("length"), thing["values"]]))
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
		print("[一起過關編輯器測試] 全部 PASS（%d 項）" % _passes)
	else:
		print("[一起過關編輯器測試] %d 項 FAIL：%s" % [_fails.size(), "、".join(_fails)])
	get_tree().quit(0 if _fails.is_empty() else 1)
