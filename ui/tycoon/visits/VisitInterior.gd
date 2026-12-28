extends TextureRect

signal TalkRequested
signal HintChanged(text: String)

const VisitOverlay = preload("res://ui/tycoon/visits/VisitOverlay.gd")
const VisitHotspot = preload("res://ui/tycoon/VisitHotspot.gd")

@export var _facilityId: StringName
@export var _instruction: String
@export var _workHint: String

var _manager: TycoonSceneManager
var _overlay: VisitOverlay
var _speaker: String


func _ready() -> void:
	%Talk.pressed.connect(TalkRequested.emit)
	for area: VisitHotspot in [%Talk, %Work]:
		area.Initialize(texture.get_size())
		area.mouse_entered.connect(_Hint.bind(area))
		area.mouse_exited.connect(_Hint.bind(null))
		area.focus_entered.connect(_Hint.bind(area))
		area.focus_exited.connect(_Hint.bind(null))


func Initialize(manager: TycoonSceneManager, overlay: VisitOverlay) -> void:
	_manager = manager
	_overlay = overlay


func GetFacilityId() -> StringName:
	return _facilityId


func Enter(speaker: String) -> void:
	_speaker = speaker
	show()
	SetInteractive(true)


func SetInteractive(enabled: bool) -> void:
	# 대화 중에도 배경 그림은 유지하고 클릭 영역만 감춘다.
	%Talk.visible = enabled
	%Work.visible = enabled
	if enabled:
		_Hint(null)


func IsInteractive() -> bool:
	return %Talk.visible


func _Hint(area: Button) -> void:
	if not visible or not %Talk.visible:
		return
	if area == %Work:
		HintChanged.emit(tr(_workHint))
	elif area == %Talk:
		HintChanged.emit(tr("%s   ·   대화하기") % tr(_speaker))
	else:
		HintChanged.emit(tr(_instruction))
