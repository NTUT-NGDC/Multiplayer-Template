class_name TagRules
extends Node
## 鬼抓人的規則（只在主機判斷）：開始時抽鬼，鬼碰到人就抓到。
##   換人當鬼：被抓的人變成鬼，原本的鬼變回人；時間到時，當鬼時間最少的人贏
##   殭屍感染：被抓的人也變成鬼；全部變成鬼就是鬼贏，撐到時間到就是活下來的人贏
## 每台都會收到事件「抓到」（data：it＝鬼、target＝被抓的人），可以接音效、震動。

@export_group("規則")
## 換人當鬼，還是被抓的人也變成鬼
@export_enum("換人當鬼", "殭屍感染") var mode: int = 0
## 一開始幾個鬼。0＝自動（每 5 個人 1 個鬼）
@export_range(0, 16, 1) var it_count: int = 0
## 剛變成鬼的人幾秒內不能抓人（避免馬上抓回去）
@export_range(0.0, 5.0, 0.1, "suffix:秒") var tag_cooldown: float = 1.5

@export_group("速度")
## 人跑多快
@export_range(50, 800, 10, "suffix:px/s") var runner_speed: float = 240.0
## 鬼跑多快（比人快一點比較好抓）
@export_range(50, 800, 10, "suffix:px/s") var it_speed: float = 265.0

@export_group("接到哪裡")
## 玩家出生器（找玩家用）
@export var spawner: PlayerSpawner
## 這一局的規則（時間到、結束用）
@export var net_round: NetRound

const IT: String = "鬼"

## 每個玩家當鬼當了幾秒
var _it_time: Dictionary = {}
## 每個鬼還要等幾秒才能抓人
var _cooldown: Dictionary = {}


func _ready() -> void:
	if not Net.is_host():
		return
	net_round.round_started.connect(_pick_its)
	net_round.time_up.connect(_on_time_up)


func _players() -> Array[NetPlayer]:
	var result: Array[NetPlayer] = []
	for child: Node in spawner.get_children():
		if child is NetPlayer:
			result.append(child)
	return result


## 開始時隨機抽鬼
func _pick_its() -> void:
	var players: Array[NetPlayer] = _players()
	players.shuffle()
	var count: int = it_count if it_count > 0 else ceili(players.size() / 5.0)
	count = clampi(count, 1, maxi(players.size() - 1, 1))
	for i: int in players.size():
		_set_role(players[i], IT if i < count else "")
		_it_time[players[i].peer_id] = 0.0


func _physics_process(delta: float) -> void:
	if not Net.is_host() or net_round.phase != NetRound.Phase.PLAYING:
		return
	var players: Array[NetPlayer] = _players()
	for player: NetPlayer in players:
		if player.role == IT:
			_it_time[player.peer_id] = float(_it_time.get(player.peer_id, 0.0)) + delta
			_cooldown[player.peer_id] = float(_cooldown.get(player.peer_id, 0.0)) - delta
	for it: NetPlayer in players:
		if it.role != IT or float(_cooldown.get(it.peer_id, 0.0)) > 0.0:
			continue
		for target: NetPlayer in players:
			if target.role != IT and it.global_position.distance_to(target.global_position) <= it.radius + target.radius + 4.0:
				_tag(it, target)
				break


## 鬼 it 抓到 target
func _tag(it: NetPlayer, target: NetPlayer) -> void:
	_set_role(target, IT)
	_cooldown[target.peer_id] = tag_cooldown
	if mode == 0:
		_set_role(it, "")
	Net.send("抓到", {"it": it.peer_id, "target": target.peer_id})
	if mode == 1 and _runners().is_empty():
		net_round.end_round("全部變成鬼了！鬼贏了")


func _runners() -> Array[NetPlayer]:
	var result: Array[NetPlayer] = []
	for player: NetPlayer in _players():
		if player.role != IT:
			result.append(player)
	return result


func _set_role(player: NetPlayer, role: String) -> void:
	player.role = role
	var mover: TopDownMover = player.get_node_or_null("Mover") as TopDownMover
	if mover != null:
		mover.speed = it_speed if role == IT else runner_speed


## 時間到：決定誰贏
func _on_time_up() -> void:
	if mode == 1:
		var names: PackedStringArray = []
		for player: NetPlayer in _runners():
			names.append(Net.player_name(player.peer_id))
		net_round.end_round("時間到！活下來的人贏了：\n" + "、".join(names))
		return
	var ids: Array = _it_time.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return float(_it_time[a]) < float(_it_time[b]))
	var lines: PackedStringArray = ["時間到！當鬼最少的人贏了"]
	for i: int in mini(ids.size(), 3):
		lines.append("%d. %s　當鬼 %.1f 秒" % [i + 1, Net.player_name(ids[i]), float(_it_time[ids[i]])])
	net_round.end_round("\n".join(lines))
