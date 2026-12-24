class_name BuildCheckResult
extends RefCounted

enum Reason {
	NONE,
	NOT_READY,
	INVALID_PHASE,
	INVALID_FACILITY,
	NOT_BUILDABLE,
	ALREADY_EXISTS,
	NOT_UPGRADABLE,
	NOT_BUILT,
	UNDER_CONSTRUCTION,
	MAX_LEVEL,
	MISSING_LEVEL_DATA,
	INSUFFICIENT_RESOURCES,
	FUNCTIONAL_LIMIT,
	GROUP_LIMIT,
	REQUIREMENT_NOT_MET,
}

class MissingRequirement:
	var kind: FacilityData.Requirement.Kind
	var label: String
	var minimum: int
	var current: int


var missing: Array[MissingRequirement] = []
var facilityId: StringName
var reason: Reason
var allowed: bool:
	get:
		return reason == Reason.NONE

var targetLevel: int = 0
var constructionTurns: int = 0
var goldCost: int = 0
var foodCost: int = 0
var woodCost: int = 0
var stoneCost: int = 0
var ironCost: int = 0
var magicStoneCost: int = 0


func _init(id: StringName, failure: Reason = Reason.NONE) -> void:
	facilityId = id
	reason = failure


# 원본 Resource를 노출하지 않고 표시할 값만 복사한다.
func SetLevelData(level: int, data: FacilityLevelData) -> void:
	targetLevel = level
	constructionTurns = data.constructionTurns
	goldCost = data.goldCost
	foodCost = data.foodCost
	woodCost = data.woodCost
	stoneCost = data.stoneCost
	ironCost = data.ironCost
	magicStoneCost = data.magicStoneCost
