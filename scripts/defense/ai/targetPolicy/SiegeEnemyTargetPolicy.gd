class_name SiegeEnemyTargetPolicy
extends DefaultEnemyTargetPolicy


func GetPriority(attacker: Unit, candidate: Unit, context: SelectionContext) -> int:
	if candidate == null:
		return INVALID_PRIORITY
	if context == SelectionContext.DEFAULT:
		match candidate.characterType:
			CharacterType.MACHINE:
				return 300
			CharacterType.TRAP:
				return 200
	return super.GetPriority(attacker, candidate, context)
