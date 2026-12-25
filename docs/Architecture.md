# Project TOD 아키텍처

이 문서는 현재 코드의 진입점, 상태 소유자와 호출 순서를 설명한다. 게임 규칙은 [게임 기획](GameDesign.md), 명칭은 [용어 사전](Glossary.md), 새 코드의 작성 기준은 [개발 가이드라인](Development.md)을 참고한다.

**현재는 타이쿤, 오펜스, 디펜스를 각각 독립 실행한다.** 타이틀의 새 게임과 이어하기는 로그를 출력하는 단계다. 콘텐츠를 확인하려면 해당 씬을 직접 실행한다. 수정할 위치를 찾을 때는 [기능별 코드 탐색](#11-기능별-코드-탐색)부터 확인한다.

## 1. 프로젝트 구성과 시작

[project.godot](../project.godot)은 Godot 4.7, Forward Plus, [TitleScene.tscn](../scene/TitleScene.tscn)을 지정한다. 게임 로직은 GDScript로 작성한다.

| 위치 | 역할 |
| --- | --- |
| [scene/](../scene/) | 게임 진입 씬과 화면별 연결 스크립트, 내비게이션 베이크 씬 |
| [scripts/](../scripts/) | 콘텐츠별 로직과 공통 연산, 데이터, 진행 상태, 저장 변환, 길찾기 |
| [unit/](../unit/) | 유닛 씬과 타입, 능력치, 명령, 행동 상태, 이동과 전장 표시 |
| [data/](../data/) | 게임 테이블, 변환 도구, 캠페인·시설·이벤트 리소스 |
| [maps/](../maps/) · [assets/](../assets/) | 맵 이미지와 베이크 결과, 전투 및 UI 이미지 등 |
| [ui/](../ui/) · [localization/](../localization/) | 테마와 화면 구성 요소, 번역 자료 |
| [editor/](../editor/) · [benchmark/](../benchmark/) | 맵 제작, 테스트 플레이, 검사와 성능 측정 |
| [docs/](./) | 공통 기획, 개발 기준과 시스템별 문서 |

### Autoload와 진입 씬

프로젝트 설정의 Autoload 등록 순서는 다음과 같다. 콘텐츠 씬을 직접 실행할 때도 같은 전역 객체를 사용한다.

1. [GameDataManager](../scripts/data/GameDataManager.gd)의 `_ready()`가 `Initialize()`를 호출해 테이블을 로딩하고 참조를 검사한다.
2. [GameState](../scripts/GameState.gd)의 `_ready()`는 진행 상태가 하나라도 없으면 `StartNewGame()`으로 상태와 초기 시설을 생성한다. 타이틀 버튼을 누르기 전에 이미 상태가 만들어진다.
3. [ThemeManager](../ui/theme/ThemeManager.gd)는 `SetLanguage()` 호출 시 로케일과 프로젝트 테마의 기본 폰트를 바꾼다.

| 실행할 씬 | 처음 확인할 스크립트와 동작 |
| --- | --- |
| [TitleScene](../scene/TitleScene.tscn) | [TitleScene.gd](../scene/TitleScene.gd)가 `BasicButton.action_pressed`를 메뉴 동작에 연결한다. |
| [TycoonScene](../scene/TycoonScene.tscn) | [TycoonScene.gd](../scene/TycoonScene.gd)가 진행 상태와 카탈로그를 컨트롤러에 전달한다. |
| [OffenseScene](../scene/OffenseScene.tscn) | [OffenseScene.gd](../scene/OffenseScene.gd)가 전장 범위, 카메라와 미니맵 명령을 연결한다. |
| [DefenseScene](../scene/DefenseScene.tscn) | [DefenseScene.gd](../scene/DefenseScene.gd)가 지휘소, 배치 흐름과 전투 UI를 준비한다. |

## 2. 게임 데이터와 진행 상태

### 정적 데이터

제작 단계에서 Manifest에 등록한 ODS를 CSV로 변환한다. 경로와 변환 규칙은 [데이터 파이프라인](gameDataPipeline/README.md)과 [변환 도구](../data/convertTools/README.md)에 있다. 아래 화살표는 [게임 CSV](../data/gameData/)를 읽어 콘텐츠에 전달하는 방향이다.

```mermaid
flowchart LR
    CSV["게임 CSV"] --> Rows["CSVLoader · 행 읽기"]
    Rows --> Types["GameDataLoader · 타입 변환과 객체 생성"]
    Types --> Index["GameDataManager · 색인과 참조 검사"]
    Index --> Unit["캐릭터 정의 조회"]
    Index --> Defense["용병·버프·웨이브 조회"]
```

- [CSVLoader.Load()](../scripts/data/CSVLoader.gd)는 헤더와 값의 공백을 정리하고 열 개수를 확인해 행별 Dictionary를 반환한다.
- [GameDataLoader](../scripts/data/GameDataLoader.gd)는 테이블별 필드, 범위, 중복 키 등을 검사하고 [데이터 클래스](../scripts/data/types/)의 인스턴스를 만든다. 스폰 예약은 사이클별로 묶어 시간순으로 정렬한다.
- `GameDataManager._LoadGameData()`가 로더를 호출하고 색인을 구성한다. `_ValidateGameData()`는 버프의 용병 키와 스폰 대상의 캐릭터 키·적 유형을 검사한다. 현재 참조 검사에 실패해도 오류를 출력한 뒤 초기화 완료로 표시한다. 초기화 플래그만으로 데이터 유효성을 판단할 수 없다.

[캐릭터 테이블](../data/gameData/character/CharacterTable.csv)의 `characterKey`는 전투 정의를 찾는 키다. [용병 테이블](../data/gameData/mercenary/MercenaryTable.csv)의 같은 이름 필드는 용병 이미지 경로 구성에 쓰인다. [용병 버프](../data/gameData/mercenary/MercenaryBuffTable.csv)는 `mercenaryKey`로 조회한다.

### 진행 상태와 저장 변환

`GameState`가 보유한 네 객체를 타이쿤이 참조한다. `StartNewGame()`과 `LoadGame()`은 이 참조를 교체한다.

| 상태 | 보유 정보 |
| --- | --- |
| [CampaignState](../scripts/tycoon/state/CampaignState.gd) | 사이클, 현재 턴과 제한, 페이즈, 해금 지역 |
| [SettlementState](../scripts/tycoon/state/SettlementState.gd) | 마을 자원, 인구, 안정도, 시설과 건설 작업 |
| [StoryState](../scripts/tycoon/state/StoryState.gd) | 이야기 플래그와 획득 정보 |
| [EventState](../scripts/storyevent/EventState.gd) | 활성 이벤트, 대기열과 일회성 발생 기록 |

[GameSaveMapper](../scripts/save/GameSaveMapper.gd)가 진행 상태와 [저장 데이터](../scripts/save/data/) 사이를 변환한다. 타이틀에서 저장 파일을 읽어 이 상태를 복원하는 흐름은 아직 연결되지 않았다.

## 3. 타이쿤

`TycoonScene._ready()`는 [TycoonController](../scripts/tycoon/TycoonController.gd)를 자식으로 생성한다. `Setup()`에서 네 상태와 [시설 카탈로그](../data/facility/facility_catalog.tres), [이벤트 카탈로그](../data/event/event_catalog.tres)를 받고 [타이쿤 시스템](../scripts/tycoon/system/)과 이벤트 처리 객체를 생성한다. 두 카탈로그는 씬 스크립트에서 미리 읽는 TRES다.

씬은 컨트롤러와 UI의 시그널을 연결한 뒤 활성 이벤트가 있으면 다시 표시한다. 새 진행이라면 `StartCycle()`을 호출한다. [TurnSystem](../scripts/tycoon/system/TurnSystem.gd)이 턴 번호와 마지막 턴을 관리하고, `TycoonController._ProcessTurnStart()`가 다음 순서를 조율한다.

1. [TurnContext](../scripts/tycoon/state/TurnContext.gd)를 만들고 `StatSystem`으로 완공된 시설의 효과를 집계한다.
2. `ProductionSystem`이 생산량을 더하고 `PopulationSystem`이 식량을 소비한다. `StabilitySystem`이 부족분을 반영하면 `PopulationSystem`이 인구 변화를 계산한다.
3. `ConstructionSystem`이 건설·업그레이드를 진행하고 시설 효과를 다시 집계한다. 이번 턴에 끝난 건설은 이미 처리한 생산량에 소급되지 않는다.
4. [EventSystem](../scripts/storyevent/system/EventSystem.gd)이 조건과 확률을 검사한다. 컨트롤러가 발생한 이벤트를 활성화하거나 대기열에 넣는다.

[TycoonHUD](../ui/tycoon/TycoonHUD.gd)의 턴 종료 요청은 씬을 거쳐 `EndTurn()`으로 전달된다. [EventPopup](../ui/event/EventPopup.gd)의 선택은 `ResolveActiveEvent()`와 [EventResolutionSystem](../scripts/storyevent/system/EventResolutionSystem.gd)을 거쳐 상태에 반영된다. 결과 화면에서 계속하면 다음 대기 이벤트를 확인한다.

시설을 추적할 때는 [FacilityData](../scripts/tycoon/data/FacilityData.gd)의 레벨·효과 정의와 [FacilityState](../scripts/tycoon/state/FacilityState.gd)의 현재 레벨·건설 상태를 구분한다. 비용과 착공은 [FacilitySystem](../scripts/tycoon/system/FacilitySystem.gd), 완료는 [ConstructionSystem](../scripts/tycoon/system/ConstructionSystem.gd)이 맡는다.

## 4. 오펜스

[OffenseSceneManager](../scripts/OffenseStage/OffenseSceneManager.gd)는 `_ready()`에서 물리 처리를 끄고 `NavigationService`와 `UnitRuntime`을 준비한다. `_registerExistingUnits()`가 `UnitRoot` 아래의 유닛을 등록한 뒤 물리 처리를 켠다. 부모 씬은 자식 매니저가 준비한 월드 범위를 카메라에 적용한다.

- **입력**은 [SelectController](../unit/SelectController.gd)와 [CommandController](../unit/CommandController.gd)에서 추적한다. 우클릭 대상에 따라 이동·추종·공격을 요청한다. 미니맵 이동도 `CommandController.IssueMoveCommand()`를 거친다.
- **전투**는 `UnitRuntime.Initialize(..., true)`로 FSM의 전투 판단을 켠다. [UnitFSM](../unit/FSM/UnitFSM.gd)이 명령과 표적을 판단하고 [AttackState](../unit/FSM/AttackState.gd)가 타격 시점에 `CommitAttack()`을 호출한다. 스킬 슬롯과 효과 연결 지점은 `SetSkillSlot()`과 `skill_effect_committed`다.
- **물리 갱신**마다 매니저가 이전 틱에 예약된 제거 요청을 처리한 뒤 `UnitRuntime.Simulate()`를 호출한다. 매니저는 런타임 등록을 해제하고 노드를 삭제 예약한다. `_exit_tree()`에서는 시스템을 정리한다.

기본 씬에 미리 배치된 아군은 이동용이며 `UnitFactory.Create()`를 통한 전투 능력치 설정을 거치지 않는다. 개별 스킬 등록과 외부 시야·표적 평가 콜백은 이 씬에 연결돼 있지 않다. [FSM 인수인계](UnitFSM_Handoff.md)는 목표 동작을 확인할 때 참고한다. 공격 이동 중 교전 판단은 `UnitFSM.PrepareMoveOrder()`와 `NotifyMoveFinished()`에서 추적한다. `MoveState.Action()`은 비어 있다.

## 5. 디펜스

### 씬 초기화와 배치

외부 맵으로 실행할 때는 `DefenseScene` 인스턴스의 `Initialize(startData)`를 **씬 트리에 추가하기 전에** 호출한다. 자식 [DefenseSceneManager](../scripts/defense/DefenseSceneManager.gd)의 `_ready()`가 부모보다 먼저 실행된다. 에디터의 배치 검사도 트리 진입 전에 `PrepareNavigation()`을 호출해 서비스를 캐시하므로 검사 전에 맵을 주입한다. 입력 없이 직접 실행하면 부모가 [DefenseStartData.CreateStandalone()](../scripts/gameflow/defense/DefenseStartData.gd)으로 독립 실행 값을 만든다.

1. 매니저가 `PrepareNavigation()`과 `UnitRuntime.Initialize()`를 호출한다. [DefenseRuntimeFactory](../scripts/defense/runtime/DefenseRuntimeFactory.gd)가 배치·생성·표적·전투·제거 객체를 구성하고 스폰과 초기 추격, 등록 해제와 표적 정리를 연결한다. 매니저는 사망, 지휘소 파괴, 등장 요청을 구독한다.
2. 부모 씬이 지휘소를 생성·연결하고 [DefenseDeploymentFlowController](../scripts/defense/controllers/DefenseDeploymentFlowController.gd)로 배치 격자를 만든다. 매니저의 `Initialize(startData)`가 인구, 설치물 수량, 용병, 웨이브를 준비한다.
3. [배치 단계](../scripts/defense/controllers/deployment/)에서 타워 → 병기·함정 → 용병 순으로 입력을 처리한다. 전투 준비 시 유닛 등록과 [용병 버프](../scripts/defense/DefenseMercenaryBuffService.gd) 적용을 마치고 전투를 시작한다.

기본 전투는 `GetDefenseSpawnData(cycle)`로 [스폰 테이블](../data/gameData/defense/DefenseSpawnTable.csv)을 조회한다. 제작 맵은 [DefenseBattleMapData](../scripts/gameflow/defense/DefenseBattleMapData.gd)의 `waves`를 사용하고 `ValidateScale()`로 빈 목록과 규모를 검사한다. 기본 경로에서는 누락된 사이클이 빈 목록으로 반환된다. 이 경우 스폰이 완료된 것으로 처리돼 생존 적이 없으면 승리할 수 있다.

### 전투와 종료

`DefenseSceneManager._physics_process()`가 한 틱의 순서를 정한다. 아래는 전투가 정상 진행되는 경로다.

```mermaid
flowchart TD
    Spawn["DefenseSpawnManager.Update · 등장 예약 처리"] --> Sim["UnitRuntime.Simulate · 행동과 이동"]
    Sim --> Target["DefenseTargetingManager.Update · 표적과 공격 상태"]
    Target --> Attack["DefenseCombatManager.Update · 공격 예약"]
    Attack --> Flush["FlushAttacks · 피해 반영"]
    Flush --> Defeat{"패배 예약이 있는가?"}
    Defeat -->|예| End["전투 종료"]
    Defeat -->|아니요| Win{"스폰 완료 및 생존 적 0인가?"}
    Win -->|예| End
    Win -->|아니요| Next["다음 물리 틱 대기"]
```

[DefenseSpawnManager](../scripts/defense/managers/DefenseSpawnManager.gd)의 `EnemySpawnBatchRequested`를 매니저가 받아 [DefenseSpawnController](../scripts/defense/controllers/DefenseSpawnController.gd)에 생성을 요청한다. [DefenseTargetingManager](../scripts/defense/managers/DefenseTargetingManager.gd)는 [표적 선택기와 적 정책](../scripts/defense/ai/)을 사용한다. [DefenseCombatManager](../scripts/defense/managers/DefenseCombatManager.gd)는 공격 간격을 틱으로 세고 [AttackBuffer](../scripts/defense/combat/AttackBuffer.gd)에 모은 공격의 피해량을 대상별로 합산해 적용한다.

`_FinishDefense()`는 [DefenseResult](../scripts/gameflow/defense/DefenseResult.gd)를 만든 뒤 전투 객체를 정리하고 매니저의 `DefenseFinished`를 보낸다. 씬은 결과 UI를 표시하고 사용자가 확인한 뒤 씬의 `DefenseFinished`를 외부로 보낸다.

### 기획과 구분할 현재 동작

- [CanConfirmAssignment()](../scripts/defense/managers/DefenseMercenaryAssignmentManager.gd)는 지휘소에 용병이 있고 주인공이 배치됐는지 검사한다. [배치 기획](GameDesign.md#전장과-배치)대로 주인공 한 명이 지휘소에서 두 조건을 모두 충족할 수 있다.
- [DefenseSceneManager](../scripts/defense/DefenseSceneManager.gd)는 [디펜스 패배 조건](GameDesign.md#전투-판정과-손실)에 따라 주인공이 배치된 타워가 괴멸하면 `_OnCharacterDied()`에서 패배를 예약한다. `_OnCPDestroyed()`는 지휘소 버프를 제거하고 주인공이 지휘소에 있을 때만 패배를 예약한다.
- [Tower](../unit/types/scripts/Tower.gd)는 피격 후 생존 인원을 줄이고 공격력에 반영한다. 최대 체력 계산은 최초 동원 인원을 사용한다. [전투 판정과 손실](GameDesign.md#전투-판정과-손실)의 생존 인원 기준 상한과 차이가 있다.
- 위 그림의 동시 승패 처리 순서는 현재 코드 기준이다. 기획상 우선순위는 미정이다.

## 6. 공통 유닛과 전투 처리

두 전투 씬은 각각 [UnitRuntime](../unit/UnitRuntime.gd)을 생성한다. `Initialize()`가 생성하는 [UnitManager](../scripts/OffenseStage/UnitManager.gd)와 [StageSnapshot](../scripts/OffenseStage/StageSnapshot.gd)은 `scripts/OffenseStage/`에 있지만 디펜스에서도 사용한다.

| 처리 | 추적할 객체와 책임 |
| --- | --- |
| 생성 | [UnitFactory](../unit/UnitFactory.gd)가 캐릭터 유형에 맞는 씬을 생성하고 [Unit.ConfigureCharacter()](../unit/types/scripts/Unit.gd)로 진영과 기본 능력치를 설정한다. 기본값과 [추가 능력치](../unit/Stats/BonusStats.gd)를 구분한다. |
| 등록 | `UnitRuntime.RegisterUnit()`이 이동 에이전트, 전장 위치·반폭, 유닛 참조를 같은 `unitId`로 등록한다. `Unit`이 FSM에 런타임과 전투 판단 여부를 전달한다. |
| 상태 전환 | `UnitFSM.Tick()`에서 [상태별](../unit/FSM/) `Exit()`, `Enter()`와 `Action()`을 처리한다. 행동이 바뀌어도 `activeOrder`가 유지될 수 있다. |
| 제거 | `UnregisterUnit()`은 시뮬레이션 등록을 해제한다. 디펜스는 [DefenseUnitLifecycle](../scripts/defense/battle/DefenseUnitLifecycle.gd)과 [제거 서비스](../scripts/defense/DefenseCharacterRemovalService.gd)를 통해 적 풀 반환과 다른 유닛 제거를 구분한다. |

### 한 틱의 공통 실행 순서

```mermaid
flowchart TD
    FSM["UnitFSM.Tick · ID 순서"] --> Effects["예약한 스킬 효과와 체력 변화 반영"]
    Effects --> Orders["이동 가능 여부 확인과 목적지별 요청 처리"]
    Orders --> Move["MovementSimulator.SimulateTick"]
    Move --> Sync["UnitManager.SyncPositions"]
    Sync --> Done["이동 완료를 FSM에 통지"]
```

이 그림은 `UnitRuntime.Simulate()`의 정상 실행 경로를 보여 준다. 두 콘텐츠의 공격과 피해를 추적할 때는 `drivesCombat`을 먼저 확인한다.

| 구분 | 오펜스 | 디펜스 |
| --- | --- | --- |
| 전투 판단 | `true`. FSM이 표적을 평가하고 공격을 진행한다. | 기본값 `false`. 전용 매니저가 표적과 공격 진입을 결정한다. |
| 피해 적용 | `QueueHealthChange()`로 모은 체력 변화를 공통 시뮬레이션 안에서 합산한다. | 공통 시뮬레이션 후 `FlushAttacks()`에서 공격을 처리한다. |
| 이동 요청 | 선택 유닛의 FSM에 명령을 제출하고 런타임이 이동 요청을 모은다. | 적 집단 추격은 `IssueChaseGroupTarget()`에서 런타임에 경로를 요청하고 FSM에 추격 대상을 전달한다. |

공통 명령이나 상태 전환을 변경할 때는 오펜스의 입력 경로와 디펜스의 추격·공격 경로를 함께 확인한다. `CommandController.IssueMoveCommand()`의 성공 반환값은 수락한 유닛 수이고, `UnitRuntime.IssueMoveCommand()`의 성공 반환값은 명령 ID다.

## 7. 내비게이션과 이동

- **베이크** — [NavigationBakeScene](../scene/NavigationBakeScene.tscn)의 버튼에서 [NavigationBaker](../maps/navigation/NavigationBaker.gd)를 호출한다. [NavigationData](../maps/navigation/NavigationData.gd)에 장애물, 영역, 포털과 유닛 반폭별 이동 정보를 담는다. 내장 맵은 [maps/](../maps/)의 `.res`를 참조한다.
- **공간 질의** — [NavigationService](../scripts/navigation/NavigationService.gd)가 맵 데이터를 준비한다. 정적 배치와 선분 통과는 [NavigationStaticQuery](../scripts/navigation/NavigationStaticQuery.gd), 영역 조회는 [NavigationRegionQuery](../scripts/navigation/NavigationRegionQuery.gd)에서 추적한다.
- **경로 생성** — `FindPath()`는 지정한 목적지의 배치 가능 여부와 직선 통과를 먼저 검사한다. 필요에 따라 [영역 내부 탐색](../scripts/navigation/NavigationLocalPathfinder.gd), [계층 탐색](../scripts/navigation/NavigationHierarchicalPathfinder.gd), [전체 격자 탐색](../scripts/navigation/NavigationGridPathfinder.gd)을 사용한다. 도착점이 출발점과 같은 경우에도 빈 경로가 반환된다.
- **이동 명령** — [MoveCommandProcessor.Process()](../unit/MoveCommandProcessor.gd)가 `GetNearestReachablePoint()`로 목적지를 보정한 뒤 `BuildPaths()`로 집단 경로를 요청한다. `FindPath()` 자체는 목적지를 보정하지 않는다.
- **경로 추종** — [MovementAgent](../unit/MovementAgent.gd)가 [PathFollower](../unit/PathFollower.gd)에서 이동할 지점을 얻는다. [MovementSimulator](../unit/MovementSimulator.gd)는 [회피·충돌·도착 처리](../unit/Movement/)와 위치 확정을 조율한다. `PathFollower`의 내비게이션 참조는 정적이므로 씬 종료 시 두 매니저의 해제 경로도 확인한다.

## 8. 공통 기능과 UI

[Math](../scripts/common/Math.gd)는 정수 비율, 거리·교차 판정, 피해량 계산을 제공한다. [Grid](../scripts/common/Grid.gd)는 셀 범위와 선형 인덱스 변환을 담당한다. [IntHeap](../scripts/common/dataStructures/IntHeap.gd)의 정수 힙 연산을 [NavigationPathHeap](../scripts/navigation/NavigationPathHeap.gd)이 길찾기 비교 기준과 함께 사용한다. 연산 단위와 작성 규칙은 [개발 가이드라인](Development.md)에 있다.

[공통 UI](../ui/common/)에는 버튼, 양피지 컴포넌트와 미니맵이 있다. 두 전투 씬은 [WorldCamera2D](../scripts/common/camera/WorldCamera2D.gd)와 [MinimapView](../ui/common/minimap/MinimapView.gd)를 사용한다. [디펜스 UI](../ui/defense/)는 배치·전투 HUD·결과를 나누고, 오펜스 명령 패널은 [unit/CommandPanel.gd](../unit/CommandPanel.gd)에 있다.

프로젝트의 [공통 테마](../ui/theme/ui.tres)와 [번역 원본](../localization/ui.csv)을 확인한다. 타이틀에서 언어를 바꾸면 [BasicButton](../ui/common/buttons/BasicButton.gd)이 번역 변경 알림을 받고 `tr(textKey)`로 표시를 갱신한다. 콘텐츠별 HUD에는 직접 작성한 문자열도 있다. 스타일 적용 범위는 [UI 규칙](../ui/README.md)을 따른다.

## 9. 맵 에디터와 검증 환경

[Editor.tscn](../editor/Editor.tscn)을 직접 실행한다. [Editor.gd](../editor/Editor.gd)는 메뉴, 콘텐츠 전환, 변경 확인과 시나리오 목록을 관리한다. [DefenseEditor](../editor/defense/DefenseEditor.gd)가 [맵 편집 화면](../editor/defense/DefenseMapEditor.gd)과 저장·베이크·실행을 연결한다.

| 작업 | 데이터와 처리 경로 |
| --- | --- |
| 맵 편집과 저장 | [DefenseMapData](../editor/defense/DefenseMapData.gd)에 지휘소, 스폰 지점과 웨이브를 보관한다. [DefenseMapFile](../editor/defense/DefenseMapFile.gd)이 `map.json`을 읽고 쓴다. [DefenseTerrain](../editor/defense/DefenseTerrain.gd)이 이미지와 베이크 결과를 관리한다. |
| 시나리오 | [ScenarioFile](../editor/ScenarioFile.gd)이 `scenario.json`의 설정과 순서가 있는 맵 목록을 [ScenarioData](../editor/ScenarioData.gd)로 복원한다. 현재 맵과 시나리오는 각각 저장한다. |
| 테스트 플레이 | [DefensePlaytestController](../editor/defense/DefensePlaytestController.gd)가 [검증기](../editor/defense/DefensePlaytestValidator.gd)로 편집 값을 전투 입력으로 구성하고 실제 디펜스 씬을 띄운다. 종료 시 전투 씬을 해제한 뒤 시간 설정, 일시 정지, 카메라와 화면 변환을 복원한다. |

현재 편집 대상은 디펜스 맵이다. `includeTycoon`은 시나리오 설정으로 저장된다. 전체 캠페인과 유즈맵의 제작·플레이는 장기 목표다. 조작과 저장 규약은 [에디터 안내](../editor/Editor.md)를 참고한다.

[NavigationBenchmark.tscn](../benchmark/NavigationBenchmark.tscn)은 경로 탐색과 유닛 이동 사례를 선택해 측정하는 진입점이다. [benchmark/tests/](../benchmark/tests/)에는 힙, 전투, 사용자 지형, 에디터 전환과 저장·복원 검사 등이 있다. 조건과 결과 해석은 [디펜스 테스트 플레이](../benchmark/tests/DefensePlaytest.md), [지형 회귀 검사](../benchmark/tests/DefenseTerrainCheck.md), [지형 통합 검증](../benchmark/tests/DefenseTerrainSuite.md)을 참고한다.

## 10. 콘텐츠 전환과 결과 전달 · 개발 보류

[GameFlowController](../scripts/gameflow/GameFlowController.gd)에는 사이클 조회, 전투 요청 전달, 결과 제출과 다음 진행 판정이 있다. [DefenseBridge](../scripts/gameflow/defense/DefenseBridge.gd)는 인구 등을 전투 입력으로 구성한다. 결과 반영 함수는 사망 인구만 차감하며 안정도는 변경하지 않는다. [OffenseBridge](../scripts/gameflow/offense/OffenseBridge.gd)는 출정 지역과 턴 정보를 담고 보상·정보·지역 해금을 반영한다.

`TycoonController.RequestOffense()`는 출발 시점의 데이터를 만든 뒤 소모 턴만큼 생산과 건설 등을 처리하고 이벤트를 대기열에 넣은 후 출정을 요청한다. `EndTurn()`은 마지막 턴에 디펜스를 요청한다. `TycoonScene`의 두 요청 처리기는 화면 상태만 갱신한다. 씬 전환과 `GameFlowController`의 결과 제출 호출은 연결되지 않았다.

[캠페인 리소스](../data/campaign/campaign_data.tres)는 사이클을 내부에 정의하며 [개별 사이클 파일](../data/campaign/cycles/)을 참조하지 않는다. 타이쿤 단독 실행의 첫 턴 제한도 씬에서 직접 전달한다.

## 11. 기능별 코드 탐색

| 작업 | 우선 확인할 파일 및 시스템 |
| --- | --- |
| 캐릭터 유형·능력치 추가 | [데이터 제작](gameDataPipeline/README.md) → [GameDataLoader](../scripts/data/GameDataLoader.gd) → [CharacterType](../scripts/common/CharacterType.gd) · [CharacterStats](../unit/Stats/CharacterStats.gd) → `UnitFactory` |
| 웨이브 추가 | 기본 전투는 [스폰 테이블](../data/gameData/defense/DefenseSpawnTable.csv)의 ODS 원본, 제작 맵은 [WavePanel](../editor/defense/WavePanel.gd)에서 편집한다. `DefenseSceneManager.Initialize()`가 입력을 선택하고 `DefenseSpawnManager.Update()`가 예약을 처리한다. |
| 디펜스 병과 추가 | [캐릭터 테이블](../data/gameData/character/CharacterTable.csv)의 `TOWER` 행을 [타워 배치 단계](../scripts/defense/controllers/deployment/DefenseTowerDeploymentPhase.gd)의 `Enter()`에서 `GetCharacterDataByType()`으로 조회해 버튼을 구성한다. |
| 타워 배치와 동원 인원 변경 | [타워 배치 단계](../scripts/defense/controllers/deployment/DefenseTowerDeploymentPhase.gd) → [배치 컨트롤러](../scripts/defense/controllers/DefenseDeploymentController.gd) → [타워 관리](../scripts/defense/managers/DefenseTowerManager.gd) |
| 용병 보너스와 지휘소 파괴 확인 | `DefenseMercenaryAssignmentManager` → `DefenseMercenaryBuffService` → `DefenseSceneManager._OnCPDestroyed()` |
| 공통 피해량 변경 | [Unit](../unit/types/scripts/Unit.gd)과 `Tower`의 `CalculateDamageAgainstDefense()` → `Math.CalculateDamage()`. 적용은 오펜스의 `QueueHealthChange()`와 디펜스의 [DefenseBattleFacade](../scripts/defense/battle/DefenseBattleFacade.gd)를 함께 확인 |
| 유닛 이동·도착 변경 | `CommandController` → `UnitFSM` → `UnitRuntime.Simulate()` → `MovementSimulator` → [도착 판정](../unit/Movement/MovementArrivalResolver.gd) |
| 목적지·경로 문제 추적 | `MoveCommandProcessor.Process()` → `NavigationService.BuildPaths()`와 `FindPath()` → `PathFollower` |
| 기능 시설 추가 | [시설 카탈로그](../data/facility/facility_catalog.tres)와 `FacilityData.baseData` → `FacilitySystem.RequestBuild()`의 중복·그룹 제한 → [FacilityInteractionSystem](../scripts/tycoon/system/FacilityInteractionSystem.gd)의 `interactionId` 조회 |
| 생산 시설의 효과 확인 | [시설 정의](../data/facility/definitions/) → `FacilityCatalog` → [StatSystem](../scripts/tycoon/system/StatSystem.gd) → [ProductionSystem](../scripts/tycoon/system/ProductionSystem.gd) |
| 이벤트 조건·선택 결과 확인 | [이벤트 정의](../data/event/definitions/) → `EventSystem` → `TycoonController`와 `EventPopup` → `EventResolutionSystem` |
| UI 스타일·언어 변경 | [UI 규칙](../ui/README.md) → `ui/theme/` · `ui/common/` → 해당 화면과 `localization/ui.csv` |
| 에디터 화면 추가 | [콘텐츠 화면 연결](../editor/Editor.md#콘텐츠-화면-연결) → `Editor.RequestContent()`와 기존 `DefenseEditor`의 진입·저장 동작 |
| 맵 제작·전투 복귀 확인 | [에디터 안내](../editor/Editor.md) → `DefenseEditor` → `DefensePlaytestController`와 `DefenseScene` |
