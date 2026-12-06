extends CanvasLayer
## 鬼抓人的畫面（每台自己顯示，不同步）：我是鬼還是人、誰抓到誰。
## 有人被抓到時每台都播音效（CatchSound），只有被抓的人自己的畫面會震。

## 自己是鬼時的提示
@export var it_text: String = "你是鬼！去抓人"
## 自己是人時的提示
@export var runner_text: String = "快逃！"
## 被抓到時畫面震多大（像素，0＝不震）
@export_range(0, 40, 1) var shake_strength: float = 12.0

@onready var _hint: Label = %Hint
@onready var _catch_sound: SoundOnSignal = %CatchSound


func _ready() -> void:
	_hint.text = ""
	Net.instance().event.connect(_on_event)


func _process(_delta: float) -> void:
	var me: NetPlayer = get_tree().get_first_node_in_group("local_player") as NetPlayer
	if me != null and NetRound.is_playing(self):
		_hint.text = it_text if me.role == TagRules.IT else runner_text
		_hint.modulate = Color(1.0, 0.4, 0.35) if me.role == TagRules.IT else Color.WHITE
	else:
		_hint.text = ""


## 每台都會收到主機發的「抓到」事件
func _on_event(event_name: String, data: Dictionary, _from_id: int) -> void:
	if event_name != "抓到":
		return
	Net.toast("%s 抓到了 %s" % [Net.player_name(int(data["it"])), Net.player_name(int(data["target"]))])
	_catch_sound.play()                                             # 每個人都聽得到
	if int(data["target"]) == Net.my_id():
		ScreenShake.shake(shake_strength, 0.35)                     # 只有被抓的人自己的畫面會震
