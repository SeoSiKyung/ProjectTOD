extends RefCounted

const Data = preload("res://scripts/data/types/SpriteAnimationData.gd")
const AnimationFile = preload("res://scripts/data/SpriteAnimationFile.gd")

var image: Image
var _page: Data.Page
var _frameSize: Vector2i


static func Plan(data: Data, clip: Data.Clip, padding: int, maxSide: int) -> bool:
	var cell: Vector2i = data.frameSize + Vector2i.ONE * (2 * padding)
	if padding < 0 or maxSide > AnimationFile.MAX_SIDE or cell.x > maxSide or cell.y > maxSide:
		return false
	var columns: int = floori(float(maxSide) / cell.x)
	var rows: int = floori(float(maxSide) / cell.y)
	for direction: int in range(0, clip.angles.size(), rows):
		for frame: int in range(0, clip.frameCount, columns):
			if data.atlases.size() >= AnimationFile.MAX_PAGES:
				return false
			var page: Data.Page = Data.Page.new()
			page.atlas = data.atlases.size()
			page.padding = padding
			page.cells = Rect2i(frame, direction, mini(columns, clip.frameCount - frame),
					mini(rows, clip.angles.size() - direction))
			var size: Vector2i = page.cells.size * cell
			data.atlases.append({
				"path": "atlases/a%03d_%03d.png" % [data.animations.size(), clip.pages.size()],
				"width": size.x, "height": size.y,
			})
			clip.pages.append(page)
	data.animations.append(clip)
	return true


func BeginPage(data: Data, page: Data.Page) -> void:
	_page = page
	_frameSize = data.frameSize
	var atlas: Dictionary = data.atlases[page.atlas]
	image = Image.create_empty(atlas.width, atlas.height, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)


func WriteFrame(direction: int, frame: int, source: Image) -> bool:
	var rect: Rect2i = _page.GetFrameRect(_frameSize, direction, frame)
	if not rect.has_area() or source.get_size() != rect.size:
		return false
	if source.get_format() != Image.FORMAT_RGBA8:
		source.convert(Image.FORMAT_RGBA8)
	image.blit_rect(source, Rect2i(Vector2i.ZERO, rect.size), rect.position)
	return true
