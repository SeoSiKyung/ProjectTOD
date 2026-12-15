# 디펜스 테스트 플레이 재측정

저장소 루트에서 임포트가 끝난 프로젝트와 Godot 4.7.2 stable 공식 콘솔 빌드를 사용한다. 다른 벤치마크와 동시에 실행하지 않는다. 각 명령은 새 프로세스로 실행하며 게임 데이터, 맵, Navigation 베이크 결과를 변경하지 않는다.

```powershell
$godot = 'C:\DevTools\Godot\Godot_v4.7.2-stable_win64_console.exe'
git rev-parse HEAD
git status --short
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
& $godot --path . --log-file "$env:TEMP\tod-check-$stamp.log" --headless --quit-after 1500 --script res://benchmark/tests/DefensePlaytestCheck.gd
$checkExit = $LASTEXITCODE
Write-Output "Check exit $checkExit"
& $godot --path . --log-file "$env:TEMP\tod-benchmark-$stamp.log" --headless --quit-after 1500 --script res://benchmark/tests/DefensePlaytestBenchmark.gd
$benchExit = $LASTEXITCODE
Write-Output "Benchmark exit $benchExit"
```

종료 코드 0과 콘솔의 `DefensePlaytestCheck failures=0`, `DefensePlaytestBenchmark PASS`를 모두 확인한다. 오류·경고, 시간 초과, 결과 행 누락, 목표 수와 peak 불일치가 있으면 비교에서 제외하고 원인을 기록한다. `--quit-after`는 비정상 실행 시 프레임 수 제한이다. 실행 시간 제한은 별도다.

## 고정 조건

- 최초 5단계 구현 당시의 측정 절차를 복원했다. 재실행 장치는 Windows, Intel Core i7-1260P다. 최초 실행의 전원 설정, 백그라운드 부하 및 CPU 클록은 기록되지 않았다. 비교 시 같은 장치·빌드·전원 모드에서 Git 버전과 로그를 함께 남긴다.
- 에디터를 한 번 생성하고 10, 50, 100, 200, 500마리 순으로 각 한 번씩 테스트 플레이를 시작한다. 조건마다 전투 씬을 다시 생성하고 종료 후 세 프로세스 프레임을 기다린다. 별도 준비 틱은 없다.
- 기본 2.png와 2_navigation.res, 지휘소 (576, 192), 인구 100. 셀 (4, 2)의 (576, 320)에 캐릭터 Key 2를 배치 인자 100으로 배치하고 설치물 없이 용병 Key 0을 지휘소에 배정한다. 전투 속도 1배, 물리 60Hz, 매니저 타이밍 진단 비활성화.
- 오크 Key 1001을 행당 최대 100마리씩 기본 Key 0, 1, 2 순으로 순환한다. 위치는 (800, 1000), (600, 800), (400, 800)이다. 200마리까지 모든 행은 0ms, 500마리는 0·100·200·300·400ms에 100마리씩 예약한다.
- 자동 물리 콜백을 끄고 같은 프레임에서 `DefenseSceneManager._physics_process(1.0 / 60.0)`를 90회 직접 호출한다. 매 호출 직전과 직후 `Time.get_ticks_usec()` 차이를 쓴다. 스폰, 이동, 타게팅, 전투 등 콜백 안의 동기 처리를 포함한다. 렌더링, 다른 노드의 별도 프레임 처리, 초기화, 아군 배치, 종료, 생존 수 읽기는 제외한다. `init_us`는 에디터의 `_Play()` 호출만 별도로 측정한다.
- 출력 단위는 µs다. 평균은 합계/90, P95는 오름차순 0부터 시작하는 인덱스 85, 최대는 마지막 값이다. 최초 스크립트의 평균은 정수 µs까지 기록했다. 아래 표는 ms로 환산했다. 90틱 동안 실제 엔진 프레임 번호는 진행되지 않는다. FPS나 장시간 성능을 추정하는 용도로 사용하지 않는다.

## 2026-12-15 기준값

| 최대 생존 | 최초 평균 ms | 최초 P95 ms | 최초 최대 ms | 복원 후 평균 ms | 복원 후 P95 ms | 복원 후 최대 ms |
|---:|---:|---:|---:|---:|---:|---:|
| 10 | 1.74 | 2.38 | 26.10 | 2.71 | 3.35 | 40.80 |
| 50 | 8.94 | 12.36 | 41.64 | 10.95 | 15.49 | 91.08 |
| 100 | 21.32 | 26.01 | 64.62 | 21.66 | 25.45 | 73.46 |
| 200 | 47.80 | 59.21 | 120.01 | 53.41 | 83.37 | 130.93 |
| 500 | 117.49 | 173.50 | 219.57 | 120.39 | 179.98 | 217.25 |

두 실행 모두 5개 조건에서 각 90틱을 완료했고 목표 생존 수에 도달했다. 실패·시간 초과는 없었다. 조건별 단일 실행이므로 결과 차이를 최적화 효과로 해석하지 않는다. 후속 측정은 기존 기준값을 유지하고 실행별 원본 로그와 조건을 추가한다.

## 회귀 검사 관리

`DefensePlaytestCheck.gd`는 독립 실행·캠페인 1주기 CSV, 잘못된 수량, 배치 실패, 편집 위치, 시간별 등장 순서, 일시정지 종료와 편집 상태 복원을 검사한다. CSV나 기본 맵을 의도적으로 변경하면 기대값과 측정 조건을 검토한다. 성능 수치는 자동 합격 기준으로 쓰지 않는다. 창 모드의 버튼·입력·승패 화면은 별도 확인한다.
