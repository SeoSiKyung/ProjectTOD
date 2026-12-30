extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowWorkshop)


func _ShowWorkshop() -> void:
	var town: SettlementState = _manager.GetSettlement()
	var stats: DerivedStats = _manager.GetCurrentStats()
	_overlay.Open(tr("연금공방     ·     작업 현황"))
	_overlay.AddText(tr("마을 보유 자원"), true)
	_overlay.AddText(tr("마법석 %d개     ·     턴당 생산량 %+d") % [town.magicStone, stats.magicStoneIncome])
	_overlay.AddText(tr("금화 %d     ·     식량 %d     ·     목재 %d     ·     석재 %d     ·     철광석 %d") % [
		town.gold, town.food, town.wood, town.stone, town.iron
	])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("연금술 제작     ·     준비 중"), true)
	_overlay.AddText(tr("출정용 포션과 연금술사 전용 장비 제작은 추후 지원됩니다."))
