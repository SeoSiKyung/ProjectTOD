extends RefCounted

signal Progress(completed: int, total: int, clipName: String)

const Data = preload("res://scripts/data/types/SpriteAnimationData.gd")
const AnimationFile = preload("res://scripts/data/SpriteAnimationFile.gd")
const Builder = preload("res://editor/spriteBaker/SpriteAtlasBuilder.gd")
const Baker = preload("res://editor/spriteBaker/SpriteBakeController.gd")
const Preview = preload("res://editor/spriteBaker/SpritePreview.gd")
const AnimationControl = preload("res://editor/spriteBaker/SpriteAnimationController.gd")
const Style = preload("res://editor/spriteBaker/SpriteStyleController.gd")


class Entry:
	var source: StringName
	var outputName: String
	var clip: Baker.Clip = Baker.Clip.new()
	var directions: int = 8
	var durationMs: int


var entries: Array[Entry] = []
var visualId: String
var displaySize: Vector2 = Vector2(64, 64)
var textureFilter: String = "nearest"
var internal: bool = false
var padding: int = 1
var maxSide: int = AnimationFile.MAX_SIDE
var firstFacing: float = 0.0
var startAngle: float = 0.0
var clockwise: bool = true
var busy: bool = false
var errorMessage: String
var total: int
var estimatedBytes: int
var largestBytes: int
var edgeCount: int
var outsideCount: int
var lastFolder: String
var backupFolder: String
var lastData: Data

var _preview: Preview
var _animation: AnimationControl
var _style: Style
var _baker: Baker
var _file: AnimationFile = AnimationFile.new()
var _cancelled: bool
var _completed: int


func Initialize(preview: Preview, animation: AnimationControl, style: Style, baker: Baker) -> void:
	_preview = preview
	_animation = animation
	_style = style
	_baker = baker


func Cancel() -> void:
	_cancelled = true


func Plan() -> Data:
	errorMessage = ""
	total = 0
	largestBytes = 0
	estimatedBytes = 0
	if entries.is_empty():
		errorMessage = "내보낼 애니메이션을 등록하세요."
		return null
	var tracks: int = 0
	var keyBytes: int = 0
	for anchor: Preview.Anchor in _preview.anchors:
		if anchor.included:
			tracks += 1
			keyBytes += JSON.stringify(anchor.name).to_utf8_buffer().size() + 4
		var problem: String = _preview.AnchorProblem(anchor)
		if anchor.included and not problem.is_empty():
			errorMessage = "Anchor · %s · %s" % [anchor.name, problem]
			return null
	var data: Data = Data.new()
	data.visualId = visualId
	data.frameSize = _style.GetInternalSize() if internal else _style.outputSize
	data.pivot = _preview.GetFootPoint() / Vector2(_style.GetInternalSize())
	data.displaySize = displaySize
	data.textureFilter = textureFilter
	var names: Dictionary[String, bool] = {}
	for item: Entry in entries:
		var name: String = item.outputName
		if not AnimationFile.ValidName(name) or names.has(name.to_lower()):
			errorMessage = "출력 이름이 비어 있거나 중복됐습니다. %s" % name
			return null
		names[name.to_lower()] = true
		if not _preview.player.has_animation(item.source):
			errorMessage = "원본 클립을 다시 지정하세요. %s" % item.source
			return null
		var length: float = _preview.player.get_animation(item.source).length
		var sample: Baker.Clip = item.clip
		if sample.count < 1 or sample.count > AnimationFile.MAX_CLIP_FRAMES or sample.start < 0 or sample.end > length \
				or sample.start > sample.end or (sample.count > 1 and sample.start == sample.end) \
				or item.directions not in Baker.DIRECTIONS or item.durationMs < 1:
			errorMessage = "%s · 촬영 구간(0 ~ %.6f초), 프레임 수 또는 재생 시간을 확인하세요." % [name, length]
			return null
		var clip: Data.Clip = Data.Clip.new()
		clip.name = name
		clip.frameCount = sample.count
		clip.durationMs = item.durationMs
		clip.loop = sample.loop
		# 게임 방향은 아래가 0도이며 촬영하는 모델의 Y축 회전과 부호가 다르다.
		for d: int in item.directions:
			clip.angles.append(Baker.ModelAngle(d, item.directions, firstFacing, not clockwise))
		if not Builder.Plan(data, clip, padding, maxSide):
			errorMessage = "프레임과 패딩이 최대 크기를 넘거나 Atlas 페이지가 너무 많습니다."
			return null
		total += item.directions * sample.count
		# 좌표는 촬영 후 결정된다. 두 실수와 구분자에 64 B, 행·키는 별도로 잡는다.
		if tracks > 0:
			estimatedBytes += 16 + keyBytes + item.directions * tracks * (3 + sample.count * 64)
	var pixels: int = 0
	for atlas: Dictionary in data.atlases:
		pixels += atlas.width * atlas.height
		largestBytes = maxi(largestBytes, atlas.width * atlas.height * 4)
	if not AnimationFile.ValidId(visualId):
		errorMessage = "폴더 이름으로 쓸 수 있는 Visual ID를 입력하세요."
		return null
	errorMessage = AnimationFile.BudgetError(entries.size(), data.atlases.size(), pixels, total, tracks * total, tracks)
	if not errorMessage.is_empty():
		return null
	var structureBytes: int = AnimationFile.Bytes(data.Encode()).size()
	estimatedBytes += structureBytes
	if structureBytes + keyBytes * entries.size() + total * tracks * 6 > AnimationFile.MAX_JSON_BYTES:
		errorMessage = "최소 JSON 크기가 저장 한도를 초과합니다."
		return null
	return data


func Export(parent: String, overwrite: bool) -> bool:
	if busy or _baker.busy:
		return false
	var data: Data = Plan()
	if data == null:
		return false
	var root: DirAccess = DirAccess.open(parent)
	if not parent.is_absolute_path() or root == null or root.is_link(visualId) or root.file_exists(visualId):
		return _Fail("출력 폴더와 Visual ID를 확인하세요.")
	var target: String = parent.path_join(visualId)
	if root.dir_exists(visualId):
		if not overwrite:
			return _Fail("기존 패키지를 교체하려면 확인이 필요합니다.")
		var old: Data = _file.Read(target)
		if old == null or old.visualId != visualId:
			return _Fail("동일한 Visual ID의 패키지만 교체할 수 있습니다.")
	if not _preview.player.active or _preview.player.assigned_animation.is_empty():
		return _Fail("활성 미리보기에서 클립을 선택하세요.")
	var token: String = "%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var temp: String = parent.path_join(".tod-export-" + token)
	if DirAccess.make_dir_absolute(temp) != OK:
		return _Fail("출력 폴더에 임시 폴더를 만들 수 없습니다.")
	busy = true
	_cancelled = false
	_completed = 0
	edgeCount = 0
	outsideCount = 0
	backupFolder = ""
	var player: AnimationPlayer = _preview.player
	var previous: StringName = player.assigned_animation
	var playing: bool = player.is_playing()
	var seconds: float = player.current_animation_position
	var angle: float = _preview.GetModelRotation()
	_animation.Pause()
	_style.SetCaptureSize(internal)
	var viewport: SubViewport = _style.GetOutputViewport()
	var mode: SubViewport.UpdateMode = viewport.render_target_update_mode
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var success: bool = await _WritePackage(temp, data, viewport)
	if is_instance_valid(_preview) and _preview.is_inside_tree():
		viewport.render_target_update_mode = mode
		_style.SetCaptureSize(false)
		_preview.SetModelRotation(angle)
		_animation.Select(previous)
		_animation.Seek(seconds)
		if playing:
			_animation.Play()
	else:
		_cancelled = true
	if success and not _cancelled:
		success = _Publish(temp, target, token, overwrite)
	if _cancelled:
		success = _Fail("Export를 취소했습니다.")
	if success:
		lastData = data
		lastFolder = target
	else:
		_DiscardTemp(temp, data)
	busy = false
	return success


func _WritePackage(temp: String, data: Data, viewport: SubViewport) -> bool:
	if DirAccess.make_dir_absolute(temp.path_join("atlases")) != OK:
		return _Fail("Atlas 폴더를 만들 수 없습니다.")
	for i: int in entries.size():
		if _cancelled:
			return false
		var item: Entry = entries[i]
		_animation.Select(item.source)
		Progress.emit(_completed, total, item.outputName)
		if _cancelled:
			return false
		var clip: Data.Clip = data.animations[i]
		clip.anchors = _preview.CreateTracks(item.directions, clip.frameCount, true)
		for page: Data.Page in clip.pages:
			if not await _WritePage(temp, data, item, page, viewport, clip.anchors):
				return false
	if not _file.Write(temp, data):
		return _Fail(_file.errorMessage)
	var loaded: Data = _file.Read(temp)
	if loaded == null:
		return _Fail(_file.errorMessage)
	if loaded.Encode() != data.Encode():
		return _Fail("다시 읽은 메타데이터가 출력 계획과 다릅니다.")
	return true


func _WritePage(temp: String, data: Data, item: Entry, page: Data.Page,
		viewport: SubViewport, tracks: Dictionary) -> bool:
	var builder: Builder = Builder.new()
	builder.BeginPage(data, page)
	for d: int in range(page.cells.position.y, page.cells.end.y):
		_preview.SetModelRotation(Baker.ModelAngle(d, item.directions, startAngle, clockwise))
		for f: int in range(page.cells.position.x, page.cells.end.x):
			if _cancelled:
				return false
			var image: Image = await _baker.CaptureFrame(_preview, viewport, _animation, item.clip.Sample(f), tracks, d, f)
			if _cancelled or image == null or not builder.WriteFrame(d, f, image):
				return _Fail("%s · 방향 %d, 프레임 %d 촬영 실패" % [item.outputName, d, f])
			for rows: Array in tracks.values():
				var xy: Array = rows[d][f]
				if xy[0] < 0 or xy[0] > 1 or xy[1] < 0 or xy[1] > 1:
					outsideCount += 1
			if Baker.TouchesEdge(image):
				edgeCount += 1
			_completed += 1
			Progress.emit(_completed, total, item.outputName)
	if _cancelled:
		return false
	var path: String = data.atlases[page.atlas].path
	var result: Error = builder.image.save_png(temp.path_join(path))
	if result != OK:
		return _Fail("%s 저장 실패 · %s" % [path, error_string(result)])
	if not _VerifyPage(temp, data, page.atlas, builder):
		return _Fail("%s PNG 재검증 실패" % path)
	return true


# 대형 페이지는 원본을 임시 파일에 내려놓고 PNG 디코딩 후 블록별로 전 바이트를 비교한다.
func _VerifyPage(temp: String, data: Data, index: int, builder: Builder) -> bool:
	const BLOCK: int = 1024 * 1024
	var size: int = builder.image.get_data_size()
	if size <= 16 * BLOCK:
		var image: Image = _file.ReadAtlas(temp, data, index)
		return image != null and builder.image.get_data() == image.get_data()
	var path: String = temp.path_join("verify.rgba")
	var raw: FileAccess = FileAccess.open(path, FileAccess.WRITE_READ)
	if raw == null or not raw.store_buffer(builder.image.get_data()):
		return false
	raw.flush()
	if raw.get_error() != OK or raw.get_length() != size:
		return false
	builder.image = null
	raw.seek(0)
	var decoded: Image = _file.ReadAtlas(temp, data, index)
	if decoded == null:
		return false
	var bytes: PackedByteArray = decoded.get_data()
	for offset: int in range(0, size, BLOCK):
		var end: int = mini(size, offset + BLOCK)
		if raw.get_buffer(end - offset) != bytes.slice(offset, end):
			return false
	raw.close()
	return DirAccess.remove_absolute(path) == OK


func _Publish(temp: String, target: String, token: String, overwrite: bool) -> bool:
	# 임시 폴더와 같은 볼륨에서 교체한다. 사용자 파일이 섞인 기존 폴더도 그대로 보관한다.
	var root: DirAccess = DirAccess.open(target.get_base_dir())
	if root == null or root.is_link(visualId):
		return _Fail("출력 경로가 변경되었습니다.")
	if DirAccess.dir_exists_absolute(target):
		if not overwrite:
			return _Fail("출력 중 같은 이름의 폴더가 생성되었습니다.")
		var old: Data = _file.Read(target)
		if old == null or old.visualId != visualId:
			return _Fail("기존 패키지가 변경되었습니다.")
		var backup: String = target + ".backup-" + token
		if DirAccess.rename_absolute(target, backup) != OK:
			return _Fail("기존 패키지를 보존할 수 없습니다.")
		backupFolder = backup
	if DirAccess.rename_absolute(temp, target) == OK:
		return true
	if not backupFolder.is_empty() and DirAccess.rename_absolute(backupFolder, target) != OK:
		return _Fail("교체 실패 · 기존 파일 보관 위치 " + backupFolder)
	return _Fail("패키지를 교체하지 못했습니다.")


func _DiscardTemp(temp: String, data: Data) -> void:
	var root: DirAccess = DirAccess.open(temp)
	if root == null or root.is_link("atlases"):
		return
	for atlas: Dictionary in data.atlases:
		if root.file_exists(atlas.path):
			root.remove(atlas.path)
	if root.file_exists("verify.rgba"):
		root.remove("verify.rgba")
	if root.file_exists(AnimationFile.FILE_NAME):
		root.remove(AnimationFile.FILE_NAME)
	if root.dir_exists("atlases"):
		root.remove("atlases")
	root = null
	if DirAccess.remove_absolute(temp) != OK:
		errorMessage += " 임시 폴더 확인 필요 · " + temp


func _Fail(message: String) -> bool:
	errorMessage = message
	return false
