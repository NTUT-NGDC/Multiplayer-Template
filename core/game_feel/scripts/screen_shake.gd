@tool
class_name ScreenShake
extends GameFeelEffect
## 畫面震動：選要跟著爸爸的哪個訊號震（被打到、爆炸、撞牆）。震的是現在的鏡頭（Camera2D）。
## 程式裡也可以直接呼叫：ScreenShake.shake(強度, 秒數)
## 連線遊戲：只想讓「被撞的那個人」的畫面震，就在自己的程式判斷 player.is_me() 再呼叫 ScreenShake.shake()。

## 震多大（像素）
@export_range(0.0, 60.0, 0.5, "suffix:px") var strength: float = 10.0
## 震多久
@export_range(0.05, 2.0, 0.05, "suffix:秒") var duration: float = 0.3

static var _shaker: _Shaker


func play() -> void:
	ScreenShake.shake(strength, duration)


## 震動現在的鏡頭：strength 幾像素、duration 幾秒（同時好幾個震動取最大的）
static func shake(shake_strength: float, shake_duration: float) -> void:
	if _shaker == null or not is_instance_valid(_shaker):
		_shaker = _Shaker.new()
		_shaker.name = "ScreenShaker"
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_shaker)
	_shaker.add(shake_strength, shake_duration)


## 真正在震的節點（第一次用到時自動建立）
class _Shaker:
	extends Node

	var _strength: float = 0.0
	var _time_left: float = 0.0
	var _duration: float = 1.0
	var _camera: Camera2D

	func add(shake_strength: float, shake_duration: float) -> void:
		if shake_strength >= _current():
			_strength = shake_strength
			_duration = maxf(shake_duration, 0.01)
			_time_left = _duration

	func _current() -> float:
		return _strength * maxf(_time_left / _duration, 0.0)

	func _process(delta: float) -> void:
		var camera: Camera2D = get_viewport().get_camera_2d()
		if camera != _camera and _camera != null and is_instance_valid(_camera):
			_camera.offset = Vector2.ZERO                          # 換鏡頭了：舊的歸位
		_camera = camera
		if _camera == null:
			return
		_time_left = maxf(_time_left - delta, 0.0)
		var amount: float = _current()                             # 越震越小
		_camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * amount
