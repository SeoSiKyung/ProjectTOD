class_name NavigationAnchorGraph
extends RefCounted


class ConnectionBounds:
	const COST_ROUNDING_MARGIN: float = 0.01
	const RELATIVE_COST_ROUNDING_MARGIN: float = 0.000001

	var useKnownGraphUpperBound: bool = false
	var _graph: NavigationAnchorTypes.GraphData
	var _footprint: NavigationFootprintData
	var _position: Vector2
	var _knownOppositeCosts: Dictionary[Vector2i, float] = { }
	var _deferredOppositeCosts: Dictionary[Vector2i, float] = { }
	var _costsFromOpposite: Dictionary[Vector2i, float] = { }
	var _confirmedGraphCosts: Dictionary[Vector2i, float] = { }

	func _init(
		graph: NavigationAnchorTypes.GraphData,
		footprint: NavigationFootprintData,
		oppositeConnections: Array[NavigationAnchorTypes.Connection],
		position: Vector2,
		deferredOppositeNodes: Array[Vector2i] = [],
		oppositePosition: Vector2 = Vector2.ZERO,
	) -> void:
		_graph = graph
		_footprint = footprint
		_position = position
		for connection: NavigationAnchorTypes.Connection in oppositeConnections:
			var nodeKey: Vector2i = connection.nodeKey
			_knownOppositeCosts[nodeKey] = minf(_knownOppositeCosts.get(nodeKey, INF), connection.cost)
		# 반대쪽 부분 캐시의 미계산 Anchor도 하한에 포함해야 후보를 과대평가하지 않는다.
		for nodeKey: Vector2i in deferredOppositeNodes:
			_deferredOppositeCosts[nodeKey] = _GetConnectionLowerBound(oppositePosition, nodeKey)

	func CanDefer(
		nodes: Array,
		knownConnections: Array[NavigationAnchorTypes.Connection],
	) -> bool:
		if knownConnections.is_empty():
			return false

		var oppositeCosts: Dictionary[Vector2i, float] = _knownOppositeCosts
		if useKnownGraphUpperBound:
			if _deferredOppositeCosts.is_empty():
				if _costsFromOpposite.is_empty():
					_ComputeCostsFromOpposite()
				oppositeCosts = _costsFromOpposite
			else:
				# 부분 캐시에서는 확인된 연결만 상한을 계산하는 데 사용한다.
				if _confirmedGraphCosts.is_empty():
					_confirmedGraphCosts.assign(_knownOppositeCosts)
					_PropagateCosts(_confirmedGraphCosts)
				oppositeCosts = _confirmedGraphCosts

		var upperBound: float = INF
		for connection: NavigationAnchorTypes.Connection in knownConnections:
			var oppositeCost: float = oppositeCosts.get(connection.nodeKey, INF)
			upperBound = minf(upperBound, oppositeCost + connection.cost)
		if not is_finite(upperBound):
			return false

		if _costsFromOpposite.is_empty():
			_ComputeCostsFromOpposite()
		for nodeKey: Vector2i in nodes:
			var graphCost: float = _costsFromOpposite.get(nodeKey, INF)
			if not is_finite(graphCost):
				return false
			var lowerBound: float = graphCost + _GetConnectionLowerBound(_position, nodeKey)
			var margin: float = maxf(COST_ROUNDING_MARGIN, lowerBound * RELATIVE_COST_ROUNDING_MARGIN)
			if not Math.IsGreater(lowerBound, upperBound + margin):
				return false
		return true

	func _GetConnectionLowerBound(position: Vector2, nodeKey: Vector2i) -> float:
		var anchor: Vector2 = NavigationAnchorGraph.GetAnchorPosition(_footprint, nodeKey)
		# Anchor와 같은 점으로 판정되는 거리까지 연결 경로가 짧아질 수 있다.
		return maxf(0.0, position.distance_to(anchor) - sqrt(Math.EPSILON))

	func _ComputeCostsFromOpposite() -> void:
		_costsFromOpposite.assign(_knownOppositeCosts)
		for nodeKey: Vector2i in _deferredOppositeCosts:
			_costsFromOpposite[nodeKey] = minf(_costsFromOpposite.get(nodeKey, INF), _deferredOppositeCosts[nodeKey])
		_PropagateCosts(_costsFromOpposite)

	func _PropagateCosts(costs: Dictionary[Vector2i, float]) -> void:
		var open: Array[Vector2i] = []
		open.assign(costs.keys())
		while not open.is_empty():
			var bestIndex: int = 0
			for index: int in range(1, open.size()):
				if costs[open[index]] < costs[open[bestIndex]]:
					bestIndex = index
			var current: Vector2i = open.pop_at(bestIndex)
			for edge: NavigationAnchorTypes.GraphEdge in _graph.edgesByNode.get(current, []):
				var next: Vector2i = Vector2i(edge.toPortalId, edge.toAnchorIndex)
				var cost: float = costs[current] + edge.route.cost
				if cost >= costs.get(next, INF):
					continue
				costs[next] = cost
				if not open.has(next):
					open.append(next)


static func Build(footprint: NavigationFootprintData) -> NavigationAnchorTypes.GraphData:
	var result: NavigationAnchorTypes.GraphData = NavigationAnchorTypes.GraphData.new()

	for route: NavigationPortalRouteData in footprint.portalRoutes:
		if route == null:
			continue
		if (
			not _IsValidAnchor(footprint, route.fromPortalId, route.fromAnchorIndex)
			or not _IsValidAnchor(footprint, route.toPortalId, route.toAnchorIndex)
		):
			continue

		if not is_finite(route.cost) or route.cost < 0.0:
			result.hasValidRouteCosts = false

		var fromKey: Vector2i = Vector2i(route.fromPortalId, route.fromAnchorIndex)
		var toKey: Vector2i = Vector2i(route.toPortalId, route.toAnchorIndex)

		var forwardEdge: NavigationAnchorTypes.GraphEdge = (NavigationAnchorTypes.GraphEdge.new())
		forwardEdge.toPortalId = route.toPortalId
		forwardEdge.toAnchorIndex = route.toAnchorIndex
		forwardEdge.route = route
		forwardEdge.reversed = false

		_AppendEdge(result, fromKey, forwardEdge)

		var reverseEdge: NavigationAnchorTypes.GraphEdge = (NavigationAnchorTypes.GraphEdge.new())
		reverseEdge.toPortalId = route.fromPortalId
		reverseEdge.toAnchorIndex = route.fromAnchorIndex
		reverseEdge.route = route
		reverseEdge.reversed = true

		_AppendEdge(result, toKey, reverseEdge)

	return result


static func GetAnchorPosition(footprint: NavigationFootprintData, nodeKey: Vector2i) -> Vector2:
	if not _IsValidAnchor(footprint, nodeKey.x, nodeKey.y):
		return Vector2.ZERO

	return footprint.portals[nodeKey.x].anchors[nodeKey.y]


static func _IsValidAnchor(
	footprint: NavigationFootprintData,
	portalId: int,
	anchorIndex: int,
) -> bool:
	if footprint == null:
		return false

	if portalId < 0 or portalId >= footprint.portals.size():
		return false

	var portalData: NavigationFootprintPortalData = footprint.portals[portalId]
	if portalData == null:
		return false

	return 0 <= anchorIndex and anchorIndex < portalData.anchors.size()


static func _AppendEdge(
	graph: NavigationAnchorTypes.GraphData,
	nodeKey: Vector2i,
	edge: NavigationAnchorTypes.GraphEdge,
) -> void:
	if not graph.edgesByNode.has(nodeKey):
		graph.edgesByNode[nodeKey] = []

	var edges: Array = graph.edgesByNode[nodeKey]
	edges.append(edge)
