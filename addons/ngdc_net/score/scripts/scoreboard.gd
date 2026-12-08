class_name ScoreBoard
extends Node
## 計分：每個人各自的分數，畫面角落顯示排行。主機加減，每台同步。
## 一個關卡放一個（拖 scoreboard.tscn 進來）。
##
## 加分（主機）：
##   在檢查器把別的 signal 連到 add（加 1 分）或 subtract（扣 1 分），
##     例：Zone 的 entered、巡邏怪的 touched_player → 碰到的人加／扣 1 分
##   寫程式：scoreboard.add(玩家, 5)。「玩家」可以是角色（NetPlayer）或玩家編號
## 排行榜的樣子：打開 scoreboard.tscn 直接改（位置、字的大小、顏色）；
##   「一行」是範本，每個玩家複製一份；字型、底色在 addons/ngdc_net/ui/net_theme.tres

## 有人分數變了（每台都會收到）
signal score_changed(peer_id: int, score: int)

@export_group("規則")
## 幾分就贏（有人先到就結束這一局）。0＝不設定
@export_range(0, 999, 1) var win_score: int = 0
## 贏的時候顯示的字（%s 會換成名字）
@export var win_message: String = "%s 贏了！"
## 時間到的時候宣布最高分（要有 NetRound）
@export var announce_on_time_up: bool = true
## 分數可以變成負的
@export var allow_negative: bool = false
## 一局還沒開始或已經結束時不算分
@export var only_while_playing: bool = true

@export_group("排行榜")
## 顯示排行榜
@export var show_board: bool = true
## 標題
@export var title: String = "分數"
## 我自己那一行加上的字
@export var me_suffix: String = "（我）"

## 每個人的分數：玩家編號 → 分數（主機改，每台同步；要改用 add／subtract／set_score）
var scores: Dictionary = {}:
	set(value):
		var old: Dictionary = scores
		scores = value
		for id: int in scores:
			if int(old.get(id, 0)) != int(scores[id]) or not old.has(id):
				score_changed.emit(id, int(scores[id]))
		_dirty = true

var _dirty: bool = true
var _shown_ids: Array[int] = []
var _template: Control
var _list: Container


func _init() -> void:
	add_to_group("scoreboard")
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["scores"]
	add_child(sync)


func _ready() -> void:
	var title_label: Label = get_node_or_null("%標題") as Label
	if title_label != null:
		title_label.text = title
	_template = get_node_or_null("%一行") as Control
	if _template != null:
		_template.hide()
		_list = _template.get_parent() as Container
	var screen: CanvasItem = get_node_or_null("%排行") as CanvasItem
	if screen != null:
		screen.visible = show_board
	if Net.is_host():
		var net_round: NetRound = get_tree().get_first_node_in_group("net_round") as NetRound
		if net_round != null:
			net_round.time_up.connect(_on_time_up)


## 關卡裡的計分板（沒有就是 null）。from 是場景裡任何一個節點
static func find(from: Node) -> ScoreBoard:
	return from.get_tree().get_first_node_in_group("scoreboard") as ScoreBoard


## 加分（主機用）。who＝角色（NetPlayer）或玩家編號
func add(who: Variant, amount: int = 1) -> void:
	var id: int = _id_of(who)
	if id == 0 or not Net.is_host():
		return
	if only_while_playing and not NetRound.is_playing(self):
		return
	set_score(id, score_of(id) + amount)


## 扣分（主機用）
func subtract(who: Variant, amount: int = 1) -> void:
	add(who, -amount)


## 直接設成幾分（主機用）
func set_score(who: Variant, score: int) -> void:
	var id: int = _id_of(who)
	if id == 0 or not Net.is_host():
		return
	if not allow_negative:
		score = maxi(score, 0)
	var next: Dictionary = scores.duplicate()                     # 換一個新的字典，同步才看得出來變了
	next[id] = score
	scores = next
	if win_score > 0 and score >= win_score:
		_end(win_message % Net.player_name(id) if "%s" in win_message else win_message)


## 這個人幾分
func score_of(who: Variant) -> int:
	return int(scores.get(_id_of(who), 0))


## 照分數排（高的在前；一樣高照加入順序）
func ranking() -> Array[int]:
	var ids: Array[int] = Net.sort_ids(_all_ids())
	var order: Dictionary = {}
	for i: int in ids.size():
		order[ids[i]] = i
	ids.sort_custom(func(a: int, b: int) -> bool:
		return score_of(a) > score_of(b) or (score_of(a) == score_of(b) and order[a] < order[b]))
	return ids


## 最高分的人（平手或沒人就是 0）
func leader() -> int:
	var ids: Array[int] = ranking()
	if ids.is_empty() or (ids.size() > 1 and score_of(ids[0]) == score_of(ids[1])):
		return 0
	return ids[0]


func _on_time_up() -> void:
	if not announce_on_time_up:
		return
	var best: int = leader()
	if best != 0:
		_end("時間到！%s 最高分（%d 分）" % [Net.player_name(best), score_of(best)])
	elif not ranking().is_empty():
		_end("時間到！平手（%d 分）" % score_of(ranking()[0]))


func _end(message: String) -> void:
	var net_round: NetRound = get_tree().get_first_node_in_group("net_round") as NetRound
	if net_round != null:
		net_round.end_round(message)


func _process(_delta: float) -> void:
	if _list == null or not show_board:
		return
	var ids: Array[int] = ranking()
	if not _dirty and ids == _shown_ids:
		return
	_dirty = false
	_shown_ids = ids
	for child: Node in _list.get_children():
		if child != _template and child.has_meta(&"score_row"):
			_list.remove_child(child)
			child.queue_free()
	var at: int = _template.get_index()
	for id: int in ids:
		var row: Control = _template.duplicate() as Control
		row.set_meta(&"score_row", true)
		row.show()
		var dot: CanvasItem = row.find_child("顏色", true, false) as CanvasItem
		if dot != null:
			dot.modulate = Net.player_color(id)
		var name_label: Label = row.find_child("名字", true, false) as Label
		if name_label != null:
			name_label.text = Net.player_name(id) + (me_suffix if Net.is_local(id) else "")
		var score_label: Label = row.find_child("分數", true, false) as Label
		if score_label != null:
			score_label.text = str(score_of(id))
		_list.add_child(row)
		at += 1
		_list.move_child(row, at)
	var board: Control = get_node_or_null("%排行") as Control
	if board != null:
		board.reset_size.call_deferred()                          # 人變少時框跟著縮


## 場上的玩家＋有分數的人
func _all_ids() -> Array[int]:
	var ids: Array[int] = []
	for node: Node in get_tree().get_nodes_in_group("players"):
		var player: NetPlayer = node as NetPlayer
		if player != null and not ids.has(player.peer_id):
			ids.append(player.peer_id)
	for id: int in scores:
		if not ids.has(id):
			ids.append(id)
	return ids


func _id_of(who: Variant) -> int:
	if who is int:
		return who
	if who is NetPlayer:
		return (who as NetPlayer).peer_id
	if who is Node:                                               # 碰到的是角色底下的東西（例如腳底的 Area2D）
		var node: Node = who
		while node != null:
			if node is NetPlayer:
				return (node as NetPlayer).peer_id
			node = node.get_parent()
	return 0
