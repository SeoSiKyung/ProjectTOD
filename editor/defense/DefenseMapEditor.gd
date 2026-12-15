extends VBoxContainer

const ZOOM_STEP: float = 1.25
const MAX_ZOOM: float = 4.0

@onready var _view: ColorRect = $MapView
@onready var _map: Sprite2D = $MapView/WorldMap
@onready var _mapInfo: Label = $Status/Row/MapInfo
@onready var _coordinates: Label = $Status/Row/Coordinates
@onready var _zoomLabel: Label = $Status/Row/Zoom
@onready var _zoomIn: BasicButton = $Status/Row/ZoomIn
@onready var _zoomOut: BasicButton = $Status/Row/ZoomOut

var _mapSize: Vector2
var _center: Vector2
var _fitZoom: float = 0.0
var _zoom: float = 0.0
var _dragButton: MouseButton = MOUSE_BUTTON_NONE


func _ready() -> void:
	_mapSize = _map.texture.get_size()
	_mapInfo.text = "%s    ·    %d × %d" % [
		_map.texture.resource_path.get_file(), _mapSize.x, _mapSize.y
	]
	_view.gui_input.connect(_OnMapInput)
	_view.mouse_exited.connect(_ClearCoordinates)
	_view.resized.connect(_OnViewResized)
	get_window().focus_exited.connect(_EndDrag)
	_zoomIn.pressed.connect(_ZoomAtCenter.bind(ZOOM_STEP))
	_zoomOut.pressed.connect(_ZoomAtCenter.bind(1.0 / ZOOM_STEP))
	_ClearCoordinates()
	_OnViewResized()


func _OnViewResized() -> void:
	if _view.size.x <= 0 or _view.size.y <= 0:
		return

	var wasFitted: bool = is_equal_approx(_zoom, _fitZoom)
	_fitZoom = minf(_view.size.x / _mapSize.x, _view.size.y / _mapSize.y)
	if wasFitted or _zoom <= _fitZoom:
		FitMap()
	else:
		_UpdateView()


func FitMap() -> void:
	_center = _mapSize * 0.5
	_zoom = _fitZoom
	_UpdateView()


func ShowActualSize() -> void:
	_zoom = maxf(1.0, _fitZoom)
	_UpdateView()


func _UpdateView() -> void:
	# 맵 가장자리도 작업 영역 중앙까지 이동할 수 있게 한다.
	_center = _center.clamp(Vector2.ZERO, _mapSize)
	_map.scale = Vector2.ONE * _zoom
	_map.position = _view.size * 0.5 - _center * _zoom
	_zoomLabel.text = "%d%%" % roundi(_zoom * 100.0)
	_UpdateCoordinates(_view.get_local_mouse_position())


func _ZoomAtCenter(factor: float) -> void:
	_ZoomAt(_view.size * 0.5, factor)


func _ZoomAt(point: Vector2, factor: float) -> void:
	var nextZoom: float = clampf(_zoom * factor, _fitZoom, MAX_ZOOM)
	if nextZoom <= _fitZoom:
		FitMap()
		return

	# 확대 전 마우스 아래의 월드 좌표를 같은 화면 위치에 유지한다.
	_center = _ViewToWorld(point) - (point - _view.size * 0.5) / nextZoom
	_zoom = nextZoom
	_UpdateView()


func _OnMapInput(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				_dragButton = event.button_index
				_view.mouse_default_cursor_shape = Control.CURSOR_DRAG
			elif event.button_index == _dragButton:
				_EndDrag()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_ZoomAt(event.position, ZOOM_STEP)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_ZoomAt(event.position, 1.0 / ZOOM_STEP)
	elif event is InputEventMouseMotion:
		if _dragButton != MOUSE_BUTTON_NONE:
			_center -= event.relative / _zoom
			_UpdateView()
		_UpdateCoordinates(event.position)


func _EndDrag() -> void:
	_dragButton = MOUSE_BUTTON_NONE
	_view.mouse_default_cursor_shape = Control.CURSOR_ARROW


func _ViewToWorld(point: Vector2) -> Vector2:
	return (point - _map.position) / _zoom


func _UpdateCoordinates(point: Vector2) -> void:
	var world: Vector2 = _ViewToWorld(point)
	if not Rect2(Vector2.ZERO, _view.size).has_point(point) \
			or not Rect2(Vector2.ZERO, _mapSize).has_point(world):
		_ClearCoordinates()
		return

	_coordinates.text = "월드 좌표    X  %d      Y  %d" % [floori(world.x), floori(world.y)]


func _ClearCoordinates() -> void:
	_coordinates.text = "월드 좌표    X  —      Y  —"
