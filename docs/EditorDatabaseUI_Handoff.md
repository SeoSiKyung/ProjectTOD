# 데이터베이스 화면과 에디터 공용 UI 인수인계

`eomin-database`의 DB 화면과 공용 에디터 UI를 다른 환경에서 실행하고 이어서 개발하기 위한 문서다. 탭 구성과 DB·규칙의 경계는 아래 기준을 참고한다. 기존 유닛 데이터 설계 논의와 저장 예시는 별도 문서에 남아 있다. [유닛 데이터베이스 설계 논의](UnitDatabase_Handoff.md)

## 실행과 현재 범위

1. Godot 4.7로 프로젝트를 열고 [Editor.tscn](../editor/Editor.tscn)을 `F6`으로 실행한다.
2. 시작 화면에서 시나리오를 만들거나 연다. 편집 화면의 **에디터 홈**으로 이동하고 홈 도구줄에서 **데이터베이스**를 연다.
3. **태그**와 **일러스트**에서 항목을 등록하고 **캐릭터**에서 연결한다. 캐릭터 목록은 `000`부터 `999`까지 표시하고 검색은 이름을 기준으로 한다. 기본 선택 탭은 **유닛**이다. 현재 편집과 저장이 연결된 탭은 캐릭터·태그·일러스트이며, 나머지 탭은 제목을 표시한다.
4. **설정 → 다크 모드**에서 테마를 전환한다. 기본값은 라이트 모드다. 선택은 `user://editor_settings.cfg`의 `appearance.theme`에 저장하며 팝업도 같은 테마 리소스를 사용한다.

Godot이 예전 `res://theme/`나 `res://picture/button/` 경로를 찾는 경우 현재 브랜치를 Godot 에디터에서 열고 프로젝트 리소스 스캔 및 가져오기가 끝난 후 실행한다. 테스트 환경은 새로 가져오기한 작업 사본과 별도 사용자 데이터 경로를 사용했다.

## 시작 화면과 최근 시나리오

- 에디터를 시작하거나 시나리오를 닫으면 **새 시나리오**, **시나리오 열기**, **최근 시나리오**가 있는 시작 화면으로 돌아간다. 만들거나 성공적으로 연 시나리오는 최신순으로 최대 10개까지 `user://editor_settings.cfg`의 `[scenarios]` → `recent`에 기록한다. 같은 시나리오를 다시 열면 맨 위로 이동한다. 항목을 한 번 클릭하면 해당 폴더의 `scenario.json`을 바로 열고, 툴팁에는 폴더 경로를 표시한다.
- **새 시나리오**의 상위 폴더 선택창은 Godot 편집기에서 실행하면 프로젝트 루트에서 시작하고, 배포판에서는 에디터 실행 파일이 있는 폴더에서 시작한다. 이후 기본 위치 정책을 바꿀 때는 [Editor.gd](../editor/Editor.gd)의 `_DefaultScenarioParentFolder()`를 수정한다. 이 함수는 `_PickProject()`에서 새 시나리오를 만들 때 호출한다.

## 시나리오별 DB 저장

같은 시나리오의 모든 맵이 `scenario.json` 옆의 `database/`를 공유한다. 시나리오를 열 때 기존 DB를 검증해 읽고, 새 시나리오나 기존의 DB 없는 시나리오에서는 첫 저장이나 등록 시 파일을 만든다. 다른 환경으로 옮길 때는 시나리오 폴더 전체를 복사한다. 최근 시나리오 목록과 테마는 각 환경의 사용자 설정에 저장된다.

| 시나리오 내부 경로 | 저장 내용 |
| --- | --- |
| `database/database.json` | DB 형식 버전 `formatVersion`과 고정 식별자 `databaseId` |
| `database/characters.json` | 실제로 저장한 캐릭터의 `id`, `name`, `summary`, `details`, `tagIds`, `illustrationId`. 일러스트 연결이 비어 있으면 `null`이다. |
| `database/tags.json` | 태그의 고정 숫자 ID와 이름 |
| `database/illustrations.json` 및 `database/illustrations/` | 일러스트의 고정 숫자 ID, 이름, DB 폴더 기준 상대 경로와 복사한 이미지 원본 |

- 태그와 일러스트는 등록할 때 해당 파일에 바로 저장한다. 캐릭터에서는 같은 시나리오에 등록된 항목을 선택하고 그 ID를 기록한다.
- 캐릭터 목록의 `*`는 저장본과 값이 다른 슬롯에 표시한다. 캐릭터 탭의 **저장**은 선택한 슬롯을 저장한다. **파일 → 모두 저장**과 시나리오를 떠날 때 저장을 선택하는 경우에는 변경된 캐릭터를 함께 저장한다. 같은 시나리오에서 맵을 바꿀 때는 수정 중인 캐릭터를 유지한다.
- 저장에 실패하면 해당 슬롯의 `*`가 남는다. 저장소는 JSON을 임시 파일에 쓴 뒤 기존 파일을 교체하고, 읽어 둔 파일이 외부에서 변경된 경우에는 쓰기를 중단한다.

시나리오 연결과 전체 저장은 [Editor.gd](../editor/Editor.gd), DB 읽기와 쓰기는 [DatabaseFile.gd](../editor/database/DatabaseFile.gd), 캐릭터별 편집본과 저장본 비교는 [CharacterPage.gd](../editor/database/CharacterPage.gd)에 있다.

## 공용 파일 선택창

- 주소창의 폴더 이름을 클릭하면 그 폴더로 이동한다. 오른쪽 빈 공간이나 `Alt+D`를 누르면 전체 경로를 입력할 수 있다. `Enter`로 이동하고 `Esc`로 입력을 취소한다. 긴 경로에서 가려진 폴더는 왼쪽 `…`에서 선택한다. 뒤로·앞으로 이동은 Godot 파일 선택창의 탐색 기록을 사용한다.
- 즐겨찾기와 최근 폴더는 파일 선택창끼리 공유한다. 각 목록에서 항목을 선택하고 `×`를 누르면 목록에서만 제거한다. 에디터는 `user://editor_settings.cfg`의 `[file_dialog]` 아래 `favorites`와 `recents`에 저장해 재시작 때 복원한다. 시작 화면의 최근 **시나리오** 목록은 같은 설정 파일의 `[scenarios]`에 따로 저장한다.
- 파일 선택창의 라벨·툴팁·메뉴·버튼은 [UI 번역 원본](../localization/ui.csv)을 통해 한국어와 영어를 지원한다. 프로젝트에서 추가한 문구는 `EDITOR_FILE_*` 키를 쓰고, Godot가 생성하는 문구는 엔진 원문을 키로 사용한다. 번역을 수정하면 Godot에서 CSV를 다시 가져와 `ui.ko.translation`과 `ui.en.translation`을 함께 갱신한다.
- [EditorFileDialog.gd](../editor/common/EditorFileDialog.gd)와 [EditorFileAddressBar.tscn](../editor/common/EditorFileAddressBar.tscn)은 주소창과 이동 버튼을 구성한다. [EditorFileDialogPlaces.gd](../editor/common/EditorFileDialogPlaces.gd)는 즐겨찾기와 최근 폴더를 관리한다. 이 구성은 시나리오·맵 폴더 선택, 디펜스 이미지 선택, 일러스트 등록에 공통으로 적용한다.

## DB 탭과 데이터 범위

사이드바에는 그룹 제목 없이 공용 구분선을 배치한다. 캐릭터·태그·일러스트 이외의 항목은 후속 편집 화면의 기준이다.

| 탭 | 편집할 데이터 |
| --- | --- |
| 캐릭터 | 이름·요약·상세 설정, 연결한 태그·일러스트 |
| 스탯 | 사용자 정의 스탯 항목 |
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
| 태그 | 공용 분류 이름 |
| 일러스트 | 등록 이미지의 이름과 원본 |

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

- 새 시나리오에서 태그와 일러스트를 등록한 뒤 캐릭터에 연결한다. 이름·요약·여러 줄 상세 설정을 입력하고 `*` 표시를 확인한다. 저장 후 에디터를 종료하고 시작 화면의 최근 시나리오에서 다시 열어 값과 연결의 복원을 확인한다.
- 파일 선택창에서 폴더 이름과 오른쪽 빈 공간을 각각 클릭해 이동과 전체 경로 편집을 확인한다. 즐겨찾기와 최근 폴더에서 항목 하나씩을 제거하고 재시작 후 목록을 확인한다. 로케일을 `ko`와 `en`으로 전환해 제목과 기본 라벨, 툴팁, 정렬 메뉴, 파일 필터를 확인한다.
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
