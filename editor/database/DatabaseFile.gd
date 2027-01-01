extends RefCounted

const CHARACTER_SLOTS: int = 1000
const DIRECTORY: String = "database"
const MANIFEST: String = "database.json"
const CHARACTERS: String = "characters.json"
const TAGS: String = "tags.json"
const ILLUSTRATIONS: String = "illustrations.json"
const IMAGE_FOLDER: String = "illustrations"
const IMAGE_EXTENSIONS: Array[String] = ["png", "jpg", "jpeg", "webp"]
const FORMAT_VERSION: int = 1

var folder: String
var databaseId: String
var errorMessage: String

var _characters: Dictionary[int, Dictionary] = {}
var _tags: Array[Dictionary] = []
var _illustrations: Array[Dictionary] = []
var _savedText: Dictionary[String, String] = {}


func OpenScenario(scenarioFolder: String) -> bool:
	folder = scenarioFolder.path_join(DIRECTORY)
	var parent: DirAccess = DirAccess.open(scenarioFolder)
	if parent == null or parent.is_link(DIRECTORY) or parent.file_exists(DIRECTORY):
		return _Fail(MANIFEST, "시나리오의 데이터베이스 폴더를 열 수 없습니다.")
	if not parent.dir_exists(DIRECTORY):
		return true

	var directory: DirAccess = DirAccess.open(folder)
	if directory == null:
		return _Fail(MANIFEST, "데이터베이스 폴더에 접근할 수 없습니다.")
	for fileName: String in [MANIFEST, CHARACTERS, TAGS, ILLUSTRATIONS]:
		if directory.file_exists(fileName) or directory.dir_exists(fileName) or directory.is_link(fileName):
			return _ReadDatabase()
	return true


func _ReadDatabase() -> bool:
	var manifest: Variant = _ReadJson(MANIFEST)
	if manifest == null:
		return false
	if not manifest is Dictionary or manifest.get("formatVersion") != FORMAT_VERSION \
			or not manifest.get("databaseId") is String or manifest.databaseId.is_empty():
		return _Fail(MANIFEST, "DB 형식, 버전 또는 ID가 올바르지 않습니다.")
	databaseId = manifest.databaseId
	if not _ReadCatalog(TAGS, _tags) or not _ReadCatalog(ILLUSTRATIONS, _illustrations):
		return false

	var directory: DirAccess = DirAccess.open(folder)
	if not _illustrations.is_empty() and directory.is_link(IMAGE_FOLDER):
		return _Fail(ILLUSTRATIONS, "일러스트 폴더에 외부 링크가 있습니다.")
	var images: DirAccess = DirAccess.open(folder.path_join(IMAGE_FOLDER))
	for row: Dictionary in _illustrations:
		var filePath: Variant = row.get("path")
		if not filePath is String or filePath != IMAGE_FOLDER.path_join(filePath.get_file()) \
				or filePath.get_extension() not in IMAGE_EXTENSIONS or images == null \
				or images.is_link(filePath.get_file()) or not images.file_exists(filePath.get_file()):
			return _Fail(ILLUSTRATIONS, "일러스트 %d의 이미지 경로를 확인하세요." % row.id)

	var records: Variant = _ReadJson(CHARACTERS)
	if records == null:
		return false
	if not records is Array:
		return _Fail(CHARACTERS, "캐릭터 목록 형식이 올바르지 않습니다.")
	for row: Variant in records:
		if not row is Dictionary or not _ValidId(row.get("id"), CHARACTER_SLOTS) \
				or _characters.has(int(row.id)) or not _ValidCharacter(row):
			return _Fail(CHARACTERS, "캐릭터 정보 또는 연결이 올바르지 않습니다.")
		_characters[int(row.id)] = row
	return true


func GetCharacters() -> Dictionary[int, Dictionary]:
	return _characters.duplicate(true)


func GetTagCount() -> int:
	return _tags.size()


func GetTagName(id: int) -> String:
	return _tags[id].name


func GetIllustrationCount() -> int:
	return _illustrations.size()


func GetIllustrationName(id: int) -> String:
	return _illustrations[id].name


func GetIllustrationPath(id: int) -> String:
	return folder.path_join(_illustrations[id].path)


func SaveCharacters(rows: Array[Dictionary]) -> bool:
	var characters: Dictionary[int, Dictionary] = _characters.duplicate()
	for row: Dictionary in rows:
		if not _ValidId(row.get("id"), CHARACTER_SLOTS) or not _ValidCharacter(row):
			return _Fail(CHARACTERS, "등록된 태그와 일러스트 연결을 확인하세요.")
		characters[int(row.id)] = row.duplicate(true)
	var ids: Array[int] = characters.keys()
	ids.sort()
	var records: Array[Dictionary] = []
	for id: int in ids:
		records.append(characters[id])
	if not _EnsureCreated() or not _WriteJson(CHARACTERS, records):
		return false
	_characters = characters
	return true


func RegisterTag(tagName: String) -> bool:
	for tag: Dictionary in _tags:
		if tag.name.nocasecmp_to(tagName) == 0:
			return _Fail(TAGS, "이미 등록된 태그입니다.")
	var tags: Array[Dictionary] = _tags.duplicate()
	tags.append({"id": tags.size(), "name": tagName})
	if not _EnsureCreated() or not _WriteJson(TAGS, tags):
		return false
	_tags = tags
	return true


func RegisterIllustration(sourcePath: String) -> int:
	var extension: String = sourcePath.get_extension().to_lower()
	if extension not in IMAGE_EXTENSIONS:
		_Fail(ILLUSTRATIONS, "지원하는 이미지 형식을 선택하세요.")
		return -1
	if not _EnsureCreated():
		return -1
	var directory: DirAccess = DirAccess.open(folder)
	if directory == null or directory.is_link(IMAGE_FOLDER) \
			or (not directory.dir_exists(IMAGE_FOLDER) and directory.make_dir(IMAGE_FOLDER) != OK):
		_Fail(ILLUSTRATIONS, "이미지 형식 또는 저장 폴더를 확인하세요.")
		return -1

	var id: int = _illustrations.size()
	var relativePath: String = IMAGE_FOLDER.path_join("%s.%s" % [_NewId(), extension])
	var destination: String = folder.path_join(relativePath)
	if DirAccess.copy_absolute(sourcePath, destination) != OK:
		DirAccess.remove_absolute(destination)
		_Fail(ILLUSTRATIONS, "이미지 원본을 복사할 수 없습니다.")
		return -1
	var illustrations: Array[Dictionary] = _illustrations.duplicate()
	illustrations.append({"id": id, "name": sourcePath.get_file(), "path": relativePath})
	if not _WriteJson(ILLUSTRATIONS, illustrations):
		DirAccess.remove_absolute(destination)
		return -1
	_illustrations = illustrations
	return id


func _EnsureCreated() -> bool:
	var parent: DirAccess = DirAccess.open(folder.get_base_dir())
	if parent == null or parent.is_link(DIRECTORY) or parent.file_exists(DIRECTORY):
		return _Fail(MANIFEST, "시나리오에 데이터베이스를 저장할 수 없습니다.")
	if _savedText.has(MANIFEST):
		return true
	if not parent.dir_exists(DIRECTORY) and parent.make_dir(DIRECTORY) != OK:
		return _Fail(MANIFEST, "데이터베이스 폴더를 만들 수 없습니다.")

	var directory: DirAccess = DirAccess.open(folder)
	if directory == null:
		return _Fail(MANIFEST, "데이터베이스 폴더에 접근할 수 없습니다.")
	for fileName: String in [MANIFEST, CHARACTERS, TAGS, ILLUSTRATIONS]:
		if directory.file_exists(fileName) or directory.dir_exists(fileName) or directory.is_link(fileName):
			return _Fail(fileName, "데이터베이스 파일이 다른 곳에서 추가되었습니다. 시나리오를 다시 열어 주세요.")

	databaseId = _NewId()
	# 목록 파일을 모두 쓴 후 DB 진입 파일을 공개한다.
	if _WriteJson(CHARACTERS, []) and _WriteJson(TAGS, []) and _WriteJson(ILLUSTRATIONS, []) \
			and _WriteJson(MANIFEST, {"formatVersion": FORMAT_VERSION, "databaseId": databaseId}):
		return true

	for fileName: String in _savedText:
		DirAccess.remove_absolute(folder.path_join(fileName))
	_savedText.clear()
	return false


func _ReadCatalog(fileName: String, entries: Array[Dictionary]) -> bool:
	var records: Variant = _ReadJson(fileName)
	if records == null:
		return false
	if not records is Array:
		return _Fail(fileName, "등록 목록 형식이 올바르지 않습니다.")
	entries.resize(records.size())
	for row: Variant in records:
		if not row is Dictionary or not _ValidId(row.get("id"), records.size()) \
				or not row.get("name") is String or row.name.is_empty() or not entries[int(row.id)].is_empty():
			return _Fail(fileName, "등록 항목의 ID 또는 이름이 올바르지 않습니다.")
		entries[int(row.id)] = row
	return true


func _ValidCharacter(row: Dictionary) -> bool:
	if not row.get("name") is String or not row.get("summary") is String or not row.get("details") is String \
			or not row.get("tagIds") is Array or (row.get("illustrationId") != null \
			and not _ValidId(row.illustrationId, _illustrations.size())):
		return false
	var tags: Dictionary[int, bool] = {}
	for id: Variant in row.tagIds:
		if not _ValidId(id, _tags.size()) or tags.has(int(id)):
			return false
		tags[int(id)] = true
	return true


func _ReadJson(fileName: String) -> Variant:
	var directory: DirAccess = DirAccess.open(folder)
	var path: String = folder.path_join(fileName)
	if directory == null or directory.is_link(fileName) or not FileAccess.file_exists(path):
		_Fail(fileName, "DB 파일을 열 수 없습니다.")
		return null
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		_Fail(fileName, "DB 파일을 열 수 없습니다.")
		return null
	var source: String = file.get_as_text()
	var json: JSON = JSON.new()
	if json.parse(source) != OK or json.data == null:
		_Fail(fileName, "JSON 형식이 올바르지 않습니다.")
		return null
	_savedText[fileName] = source
	return json.data


func _WriteJson(fileName: String, value: Variant) -> bool:
	var directory: DirAccess = DirAccess.open(folder)
	var path: String = folder.path_join(fileName)
	if directory == null or directory.is_link(fileName) or directory.dir_exists(fileName) \
			or directory.file_exists(fileName) != _savedText.has(fileName) \
			or (_savedText.has(fileName) and FileAccess.get_file_as_string(path) != _savedText[fileName]):
		return _Fail(fileName, "파일에 접근할 수 없거나 다른 곳에서 파일이 변경되었습니다.")

	var source: String = JSON.stringify(value, "\t") + "\n"
	var temp: String = path + "." + _NewId() + ".tmp"
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return _Fail(fileName, "임시 파일을 만들 수 없습니다.")
	var written: bool = file.store_string(source)
	file.close()
	if not written or FileAccess.get_file_as_string(temp) != source or DirAccess.rename_absolute(temp, path) != OK:
		DirAccess.remove_absolute(temp)
		return _Fail(fileName, "DB 파일을 저장할 수 없습니다.")
	_savedText[fileName] = source
	errorMessage = ""
	return true


func _Fail(fileName: String, message: String) -> bool:
	errorMessage = "%s\n%s" % [message, folder.path_join(fileName)]
	return false


static func _ValidId(value: Variant, limit: int) -> bool:
	return (value is float or value is int) and value >= 0 and value < limit and value == int(value)


static func _NewId() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()
