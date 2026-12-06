@tool
class_name SoundOnSignal
extends GameFeelEffect
## 音效：直接把音檔拖進「音檔」，選要跟著爸爸的哪個訊號播。不用先登記名字。
## 內建音效在 core/game_feel/sounds/（跳、落地、受傷、爆炸、撿東西、金幣、雷射、嗶）。

## 要播的音檔
@export var sound: AudioStream
## 音量（dB，0＝原本大小，-6 大約小一半）
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var volume: float = 0.0
## 每次音高隨機差多少（0＝每次都一樣；0.1 聽起來比較不會膩）
@export_range(0.0, 0.5, 0.01) var pitch_random: float = 0.1

var _player: AudioStreamPlayer


func play() -> void:
	if sound == null or not is_inside_tree():
		return
	if _player == null:
		_player = AudioStreamPlayer.new()
		_player.bus = &"SFX"
		_player.max_polyphony = 4
		add_child(_player)
	_player.stream = sound
	_player.volume_db = volume
	_player.pitch_scale = 1.0 + randf_range(-pitch_random, pitch_random)
	_player.play()
