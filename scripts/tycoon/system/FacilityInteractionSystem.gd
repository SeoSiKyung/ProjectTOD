class_name FacilityInteractionSystem
extends Node

const MAX_INT: int = 9223372036854775807

class TradeQuote:
	enum Reason { UNAVAILABLE, SAME_RESOURCE, INVALID_AMOUNT, INSUFFICIENT, TOO_SMALL, OK }
	var reason: Reason = Reason.UNAVAILABLE
	var stock: int
	var targetStock: int
	var received: int
	var minimum: int
	var sellValue: int
	var buyValue: int


var _facilityCatalog: FacilityCatalog


func Setup(facilityCatalog: FacilityCatalog) -> void:
	_facilityCatalog = facilityCatalog

# =========================================================
# 시설 상호작용 가능 여부
# =========================================================


func CanInteract(settlement: SettlementState, facilityId: StringName) -> bool:
	return GetInteractionId(settlement, facilityId) != &""

# =========================================================
# 시설 Interaction ID 조회
# =========================================================


func GetInteractionId(settlement: SettlementState, facilityId: StringName) -> StringName:
	if _facilityCatalog == null:
		push_error("FacilityInteractionSystem: FacilityCatalog이 설정되지 않았습니다.")
		return &""

	# =====================================================
	# 실제 시설이 존재하는지
	# =====================================================
	var facilityState := settlement.GetFacility(facilityId)

	if facilityState == null:
		return &""

	# =====================================================
	# 완공된 시설인지
	# =====================================================
	if not facilityState.IsBuilt():
		return &""

	# =====================================================
	# FacilityData 조회
	# =====================================================
	var facilityData := (_facilityCatalog.GetFacilityData(facilityId))

	if facilityData == null:
		push_warning("FacilityInteractionSystem: 시설 데이터를 찾을 수 없습니다: %s" % facilityId)
		return &""

	# =====================================================
	# 상호작용 기능 확인
	# =====================================================
	if not facilityData.HasInteraction():
		return &""

	return facilityData.interactionId


func CheckTrade(
	town: SettlementState, facilityId: StringName, source: StringName, target: StringName, amount: int
) -> TradeQuote:
	var quote: TradeQuote = TradeQuote.new()
	if GetInteractionId(town, facilityId) != FacilityCatalog.TRADE:
		return quote
	var sell: FacilityCatalog.TradeRate = _facilityCatalog.tradeRates.get(source)
	var buy: FacilityCatalog.TradeRate = _facilityCatalog.tradeRates.get(target)
	if sell == null or buy == null:
		return quote
	quote.sellValue = sell.sellValue
	quote.buyValue = buy.buyValue
	quote.stock = town.get(source)
	quote.targetStock = town.get(target)
	@warning_ignore("integer_division")
	quote.minimum = 1 + (buy.buyValue - 1) / sell.sellValue
	if source == target:
		quote.reason = TradeQuote.Reason.SAME_RESOURCE
	elif amount <= 0:
		quote.reason = TradeQuote.Reason.INVALID_AMOUNT
	elif amount > quote.stock:
		quote.reason = TradeQuote.Reason.INSUFFICIENT
	elif amount < quote.minimum:
		quote.reason = TradeQuote.Reason.TOO_SMALL
	else:
		@warning_ignore("integer_division")
		if amount > MAX_INT / sell.sellValue:
			return quote
		# 소수점 이하를 버려 왕복 교환으로 자원이 늘어나지 않도록 한다.
		@warning_ignore("integer_division")
		quote.received = amount * sell.sellValue / buy.buyValue
		if quote.targetStock <= MAX_INT - quote.received:
			quote.reason = TradeQuote.Reason.OK
	return quote


func RequestTrade(
	town: SettlementState, facilityId: StringName, source: StringName, target: StringName, amount: int
) -> bool:
	var quote: TradeQuote = CheckTrade(town, facilityId, source, target, amount)
	if quote.reason != TradeQuote.Reason.OK:
		return false
	town.set(source, quote.stock - amount)
	town.set(target, quote.targetStock + quote.received)
	return true
