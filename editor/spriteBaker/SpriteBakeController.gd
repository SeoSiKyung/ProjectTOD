extends RefCounted

signal Progress(completed: int, total: int)

const SpritePreview = preload("res://editor/spriteBaker/SpritePreview.gd")
const SpriteAnimationController = preload("res://editor/spriteBaker/SpriteAnimationController.gd")
const DIRECTIONS: Array[int] = [1, 4, 8, 16, 32]
const MAX_BYTES: int = 512 * 1024 * 1024


class Clip:
	var count: int = 12
	var start: float = 0.0
	var end: float
	var loop: bool = false

	func Sample(index: int) -> float:
		if count == 1:
			return start
		if not loop and index == count - 1:
			return end
		return start + (end - start) * index / (count if loop else count - 1)


class Result:
	var name: StringName
	var angles: PackedFloat64Array
	var times: PackedFloat64Array
	var duration: float
	var loop: bool
	var images: Array[Image] = []
	var edges: PackedInt32Array


var result: Result
var busy: bool = false
var errorMessage: String = ""
var _cancelled: bool = false


func Cancel() -> void:
	if busy:
		_cancelled = true


func Bake(preview: SpritePreview, animation: SpriteAnimationController, clip: Clip,
		directions: int, startAngle: float, clockwise: bool, viewport: SubViewport = null) -> bool:
	if busy:
		return false
	if viewport == null:
		viewport = preview.get_viewport() as SubViewport
	var player: AnimationPlayer = preview.player
	if viewport == null or not player.active or player.assigned_animation.is_empty():
		errorMessage = "활성 미리보기에서 애니메이션을 선택하세요."
		return false
	if directions not in DIRECTIONS or clip.count < 1 or clip.start < 0.0 or clip.end < clip.start \
			or clip.end > player.current_animation_length or (clip.count > 1 and clip.start == clip.end):
		errorMessage = "클립 길이 안에서 시작과 종료 시간, 프레임 수를 확인하세요."
		return false
	var total: int = directions * clip.count
	if total * viewport.size.x * viewport.size.y * 4 > MAX_BYTES:
		errorMessage = "한 작업의 이미지 한도는 512 MiB입니다. 해상도나 프레임 수를 줄이세요."
		return false

	var next: Result = Result.new()
	next.name = player.assigned_animation
	next.loop = clip.loop
	next.duration = clip.end - clip.start
	for index: int in clip.count:
		next.times.append(clip.Sample(index))
	for direction: int in directions:
		# 위에서 내려다볼 때 Godot의 양의 Y 회전은 반시계 방향이다.
		var offset: float = direction * 360.0 / directions
		next.angles.append(fposmod(startAngle + (-offset if clockwise else offset), 360.0))

	busy = true
	_cancelled = false
	errorMessage = ""
	var rotation: float = preview.GetModelRotation()
	var time: float = player.current_animation_position
	var playing: bool = player.is_playing()
	var mode: SubViewport.UpdateMode = viewport.render_target_update_mode
	animation.Pause()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	Progress.emit(0, total)
	await _Capture(preview, viewport, animation, next)
	if not is_instance_valid(preview) or not preview.is_inside_tree():
		busy = false
		return false
	preview.SetModelRotation(rotation)
	animation.Seek(time)
	if playing:
		animation.Play()
	viewport.render_target_update_mode = mode
	busy = false
	if _cancelled:
		errorMessage = "베이킹을 취소했습니다."
	elif next.images.size() != total and errorMessage.is_empty():
		errorMessage = "촬영이 중단되었습니다."
	if not errorMessage.is_empty():
		return false
	result = next
	return true


func _Capture(preview: SpritePreview, viewport: SubViewport,
		animation: SpriteAnimationController, output: Result) -> void:
	var total: int = output.times.size() * output.angles.size()
	for angle: float in output.angles:
		preview.SetModelRotation(angle)
		for seconds: float in output.times:
			if _cancelled:
				return
			animation.Seek(seconds)
			# 뼈와 부착 노드의 지연 갱신을 거친 후 다음 렌더 패스를 읽는다.
			await preview.get_tree().process_frame
			if _cancelled or not is_instance_valid(preview):
				return
			await RenderingServer.frame_post_draw
			if _cancelled or not is_instance_valid(viewport):
				return
			var image: Image = viewport.get_texture().get_image()
			if image == null or image.is_empty() or image.get_size() != viewport.size:
				errorMessage = "렌더링한 이미지를 읽지 못했습니다."
				return
			var bounds: Rect2i = image.get_used_rect()
			if not bounds.has_area() or bounds.position.x == 0 or bounds.position.y == 0 \
					or bounds.end.x == image.get_width() or bounds.end.y == image.get_height():
				output.edges.append(output.images.size())
			output.images.append(image)
			Progress.emit(output.images.size(), total)
