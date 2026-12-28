class_name EventSystem
extends Node

var _eventCatalog: EventCatalog
var _hasFacilitySpace: Callable

var _random: RandomNumberGenerator

# =========================================================
# 초기화
# =========================================================


func Setup(eventCatalog: EventCatalog, hasFacilitySpace: Callable = Callable()) -> void:
	_hasFacilitySpace = hasFacilitySpace
	_eventCatalog = eventCatalog

	_random = RandomNumberGenerator.new()

	_random.randomize()

# =========================================================
# Turn 시작 Event 판정
# =========================================================


func ProcessTurnStart(
	campaign: CampaignState,
	settlement: SettlementState,
	story: StoryState,
	eventState: EventState,
	context: TurnContext,
) -> void:
	if (
		_eventCatalog == null or campaign == null or settlement == null
		or story == null or eventState == null or context == null
	):
		return

	# 한 턴에 한 번만 추첨한다. 같은 확률의 사건이 늘어도 발생 빈도는 유지된다.
	var roll := _random.randi_range(0, Math.RATIO_SCALE - 1)
	var candidates: Array[EventData] = []
	var pending := eventState.GetPendingEventIds()
	for eventData in _eventCatalog.events:
		if eventData == null or eventData.id == &"" or roll >= eventData.triggerChance:
			continue
		if eventData.id == eventState.GetActiveEventId() or pending.has(eventData.id):
			continue
		if eventState.IsCoolingDown(eventData.id):
			continue
		if eventData.oneShot and eventState.HasTriggeredOneShotEvent(eventData.id):
			continue
		if not MeetsConditions(eventData, campaign, settlement, story):
			continue

		if not candidates.is_empty():
			if eventData.priority < candidates[0].priority:
				continue
			if eventData.priority > candidates[0].priority:
				candidates.clear()
		candidates.append(eventData)

	# 동점은 테이블 순서와 무관하게 선택한다. 미선정 사건은 다음 턴에 재판정한다.
	var selected: EventData
	if not candidates.is_empty():
		selected = candidates[_random.randi_range(0, candidates.size() - 1)]
		context.triggeredEvents.append(selected.id)
	eventState.FinishTurnSelection(selected)

# =========================================================
# 발생 조건
# =========================================================


func MeetsConditions(
	eventData: EventData,
	campaign: CampaignState,
	settlement: SettlementState,
	story: StoryState,
) -> bool:
	var condition := eventData.condition

	if condition == null:
		return true

	# =====================================================
	# Cycle
	# =====================================================
	if (condition.minCycle > 0 and campaign.cycle < condition.minCycle):
		return false

	if campaign.currentTurn < condition.minTurn or settlement.stability > condition.maxStability:
		return false

	if (condition.maxCycle > 0 and campaign.cycle > condition.maxCycle):
		return false

	# =====================================================
	# StoryFlag
	# =====================================================
	for flag in condition.requiredStoryFlags:
		if not story.HasStoryFlag(flag):
			return false

	for flag in condition.excludedStoryFlags:
		if story.HasStoryFlag(flag):
			return false

	# =====================================================
	# Intel
	# =====================================================
	for intelId in condition.requiredIntelIds:
		if not story.HasIntel(intelId):
			return false

	# =====================================================
	# Facility
	# =====================================================
	for facilityId in condition.requiredFacilityIds:
		var facilityState := settlement.GetFacility(facilityId)

		if facilityState == null:
			return false

		if not facilityState.IsBuilt():
			return false

	if condition.availableFacilityId != &"":
		if not _hasFacilitySpace.is_valid():
			push_error("EventSystem: 시설 한도 조회가 필요합니다. %s" % eventData.id)
			return false
		return _hasFacilitySpace.call(settlement, condition.availableFacilityId)
	return true

# =========================================================
# Event 조회
# =========================================================


func GetEventData(eventId: StringName) -> EventData:
	if _eventCatalog == null:
		return null

	return _eventCatalog.GetEventData(eventId)
