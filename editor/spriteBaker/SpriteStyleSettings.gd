extends RefCounted

enum Preset { DEFAULT, CARTOON, PIXEL_ART, CUSTOM }

const NAMES: PackedStringArray = ["Default", "Cartoon", "Pixel Art", "Custom"]
const RESOLUTIONS: Array[int] = [0, 32, 48, 64, 96, 128, 256]

var preset: Preset = Preset.DEFAULT
var toon: bool = false
var steps: int = 3
var bias: float = 0.0
var shadow: float = 0.45
var highlight: bool = false
var strength: float = 0.25
var outline: bool = false
var ink: Color = Color("#241f2b")
var thickness: int = 1
var opacity: float = 1.0
# 0은 출력 해상도를 그대로 사용하는 모드다.
var resolution: int = 0
var msaa: Viewport.MSAA = Viewport.MSAA_DISABLED
var cutout: bool = false
var threshold: float = 0.5


func _init(kind: Preset = Preset.DEFAULT) -> void:
	preset = kind
	match kind:
		Preset.CARTOON:
			toon = true
			steps = 4
			shadow = 0.55
			highlight = true
			outline = true
			ink = Color("#302838")
			opacity = 0.85
			msaa = Viewport.MSAA_4X
		Preset.PIXEL_ART:
			toon = true
			bias = 0.05
			outline = true
			resolution = 64
			cutout = true


func GetInternalSize(output: Vector2i) -> Vector2i:
	if resolution == 0:
		return output
	var ratio: float = float(resolution) / mini(output.x, output.y)
	# 극단적인 직사각형에서도 렌더 타깃의 긴 변이 과도하게 커지지 않도록 한다.
	ratio = minf(ratio, 4096.0 / maxi(output.x, output.y))
	return Vector2i((Vector2(output) * ratio).round()).maxi(1)
