extends CanvasLayer
## 鬼抓人的畫面（每台自己顯示，不同步）：我是鬼還是人、炸彈倒數、誰抓到誰。
## 有人被抓到時每台都播音效（CatchSound），只有被抓的人自己的畫面會震。

## 自己是鬼時的提示（{key} 會換成衝刺鍵）
@export var it_text: String = "你是鬼！按 {key} 衝刺撞人"
## 自己是人時的提示
@export var runner_text: String = "快逃！"
## 炸彈規則：自己拿著炸彈時的提示（{key} 會換成衝刺鍵）
@export var bomb_text: String = "炸彈在你身上！按 {key} 衝過去撞人"
## 炸彈規則：自己沒拿炸彈時的提示
@export var dodge_text: String = "別被炸彈撞到！按 {key} 衝刺閃開"
## 出局時的提示（{key} 會換成動作鍵）
@export var out_text: String = "你出局了｜按 {key} 放寒氣"
## 被抓到時畫面震多大（像素，0＝不震）
@export_range(0, 40, 1) var shake_strength: float = 12.0

@export_group("接到哪裡")
## 規則（看現在是哪一種、炸彈倒數）
@export var rules: TagRules
## 寒氣（看冷卻）
@export var frost: FrostCaster

@onready var _hint: Label = %Hint
@onready var _fuse: Label = %Fuse
@onready var _catch_sound: SoundOnSignal = %CatchSound


func _ready() -> void:
	_hint.text = ""
	_fuse.text = ""
	Net.instance().event.connect(_on_event)


func _process(_delta: float) -> void:
	var mine: Array[Node] = get_tree().get_nodes_in_group("local_player")
	if mine.is_empty() or not NetRound.is_playing(self):
		_hint.text = ""
		_fuse.text = ""
		return
	var lines: PackedStringArray = []
	var danger: bool = false
	for node: Node in mine:
		var me: NetPlayer = node as NetPlayer
		var key: String = "右 Ctrl" if mine.size() > 1 and me.is_guest() else "空白鍵"
		var line: String = _line_for(me).replace("{key}", key)
		danger = danger or me.role == TagRules.IT or me.role == TagRules.BOMB
		if mine.size() > 1:
			line = ("2P：" if me.is_guest() else "1P：") + line     # 同一台兩個人：分開寫
		lines.append(line)
	lines.sort()
	_hint.text = "\n".join(lines)
	_hint.modulate = Color(1.0, 0.4, 0.35) if danger else Color.WHITE
	_update_fuse()


func _line_for(me: NetPlayer) -> String:
	if me.role == TagRules.OUT:
		var wait: float = frost.cooldown_left(me.peer_id) if frost != null else 0.0
		return out_text + ("（%d 秒）" % ceili(wait) if wait > 0.0 else "")
	if rules != null and rules.mode == 2:
		return bomb_text if me.role == TagRules.BOMB else dodge_text
	return it_text if me.role == TagRules.IT else runner_text


## 炸彈倒數（畫面上方中間）
func _update_fuse() -> void:
	if rules == null or rules.mode != 2:
		_fuse.text = ""
		return
	if rules.fuse_shown > 0:
		_fuse.text = "炸彈 %d" % rules.fuse_shown
		_fuse.modulate = Color(1.0, 0.35, 0.2) if rules.fuse_shown <= 5 else Color(1.0, 0.8, 0.4)
	elif rules.fuse_shown < 0:
		_fuse.text = "下一顆炸彈 %d" % -rules.fuse_shown
		_fuse.modulate = Color.WHITE
	else:
		_fuse.text = ""


## 每台都會收到主機發的事件
func _on_event(event_name: String, data: Dictionary, _from_id: int) -> void:
	if event_name == "抓到":
		var who: String = Net.player_name(int(data["it"]))
		var target: String = Net.player_name(int(data["target"]))
		Net.toast(("%s 把炸彈傳給 %s" if data.get("bomb", false) else "%s 抓到了 %s") % [who, target])
		_catch_sound.play()                                         # 每個人都聽得到
		if Net.is_local(int(data["target"])):
			ScreenShake.shake(shake_strength, 0.35)                 # 只有被抓的人自己的畫面會震（同一台的 2P 也算）
	elif event_name == "爆炸":
		Net.toast("%s 爆炸出局！" % Net.player_name(int(data["target"])))
		_catch_sound.play()
		ScreenShake.shake(shake_strength * (1.5 if Net.is_local(int(data["target"])) else 0.5), 0.4)
