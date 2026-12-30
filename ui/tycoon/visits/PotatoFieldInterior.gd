extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var town: SettlementState = _manager.GetSettlement()
	var preview: TurnContext = _manager.PreviewNextTurn()
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	var production: int = 0
	for effect: FacilityEffectData in data.GetEffectData(town.GetFacility(_facilityId).level).effects:
		if effect.type == FacilityEffectData.EffectType.FOOD_DELTA:
			production += effect.value
	var change: int = preview.producedFood - preview.foodConsumption
	_overlay.Open(tr("감자밭 수확 현황"))
	_overlay.AddText(tr("감자밭 생산량     ·     식량 %+d / 턴") % production, true)
	_overlay.AddText(tr("마을 전체 생산량 %d     ·     주민 소비량 %d") % [
		preview.producedFood, preview.foodConsumption
	])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("보유 식량 %d     ·     다음 턴 예상 식량 %d     ·     순변화 %+d") % [
		town.food, town.food + change, change
	])
	if preview.foodShortage > 0:
		_overlay.AddText(tr("식량 %d개 부족     ·     안정도 변화 %+d") % [
			preview.foodShortage, preview.stabilityChange
		])
