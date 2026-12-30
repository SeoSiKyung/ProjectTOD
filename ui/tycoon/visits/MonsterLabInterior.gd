extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var campaign: CampaignState = _manager.GetCampaign()
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	_overlay.Open(tr("마물 연구 기록"))
	_overlay.AddText(tr("%d 사이클     ·     %d / %d 턴") % [
		campaign.cycle, campaign.currentTurn, campaign.cycleTurnLimit
	], true)
	_overlay.AddText(tr("누적 방어 성공 %d회") % campaign.defenseWins)
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr(data.description))
