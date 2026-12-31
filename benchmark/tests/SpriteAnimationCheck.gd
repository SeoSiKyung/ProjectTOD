extends Node2D

const Player = preload("res://unit/view/SpriteAnimationPlayer.gd")
const Package = preload("res://unit/view/SpriteAnimationPackage.gd")
const Data = preload("res://scripts/data/types/SpriteAnimationData.gd")
const FIELD: Rect2 = Rect2(530, 110, 1350, 840)
const COUNTS: Array[int] = [1, 10, 100, 500, 1000]

@export var background: Color
@export var gridColor: Color
@export var accent: Color
@export var light: Color
@export var flare: Color
@export var impact: Color

var players: Array[Player] = []
var package: Package
var updateUsec: int
var _manual: bool
var _paused: bool
var _action: String
var _flash: float
var _velocity: Vector2
var _elapsed: float
var _updates: int
var _cost: int


func _ready() -> void:
	$Markers.draw.connect(_DrawMarkers)
	%Open.pressed.connect(func() -> void: $HUD/Picker.popup_centered_ratio(0.72))
	$HUD/Picker.file_selected.connect(LoadPackage)
	for count: int in COUNTS:
		%Count.add_item("%d개 유닛" % count, count)
	%Count.item_selected.connect(func(index: int) -> void: Spawn(COUNTS[index]))
	%Clips.item_selected.connect(_Choose)
	%Hit.pressed.connect(_Action.bind("Hit"))
	%Death.pressed.connect(_Action.bind("Death"))
	%Revive.pressed.connect(_Revive)
	%Auto.pressed.connect(_Auto)
	%Pause.pressed.connect(_TogglePause)
	%Restart.pressed.connect(_Restart)
	%Time.value_changed.connect(_Seek)
	%Speed.value_changed.connect(_Speed)
	%Zoom.value_changed.connect(_Zoom)
	$HUD/Info.text = "SPRITE ANIMATION     /     sprite.json을 선택하세요"


func LoadPackage(path: String) -> bool:
	var candidate: Package = Package.new()
	if not candidate.Load(path):
		%Status.text = candidate.errorMessage
		return false
	package = candidate
	%Identity.text = package.data.visualId
	%Status.text = "%d × %d px    ·    Atlas %d장    ·    %s" % [
		package.data.frameSize.x, package.data.frameSize.y, package.textures.size(), package.data.textureFilter]
	%Clips.clear()
	for clip: Data.Clip in package.data.animations:
		%Clips.add_item(clip.name)
	%Death.disabled = package.data.GetClip("Death") == null
	%Hit.disabled = package.data.GetClip("Hit") == null
	Spawn(%Count.get_selected_id())
	return true


func Spawn(count: int) -> void:
	if package == null or count not in COUNTS:
		return
	for actor: Player in players:
		actor.free()
	players.clear()
	%Count.select(COUNTS.find(count))
	_manual = count > 1 or package.data.GetClip("Idle") == null
	_action = ""
	_flash = 0
	_velocity = Vector2.ZERO
	_SetPaused(false)
	var start: Data.Clip = package.data.GetClip("Move" if count > 1 else "Idle")
	if start == null:
		start = package.data.animations[0]
	var cols: int = mini(count, ceili(sqrt(count * FIELD.size.aspect())))
	var rows: int = ceili(float(count) / cols)
	var cell: Vector2 = FIELD.size / Vector2(cols, rows)
	var extent: Vector2 = package.data.displaySize
	var zoom: float = minf(cell.x / extent.x, cell.y / extent.y) * 1.3
	%Zoom.value = zoom
	_Zoom(%Zoom.value)
	for i: int in count:
		var actor: Player = Player.new()
		$Stage.add_child(actor)
		players.append(actor)
		actor.SetAnimationData(package)
		actor.SetPlaybackSpeed(%Speed.value)
		var slot: Vector2 = Vector2(i % cols, floori(float(i) / cols))
		actor.position = ((slot + Vector2(0.5, 0.76)) * cell - FIELD.size * 0.5) / %Zoom.value
		if count > 1:
			actor.SetDirection(Vector2.DOWN.rotated(deg_to_rad(start.angles[i % start.angles.size()])))
		actor.Play(start.name)
		actor.Seek(fmod(i * 0.618034, 1.0) * start.durationMs / 1000.0)
	players[0].Finished.connect(_Finished)
	%Clips.select(package.data.animations.find(start))
	%Anchors.button_pressed = count == 1
	_elapsed = 0
	_cost = 0
	_updates = 0


func _Zoom(value: float) -> void:
	var origin: Vector2 = players[0].global_position if players.size() == 1 else FIELD.get_center()
	$Stage.position = FIELD.get_center()
	$Stage.scale = Vector2.ONE * value
	if players.size() == 1:
		players[0].global_position = origin
	%ZoomLabel.text = "확대   %.2f×" % value


func _Speed(value: float) -> void:
	for actor: Player in players:
		actor.SetPlaybackSpeed(value)
	%SpeedLabel.text = "속도   %.2f×" % value


func _Seek(fraction: float) -> void:
	if players.is_empty():
		return
	_SetPaused(true)
	for actor: Player in players:
		var clip: Data.Clip = package.data.GetClip(actor.GetAnimationName())
		actor.Seek(fraction * clip.durationMs / 1000.0)


func _Choose(index: int) -> void:
	_manual = true
	_action = ""
	_Play(%Clips.get_item_text(index))


func _Play(key: String) -> void:
	if package == null or package.data.GetClip(key) == null:
		return
	_SetPaused(false)
	for actor: Player in players:
		actor.Play(key, true)
	%Clips.select(package.data.animations.find(package.data.GetClip(key)))


func _Auto() -> void:
	_manual = false
	_action = ""
	_Play("Idle")


func _Action(key: String) -> void:
	if package == null or package.data.GetClip(key) == null:
		return
	_action = key
	_flash = 0.32 if key == "Hit" else 0.0
	_Play(key)


func _Finished(key: String) -> void:
	if _action == "Hit" and key == "Hit":
		_action = ""
		_manual = false
		if players.size() > 1:
			_Auto.call_deferred()


func _Restart() -> void:
	_SetPaused(false)
	for actor: Player in players:
		actor.Restart()


func _Revive() -> void:
	if package == null:
		return
	for actor: Player in players:
		actor.Reset()
		actor.SetAnimationData(package)
		actor.SetPlaybackSpeed(%Speed.value)
	_flash = 0
	_Auto()
	if package.data.GetClip("Idle") == null:
		_Choose(0)


func _SetPaused(value: bool) -> void:
	_paused = value
	%Pause.text = "계속" if value else "일시정지"
	for actor: Player in players:
		if value:
			actor.Pause()
		else:
			actor.Resume()


func _TogglePause() -> void:
	_SetPaused(not _paused)


func _unhandled_input(event: InputEvent) -> void:
	if $HUD/Picker.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_H: _Action("Hit")
			KEY_K: _Action("Death")
			KEY_R: _Revive()
			KEY_SPACE: _TogglePause()
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: %Zoom.value *= 1.15
			MOUSE_BUTTON_WHEEL_DOWN: %Zoom.value /= 1.15


func _Held(a: Key, b: Key) -> int:
	return int(Input.is_physical_key_pressed(a) or Input.is_key_pressed(b))


func _Move(delta: float, axis: Vector2, walk: bool) -> void:
	var actor: Player = players[0]
	_velocity = axis.normalized() if _action.is_empty() else Vector2.ZERO
	if %Aim.button_pressed:
		actor.SetDirection(get_global_mouse_position() - actor.global_position)
	else:
		actor.SetDirection(_velocity)
	if _velocity != Vector2.ZERO:
		_manual = false
		var speed: float = 100 if walk else 215
		var point: Vector2 = actor.global_position + _velocity * speed * delta
		actor.global_position = point.clamp(FIELD.position + Vector2(60, 150), FIELD.end - Vector2(60, 15))
	if _manual or not _action.is_empty():
		return
	var key: String = "Idle"
	if _velocity != Vector2.ZERO:
		key = "Walk" if walk and package.data.GetClip("Walk") != null else "Move"
	if actor.GetAnimationName() != key and actor.Play(key):
		%Clips.select(package.data.animations.find(package.data.GetClip(key)))


func _process(delta: float) -> void:
	if players.is_empty() or $HUD/Picker.visible:
		return
	if not _paused:
		var axis: Vector2 = Vector2(_Held(KEY_D, KEY_RIGHT) - _Held(KEY_A, KEY_LEFT),
				_Held(KEY_S, KEY_DOWN) - _Held(KEY_W, KEY_UP))
		if players.size() == 1:
			_Move(delta, axis, Input.is_key_pressed(KEY_SHIFT))
		_flash = maxf(0, _flash - delta)
	var begin: int = Time.get_ticks_usec()
	for actor: Player in players:
		actor.Advance(delta)
	updateUsec = Time.get_ticks_usec() - begin
	_cost += updateUsec
	_elapsed += delta
	_updates += 1
	if _elapsed >= 0.5:
		$HUD/Metrics.text = "%d 유닛      %.1f FPS      %.2f ms / frame      Advance %.3f ms      Draw %d" % [
			players.size(), _updates / _elapsed, 1000 * _elapsed / _updates, _cost / (1000.0 * _updates),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)]
		_elapsed = 0
		_updates = 0
		_cost = 0
	var hero: Player = players[0]
	var clip: Data.Clip = package.data.GetClip(hero.GetAnimationName())
	%Time.set_value_no_signal(hero.GetTime() * 1000 / clip.durationMs)
	$HUD/Info.text = "%s    /    %s      ·      %03d°      ·      %02d / %02d      ·      %.3f s" % [
		package.data.visualId, clip.name, clip.angles[hero.GetDirectionIndex()], hero.GetCurrentFrame() + 1,
		clip.frameCount, hero.GetTime()]
	$Markers.queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), background)
	for x: int in range(530, 1880, 50):
		draw_line(Vector2(x, 110), Vector2(x, 950), gridColor)
	for y: int in range(110, 951, 50):
		draw_line(Vector2(530, y), Vector2(1880, y), gridColor)


func _DrawMarkers() -> void:
	if players.is_empty() or not %Anchors.button_pressed:
		return
	var actor: Player = players[0]
	var canvas: Node2D = $Markers
	var font: Font = %Title.get_theme_default_font()
	var head: Variant = actor.GetAnchorWorldPosition("Head")
	if head != null:
		var bar: Vector2 = head - Vector2(86, 0.27 * package.data.displaySize.y * %Zoom.value)
		canvas.draw_rect(Rect2(bar, Vector2(172, 16)), background)
		canvas.draw_rect(Rect2(bar + Vector2(3, 3), Vector2(130, 10)), accent)
	var center: Variant = actor.GetAnchorWorldPosition("Center")
	if center != null and _flash > 0:
		canvas.draw_arc(center, 12 + (0.32 - _flash) * 170, 0, TAU, 48, impact, 5, true)
	var at: Vector2 = actor.global_position
	canvas.draw_line(at - Vector2(10, 0), at + Vector2(10, 0), light, 2)
	canvas.draw_line(at - Vector2(0, 10), at + Vector2(0, 10), light, 2)
	var sides: Array[float] = [-INF, -INF]
	var points: Dictionary[String, Vector2] = {}
	for key: String in package.data.GetAnchorNames(actor.GetAnimationName()):
		points[key] = actor.GetAnchorWorldPosition(key)
	var keys: Array = points.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return points[a].y < points[b].y)
	for key: String in keys:
		var pos: Vector2 = points[key]
		var color: Color = flare if key == "WeaponTip" else accent
		if key == "WeaponTip":
			for radius: int in [25, 17, 10]:
				canvas.draw_circle(pos, radius, Color(flare, 0.25))
		var side: int = 0 if pos.x < at.x else 1
		if absf(pos.x - at.x) < 85:
			side = 1 if sides[0] > sides[1] else 0
		var signX: int = 2 * side - 1
		var end: Vector2 = Vector2(at.x + signX * maxf(235, absf(pos.x - at.x) + 30), maxf(sides[side] + 34, pos.y))
		sides[side] = end.y
		canvas.draw_line(pos, end, color, 1.5, true)
		canvas.draw_circle(pos, 6, background)
		canvas.draw_circle(pos, 4, color)
		var width: float = font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
		canvas.draw_string(font, end + Vector2(-width - 9 if side == 0 else 9, 6), key, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, light)
