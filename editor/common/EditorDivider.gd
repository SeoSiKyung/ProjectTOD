@tool
extends Control


func _ready() -> void:
	set_notify_transform(true)
	get_viewport().size_changed.connect(queue_redraw)
	resized.connect(queue_redraw)


func _get_minimum_size() -> Vector2:
	return Vector2(0, get_theme_constant("separation", "HSeparator"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		update_minimum_size()
		queue_redraw()
	elif what == NOTIFICATION_TRANSFORM_CHANGED:
		queue_redraw()


func _draw() -> void:
	var line: StyleBoxLine = get_theme_stylebox("separator", "HSeparator") as StyleBoxLine
	if line == null:
		return

	var toScreen: Transform2D = get_viewport().get_stretch_transform() * get_global_transform_with_canvas()
	var center: Vector2 = toScreen * Vector2(0, size.y * 0.5)
	var thickness: float = maxf(1.0, roundf(toScreen.y.length() * line.thickness))
	var left: float = roundf(center.x)
	var right: float = roundf((toScreen * Vector2(size.x, size.y * 0.5)).x)
	var top: float = roundf(center.y - thickness * 0.5)
	# 축소 배율에서 줄마다 실제 픽셀 두께가 달라지지 않게 양 끝을 화면 픽셀에 정렬한다.
	var toLocal: Transform2D = toScreen.affine_inverse()
	var start: Vector2 = toLocal * Vector2(left, top)
	var end: Vector2 = toLocal * Vector2(right, top + thickness)
	draw_rect(Rect2(start, end - start), line.color)
