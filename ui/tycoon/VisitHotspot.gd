extends Button

# 배경과 동일한 KEEP_ASPECT_COVERED 배율로 원본 그림의 윤곽을 변환한다.
@export var _outline: PackedVector2Array
var _source: Vector2
var _shape: PackedVector2Array


func Initialize(source: Vector2) -> void:
	_source = source
	resized.connect(_ResizeShape)
	_ResizeShape()


func _ResizeShape() -> void:
	var ratio: float = maxf(size.x / _source.x, size.y / _source.y)
	var offset: Vector2 = (size - _source * ratio) * 0.5
	_shape = Transform2D(0.0, Vector2.ONE * ratio, 0.0, offset) * _outline
	queue_redraw()


func _has_point(point: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(point, _shape)


func _draw() -> void:
	if is_hovered() or has_focus():
		draw_colored_polygon(_shape, Color(1.0, 0.84, 0.5, 0.095))
