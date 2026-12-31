class_name DefenseSpawnManager
extends RefCounted

signal EnemySpawnBatchRequested(spawnPointKey: int, characterKey: int, count: int)

var _spawnDataList: Array[DefenseSpawnData] = []
var _nextSpawnIndex: int = 0
var currentWave: int = 0


func Initialize(spawnDataList: Array[DefenseSpawnData]) -> void:
	_spawnDataList = spawnDataList
	_nextSpawnIndex = 0
	currentWave = 0


func Update(elapsedTimeMs: int) -> void:
	while _nextSpawnIndex < _spawnDataList.size():
		var spawnData: DefenseSpawnData = _spawnDataList[_nextSpawnIndex]
		if spawnData.spawnTimeMs > elapsedTimeMs:
			break

		currentWave = spawnData.wave
		_nextSpawnIndex += 1
		_SpawnGroup(spawnData)


func IsSpawnFinished() -> bool:
	return _nextSpawnIndex >= _spawnDataList.size()


func _SpawnGroup(spawnData: DefenseSpawnData) -> void:
	EnemySpawnBatchRequested.emit(spawnData.spawnPointKey, spawnData.characterKey, spawnData.count)
