class_name SupportEnemyTargetPolicy
extends DefaultEnemyTargetPolicy


# 적대 표적은 일반형대로 추격하고, 공격 시점에만 별도로 부상자를 찾는다.
func FindHealTarget(caster: Enemy, battle: DefenseBattleFacade) -> Enemy:
	var radius: int = caster.GetStat(CharacterStats.Type.ACQUISITION_RANGE)
	var snapshot: StageSnapshot = battle.GetStageSnapshot()
	var best: Enemy = null
	var bestMissing: int = 0
	for id: int in snapshot.FindUnitIdsInCircle(caster.global_position, radius):
		var other: Enemy = battle.GetUnit(id) as Enemy
		if other == null or other == caster or other.IsDead() or other.currentHp >= other.maxHp:
			continue
		var missing: int = other.maxHp - other.currentHp
		if best == null or missing > bestMissing or (missing == bestMissing and id < best.unitId):
			best = other
			bestMissing = missing
	return best
