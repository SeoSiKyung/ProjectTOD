extends RefCounted

const Style = preload("res://editor/spriteBaker/SpriteStyleSettings.gd")
const Loader = preload("res://editor/spriteBaker/SpriteModelLoader.gd")
const AnimationFile = preload("res://scripts/data/SpriteAnimationFile.gd")
const VERSION: int = 1
const ATLAS_SIDES: Array[int] = [256, 512, 1024, 2048, AnimationFile.MAX_SIDE]
const CAMERA: Dictionary = {
	"rotation": [-360, 360], "pitch": [-90, 90], "yaw": [-360, 360],
	"height": [-100, 100], "size": [0.01, 100], "key": [0, 16], "fill": [0, 16], "ambient": [0, 16],
}
const STYLE_FIELDS: Array[String] = [
	"toon", "steps", "bias", "shadow", "highlight", "strength", "outline",
	"thickness", "opacity", "resolution", "msaa", "cutout", "threshold",
]

var digest: String
var conflict: bool
var errorMessage: String


static func Vector(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


static func ReadVector(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])


static func ColorValues(value: Color) -> Array:
	return [value.r, value.g, value.b, value.a]


static func ReadColor(value: Array) -> Color:
	return Color(value[0], value[1], value[2], value[3])


# 회전과 비균일 스케일을 오일러 각도로 재분해하지 않고 로컬 기저 그대로 보존한다.
static func Transform(value: Transform3D) -> Array:
	return [Vector(value.basis.x), Vector(value.basis.y), Vector(value.basis.z), Vector(value.origin)]


static func ReadTransform(value: Array) -> Transform3D:
	return Transform3D(ReadVector(value[0]), ReadVector(value[1]), ReadVector(value[2]), ReadVector(value[3]))


static func StyleValues(value: Style) -> Dictionary:
	var result: Dictionary = {"ink": ColorValues(value.ink)}
	for key: String in STYLE_FIELDS:
		result[key] = value.get(key)
	return result


static func ReadStyle(row: Dictionary) -> Style:
	var result: Style = Style.new(Style.Preset.CUSTOM)
	result.ink = ReadColor(row.ink)
	for key: String in STYLE_FIELDS:
		result.set(key, int(row[key]) if result.get(key) is int else row[key])
	return result


static func _Number(value: Variant, low: float, high: float, integer: bool = false) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= low and value <= high \
			and (not integer or value == floor(value))


static func _Tuple(value: Variant, count: int, low: float, high: float) -> bool:
	if not value is Array or value.size() != count:
		return false
	for number: Variant in value:
		if not _Number(number, low, high):
			return false
	return true


static func _Transform(value: Variant) -> bool:
	if not value is Array or value.size() != 4:
		return false
	for axis: Variant in value:
		if not _Tuple(axis, 3, -1000000, 1000000):
			return false
	return ReadTransform(value).basis.determinant() != 0


static func _Style(row: Variant) -> bool:
	if not row is Dictionary:
		return false
	for field: String in ["toon", "highlight", "outline", "cutout"]:
		if not row.get(field) is bool:
			return false
	return _Tuple(row.get("ink"), 4, 0, 1) and _Number(row.get("steps"), 2, 8, true) \
		and _Number(row.get("bias"), -1, 1) and _Number(row.get("shadow"), 0, 1) \
		and _Number(row.get("strength"), 0, 2) and _Number(row.get("thickness"), 1, 3, true) \
		and _Number(row.get("opacity"), 0, 1) and _Number(row.get("threshold"), 0, 1) \
		and _Number(row.get("msaa"), 0, 2, true) and _Number(row.get("resolution"), 0, 256, true) and int(row.resolution) in Style.RESOLUTIONS


static func _Asset(row: Variant, optional: bool = false) -> bool:
	if not row is Dictionary or not row.get("path") is String or not row.get("links") is Dictionary:
		return false
	for uri: String in row.links:
		if not row.links[uri] is String or row.links[uri].is_empty():
			return false
	return (optional and row.path.is_empty()) or row.path.get_extension().to_lower() in ["glb", "gltf"]


static func _Clip(row: Variant) -> bool:
	return row is Dictionary and row.get("source") is String and not row.source.is_empty() \
		and _Number(row.get("start"), 0, 1e12) and _Number(row.get("end"), 0, 1e12) \
		and _Number(row.get("frames"), 1, AnimationFile.MAX_CLIP_FRAMES, true) and row.get("loop") is bool


static func _Directions(value: Variant) -> bool:
	return _Number(value, 1, 32, true) and int(value) in AnimationFile.Data.DIRECTIONS


func Validate(doc: Dictionary) -> bool:
	errorMessage = "지원하지 않는 제작 프로젝트 형식입니다."
	if doc.get("formatVersion") != VERSION or doc.get("resourceType") != "todBaker":
		return false
	for key: String in ["libraries", "equipment", "anchors", "clips", "entries"]:
		if not doc.get(key) is Array:
			return false
	errorMessage = "저장한 편집 대상이 잘못되었습니다."
	var selection: Variant = doc.get("selection")
	if not selection is Dictionary or not selection.get("bone") is String \
			or not _Number(selection.get("entry"), -1, doc.entries.size() - 1, true) \
			or not _Number(selection.get("anchor"), -1, doc.anchors.size() - 1, true) \
			or not _Number(selection.get("tab"), 0, 6, true):
		return false
	errorMessage = "모델 또는 애니메이션 정보가 잘못되었습니다."
	if not _Asset(doc.get("character"), true) or not _Transform(doc.character.get("transform")) \
			or not doc.character.get("skeleton") is String or not doc.get("selected") is String \
			or not _Number(doc.get("seconds"), 0, 1e12) or not doc.get("playing") is bool:
		return false
	var ids: Dictionary = {}
	for row: Variant in doc.libraries:
		if not _Asset(row) or not row.get("id") is String or row.id.is_empty() \
				or row.id != row.id.validate_node_name() or row.id.contains(",") or ids.has(row.id):
			return false
		ids[row.id] = true
	ids.clear()
	errorMessage = "장비 또는 부착점 정보가 잘못되었습니다."
	for row: Variant in doc.equipment:
		if not _Asset(row) or not _Transform(row.get("transform")) or not row.get("bone") is String \
				or row.bone.is_empty() or ids.has(row.bone):
			return false
		ids[row.bone] = true
	errorMessage = "촬영 또는 스타일 설정을 확인하세요."
	if not doc.get("camera") is Dictionary or not doc.get("guides") is bool or not doc.get("showAnchors") is bool \
			or not _Number(doc.get("width"), 1, AnimationFile.MAX_SIDE, true) or not _Number(doc.get("height"), 1, AnimationFile.MAX_SIDE, true) \
			or not _Number(doc.get("preset"), 0, 3, true) or not _Number(doc.get("customBase"), 0, 2, true) \
			or not _Style(doc.get("custom")) or doc.get("pivot") != "modelPivotOrigin":
		return false
	for key: String in CAMERA:
		if not _Number(doc.camera.get(key), CAMERA[key][0], CAMERA[key][1]):
			return false
	ids.clear()
	errorMessage = "Anchor 설정 또는 중복 이름을 확인하세요."
	for row: Variant in doc.anchors:
		if not row is Dictionary or not AnimationFile.ValidName(row.get("name")) or ids.has(row.name.to_lower()) \
				or row.get("kind") not in ["BONE", "EQUIPMENT", "MODEL"] or not row.get("target") is String \
				or not _Tuple(row.get("offset"), 3, -10000, 10000) or not _Tuple(row.get("color"), 4, 0, 1) \
				or not row.get("visible") is bool or not row.get("included") is bool:
			return false
		ids[row.name.to_lower()] = true
	errorMessage = "베이킹 또는 Export 설정을 확인하세요."
	ids.clear()
	for row: Variant in doc.clips:
		if not _Clip(row) or ids.has(row.source):
			return false
		ids[row.source] = true
	for row: Variant in doc.entries:
		if not _Clip(row) or not row.get("name") is String or not _Directions(row.get("directions")) \
				or not _Number(row.get("durationMs"), 1, 2147483647, true):
			return false
	var out: Variant = doc.get("output")
	if not out is Dictionary or not out.get("visualId") is String or not out.get("folder") is String \
			or not _Directions(out.get("directions")) or not out.get("clockwise") is bool \
			or not _Number(out.get("startAngle"), -360, 360) or not _Number(out.get("firstFacing"), 0, 359.99) \
			or not _Number(out.get("padding"), 0, 64, true) or not _Number(out.get("maxSide"), 256, AnimationFile.MAX_SIDE, true) \
			or int(out.maxSide) not in ATLAS_SIDES \
			or not out.get("internal") is bool or out.get("filter") not in ["nearest", "linear"] \
			or not _Tuple(out.get("displaySize"), 2, 0.01, 65536):
		return false
	errorMessage = ""
	return true


static func _Path(folder: String, path: String, writing: bool) -> String:
	if path.is_empty():
		return ""
	if not writing:
		return (path if path.is_absolute_path() else folder.path_join(path)).simplify_path()
	var base: PackedStringArray = folder.simplify_path().split("/", false)
	var parts: PackedStringArray = path.simplify_path().split("/", false)
	# 드라이브가 다른 경우에만 절대 경로를 유지한다.
	if folder.get_slice("/", 0) != path.get_slice("/", 0):
		return path
	var common: int = 0
	while common < mini(base.size(), parts.size()) and base[common] == parts[common]:
		common += 1
	var relative: String = "../".repeat(base.size() - common) + "/".join(parts.slice(common))
	return "." if relative.is_empty() else relative


static func _Assets(doc: Dictionary) -> Array:
	return [doc.character] + doc.libraries + doc.equipment


static func _Paths(doc: Dictionary, folder: String, writing: bool) -> void:
	for asset: Dictionary in _Assets(doc):
		asset.path = _Path(folder, asset.path, writing)
		for uri: String in asset.links:
			asset.links[uri] = _Path(folder, asset.links[uri], writing)
	doc.output.folder = _Path(folder, doc.output.folder, writing)


# 각 행은 복원 대기 중인 문서의 참조다. 현재 열린 프로젝트는 수정하지 않는다.
static func Missing(doc: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for asset: Dictionary in _Assets(doc):
		if asset.path.is_empty():
			continue
		if not FileAccess.file_exists(asset.path):
			result.append({"asset": asset, "uri": "", "path": asset.path})
			continue
		for uri: String in Loader.Dependencies(asset.path):
			var local: String = asset.path.get_base_dir().path_join(uri.uri_decode()).simplify_path()
			var path: String = asset.links.get(uri, local)
			if not FileAccess.file_exists(path):
				result.append({"asset": asset, "uri": uri, "path": path})
	return result


func Read(path: String) -> Dictionary:
	errorMessage = "프로젝트를 읽을 수 없습니다. " + path
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 16 * 1024 * 1024:
		return {}
	var parser: JSON = JSON.new()
	var bytes: PackedByteArray = file.get_buffer(file.get_length())
	var hash: HashingContext = HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	digest = hash.finish().hex_encode()
	if parser.parse(bytes.get_string_from_utf8()) != OK or not parser.data is Dictionary:
		errorMessage = "프로젝트 JSON 오류 · %d행" % parser.get_error_line()
		return {}
	var doc: Dictionary = parser.data
	if not Validate(doc):
		return {}
	_Paths(doc, path.get_base_dir(), false)
	return doc


func Write(path: String, state: Dictionary, expected: String = "") -> bool:
	conflict = false
	if not Validate(state):
		return false
	errorMessage = "프로젝트를 저장할 수 없습니다. " + path
	if path.get_extension().to_lower() != "todbaker" or not path.is_absolute_path() or DirAccess.dir_exists_absolute(path):
		return false
	var doc: Dictionary = state.duplicate(true)
	_Paths(doc, path.get_base_dir(), true)
	var body: String = JSON.stringify(doc, "\t", false, true) + "\n"
	var temp: String = path + ".%d-%d.tmp" % [OS.get_process_id(), Time.get_ticks_usec()]
	var backup: String = temp + ".old"
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(body)
	file.flush()
	var success: bool = file.get_error() == OK
	file.close()
	if not success or FileAccess.get_file_as_string(temp) != body or Read(temp).is_empty():
		DirAccess.remove_absolute(temp)
		return false
	errorMessage = "프로젝트 교체 실패 · " + path
	var replacing: bool = FileAccess.file_exists(path)
	# 기존 파일 또는 명시적으로 확인한 충돌 버전만 교체한다.
	if replacing != (not expected.is_empty()) or (replacing and FileAccess.get_sha256(path) != expected):
		DirAccess.remove_absolute(temp)
		conflict = true
		errorMessage = "프로젝트가 외부에서 변경되었거나 삭제되었습니다. " + path
		return false
	if replacing and DirAccess.rename_absolute(path, backup) != OK:
		DirAccess.remove_absolute(temp)
		return false
	if DirAccess.rename_absolute(temp, path) != OK:
		if replacing and DirAccess.rename_absolute(backup, path) != OK:
			errorMessage = "기존 프로젝트 백업 위치 · " + backup
		DirAccess.remove_absolute(temp)
		return false
	if replacing and DirAccess.remove_absolute(backup) != OK:
		push_warning("기존 파일 백업이 남아 있습니다. " + backup)
	errorMessage = ""
	return true
