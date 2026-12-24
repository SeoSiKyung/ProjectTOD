class_name GameFlowController
extends Node

signal OffenseSceneRequested(startData: OffenseStartData)

signal DefenseSceneRequested(startData: DefenseStartData)

signal TycoonReturnRequested()

signal NextCycleRequested(cycle: int)

signal GameOverRequested(result: DefenseResult)

signal CampaignCompleted()

var _campaign: CampaignState
var _campaignData: CampaignData

var _tycoonSceneManager: TycoonSceneManager

# =========================================================
# 초기화
# =========================================================


func Setup(
	campaign: CampaignState,
	tycoonSceneManager: TycoonSceneManager,
	campaignData: CampaignData,
) -> void:
	_campaign = campaign
	_tycoonSceneManager = tycoonSceneManager
	_campaignData = campaignData

	_ConnectSignals()


func _ConnectSignals() -> void:
	if _tycoonSceneManager == null:
		return

	var offenseCallable := Callable(self, "_OnOffenseRequested")

	if not _tycoonSceneManager.OffenseRequested.is_connected(offenseCallable):
		_tycoonSceneManager.OffenseRequested.connect(offenseCallable)

	var defenseCallable := Callable(self, "_OnDefenseRequested")

	if not _tycoonSceneManager.DefenseRequested.is_connected(defenseCallable):
		_tycoonSceneManager.DefenseRequested.connect(defenseCallable)

# =========================================================
# Cycle
# =========================================================


func StartCurrentCycle() -> bool:
	return _tycoonSceneManager != null and _tycoonSceneManager.StartCurrentCycle(_campaignData)

# =========================================================
# Tycoon → 다른 Phase
# =========================================================


func _OnOffenseRequested(startData: OffenseStartData) -> void:
	OffenseSceneRequested.emit(startData)


func _OnDefenseRequested(startData: DefenseStartData) -> void:
	DefenseSceneRequested.emit(startData)

# =========================================================
# Offense → Tycoon
# =========================================================


func SubmitOffenseResult(result: OffenseResult) -> bool:
	if (_campaign == null or _tycoonSceneManager == null):
		return false

	if result == null:
		push_warning("GameFlowController: OffenseResult가 없습니다.")
		return false

	if (_campaign.currentPhase != CampaignState.Phase.OFFENSE):
		push_warning("GameFlowController: 현재 Offense Phase가 아닙니다.")
		return false

	_tycoonSceneManager.ApplyOffenseResult(result)

	TycoonReturnRequested.emit()

	return true

# =========================================================
# Defense 결과
# =========================================================


func SubmitDefenseResult(result: DefenseResult) -> bool:
	if (_campaign == null or _campaignData == null or _tycoonSceneManager == null):
		return false

	if result == null:
		push_warning("GameFlowController: DefenseResult가 없습니다.")
		return false

	if (_campaign.currentPhase != CampaignState.Phase.DEFENSE):
		push_warning("GameFlowController: 현재 Defense Phase가 아닙니다.")
		return false

	_tycoonSceneManager.ApplyDefenseResult(result)

	# =====================================================
	# Defense 패배
	# =====================================================
	if not result.isVictory:
		GameOverRequested.emit(result)

		return true

	var nextCycleData := _campaignData.GetCycleData(_campaign.cycle + 1)
	if nextCycleData == null:
		CampaignCompleted.emit()
		return true

	if not _tycoonSceneManager.StartNextCycle(nextCycleData):
		push_error("GameFlowController: 다음 Cycle 시작에 실패했습니다.")
		return false

	NextCycleRequested.emit(_campaign.cycle)
	return true
