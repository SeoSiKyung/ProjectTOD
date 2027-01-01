extends VBoxContainer

signal DefenseRequested

const DefenseMapEditor = preload("res://editor/defense/DefenseMapEditor.gd")

@onready var _folders: VBoxContainer = %Folders
@onready var _defense: Button = %Defense
@onready var _entry: Button = %SpawnData
@onready var _map: TextureRect = %Map
@onready var _markers: Control = %Markers
@onready var _waves: Tree = %Waves
@onready var _maskMaterial: ShaderMaterial = _map.material

var _data: DefenseMapEditor.DefenseMapData


func _ready() -> void:
	%CreateDefense.pressed.connect(DefenseRequested.emit)
	_entry.pressed.connect(DefenseRequested.emit)
	_entry.icon = get_theme_icon("file", "FileDialog")
	for button: Button in _folders.get_children():
		if button != _entry:
			button.icon = get_theme_icon("folder", "FileDialog")
			button.pressed.connect(_SelectFolder.bind(button))
	_markers.draw.connect(_DrawSpawnPoints)
	theme_changed.connect(_markers.queue_redraw)
	_waves.set_column_expand_ratio(2, 2)
	for column: int in _waves.columns:
		_waves.set_column_title(column, ["시간", "지점", "유닛", "수량"][column])


func ClosePreview() -> void:
	$DatabaseWindow.hide()
	# 다른 맵을 여는 동안 이전 지형과 베이크가 홈에 남지 않도록 한다.
	hide()
	_map.texture = null
	_data = null
	_waves.clear()


func ShowDefense(title: String, editor: DefenseMapEditor) -> void:
	show()
	_defense.button_pressed = true
	_data = null if editor == null else editor.GetMapData()
	_map.texture = null if editor == null else editor.GetMapTexture()
	_map.material = _maskMaterial if _data != null and _data.terrain == null else null
	if _map.material != null:
		_maskMaterial.set_shader_parameter("cell_size", float(editor.commandPostPlacement.grid.cellSize))
	_markers.queue_redraw()
	%MapTitle.text = title
	if _data != null:
		%Summary.text = "스폰 지점 %d개    ·    등장 예약 %d건" % [_data.spawnPoints.size(), _data.waves.size()]
		var root: TreeItem = _waves.create_item()
		for wave: DefenseSpawnData in _data.waves:
			var row: TreeItem = _waves.create_item(root)
			row.set_text(0, "%s초" % String.num(wave.spawnTimeMs / 1000.0, 3))
			row.set_text(1, str(wave.spawnPointKey))
			row.set_text(2, GameDataManager.GetCharacterData(wave.characterKey).characterName)
			row.set_text(3, str(wave.count))
			for column: int in _waves.columns:
				row.set_text_alignment(column, HORIZONTAL_ALIGNMENT_CENTER)
				row.set_selectable(column, false)
	_SelectFolder(_defense)


func _SelectFolder(button: Button) -> void:
	var hasMap: bool = button == _defense and _data != null
	%Section.text = "스폰 데이터" if hasMap else button.text
	_entry.visible = hasMap
	%Preview.visible = hasMap
	%Details.visible = hasMap
	%Empty.visible = not hasMap
	%Empty.text = "열린 맵이 없습니다." if button == _defense else "폴더가 비어 있습니다."
	%Path.text = button.text


func _DrawSpawnPoints() -> void:
	if _data == null:
		return
	# KEEP_ASPECT_CENTERED의 여백을 제외한 실제 지도 위에 스폰 키를 표시한다.
	var textureSize: Vector2 = _map.texture.get_size()
	var scaleFactor: float = minf(_map.size.x / textureSize.x, _map.size.y / textureSize.y)
	var offset: Vector2 = (_map.size - textureSize * scaleFactor) * 0.5
	var font: Font = get_theme_default_font()
	var fontSize: int = get_theme_font_size("font_size", "EditorMuted")
	var ink: Color = get_theme_color("marker_outline", "EditorMap")
	var fill: Color = get_theme_color("marker", "EditorMap")
	for point in _data.spawnPoints:
		var center: Vector2 = offset + point.position * scaleFactor
		var key: String = str(point.key)
		var width: float = font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize).x
		var radius: float = maxf(16, width / 2 + 4)
		_markers.draw_circle(center, radius + 2, ink, true, -1, true)
		_markers.draw_circle(center, radius, fill, true, -1, true)
		_markers.draw_string(font, center + Vector2(-width / 2, font.get_ascent(fontSize) * 0.36),
				key, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize, ink)
