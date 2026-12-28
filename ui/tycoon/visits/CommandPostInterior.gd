extends "res://ui/tycoon/visits/VisitInterior.gd"


func _ready() -> void:
	super()
	%Work.pressed.connect(_ShowDefenseReport)


func _ShowDefenseReport() -> void:
	var stats: DerivedStats = _manager.GetCurrentStats()
	var town: SettlementState = _manager.GetSettlement()
	var campaign: CampaignState = _manager.GetCampaign()
	_overlay.Open(tr("방어 현황     ·     %d사이클  %d / %d턴") % [
		campaign.cycle, campaign.currentTurn, campaign.cycleTurnLimit
	])
	_overlay.AddText(tr("인구 %d명     ·     영입 용병 %d명     ·     방어 성공 %d회") % [
		town.population, campaign.recruitedMercenaryKeys.size(), campaign.defenseWins
	])
	_DefenseEntry(&"defense_wall", tr("방어벽"),
		tr("최대 체력 %d     ·     궁병 수용 %d명") % [stats.wallMaxHp, stats.wallArcherCapacity],
		tr("적의 진입을 늦춥니다. 강화하면 궁병을 배치할 수 있습니다."))
	_DefenseEntry(&"barracks", tr("병영"),
		tr("방패병·창병·궁병 공격력 +%d") % stats.basicTroopAttackBonus,
		tr("방패병·창병·궁병의 공격력을 높입니다."))
	_DefenseEntry(&"watchtower", tr("망루"),
		tr("최대 체력 %d     ·     궁병 수용 %d명") % [stats.watchtowerMaxHp, stats.watchtowerArcherCapacity],
		tr("궁병을 배치할 수 있는 방어 거점입니다."))


func _DefenseEntry(id: StringName, title: String, effect: String, description: String) -> void:
	var town: SettlementState = _manager.GetSettlement()
	var state: FacilityState = town.GetFacility(id)
	var built: bool = state != null and state.IsBuilt()
	var task: ConstructionTask = town.GetConstructionTask(id)
	var status: String = tr("Lv.%d") % state.level if built else tr("미건설")
	if task != null:
		status = tr("Lv.%d → %d 강화 중") % [state.level, task.targetLevel] if built else tr("건설 중")
		status += tr("   ·   완공까지 %d턴") % task.remainingTurns
	_overlay.AddEntry(HSeparator.new())
	_overlay.AddText("%s     %s" % [title, status], true)
	_overlay.AddText(effect if built else description)
