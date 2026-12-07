class_name CoopRules
extends Node
## 一起過關的規則：全部的人都到終點就贏；巡邏怪碰到人就讓他死掉等復活。
## 其他規則在各自的積木調：鏈子（Chain）、復活（Respawner）、時間（NetRound）。

## 終點（需要幾個人填 0＝全部的人）
@export var goal: Zone
@export var net_round: NetRound
@export var respawner: Respawner
## 過關時的訊息
@export var win_message: String = "全員過關！"


func _ready() -> void:
	if goal != null:
		goal.reached.connect(_on_goal_reached)
	if respawner != null:
		for node: Node in get_tree().get_nodes_in_group("enemies"):
			(node as PatrolEnemy).touched_player.connect(respawner.kill)
		get_tree().node_added.connect(_on_node_added)


## 之後才生出來的怪也接上
func _on_node_added(node: Node) -> void:
	if node is PatrolEnemy and not (node as PatrolEnemy).touched_player.is_connected(respawner.kill):
		(node as PatrolEnemy).touched_player.connect(respawner.kill)


func _on_goal_reached() -> void:
	if net_round != null:
		net_round.end_round(win_message)
