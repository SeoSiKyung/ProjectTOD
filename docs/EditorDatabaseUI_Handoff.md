# 데이터베이스 화면과 에디터 공용 UI 인수인계

`eomin-database`의 DB 화면과 공용 에디터 UI를 다른 환경에서 실행하고 이어서 개발하기 위한 문서다. 탭 구성과 DB·규칙의 경계는 아래 기준을 참고한다. 기존 유닛 데이터 설계 논의와 저장 예시는 별도 문서에 남아 있다. [유닛 데이터베이스 설계 논의](UnitDatabase_Handoff.md)

## 실행과 현재 범위

1. Godot 4.7로 프로젝트를 열고 [Editor.tscn](../editor/Editor.tscn)을 `F6`으로 실행한다.
2. 홈 도구줄의 **데이터베이스**를 누르면 메인 에디터 안에 팝업이 뜬다. [DatabaseEditor.tscn](../editor/database/DatabaseEditor.tscn)은 `F6`으로 본문만 따로 실행할 수 있다.
3. 왼쪽 탭을 누르면 오른쪽에 해당 탭 이름이 표시된다. 기본 선택은 **유닛**이다. 현재 작업 범위는 화면 전환과 공용 UI까지이며, 항목 편집·검색·저장과 시나리오 DB 로더 연결은 후속 작업이다.
4. **설정 → 다크 모드**에서 테마를 전환한다. 기본값은 라이트 모드다. 선택은 `user://editor_settings.cfg`의 `appearance.theme`에 저장하며 팝업도 같은 테마 리소스를 사용한다.

Godot이 예전 `res://theme/`나 `res://picture/button/` 경로를 찾는 경우 현재 브랜치를 Godot 에디터에서 열고 프로젝트 리소스 스캔 및 가져오기가 끝난 후 실행한다. 테스트 환경은 새로 가져오기한 작업 사본과 별도 사용자 데이터 경로를 사용했다.

## DB 탭과 데이터 범위

사이드바에는 그룹 제목 없이 네 개의 공용 구분선을 배치한다. 아래 순서와 항목은 후속 편집 화면의 기준이며 저장 스키마는 구현 시 확정한다.

| 탭 | 편집할 데이터 |
| --- | --- |
| 캐릭터 | 인물 이름·초상화·소개·도감 정보·태그, 연결된 전투 유닛 |
| 유닛 | 이름·진영·유형·외형·태그·점유 크기·방어 속성, 기본 공격·보유 스킬·기본 장비, HP·공격력·이동 속도 등 기본 스탯 |
| 공격 | 이름·모션·준비 및 타격 시점·후딜, 기본 타격 모양과 크기 |
| 스킬 | 이름·아이콘·대상 지정 방식, 기본 시전 거리·시전 시간·재사용 대기시간 |
| 효과 | 이름·아이콘·종류·기본 수치·지속시간, 피해 효과의 공격 속성 |
| 전투 오브젝트 | 투사체·낙하체·영역의 외형과 연출 리소스, 기본 이동·범위·수명 |
| 속성 | 공격 속성과 방어 속성의 이름·아이콘·설명 |
| 장비 | 이름·외형·장비 종류·슬롯, 기본 수치와 속성 |
| 아이템 | 이름·외형·품목 분류·기본 중첩 한도 |
| 시설 | 타이쿤 시설의 이름·외형·유형·배치 크기·태그 |
| 자원 | 이름·아이콘·표시 단위·숫자 표기 방식 |
| 지표 | 이름·아이콘·표시 단위·기본값·값의 범위 |
| 태그 | 공용 분류의 이름과 설명 |

DB는 항목의 정의와 고정 수치, `캐릭터 → 태그` 같은 소유·분류 참조를 관리한다. 데이터의 연결은 고정 ID를 사용하는 방향이다. 속성 배율, 운석 착지 시 피해·장판 생성, 아이템 사용 시 소모, 시설의 자원 변환과 지표 기반 해금은 시나리오나 맵의 규칙 편집에서 처리할 항목이다.

## 공용 UI 구현 위치

| 위치 | 역할 |
| --- | --- |
| [EditorMenuBar.tscn](../editor/common/EditorMenuBar.tscn) · [Editor.gd](../editor/Editor.gd) | 상단의 파일·편집·설정 메뉴를 공용화한다. 홈과 디펜스 화면의 도구는 아래 도구줄에 배치한다. 콘텐츠 목록과 맵 이름 변경·제거는 편집 메뉴, 시나리오 설정과 다크 모드는 설정 메뉴에서 처리한다. |
| [EditorTheme.tres](../editor/theme/EditorTheme.tres) · [EditorTheme.gd](../editor/theme/EditorTheme.gd) | 공유 Theme 인스턴스에 라이트·다크 팔레트를 적용하고 선택을 저장한다. 메뉴 여백, 버튼 상태, 툴팁 배경·글자색은 팔레트에서 관리한다. |
| [DatabaseWindow.tscn](../editor/database/DatabaseWindow.tscn) · [EditorFloatingPopup.gd](../editor/common/EditorFloatingPopup.gd) | DB 팝업의 제목·본문을 조립하고 `popup_centered()`를 제공한다. 제목 표시줄로 이동하고 오른쪽 아래 손잡이로 크기를 조절한다. 제목과 본문은 메인 뷰포트에 직접 그리며, 이동 위치를 화면 픽셀에 정렬한다. 닫기 기호는 버튼 중앙에 그린다. |
| [EditorDivider.tscn](../editor/common/EditorDivider.tscn) · [EditorDivider.gd](../editor/common/EditorDivider.gd) | 홈과 DB의 수평 구분선에 사용한다. 공용 테마의 구분선 색상과 두께를 가져와 화면 픽셀에 맞춘다. 메뉴 항목 사이 구분선은 같은 테마 스타일을 사용한다. |
| [에디터 UI 지침](../ui/README.md#에디터-ui) · [에디터 개발 안내](../editor/Editor.md) | 데스크톱 스타일, 공용 메뉴와 화면별 도구줄, 팝업 및 테마 사용법을 정리한다. |

파일·시나리오·디펜스 테스트 플레이 동작은 에디터의 기존 진입점에서 확인할 수 있다. 게임 양피지 UI와 에디터 전용 팔레트는 각각 기존 게임 Theme와 `editor/theme/`에서 관리한다.

## 검증 및 재현

- Godot 4.7.2에서 파일·편집·설정 메뉴, 다크 모드 체크와 재실행 후 설정 복원, 홈에서 DB 팝업 열기와 닫기를 확인했다.
- 1440×810 Compatibility와 1511×849 Forward+에서 라이트·다크 모드의 홈 및 DB 구분선 두께를 화면 픽셀로 확인했다. 팝업 이동, 크기 조절, 닫기 기호 정렬과 툴팁 가독성도 확인했다.
- 아래 저장소 테스트는 전환·시나리오·편집 안전성·지형 보기·디펜스 테스트 플레이를 점검한다. `$godot`에는 Godot 콘솔 실행 파일 경로를 지정한다.

```powershell
foreach ($check in @("EditorSwitchCheck", "ScenarioCheck", "EditorSafetyCheck", "NavigationViewCheck", "DefensePlaytestCheck")) {
    & $godot --path . --headless --quit-after 1200 --script "res://benchmark/tests/$check.gd"
    if ($LASTEXITCODE -ne 0) { throw "$check failed ($LASTEXITCODE)" }
}
```

창 모드 실행 명령과 테스트 결과 저장 위치는 별도 안내에 있다. [에디터 회귀 검사](../editor/Editor.md#회귀-검사)
