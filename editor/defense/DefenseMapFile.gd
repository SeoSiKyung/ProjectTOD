extends RefCounted

const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const FILE_NAME: String = "map.json"
const FORMAT_VERSION: int = 1
const MAP_ID: String = "2"

var errorMessage: String = ""
var _size: Vector2


func _init(mapSize: Vector2) -> void:
	_size = mapSize


static func Encode(data: DefenseMapData) -> String:
	var points: Array[Dictionary] = []
	for point: DefenseMapData.DefenseSpawnPointData in data.spawnPoints:
		points.append({
			"key": str(point.key),
			"x": int(point.position.x),
			"y": int(point.position.y),
		})
	return JSON.stringify({
		"formatVersion": FORMAT_VERSION,
		"mapId": MAP_ID,
		"spawnPoints": points,
	}, "\t", false) + "\n"


func Read(folder: String) -> DefenseMapData:
	return _ReadFile(folder.path_join(FILE_NAME))


func _ReadFile(path: String) -> DefenseMapData:
	errorMessage = ""
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		errorMessage = "map.json을 열 수 없습니다. " + error_string(FileAccess.get_open_error())
		return null
	var json: JSON = JSON.new()
	var contents: String = file.get_as_text()
	var readError: Error = file.get_error()
	file.close()
	if readError != OK and readError != ERR_FILE_EOF:
		errorMessage = "map.json을 읽지 못했습니다. " + error_string(readError)
		return null
	if json.parse(contents) != OK:
		errorMessage = "잘못된 JSON입니다. %d행을 확인하세요." % json.get_error_line()
		return null
	if not json.data is Dictionary:
		errorMessage = "맵 데이터는 JSON 객체여야 합니다."
		return null
	var document: Dictionary = json.data
	if not _IsInteger(document.get("formatVersion")) or document.formatVersion != FORMAT_VERSION:
		errorMessage = "지원하지 않는 저장 형식입니다. 버전 1만 열 수 있습니다."
		return null
	if not document.get("mapId") is String or document.mapId != MAP_ID:
		errorMessage = "내장 맵 ID 2만 지원합니다."
		return null
	if not document.get("spawnPoints") is Array:
		errorMessage = "스폰 위치 목록이 없거나 형식이 잘못되었습니다."
		return null

	var data: DefenseMapData = DefenseMapData.new()
	var keys: Dictionary[int, bool] = {}
	for entry: Variant in document.spawnPoints:
		var index: int = data.spawnPoints.size() + 1
		if not entry is Dictionary or not _IsKey(entry.get("key")):
			errorMessage = "%d번째 스폰 Key는 음이 아닌 정수 문자열이어야 합니다." % index
			return null
		var key: int = entry.key.to_int()
		if keys.has(key):
			errorMessage = "스폰 Key %d가 중복됩니다." % key
			return null
		if not _IsInteger(entry.get("x")) or not _IsInteger(entry.get("y")) \
				or entry.x < 0 or entry.y < 0 or entry.x >= _size.x or entry.y >= _size.y:
			errorMessage = "Key %d의 좌표는 맵 범위 안의 정수여야 합니다." % key
			return null
		keys[key] = true
		data.spawnPoints.append(DefenseMapData.DefenseSpawnPointData.new(key, Vector2(entry.x, entry.y)))
	return data


func _IsInteger(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floorf(value))


func _IsKey(value: Variant) -> bool:
	if not value is String or not value.is_valid_int() or value.begins_with("-") or value.begins_with("+"):
		return false
	var limit: String = str(DefenseMapData.MAX_KEY)
	return value.length() < limit.length() or (value.length() == limit.length() and value <= limit)


func Write(folder: String, data: DefenseMapData) -> bool:
	errorMessage = ""
	var path: String = folder.path_join(FILE_NAME)
	var suffix: String = ".%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var temp: String = path + suffix + ".tmp"
	var backup: String = path + suffix + ".bak"
	if DirAccess.dir_exists_absolute(path) or FileAccess.file_exists(temp) or FileAccess.file_exists(backup):
		errorMessage = "저장 경로를 사용할 수 없습니다."
		return false
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		errorMessage = "임시 파일을 만들 수 없습니다. " + error_string(FileAccess.get_open_error())
		return false
	var contents: String = Encode(data)
	var written: bool = file.store_string(contents)
	file.flush()
	var writeError: Error = file.get_error()
	file.close()
	if not written or writeError != OK:
		errorMessage = "임시 파일에 기록하지 못했습니다."
		DirAccess.remove_absolute(temp)
		return false
	var verified: DefenseMapData = _ReadFile(temp)
	if verified == null or Encode(verified) != contents:
		errorMessage = "저장 데이터 검증에 실패했습니다. " + errorMessage
		DirAccess.remove_absolute(temp)
		return false

	# 검증된 파일을 설치할 때만 원본을 옮기고, 교체 실패 시 복원한다.
	var existing: bool = FileAccess.file_exists(path)
	if existing and DirAccess.rename_absolute(path, backup) != OK:
		errorMessage = "기존 map.json을 보존할 수 없어 저장을 중단했습니다."
		DirAccess.remove_absolute(temp)
		return false
	var result: Error = DirAccess.rename_absolute(temp, path)
	if result != OK:
		errorMessage = "map.json 교체에 실패했습니다. " + error_string(result)
		if existing and DirAccess.rename_absolute(backup, path) != OK:
			errorMessage += "\n원본 보관 위치: " + backup
		DirAccess.remove_absolute(temp)
		return false
	if existing and DirAccess.remove_absolute(backup) != OK:
		errorMessage = "저장은 완료했지만 이전 파일이 남아 있습니다.\n" + backup
	return true
