extends Node2D
## 物理連結示範關卡：檢查沙發放下時是不是在卡車區裡，有的話每台一起跳提示字。

const DELIVERED_EVENT: String = "link_demo_delivered"

@onready var _sofa: Carryable = get_node_or_null("Sofa") as Carryable
@onready var _truck: Zone = get_node_or_null("Truck") as Zone


func _ready() -> void:
	Net.instance().event.connect(_on_net_event)
	if _sofa != null:
		_sofa.dropped.connect(_on_sofa_dropped)


func _exit_tree() -> void:
	var net: Net = Net.instance()
	if net != null and net.event.is_connected(_on_net_event):
		net.event.disconnect(_on_net_event)


func _on_sofa_dropped() -> void:
	if not Net.is_host() or _sofa == null or _truck == null:
		return
	var area: Rect2 = Rect2(_truck.global_position - _truck.size * 0.5, _truck.size)
	if area.has_point(_sofa.global_position):
		Net.send(DELIVERED_EVENT)


func _on_net_event(event_name: String, _data: Dictionary, _from_id: int) -> void:
	if event_name == DELIVERED_EVENT:
		Net.toast("搬到了！")
