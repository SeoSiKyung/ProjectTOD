extends Node

const FRAME_MARGIN: Vector2i = Vector2i(2, 2)

@onready var _dialog: Window = get_parent() as Window


func _ready() -> void:
	_dialog.transparent_bg = true
	_dialog.visibility_changed.connect(_UpdateProcessing)
	_UpdateProcessing()


func _process(_delta: float) -> void:
	_FitToViewport()


func _UpdateProcessing() -> void:
	set_process(_dialog.visible and _dialog.is_embedded())
	if is_processing():
		_FitToViewport()


func _FitToViewport() -> void:
	var bounds: Rect2 = _dialog.get_parent().get_viewport().get_visible_rect()
	var start: Vector2i = Vector2i(bounds.position.ceil()) + FRAME_MARGIN
	start.y += _dialog.get_theme_constant("title_height")
	var end: Vector2i = Vector2i(bounds.end.floor()) - FRAME_MARGIN
	var availableSize: Vector2i = end - start
	if _dialog.size.min(availableSize) != _dialog.size:
		var minimum: Vector2i = _dialog.min_size.max(Vector2i(_dialog.get_contents_minimum_size().ceil()))
		var newSize: Vector2i = _dialog.size.min(availableSize.max(minimum))
		if newSize != _dialog.size:
			_dialog.size = newSize

	# 내장 창은 이동 시 위치 변경 신호가 없어 열린 동안 제목과 외곽선을 포함해 맞춘다.
	var newPosition: Vector2i = _dialog.position.clamp(start, (end - _dialog.size).max(start))
	if newPosition != _dialog.position:
		_dialog.position = newPosition
