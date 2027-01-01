extends VBoxContainer

signal MapChanged

const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const WavePanel = preload("res://editor/defense/WavePanel.gd")
const NavigationView = preload("res://editor/defense/NavigationView.gd")
const CommandPostPlacement = preload("res://editor/defense/DefenseCommandPostPlacement.gd")
const DefenseSpawnPointData = DefenseMapData.DefenseSpawnPointData
const MARKER_RADIUS: float = 18.0
const ZOOM_STEP: float = 1.25
const MAX_ZOOM: float = 4.0

@onready var _view: ColorRect = $Workspace/Canvas/MapView
@onready var navigationView: NavigationView = $Workspace/NavigationView
@onready var _map: Sprite2D = $Workspace/Canvas/MapView/WorldMap
@onready var _markers: Control = $Workspace/Canvas/MapView/Markers
@onready var _waves: WavePanel = $Workspace/Canvas/Waves
@onready var _deletePoint: ConfirmationDialog = $DeletePoint
@onready var _list: ItemList = $Workspace/Inspector/Column/List
@onready var _commandPost: Button = $Workspace/Inspector/Column/CommandPost
@onready var _restore: Button = $Workspace/Inspector/Column/Restore
@onready var _properties: Label = $Workspace/Inspector/Column/Properties
@onready var _keyLabel: Label = $Workspace/Inspector/Column/Fields/KeyLabel
@onready var _add: Button = $Workspace/Inspector/Column/Add
@onready var _delete: Button = $Workspace/Inspector/Column/Delete
@onready var _hint: Label = $Workspace/Inspector/Column/Hint
@onready var _key: LineEdit = $Workspace/Inspector/Column/Fields/Key
@onready var _x: LineEdit = $Workspace/Inspector/Column/Fields/X
@onready var _y: LineEdit = $Workspace/Inspector/Column/Fields/Y
@onready var _mapInfo: Label = $Status/Row/MapInfo
@onready var _coordinates: Label = $Status/Row/Coordinates
@onready var _zoomLabel: Label = $Status/Row/Zoom
@onready var _zoomIn: Button = $Status/Row/ZoomIn
@onready var _zoomOut: Button = $Status/Row/ZoomOut

var commandPostPlacement: CommandPostPlacement
var _builtinPlacement: CommandPostPlacement
var _builtinTexture: Texture2D
var _mapSize: Vector2
var _center: Vector2
var _fitZoom: float = 0.0
var _zoom: float = 0.0
var _dragButton: MouseButton = MOUSE_BUTTON_NONE
var _data: DefenseMapData = DefenseMapData.new()
var _selected: DefenseSpawnPointData
var _cpSelected: bool = false
var _cellEditPending: bool = false
var _previewCell: Vector2i
var _hovered: DefenseSpawnPointData
var _adding: bool = false
var _dragStart: Vector2
var _originalPosition: Vector2


func _ready() -> void:
	_view.theme_changed.connect(_UpdateMapBackground)
	_UpdateMapBackground()
	_mapSize = _map.texture.get_size()
	var navigation := NavigationService.new()
	navigation.navigationData = preload("res://maps/2_navigation.res")
	navigation.Reload()
	commandPostPlacement = CommandPostPlacement.new(navigation, DefenseStartData.CreateStandalone().commandPostKey)
	_builtinPlacement = commandPostPlacement
	_builtinTexture = _map.texture
	navigationView.Initialize(_map, _view.get_node("Overlay"))
	navigationView.FocusRequested.connect(_FocusLocation)
	MapChanged.connect(navigationView.SetPlacementError.bind(Vector2.INF, ""))
	navigationView.SetTerrain(null)
	_data.ReadSpawnPoints(preload("res://scene/DefenseScene.tscn"))
	for wave: DefenseSpawnData in GameDataManager.GetDefenseSpawnData(1):
		_data.waves.append(DefenseSpawnData.new(
			wave.spawnTimeMs, wave.spawnPointKey, wave.characterKey, wave.count
		))
	_waves.SetData(_data)
	_waves.PointSelected.connect(_OnWavePointSelected)
	_waves.WavesChanged.connect(MapChanged.emit)
	_deletePoint.confirmed.connect(_RemovePoint)
	_markers.draw.connect(_DrawMarkers)
	_list.item_selected.connect(_OnListSelected)
	_commandPost.pressed.connect(_SelectCommandPost)
	_restore.pressed.connect(_SetCommandPost.bind(DefenseDeploymentGrid.DEFAULT_COMMAND_POST_CELL))
	_add.pressed.connect(_ToggleAdd)
	_delete.pressed.connect(_DeleteSelected)
	for field: LineEdit in [_key, _x, _y]:
		field.text_submitted.connect(_OnSubmitted.bind(field))
		field.focus_exited.connect(_OnFieldFocusExited)
	_RefreshList()
	_Select(null)
	_mapInfo.text = "%s    ·    %d × %d" % [
		_map.texture.resource_path.get_file(), _mapSize.x, _mapSize.y
	]
	_view.gui_input.connect(_OnMapInput)
	_view.mouse_exited.connect(_OnMapExited)
	_view.resized.connect(_OnViewResized)
	get_window().focus_exited.connect(_CancelDrag)
	_zoomIn.pressed.connect(_ZoomAtCenter.bind(ZOOM_STEP))
	_zoomOut.pressed.connect(_ZoomAtCenter.bind(1.0 / ZOOM_STEP))
	_ClearCoordinates()
	_OnViewResized()


func _UpdateMapBackground() -> void:
	_view.color = _view.get_theme_color("background", "EditorMap")


func IsDialogVisible() -> bool:
	return _waves.IsEditing() or _deletePoint.visible


func GetMapData() -> DefenseMapData:
	return _data


func GetMapSize() -> Vector2:
	return _mapSize


func GetMapTexture() -> Texture2D:
	return _map.texture


func FinishEditing() -> void:
	_CancelDrag()
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit and is_ancestor_of(focus):
		focus.release_focus()
	_CommitCellEdit()


func SetMapData(data: DefenseMapData) -> void:
	FinishEditing()
	_data = data
	RefreshTerrain()
	_OnViewResized()
	_waves.SetData(data)
	_RefreshList()
	_Select(null)
	FitMap()


func RefreshTerrain() -> void:
	var terrain: DefenseMapData.DefenseTerrain = _data.terrain
	_map.texture = _builtinTexture if terrain == null else terrain.texture
	_mapSize = _map.texture.get_size()
	navigationView.SetTerrain(terrain)
	_UpdatePointer(_view.get_local_mouse_position())
	commandPostPlacement = _builtinPlacement
	var label: String = _builtinTexture.resource_path.get_file()
	if terrain != null:
		var service: NavigationService
		if terrain.navigation != null:
			service = NavigationService.new()
			service.navigationData = terrain.navigation
			service.Reload()
		commandPostPlacement = CommandPostPlacement.new(service, DefenseStartData.CreateStandalone().commandPostKey, _mapSize)
		label = "베이킹 완료"
		if service == null:
			label = "베이킹 필요" if terrain.bakeError.is_empty() else "베이킹 실패"
	_mapInfo.text = "%s    ·    %d × %d" % [label, _mapSize.x, _mapSize.y]
	_UpdatePlacementStatus()
	_markers.queue_redraw()


func _UpdatePlacementStatus() -> void:
	if _data.terrain != null and _data.terrain.navigation != null:
		var label: String = "베이킹 완료" if commandPostPlacement.CanPlace(_data.commandPostCell) else "지휘소 이동 필요"
		_mapInfo.text = "%s    ·    %d × %d" % [label, _mapSize.x, _mapSize.y]


func _OnViewResized() -> void:
	if _view.size.x <= 0 or _view.size.y <= 0:
		return

	var wasFitted: bool = is_equal_approx(_zoom, _fitZoom)
	_fitZoom = minf(_view.size.x / _mapSize.x, _view.size.y / _mapSize.y)
	if wasFitted or _zoom <= _fitZoom:
		FitMap()
	else:
		_UpdateView()


func _FocusLocation(world: Vector2) -> void:
	if world == Vector2.INF:
		FitMap()
		return
	_center = world
	_zoom = maxf(_fitZoom, minf(2.0, _view.size.y / 320.0))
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
	$Workspace/Canvas/MapView/Overlay.queue_redraw()
	_zoomLabel.text = "%d%%" % roundi(_zoom * 100.0)
	_UpdatePointer(_view.get_local_mouse_position())
	_markers.queue_redraw()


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
		if not event.pressed:
			if event.button_index == _dragButton:
				if _dragButton == MOUSE_BUTTON_LEFT and _cpSelected:
					_PreviewCommandPost(event.position)
					_SetCommandPost(_previewCell)
				elif _dragButton == MOUSE_BUTTON_LEFT:
					_MovePoint(event.position)
					_UpdateListEntry()
					if _selected.position != _originalPosition:
						MapChanged.emit()
				_EndDrag()
				_UpdatePointer(event.position)
			return
		if _dragButton != MOUSE_BUTTON_NONE:
			return
		if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_dragButton = event.button_index
			_view.mouse_default_cursor_shape = Control.CURSOR_DRAG
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_OnLeftPressed(event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_ZoomAt(event.position, ZOOM_STEP)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_ZoomAt(event.position, 1.0 / ZOOM_STEP)
	elif event is InputEventMouseMotion:
		if _dragButton == MOUSE_BUTTON_LEFT and _cpSelected:
			_PreviewCommandPost(event.position)
		elif _dragButton == MOUSE_BUTTON_LEFT:
			_MovePoint(event.position)
		elif _dragButton != MOUSE_BUTTON_NONE:
			_center -= event.relative / _zoom
			_UpdateView()
		_UpdatePointer(event.position)


func _EndDrag() -> void:
	_dragButton = MOUSE_BUTTON_NONE
	_view.mouse_default_cursor_shape = Control.CURSOR_CROSS if _adding else Control.CURSOR_ARROW


func _ViewToWorld(point: Vector2) -> Vector2:
	return (point - _map.position) / _zoom


func _UpdatePointer(point: Vector2) -> void:
	var hovered: DefenseSpawnPointData = null if _adding else _HitTest(point)
	if hovered != _hovered:
		_hovered = hovered
		_markers.queue_redraw()
	var world: Vector2 = _ViewToWorld(point)
	if not Rect2(Vector2.ZERO, _view.size).has_point(point) \
			or not Rect2(Vector2.ZERO, _mapSize).has_point(world):
		_ClearCoordinates()
		return

	_coordinates.text = "월드 좌표    X  %d      Y  %d" % [floori(world.x), floori(world.y)]
	_coordinates.text += navigationView.Describe(world)


func _ClearCoordinates() -> void:
	_coordinates.text = "월드 좌표    X  —      Y  —"


func _OnMapExited() -> void:
	_hovered = null
	_markers.queue_redraw()
	_ClearCoordinates()


func _HitTest(point: Vector2) -> DefenseSpawnPointData:
	if not Rect2(Vector2.ZERO, _view.size).has_point(point):
		return null
	var nearest: DefenseSpawnPointData
	var distance: float = MARKER_RADIUS
	for spawn: DefenseSpawnPointData in _data.spawnPoints:
		var current: float = point.distance_to(_map.transform * spawn.position)
		if current < distance or (current == distance and spawn == _selected):
			nearest = spawn
			distance = current
	return nearest


func _DrawMarkers() -> void:
	if _cpSelected:
		_DrawGrid()
	else:
		_DrawCommandPost(_data.commandPostCell)
	for spawn: DefenseSpawnPointData in _data.spawnPoints:
		if spawn != _selected:
			_DrawMarker(spawn)
	if _selected != null:
		_DrawMarker(_selected)
	if _cpSelected:
		_DrawCommandPost(_previewCell)


func _DrawGrid() -> void:
	var grid: DefenseDeploymentGrid = commandPostPlacement.grid
	var origin: Vector2 = _map.transform * grid.worldOrigin
	var step: float = grid.cellSize * _zoom
	var extent: Vector2 = Vector2(grid.gridSize) * step
	var ink := Color("cb913a88")
	for column: int in grid.gridSize.x + 1:
		var start := origin + Vector2(column * step, 0)
		_markers.draw_line(start, start + Vector2(0, extent.y), ink)
	for row: int in grid.gridSize.y + 1:
		var start := origin + Vector2(0, row * step)
		_markers.draw_line(start, start + Vector2(extent.x, 0), ink)


func _DrawCommandPost(cell: Vector2i) -> void:
	var grid: DefenseDeploymentGrid = commandPostPlacement.grid
	var center: Vector2 = _map.transform * grid.CellToWorldCenter(cell)
	var fill := Color("ffe2a0")
	if _cpSelected:
		fill = Color("ffbd45") if commandPostPlacement.CanPlace(cell) else Color("f16a48")
		var extent: Vector2 = Vector2.ONE * grid.cellSize * _zoom
		var rect := Rect2(center - extent * 0.5, extent)
		_markers.draw_rect(rect, Color(fill, 0.35))
		_markers.draw_rect(rect, fill, false, 3.0)
	# 성벽 모양은 화면 크기를 유지하고 점유 셀만 확대한다.
	var ink := Color("382113")
	_markers.draw_circle(center, MARKER_RADIUS + 2, ink, true, -1.0, true)
	_markers.draw_rect(Rect2(center + Vector2(-11, -6), Vector2(22, 16)), fill)
	for x: int in [-11, -3, 6]:
		_markers.draw_rect(Rect2(center + Vector2(x, -11), Vector2(5, 6)), fill)
	_markers.draw_rect(Rect2(center + Vector2(-3, 3), Vector2(6, 8)), ink)


func _DrawMarker(spawn: DefenseSpawnPointData) -> void:
	# 위치에만 맵 변환을 적용해 화면상의 반경과 글자 크기를 유지한다.
	var center: Vector2 = _map.transform * spawn.position
	var ink: Color = Color("381e10")
	var fill: Color = Color("ffe5a9")
	if spawn == _selected:
		fill = Color("ffb52e")
		_markers.draw_circle(center, MARKER_RADIUS + 5, fill, false, 3.0, true)
	elif spawn == _hovered:
		fill = Color("fff9e9")
		_markers.draw_circle(center, MARKER_RADIUS + 3, Color("e58d24"), true, -1.0, true)
	_markers.draw_circle(center, MARKER_RADIUS, ink, true, -1.0, true)
	_markers.draw_circle(center, MARKER_RADIUS - 3, fill, true, -1.0, true)
	var font: Font = _markers.get_theme_default_font()
	var label: String = str(spawn.key)
	var fontSize: int = 19 if label.length() <= 2 else 15
	var origin: Vector2 = center + Vector2(-MARKER_RADIUS, font.get_ascent(fontSize) * 0.36)
	if label.length() > 3:
		origin.x = center.x + MARKER_RADIUS + 5
		var width: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize).x
		_markers.draw_rect(Rect2(origin - Vector2(4, 18), Vector2(width + 8, 26)), fill)
		_markers.draw_string(font, origin, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize, ink)
	else:
		_markers.draw_string(font, origin, label, HORIZONTAL_ALIGNMENT_CENTER, MARKER_RADIUS * 2, fontSize, ink)


func _OnLeftPressed(point: Vector2) -> void:
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
	if _adding:
		var world: Vector2 = _ViewToWorld(point).floor()
		if not Rect2(Vector2.ZERO, _mapSize).has_point(world):
			_hint.text = "맵 안쪽을 클릭하세요.\nEsc로 추가를 취소합니다."
			return
		var spawn := DefenseSpawnPointData.new(_data.NextKey(), world)
		_data.spawnPoints.append(spawn)
		_waves.RefreshPoints()
		_RefreshList()
		_Select(spawn)
		MapChanged.emit()
		return

	var spawnHit: DefenseSpawnPointData = _HitTest(point)
	var center: Vector2 = _map.transform * commandPostPlacement.grid.CellToWorldCenter(_data.commandPostCell)
	if point.distance_to(center) <= MARKER_RADIUS + 2 and (_cpSelected or spawnHit == null):
		_Select(null, true)
		_dragButton = MOUSE_BUTTON_LEFT
		_dragStart = point
		_view.mouse_default_cursor_shape = Control.CURSOR_DRAG
		return
	if spawnHit == null and navigationView.TrySelect(point):
		_Select(null)
		return
	_Select(spawnHit)
	if _selected != null:
		_dragButton = MOUSE_BUTTON_LEFT
		_dragStart = point
		_originalPosition = _selected.position
		_view.mouse_default_cursor_shape = Control.CURSOR_DRAG


func _SelectCommandPost() -> void:
	_Select(null, true)
	_RevealCommandPost()


func _RevealCommandPost() -> void:
	var center: Vector2 = commandPostPlacement.grid.CellToWorldCenter(_data.commandPostCell)
	if not Rect2(Vector2.ZERO, _view.size).grow(-MARKER_RADIUS).has_point(_map.transform * center):
		_center = center
		_UpdateView()


func _PreviewCommandPost(point: Vector2) -> void:
	var grid: DefenseDeploymentGrid = commandPostPlacement.grid
	var origin: Vector2 = grid.CellToWorldCenter(_data.commandPostCell)
	_previewCell = grid.WorldToCell(origin + (point - _dragStart) / _zoom)
	if not Rect2(Vector2.ZERO, _view.size).has_point(point):
		_previewCell = _data.commandPostCell
	_hint.text = "놓아서 이동 · Esc로 취소" if commandPostPlacement.CanPlace(_previewCell) else "배치할 수 없는 셀입니다."
	_ShowFields()
	_markers.queue_redraw()


func _SetCommandPost(cell: Vector2i) -> void:
	if not commandPostPlacement.CanPlace(cell):
		_hint.text = "배치할 수 없는 셀입니다."
	else:
		if _data.commandPostCell != cell:
			_data.commandPostCell = cell
			_UpdatePlacementStatus()
			MapChanged.emit()
			if _dragButton == MOUSE_BUTTON_NONE:
				_RevealCommandPost()
		_hint.text = "지휘소를 드래그하거나\n셀 좌표를 입력하세요."
	_previewCell = _data.commandPostCell
	_ShowFields()
	_markers.queue_redraw()


func _MovePoint(point: Vector2) -> void:
	var position: Vector2 = _originalPosition + ((point - _dragStart) / _zoom).round()
	if not Rect2(Vector2.ZERO, _mapSize).has_point(position) \
			or not Rect2(Vector2.ZERO, _view.size).has_point(point):
		position = _originalPosition
		_hint.text = "맵 밖으로 이동할 수 없습니다."
	else:
		_hint.text = "드래그로 이동 · Delete로 삭제"
	_selected.position = position
	_ShowFields()
	_markers.queue_redraw()


func _CancelDrag() -> void:
	if _dragButton == MOUSE_BUTTON_LEFT:
		if _cpSelected:
			_previewCell = _data.commandPostCell
		else:
			_selected.position = _originalPosition
		_ShowFields()
		_markers.queue_redraw()
	_EndDrag()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or (focus != null and navigationView.is_ancestor_of(focus)) or IsDialogVisible():
		return
	if event.keycode == KEY_ESCAPE:
		_CancelDrag()
		_Select(null)
	elif event.keycode == KEY_DELETE and _selected != null \
			and _dragButton == MOUSE_BUTTON_NONE and not _waves.HasPanelFocus():
		_DeleteSelected()
	else:
		return
	get_viewport().set_input_as_handled()


func _ToggleAdd() -> void:
	var start: bool = not _adding
	_Select(null)
	if not start:
		return
	if _data.NextKey() < 0:
		_hint.text = "최대 Key에 도달했습니다."
		return
	_adding = true
	_add.text = "추가 취소"
	_hint.text = "맵을 클릭해 위치를 지정하세요.\nEsc로 추가를 취소합니다."
	_view.mouse_default_cursor_shape = Control.CURSOR_CROSS


func _DeleteSelected() -> void:
	if _selected == null:
		return
	var linked: int = 0
	for wave: DefenseSpawnData in _data.waves:
		if wave.spawnPointKey == _selected.key:
			linked += 1
	if linked > 0:
		_deletePoint.dialog_text = "Key %d에 연결된 웨이브 %d건도 함께 삭제하시겠습니까?" % [_selected.key, linked]
		_deletePoint.popup_centered(Vector2i(660, 180))
		return
	_RemovePoint()


func _RemovePoint() -> void:
	for i: int in range(_data.waves.size() - 1, -1, -1):
		if _data.waves[i].spawnPointKey == _selected.key:
			_data.waves.remove_at(i)
	_data.spawnPoints.erase(_selected)
	_waves.RefreshPoints()
	_RefreshList()
	_Select(null)
	MapChanged.emit()


func _OnWavePointSelected(key: int) -> void:
	for point: DefenseSpawnPointData in _data.spawnPoints:
		if point.key == key:
			_Select(point)
			return


func _OnListSelected(index: int) -> void:
	_Select(_data.spawnPoints[index])


func _Select(spawn: DefenseSpawnPointData, commandPost: bool = false) -> void:
	_CommitCellEdit()
	_adding = false
	_add.text = "+  스폰 추가"
	_EndDrag()
	_selected = spawn
	_cpSelected = commandPost
	_previewCell = _data.commandPostCell
	_properties.text = "지휘소 셀" if commandPost else "선택 속성"
	_keyLabel.visible = not commandPost
	_key.visible = not commandPost
	_delete.visible = not commandPost
	_restore.visible = commandPost
	_waves.SetSelectedPoint(spawn)
	_list.deselect_all()
	if spawn != null:
		_list.select(_data.spawnPoints.find(spawn))
		_list.ensure_current_is_visible()
		_hint.text = "드래그로 이동 · Delete로 삭제"
	elif commandPost:
		_hint.text = "지휘소를 드래그하거나\n셀 좌표를 입력하세요."
	else:
		_hint.text = "맵의 마커나 목록에서\n스폰 위치를 선택하세요."
	_delete.disabled = spawn == null
	_key.editable = spawn != null
	_x.editable = spawn != null or commandPost
	_y.editable = spawn != null or commandPost
	_ShowFields()
	_markers.queue_redraw()


func _RefreshList() -> void:
	_list.clear()
	for spawn: DefenseSpawnPointData in _data.spawnPoints:
		_list.add_item(_ListText(spawn))


func _ListText(spawn: DefenseSpawnPointData) -> String:
	return "Key %d     (%d, %d)" % [spawn.key, spawn.position.x, spawn.position.y]


func _UpdateListEntry() -> void:
	_list.set_item_text(_data.spawnPoints.find(_selected), _ListText(_selected))


func _ShowFields() -> void:
	_commandPost.text = "지휘소     %s" % _data.commandPostCell
	if _cpSelected:
		_x.text = str(_previewCell.x)
		_y.text = str(_previewCell.y)
		return
	_key.text = str(_selected.key) if _selected != null else ""
	_x.text = str(int(_selected.position.x)) if _selected != null else ""
	_y.text = str(int(_selected.position.y)) if _selected != null else ""


func _OnSubmitted(_text: String, field: LineEdit) -> void:
	field.release_focus()
	_CommitCellEdit()


func _OnFieldFocusExited() -> void:
	if not _cpSelected:
		_ApplyFields()
		return
	# X와 Y 사이에 포커스가 이동하면 두 좌표를 모두 입력한 뒤 배치를 검사한다.
	_cellEditPending = true
	_CommitCellEdit.call_deferred()


func _CommitCellEdit() -> void:
	if not _cellEditPending or _x.has_focus() or _y.has_focus():
		return
	_cellEditPending = false
	_ApplyFields()


func _ApplyFields() -> void:
	if _cpSelected:
		var size: Vector2i = commandPostPlacement.grid.gridSize
		if not DefenseMapData.IsUnsignedInteger(_x.text.strip_edges()) \
				or not DefenseMapData.IsUnsignedInteger(_y.text.strip_edges()) \
				or _x.text.to_int() >= size.x or _y.text.to_int() >= size.y:
			_hint.text = "셀 범위   X 0~%d  Y 0~%d" % [size.x - 1, size.y - 1]
			_ShowFields()
			return
		_SetCommandPost(Vector2i(_x.text.to_int(), _y.text.to_int()))
		return
	if _selected == null:
		return
	var error: String = _ValidateFields()
	if not error.is_empty():
		_hint.text = error
		_ShowFields()
		return
	var key: int = _key.text.to_int()
	var position: Vector2 = Vector2(_x.text.to_int(), _y.text.to_int())
	if _selected.key != key or _selected.position != position:
		if _selected.key != key:
			for wave: DefenseSpawnData in _data.waves:
				if wave.spawnPointKey == _selected.key:
					wave.spawnPointKey = key
			_selected.key = key
			_waves.RefreshPoints()
		_selected.position = position
		MapChanged.emit()
	_UpdateListEntry()
	_ShowFields()
	_hint.text = "드래그로 이동 · Delete로 삭제"
	_markers.queue_redraw()


func _ValidateFields() -> String:
	for field: LineEdit in [_key, _x, _y]:
		var number: String = field.text.strip_edges()
		if not number.is_valid_int():
			return "정수로 입력하세요."
		if number.begins_with("-"):
			return "Key와 좌표는 0 이상이어야 합니다."
		# to_int()는 범위를 넘으면 엔진 오류를 출력한다.
		number = number.trim_prefix("+").lstrip("0")
		if not number.is_empty() and not DefenseMapData.IsUnsignedInteger(number):
			return "입력한 숫자가 너무 큽니다."
		field.text = "0" if number.is_empty() else number
	var key: int = _key.text.to_int()
	if _data.HasOtherKey(key, _selected):
		return "이미 사용 중인 Key입니다."
	if not Rect2(Vector2.ZERO, _mapSize).has_point(Vector2(_x.text.to_int(), _y.text.to_int())):
		return "좌표가 맵 범위를 벗어났습니다."
	return ""
