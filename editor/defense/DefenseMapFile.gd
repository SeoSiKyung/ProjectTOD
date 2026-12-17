extends RefCounted

const DefenseMapData = preload("res://editor/defense/DefenseMapData.gd")
const CommandPostPlacement = preload("res://editor/defense/DefenseCommandPostPlacement.gd")
const FILE_NAME: String = "map.json"
const Terrain = DefenseMapData.DefenseTerrain
const FORMAT_VERSION: int = 4
const MAP_ID: String = "2"

var errorMessage: String = ""
var _size: Vector2
var _placement: CommandPostPlacement


func _init(mapSize: Vector2, placement: CommandPostPlacement) -> void:
	_size = mapSize
	_placement = placement


static func Encode(data: DefenseMapData) -> String:
	var points: Array[Dictionary] = []
	for point: DefenseMapData.DefenseSpawnPointData in data.spawnPoints:
		points.append({
			"key": str(point.key),
			"x": int(point.position.x),
			"y": int(point.position.y),
		})
	var waves: Array[Dictionary] = []
	for wave: DefenseSpawnData in data.waves:
		waves.append({
			"spawnTimeMs": wave.spawnTimeMs,
			"spawnPointKey": str(wave.spawnPointKey),
			"characterKey": str(wave.characterKey),
			"count": wave.count,
		})
	var document := {
		"formatVersion": FORMAT_VERSION if data.terrain != null else 3,
		"mapId": MAP_ID,
		"commandPostCell": {"x": data.commandPostCell.x, "y": data.commandPostCell.y},
		"spawnPoints": points,
		"waves": waves,
	}
	if data.terrain != null:
		var size: Vector2i = data.terrain.background.get_size()
		document.mapId = "custom"
		document.width = size.x
		document.height = size.y
		document.background = Terrain.BACKGROUND
		document.navigationMask = Terrain.MASK
	return JSON.stringify(document, "\t", false) + "\n"


static func EditState(data: DefenseMapData) -> String:
	var state: String = Encode(data)
	if data.terrain != null:
		state += data.terrain.backgroundHash + data.terrain.maskHash
	return state


func Read(folder: String) -> DefenseMapData:
	var data: DefenseMapData = _ReadFile(folder.path_join(FILE_NAME))
	if data != null and data.terrain != null:
		data.terrain.RestoreBake(folder)
	return data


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
	if not _IsInteger(document.get("formatVersion")) \
			or document.formatVersion < 1 or document.formatVersion > FORMAT_VERSION:
		errorMessage = "저장 형식 버전 1~4만 열 수 있습니다."
		return null
	var custom: bool = document.formatVersion == 4
	if not document.get("mapId") is String or document.mapId != ("custom" if custom else MAP_ID):
		errorMessage = "지원하지 않는 맵 ID입니다."
		return null
	if not document.get("spawnPoints") is Array:
		errorMessage = "스폰 위치 목록이 없거나 형식이 잘못되었습니다."
		return null

	var data: DefenseMapData = DefenseMapData.new()
	var mapSize: Vector2 = _size
	var grid: DefenseDeploymentGrid = _placement.grid
	if custom:
		if document.get("background") != Terrain.BACKGROUND or document.get("navigationMask") != Terrain.MASK \
				or not _IsInteger(document.get("width")) or not _IsInteger(document.get("height")):
			errorMessage = "맵 이미지 경로 또는 크기 형식이 올바르지 않습니다."
			return null
		var folder: String = path.get_base_dir()
		data.terrain = Terrain.new()
		errorMessage = data.terrain.Import(folder.path_join(Terrain.BACKGROUND), folder.path_join(Terrain.MASK))
		if not errorMessage.is_empty():
			return null
		mapSize = data.terrain.background.get_size()
		if document.width != mapSize.x or document.height != mapSize.y:
			errorMessage = "저장된 맵 크기와 실제 이미지 크기가 다릅니다."
			return null
		grid = DefenseDeploymentFlowController.BuildGrid(Rect2(Vector2.ZERO, mapSize))
	if document.formatVersion >= 3:
		var cell: Variant = document.get("commandPostCell")
		var size: Vector2i = grid.gridSize
		if not cell is Dictionary or not _IsInteger(cell.get("x")) or not _IsInteger(cell.get("y")) \
				or cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
			errorMessage = "지휘소 셀은 배치 그리드 안의 정수 좌표여야 합니다."
			return null
		data.commandPostCell = Vector2i(int(cell.x), int(cell.y))
	if not custom and not _placement.CanPlace(data.commandPostCell):
		errorMessage = "셀 %s에 지휘소를 배치할 수 없습니다." % data.commandPostCell
		return null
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
				or entry.x < 0 or entry.y < 0 or entry.x >= mapSize.x or entry.y >= mapSize.y:
			errorMessage = "Key %d의 좌표는 맵 범위 안의 정수여야 합니다." % key
			return null
		keys[key] = true
		data.spawnPoints.append(DefenseMapData.DefenseSpawnPointData.new(key, Vector2(entry.x, entry.y)))
	if document.formatVersion >= 2 and not _ReadWaves(document.get("waves"), contents, keys, data):
		return null
	return data


func _ReadWaves(entries: Variant, contents: String, keys: Dictionary[int, bool], data: DefenseMapData) -> bool:
	if not entries is Array:
		errorMessage = "웨이브 목록이 없거나 형식이 잘못되었습니다."
		return false
	# JSON의 숫자는 float로 읽힌다. 원래 타입은 유지해 검사하고 두 정수 필드의
	# 자릿수는 원문에서 별도로 보존해 64비트 정밀도 손실을 피한다.
	var pattern: RegEx = RegEx.create_from_string(r'("(?:spawnTimeMs|count)"\s*:\s*)([0-9]+)(?:\.0+)?(?=\s*[,}])')
	var exact: Dictionary = JSON.parse_string(pattern.sub(contents, '$1"$2"', true))
	var total: int = 0
	for i: int in entries.size():
		var entry: Variant = entries[i]
		if not entry is Dictionary or not _IsKey(entry.get("spawnPointKey")) or not _IsKey(entry.get("characterKey")):
			errorMessage = "%d번째 웨이브의 Key 형식이 잘못되었습니다." % (i + 1)
			return false
		var pointKey: int = entry.spawnPointKey.to_int()
		var enemyKey: int = entry.characterKey.to_int()
		if not keys.has(pointKey):
			errorMessage = "%d번째 웨이브의 스폰 위치 %d가 없습니다." % [i + 1, pointKey]
			return false
		var enemy: CharacterData = GameDataManager.GetCharacterData(enemyKey)
		if enemy == null or enemy.characterType != CharacterType.ENEMY:
			errorMessage = "%d번째 웨이브의 몬스터 Key %d가 유효하지 않습니다." % [i + 1, enemyKey]
			return false
		var raw: Dictionary = exact.waves[i]
		if not _IsInteger(entry.get("spawnTimeMs")) or not _IsKey(raw.get("spawnTimeMs")) \
				or not _IsInteger(entry.get("count")) or not _IsKey(raw.get("count")):
			errorMessage = "%d번째 웨이브의 등장 시간 또는 수량이 잘못되었습니다." % (i + 1)
			return false
		var count: int = raw.count.to_int()
		if not DefenseMapData.CanAddCount(total, count):
			errorMessage = "%d번째 웨이브 수량 또는 전체 수량이 허용 범위를 벗어났습니다." % (i + 1)
			return false
		total += count
		data.waves.append(DefenseSpawnData.new(raw.spawnTimeMs.to_int(), pointKey, enemyKey, count))
	data.SortWaves()
	return true


func _IsInteger(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floorf(value))


func _IsKey(value: Variant) -> bool:
	return value is String and DefenseMapData.IsUnsignedInteger(value)


# 변경 여부는 편집 데이터와 별도로 실제 파일 바이트 및 파일 유무로 판단한다.
static func FileState(folder: String, custom: bool) -> Dictionary:
	var names: Array[String] = [FILE_NAME]
	if custom:
		names.append_array([Terrain.BACKGROUND, Terrain.MASK, Terrain.RESOURCE, Terrain.META])
	var state: Dictionary = {}
	for name: String in names:
		var path: String = folder.path_join(name)
		if FileAccess.file_exists(path):
			var digest: String = FileAccess.get_sha256(path)
			if digest.is_empty():
				return {}
			state[name] = digest
		else:
			state[name] = null
	return state


func _Unchanged(folder: String, expected: Dictionary) -> bool:
	if expected.is_empty() or FileState(folder, expected.has(Terrain.MASK)) != expected:
		errorMessage = "맵 파일이 외부에서 변경되었거나 읽을 수 없습니다. 덮어쓰지 않았습니다.\n" + folder
		return false
	return true


func Write(folder: String, data: DefenseMapData, expected: Dictionary = {}) -> bool:
	errorMessage = ""
	if data.terrain != null:
		return _WriteCustom(folder, data, expected)
	return _WriteDocument(folder, data, expected)


func _WriteDocument(folder: String, data: DefenseMapData, expected: Dictionary = {}) -> bool:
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
	if verified == null or EditState(verified) != EditState(data):
		errorMessage = "저장 데이터 검증에 실패했습니다. " + errorMessage
		DirAccess.remove_absolute(temp)
		return false

	# 검증된 파일을 설치할 때만 원본을 옮기고, 교체 실패 시 복원한다.
	if not expected.is_empty() and not _Unchanged(folder, expected):
		DirAccess.remove_absolute(temp)
		return false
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


func _WriteCustom(folder: String, data: DefenseMapData, expected: Dictionary) -> bool:
	if not FileAccess.file_exists(folder.path_join(FILE_NAME)):
		for name: String in [Terrain.BACKGROUND, Terrain.MASK, Terrain.RESOURCE, Terrain.META]:
			if FileAccess.file_exists(folder.path_join(name)):
				errorMessage = "기존 맵 리소스가 있습니다. 빈 프로젝트 폴더를 선택하세요.\n" + name
				return false
	var temp: String = folder.path_join(".tod-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_absolute(temp) != OK:
		errorMessage = "임시 맵 폴더를 만들지 못했습니다."
		return false
	var names: Array[String] = [Terrain.BACKGROUND, Terrain.MASK]
	var ok: bool = false
	if data.terrain.background.save_png(temp.path_join(Terrain.BACKGROUND)) != OK \
			or data.terrain.mask.save_png(temp.path_join(Terrain.MASK)) != OK:
		errorMessage = "맵 이미지 저장에 실패했습니다."
	elif _WriteDocument(temp, data):
		var ready: bool = true
		if data.terrain.navigation != null:
			names.append(Terrain.RESOURCE)
			names.append(Terrain.META)
			var directory := DirAccess.open(folder)
			ready = directory != null and not directory.is_link("baked") and data.terrain.SaveBake(temp)
			if ready:
				var check: DefenseMapData = Read(temp)
				ready = check != null and check.terrain.navigation != null \
					and DirAccess.make_dir_recursive_absolute(folder.path_join("baked")) == OK
			if not ready:
				errorMessage = "베이킹 결과 저장 또는 복원 검증에 실패했습니다."
		names.append(FILE_NAME)
		if ready and (expected.is_empty() or _Unchanged(folder, expected)):
			ok = _Install(folder, temp, names)
			if ok:
				data.terrain.bakePending = false
	for name: String in names:
		if FileAccess.file_exists(temp.path_join(name)):
			DirAccess.remove_absolute(temp.path_join(name))
	if DirAccess.dir_exists_absolute(temp.path_join("baked")):
		DirAccess.remove_absolute(temp.path_join("baked"))
	if DirAccess.remove_absolute(temp) != OK:
		errorMessage += "\n보관 폴더를 확인하세요. " + temp
	return ok


# 새 파일을 모두 검증한 뒤 map.json을 마지막으로 교체한다.
func _Install(folder: String, temp: String, names: Array[String]) -> bool:
	var installed: Array[String] = []
	var backups: Dictionary[String, String] = {}
	for name: String in names:
		var target: String = folder.path_join(name)
		var backup: String = temp.path_join(name + ".bak")
		if DirAccess.dir_exists_absolute(target):
			errorMessage = "맵 파일 경로에 폴더가 있습니다. " + target
			break
		if FileAccess.file_exists(target):
			if DirAccess.rename_absolute(target, backup) != OK:
				errorMessage = "원본 백업 실패 " + target
				break
			backups[name] = backup
		if DirAccess.rename_absolute(temp.path_join(name), target) != OK:
			errorMessage = "맵 파일 교체 실패 " + target
			if backups.has(name):
				_RestoreBackup(backup, target)
			break
		installed.append(name)

	if installed.size() == names.size():
		for backup: String in backups.values():
			if DirAccess.remove_absolute(backup) != OK:
				errorMessage += "\n저장 완료 후 남은 백업 " + backup
		return true

	installed.reverse()
	for name: String in installed:
		var target: String = folder.path_join(name)
		if DirAccess.remove_absolute(target) != OK:
			errorMessage += "\n새 파일 제거 실패 " + target
			if backups.has(name):
				errorMessage += "\n원본 백업 " + backups[name]
		elif backups.has(name):
			_RestoreBackup(backups[name], target)
	return false


func _RestoreBackup(backup: String, target: String) -> void:
	var result: Error = DirAccess.rename_absolute(backup, target)
	if result != OK:
		errorMessage += "\n원본 복원 실패 (%s) %s\n원본 백업 %s" % [error_string(result), target, backup]
