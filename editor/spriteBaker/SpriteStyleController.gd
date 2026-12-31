extends RefCounted

const Settings = preload("res://editor/spriteBaker/SpriteStyleSettings.gd")
const TOON = preload("res://editor/spriteBaker/shaders/SpriteToon.gdshader")
const STYLE = preload("res://editor/spriteBaker/shaders/SpriteStyle.gdshader")

var settings: Settings = Settings.new()
var outputSize: Vector2i
var _source: SubViewport
var _output: SubViewport
var _root: Node3D
var _post: ShaderMaterial
var _baseAA: Viewport.MSAA
var _active: bool = true
var _originals: Dictionary[MeshInstance3D, Array] = {}
var _materials: Dictionary[BaseMaterial3D, ShaderMaterial] = {}
var _unsupported: int = 0


func Initialize(source: SubViewport, output: SubViewport, rect: TextureRect, root: Node3D) -> void:
	# 같은 프레임의 자세를 합성하기 위해 씬에서 3D Viewport를 Output보다 먼저 배치한다.
	_source = source
	_output = output
	_root = root
	_baseAA = source.msaa_3d
	outputSize = source.size
	_post = ShaderMaterial.new()
	_post.shader = STYLE
	_post.set_shader_parameter("source", source.get_texture())
	rect.material = _post
	rect.texture = source.get_texture()
	Apply(settings)


func GetOutputViewport() -> SubViewport:
	return _source if settings.preset == Settings.Preset.DEFAULT else _output


func GetInternalSize() -> Vector2i:
	return _source.size


func SetRenderingActive(active: bool) -> void:
	_active = active
	var enabled: bool = active and GetOutputViewport() == _output
	_output.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if enabled else SubViewport.UPDATE_DISABLED
	_source.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if active else SubViewport.UPDATE_DISABLED
	if enabled:
		_source.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func SetOutputSize(size: Vector2i) -> void:
	outputSize = size
	_source.size = settings.GetInternalSize(size)
	_output.size = size


# 내부 크기로 내보낼 때도 합성 셰이더를 거쳐 외곽선과 알파 처리를 유지한다.
func SetCaptureSize(internal: bool) -> void:
	_output.size = _source.size if internal else outputSize


func Apply(value: Settings) -> void:
	settings = value
	SetOutputSize(outputSize)
	_source.msaa_3d = _baseAA if value.preset == Settings.Preset.DEFAULT else value.msaa
	if not value.toon:
		RestoreMaterials()
	elif _originals.is_empty():
		ApplyModel()
	else:
		_UpdateToon()
	var ink: Color = value.ink
	ink.a = value.opacity
	_post.set_shader_parameter("ink", ink)
	_post.set_shader_parameter("radius", value.thickness if value.outline else 0)
	_post.set_shader_parameter("threshold", value.threshold if value.cutout else -1.0)
	SetRenderingActive(_active)


func RestoreMaterials() -> void:
	for mesh: MeshInstance3D in _originals:
		if is_instance_valid(mesh):
			var overrides: Array = _originals[mesh]
			for index: int in overrides.size():
				mesh.set_surface_override_material(index, overrides[index])
	_originals.clear()
	_materials.clear()
	_unsupported = 0


func ApplyModel() -> void:
	RestoreMaterials()
	if not settings.toon:
		return
	for mesh: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		# 원본 Mesh는 여러 인스턴스가 공유할 수 있으므로 인스턴스의 오버라이드만 교체한다.
		var previous: Array[Material] = []
		for index: int in mesh.mesh.get_surface_count():
			previous.append(mesh.get_surface_override_material(index))
			var base: BaseMaterial3D = mesh.get_active_material(index) as BaseMaterial3D
			if mesh.material_override != null or base == null or base.transparency not in [
					BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR] \
					or base.cull_mode == BaseMaterial3D.CULL_FRONT:
				_unsupported += 1
				continue
			if not _materials.has(base):
				_materials[base] = _CreateToon(base)
			mesh.set_surface_override_material(index, _materials[base])
		_originals[mesh] = previous
	_UpdateToon()


func _CreateToon(base: BaseMaterial3D) -> ShaderMaterial:
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = TOON
	material.set_shader_parameter("albedo_map", base.albedo_texture)
	material.set_shader_parameter("tint", base.albedo_color)
	material.set_shader_parameter("vertex_color", base.vertex_color_use_as_albedo)
	material.set_shader_parameter("two_sided", base.cull_mode == BaseMaterial3D.CULL_DISABLED)
	material.set_shader_parameter("uv_scale", Vector2(base.uv1_scale.x, base.uv1_scale.y))
	material.set_shader_parameter("uv_offset", Vector2(base.uv1_offset.x, base.uv1_offset.y))
	var cutoff: float = 0.0
	if base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		cutoff = base.alpha_scissor_threshold
	material.set_shader_parameter("alpha_cutoff", cutoff)
	return material


func _UpdateToon() -> void:
	for material: ShaderMaterial in _materials.values():
		material.set_shader_parameter("steps", float(settings.steps))
		material.set_shader_parameter("bias", settings.bias)
		material.set_shader_parameter("shadow_floor", settings.shadow)
		material.set_shader_parameter("highlight", settings.strength if settings.highlight else 0.0)


func Describe() -> String:
	var size: Vector2i = _source.size
	var info: String = "내부 %d × %d   →   출력 %d × %d" % [size.x, size.y, outputSize.x, outputSize.y]
	if size.x > outputSize.x or size.y > outputSize.y:
		info += "\n축소 시 가는 선이 사라질 수 있습니다."
	elif outputSize.x % size.x != 0 or outputSize.y % size.y != 0:
		info += "\n비정수 확대 시 픽셀 폭이 고르지 않을 수 있습니다."
	if size.x * outputSize.y != size.y * outputSize.x:
		info += "\n내부 해상도 반올림으로 종횡비에 차이가 있습니다."
	if settings.outline:
		info += "\n분홍 점선 안쪽에 모델을 맞추면 외곽선 여백이 남습니다."
	if _unsupported > 0:
		info += "\n지원하지 않는 표면 %d개는 원본 재질을 유지합니다." % _unsupported
	return info


func Compare(cancelled: Callable = Callable()) -> Array[Image]:
	var saved: Settings = settings
	var images: Array[Image] = []
	for preset: int in [Settings.Preset.DEFAULT, Settings.Preset.CARTOON, Settings.Preset.PIXEL_ART]:
		Apply(Settings.new(preset))
		var target: SubViewport = GetOutputViewport()
		_source.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		target.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		# 타깃 크기와 MSAA가 바뀌는 첫 렌더 패스 이후의 안정된 결과를 읽는다.
		for passIndex: int in 2:
			await RenderingServer.frame_post_draw
			if not is_instance_valid(target):
				return []
			if cancelled.is_valid() and cancelled.call():
				Apply(saved)
				return []
		var image: Image = target.get_texture().get_image()
		if not _active or image == null or image.get_size() != outputSize:
			images.clear()
			break
		images.append(image)
	Apply(saved)
	return images
