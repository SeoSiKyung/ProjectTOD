class_name CollisionGroup
extends RefCounted

class AgentData:
	var agent: MovementAgent
	var unitId: int
	var startPosition: Vector2
	var desiredPosition: Vector2
	var nextPosition: Vector2
	var halfSize: int
	var maxStepDistance: float
	var canMove: bool = true
	var blockingUnitId: int = -1
	var hasYieldPlan: bool = false


var agents: Array[AgentData] = []
var _agentsById: Dictionary[int, AgentData] = {}
var _reusableAgents: Array[AgentData] = []


func Reuse() -> void:
	_reusableAgents = agents
	agents = []
	_agentsById.clear()


func AddAgent(
	agent: MovementAgent,
	desiredPosition: Vector2,
	maxStepDistance: float,
	canMove: bool = true,
) -> void:
	var data: AgentData = AgentData.new() if _reusableAgents.is_empty() else _reusableAgents.pop_back()
	data.agent = agent
	data.unitId = agent.unitId
	data.startPosition = agent.position
	data.desiredPosition = desiredPosition
	data.nextPosition = agent.position
	data.halfSize = agent.halfSize
	data.maxStepDistance = maxStepDistance
	data.canMove = canMove
	data.blockingUnitId = -1
	data.hasYieldPlan = false
	agents.append(data)
	_agentsById[data.unitId] = data


func GetAgent(unitId: int) -> AgentData:
	return _agentsById.get(unitId)
