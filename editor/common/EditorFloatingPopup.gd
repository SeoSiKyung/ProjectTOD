extends CanvasLayer

enum Gesture { NONE, MOVE, RESIZE }

const MINIMUM_SIZE: Vector2 = Vector2(520, 354)
const CLOSE_HALF_SIZE: float = 5.5
const CLOSE_STROKE: float = 1.8

@onready var _frame: PanelContainer = $Frame
@onready var _titleBar: PanelContainer = %TitleBar
@onready var _closeButton: Button = %Close
@onready var _resizeGrip: Control = %ResizeGrip

var _gesture: Gesture = Gesture.NONE
var _pointerOffset: Vector2 = Vector2.ZERO


func _ready() -> void:
	_titleBar.gui_input.connect(_OnPointerInput.bind(_titleBar, Gesture.MOVE))
	_closeButton.draw.connect(_DrawCloseIcon)
	_resizeGrip.gui_input.connect(_OnPointerInput.bind(_resizeGrip, Gesture.RESIZE))
	get_viewport().size_changed.connect(_FitViewport)


func popup_centered() -> void:
	_gesture = Gesture.NONE
	var bounds: Rect2 = get_viewport().get_visible_rect()
	_frame.size = _frame.size.min(bounds.size)
	_MoveFrame(bounds.get_center() - _frame.size / 2.0)
	show()


func _DrawCloseIcon() -> void:
	var center: Vector2 = _closeButton.size / 2.0
	var diagonal: Vector2 = Vector2.ONE * CLOSE_HALF_SIZE
	var opposite: Vector2 = Vector2(diagonal.x, -diagonal.y)
	var highlighted: bool = _closeButton.is_hovered() or _closeButton.has_focus()
	var key: StringName = &"font_hover_color" if highlighted else &"font_color"
	var ink: Color = _closeButton.get_theme_color(key)
	_closeButton.draw_line(center - diagonal, center + diagonal, ink, CLOSE_STROKE, true)
	_closeButton.draw_line(center - opposite, center + opposite, ink, CLOSE_STROKE, true)


func _FitViewport() -> void:
	if visible:
		_frame.size = _frame.size.min(get_viewport().get_visible_rect().size)
		_MoveFrame(offset)


func _MoveFrame(target: Vector2) -> void:
	var viewport: Viewport = get_viewport()
	var bounds: Rect2 = viewport.get_visible_rect()
	var stretch: Transform2D = viewport.get_stretch_transform()
	# 팝업이 움직여도 제목과 본문의 픽셀 정렬이 달라지지 않도록 화면 좌표에서 반올림한다.
	var start: Vector2 = (stretch * bounds.position).ceil()
	var end: Vector2 = (stretch * (bounds.end - _frame.size)).floor().max(start)
	var pixel: Vector2 = (stretch * target).round().clamp(start, end)
	offset = stretch.affine_inverse() * pixel


func _ResizeFrame(target: Vector2) -> void:
	var available: Vector2 = get_viewport().get_visible_rect().end - offset
	_frame.size = target.clamp(MINIMUM_SIZE.min(available), available)


func _OnPointerInput(event: InputEvent, area: Control, gesture: Gesture) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_gesture = gesture if event.pressed else Gesture.NONE
		var cursor: Vector2 = area.get_global_transform_with_canvas() * event.position
		_pointerOffset = cursor - offset
		if gesture == Gesture.RESIZE:
			_pointerOffset -= _frame.size
		area.accept_event()
	elif event is InputEventMouseMotion and _gesture == gesture:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_gesture = Gesture.NONE
			return
		var pointer: Vector2 = area.get_global_transform_with_canvas() * event.position - _pointerOffset
		if gesture == Gesture.MOVE:
			_MoveFrame(pointer)
		else:
			_ResizeFrame(pointer - offset)
		area.accept_event()
