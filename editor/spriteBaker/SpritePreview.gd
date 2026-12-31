extends Node3D

@onready var player: AnimationPlayer = $AnimationPlayer
@onready var characterRoot: Node3D = $ModelPivot/CharacterRoot
@onready var _pivot: Node3D = $ModelPivot
@onready var _cameraPivot: Node3D = $CameraPivot
@onready var _camera: Camera3D = $CameraPivot/Camera3D
@onready var _key: DirectionalLight3D = $KeyLight
@onready var _fill: DirectionalLight3D = $FillLight
@onready var _environment: WorldEnvironment = $WorldEnvironment

enum AnchorKind { BONE, EQUIPMENT, MODEL }


class Anchor:
	var name: String
	var kind: AnchorKind = AnchorKind.MODEL
	var target: StringName
	var offset: Vector3
	var visible: bool = true
	var color: Color
	var included: bool = true


var anchors: Array[Anchor] = []
var _model: Node3D
var _skeleton: Skeleton3D
var _equipment: Dictionary[StringName, Node3D] = {}


func SetCharacter(model: Node3D, skeleton: Skeleton3D) -> void:
	# 같은 이름의 뼈나 슬롯이라도 새 모델에는 명시적으로 다시 연결한다.
	for anchor: Anchor in anchors:
		anchor.target = &""
	_equipment.clear()
	if _model != null:
		_model.free()
	characterRoot.transform = Transform3D.IDENTITY
	_model = model
	_skeleton = skeleton
	characterRoot.add_child(model)
	_camera.make_current()


func GetSkeleton() -> Skeleton3D:
	return _skeleton


func GetBoneNames() -> Array[StringName]:
	var names: Array[StringName] = []
	if _skeleton != null:
		for index: int in _skeleton.get_bone_count():
			names.append(_skeleton.get_bone_name(index))
	return names


func GetEquipmentPivot(bone: StringName) -> Node3D:
	return _equipment.get(bone)


func AttachEquipment(model: Node3D, bone: StringName) -> bool:
	if _skeleton == null or _skeleton.find_bone(bone) < 0:
		return false
	DetachEquipment(bone)
	var attachment: BoneAttachment3D = BoneAttachment3D.new()
	_skeleton.add_child(attachment)
	attachment.bone_name = bone
	var pivot: Node3D = Node3D.new()
	pivot.name = "EquipmentPivot"
	attachment.add_child(pivot)
	pivot.add_child(model)
	_equipment[bone] = pivot
	_camera.make_current()
	return true


func DetachEquipment(bone: StringName) -> void:
	if _equipment.has(bone):
		_equipment[bone].get_parent().free()
		_equipment.erase(bone)
		for anchor: Anchor in anchors:
			if anchor.kind == AnchorKind.EQUIPMENT and anchor.target == bone:
				anchor.target = &""


func GetModelRotation() -> float:
	return _pivot.rotation_degrees.y


func SetModelRotation(degrees: float) -> void:
	_pivot.rotation_degrees.y = degrees


func SetCameraPitch(degrees: float) -> void:
	_cameraPivot.rotation_degrees.x = -degrees


func SetCameraYaw(degrees: float) -> void:
	_cameraPivot.rotation_degrees.y = degrees


func SetCameraSize(size: float) -> void:
	_camera.size = size


func SetCameraHeight(height: float) -> void:
	_cameraPivot.position.y = height


func SetKeyLightEnergy(energy: float) -> void:
	_key.light_energy = energy


func SetFillLightEnergy(energy: float) -> void:
	_fill.light_energy = energy


func SetAmbientLightEnergy(energy: float) -> void:
	_environment.environment.ambient_light_energy = energy


func GetFootPoint() -> Vector2:
	# 캐릭터 보정 전의 회전축 원점을 지면 기준으로 사용한다.
	return _camera.unproject_position(_pivot.global_position)


func AnchorProblem(anchor: Anchor) -> String:
	if _model == null:
		return "모델 없음"
	match anchor.kind:
		AnchorKind.BONE:
			if _skeleton == null or anchor.target.is_empty() or _skeleton.find_bone(anchor.target) < 0:
				return "뼈 선택 필요"
		AnchorKind.EQUIPMENT:
			if not _equipment.has(anchor.target):
				return "장비 선택 필요"
	return ""


func ProjectAnchor(anchor: Anchor) -> Variant:
	if not AnchorProblem(anchor).is_empty():
		return null
	# 각 기준 노드의 로컬 오프셋에 보정과 ModelPivot 회전을 한 번만 적용한다.
	var basisNode: Transform3D = characterRoot.global_transform
	match anchor.kind:
		AnchorKind.BONE:
			var index: int = _skeleton.find_bone(anchor.target)
			basisNode = _skeleton.global_transform * _skeleton.get_bone_global_pose(index)
		AnchorKind.EQUIPMENT:
			basisNode = _equipment[anchor.target].global_transform
	var screen: Vector2 = _camera.unproject_position(basisNode * anchor.offset)
	return screen / Vector2(_camera.get_viewport().size)


func CreateTracks(directions: int, count: int, forExport: bool) -> Dictionary:
	var tracks: Dictionary = {}
	for anchor: Anchor in anchors:
		if not (anchor.included if forExport else anchor.visible) or not AnchorProblem(anchor).is_empty():
			continue
		var rows: Array = []
		for d: int in directions:
			var row: Array = []
			row.resize(count)
			rows.append(row)
		tracks[anchor.name] = rows
	return tracks


func RecordAnchors(tracks: Dictionary, direction: int, frame: int) -> bool:
	for anchor: Anchor in anchors:
		if not tracks.has(anchor.name):
			continue
		var point: Variant = ProjectAnchor(anchor)
		if point == null or not point.is_finite():
			return false
		tracks[anchor.name][direction][frame] = [point.x, point.y]
	return true


func GetSkeletonPath() -> String:
	return String(_model.get_path_to(_skeleton)) if _skeleton != null else ""


func GetCaptureSettings() -> Dictionary:
	return {
		"rotation": GetModelRotation(), "pitch": -_cameraPivot.rotation_degrees.x,
		"yaw": _cameraPivot.rotation_degrees.y, "height": _cameraPivot.position.y, "size": _camera.size,
		"key": _key.light_energy, "fill": _fill.light_energy, "ambient": _environment.environment.ambient_light_energy,
	}
