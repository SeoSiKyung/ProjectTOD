class_name CampaignSaveData
extends RefCounted

var cycle: int = 1
var recruitedMercenaryKeys: Array[int] = []
var defenseWins: int = 0
var activeBlessing: String = ""
var blessingChoices: Array[String] = []

# 기술 ID별 최초 복원 사이클
var restoredTechs: Dictionary[String, int] = {}

var currentTurn: int = 0

var cycleTurnLimit: int = 0

var currentPhase: int = CampaignState.Phase.TYCOON

var unlockedRegions: Array[String] = []
