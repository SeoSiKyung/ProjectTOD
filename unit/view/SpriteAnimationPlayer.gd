class_name SpriteAnimationPlayer
extends Sprite2D

signal Finished(clipName: String)

const Package = preload("res://unit/view/SpriteAnimationPackage.gd")
const Data = preload("res://scripts/data/types/SpriteAnimationData.gd")

# 기본 시간 소유자는 외부 시뮬레이션이다. 자동 갱신 중에는 Advance를 받지 않는다.
@export var automatic: bool = false:
	set(value):
		automatic = value
		set_process(value)

var _package: Package
var _clip: Data.Clip
var _heading: Vector2 = Vector2.DOWN
var _direction: int = -1
var _frame: int = -1
var _seconds: float = 0.0
var _duration: float = 0.0
var _speed: float = 1.0
var _playing: bool = false
var _finished: bool = false


func _ready() -> void:
	set_process(automatic)


func SetAnimationData(value: Package) -> bool:
	if value != null and value.data == null:
		return false
	if value == _package and value != null:
		return true
	var wasAutomatic: bool = automatic
	Reset()
	automatic = wasAutomatic
	_package = value
	if value != null:
		var data: Data = value.data
		centered = false
		region_enabled = true
		region_filter_clip_enabled = true
		hframes = 1
		vframes = 1
		offset = -data.pivot * Vector2(data.frameSize)
		scale = data.displaySize / Vector2(data.frameSize)
		texture_filter = TEXTURE_FILTER_NEAREST if data.textureFilter == "nearest" else TEXTURE_FILTER_LINEAR
	return true


func Reset() -> void:
	automatic = false
	texture = null
	region_rect = Rect2()
	offset = Vector2.ZERO
	scale = Vector2.ONE
	_package = null
	_clip = null
	_heading = Vector2.DOWN
	_direction = -1
	_frame = -1
	_seconds = 0.0
	_duration = 0.0
	_speed = 1.0
	_playing = false
	_finished = false


func Play(clipName: String, restart: bool = false) -> bool:
	if _package == null:
		return false
	if _clip != null and _clip.name == clipName and not restart:
		Resume()
		return true
	var next: Data.Clip = _package.data.GetClip(clipName)
	if next == null:
		return false
	_clip = next
	_duration = next.durationMs / 1000.0
	_seconds = 0.0
	_playing = true
	_finished = false
	_direction = _NearestDirection()
	_frame = -1
	_Display(0)
	return true


func Restart() -> void:
	if _clip != null:
		Play(_clip.name, true)


func Pause() -> void:
	_playing = false


func Resume() -> void:
	if _clip != null and not _finished:
		_playing = true


func Stop() -> void:
	Pause()
	Seek(0.0)


func SetPlaybackSpeed(value: float) -> void:
	if is_finite(value) and value >= 0:
		_speed = value


func Seek(seconds: float) -> void:
	if _clip == null or not is_finite(seconds):
		return
	_seconds = clampf(seconds, 0.0, _duration)
	if _clip.loop and _seconds == _duration:
		_seconds = 0.0
	if _seconds < _duration:
		_finished = false
	_Display(_Sample())


func SeekFrame(index: int) -> void:
	if _clip == null or index < 0 or index >= _clip.frameCount:
		return
	var intervals: int = _clip.frameCount if _clip.loop else maxi(1, _clip.frameCount - 1)
	Seek(_duration * (float(index) / intervals))


func SetDirection(value: Vector2) -> void:
	if value == Vector2.ZERO or not value.is_finite() or value == _heading:
		return
	_heading = value
	if _clip != null:
		var row: int = _NearestDirection()
		if row != _direction:
			_direction = row
			var current: int = _frame
			_frame = -1
			_Display(current)


func _NearestDirection() -> int:
	# 화면 아래가 0°, 왼쪽이 90°다. 촬영용 Y축 회전은 사용하지 않는다.
	var degrees: float = rad_to_deg(atan2(-_heading.x, _heading.y))
	var best: int = 0
	var distance: float = INF
	for i: int in _clip.angles.size():
		var difference: float = absf(wrapf(degrees - _clip.angles[i], -180.0, 180.0))
		if difference < distance:
			best = i
			distance = difference
	return best


func _process(delta: float) -> void:
	if automatic:
		_Tick(delta)


func Advance(delta: float) -> void:
	if not automatic:
		_Tick(delta)


func _Tick(delta: float) -> void:
	if not _playing or delta <= 0 or not is_finite(delta) or _speed == 0:
		return
	_seconds += delta * _speed
	# 누적 부동소수점 오차만 보정하고 반복 초과 시간은 보존한다.
	if _seconds >= _duration - 1e-10:
		if not _clip.loop:
			_seconds = _duration
			_playing = false
			_finished = true
			_Display(_clip.frameCount - 1)
			Finished.emit(_clip.name)
			return
		_seconds = fposmod(_seconds, _duration)
		if _seconds >= _duration - 1e-10:
			_seconds = 0.0
	_Display(_Sample())


func _Sample() -> int:
	var count: int = _clip.frameCount
	var intervals: int = count if _clip.loop else count - 1
	return mini(count - 1, floori(_seconds / _duration * intervals + 1e-9))


func _Display(index: int) -> void:
	if _frame == index:
		return
	_frame = index
	var page: Data.Page = _clip.FindPage(_direction, index)
	var atlas: Texture2D = _package.textures[page.atlas]
	if texture != atlas:
		texture = atlas
	region_rect = Rect2(page.GetFrameRect(_package.data.frameSize, _direction, index))


func GetCurrentFrame() -> int:
	return _frame


func GetDirectionIndex() -> int:
	return _direction


func GetAnimationName() -> String:
	return _clip.name if _clip != null else ""


func GetTime() -> float:
	return _seconds


func IsPlaying() -> bool:
	return _playing


func GetAnchorLocalPosition(key: String) -> Variant:
	if _clip == null:
		return null
	return _package.data.GetAnchorLocalPosition(_clip.name, key, _direction, _frame)


func GetAnchorWorldPosition(key: String) -> Variant:
	var point: Variant = GetAnchorLocalPosition(key)
	if point == null:
		return null
	# Local은 표시 단위다. Sprite2D 자체의 해상도 보정을 중복 적용하지 않는다.
	return to_global(point * Vector2(_package.data.frameSize) / _package.data.displaySize)
