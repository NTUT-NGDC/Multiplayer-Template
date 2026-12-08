class_name TagMap
extends Resource
## 鬼抓人關卡在編輯器裡的樣子：從關卡場景（levels/*.tscn）讀出來，改完寫回同一個場景。
## 只管場地（外牆、障礙物、顏色）、門、彈跳板和傳送門、出生點、規則的數值；其他節點（HUD、自己加的東西）不會動到，
## 所以同一個關卡可以在編輯器和 Godot 裡輪流改。

## 新關卡從這個場景開始
const TEMPLATE: String = "res://examples/tag/levels/tag.tscn"
const DOOR: String = "res://examples/tag/features/door/door.tscn"
## 一格幾像素
const CELL: int = 16
## 「規則」「介面」頁改的：節點 → 欄位（照這個順序；中文名字讀那個腳本 @export 上面的 ## 註解）
const SETTINGS: Dictionary[String, Array] = {
	"TagRules": ["mode", "it_count", "tag_cooldown", "tag_needs_dash",
		"bomb_count", "bomb_fuse", "pass_needs_dash", "pass_cooldown", "bomb_dash_cooldown", "bomb_break",
		"runner_speed", "it_speed", "bomb_speed", "ghost_speed"],
	"NetRound": ["countdown", "duration", "show_timer"],
	"Frost": ["radius", "lasts", "slow_factor", "cooldown"],
	"PlayerSpawner": ["test_dummies"],
	"HUD": ["hint_seconds"],
	"Arena": ["floor_color", "wall_color"],
}
## 上面那些裡面，放在「介面」頁的（其他的在「規則」頁）
const UI_SETTINGS: Dictionary[String, Array] = {
	"HUD": ["hint_seconds"],
	"NetRound": ["show_timer"],
	"Arena": ["floor_color", "wall_color"],
}
## 「介面」頁畫面上可以選、可以拖的介面（見 NetUiPage 的 items）
const UI_ITEMS: Dictionary = {
	"HUD/Hint": {"name": "提示（狀態變了才出現）", "hide": true, "fields": {"HUD": ["hint_seconds"]}},
	"HUD/Fuse": {"name": "炸彈倒數（炸彈模式）", "hide": true, "sample": "炸彈 5"},
	"NetRound/NetRoundUI/剩幾秒": {"name": "剩幾秒（畫面上方）", "fields": {"NetRound": ["show_timer"]}},
	"NetRound/NetRoundUI/倒數": {"name": "開始前的倒數「3、2、1」", "hide": true},
	"NetRound/NetRoundUI/結果": {"name": "結果（一局結束時）", "popup": true},
}
## 門自己的欄位（大小用「直／橫」「長度」改，不在這裡）
const DOOR_SKIP: Array[String] = ["size"]

var map_name: String = "新地圖"
## 場地大小（格數，含外牆一圈）
var size: Vector2i = Vector2i(80, 45)
## 障礙物的格子（外牆不算，外牆一定有）
var walls: Dictionary[Vector2i, bool] = {}
## 門：{"name", "cell"（左上角那一格）, "vertical", "length"（幾格長）, "values": {欄位: 值}}
var doors: Array[Dictionary] = []
## 彈跳板、傳送門（見 NetGadgets）：{"kind", "name", "cell"（左上角那一格）, "values": {欄位: 值}}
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
	return {"size": size, "walls": walls.duplicate(), "doors": doors.duplicate(true), "things": things.duplicate(true), "spawns": spawns.duplicate(), "settings": settings.duplicate(true), "ui": ui.duplicate(true)}


func restore(state: Dictionary) -> void:
	size = state["size"]
	walls.assign(state["walls"])
	doors.assign((state["doors"] as Array).duplicate(true))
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
	doors = doors.filter(func(door: Dictionary) -> bool: return door_cells(door).all(is_inside))
	things = things.filter(func(thing: Dictionary) -> bool: return thing_cells(thing).all(is_inside))
	spawns = spawns.filter(func(at: Vector2) -> bool: return is_inside(cell_of(at)))
	emit_changed()


static func cell_of(at: Vector2) -> Vector2i:
	return Vector2i((at / CELL).floor())


static func center_of(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL


## 外牆裡面（可以放東西的地方）
func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 1 and cell.y >= 1 and cell.x < size.x - 1 and cell.y < size.y - 1


func is_wall(cell: Vector2i) -> bool:
	return walls.has(cell) or not is_inside(cell)


## 少了什麼不能玩
func problem() -> String:
	if spawns.size() < 2:
		return "至少要放 2 個出生點"
	for i: int in spawns.size():
		if is_wall(cell_of(spawns[i])) or door_at(cell_of(spawns[i])) >= 0:
			return "出生點 %d 在牆或門上" % (i + 1)
	return NetGadgets.problem(things)


# ---- 牆 ----

func set_wall(cell: Vector2i, on: bool) -> void:
	if not is_inside(cell):
		return
	if on and door_at(cell) < 0:
		walls[cell] = true
	elif not on:
		walls.erase(cell)


## 把格子併成長方形（關卡的障礙物）：一列一列找連續的，再往下併一樣寬的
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


# ---- 門 ----

## 一扇新的門（cell＝正中間那一格）
func add_door(cell: Vector2i, vertical: bool, length: int = 5) -> int:
	var door: Dictionary = {"name": _free_name("Door"), "cell": Vector2i.ZERO, "vertical": vertical, "length": length, "values": door_defaults()}
	move_door(door, cell)
	doors.append(door)
	open_doorway(door)
	return doors.size() - 1


## 把門移到 cell（正中間那一格）
func move_door(door: Dictionary, cell: Vector2i) -> void:
	var half: int = int(door["length"]) / 2
	door["cell"] = cell - (Vector2i(0, half) if door["vertical"] else Vector2i(half, 0))


## 門占的格子
static func door_cells(door: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var step: Vector2i = Vector2i.DOWN if door["vertical"] else Vector2i.RIGHT
	for i: int in int(door["length"]):
		result.append(door["cell"] + step * i)
	return result


## 門的中心和大小（像素）
static func door_rect(door: Dictionary) -> Rect2:
	var cells: Vector2 = Vector2(1, door["length"]) if door["vertical"] else Vector2(door["length"], 1)
	return Rect2(Vector2(door["cell"] * CELL), cells * CELL)


## 門底下的牆拿掉
func open_doorway(door: Dictionary) -> void:
	for cell: Vector2i in door_cells(door):
		walls.erase(cell)


## 這一格是第幾扇門（沒有＝-1）
func door_at(cell: Vector2i) -> int:
	for i: int in doors.size():
		if door_cells(doors[i]).has(cell):
			return i
	return -1


# ---- 彈跳板、傳送門 ----

## 放一個新的（cell＝正中間那一格）
func add_thing(kind: String, cell: Vector2i) -> int:
	var thing: Dictionary = {"kind": kind, "name": _free_name(NetGadgets.NODE_NAMES[kind]), "cell": Vector2i.ZERO, "values": NetGadgets.defaults(kind)}
	if kind == "portal":
		thing["values"]["group"] = NetGadgets.free_portal_group(things)
	move_thing(thing, cell)
	things.append(thing)
	return things.size() - 1


## 正中間那一格
static func anchor_cell(thing: Dictionary) -> Vector2i:
	var cells: Vector2i = NetGadgets.footprint(thing["kind"], thing["values"])
	@warning_ignore("integer_division")
	return thing["cell"] + Vector2i(cells.x / 2, cells.y / 2)


func move_thing(thing: Dictionary, cell: Vector2i) -> void:
	var cells: Vector2i = NetGadgets.footprint(thing["kind"], thing["values"])
	@warning_ignore("integer_division")
	thing["cell"] = cell - Vector2i(cells.x / 2, cells.y / 2)


static func thing_cells(thing: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var cells: Vector2i = NetGadgets.footprint(thing["kind"], thing["values"])
	for x: int in cells.x:
		for y: int in cells.y:
			result.append(thing["cell"] + Vector2i(x, y))
	return result


static func thing_rect(thing: Dictionary) -> Rect2:
	return Rect2(Vector2(thing["cell"] * CELL), Vector2(NetGadgets.footprint(thing["kind"], thing["values"]) * CELL))


## 這一格是第幾個（疊在一起時選最後放的；沒有＝-1）
func thing_at(cell: Vector2i) -> int:
	for i: int in range(things.size() - 1, -1, -1):
		if thing_cells(things[i]).has(cell):
			return i
	return -1


func _free_name(base: String) -> String:
	var used: Array = doors.map(func(door: Dictionary) -> String: return door["name"]) + things.map(func(thing: Dictionary) -> String: return thing["name"])
	var number: int = 1
	while used.has("%s%d" % [base, number]):
		number += 1
	return "%s%d" % [base, number]


# ---- 欄位的預設值 ----

static var _defaults: Dictionary = {}
static var _door_defaults: Dictionary = {}


## 新地圖的規則＝範例關卡現在的規則
static func defaults() -> Dictionary:
	if _defaults.is_empty():
		var root: Node = (load(TEMPLATE) as PackedScene).instantiate()
		_defaults = _settings_of(root)
		root.free()
	return _defaults.duplicate(true)


static func door_defaults() -> Dictionary:
	if _door_defaults.is_empty():
		var door: Node = (load(DOOR) as PackedScene).instantiate()
		_door_defaults = door_values_of(door)
		door.free()
	return _door_defaults.duplicate(true)


## 門的欄位（給面板用）
static func door_fields() -> Array[Dictionary]:
	var door: Node = (load(DOOR) as PackedScene).instantiate()
	var fields: Array[Dictionary] = LevelEditorForm.fields_of(door, [], DOOR_SKIP)
	door.free()
	return fields


static func door_values_of(door: Node) -> Dictionary:
	var values: Dictionary = {}
	for field: Dictionary in LevelEditorForm.fields_of(door, [], DOOR_SKIP):
		values[field["name"]] = door.get(field["name"])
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


# ---- 讀、寫關卡場景 ----

static func read(path: String) -> TagMap:
	if not ResourceLoader.exists(path):
		return null
	var root: Node = (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate()
	var map: TagMap = null
	if root.get_node_or_null("Arena") is TagArena and root.get_node_or_null("PlayerSpawner") is PlayerSpawner:
		map = TagMap.new()
		map.map_name = path.get_file().get_basename()
		map._read(root)
	root.free()
	return map


func _read(root: Node) -> void:
	var arena: TagArena = root.get_node("Arena")
	size = Vector2i((arena.size / CELL).round())
	for rect: Rect2 in arena.obstacles:
		for x: int in range(floori(rect.position.x / CELL), ceili(rect.end.x / CELL)):
			for y: int in range(floori(rect.position.y / CELL), ceili(rect.end.y / CELL)):
				if rect.has_point(center_of(Vector2i(x, y)) - arena.position):
					set_wall(Vector2i(x, y), true)
	for child: Node in root.get_children():
		if child.scene_file_path != DOOR:
			continue
		var node: TagDoor = child as TagDoor
		var vertical: bool = node.size.y > node.size.x
		var length: int = maxi(roundi(maxf(node.size.x, node.size.y) / CELL), 1)
		var top_left: Vector2 = node.position - node.size / 2.0
		doors.append({"name": String(node.name), "cell": Vector2i((top_left / CELL).round()), "vertical": vertical, "length": length, "values": door_values_of(node)})
	for child: Node in root.get_children():
		var kind: String = NetGadgets.kind_of(child)
		if kind == "":
			continue
		var thing: Dictionary = {"kind": kind, "name": String(child.name), "cell": Vector2i.ZERO, "values": NetGadgets.values_of(kind, child)}
		var cells: Vector2i = NetGadgets.footprint(kind, thing["values"])
		thing["cell"] = Vector2i((((child as Node2D).position - Vector2(cells * CELL) / 2.0) / CELL).round())
		things.append(thing)
	var spawner: PlayerSpawner = root.get_node("PlayerSpawner")
	for child: Node in spawner.get_children():
		if child is Marker2D:
			spawns.append(spawner.position + (child as Marker2D).position)
	settings = _settings_of(root)


## 做出關卡（不放進場景樹）。base＝從哪個場景改（其他節點照它的）
func build(base: String, state: PackedScene.GenEditState = PackedScene.GEN_EDIT_STATE_DISABLED) -> Node:
	var root: Node = (load(base) as PackedScene).instantiate(state)
	var arena: TagArena = root.get_node("Arena")
	arena.position = Vector2.ZERO
	arena.size = Vector2(size * CELL)
	arena.wall_thickness = CELL
	arena.obstacles = wall_rects()
	var wanted: Dictionary = {}
	for door: Dictionary in doors:
		wanted[door["name"]] = door
	for child: Node in root.get_children():
		if child.scene_file_path == DOOR and not wanted.has(String(child.name)):
			root.remove_child(child)
			child.free()
	for door: Dictionary in doors:
		var node: TagDoor = root.get_node_or_null(String(door["name"])) as TagDoor
		if node == null:
			node = (load(DOOR) as PackedScene).instantiate(_part(state))
			root.add_child(node)
			node.name = door["name"]
			node.owner = root
			root.move_child(node, arena.get_index() + 1)
		var rect: Rect2 = door_rect(door)
		node.position = rect.get_center()
		node.size = rect.size
		for field: String in door["values"]:
			node.set(field, door["values"][field])
	_build_things(root, arena, state)
	_write_spawns(root)
	for path: String in settings:
		var node: Node = root.get_node_or_null(path)
		if node != null:
			for field: String in settings[path]:
				node.set(field, settings[path][field])
	NetUiLayout.apply(root, ui)
	var camera: Camera2D = root.get_node_or_null("Camera2D") as Camera2D
	if camera != null:
		camera.position = Vector2(size * CELL) / 2.0                 # 場地比畫面小：放在正中間
	return root


func _build_things(root: Node, arena: Node, state: PackedScene.GenEditState) -> void:
	var wanted: Dictionary = {}
	for thing: Dictionary in things:
		wanted[thing["name"]] = thing
	for child: Node in root.get_children():
		if NetGadgets.kind_of(child) != "" and not wanted.has(String(child.name)):
			root.remove_child(child)
			child.free()
	var after: int = arena.get_index()                            # 新的照順序放在場地後面（存了再讀順序一樣）
	for thing: Dictionary in things:
		var node: Node2D = root.get_node_or_null(String(thing["name"])) as Node2D
		if node != null and NetGadgets.kind_of(node) != thing["kind"]:
			root.remove_child(node)
			node.free()
			node = null
		if node == null:
			node = (load(NetGadgets.SCENES[thing["kind"]]) as PackedScene).instantiate(_part(state)) as Node2D
			root.add_child(node)
			node.name = thing["name"]
			node.owner = root
			root.move_child(node, after + 1)
		after = node.get_index()
		var rect: Rect2 = thing_rect(thing)
		node.position = rect.get_center()
		NetGadgets.apply(node, thing["kind"], thing["values"], rect)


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
