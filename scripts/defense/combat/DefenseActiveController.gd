class_name DefenseActiveController
extends Node

signal Landed(flight: Flight)
signal Stunned(enemy: Enemy)

const TICKS_PER_SECOND: int = DefenseStartData.DefenseBattleMapData.TICKS_PER_SECOND
const MAX_SLOTS: int = 3

class Slot:
	var data: DefenseActiveData
	var pendingTarget: Vector2 = Vector2.INF
	var cooldownTicks: int = 0

	func _init(active: DefenseActiveData) -> void:
		data = active

	func ArrivalTicks(distance: float) -> int:
		var delay: int = Math.CeilDivide(data.delayMs * TICKS_PER_SECOND, 1000)
		var travel: int = ceili(distance * TICKS_PER_SECOND / data.speed) if data.speed > 0 else 0
		return maxi(1, delay + travel)


class Flight:
	var data: DefenseActiveData
	var origin: Vector2
	var target: Vector2
	var duration: int
	var elapsed: int = 0


@export var developmentActiveKeys: Array[int] = []

var slots: Array[Slot] = []
var flights: Array[Flight] = []

var _pending: Array[Slot] = []
var _origin: Vector2
var _attackerId: int
var _worldRect: Rect2
var _enabled: bool = false


func Configure(catalog: Dictionary[int, DefenseActiveData]) -> bool:
	slots.clear()
	for data: DefenseActiveData in catalog.values():
		if data.defaultUnlocked:
			slots.append(Slot.new(data))

	if slots.is_empty():
		push_error("DefenseActiveController: 기본 해금 액티브가 없습니다.")
		return false

	# 에디터에서만 기본 해금 목록에 테스트용 액티브를 덧붙인다.
	if OS.has_feature("editor"):
		for key: int in developmentActiveKeys:
			if not catalog.has(key) or developmentActiveKeys.count(key) > 1:
				push_error("DefenseActiveController: 잘못된 개발용 activeKey: " + str(key))
				return false
			if not catalog[key].defaultUnlocked:
				slots.append(Slot.new(catalog[key]))

	if slots.size() > MAX_SLOTS:
		push_error("DefenseActiveController: 장착할 액티브는 1~%d개여야 합니다." % MAX_SLOTS)
		return false
	return true


func Initialize(cp: CommandPost, worldRect: Rect2) -> void:
	_origin = cp.global_position
	_attackerId = cp.unitId
	_worldRect = worldRect
	_enabled = true


func IsEnabled() -> bool:
	return _enabled


func ContainsPoint(point: Vector2) -> bool:
	return point.is_finite() and _worldRect.has_point(point)


func GetFlightTicks(slot: Slot, target: Vector2) -> int:
	return slot.ArrivalTicks(_origin.distance_to(target))


func Request(slot: Slot, target: Vector2) -> bool:
	if not _enabled or slot not in slots or slot.cooldownTicks > 0 or slot in _pending:
		return false
	if not ContainsPoint(target):
		return false

	# 일시정지 중에는 슬롯별로 한 번씩 예약하고 전투 틱에서 발사한다.
	slot.pendingTarget = target
	_pending.append(slot)
	return true


func CancelRequest(slot: Slot) -> void:
	slot.pendingTarget = Vector2.INF
	_pending.erase(slot)


func CancelLastRequest() -> bool:
	if _pending.is_empty():
		return false
	CancelRequest(_pending.back())
	return true


func Disable() -> void:
	# 지휘소 파괴 전 이미 발사한 공격은 착탄한다.
	_enabled = false
	for slot: Slot in _pending:
		slot.pendingTarget = Vector2.INF
	_pending.clear()


func Clear() -> void:
	Disable()
	flights.clear()
	for slot: Slot in slots:
		slot.cooldownTicks = 0


func Update(runtime: UnitRuntime, combat: DefenseCombatManager) -> void:
	for slot: Slot in _pending:
		var flight: Flight = Flight.new()
		flight.data = slot.data
		flight.origin = _origin
		flight.target = slot.pendingTarget
		flight.duration = GetFlightTicks(slot, slot.pendingTarget)
		flights.append(flight)
		slot.pendingTarget = Vector2.INF
		slot.cooldownTicks = Math.CeilDivide(slot.data.cooldownMs * TICKS_PER_SECOND, 1000)
	_pending.clear()

	for slot: Slot in slots:
		if slot.cooldownTicks > 0:
			slot.cooldownTicks -= 1

	for index: int in range(flights.size() - 1, -1, -1):
		var flight: Flight = flights[index]
		flight.elapsed += 1
		if flight.elapsed >= flight.duration:
			flights.remove_at(index)
			_Impact(flight, runtime, combat)


func _Impact(flight: Flight, runtime: UnitRuntime, combat: DefenseCombatManager) -> void:
	var data: DefenseActiveData = flight.data
	var snapshot: StageSnapshot = runtime.GetStageSnapshot()
	for unitId: int in snapshot.FindUnitIdsInCircle(flight.target, data.radius):
		var enemy: Unit = runtime.GetUnit(unitId)
		if not enemy is Enemy or enemy.IsDead():
			continue

		var damage: int = Math.CalculateDamage(
			data.atk, enemy.GetStat(CharacterStats.Type.DEF),
			data.magicAtk, enemy.GetStat(CharacterStats.Type.MAGIC_DEF),
		)
		if damage > 0 and not combat.QueueAttack(_attackerId, unitId, damage):
			push_error("DefenseActiveController: 피해 등록 실패. unitId: " + str(unitId))
		if data.stunMs > 0:
			enemy.ApplyStun(data.stunMs / 1000.0)
			Stunned.emit(enemy)

	Landed.emit(flight)
