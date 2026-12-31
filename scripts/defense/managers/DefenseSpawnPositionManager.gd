class_name DefenseSpawnPositionManager
extends RefCounted

const SPAWN_POSITION_GAP: int = 4
const MAX_SPAWN_POSITION_ATTEMPTS: int = 2048

var _spawnRoot: Node2D
var _pointsByKey: Dictionary[int, DefenseSpawnPoint] = {}
var _navigationService: NavigationService
var _stageSnapshot: StageSnapshot

var _nearbyUnitIdBuffer: PackedInt32Array = []


func _init(spawnPoints: Node2D, navigationService: NavigationService, stageSnapshot: StageSnapshot) -> void:
	_spawnRoot = spawnPoints
	_navigationService = navigationService
	_stageSnapshot = stageSnapshot

	_nearbyUnitIdBuffer.resize(_stageSnapshot.GetSlotCapacity())


func IndexSpawnPoints() -> String:
	_pointsByKey.clear()
	if _spawnRoot == null:
		return "스폰 지점 루트가 없습니다."
	for child: Node in _spawnRoot.get_children():
		if not child is Marker2D:
			continue
		var point: DefenseSpawnPoint = child as DefenseSpawnPoint
		if point == null or point.spawnPointKey < 0 or not point.global_position.is_finite():
			return "스폰 지점 %s의 Key와 위치를 확인하세요." % child.name
		if _pointsByKey.has(point.spawnPointKey):
			return "스폰 Key %d가 중복됩니다." % point.spawnPointKey
		_pointsByKey[point.spawnPointKey] = point
	return ""


func GetSpawnPoint(spawnPointKey: int) -> Marker2D:
	return _pointsByKey.get(spawnPointKey)


func FindNextCandidateIndex(center: Vector2, halfSize: int, startCandidateIndex: int) -> int:
	var candidateIndex: int = startCandidateIndex
	var attemptCount: int = 0

	while attemptCount < MAX_SPAWN_POSITION_ATTEMPTS:
		var position: Vector2 = GetSpawnPosition(center, halfSize, candidateIndex)

		if _CanSpawnAt(position, halfSize):
			return candidateIndex

		candidateIndex += 1
		attemptCount += 1

	return -1


func GetSpawnPosition(center: Vector2, halfSize: int, candidateIndex: int) -> Vector2:
	var spacing: int = _CalculateSpacing(halfSize)
	var gridOffset: Vector2i = _GetSquareSpiralOffset(candidateIndex)

	return center + Vector2(gridOffset) * spacing


func _CalculateSpacing(halfSize: int) -> int:
	return halfSize * 2 + SPAWN_POSITION_GAP


func _CanSpawnAt(position: Vector2, halfSize: int) -> bool:
	if not _navigationService.CanPlaceStatic(position, halfSize):
		return false

	var nearbyUnitCount: int = _stageSnapshot.FindUnitIdsInRect(
		position,
		Vector2(halfSize, halfSize),
		_nearbyUnitIdBuffer,
	)

	return nearbyUnitCount == 0


func _GetSquareSpiralOffset(index: int) -> Vector2i:
	if index <= 0:
		return Vector2i.ZERO

	var squareRoot: int = Math.CeilSquareRoot(index + 1)
	var ring: int = Math.CeilDivide(squareRoot - 1, 2)

	var sideLength: int = ring * 2
	var ringStartIndex: int = (ring * 2 - 1) * (ring * 2 - 1)

	var offset: int = index - ringStartIndex
	if offset < sideLength:
		return Vector2i(ring, -ring + 1 + offset)

	offset -= sideLength
	if offset < sideLength:
		return Vector2i(ring - 1 - offset, ring)

	offset -= sideLength
	if offset < sideLength:
		return Vector2i(-ring, ring - 1 - offset)

	offset -= sideLength
	return Vector2i(-ring + 1 + offset, -ring)
