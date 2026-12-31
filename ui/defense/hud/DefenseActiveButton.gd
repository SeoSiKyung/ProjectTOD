class_name DefenseActiveButton
extends ParchmentSelectableCard

@onready var _icon: TextureRect = $ContentContainer/Row/Icon
@onready var _nameLabel: Label = $ContentContainer/Row/Info/Name
@onready var _status: Label = $ContentContainer/Row/Info/Status


func Setup(data: DefenseActiveData) -> void:
	_icon.texture = load(data.iconPath) as Texture2D
	if _icon.texture == null:
		push_error("DefenseActiveButton: 아이콘을 불러오지 못했습니다. path: " + data.iconPath)
	_nameLabel.text = data.activeName
	var details: String = "%s  ·  반경 %d  ·  재사용 %s초" % [
		data.activeName, data.radius, data.cooldownMs / 1000.0,
	]
	if data.atk > 0:
		details += "\n물리 공격력 %d" % data.atk
	if data.magicAtk > 0:
		details += "\n마법 공격력 %d" % data.magicAtk
	if data.stunMs > 0:
		details += "  ·  기절 %s초" % (data.stunMs / 1000.0)
	_selectButton.tooltip_text = details


func UpdateStatus(status: String, aiming: bool, disabled: bool) -> void:
	if _status.text != status:
		_status.text = status
	if IsSelected() != aiming:
		SetSelected(aiming)
	if _selectButton.disabled != disabled:
		SetDisabled(disabled)
		_nameLabel.theme_type_variation = &"WorldLabel" if disabled else &"ParchmentLabel"
		_status.theme_type_variation = &"WorldLabel" if disabled else &"ParchmentSmallLabel"
