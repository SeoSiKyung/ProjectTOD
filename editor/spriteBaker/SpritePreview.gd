extends Node3D

@onready var player: AnimationPlayer = $AnimationPlayer
@onready var characterRoot: Node3D = $ModelPivot/CharacterRoot
@onready var _pivot: Node3D = $ModelPivot
@onready var _cameraPivot: Node3D = $CameraPivot
@onready var _camera: Camera3D = $CameraPivot/Camera3D
@onready var _key: DirectionalLight3D = $KeyLight
@onready var _fill: DirectionalLight3D = $FillLight
@onready var _environment: WorldEnvironment = $WorldEnvironment

var _model: Node3D
var _skeleton: Skeleton3D
var _equipment: Dictionary[StringName, Node3D] = {}


func SetCharacter(model: Node3D, skeleton: Skeleton3D) -> void:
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
