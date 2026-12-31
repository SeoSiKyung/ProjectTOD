class_name DefenseActiveView
extends Node2D

signal HUDVisibilityRequested(isVisible: bool)

const Slot = DefenseActiveController.Slot
const Flight = DefenseActiveController.Flight
const TICKS_PER_SECOND: int = DefenseActiveController.TICKS_PER_SECOND
const BURST_SECONDS: float = 0.35

class Burst:
	var flight: Flight
	var age: float = 0.0


@export var outline: Color
@export var aim: Color
@export var danger: Color
@export var stone: Color
@export var highlight: Color
@export var shadow: Color
@export var arrow: Color
@export var lightning: Color
@export var spark: Color

var _actives: DefenseActiveController
var _hud: DefenseBattleHUDView
var _selection: SelectController
var _aiming: Slot
var _screenPosition: Vector2
var _cursor: Vector2 = Vector2.INF
var _bursts: Array[Burst] = []
var _stunned: Array[Enemy] = []
var _hudHidden: bool = false


func Initialize(actives: DefenseActiveController, hud: DefenseBattleHUDView, selection: SelectController) -> void:
	_actives = actives
	_hud = hud
	_selection = selection
	_hud.SetupActives(actives.slots)
	_hud.ActivePressed.connect(_OnActivePressed)
	_actives.Landed.connect(_OnLanded)
	_actives.Stunned.connect(_OnStunned)
	show()
	_UpdateStatus()


func Finish() -> void:
	_SetHUDHidden(false)
	hide()


func _SetHUDHidden(hidden: bool) -> void:
	if _hudHidden == hidden:
		return
	_hudHidden = hidden
	HUDVisibilityRequested.emit(not hidden)


func _OnActivePressed(slot: Slot) -> void:
	if slot.pendingTarget.is_finite():
		_actives.CancelRequest(slot)
	elif _aiming == slot:
		_EndAim()
	elif _actives.IsEnabled() and slot.cooldownTicks == 0:
		_aiming = slot
		_screenPosition = get_viewport().get_mouse_position()
		_cursor = Vector2.INF
		_selection.SetSelectionEnabled(false)
	_UpdateStatus()
	queue_redraw()


func _EndAim() -> void:
	_SetHUDHidden(false)
	_aiming = null
	_cursor = Vector2.INF
	_selection.SetSelectionEnabled(true)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _aiming != null and event is InputEventMouse:
		_screenPosition = event.position
	# 카메라를 더 움직일 수 없는 맵 가장자리도 조준할 수 있도록 한다.
	if _aiming != null and event is InputEventKey and event.keycode == KEY_TAB:
		_SetHUDHidden(event.pressed)
		get_viewport().set_input_as_handled()
		return
	if not event.is_pressed() or event.is_echo():
		return
	# 디펜스 전투에서는 장착한 슬롯의 숫자 키만 부대 선택보다 먼저 처리한다.
	if event is InputEventKey and event.get_modifiers_mask() == 0:
		var key: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
		var index: int = key - KEY_1
		if index >= 0 and index < _actives.slots.size():
			_OnActivePressed(_actives.slots[index])
			get_viewport().set_input_as_handled()
			return
	if (
		(event is InputEventKey and event.keycode == KEY_ESCAPE)
		or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT)
	):
		if _aiming != null:
			_EndAim()
		elif not _actives.CancelLastRequest():
			return
		queue_redraw()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _aiming == null or not event is InputEventMouseButton:
		return
	if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	get_viewport().set_input_as_handled()
	var target: Vector2 = get_canvas_transform().affine_inverse() * event.position
	if _actives.Request(_aiming, target):
		_EndAim()


func _process(delta: float) -> void:
	if not visible:
		return
	if _aiming != null and not _actives.IsEnabled():
		_EndAim()
	if _aiming != null:
		# 커서가 멈춰 있어도 카메라가 움직이면 조준 위치가 달라진다.
		var point: Vector2 = get_canvas_transform().affine_inverse() * _screenPosition
		var onMap: bool = get_viewport_rect().has_point(_screenPosition) and _actives.ContainsPoint(point)
		_cursor = point if onMap and get_viewport().gui_get_hovered_control() == null else Vector2.INF
	if not get_tree().paused:
		for index: int in range(_stunned.size() - 1, -1, -1):
			var enemy: Enemy = _stunned[index]
			if not is_instance_valid(enemy) or enemy.IsDead() or not (
				enemy.fsm.GetStateId() == UnitFSM.State.STUN or enemy.fsm.nextState is StunState
			):
				_stunned.remove_at(index)
				queue_redraw()
		for index: int in range(_bursts.size() - 1, -1, -1):
			_bursts[index].age += delta
			if _bursts[index].age >= BURST_SECONDS:
				_bursts.remove_at(index)
				queue_redraw()

	_UpdateStatus()
	if _aiming != null or not _actives.flights.is_empty() or not _bursts.is_empty() or not _stunned.is_empty():
		queue_redraw()


func _UpdateStatus() -> void:
	for index: int in _actives.slots.size():
		var slot: Slot = _actives.slots[index]
		var disabled: bool = not _actives.IsEnabled() or slot.cooldownTicks > 0
		var status: String = "준비"
		if not _actives.IsEnabled():
			status = "파괴"
		elif slot == _aiming:
			status = "조준"
		elif slot.pendingTarget.is_finite():
			status = "예약"
		elif slot.cooldownTicks > 0:
			var tenths: int = Math.CeilDivide(slot.cooldownTicks * 10, TICKS_PER_SECOND)
			status = "%.1f초" % (tenths * 0.1)
		_hud.UpdateActive(index, status, slot == _aiming, disabled)

	var hint: String = ""
	if _aiming != null:
		hint = "지점 선택"
		if _cursor.is_finite():
			var ticks: int = _actives.GetFlightTicks(_aiming, _cursor)
			hint = "착탄 %.2f초" % (float(ticks) / TICKS_PER_SECOND)
		hint += "  ·  우클릭 취소  ·  Tab UI 숨김"
	_hud.SetActiveHint(hint)


func _OnStunned(enemy: Enemy) -> void:
	if enemy not in _stunned:
		_stunned.append(enemy)


func _OnLanded(flight: Flight) -> void:
	var burst: Burst = Burst.new()
	burst.flight = flight
	_bursts.append(burst)
	queue_redraw()


func _draw() -> void:
	if not visible or _actives == null:
		return
	var pixel: float = 1.0 / get_canvas_transform().get_scale().x
	if _cursor.is_finite():
		_DrawTarget(_cursor, _aiming.data.radius, aim, pixel)
	for slot: Slot in _actives.slots:
		if slot.pendingTarget.is_finite():
			_DrawTarget(slot.pendingTarget, slot.data.radius, aim, pixel)
	for flight: Flight in _actives.flights:
		_DrawTarget(flight.target, flight.data.radius, danger, pixel)
		_DrawFlight(flight, pixel)
	for burst: Burst in _bursts:
		_DrawBurst(burst.flight, burst.age / BURST_SECONDS, pixel)
	for enemy: Enemy in _stunned:
		if is_instance_valid(enemy) and not enemy.IsDead():
			_DrawStun(enemy, pixel)


func _DrawStun(enemy: Enemy, pixel: float) -> void:
	var center: Vector2 = enemy.global_position + Vector2.UP * (enemy.GetHalfSize() + 12.0 * pixel)
	draw_set_transform(center, 0.0, Vector2.ONE * pixel)
	var star: PackedVector2Array = [
		Vector2(0, -8), Vector2(2, -2), Vector2(7, 0), Vector2(2, 2),
		Vector2(0, 8), Vector2(-2, 2), Vector2(-7, 0), Vector2(-2, -2), Vector2(0, -8),
	]
	draw_colored_polygon(star, aim)
	draw_polyline(star, outline, 1.5, true)
	draw_set_transform(Vector2.ZERO)


func _DrawTarget(center: Vector2, radius: int, tint: Color, pixel: float) -> void:
	draw_circle(center, radius, Color(tint, 0.17))
	draw_arc(center, radius, 0, TAU, 64, outline, 4.0 * pixel, true)
	draw_arc(center, radius, 0, TAU, 64, tint, 2.0 * pixel, true)
	for direction: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		var edge: Vector2 = center + direction * radius
		draw_line(edge, edge - direction * minf(12.0 * pixel, radius * 0.25), outline, 3.0 * pixel)
	draw_circle(center, 4.0 * pixel, outline)
	draw_circle(center, 2.0 * pixel, tint)


func _DrawFlight(flight: Flight, pixel: float) -> void:
	if flight.data.kind == DefenseActiveData.Kind.LIGHTNING:
		return
	var t: float = float(flight.elapsed) / flight.duration
	var ground: Vector2 = flight.origin.lerp(flight.target, t)
	if flight.data.kind == DefenseActiveData.Kind.ARROW:
		var angle: float = (flight.target - flight.origin).angle()
		draw_set_transform(ground, angle, Vector2.ONE * maxf(pixel, 1.0))
		draw_line(Vector2(-24, 0), Vector2(9, 0), outline, 6.0)
		draw_line(Vector2(-24, 0), Vector2(9, 0), highlight, 3.0)
		draw_colored_polygon([Vector2(20, 0), Vector2(6, -6), Vector2(6, 6)], outline)
		draw_polyline([Vector2(-25, -5), Vector2(-17, 0), Vector2(-25, 5)], arrow, 4.0)
		draw_set_transform(Vector2.ZERO)
		return

	var height: float = minf(260.0, flight.origin.distance_to(flight.target) * 0.24)
	var center: Vector2 = ground + Vector2.UP * height * 4.0 * t * (1.0 - t)
	var size: float = maxf(18.0, 10.0 * pixel)
	draw_set_transform(ground, 0.0, Vector2(size, size * 0.58))
	draw_circle(Vector2.ZERO, 1.0, shadow)
	draw_set_transform(center, flight.elapsed * 0.09, Vector2.ONE * size)
	var rock: PackedVector2Array = [
		Vector2(-0.94, -0.32), Vector2(-0.42, -0.91), Vector2(0.42, -0.84),
		Vector2(0.93, -0.19), Vector2(0.74, 0.61), Vector2(0.1, 0.97),
		Vector2(-0.68, 0.69), Vector2(-0.94, -0.32),
	]
	draw_colored_polygon(rock, stone)
	draw_colored_polygon([rock[0], rock[1], rock[2], Vector2(0.16, -0.32)], highlight)
	draw_colored_polygon([rock[3], rock[4], rock[5], rock[6], Vector2(0.25, 0.36)], shadow)
	draw_polyline(rock, outline, 0.16, true)
	draw_set_transform(Vector2.ZERO)


func _DrawBurst(flight: Flight, t: float, pixel: float) -> void:
	var center: Vector2 = flight.target
	var radius: float = flight.data.radius * (1.0 - (1.0 - t) * (1.0 - t))
	var tint: Color = danger
	if flight.data.kind == DefenseActiveData.Kind.LIGHTNING:
		tint = lightning
		var bolt: PackedVector2Array = [
			center + Vector2(40, -300), center + Vector2(-33, -162),
			center + Vector2(20, -179), center + Vector2(-23, -76),
			center + Vector2(13, -91), center,
		]
		draw_polyline(bolt, Color(lightning, 0.32 * (1.0 - t)), pixel * 20.0, true)
		draw_polyline(bolt, Color(lightning, 1.0 - t), pixel * 9.0, true)
		draw_polyline(bolt, Color(spark, 1.0 - t), pixel * 4.0, true)
	elif flight.data.kind == DefenseActiveData.Kind.ARROW:
		tint = arrow
	draw_circle(center, radius, Color(tint, 0.45 * (1.0 - t)))
	draw_arc(center, radius, 0, TAU, 64, Color(tint, 1.0 - t), pixel * 5.0, true)
	for index: int in 12:
		var direction: Vector2 = Vector2.RIGHT.rotated(index * TAU / 12.0)
		var point: Vector2 = center + direction * radius * (0.72 + 0.13 * (index % 3))
		draw_circle(point, pixel * 4.0 * (1.0 - t), outline)
