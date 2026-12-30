extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var campaign: CampaignState = _manager.GetCampaign()
	_overlay.Open(tr("영주관     ·     출정 준비"))
	_overlay.AddText(tr("%d 사이클     ·     %d / %d 턴     ·     남은 턴 %d") % [
		campaign.cycle, campaign.currentTurn, campaign.cycleTurnLimit, campaign.GetRemainingTurns()
	], true)
	_overlay.AddText(tr("영입한 용병 %d명     ·     보유 식량 %d") % [
		campaign.recruitedMercenaryKeys.size(), _manager.GetSettlement().food
	])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("해금된 지역"), true)
	if campaign.unlockedRegions.is_empty():
		_overlay.AddText(tr("아직 해금된 지역이 없습니다."))
	for regionId: StringName in campaign.unlockedRegions:
		_overlay.AddText(tr(String(regionId)))
	_overlay.AddText(tr("현재 출정 기능은 준비 중입니다."))
