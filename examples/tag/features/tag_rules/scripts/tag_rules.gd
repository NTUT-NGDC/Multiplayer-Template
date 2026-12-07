class_name TagRules
extends Node
## 鬼抓人的規則（只在主機判斷）。三種規則，在檢查器「規則」切換：
##   換人當鬼：鬼衝刺撞到人，被抓的人變成鬼、原本的鬼變回人；時間到時，當鬼時間最少的人贏
##   殭屍感染：被抓的人也變成鬼；全部變成鬼就是鬼贏，撐到時間到就是活下來的人贏
##   炸彈：拿炸彈的人衝刺撞到別人就傳過去；倒數完爆炸，拿著的人出局（變幽靈），剩 1 人贏
## 每台都會收到事件：
##   「抓到」（it＝鬼或拿炸彈的人、target＝被抓／被傳到的人、bomb＝是不是炸彈）
##   「爆炸」（target＝出局的人）

@export_group("規則")
## 換人當鬼、被抓的人也變成鬼、還是傳炸彈
@export_enum("換人當鬼", "殭屍感染", "炸彈") var mode: int = 0
## 一開始幾個鬼。0＝自動（每 5 個人 1 個鬼）
@export_range(0, 16, 1) var it_count: int = 0
## 剛變成鬼的人幾秒內不能抓人（避免馬上抓回去）
@export_range(0.0, 5.0, 0.1, "suffix:秒") var tag_cooldown: float = 1.5
## 鬼要衝刺撞到人才算抓到（不勾＝碰到就算）
@export var tag_needs_dash: bool = true

@export_group("炸彈")
## 一次幾顆炸彈。0＝自動（每 4 個人 1 顆）
@export_range(0, 16, 1) var bomb_count: int = 0
## 炸彈幾秒後爆炸
@export_range(3.0, 60.0, 0.5, "suffix:秒") var bomb_fuse: float = 15.0
## 要衝刺撞到人才傳得出去（不勾＝碰到就傳）
@export var pass_needs_dash: bool = true
## 剛拿到炸彈的人幾秒內不能傳（避免馬上傳回去）
@export_range(0.0, 5.0, 0.1, "suffix:秒") var pass_cooldown: float = 1.0
## 拿炸彈的人衝刺冷卻（比一般短一點，不然很難傳出去）
@export_range(0.1, 10.0, 0.1, "suffix:秒") var bomb_dash_cooldown: float = 1.5
## 爆炸後幾秒再發下一顆
@export_range(0.0, 10.0, 0.5, "suffix:秒") var bomb_break: float = 3.0

@export_group("速度")
## 人跑多快
@export_range(50, 800, 10, "suffix:px/s") var runner_speed: float = 240.0
## 鬼跑多快（比人快一點比較好抓）
@export_range(50, 800, 10, "suffix:px/s") var it_speed: float = 265.0
## 拿炸彈的人跑多快
@export_range(50, 800, 10, "suffix:px/s") var bomb_speed: float = 250.0
## 出局的幽靈飄多快
@export_range(50, 800, 10, "suffix:px/s") var ghost_speed: float = 300.0

@export_group("接到哪裡")
## 玩家出生器（找玩家用）
@export var spawner: PlayerSpawner
## 這一局的規則（時間到、結束用）
@export var net_round: NetRound

const IT: String = "鬼"
const BOMB: String = "炸彈"
const OUT: String = TagPlayer.OUT

## 炸彈還剩幾秒爆炸（無條件進位；負的＝休息中，還有幾秒發下一顆）。主機設定，每台同步（HUD 顯示用）
var fuse_shown: int = 0

## 每個玩家當鬼當了幾秒
var _it_time: Dictionary = {}
## 每個鬼（拿炸彈的人）還要等幾秒才能抓人（傳出去）
var _cooldown: Dictionary = {}
## 炸彈還剩幾秒爆炸（休息中＝還有幾秒發下一顆）
var _fuse: float = 0.0
var _bomb_live: bool = false


func _init() -> void:
	var sync: NetSync = NetSync.new()                             # 炸彈倒數每台同步（用程式加，不怕編輯器存檔時弄丟設定）
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["fuse_shown"]
	add_child(sync)


func _ready() -> void:
	if not Net.is_host():
		return
	net_round.round_started.connect(_on_round_started)
	net_round.time_up.connect(_on_time_up)


func _players() -> Array[NetPlayer]:
	var result: Array[NetPlayer] = []
	for child: Node in spawner.get_children():
		if child is NetPlayer:
			result.append(child)
	return result


## 還在玩的人（沒出局的）
func _alive() -> Array[NetPlayer]:
	return _players().filter(func(p: NetPlayer) -> bool: return p.role != OUT)


func _on_round_started() -> void:
	for player: NetPlayer in _players():
		_set_role(player, "")
		_it_time[player.peer_id] = 0.0
	if mode == 2:
		_give_bombs()
	else:
		_pick_its()


## 開始時隨機抽鬼
func _pick_its() -> void:
	var players: Array[NetPlayer] = _players()
	players.shuffle()
	var count: int = it_count if it_count > 0 else ceili(players.size() / 5.0)
	count = clampi(count, 1, maxi(players.size() - 1, 1))
	for i: int in count:
		_set_role(players[i], IT)


## 炸彈：從還在玩的人裡抽人拿炸彈
func _give_bombs() -> void:
	var players: Array[NetPlayer] = _alive()
	players.shuffle()
	var count: int = bomb_count if bomb_count > 0 else ceili(players.size() / 4.0)
	count = clampi(count, 1, maxi(players.size() - 1, 1))
	for i: int in count:
		_set_role(players[i], BOMB)
		_cooldown[players[i].peer_id] = 0.0
	_fuse = bomb_fuse
	_bomb_live = true


func _physics_process(delta: float) -> void:
	if not Net.is_host() or net_round.phase != NetRound.Phase.PLAYING:
		return
	var players: Array[NetPlayer] = _players()
	var hunter_role: String = BOMB if mode == 2 else IT
	var needs_dash: bool = pass_needs_dash if mode == 2 else tag_needs_dash
	for player: NetPlayer in players:
		if player.role == hunter_role:
			_it_time[player.peer_id] = float(_it_time.get(player.peer_id, 0.0)) + delta
			_cooldown[player.peer_id] = float(_cooldown.get(player.peer_id, 0.0)) - delta
	for it: NetPlayer in players:
		if it.role != hunter_role or float(_cooldown.get(it.peer_id, 0.0)) > 0.0:
			continue
		if needs_dash and not (it as TagPlayer).is_dashing():
			continue
		for target: NetPlayer in players:
			if target.role == "" and it.global_position.distance_to(target.global_position) <= it.radius + target.radius + 6.0:
				_tag(it, target)
				break
	if mode == 2:
		_tick_bomb(delta)


## 鬼 it 抓到 target（炸彈：it 把炸彈傳給 target）
func _tag(it: NetPlayer, target: NetPlayer) -> void:
	if mode == 2:
		_set_role(target, BOMB)
		_set_role(it, "")
		_cooldown[target.peer_id] = pass_cooldown
		Net.send("抓到", {"it": it.peer_id, "target": target.peer_id, "bomb": true})
		return
	_set_role(target, IT)
	_cooldown[target.peer_id] = tag_cooldown
	if mode == 0:
		_set_role(it, "")
	Net.send("抓到", {"it": it.peer_id, "target": target.peer_id, "bomb": false})
	if mode == 1 and _runners().is_empty():
		net_round.end_round("全部變成鬼了！鬼贏了")


## 炸彈倒數；到 0 爆炸
func _tick_bomb(delta: float) -> void:
	_fuse -= delta
	fuse_shown = ceili(_fuse) if _bomb_live else -ceili(_fuse)      # 負的＝休息中，還有幾秒發下一顆
	if _fuse > 0.0:
		return
	if not _bomb_live:
		_give_bombs()
		return
	_explode()
	var alive: Array[NetPlayer] = _alive()
	if alive.size() <= 1:
		var winner: String = Net.player_name(alive[0].peer_id) if alive.size() == 1 else "沒有人"
		net_round.end_round("%s 活到最後，贏了！" % winner)
		return
	_bomb_live = false
	_fuse = bomb_break


## 拿著炸彈的人全部出局
func _explode() -> void:
	for player: NetPlayer in _players():
		if player.role == BOMB:
			_set_role(player, OUT)
			Net.send("爆炸", {"target": player.peer_id})


func _runners() -> Array[NetPlayer]:
	var result: Array[NetPlayer] = []
	for player: NetPlayer in _players():
		if player.role == "":
			result.append(player)
	return result


func _set_role(player: NetPlayer, role: String) -> void:
	player.role = role
	var tag_player: TagPlayer = player as TagPlayer
	if tag_player == null:
		return
	match role:
		IT: tag_player.move_speed = it_speed
		BOMB: tag_player.move_speed = bomb_speed
		OUT: tag_player.move_speed = ghost_speed
		_: tag_player.move_speed = runner_speed
	tag_player.dash_cd = bomb_dash_cooldown if role == BOMB else tag_player.dash_cooldown


## 時間到：決定誰贏
func _on_time_up() -> void:
	if mode == 2:
		_explode()
		var names: PackedStringArray = []
		for player: NetPlayer in _alive():
			names.append(Net.player_name(player.peer_id))
		net_round.end_round("時間到！炸彈全爆了，活下來的人贏了：\n" + "、".join(names))
		return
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
