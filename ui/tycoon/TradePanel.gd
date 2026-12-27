extends VBoxContainer

signal PreviewRequested(facilityId: StringName, source: StringName, target: StringName, amount: int)
signal TradeRequested(facilityId: StringName, source: StringName, target: StringName, amount: int)

const Reason = FacilityInteractionSystem.TradeQuote.Reason

@onready var _source: OptionButton = %Source
@onready var _target: OptionButton = %Target
@onready var _amount: LineEdit = %Amount
@onready var _exchange: BasicButton = %Exchange

var _facilityId: StringName
var _stock: int
var _receipt: String
var _received: int


func _ready() -> void:
	_source.item_selected.connect(_OnInputChanged)
	_target.item_selected.connect(_OnInputChanged)
	_amount.text_changed.connect(_OnInputChanged)
	%Swap.pressed.connect(_Swap)
	%Maximum.pressed.connect(_Maximum)
	_exchange.pressed.connect(_Submit)


func Setup(rates: Dictionary[StringName, FacilityCatalog.TradeRate]) -> void:
	for id: StringName in rates:
		for choice: OptionButton in [_source, _target]:
			choice.add_item(tr(rates[id].displayName))
			choice.set_item_metadata(choice.item_count - 1, id)
	if _target.item_count > 1:
		_target.select(1)


func Refresh(facilityId: StringName) -> void:
	if not visible or _facilityId != facilityId:
		%Receipt.text = ""
	_facilityId = facilityId
	show()
	_Preview()


func _OnInputChanged(_value: Variant) -> void:
	%Receipt.text = ""
	_Preview()


func _Quantity() -> int:
	var input: String = _amount.text.strip_edges()
	return input.to_int() if input.is_valid_int() else 0


func _Preview() -> void:
	if not is_visible_in_tree() or _source.selected < 0 or _target.selected < 0:
		return
	PreviewRequested.emit(_facilityId, _source.get_selected_metadata(), _target.get_selected_metadata(), _Quantity())


func _Swap() -> void:
	var old: int = _source.selected
	_source.select(_target.selected)
	_target.select(old)
	_OnInputChanged(null)


func _Maximum() -> void:
	_amount.text = str(_stock)
	_OnInputChanged(null)


func ShowQuote(quote: FacilityInteractionSystem.TradeQuote) -> void:
	%Rate.visible = quote.reason not in [Reason.SAME_RESOURCE, Reason.UNAVAILABLE]
	%Rate.text = tr("교환 비율    %s %d → %s %d     ·     받는 수량은 소수점 아래를 버립니다.") % [
		_source.text, quote.buyValue, _target.text, quote.sellValue
	]
	_stock = quote.stock
	_received = quote.received
	var valid: bool = quote.reason == Reason.OK
	_exchange.SetDisabled(not valid)
	%Maximum.SetDisabled(_stock <= 0)
	%FromBalance.text = tr("보유 %d") % _stock
	%ToBalance.text = tr("보유 %d") % quote.targetStock
	%Output.text = tr("%d개") % _received if valid else "—"
	%Notice.add_theme_color_override("font_color", Color("265442") if valid else Color("852e1c"))
	match quote.reason:
		Reason.OK:
			%FromBalance.text = tr("보유 %d → %d") % [_stock, _stock - _Quantity()]
			%ToBalance.text = tr("보유 %d → %d") % [quote.targetStock, quote.targetStock + _received]
			%Notice.text = tr("교환 후 잔액을 확인하고 교환을 눌러 주세요.")
		Reason.INSUFFICIENT:
			%Notice.text = tr("보유량이 부족합니다. 최대 %d개까지 낼 수 있습니다.") % _stock
		Reason.SAME_RESOURCE:
			%Notice.text = tr("서로 다른 자원을 선택해 주세요.")
		Reason.INVALID_AMOUNT:
			%Notice.text = tr("수량은 1 이상의 정수로 입력해 주세요.")
		Reason.TOO_SMALL:
			%Notice.text = tr("교환하려면 최소 %d개가 필요합니다.") % quote.minimum
		_:
			%Notice.text = tr("현재 교환할 수 없습니다.")


func _Submit() -> void:
	_receipt = tr("교환 완료    %s −%d    ·    %s +%d") % [_source.text, _Quantity(), _target.text, _received]
	TradeRequested.emit(_facilityId, _source.get_selected_metadata(), _target.get_selected_metadata(), _Quantity())


func ShowResult(success: bool) -> void:
	if success:
		%Receipt.text = _receipt
	else:
		%Receipt.text = tr("교환하지 못했습니다. 현재 보유량을 확인해 주세요.")
		_Preview()

