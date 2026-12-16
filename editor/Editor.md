# TOD Editor 개발 안내

## 실행과 구조

Godot에서 [Editor.tscn](Editor.tscn)을 현재 씬으로 실행한다. 게임 시작 씬과 Autoload는 프로젝트 설정을 그대로 사용한다. 현재 제공하는 콘텐츠는 디펜스 맵이다.

| 위치 | 역할 |
|---|---|
| [Editor.gd](Editor.gd), [Editor.tscn](Editor.tscn) | 상단 메뉴, 단축키, 전용 도구 자리, 현재 폴더, 콘텐츠 목록, 전환 확인, 공통 대화상자 |
| [DefenseEditor.gd](defense/DefenseEditor.gd), [DefenseEditor.tscn](defense/DefenseEditor.tscn) | Defense 진입점. 전용 도구, 이미지 가져오기, 베이킹, 변경 판단, 저장과 테스트 실행을 연결 |
| [DefenseMapEditor.gd](defense/DefenseMapEditor.gd) | 지도 조작, 지휘소, 스폰, 웨이브와 지형 표시 |
| [DefenseMapFile.gd](defense/DefenseMapFile.gd), [DefenseTerrain.gd](defense/DefenseTerrain.gd) | 단독 프로젝트의 JSON, 이미지, 베이크 검증 및 복원 |
| [DefensePlaytestController.gd](defense/DefensePlaytestController.gd) | 편집 데이터를 검증해 전투에 전달하고 종료와 상태 복원을 처리 |

## 콘텐츠 화면 연결

1. 담당 폴더에 `Control` 기반 진입 씬을 만들고 편집 영역의 레이아웃과 입력을 그 안에서 구성한다. [공통 UI 규칙](../ui/README.md)을 따른다. 전용 도구는 진입 씬의 `HBoxContainer`에 두고 `tools`로 노출한다.
2. `Editor.tscn`의 `initialContent`가 최초 진입 씬이다. 별도 테스트 씬에서 이 값을 교체해 독립 실행할 수 있다. 실행 중에는 공통 Editor의 `RequestContent(scene, folder)`를 통해 전환한다. 빈 폴더 문자열은 새 콘텐츠 요청이다. 공통 메뉴에 유형을 자동 등록하는 기능은 없다.
3. 공통 Editor는 `Workspace/Active`에 편집 화면을 넣고 `tools`를 `Header/Row/Tools`로 옮긴다. 도구 노드 참조는 진입 씬의 `_ready()`까지 확보하고 이후에는 `tools` 참조를 사용한다. 공통 씬의 내부 경로를 콘텐츠에서 직접 찾지 않는다.
4. 같은 PackedScene이면 편집 화면을 재사용한다. 다른 씬은 숨김·처리 중지 상태로 트리에 넣어 읽기를 준비한다. 읽기가 실패하면 기존 화면을 유지한다. 성공하면 이전 화면과 도구를 해제한다. `_ready()`에서 실제 게임 진행 상태를 바꾸거나 테스트를 자동 실행하지 않는다.

콘텐츠 목록은 이번 실행에서 열거나 저장한 폴더와 현재 이름 없는 작업을 표시한다. 비활성 항목은 폴더와 씬 참조만 남기며 선택할 때 파일을 다시 읽는다. 목록은 디스크에 저장하지 않는다.

## 진입 씬이 제공하는 동작

공통 부모 클래스 없이 아래 이름으로 호출한다. 인수와 반환형은 [DefenseEditor.gd](defense/DefenseEditor.gd)를 참고한다.

| 항목 | 규약 |
|---|---|
| `CONTENT_NAME`, `OPEN_TITLE`, `SAVE_TITLE` | 콘텐츠 이름과 폴더 선택 창 제목 |
| `FinishEditing()`, `HasUnsavedChanges()` | 입력 중인 값을 정리하고 저장 기준과의 차이를 반환한다. 변경 시 `Changed`를 보낸다. |
| `CreateNew()`, `LoadContent(folder)`, `SaveContent(folder)` | 새로 만들기와 읽기·쓰기 성공 시 저장 기준을 갱신한다. 읽기·쓰기는 성공 여부를 반환하고 실패 사유를 `errorMessage`에 남긴다. 읽기는 검증 후에만 현재 데이터를 교체한다. |
| `OverwriteTarget(folder)` | 덮어쓸 파일 설명을 반환한다. 확인할 대상이 없으면 빈 문자열이다. |
| `AddCreateActions(menu)`, `AddFileActions(menu)` | 파일 메뉴를 구성할 때 호출한다. 전용 항목이 없으면 아무것도 추가하지 않는다. Defense는 100부터 전용 ID를 사용한다. |
| `ReplacesContent(action)`, `RunAction(action)` | 현재 콘텐츠를 교체하는 메뉴는 실행 전 변경 확인을 거친다. 외부 가져오기 성공 시 `Imported`를 보내 현재 폴더를 비우고 새 작업으로 표시한다. |
| `IsBusy()`, `IsPlaying()` | 작업 스레드·전용 대화상자와 테스트 실행 상태를 각각 반환한다. 이때 화면 전환을 차단한다. |
| `StartPlaytest()`, `StopPlaytest()` | 미저장 편집본으로 테스트할 수 있어야 한다. 실행 시 `PlayStarted`, 종료·실패 시 `PlayStopped(message)`를 보낸다. 복원은 콘텐츠가 담당한다. |
| `MessageRequested(message)` | 공통 안내 창을 요청한다. |

저장 확인 중 취소, 저장 실패 및 저장 후 경고는 대기 중인 전환을 취소한다. 저장 안 함을 선택해도 대상 읽기가 실패하면 현재 작업을 유지한다. 보기 옵션과 카메라 이동은 저장 변경으로 취급하지 않는다.

Defense는 `DefenseMapData`에서 `DefenseBattleMapData`와 `DefenseStartData`를 준비한다. 전투 씬이 편집기 코드를 참조하지 않는다. 전투가 해제된 뒤 일시 정지, 배속, 물리 틱, 카메라와 캔버스 변환을 복원한다.

## 회귀 검사

저장소 루트에서 Godot 콘솔 실행 파일 경로를 `$godot`에 지정한 뒤 실행한다.

```powershell
& $godot --path . --headless --quit-after 1200 --script res://benchmark/tests/EditorSwitchCheck.gd
Write-Output $LASTEXITCODE
& $godot --path . --rendering-method gl_compatibility --windowed --resolution 1440x810 --quit-after 1200 --script res://benchmark/tests/EditorSwitchCheck.gd
Write-Output $LASTEXITCODE
```

마지막 `EditorSwitch` 집계의 `failures=0`, 종료 코드 0, 콘솔 오류와 경고 유무를 확인한다. 검사에서는 실제 Defense 씬을 별도 로드해 교체 경로도 확인한다. 창 모드 화면과 임시 프로젝트는 콘솔의 `Switch fixtures` 폴더에 남는다.

관련 검사에는 [테스트 플레이](../benchmark/tests/DefensePlaytest.md), [지형 및 시각화](../benchmark/tests/DefenseTerrainCheck.md), [여러 지형 통합](../benchmark/tests/DefenseTerrainSuite.md)이 있다.
