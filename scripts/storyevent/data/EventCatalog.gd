class_name EventCatalog
extends Resource

class Resident:
	var id: StringName
	var facility: FacilityData
	var displayName: String
	var greeting: String
	var topics: Array[EventData] = []


var residents: Dictionary[StringName, Resident] = {}
var dialogues: Dictionary[StringName, EventData] = {}
var intelNames: Dictionary[StringName, String] = {}
var intelDescriptions: Dictionary[StringName, String] = {}

# 턴 시작 추첨에는 자동 사건만 포함한다.
@export var events: Array[EventData] = []


func GetEventData(eventId: StringName) -> EventData:
	for eventData in events:
		if eventData == null:
			continue

		if eventData.id == eventId:
			return eventData

	# 이전 세이브에서 대화로 이전한 사건이 진행 중일 수 있다.
	return dialogues.get(eventId)
