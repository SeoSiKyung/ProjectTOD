extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowReport)


func _ShowReport() -> void:
	var campaign: CampaignState = _manager.GetCampaign()
	var data: FacilityData = GameDataManager.GetFacilityCatalog().GetFacilityData(_facilityId)
	_overlay.Open(tr("경매 안내"))
	_overlay.AddText(tr("%d 사이클     ·     %d / %d 턴") % [
		campaign.cycle, campaign.currentTurn, campaign.cycleTurnLimit
	], true)
	_overlay.AddText(tr("보유 금화 %d     ·     발전 수치 %d") % [
		_manager.GetSettlement().gold, _manager.GetCurrentStats().development
	])
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr(data.description))
