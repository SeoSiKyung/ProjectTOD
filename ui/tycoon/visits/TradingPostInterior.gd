extends "res://ui/tycoon/visits/VisitInterior.gd"

const TradePanel = preload("res://ui/tycoon/TradePanel.gd")
const TRADE_PANEL: PackedScene = preload("res://ui/tycoon/TradePanel.tscn")


func _ready() -> void:
	super()
	%Work.pressed.connect(_OpenTrade)


func _OpenTrade() -> void:
	_overlay.Open(tr("교역소     ·     자원 교환"))
	_overlay.AddText(tr("자원을 교환해도 턴은 지나가지 않습니다."))
	var panel: TradePanel = TRADE_PANEL.instantiate()
	_overlay.AddEntry(panel)
	panel.Setup(GameDataManager.GetFacilityCatalog().tradeRates)
	panel.PreviewRequested.connect(_Preview.bind(panel))
	panel.TradeRequested.connect(_Exchange.bind(panel))
	panel.Refresh(_facilityId)


func _Preview(id: StringName, source: StringName, target: StringName, amount: int, panel: TradePanel) -> void:
	panel.ShowQuote(_manager.CheckTrade(id, source, target, amount))


func _Exchange(id: StringName, source: StringName, target: StringName, amount: int, panel: TradePanel) -> void:
	if not panel.is_visible_in_tree() or not is_visible_in_tree() or id != _facilityId:
		return
	var success: bool = _manager.RequestTrade(id, source, target, amount)
	if success:
		panel.Refresh(id)
	panel.ShowResult(success)
