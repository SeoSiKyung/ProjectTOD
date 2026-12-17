extends RefCounted

const ScenarioData = preload("res://editor/ScenarioData.gd")
const FILE_NAME: String = "scenario.json"

var folder: String
var data: ScenarioData
var errorMessage: String
var _saved: String
var _digest: String


static func ValidName(value: Variant) -> bool:
	return value is String and not value.is_empty() and value == value.strip_edges() \
			and not value.contains("\n") and not value.contains("\r") and not value.contains("\t")


func HasChanges() -> bool:
	return data.Encode() != _saved


func Create(parent: String, title: String, tycoon: bool) -> bool:
	if not ValidName(title) or not title.is_valid_filename() or title.ends_with("."):
		errorMessage = "폴더 이름으로 사용할 수 있는 시나리오 이름을 입력하세요."
		return false
	folder = parent.path_join(title)
	if DirAccess.make_dir_absolute(folder) != OK:
		errorMessage = "새 폴더를 만들 수 없습니다. 같은 이름의 폴더가 있는지 확인하세요.\n" + folder
		return false
	data = ScenarioData.new()
	data.name = title
	data.includeTycoon = tycoon
	return Save()


func Open(root: String) -> bool:
	folder = root
	var dir := DirAccess.open(root)
	errorMessage = "scenario.json을 열 수 없습니다. 시나리오 폴더를 선택하세요."
	if dir == null or dir.is_link(FILE_NAME):
		return false
	var file := FileAccess.open(root.path_join(FILE_NAME), FileAccess.READ)
	if file == null:
		return false
	var source: String = file.get_as_text()
	var json := JSON.new()
	errorMessage = "시나리오 형식 또는 버전이 올바르지 않습니다."
	if json.parse(source) != OK or not json.data is Dictionary:
		return false
	var doc: Dictionary = json.data
	if doc.get("formatVersion") != 1 or not ValidName(doc.get("name")) \
			or not doc.get("includeTycoon") is bool or not doc.get("contents") is Array:
		return false
	data = ScenarioData.new()
	data.name = doc.name
	data.includeTycoon = doc.includeTycoon
	var ids: Dictionary = {}
	for row: Variant in doc.contents:
		errorMessage = "콘텐츠 종류, 이름, ID 또는 상대 경로를 확인하세요."
		if not row is Dictionary or row.get("type") != "defense" or not ValidName(row.get("name")) \
				or not row.get("id") is String or data.NameTaken(row.name):
			return false
		var key: String = row.id
		if key.length() != 32 or not key.is_valid_hex_number(false) or key.to_lower() != key \
				or key.begins_with("-") or key.begins_with("+") or ids.has(key):
			return false
		var entry := ScenarioData.Entry.new(key, row.name)
		if row.get("path") != entry.path or not CheckPath(entry, true):
			return false
		ids[key] = true
		data.contents.append(entry)
	_saved = data.Encode()
	_digest = source.sha256_text()
	errorMessage = ""
	return true


# 목록을 열 때는 누락된 하위 폴더도 남겨 수동 제거할 수 있게 한다. 링크는 허용하지 않는다.
func CheckPath(entry: ScenarioData.Entry, allowMissing: bool = false) -> bool:
	var root := DirAccess.open(folder)
	errorMessage = "콘텐츠 폴더가 없거나 외부 링크가 포함되어 있습니다.\n" + entry.name
	if root == null or root.is_link("defense"):
		return false
	if allowMissing and not root.dir_exists("defense"):
		errorMessage = ""
		return true
	var directory := DirAccess.open(folder.path_join("defense"))
	if directory == null or directory.is_link(entry.id) or (not allowMissing and not directory.dir_exists(entry.id)):
		return false
	errorMessage = ""
	return true


func NewEntry(title: String) -> ScenarioData.Entry:
	var dir := DirAccess.open(folder)
	errorMessage = "맵 보관 폴더를 사용할 수 없습니다."
	if dir == null or dir.is_link("defense"):
		return null
	if not dir.dir_exists("defense") and dir.make_dir("defense") != OK:
		return null
	errorMessage = ""
	return ScenarioData.Entry.new(Crypto.new().generate_random_bytes(16).hex_encode(), title)


func Save() -> bool:
	var dir := DirAccess.open(folder)
	var target: String = folder.path_join(FILE_NAME)
	errorMessage = "시나리오 파일이 변경되었거나 접근할 수 없습니다.\n" + target
	if dir == null or dir.is_link(FILE_NAME) or dir.dir_exists(FILE_NAME):
		return false
	if _digest.is_empty():
		if dir.file_exists(FILE_NAME):
			return false
	elif not dir.file_exists(FILE_NAME) or FileAccess.get_sha256(target) != _digest:
		return false
	var text: String = data.Encode()
	var temp: String = target + "." + Crypto.new().generate_random_bytes(16).hex_encode()
	errorMessage = "시나리오 저장에 실패했습니다.\n" + target
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	var written: bool = file.store_string(text)
	file.close()
	if not written or FileAccess.get_sha256(temp) != text.sha256_text():
		DirAccess.remove_absolute(temp)
		return false
	var backup: String = temp + ".bak"
	if not _digest.is_empty() and DirAccess.rename_absolute(target, backup) != OK:
		DirAccess.remove_absolute(temp)
		return false
	if DirAccess.rename_absolute(temp, target) != OK:
		if not _digest.is_empty() and DirAccess.rename_absolute(backup, target) != OK:
			errorMessage += "\n이전 파일 보관 위치 " + backup
		DirAccess.remove_absolute(temp)
		return false
	errorMessage = ""
	if not _digest.is_empty() and DirAccess.remove_absolute(backup) != OK:
		errorMessage = "저장은 완료했지만 이전 파일이 남아 있습니다.\n" + backup
	_saved = text
	_digest = text.sha256_text()
	return true
