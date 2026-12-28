extends Button

# 배경과 동일한 KEEP_ASPECT_COVERED 배율로 원본 그림의 윤곽을 변환한다.
@export var outline: PackedVector2Array
@export var artwork: Texture2D
var _shape: PackedVector2Array


func _ready() -> void:
	resized.connect(_ResizeShape)
	_ResizeShape()


func _ResizeShape() -> void:
	var source := artwork.get_size()
	var ratio := maxf(size.x / source.x, size.y / source.y)
	var offset := (size - source * ratio) * 0.5
	_shape = Transform2D(0.0, Vector2.ONE * ratio, 0.0, offset) * outline
	queue_redraw()


func _has_point(point: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(point, _shape)


func _draw() -> void:
	if is_hovered() or has_focus():
		draw_colored_polygon(_shape, Color(1.0, 0.84, 0.5, 0.095))
