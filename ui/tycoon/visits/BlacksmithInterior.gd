extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowForge)


func _ShowForge() -> void:
	var town: SettlementState = _manager.GetSettlement()
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	_overlay.Open(tr("대장간     ·     작업 현황"))
	_overlay.AddText(tr("마을 기술력 %d") % _manager.GetCurrentStats().technology, true)
	for effect: FacilityEffectData in data.baseData.effects:
		if effect.type == FacilityEffectData.EffectType.TECHNOLOGY:
			_overlay.AddText(tr("대장간 건설 효과     ·     기술력 %+d") % effect.value)
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("마을 보유 재료"), true)
	_overlay.AddText(tr("철광석 %d     ·     목재 %d     ·     마법석 %d") % [town.iron, town.wood, town.magicStone])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("전용 장비 제작     ·     준비 중"), true)
	_overlay.AddText(tr("전사와 궁수의 전용 장비 제작은 추후 지원됩니다."))
