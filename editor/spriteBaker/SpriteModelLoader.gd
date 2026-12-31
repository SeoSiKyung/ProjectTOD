extends RefCounted

var errorMessage: String = ""


# 외부 glTF 버퍼와 이미지는 모델 파일을 기준으로 해석한다.
static func Dependencies(path: String) -> PackedStringArray:
	var uris: PackedStringArray = []
	if path.get_extension().to_lower() != "gltf":
		return uris
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if doc is Dictionary:
		for section: String in ["buffers", "images"]:
			if not doc.get(section) is Array:
				continue
			for row: Variant in doc[section]:
				if row is Dictionary and row.get("uri") is String and not row.uri.begins_with("data:"):
					if not uris.has(row.uri):
						uris.append(row.uri)
	return uris


# 사용자가 다시 연결한 파일만 메모리에서 치환한다. 원본과 제작 파일에는 바이너리를 쓰지 않는다.
static func _Append(document: GLTFDocument, path: String, state: GLTFState, links: Dictionary) -> Error:
	if links.is_empty() or path.get_extension().to_lower() != "gltf":
		return document.append_from_file(path, state)
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not doc is Dictionary:
		return ERR_PARSE_ERROR
	for section: String in ["buffers", "images"]:
		if not doc.get(section, []) is Array:
			return ERR_PARSE_ERROR
		for row: Variant in doc.get(section, []):
			if not row is Dictionary or not links.has(row.get("uri", "")):
				continue
			var source: String = links[row.uri]
			var bytes: PackedByteArray = FileAccess.get_file_as_bytes(source)
			if bytes.is_empty():
				return ERR_FILE_CANT_READ
			var mime: String = "application/octet-stream"
			if section == "images":
				var ext: String = source.get_extension().to_lower()
				mime = row.get("mimeType", "image/" + ("jpeg" if ext == "jpg" else ext))
			row.uri = "data:%s;base64,%s" % [mime, Marshalls.raw_to_base64(bytes)]
	return document.append_from_buffer(JSON.stringify(doc, "", false, true).to_utf8_buffer(), path, state)


func LoadModel(path: String, requireMesh: bool = true, links: Dictionary = {}) -> Node3D:
	errorMessage = ""
	if path.get_extension().to_lower() not in ["glb", "gltf"] or not FileAccess.file_exists(path):
		errorMessage = "GLB 또는 glTF 파일을 확인하세요. %s" % path
		return null

	var document: GLTFDocument = GLTFDocument.new()
	var state: GLTFState = GLTFState.new()
	var result: Error = _Append(document, path, state, links)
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
