class_name UnitVisualResources
extends RefCounted

var errorMessage: String
var textureBytes: int = 0
var _packages: Dictionary[String, SpriteAnimationPackage] = {}
var _idsByPath: Dictionary[String, String] = {}


func Register(path: String) -> SpriteAnimationPackage:
	errorMessage = ""
	var key: String = path.replace("\\", "/").simplify_path()
	if _idsByPath.has(key):
		return GetPackage(_idsByPath[key])

	var candidate: SpriteAnimationPackage = SpriteAnimationPackage.new()
	if not candidate.Load(key):
		errorMessage = candidate.errorMessage
		return null
	var id: String = candidate.data.visualId
	if _packages.has(id):
		errorMessage = "다른 패키지가 같은 Visual ID를 사용합니다. 기존 외형을 해제한 뒤 다시 여세요. " + id
		return null

	_packages[id] = candidate
	_idsByPath[key] = id
	for atlas: Dictionary in candidate.data.atlases:
		textureBytes += int(atlas.width) * int(atlas.height) * 4
	return candidate


func GetPackage(visualId: String) -> SpriteAnimationPackage:
	return _packages.get(visualId)


func Clear() -> void:
	_packages.clear()
	_idsByPath.clear()
	textureBytes = 0
	errorMessage = ""
