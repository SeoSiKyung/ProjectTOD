class_name UnitVisual
extends Node

# 이동 경로가 유효할 때만 짧은 충돌 대기와 소수점 위치 보정을 걸러낸다.
const MIN_STEP_SQUARED: float = 0.01 * 0.01
const STOP_GRACE_SECONDS: float = 0.05

var _unit: Unit
var _sprite: SpriteAnimationPlayer
var _package: SpriteAnimationPackage
var _static: Dictionary = {}
var _idle: String
var _move: String
var _previous: Vector2
var _stationary: float = 0.0
var _moving: bool = false


func _ready() -> void:
	_unit = get_parent() as Unit
	_sprite = _unit.get_node("Sprite2D") as SpriteAnimationPlayer
	_unit.ReuseReset.connect(ClearVisual)
	if _package != null:
		_ApplyPackage()


func SetStaticVisual(texture: Texture2D) -> void:
	ClearVisual()
	var sprite: Sprite2D = get_node("../Sprite2D") as Sprite2D
	sprite.texture = texture


func SetPackage(package: SpriteAnimationPackage) -> bool:
	if package == null:
		ClearVisual()
		return true
	if package == _package:
		return true
	if package.data == null or package.data.animations.is_empty() \
			or package.textures.size() != package.data.atlases.size():
		return false
	_package = package
	if is_node_ready():
		_ApplyPackage()
	return true


func _ApplyPackage() -> void:
	# HitFlash가 관리하는 Material과 인스턴스 파라미터는 전환 전후 그대로 둔다.
	if _static.is_empty():
		_static = {
			"texture": _sprite.texture, "centered": _sprite.centered, "offset": _sprite.offset,
			"scale": _sprite.scale, "region_enabled": _sprite.region_enabled, "region_rect": _sprite.region_rect,
			"region_filter_clip_enabled": _sprite.region_filter_clip_enabled, "texture_filter": _sprite.texture_filter,
			"hframes": _sprite.hframes, "vframes": _sprite.vframes, "frame": _sprite.frame,
		}
	var data: SpriteAnimationPackage.Data = _package.data
	_idle = "Idle" if data.GetClip("Idle") != null else data.animations[0].name
	_move = "Move" if data.GetClip("Move") != null else ("Walk" if data.GetClip("Walk") != null else _idle)
	_sprite.automatic = false
	_sprite.SetAnimationData(_package)
	_moving = false
	ResetPosition(_unit.global_position)
	_sprite.Play(_idle)


func ClearVisual() -> void:
	_package = null
	if _static.is_empty():
		return
	_sprite.Reset()
	# 프레임 분할을 복구한 다음 frame을 지정한다.
	for property: String in _static:
		_sprite.set(property, _static[property])
	_static.clear()
	_moving = false
	_stationary = 0.0


func GetPackage() -> SpriteAnimationPackage:
	return _package


func ResetPosition(worldPosition: Vector2) -> void:
	_previous = worldPosition
	_stationary = 0.0
	_SetMoving(false)


func _SetMoving(moving: bool) -> void:
	if _moving == moving:
		return
	_moving = moving
	if _move != _idle:
		_sprite.Play(_move if moving else _idle)


func Advance(fixedDelta: float) -> void:
	var displacement: Vector2 = _unit.global_position - _previous
	_previous = _unit.global_position
	if not _unit.IsMoving():
		_SetMoving(false)
	elif displacement.length_squared() > MIN_STEP_SQUARED:
		_stationary = 0.0
		_sprite.SetDirection(displacement)
		_SetMoving(true)
	elif _moving:
		_stationary += fixedDelta
		if _stationary >= STOP_GRACE_SECONDS:
			_SetMoving(false)
	_sprite.Advance(fixedDelta)


func GetAnchorLocalPosition(key: String) -> Variant:
	return _sprite.GetAnchorLocalPosition(key) if is_node_ready() else null


func GetAnchorWorldPosition(key: String) -> Variant:
	return _sprite.GetAnchorWorldPosition(key) if is_node_ready() else null
