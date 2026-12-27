class_name FacilityCatalog
extends Resource

const TRADE: StringName = &"resource_trade"

class TradeRate:
	var displayName: String
	var sellValue: int
	var buyValue: int


var tradeRates: Dictionary[StringName, TradeRate] = {}

@export var facilities: Array[FacilityData] = []


func GetFacilityData(facilityId: StringName) -> FacilityData:
	for facilityData in facilities:
		if facilityData == null:
			continue

		if facilityData.id == facilityId:
			return facilityData

	return null
