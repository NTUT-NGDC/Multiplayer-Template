class_name NetGadgets
extends RefCounted
## 關卡編輯器放的小機關：金幣（Pickup）、彈跳板（BouncePad）、傳送門（Portal）。
## 每個範例的地圖把它們跟自己的機關放在一起（{"kind", "name", "cell"（左上角那一格）, "values"}），
## 種類、欄位、占幾格、怎麼畫、傳送門配對都問這裡，兩個編輯器才會一樣。

## 種類 → 場景
const SCENES: Dictionary[String, String] = {
	"coin": "res://addons/ngdc_net/pickup/pickup.tscn",
	"bounce": "res://addons/ngdc_net/bounce/bounce_pad.tscn",
	"portal": "res://addons/ngdc_net/portal/portal.tscn",
}
## 種類 → 中文名字
const NAMES: Dictionary[String, String] = {"coin": "金幣", "bounce": "彈跳板", "portal": "傳送門"}
## 種類 → 節點名字的開頭
const NODE_NAMES: Dictionary[String, String] = {"coin": "Coin", "bounce": "Bounce", "portal": "Portal"}
## 存在地圖裡的欄位（中文名字讀那個腳本 @export 上面的 ## 註解）
const FIELDS: Dictionary[String, Array] = {
	"coin": ["points", "respawn_seconds", "radius", "shape"],
	"bounce": ["direction", "strength", "length"],
	"portal": ["group", "radius"],
}
## 地圖一格幾像素（兩個範例都是 16）
const CELL: int = 16
## 金幣、傳送門的大小（半徑）：小、中、大
const SIZE_NAMES: Array[String] = ["小", "中", "大"]
const RADII: Dictionary[String, Array] = {"coin": [8.0, 16.0, 24.0], "portal": [21.0, 28.0, 42.0]}
## 彈跳板幾格長
const MIN_LENGTH: int = 2
const MAX_LENGTH: int = 10
## 彈跳板可以選的方向
const DIRECTIONS: Array[Vector2] = [Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0), Vector2(0, 1)]
const DIRECTION_NAMES: Array[String] = ["往上", "往左", "往右", "往下"]

static var _defaults: Dictionary = {}


static func has(kind: String) -> bool:
	return SCENES.has(kind)


## 這個節點是哪一種（不是＝空的）
static func kind_of(node: Node) -> String:
	for kind: String in SCENES:
		if node.scene_file_path == SCENES[kind]:
			return kind
	return ""


## 新放的預設值
static func defaults(kind: String) -> Dictionary:
	if not _defaults.has(kind):
		var node: Node = (load(SCENES[kind]) as PackedScene).instantiate()
		_defaults[kind] = values_of(kind, node)
		node.free()
	return (_defaults[kind] as Dictionary).duplicate(true)


static func values_of(kind: String, node: Node) -> Dictionary:
	var values: Dictionary = {}
	for field: String in FIELDS[kind]:
		if field == "length":                # 彈跳板不存長度，看它的大小
			var size: Vector2 = node.get("size")
			values[field] = clampi(roundi(maxf(size.x, size.y) / CELL), MIN_LENGTH, MAX_LENGTH)
		elif field == "radius":              # 對到最接近的小、中、大
			values[field] = _nearest(RADII[kind], node.get(field))
		else:
			values[field] = node.get(field)
	return values


static func _nearest(choices: Array, value: float) -> float:
	var best: float = choices[0]
	for choice: float in choices:
		if absf(choice - value) < absf(best - value):
			best = choice
	return best


## 右邊面板的欄位
static func fields(kind: String) -> Array[Dictionary]:
	var node: Node = (load(SCENES[kind]) as PackedScene).instantiate()
	var result: Array[Dictionary] = []
	match kind:
		"coin":
			result = LevelEditorForm.fields_of(node, ["points", "respawn_seconds"])
			result.append(LevelEditorForm.options("radius", "大小", SIZE_NAMES, "", RADII[kind]))
			result.append_array(LevelEditorForm.fields_of(node, ["shape"]))
		"bounce":
			result.append(LevelEditorForm.options("direction", "往哪彈", DIRECTION_NAMES, "", DIRECTIONS))
			result.append_array(LevelEditorForm.fields_of(node, ["strength"]))
			result.append(LevelEditorForm.number("length", "長度", MIN_LENGTH, MAX_LENGTH, 1, "格", "", true))
		"portal":
			result = LevelEditorForm.fields_of(node, ["group"])
			result.append(LevelEditorForm.options("radius", "大小", SIZE_NAMES, "", RADII[kind]))
	node.free()
	return result


## 面板上的說明
static func note(kind: String) -> String:
	match kind:
		"coin": return "碰到就撿走，過幾秒在原地出現。要算分：規則頁打開分數（排行榜在介面頁）"
		"bounce": return "碰到就彈出去；方向改「往哪彈」，力道越大彈越遠"
		"portal": return "同一組（顏色一樣）的兩個傳送門互通；連著放兩個會自動同一組"
	return ""


## 占幾格
static func footprint(kind: String, values: Dictionary) -> Vector2i:
	if kind == "bounce":
		var dir: Vector2 = values.get("direction", Vector2(0, -1))
		var length: int = int(values.get("length", 5))
		return Vector2i(length, 1) if absf(dir.y) >= absf(dir.x) else Vector2i(1, length)
	var radius: float = values.get("radius", RADII[kind][1])
	var cells: int = maxi(ceili(radius * 2.0 / CELL), 1)
	return Vector2i(cells, cells)


## 做關卡時：欄位以外要改的（大小、顏色）
static func apply(node: Node, kind: String, values: Dictionary, rect: Rect2) -> void:
	for field: String in values:
		if field != "length":
			node.set(field, values[field])
	if kind == "bounce":
		node.set("size", rect.size)
	elif kind == "portal" and int(values.get("group", 0)) > 0:
		node.set("color", group_color(values["group"]))


## 每一組一個顏色
static func group_color(group: int) -> Color:
	return Color.from_hsv(fmod(0.75 + (group - 1) * 0.29, 1.0), 0.55, 1.0)


## 新的傳送門用哪一組：有一組只放了一個就湊成一對，不然用新的一組
static func free_portal_group(things: Array) -> int:
	var counts: Dictionary = _portal_counts(things)
	for group: int in counts:
		if counts[group] == 1:
			return group
	var number: int = 1
	while counts.has(number):
		number += 1
	return number


## 傳送門哪一組沒配好（都好＝空的）
static func problem(things: Array) -> String:
	var counts: Dictionary = _portal_counts(things)
	for group: int in counts:
		if counts[group] == 1:
			return "第 %d 組傳送門只有一個（同一組要放兩個才會通）" % group
		if counts[group] > 2:
			return "第 %d 組傳送門有 %d 個（一組只能兩個）" % [group, counts[group]]
	return ""


static func _portal_counts(things: Array) -> Dictionary:
	var counts: Dictionary = {}
	for thing: Dictionary in things:
		if thing["kind"] == "portal" and int(thing["values"].get("group", 0)) > 0:
			var group: int = thing["values"]["group"]
			counts[group] = int(counts.get(group, 0)) + 1
	return counts


## 編輯器的地圖上畫出來
static func draw(canvas: Node2D, thing: Dictionary, rect: Rect2, font: Font) -> void:
	var values: Dictionary = thing["values"]
	var middle: Vector2 = rect.get_center()
	match String(thing["kind"]):
		"coin":
			var gold: Color = Color(1.0, 0.82, 0.2)
			var radius: float = minf(rect.size.x, rect.size.y) * 0.45
			match int(values.get("shape", 1)):
				0:
					canvas.draw_circle(middle, radius, gold)
				2:
					canvas.draw_rect(Rect2(middle - Vector2(radius, radius) * 0.85, Vector2(radius, radius) * 1.7), gold)
				_:
					var points: PackedVector2Array = PackedVector2Array()
					for i: int in 10:
						points.append(middle + Vector2.from_angle(-PI / 2.0 + i * PI / 5.0) * (radius if i % 2 == 0 else radius * 0.45))
					canvas.draw_colored_polygon(points, gold)
		"bounce":
			var dir: Vector2 = values.get("direction", Vector2(0, -1))
			canvas.draw_rect(rect, Color(0.3, 0.85, 1.0))
			var tip: Vector2 = middle + dir * 16.0
			var side: Vector2 = dir.orthogonal() * 6.0
			canvas.draw_polyline(PackedVector2Array([tip - dir * 6.0 + side, tip, tip - dir * 6.0 - side]), Color(0.3, 0.85, 1.0), 3.0)
		"portal":
			var group: int = int(values.get("group", 0))
			var color: Color = group_color(group) if group > 0 else Color(0.75, 0.45, 1.0)
			var radius: float = minf(rect.size.x, rect.size.y) * 0.45
			canvas.draw_circle(middle, radius, Color(color, 0.3))
			canvas.draw_arc(middle, radius, 0.0, TAU, 32, color, 2.0)
			var text: String = str(group)
			var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			canvas.draw_string(font, middle + Vector2(-width / 2.0, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)


## 同一組的傳送門之間畫虛線
static func draw_links(canvas: Node2D, things: Array, rect_of: Callable) -> void:
	for a: int in things.size():
		for b: int in range(a + 1, things.size()):
			var one: Dictionary = things[a]
			var two: Dictionary = things[b]
			if one["kind"] == "portal" and two["kind"] == "portal" and int(one["values"]["group"]) > 0 and one["values"]["group"] == two["values"]["group"]:
				var from: Vector2 = (rect_of.call(one) as Rect2).get_center()
				var to: Vector2 = (rect_of.call(two) as Rect2).get_center()
				canvas.draw_dashed_line(from, to, Color(group_color(one["values"]["group"]), 0.6), 2.0, 8.0)
