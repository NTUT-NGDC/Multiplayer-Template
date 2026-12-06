class_name HostOnly
extends Node2D
## 只在主機跑：敵人 AI、生怪器、亂數、計分，放在這個節點底下。
## 客戶端上底下的東西還看得到，但不會動、不會判斷；要讓大家看到結果，就在要動的東西底下放 NetSync。
##
## 沒連線（一個人玩）的時候自己就是主機，所以照常跑。


func _ready() -> void:
	if not Net.is_host():
		process_mode = Node.PROCESS_MODE_DISABLED
