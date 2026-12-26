class_name DerivedStats
extends RefCounted

# 자원 변화량
var goldIncome: int = 0
var foodDelta: int = 0
var woodIncome: int = 0
var stoneIncome: int = 0
var ironIncome: int = 0
var magicStoneIncome: int = 0


# 발전 관련
var technology: int = 0
var development: int = 0


# 인구
var maxPopulation: int = 0


# 안정도 관련
var stabilityMinimum: int = 0

# 완공된 방어시설의 성능. 전투 중의 잔여 체력과 주둔 인원은 포함하지 않는다.
var wallMaxHp: int = 0
var wallArcherCapacity: int = 0
var basicTroopAttackBonus: int = 0
var watchtowerMaxHp: int = 0
var watchtowerArcherCapacity: int = 0
