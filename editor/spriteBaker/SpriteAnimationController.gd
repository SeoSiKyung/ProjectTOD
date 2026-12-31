extends RefCounted

var errorMessage: String = ""
var _player: AnimationPlayer
var _skeleton: Skeleton3D


func Initialize(player: AnimationPlayer) -> void:
	_player = player


func SetSkeleton(skeleton: Skeleton3D) -> void:
	_player.stop(true)
	for key: StringName in _player.get_animation_library_list():
		_player.remove_animation_library(key)
	_player.clear_caches()
	_skeleton = skeleton


func ImportAnimations(source: Node3D, libraryName: StringName) -> bool:
	errorMessage = ""
	if _skeleton == null:
		errorMessage = "먼저 Skeleton이 있는 캐릭터를 불러오세요."
		return false
	var library: AnimationLibrary = AnimationLibrary.new()
	for player: AnimationPlayer in source.find_children("*", "AnimationPlayer", true, false):
		var root: Node = player.get_node_or_null(player.root_node)
		if root == null:
			errorMessage = "원본 애니메이션의 루트가 없습니다."
			return false
		for key: String in player.get_animation_list():
			var clip: Animation = player.get_animation(key).duplicate() as Animation
			if not _BindTracks(root, clip):
				errorMessage = "%s · %s" % [key, errorMessage]
				return false
			var name: String = key.replace("/", "_")
			if library.has_animation(name) or library.add_animation(name, clip) != OK:
				errorMessage = "클립 이름이 중복되거나 잘못되었습니다. %s" % name
				return false
	if library.get_animation_list().is_empty():
		errorMessage = "파일에 재생 가능한 애니메이션이 없습니다."
		return false

	# 전체 파일이 검증된 후에만 기존 라이브러리를 교체한다.
	var previous: AnimationLibrary
	if _player.has_animation_library(libraryName):
		previous = _player.get_animation_library(libraryName)
		RemoveLibrary(libraryName)
	if _player.add_animation_library(libraryName, library) != OK:
		if previous != null:
			_player.add_animation_library(libraryName, previous)
		errorMessage = "라이브러리를 등록할 수 없습니다. %s" % libraryName
		return false
	return true


func RemoveLibrary(key: StringName) -> void:
	if _player.assigned_animation.begins_with(String(key) + "/"):
		_player.stop(true)
		_skeleton.reset_bone_poses()
	_player.remove_animation_library(key)


func GetAnimationNames() -> PackedStringArray:
	return _player.get_animation_list()


func Select(key: StringName) -> void:
	_player.stop(true)
	# 이전 클립에서만 사용한 뼈의 자세가 다음 클립에 남지 않게 한다.
	_skeleton.reset_bone_poses()
	_player.play(key)
	_player.pause()
	Seek(0.0)


func Play() -> void:
	if _player.current_animation_position >= _player.current_animation_length:
		Seek(0.0)
	_player.play()


func Pause() -> void:
	_player.pause()


func Stop() -> void:
	Pause()
	Seek(0.0)


func Seek(seconds: float) -> void:
	_player.seek(clampf(seconds, 0.0, _player.current_animation_length), true)


func _BindTracks(root: Node, clip: Animation) -> bool:
	var target: Node = _player.get_node(_player.root_node)
	var path: NodePath = target.get_path_to(_skeleton)
	if clip.get_track_count() == 0:
		errorMessage = "빈 클립입니다."
		return false
	for index: int in clip.get_track_count():
		var track: NodePath = clip.track_get_path(index)
		if clip.track_get_type(index) not in [Animation.TYPE_POSITION_3D,
				Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D] or track.get_subname_count() != 1:
			errorMessage = "지원하지 않는 트랙입니다. %s" % track
			return false
		var rig: Skeleton3D = root.get_node_or_null(NodePath(track.get_concatenated_names())) as Skeleton3D
		var bone: StringName = track.get_subname(0)
		if rig == null or rig.find_bone(bone) < 0:
			errorMessage = "원본 뼈를 찾을 수 없습니다. %s" % track
			return false
		if not _CheckBone(rig, rig.find_bone(bone)):
			return false
		clip.track_set_path(index, NodePath("%s:%s" % [path, bone]))
	return true


func _CheckBone(source: Skeleton3D, index: int) -> bool:
	var target: int = _skeleton.find_bone(source.get_bone_name(index))
	while index >= 0:
		var bone: StringName = source.get_bone_name(index)
		if target < 0 or _skeleton.get_bone_name(target) != bone:
			errorMessage = "뼈 또는 상위 계층 불일치 · %s" % bone
			return false
		if not source.get_bone_rest(index).is_equal_approx(_skeleton.get_bone_rest(target)):
			errorMessage = "기본 자세 불일치 · %s" % bone
			return false
		index = source.get_bone_parent(index)
		target = _skeleton.get_bone_parent(target)
	if target >= 0:
		errorMessage = "루트 뼈 계층이 다릅니다."
		return false
	return true
