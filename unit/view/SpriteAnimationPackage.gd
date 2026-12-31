class_name SpriteAnimationPackage
extends RefCounted

const Data = preload("res://scripts/data/types/SpriteAnimationData.gd")
const AnimationFile = preload("res://scripts/data/SpriteAnimationFile.gd")

# 외형 소유자가 한 번 읽어 모든 인스턴스에 전달한다. 사용 중인 패키지는 교체하지 않는다.
var data: Data
var textures: Array[Texture2D] = []
var errorMessage: String


func Load(path: String) -> bool:
	if data != null or path.get_file() != AnimationFile.FILE_NAME:
		errorMessage = "새 패키지에 sprite.json을 지정하세요."
		return false
	var folder: String = path.get_base_dir()
	var file: AnimationFile = AnimationFile.new()
	var metadata: Data = file.Read(folder)
	if metadata == null:
		errorMessage = file.errorMessage
		return false
	if not metadata.displaySize.is_finite() or not metadata.pivot.is_finite():
		errorMessage = "표시 크기 또는 Pivot이 유효하지 않습니다."
		return false
	var pages: Array[Texture2D] = []
	for i: int in metadata.atlases.size():
		var image: Image = file.ReadAtlas(folder, metadata, i)
		if image == null:
			errorMessage = file.errorMessage
			return false
		var texture: ImageTexture = ImageTexture.create_from_image(image)
		if texture == null:
			errorMessage = "Atlas 텍스처 생성 실패 · %s" % metadata.atlases[i].path
			return false
		pages.append(texture)
	data = metadata
	textures = pages
	errorMessage = ""
	return true
