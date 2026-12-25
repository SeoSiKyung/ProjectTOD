# Project TOD 개발 가이드라인

이 문서는 Tycoon, Offense, Defense를 개발하는 팀원과 AI가 함께 사용한다. 새 코드와 이번 작업에서 변경하는 범위에 적용한다. 기존 파일의 이름과 구조를 규칙에 맞추기 위해 일괄 변경하지 않는다.

게임 규칙과 현재 개발 범위는 [게임 기획](GameDesign.md)을 따른다. 구현 위치는 [아키텍처](Architecture.md), 주요 기준을 채택한 이유는 [설계 결정](Decisions.md)을 참고한다.

## 1. GDScript 작성

| 대상 | 형식 | 예시 |
| --- | --- | --- |
| 클래스 및 대응 파일 | PascalCase | `UnitRuntime.gd` |
| 공개 함수와 Signal | PascalCase | `GetPhase()`, `DefenseFinished` |
| 내부 함수 | 밑줄 + PascalCase | `_LoadGameData()` |
| 공개 필드, 지역 변수, 매개변수 | camelCase | `characterKey` |
| 내부 필드 | 밑줄 + camelCase | `_unitRuntime` |
| 상수와 Enum 값 | UPPER_SNAKE_CASE | `RATIO_SCALE`, `ATTACK_MOVE` |
| Enum 타입 | PascalCase | `DefensePhase` |
| 엔진 콜백 | Godot의 명칭 유지 | `_ready()` |

- 변수와 매개변수, 반환형은 가능한 한 명시한다. `:=`과 불필요한 `Variant` 사용을 지양하고 배열과 딕셔너리도 요소 타입을 명시한다.
- 내부 상태와 노드 참조는 기본적으로 `_`를 붙인다. 인스펙터에 노출한 `@export` 필드도 외부 코드에서 변경할 필요가 없다면 같은 기준을 적용한다. 다른 클래스의 내부 멤버에 직접 접근하지 않는다.
- 단순 데이터나 상태를 담는 클래스는 공개 필드를 허용한다. 조회만 허용할 내부 상태는 Getter로 제공하고, 검증이나 부가 처리가 필요한 변경은 `ApplyDamage()`처럼 의도가 드러나는 함수로 처리한다.
- 상수·Signal·Enum, 멤버 변수, 엔진 콜백, 공개 함수, 내부 함수 순서를 권장한다. 큰 클래스는 기능별로 관련 함수를 모으고 필요할 때만 `#region`과 `#endregion`을 사용한다.
- 주석은 한국어로 설계 이유와 예외 조건을 설명한다. 임시 구현은 `TODO`로 표시한다. 장식용 구분선, AI의 작업 과정과 변경 이력은 남기지 않는다.

## 2. 디렉터리와 역할

새 디렉터리는 camelCase를 사용하고 같은 종류의 파일을 모으면 `controllers/`, `managers/`처럼 복수형을 우선한다. 기존 `data/`, `scripts/common/`, `scripts/navigation/` 등은 유지한다. 역할별 폴더와 클래스를 미리 만들지 않는다.

콘텐츠 전용 코드는 해당 콘텐츠에 둔다. 여러 콘텐츠에서 쓰는 연산과 자료구조는 `scripts/common/`, 공통 데이터 로딩은 `scripts/data/`, UI는 `ui/`, 제작 도구는 `editor/`의 기존 구성을 먼저 확인한다.

| 이름 | 책임을 판단하는 기준 |
| --- | --- |
| SceneManager | 씬의 초기화, 시스템 연결, 실행 순서와 페이즈 전환을 조율한다. |
| Manager | 객체 집합이나 하위 시스템의 상태와 생명주기를 관리한다. |
| Controller | 입력 또는 외부 요청을 받아 처리 과정을 제어한다. |
| System | 턴, 건설 등 특정 게임 규칙을 적용해 상태를 변경한다. |
| Service | 경로 탐색이나 공간 질의처럼 다른 객체가 요청하는 기능을 제공한다. |
| Data / State | 정의·전달용 데이터와 변경되는 진행 상태를 구분한다. |

명칭은 역할을 설명하는 권장 기준이다. 한 기능에 각 계층을 모두 둘 필요는 없다. 줄 수나 참조 수만으로 클래스를 나누지 않는다. 독립적으로 바뀌는 세부 규칙이 조율 코드에 쌓이면 해당 규칙의 분리를 검토한다.

## 3. 시스템 연결과 초기화

- 씬 트리나 엔진 콜백이 필요하면 `Node`, 독립적인 로직은 `RefCounted`, 에디터 편집이나 리소스 직렬화가 필요하면 `Resource`를 우선 검토한다.
- 생성자나 `Initialize()`로 필요한 의존성을 명시적으로 전달하는 방식을 우선한다. 하위 시스템에 SceneManager 전체를 넘기기 전에 실제로 필요한 참조를 확인한다.
- 기존 방식으로 충분하면 별도 관리 계층을 추가하지 않는다. DI Container 도입이 필요한 경우 해결할 문제와 기존 생성·초기화 흐름에 미치는 영향을 검토한다.
- 새로 만드는 별도 초기화 함수의 이름은 `Initialize()`로 통일한다. 기존 `Setup()` 변경은 호출부와 함께 해당 기능을 정비할 때 진행한다. 새 Autoload는 팀 협의를 거친다.
- 명령, 조회, 즉시 결과가 필요한 요청은 직접 호출한다. 상태 변화나 처리 완료를 여러 객체에 알릴 때는 Signal을 사용한다.
- 자식 노드의 `_ready()`가 부모보다 먼저 실행된다. 자식 초기화에 필요한 맵이나 설정은 트리에 추가하기 전에 주입하거나 초기화 순서를 명시한다.

## 4. 공통 연산과 자료구조

- 수학 연산은 [Math.gd](../scripts/common/Math.gd), 격자 처리는 [Grid.gd](../scripts/common/Grid.gd), 자료구조는 [dataStructures](../scripts/common/dataStructures/)를 먼저 확인한다. 콘텐츠마다 같은 기능을 복제하지 않는다.
- 여러 콘텐츠에 쓰일 범용 연산은 공통 코드에 둔다. 예를 들어 [IntHeap](../scripts/common/dataStructures/IntHeap.gd)은 힙 연산을 제공하고 [NavigationPathHeap](../scripts/navigation/NavigationPathHeap.gd)은 길찾기 전용 비교 기준을 정의한다.
- 자원, 인구, 능력치, 비용, 피해량과 비율은 정수 연산을 우선한다. 좌표, 물리, 보간 등 정밀도가 필요한 연산에는 실수를 허용한다.
- `Math.RATIO_SCALE`은 1000이다. 100%는 1000, 15%는 150이다. 퍼센트 변환은 `Math.PercentToRatio()`, 비율 적용은 `Math.ApplyRatio()`를 사용한다. `Math.ApplyRatio(200, 150)`은 증가량 30을 반환하므로 15% 증가 후 총량은 230이다.
- 정수 나눗셈은 소수 부분을 0 방향으로 버린다. 계산 순서와 반올림 기준을 확인한다. 시간은 `spawnTimeMs`처럼 단위를 이름에 명시한다.

## 5. 게임 데이터

| 대상 | 관리 방식 |
| --- | --- |
| 일반 기획·밸런스 데이터 | ODS 원본에서 CSV 생성 |
| 중첩 구조가 필요한 공격·스킬 정의 | JSON 사용 예정. 필요해질 때 로딩과 검증 방식 결정 |
| UI Theme, StyleBox 등 엔진 편집이 필요한 자료 | TRES 유지 가능 |
| 베이크 결과 | RES 등 기존 형식 유지 |
| 게임 동작과 알고리즘 | GDScript |

새 기획 수치나 특정 맵의 설정을 코드에 직접 고정하지 않는다. 제작 절차는 [데이터 파이프라인](gameDataPipeline/README.md)과 [변환 도구](../data/convertTools/README.md)를 따른다. 생성된 CSV를 직접 관리하지 않는다. 에디터의 `map.json`과 `scenario.json`은 제작 프로젝트의 저장 형식이다.

새 테이블은 다음 순서로 연결한다. 현재 로딩 흐름과 검증 범위는 [정적 데이터](Architecture.md#정적-데이터)를 참고한다.

1. 키, 필수 열, 타입, 단위와 참조 대상을 정하고 ODS를 Manifest에 등록해 CSV를 생성한다.
2. [CSVLoader](../scripts/data/CSVLoader.gd)의 행 읽기를 재사용해 [GameDataLoader](../scripts/data/GameDataLoader.gd)에서 필드를 검증하고 데이터 객체를 만든다.
3. [GameDataManager](../scripts/data/GameDataManager.gd)의 `_LoadGameData()`에 등록하고 테이블 간 참조는 `_ValidateGameData()`에서 검사한다. 콘텐츠에서는 공통 조회 함수를 사용한다.

기존 캠페인·시설·이벤트 TRES는 각 콘텐츠 담당자가 점진적으로 CSV로 이전한다. 기존 데이터 클래스는 재사용할 수 있다. 공용 정의 객체에 현재 HP나 남은 건설 턴을 기록하지 않는다.

## 6. UI와 맵 제작

- [UI 규칙](../ui/README.md)에 따라 공통 Theme와 기존 컴포넌트를 우선 사용한다. 특정 화면에만 필요한 표현은 해당 컴포넌트에서 처리한다.
- 공식 캠페인과 유즈맵을 같은 에디터로 제작할 수 있도록 공통 실행 규칙과 맵별 설정을 구분한다. 맵을 저장하고 다시 실행하는 흐름은 [에디터 안내](../editor/Editor.md)를 참고한다.

## 7. 오류 처리

- 자원 부족에 따른 건설 거절처럼 정상적인 게임 규칙에 따른 실패는 호출자에게 결과로 전달한다.
- 필수 데이터 누락이나 잘못된 참조는 `push_error()`에 테이블명, 키 또는 경로를 함께 기록한다. 작업을 계속할 수 있지만 확인이 필요한 경우에는 `push_warning()`을 사용한다.
- 필수 초기화가 실패하면 호출자에게 실패를 전달하고 해당 처리를 중단한다. 임의의 기본값으로 오류를 숨기지 않는다. 예를 들어 필수 웨이브가 누락된 상태를 적 전멸로 판정하지 않는다.
- 릴리스에서도 필요한 검증은 명시적인 조건문으로 처리한다. `assert()`에만 의존하지 않는다.
