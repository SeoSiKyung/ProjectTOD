extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var town: SettlementState = _manager.GetSettlement()
	var preview: TurnContext = _manager.PreviewNextTurn()
	_overlay.Open(tr("마을 안정도"))
	_overlay.AddText(tr("현재 안정도 %d     ·     안정도 하한 %d") % [
		town.stability, preview.stats.stabilityMinimum
	], true)
	_overlay.AddText(tr("다음 턴 예상 안정도 %d     ·     변화 %+d") % [
		town.stability + preview.stabilityChange, preview.stabilityChange
	])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("아르덴 동상이 서 있는 동안 식량이 부족해도 안정도는 하한 아래로 떨어지지 않습니다."))
	if preview.foodShortage > 0:
		_overlay.AddText(tr("다음 턴에 식량이 %d개 부족합니다.") % preview.foodShortage)
