extends Node

@onready var _eventPopup: EventPopup = ($"../UI/UIRoot/EventPopup")


func _ready() -> void:
	call_deferred("_ShowTestEvent")


func _ShowTestEvent() -> void:
	var catalog: EventCatalog = GameDataManager.GetTycoonEvents()
	if catalog == null:
		push_error("TestNode: 이벤트 테이블을 확인하세요.")
		return
	var eventData: EventData = catalog.GetEventData(&"tavern_rumor")

	if eventData == null:
		push_error("TestNode: tavern_rumor를 찾지 못했습니다.")

		return

	if _eventPopup == null:
		push_error("TestNode: EventPopup을 찾지 못했습니다.")

		return

	_eventPopup.ShowEvent(eventData)
