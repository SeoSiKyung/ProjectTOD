extends Node

var campaign: CampaignState
var settlement: SettlementState
var story: StoryState
var event: EventState


func _ready() -> void:
	if (campaign == null or settlement == null or story == null or event == null):
		StartNewGame()


func StartNewGame() -> void:
	var initial := GameDataManager.CreateInitialSettlement()
	if initial == null:
		return
	campaign = CampaignState.new()
	settlement = initial
	story = StoryState.new()
	event = EventState.new()


# =========================================================
# 저장 데이터에서 복원된 State 장착
# =========================================================


func LoadGame(
	campaignState: CampaignState,
	settlementState: SettlementState,
	storyState: StoryState,
	eventState: EventState,
) -> void:
	campaign = campaignState
	settlement = settlementState
	story = storyState
	event = eventState


func ResetGame() -> void:
	StartNewGame()
