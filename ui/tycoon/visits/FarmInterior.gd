extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowProduction)


func _ShowProduction() -> void:
	var town: SettlementState = _manager.GetSettlement()
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	var preview: TurnContext = _manager.PreviewNextTurn()
	var change: int = preview.producedFood - preview.foodConsumption
	_overlay.Open(tr("식량 수급 현황     ·     농지 Lv.%d") % town.GetFacility(_facilityId).level)
	_overlay.AddText(tr("보유 식량 %d     ·     마을 생산량 %+d     ·     주민 소비량 %d") % [
		town.food, preview.producedFood, preview.foodConsumption
	])
	_overlay.AddText(tr("다음 턴 예상 식량 %d개     ·     순변화 %+d") % [town.food + change, change])
	if preview.foodShortage > 0:
		_overlay.AddText(tr("식량 %d개 부족     ·     안정도 변화 %+d") % [preview.foodShortage, preview.stabilityChange])
	_overlay.AddProductionLevels(town, data, tr("식량"), FacilityEffectData.EffectType.FOOD_DELTA)
