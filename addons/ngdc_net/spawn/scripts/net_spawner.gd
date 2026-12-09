class_name NetSpawner
extends Node2D
## 生成：主機生出來的東西，每台都會出現；主機刪掉，每台都會消失。
##
## 用法：把會生出來的場景拖進「場景」清單（那些場景裡要放 NetSync，位置才會同步）。
##   主機呼叫 spawner.spawn(場景, 位置) 就好；客戶端呼叫不會有反應。
## 生出來的東西會放在這個節點底下。

## 會生出來的場景（沒在清單裡的不能生）
@export var scenes: Array[PackedScene] = []

var _spawner: MultiplayerSpawner
var _count: int = 0


func _ready() -> void:
	_spawner = MultiplayerSpawner.new()
	_spawner.name = "Spawner"
	add_child(_spawner)
	_spawner.spawn_path = NodePath("..")
	for scene: PackedScene in scenes:
		if scene != null:
			_spawner.add_spawnable_scene(scene.resource_path)


## 主機用：生一個 scene 在 at（全域座標），回傳生出來的節點（客戶端回傳 null）
func spawn(scene: PackedScene, at: Vector2) -> Node:
	if not Net.is_host():
		return null
	if not scenes.has(scene):
		push_error("[NetSpawner] %s 不在「場景」清單裡，客戶端生不出來" % scene.resource_path)
	var node: Node = scene.instantiate()
	_count += 1
	node.name = "%s%d" % [node.name, _count]
	if node is Node2D:
		(node as Node2D).position = to_local(at)                      # 還沒進場景，設 global_position 會少算生成器自己的位置
	add_child(node, true)
	return node
