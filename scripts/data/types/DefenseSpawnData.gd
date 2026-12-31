class_name DefenseSpawnData
extends RefCounted

var wave: int
var spawnTimeMs: int
var spawnPointKey: int
var characterKey: int
var count: int


func _init(pSpawnTimeMs: int, pSpawnPointKey: int, pCharacterKey: int, pCount: int, pWave: int = 1) -> void:
	wave = pWave
	spawnTimeMs = pSpawnTimeMs
	spawnPointKey = pSpawnPointKey
	characterKey = pCharacterKey
	count = pCount
