extends RefCounted

const DatabaseFile = preload("res://editor/database/DatabaseFile.gd")

var errorMessage: String
var _database: DatabaseFile
var _idsByPath: Dictionary[String, int] = {}
var _textures: Dictionary[int, Texture2D] = {}


func Initialize(database: DatabaseFile) -> void:
	_database = database
	_idsByPath.clear()
	_textures.clear()


func GetCount() -> int:
	return _database.GetIllustrationCount() if _database != null else 0


func GetName(id: int) -> String:
	return _database.GetIllustrationName(id)


func GetTexture(id: int) -> Texture2D:
	if not _textures.has(id):
		var path: String = _database.GetIllustrationPath(id)
		var image: Image = Image.new()
		if image.load(path) != OK or image.is_empty():
			push_warning("일러스트를 불러올 수 없습니다. %s" % path)
			return null
		_textures[id] = ImageTexture.create_from_image(image)
	return _textures[id]


func Register(path: String) -> int:
	if _database == null:
		errorMessage = "먼저 데이터베이스를 열거나 만드세요."
		return -1
	var sourcePath: String = path.simplify_path()
	if _idsByPath.has(sourcePath):
		return _idsByPath[sourcePath]

	var image: Image = Image.new()
	if image.load(sourcePath) != OK or image.is_empty():
		errorMessage = "이미지 파일을 읽을 수 없습니다."
		return -1

	var id: int = _database.RegisterIllustration(sourcePath)
	if id < 0:
		errorMessage = _database.errorMessage
		return -1
	_textures[id] = ImageTexture.create_from_image(image)
	_idsByPath[sourcePath] = id
	return id
