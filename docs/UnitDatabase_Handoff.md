# 유즈맵 에디터와 유닛 데이터베이스 인수인계

이 문서는 유즈맵 제작 도구의 배포 방식과 시나리오 데이터베이스에 관한 논의를 정리한다. 파일 구조와 JSON은 **구현 전 설계안**이며, 예시의 유닛·기술·수치는 검토용이다. 현재 동작과 연결 위치는 마지막 절에 기록한다. [게임 기획](GameDesign.md#10-장기-목표와-실험) · [개발 가이드라인](Development.md#5-게임-데이터) · [에디터 안내](../editor/Editor.md)

## 제작 도구 진입과 배포

| 방식 | 장점 | 고려할 점 |
| --- | --- | --- |
| 게임에서 에디터 씬을 여는 통합형 | 메인 메뉴에서 진입할 수 있고, 편집본을 테스트한 뒤 편집 화면으로 돌아오는 흐름이 짧다. | 같은 프로세스 안에서 테스트 전투를 정리하고 편집기의 상태를 복원해야 한다. |
| 별도 실행 파일로 여는 분리형 | 게임과 에디터를 동시에 실행할 수 있고, 제작 도구만 따로 배포할 수 있다. | 별도 실행과 배포 경로가 필요하며, 에디터와 게임을 따로 업데이트하면 맵 형식의 버전 호환을 관리해야 한다. |

TOD에서는 메인 메뉴에서 기존 에디터로 진입하는 구성을 우선 검토했다. 현재 `Editor.tscn`은 Godot에서 현재 씬으로 실행하며, 디펜스 에디터는 미저장 편집본으로 테스트하고 편집 화면을 복원한다. 추후 메인 메뉴 버튼에서 별도 에디터 프로세스를 실행하는 구성도 가능하다. [에디터 실행과 테스트 규약](../editor/Editor.md)

게임, 맵 에디터, 모델링 툴을 각각 배포한다면 Godot 프로젝트 하나에서 공통 코드와 리소스를 관리하고, Windows 내보내기 프리셋 3개에 기능 태그와 시작 씬을 지정할 수 있다. 예시 실행 파일은 `TOD.exe`, `TODMapEditor.exe`, `TODModeler.exe`다. 프리셋별로 포함할 리소스를 설정하고, PCK를 내장하면 필요한 프로젝트 데이터를 실행 파일에 담을 수 있다. 독립 배포할 모델링 툴은 런타임 씬으로 구현할 수 있다. 현재 프로젝트의 `Autoload`는 시작 씬을 바꿔도 적용되므로, 도구 전용 빌드를 준비할 때 공통 초기화와 게임 전용 초기화의 의존성을 확인한다. [프로젝트 설정](../project.godot) · [Godot 기능 태그](https://docs.godotengine.org/en/4.7/tutorials/export/feature_tags.html) · [Godot Windows 내보내기](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_for_windows.html)

## 데이터베이스 화면

- RPG Maker처럼 왼쪽에 항목 목록을 두고 오른쪽에 선택한 항목의 속성을 보여준다. 탭은 **캐릭터 / 공격 / 스킬 / 버프 / 상태이상 / 투사체**로 구성하는 안을 검토했다.
- 캐릭터 화면에서 이름·유형·스탯·외형·점유 크기, 기본 공격, 스킬 슬롯을 편집한다. 제작자가 선택하는 적의 표적 정책과 함정 발동 조건은 해당 유형에서 표시할 수 있다. 현재 `CharacterData`에는 유형·이미지·정책이 있고, `footprintSize`는 `Unit` 씬의 속성이다. [CharacterData](../scripts/data/types/CharacterData.gd) · [Unit](../unit/types/scripts/Unit.gd)
- 연결 항목은 표시 이름으로 검색하고 선택하며 파일에는 고정 ID를 기록한다. 공격·스킬·효과·투사체를 연결한 자리에서 해당 정의로 이동하고, 정의 화면에서는 사용처를 확인할 수 있게 한다.
- 공격 화면에서 사거리와 공격 간격을 조정하더라도, 초기안에서는 기존 `CharacterStats`의 `atkRange`와 `attackIntervalFrames`를 편집한다. 공격 정의에는 준비·후딜과 발동 동작을 저장한다. 스킬은 자체 시전 사거리를 가진다. [CharacterStats](../unit/Stats/CharacterStats.gd)
- 스킬에는 발동 순서와 시간을 보여준다. 예를 들어 운석은 **발동 즉시 낙하 연출 → 발동 0.7초 뒤 범위 피해와 기절**로 표시한다. 버프와 상태이상 탭은 같은 효과 목록에서 분류별로 표시한다.

## 시나리오 저장 구조 제안

```text
<시나리오 폴더>/
├─ scenario.json                  # 시나리오 설정과 순서가 있는 맵 목록
├─ database/
│  ├─ units.json                  # 캐릭터 정의, 스탯, 공격과 스킬 참조
│  ├─ attacks.json                # 공격 준비·후딜, 발동 동작
│  ├─ skills.json                 # 대상, 사거리, 쿨타임, 발동 동작
│  ├─ effects.json                # 버프와 상태이상 정의
│  └─ projectiles.json            # 투사체 외형, 이동, 충돌, 수명
├─ assets/                        # 시나리오에서 추가한 리소스
│  ├─ arrow.png
│  └─ meteor_fall.tscn
└─ defense/
   └─ <맵 ID>/
      └─ map.json                 # 지형, 배치, 웨이브
```

`scenario.json`에서 맵을 열고, 맵의 배치와 웨이브가 `characterKey`로 유닛 정의를 참조한다. 유닛은 `basicAttackId`와 슬롯의 `skillId`를, 공격과 스킬은 동작에 필요한 `projectileId`, `effectId`, 소환 대상 `characterKey`를 기록한다. 한 시나리오 안의 맵은 데이터베이스를 공유한다. 예시의 리소스 경로는 시나리오 폴더를 기준으로 한다. [시나리오 폴더 형식](../editor/Editor.md#시나리오-프로젝트)

공식 일반 기획·밸런스 데이터는 기존 ODS → CSV 흐름에서 관리한다. 공식 유닛을 유즈맵에서 수정할 때는 시나리오에 새 ID로 복제하는 안을 검토했다. 에디터 테스트와 실제 플레이가 같은 검증과 전투 규칙을 쓰도록, 공식 데이터와 시나리오 데이터를 읽는 경로에서 공통 런타임 데이터로 변환하는 방식을 제안한다. 기본 스탯·공격·스킬은 제작 데이터에, 현재 HP·남은 쿨타임·비행 중인 투사체와 적용 중인 효과는 전투 상태에 둔다. [게임 데이터 파이프라인](gameDataPipeline/README.md) · [게임 데이터 관리 기준](Development.md#5-게임-데이터)

## 저장 예시

아래 JSON은 파일 간 연결을 설명하기 위한 최소 예시다. 실제 로더에서 요구할 필드와 스키마 버전은 구현 시 정한다.

### `units.json`

```json
[
  {
    "characterKey": 90001,
    "characterName": "별빛 궁병",
    "characterType": "TOWER",
    "stats": {
      "maxHp": 80,
      "atk": 12,
      "def": 2,
      "atkRange": 350,
      "attackIntervalFrames": 30
    },
    "basicAttackId": "bow_shot",
    "skillSlots": [
      { "slot": 0, "skillId": "meteor" },
      { "slot": 1, "skillId": "guard_stance" }
    ]
  }
]
```

### `attacks.json`

```json
[
  {
    "id": "bow_shot",
    "name": "활 쏘기",
    "windupMs": 200,
    "recoveryMs": 150,
    "actions": [
      {
        "type": "spawnProjectile",
        "projectileId": "arrow",
        "onHit": [{ "type": "basicAttackDamage" }]
      }
    ]
  }
]
```

### `skills.json`

```json
[
  {
    "id": "meteor",
    "name": "운석 낙하",
    "targetType": "POSITION",
    "castRange": 480,
    "windupMs": 400,
    "cooldownMs": 8000,
    "actions": [
      { "delayMs": 0, "type": "playVisual", "asset": "assets/meteor_fall.tscn" },
      {
        "delayMs": 700,
        "type": "areaDamage",
        "radius": 120,
        "damage": 60,
        "onHit": [{ "type": "applyEffect", "effectId": "stun" }]
      }
    ]
  },
  {
    "id": "guard_stance",
    "name": "방어 태세",
    "targetType": "SELF",
    "cooldownMs": 10000,
    "actions": [
      { "delayMs": 0, "type": "applyEffect", "effectId": "guard_defense" }
    ]
  }
]
```

### `effects.json`

```json
[
  {
    "id": "stun",
    "name": "기절",
    "category": "status",
    "type": "stun",
    "durationMs": 1200
  },
  {
    "id": "guard_defense",
    "name": "방어력 증가",
    "category": "buff",
    "type": "statModifier",
    "durationMs": 4000,
    "modifiers": [
      { "statType": "DEF", "flatValue": 5, "ratioValue": 0 }
    ]
  }
]
```

### `projectiles.json`

```json
[
  {
    "id": "arrow",
    "name": "화살",
    "asset": "assets/arrow.png",
    "movement": "straight",
    "speed": 600,
    "collisionRadius": 4,
    "lifetimeMs": 1500
  }
]
```

## 발동, 충돌, 소환

| 동작 | 저장 위치와 실행 시점 |
| --- | --- |
| 활 쏘기 | 공격 준비가 끝날 때 투사체를 생성한다. 투사체 정의는 이동·충돌·수명·외형을 담당하고, 적중 시 적용할 피해와 효과는 발사한 공격 또는 스킬에 둔다. |
| 고정 위치 운석 | 지정한 지면 좌표에 발동 즉시 낙하 연출을 시작하고, 발동 후 700ms에 해당 범위 안에 있는 대상에게 피해와 기절을 적용한다. 비행 중 가로막히거나 충돌 위치가 착탄 위치를 정하는 운석은 투사체 정의로 표현할 수 있다. |
| 방어 태세 | 스킬이 발동하면 시전자에게 4초간 방어력 +5를 적용한다. 버프의 적용과 만료는 런타임에서 관리한다. 패시브가 필요하면 전투 진입 등 실제 적용 조건에 효과를 연결한다. |
| 소환수 | 골렘처럼 스스로 움직이고 싸우는 등장물은 `units.json`에 정의한다. `spawnUnit` 동작은 소환 대상 `characterKey`와 소환 위치·수명 등 해당 시전의 조건을 가진다. |

`delayMs`는 준비가 끝난 **발동 시점**을 기준으로 한다. 예시 운석의 진행은 시전 시작 → 400ms에 발동·연출 → 시전 시작 1,100ms에 착탄이다. 전투 틱에서 생성·충돌·효과를 처리하고 연출을 그 시점에 맞추는 방향이다.

## 현재 TOD 연결 위치와 후속 작업

| 항목 | 현재 경로와 다음 연결 지점 |
| --- | --- |
| 데이터 읽기 | `GameDataLoader`가 캐릭터 키와 `CharacterStats`를 읽고 `GameDataManager`가 참조를 검사한다. 시나리오 데이터베이스 로더에서 중복 ID, 누락된 참조, 슬롯 및 리소스 경로를 검증하는 작업이 필요하다. [로더](../scripts/data/GameDataLoader.gd) · [데이터 매니저](../scripts/data/GameDataManager.gd) |
| 오펜스 공격 | `AttackState`가 준비 시간 종료 후 `CommitAttack()`을 호출하고 현재는 `QueueHealthChange()`로 피해를 예약한다. 투사체 공격은 여기에서 발사하고 적중 틱에 피해를 예약하는 경로가 필요하다. [AttackState](../unit/FSM/AttackState.gd) · [UnitFSM](../unit/FSM/UnitFSM.gd) · [UnitRuntime](../unit/UnitRuntime.gd) |
| 오펜스 스킬 | `UnitFSM.SetSkillSlot()`으로 시전 조건을 연결하고 `skill_effect_committed`에서 효과를 등록할 수 있다. 공격과 스킬의 발동 동작, 지연 실행, 범위 판정과 소환의 실행 연결이 필요하다. [SkillCastState](../unit/FSM/SkillCastState.gd) · [FSM 인수인계](UnitFSM_Handoff.md) |
| 기절과 버프 | 기존 `ApplyStun()`은 재적용 시 남은 시간과 새 지속 시간 중 긴 값을 사용한다. 디펜스 용병 버프는 `statType`, `flatValue`, `ratioValue`로 배치 보너스를 적용한다. 이 필드 표현을 참고하고 일시 버프의 적용·만료 처리를 추가한다. [UnitFSM](../unit/FSM/UnitFSM.gd) · [용병 버프 데이터](../scripts/data/types/MercenaryBuffData.gd) · [용병 버프 적용](../scripts/defense/DefenseMercenaryBuffService.gd) |
| 디펜스 전투 | 디펜스는 `DefenseCombatManager`와 `AttackBuffer`에서 공격을 합산하는 경로를 사용한다. 예시의 타워에 신규 공격·스킬을 연결할 때는 이 경로를 별도로 확인한다. [디펜스 전투 매니저](../scripts/defense/managers/DefenseCombatManager.gd) · [공통 유닛과 전투 처리](Architecture.md#6-공통-유닛과-전투-처리) |

구현 순서는 데이터베이스 파일 읽기·참조 검증과 화면 연결, 기존 공격·스킬 발동 연결, 투사체·지연 착탄·소환 순으로 검토할 수 있다. ID 충돌과 이름 변경, 공유 효과 삭제, 여러 파일의 저장 실패·재시도, 에디터 테스트와 실제 플레이에서의 판정 일치를 확인한다. 일반 버프 중첩, 투사체 표적 상실 시 처리, 소환 슬롯·배치 제약, 배포 방식은 후속 설계에서 결정한다.
