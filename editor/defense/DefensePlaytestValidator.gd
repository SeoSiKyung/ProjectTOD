extends RefCounted

const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const BattleMap = DefenseStartData.DefenseBattleMapData
const CommandPostPlacement = preload("res://editor/defense/DefenseCommandPostPlacement.gd")

var errorPoint := Vector2.INF


static func Prepare(data: DefenseMapData, start: DefenseStartData, size: Vector2) -> String:
	if data.terrain != null and data.terrain.navigation == null:
		return "Navigation을 먼저 베이킹하세요."
	# 수량에 비례하는 복사, 씬 생성, 배치 탐색 또는 전투 버퍼 할당보다 먼저 검사한다.
	var error: String = BattleMap.ValidateScale(data.waves)
	if not error.is_empty():
		return error

	var map := BattleMap.new()
	if data.terrain != null:
		map.background = data.terrain.texture
		map.navigation = data.terrain.navigation
	map.commandPostCell = data.commandPostCell
	for point: DefenseMapData.DefenseSpawnPointData in data.spawnPoints:
		if point.key < 0 or map.spawnPositions.has(point.key):
			return "스폰 위치 Key가 음수이거나 중복됩니다. (Key %d)" % point.key
		if not Rect2(Vector2.ZERO, size).has_point(point.position):
			return "스폰 위치가 맵 범위를 벗어났습니다. (Key %d)" % point.key
		map.spawnPositions[point.key] = point.position

	for wave: DefenseSpawnData in data.waves:
		if not map.spawnPositions.has(wave.spawnPointKey):
			return "웨이브에 지정한 스폰 위치가 없습니다. (Key %d)" % wave.spawnPointKey
		var enemy: CharacterData = GameDataManager.GetCharacterData(wave.characterKey)
		if enemy == null or enemy.characterType != CharacterType.ENEMY:
			return "유효한 몬스터가 아닙니다. (Key %d)" % wave.characterKey
		map.waves.append(DefenseSpawnData.new(
			wave.spawnTimeMs, wave.spawnPointKey, wave.characterKey, wave.count
		))
	start.battleMapData = map
	return ""


func CheckPlacement(start: DefenseStartData, manager: DefenseSceneManager) -> String:
	errorPoint = Vector2.INF
	var navigation: NavigationService = manager.PrepareNavigation()
	if navigation == null:
		return "맵의 Navigation 데이터를 초기화하지 못했습니다."
	var placement := CommandPostPlacement.new(navigation, start.commandPostKey)
	var cell: Vector2i = start.battleMapData.commandPostCell
	if not placement.CanPlace(cell):
		if placement.grid.IsValidCell(cell):
			errorPoint = placement.grid.CellToWorldCenter(cell)
		return "셀 %s에 지휘소를 배치할 수 없습니다." % cell
	var cpPosition: Vector2 = placement.grid.CellToWorldCenter(cell)
	var cpSize: int = placement.halfSize
	if not _HasAllyCell(navigation, placement.grid, cell):
		errorPoint = cpPosition
		return "지휘소 외에 아군 병력을 배치할 수 있는 셀이 없습니다."

	var snapshot := StageSnapshot.new(BattleMap.MAX_PER_TICK + 1)
	var positions := DefenseSpawnPositionManager.new(null, navigation, snapshot)
	var sizes: Dictionary[int, int] = {}
	var previousTick: int = -1
	for wave: DefenseSpawnData in start.battleMapData.waves:
		if not sizes.has(wave.characterKey):
			sizes[wave.characterKey] = _GetHalfSize(wave.characterKey)
		var halfSize: int = sizes[wave.characterKey]
		if halfSize <= 0:
			return "몬스터를 생성할 수 없습니다. (Key %d)" % wave.characterKey
		var tick: int = BattleMap.GetSpawnTick(wave.spawnTimeMs)
		if tick != previousTick:
			# 같은 틱의 다른 행도 이전 행의 후보 위치를 점유한 것으로 검사한다.
			previousTick = tick
			snapshot.Clear()
			snapshot.RegisterUnit(0, cpPosition, cpSize)

		var center: Vector2 = start.battleMapData.spawnPositions[wave.spawnPointKey]
		var enemy: CharacterData = GameDataManager.GetCharacterData(wave.characterKey)
		var label: String = "%dms · 스폰 Key %d · %s" % [
			wave.spawnTimeMs, wave.spawnPointKey, enemy.characterName
		]
		var next: int = 0
		for index: int in wave.count:
			var candidate: int = positions.FindNextCandidateIndex(center, halfSize, next)
			if candidate < 0:
				errorPoint = center
				return "%s\n배치 가능한 공간이 부족합니다. (%d/%d마리)\n스폰 위치를 이동하거나 등장 수량을 줄이세요." % [label, index, wave.count]
			var position: Vector2 = positions.GetSpawnPosition(center, halfSize, candidate)
			if not _CanReachAttackRange(navigation, position, halfSize, enemy.stats, cpPosition, cpSize):
				errorPoint = center
				return "%s\n%d번째 등장 위치에서 지휘소를 공격할 수 있는 곳까지 이동할 수 없습니다." % [label, index + 1]
			snapshot.RegisterUnit(snapshot.GetUnitCount(), position, halfSize)
			next = candidate + 1
	return ""


static func _HasAllyCell(navigation: NavigationService, grid: DefenseDeploymentGrid, cp: Vector2i) -> bool:
	var halfSize: int = DefenseDeploymentFlowController.DEPLOYMENT_TOWER_HALF_SIZE
	for y: int in grid.gridSize.y:
		for x: int in grid.gridSize.x:
			var cell := Vector2i(x, y)
			if cell != cp and navigation.CanPlaceStatic(grid.CellToWorldCenter(cell), halfSize):
				return true
	return false


static func _CanReachAttackRange(
	navigation: NavigationService, position: Vector2, halfSize: int,
	stats: CharacterStats, cpPosition: Vector2, cpSize: int,
) -> bool:
	# DefenseTargetSelector와 같은 외곽 거리로 스폰 즉시 공격 가능한 경우도 인정한다.
	var attackRange: int = stats.Get(CharacterStats.Type.ATK_RANGE)
	if attackRange < 0:
		return false
	var extent: Vector2 = Vector2.ONE * halfSize
	var cpExtent: Vector2 = Vector2.ONE * cpSize
	var limit: float = float(attackRange) * attackRange
	if Math.AabbDistanceSquared(position, extent, cpPosition, cpExtent) <= limit:
		return true
	if stats.Get(CharacterStats.Type.MOVE_SPEED) <= 0 or navigation.GetComponentId(position, halfSize) < 0:
		return false
	# MoveCommandProcessor처럼 몬스터가 속한 영역에서 접근할 수 있는 목적지로 보정한다.
	var target: Vector2 = navigation.GetNearestReachablePoint(cpPosition, halfSize, position)
	return Math.AabbDistanceSquared(target, extent, cpPosition, cpExtent) <= limit


static func _GetHalfSize(key: int) -> int:
	var unit: Unit = UnitFactory.Create(GameDataManager.GetCharacterData(key))
	if unit == null:
		return 0
	var halfSize: int = unit.GetHalfSize()
	unit.free()
	return halfSize
