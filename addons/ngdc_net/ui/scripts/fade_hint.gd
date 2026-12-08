class_name FadeHint
extends Label
## 提示字：一局開始時出現，幾秒後淡掉（不會一直擋畫面）。每台自己顯示。
## 用法：HUD 底下加一個 Label，掛這個腳本，填「提示」。位置、字的大小直接在編輯器改。

## 要顯示的字
@export_multiline var message: String = "":
	set(value):
		message = value
		text = value
## 出現幾秒後淡掉（0＝一直顯示）
@export_range(0, 30, 0.5, "suffix:秒") var hint_seconds: float = 4.0

var _left: float = -1.0                                           # 負的＝還沒開始


func _ready() -> void:
	text = message
	modulate.a = 0.0 if hint_seconds > 0.0 else 1.0


## 再顯示一次（例如狀態變了）
func show_again() -> void:
	_left = hint_seconds


func _process(delta: float) -> void:
	if hint_seconds <= 0.0:
		modulate.a = 1.0
		return
	if _left < 0.0:
		if NetRound.is_playing(self):                             # 一局開始了才出現（倒數時不擋數字）
			_left = hint_seconds
		return
	_left = maxf(_left - delta, 0.0)
	modulate.a = clampf(_left / 0.5, 0.0, 1.0)                    # 最後 0.5 秒淡掉
