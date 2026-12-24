class_name TycoonInitialData
extends RefCounted

var amounts: Dictionary[StringName, int] = {}
var facilityLevels: Dictionary[StringName, int] = {}


func CreateSettlement() -> SettlementState:
	var state := SettlementState.new()
	for field in amounts:
		state.set(field, amounts[field])
	for id in facilityLevels:
		state.facilities.append(FacilityState.new(id, facilityLevels[id], FacilityState.Status.BUILT))
	return state
