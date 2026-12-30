extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowRoster)


func _ShowRoster() -> void:
	var keys: Array[int] = _manager.GetCampaign().recruitedMercenaryKeys
	var catalog: FacilityCatalog = GameDataManager.GetFacilityCatalog()
	_overlay.Open(tr("용병훈련소     ·     영입 용병 %d명") % keys.size())
	if keys.is_empty():
		_overlay.AddText(tr("아직 영입한 용병이 없습니다. 술집에서 용병을 영입하면 이곳에 명부가 표시됩니다."))
	for key in keys:
		var mercenary: MercenaryData = GameDataManager.GetMercenaryData(key)
		if mercenary == null:
			continue
		_overlay.AddText(tr(mercenary.name), true)
		var offer: FacilityCatalog.TavernOffer = catalog.tavernOffers.get(key)
		if offer != null:
			_overlay.AddText(tr(offer.description))
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText(tr("주력 능력치 훈련     ·     준비 중"), true)
	_overlay.AddText(tr("출정 용병의 능력치를 높이는 훈련은 추후 지원됩니다."))
