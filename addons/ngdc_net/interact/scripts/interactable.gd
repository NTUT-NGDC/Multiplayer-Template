class_name Interactable
extends Area2D
## 互動：玩家走過來按 E（或長按）。可以設「需要幾個人一起按」「只有某個角色能用」。
## 主機判斷，每台都會收到 completed，進度條每台都看得到。
##
## 用法：拖 interactable.tscn 進關卡，改「提示」「方式」「需要幾個人」，
##   在檢查器把 completed 連到要發生的事（開門、修好漏洞、加分……）。
## 範圍：底下沒有 CollisionShape2D 的話，自動做一個圓（半徑在「範圍」改）。

## 完成了（每台都會收到）。by 是一起完成的玩家編號
signal completed(by: Array)
## 有人開始按了（每台都會收到）
signal started()

@export_group("互動")
## 畫面上的提示字
@export var prompt: String = "修理"
## 按一下就完成，還是要長按
@export_enum("按一下", "長按") var mode: int = 1
## 長按幾秒
@export_range(0.1, 30.0, 0.1, "suffix:秒") var hold_seconds: float = 2.0
## 要幾個人同時按才算
@export_range(1, 16, 1) var players_needed: int = 1
## 只有這個角色能用（玩家的 role，例如 "工程師"）。空著＝誰都可以
@export var only_role: String = ""
## 完成一次就不能再用（打勾），或可以一直用
@export var once: bool = true
## 放開時保留進度（不打勾就歸零）
@export var keep_progress: bool = true

@export_group("外觀")
## 範圍半徑（像素，底下沒有 CollisionShape2D 時用）
@export_range(8, 400, 1, "suffix:px") var radius: float = 48.0
## 顏色
@export var color: Color = Color(1.0, 0.8, 0.3)

## 0～1 的進度（主機改，每台同步）
var progress: float = 0.0:
	set(value):
		progress = value
		queue_redraw()
## 現在有幾個人在按（主機改，每台同步）
var users: int = 0:
	set(value):
		users = value
		queue_redraw()
## 已經完成了（once 打勾時才會一直是 true）
var done: bool = false:
	set(value):
		done = value
		queue_redraw()

var _near_me: bool = false
var _label: Label


func _init() -> void:
	collision_layer = 16                                          # 第 5 層「互動」
	collision_mask = 5                                            # 偵測第 1 層（擋路）和第 3 層（玩家）
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["progress", "users", "done"]
	add_child(sync)


func _ready() -> void:
	var has_shape: bool = false
	for child: Node in get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			has_shape = true
	if not has_shape:
		var shape: CollisionShape2D = CollisionShape2D.new()
		var circle: CircleShape2D = CircleShape2D.new()
		circle.radius = radius
		shape.shape = circle
		add_child(shape)
	_label = NetLabel.make(self, Vector2(-160, -radius - 30), 320)


func _physics_process(delta: float) -> void:
	_update_near_me()
	if not Net.is_host() or (done and once) or not NetRound.is_playing(self):
		return
	var pressing: Array = []
	for body: Node2D in get_overlapping_bodies():
		var player: NetPlayer = body as NetPlayer
		if player != null and player.input != null and player.input.interact_held and (only_role == "" or player.role == only_role):
			pressing.append(player.peer_id)
	var was: int = users
	users = pressing.size()
	if users >= players_needed and was < players_needed:
		Net.emit_everywhere(self, &"started")
	if users < players_needed:
		if not keep_progress:
			progress = 0.0
		return
	if mode == 0:
		if was < players_needed:
			_complete(pressing)
		return
	progress = minf(progress + delta / hold_seconds, 1.0)
	if progress >= 1.0:
		_complete(pressing)


func _complete(by: Array) -> void:
	done = true
	progress = 1.0 if once else 0.0
	Net.emit_everywhere(self, &"completed", [by])


## 我的角色有沒有在範圍裡（只影響我這台畫不畫提示）
func _update_near_me() -> void:
	var near: bool = false
	for body: Node2D in get_overlapping_bodies():
		if body is NetPlayer and (body as NetPlayer).is_me():
			near = true
	if near != _near_me:
		_near_me = near
		queue_redraw()


func _draw() -> void:
	var finished: bool = done and once
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, Color(color, 0.35 if not finished else 0.15), 2.0)
	if progress > 0.0:
		draw_arc(Vector2.ZERO, radius - 6.0, -PI / 2.0, -PI / 2.0 + TAU * progress, 40, color, 6.0)
	var text: String = prompt
	if finished:
		text += "（完成）"
	elif _near_me:
		text = "E " + ("長按" if mode == 1 else "") + prompt
	if players_needed > 1 and not finished:
		text += "（%d/%d 人）" % [users, players_needed]
	if _label == null:
		_label = NetLabel.make(self, Vector2(-160, -radius - 30), 320)
	_label.text = text
