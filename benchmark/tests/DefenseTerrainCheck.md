# 사용자 Defense 지형 회귀 검사

Godot 4.7.2에서 프로젝트 임포트를 마친 뒤 저장소 루트에서 실행한다.

```powershell
$godot = 'C:\DevTools\Godot\Godot_v4.7.2-stable_win64_console.exe'
& $godot --path . --headless --quit-after 600 --script res://benchmark/tests/DefenseTerrainCheck.gd
Write-Output $LASTEXITCODE
```

종료 코드 0, 마지막 줄의 `Terrain checks=56 failures=0`, 오류 및 경고 유무를 함께 확인한다. 시간 제한으로 조기 종료되면 마지막 집계가 나오지 않는다. 기존 내장 맵과 캠페인 회귀는 [DefensePlaytestCheck](DefensePlaytest.md)로 별도 확인한다.

- 매 실행마다 콘솔의 Terrain fixtures 경로 아래에 1152×768 배경과 마스크를 생성한다. 검사 중 방금 생성한 프로젝트의 캐시를 변조해 복구를 검사한다. 내장 맵과 기존 프로젝트에는 저장하지 않는다. 정상 종료 후 project 폴더를 에디터에서 열 수 있다. 다른 환경으로 복사했다면 다시 베이킹한다.
- land.png와 portals.png가 기본 쌍이다. 128px 폭의 꺾인 통로에서 Portal 0은 Region 0과 1, Portal 1은 Region 1과 2를 연결한다. narrow.png는 두 번째 통로를 48px로 줄인다. halfSize 16만 통과해야 한다. none, invalid, mixed, blocked 마스크는 모두 실행이 차단되어야 한다.
- 기본 쌍에서는 halfSize 16·32 경로를 개별 검사한 뒤 새 계측기로 실제 몬스터의 추격을 측정한다. graph는 선택된 계층 경로 수, grid는 전체 Grid 대체 호출 수다. Anchor 연결을 위한 지역 탐색은 grid에 포함하지 않는다. graph 양수, grid 0, crossed=[0, 1], 지휘소 HP 감소를 모두 확인한다.
- 전투는 매니저에 1/60초 간격으로 최대 1200틱을 전달한다. 이 검사는 기능 검증용이다. 프레임 성능은 측정하지 않는다.

## 지형 보기와 오류 안내 회귀 검사

NavigationViewCheck는 위 검사에서 사용하는 이미지 생성과 가져오기를 재사용한다. 각 명령의 종료 코드 0과 마지막 NavigationView 집계의 failures=0을 함께 확인한다.

```powershell
& $godot --path . --headless --quit-after 1200 --script res://benchmark/tests/NavigationViewCheck.gd
Write-Output $LASTEXITCODE
& $godot --path . --rendering-method gl_compatibility --windowed --resolution 1440x810 --quit-after 1200 --script res://benchmark/tests/NavigationViewCheck.gd
Write-Output $LASTEXITCODE
```

창 모드는 콘솔의 View fixtures 폴더에 regions.png, narrow_view.png, error_view.png를 저장한다. Region 강조와 Anchor, 32px 통행 경고, 불완전한 Portal의 오류 위치를 각각 확인한다. 스폰 접근 실패 사례는 두 Portal 사이의 통로를 막아 생성한다.
