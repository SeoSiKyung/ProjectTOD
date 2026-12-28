extends "res://ui/tycoon/visits/VisitInterior.gd"

const ROW: PackedScene = preload("res://ui/tycoon/visits/RecruitmentRow.tscn")


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowLedger)


func _ShowLedger() -> void:
	var gold: int = _manager.GetSettlement().gold
	_overlay.Open(tr("용병 명부     ·     보유 금화 %d") % gold)
	var offers: Array[FacilityCatalog.TavernOffer] = _manager.GetTavernOffers(_facilityId)
	if offers.is_empty():
		_overlay.AddText(tr("지금은 머무는 용병이 없습니다."))
	for offer in offers:
		var key: int = offer.mercenary.mercenaryKey
		var hired: bool = _manager.GetCampaign().recruitedMercenaryKeys.has(key)
		var row: HBoxContainer = ROW.instantiate()
		_overlay.AddEntry(row)
		row.get_node("Portrait").texture = load(offer.mercenary.parchmentIconPath)
		row.get_node("Info/Name").text = tr(offer.mercenary.name)
		row.get_node("Info/Description").text = tr(offer.description)
		var price: String = tr("영입  ·  %d금화") % offer.goldCost
		if gold < offer.goldCost:
			price = tr("금화 부족  ·  %d") % offer.goldCost
		var button: BasicButton = row.get_node("Recruit")
		button.textKey = tr("영입 완료") if hired else price
		button.pressed.connect(_Recruit.bind(key))
		button.SetDisabled(hired or gold < offer.goldCost)
		_overlay.AddEntry(HSeparator.new())


func _Recruit(key: int) -> void:
	var hired: bool = _manager.RequestRecruitment(_facilityId, key)
	_ShowLedger()
	if not hired:
		_overlay.AddText(tr("영입 조건이나 보유 금화를 확인하세요."))
