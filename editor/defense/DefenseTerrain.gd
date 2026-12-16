extends RefCounted

const BACKGROUND: String = "background.png"
const MASK: String = "navigation_mask.png"
const MAX_SIDE: int = 4096
const CELL_SIZE: int = 4
const HALF_SIZES: Array[int] = [16, 32]
const BAKE_VERSION: int = 1
const RESOURCE: String = "baked/navigation.res"
const META: String = "baked/navigation_meta.json"
const RECEIPTS: String = "user://tod_navigation_receipts"

var background: Image
var mask: Image
var texture: ImageTexture
var navigation: NavigationData
var backgroundHash: String
var maskHash: String
var bakePending: bool = false
var bakeError: String = ""
var errorLocation: NavigationBaker.BakeLocation


func Import(backgroundPath: String, maskPath: String) -> String:
	var picture := Image.new()
	var terrain := Image.new()
	var error: String = _ReadImage(backgroundPath, picture, false)
	if not error.is_empty():
		return error
	error = _ReadImage(maskPath, terrain, true)
	if not error.is_empty():
		return error
	if picture.get_size() != terrain.get_size():
		return "배경과 마스크의 가로·세로 크기가 일치해야 합니다."
	_SetBackground(picture)
	_SetMask(terrain)
	return ""


func Replace(path: String, isMask: bool) -> String:
	var image := Image.new()
	var error: String = _ReadImage(path, image, isMask)
	if not error.is_empty():
		return error
	if image.get_size() != background.get_size():
		return "현재 맵과 같은 크기의 이미지를 선택하세요. 크기를 바꾸려면 외부 맵을 새로 만드세요."
	if isMask:
		_SetMask(image)
	else:
		_SetBackground(image)
	return ""


func _SetBackground(image: Image) -> void:
	background = image
	backgroundHash = _Hash(image)
	texture = ImageTexture.create_from_image(image)


func _SetMask(image: Image) -> void:
	var newHash: String = _Hash(image)
	if maskHash != newHash:
		navigation = null
		bakePending = false
		bakeError = ""
		errorLocation = null
	mask = image
	maskHash = newHash


func Bake() -> bool:
	var baker := NavigationBaker.new()
	baker.cellSize = CELL_SIZE
	baker.bakeHalfSizes = PackedInt32Array(HALF_SIZES)
	var result: NavigationData = baker.BuildNavigation(mask, true)
	bakeError = baker.bakeError
	errorLocation = baker.errorLocation if result == null else null
	baker.free()
	if result == null:
		navigation = null
		bakePending = false
		return false
	bakeError = _Validate(result)
	if not bakeError.is_empty():
		return false
	navigation = result
	bakePending = true
	return true


func _Validate(data: NavigationData) -> String:
	if data == null or data.cellSize != CELL_SIZE or data.GetWorldSize() != Vector2(mask.get_size()) \
			or data.worldOrigin != Vector2.ZERO or data.regions.size() < 2 or data.portals.is_empty():
		return "맵 크기 또는 Region·Portal 데이터가 올바르지 않습니다."
	if data.footprints.size() != HALF_SIZES.size():
		return "유닛 크기별 데이터가 부족합니다."
	for portal: NavigationPortalData in data.portals:
		if portal.regionA == portal.regionB or portal.regionA < 0 or portal.regionB < 0 \
				or portal.regionA >= data.regions.size() or portal.regionB >= data.regions.size() \
				or not data.regions[portal.regionA].portalIds.has(portal.id) \
				or not data.regions[portal.regionB].portalIds.has(portal.id):
			return "Portal %d의 Region 연결이 올바르지 않습니다." % portal.id
		var usable: bool = false
		for i: int in HALF_SIZES.size():
			var footprint: NavigationFootprintData = data.footprints[i]
			if footprint.halfSize != HALF_SIZES[i] or footprint.portals.size() != data.portals.size():
				return "통행 데이터가 부족합니다."
			if not footprint.portals[portal.id].anchors.is_empty():
				usable = true
		if not usable:
			return "Portal %d를 통과할 수 있는 유닛 크기가 없습니다." % portal.id
	var service := NavigationService.new()
	service.navigationData = data
	service.Reload()
	return "" if service.IsReady() else "Navigation 초기화에 실패했습니다."


func Report() -> String:
	if navigation == null:
		return bakeError if not bakeError.is_empty() else "베이킹이 필요합니다."
	var lines: PackedStringArray = ["Region %d개 · Portal %d개" % [navigation.regions.size(), navigation.portals.size()]]
	for portal: NavigationPortalData in navigation.portals:
		var row: String = "Portal %d    Region %d ↔ %d" % [portal.id, portal.regionA, portal.regionB]
		for footprint: NavigationFootprintData in navigation.footprints:
			var count: int = footprint.portals[portal.id].anchors.size()
			row += "    |    %dpx  %s" % [footprint.halfSize, "Anchor %d" % count if count else "통과 불가"]
		lines.append(row)
	return "\n".join(lines)


func _Signature() -> String:
	return ("%s|%s|%d|%s|%d" % [maskHash, mask.get_size(), CELL_SIZE, HALF_SIZES, BAKE_VERSION]).sha256_text()


func SaveBake(folder: String) -> bool:
	var path: String = folder.path_join(RESOURCE)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	if ResourceSaver.save(navigation, path, ResourceSaver.FLAG_COMPRESS) != OK:
		return false
	var digest: String = FileAccess.get_sha256(path)
	if digest.is_empty() or DirAccess.make_dir_recursive_absolute(RECEIPTS) != OK:
		return false
	var meta := FileAccess.open(folder.path_join(META), FileAccess.WRITE)
	if meta == null:
		return false
	var written: bool = meta.store_string(JSON.stringify({
		"bakeVersion": BAKE_VERSION, "maskSha256": maskHash, "resourceSha256": digest,
		"width": mask.get_width(), "height": mask.get_height(),
		"cellSize": CELL_SIZE, "halfSizes": HALF_SIZES
	}, "\t"))
	meta.close()
	# 프로젝트의 메타데이터만 믿고 외부 Resource를 역직렬화하지 않는다.
	var receipt := FileAccess.open(RECEIPTS.path_join(digest), FileAccess.WRITE)
	if not written or receipt == null:
		return false
	var ok: bool = receipt.store_string(_Signature())
	receipt.close()
	return ok


func RestoreBake(folder: String) -> void:
	var path: String = folder.path_join(RESOURCE)
	var meta := FileAccess.open(folder.path_join(META), FileAccess.READ)
	if meta == null or meta.get_length() > 4096 or not FileAccess.file_exists(path):
		return
	var info: Variant = JSON.parse_string(meta.get_as_text())
	if not info is Dictionary or info.get("maskSha256") != maskHash \
			or info.get("bakeVersion") != BAKE_VERSION or info.get("cellSize") != CELL_SIZE \
			or info.get("width") != mask.get_width() or info.get("height") != mask.get_height() \
			or not info.get("halfSizes") is Array or info.halfSizes.size() != HALF_SIZES.size():
		return
	# JSON 숫자는 float로 복원되므로 정수 배열 전체의 타입 일치 비교를 피한다.
	for i: int in HALF_SIZES.size():
		if info.halfSizes[i] != HALF_SIZES[i]:
			return
	var digest: String = FileAccess.get_sha256(path)
	if digest.is_empty() or digest != info.get("resourceSha256"):
		return
	var receipt := FileAccess.open(RECEIPTS.path_join(digest), FileAccess.READ)
	if receipt == null or receipt.get_as_text() != _Signature():
		return
	var restored := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as NavigationData
	if _Validate(restored).is_empty():
		navigation = restored
		bakePending = false


func _Hash(image: Image) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(image.get_data())
	return hash.finish().hex_encode()


func _ReadImage(path: String, image: Image, isMask: bool) -> String:
	var extension: String = path.get_extension().to_lower()
	var png: bool = extension == "png"
	if not png and (isMask or extension not in ["jpg", "jpeg"]):
		return "배경은 PNG 또는 JPG, 마스크는 PNG만 지원합니다."
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 96 * 1024 * 1024:
		return "이미지를 열 수 없거나 파일이 너무 큽니다. " + path.get_file()
	var bytes: PackedByteArray = file.get_buffer(file.get_length())
	file.close()
	var size: Vector2i = _ImageSize(bytes, png)
	var step: int = DefenseDeploymentFlowController.DEPLOYMENT_CELL_SIZE
	if size.x <= 0 or size.y <= 0 or size.x > MAX_SIDE or size.y > MAX_SIDE \
			or size.x % step != 0 or size.y % step != 0:
		return "이미지 크기를 확인하세요. 가로·세로는 각각 %d의 배수이며 최대 %dpx입니다." % [step, MAX_SIDE]
	var result: Error = image.load_png_from_buffer(bytes) if png else image.load_jpg_from_buffer(bytes)
	if result != OK or image.get_size() != size:
		return "이미지를 읽지 못했습니다. " + path.get_file()
	image.convert(Image.FORMAT_RGBA8)
	return ""


# 디코딩으로 큰 버퍼를 할당하기 전에 PNG IHDR 또는 JPEG SOF의 크기를 검사한다.
func _ImageSize(bytes: PackedByteArray, png: bool) -> Vector2i:
	var stream := StreamPeerBuffer.new()
	stream.data_array = bytes
	stream.big_endian = true
	if png:
		if bytes.size() < 24 or bytes.slice(0, 8).hex_encode() != "89504e470d0a1a0a":
			return Vector2i.ZERO
		stream.seek(16)
		return Vector2i(stream.get_32(), stream.get_32())
	if bytes.size() < 4 or stream.get_u16() != 0xffd8:
		return Vector2i.ZERO
	while stream.get_available_bytes() >= 9:
		if stream.get_u8() != 0xff:
			break
		var marker: int = stream.get_u8()
		while marker == 0xff and stream.get_available_bytes() > 0:
			marker = stream.get_u8()
		if stream.get_available_bytes() < 7 or marker in [0xda, 0xd9]:
			break
		var length: int = stream.get_u16()
		if length < 2 or length - 2 > stream.get_available_bytes():
			break
		if marker in [0xc0, 0xc1, 0xc2]:
			stream.get_u8()
			var height: int = stream.get_u16()
			return Vector2i(stream.get_u16(), height)
		stream.seek(stream.get_position() + length - 2)
	return Vector2i.ZERO
