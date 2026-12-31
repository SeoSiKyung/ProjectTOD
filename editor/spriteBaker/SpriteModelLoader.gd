extends RefCounted

var errorMessage: String = ""


func LoadModel(path: String, requireMesh: bool = true) -> Node3D:
	errorMessage = ""
	if path.get_extension().to_lower() not in ["glb", "gltf"] or not FileAccess.file_exists(path):
		errorMessage = "GLB 또는 glTF 파일을 확인하세요. %s" % path
		return null

	var document: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	var result: Error = document.append_from_file(path, state)
	if result != OK:
		errorMessage = "%s 가져오기 실패 (%s)" % [path, error_string(result)]
		return null

	# 고정 자세 클립도 외부 Skeleton에 적용할 수 있도록 불변 트랙을 유지한다.
	var scene: Node = document.generate_scene(state, 30.0, false, false)
	if not scene is Node3D:
		if scene != null:
			scene.free()
		errorMessage = "%s에서 3D 씬을 생성할 수 없습니다." % path
		return null

	if requireMesh and not scene is MeshInstance3D and scene.find_children("*", "MeshInstance3D", true, false).is_empty():
		scene.free()
		errorMessage = "표시할 메시가 없습니다. %s" % path
		return null

	# 원본의 카메라, 조명 및 자동 재생이 미리보기 설정과 충돌하지 않도록 한다.
	for camera: Camera3D in scene.find_children("*", "Camera3D", true, false):
		camera.current = false
	for light: Light3D in scene.find_children("*", "Light3D", true, false):
		light.visible = false
	for player: AnimationPlayer in scene.find_children("*", "AnimationPlayer", true, false):
		player.autoplay = ""
		player.active = false
	return scene as Node3D


func FindSkeletons(model: Node3D) -> Array[Skeleton3D]:
	var skeletons: Array[Skeleton3D] = []
	if model is Skeleton3D:
		skeletons.append(model)
	for skeleton: Skeleton3D in model.find_children("*", "Skeleton3D", true, false):
		skeletons.append(skeleton)
	return skeletons
