class_name CoopMap
extends Resource
## 一起過關的關卡在編輯器裡的樣子：從關卡場景（levels/*.tscn）讀出來，改完寫回同一個場景。
## 只管地形、機關（門、壓力板、重生旗、巡邏怪、終點，還有金幣、彈跳板、傳送門）、出生點、規則的數值；
## 其他節點（HUD、自己加的東西）不會動到，所以同一個關卡可以在編輯器和 Godot 裡輪流改。

## 新關卡從這個場景開始
const TEMPLATE: String = "res://examples/coop/levels/coop.tscn"
## 一格幾像素
const CELL: int = 16
## 機關：種類 → 場景
const SCENES: Dictionary[String, String] = {
	"gate": "res://examples/coop/features/gate/gate.tscn",
	"plate": "res://examples/coop/features/plate/plate.tscn",
	"checkpoint": "res://addons/ngdc_net/respawn/checkpoint.tscn",
	"enemy": "res://addons/ngdc_net/patrol/patrol_enemy.tscn",
	"goal": "res://examples/coop/features/goal/goal.tscn",
	"coin": "res://addons/ngdc_net/pickup/pickup.tscn",
	"bounce": "res://addons/ngdc_net/bounce/bounce_pad.tscn",
	"portal": "res://addons/ngdc_net/portal/portal.tscn",
	"box": "res://examples/coop/features/box/box.tscn",
	"big_box": "res://examples/coop/features/box/big_box.tscn",
}
## 種類 → 中文名字
const NAMES: Dictionary[String, String] = {"gate": "門", "plate": "壓力板", "checkpoint": "重生旗", "enemy": "巡邏怪", "goal": "終點", "coin": "金幣", "bounce": "彈跳板", "portal": "傳送門", "box": "箱子", "big_box": "大箱子"}
## 種類 → 節點名字的開頭
const NODE_NAMES: Dictionary[String, String] = {"gate": "Gate", "plate": "Plate", "checkpoint": "Checkpoint", "enemy": "Enemy", "goal": "Goal", "coin": "Coin", "bounce": "Bounce", "portal": "Portal", "box": "Box", "big_box": "BigBox"}
## 右邊面板改的欄位（種類 → 欄位；中文名字讀那個腳本 @export 上面的 ## 註解；金幣、彈跳板、傳送門在 NetGadgets）
const FIELDS: Dictionary[String, Array] = {
	"gate": ["group", "need_all", "stay_open"],
	"plate": ["group", "needed", "count_boxes"],
	"checkpoint": [],
	"enemy": ["speed", "start_direction", "turn_at_ledge"],
	"goal": ["needed"],
	"box": ["throw_speed"],
	"big_box": ["players_needed", "label"],
}
## 占幾格（門用「直／橫」「長度」，金幣、彈跳板、傳送門問 NetGadgets，不在這裡）
const FOOTPRINTS: Dictionary[String, Vector2i] = {"plate": Vector2i(4, 1), "checkpoint": Vector2i(2, 6), "enemy": Vector2i(2, 2), "goal": Vector2i(8, 6), "box": Vector2i(3, 3), "big_box": Vector2i(8, 4)}
## 「規則」「介面」頁改的：節點 → 欄位（照這個順序）
const SETTINGS: Dictionary[String, Array] = {
	"Chain": ["enabled", "length"],
	"Respawner": ["place", "delay"],
	"NetRound": ["countdown", "duration", "show_timer"],
	"CoopRules": ["win_message"],
	"PlayerSpawner": ["test_dummies"],
	"ScoreBoard": ["show_board", "win_score"],
	"HUD/Hint": ["message", "hint_seconds"],
	"Ground": ["sky_color", "ground_color"],
}
## 上面那些裡面，放在「介面」頁的（其他的在「規則」頁）
const UI_SETTINGS: Dictionary[String, Array] = {
	"HUD/Hint": ["message", "hint_seconds"],
	"NetRound": ["show_timer"],
	"ScoreBoard": ["show_board"],
	"Ground": ["sky_color", "ground_color"],
}
## 「介面」頁畫面上可以選、可以拖的介面（見 NetUiPage 的 items）
const UI_ITEMS: Dictionary = {
	"HUD/Hint": {"name": "提示（一局開始時出現）", "hide": true, "fields": {"HUD/Hint": ["message", "hint_seconds"]}},
	"NetRound/NetRoundUI/剩幾秒": {"name": "剩幾秒（畫面上方）", "fields": {"NetRound": ["show_timer"]}},
	"NetRound/NetRoundUI/倒數": {"name": "開始前的倒數「3、2、1」", "hide": true},
	"NetRound/NetRoundUI/結果": {"name": "結果（一局結束時）", "popup": true},
	"ScoreBoard/畫面/排行": {"name": "分數排行榜（撿金幣加分）", "fields": {"ScoreBoard": ["show_board"]}},
}
## 計分板（預設藏起來；關卡裡沒有的話做關卡時加一個）
const SCOREBOARD: String = "res://addons/ngdc_net/score/scoreboard.tscn"

var map_name: String = "新地圖"
## 關卡大小（格數，含左右牆）
var size: Vector2i = Vector2i(240, 45)
## 地形的格子（左右牆不算，一定有）
var walls: Dictionary[Vector2i, bool] = {}
## 機關：{"kind", "name", "cell"（左上角那一格）, "values": {欄位: 值}}；門多 "vertical"、"length"
var things: Array[Dictionary] = []
## 出生點（關卡裡的像素位置），照順序用
var spawns: Array[Vector2] = []
## 規則：{節點: {欄位: 值}}
var settings: Dictionary = {}
## 「介面」頁改的位置、字、顏色（見 NetUiLayout）
var ui: Dictionary = {}


# ---- 編輯器要用的 ----

func ensure() -> void:
	if settings.is_empty():
		settings = defaults()


func snapshot() -> Dictionary:
	return {"size": size, "walls": walls.duplicate(), "things": things.duplicate(true), "spawns": spawns.duplicate(), "settings": settings.duplicate(true), "ui": ui.duplicate(true)}


func restore(state: Dictionary) -> void:
	size = state["size"]
	walls.assign(state["walls"])
	things.assign((state["things"] as Array).duplicate(true))
	spawns.assign(state["spawns"])
	settings = (state["settings"] as Dictionary).duplicate(true)
	ui = (state["ui"] as Dictionary).duplicate(true)
	emit_changed()


func resize(to: Vector2i) -> void:
	size = to
	for cell: Vector2i in walls.keys():
		if not is_inside(cell):
			walls.erase(cell)
	things = things.filter(func(thing: Dictionary) -> bool: return thing["kind"] == "goal" or thing_cells(thing).all(is_inside))
	for thing: Dictionary in things:
		if thing["kind"] == "goal" and not thing_cells(thing).all(is_inside):
			move_thing(thing, Vector2i(size.x - 6, size.y - 6))   # 終點一定要有：搬回來
	spawns = spawns.filter(func(at: Vector2) -> bool: return is_inside(cell_of(at)))
	emit_changed()


static func cell_of(at: Vector2) -> Vector2i:
	return Vector2i((at / CELL).floor())


static func center_of(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL


## 左右牆中間（可以放東西的地方；上下沒有牆）
func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 1 and cell.y >= 0 and cell.x < size.x - 1 and cell.y < size.y


func is_wall(cell: Vector2i) -> bool:
	return walls.has(cell) or cell.x < 1 or cell.x >= size.x - 1


## 少了什麼不能玩
func problem() -> String:
	if spawns.size() < 2:
		return "至少要放 2 個出生點"
	for i: int in spawns.size():
		if is_wall(cell_of(spawns[i])) or _is_gate(thing_at(cell_of(spawns[i]))):
			return "出生點 %d 在地形或門上" % (i + 1)
	if goal() == {}:
		return "要有終點"
	return NetGadgets.problem(things)


# ---- 地形 ----

func set_wall(cell: Vector2i, on: bool) -> void:
	if not is_inside(cell):
		return
	if on and not _is_gate(thing_at(cell)):
		walls[cell] = true
	elif not on:
		walls.erase(cell)


## 把格子併成長方形（關卡的地形）：一列一列找連續的，再往下併一樣寬的
func wall_rects() -> Array[Rect2]:
	var left: Dictionary[Vector2i, bool] = walls.duplicate()
	var cells: Array[Vector2i] = left.keys()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	var result: Array[Rect2] = []
	for start: Vector2i in cells:
		if not left.has(start):
			continue
		var width: int = 1
		while left.has(start + Vector2i(width, 0)):
			width += 1
		var height: int = 1
		while range(width).all(func(x: int) -> bool: return left.has(start + Vector2i(x, height))):
			height += 1
		for x: int in width:
			for y: int in height:
				left.erase(start + Vector2i(x, y))
		result.append(Rect2(Vector2(start * CELL), Vector2(width, height) * CELL))
	return result


# ---- 機關 ----

## 放一個新的機關。cell＝點的那一格：門在正中間，其他的在底下正中間（點地面上面那一格＝站在地上）
func add_thing(kind: String, cell: Vector2i, vertical: bool = true, length: int = 6) -> int:
	var thing: Dictionary = {"kind": kind, "name": _free_name(NODE_NAMES[kind]), "cell": Vector2i.ZERO, "values": thing_defaults(kind)}
	if kind == "gate":
		thing["vertical"] = vertical
		thing["length"] = length
	if kind == "goal":
		thing["name"] = "Goal"
	move_thing(thing, cell)
	things.append(thing)
	if kind == "gate":
		open_doorway(thing)
	return things.size() - 1


## 機關占幾格
static func footprint(thing: Dictionary) -> Vector2i:
	if thing["kind"] == "gate":
		return Vector2i(1, thing["length"]) if thing["vertical"] else Vector2i(thing["length"], 1)
	if NetGadgets.has(thing["kind"]):
		return NetGadgets.footprint(thing["kind"], thing["values"])
	return FOOTPRINTS[thing["kind"]]


## 點的那一格在機關的哪裡（門：正中間；其他：底下正中間）
static func anchor(thing: Dictionary) -> Vector2i:
	var cells: Vector2i = footprint(thing)
	@warning_ignore("integer_division")
	return Vector2i(cells.x / 2, cells.y / 2) if thing["kind"] == "gate" else Vector2i(cells.x / 2, cells.y - 1)


func move_thing(thing: Dictionary, cell: Vector2i) -> void:
	thing["cell"] = cell - anchor(thing)


## 機關的錨點格（拖的時候比對用）
static func anchor_cell(thing: Dictionary) -> Vector2i:
	return thing["cell"] + anchor(thing)


static func thing_cells(thing: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var cells: Vector2i = footprint(thing)
	for x: int in cells.x:
		for y: int in cells.y:
			result.append(thing["cell"] + Vector2i(x, y))
	return result


static func thing_rect(thing: Dictionary) -> Rect2:
	return Rect2(Vector2(thing["cell"] * CELL), Vector2(footprint(thing) * CELL))


## 門底下的地形拿掉
func open_doorway(thing: Dictionary) -> void:
	if thing["kind"] == "gate":
		for cell: Vector2i in thing_cells(thing):
			walls.erase(cell)


## 這一格是第幾個機關（疊在一起時選最後放的；沒有＝-1）
func thing_at(cell: Vector2i) -> int:
	for i: int in range(things.size() - 1, -1, -1):
		if thing_cells(things[i]).has(cell):
			return i
	return -1


## 終點（沒有＝空的）
func goal() -> Dictionary:
	for thing: Dictionary in things:
		if thing["kind"] == "goal":
			return thing
	return {}


## 還沒用過的組（新的門用）
func free_group() -> int:
	var used: Array = things.filter(func(thing: Dictionary) -> bool: return thing["kind"] == "gate").map(func(thing: Dictionary) -> int: return thing["values"]["group"])
	for number: int in range(1, 9):
		if not used.has(number):
			return number
	return 1


func _is_gate(index: int) -> bool:
	return index >= 0 and things[index]["kind"] == "gate"


func _free_name(base: String) -> String:
	var used: Array = things.map(func(thing: Dictionary) -> String: return thing["name"])
	var number: int = 1
	while used.has("%s%d" % [base, number]):
		number += 1
	return "%s%d" % [base, number]


# ---- 欄位的預設值 ----

static var _defaults: Dictionary = {}
static var _thing_defaults: Dictionary = {}


## 新地圖的規則＝範例關卡現在的規則
static func defaults() -> Dictionary:
	if _defaults.is_empty():
		var root: Node = (load(TEMPLATE) as PackedScene).instantiate()
		_defaults = _settings_of(root)
		root.free()
	return _defaults.duplicate(true)


static func thing_defaults(kind: String) -> Dictionary:
	if NetGadgets.has(kind):
		return NetGadgets.defaults(kind)
	if not _thing_defaults.has(kind):
		var node: Node = (load(SCENES[kind]) as PackedScene).instantiate()
		_thing_defaults[kind] = values_of(kind, node)
		node.free()
	return (_thing_defaults[kind] as Dictionary).duplicate(true)


## 機關的欄位（給面板用）
static func thing_fields(kind: String) -> Array[Dictionary]:
	if NetGadgets.has(kind):
		return NetGadgets.fields(kind)
	if FIELDS[kind].is_empty():
		return []
	var node: Node = (load(SCENES[kind]) as PackedScene).instantiate()
	var fields: Array[Dictionary] = LevelEditorForm.fields_of(node, FIELDS[kind])
	node.free()
	return fields


static func values_of(kind: String, node: Node) -> Dictionary:
	if NetGadgets.has(kind):
		return NetGadgets.values_of(kind, node)
	var values: Dictionary = {}
	for field: String in FIELDS[kind]:
		values[field] = node.get(field)
	return values


static func _settings_of(root: Node) -> Dictionary:
	var result: Dictionary = {}
	for path: String in SETTINGS:
		var node: Node = root.get_node_or_null(path)
		if node == null:
			continue
		result[path] = {}
		for field: String in SETTINGS[path]:
			result[path][field] = node.get(field)
	return result


static func _kind_of(node: Node) -> String:
	for kind: String in SCENES:
		if node.scene_file_path == SCENES[kind]:
			return kind
	return ""


# ---- 讀、寫關卡場景 ----

static func read(path: String) -> CoopMap:
	if not ResourceLoader.exists(path):
		return null
	var root: Node = (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	var map: CoopMap = null
	if root.get_node_or_null("Ground") is CoopGround and root.get_node_or_null("PlayerSpawner") is PlayerSpawner:
		map = CoopMap.new()
		map.map_name = path.get_file().get_basename()
		map._read(root)
	root.free()
	return map


func _read(root: Node) -> void:
	var ground: CoopGround = root.get_node("Ground")
	size = Vector2i((ground.size / CELL).round())
	for rect: Rect2 in ground.blocks:
		for x: int in range(floori(rect.position.x / CELL), ceili(rect.end.x / CELL)):
			for y: int in range(floori(rect.position.y / CELL), ceili(rect.end.y / CELL)):
				if rect.has_point(center_of(Vector2i(x, y)) - ground.position):
					set_wall(Vector2i(x, y), true)
	for child: Node in root.get_children():
		var kind: String = _kind_of(child)
		if kind == "":
			continue
		var node: Node2D = child as Node2D
		var thing: Dictionary = {"kind": kind, "name": String(node.name), "cell": Vector2i.ZERO, "values": values_of(kind, node)}
		if kind == "gate":
			var gate_size: Vector2 = (node as CoopGate).size
			thing["vertical"] = gate_size.y > gate_size.x
			thing["length"] = maxi(roundi(maxf(gate_size.x, gate_size.y) / CELL), 1)
		thing["cell"] = Vector2i(((node.position - Vector2(footprint(thing) * CELL) / 2.0) / CELL).round())
		things.append(thing)
	var spawner: PlayerSpawner = root.get_node("PlayerSpawner")
	for child: Node in spawner.get_children():
		if child is Marker2D:
			spawns.append(spawner.position + (child as Marker2D).position)
	settings = defaults()                                         # 舊的關卡沒有的節點（計分板）用預設的
	settings.merge(_settings_of(root), true)


## 做出關卡（不放進場景樹）。base＝從哪個場景改（其他節點照它的）
func build(base: String, state: PackedScene.GenEditState = PackedScene.GEN_EDIT_STATE_DISABLED) -> Node:
	var root: Node = (load(base) as PackedScene).instantiate(state)
	var ground: CoopGround = root.get_node("Ground")
	ground.position = Vector2.ZERO
	ground.size = Vector2(size * CELL)
	ground.wall_thickness = CELL
	ground.blocks = wall_rects()
	var wanted: Dictionary = {}
	for thing: Dictionary in things:
		wanted[thing["name"]] = thing
	for child: Node in root.get_children():
		if _kind_of(child) != "" and not wanted.has(String(child.name)):
			root.remove_child(child)
			child.free()
	for thing: Dictionary in things:
		var node: Node2D = root.get_node_or_null(String(thing["name"])) as Node2D
		if node != null and _kind_of(node) != thing["kind"]:
			root.remove_child(node)
			node.free()
			node = null
		if node == null:
			node = (load(SCENES[thing["kind"]]) as PackedScene).instantiate(_part(state)) as Node2D
			root.add_child(node)
			node.name = thing["name"]
			node.owner = root
			root.move_child(node, ground.get_index() + 1)
		var rect: Rect2 = thing_rect(thing)
		node.position = rect.get_center()
		if thing["kind"] == "gate":
			node.set("size", rect.size)
		if NetGadgets.has(thing["kind"]):
			NetGadgets.apply(node, thing["kind"], thing["values"], rect)
		else:
			for field: String in thing["values"]:
				node.set(field, thing["values"][field])
	_write_spawns(root)
	if root.get_node_or_null("ScoreBoard") == null:
		var board: Node = (load(SCOREBOARD) as PackedScene).instantiate(_part(state))
		board.set("show_board", false)
		board.set("announce_on_time_up", false)
		root.add_child(board)
		board.owner = root
	for path: String in settings:
		var node: Node = root.get_node_or_null(path)
		if node != null:
			for field: String in settings[path]:
				node.set(field, settings[path][field])
	NetUiLayout.apply(root, ui)
	var respawner: Respawner = root.get_node_or_null("Respawner") as Respawner
	if respawner != null:
		respawner.fall_y = size.y * CELL + 100.0                  # 掉出關卡下面 100 像素就算掉下去
	return root


func _write_spawns(root: Node) -> void:
	var spawner: PlayerSpawner = root.get_node("PlayerSpawner")
	var markers: Array[Marker2D] = []
	for child: Node in spawner.get_children():
		if child is Marker2D:
			markers.append(child)
	for i: int in spawns.size():
		var marker: Marker2D = markers[i] if i < markers.size() else null
		if marker == null:
			marker = Marker2D.new()
			spawner.add_child(marker)
			marker.name = "Spawn%d" % (i + 1)
			marker.owner = root
		marker.position = spawns[i] - spawner.position
	for i: int in range(spawns.size(), markers.size()):
		if markers[i].owner == root:                               # 出生點場景本來就有的（Spawn1、2）拿不掉
			spawner.remove_child(markers[i])
			markers[i].free()


## 存成關卡場景
func write(path: String) -> Error:
	if not OS.has_feature("editor"):
		return ERR_UNAVAILABLE                                    # 匯出的遊戲不能存
	var root: Node = build(path if ResourceLoader.exists(path) else TEMPLATE, PackedScene.GEN_EDIT_STATE_MAIN)
	if not ResourceLoader.exists(path):
		root.name = path.get_file().get_basename().to_pascal_case().validate_node_name()
	var spawner: Node = root.get_node("PlayerSpawner")
	root.set_editable_instance(spawner, true)                     # 出生點改了位置要存得下來（Editable Children）
	var scene: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else PackedScene.new()
	var error: Error = scene.pack(root)
	root.free()
	return LevelMaker.save_scene(scene, path) if error == OK else error


## 試玩用（不存檔）
func packed(saved_path: String) -> PackedScene:
	var root: Node = build(saved_path if ResourceLoader.exists(saved_path) else TEMPLATE)
	var scene: PackedScene = PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


static func _part(state: PackedScene.GenEditState) -> PackedScene.GenEditState:
	return PackedScene.GEN_EDIT_STATE_INSTANCE if state != PackedScene.GEN_EDIT_STATE_DISABLED else state
