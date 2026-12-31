class_name DefenseSpawnController
extends RefCounted

signal EnemiesSpawned(enemies: Array[Unit])

var _spawnPositionManager: DefenseSpawnPositionManager
var _enemyPoolManager: DefensePoolManager.EnemyPoolManager
var _enemyManager: DefenseEnemyManager
var _unitLifecycle: DefenseUnitLifecycle


func _init(
	spawnPositionManager: DefenseSpawnPositionManager,
	enemyPoolManager: DefensePoolManager.EnemyPoolManager,
	enemyManager: DefenseEnemyManager,
	unitLifecycle: DefenseUnitLifecycle,
) -> void:
	_spawnPositionManager = spawnPositionManager
	_enemyPoolManager = enemyPoolManager
	_enemyManager = enemyManager
	_unitLifecycle = unitLifecycle


func PrepareSchedule(entries: Array[DefenseSpawnData]) -> String:
	var error: String = DefenseStartData.DefenseBattleMapData.ValidateScale(entries)
	if not error.is_empty():
		return error
	error = _spawnPositionManager.IndexSpawnPoints()
	if not error.is_empty():
		return error

	var previousWave: int = 0
	for entry: DefenseSpawnData in entries:
		if entry.wave < 1 or entry.wave < previousWave:
			return "%dms · 웨이브 번호는 1 이상이며 시간순으로 감소할 수 없습니다." % entry.spawnTimeMs
		previousWave = entry.wave
		if _spawnPositionManager.GetSpawnPoint(entry.spawnPointKey) == null:
			return "웨이브 %d · 스폰 Key %d가 없습니다." % [entry.wave, entry.spawnPointKey]
		var data: CharacterData = GameDataManager.GetCharacterData(entry.characterKey)
		if data == null or data.characterType != CharacterType.ENEMY:
			return "웨이브 %d · 몬스터 Key %d를 확인하세요." % [entry.wave, entry.characterKey]
	return ""


func SpawnBatch(spawnPointKey: int, characterData: CharacterData, count: int) -> int:
	if count <= 0:
		return 0

	var spawnPoint: Marker2D = _spawnPositionManager.GetSpawnPoint(spawnPointKey)
	if spawnPoint == null:
		push_error("DefenseSpawnController: SpawnPoint를 찾을 수 없습니다. key: " + str(spawnPointKey))
		return 0

	if characterData == null:
		return 0

	var spawnedEnemies: Array[Unit] = []
	var nextCandidateIndex: int = 0

	for i: int in range(count):
		var enemy: Enemy = _enemyPoolManager.SpawnEnemy(characterData, spawnPoint.global_position)
		if enemy == null:
			push_error(
				"DefenseSpawnController: Enemy 생성에 실패했습니다. characterKey: "
				+ str(characterData.characterKey)
			)
			break

		var halfSize: int = enemy.GetHalfSize()
		var candidateIndex: int = _spawnPositionManager.FindNextCandidateIndex(
			spawnPoint.global_position,
			halfSize,
			nextCandidateIndex,
		)

		if candidateIndex < 0:
			_enemyPoolManager.Return(enemy)
			break

		nextCandidateIndex = candidateIndex + 1
		enemy.global_position = _spawnPositionManager.GetSpawnPosition(
			spawnPoint.global_position,
			halfSize,
			candidateIndex,
		)

		if not _unitLifecycle.RegisterUnit(enemy):
			_enemyPoolManager.Return(enemy)
			continue

		if not _enemyManager.AddEnemy(enemy, characterData):
			_unitLifecycle.ReturnToPool(enemy, _enemyPoolManager)
			continue

		spawnedEnemies.append(enemy)

	if not spawnedEnemies.is_empty():
		EnemiesSpawned.emit(spawnedEnemies)
	return spawnedEnemies.size()
