---
summary: "YP 포크 운영 절차 — 작업 중 검증, 업스트림 PR 흡수, 다중 에이전트 머지 게이트와 베타/정식 판정."
read_when:
  - 코드 변경을 끝내고 PR 을 올리기 전 (검증 단계)
  - chattymin/PokeTokenBar 의 PR·커밋을 가져올 때
  - PR 을 머지하려 할 때 (머지 게이트)
  - 머지된 변경을 베타로 낼지 정식으로 낼지 정할 때
---

# YP 포크 운영 절차

YP 는 멈춘 업스트림(chattymin/PokeTokenBar, 마지막 push 2026-11-06)의 독립 포크다.
내부 Swift 모듈·폴더 이름은 `PokeTokenBar` 를 유지한다 — 업스트림 PR 이 충돌 없이 cherry-pick 되게.
사용자에게 보이는 이름·ID·경로는 `Sources/PokeTokenBar/Core/AppBrand.swift` 한 곳에서만 바꾼다.

## 1. 작업 중 검증 (모든 PR)

PR 을 올리기 전에 아래를 **실제로 실행하고 결과를 PR 본문 `Test plan` 에 적는다.** "돌렸을 것"은 증거가 아니다.

| 단계 | 명령 | 언제 |
|---|---|---|
| 빌드 | `swift build` | 항상 |
| 테스트 + 로직 코어 커버리지 | `./scripts/test-gate.sh` | 항상 |
| 스크립트 테스트 | `python3 -m unittest discover -s scripts/tests` | `scripts/` 를 건드렸을 때 |
| 실앱 스모크 | `./scripts/e2e.sh` | 앱 기동·메뉴바·저장 경로·번들 설정을 건드렸을 때 (GUI 세션 필요) |
| 새 분기 확인 | `xcrun llvm-cov show … --show-regions` 로 `^0` 확인 | 새 조건 분기를 넣었을 때 (CLAUDE.md 결함 대응 3단계) |

- Xcode 라이선스 미동의로 `swift build` 가 막히면 사용자에게 `sudo xcodebuild -license accept` 실행을 요청한다.
  Command Line Tools(`DEVELOPER_DIR=/Library/Developer/CommandLineTools`)로는 우회되지 않는다 —
  SwiftUI 매크로 플러그인(`SwiftUIMacros`)이 없어 `@State` 에서 컴파일이 실패한다(2026-12 확인).
- `e2e.sh` 는 사용자의 GUI 세션을 쓴다 — YP 를 /Applications 에 설치·실행하고 메뉴바 아이콘을 자동 클릭해
  포커스를 뺏을 수 있다. **실행 직전에 사용자에게 지금 돌려도 되는지 묻는다.** 빌드·단위 테스트는 묻지 않는다.
- 실패를 숨기지 않는다. 실패한 단계·출력은 그대로 보고한다.

## 2. 업스트림 PR 흡수

- **업스트림 PR 하나 = YP PR 하나.** 여러 개를 묶지 않는다 (되돌리기·리뷰 단위 유지).
- 가져오기: `git fetch upstream pull/<N>/head:upstream-pr-<N>` → `main` 에서 새 브랜치 →
  `git cherry-pick $(git merge-base upstream/main upstream-pr-<N>)..upstream-pr-<N>` (PR 의 전체 커밋 범위.
  PR 안에 merge 커밋이 있으면 건너뛰거나 `-m 1`). cherry-pick 은 원작자를 author 로 보존한다.
- 우리 쪽 적응(브랜드 문자열 → `AppBrand`, 충돌 해결)은 원작자 커밋을 고치지 말고 **별도 커밋**으로 얹는다.
- PR 제목은 원 제목을 유지하되, 영어 Conventional Commits 형식이 아니면 그 형식으로 고친다(CLAUDE.md 우선).
  본문에 `Upstream: chattymin/PokeTokenBar#<N>` 과 원작자를 적는다.
- 스쿼시 머지는 author 를 머지한 사람으로 바꾸므로, 스쿼시 커밋 메시지에 원작자를
  `Co-authored-by: <login> <<id>+<login>@users.noreply.github.com>` 로 남긴다
  (`gh api users/<login> --jq .id` 로 id 확인). 릴리스 노트 Contributors 의 근거가 된다.
- 우선순위: 사용자 체감 결함·새 모델 대응(가격·한도) > 버그 수정 > 기능. 브랜드 문자열이 섞여 오면
  `AppBrand` 참조로 바꾼다.

## 3. 머지 게이트 — 다중 에이전트 합의

머지 전에 **서로 독립된 리뷰 에이전트 3개**를 병렬로 띄운다. 각자 diff 를 직접 읽게 하고(결론을 미리 주지 않는다)
아래 관점 하나씩을 맡긴다.

1. **정확성·회귀** — 버그, 엣지 케이스, 테스트가 트리거 분기를 실제로 밟는지.
2. **사용자 영향·호환성** — 기존 세이브/설정/업스트림 이전, UI, 성능·배터리, 프로바이더 확장 규약.
3. **릴리스 위험** — 배포 시 깨질 수 있는 것(번들·서명·업데이트 경로·외부 API 의존), 롤백 난이도.

각 에이전트는 다음 두 가지를 반드시 낸다.

- `merge`: `approve` / `block` (+ 근거). `block` 은 재현 가능한 구체 문제가 있을 때만.
- `channel`: `beta` / `stable` (+ 근거).

판정:

- **머지는 만장일치 `approve` 일 때만.** 하나라도 `block` 이면 고치고 3 에이전트를 다시 돌린다.
- **채널은 다수결, 동률·불확실이면 `beta`.** 다음 중 하나라도 해당하면 투표와 무관하게 `beta`:
  세이브·설정 이전, 번들 ID·서명·로그인 항목·업데이트 경로 변경, 새 외부 API 의존, 사용량 집계 로직 변경.
- 머지를 수행하는 에이전트가 판정 결과(관점 / merge / channel / 핵심 근거 한 줄 표)를 PR 코멘트로 남긴 뒤 머지한다.
- `approve` 에 딸린 비차단 제안은 반영해도 되며, 반영 후 재리뷰는 `block` 이 있었을 때만 필수다.

## 4. 베타와 정식 배포

- 베타: 태그 `vX.Y.Z-beta.N`, GitHub **prerelease** 로 올린다. `release.sh` 는 베타를 지원하지 않으므로(버전 형식에서
  거부) 수동으로 한다: `./scripts/build-app.sh` → `ditto -c -k --keepParent build/YP.app build/YP.zip` →
  `gh release create vX.Y.Z-beta.N build/YP.zip --repo Stephan1226/YP --prerelease --title "YP vX.Y.Z-beta.N" --notes-file <notes>`. 업데이트 확인은 `releases/latest` 를 보고
  `normalizedReleaseVersion` 이 prerelease 태그를 거부하므로 정식 사용자에게는 알림이 가지 않는다.
  brew cask 는 갱신하지 않는다.
- 정식: `release.sh` 절차 (`release-workflow.md`). 베타로 나갔던 변경은 문제 리포트가 없을 때 정식에 포함한다.
