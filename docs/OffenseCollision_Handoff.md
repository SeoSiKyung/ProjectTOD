# 오펜스 유닛 충돌 처리 인수인계

이 문서는 `eomin-move` 브랜치에서 오펜스 전용 충돌 처리로 전환한 뒤 적용한 성능 개선과 검증 방법을 기록한다. 이전 양보 방식의 배경은 [기존 충돌 처리 인수인계](CollisionResolver_Handoff.md), 명령과 상태 전환은 [유닛 FSM 인수인계](UnitFSM_Handoff.md)를 참고한다.

## 구현 범위와 규칙

- 이동 의도가 있는 유닛은 같은 틱에 모두 직진 가능 여부를 검사한다. 앞 유닛의 예약을 먼저 확정해 뒤 유닛이 바로 빈자리를 사용할 수 있다. 같은 공간을 원하는 유닛끼리는 후보 몸체가 겹치는 공간에 더 가까운 유닛이 먼저 예약한다. 거리가 같으면 유닛 ID가 작은 쪽이 먼저 예약한다.
- 몸체는 `halfSize`로 표현하는 축 정렬 정사각형이다. 이동 구간의 첫 접촉 거리와 최종 위치를 모두 검사한다. 정지, 일시정지, 전투 중 이동 금지 등으로 이동 의도가 없는 유닛은 자리를 유지한다. 한 줄 통로에서 마주 보고 옆 공간도 없으면 양쪽이 대기한다.
- 직진이 막히면 옆으로 비킬 수 있는 위치를 검사한다. 일반 틱에는 24회, 이동 의도가 128기 이상이면 48회까지 처리하고 남은 후보는 다음 틱에 순서를 이어간다. 혼잡 시 진행 방향과 맞는 옆걸음을 우선한다. 기존 경유점으로 가는 직선이 끊길 때는 지형과 유닛을 다시 검사해 안전한 절반 길이의 옆걸음을 우선한다. 유효한 옆걸음 방향을 이어가는 동안 반대 방향의 재검사를 20틱간 유예한다.
- 고정 유닛이 진행을 계속 막으면 해당 장애물 주변의 짧은 우회 경로를 찾는다. 합류점 선택에는 현재 점유를 반영하고, 경로 탐색의 유닛 장애물에는 그 틱에 고정된 유닛만 넣는다. 이동 중인 대열의 간격은 매 틱 예약으로 해결한다.
- 위치·경로·포털 탐색은 [오펜스 충돌 해석기](../unit/Movement/OffenseCollisionResolver.gd)와 [이동 시뮬레이터](../unit/MovementSimulator.gd)가 담당한다. 이동 요청, 목적지 배정, 경로 추종, 도착 판정의 담당 코드는 각각 [CommandController](../unit/CommandController.gd), [MoveCommandProcessor](../unit/MoveCommandProcessor.gd), [PathFollower](../unit/PathFollower.gd), [MovementArrivalResolver](../unit/Movement/MovementArrivalResolver.gd)에 있다.

## 실제 호출 흐름

| 순서 | 위치 | 역할 |
| --- | --- | --- |
| 1 | [OffenseSceneManager](../scripts/OffenseStage/OffenseSceneManager.gd) → [UnitRuntime](../unit/UnitRuntime.gd) | 오펜스 초기화에서 `offenseCollisionEnabled`를 켜고 FSM, 전투, 이동 요청을 처리한다. 디펜스는 기본값으로 기존 [CollisionResolver](../unit/Movement/CollisionResolver.gd)를 사용한다. |
| 2 | [MovementSimulator.SimulateTick](../unit/MovementSimulator.gd) | 스냅샷 멤버십을 검증한 뒤 끊어진 지형 경로를 복구한다. 그 틱에 지형 복구를 수행하지 않은 경우 고정 유닛 우회를 시도한다. 이어서 현재 이동 의도와 시작 위치를 캡처한다. |
| 3 | [OffenseCollisionResolver.Resolve](../unit/Movement/OffenseCollisionResolver.gd) | 반경이 겹칠 수 있는 이웃을 찾아 직진 예약을 모두 처리하고, 남은 요청의 옆 회피를 순환 검사한다. |
| 4 | [MovementSimulator](../unit/MovementSimulator.gd) → [MovementArrivalResolver](../unit/Movement/MovementArrivalResolver.gd) | 예약 위치를 확정하고 도착 판정을 실행한다. 고정 장애물 접촉과 다음 우회 시각을 기록한다. |
| 5 | [UnitRuntime](../unit/UnitRuntime.gd) | 확정 위치를 씬에 동기화하고 이동 완료를 FSM에 알린다. |

충돌 해석기의 후보 그리드는 셀 크기 40으로 매 틱 시작 위치를 담는다. 직진 순서를 정하는 데 쓰며, 실제 충돌 검사에서는 이웃의 최신 예약 위치를 읽는다. 별도의 충돌 점유 인덱스는 크기 32의 중심 셀에 유닛을 등록하고 스폰·제거·텔레포트·재탐색 조회에 사용한다. 화면과 도착 판정은 확정 위치의 스테이지 스냅샷을 사용한다. [StageSnapshot](../scripts/OffenseStage/StageSnapshot.gd) · [MovementCollisionQuery](../unit/Movement/MovementCollisionQuery.gd)

등록·제거·초기화가 있으면 멤버십 버전이 바뀐다. 오펜스에서는 스냅샷 인스턴스와 두 멤버십 버전이 같을 때 검증 결과를 재사용한다. 일반 틱에서는 충돌 레코드도 재사용하며, 진단 스냅샷을 캡처하는 틱은 별도 `CollisionGroup`을 쓴다. 재사용 시 방해물 ID와 양보 상태도 초기화한다. [CollisionGroup](../unit/Movement/CollisionGroup.gd)

## 두 가지 경로 복구

| 구분 | 진입 조건과 처리 | 계측 |
| --- | --- | --- |
| 고정 유닛 우회 | `_TrackBlockedMoves()`에서 동일한 고정 방해물과 경로 버전을 추적한다. 오펜스 첫 시도는 8틱 뒤다. 일반 재시도는 30틱이며, 막힌 합류점·시작점의 근거가 계속 유효한 경우 4틱 뒤에 다시 확인한다. `FindPathAroundUnits()`가 합류 경로를 반환하면 임시 우회로 등록한다. 혼잡한 오펜스에서는 정방향과 역방향을 각각 최대 48개 노드로 제한한다. | `dynamic_requests`, `dynamic_success`, `DYNAMIC_REPATH` |
| 지형 경로 복구 | 옆 회피 등으로 현재 추종 경로에서 유효한 경유점을 잃으면 `_RecoverInvalidPath()`가 기존 이동 목표에 연결되는 경로를 복구한다. 오펜스 복구의 출발점과 목적지 양쪽에서 이미 확보한 포털 그래프 경로의 실제 비용을 상한으로 사용한다. 각 미계산 후보의 비용 하한이 상한보다 확실히 큰 포털 그룹만 건너뛴다. | `static_rebuild_requests`, `static_rebuild_failures`, `STATIC_RECOVERY` |

고정 유닛 우회에서 합류 후보를 잃으면 이전 후보마다 겹쳤던 유닛 하나를 기록한다. 시작점 탐색 실패는 시작 위치, 반폭, 지형 버전, 점유 인덱스 버전으로 확인한다. 방해물 위치나 이동 명령 버전이 바뀌면 해당 접촉 기록을 다시 평가한다. [고정 유닛 우회 구현](../unit/MovementSimulator.gd) · [임시 우회 경로](../unit/Movement/MovementAvoidancePlanner.gd)

포털 비용 계산에서는 실제로 확인된 연결을 상한 전파에 넣는다. 미확인 연결의 직선거리 추정은 경쟁 후보의 하한 전파에만 넣는다. 부분 캐시가 있으면 현재 반대편 연결로 생략 근거를 재검증하고, 근거가 사라지면 해당 캐시를 완성한다. 이 두 비용을 섞으면 실제 경로가 없는 경우에도 후보를 잘못 건너뛸 수 있다. [NavigationService](../scripts/navigation/NavigationService.gd) · [NavigationAnchorGraph](../scripts/navigation/NavigationAnchorGraph.gd) · [NavigationAnchorConnector](../scripts/navigation/NavigationAnchorConnector.gd)

## 지금까지 확인한 변경 효과

| 단계 | 관측 결과 |
| --- | --- |
| 오펜스 전용 예약기로 교체 | 기존 양보 방식의 500기 P95 40.89ms가 18.54ms로 줄었다. 241틱 이동 완료는 352기에서 309기로 줄었고, 추적 결과 지연된 유닛은 주로 이동 대열에서 기다렸다. |
| 혼잡 시 회피 방향 우선순위와 예산 조정 | 진행 방향과 맞는 옆걸음을 우선하고 혼잡 시 측면 검사 한도를 48회로 높여 341기가 완료했다. |
| 기존 경유점을 이어가는 짧은 옆걸음과 충돌 데이터 재사용 | 350기 완료를 확인했다. 28틱 피크는 유닛 494의 옆걸음 뒤 경유점 접근이 끊기면서 발생했다. 한 실행에서는 지형 복구가 36.44ms였다. |
| 목적지 포털 탐색 생략 | 28틱의 목적지 포털 앵커 4개가 개별 A*에서 1,666개 노드를 확장했다. 확인된 경로 비용 약 757과 해당 포털의 경로 하한 약 3,865를 비교해 그 탐색을 생략했다. 수정 전후 각 3회 비교에서 28틱 복구 중앙값은 34.52ms에서 5.57ms로 줄었고, 완료는 350기였다. |
| 출발점 포털 탐색 생략과 혼잡 시 역방향 우회 상한 적용 | 같은 유닛의 137틱 우회 탐색에서 176개 확장이 96개로 줄었다. 72틱 복구 중앙값은 12.61ms에서 3.42ms로 줄었고, 이동 완료는 351기였다. |

각 단계의 수치는 해당 단계의 전후 비교에서 얻었다. 초기 버전부터 단일 실행처럼 연결해 해석하기보다 같은 컴퓨터와 엔진에서 전후를 번갈아 비교한다.

### 최종 비교 기준

Godot 4.7.2 헤드리스로 각 버전을 5회 실행했다. 500기는 명령 반영 첫 틱을 집계에서 제외한 240틱을 비교했고, 완료 수는 241틱의 `Idle` 전환 및 이동 경로 종료로 세었다.

| 지표 | 직전 버전 | 최종 버전 |
| --- | ---: | ---: |
| 좁은 길 5기 전원 통과 | 586틱 | 586틱 |
| 5기 전체 틱 P95 중앙값 | 0.26ms | 0.27ms |
| 500기 이동 완료 | 350기 | 351기 |
| 500기 전체 틱 P95 중앙값 | 16.28ms | 15.79ms |
| 500기 최대 틱, 5회 중 최댓값 | 33.03ms | 26.13ms |

최종 P95는 5회 중 4회가 16.67ms 이내였다. 가장 느린 실행의 P95는 16.85ms였다. 별도 안전 검사에서 두 조건 모두 몸체 겹침은 0건이었다. 같은 틱에 따라가기, 빈 공간 선점, 좁은 길 정면 대기, 회피 검사 순환과 한도도 개별 검사로 확인했다.

## 새 환경에서 재현

1. 이 인수인계가 포함된 브랜치를 체크아웃한 뒤 Godot 4.7 계열 엔진을 준비한다. 기존 비교는 Windows의 Godot 4.7.2 콘솔 실행 파일을 사용했다.
2. 저장소 루트에서 처음 실행하는 환경은 에디터로 프로젝트를 한 번 열거나 `godot --headless --editor --path . --import`로 리소스를 임포트한다. 아래 `godot`은 설치한 엔진 명령에 맞춰 바꾼다.
3. [오펜스 충돌 헤드리스 벤치마크](../benchmark/tests/OffenseCollisionBenchmark.gd)를 실행한다. 시간 측정과 상세 진단을 별도 실행으로 기록한다.

```shell
godot --headless --path . --script res://benchmark/tests/OffenseCollisionBenchmark.gd
godot --headless --path . --script res://benchmark/tests/OffenseCollisionBenchmark.gd -- --verify
godot --headless --path . --script res://benchmark/tests/OffenseCollisionBenchmark.gd -- --trace --samples
```

- 기본 실행은 실제 [OffenseScene.tscn](../scene/OffenseScene.tscn)을 5기와 500기용으로 각각 생성한다. 5기는 씬의 `Unit0`부터 `Unit4`까지 선택한다. 500기는 같은 유닛에 아군 495기를 추가한다. 배치는 `(40, 42)`부터 가로·세로 40 간격으로 행 우선 탐색하며, 원래 유닛과 겹치지 않는 지형상 유효한 첫 495개 위치를 사용한다. 원래 있던 정지 유닛 8기를 포함해 500기 실행의 점유 수는 508기다.
- 두 경우 모두 선택 후 같은 명령으로 `(1204, 461)`에 이동한다. 물리 호출을 `1/60초` 간격으로 직접 진행한다. 첫 틱은 `first_tick_us`에 별도 기록한다. 5기는 2~600틱을 집계하고, 완료 시각은 최대 1,200틱까지 확인한다. 500기는 2~241틱을 집계한다.
- `MEASURE` 행의 `callback`은 오펜스 물리 처리 전체, `collision`은 충돌 예약, `rebuild`는 두 종류의 경로 복구에 든 시간이다. 단위는 마이크로초다. `p95_us`는 정렬한 샘플에서 `ceil(샘플 수 × 0.95)`번째 값을 쓴다. 실행별 P95 여러 개의 중앙값과 기준을 넘은 실행 수를 함께 비교한다.
- `--verify`는 매 틱 겹침, 고정 유닛의 위치, 옆 검사 한도를 확인한다. `--trace`는 지형 복구의 순간과 포털 탐색 세부 내역, 동적 재탐색의 격자 확장 횟수를 추가로 남긴다. `--samples`는 각 샘플을 `[틱, 전체 시간, 충돌 시간, 복구 시간]`으로 저장한다. 안전·상세 진단 때문에 추가 작업이 생기므로 P95 공식 비교는 기본 실행으로 한다.

## 남아 있는 병목과 비교 기준

- 현재 재현에서 80·126틱의 지형 복구에는 출발점 쪽 포털 후보들이 남는다. 최종 최대 26.13ms의 126틱에서는 복구 구간이 14.37ms였다. `STATIC_RECOVERY`의 `portal_search.worst_batch`에서 리전, 앵커 수, 확장 수와 격자 탐색 시간을 확인한다.
- 앞으로 성능을 비교할 때 5기 전원 통과와 500기 이동 완료 **최소 350기**, 몸체 겹침 0건, 전체 틱 P95 16.67ms 기준을 함께 기록한다. 500기 완료 수와 각 버전의 첫 명령 틱을 함께 남기면, 처리 시간이 줄면서 유닛도 더 오래 대기하는 회귀를 구분할 수 있다.
