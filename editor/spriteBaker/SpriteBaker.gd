extends VBoxContainer

const StyleSettings = preload("res://editor/spriteBaker/SpriteStyleSettings.gd")
const SpriteStyleController = preload("res://editor/spriteBaker/SpriteStyleController.gd")
const SpriteBakeController = preload("res://editor/spriteBaker/SpriteBakeController.gd")
const SpriteModelLoader = preload("res://editor/spriteBaker/SpriteModelLoader.gd")
const SpritePreview = preload("res://editor/spriteBaker/SpritePreview.gd")
const SpriteAnimationController = preload("res://editor/spriteBaker/SpriteAnimationController.gd")

enum ImportKind { CHARACTER, ANIMATION, EQUIPMENT }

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
	if _clips.item_count > 0:
		_time.set_value_no_signal(_preview.player.current_animation_position)
		$Timeline/Clock.text = "%.3f / %.3f s" % [_time.value, _time.max_value]


func _UpdateRendering() -> void:
	if not is_inside_tree():
		return
	var active: bool = is_visible_in_tree() and %Image.is_visible_in_tree() and can_process()
	if not active:
		_controller.Cancel()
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
	if _controller.busy or _comparing:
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
	if _controller.busy or _comparing:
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
	if _controller.busy or _comparing:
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
	var empty: bool = _clips.item_count == 0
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
	if _controller.busy or _comparing or _clips.item_count == 0:
		return
	_SaveClip()
	# 입력 영역을 숨겨 단축키와 포커스를 통한 수정도 막는다.
	tools.hide()
	$Workspace/Inspector.hide()
	$Workspace/Busy.show()
	$Clips.hide()
	$Timeline.hide()
	_status.text = "베이킹 중입니다. 카메라와 조명은 고정됩니다."
	var success: bool = await _controller.Bake(_preview, _animation, _currentClip,
			_directions.get_selected_id(), _angle.value, _clockwise.button_pressed, _style.GetOutputViewport())
	if not is_inside_tree():
		return
	$Workspace/Busy.hide()
	$Workspace/Inspector.show()
	_ReturnToPreview()
	_UpdateRendering()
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
	if _controller.busy or _comparing:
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
	if _controller.busy or _comparing:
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
	if _comparing or _controller.busy:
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
