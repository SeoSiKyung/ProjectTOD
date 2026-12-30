extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	var stats: DerivedStats = _manager.GetCurrentStats()
	var town: SettlementState = _manager.GetSettlement()
	_overlay.Open(tr(data.displayName))
	_overlay.AddText(tr("길드 지부 %d / %d     ·     건설 중 포함") % [
		_manager.GetFacilityGroupCount(data.groupId), data.groupMaxCount
	])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("지부 효과"), true)
	for effect: FacilityEffectData in data.GetEffectData(town.GetFacility(_facilityId).level).effects:
		match effect.type:
			FacilityEffectData.EffectType.TECHNOLOGY:
				_overlay.AddText(tr("기술력 %+d     ·     마을 기술력 %d") % [effect.value, stats.technology])
			FacilityEffectData.EffectType.GOLD_INCOME:
				_overlay.AddText(tr("금화 %+d / 턴     ·     마을 전체 %+d / 턴") % [effect.value, stats.goldIncome])
			FacilityEffectData.EffectType.IRON_INCOME:
				_overlay.AddText(tr("철광석 %+d / 턴     ·     마을 전체 %+d / 턴") % [effect.value, stats.ironIncome])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr(data.description))
