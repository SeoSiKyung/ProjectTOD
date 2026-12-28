extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowProduction)


func _ShowProduction() -> void:
	var town: SettlementState = _manager.GetSettlement()
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	_overlay.ShowProduction(town, data, tr("마법석"), town.magicStone,
		_manager.GetCurrentStats().magicStoneIncome, FacilityEffectData.EffectType.MAGIC_STONE_INCOME)
