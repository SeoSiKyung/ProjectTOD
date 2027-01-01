extends Node

@onready var _stage: OffenseSceneManager = $OffenseScene/OffenseSceneManager
@onready var _selector: SelectController = $OffenseScene/SelectController
var _visualId: String
var _elapsed: float = 0.0


func _ready() -> void:
	%Open.pressed.connect(func() -> void: %Files.popup_centered_clamped())
	%Files.file_selected.connect(LoadPackage)
	%Apply.pressed.connect(_ApplySelection.bind(false))
	%Restore.pressed.connect(_ApplySelection.bind(true))
	%Clear.pressed.connect(_Clear)
	_selector.selection_changed.connect(_Refresh.unbind(1))
	var camera: WorldCamera2D = $OffenseScene/Camera2D
	camera.zoom = Vector2.ONE * camera.maxZoom
	var first: Unit = _stage.unitRoot.get_child(0) as Unit
	camera.MoveToWorldPosition(first.global_position)
	_Refresh()


func LoadPackage(path: String) -> bool:
	var package: SpriteAnimationPackage = _stage.visualResources.Register(path)
	if package == null:
		%Status.text = _stage.visualResources.errorMessage
		return false
	_visualId = package.data.visualId
	%Status.text = "%s  ·  %d × %d px  ·  Atlas %d장  ·  스테이지 RGBA8 %.2f MiB" % [
		_visualId, package.data.frameSize.x, package.data.frameSize.y,
		package.textures.size(), _stage.visualResources.textureBytes / 1048576.0]
	_Refresh()
	return true


func _ApplySelection(restore: bool) -> void:
	var package: SpriteAnimationPackage = null if restore else _stage.visualResources.GetPackage(_visualId)
	for unit: Unit in _selector.GetSelectedUnits():
		unit.visual.SetPackage(package)
	_Refresh()


func _Clear() -> void:
	for child: Node in _stage.unitRoot.get_children():
		if child is Unit:
			child.visual.ClearVisual()
	_stage.visualResources.Clear()
	_visualId = ""
	%Status.text = "정적 외형을 복원하고 스테이지 패키지를 해제했습니다."
	_Refresh()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= 0.15:
		_elapsed = 0.0
		_Refresh()


func _Refresh() -> void:
	var selected: Array[Unit] = _selector.GetSelectedUnits()
	%Apply.disabled = selected.is_empty() or _visualId.is_empty()
	%Restore.disabled = selected.is_empty()
	%Clear.disabled = _visualId.is_empty()
	var info: String = "선택 %d   ·   드래그로 복수 선택   /   우클릭 이동" % selected.size()
	if not selected.is_empty():
		var unit: Unit = selected[0]
		var package: SpriteAnimationPackage = unit.visual.GetPackage()
		if package != null:
			var player: SpriteAnimationPlayer = unit.get_node("Sprite2D")
			var clip: SpriteAnimationPackage.Data.Clip = package.data.GetClip(player.GetAnimationName())
			var shared: int = 0
			for child: Node in _stage.unitRoot.get_children():
				if child is Unit and child.visual.GetPackage() == package:
					shared += 1
			info = "선택 %d   ·   %s   ·   %s   ·   %.1f°   ·   프레임 %d/%d   ·   동일 패키지 %d개 유닛" % [
				selected.size(), package.data.visualId, clip.name, clip.angles[player.GetDirectionIndex()],
				player.GetCurrentFrame() + 1, clip.frameCount, shared]
		else:
			info += "   ·   정적 이미지"
	%Info.text = info
