extends RefCounted

const FORMAT_VERSION: int = 1
const DIRECTIONS: Array[int] = [1, 4, 8, 16, 32]


class Page:
	var atlas: int
	# x는 시간 순서, y는 방향 순서다. 분할해도 전체 클립의 인덱스를 사용한다.
	var cells: Rect2i
	var origin: Vector2i
	var padding: int

	func GetFrameRect(frameSize: Vector2i, direction: int, frame: int) -> Rect2i:
		var cell: Vector2i = Vector2i(frame, direction)
		if not cells.has_point(cell):
			return Rect2i()
		var inset: Vector2i = Vector2i.ONE * padding
		var offset: Vector2i = (cell - cells.position) * (frameSize + inset * 2)
		return Rect2i(origin + offset + inset, frameSize)


class Clip:
	var name: String
	var angles: PackedFloat64Array
	var frameCount: int
	var durationMs: int
	var loop: bool
	var pages: Array[Page] = []
	# 사용자 정의 기준점 이름별로 방향·프레임 순서의 정규화 좌표를 담는다.
	var anchors: Dictionary = {}

	func FindPage(direction: int, frame: int) -> Page:
		for page: Page in pages:
			if page.cells.has_point(Vector2i(frame, direction)):
				return page
		return null


var visualId: String
var frameSize: Vector2i
# 좌측 상단 (0, 0)에서 우측 하단 (1, 1)까지의 공통 발 기준점이다.
var pivot: Vector2
var displaySize: Vector2
var textureFilter: String
var atlases: Array[Dictionary] = []
var animations: Array[Clip] = []


func GetClip(name: String) -> Clip:
	for clip: Clip in animations:
		if clip.name == name:
			return clip
	return null


func HasAnchor(clipName: String, name: String) -> bool:
	var clip: Clip = GetClip(clipName)
	return clip != null and clip.anchors.has(name)


func GetAnchorNames(clipName: String) -> PackedStringArray:
	var clip: Clip = GetClip(clipName)
	return PackedStringArray(clip.anchors.keys()) if clip != null else PackedStringArray()


# 좌상단 Vector2.ZERO도 유효하므로 누락과 인덱스 오류는 null로 구분한다.
func GetAnchorNormalized(clipName: String, name: String, direction: int, frame: int) -> Variant:
	var clip: Clip = GetClip(clipName)
	if clip == null or not clip.anchors.has(name) or direction < 0 or direction >= clip.angles.size() \
			or frame < 0 or frame >= clip.frameCount:
		return null
	var point: Array = clip.anchors[name][direction][frame]
	return Vector2(point[0], point[1])


func GetAnchorLocalPosition(clipName: String, name: String, direction: int, frame: int) -> Variant:
	var point: Variant = GetAnchorNormalized(clipName, name, direction, frame)
	return null if point == null else (point - pivot) * displaySize


func Encode() -> Dictionary:
	var clips: Array[Dictionary] = []
	for clip: Clip in animations:
		var pages: Array[Dictionary] = []
		for page: Page in clip.pages:
			pages.append({
				"atlas": page.atlas, "padding": page.padding,
				"origin": {"x": page.origin.x, "y": page.origin.y},
				"firstFrame": page.cells.position.x, "frameCount": page.cells.size.x,
				"firstDirection": page.cells.position.y, "directionCount": page.cells.size.y,
			})
		var row: Dictionary = {
			"name": clip.name, "directionCount": clip.angles.size(), "angles": Array(clip.angles),
			"frameCount": clip.frameCount, "durationMs": clip.durationMs,
			"loop": clip.loop, "pages": pages,
		}
		if not clip.anchors.is_empty():
			row["anchors"] = clip.anchors
		clips.append(row)
	return {
		"formatVersion": FORMAT_VERSION, "resourceType": "spriteAnimation", "visualId": visualId,
		"frameSize": {"width": frameSize.x, "height": frameSize.y},
		"pivot": {"x": pivot.x, "y": pivot.y, "space": "normalizedTopLeft"},
		"displaySize": {"width": displaySize.x, "height": displaySize.y},
		"textureFilter": textureFilter, "angleConvention": "downClockwiseDegrees",
		"atlases": atlases, "animations": clips,
	}
