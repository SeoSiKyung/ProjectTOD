extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var catalog: FacilityCatalog = GameDataManager.GetFacilityCatalog()
	var campaign: CampaignState = _manager.GetCampaign()
	match catalog.GetFacilityData(_facilityId).interactionId:
		FacilityCatalog.BLESSING:
			_ShowBlessings(catalog, campaign)
		FacilityCatalog.IMPERIAL_RESEARCH:
			_ShowResearch(catalog, campaign)


func _ShowBlessings(catalog: FacilityCatalog, campaign: CampaignState) -> void:
	_overlay.Open(tr("교회의 축복     ·     %d사이클") % campaign.cycle)
	var active: FacilityCatalog.NamedEffect = catalog.blessings.get(campaign.activeBlessing)
	if active != null:
		_overlay.AddText(_EffectText(active), true)
		_overlay.AddText(tr("이번 사이클이 끝날 때까지 적용됩니다."))
	elif _manager.HasPendingBlessing():
		_overlay.AddText(tr("사이클 시작 창에서 축복을 선택하세요."))
	else:
		_overlay.AddText(tr("다음 사이클부터 축복을 받을 수 있습니다."))
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("축복 목록"), true)
	_overlay.AddText(tr("사이클이 시작되면 무작위로 제시되는 %d가지 중 하나를 선택합니다.") % FacilityCatalog.BLESSING_COUNT)
	for id: StringName in catalog.blessings:
		var line: String = _EffectText(catalog.blessings[id])
		if id == campaign.activeBlessing:
			line += tr("     ·     적용 중")
		_overlay.AddText(line)


func _ShowResearch(catalog: FacilityCatalog, campaign: CampaignState) -> void:
	var restored: Array[StringName] = []
	var remaining: Array[StringName] = []
	for id: StringName in catalog.imperialTechs:
		if campaign.restoredTechs.has(id):
			restored.append(id)
		else:
			remaining.append(id)
	_overlay.Open(tr("제국 기술 복원     ·     %d / %d") % [restored.size(), catalog.imperialTechs.size()])
	if remaining.is_empty():
		_overlay.AddText(tr("모든 제국 기술을 복원했습니다."), true)
	else:
		_overlay.AddText(tr("사이클이 시작될 때마다 남은 기술 중 하나를 무작위로 복원합니다."))
	if not restored.is_empty():
		_overlay.AddText(tr("복원한 기술은 이번 회차가 끝날 때까지 유지됩니다."))
		_overlay.AddEntry(HSeparator.new())
		_overlay.AddText(tr("복원 기록"), true)
		restored.sort_custom(func(a: StringName, b: StringName) -> bool:
			return campaign.restoredTechs[a] > campaign.restoredTechs[b])
		for id in restored:
			_overlay.AddText(tr("%d사이클     ·     %s") % [
				campaign.restoredTechs[id], _EffectText(catalog.imperialTechs[id])
			])
	else:
		_overlay.AddText(tr("첫 기술은 다음 사이클에 복원됩니다."))
	if not remaining.is_empty():
		_overlay.AddEntry(HSeparator.new())
		_overlay.AddText(tr("미복원 기술"), true)
		for id in remaining:
			_overlay.AddText(_EffectText(catalog.imperialTechs[id]))


func _EffectText(entry: FacilityCatalog.NamedEffect) -> String:
	return "%s     ·     %s %+d" % [
		tr(entry.displayName), tr(BuildPanel.EFFECT_NAMES[entry.effect.type]), entry.effect.value
	]

