class_name NetRoundUI
extends CanvasLayer
## NetRound 的畫面：倒數「3、2、1、開始！」、剩幾秒、結果和按鈕。
##
## 樣子在 round_ui.tscn：打開就能拖位置、改字、改顏色（字型和面板底色在 ui/net_theme.tres）。
## 想整個換掉：複製一份 round_ui.tscn，拉進 NetRound 的「介面場景」；
## 或是把它直接放成 NetRound 的子節點，NetRound 就不會再自己建立一份。

var net_round: NetRound

var _go_time: float = 0.0


func _ready() -> void:
	%再玩一次.pressed.connect(_replay)
	%回大廳.pressed.connect(Net.back_to_lobby)
	%倒數.text = ""
	%結果.hide()


func _process(delta: float) -> void:
	if net_round == null:
		return
	%剩幾秒.visible = net_round.show_timer and net_round.phase == NetRound.Phase.PLAYING
	%剩幾秒.text = "%d" % ceili(net_round.time_left) if net_round.duration > 0.0 else "%d" % floori(net_round.time_left)
	match net_round.phase:
		NetRound.Phase.COUNTDOWN:
			%倒數.text = "%d" % ceili(maxf(net_round.time_left, 0.01))
			_go_time = 0.8
		NetRound.Phase.PLAYING:
			_go_time -= delta
			%倒數.text = "開始！" if _go_time > 0.0 and net_round.countdown > 0.0 else ""
		NetRound.Phase.ENDED:
			%倒數.text = ""


func show_result(message: String) -> void:
	%結果字.text = message
	%主機按鈕.visible = Net.is_host()
	%等主機.visible = not Net.is_host()
	%結果.show()


func _replay() -> void:
	if Net.is_online():
		Net.start_game(net_round.get_tree().current_scene.scene_file_path)
	else:
		SceneManager.reload()
