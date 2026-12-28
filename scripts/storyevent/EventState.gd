class_name EventState
extends RefCounted

var _remainingCooldowns: Dictionary[String, int] = {}

var _activeEventId: StringName = &""

var _pendingEventIds: Array[StringName] = []

var _triggeredOneShotEventIds: Array[StringName] = []

# =========================================================
# Active Event
# =========================================================


func HasActiveEvent() -> bool:
	return _activeEventId != &""


func GetActiveEventId() -> StringName:
	return _activeEventId


func ActivateEvent(eventId: StringName) -> bool:
	if eventId == &"":
		return false

	if HasActiveEvent():
		return false

	_activeEventId = eventId

	return true


func CompleteActiveEvent() -> void:
	_activeEventId = &""

# =========================================================
# Pending Event
# =========================================================


func HasPendingEvents() -> bool:
	return not _pendingEventIds.is_empty()


func AddPendingEvent(eventId: StringName) -> void:
	if eventId == &"":
		return

	if not _pendingEventIds.has(eventId):
		_pendingEventIds.append(eventId)


func ActivateNextPendingEvent() -> StringName:
	if HasActiveEvent():
		return &""

	if _pendingEventIds.is_empty():
		return &""

	var eventId: StringName = (_pendingEventIds.pop_front())

	_activeEventId = eventId

	return eventId


func GetPendingEventIds() -> Array[StringName]:
	return _pendingEventIds.duplicate()

# =========================================================
# One Shot Event
# =========================================================


func HasTriggeredOneShotEvent(eventId: StringName) -> bool:
	return _triggeredOneShotEventIds.has(eventId)


func MarkOneShotTriggered(eventId: StringName) -> void:
	if eventId == &"":
		return

	if not _triggeredOneShotEventIds.has(eventId):
		_triggeredOneShotEventIds.append(eventId)


func GetTriggeredOneShotEventIds() -> Array[StringName]:
	return _triggeredOneShotEventIds.duplicate()


func IsCoolingDown(eventId: StringName) -> bool:
	return _remainingCooldowns.has(String(eventId))


# 이번 턴의 후보 판정이 끝난 뒤 기존 대기 시간을 차감한다.
func FinishTurnSelection(selected: EventData) -> void:
	for id: String in _remainingCooldowns.keys():
		_remainingCooldowns[id] -= 1
		if _remainingCooldowns[id] <= 0:
			_remainingCooldowns.erase(id)

	if selected == null:
		return
	if selected.oneShot:
		MarkOneShotTriggered(selected.id)
	elif selected.cooldownTurns > 0:
		_remainingCooldowns[String(selected.id)] = selected.cooldownTurns


func GetRemainingCooldowns() -> Dictionary[String, int]:
	return _remainingCooldowns.duplicate()

# =========================================================
# Load
#
# SaveData에서 복구할 때 사용.
# 외부에서 내부 Array를 직접 조작하지 않도록
# EventState가 자신의 상태 복원을 담당.
# =========================================================


func Restore(
	activeEventId: StringName,
	pendingEventIds: Array[StringName],
	triggeredOneShotEventIds: Array[StringName],
	remainingCooldowns: Dictionary[String, int] = {},
) -> void:
	_remainingCooldowns = remainingCooldowns.duplicate()
	_activeEventId = activeEventId

	_pendingEventIds = (pendingEventIds.duplicate())

	_triggeredOneShotEventIds = (triggeredOneShotEventIds.duplicate())
