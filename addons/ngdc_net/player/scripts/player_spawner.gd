class_name PlayerSpawner
extends Node2D
## 玩家出生：這一局的每個人都會生一隻「玩家場景」。主機生，每台都會出現；有人離開就刪掉他的。
##
## 出生點：在底下放 Marker2D，照順序用；人比出生點多時，會在出生點附近排開。
## 沒連線（F6 測試、一個人玩）時只生自己一隻。

## 每個玩家生出來的場景（要用 NetPlayer，例如 addons/ngdc_net/player/top_down_player.tscn）
@export var player_scene: PackedScene
## 人比出生點多時，排開的間距（像素）
@export_range(16, 200, 1, "suffix:px") var spread: float = 56.0

var _spawner: MultiplayerSpawner


func _ready() -> void:
	_spawner = MultiplayerSpawner.new()
	_spawner.name = "Spawner"
	add_child(_spawner)
	_spawner.spawn_path = NodePath("..")
	if player_scene == null:
		push_error("[PlayerSpawner] 還沒設定「玩家場景」")
		return
	_spawner.add_spawnable_scene(player_scene.resource_path)
	if not Net.is_host():
		return
	Net.instance().player_left.connect(_on_player_left)
	if Net.is_online():
		Net.instance().game_started.connect(func(_path: String) -> void: _spawn_all())
	else:
		_spawn_all.call_deferred()


## 找某個玩家的角色（沒有就回傳 null）
func get_player(id: int) -> NetPlayer:
	return get_node_or_null("Player%d" % id) as NetPlayer


func _spawn_all() -> void:
	var ids: Array[int] = Net.game_player_ids()
	for i: int in ids.size():
		if get_player(ids[i]) != null:
			continue
		var player: Node2D = player_scene.instantiate() as Node2D
		player.name = "Player%d" % ids[i]
		player.position = _spawn_point(i)
		add_child(player, true)


func _spawn_point(index: int) -> Vector2:
	var points: Array[Vector2] = []
	for child: Node in get_children():
		if child is Marker2D:
			points.append((child as Marker2D).position)
	if points.is_empty():
		points.append(Vector2.ZERO)
	var base: Vector2 = points[index % points.size()]
	@warning_ignore("integer_division")
	var lap: int = index / points.size()                          # 第幾輪：出生點不夠時往旁邊排
	if lap == 0:
		return base
	var ring: int = (lap - 1) / 6 + 1                             # 一圈排 6 個，排滿再往外一圈
	return base + Vector2.RIGHT.rotated((lap - 1) * TAU / 6.0) * spread * ring


func _on_player_left(id: int) -> void:
	var player: NetPlayer = get_player(id)
	if player != null:
		player.queue_free()
