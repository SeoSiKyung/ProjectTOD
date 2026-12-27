class_name CampaignSaveData
extends RefCounted

var cycle: int = 1
var defenseWins: int = 0
var activeBlessing: String = ""
var blessingChoices: Array[String] = []

var currentTurn: int = 0

var cycleTurnLimit: int = 0

var currentPhase: int = CampaignState.Phase.TYCOON

var unlockedRegions: Array[String] = []
