extends RefCounted

# 제작 맵의 초기 검증 기준. 실제 전투 계측에 따라 조정한다.
const MAX_BATCH: int = 100
const MAX_PER_TICK: int = 200
const MAX_TOTAL: int = 1000
const MAX_ACTIVE: int = 500
const TICKS_PER_SECOND: int = 60

var commandPostCell: Vector2i = DefenseDeploymentGrid.DEFAULT_COMMAND_POST_CELL
var background: Texture2D
var navigation: NavigationData
var spawnPositions: Dictionary[int, Vector2] = {}
var waves: Array[DefenseSpawnData] = []


# 첫 물리 업데이트가 0ms와 첫 틱까지의 예약을 함께 처리한다.
# 밀리초 전체에 곱하면 큰 시각에서 오버플로가 발생하므로 나누어 계산한다.
static func GetSpawnTick(timeMs: int) -> int:
	@warning_ignore("integer_division")
	var seconds: int = timeMs / 1000
	return maxi(1, seconds * TICKS_PER_SECOND + ceili((timeMs % 1000) * TICKS_PER_SECOND / 1000.0))


static func ValidateScale(entries: Array[DefenseSpawnData]) -> String:
	if entries.is_empty():
		return "웨이브를 하나 이상 추가하세요."
	if entries.size() > MAX_TOTAL:
		return "전체 등장 수량은 %d마리까지 지원합니다." % MAX_TOTAL

	var total: int = 0
	var groupCount: int = 0
	var previousTime: int = -1
	var previousTick: int = -1
	for wave: DefenseSpawnData in entries:
		if wave == null or wave.spawnTimeMs < 0 or wave.spawnTimeMs < previousTime:
			return "웨이브 등장 시간과 정렬 순서를 확인하세요."
		if wave.count < 1 or wave.count > MAX_BATCH:
			return "스폰 Key %d의 한 행에는 1~%d마리를 지정하세요." % [wave.spawnPointKey, MAX_BATCH]
		if wave.count > MAX_TOTAL - total:
			return "전체 등장 수량은 %d마리까지 지원합니다." % MAX_TOTAL
		previousTime = wave.spawnTimeMs
		var tick: int = GetSpawnTick(previousTime)
		if tick != previousTick:
			groupCount = 0
			previousTick = tick
		if wave.count > MAX_PER_TICK - groupCount:
			return "한 물리 틱에 최대 %d마리까지 등장할 수 있습니다. (%dms)" % [MAX_PER_TICK, previousTime]
		groupCount += wave.count
		total += wave.count
	return ""
