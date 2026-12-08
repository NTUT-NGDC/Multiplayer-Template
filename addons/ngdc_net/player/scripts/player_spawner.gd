class_name PlayerSpawner
extends Node2D
## 玩家出生：這一局的每個人都會生一隻「玩家場景」。主機生，每台都會出現；有人離開就刪掉他的。
##
## 出生點：在底下放 Marker2D，照順序用；人比出生點多時，會在出生點附近排開。
## 沒連線（F6 測試、一個人玩）時只生自己一隻；按 Enter 或右 Ctrl，第二個人（2P）就加入。
## 一個人測試想要更多人：「單機測試假人」填幾個，F6 時就多幾個不會動的假人（連線時不會出現）。
##
## 也會放一個「LocalView」點（group「local_view」），跟著這台電腦的玩家，有 2P 時在兩個人中間。
## 起手包的跟隨鏡頭（FollowCamera）把「跟隨群組」填 local_view 就好。

## 每個玩家生出來的場景（要用 NetPlayer，例如 addons/ngdc_net/player/top_down_player.tscn）
@export var player_scene: PackedScene
## 人比出生點多時，排開的間距（像素）
@export_range(16, 200, 1, "suffix:px") var spread: float = 56.0
## 單機（F6）測試用的假人：不會動，但會被推、會被抓、會拿炸彈。連線玩的時候不會出現
@export_range(0, 15, 1) var test_dummies: int = 0

var _spawner: MultiplayerSpawner
var _view: Node2D


func _ready() -> void:
	get_tree().physics_interpolation = true                       # 物理一秒算 60 次，螢幕更新比較快（144Hz）時在中間補動畫，角色才不會一頓一頓
	_spawner = MultiplayerSpawner.new()
	_spawner.name = "Spawner"
	add_child(_spawner)
	_spawner.spawn_path = NodePath("..")
	_view = Node2D.new()
	_view.name = "LocalView"
	_view.top_level = true
	_view.add_to_group("local_view")
	add_child(_view)
	_view.global_position = global_position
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
		Net.instance().player_joined.connect(func(_id: int) -> void: _spawn_all())   # 單機加 2P
		_spawn_all.call_deferred()


func _exit_tree() -> void:
	get_tree().physics_interpolation = false                      # 回大廳、關卡編輯器（鏡頭在 _process 動）不用


func _physics_process(_delta: float) -> void:
	var locals: Array[Node] = get_tree().get_nodes_in_group("local_player")
	if locals.is_empty():
		return
	var center: Vector2 = Vector2.ZERO
	for node: Node in locals:
		center += (node as Node2D).global_position
	_view.global_position = center / locals.size()


## 單機（F6）：按 2P 的 Enter 或右 Ctrl，第二個人就加入（方向鍵不算：一個人玩時方向鍵也能動）
func _unhandled_input(event: InputEvent) -> void:
	if Net.is_online() or Net.has_guest() or not event.is_pressed() or event.is_echo():
		return
	if event.is_action(&"p2_interact") or event.is_action(&"p2_action"):
		Net.add_guest()


## 找某個玩家的角色（沒有就回傳 null）
func get_player(id: int) -> NetPlayer:
	return get_node_or_null("Player%d" % id) as NetPlayer


func _spawn_all() -> void:
	var ids: Array[int] = Net.game_player_ids()
	for i: int in ids.size():
		_spawn(ids[i], i)
	if not Net.is_online():
		for i: int in test_dummies:
			_spawn(Net.DUMMY_ID + i, 2 + i)                       # 前兩個出生點留給 1P、2P


func _spawn(id: int, index: int) -> void:
	if get_player(id) != null:
		return
	var player: Node2D = player_scene.instantiate() as Node2D
	player.name = "Player%d" % id
	player.position = _spawn_point(index)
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
