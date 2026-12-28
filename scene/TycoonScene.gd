class_name TycoonScene
extends Node

# =========================================================
# Runtime
# =========================================================

var _tycoonSceneManager: TycoonSceneManager

# =========================================================
# UI
# =========================================================

@onready var _eventPopup: EventPopup = ($UI/UIRoot/EventPopup)
const FacilityVisitPanel = preload("res://ui/tycoon/visits/FacilityVisitPanel.gd")
@onready var _visitPanel: FacilityVisitPanel = $UI/UIRoot/FacilityVisitPanel
@onready var _buildPanel: BuildPanel = $UI/UIRoot/BuildPanel
var _buildIds: Array[StringName] = []
@onready var _hud: TycoonHUD = $UI/UIRoot/HUD

# =========================================================
# Lifecycle
# =========================================================


func _ready() -> void:
	if (GameDataManager.GetFacilityCatalog() == null or GameDataManager.GetTycoonEvents() == null
			or GameState.settlement == null):
		push_error("TycoonScene: 시설, 이벤트 및 초기 마을 데이터를 확인하세요.")
		$UI/UIRoot.hide()
		return
	_CreateTycoonSceneManager()

	_ConnectManagerSignals()

	_ConnectUISignals()

	_StartOrRestoreTycoon()
	_RefreshHUDData()
	_RefreshActions()

# =========================================================
# SceneManager Setup
# =========================================================


func _CreateTycoonSceneManager() -> void:
	_tycoonSceneManager = TycoonSceneManager.new()

	add_child(_tycoonSceneManager)

	_tycoonSceneManager.Setup(
		GameState.campaign,
		GameState.settlement,
		GameState.story,
		GameState.event,
		GameDataManager.GetFacilityCatalog(),
		GameDataManager.GetTycoonEvents(),
	)

# =========================================================
# Signal 연결
# =========================================================


func _ConnectManagerSignals() -> void:
	_tycoonSceneManager.SettlementChanged.connect(_RefreshHUDData)
	_tycoonSceneManager.BlessingRequested.connect(_ShowBlessings)
	_tycoonSceneManager.DefenseRequested.connect(_OnDefenseRequested)
	_tycoonSceneManager.OffenseRequested.connect(_OnOffenseRequested)
	_tycoonSceneManager.OffenseFinished.connect(_OnOffenseFinished)
	if not _tycoonSceneManager.EventRequested.is_connected(_OnEventRequested):
		_tycoonSceneManager.EventRequested.connect(_OnEventRequested)

	if not _tycoonSceneManager.EventResolved.is_connected(_OnEventResolved):
		_tycoonSceneManager.EventResolved.connect(_OnEventResolved)


func _ConnectUISignals() -> void:
	_visitPanel.Initialize(_tycoonSceneManager, GameDataManager.GetTycoonEvents())
	_visitPanel.visibility_changed.connect(_RefreshActions)
	_hud.VisitRequested.connect(_OpenVisit)
	_buildPanel.VisitRequested.connect(_OpenVisit)
	_hud.DetailsRequested.connect(_OnDetailsRequested)
	_hud.BuildMenuRequested.connect(_OnBuildMenuRequested)
	_buildPanel.BuildRequested.connect(_OnBuildRequested)
	_buildPanel.UpgradeRequested.connect(_OnUpgradeRequested)
	_buildPanel.SelectionChanged.connect(_RefreshBuildPanel)
	_buildPanel.tradePanel.Setup(GameDataManager.GetFacilityCatalog().tradeRates)
	_buildPanel.tradePanel.PreviewRequested.connect(_OnTradePreview)
	_buildPanel.tradePanel.TradeRequested.connect(_OnTradeRequested)
	for data in GameDataManager.GetFacilityCatalog().facilities:
		if data != null and data.id != &"" and data.IsPlayerBuildable() and not _buildIds.has(data.id):
			_buildIds.append(data.id)
			_buildPanel.AddFacility(data)

	_hud.EndTurnRequested.connect(_OnEndTurnRequested)
	_eventPopup.visibility_changed.connect(_RefreshActions)
	if not _eventPopup.ChoiceSelected.is_connected(_OnEventChoiceSelected):
		_eventPopup.ChoiceSelected.connect(_OnEventChoiceSelected)

	if not _eventPopup.ContinueRequested.is_connected(_OnEventContinueRequested):
		_eventPopup.ContinueRequested.connect(_OnEventContinueRequested)

# =========================================================
# Tycoon 시작 / Load 복구
# =========================================================


func _StartOrRestoreTycoon() -> void:
	if _tycoonSceneManager.HasPendingBlessing():
		_ShowBlessings()
		return

	# =====================================================
	# Save에서 Active Event가 복구된 경우
	#
	# EventState에 저장되어 있던 Event를
	# EventRequested Signal로 다시 보내 UI에 표시.
	# =====================================================
	if GameState.event.HasActiveEvent():
		var requested: bool = (_tycoonSceneManager.RequestActiveEvent())

		if not requested:
			push_warning("TycoonScene: 저장된 Active Event 표시 실패")

		return

	# =====================================================
	if _tycoonSceneManager.HasPendingEvents() and _tycoonSceneManager.RequestNextPendingEvent():
		return

	# =====================================================
	# 임시 새 게임 진입 코드
	#
	# 아직 실제 Campaign/GameFlow의 Scene 진입 연결을
	# 완성하지 않았기 때문에 새 게임이면 Cycle 1을 시작.
	#
	# 나중에 GameFlow 연결 시 이 부분은 제거/교체.
	# =====================================================
	if (GameState.campaign.currentTurn == 0 and GameState.campaign.cycleTurnLimit == 0):
		var started: bool = (_tycoonSceneManager.StartCycle(5))

		if not started:
			push_warning("TycoonScene: Cycle 시작 실패")

# =========================================================
# SceneManager -> UI
# =========================================================

func _RefreshHUDData() -> void:
	_hud.ShowVisitNotice(_tycoonSceneManager.HasNewDialogue())
	_hud.Refresh(
		_tycoonSceneManager.GetCampaign(),
		_tycoonSceneManager.GetSettlement(),
		_tycoonSceneManager.PreviewNextTurn(),
		_tycoonSceneManager.GetMaxPopulation(),
		_ActiveBlessingText(),
		_LatestTechText()
	)
	if _buildPanel.visible:
		_RefreshBuildPanel()


func _CanUseHUD() -> bool:
	return (
		_tycoonSceneManager.GetCampaign().currentPhase == CampaignState.Phase.TYCOON
		and not _tycoonSceneManager.HasPendingBlessing()
		and not _tycoonSceneManager.GetEventState().HasActiveEvent()
		and not _eventPopup.visible
		and not _visitPanel.visible
	)


func _RefreshActions() -> void:
	var enabled := _CanUseHUD()
	_hud.SetActionsEnabled(enabled)
	if not enabled:
		_buildPanel.hide()


func _RefreshBuildPanel() -> void:
	var settlement := _tycoonSceneManager.GetSettlement()
	_buildPanel.blessingText = _ActiveBlessingText()
	_RefreshResearchDetails()
	for id in _buildIds:
		var state := settlement.GetFacility(id)
		var built := state != null and state.IsBuilt()
		var check := _tycoonSceneManager.CheckUpgrade(id) if built else _tycoonSceneManager.CheckBuild(id)
		_buildPanel.Refresh(check, state, settlement.GetConstructionTask(id))
		var available := built and not _tycoonSceneManager.GetResidents(id).is_empty()
		_buildPanel.RefreshVisit(id, available, available and _tycoonSceneManager.HasNewDialogue(id))
	_buildPanel.RefreshList(
		_tycoonSceneManager.GetFunctionalFacilityCount(),
		_tycoonSceneManager.GetFacilityGroupCount(FacilityCatalog.GUILD_GROUP)
	)


func _OpenVisit(facilityId: StringName = &"") -> void:
	if _CanUseHUD() and not _tycoonSceneManager.HasPendingEvents():
		_visitPanel.Open(facilityId)


func _OnDetailsRequested() -> void:
	if _CanUseHUD():
		_buildPanel.hide()
		_hud.ShowDetails()


func _OnBuildMenuRequested() -> void:
	if not _CanUseHUD():
		return
	_buildPanel.visible = not _buildPanel.visible
	if _buildPanel.visible:
		_RefreshBuildPanel()


func _OnTradePreview(id: StringName, source: StringName, target: StringName, amount: int) -> void:
	_buildPanel.tradePanel.ShowQuote(_tycoonSceneManager.CheckTrade(id, source, target, amount))


func _OnTradeRequested(id: StringName, source: StringName, target: StringName, amount: int) -> void:
	if not _buildPanel.tradePanel.is_visible_in_tree() or not _CanUseHUD():
		return
	_buildPanel.tradePanel.ShowResult(_tycoonSceneManager.RequestTrade(id, source, target, amount))


func _OnBuildRequested(facilityId: StringName) -> void:
	if not _buildPanel.visible or not _CanUseHUD():
		return
	# 성공 시 SettlementChanged가 HUD와 목록을 함께 갱신한다.
	if not _tycoonSceneManager.RequestBuild(facilityId):
		_RefreshBuildPanel()


func _OnUpgradeRequested(facilityId: StringName) -> void:
	if not _buildPanel.visible or not _CanUseHUD():
		return
	if not _tycoonSceneManager.RequestUpgrade(facilityId):
		_RefreshBuildPanel()


func _OnDefenseRequested(_startData: DefenseStartData) -> void:
	_RefreshActions()


func _OnOffenseRequested(_startData: OffenseStartData) -> void:
	# Offense 내부 턴 진행은 SettlementChanged를 생략하므로 여기서 데이터 동기화.
	_RefreshHUDData()
	_RefreshActions()


func _OnOffenseFinished(_result: OffenseResult) -> void:
	if _tycoonSceneManager.HasPendingEvents():
		_tycoonSceneManager.RequestNextPendingEvent()
	_RefreshActions()


func _OnEndTurnRequested() -> void:
	if not _CanUseHUD():
		return
	# 마지막 턴에서는 false를 반환하면서 DefenseRequested를 보내므로 오류로 취급하지 않음.
	_tycoonSceneManager.EndTurn()


func _EffectText(entry: FacilityCatalog.NamedEffect) -> String:
	if entry == null:
		return ""
	return "%s   ·   %s +%d" % [
		tr(entry.displayName), tr(BuildPanel.EFFECT_NAMES[entry.effect.type]), entry.effect.value
	]


func _BlessingText(id: StringName) -> String:
	return _EffectText(GameDataManager.GetFacilityCatalog().blessings.get(id))


func _LatestTechText() -> String:
	var campaign: CampaignState = _tycoonSceneManager.GetCampaign()
	for id: StringName in campaign.restoredTechs:
		if campaign.restoredTechs[id] == campaign.cycle:
			return _EffectText(GameDataManager.GetFacilityCatalog().imperialTechs.get(id))
	return ""


func _RefreshResearchDetails() -> void:
	var campaign: CampaignState = _tycoonSceneManager.GetCampaign()
	var catalog: FacilityCatalog = GameDataManager.GetFacilityCatalog()
	var restored: PackedStringArray = []
	var remaining: PackedStringArray = []
	for id: StringName in catalog.imperialTechs:
		var description: String = _EffectText(catalog.imperialTechs[id])
		if campaign.restoredTechs.has(id):
			restored.append(tr("%d사이클  ·  %s") % [campaign.restoredTechs[id], description])
		else:
			remaining.append(description)
	_buildPanel.SetResearchDetails(restored, remaining)


func _ActiveBlessingText() -> String:
	var id: StringName = _tycoonSceneManager.GetCampaign().activeBlessing
	return _BlessingText(id) if id != &"" else ""


func _ShowBlessings() -> void:
	# 선택창만 재사용한다. 축복을 일반 스토리 이벤트로 등록하지 않는다.
	var popup: EventData = EventData.new()
	var campaign: CampaignState = _tycoonSceneManager.GetCampaign()
	popup.displayName = tr("교회의 축복")
	popup.description = tr("제%d사이클에 받을 축복을 하나 선택하세요. 첫 턴부터 적용됩니다.") % campaign.cycle
	var tech: String = _LatestTechText()
	if not tech.is_empty():
		popup.description += "\n" + tr("제국 기술 복원   ·   %s") % tech
	for id: StringName in campaign.blessingChoices:
		var choice: EventChoiceData = EventChoiceData.new()
		choice.id = id
		choice.displayText = _BlessingText(id)
		popup.choices.append(choice)
	_eventPopup.ShowEvent(popup)
	_RefreshHUDData()


func _OnEventRequested(eventData: EventData) -> void:
	if eventData == null:
		return

	# 지원과 건설 해금을 비교할 수 있도록 현재 테이블의 완공 효과를 함께 표시한다.
	if eventData.condition != null and eventData.condition.availableFacilityId != &"":
		var facility: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(eventData.condition.availableFacilityId)
		if facility != null and facility.GetBuildData() != null:
			var preview: EventData = eventData.duplicate() as EventData
			preview.description += "\n\n" + tr("지부 완공 효과   ·   %s") % _buildPanel.FormatEffects(facility.GetBuildData())
			_eventPopup.ShowEvent(preview)
			return
	_eventPopup.ShowEvent(eventData)


func _OnEventResolved(_eventData: EventData, choiceData: EventChoiceData) -> void:
	if choiceData == null:
		return

	_eventPopup.ShowResult(choiceData)

# =========================================================
# UI -> SceneManager
# =========================================================


func _OnEventChoiceSelected(choiceId: StringName) -> void:
	if _tycoonSceneManager.HasPendingBlessing():
		# 선택 직후 1턴 이벤트가 같은 창을 사용할 수 있다.
		_eventPopup.Close()
		if not _tycoonSceneManager.ChooseBlessing(choiceId):
			_ShowBlessings()
		_RefreshActions()
		return
	var resolved: bool = (_tycoonSceneManager.ResolveActiveEvent(choiceId))

	if not resolved:
		push_warning("TycoonScene: Event 선택 처리 실패: " + String(choiceId))


func _OnEventContinueRequested() -> void:
	# =====================================================
	# Pending Event가 있다면 다음 Event 표시
	# =====================================================
	if _tycoonSceneManager.HasPendingEvents():
		var requested: bool = (_tycoonSceneManager.RequestNextPendingEvent())

		if requested:
			return

	# =====================================================
	# 더 이상 Event가 없으면 Popup 종료
	# =====================================================
	_eventPopup.Close()
