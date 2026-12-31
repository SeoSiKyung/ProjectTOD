class_name Enemy
extends Unit

var _targetPolicy: TargetPolicy


func ConfigureCharacter(characterData: CharacterData) -> bool:
	if characterData == null:
		return false

	if characterData.characterType != CharacterType.ENEMY:
		push_error("Enemy: ENEMY 타입이 아닙니다.")
		return false

	if not super.ConfigureCharacter(characterData):
		return false

	_targetPolicy = _CreateTargetPolicy(characterData.targetPolicyId)
	return _targetPolicy != null


func GetTargetPolicy() -> TargetPolicy:
	return _targetPolicy


func ReceiveHealing(amount: int) -> void:
	if amount <= 0 or IsDead() or currentHp >= maxHp:
		return
	currentHp = mini(maxHp, currentHp + amount)
	HealthChanged.emit(currentHp, maxHp)


func _CreateTargetPolicy(targetPolicyId: CharacterData.TargetPolicyId) -> TargetPolicy:
	match targetPolicyId:
		CharacterData.TargetPolicyId.DEFAULT:
			return DefaultEnemyTargetPolicy.new()
		CharacterData.TargetPolicyId.CP_RUSH:
			return CommandPostRushTargetPolicy.new()
		CharacterData.TargetPolicyId.SIEGE:
			return SiegeEnemyTargetPolicy.new()
		CharacterData.TargetPolicyId.SUPPORT:
			return SupportEnemyTargetPolicy.new()
		_:
			push_error("Enemy: TargetPolicy가 정의되지 않았습니다. key: " + str(characterKey))
			return null
