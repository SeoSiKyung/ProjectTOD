extends RefCounted

const MAX_KEY: int = 9223372036854775807


class DefenseSpawnPointData:
	var key: int
	var position: Vector2

	func _init(pointKey: int, pointPosition: Vector2) -> void:
		key = pointKey
		position = pointPosition


var spawnPoints: Array[DefenseSpawnPointData] = []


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
	if largest == MAX_KEY:
		return -1
	return largest + 1


func HasOtherKey(key: int, selected: DefenseSpawnPointData) -> bool:
	for point: DefenseSpawnPointData in spawnPoints:
		if point != selected and point.key == key:
			return true
	return false
