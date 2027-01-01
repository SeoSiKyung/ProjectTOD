extends PanelContainer

signal FocusRequested(world: Vector2)

const Terrain = preload("res://editor/defense/DefenseTerrain.gd")
const INK := Color("301f17")
const CLEAR := Color("ffed91")
const WARNING := Color("ff962d")
const ERROR := Color("ff3831")

@onready var _mask: CheckBox = $Column/Layers/Mask
@onready var _blocked: CheckBox = $Column/Layers/Blocked
@onready var _regions: CheckBox = $Column/Layers/Regions
@onready var _portals: CheckBox = $Column/Layers/Portals
@onready var _anchors: CheckBox = $Column/Layers/Anchors
@onready var _opacity: HSlider = $Column/Opacity
@onready var _size: OptionButton = $Column/Size
@onready var _list: ItemList = $Column/List
@onready var _detail: Label = $Column/Detail
@onready var _issues: ItemList = $Column/Issues
@onready var _showIssues: CheckBox = $Column/Layers/Issues

var _map: Sprite2D
var _layer: Control
var _terrain: Terrain
var _nav: NavigationData
var _maskTexture: Texture2D
var _regionTexture: ImageTexture
var _blockedTexture: ImageTexture
var _selected: int = -1
var _errorTexture: ImageTexture
var _errorPoint := Vector2.INF
var _placementPoint := Vector2.INF
var _placementMessage: String = ""


func Initialize(map: Sprite2D, layer: Control) -> void:
	_map = map
	_layer = layer
	_layer.draw.connect(_Draw)
	for toggle: CheckBox in [_mask, _blocked, _regions, _portals, _anchors, _showIssues]:
		toggle.toggled.connect(_Refresh.unbind(1))
	_issues.item_clicked.connect(_OnIssueClicked)
	_issues.item_activated.connect(_OnIssueClicked.bind(Vector2.ZERO, MOUSE_BUTTON_LEFT))
	_opacity.value_changed.connect(_SetOpacity)
	_SetOpacity(_opacity.value)
	_size.get_popup().theme = theme
	_size.item_selected.connect(_RefreshList.unbind(1))
	_list.item_selected.connect(_Select)
	_list.empty_clicked.connect(_Select.bind(-1).unbind(2))


func SetTerrain(terrain: Terrain) -> void:
	_terrain = terrain
	_nav = preload("res://maps/2_navigation.res") if terrain == null else terrain.navigation
	_maskTexture = null
	_regionTexture = null
	_blockedTexture = null
	_errorTexture = null
	_errorPoint = Vector2.INF
	_placementPoint = Vector2.INF
	_placementMessage = ""
	_selected = -1
	_size.clear()
	if _nav != null:
		for footprint: NavigationFootprintData in _nav.footprints:
			_size.add_item("유닛 반폭    %d px" % footprint.halfSize)
		_size.select(0)
		$Column/Summary.text = "Region %d개   ·   Portal %d개" % [_nav.regions.size(), _nav.portals.size()]
	else:
		$Column/Summary.text = "베이킹 필요" if terrain.bakeError.is_empty() else "베이킹 실패"
	for control: BaseButton in [_regions, _blocked, _portals, _anchors, _size]:
		control.disabled = _nav == null
	$Column/Connections.visible = _nav != null
	_list.visible = _nav != null
	_size.visible = _nav != null
	_RefreshIssues()
	_RefreshList()


func Toggle() -> void:
	visible = not visible
	_layer.visible = visible
	_Refresh()


func _SetOpacity(value: float) -> void:
	$Column/OpacityText.text = "불투명도    %d%%" % int(value)
	_layer.self_modulate.a = value / 100.0


func _RefreshList() -> void:
	_list.clear()
	if _nav != null:
		for portal: NavigationPortalData in _nav.portals:
			var count: int = _Anchors(portal.id).size()
			var status: String = "통과 가능" if count else "통과 불가"
			_list.add_item("P%d    %d ↔ %d    ·    %s" % [portal.id, portal.regionA, portal.regionB, status])
		if _selected >= 0:
			_list.select(_selected)
	_Refresh()


func _Anchors(id: int) -> PackedVector2Array:
	return _nav.footprints[_size.selected].portals[id].anchors


func _Select(id: int) -> void:
	if _selected != id:
		_regionTexture = null
	_selected = id
	if id >= 0:
		if _placementPoint != Vector2.INF and _issues.is_selected(0):
			_issues.deselect_all()
		_list.select(id)
		_list.ensure_current_is_visible()
	else:
		_list.deselect_all()
	_Refresh()


func _Refresh() -> void:
	if not visible:
		return
	if _mask.button_pressed and _maskTexture == null:
		_maskTexture = _map.texture if _terrain == null else ImageTexture.create_from_image(_terrain.mask)
	if _nav == null:
		_detail.text = "마스크를 확인한 뒤 지형을 베이킹하세요."
		if not _terrain.bakeError.is_empty():
			_detail.text = _terrain.bakeError
			if _errorTexture == null and _terrain.errorLocation != null:
				_PrepareError(_terrain.errorLocation)
			if _errorPoint != Vector2.INF:
				_detail.text += "\n위치   X %d    Y %d" % [_errorPoint.x, _errorPoint.y]
	else:
		if _regions.button_pressed and _regionTexture == null:
			_regionTexture = _RegionTexture(_nav.gridSize, _nav.regionMap, _SelectedRegions())
		if _blocked.button_pressed and _blockedTexture == null:
			var image := Image.create_empty(_nav.gridSize.x, _nav.gridSize.y, false, Image.FORMAT_RGBA8)
			for i: int in _nav.blocked.size():
				if _nav.blocked[i] != 0:
					image.set_pixel(i % _nav.gridSize.x, Math.DivideInt(i, _nav.gridSize.x), Color.BLACK)
			_blockedTexture = ImageTexture.create_from_image(image)
		_detail.text = "지도나 목록에서 Portal을 선택하면 양쪽 Region을 강조합니다."
		if _selected >= 0:
			var p: NavigationPortalData = _nav.portals[_selected]
			_detail.text = "P%d    Region %d ↔ %d\nAnchor %d개   ·   %s" % [
				p.id, p.regionA, p.regionB, _Anchors(p.id).size(),
				"통과 불가" if _Anchors(p.id).is_empty() else "통과 가능"]
		if _placementPoint != Vector2.INF and _issues.is_selected(0):
			_detail.text = _placementMessage
	_layer.queue_redraw()


func SetPlacementError(point: Vector2, message: String) -> void:
	if point == _placementPoint and message == _placementMessage:
		return
	_placementPoint = point
	_placementMessage = message
	_RefreshIssues()
	_Refresh()


func _RefreshIssues() -> void:
	_issues.clear()
	if _nav == null and not _terrain.bakeError.is_empty():
		var location: NavigationBaker.BakeLocation = _terrain.errorLocation
		var label: String = "전체 맵"
		if location != null and not location.cells.is_empty():
			label = "Portal %d" % location.portalId if location.portalId >= 0 else "장애물과 Portal 중첩"
		_issues.add_item("오류    " + label)
		_issues.set_item_tooltip(0, _terrain.bakeError)
	elif _nav != null:
		if _placementPoint != Vector2.INF:
			_issues.add_item("오류    전투 배치 확인")
			_issues.set_item_tooltip(0, _placementMessage)
		for i: int in _nav.footprints.size():
			var fp: NavigationFootprintData = _nav.footprints[i]
			for p: NavigationPortalData in _nav.portals:
				if fp.portals[p.id].anchors.is_empty():
					var row: int = _issues.add_item("경고    P%d · %dpx 통과 불가" % [p.id, fp.halfSize])
					_issues.set_item_metadata(row, Vector2i(p.id, i))
	_issues.visible = _issues.item_count > 0
	$Column/Checks.text = "검사  ·  선택하면 위치로 이동" if _issues.visible else ("검사  ·  이상 없음" if _nav != null else "검사 대기")


func _OnIssueClicked(row: int, _pos: Vector2, button: int) -> void:
	if button != MOUSE_BUTTON_LEFT:
		return
	_showIssues.button_pressed = true
	var warning: Variant = _issues.get_item_metadata(row)
	if warning is Vector2i:
		_size.select(warning.y)
		_portals.button_pressed = true
		_RefreshList()
		_Select(warning.x)
		var p: NavigationPortalData = _nav.portals[warning.x]
		FocusRequested.emit(_nav.worldOrigin + (Vector2(p.startCell + p.endCell) + Vector2.ONE) * (0.5 * _nav.cellSize))
	else:
		_Refresh()
		FocusRequested.emit(_errorPoint if _nav == null else _placementPoint)


func _PrepareError(location: NavigationBaker.BakeLocation) -> void:
	if location.cells.is_empty():
		return
	var grid := Vector2i(Vector2(_terrain.mask.get_size()) / Terrain.CELL_SIZE)
	var image := Image.create_empty(grid.x, grid.y, false, Image.FORMAT_RGBA8)
	var bounds := Rect2i(location.cells[0], Vector2i.ONE)
	for cell: Vector2i in location.cells:
		image.set_pixelv(cell, ERROR)
		bounds = bounds.merge(Rect2i(cell, Vector2i.ONE))
	_errorPoint = (Vector2(bounds.position) + Vector2(bounds.size) * 0.5) * Terrain.CELL_SIZE
	_errorTexture = ImageTexture.create_from_image(image)
	if not location.regionMap.is_empty():
		_regionTexture = _RegionTexture(grid, location.regionMap, location.regionIds)


func _SelectedRegions() -> Array[int]:
	if _selected < 0:
		return []
	var p: NavigationPortalData = _nav.portals[_selected]
	return [p.regionA, p.regionB]


# 카메라 이동과 확대에는 이미 만든 셀 텍스처를 그대로 쓴다.
func _RegionTexture(grid: Vector2i, ids: PackedInt32Array, highlight: Array[int]) -> ImageTexture:
	var image := Image.create_empty(grid.x, grid.y, false, Image.FORMAT_RGBA8)
	var colors: Dictionary[int, Color] = {}
	for i: int in ids.size():
		var id: int = ids[i]
		if id < 0:
			continue
		if not colors.has(id):
			var alpha: float = 1.0 if highlight.is_empty() or id in highlight else 0.18
			colors[id] = Color.from_hsv(fmod(0.48 + 0.618034 * id, 1.0), 0.75, 0.95, alpha)
		image.set_pixel(i % grid.x, Math.DivideInt(i, grid.x), colors[id])
	return ImageTexture.create_from_image(image)


func Describe(world: Vector2) -> String:
	if not visible or _nav == null:
		return ""
	var cell := Vector2i((world - _nav.worldOrigin).floor() / _nav.cellSize)
	if not Rect2i(Vector2i.ZERO, _nav.gridSize).has_point(cell):
		return ""
	var i: int = cell.y * _nav.gridSize.x + cell.x
	if _nav.blocked[i]:
		return "     ·     장애물"
	if _nav.portalMap[i]:
		return "     ·     Portal"
	return "     ·     Region %d" % _nav.regionMap[i]


func _Point(cell: Vector2i) -> Vector2:
	return _map.transform * (_nav.worldOrigin + (Vector2(cell) + Vector2(0.5, 0.5)) * _nav.cellSize)


func TrySelect(point: Vector2) -> bool:
	if not visible or _nav == null or not _portals.button_pressed:
		return false
	var best: float = 12.0
	var id: int = -1
	for p: NavigationPortalData in _nav.portals:
		var a: Vector2 = _Point(p.startCell)
		var b: Vector2 = _Point(p.endCell)
		var hit: Vector2 = a if a == b else Geometry2D.get_closest_point_to_segment(point, a, b)
		var distance: float = hit.distance_to(point)
		if distance < best:
			best = distance
			id = p.id
	if id >= 0 or _selected >= 0:
		_Select(id)
	return id >= 0


func _Draw() -> void:
	if not visible:
		return
	var rect := Rect2(_map.position, _map.texture.get_size() * _map.scale)
	if _mask.button_pressed and _maskTexture != null:
		_layer.draw_texture_rect(_maskTexture, rect, false)
	if _nav == null:
		if _showIssues.button_pressed and _errorTexture != null:
			if _regionTexture != null:
				_layer.draw_texture_rect(_regionTexture, rect, false)
			_layer.draw_texture_rect(_errorTexture, rect, false)
			_DrawError(_map.transform * _errorPoint)
		return
	if _blocked.button_pressed and _blockedTexture != null:
		_layer.draw_texture_rect(_blockedTexture, rect, false)
	if _regions.button_pressed and _regionTexture != null:
		_layer.draw_texture_rect(_regionTexture, rect, false)
	if _showIssues.button_pressed and _placementPoint != Vector2.INF:
		_DrawError(_map.transform * _placementPoint)
	if not _portals.button_pressed and not _anchors.button_pressed:
		return
	for portal: NavigationPortalData in _nav.portals:
		var a: Vector2 = _Point(portal.startCell)
		var b: Vector2 = _Point(portal.endCell)
		var anchors: PackedVector2Array = _Anchors(portal.id)
		var color: Color = WARNING if anchors.is_empty() else CLEAR
		if _portals.button_pressed:
			var width: float = 7.0 if _selected == portal.id else 4.0
			if a == b:
				_layer.draw_circle(a, width + 3.0, INK)
				_layer.draw_circle(a, width, color)
			else:
				_layer.draw_line(a, b, INK, width + 4.0, true)
				_layer.draw_line(a, b, color, width, true)
			var label: String = "P%d" % portal.id
			var pos := a + Vector2(8, -9)
			if pos.y < 22:
				pos.y = a.y + 24
			var font: Font = _layer.get_theme_default_font()
			_layer.draw_string_outline(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, INK)
			_layer.draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, color)
		if _anchors.button_pressed:
			for anchor: Vector2 in anchors:
				var point: Vector2 = _map.transform * anchor
				_layer.draw_circle(point, 7, INK, true, -1, true)
				_layer.draw_circle(point, 4, Color.WHITE, true, -1, true)


func _DrawError(point: Vector2) -> void:
	_layer.draw_circle(point, 28, INK, false, 8, true)
	_layer.draw_circle(point, 28, ERROR, false, 5, true)
	_layer.draw_string_outline(_layer.get_theme_default_font(), point + Vector2(34, -8), "오류", HORIZONTAL_ALIGNMENT_LEFT, -1, 21, 6, INK)
	_layer.draw_string(_layer.get_theme_default_font(), point + Vector2(34, -8), "오류", HORIZONTAL_ALIGNMENT_LEFT, -1, 21, Color.WHITE)
