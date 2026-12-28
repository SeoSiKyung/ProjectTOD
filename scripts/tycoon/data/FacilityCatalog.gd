class_name FacilityCatalog
extends Resource

const GUILD_GROUP: StringName = &"guild_branch"
const RECRUITMENT: StringName = &"mercenary_recruitment"
const TRADE: StringName = &"resource_trade"

const BLESSING: StringName = &"cycle_blessing"
const IMPERIAL_RESEARCH: StringName = &"imperial_research"
const BLESSING_COUNT: int = 3

class NamedEffect:
	var displayName: String
	var effect: FacilityEffectData


var blessings: Dictionary[StringName, NamedEffect] = {}
var imperialTechs: Dictionary[StringName, NamedEffect] = {}


class TavernOffer:
	var mercenary: MercenaryData
	var goldCost: int
	var minCycle: int
	var earlyIntelId: StringName
	var description: String


var tavernOffers: Dictionary[int, TavernOffer] = {}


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
