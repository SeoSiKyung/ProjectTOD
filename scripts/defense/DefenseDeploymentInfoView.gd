class_name DefenseDeploymentInfoView
extends Node2D

const CELL_LABEL_SCENE: PackedScene = preload("res://ui/defense/DefenseCellLabel.tscn")
const TOWER_LABEL_SCENE: PackedScene = preload("res://ui/defense/hud/DefenseTowerLabel.tscn")
const MERCENARY_BADGE_SCENE: PackedScene = preload(
	"res://ui/defense/deployment/DefenseMercenaryAssignmentBadge.tscn"
)
const MERCENARY_BADGE_MARGIN: int = 6

var _grid: DefenseDeploymentGrid

var _ratioLabelByCell: Dictionary[Vector2i, Label] = { }
var _mercenaryBadgeByCell: Dictionary[Vector2i, DefenseMercenaryAssignmentBadge] = { }


func Initialize(grid: DefenseDeploymentGrid) -> void:
	_grid = grid


func SetRecruitRatio(cell: Vector2i, recruitRatio: int) -> void:
	var label: Label = _ratioLabelByCell.get(cell)
	if label == null:
		label = _CreateCellLabel(cell, CELL_LABEL_SCENE)
		_ratioLabelByCell[cell] = label

	label.text = "%d%%" % Math.RatioToPercent(recruitRatio)


func RemoveRecruitRatio(cell: Vector2i) -> void:
	var label: Label = _ratioLabelByCell.get(cell)
	if label == null:
		return

	label.queue_free()
	_ratioLabelByCell.erase(cell)


func SetMercenary(cell: Vector2i, mercenaryData: MercenaryData) -> void:
	var badge: DefenseMercenaryAssignmentBadge = _mercenaryBadgeByCell.get(cell)
	if badge == null:
		badge = _CreateMercenaryBadge(cell)
		_mercenaryBadgeByCell[cell] = badge

	badge.Initialize(mercenaryData)


func Clear() -> void:
	ClearRatios()
	ClearMercenaries()


func ClearRatios() -> void:
	for label: Label in _ratioLabelByCell.values():
		label.queue_free()

	_ratioLabelByCell.clear()


func ClearMercenaries() -> void:
	for badge: DefenseMercenaryAssignmentBadge in _mercenaryBadgeByCell.values():
		badge.queue_free()

	_mercenaryBadgeByCell.clear()


func SetMercenaryHighlight(cell: Vector2i, isHighlighted: bool) -> void:
	var badge: DefenseMercenaryAssignmentBadge = _mercenaryBadgeByCell.get(cell)
	if badge == null:
		return

	badge.SetHighlighted(isHighlighted)


func ClearMercenaryHighlights() -> void:
	for badge: DefenseMercenaryAssignmentBadge in _mercenaryBadgeByCell.values():
		badge.SetHighlighted(false)


func GetUnitCell(unit: Unit) -> Vector2i:
	return _grid.WorldToCell(unit.global_position)


func ShowCommandPost(cp: CommandPost, mercenary: MercenaryData) -> void:
	var label: Label = _CreateCellLabel(GetUnitCell(cp), TOWER_LABEL_SCENE, 2)
	label.text = mercenary.name
	cp.HealthChanged.connect(func(hp: int, _maxHp: int) -> void:
		label.visible = hp > 0
	)


func ShowTower(tower: Tower, mercenary: MercenaryData) -> void:
	var label: Label = _CreateCellLabel(GetUnitCell(tower), TOWER_LABEL_SCENE, 2)

	var suffix: String = " " + mercenary.name if mercenary != null else ""
	tower.tree_exiting.connect(label.queue_free)
	var refresh: Callable = func() -> void:
		if is_instance_valid(tower) and is_instance_valid(label):
			label.text = "%d명%s" % [tower.GetSurvivingPopulation(), suffix]
	tower.HealthChanged.connect(refresh.unbind(2), CONNECT_DEFERRED)
	refresh.call()


func _CreateCellLabel(cell: Vector2i, scene: PackedScene, margin: int = 0) -> Label:
	var label: Label = scene.instantiate()
	add_child(label)
	label.size.x = _grid.cellSize - margin * 2

	var cellCenter: Vector2 = _grid.CellToWorldCenter(cell)
	var localCellCenter: Vector2 = to_local(cellCenter)
	label.position = Vector2(localCellCenter.x - label.size.x * 0.5, localCellCenter.y + 25.0)

	return label


func _CreateMercenaryBadge(cell: Vector2i) -> DefenseMercenaryAssignmentBadge:
	var badge: DefenseMercenaryAssignmentBadge = MERCENARY_BADGE_SCENE.instantiate()

	add_child(badge)

	var cellCenter: Vector2 = _grid.CellToWorldCenter(cell)
	var localCellCenter: Vector2 = to_local(cellCenter)

	var cellTopLeft: Vector2 = (localCellCenter - Vector2.ONE * _grid.cellSize * 0.5)

	badge.position = Vector2(
		cellTopLeft.x + _grid.cellSize - badge.size.x - MERCENARY_BADGE_MARGIN,
		cellTopLeft.y + MERCENARY_BADGE_MARGIN,
	)

	return badge
