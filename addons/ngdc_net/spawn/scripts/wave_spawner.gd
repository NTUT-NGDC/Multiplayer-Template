class_name WaveSpawner
extends NetSpawner
## 波次表：在 Inspector 填每一波什麼時候來、生幾隻，人越多生越多。
## 只有主機計時與生成，每台都會看到；可接 wave_started、all_cleared 做提示或過關。
##
## 用法：拖 wave_spawner.tscn 進關卡，底下放幾個 Marker2D 當生成點，
##   在 Inspector 的「波次表」新增幾筆 SpawnWave 設定好就好。

## 第幾波開始了（每台都會收到，從 1 算起，重複的波次也繼續加）
signal wave_started(number: int)
## 最後一波是「停止」、全部生完而且場上一隻都不剩時發一次（每台都會收到）
signal all_cleared()

enum AfterLast { STOP, REPEAT_LAST, LOOP_ALL }

## 波次表（照順序一波一波來）
@export var waves: Array[SpawnWave] = []
## 最後一波之後怎麼辦（重複時，每次間隔照那一波的「開始前等幾秒」）
@export_enum("停止", "重複最後一波", "從頭再來") var after_last: int = AfterLast.STOP
## 場上最多同時幾隻（0＝不限）。滿了就等，有隻消失再繼續生
@export_range(0, 200, 1) var max_alive: int = 0
## 「範圍裡隨機」的大小（以自己為中心的長方形，像素）
@export var area: Vector2 = Vector2(400.0, 300.0)
## 每波開始時每台跳一句「第 N 波」
@export var announce: bool = true

## 現在第幾波（主機改，每台同步給 HUD 讀）
var wave_number: int = 0
## 場上現在有幾隻（主機改，每台同步給 HUD 讀）
var alive: int = 0

var _wave_index: int = -1
var _next_wave_timer: float = 0.0
var _active_batches: Array[Dictionary] = []
var _all_waves_started: bool = false
var _cleared_emitted: bool = false
var _marker_cursor: int = 0


func _init() -> void:
	var sync: NetSync = NetSync.new()
	sync.name = "Sync"
	sync.every_frame = []
	sync.on_change = ["wave_number", "alive"]
	add_child(sync)


func _ready() -> void:
	scenes = scenes.duplicate()
	for w: SpawnWave in waves:
		if w != null and w.scene != null and not scenes.has(w.scene):
			scenes.append(w.scene)
	super._ready()
	wave_started.connect(_on_wave_started)
	if not waves.is_empty():
		_wave_index = 0
		_next_wave_timer = waves[0].delay if waves[0] != null else 0.0


func _physics_process(delta: float) -> void:
	if not Net.is_host():
		return
	alive = alive_count()
	if not NetRound.is_playing(self) or waves.is_empty():
		return
	if max_alive > 0 and alive >= max_alive:
		return

	if _wave_index >= 0:
		_next_wave_timer -= delta
		if _next_wave_timer <= 0.0001:
			var current_wave: SpawnWave = waves[_wave_index]
			if current_wave != null:
				_start_wave(current_wave)
			_advance_wave_schedule()

	var remaining_batches: Array[Dictionary] = []
	for batch: Dictionary in _active_batches:
		var batch_wave: SpawnWave = batch["wave"] as SpawnWave
		var rem: int = int(batch["remaining"])
		var timer: float = float(batch["timer"])
		if max_alive > 0 and alive >= max_alive:
			remaining_batches.append(batch)
			continue
		timer -= delta
		while rem > 0 and timer <= 0.0001:
			if max_alive > 0 and alive >= max_alive:
				timer = 0.0
				break
			if batch_wave.scene != null:
				spawn(batch_wave.scene, _pick_position(batch_wave.place))
				alive += 1
			rem -= 1
			if batch_wave.interval > 0.0:
				timer += batch_wave.interval
		if rem > 0:
			batch["remaining"] = rem
			batch["timer"] = timer
			remaining_batches.append(batch)
	_active_batches = remaining_batches

	alive = alive_count()
	if after_last == AfterLast.STOP and _all_waves_started and _active_batches.is_empty() and alive == 0 and not _cleared_emitted:
		_cleared_emitted = true
		Net.emit_everywhere(self, &"all_cleared")


## 自己底下目前還活著幾個生成出來的節點（不算 Marker2D、內部節點與正在刪除的）
func alive_count() -> int:
	var count: int = 0
	for child: Node in get_children():
		if child is Marker2D or child is MultiplayerSpawner or child is MultiplayerSynchronizer:
			continue
		if child.is_queued_for_deletion():
			continue
		count += 1
	return count


func _start_wave(wave: SpawnWave) -> void:
	wave_number += 1
	var total: int = wave.total_count(_player_count())
	_active_batches.append({
		"wave": wave,
		"remaining": total,
		"timer": 0.0,
	})
	Net.emit_everywhere(self, &"wave_started", [wave_number])


func _advance_wave_schedule() -> void:
	if _wave_index + 1 < waves.size():
		_wave_index += 1
		_next_wave_timer = waves[_wave_index].delay if waves[_wave_index] != null else 0.0
		return
	match after_last:
		AfterLast.STOP:
			_wave_index = -1
			_all_waves_started = true
		AfterLast.REPEAT_LAST:
			_wave_index = waves.size() - 1
			_next_wave_timer = waves[_wave_index].delay if waves[_wave_index] != null else 0.0
		AfterLast.LOOP_ALL:
			_wave_index = 0
			_next_wave_timer = waves[0].delay if waves[0] != null else 0.0


func _player_count() -> int:
	var count: int = Net.game_player_ids().size()
	if not Net.is_online() and is_inside_tree():
		var in_scene: int = 0
		for node: Node in get_tree().get_nodes_in_group("players"):
			if not node.is_queued_for_deletion():
				in_scene += 1
		count = maxi(count, in_scene)
	return maxi(count, 1)


func _pick_position(place_mode: int) -> Vector2:
	var markers: Array[Marker2D] = []
	for child: Node in get_children():
		if child is Marker2D:
			markers.append(child as Marker2D)
	if not markers.is_empty():
		if place_mode == SpawnWave.Place.MARKERS_ORDER:
			var pos: Vector2 = markers[_marker_cursor % markers.size()].global_position
			_marker_cursor += 1
			return pos
		if place_mode == SpawnWave.Place.MARKERS_RANDOM:
			return (markers.pick_random() as Marker2D).global_position
	return global_position + Vector2(randf_range(-0.5, 0.5) * area.x, randf_range(-0.5, 0.5) * area.y)


func _on_wave_started(number: int) -> void:
	if announce:
		Net.toast("第 %d 波" % number)
