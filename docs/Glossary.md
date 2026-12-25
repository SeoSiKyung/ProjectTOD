# Project TOD 공통 용어 사전

게임 안에서 쓰는 명칭은 [게임 기획](GameDesign.md)을 따른다. 영문 열은 코드와 자료를 찾기 위한 대응어다. 기획상의 명칭만으로 구현 여부를 판단하지 않는다. 공식 영문명이 확인되지 않은 고유 명칭은 `—`로 표시한다. 실제 호출 관계는 [아키텍처](Architecture.md)를 참고한다.

## 1. 게임 진행

| 한글 명칭 | 영문 명칭 | 정의 | 비고 |
| --- | --- | --- | --- |
| 캠페인 | Campaign | 여러 사이클로 이어지는 게임 진행 전체 | 구성은 [CampaignData](../scripts/gameflow/CampaignData.gd), 현재 진행은 [CampaignState](../scripts/tycoon/state/CampaignState.gd) |
| 사이클 | Cycle | 마을에서 주어진 턴을 사용하고 마지막에 디펜스를 치르는 단위 | `cycle`은 현재 번호, `cycleTurnLimit`은 해당 사이클의 턴 제한 |
| 턴 | Turn | 생산과 건설 등 마을의 시간이 진행되는 단위 | `currentTurn`은 현재 턴 번호. 출정도 턴을 소비한다. |
| 페이즈 | Phase | 진행 중인 콘텐츠 또는 그 안의 처리 단계 | `CampaignState.Phase`와 `DefenseSceneManager.DefensePhase`는 범위가 다르다. |
| 타이쿤 | Tycoon | 마을을 경영하고 다음 방어전을 준비하는 콘텐츠 | 시설 건설, 인구 관리, 이벤트 등 |
| 오펜스 | Offense | 타이쿤 도중 선택하는 출정과 소규모 실시간 전술 전투 | 출정별 목표와 보상은 미정 |
| 디펜스 | Defense | 사이클 끝에 마을로 오는 적을 막는 방어전 | 배치와 전투를 포함한다. |
| 전장 | Stage | 유닛이 배치되고 이동하는 전투 공간을 가리키는 코드 문맥 | `StageSnapshot`의 Stage를 사이클이나 턴으로 해석하지 않는다. |

## 2. 인물과 전투 객체

| 한글 명칭 | 영문 명칭 | 정의 | 비고 |
| --- | --- | --- | --- |
| 캐릭터 | Character | 전투 객체의 종류와 기본 능력치를 정의하는 단위 | [CharacterData](../scripts/data/types/CharacterData.gd)의 `characterKey`로 정의를 조회한다. |
| 유닛 | Unit | 전장에 존재하며 위치와 현재 체력 등을 갖는 개별 객체 | [Unit](../unit/types/scripts/Unit.gd)의 `unitId`는 전투 중 개체를 식별한다. |
| 용병 | Mercenary | 영입할 수 있는 인물. 기획상 출정 스킬과 디펜스 배치 보너스를 제공한다. | [MercenaryData](../scripts/data/types/MercenaryData.gd)의 `mercenaryKey`로 용병을 구분한다. |
| 주인공 용병 | Hero | 플레이어인 왕실 조사관과 동일한 인물 | `isHero`는 이 용병을 표시한다. |
| 용사 아르덴 | — | 왕국의 역사에 등장하는 용사 | 현재의 왕실 조사관과 다른 인물이다. |
| 진영 | Faction | 전투에서 피아를 구분하는 값 | [CharacterType.GetFaction()](../scripts/common/CharacterType.gd)에서 유형을 진영에 대응시킨다. |
| 아군 | Ally | 아군 진영 전체 또는 그중 `ALLY` 유형의 유닛 | 타워와 지휘소도 아군 진영에 속한다. |
| 적 | Enemy | 아군과 교전하는 적 진영의 유닛 | 디펜스 스폰 대상은 `CharacterType.ENEMY`다. |
| 타워 | Tower | 여러 병사로 구성된 디펜스 전투 단위 | [Tower](../unit/types/scripts/Tower.gd) 하나가 유닛 하나다. 병사 수는 별도로 센다. |
| 지휘소 | Command Post | 마을의 기본 시설이자 디펜스에서 용병을 배치하는 전투 객체 | 시설 ID는 `command_post`, 전투 클래스는 [CommandPost](../unit/types/scripts/CommandPost.gd), 약칭은 CP |
| 병기 | Machine | 전장에 설치해 공격하는 장비 | `MACHINE`. 자동 석궁, 대포 등 |
| 함정 | Trap | 발동 조건에 따라 작동하는 설치물 | `TRAP`. 발동 방식은 `triggerId`로 구분한다. |

## 3. 배치와 전투

| 한글 명칭 | 영문 명칭 | 정의 | 비고 |
| --- | --- | --- | --- |
| 동원 | Recruitment | 마을 인구 일부를 타워의 병력으로 구성하는 일 | `recruitRatio`는 동원 비율, `recruitedPopulation`은 실제 동원 인원 |
| 배치 | Deployment | 격자에 타워, 병기, 함정을 놓는 과정 | `DefenseDeploymentGrid`의 셀을 사용한다. |
| 용병 배치 | Assignment | 용병을 타워 또는 지휘소에 연결하는 과정 | 주인공을 지휘소에 배치하면 [주인공과 지휘소의 배치 요건](GameDesign.md#전장과-배치)을 모두 충족한다. [배치 판정](Architecture.md#기획과-구분할-현재-동작) 참고 |
| 병력 손실 | Dead Population | 동원 인원 중 전투에서 사망한 병사 수 | [DefenseResult](../scripts/gameflow/defense/DefenseResult.gd)의 `deadPopulation`. [병력 손실 기획](GameDesign.md#전투-판정과-손실)에 따라 마을 인구에서 한 번만 차감한다. 용병의 영구 사망 여부는 미정이다. |
| 스폰 | Spawn | 지정한 시각과 위치에 적을 생성하는 처리 | `spawnPointKey`는 등장 지점을 식별한다. |
| 웨이브 | Wave | 전투에서 적이 언제, 어디에, 얼마나 등장할지 정한 편성 | [DefenseSpawnData](../scripts/data/types/DefenseSpawnData.gd) 한 건은 한 시각·지점·종류의 등장 예약이다. |
| 표적 | Target | 공격이나 스킬의 대상 | `SkillTarget`은 자신, 유닛, 지면 위치, 방향을 구분한다. |
| 인식 거리 | Acquisition Range | 자동으로 표적 후보를 찾는 범위 | `acquisitionRange` |
| 공격 사거리 | Attack Range | 일반 공격을 시작할 수 있는 거리 | `atkRange`. 표적을 찾는 범위와 별도로 판단한다. |
| 공격 | Attack | 표적을 타격하는 행동 | `AttackState` |
| 공격력 | Attack Power | 피해 계산에 사용하는 능력치 | `atk`, `magicAtk` |
| 피해량 | Damage | 공격력과 방어력 등을 반영해 대상에 적용할 값 | `CalculateDamage()`와 `TakeDamage()`에서 계산과 적용을 구분한다. |
| 버프 | Buff | 능력치에 적용하는 추가 효과 | [BonusStats](../unit/Stats/BonusStats.gd)는 고정값과 비율을 관리한다. |
| 스킬 | Skill | 대상, 사거리, 시전과 재사용 대기 규칙을 갖는 능력 | `UnitFSM.SkillConfig`와 실제 효과 처리는 별개다. |
| 명령 | Order / Command | 유닛이 수행할 지시 | `activeOrder`는 유지 중인 지시, `pendingOrder`는 보류된 지시, `MoveCommand`는 경로 처리에 넘기는 이동 요청 |
| 물리 틱 | Physics Tick | 물리 갱신 한 번에 해당하는 시뮬레이션 단위 | `spawnTimeMs`의 밀리초, 화면 렌더링 프레임과 구분한다. |

## 4. 마을과 경제

| 한글 명칭 | 영문 명칭 | 정의 | 비고 |
| --- | --- | --- | --- |
| 마을 | Settlement | 자원, 인구, 시설과 건설 작업을 관리하는 단위 | [SettlementState](../scripts/tycoon/state/SettlementState.gd). 기존 코드 설명에서는 ‘영지’도 쓰인다. |
| 시설 | Facility | 마을에서 건설하거나 사용하는 대상 | [FacilityData](../scripts/tycoon/data/FacilityData.gd). 건물(Building) 관련 로직은 `Facility`로 찾는다. |
| 기능 시설 | Functional Facility | 한 회차에 건설할 수 있는 수가 제한된 시설 분류 | `FacilityData.Category.FUNCTIONAL`. [시설 선택 규칙](GameDesign.md#시설-선택-규칙) 참고 |
| 상업지구 | — | 금화를 생산하는 시설 | 기획상 생산 시설 |
| 방어벽 | — | 마을 방어에 사용하는 방어 시설 | 기획상 방어 시설. 타워와 구분한다. |
| 선술집 | Tavern | 용병이 등장하는 기본 시설 | [tavern.tres](../data/facility/definitions/tavern.tres)의 표시명은 ‘술집’ |
| 거주지 | Residence | 인구 상한을 늘리는 발전 시설 | [residence.tres](../data/facility/definitions/residence.tres)의 표시명은 ‘주거시설’ |
| 자원 | Resource | 금화, 식량, 목재, 석재, 철광석, 마법석 | `gold`, `food`, `wood`, `stone`, `iron`, `magicStone`. Godot의 `Resource`는 데이터 객체 유형이다. |
| 인구 | Population | 마을의 주민 수. 병력 동원의 기준이 된다. | `population`. 생존 병력은 전투 후 일반 인구로 복귀한다. |
| 안정도 | Stability | 마을 인구의 증감 등에 영향을 주는 수치 | `StabilitySystem`에서 식량 부족을 반영한다. |
| 발전수치 | Development | 인구 증가량에 영향을 주는 시설 효과의 합 | `DerivedStats.development` |
| 기술력 | Technology | 기획상 시설 건설 조건에 관여하는 수치 | `DerivedStats.technology` |
| 건설 | Construction | 시설을 새로 짓는 작업 | [ConstructionTask](../scripts/tycoon/state/ConstructionTask.gd)로 진행을 관리한다. |
| 업그레이드 | Upgrade | 기존 시설의 레벨을 높이는 작업 | 건설과 같은 작업 목록에서 종류를 구분한다. |
| 이벤트 | Event | 조건과 확률에 따라 발생하고 선택 결과를 반영하는 사건 | [EventState](../scripts/storyevent/EventState.gd)는 활성·대기·일회성 발생 기록을 구분한다. |
| 정보 | Intel | 사건이나 출정 등을 통해 얻는 단서 | `StoryState`에서 이야기 플래그와 구분한다. |

## 5. 이동과 길찾기

| 한글 명칭 | 영문 명칭 | 정의 | 비고 |
| --- | --- | --- | --- |
| 내비게이션 | Navigation | 지형에서 배치, 통과, 도달 가능 여부와 경로를 제공하는 체계 | [NavigationService](../scripts/navigation/NavigationService.gd) |
| 길찾기 | Pathfinding | 출발점에서 목적지까지 이동 가능한 경로를 찾는 처리 | `FindPath()`. 목적지 보정은 별도 질의다. |
| 격자 | Grid | 공간을 일정한 셀 단위로 나눈 구조 | 디펜스 배치 격자와 길찾기 격자의 좌표계를 구분한다. |
| 셀 | Cell | 격자의 한 칸 | `Vector2i` 셀 좌표와 월드 위치를 구분한다. |
| 점유 크기 | Footprint | 이동과 배치 판정에서 유닛이 차지하는 공간의 크기 | `footprintSize`는 전체 폭, `halfSize`는 반폭 |
| 영역 | Region | 내비게이션에서 지역 경로를 계산하는 공간 단위 | 출정 대상 `regionId`와 별개다. |
| 포털 | Portal | 내비게이션 영역 사이를 연결하는 통로 | `NavigationPortalData` |
| 경유점 | Waypoint | 유닛이 경로를 따라갈 때 거치는 위치 | 경로는 월드 좌표의 배열로 전달된다. |
| 경로 추종기 | PathFollower | 이동하면서 다음에 향할 경로 지점을 관리하는 객체 | [PathFollower](../unit/PathFollower.gd) |
| 대형 | Formation | 집단 경로에서 유닛 사이의 상대 배치를 다루는 개념 | `NavigationService`의 경로 계산 문맥 |
| 베이크 | Bake | 맵에서 이동 가능 영역과 연결 정보를 미리 계산하는 작업 | 결과는 [NavigationData](../maps/navigation/NavigationData.gd)에 담긴다. |

## 6. 공통 시스템

명칭별 책임은 [개발 가이드라인](Development.md#2-디렉터리와-역할)에서 정한다. 아래 예는 코드에서 각 역할을 찾기 위한 것이다.

| 한글 명칭 | 영문 명칭 | 정의 | 비고 |
| --- | --- | --- | --- |
| 씬 매니저 | SceneManager | 씬 안의 시스템 초기화와 실행 순서를 조율하는 객체 | `DefenseSceneManager`, `OffenseSceneManager` |
| 매니저 | Manager | 객체 집합이나 하위 시스템의 상태와 수명을 관리하는 객체 | `UnitManager` |
| 컨트롤러 | Controller | 입력이나 외부 요청을 받아 처리 과정을 제어하는 객체 | `TycoonController`, `CommandController` |
| 시스템 | System | 특정 게임 규칙을 적용하는 처리 단위 | `TurnSystem`, `ConstructionSystem` |
| 서비스 | Service | 다른 객체가 요청하는 기능을 제공하는 객체 | `NavigationService` |
| 런타임 | Runtime | 실행 중인 전투에서 사용하는 객체와 처리의 묶음 | [UnitRuntime](../unit/UnitRuntime.gd)은 공통 시뮬레이션, `DefenseRuntime`은 디펜스 구성 객체를 담는다. |
| 데이터 | Data | 정의 또는 전달에 쓰는 값의 묶음 | `FacilityData`는 시설 정의, `DefenseStartData`는 전투 입력 |
| 상태 | State | 진행에 따라 바뀌는 값 또는 현재 행동 | `FacilityState`는 개별 시설의 진행 상태, `UnitFSM`의 State는 행동 |
| 처리 문맥 | Context | 특정 처리 과정에서 함께 참조하는 정보 | `TurnContext`는 한 턴의 생산량, 식량 부족, 발생 이벤트 등을 담는다. |
| 로더 | Loader | 파일을 읽거나 행을 검증해 데이터 객체로 구성하는 코드 | `CSVLoader`와 `GameDataLoader` |
| 브리지 | Bridge | 콘텐츠 시작 데이터를 만들고 결과를 진행 상태에 반영하는 코드 | `DefenseBridge`, `OffenseBridge`. 연동 개발은 보류 중이다. |

## 7. 맵 에디터

| 한글 명칭 | 영문 명칭 | 정의 | 비고 |
| --- | --- | --- | --- |
| 프로젝트 | Project | 에디터에서 열고 저장하는 제작 작업 단위 | 단독 맵 폴더 또는 시나리오 폴더 |
| 맵 | Map | 한 전장의 지형, 지휘소, 스폰 지점, 웨이브 등을 담은 편집 단위 | [DefenseMapData](../editor/defense/DefenseMapData.gd), `map.json` |
| 시나리오 | Scenario | 이름과 설정, 순서가 있는 맵 목록을 관리하는 제작 단위 | [ScenarioData](../editor/ScenarioData.gd), `scenario.json`. 캠페인 진행 상태와 별개다. |
| 지형 | Terrain | 맵의 배경과 이동 판정에 쓰는 마스크 및 베이크 관련 자료 | [DefenseTerrain](../editor/defense/DefenseTerrain.gd) |
| 테스트 플레이 | Playtest | 편집 중인 맵으로 실제 전투 씬을 실행하고 편집 화면으로 돌아오는 기능 | [에디터 안내](../editor/Editor.md) |
