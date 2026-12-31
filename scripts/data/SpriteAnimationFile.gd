extends RefCounted

const Data = preload("res://scripts/data/types/SpriteAnimationData.gd")
const FILE_NAME: String = "sprite.json"
const MAX_SIDE: int = 4096
# v1 파일 규격과 별개로 한 외형을 동시에 로드할 때의 공통 예산이다.
const MAX_PAGES: int = 1024
const MAX_ANIMATIONS: int = 256
const MAX_CLIP_FRAMES: int = 4096
const MAX_FRAMES: int = 131072
const MAX_TRACKS: int = 256
const MAX_POINTS: int = 262144
const MAX_JSON_BYTES: int = 16 * 1024 * 1024
const MAX_PNG_BYTES: int = 96 * 1024 * 1024
const MAX_TEXTURE_BYTES: int = 256 * 1024 * 1024
const MAX_PIXELS: int = MAX_TEXTURE_BYTES >> 2

var errorMessage: String = ""


static func ValidId(value: Variant) -> bool:
	return value is String and not value.is_empty() and value.length() <= 100 \
			and value.is_valid_filename() and value == value.strip_edges() and not value.ends_with(".") \
			and not value.begins_with(".") and not value.contains(":")


static func ValidName(value: Variant) -> bool:
	return value is String and not value.is_empty() and value.length() <= 128 \
			and value.strip_edges() == value and not value.contains("\n") and not value.contains("\r")


static func BudgetError(animations: int, pages: int, pixels: int, frames: int, points: int,
		tracks: int = 0) -> String:
	if tracks > MAX_TRACKS:
		return "클립당 Anchor %d개 한도를 초과합니다." % MAX_TRACKS
	if animations > MAX_ANIMATIONS or pages > MAX_PAGES:
		return "애니메이션 %d개 또는 페이지 %d개 한도를 초과합니다." % [MAX_ANIMATIONS, MAX_PAGES]
	if frames > MAX_FRAMES or points > MAX_POINTS:
		return "전체 프레임 %d장 또는 Anchor 좌표 %d개 한도를 초과합니다." % [MAX_FRAMES, MAX_POINTS]
	if pixels > MAX_PIXELS:
		return "Atlas %d픽셀 · RGBA8 %.1f MiB가 한도 %d MiB를 초과합니다." % [
				pixels, pixels * 4.0 / 1048576.0, MAX_TEXTURE_BYTES >> 20]
	return ""


static func Bytes(doc: Dictionary) -> PackedByteArray:
	return (JSON.stringify(doc, "", false, true) + "\n").to_utf8_buffer()


func Write(folder: String, data: Data) -> bool:
	var doc: Dictionary = data.Encode()
	if _Decode(doc) == null:
		return false
	var bytes: PackedByteArray = Bytes(doc)
	if bytes.size() > MAX_JSON_BYTES:
		errorMessage = "sprite.json 크기 한도 초과 · %d / %d B" % [bytes.size(), MAX_JSON_BYTES]
		return false
	var file: FileAccess = FileAccess.open(folder.path_join(FILE_NAME), FileAccess.WRITE)
	if file == null:
		errorMessage = "sprite.json 생성 실패 · " + error_string(FileAccess.get_open_error())
		return false
	var written: bool = file.store_buffer(bytes)
	file.flush()
	if not written or file.get_error() != OK:
		errorMessage = "sprite.json 기록에 실패했습니다."
		return false
	return true


func Read(folder: String) -> Data:
	errorMessage = "sprite.json을 읽을 수 없습니다."
	var root: DirAccess = DirAccess.open(folder)
	if root == null or root.is_link(FILE_NAME) or root.is_link("atlases"):
		return null
	var file: FileAccess = FileAccess.open(folder.path_join(FILE_NAME), FileAccess.READ)
	if file == null:
		return null
	var length: int = file.get_length()
	if length > MAX_JSON_BYTES:
		errorMessage = "sprite.json 크기 한도 초과 · %d B" % MAX_JSON_BYTES
		return null
	var json: JSON = JSON.new()
	if json.parse(file.get_buffer(length).get_string_from_utf8()) != OK or not json.data is Dictionary:
		errorMessage = "잘못된 JSON · %d행" % json.get_error_line()
		return null
	var data: Data = _Decode(json.data)
	if data != null:
		# JSON 숫자를 촬영 및 런타임과 같은 Vector2 정밀도로 복원한다.
		for clip: Data.Clip in data.animations:
			for rows: Array in clip.anchors.values():
				for row: Array in rows:
					for point: Array in row:
						var xy: Vector2 = Vector2(point[0], point[1])
						point[0] = xy.x
						point[1] = xy.y
	return data


# 페이지 단위로만 디코딩해 메타데이터 조회 시 전체 텍스처가 메모리에 남지 않게 한다.
func CheckHeaders(folder: String, data: Data) -> bool:
	for index: int in data.atlases.size():
		if _OpenAtlas(folder, data, index) == null:
			return false
	errorMessage = ""
	return true


func _OpenAtlas(folder: String, data: Data, index: int) -> FileAccess:
	errorMessage = "Atlas 번호가 잘못되었습니다."
	if index < 0 or index >= data.atlases.size():
		return null
	var atlas: Dictionary = data.atlases[index]
	var root: DirAccess = DirAccess.open(folder)
	if root == null or root.is_link("atlases") or not _ValidAtlas(atlas):
		errorMessage = "Atlas 경로를 확인하세요."
		return null
	var dir: DirAccess = DirAccess.open(folder.path_join("atlases"))
	errorMessage = "PNG 경로 또는 크기가 잘못되었습니다. %s" % atlas.path
	if dir == null or dir.is_link(atlas.path.get_file()):
		return null
	var file: FileAccess = FileAccess.open(folder.path_join(atlas.path), FileAccess.READ)
	if file == null or file.get_length() < 33 or file.get_length() > MAX_PNG_BYTES:
		return null
	file.big_endian = true
	if file.get_32() != 0x89504e47 or file.get_32() != 0x0d0a1a0a or file.get_32() != 13 \
			or file.get_32() != 0x49484452 or file.get_32() != atlas.width or file.get_32() != atlas.height:
		return null
	file.seek(0)
	return file


func ReadAtlas(folder: String, data: Data, index: int) -> Image:
	var file: FileAccess = _OpenAtlas(folder, data, index)
	if file == null:
		return null
	var atlas: Dictionary = data.atlases[index]
	var image: Image = Image.new()
	if image.load_png_from_buffer(file.get_buffer(file.get_length())) != OK \
			or image.get_size() != Vector2i(int(atlas.width), int(atlas.height)):
		return null
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	errorMessage = ""
	return image


static func _Number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value)


static func _Integer(value: Variant, low: int, high: int) -> bool:
	return _Number(value) and value >= low and value <= high and value == int(value)


static func _Size(value: Variant) -> bool:
	return value is Dictionary and _Integer(value.get("width"), 1, MAX_SIDE) \
			and _Integer(value.get("height"), 1, MAX_SIDE)


static func _ValidAtlas(value: Variant) -> bool:
	if not _Size(value) or not value.get("path") is String:
		return false
	var path: String = value.path
	return path == "atlases/" + path.get_file() and path.ends_with(".png") and ValidId(path.get_file())


func _Decode(doc: Dictionary) -> Data:
	errorMessage = "리소스 버전, 식별자 또는 좌표 규격이 잘못되었습니다."
	if not _Integer(doc.get("formatVersion"), Data.FORMAT_VERSION, Data.FORMAT_VERSION) \
			or doc.get("resourceType") != "spriteAnimation" or not ValidId(doc.get("visualId")) \
			or doc.get("angleConvention") != "downClockwiseDegrees" \
			or doc.get("textureFilter") not in ["nearest", "linear"] or not _Size(doc.get("frameSize")):
		return null
	var pivot: Variant = doc.get("pivot")
	var display: Variant = doc.get("displaySize")
	if not pivot is Dictionary or pivot.get("space") != "normalizedTopLeft" \
			or not _Number(pivot.get("x")) or not _Number(pivot.get("y")) \
			or not display is Dictionary or not _Number(display.get("width")) or not _Number(display.get("height")) \
			or display.width <= 0 or display.height <= 0:
		return null
	var data: Data = Data.new()
	data.visualId = doc.visualId
	data.frameSize = Vector2i(int(doc.frameSize.width), int(doc.frameSize.height))
	data.pivot = Vector2(pivot.x, pivot.y)
	data.displaySize = Vector2(display.width, display.height)
	data.textureFilter = doc.textureFilter
	if not data.pivot.is_finite() or not data.displaySize.is_finite() or data.displaySize.x <= 0 or data.displaySize.y <= 0:
		return null
	errorMessage = "Atlas 또는 애니메이션 목록이 잘못되었습니다."
	if not doc.get("atlases") is Array or doc.atlases.is_empty() or doc.atlases.size() > MAX_PAGES \
			or not doc.get("animations") is Array or doc.animations.is_empty() or doc.animations.size() > MAX_ANIMATIONS:
		return null
	var pixels: int = 0
	var frames: int = 0
	var points: int = 0
	var pages: int = 0
	var referenced: Dictionary[int, bool] = {}
	var paths: Dictionary[String, bool] = {}
	for atlas: Variant in doc.atlases:
		if not _ValidAtlas(atlas) or paths.has(atlas.path.to_lower()):
			return null
		pixels += int(atlas.width) * int(atlas.height)
		paths[atlas.path.to_lower()] = true
		data.atlases.append({"path": atlas.path, "width": int(atlas.width), "height": int(atlas.height)})
	var names: Dictionary[String, bool] = {}
	for row: Variant in doc.animations:
		if not row is Dictionary or not ValidName(row.get("name")) or names.has(row.name.to_lower()):
			errorMessage = "애니메이션 이름이 잘못되었거나 중복됐습니다."
			return null
		names[row.name.to_lower()] = true
		errorMessage = "%s · 방향, 재생 설정 또는 Atlas 영역 오류" % row.name
		if not _Integer(row.get("frameCount"), 1, MAX_CLIP_FRAMES) or not _Integer(row.get("directionCount"), 1, 32) \
				or not row.get("anchors", {}) is Dictionary or not row.get("pages") is Array:
			return null
		var count: int = int(row.frameCount) * int(row.directionCount)
		frames += count
		var tracks: int = row.get("anchors", {}).size()
		points += count * tracks
		pages += row.pages.size()
		var problem: String = BudgetError(doc.animations.size(), pages, pixels, frames, points, tracks)
		if not problem.is_empty():
			errorMessage = problem
			return null
		var clip: Data.Clip = _DecodeClip(row, data)
		if clip == null:
			return null
		data.animations.append(clip)
		for page: Data.Page in clip.pages:
			referenced[page.atlas] = true
	if referenced.size() != data.atlases.size():
		errorMessage = "사용하지 않는 Atlas가 포함되어 있습니다."
		return null
	errorMessage = ""
	return data


static func _ValidTracks(tracks: Dictionary, directions: int, count: int) -> bool:
	var names: Dictionary = {}
	for key: Variant in tracks:
		if not ValidName(key) or names.has(key.to_lower()):
			return false
		names[key.to_lower()] = true
		var rows: Variant = tracks[key]
		if not rows is Array or rows.size() != directions:
			return false
		for row: Variant in rows:
			if not row is Array or row.size() != count:
				return false
			for point: Variant in row:
				if not point is Array or point.size() != 2 or not _Number(point[0]) or not _Number(point[1]):
					return false
				var xy: Vector2 = Vector2(point[0], point[1])
				if not xy.is_finite():
					return false
	return true


func _DecodeClip(row: Dictionary, data: Data) -> Data.Clip:
	if int(row.directionCount) not in Data.DIRECTIONS or not _Integer(row.get("durationMs"), 1, 2147483647) \
			or not row.get("loop") is bool or not row.get("angles") is Array or row.angles.size() != row.directionCount \
			or row.pages.is_empty():
		return null
	var clip: Data.Clip = Data.Clip.new()
	clip.name = row.name
	clip.frameCount = int(row.frameCount)
	clip.durationMs = int(row.durationMs)
	clip.loop = row.loop
	clip.anchors = row.get("anchors", {})
	if not _ValidTracks(clip.anchors, int(row.directionCount), clip.frameCount):
		return null
	for angle: Variant in row.angles:
		if not _Number(angle) or angle < 0 or angle >= 360 or clip.angles.has(angle):
			return null
		clip.angles.append(angle)
	var used: PackedByteArray = PackedByteArray()
	used.resize(clip.frameCount * clip.angles.size())
	for item: Variant in row.pages:
		if not item is Dictionary or not _Integer(item.get("atlas"), 0, data.atlases.size() - 1) \
				or not _Integer(item.get("padding"), 0, MAX_SIDE) or not item.get("origin") is Dictionary:
			return null
		for key: String in ["firstDirection", "firstFrame", "directionCount", "frameCount"]:
			if not _Integer(item.get(key), 0, MAX_SIDE):
				return null
		if not _Integer(item.origin.get("x"), 0, MAX_SIDE) or not _Integer(item.origin.get("y"), 0, MAX_SIDE):
			return null
		var page: Data.Page = Data.Page.new()
		page.atlas = int(item.atlas)
		page.padding = int(item.padding)
		page.origin = Vector2i(int(item.origin.x), int(item.origin.y))
		page.cells = Rect2i(int(item.firstFrame), int(item.firstDirection), int(item.frameCount), int(item.directionCount))
		var atlas: Dictionary = data.atlases[page.atlas]
		var end: Vector2i = page.origin + page.cells.size * (data.frameSize + Vector2i.ONE * page.padding * 2)
		if not page.cells.has_area() or page.cells.end.x > clip.frameCount or page.cells.end.y > clip.angles.size() \
				or end.x > atlas.width or end.y > atlas.height:
			return null
		for direction: int in range(page.cells.position.y, page.cells.end.y):
			for frame: int in range(page.cells.position.x, page.cells.end.x):
				var index: int = direction * clip.frameCount + frame
				if used[index] != 0:
					return null
				used[index] = 1
		clip.pages.append(page)
	if used.has(0):
		return null
	return clip
