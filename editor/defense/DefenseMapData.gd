extends RefCounted

const DefenseTerrain = preload("res://editor/defense/DefenseTerrain.gd")

const MAX_INT: int = 9223372036854775807


class DefenseSpawnPointData:
	var key: int
	var position: Vector2

	func _init(pointKey: int, pointPosition: Vector2) -> void:
		key = pointKey
		position = pointPosition


var terrain: DefenseTerrain
var commandPostCell: Vector2i = DefenseDeploymentGrid.DEFAULT_COMMAND_POST_CELL
var spawnPoints: Array[DefenseSpawnPointData] = []
var waves: Array[DefenseSpawnData] = []


static func IsUnsignedInteger(text: String) -> bool:
	if not text.is_valid_int() or text.begins_with("-") or text.begins_with("+"):
		return false
	var limit: String = str(MAX_INT)
	return text.length() < limit.length() or (text.length() == limit.length() and text <= limit)


func SortWaves() -> void:
	# 같은 시간에는 파일 또는 편집 목록의 순서를 유지한다.
	var order: Dictionary[DefenseSpawnData, int] = {}
	for i: int in waves.size():
		order[waves[i]] = i
	waves.sort_custom(func(a: DefenseSpawnData, b: DefenseSpawnData) -> bool:
		if a.spawnTimeMs == b.spawnTimeMs:
			return order[a] < order[b]
		return a.spawnTimeMs < b.spawnTimeMs
	)


static func CanAddCount(total: int, count: int) -> bool:
	return total >= 0 and count > 0 and count <= MAX_INT - total


func CanSetCount(count: int, replacing: DefenseSpawnData) -> bool:
	var total: int = 0
	for wave: DefenseSpawnData in waves:
		if wave == replacing:
			continue
		if not CanAddCount(total, wave.count):
			return false
		total += wave.count
	return CanAddCount(total, count)


func ReadSpawnPoints(scene: PackedScene) -> void:
	# 현재 DefenseScene에서 SpawnPoints와 WorldMap의 원점은 같다.
	var state: SceneState = scene.get_state()
	spawnPoints.clear()
	for index: int in state.get_node_count():
		if state.get_node_type(index) != &"Marker2D":
			continue
		var parent: NodePath = state.get_node_path(index, true)
		if parent != ^"./SpawnPoints" and parent != ^"SpawnPoints":
			continue

		var pointName: String = state.get_node_name(index)
		var suffix: String = pointName.trim_prefix("SpawnPoint")
		if suffix == pointName or not suffix.is_valid_int():
			continue

		var position: Vector2 = Vector2.ZERO
		for property: int in state.get_node_property_count(index):
			if state.get_node_property_name(index, property) == &"position":
				position = state.get_node_property_value(index, property)
				break
		spawnPoints.append(DefenseSpawnPointData.new(suffix.to_int(), position))


func NextKey() -> int:
	var largest: int = -1
	for point: DefenseSpawnPointData in spawnPoints:
		largest = maxi(largest, point.key)
	if largest == MAX_INT:
		return -1
	return largest + 1


func HasOtherKey(key: int, selected: DefenseSpawnPointData) -> bool:
	for point: DefenseSpawnPointData in spawnPoints:
		if point != selected and point.key == key:
			return true
	return false
