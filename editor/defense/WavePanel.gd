extends VBoxContainer

signal WavesChanged
signal PointSelected(key: int)

const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const Point = DefenseMapData.DefenseSpawnPointData

enum Mode { ADD, EDIT, DUPLICATE }

@onready var _toggle: BasicButton = $Paper/Column/Bar/Toggle
@onready var _summary: Label = $Paper/Column/Bar/Summary
@onready var _filter: OptionButton = $Paper/Column/Bar/Filter
@onready var _add: BasicButton = $Paper/Column/Bar/Add
@onready var _edit: BasicButton = $Paper/Column/Bar/Edit
@onready var _duplicate: BasicButton = $Paper/Column/Bar/Duplicate
@onready var _delete: BasicButton = $Paper/Column/Bar/Delete
@onready var _list: Tree = $Paper/Column/List
@onready var _dialog: ConfirmationDialog = $Dialog
@onready var _time: LineEdit = $Dialog/Form/Fields/Time
@onready var _point: OptionButton = $Dialog/Form/Fields/Point
@onready var _enemy: OptionButton = $Dialog/Form/Fields/Enemy
@onready var _count: LineEdit = $Dialog/Form/Fields/Count
@onready var _hint: Label = $Dialog/Form/Hint

var _data: DefenseMapData
var _selectedPoint: Point
var _filterPoint: Point
var _selected: DefenseSpawnData
var _editing: DefenseSpawnData


func _ready() -> void:
	for option: OptionButton in [_filter, _point, _enemy]:
		option.get_popup().theme = _dialog.theme
		option.add_theme_stylebox_override("hover_pressed", option.get_theme_stylebox("normal"))
		option.add_theme_color_override("font_hover_pressed_color", option.get_theme_color("font_color"))
		option.add_theme_color_override("icon_normal_color", Color("593217"))
	for enemy: CharacterData in GameDataManager.GetCharacterDataByType(CharacterType.ENEMY):
		_enemy.add_item(enemy.characterName)
		_enemy.set_item_metadata(_enemy.item_count - 1, enemy.characterKey)
	var titles: Array[String] = ["등장 시간", "스폰 위치", "몬스터", "수량"]
	for column: int in titles.size():
		_list.set_column_title(column, titles[column])
	_toggle.pressed.connect(_Toggle)
	_filter.item_selected.connect(_FilterByPoint)
	_list.item_selected.connect(_OnSelected)
	_list.item_activated.connect(_ShowForm.bind(Mode.EDIT))
	_add.pressed.connect(_ShowForm.bind(Mode.ADD))
	_edit.pressed.connect(_ShowForm.bind(Mode.EDIT))
	_duplicate.pressed.connect(_ShowForm.bind(Mode.DUPLICATE))
	_delete.pressed.connect(_Delete)
	_dialog.confirmed.connect(_Apply)
	resized.connect(_FitFilter)
	_FitFilter()


func _FitFilter() -> void:
	# 양쪽 패널을 함께 열어도 필터와 편집 버튼이 작업 영역 안에 남도록 한다.
	var compact: bool = size.x < 1150.0
	_filter.custom_minimum_size.x = 190.0 if compact else 315.0
	_add.custom_minimum_size.x = 100.0 if compact else 124.0
	for button: BasicButton in [_edit, _duplicate, _delete]:
		button.custom_minimum_size.x = 80.0 if compact else 104.0
	if _data != null and _data.spawnPoints.is_empty():
		_ShowEmptySummary()


func _ShowEmptySummary() -> void:
	_summary.tooltip_text = "스폰 위치를 먼저 추가하세요."
	_summary.text = "스폰 위치 필요" if size.x < 1150.0 else _summary.tooltip_text


func SetData(data: DefenseMapData) -> void:
	_data = data
	_selected = null
	_selectedPoint = null
	_filterPoint = null
	_editing = null
	RefreshPoints()


func RefreshPoints() -> void:
	if not _data.spawnPoints.has(_filterPoint):
		_filterPoint = null
	if not _data.waves.has(_selected):
		_selected = null
	_filter.clear()
	_filter.add_item("모든 스폰 위치")
	_point.clear()
	for point: Point in _data.spawnPoints:
		var label: String = "Key %d" % point.key
		_filter.add_item(label)
		_point.add_item(label)
		if point == _filterPoint:
			_filter.select(_filter.item_count - 1)
	_add.SetDisabled(_point.item_count == 0 or _enemy.item_count == 0)
	_Refresh()


func SetSelectedPoint(point: Point) -> void:
	_selectedPoint = point
	if _selected != null and (point == null or _selected.spawnPointKey != point.key):
		_selected = null
		_list.deselect_all()
		_UpdateButtons()


func IsEditing() -> bool:
	return _dialog.visible


func HasPanelFocus() -> bool:
	var focus: Control = get_viewport().gui_get_focus_owner()
	return focus != null and is_ancestor_of(focus)


func _Toggle() -> void:
	_list.visible = not _list.visible
	_toggle.textKey = "웨이브 접기" if _list.visible else "웨이브 펼치기"
	for control: Control in [_filter, _add, _edit, _duplicate, _delete]:
		control.visible = _list.visible


func _FilterByPoint(index: int) -> void:
	_filterPoint = null if index == 0 else _data.spawnPoints[index - 1]
	_selected = null
	if _filterPoint != null:
		PointSelected.emit(_filterPoint.key)
	_Refresh()


func _Refresh() -> void:
	_list.clear()
	var root: TreeItem = _list.create_item()
	var total: int = 0
	var rows: int = 0
	for wave: DefenseSpawnData in _data.waves:
		if _filterPoint != null and wave.spawnPointKey != _filterPoint.key:
			continue
		var row: TreeItem = _list.create_item(root)
		row.set_metadata(0, wave)
		row.set_text(0, _Seconds(wave.spawnTimeMs) + "초")
		row.set_text(1, "Key %d" % wave.spawnPointKey)
		row.set_text(2, GameDataManager.GetCharacterData(wave.characterKey).characterName)
		row.set_text(3, "%d마리" % wave.count)
		for column: int in 4:
			row.set_text_alignment(column, HORIZONTAL_ALIGNMENT_CENTER)
		if wave == _selected:
			row.select(0)
		rows += 1
		total = total + wave.count if DefenseMapData.CanAddCount(total, wave.count) else -1
	_summary.text = "%d건   ·   %d마리" % [rows, total] if total >= 0 else "전체 수량 범위 초과"
	_summary.tooltip_text = _summary.text
	if _data.spawnPoints.is_empty():
		_ShowEmptySummary()
	if _selected != null:
		_list.scroll_to_item(_list.get_selected())
	_UpdateButtons()


func _UpdateButtons() -> void:
	for button: BasicButton in [_edit, _duplicate, _delete]:
		button.SetDisabled(_selected == null)


func _OnSelected() -> void:
	_selected = _list.get_selected().get_metadata(0)
	_UpdateButtons()
	PointSelected.emit(_selected.spawnPointKey)


func _Delete() -> void:
	if _selected == null:
		return
	_data.waves.erase(_selected)
	_selected = null
	_Refresh()
	WavesChanged.emit()


func _ShowForm(mode: Mode) -> void:
	if mode != Mode.ADD and _selected == null:
		return
	_editing = _selected if mode == Mode.EDIT else null
	var source: DefenseSpawnData = _selected if mode != Mode.ADD else null
	var point: Point = _selectedPoint if _selectedPoint != null else _filterPoint
	if source != null:
		for candidate: Point in _data.spawnPoints:
			if candidate.key == source.spawnPointKey:
				point = candidate
				break
	_point.select(_data.spawnPoints.find(point) if point != null else 0)
	_enemy.select(0)
	if source != null:
		for index: int in _enemy.item_count:
			if _enemy.get_item_metadata(index) == source.characterKey:
				_enemy.select(index)
				break
	_time.text = _Seconds(source.spawnTimeMs) if source != null else "0.000"
	_count.text = str(source.count) if source != null else "1"
	_hint.text = "전투 시작 기준으로 초 단위 소수점 셋째 자리까지 입력하세요."
	_dialog.title = ["웨이브 추가", "웨이브 수정", "웨이브 복제"][mode]
	_dialog.popup_centered(Vector2i(600, 430))
	_time.grab_focus()


func _Seconds(milliseconds: int) -> String:
	@warning_ignore("integer_division")
	return "%d.%03d" % [milliseconds / 1000, milliseconds % 1000]


func _ParseTime(text: String) -> int:
	var parts: PackedStringArray = text.strip_edges().split(".")
	if parts.size() > 2 or not DefenseMapData.IsUnsignedInteger(parts[0]):
		return -1
	var fraction: String = parts[1] if parts.size() == 2 else "0"
	if fraction.length() > 3 or not DefenseMapData.IsUnsignedInteger(fraction):
		return -1
	var digits: String = (parts[0] + fraction.rpad(3, "0")).lstrip("0")
	if digits.is_empty():
		return 0
	return digits.to_int() if DefenseMapData.IsUnsignedInteger(digits) else -1


func _Apply() -> void:
	var timeMs: int = _ParseTime(_time.text)
	if timeMs < 0:
		_hint.text = "0 이상의 시간을 소수점 셋째 자리까지 입력하세요."
		return
	var countText: String = _count.text.strip_edges()
	if not DefenseMapData.IsUnsignedInteger(countText) or countText.to_int() < 1:
		_hint.text = "수량은 1 이상 9223372036854775807 이하의 정수여야 합니다."
		return
	var count: int = countText.to_int()
	if not _data.CanSetCount(count, _editing):
		_hint.text = "전체 등장 수량이 64비트 정수 범위를 초과합니다."
		return
	var point: Point = _data.spawnPoints[_point.selected]
	var enemyKey: int = _enemy.get_item_metadata(_enemy.selected)
	var wave := DefenseSpawnData.new(timeMs, point.key, enemyKey, count)
	if _editing == null:
		_data.waves.append(wave)
	else:
		_data.waves[_data.waves.find(_editing)] = wave
	_data.SortWaves()
	_selected = wave
	if _filterPoint != null and _filterPoint != point:
		_filterPoint = null
		_filter.select(0)
	_dialog.hide()
	_Refresh()
	PointSelected.emit(point.key)
	WavesChanged.emit()
