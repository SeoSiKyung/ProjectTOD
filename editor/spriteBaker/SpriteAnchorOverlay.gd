extends Control

# 촬영 Viewport 밖에서 3D 미리보기와 2D 결과에 같은 표시 규칙을 사용한다.
var points: Dictionary = {}
var colors: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _draw() -> void:
	var font: Font = get_theme_default_font()
	var fontSize: int = get_theme_default_font_size()
	var height: float = font.get_height(fontSize)
	var occupied: Array[Rect2] = []
	for key: String in points:
		var at: Vector2 = points[key] * size
		if at.clamp(Vector2.ZERO, size) != at:
			continue
		var color: Color = colors[key]
		var ink: Color = get_theme_color("font_outline_color" if color.get_luminance() > 0.25 else "font_color", "Label")
		draw_circle(at, 5, ink, true, -1, true)
		draw_circle(at, 3, color, true, -1, true)
		if size.x < 220 or size.y < 100:
			continue
		var width: float = font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize).x
		var x: float = at.x + 14 if at.x >= size.x * 0.5 else at.x - width - 14
		var box: Rect2 = Rect2(clampf(x, 0, maxf(0, size.x - width)), at.y - height * 0.5, width, height)
		for step: int in range(occupied.size() * 2 + 1):
			var shift: float = ceilf(step * 0.5) * (height + 2) * (-1 if step % 2 else 1)
			box.position.y = clampf(at.y - height * 0.5 + shift, 0, size.y - height)
			var overlaps: bool = false
			for other: Rect2 in occupied:
				if other.intersects(box):
					overlaps = true
					break
			if not overlaps:
				break
		occupied.append(box)
		var end: Vector2 = Vector2(clampf(at.x, box.position.x, box.end.x), box.get_center().y)
		draw_line(at, end, color, 1.5, true)
		var baseline: Vector2 = box.position + Vector2(0, font.get_ascent(fontSize))
		draw_string_outline(font, baseline, key, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize, 5, ink)
		draw_string(font, baseline, key, HORIZONTAL_ALIGNMENT_LEFT, -1, fontSize, color)
