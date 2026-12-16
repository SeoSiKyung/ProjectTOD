extends Node

signal Started
signal Stopped(message: String)
signal PlacementFailed(point: Vector2, message: String)

const DefenseScene = preload("res://scene/DefenseScene.gd")
const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const Validator = preload("res://editor/defense/DefensePlaytestValidator.gd")
const BATTLE: PackedScene = preload("res://scene/DefenseScene.tscn")

@onready var _overlay: CanvasLayer = $Overlay
@onready var _stopButton: BasicButton = $Overlay/Stop

var _battle: DefenseScene
var _stopping: bool = false
var _paused: bool
var _speed: float
var _ticks: int
var _camera: Camera2D
var _canvas: Transform2D


func _ready() -> void:
	_stopButton.pressed.connect(Stop)


func IsActive() -> bool:
	return _battle != null


func Start(data: DefenseMapData, size: Vector2) -> void:
	if IsActive():
		return
	var start := DefenseStartData.CreateStandalone()
	var error: String = Validator.Prepare(data, start, size)
	if not error.is_empty():
		Stopped.emit(error)
		return

	var battle: DefenseScene = BATTLE.instantiate()
	# PrepareNavigation이 서비스를 캐시하기 전에 맵 리소스를 주입한다.
	battle.Initialize(start)
	var manager: DefenseSceneManager = battle.get_node("DefenseSceneManager")
	var validator := Validator.new()
	error = validator.CheckPlacement(start, manager)
	if not error.is_empty():
		battle.free()
		if validator.errorPoint != Vector2.INF:
			PlacementFailed.emit(validator.errorPoint, error)
		Stopped.emit(error)
		return

	_battle = battle
	_paused = get_tree().paused
	_speed = Engine.time_scale
	_ticks = Engine.physics_ticks_per_second
	_camera = get_viewport().get_camera_2d()
	_canvas = get_viewport().canvas_transform
	Started.emit()

	get_tree().paused = false
	manager.SetBattleSpeed(1)
	_battle.process_mode = Node.PROCESS_MODE_PAUSABLE
	_battle.DefenseFinished.connect(_OnResultConfirmed)
	_battle.BattleFailed.connect(Stop)
	add_child(_battle)
	if not _battle.initialized:
		Stop("디펜스 전투를 초기화하지 못했습니다.")
		return
	_overlay.show()


func _OnResultConfirmed(_result: DefenseResult) -> void:
	Stop()


func Stop(message: String = "") -> void:
	if not IsActive() or _stopping:
		return
	_stopping = true
	_overlay.hide()
	_battle.process_mode = Node.PROCESS_MODE_DISABLED
	# 전투 신호 또는 물리 콜백을 처리하는 중에는 씬을 제거하지 않는다.
	_Finish.call_deferred(message)


func _Finish(message: String) -> void:
	_battle.free()
	_battle = null
	_Restore()
	_stopping = false
	Stopped.emit(message)


func _exit_tree() -> void:
	if IsActive():
		_Restore()


func _Restore() -> void:
	# DefenseSceneManager._exit_tree()가 시간 설정을 초기화한 뒤에 복원한다.
	Engine.time_scale = _speed
	Engine.physics_ticks_per_second = _ticks
	get_tree().paused = _paused
	if is_instance_valid(_camera) and _camera.is_inside_tree():
		_camera.make_current()
	get_viewport().canvas_transform = _canvas
