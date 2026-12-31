extends VBoxContainer

const AnchorOverlay = preload("res://editor/spriteBaker/SpriteAnchorOverlay.gd")
const ExportController = preload("res://editor/spriteBaker/SpriteExportController.gd")
const AnimationData = preload("res://scripts/data/types/SpriteAnimationData.gd")
const AnimationFile = preload("res://scripts/data/SpriteAnimationFile.gd")
const StyleSettings = preload("res://editor/spriteBaker/SpriteStyleSettings.gd")
const SpriteStyleController = preload("res://editor/spriteBaker/SpriteStyleController.gd")
const SpriteBakeController = preload("res://editor/spriteBaker/SpriteBakeController.gd")
const SpriteModelLoader = preload("res://editor/spriteBaker/SpriteModelLoader.gd")
const SpritePreview = preload("res://editor/spriteBaker/SpritePreview.gd")
const SpriteAnimationController = preload("res://editor/spriteBaker/SpriteAnimationController.gd")

enum ImportKind { CHARACTER, ANIMATION, EQUIPMENT }

@export var anchorColors: PackedColorArray

@onready var tools: HBoxContainer = $Tools
@onready var _preview: SpritePreview = $Viewport/Preview
@onready var _viewport: SubViewport = $Viewport
@onready var _picker: FileDialog = $Picker
@onready var _clips: OptionButton = $Clips/List
@onready var _time: HSlider = $Timeline/Time
@onready var _status: Label = $Status
@onready var _guides: ColorRect = %Guides

var _style: SpriteStyleController = SpriteStyleController.new()
var _custom: StyleSettings = StyleSettings.new(StyleSettings.Preset.CUSTOM)
var _presets: OptionButton = OptionButton.new()
var _customBase: int = StyleSettings.Preset.DEFAULT
var _fields: Dictionary[StringName, Control] = {}
var _styleInfo: Label = Label.new()
var _comparing: bool = false
var _resume: bool = false

var _loader: SpriteModelLoader = SpriteModelLoader.new()
var _animation: SpriteAnimationController = SpriteAnimationController.new()
var _kind: ImportKind
var _bones: OptionButton = OptionButton.new()
var _equipmentLabel: Label = Label.new()
var _equipmentFields: VBoxContainer = VBoxContainer.new()
var _characterFields: VBoxContainer = VBoxContainer.new()
var _width: SpinBox
var _height: SpinBox
var _paths: Dictionary[StringName, String] = {}

var _controller: SpriteBakeController = SpriteBakeController.new()
var _settings: Dictionary[StringName, SpriteBakeController.Clip] = {}
var _currentClip: SpriteBakeController.Clip
var _clipLength: float
var _directions: OptionButton = OptionButton.new()
var _angle: SpinBox
var _clockwise: CheckButton = CheckButton.new()
var _count: SpinBox
var _start: SpinBox
var _end: SpinBox
var _loop: CheckButton = CheckButton.new()
var _estimate: Label = Label.new()
var _bakeButton: Button = Button.new()


var _export: ExportController = ExportController.new()
var _editing: int = -1
var _source: OptionButton
var _name: LineEdit
var _from: SpinBox
var _to: SpinBox
var _rows: OptionButton
var _frames: SpinBox
var _duration: SpinBox
var _repeat: CheckButton
var _sizeMode: OptionButton
var _filter: OptionButton
var _pad: SpinBox
var _limit: OptionButton
var _displayX: SpinBox
var _displayY: SpinBox
var _facing: SpinBox

var _overlay: AnchorOverlay = AnchorOverlay.new()
var _anchorList: ItemList = ItemList.new()
var _anchorName: LineEdit = LineEdit.new()
var _coordinates: Label = Label.new()
var _anchorInfo: Label = Label.new()
var _anchorFields: VBoxContainer = VBoxContainer.new()
var _anchor: SpritePreview.Anchor


func _ready() -> void:
	_animation.Initialize(_preview.player)
	_style.Initialize(_viewport, $Output, $Output/Style, _preview.characterRoot)
	tools.get_node("Character").pressed.connect(_Open.bind(ImportKind.CHARACTER))
	tools.get_node("Animation").pressed.connect(_Open.bind(ImportKind.ANIMATION))
	tools.get_node("Equipment").pressed.connect(_Open.bind(ImportKind.EQUIPMENT))
	_picker.file_selected.connect(_Import)
	_clips.item_selected.connect(_Select)
	$Clips/Remove.pressed.connect(_RemoveLibrary)
	$Timeline/Play.pressed.connect(_animation.Play)
	$Timeline/Pause.pressed.connect(_animation.Pause)
	$Timeline/Stop.pressed.connect(_animation.Stop)
	_time.drag_started.connect(_animation.Pause)
	_time.value_changed.connect(_animation.Seek)
	_BuildCamera()
	_BuildBake()
	_BuildStyle()
	_BuildExport()
	_BuildAnchors()
	%CharacterSettings.add_child(_characterFields)
	%EquipmentSettings.add_child(_bones)
	_bones.item_selected.connect(_RefreshEquipment)
	%EquipmentSettings.add_child(_equipmentLabel)
	_Button(%EquipmentSettings, "선택한 뼈에 장비 부착", _Open.bind(ImportKind.EQUIPMENT))
	_Button(%EquipmentSettings, "장비 제거", _Detach)
	%EquipmentSettings.add_child(_equipmentFields)
	_RefreshEquipment()
	_RefreshClips()
	_guides.resized.connect(_UpdateGuides)
	%Image.visibility_changed.connect(_UpdateRendering)
	_UpdateRendering()


func _process(_delta: float) -> void:
	if _coordinates.is_visible_in_tree():
		var xy: Variant = _preview.ProjectAnchor(_anchor) if _anchor != null else null
		_coordinates.text = ""
		if xy != null:
			_coordinates.text = "프레임 좌표    (%.6f, %.6f)" % [xy.x, xy.y]
			if xy != xy.clamp(Vector2.ZERO, Vector2.ONE):
				_coordinates.text += "    ⚠ 촬영 범위 밖"
	if not _preview.anchors.is_empty() and _overlay.visible:
		# AnimationPlayer와 부착 노드의 갱신 이후 UI를 그린다.
		_overlay.queue_redraw.call_deferred()
	if _clips.item_count > 0:
		_time.set_value_no_signal(_preview.player.current_animation_position)
		$Timeline/Clock.text = "%.3f / %.3f s" % [_time.value, _time.max_value]


func _UpdateRendering() -> void:
	if not is_inside_tree():
		return
	var active: bool = is_visible_in_tree() and %Image.is_visible_in_tree() and can_process()
	if not active:
		_controller.Cancel()
		_export.Cancel()
	_style.SetRenderingActive(active)
	_preview.player.active = active
	set_process(active)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_DISABLED, NOTIFICATION_ENABLED, NOTIFICATION_PAUSED, NOTIFICATION_UNPAUSED] and is_node_ready():
		_UpdateRendering()


func _Open(kind: ImportKind) -> void:
	if kind != ImportKind.CHARACTER and _preview.GetSkeleton() == null:
		_status.text = "먼저 Skeleton이 있는 캐릭터를 불러오세요."
		return
	if kind == ImportKind.EQUIPMENT:
		$Workspace/Inspector.current_tab = 2
		if _bones.selected < 0:
			_status.text = "장비 탭에서 부착할 뼈를 먼저 선택하세요."
			return
	_kind = kind
	match kind:
		ImportKind.CHARACTER:
			_picker.title = "캐릭터 열기 (기존 장비와 애니메이션 초기화)"
		ImportKind.ANIMATION:
			_picker.title = "애니메이션 추가"
		ImportKind.EQUIPMENT:
			_picker.title = "장비 부착 · %s" % _Bone()
	_picker.popup_centered_clamped()


func _Import(path: String) -> void:
	match _kind:
		ImportKind.CHARACTER:
			ImportCharacter(path)
		ImportKind.ANIMATION:
			ImportAnimation(path)
		ImportKind.EQUIPMENT:
			ImportEquipment(path, _Bone())


func ImportCharacter(path: String) -> bool:
	if _controller.busy or _export.busy or _comparing:
		return false
	var model: Node3D = _loader.LoadModel(path)
	if model == null:
		return _Fail(_loader.errorMessage)
	var rigs: Array[Skeleton3D] = _loader.FindSkeletons(model)
	if rigs.size() > 1:
		model.free()
		return _Fail("여러 Skeleton을 가진 캐릭터는 아직 지원하지 않습니다.")
	var rig: Skeleton3D = rigs.front() if not rigs.is_empty() else null
	_animation.SetSkeleton(rig)
	_paths.clear()
	_export.entries.clear()
	%Entries.clear()
	_editing = -1
	_settings.clear()
	_currentClip = null
	_style.RestoreMaterials()
	_preview.SetCharacter(model, rig)
	_style.ApplyModel()
	_styleInfo.text = _style.Describe()
	_BuildTransform(_characterFields, _preview.characterRoot)
	_bones.clear()
	for bone: StringName in _preview.GetBoneNames():
		_bones.add_item(bone)
	_bones.select(-1)
	_bones.text = "부착할 뼈 선택"
	_RefreshEquipment()
	_RefreshClips()
	%CharacterInfo.text = path.get_file()
	if rig != null:
		%CharacterInfo.text += "   ·   %s   ·   뼈 %d개" % [model.get_path_to(rig), rig.get_bone_count()]
		_status.text = "캐릭터를 불러왔습니다. 애니메이션을 추가하거나 장비 탭에서 뼈를 선택하세요."
	else:
		_status.text = "Skeleton이 없어 모델만 표시합니다."
	return true


func ImportAnimation(path: String) -> bool:
	if _controller.busy or _export.busy or _comparing:
		return false
	var source: Node3D = _loader.LoadModel(path, false)
	if source == null:
		return _Fail(_loader.errorMessage)
	var base: String = path.get_file().get_basename().validate_node_name().replace(",", "_")
	if base.is_empty():
		source.free()
		return _Fail("라이브러리 이름으로 사용할 파일명이 필요합니다.")
	var key: StringName = base
	var suffix: int = 2
	while _paths.has(key) and _paths[key] != path:
		key = "%s_%d" % [base, suffix]
		suffix += 1
	var success: bool = _animation.ImportAnimations(source, key)
	source.free()
	if not success:
		return _Fail("%s · %s" % [path.get_file(), _animation.errorMessage])
	_paths[key] = path
	_RefreshClips(key)
	_status.text = "%s 등록 완료   ·   라이브러리 %d개   ·   클립 %d개" % [key, _paths.size(), _clips.item_count]
	return true


func ImportEquipment(path: String, bone: StringName) -> bool:
	if _controller.busy or _export.busy or _comparing:
		return false
	var model: Node3D = _loader.LoadModel(path)
	if model == null:
		return _Fail(_loader.errorMessage)
	_style.RestoreMaterials()
	var attached: bool = _preview.AttachEquipment(model, bone)
	_style.ApplyModel()
	_styleInfo.text = _style.Describe()
	if not attached:
		model.free()
		return _Fail("존재하지 않는 뼈입니다. %s" % bone)
	_bones.select(_preview.GetBoneNames().find(bone))
	_RefreshEquipment()
	_status.text = "%s → %s" % [path.get_file(), bone]
	return true


func _Fail(message: String) -> bool:
	_status.text = message
	return false


func _Bone() -> StringName:
	return _bones.get_item_text(_bones.selected) if _bones.selected >= 0 else ""


func _RefreshEquipment(_index: int = -1) -> void:
	_RefreshAnchors()
	var pivot: Node3D = _preview.GetEquipmentPivot(_Bone())
	_equipmentLabel.text = "뼈를 선택하세요." if _bones.selected < 0 else "장착된 장비 없음"
	if pivot != null:
		_equipmentLabel.text = pivot.get_child(0).name
	_BuildTransform(_equipmentFields, pivot)


func _Detach() -> void:
	_style.RestoreMaterials()
	_preview.DetachEquipment(_Bone())
	_style.ApplyModel()
	_styleInfo.text = _style.Describe()
	_RefreshEquipment()


func _RemoveLibrary() -> void:
	var key: StringName = _clips.get_item_text(_clips.selected).get_slice("/", 0)
	_animation.RemoveLibrary(key)
	for name: StringName in _settings.keys():
		if name.begins_with(String(key) + "/"):
			_settings.erase(name)
	_paths.erase(key)
	_RefreshClips()
	_status.text = "%s 제거 완료" % key


func _RefreshClips(preferred: StringName = &"") -> void:
	_clips.clear()
	var index: int = -1
	for key: String in _animation.GetAnimationNames():
		if index < 0 and key.begins_with(String(preferred) + "/"):
			index = _clips.item_count
		_clips.add_item(key)
	_source.clear()
	for key: String in _animation.GetAnimationNames():
		_source.add_item(key)
		_source.set_item_tooltip(_source.item_count - 1, key)
	var empty: bool = _clips.item_count == 0
	%Register.disabled = empty
	_EditEntry(_editing)
	_clips.disabled = empty
	$Clips/Remove.disabled = empty
	_time.editable = not empty
	for button: Node in $Timeline.get_children():
		if button is Button:
			button.disabled = empty
	if empty:
		_currentClip = null
		_Estimate()
		_time.set_value_no_signal(0)
		$Timeline/Clock.text = "—"
	else:
		index = maxi(index, 0)
		_clips.select(index)
		_Select(index)


func _Select(index: int) -> void:
	_animation.Select(_clips.get_item_text(index))
	_time.max_value = _preview.player.current_animation_length
	_LoadClip(_clips.get_item_text(index))
	_time.set_value_no_signal(0)


func _BuildCamera() -> void:
	var panel: VBoxContainer = %Camera
	var row: HBoxContainer = _Row(panel, "출력 너비 × 높이")
	_width = _Number(row, 128, 1, 4096, 1)
	_height = _Number(row, 128, 1, 4096, 1)
	_width.value_changed.connect(_Resize)
	_height.value_changed.connect(_Resize)
	var toggle: CheckButton = CheckButton.new()
	toggle.text = "촬영 경계 · 중심(청록) · 발 기준(노랑)"
	toggle.button_pressed = true
	toggle.toggled.connect(_guides.set_visible)
	panel.add_child(toggle)
	_Setting(panel, "방향 회전 (°)", 0, -360, 360, _preview.SetModelRotation)
	_Setting(panel, "카메라 상하 (°)", 15, -90, 90, _preview.SetCameraPitch)
	_Setting(panel, "카메라 좌우 (°)", 0, -360, 360, _preview.SetCameraYaw)
	_Setting(panel, "촬영 중심 높이", 1.25, -100, 100, _preview.SetCameraHeight)
	_Setting(panel, "직교 카메라 크기", 3.4, 0.01, 100, _preview.SetCameraSize)
	panel.add_child(HSeparator.new())
	_Setting(panel, "주광", 1.0, 0, 16, _preview.SetKeyLightEnergy)
	_Setting(panel, "보조광", 0.4, 0, 16, _preview.SetFillLightEnergy)
	_Setting(panel, "환경광", 0.6, 0, 16, _preview.SetAmbientLightEnergy)
	_UpdateGuides.call_deferred()


func _Resize(_value: float) -> void:
	_style.SetOutputSize(Vector2i(int(_width.value), int(_height.value)))
	_Estimate()
	%Fit.ratio = _width.value / _height.value
	_UpdateGuides()


func _UpdateGuides() -> void:
	var material: ShaderMaterial = _guides.material as ShaderMaterial
	_styleInfo.text = _style.Describe()
	var data: StyleSettings = _style.settings
	var margin: int = data.thickness + 1 if data.outline and data.opacity > 0.0 else 0
	_ExportEstimate()
	material.set_shader_parameter("safe_margin", Vector2.ONE * margin / Vector2(_style.GetInternalSize()))
	material.set_shader_parameter("frame_size", _guides.size)
	material.set_shader_parameter("foot", _preview.GetFootPoint() / Vector2(_viewport.size))


func _Setting(panel: Control, title: String, initial: float, low: float, high: float, apply: Callable) -> void:
	var spin: SpinBox = _Number(_Row(panel, title), initial, low, high, 0.01)
	spin.value_changed.connect(apply)
	spin.value_changed.connect(func(_value: float) -> void: _UpdateGuides())
	apply.call(initial)


func _BuildTransform(panel: Control, target: Node3D) -> void:
	for child: Node in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	if target == null:
		return
	var properties: Array[StringName] = [&"position", &"rotation_degrees", &"scale"]
	var titles: PackedStringArray = ["위치", "회전 (°)", "크기"]
	for index: int in properties.size():
		var row: HBoxContainer = _Row(panel, titles[index])
		var property: StringName = properties[index]
		var vector: Vector3 = target.get(property)
		for axis: int in 3:
			var spin: SpinBox = _Number(row, vector[axis], 0.001 if index == 2 else -360, 360, 0.001)
			spin.prefix = "XYZ"[axis]
			spin.value_changed.connect(_SetAxis.bind(target, property, axis))
	_Button(panel, "보정 초기화", _ResetTransform.bind(panel, target))


func _SetAxis(value: float, target: Node3D, property: StringName, axis: int) -> void:
	var vector: Vector3 = target.get(property)
	vector[axis] = value
	target.set(property, vector)


func _ResetTransform(panel: Control, target: Node3D) -> void:
	target.transform = Transform3D.IDENTITY
	_BuildTransform(panel, target)


func _Row(panel: Control, title: String) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	var label: Label = Label.new()
	label.text = title
	label.custom_minimum_size.x = 100
	row.add_child(label)
	panel.add_child(row)
	return row


func _Number(row: Control, initial: float, low: float, high: float, step: float) -> SpinBox:
	var spin: SpinBox = SpinBox.new()
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.min_value = low
	spin.max_value = high
	spin.step = step
	spin.value = initial
	spin.select_all_on_focus = true
	row.add_child(spin)
	return spin


func _Button(panel: Control, title: String, action: Callable) -> void:
	var button: Button = Button.new()
	button.text = title
	button.pressed.connect(action)
	panel.add_child(button)


func _BuildBake() -> void:
	var panel: VBoxContainer = %BakeSettings
	_Row(panel, "촬영 방향 수").add_child(_directions)
	for count: int in SpriteBakeController.DIRECTIONS:
		_directions.add_item("%d방향" % count, count)
	_directions.select(2)
	_angle = _Number(_Row(panel, "시작 각도 (°)"), 0, -360, 360, 0.01)
	_clockwise.text = "시계 방향 (위에서 본 기준, 끄면 반시계)"
	_clockwise.button_pressed = true
	panel.add_child(_clockwise)
	panel.add_child(HSeparator.new())
	var title: Label = Label.new()
	title.text = "선택한 애니메이션"
	panel.add_child(title)
	_count = _Number(_Row(panel, "방향별 프레임 수"), 12, 1, 4096, 1)
	_start = _Number(_Row(panel, "시작 시간 (초)"), 0, 0, 1, 0.000001)
	_end = _Number(_Row(panel, "종료 시간 (초)"), 1, 0, 1, 0.000001)
	_loop.text = "반복 재생 · 종료 시점 제외"
	panel.add_child(_loop)
	_estimate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_estimate)
	_bakeButton.text = "선택한 애니메이션 베이킹"
	_bakeButton.custom_minimum_size.y = 52
	panel.add_child(_bakeButton)
	_bakeButton.pressed.connect(_Bake)
	_directions.item_selected.connect(_Estimate.unbind(1))
	_count.value_changed.connect(_Estimate.unbind(1))
	_controller.Progress.connect(_Progress)
	$Workspace/Busy/Cancel.pressed.connect(_controller.Cancel)
	$Workspace/Busy/Cancel.pressed.connect(_export.Cancel)
	$Clips/ShowResults.pressed.connect(_ShowResults)
	$Results.Closed.connect(_ReturnToPreview)


func _Estimate() -> void:
	var total: int = int(_count.value) * _directions.get_selected_id()
	var bytes: int = total * _style.outputSize.x * _style.outputSize.y * 4
	_estimate.text = "%d × %d   ·   총 %d장   ·   약 %.2f MiB" % [
			_style.outputSize.x, _style.outputSize.y, total, bytes / 1048576.0]
	if bytes > SpriteBakeController.MAX_BYTES:
		_estimate.text += "\n한도 512 MiB를 초과합니다. 해상도나 장수를 줄이세요."
	_bakeButton.disabled = _clips.item_count == 0 or bytes > SpriteBakeController.MAX_BYTES


func _SaveClip() -> void:
	if _currentClip == null:
		return
	_currentClip.count = int(_count.value)
	_currentClip.start = minf(_start.value, _clipLength)
	_currentClip.end = _clipLength if absf(_end.value - _clipLength) < _end.step else _end.value
	_currentClip.loop = _loop.button_pressed


func _LoadClip(key: StringName) -> void:
	_SaveClip()
	_clipLength = _preview.player.current_animation_length
	if not _settings.has(key):
		var clip: SpriteBakeController.Clip = SpriteBakeController.Clip.new()
		clip.end = _clipLength
		_settings[key] = clip
	_currentClip = _settings[key]
	_count.value = _currentClip.count
	_start.max_value = _clipLength
	_end.max_value = _clipLength
	_start.value = _currentClip.start
	_end.value = _currentClip.end
	_loop.button_pressed = _currentClip.loop
	_Estimate()


func _Progress(completed: int, total: int) -> void:
	$Workspace/Busy/Progress.max_value = total
	$Workspace/Busy/Progress.value = completed
	$Workspace/Busy/Info.text = "베이킹 중   %d / %d" % [completed, total]


func _Bake() -> void:
	if _controller.busy or _export.busy or _comparing or _clips.item_count == 0:
		return
	_SaveClip()
	_SetBusy(true)
	_status.text = "베이킹 중입니다. 카메라와 조명은 고정됩니다."
	var success: bool = await _controller.Bake(_preview, _animation, _currentClip,
			_directions.get_selected_id(), _angle.value, _clockwise.button_pressed, _style.GetOutputViewport())
	if not is_inside_tree():
		return
	_SetBusy(false)
	if not success:
		_status.text = _controller.errorMessage
		return
	$Clips/ShowResults.disabled = false
	var result: SpriteBakeController.Result = _controller.result
	_status.text = "%d장 완료   ·   경계 접촉 또는 빈 화면 %d장   ·   ‘2D 결과 보기’에서 확인하세요." % [
			result.images.size(), result.edges.size()]


func _ShowResults() -> void:
	tools.hide()
	$Workspace.hide()
	$Clips.hide()
	$Timeline.hide()
	$Results.Open(_controller.result)
	_status.text = "마지막 베이킹 결과   ·   방향 목록에서 모든 방향을 선택하거나 경고 목록에서 프레임을 확인하세요."


func _ReturnToPreview() -> void:
	tools.show()
	$Workspace.show()
	$Clips.show()
	$Timeline.show()
	_status.text = "3D 미리보기"


func _BuildStyle() -> void:
	var panel: VBoxContainer = %StyleSettings
	for title: String in StyleSettings.NAMES:
		_presets.add_item(title)
	_presets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_Row(panel, "프리셋").add_child(_presets)
	_presets.item_selected.connect(_Preset)
	_Button(panel, "세 가지 스타일 비교", _Compare)
	_styleInfo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_styleInfo)
	panel.add_child(HSeparator.new())
	_StyleToggle("toon", "Toon Shading")
	_StyleNumber("steps", "명암 단계", 2, 8, 1)
	_StyleNumber("bias", "명암 경계", -1, 1)
	_StyleNumber("shadow", "그림자 밝기", 0, 1)
	_StyleToggle("highlight", "하이라이트")
	_StyleNumber("strength", "강도", 0, 2)
	panel.add_child(HSeparator.new())
	_StyleToggle("outline", "실루엣 외곽선")
	var ink: ColorPickerButton = ColorPickerButton.new()
	ink.edit_alpha = false
	ink.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_Row(panel, "외곽선 색상").add_child(ink)
	_fields[&"ink"] = ink
	ink.color_changed.connect(_EditStyle.bind(&"ink"))
	_StyleNumber("thickness", "두께 (내부 px)", 1, 3, 1)
	_StyleNumber("opacity", "불투명도", 0, 1)
	panel.add_child(HSeparator.new())
	_StyleChoice("resolution", "내부 해상도", ["출력과 동일", "32", "48", "64", "96", "128", "256"])
	_StyleChoice("msaa", "안티앨리어싱", ["끄기", "MSAA 2×", "MSAA 4×"])
	_StyleToggle("cutout", "Alpha Threshold")
	_StyleNumber("threshold", "알파 경계", 0, 1)
	_Button(panel, "프리셋 기본값 복원", _ResetPreset)
	$Comparison/Return.pressed.connect(_CloseComparison)
	_Preset(StyleSettings.Preset.DEFAULT)


func _StyleToggle(key: StringName, title: String) -> void:
	var button: CheckButton = CheckButton.new()
	button.text = title
	%StyleSettings.add_child(button)
	button.toggled.connect(_EditStyle.bind(key))
	_fields[key] = button


func _StyleNumber(key: StringName, title: String, low: float, high: float, step: float = 0.01) -> void:
	var spin: SpinBox = _Number(_Row(%StyleSettings, title), low, low, high, step)
	spin.value_changed.connect(_EditStyle.bind(key))
	_fields[key] = spin


func _StyleChoice(key: StringName, title: String, choices: PackedStringArray) -> void:
	var menu: OptionButton = OptionButton.new()
	for item: String in choices:
		menu.add_item(item)
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_Row(%StyleSettings, title).add_child(menu)
	menu.item_selected.connect(_EditStyle.bind(key))
	_fields[key] = menu


func _Preset(index: int) -> void:
	if _controller.busy or _export.busy or _comparing:
		return
	if index == StyleSettings.Preset.CUSTOM:
		_style.Apply(_custom)
	else:
		_style.Apply(StyleSettings.new(index))
	_SyncStyle()


func _ResetPreset() -> void:
	if _style.settings.preset == StyleSettings.Preset.CUSTOM:
		_Preset(_customBase)


func _EditStyle(value: Variant, key: StringName) -> void:
	if _controller.busy or _export.busy or _comparing:
		return
	if _style.settings.preset != StyleSettings.Preset.CUSTOM:
		_customBase = _style.settings.preset
	_custom = _style.settings
	_custom.preset = StyleSettings.Preset.CUSTOM
	if key == &"resolution":
		value = StyleSettings.RESOLUTIONS[int(value)]
	elif key in [&"steps", &"thickness"]:
		value = int(value)
	_custom.set(key, value)
	_style.Apply(_custom)
	_SyncStyle()


func _SyncStyle() -> void:
	var data: StyleSettings = _style.settings
	_presets.select(data.preset)
	for key: StringName in _fields:
		var field: Control = _fields[key]
		var value: Variant = data.get(key)
		if field is SpinBox:
			field.set_value_no_signal(value)
		elif field is OptionButton:
			field.select(StyleSettings.RESOLUTIONS.find(value) if key == &"resolution" else int(value))
		elif field is ColorPickerButton:
			field.color = value
		elif field is CheckButton:
			field.set_pressed_no_signal(value)
	_fields[&"highlight"].visible = data.toon
	for key: StringName in [&"steps", &"bias", &"shadow", &"strength"]:
		_fields[key].get_parent().visible = data.toon and (key != &"strength" or data.highlight)
	for key: StringName in [&"ink", &"thickness", &"opacity"]:
		_fields[key].get_parent().visible = data.outline
	_fields[&"threshold"].get_parent().visible = data.cutout
	%Image.texture = _style.GetOutputViewport().get_texture()
	_UpdateGuides()


func _Compare() -> void:
	if _comparing or _controller.busy or _export.busy:
		return
	if _preview.characterRoot.get_child_count() == 0:
		_status.text = "비교할 캐릭터를 먼저 불러오세요."
		return
	_comparing = true
	_resume = _preview.player.is_playing()
	if _resume:
		_animation.Pause()
	tools.hide()
	$Workspace/Inspector.hide()
	$Clips.hide()
	$Timeline.hide()
	_status.text = "같은 자세로 세 가지 스타일을 촬영합니다."
	var samples: Array[Image] = await _style.Compare()
	if not is_inside_tree():
		return
	if samples.size() != 3:
		_CloseComparison()
		_status.text = "스타일 비교 촬영이 중단되었습니다."
		return
	for index: int in samples.size():
		var column: VBoxContainer = VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		$Comparison/Samples.add_child(column)
		var title: Label = Label.new()
		title.text = StyleSettings.NAMES[index]
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(title)
		var fit: AspectRatioContainer = AspectRatioContainer.new()
		fit.ratio = %Fit.ratio
		fit.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.add_child(fit)
		var checks: ColorRect = ColorRect.new()
		checks.material = %Checks.material
		fit.add_child(checks)
		var sprite: TextureRect = TextureRect.new()
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sprite.texture = ImageTexture.create_from_image(samples[index])
		checks.add_child(sprite)
		sprite.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$Workspace.hide()
	$Comparison.show()
	_status.text = "동일 구도 비교   ·   %s   ·   %d × %d" % [
			_preview.player.assigned_animation, _style.outputSize.x, _style.outputSize.y]


func _CloseComparison() -> void:
	$Comparison.hide()
	for column: Node in $Comparison/Samples.get_children():
		column.free()
	_comparing = false
	$Workspace/Inspector.show()
	_ReturnToPreview()
	_UpdateRendering()
	if _resume:
		_animation.Play()

func _SetBusy(active: bool) -> void:
	# 설정 영역을 숨겨 작업 도중 포커스와 단축키로 수정할 수 없게 한다.
	$Workspace/Busy.visible = active
	$Workspace/Inspector.visible = not active
	if active:
		tools.hide()
		$Clips.hide()
		$Timeline.hide()
	else:
		_ReturnToPreview()
		_UpdateRendering()

func _BuildExport() -> void:
	_export.Initialize(_preview, _animation, _style, _controller)
	_export.Progress.connect(_ExportProgress)
	%PickFolder.pressed.connect(func() -> void: %Destination.popup_centered_clamped())
	%Destination.dir_selected.connect(_SetFolder)
	%VisualId.text_changed.connect(_ExportEstimate.unbind(1))
	%Register.pressed.connect(_Register)
	%Unregister.pressed.connect(_Unregister)
	%Entries.item_selected.connect(_EditEntry)
	%ExportAll.pressed.connect(_RequestExport)
	%ConfirmExport.confirmed.connect(_RunExport.bind(true))
	%ViewAtlas.pressed.connect(_ShowAtlas)
	%AtlasPages.item_selected.connect(_LoadAtlas)
	%AtlasBack.pressed.connect(_CloseAtlas)
	var form: VBoxContainer = %EntryForm
	var bar: HBoxContainer = _Row(form, "원본 → 출력")
	_source = _Menu(bar, [])
	_name = LineEdit.new()
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.custom_minimum_size.x = 172
	_name.placeholder_text = "출력 이름"
	bar.add_child(_name)
	_name.text_changed.connect(_UpdateEntry.unbind(1))
	_source.item_selected.connect(_SwitchSource)
	bar = _Row(form, "구간 (초)")
	_from = _Number(bar, 0, 0, 1, 0.000001)
	_to = _Number(bar, 1, 0, 1, 0.000001)
	bar = _Row(form, "방향 / 프레임")
	_rows = _Menu(bar, [])
	for count: int in SpriteBakeController.DIRECTIONS:
		_rows.add_item("%d방향" % count, count)
	_rows.item_selected.connect(_UpdateEntry.unbind(1))
	_frames = _Number(bar, 12, 1, 4096, 1)
	bar = _Row(form, "재생 (ms)")
	_duration = _Number(bar, 1000, 1, 2147483647, 1)
	_repeat = CheckButton.new()
	_repeat.text = "반복"
	_repeat.custom_minimum_size.x = 124
	bar.add_child(_repeat)
	_repeat.toggled.connect(_UpdateEntry.unbind(1))
	for field: SpinBox in [_from, _to, _frames, _duration]:
		field.value_changed.connect(_UpdateEntry.unbind(1))
	form = %PackageForm
	bar = _Row(form, "해상도 / 필터")
	_sizeMode = _Menu(bar, ["최종 출력", "내부 해상도"])
	_filter = _Menu(bar, ["Nearest", "Linear"])
	bar = _Row(form, "패딩 / 최대 변")
	_pad = _Number(bar, 1, 0, 64, 1)
	_limit = _Menu(bar, ["256", "512", "1024", "2048", "4096"])
	_limit.select(4)
	bar = _Row(form, "표시 크기")
	_displayX = _Number(bar, 64, 0.01, 65536, 0.01)
	_displayY = _Number(bar, 64, 0.01, 65536, 0.01)
	_facing = _Number(_Row(form, "첫 행 방향 (아래 0°, 시계 +)"), 0, 0, 359.99, 0.01)
	for menu: OptionButton in [_sizeMode, _filter, _limit]:
		menu.item_selected.connect(_ExportEstimate.unbind(1))
	for field: SpinBox in [_pad, _displayX, _displayY, _facing, _angle]:
		field.value_changed.connect(_ExportEstimate.unbind(1))
	_clockwise.toggled.connect(_ExportEstimate.unbind(1))


func _Menu(parent: Control, options: PackedStringArray) -> OptionButton:
	var menu: OptionButton = OptionButton.new()
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.fit_to_longest_item = false
	for option: String in options:
		menu.add_item(option)
	parent.add_child(menu)
	return menu


func _SetFolder(folder: String) -> void:
	%ExportFolder.text = folder
	%ExportFolder.tooltip_text = folder
	_ExportEstimate()


func _Register() -> void:
	if _clips.selected < 0:
		return
	_SaveClip()
	var item: ExportController.Entry = ExportController.Entry.new()
	item.source = _clips.get_item_text(_clips.selected)
	item.outputName = String(item.source).get_slice("/", 1)
	item.clip.start = _currentClip.start
	item.clip.end = _currentClip.end
	item.clip.loop = _currentClip.loop
	item.clip.count = _currentClip.count
	item.durationMs = maxi(1, roundi((item.clip.end - item.clip.start) * 1000.0))
	item.directions = _directions.get_selected_id()
	_export.entries.append(item)
	%Entries.add_item("")
	_EditEntry(_export.entries.size() - 1)


func _Unregister() -> void:
	if _editing < 0:
		return
	_export.entries.remove_at(_editing)
	%Entries.remove_item(_editing)
	_EditEntry(mini(_editing, _export.entries.size() - 1))


func _EditEntry(index: int) -> void:
	_editing = -1
	%EntryForm.visible = index >= 0
	%Unregister.disabled = index < 0
	if index < 0:
		_ExportEstimate()
		return
	%Entries.select(index)
	%Entries.ensure_current_is_visible()
	var item: ExportController.Entry = _export.entries[index]
	var source: int = _animation.GetAnimationNames().find(item.source)
	_source.select(source)
	if source >= 0:
		_ShowSource(source)
	else:
		_source.text = "다시 선택"
	_name.text = item.outputName
	_from.set_value_no_signal(item.clip.start)
	_to.set_value_no_signal(item.clip.end)
	_frames.set_value_no_signal(item.clip.count)
	_duration.set_value_no_signal(item.durationMs)
	_repeat.set_pressed_no_signal(item.clip.loop)
	_rows.select(_rows.get_item_index(item.directions))
	_editing = index
	_UpdateEntry()


func _ShowSource(index: int) -> void:
	_clips.select(index)
	_Select(index)
	_from.max_value = _clipLength
	_to.max_value = _clipLength
	_source.tooltip_text = _clips.get_item_text(index)


func _SwitchSource(index: int) -> void:
	var selected: int = _editing
	_editing = -1
	_ShowSource(index)
	_from.set_value_no_signal(0)
	_to.set_value_no_signal(_clipLength)
	_editing = selected
	_UpdateEntry()


func _UpdateEntry() -> void:
	if _editing < 0:
		return
	var item: ExportController.Entry = _export.entries[_editing]
	if _source.selected >= 0:
		item.source = _clips.get_item_text(_source.selected)
	item.outputName = _name.text
	item.clip.start = _from.value
	item.clip.end = _to.max_value if absf(_to.value - _to.max_value) < _to.step else _to.value
	item.clip.count = int(_frames.value)
	item.clip.loop = _repeat.button_pressed
	item.durationMs = int(_duration.value)
	item.directions = _rows.get_selected_id()
	%Entries.set_item_text(_editing, "%s → %s   ·   %d × %d   ·   %d ms%s" % [
			String(item.source).get_slice("/", 1), item.outputName, item.directions,
			item.clip.count, item.durationMs, "   반복" if item.clip.loop else ""])
	_ExportEstimate()


func _ExportEstimate() -> void:
	if _sizeMode == null or _export.busy:
		return
	_export.visualId = %VisualId.text
	_export.internal = _sizeMode.selected == 1
	_export.textureFilter = _filter.text.to_lower()
	_export.displaySize = Vector2(_displayX.value, _displayY.value)
	_export.maxSide = int(_limit.text)
	_export.padding = int(_pad.value)
	_export.firstFacing = _facing.value
	_export.startAngle = _angle.value
	_export.clockwise = _clockwise.button_pressed
	var data: AnimationData = _export.Plan()
	%ExportAll.disabled = data == null or %ExportFolder.text.is_empty()
	if data == null:
		%ExportEstimate.text = _export.errorMessage
		return
	%ExportEstimate.text = "%d × %d px   ·   %d프레임   ·   Atlas %d장   ·   최대 페이지 %.2f MiB\n촬영 시작 %.2f° · %s   (베이킹 탭에서 변경)" % [
			data.frameSize.x, data.frameSize.y, _export.total, data.atlases.size(),
			_export.largestBytes / 1048576.0, _export.startAngle, "시계" if _export.clockwise else "반시계"]


func _RequestExport() -> void:
	_ExportEstimate()
	if %ExportAll.disabled:
		return
	var path: String = %ExportFolder.text.path_join(_export.visualId)
	if DirAccess.dir_exists_absolute(path):
		%ConfirmExport.dialog_text = "기존 패키지를 별도 백업 폴더에 보관하고 교체합니다.\n" + path
		%ConfirmExport.popup_centered()
	else:
		_RunExport(false)


func _RunExport(overwrite: bool) -> void:
	if _export.busy or _controller.busy or _comparing:
		return
	_SetBusy(true)
	_status.text = "Atlas와 메타데이터를 임시 폴더에 작성하고 있습니다."
	var success: bool = await _export.Export(%ExportFolder.text, overwrite)
	if not is_inside_tree():
		return
	_SetBusy(false)
	if not success:
		_status.text = _export.errorMessage
		return
	%ViewAtlas.disabled = false
	_status.text = "%d프레임 완료 · 경계 접촉 또는 빈 화면 %d장 · %s" % [
			_export.total, _export.edgeCount, _export.lastFolder]
	if _export.outsideCount > 0:
		_status.text += "\n⚠ 촬영 범위 밖 Anchor 좌표 %d개를 원래 값으로 저장했습니다." % _export.outsideCount
	if not _export.backupFolder.is_empty():
		_status.text += "\n이전 패키지 · " + _export.backupFolder


func _ExportProgress(completed: int, total: int, clipName: String) -> void:
	_Progress(completed, total)
	$Workspace/Busy/Info.text = "%s   ·   %d / %d" % [clipName, completed, total]


func _ShowAtlas() -> void:
	%AtlasPages.clear()
	for clip: AnimationData.Clip in _export.lastData.animations:
		for page: AnimationData.Page in clip.pages:
			var atlas: Dictionary = _export.lastData.atlases[page.atlas]
			%AtlasPages.add_item("%s   ·   %s   ·   %d × %d" % [
					clip.name, atlas.path, atlas.width, atlas.height], page.atlas)
	tools.hide()
	$Workspace.hide()
	$Clips.hide()
	$Timeline.hide()
	%AtlasView.show()
	_LoadAtlas(0)


func _LoadAtlas(index: int) -> void:
	var file: AnimationFile = AnimationFile.new()
	var image: Image = file.ReadAtlas(_export.lastFolder, _export.lastData, %AtlasPages.get_item_id(index))
	%AtlasTexture.texture = null
	if image == null:
		_status.text = file.errorMessage
		return
	%AtlasFit.ratio = float(image.get_width()) / image.get_height()
	%AtlasTexture.texture = ImageTexture.create_from_image(image)
	_status.text = "마지막 출력 · 가로는 프레임, 세로는 방향   ·   " + _export.lastFolder


func _CloseAtlas() -> void:
	%AtlasTexture.texture = null
	%AtlasView.hide()
	_ReturnToPreview()


func _BuildAnchors() -> void:
	%Frame.add_child(_overlay)
	_overlay.draw.connect(_UpdateMarkers)
	var panel: VBoxContainer = %AnchorSettings
	var showAll: CheckButton = CheckButton.new()
	showAll.text = "3D 전체 표시"
	showAll.button_pressed = true
	showAll.toggled.connect(_overlay.set_visible)
	panel.add_child(showAll)
	var row: HBoxContainer = HBoxContainer.new()
	panel.add_child(row)
	_anchorName.placeholder_text = "새 이름 입력"
	_anchorName.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_anchorName)
	_Button(row, "등록", _SaveAnchor.bind(true))
	_Button(row, "이름 변경", _SaveAnchor.bind(false))
	_Button(row, "삭제", _DeleteAnchor)
	_anchorList.custom_minimum_size.y = 226
	_anchorList.item_selected.connect(_SelectAnchor)
	panel.add_child(_anchorList)
	panel.add_child(_anchorInfo)
	panel.add_child(_anchorFields)
	panel.add_child(_coordinates)


func _SaveAnchor(create: bool) -> void:
	var key: String = _anchorName.text.strip_edges()
	if not AnimationFile.ValidName(key):
		_anchorInfo.text = "이름을 1~128자로 입력하세요."
		return
	for item: SpritePreview.Anchor in _preview.anchors:
		if (create or item != _anchor) and item.name.to_lower() == key.to_lower():
			_anchorInfo.text = "이미 등록된 이름입니다. " + key
			return
	if create:
		_anchor = SpritePreview.Anchor.new()
		_anchor.color = anchorColors[_preview.anchors.size() % anchorColors.size()]
		_preview.anchors.append(_anchor)
	if _anchor != null:
		_anchor.name = key
		_RefreshAnchors()


func _DeleteAnchor() -> void:
	if _anchor == null:
		return
	_preview.anchors.erase(_anchor)
	_anchor = null if _preview.anchors.is_empty() else _preview.anchors.back()
	_RefreshAnchors()
	_overlay.queue_redraw()


func _SelectAnchor(index: int) -> void:
	_anchor = _preview.anchors[index]
	_EditAnchor()


func _RefreshAnchors() -> void:
	_anchorList.clear()
	for item: SpritePreview.Anchor in _preview.anchors:
		var problem: String = _preview.AnchorProblem(item)
		var label: String = SpritePreview.AnchorKind.keys()[item.kind]
		if not problem.is_empty():
			label += "   ⚠ " + problem
		elif not item.target.is_empty():
			label += " / " + String(item.target)
		_anchorList.add_item("%s    ·    %s%s" % [item.name, label, "    ·    Export" if item.included else ""])
		if item == _anchor:
			_anchorList.select(_anchorList.item_count - 1)
			_anchorList.ensure_current_is_visible()
	_EditAnchor()
	_ExportEstimate()


func _EditAnchor() -> void:
	for child: Node in _anchorFields.get_children():
		_anchorFields.remove_child(child)
		child.queue_free()
	_anchorName.text = "" if _anchor == null else _anchor.name
	_anchorInfo.text = "이름을 입력하고 등록하세요." if _anchor == null else _preview.AnchorProblem(_anchor)
	if _anchor == null:
		return
	var kind: OptionButton = _Menu(_Row(_anchorFields, "기준"), ["Bone", "Equipment", "Model · CharacterRoot"])
	kind.select(_anchor.kind)
	kind.item_selected.connect(_ChangeKind)
	if _anchor.kind != SpritePreview.AnchorKind.MODEL:
		var target: OptionButton = _Menu(_Row(_anchorFields, "대상"), ["선택하세요"])
		for bone: StringName in _preview.GetBoneNames():
			var title: String = bone
			if _anchor.kind == SpritePreview.AnchorKind.EQUIPMENT:
				var pivot: Node3D = _preview.GetEquipmentPivot(bone)
				if pivot == null:
					continue
				title = "%s  ·  %s" % [pivot.get_child(0).name, bone]
			target.add_item(title)
			target.set_item_metadata(target.item_count - 1, bone)
			if bone == _anchor.target:
				target.select(target.item_count - 1)
		target.item_selected.connect(_ChangeTarget.bind(target))
	var row: HBoxContainer = _Row(_anchorFields, "로컬 Offset")
	for axis: int in 3:
		var spin: SpinBox = _Number(row, _anchor.offset[axis], -10000, 10000, 0.000001)
		spin.prefix = "XYZ"[axis]
		spin.value_changed.connect(_SetOffset.bind(axis))
	_Button(_anchorFields, "Offset 초기화", _ResetOffset)
	row = _Row(_anchorFields, "표시 색상")
	var picker: ColorPickerButton = ColorPickerButton.new()
	picker.custom_minimum_size.x = 80
	picker.color = _anchor.color
	picker.edit_alpha = false
	picker.color_changed.connect(func(value: Color) -> void: _anchor.color = value)
	row.add_child(picker)
	var shown: CheckButton = CheckButton.new()
	shown.text = "미리보기"
	shown.button_pressed = _anchor.visible
	shown.toggled.connect(func(value: bool) -> void: _anchor.visible = value)
	row.add_child(shown)
	var included: CheckButton = CheckButton.new()
	included.text = "Export"
	included.button_pressed = _anchor.included
	included.toggled.connect(_IncludeAnchor)
	row.add_child(included)


func _ChangeKind(index: int) -> void:
	_anchor.kind = index as SpritePreview.AnchorKind
	_anchor.target = &""
	_RefreshAnchors()


func _ChangeTarget(index: int, menu: OptionButton) -> void:
	_anchor.target = &"" if index == 0 else menu.get_item_metadata(index)
	_RefreshAnchors()


func _IncludeAnchor(value: bool) -> void:
	_anchor.included = value
	_RefreshAnchors()


func _SetOffset(value: float, axis: int) -> void:
	_anchor.offset[axis] = value


func _ResetOffset() -> void:
	_anchor.offset = Vector3.ZERO
	_EditAnchor()


func _UpdateMarkers() -> void:
	_overlay.points.clear()
	_overlay.colors.clear()
	if _controller.busy or _export.busy:
		return
	for item: SpritePreview.Anchor in _preview.anchors:
		if not item.visible:
			continue
		var point: Variant = _preview.ProjectAnchor(item)
		if point != null:
			_overlay.points[item.name] = point
			_overlay.colors[item.name] = item.color
