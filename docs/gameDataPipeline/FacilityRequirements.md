# 시설 건설 선수조건

PrivateData의 `unpackGameData/tycoon/FacilityRequirementTable.ods`에 조건을 한 행씩 입력하고 기존 변환 도구로 CSV를 생성한다. 조건이 없으면 헤더만 남긴다. 같은 시설의 모든 행을 만족해야 최초 건설이 가능하다. 초기 보유 시설과 업그레이드는 대상이 아니다.

| 열 | 입력 규칙 |
| --- | --- |
| facilityId | FacilityTable에 등록된 건설 대상 ID. BASIC 제외 |
| requirementType | 아래 표의 조건 유형 |
| targetId | 선행 시설 ID 또는 스토리 플래그. 그 외에는 비운다 |
| minimum | 최소 정수값 |
| label | STORY_FLAG일 때 플레이어에게 표시할 미충족 안내 문구 |

| 유형 | minimum |
| --- | --- |
| TECHNOLOGY | 필요한 기술력, 1 이상 |
| DEVELOPMENT | 필요한 발전수치, 1 이상 |
| FACILITY | 레벨이 있는 시설은 등록된 레벨, 없는 시설은 0. 건설 중에는 인정되지 않으며 업그레이드 중에는 기존 레벨만 인정된다 |
| STORY_FLAG | 1. 해당 플래그가 참이어야 한다 |
| DEFENSE_WINS | 필요한 누적 디펜스 승리 횟수, 1 이상 |

같은 시설에 동일한 유형과 대상을 중복 등록하지 않는다. 자기 자신을 선행 시설로 지정할 수 없다. 다른 시설끼리 서로를 요구하지 않도록 주의한다.

예를 들어 아래는 농지 건설에 주거시설 2레벨과 디펜스 1회 승리를 요구하는 **테스트 예시**다. 기본 데이터에는 적용하지 않았다.

```csv
facilityId,requirementType,targetId,minimum,label
farm,FACILITY,residence,2,
farm,DEFENSE_WINS,,1,
```
