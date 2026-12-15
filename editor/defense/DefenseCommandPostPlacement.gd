extends RefCounted

var grid: DefenseDeploymentGrid
var halfSize: int
var _navigation: NavigationService


func _init(navigation: NavigationService, commandPostKey: int) -> void:
	_navigation = navigation
	grid = DefenseDeploymentFlowController.BuildGrid(navigation.navigationData.GetWorldRect())
	var unit: Unit = UnitFactory.Create(GameDataManager.GetCharacterData(commandPostKey))
	if unit != null:
		halfSize = unit.GetHalfSize()
		unit.free()


func CanPlace(cell: Vector2i) -> bool:
	return grid.IsValidCell(cell) and halfSize > 0 and _navigation.IsReady() \
		and _navigation.CanPlaceStatic(grid.CellToWorldCenter(cell), halfSize)
