# 작업 지시서: 평가원 모의고사 추출·검수 이어서 하기 (2016~2020)

> 2026-11-28, Cursor 세션에서 작성. 다른 에이전트(Codex)가 이어서 작업할 때 읽는다.
> 설계와 지난 실행 기록은 `docs/architecture/mock-exam.md`(모의고사)와
> `docs/architecture/textbook-review.md`(검수 규칙)에 있다. 이 문서는 "지금 어디까지 했고,
> 다음에 무엇을 어떤 순서로 돌리는지"만 적는다. 두 문서와 다르면 그 문서가 맞다.
> 저장소 규칙은 `AGENTS.md` 를 따른다(사장님께 드리는 답은 한국어).

## 0. 한 줄 요약

고3 기출 가운데 수능은 2016~2023 을 모두 추출·검수했고 사장님이 확정까지 했다.
남은 것은 **2016~2020 평가원 모의고사**다. 아직 한 번도 돌리지 않았다(초안 상태).
매니저앱과 같은 서비스로 도는 배치 도구(`apps/yggdrasill_manager/tool/textbook_batch.dart`)로
회차를 돌리고, 가형·나형에 같이 실린 문항을 합치고, 막힌 문항을 정리해 보고하면 된다.
**확정은 하지 않는다.** 확정은 사장님이 매니저앱에서 한다.

## 1. 범위와 지금 상태 (2026-11-28 조회)

사장님 지시 문구는 "9월 모의고사 2016까지 추출 및 검수"다. 처음 요청은 "6월 평가원, 9월
평가원, 수능"이었으므로 6월도 같은 절차로 남아 있다. **9월 5회차를 먼저 하고, 6월 5회차는
사장님께 범위에 넣을지 확인한 뒤에 한다.**

### 1-1. 이번에 돌릴 회차 — 9월 평가원 (5회차)

모두 가형·나형 시험지다(구간 `ga`, `na`, 각 30문항). 상태 `draft`, 시험지 파일 4개(문제·해설 ×
가형·나형)는 올라와 있고 문항 자리는 0개다.

| 회차 | 회차 id |
|---|---|
| 2020 9월 | `5f1a1cd4-3474-485f-92e6-7c496afb398b` |
| 2019 9월 | `a66787a1-f8d5-4f1e-9256-841f9d531d01` |
| 2018 9월 | `dbe77bb2-1bb5-4035-8aa2-199ca487552d` |
| 2017 9월 | `f6aed327-8a61-484b-aeff-b75f63a9cb2f` |
| 2016 9월 | `1fae6b32-d514-4b02-adf7-eaa8904dfbdb` |

### 1-2. 사장님 확인 뒤 — 6월 평가원 (5회차, 같은 상태)

| 회차 | 회차 id |
|---|---|
| 2020 6월 | `0474d8bc-25fe-4007-a729-2a446f56047c` |
| 2019 6월 | `2c5594ee-5c42-429e-9cad-787d48b305b8` |
| 2018 6월 | `530d5d62-874e-434e-8171-2ecc690cd139` |
| 2017 6월 | `d298be77-3b02-4ca7-bbe7-54350e6eb91b` |
| 2016 6월 | `a4699395-937c-4637-8953-3169f94461dd` |

`exam_year` 는 시험을 본 해다(2020 9월 = 2021학년도 9월 모의평가).

### 1-3. 이미 끝난 것 (손대지 않는다)

- 수능 2016~2023: 모든 구간 확정됨. 2016~2020 수능은 가형·나형 같은 문항을 합친 상태다
  (2020 은 5쌍, 2016~2019 는 3쌍씩).
- 2024~2026 고3 전 회차: 확정됨.

### 1-4. 검수는 끝났고 사장님 판단만 남은 것 (참고)

2021~2023 의 6월·9월 평가원 6회차는 `reviewing` 상태다. 준비됨 252/276 이고, 남은 24문항은
모두 "해설 논리 오류"(일부는 "교정 의견 처리 필요"가 같이 있음)다. 이것은 사장님이 앱에서
교정할지 그대로 둘지 고르는 항목이라 에이전트가 고치지 않는다.

| 회차 | 준비됨 | 남은 문항 |
|---|---|---|
| 2023 6월 | 43/46 | 공통 21, 확통 26, 기하 28 |
| 2023 9월 | 43/46 | 공통 15, 미적 29, 기하 30 |
| 2022 6월 | 41/46 | 공통 8·20·22, 미적 29, 기하 29 |
| 2022 9월 | 41/46 | 공통 22, 확통 25·30, 미적 30, 기하 30 |
| 2021 6월 | 43/46 | 공통 6·22, 기하 30 |
| 2021 9월 | 41/46 | 공통 14·15·22, 기하 26·28 |

이 회차들의 구간 상태에 예전 실행의 오류 문구(Edge 500, `Missing $ inserted`)가 남아 보일 수
있다. 해당 문항은 그 뒤 다시 검수되어 위 24문항 말고는 준비됨이다.

## 2. 시작하기 전에

### 2-1. 환경

- 작업 PC 는 Windows, 셸은 PowerShell. 저장소는 `c:\Users\harry\Yggdrasill`, 브랜치 `main`.
- pm2 프로세스가 모두 `online` 이어야 한다: `ygg-gateway`, `ygg-pb-api`, `ygg-pb-extract`,
  `ygg-pb-figure`, `ygg-pb-export`, `ygg-mqtt`, `ygg-question-render`, `ygg-mock-exam`.
  추출은 `ygg-mock-exam`, 카드 찍기는 `ygg-pb-api` 가 한다. `pm2 jlist` 로 확인한다.
- 배치 도구 로그인: 사장님 계정 세션이 저장소 밖
  `%LOCALAPPDATA%\Yggdrasill\textbook_batch_session.json` 에 있다(2026-11-28 에 조회가 됐다).
  만료됐으면 `apps/yggdrasill_manager` 에서 `.\tool\textbook_batch.ps1 login` — 메일 인증번호가
  필요하므로 사장님께 부탁한다. 이 파일 내용은 출력하지도 커밋하지도 않는다.
- 원본 PDF 를 찍으려면 매니저앱 Windows 빌드 폴더의 `pdfium.dll` 이 필요하다
  (`apps/yggdrasill_manager/build/windows/x64/runner/Debug`, 지금 있다). 없으면 사장님이
  매니저앱을 한 번 빌드·실행해야 한다.
- TeX Live(xelatex)와 poppler(`pdftoppm`, `pdfinfo`)가 설치되어 있다.
- 게이트웨이의 로컬 스크립트는 `gateway/.env` 의 키를 쓴다. 키를 출력하거나 커밋하지 않는다.

### 2-2. 꼭 지킬 규칙

- **배치는 한 번에 하나만.** 다른 배치(`textbook_batch`)가 돌고 있는지 먼저 확인한다.
  사장님이 `flutter run -d windows` 로 매니저앱을 띄워 두고 있고, 다른 에이전트가 앱과
  게이트웨이를 같이 고치고 있다(공유 파일은 고치기 직전에 다시 읽고, 작게 고친다).
- **배치가 도는 동안 pm2 프로세스를 재시작하지 않는다.**
- **DB 쓰기·배포·마이그레이션은 사장님 승인을 받고 한다.** 아래 절차에서 "승인"이라고 적은
  단계가 그것이다. 조회는 읽기 전용으로 한다.
- **검수 기준을 바꾸거나 준비됨 예외를 넣지 않는다.** 필요해 보이면 사장님께 묻는다.
- 문제가 보이면 원인 분석 → 해결책 제시 → 사장님이 고름 → 수정 순서로 한다. 선택지는 쉬운
  말로 적는다.
- 원본 PDF 는 바꾸지 않는다. 확인하려고 내려받은 PDF 는 저장소 밖에 둔다.
- 사람이 고친 값은 AI 재실행이 덮어쓰지 않는다(도구가 지킨다. 손으로 DB 를 고쳐 우회하지 않는다).
- 커밋은 사장님이 시킬 때만 한다. `.env*`, 키, 세션 파일은 절대 커밋하지 않는다.
- 사장님은 사용 비용을 걱정한다. 큰 파일 전체 읽기, 넓은 검색, 긴 출력은 피한다
  (배치 출력은 아래처럼 걸러서 본다).
- 확인하지 못한 것은 확인하지 못했다고 보고한다.

## 3. 절차

명령은 모두 `apps/yggdrasill_manager` 에서 실행한다. `<단계>` 와 `<값>` 만 바꾼다.

```powershell
$env:PATH = "$PWD\build\windows\x64\runner\Debug;$env:PATH"
flutter test tool/textbook_batch.dart -r expanded --timeout none `
  --dart-define=BATCH_STEP=<단계> --dart-define=BATCH_VALUE=<회차 id, 쉼표 구분> 2>&1 |
  Select-String -Pattern '결과 파일|: 완료 ·|오류|Some tests failed|All tests passed|준비 안 됨' |
  ForEach-Object { $_.Line.Substring(0, [Math]::Min(240, $_.Line.Length)) }
```

결과는 `apps/yggdrasill_manager/build/textbook_batch/<단계>-<시각>.json` 에 남는다
(`runs`, `sections`, `items`). 화면 출력보다 이 파일을 읽는 편이 정확하다. 단계 설명은
`tool/textbook_batch.dart` 머리 주석에 있다.

### 3-1. 한 회차로 먼저 확인한다

2020 9월 한 회차만 `BATCH_STEP=mock` 으로 돌리고 결과를 사장님께 보고한 뒤 나머지를 돌린다.
`mock` 은 매니저앱의 "검수 시작"과 같다: 구간 문서·작업 지시 → 추출 → 문항·정답·해설 위치
준비 → AI 검수 → 준비됨 판정. 확정은 하지 않는다.

- 걸리는 시간: 2021~2023(회차당 46문항)은 3회차 한 묶음에 43~52분이었다. 가형·나형 회차는
  60문항이다. 가형·나형 회차의 시간은 따로 적어 두지 않았다.
- 오래 걸리므로 백그라운드로 돌리고 `All tests passed|Some tests failed` 가 나올 때까지 기다린다.

### 3-2. 결과 확인

`BATCH_STEP=mock_status` (쓰기 없음)로 구간별 준비됨 수와 막힌 이유를 본다. 먼저 볼 것:

- 가형·나형 각각 문항 30, 정답 30, 해설 30 이 빠짐없이 준비됐는가.
- **`준비됨 0/0`** 인 구간: 준비 단계가 돌지 않은 것이다(네트워크가 끊겼을 때 있었다).
  `mock_prepare`(`BATCH_ONLY=na` 처럼 구간 지정) 뒤 `mock_continue` 를 돌린다.
- 구간 오류에 Edge 500(`internal_error`)이 있으면 그 묶음의 검수가 빠졌을 수 있다.
  `mock_continue` 를 한 번 더 돌리면 대개 채워진다.
- 추출 자체가 실패하면 `ygg-mock-exam` 로그를 본다. 2017 수능은 해설 PDF 의 객체 참조가
  깨져 쪽 수를 세지 못했고, `pdfinfo` 로 세도록 고쳐 두었다. 같은 해 평가원 PDF 에서 다른
  증상이 나오면 원인을 보고하고 고칠지 묻는다.

### 3-3. 손볼 문항 정리

준비됨이 아닌 문항을 막힌 이유별로 나눈다.

| 막힌 이유 | 할 일 |
|---|---|
| 해설 논리 오류, 교정 의견 처리 필요 | 사장님이 앱에서 고른다. 목록으로만 보고한다. |
| 렌더 엔진 수정 필요(코드 수정 필요) | 원인을 분석해 해결책을 사장님께 올린다. 엔진을 고쳤으면 pm2 로 `ygg-pb-api`, `ygg-pb-export`, `ygg-question-render` 를 재시작하고 `mock_engine_recheck` 로 그 문항만 다시 대조한다(`mock_continue` 는 이 문항을 다시 찍지 않는다). |
| V2 렌더 이상, 문항 검수 미통과 | 지적 내용을 읽고 원본과 카드를 직접 비교한다. 데이터 문제면 수정안을 사장님께 올리고, 승인된 본문은 `mock_stem` 으로 넣은 뒤 `mock_continue`. |
| 문항 카드 없음 | 카드 조판이 실패한 것이다. `ygg-pb-api` 오류 로그의 TeX 줄을 보고 본문 문제인지 엔진 문제인지 가른다. |
| 메타 누락(구 교육과정) | 고치지 않는다. 목록으로만 보고한다(사장님 결정). |

`mock_continue` 는 확정하지 않은 구간을 AI 검수 단계부터 다시 돌린다. 손볼 문항만 다시 검수하고,
`BATCH_ONLY=ga` 처럼 구간을 고를 수 있다. 다시 돌릴 때마다 AI 비용이 드니 고친 것이 있을 때만 돌린다.

원본과 비교할 때 쓸 수 있는 읽기 전용 도우미(임시 파일, `gateway` 에서 실행):

- `node tmp_mock_orig.mjs <회차 id> <구간> <번호> <이름>` — 시험지 PDF 에서 그 문항 자리만
  잘라 `gateway/build_side/<이름>.png` 로 둔다(PDF 는 `%LOCALAPPDATA%\Yggdrasill\tmp_books` 에 받는다).
- `node tmp_status_sum.mjs <결과 json>` — 준비 안 된 문항을 한 줄씩 적는다.
- `node tmp_analysis_dump.mjs <crop id> [자를 길이]` — 그 문항의 검수 기록(반영 대기 값, 렌더
  판정, 수정안)을 적는다.

### 3-4. 가형·나형 같은 문항 연결

`gateway` 에서 실행한다. AI 를 쓰지 않는다.

```powershell
node scripts/mock_exam_link_legacy.mjs --exam <회차 id>[,<회차 id>]
```

- 그냥 돌리면 찾은 쌍만 보여 준다. 같은 문항 쌍과 "비슷하지만 연결하지 않은 쌍"을 사장님께
  보여 드리고 **승인을 받은 뒤** `--apply` 를 붙여 적는다.
- 지난 결과: 2020 수능 5쌍, 2016~2019 수능은 회차마다 3쌍이었다. 평가원도 비슷할 것으로
  예상하지만 확인된 것은 아니다.

### 3-5. 같은 문항 합치기

두 구간의 검수가 끝난 뒤, 확정하기 전에 한다. `gateway` 에서 실행한다.

```powershell
node scripts/mock_exam_merge_same.mjs --exam <회차 id>[,<회차 id>]            # 바뀔 내용만 보여 준다
node scripts/mock_exam_merge_same.mjs --exam <회차 id>[,<회차 id>] --apply    # 합친다 (승인 필요)
```

- 미리보기 결과를 사장님께 보여 드리고 **승인을 받은 뒤** `--apply`.
- 합치면 한쪽 구간의 문항·크롭·검수 기록이 지워지고 그 자리는 다른 구간의 문항을 가리킨다.
  지우기 전 기록은 `%LOCALAPPDATA%\Yggdrasill\merge_backup` 에 JSON 으로 남는다.
- 되돌리기 스크립트(`mock_exam_merge_restore.mjs`)는 실제 DB 에 돌려 본 적이 없다. 쓰지 말고
  사장님께 먼저 알린다.
- 합친 뒤 구간 문항 수가 줄어 보이는 것은 정상이다(예: 2020 수능 가형 29, 나형 26).

### 3-6. 합친 자리 확인

```
BATCH_STEP=mock_slot_check  BATCH_VALUE=<회차 id>     (쓰기 없음)
```

합친 자리마다 그 시험지 원본(`_original.png`)과 자리 값으로 찍은 카드(`_slot_card.png`)가
`apps/yggdrasill_manager/build/textbook_batch/slot` 에 생긴다. 두 장을 직접 비교한다
(선지 순서, 배점, 단답형 발문). 다르면 원인을 분석해 보고한다.

### 3-7. 보고

회차마다 아래를 한국어로 보고한다.

- 구간별 준비됨 수(가형 n/30, 나형 n/30. 합친 뒤에는 줄어든 분모).
- 남은 문항 목록과 막힌 이유.
- 연결·합친 쌍, 연결하지 않은 비슷한 쌍.
- 메타 누락 목록.
- 직접 눈으로 확인한 것과 확인하지 못한 것.
- 마지막에 Think 에 저장할 기억 문구(사장님이 Think 에 전달한다. Think 결정을 먼저 받을
  필요는 없다고 하셨다).

그리고 `docs/architecture/mock-exam.md` 끝에 이번 실행 기록을 지난 실행과 같은 형식으로 적는다.

## 4. 이번 작업에서 이미 고쳐 둔 것 (다시 고치지 않는다)

자세한 내용은 `mock-exam.md` 의 "Print differences found by the slot check", "Table fixes",
"2016–2019 수능 run" 과 `textbook-review.md` 에 있다.

- 표 옆 배치: "오른쪽 …표를 이용하여" 문항의 표를 본문 옆에 둔다. 기본으로 켜져 있다
  (`PB_XELATEX_AUTO_TABLE_SIDE=0` 으로 끔). 교재 문항은 첫 줄부터, 그 밖은 본문 끝부분 옆.
- 표: `\multirow`, `\diagbox{왼쪽 아래}{오른쪽 위}`, 줄 끝의 `\` 하나, 상자 안의 표,
  윗첨자 안 한글, 중괄호 안 절댓값.
- AI 본문 수정 지시문에 표 형식(tabular 전체)을 적었다. AI 가 실제로 그 형식을 지키는지는
  아직 사례가 없다. 표를 `a | b` 줄로 적어 카드가 안 찍히면 2019 수능 나형 13 과 같은 경우다.
- 해설을 교정한 문항은 교정한 문장이 원본 해설과 다른 것을 렌더 이상으로 보지 않는다.
- 본문 글줄 속 작은 그림: 자를 때 딸려 온 옆 글자 조각을 지운다. 사장님이 매니저앱을 다시
  빌드한 뒤부터 앱에서도 적용된다.
- 해설 그림 최대 12개, cases 조건 줄바꿈 폭 규칙, `(가)` 뒤 이름 곧은 글자, 표 칸의 `\text{P}`.

## 5. 알려진 한계와 확인하지 못한 것

- 문항별 단계(`snapshot`, `finish` 등)를 가형·나형 구간에 쓰는 방법은 확인하지 못했다.
  `BATCH_BOOK=<구간 문서 id>`, `BATCH_GRADES=나형`, `BATCH_OPEN=true` 로 `snapshot` 을 돌렸더니
  대상을 찾지 못했다(2021~2023 의 공통·선택 구간에서는 이 방법으로 `finish` 가 됐다).
  카드를 직접 보려면 `mock_slot_check` 결과나 매니저앱 화면을 쓴다.
- 문제은행에 저장된 카드 이미지는 일괄로 다시 찍지 않았다. 카드 요청이 들어올 때 새 엔진으로 찍힌다.
- `\multirow` 안에 표가 또 있는 문항(고쟁이 255)은 찍히지 않는다.
- 추출 지시문은 병합·대각선 칸이 있는 표를 그림(`[그림]`)으로 뽑으라고 한다. 엔진은 이제
  `\multirow`·`\diagbox` 를 찍을 수 있지만 지시문을 바꿀지는 사장님께 묻지 않았다.
- 합친 회차에서 추출이나 준비를 다시 돌리는 경로는 가짜 데이터 테스트만 했다. 합친 뒤에는
  `mock`·`mock_restart`·`mock_prepare` 를 그 회차에 다시 돌리지 않는 편이 안전하다.
- pb-api 로그에 정답 이미지 채우기 실패("Undefined control sequence")가 재시작 때마다 남는다.
  원인은 조사하지 않았다.

## 6. 임시 파일

지난 세션이 남긴 임시 파일이 있다. 3-3 의 도우미 세 개는 계속 쓸 수 있다. 작업이 모두 끝나면
사장님께 확인받고 지운다.

- `gateway/tmp_side_render.mjs`, `tmp_q_render.mjs`, `tmp_stem_fix.mjs`, `tmp_stem_apply.mjs`,
  `tmp_orig_crop.mjs`, `tmp_mock_orig.mjs`, `tmp_side_tex.mjs`, `tmp_line_gaps.mjs`, `tmp_keys.mjs`,
  `tmp_slot_sheet.mjs`, `tmp_status_sum.mjs`, `tmp_staged_stem.mjs`, `tmp_real_path.mjs`,
  `tmp_na13_fix.mjs`, `tmp_na13_txt.mjs`, `tmp_analysis_dump.mjs`, `tmp_inline_fig.mjs`
- `gateway/build_side/` (찍어 본 이미지와 목록)
- 저장소 밖: `%LOCALAPPDATA%\Yggdrasill\tmp_books` (내려받은 교재·시험지 PDF)

`gateway` 에는 이 목록에 없는 `tmp_*`·`.tmp_*` 파일도 있다. 누가 만든 것인지 확인하지 못했으니
지우지 않는다. 남겨 두는 것: `%LOCALAPPDATA%\Yggdrasill\merge_backup`(합치기 백업),
`stem_fix_backup_20261123.json`(본문 13문항 수정 전 값).
