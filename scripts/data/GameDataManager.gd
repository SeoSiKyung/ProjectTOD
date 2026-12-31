extends Node

var _tycoonEvents: EventCatalog
var _facilityCatalog: FacilityCatalog
var _tycoonInitialData: TycoonInitialData

# 여기에 Dictionary 추가
var _characterDataByKey: Dictionary[int, CharacterData] = { }
var _characterDataByType: Dictionary[CharacterType.Type, Array] = { }
var _mercenaryDataByKey: Dictionary[int, MercenaryData] = { }
var _mercenaryBuffDataByKey: Dictionary[int, Array] = { }
var _defenseSpawnDataByCycle: Dictionary[int, Array] = { }
var _defenseActiveDataByKey: Dictionary[int, DefenseActiveData] = { }

var _emptyDefenseSpawnDataList: Array[DefenseSpawnData] = []

#region Initialize, 수정 금지

var _isInitialized: bool = false


func _ready() -> void:
	Initialize()


func Initialize() -> void:
	if _isInitialized:
		return

	_LoadGameData()

	if not _ValidateGameData():
		push_error("GameDataManager: 게임 데이터 참조 검증에 실패했습니다.")

	_isInitialized = true

#endregion


#region Data Getters

func GetTycoonEvents() -> EventCatalog:
	return _tycoonEvents


func GetFacilityCatalog() -> FacilityCatalog:
	return _facilityCatalog


func CreateInitialSettlement() -> SettlementState:
	if _tycoonInitialData == null:
		push_error("GameDataManager: 초기 마을 데이터를 사용할 수 없습니다.")
		return null
	return _tycoonInitialData.CreateSettlement()


func GetCharacterData(characterKey: int) -> CharacterData:
	return _characterDataByKey.get(characterKey)


func GetCharacterDataByType(characterType: CharacterType.Type) -> Array[CharacterData]:
	return _characterDataByType[characterType]


func GetMercenaryData(mercenaryKey: int) -> MercenaryData:
	return _mercenaryDataByKey.get(mercenaryKey)


func GetMercenaryBuffData(mercenaryKey: int) -> Array[MercenaryBuffData]:
	return _mercenaryBuffDataByKey.get(mercenaryKey, [])


func GetDefenseActiveDataByKey() -> Dictionary[int, DefenseActiveData]:
	return _defenseActiveDataByKey


func GetDefenseSpawnData(cycle: int) -> Array[DefenseSpawnData]:
	if not _defenseSpawnDataByCycle.has(cycle):
		return _emptyDefenseSpawnDataList

	return _defenseSpawnDataByCycle[cycle]

#endregion


# 여기서 Load 함수 호출
func _LoadGameData() -> void:
	_facilityCatalog = GameDataLoader.LoadFacilityCatalog()
	if _facilityCatalog != null:
		_tycoonEvents = GameDataLoader.LoadTycoonEvents(_facilityCatalog)
		_tycoonInitialData = GameDataLoader.LoadTycoonInitialData(_facilityCatalog)

	_characterDataByKey = GameDataLoader.LoadCharacterData()
	_characterDataByType = _BuildCharacterDataByType()

	_mercenaryDataByKey = GameDataLoader.LoadMercenaryData()
	_mercenaryBuffDataByKey = GameDataLoader.LoadMercenaryBuffData()
	if _facilityCatalog != null and _tycoonEvents != null:
		if not GameDataLoader.LoadTavernOffers(_facilityCatalog, _tycoonEvents, _mercenaryDataByKey):
			_tycoonEvents = null

	_defenseSpawnDataByCycle = GameDataLoader.LoadDefenseSpawnData()
	_defenseActiveDataByKey = GameDataLoader.LoadDefenseActiveData()

	_emptyDefenseSpawnDataList.make_read_only()


# 여기서 참조 검증, Load 순서의 종속성을 없애기 위함!
func _ValidateGameData() -> bool:
	var isValid: bool = _tycoonInitialData != null and _tycoonEvents != null

	if not GameDataLoader.ValidateMercenaryBuffDataReferences(
		_mercenaryBuffDataByKey,
		_mercenaryDataByKey,
	):
		isValid = false

	if not GameDataLoader.ValidateDefenseSpawnDataReferences(
		_defenseSpawnDataByCycle,
		_characterDataByKey,
	):
		isValid = false

	return isValid


func _BuildCharacterDataByType() -> Dictionary[CharacterType.Type, Array]:
	var characterDataByType: Dictionary[CharacterType.Type, Array] = { }
	for characterType: CharacterType.Type in CharacterType.COUNT:
		var characterDataList: Array[CharacterData] = []
		characterDataByType[characterType] = characterDataList

	for characterKey: int in _characterDataByKey:
		var characterData: CharacterData = _characterDataByKey[characterKey]
		var characterDataList: Array[CharacterData] = characterDataByType[
			characterData.characterType
		]
		characterDataList.append(characterData)

	for characterType: CharacterType.Type in CharacterType.COUNT:
		characterDataByType[characterType].make_read_only()

	characterDataByType.make_read_only()
	return characterDataByType
