class_name FacilitySystem
extends Node

signal ConstructionStarted(facilityId: StringName)
signal UpgradeStarted(facilityId: StringName)

const FUNCTIONAL_LIMIT: int = 10
const Reason = BuildCheckResult.Reason

var _facilityCatalog: FacilityCatalog


func Setup(facilityCatalog: FacilityCatalog) -> void:
	_facilityCatalog = facilityCatalog

# =========================================================
# 건설
# =========================================================


func CheckBuild(
	settlement: SettlementState, facilityId: StringName,
	stats: DerivedStats, story: StoryState, campaign: CampaignState
) -> BuildCheckResult:
	if settlement == null or _facilityCatalog == null:
		return BuildCheckResult.new(facilityId, Reason.NOT_READY)

	var data := _facilityCatalog.GetFacilityData(facilityId)
	if data == null:
		return BuildCheckResult.new(facilityId, Reason.INVALID_FACILITY)
	if not data.IsPlayerBuildable():
		return BuildCheckResult.new(facilityId, Reason.NOT_BUILDABLE)

	var current := settlement.GetFacility(facilityId)
	if current != null:
		var reason := Reason.UNDER_CONSTRUCTION if current.IsUnderConstruction() else Reason.ALREADY_EXISTS
		return BuildCheckResult.new(facilityId, reason)

	var levelData := data.GetBuildData()
	if levelData == null:
		return BuildCheckResult.new(facilityId, Reason.MISSING_LEVEL_DATA)

	var check := BuildCheckResult.new(facilityId)
	check.SetLevelData(1 if data.IsLevelBased() else 0, levelData)
	if data.category == FacilityData.Category.FUNCTIONAL:
		if GetFunctionalFacilityCount(settlement) >= FUNCTIONAL_LIMIT:
			check.reason = Reason.FUNCTIONAL_LIMIT
			return check
		if (
			data.groupId != &"" and data.groupMaxCount > 0
			and GetFacilityGroupCount(settlement, data.groupId) >= data.groupMaxCount
		):
			check.reason = Reason.GROUP_LIMIT
			return check
	if stats == null or story == null or campaign == null:
		check.reason = Reason.NOT_READY
		return check
	for rule in data.requirements:
		var currentValue := _RequirementValue(rule, settlement, stats, story, campaign)
		if currentValue >= rule.minimum:
			continue
		var missing := BuildCheckResult.MissingRequirement.new()
		missing.kind = rule.kind
		missing.label = rule.label
		missing.minimum = rule.minimum
		missing.current = currentValue
		check.missing.append(missing)
	if not check.missing.is_empty():
		check.reason = Reason.REQUIREMENT_NOT_MET
	elif not _CanAfford(settlement, check):
		check.reason = Reason.INSUFFICIENT_RESOURCES
	return check


func _RequirementValue(
	rule: FacilityData.Requirement, settlement: SettlementState,
	stats: DerivedStats, story: StoryState, campaign: CampaignState
) -> int:
	match rule.kind:
		FacilityData.Requirement.Kind.TECHNOLOGY:
			return stats.technology
		FacilityData.Requirement.Kind.DEVELOPMENT:
			return stats.development
		FacilityData.Requirement.Kind.DEFENSE_WINS:
			return campaign.defenseWins
		FacilityData.Requirement.Kind.STORY_FLAG:
			return int(story.HasStoryFlag(rule.targetId))
		FacilityData.Requirement.Kind.FACILITY:
			var facility := settlement.GetFacility(rule.targetId)
			# 0레벨 완공 시설과 미건설 시설을 구분한다.
			return facility.level if facility != null and facility.IsBuilt() else -1
	return -1


func CheckUpgrade(settlement: SettlementState, facilityId: StringName) -> BuildCheckResult:
	if settlement == null or _facilityCatalog == null:
		return BuildCheckResult.new(facilityId, Reason.NOT_READY)

	var data := _facilityCatalog.GetFacilityData(facilityId)
	if data == null:
		return BuildCheckResult.new(facilityId, Reason.INVALID_FACILITY)
	if not data.IsLevelBased():
		return BuildCheckResult.new(facilityId, Reason.NOT_UPGRADABLE)

	var current := settlement.GetFacility(facilityId)
	if current == null:
		return BuildCheckResult.new(facilityId, Reason.NOT_BUILT)
	if current.IsUnderConstruction():
		return BuildCheckResult.new(facilityId, Reason.UNDER_CONSTRUCTION)
	if not current.IsBuilt():
		return BuildCheckResult.new(facilityId, Reason.NOT_BUILT)

	var target := current.level + 1
	if target > data.GetMaxLevel():
		return BuildCheckResult.new(facilityId, Reason.MAX_LEVEL)
	var levelData := data.GetLevelData(target)
	if levelData == null:
		return BuildCheckResult.new(facilityId, Reason.MISSING_LEVEL_DATA)

	var check := BuildCheckResult.new(facilityId)
	check.SetLevelData(target, levelData)
	if not _CanAfford(settlement, check):
		check.reason = Reason.INSUFFICIENT_RESOURCES
	return check


func RequestBuild(
	settlement: SettlementState, facilityId: StringName,
	stats: DerivedStats, story: StoryState, campaign: CampaignState
) -> bool:
	var check := CheckBuild(settlement, facilityId, stats, story, campaign)
	if not check.allowed:
		return false

	_PayCost(settlement, check)
	settlement.facilities.append(FacilityState.new(facilityId, 0, FacilityState.Status.CONSTRUCTING))
	settlement.constructionTasks.append(ConstructionTask.new(
		facilityId, ConstructionTask.TaskType.BUILD, check.targetLevel, check.constructionTurns
	))
	ConstructionStarted.emit(facilityId)
	return true


func RequestUpgrade(settlement: SettlementState, facilityId: StringName) -> bool:
	var check := CheckUpgrade(settlement, facilityId)
	if not check.allowed:
		return false

	_PayCost(settlement, check)
	settlement.GetFacility(facilityId).status = FacilityState.Status.UPGRADING
	settlement.constructionTasks.append(ConstructionTask.new(
		facilityId, ConstructionTask.TaskType.UPGRADE, check.targetLevel, check.constructionTurns
	))
	UpgradeStarted.emit(facilityId)
	return true


func _CanAfford(settlement: SettlementState, check: BuildCheckResult) -> bool:
	return (
		settlement.gold >= check.goldCost and settlement.food >= check.foodCost
		and settlement.wood >= check.woodCost
		and settlement.stone >= check.stoneCost and settlement.iron >= check.ironCost
		and settlement.magicStone >= check.magicStoneCost
	)


func _PayCost(settlement: SettlementState, check: BuildCheckResult) -> void:
	settlement.gold -= check.goldCost
	settlement.food -= check.foodCost
	settlement.wood -= check.woodCost
	settlement.stone -= check.stoneCost
	settlement.iron -= check.ironCost
	settlement.magicStone -= check.magicStoneCost

# =========================================================
# 기능 시설
# =========================================================


func GetFunctionalFacilityCount(settlement: SettlementState) -> int:
	var count := 0

	for facilityState in settlement.facilities:
		var facilityData := _facilityCatalog.GetFacilityData(facilityState.facilityId)

		if facilityData == null:
			continue

		if facilityData.category == FacilityData.Category.FUNCTIONAL:
			count += 1

	return count


func GetFacilityGroupCount(settlement: SettlementState, groupId: StringName) -> int:
	var count: int = 0

	for facilityState in settlement.facilities:
		var facilityData := (_facilityCatalog.GetFacilityData(facilityState.facilityId))

		if facilityData == null:
			continue

		if facilityData.groupId == groupId:
			count += 1

	return count
