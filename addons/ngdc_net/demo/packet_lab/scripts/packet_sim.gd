class_name PacketSim
extends RefCounted
## 封包模擬本體：單機模擬延遲、掉封包、抖動、平順內插與得分重寄。
## 不碰任何畫面或網路（不連 ENet / multiplayer），供 packet_lab 與單元測試使用。

const KIND_POS: int = 0
const KIND_SCORE: int = 1
const LOST_DISPLAY_TIME: float = 0.5


class Packet:
	var kind: int = 0
	var sent_at: float = 0.0
	var arrive_at: float = 0.0
	var lost: bool = false
	var resend: bool = false
	var pos: Vector2 = Vector2.ZERO
	var score_id: int = 0


class Snapshot:
	var sent_at: float = 0.0
	var pos: Vector2 = Vector2.ZERO

	func _init(p_sent_at: float, p_pos: Vector2) -> void:
		sent_at = p_sent_at
		pos = p_pos


class PendingResend:
	var score_id: int = 0
	var resend_at: float = 0.0

	func _init(p_score_id: int, p_resend_at: float) -> void:
		score_id = p_score_id
		resend_at = p_resend_at


## 網路與顯示參數（畫面直接改這些屬性）
var latency: float = 0.08
var loss: float = 0.0
var send_rate: float = 30.0
var jitter: float = 0.0
var smooth: bool = true
var reliable_score: bool = false

## 模擬狀態
var now: float = 0.0
var host_pos: Vector2 = Vector2.ZERO
var host_score: int = 0
var client_score: int = 0
var packets: Array[Packet] = []

## 統計數字
var sent_last_second: int = 0
var lost_total: int = 0
var resend_total: int = 0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _send_accum: float = 0.0
var _snapshots: Array[Snapshot] = []
var _received_ids: Dictionary = {}
var _pending_resends: Array[PendingResend] = []
var _sent_times: Array[float] = []
var _start_pos: Vector2 = Vector2.ZERO


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


## 推進模擬時間（秒）。倍率由畫面乘在 delta 上傳進來。
func step(delta: float) -> void:
	if delta <= 0.0:
		return
	now += delta

	# 1. 依每秒傳送次數送出位置紙條
	_send_accum += delta
	var interval: float = 1.0 / maxf(send_rate, 0.001)
	while _send_accum >= interval:
		_send_accum -= interval
		var sent_time: float = now - _send_accum
		_send_packet(KIND_POS, host_pos, 0, false, sent_time)

	# 2. 處理掛號信重寄（真的掛號信要等回條，這裡省略）
	var next_resends: Array[PendingResend] = []
	for pending: PendingResend in _pending_resends:
		if now >= pending.resend_at:
			resend_total += 1
			_send_packet(KIND_SCORE, Vector2.ZERO, pending.score_id, true, now)
		else:
			next_resends.append(pending)
	_pending_resends = next_resends

	# 3. 處理路上紙條的抵達與遺失消失
	var remaining: Array[Packet] = []
	for p: Packet in packets:
		if p.lost:
			var half_at: float = p.sent_at + (p.arrive_at - p.sent_at) * 0.5
			if now < half_at + LOST_DISPLAY_TIME:
				remaining.append(p)
		elif now >= p.arrive_at:
			if p.kind == KIND_POS:
				_receive_pos(p)
			else:
				_receive_score(p)
		else:
			remaining.append(p)
	packets = remaining

	# 4. 更新最近 1 秒送出次數
	_prune_sent_times()


## 主機得 1 分，送出一張得分紙條。
func add_score() -> void:
	host_score += 1
	_send_packet(KIND_SCORE, Vector2.ZERO, host_score, false, now)


## 紙條目前的飛行進度（0～1）；被丟掉的停在 0.5。
func progress(p: Packet) -> float:
	var duration: float = p.arrive_at - p.sent_at
	var raw: float = 1.0 if duration <= 0.00001 else clampf((now - p.sent_at) / duration, 0.0, 1.0)
	if p.lost:
		return minf(raw, 0.5)
	return raw


## 這張被丟掉的紙條是否已經飛到半路、該顯示紅叉。
func is_lost_stopped(p: Packet) -> bool:
	if not p.lost:
		return false
	var half_at: float = p.sent_at + (p.arrive_at - p.sent_at) * 0.5
	return now >= half_at


## 客戶端目前顯示的方塊位置。
func client_pos() -> Vector2:
	if _snapshots.is_empty():
		return _start_pos
	if not smooth:
		return _snapshots[-1].pos

	var buffer: float = 2.0 / maxf(send_rate, 0.001) + jitter
	var render_time: float = now - latency - buffer
	if render_time <= _snapshots[0].sent_at:
		return _snapshots[0].pos
	if render_time >= _snapshots[-1].sent_at:
		return _snapshots[-1].pos

	for i: int in range(_snapshots.size() - 1):
		var a: Snapshot = _snapshots[i]
		var b: Snapshot = _snapshots[i + 1]
		if render_time >= a.sent_at and render_time <= b.sent_at:
			var span: float = b.sent_at - a.sent_at
			if span <= 0.00001:
				return b.pos
			var weight: float = clampf((render_time - a.sent_at) / span, 0.0, 1.0)
			return a.pos.lerp(b.pos, weight)
	return _snapshots[-1].pos


## 示意用 Ping（來回延遲＋抖動，單位 ms）。
func ping() -> int:
	return int(round((2.0 * latency + jitter) * 1000.0))


## 清空分數、紙條與統計，保留目前的網路參數。
func reset() -> void:
	now = 0.0
	_send_accum = 0.0
	host_score = 0
	client_score = 0
	packets.clear()
	_snapshots.clear()
	_received_ids.clear()
	_pending_resends.clear()
	_sent_times.clear()
	sent_last_second = 0
	lost_total = 0
	resend_total = 0
	_start_pos = host_pos


## 套用預設網路情境。
func apply_preset(preset_name: String) -> void:
	match preset_name:
		"教室":
			latency = 0.005
			loss = 0.0
			send_rate = 30.0
			jitter = 0.002
		"Wi-Fi 不穩":
			latency = 0.06
			loss = 0.1
			send_rate = 30.0
			jitter = 0.08
		"連國外":
			latency = 0.25
			loss = 0.03
			send_rate = 30.0
			jitter = 0.03


func _send_packet(kind: int, pos: Vector2, score_id: int, is_resend: bool, sent_time: float) -> void:
	var p: Packet = Packet.new()
	p.kind = kind
	p.sent_at = sent_time
	var extra_jitter: float = _rng.randf_range(0.0, maxf(jitter, 0.0))
	p.arrive_at = sent_time + maxf(latency, 0.0) + extra_jitter
	p.lost = _rng.randf() < clampf(loss, 0.0, 1.0)
	p.resend = is_resend
	p.pos = pos
	p.score_id = score_id
	packets.append(p)

	_sent_times.append(sent_time)
	_prune_sent_times()

	if p.lost:
		lost_total += 1
		if kind == KIND_SCORE and reliable_score:
			# 真的掛號信要等回條，這裡省略
			var resend_at: float = sent_time + 2.0 * maxf(latency, 0.0) + 0.1
			_pending_resends.append(PendingResend.new(score_id, resend_at))


func _receive_pos(p: Packet) -> void:
	# 比已經收到的最新還舊的就丟掉（晚到的舊紙條不用）
	if not _snapshots.is_empty() and p.sent_at <= _snapshots[-1].sent_at:
		return
	_snapshots.append(Snapshot.new(p.sent_at, p.pos))

	# 只留最近 1 秒（至少保留最新兩張，避免內插找不到點）
	var keep_after: float = now - 1.0
	while _snapshots.size() > 2 and _snapshots[1].sent_at < keep_after:
		_snapshots.remove_at(0)


func _receive_score(p: Packet) -> void:
	_received_ids[p.score_id] = true
	client_score = _received_ids.size()


func _prune_sent_times() -> void:
	var cutoff: float = now - 1.0
	var idx: int = 0
	while idx < _sent_times.size() and _sent_times[idx] < cutoff:
		idx += 1
	if idx > 0:
		_sent_times = _sent_times.slice(idx)
	sent_last_second = _sent_times.size()
