extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var town: SettlementState = _manager.GetSettlement()
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	var stats: DerivedStats = _manager.GetCurrentStats()
	_overlay.Open(tr(data.displayName))
	_overlay.AddText(tr("건설 조건과 현재 수치"), true)
	for rule: FacilityData.Requirement in data.requirements:
		match rule.kind:
			FacilityData.Requirement.Kind.FACILITY:
				var state: FacilityState = town.GetFacility(rule.targetId)
				var level: int = state.level if state != null and state.IsBuilt() else 0
				_overlay.AddText(tr("%s     ·     필요 Lv.%d     ·     현재 Lv.%d") % [
					tr(rule.label), rule.minimum, level
				])
			FacilityData.Requirement.Kind.TECHNOLOGY:
				_overlay.AddText(tr("기술력     ·     필요 %d     ·     현재 %d") % [rule.minimum, stats.technology])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("마을 보유 자원"), true)
	if _facilityId == &"battle_mage_academy":
		_overlay.AddText(tr("마법석 %d개     ·     턴당 생산량 %+d") % [town.magicStone, stats.magicStoneIncome])
	else:
		_overlay.AddText(tr("목재 %d     ·     석재 %d     ·     철광석 %d     ·     마법석 %d") % [
			town.wood, town.stone, town.iron, town.magicStone
		])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr(data.description))
