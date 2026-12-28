extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowProduction)


func _ShowProduction() -> void:
	var town: SettlementState = _manager.GetSettlement()
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	_overlay.ShowProduction(town, data, tr("석재"), town.stone,
		_manager.GetCurrentStats().stoneIncome, FacilityEffectData.EffectType.STONE_INCOME)
