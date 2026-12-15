class_name DefenseStartData
extends RefCounted

const DefenseBattleMapData = preload("res://scripts/gameflow/defense/DefenseBattleMapData.gd")

var battleMapData: DefenseBattleMapData
var cycle: int = 0
var population: int = 0

var commandPostKey: int = 20000

# characterKey -> 보유 수량, MACHINE + TRAP
var installableCountByCharacterKey: Dictionary[int, int] = { }

var availableMercenaryKeys: Array[int] = []


static func CreateStandalone() -> DefenseStartData:
	var data := DefenseStartData.new()
	data.cycle = 1
	data.population = 100
	for key: int in [500, 501, 750, 751]:
		data.installableCountByCharacterKey[key] = 2
	data.availableMercenaryKeys = [0, 1, 2]
	return data
