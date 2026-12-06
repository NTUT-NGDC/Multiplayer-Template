@tool
class_name GameFeelEffect
extends Node
## Game Feel 效果的底：放在任何東西底下，在檢查器選「跟著爸爸的哪個訊號」播放，不用寫程式、不用連訊號。
## 訊號帶什麼參數都可以接（參數會被忽略）。也可以自己呼叫 play()。

## 爸爸發出這個訊號時播放（下拉選單會列出爸爸有的訊號；空著＝不自動播，自己呼叫 play()）
@export var trigger_signal: String = "":
	set(value):
		trigger_signal = value
		update_configuration_warnings()
## 總開關：不打勾就不播
@export var enabled: bool = true


func _ready() -> void:
	if Engine.is_editor_hint() or trigger_signal == "":
		return
	var parent: Node = get_parent()
	if not parent.has_signal(trigger_signal):
		push_warning("[%s] 爸爸 %s 沒有訊號「%s」" % [name, parent.name, trigger_signal])
		return
	var arg_count: int = 0
	for info: Dictionary in parent.get_signal_list():
		if info["name"] == trigger_signal:
			arg_count = (info["args"] as Array).size()
	parent.connect(trigger_signal, _on_trigger.unbind(arg_count))   # 不管訊號帶幾個參數都接得起來


func _on_trigger() -> void:
	if enabled:
		play()


## 播放效果（子類別覆寫）
func play() -> void:
	pass


## 檢查器的下拉選單：列出爸爸的訊號
func _validate_property(property: Dictionary) -> void:
	if property["name"] != "trigger_signal" or not is_inside_tree() or get_parent() == null:
		return
	var names: PackedStringArray = [""]
	for info: Dictionary in get_parent().get_signal_list():
		names.append(info["name"])
	property["hint"] = PROPERTY_HINT_ENUM_SUGGESTION
	property["hint_string"] = ",".join(names)


func _get_configuration_warnings() -> PackedStringArray:
	if trigger_signal != "" and get_parent() != null and not get_parent().has_signal(trigger_signal):
		return ["爸爸沒有訊號「%s」" % trigger_signal]
	return []
