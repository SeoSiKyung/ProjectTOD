extends RefCounted

var grid: DefenseDeploymentGrid
var halfSize: int
var _navigation: NavigationService


func _init(navigation: NavigationService, commandPostKey: int, size: Vector2 = Vector2.ZERO) -> void:
	_navigation = navigation
	if navigation == null:
		grid = DefenseDeploymentFlowController.BuildGrid(Rect2(Vector2.ZERO, size))
		return
	grid = DefenseDeploymentFlowController.BuildGrid(navigation.navigationData.GetWorldRect())
	var unit: Unit = UnitFactory.Create(GameDataManager.GetCharacterData(commandPostKey))
	if unit != null:
		halfSize = unit.GetHalfSize()
		unit.free()


func CanPlace(cell: Vector2i) -> bool:
	if not grid.IsValidCell(cell):
		return false
	# 미베이크 프로젝트는 셀 범위만 확인하고 전투 실행을 차단한다.
	return _navigation == null or (halfSize > 0 and _navigation.IsReady() \
		and _navigation.CanPlaceStatic(grid.CellToWorldCenter(cell), halfSize))
