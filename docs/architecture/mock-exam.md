# Mock Exam Past Papers (모의고사 기출)

This note covers importing mock-exam past papers (교육청 학력평가, 평가원 6·9월
모의평가, 수능) from PDFs into the problem bank, keeping crop positions so the
learning app can open the original pages.

Status (2026-10-30): first build. Migration, gateway worker, manager workspace,
and the learning-app resource entry are new.

Status (2026-11-20): the question review (모의고사 검수) was added in the 교재
menu. See "Review" below.

## Owner decisions (2026-10-30)

- **Sources.** Only PDFs: a problem PDF and a solution PDF per file pair. There is
  no HWPX and no separate answer PDF.
- **Organizers.** `edu` (교육청), `kice` (평가원), `csat` (수능).
- **Curriculum.** 2015 revision. Grade 3 has the common part (1~22) and one of
  three electives (23~30): 미적분, 확률과 통계, 기하. Grades 1 and 2 have no
  elective: 30 items, 21 objective and 9 short-answer.
- **One exam, common stored once.** The 확통/미적/기하 problem PDFs repeat the
  common 1~22. An exam stores the common items once and 8 items per elective.
- **Course label.** Common items are labeled `공통` only (no 수학Ⅰ/Ⅱ split), for
  every grade. Only electives show a course. Items have no unit classification,
  the same as 내신 기출.
- **Year.** Both are stored: `exam_year` (시행연도, as in the file name) and
  `school_year` (학년도, grade 3 only, `exam_year + 1`). Apps display `exam_year`.
- **Upload.** Several PDFs at once. File names are parsed into exam, elective,
  and problem/solution, and shown for confirmation before upload.
- **Flow.** Upload runs everything automatically: item crops, answers, solution
  positions, problem-bank extraction. The manager reviews and fixes afterwards in
  the "모의고사 페이지 검수" workspace.
- **Solution crop.** Coordinates on the original solution page, the same as
  textbooks. No solution images.
- **Learning app.** Mock exams appear in the resource list, next to textbooks.

## File names

`{시행연도} 고{학년} {월}월 {교육청|평가원|수능} [({확통|미적|기하|가형|나형})][ - 해설].pdf`

Examples: `2024 고3 11월 수능 (확통).pdf`, `2024 고3 4월 교육청 (확통) -해설.pdf`,
`2020 고3 3월 교육청 (가형).pdf`, `2020 고3 11월 수능 (나형) - 해설.pdf`,
`2024 고1 3월 교육청 - 해설.pdf`. A name that does not parse is shown as an error
and is not uploaded.

Pre-2021 curriculum (`가형` / `나형`, owner decision 2026-11-23):
- Organized into `{시행연도}/` with `(가형)` / `(나형)` in the file name.
- Registered in `mock_exams` + `mock_exam_papers` (`elective = 'ga' | 'na'`) in
  `draft` status by the folder sync, which still does not queue extraction for
  them; the learning app shows `가형` / `나형` cards and opens the original
  problem/solution PDFs.
- Extraction and review (owner decision 2026-11-23, second one the same day):
  each `가형` / `나형` problem paper is one section (`ga` / `na`) of 30
  questions, 1–21 objective and 22–30 subjective, with no `common` section and
  no elective header detection. Such an exam now appears in `모의고사 검수`
  and can be started from there or with the `mock` batch step. Migration
  `20261123230000_mock_exam_legacy_sections.sql` allows the two section values
  on `mock_exam_items` and `mock_exam_sections`.
- Review course label (`mockReviewCourseLabel`, by what the paper covered):
  2020 `가형` `대수+미적분1+미적분2+확률과 통계`, `나형`
  `대수+미적분1+확률과 통계`; 2019 and earlier `가형`
  `대수+미적분1+미적분2+확률과 통계+기하`, `나형`
  `공통수학2+대수+미적분1+미적분2+확률과 통계`. Content that no current course
  has (space vectors, for example) can end as `메타 누락`.
- One export preset per `ga` / `na` section of 30 questions (title
  `수학 영역`, subtitle `가형` / `나형`). The 12-page column counts match the
  2016–2020 고3 originals (수능, 평가원, 교육청, both types):
  `2/2, 2/1, 2/1, 1/1, 1/1, 1/1, 1/1, 1/1, 1/2, 2/1, 1/1, 1/1`.
  `5지선다형` is the first row of page 1's left column, `단답형` is the first
  row of page 9's right column, and `확인 사항` sits at the bottom of page 12's
  right column. The title page stays page 1 only.
- `가형` and `나형` share some questions under different numbers. Both sections
  keep all 30; after review a code comparison records the `가형` twin on the
  `나형` item (`mock_exam_items.same_as_item_id`, `same_as_source`
  `auto` | `manual`). The learning-app problem bank shows one of a pair (see
  the 2020 수능 section below).
- The manager upload dialog's file-name rule does not accept `(가형)` /
  `(나형)`; these files come in through the folder sync only.

## Data

Migration `20261030120000_mock_exams.sql`.

- `mock_exams`: one row per exam (`academy_id, grade, exam_year, exam_month,
  org` unique). `status` moves `draft → queued → running → review` or `failed`;
  `stage` and `progress` show where the worker is.
- `mock_exam_papers`: one row per PDF. `kind` is `problem` or `solution`;
  `elective` is `''` for grades 1·2, else `probstats | calculus | geometry`.
  Files are in the `problem-documents` bucket under
  `{academy}/mock-exams/{exam}/`.
- `mock_exam_items`: one row per item (`exam_id, section, problem_number`
  unique). `section` is `common` or an elective key. Holds the problem crop
  (`paper_id, raw_page, item_region_1k`), the answer, and the solution position
  (`solution_paper_id, solution_raw_page, solution_number_region_1k,
  solution_content_region_1k`). Coordinates are `[ymin, xmin, ymax, xmax]` in
  0~1000, like `textbook_problem_crops`. `choice_number_region_1k` (migration
  `20261120200000_mock_exam_choice_number_region.sql`) is the box around the
  printed choice marks ①~⑤ of the item, written by the review prepare step:
  `null` not read yet, `[]` read but no marks found, four numbers otherwise.
- `mock_exam_sections`: one row per section, linking the `pb_documents` row and
  its extract job.

Manual edits win: `answer_source = 'manual'` and `solution_source = 'manual'`
rows are not overwritten by the worker.

## Pipeline

Worker `gateway/src/mock_exam_worker.js` (pm2 `ygg-mock-exam`) picks up
`queued` exams.

1. **Item crops.** Each problem page is rendered and sent to Gemini, which returns
   item numbers and regions. The common items come from the first problem paper;
   the other papers only contribute items 23 and above. Pages that only hold
   common items are skipped after the first paper.
2. **Answers and solution positions.** Each solution page is sent to Gemini,
   which returns answer boxes, section headers (`[공통]`, `[선택: 확률과 통계]`)
   and solution blocks. Sections carry forward in reading order (left column,
   then right) across pages, so a solution PDF that holds all three electives
   fills all three.
3. **Problem bank.** One `pb_documents` row per section (`source_type_code =
   'mock_past'`, `meta.mock_scope`) and one extract job each. The extract worker
   uses the item pages as expected numbers and the answers as the answer
   sidecar, then writes `pb_question_id` back to the items.
4. **Export presets (`gateway/src/mock_exam/mock_preset.js`).** When a grade-3
   exam has its common 22 and elective 8 `pb_questions` extracted, the worker
   automatically upserts one `pb_export_presets` row (`preset_kind = 'settings'`,
   `render_config.mockExamLinkKey = 'H3|{year}|{month}|{org}|{elective}'`) per
   elective paper (30 questions combined). It fixes the 12-page 2-column slot
   counts (`2/2, 2/1, 2/1, 1/1, 1/1, 1/2, 2/1, 1/1, 1/1, 1/1, 1/1, 1/1`),
   title pages `[1, 9]`, objective/short-answer anchors (`5지선다형` on p.1 & p.9,
   `단답형` on p.6 & p.12, `선택과목(...)` notice on p.8, `확인 사항` on p.12),
   `paperSize = '8절'`, `includeQuestionScore = true`, and the original-style
   `titlePageTopText` (수능 / 평가원 6·9월 모의평가 / 교육청 전국연합학력평가).
   A 2016–2020 고3 `가형` / `나형` preset uses the legacy 12-page counts above
   instead of this elective schedule.

Re-runs set `progress.request`: `all` and `crops` re-queue problem-bank
extraction; `solutions` only re-reads the solution PDFs and keeps the existing
section documents; `problem_bank` only re-queues extraction.

Bulk import from a folder: `node scripts/mock_exam_enqueue.mjs --academy <id>
<pdf> ...` (same file-name rule as the manager dialog). `--register` uploads the
PDFs and leaves the exam in `draft`, so the learning-app card and the manager
list appear without starting extraction. The manager's re-run menu then queues
extraction from those stored PDFs.

The mock-exam worker also watches the Dropbox `- 모의고사` folder (or
`MOCK_EXAM_DIR`) about every 30 seconds and registers new or changed files the
same way, without queueing. The exam desk, after it places a PDF, runs that
register step immediately when this PC has the gateway folder and Node. A file
that arrives only through Dropbox is picked up by the watcher. Exams already in
`review` keep their stored PDFs.

## Manager workspace

The upload-tab header cycles 내신 기출 → 시중교재 → 모의고사. The mock mode keeps
the 내신 layout: the left list (`mock_exam/mock_exam_quick_switch_panel.dart`,
same look as the 내신 tree) goes 학년 → 연도 → 회차 → section document, and the
right side is the existing question table and cards for the selected section's
`pb_documents` row. Review and edits happen there, as for 내신 and textbooks.
The header's 업로드 opens the batch dialog; each exam row has a re-run menu.
Mock documents are kept out of the 내신 tree (`meta.extract_mode =
'mock_exam_pdf'`).

## Learning app

Resources → exam tab → "고N 모의고사" folder (virtual roots
`exam-folder-H{1,2,3}-mock`). Under each grade, a month folder (`3월`, `4월`,
…) appears only when that grade has a paper in that month. The grade folder
shows every month; a month folder shows that month. `MockExamResourceService`
lists every exam that
has a problem paper, including ones still in `draft`. One card per problem
paper, so 고3 has one card per elective (common 22 + that elective's 8; common
pages are the same in every elective paper) and 고1/2 have one card per exam.
The card is the same `ExamPaperCard` as 내신, with the footer "탭하여 번호·문항
보기" above two buttons, 원본 and 해설. 원본 opens the problem PDF
(`mock_exam_papers.kind = problem`). 해설 opens the solution PDF
(`kind = solution`), which holds the answer table and the written solutions
in one file. The viewer fits one whole page on first open and can print or
download that file. There is no separate answer PDF.
Print-pick on a card uses the matching `mockExamLinkKey` preset when one
exists. The paper dialog's 정답 and 해설 checks append the extracted answer
sheet and explanations to that preset PDF. A card with no preset still prints
the stored problem PDF, and those checks append the stored solution file. The
원본 and 해설 buttons stay on the stored files.
A card opens `TextbookExplorerController` only when its questions have
been extracted: grades 1·2 need items, and a grade-3 card needs items in that
elective. It then shows number cards, then item cards. Exams without those
items are cards only, and the original buttons still open. Item cards use the linked
`pb_questions`, which the learning app reads only when `is_published = true`,
so they appear after the manager publishes the section documents. Number cards
work before that.

## Review (모의고사 검수)

Built 2026-11-20. Mock exams go through the same subunit workflow as textbooks
and school exam papers (`docs/architecture/textbook-review.md`): prepare, AI
review, automatic fixes, then the owner confirms. One section document (공통, or
one elective) is one review scope. Manager code:
`services/mock_exam_review_service.dart` (exam and section list, upload, start
review), `screens/textbook/mock_exam_review_panel.dart` (grade panel). Gateway
code: `gateway/src/mock_exam/review_staging.js` (prepare, publish),
`mock_courses.js` (title, curriculum code, course label), `solution_layout.js`
and `solution_evidence.js` (solutions that continue in the next column or
page), `choice_layout.js` (where the choice marks are on the page). Edge code
that is specific to mock exams: `supabase/functions/ai_think/textbook_mock_format.ts`.
Migrations `20261120180000_mock_exam_review.sql` and
`20261120200000_mock_exam_choice_number_region.sql`.

### Owner decisions (2026-11-20)

- **Where.** 교재 menu, a "모의고사" group under "내신기출": 고1·고2·고3 →
  exam → section. "모의고사 업로드" takes several PDFs at once; each grade
  panel has "모두 시작".
- **Start.** An exam uploaded from this menu starts extraction and review on
  its own. Exams that existed before are started with "검수 시작" or "모두
  시작".
- **Exams published before this flow (고3, 8 exams, 352 questions).** Full
  review, not answer-only. They stay published and a confirm applies the
  reviewed values. Figure sizes follow the original, the same rule as
  textbooks.
- **Publishing.** Questions of a section created by the review stay
  unpublished until that section is confirmed. The problem PDF is in the
  learning-app resource list as soon as it is registered.
- **Answer rule.** Three values are compared: the answer table, the answer
  printed in the solution, and the AI answer. Two that agree pass. When all
  three differ the owner picks. So `protectAnswerKey` is off for mock scopes.
- **Concept candidates** (`mockReviewCourseLabel`, 2022-revision courses):

  | Section | Courses |
  |---------|---------|
  | 고3 공통 | 대수 + 미적분1 |
  | 고3 확률과 통계 / 미적분 / 기하 | 확률과 통계 / 미적분2 / 기하 |
  | 고2 3월 | 공통수학1 + 공통수학2 |
  | 고2 other months | 대수 + 미적분1 |
  | 고1 3월 | 중학교 1-1 to 3-2 |
  | 고1 other months | 공통수학1 + 공통수학2 |

- **Curriculum code** (`mockCurriculumCode`). `rev_2022` for 고1 from exam
  year 2025 and 고2 from exam year 2026; `rev_2015` otherwise. 고3 from exam
  year 2027 changes its structure and is decided then.
- **Score.** The review problem card prints `[N점]` like the original, so the
  score is checked against the page. The score is
  `pb_questions.meta.score_point`; the stem never holds it.
- **Solution text.** One printed line of the solution is one line of text.
  The same format applies from now on to textbook solutions and to AI
  solutions of school exam papers. Texts confirmed earlier are left as they
  are.
- **`[출제의도]`.** Always transcribed, as the first line of the solution. The
  head is written `[출제의도]` for every exam, also where the page prints
  `출제의도 :` (평가원 solutions).
- **Figure under the choices.** A figure the page prints below the choices is
  printed below the choices (stem → choices → figure), also for the exams that
  were already published, when their section is confirmed.
- **Point names.** Point names and labels (점 A, 선분 AB, 상자 A) are upright
  as on the page; the engine otherwise prints every Latin letter in italics.
  See "Print conventions set by code".
- **Particle after math (2026-11-21).** A particle or unit the extraction
  left separated from the math before it is attached as on the page
  (`16 명` → `16명`, `A 와` → `A와`). Mock exams only.
- **No line break between math and the word attached to it (2026-11-21).**
  The cards broke a line between a formula and its particle ("상자 A" / "에서
  2개의…") and left an opening parenthesis alone at a line end. This is fixed
  in the V2 engine for every card and PDF, not only mock exams; see
  `textbook-review.md`, "Solution text rules".
- **Failed solution card.** A question whose answer·solution card could not be
  rendered is not 준비됨. The reason is recorded on the question so the cause
  can be fixed and the question re-run. Mock solutions are the base for later
  explanations, so a render failure is fixed, not skipped.

### One section is one review scope

| Review key | Value for a mock section |
|------------|--------------------------|
| book id | `pb_documents.id` of the section document, with a hidden `resource_files` row of the same id (`category = 'mock_past'`, `is_published = false`) |
| `grade_label` | the course labels joined with `+` (`대수+미적분1`) |
| `big_order` / `mid_order` / `sub_key` / `sub_index` | `0` / `0` / `A` / `0` |
| workflow | series key `mock_exam`, `isMockExam`, `isDocumentScope`, full review (`reviewMode ''`) |

`POST /pb/mock-review/prepare` (`prepareMockReview`) writes these rows and can
be called again at any time with the same result:

- It waits while the exam or the section's extract job is still running
  (`state: 'waiting'`); the runner keeps asking. With `allowExtract` it queues
  the extraction of a section that has no questions yet.
- one `textbook_problem_crops` row per question from `mock_exam_items`
  (page and region only; the original is drawn from the problem PDF).
- one `textbook_problem_answers` row per question, seeded from the problem-bank
  answer (which the extraction took from the answer table of the solution
  PDF).
- one `textbook_problem_solution_refs` row per question from the solution
  position in `mock_exam_items`, plus `continuation_regions`
  (`[{raw_page, region_1k}]` in reading order) when the solution continues in
  the next column or page. `null` means not computed, `[]` means it does not
  continue.
- `mock_exam_items.choice_number_region_1k` for every question with choices
  (`choice_layout.js`): the box around the marks ①~⑤ found in the text layer of
  the problem PDF inside the crop region. It is read on the page and region
  the review shows as the original (a manual crop included), read again when
  the stored box no longer lies inside the crop region, and reset to `null` by
  a re-extraction. At least three different marks are needed; when a mark
  occurs twice (a ① inside the stem) the lowest one counts. Nothing is written
  when the PDF could not be read, so the next prepare tries again.
- Answers, solution positions and item regions an operator edited are kept.
- A section document created by the review carries
  `meta.mock_review.publish_on_confirm`; its questions stay unpublished.

Mock book rows are left out of the textbook lists
(`textbook_review_books_and_units()` skips `category = 'mock_past'`).

### Solution regions

`planSolutionSegments` (`solution_layout.js`) computes, for every question of
the section's solution paper, the first region and the regions the solution
continues into. Evidence comes from the PDF (`solution_evidence.js`: ink rows,
text lines).

- Columns come from the x positions of the question numbers. A slot is one
  column of one page.
- The first region runs from the number to the next number in the same slot,
  or to the column bottom. A solution that is last in its slot continues at
  the top of the next slots until the first number there. Elective header
  lines end a section.
- **Column top.** With a text layer, the top is the first text line of the
  slots, leaving out running heads (a line that repeats at the same height in
  at least 40% of the pages of that column, 3 pages minimum). The value must
  be supported by several slots (`supportedTop`), so a title on page 1 does
  not set it. It does not depend on where the numbers are: an elective paper
  read alone has only 8 numbers and none of them may start a column (2024 수능
  기하: highest number at 284, column top at 110). Without a text layer a
  running head cannot be told from solution text, so the top stays within 60
  of the highest number (`MAX_TOP_ABOVE_NUMBER`).
- Per-elective solution PDFs (2024 수능: 확통, 미적, 기하 files): the common
  questions are anchored to the 확통 file, so the 미적 and 기하 sections plan
  with their own 8 blocks only.
- The review screen draws each region with a margin of 10/1000 of the page
  (`kRegionPad1k`), so the first line of the next solution can show at the
  bottom of a crop. The transcription is told the question number.

**An edge column where no number starts** (owner decision, 2026-11-23). A
section that plans with its own 8 blocks can have a first or last column in
which no number starts (2026 고3 10월 기하: numbers start in columns 2 and 3
only; 7월 기하: in columns 1 and 2 only). `solutionColumns` then adds a column
(`inferred`) one column pitch left of the first or right of the last found
column, as long as a whole column fits inside the page (left edge at 30 or
more, right edge at 970 or less). It needs two found columns; a two-column
paper has no room for one more. Before this, 10월 기하 30 was ready with only
its 출제의도 line (the rest was at the top of column 1 of the next page), and
7월 기하 28·30 lost the part in column 3.

**A start point the page read missed** (2026-11-23). The AI that reads a
solution page can skip a whole column (2026 고3 3월: the third column of page
1, questions 12·13·14, on both reads). After each solution PDF is read,
`fillMissingSolutionBlocks` (`solution_anchor.js`, called from
`stageSolutions`) compares the numbers found with the numbers the paper must
hold (`solutionSectionsOfPaper`: 공통 on the first paper, the paper's elective,
and any elective of which a solution was read) and fills the gaps:

1. Text layer: a word `N.` followed on the same line by `[출제의도]` (or
   `출제의도`) is a solution head (`solutionHeadsFromWords`). A head whose
   number is missing and where the AI has no block of the same number
   (within 25 down, 60 across) becomes a block. Its region runs to the next
   number in the column, or to the lowest solution bottom of that page; a
   block above it in the same column is cut at the new number. No AI cost.
2. Re-read: for numbers still missing, the pages from the previous found
   number to the next found number of that section (4 pages at most) are
   read once more with the missing numbers named in the prompt
   (`buildSolutionPagePrompt({ lookFor })`). Only blocks of the missing
   numbers are taken.

A fill that would lose a number found before (the section assignment
changed) is dropped. Neither step throws; what was filled and what is still
missing is logged as `solution_fill` and stays in `progress.missing`.

**A solution that was not found is not "no solution"** (owner decision,
2026-11-23). When the section has a solution paper and a question has no
position, prepare writes the ref row with `source_kind 'sol'` and
`raw_page 0`. The review reads that as no solution position
(`has_solution_ref` needs `raw_page > 0`), so the question is held by
"해설 위치 없음" and is not ready. `source_kind 'none'` (counts as resolved)
is written only when the exam has no solution paper. Before this, the three
3월 questions were ready with an empty solution, and the solution of 11번
ran over the skipped column.

A position the gateway computed is not replaced by the fix pass. For a
question with a math issue the fix pass looks at the whole solution page and
returns a box; that box is written only when the stored position has no
`continuation_regions` (textbooks, or a question whose solution was not
found) and was not edited by a person (`solutionRefReplaceable`, Edge
`textbook_problem_fix.ts`). Before 2026-11-20 the box replaced the first
region of mock questions with a solution logic error, so the owner saw a
whole page as the original solution of exactly the questions to decide.

### Differences from a textbook run

- **Score on the card.** `TextbookReviewUnitScope.scoreOnCard` is on for mock
  scopes. The problem cards are rendered through `/pb/preview/batch-render`
  with `renderConfig.includeQuestionScore` and stored under `card-score/`
  (`card-score-staged/`), so the cards the problem bank and the learning app
  use are not overwritten. The review and fix requests carry
  `score_separate: true`: the AI leaves the score out of the stem, a `[N점]`
  that still comes back is stripped (`stripScoreMarks`), and only a wrong
  score number is reported.
- **Solution text.** `solutionLinesToParagraphs` (Edge,
  `textbook_problem_review.ts`) stores every printed line as its own paragraph
  (blank line between lines), because the V2 engine starts a new line only at
  a blank line. Multi-line math (`$…$`, `\[…\]`, `\begin…\end`) and the rows
  of a text table stay one block. It runs where AI output is saved: solution
  transcription, the AI solution, the logic fix and the fix pass. Text stored
  before, and text the owner types, is not touched; a manual edit needs a
  blank line to start a new line.
- **Text tables.** A 증감표 is transcribed as rows of `| a | b |`; the engine
  turns consecutive rows into a ruled table (`explanationMarkdownTablesToArray`).
- **Solution figures.** When the figure-placement AI returns a text whose
  line structure differs, the markers are moved onto the stored text
  (`transferFigureMarkers`), so the line format survives. A problem whose
  figure search found nothing while the render check reports a missing
  solution figure is searched once more in the same run
  (`solutionFigureSearchMissed`).
- **Long solutions.** The transcription sent to the compare step and the fix
  pass is cut at `SOLUTION_TEXT_MAX_CHARS` (12,000; a 30번 solution passes
  3,000 characters), and the transcription call may write 20,000 output
  tokens.
- **A settled solution is not transcribed again.** When the answer is not in
  dispute and the printed solution is already transcribed, the fix pass's
  re-transcription is dropped (`isSolutionSettled`, `solutionSettled`). This
  includes a problem whose only math issue is a solution logic error: the
  owner closes that one by picking the corrected text or the original.

Only the score on the card and the print conventions below are specific to
mock exams. The solution rules run for textbooks and school exams too; see
`textbook-review.md`, "Solution text rules".

### Print conventions set by code

Four things are set by code, with no AI call, in the consistency check
(Edge `textbook_consistency.ts`, pure rules in `textbook_mock_format.ts`).
They run only when the review scope is a mock section, which the handler
knows from `mock_exam_sections.pb_document_id = book_id`. Like every
consistency fix they are staged with source `ai` and applied at confirm, and
they leave alone a field the owner staged and a solution typed by hand
(`solution_source = 'manual'`). Fix titles in the staging note: "점 이름 곧은
글자", "출제의도 표기 통일", "그림을 선지 아래로", "수식 뒤 조사 붙여 쓰기".

For a mock scope the runner calls the consistency check twice: right after the
AI review rounds, so the render check sees the final cards, and at the end as
for textbooks (`TextbookReviewPipeline.runAll`, `scope.isMockExam`). A fix
clears `render_checked_at`, so each changed question is render-checked once
more.

**Figure under the choices** (`figureLayoutBelowChoices`). The figure layout
item gets `position: 'below-choices'` when the top of the figure box
(`pb_figure_assets[].bbox_1k`, same page as the crop, centre inside the crop
region) is at or below the bottom of the choice marks
(`choice_number_region_1k`, minus 2). The question must have at least two text
choices. A figure inside a text line (`inline-text`) or in a horizontal group
is not moved, and a figure already below the choices is never moved back. The
V2 engine prints such a figure after the choices
(`xelatex_v2/template.js`); the manager lists the position as "선지 아래" in
the figure settings of the review screen. The fix pass keeps the position when
the AI measures the figure as "below the text" (`buildFigureProposal`), and
the problem-bank figure editor keeps it when only the size is changed.

**Upright names** (`uprightNames`). The engine prints every non-Korean letter
as math italics; only `\text{…}` and `\mathrm{…}` are upright. Stems, common
stems and choices carry no `$`, so a name becomes `\text{AB}`. Solutions use
`$…$`: inside math a name becomes `\mathrm{AB}`, outside math
`$\mathrm{AB}$`, because the learning app shows text outside `$` as plain
text. Primes and subscripts stay outside the command (`\text{F}'`,
`\text{OH}_1`); `′` and `₂` in solution prose become `'` and `_{2}`.

What is made upright:

- a name after a head word: 점 A, 두 점 P, Q, 중심이 O, 수선의 발을 H, 선분
  AB, 삼각형 ABC, 사각뿔 A-BCDE, 평면 ABC, (단, O는 원점이다.);
- a label after 상자, 주머니, 과목, 학생, 사람, 팀, and "A 지점";
- a run of two or more letters inside `\overline{…}`, `\overrightarrow{…}` or
  after `\angle`, `\triangle`;
- anywhere else, a run of two or more letters that are all point names of
  that question, and a single such letter standing alone in prose (Korean,
  comma or bracket on both sides, or a coordinate form `P(a, b)`).

What stays italic, as on the page: a name after 원, 구, 곡선, 도형, 집합,
사건, 함수, 확률변수, 넓이, 값 and the like (원 O, 구 S, 사건 A, 넓이 A,
최댓값 M), and a single letter inside a formula (`\sin A`, `A=2B`,
`\overline{X}`, `P(X)`, `{}_5C_2`). The letters are collected per question
from stem, common stem and choices, and for a solution also from the solution
itself (`collectNameSets`). A text with unbalanced `$` is left unchanged, and
so is any result that differs from the source by more than the wrappers.

**`[출제의도]`** (`unifyIntentMark`). A head `출제의도 :`, `<출제의도>` and
the like at the very start of the solution becomes `[출제의도] `. The
transcription prompts ask for the same form.

**Particle after math** (`attachParticles`). The text taken from the problem
PDF has a space between a formula and the particle after it in about a
quarter of the stems (`f(x)=x^3-8x+7 에 대하여`, `학생 16 명을`); the page has
none, and the engine prints the space. The rule removes spaces and tabs on
one line, nothing else:

- in a stem, common stem or choice, between a character that ends math (a
  digit, a Latin or Greek letter, `)`, `}`, `]`, a prime, `|`, `%`, `°`) and
  an attachable word; a `]` that closes a Korean marker (`[그림]`,
  `[[공백:3]]`) does not count;
- in a solution, between a closing `$` and an attachable word.

An attachable word is a whole word from closed lists: a particle (은, 는, 이,
가, 을, 를, 와, 과, 의, 에, 에서, 로, 으로, 까지, 에서의 …), a form of 이다
(이다, 이고, 이므로, 일, 인, 라, 라고 …), or a unit or attached noun with an
optional particle (명, 개, 번, 번째, 장, 회, 가지, 쌍, 배, 축, 좌표, 절편:
`16 명을`, `x 축에`, `y 절편은`). The word must end at a space, a punctuation
mark or the line end, so `f(x) 위의`, `3 이상의`, `2 개수`, `k 배수`,
`a 이차함수` keep their space. The rule runs after the names are wrapped, so
`\text{A} 와` is caught too. Because `sameRenderedMath` ignores spaces next to
math symbols, the consistency check writes a stem this rule changed without
asking it.

A corrected solution the AI wrote for a solution logic error (finding
`ai_solution_logic`) gets the same three solution rules while it is still
open (`formatSolutionFixProposals`), because once the owner picks it the
value is the owner's and code does not change it again.

### Failed answer·solution card

The manager sends the render error of the answer·solution card with the render
check (`answer_solution_error`). The Edge function then

- sets `render_checks.solution_ok = false` and stores the reason in
  `render_checks.answer_solution_error` (title "정답·해설 카드를 만들지
  못함"),
- treats a question whose only problem is the failed card as an engine issue
  (`issue_kind = 'engine'`), which the existing hold rule puts on the
  render-engine hold list (`quality_status = 'held'`, the reason in
  `engine_hold_note`); questions with figures stay `issue`,
- keeps the stored reason on later checks until a card is actually rendered.

No readiness rule was added: the question is blocked by the existing
"V2 렌더 이상" or "렌더 엔진 수정 필요". The gateway reports the TeX cause in
the error text (`texErrorSummary`: the first error line and the offending
source line).

A 22번 or 30번 solution can pass 100 printed lines. The card page height
follows the text (`explanation_card_page.js`), and a solution that still does
not fit one page is reported as `explanation_card_overflow` rather than
returned as a blank card. See `textbook-review.md`, "Solution text rules".

To list failing questions without opening the app, run the batch tool from
`apps/yggdrasill_manager` (`tool/textbook_batch.dart`, see its header):

| `BATCH_STEP` | What it does |
|--------------|--------------|
| `mock` | start the exams in `BATCH_VALUE`, or continue stalled ones |
| `mock_status` | status only; every exam with a workflow when `BATCH_VALUE` is empty |
| `mock_continue` | run unconfirmed sections again from the review phase |
| `mock_restart` | drop AI-staged values and review again from the start (no re-extraction; values the owner staged are kept) |
| `mock_unstage` | drop the AI-staged fields in `BATCH_VALUE` (for example `solution_transcribed`) of the questions in `BATCH_CROPS`; values the owner staged are kept |
| `mock_prepare` | run prepare only, no review: solution positions that differ from the computed ones are rewritten (positions a person edited are kept); nothing is transcribed again |

`mock_continue`, `mock_restart` and `mock_prepare` take `BATCH_ONLY`
(`common`, `probstats`, `calculus`, `geometry`, comma separated) to run only
those sections.

Each question that is not 준비됨 is printed with its blockers and the card
error, render issue, quality issue, answer mismatch, solution logic error
(with "교정본 있음" when the AI wrote a corrected text) and correction notes;
the same fields are in the result JSON under `build/textbook_batch/`.

The per-question steps of the tool (`snapshot`, `render`, `solfig`, `answer`,
`stem`, ...) work on a mock section with `BATCH_BOOK=<section document id>`,
`BATCH_GRADES=<course label>`, `BATCH_OPEN=true` and `BATCH_CROPS`.

### Confirm

Confirming a section applies the reviewed values as for textbooks, then
`POST /pb/mock-review/publish` (`publishMockReview`) publishes the questions
of a section created by the review, writes `meta.mock_review.published_at`,
and syncs the learning-app presets (a 고3 elective preset needs both the
common section and that elective published). Sections that were published
before this flow are left as they are.

### Pilot (2026-11-20 to 21)

Three 고3 exams were run to "검수 대기" with the batch tool; nothing was
confirmed.

| Exam | Questions | Ready |
|------|-----------|-------|
| 2025 10월 교육청 | 46 | 43 |
| 2024 9월 평가원 | 46 | 45 |
| 2024 11월 수능 | 46 | 44 |

The six questions that are not ready all have a logic error in the printed
solution, which the owner decides in the review screen: 교육청 공통 20, 미적분
27 (opinion only, no corrected text), 기하 30; 평가원 기하 28; 수능 공통 20,
기하 28.

AI cost was about $16.5 in total: about $14.6 up to the first complete pass
of the three exams (including the runs repeated while the rules were being
fixed), $1.45 for the re-review after the three print conventions, and $0.43
for the re-review after the particle rule (37 questions changed, 38 cards
compared again in 13 calls). A re-review after a rule change costs little
because only the render check runs again, four questions per call.

### 2025 run (2026-11-21)

The six 2025 고3 exams other than 10월 (3·4·6·7·9·11월, 276 questions) were
run to "검수 대기"; nothing was confirmed.

- First pass: 243 ready, about 62 minutes, AI about $20.1.
- After the alignment reference fix (the region the figure is in, see
  `textbook-review.md`) and `mock_continue`: 251 ready, $1.25.
- After solution figures were searched per region for the 11 questions with a
  cut or mixed figure (`solfig` step, $0.82): 7 of them became ready, so 258.
- After centered solution figures were centered on the solution text width
  (gateway) and the tighten pass was added (see `textbook-review.md`; $0.22):
  4월 공통 15·21 became ready (260 by count; the six exams were not counted
  again as a whole). 9월 공통 15 has clean figures and is left with its
  solution logic error. 4월 확통 29 has clean figures (the first is still
  cut by a hair on the right) but the card put its figures in the wrong
  places.
- Causes found for the remaining single items, and what was changed
  (about $0.75; 267 ready by `mock_status`):
  - 4월 확통 29: the card uses the staged solution text (point names upright,
    staged by the consistency check), which still had the two old `[그림]`
    marks while the stored text had three. The figure search now brings an
    AI-staged solution text in line (`textbook-review.md`).
  - 7월 공통 22, 확통 28: `(★)` typed as a character was set in math, where
    the font has no ★. The engine now prints ▲▼■★ with the body font.
  - 4월 공통 21·22: the sentence after the condition box was printed inside
    the box (21 was ready by mistake, 22 was on engine hold). See "Box end"
    in `textbook-review.md`. Only these two of the 64 box stems of 2025 고3
    have the following sentence start with lowercase math.
  - 7월 미적분 28·30: this section has its own three-column solution paper
    and no question number starts in the middle column, so the column was
    unknown and the solution skipped it. `solutionColumns` now fills a column
    between two known ones that are about two column widths apart (ratio
    1.75 or more of the narrowest measured column; other 2025 papers are at
    1.03 to 1.07). The section was run again with `mock_restart`; 8 of 8
    ready. The 28 card prints the 증감표 arrows straight (↘ ↘ ↗) where the
    paper draws curved ones; the render check accepts it.
  - 11월 기하 29: the card was right ("제1사분면"); the render check had
    misread it and passed on a second run.
- The nine questions that are not ready are solution logic errors for the
  owner (3월 미적분 30, 4월 미적분 30, 6월 기하 30, 7월 확통 30, 7월 기하 26,
  9월 공통 15, 9월 미적분 29, 11월 공통 14·22). Ready questions were not
  compared by eye, apart from the cards of the questions named above.

### 2026 고3 3월 run (2026-11-23)

The first exam run from draft with the `mock` step (extraction, prepare, AI
review in one go, about 16 minutes): 46 of 46 ready.

- 공통 12·13·14 were ready with no solution: the page read skipped the third
  column of solution page 1, prepare marked the three "no solution", and the
  solution of 11번 was planned over that column. Fixed by the two rules in
  "Solution regions" (text-layer start points, not-found is held). No other
  고3 exam (2024, 2025) had a missing solution position.
- After the fix: "해설지 다시 읽기" (`progress.request = 'solutions'`) for the
  exam; the read skipped the column again and the text layer filled 12·13·14
  with no re-read. Then `mock_restart` for 공통: 22 of 22 ready, 46 of 46 for
  the exam. The answer·solution cards of 11·12·13·14 were compared with the
  solution page by eye.
- 기하 25 was held on the first run for a "[2점]" score and passed on a
  re-check; the card shows [3점]. The cause of the first report is unknown.
- One "해설 그림 다듬기" call for 공통 15 failed with HTTP 500 on the first run
  (the first box was used); it did not fail on the restart. Not examined.

### 2026 고3 6월 run (2026-11-23)

Run from draft with the `mock` step (about 14 minutes): 40 of 46 ready, then
42 of 46 after the two fixes below. The page read found every solution start,
so the text-layer fill and the re-read were not used on this paper.

- 공통 21: the solution prints a caption ("[그림 1]") under each of three
  graphs and the text refers to them; the card had neither caption. Owner
  decision: the caption is cut with the figure. The figure-finding and
  box-tightening instructions (`textbook_solution_figures.ts`) take a caption
  line directly under or over a figure into the box; the transcription
  instruction (`textbook_problem_review.ts`) does not write that line, so it
  is not printed twice. A sentence that refers to a figure ("[그림 1]과 같이")
  is solution text. Re-run with `solfig`: ready, card compared by eye.
- 기하 27: the figure is under the choices and extraction wrote no `[그림]`
  in the stem, so "그림 수와 그림 자리 불일치" held the question although the
  card was right. Owner decision: `checkItemConsistency` adds the marker at
  the end of the stem (`figure_marker_below_choices`) when every figure
  without a marker is under the choices on the page
  (`figureOrdersBelowChoices`) and its layout position is `below-choices`.
  Mock questions only; a stem or layout the owner staged, an inline or
  grouped figure, and a figure above the choices keep the finding. Before
  this the finding was kept on purpose (the unit test said so).
- Not ready, for the owner: solution logic errors 공통 11·15, 확통 28,
  미적분 30.
- The first attempt stopped at once with Gemini HTTP 402 (prepaid credits
  used up); a failed section resumes from its stage when `mock` is run again.

### 2026 고3 5월·7월·9월·10월·11월 run (2026-11-23)

The five exams were run together with the `mock` step (about 52 minutes):
5월 42, 7월 42, 9월 45, 10월 40, 11월 45 of 46. No solution start was missing.
With 3월 (46) and 6월 (42) that was 302 of 322; after the fixes below 313 of
322 are ready.

- 10월 기하 23~28: that solution paper has no answer line, and the
  transcription moved the last value of the solution ("이므로 k=5") into
  `solution_answer` and left it out of the text. Owner decision: the
  transcription instruction says the final conclusion is solution text and
  stays even when the same value is the answer. `mock_restart`: 8 of 8, the
  text of all eight ends with the conclusion (read from the DB).
- 7월 기하 28·30 and 10월 기하 30: edge column (see "Solution regions").
  `mock_prepare` over all 28 sections of 2026 changed the continuation of
  exactly these three questions. (The 3월 elective sections also moved the top
  of 10 regions by 1 to 2 thousandths, from the earlier re-read of that
  solution paper; they were not transcribed again.) After `mock_restart` the
  7월 기하 cards of 28·30 lacked the figures of the new column; `solfig` found
  them. Why the restart did not is not examined.
- 5월 공통 15: the caption "[그림 2]" is at the top of the next column, away
  from its figure. Owner decision: only in that case the transcription writes
  the caption as a line right after `[그림]` (left-aligned on the card, not
  centered). Re-run with `finish` + `BATCH_VALUE=rerun` for that one question.
- 5월 공통 21, 5월 기하 30 (figure box cut on the right): `solfig` again gave a
  full box. Nothing was changed; the box is still the model's answer.
- 7월 공통 13 (choices inside the problem figure): fixed by the original
  comparison once it ran.
- **The original comparison did not run for two sections.** The problem cards
  of a section are typeset as one document (`batchRenderThumbnails`); when
  one question fails in LaTeX the whole call fails and no card of the section
  is compared with the original, while the questions stay ready (the run only
  reports "문항 카드를 찍지 못해 원본 대조를 못 했습니다"). It was not load.
  - 7월 공통 20: extraction wrote a `[수식제시시작]` block with `&=` aligned
    lines and `\text{box{~~}}` for the blanks; the engine typesets each line
    of the block on its own ("Misplaced alignment tab character &"). The
    review staged a stem with `\begin{aligned}`, which fails as well
    ("Missing } inserted"). It is the only such block in the mock exams of
    2024 to 2026.
  - 9월 확통 27: the rows of the table end with one backslash instead of two
    ("Misplaced \noalign"). Every other table (10 questions) has two. This
    question is ready although it has no problem card.
  The other questions of the two sections (16 and 5) were compared with
  `render` and the crop ids of the rest; all ready.
- 7월 미적분 30 (not ready): the solution graph is as wide as its column on the
  page and about 0.7 of that on the card. `solutionFigureWidthEm` takes one em
  as 17.5/1000 of the page width for every solution paper. That fits the
  595pt-wide papers (11pt text, 18.5/1000); on the 841pt-wide three-column
  papers of 교육청 the text is 9.4 to 11.9/1000, so every solution figure of
  those papers is smaller against the text than on the page.

Owner decisions on these (2026-11-23) and what was built:

- **A failed card batch is split.** `renderThumbnailGroups`
  (`gateway/src/problem_bank/preview_batch_fallback.js`) renders the section
  as one document; a group that fails is halved and rendered again until the
  failing question is alone. That question gets `render_failed`, the others
  get their cards. At most 12 failed renders per call; past that the rest are
  `render_skipped`. The call answers 500 only when no card was made, and the
  200 answer lists `failedQuestionIds`.
- **A mock question without a problem card is not ready.** New blocker
  "문항 카드 없음" (`problemCardMissing`: render check done with
  `checked_problem = false`), mock exams only. The render step picks such
  questions up again. Textbook questions are not covered (112 rows have that
  flag).
- **Aligned display block.** A `[수식제시시작]…[수식제시끝]` block whose lines
  are aligned with `&`, or that holds an `aligned` split over lines, is typeset
  as one `[수식제시]\begin{aligned} … \end{aligned}` line
  (`collapseAlignedDisplayBlocks`). A block without alignment is typeset line
  by line as before.
- **Table row ends.** The consistency check rewrites a row of a `tabular`
  that ends with one backslash to two (`fixTabularRowEnds`, fix code
  `table_row_end`), for textbooks and mock exams; not when the owner staged
  the stem.
- **Solution figure width follows the two-column paper.** For a mock question
  the width is scaled by 350 / (width of the solution column the figure is
  in) when that column is narrower than 95% of 350 (`kMockSolutionColumn1k`,
  the column of the 수능 two-column paper), still at most 20em. A stored
  figure keeps its width until figures are found again (`solfig`).

After `finish` on 9월 확통 27 and 7월 공통 20 and `solfig` on 7월 미적분 30
all three are ready: 315 of 322. Seen on the cards: the table of 9월 확통 27
is typeset (below the text; on the page it is at the right), the graph of 7월
미적분 30 is about as wide as the text column. 7월 공통 20 was ready by the
model's comparison although inside the box the aligned formulas ran on with
the text around them ("의하여" left of a formula, "이다." right of it).

Second round of owner decisions (2026-11-23):

- **An aligned display line inside a box takes its own line.** In
  `renderDecoLine` a line `[수식제시]\begin{aligned}…\end{aligned}` (what
  `collapseAlignedDisplayBlocks` produces, or the same written directly) starts
  a new paragraph, indented 2em, and ends it. Every other `[수식제시]` line in
  a box is unchanged (the marker is dropped and the formula runs on). 7월 공통
  20 after a new render check: the three aligned formulas stand on their own
  lines; the plain lines of the box still run on (see Known limits).
- **Width of figures already found.** New step `solfig_width`
  (`recomputeSolutionFigureWidths`): no AI and no new crop, only `width_em`
  is recomputed, and only where the stored value is still the old formula's
  value. On the 19 other questions with solution figures of the 2026 교육청
  exams it changed three (7월 공통 14: 11.5 → 16; 7월 기하 28: 13.5 → 18 twice;
  7월 기하 30: 10.5/12.5/14 → 14/16.5/19), all ready after the render check
  (measured size 1.0 to 1.1 of the original). The other 16 were left: their
  widths (13.08 to 24.17) had already been set by the render check's own
  resize (`resizeSolutionFigures`) to the size on the page.

- Not ready, for the owner: solution logic errors 5월 미적분 26, 6월 공통
  11·15, 확통 28, 미적분 30, 9월 공통 15, 11월 기하 30.

### 2024 고3 3월·4월·6월·7월·10월 run (2026-11-23)

The five exams that were still drafts were run with the `mock` step (63
minutes, extraction included): 3월 46, 4월 40, 6월 42, 7월 45, 10월 44 of 46
(217 of 230). 9월 and 11월 were confirmed before and were not touched. One AI
call timed out (504 on 10월 공통 19~22) and the run's own retry filled all four.

Re-runs after that: 222 of 230 (3월 46, 4월 44, 6월 43, 7월 45, 10월 44).

- Solution figure box cut (`solfig` again): 4월 공통 8 and 4월 기하 29 ready.
- Solution figure boxes set by hand from the solution page (`page` step to
  write the page, then `solfig_recrop`; no AI figure search): 4월 공통 13 (box
  bottom 608 → 617 so the label "x=a" under the axis is in) is ready. 6월 공통
  15: a second `solfig` found the missing graph of (ii) (4 graphs), then two
  boxes were widened by hand (axis ticks 0 and 1 of the first graph, the label
  "y=2t-k" of the last); its render finding is gone and it stays blocked on the
  solution logic error only. On Windows a `BATCH_VALUE` with `|` cannot go
  through `--dart-define` (cmd takes it as a pipe); put it in a JSON file and
  pass `--dart-define-from-file`.
- 4월 미적분 30 (`>` transcribed for `≥`): `finish` + `BATCH_VALUE=rerun`,
  ready.
- **A logic-error finding judged against a stem that was fixed later.** The
  solution logic is checked before the original comparison. Where extraction
  got the stem wrong (10월 공통 20: lower limit 0 for 3; 6월 미적분 27: AB/AC
  for AC/AB), the logic check reports that the solution answers another
  problem; the original comparison then stages the right stem, and the finding
  stays. Both were re-solved with `finish` + `BATCH_VALUE=rerun`: 6월 미적분 27
  ready, 10월 공통 20 now has a finding about the solution itself. Such a
  finding has no corrected text ("교정본 있음" is absent). At the time of this
  run the pipeline did not re-solve these on its own; see the rule below.
- Not ready, for the owner: solution logic errors 4월 공통 22, 확통 28, 6월
  공통 15·21, 확통 28, 7월 미적분 29, 10월 공통 20, 미적분 30.

The 2024 고1 and 고2 exams (8, drafts) were left; a 고1 or 고2 exam has not
been through the review yet.

### Solution logic re-check after a stem fix (owner decision, 2026-11-23)

Why the stale finding stayed: a logic error sets the answer axis to `issue`,
`_bulkMathFixes` then stages the answer and sets the axis to `clean`
(`_stageAnswer`), and the stem proposal is applied later in
`_bulkQualityFixes`. The math re-solve only takes `issue` items, so nothing
solved the question again with the fixed stem. (All 8 open logic findings of
the 2024 run had the answer axis `clean`.)

Rule: a question with an open solution logic finding whose stem, choices or
common stem were staged after its last solve is solved once more with the
fixed text (one AI call per chunk of such questions). The ready criteria are
unchanged.

- App: `TextbookProblemReviewItem.solutionLogicRecheckCandidate` (open logic
  finding, not approved, a staged note with `stem`, `choices` or
  `common_stem`). `runAll` calls `_mathResolvePass(..., logicRecheck: true)`
  for the candidates right after `_bulkQualityFixes`; when something was
  re-solved it runs `_bulkMathFixes(withFixPass: false)` once more, so the
  result goes through the same answer step as the first solve.
- Edge (`textbook_problem_review`, `math_only` + `logic_recheck: true`): the
  last solve time (`analyzed_at`) is not in the overview, so the server reads
  it and decides with `isLogicRecheckTarget`: only a requested question whose
  problem text was staged after `analyzed_at` joins the math-only targets. A
  question already solved with the fixed text is skipped without an AI call,
  so a real logic error is not solved again on every run. As in every
  math-only solve, the transcription and the quality verdict are kept and the
  `ai_solution_logic` finding is resolved or rewritten.
- Checked: unit tests on both sides; with the deployed function, `finish` on
  10월 공통 20 (already solved after its stem fix) sent the re-check and nothing
  was solved (`analyzed_at` unchanged). The path where a stale question is
  actually re-solved has not run on real data: no stale case was left.

### Known limits

- The caption rule is an instruction to the model. A caption cut with its
  figure was seen on one question (6월 공통 21), a separated caption written
  as text on one (5월 공통 15). A figure whose box is set by hand is not
  covered.
- Every section of the 2024 (9월, 11월) and 2025 exams is confirmed, and
  `mock_prepare` skips a confirmed section (prepare also rewrites crops,
  answers and the published flag). For those there is a read-only preview:
  `POST /pb/mock-review/solution-preview` (`previewMockSolutionRefs`, batch
  step `mock_solref_preview`) computes the solution positions with the current
  rules and returns only the questions whose stored position would change. It
  writes nothing, skips positions edited by hand, and has its own path so that
  a gateway that does not know it cannot run prepare instead. Run on
  2026-11-23 over the 36 sections of 2024 9월·11월 and 2025: no question would
  change (the stored refs were read before and after: identical). 2026 10월 as
  a control: none, as expected. The other five 2024 exams are still drafts.
- A solution that skips a middle part and still ends properly would not be
  noticed by a text scan.
- 2025 9월 공통 (confirmed) had 16 questions checked without a problem card.
  They were rendered and compared again with `render` (2026-11-23): all ready,
  nothing staged.
- The split of a failed card batch was exercised by unit tests only; no real
  section has failed since.
- Inside a `[박스시작]` box a `[수식제시]` line that is not an aligned
  environment is not set on its own line: the marker is dropped and the
  formula runs on with the text unless `[문단]` stands around it (7월 공통 20:
  "b_{2k}=(2k-1)a_{2k}" follows "(ⅱ) n=2k … 일 때," on the same line). 14 other
  questions of 2026 고3 have such a line in a box; two were looked at (3월 공통
  12, 11월 공통 20: formulas on their own lines through `[문단]`). A block
  without alignment inside a box still closes the box.
- The model's original comparison passed 7월 공통 20 while formulas and text
  were run together. A ready question is not proof that the card was looked
  at.
- `solfig_width` and the new width rule were applied to 2026 only. The
  two-column rule and the render check's resize can disagree by up to the
  resize tolerance; the resize wins on the next render check that measures a
  ratio outside it.

- The text-layer fill needs a head of the form `N. [출제의도]`. A solution
  paper that starts solutions another way (or has no text layer) goes to the
  AI re-read, which was exercised only by unit tests. The re-read covers 4
  pages at most and skips a section of which no solution was found at all.
- "해설지 다시 읽기" reads the positions of every section again, and a
  re-read position can differ by a few thousandths from the stored one. The
  stored solution refs of a section change only when that section is prepared
  again.

- Re-uploading an exam from the menu extracts it again and restarts the review
  of all its sections. Re-extraction copies the answer-table answer again
  (manual answers are kept).
- A question held for a failed card skips the fix pass until its card renders,
  so it needs a second run.
- The render-engine hold panel builds its scope without `scoreOnCard`; its
  problem cards show no score.
- 고1 3월 uses every middle-school concept as candidates (about 2,100 per AI
  call).
- When prepare changes a solution position (a new gateway rule, a re-anchored
  solution), the stored transcription is not redone on its own; `mock_continue`
  does not run prepare. Run `mock_restart` for that section. There is no
  automatic reset because it would also drop what the owner staged later.
- A solution PDF without a text layer keeps the column top near the highest
  number, so a continuation at the top of a column can be cut when no number
  starts a column. Every solution PDF seen so far has a text layer.
- A render-check finding on a solution whose math is clean has no automatic
  repair: the fix pass leaves a settled solution alone. Such a question is
  re-checked (`render` step) or corrected by hand (`solution` step).
- Print conventions:
  - Labels after 상자 and 과목 were checked on the page. 주머니, 학생, 사람,
    팀 and "A 지점" are upright by the same reasoning, not by a page seen.
  - A point letter that is used in prose as the size of an angle ("A가 예각일
    때") would be made upright.
  - A letter that occurs only in the solution, with no head word, stays as
    transcribed (2024 수능 확통 30: "앞면을 H, 뒷면을 T"). Coordinates written
    outside `$` in a solution stay plain text.
  - The rules change the stem. A consistency finding the owner dismissed
    before reopens, because its signature includes the stem.
  - A field the owner staged is not touched (2024 수능 확통 27 stem).
  - A problem PDF without a text layer gives no choice region, so no figure
    is moved below the choices. A changed crop region does not clear a stored
    empty region. The problem-bank figure editor keeps "선지 아래" but cannot
    set it; the figure settings of the review screen can.
  - The particle rule attaches a one-syllable word from its list even when it
    is not a particle ("=0 이 식에서", 이 as "this"); none was found in 138
    questions. A space before math (`제 10항`) and nouns other than 축, 좌표,
    절편 are not handled.
  - Line breaks the page sets on purpose inside a box (one clause per line,
    2025 10월 확통 30) are not kept; the card runs the box text on.
- The second consistency pass of a mock run (`scope.isMockExam`) has no unit
  test; there are no pipeline tests with a fake service. It was verified on
  the three pilot exams.

## 2021–2023 평가원·수능 run (2026-11-23/24)

Nine 고3 exams (6월, 9월, 수능 of 2021–2023) were run from draft with the
`mock` step, one year per `flutter test` run (43–52 minutes a year). Nothing
was confirmed. 374 of 414 ready after the re-runs below:

- 2023: 6월 43, 9월 43, 수능 39. 2022: 6월 41, 9월 41, 수능 43.
  2021: 6월 42, 9월 40, 수능 42 (each of 46).
- Left: 31 with only a solution-logic finding (owner's call), 6 solution
  figures, 3 render findings. The figure and render ones were not worked on.
- The Edge function returned 500 for some chunks during the run. Render-check
  chunks were picked up by later passes; two review chunks were not
  (2022 9월 확통 23–28, 2021 9월 공통 1–6) and were re-run with `finish` on
  those crops.
- Engine fix found here: an explanation line `(1) $b_2$의 값` gives
  `$\displaystyle \text{(1)}\;$$\displaystyle b_2$`, and the pass in
  `explanationBody` that drops a doubled closing `$` turned that into
  unbalanced math (xelatex `Missing $ inserted`, no answer card). The pass now
  leaves `$$` that is followed by `\displaystyle ` alone. Verified on 2023 6월
  미적 30 and 9월 미적 29.

## 가형·나형 first run: 2020 수능 (2026-11-24)

- Extraction and preparation: 30 crops, 30 answers and 30 solutions for each
  of `ga` and `na`, nothing missing. Review: 가형 28 of 30 ready, 나형 27 of 30.
  One 가형 card and one 나형 card were compared with the original by eye.
- `mock_exam_items.score` is empty for these items, so the same-question
  comparison does not use the score.
- Same-question links: `gateway/src/mock_exam/legacy_links.js`
  (`matchLegacySameQuestions`) compares normalized stems by character-bigram
  overlap and accepts a pair only when the stems match (0.92 or more), the
  answer value is the same and, when both are objective, the choice values
  are the same set. It compares the answer value, not the answer number,
  because the two papers can print the same choices in reverse order
  (가형 6 ② = 나형 11 ④). A pair that is objective in one paper and
  subjective in the other is the same question when the subjective answer
  equals the value of the objective answer's choice (owner decision
  2026-11-24: one question id can serve both forms); the row carries
  `formDiffers`. Pairs that are alike (0.75 or more) but fail a condition are
  listed and not linked: same setup with a different question or a different
  asked value. `node scripts/mock_exam_link_legacy.mjs --exam <ids> [--apply]`
  prints the pairs and, with `--apply`, writes `same_as_item_id` /
  `same_as_source = 'auto'` on the 나형 item (rows marked `manual` are left).
  2020 수능: 5 same pairs recorded (나형 7·11·15·18·19 = 가형 5·6·26·13·12;
  15 = 26 differs in form only) and 3 alike pairs not linked (나형 21·28·29 ~
  가형 21·10·19).
- One question in the learning-app problem bank (2026-11-24). Both papers keep
  their own `pb_questions` row, so each paper's cards match its original
  (choice order can differ between the papers). The link decides which row
  the problem bank keeps (`pbSameQuestionCanonicalMap` in
  `learning_problem_bank_service.dart`): when only one of the pair is
  objective, the objective row (it carries the paper's choices, and every
  mock question also has `allow_subjective` with a subjective answer);
  otherwise the 가형 row the link points to. `searchQuestions` drops the other
  row only when the kept row is in the same list (`pbDropSameQuestionRows`),
  so a list of one 나형 paper still has 30 questions. Adding to the cart
  skips a question whose pair is already in the cart
  (`sameQuestionKey`). The links are read from `mock_exam_items` and cached
  for 5 minutes; if the read fails the list is shown without dropping. Not
  covered: the manager problem bank, a cart restored from saved question
  ids, and a 400-question list cut that leaves out the kept row. Not checked
  on screen (no 가형·나형 section is published yet).
- Hand fixes after the first run: 가형 19 illustration moved below the
  choices (`layout`, position `below-choices`), 나형 20 second solution graph
  re-cropped. 57 of 60 ready. 나형 10 shows `\sum fromk=1`, which is what the
  original solution PDF prints.

## Solution figure fixes found on the 2021–2023 leftovers (2026-11-24)

- `arrangeSolutionFigures` grouped a left-column figure and a right-column
  figure into one row when their heights overlapped (2022 9월 기하 30,
  2021 6월 공통 15). A row now needs both figures in the same solution
  segment and horizontal ranges that do not overlap by half or more (the
  second guard also stops two crops of the same place from becoming a row).
- `solutionFigureAlign` returned `right` for a figure that fills the column
  (region 512–867, figure 514–867: margins 2 and 0). When both margins
  together are under 4% of the region width the figure is `center`, the same
  as a figure with no margin (2021 수능 공통 22).
- Re-cropped by hand: 2023 6월 공통 21 (label ran into the column gutter),
  2021 수능 기하 30 (right part cut), 2021 6월 공통 15 (crop took in a text
  line below the graph).
- After these, 378 of 414 ready for 2021–2023. Two more causes were fixed
  after the owner's decision (379 of 414):
  - 2022 9월 공통 22 has 10 solution graphs and `MAX_FIGURES` in
    `textbook_solution_figures.ts` was 8, so the last two were dropped. It is
    12 now (deployed). The question has 10 figures and its card was checked;
    a solution-logic finding remains.
  - 2023 수능 확통 26: `shouldStackCaseConditionCell`
    (`render_engine/utils/text.js`) moved a cases condition to its own line
    when the cell was 34 or more characters of LaTeX source, so
    `X & (X가 0 또는 1의 값을 가지는 경우)` (43 source characters, about 15em
    on paper) was split. The rule now estimates the width on paper
    (`estimateCaseCellWidthEm`: 한글 1em, Latin and digits 0.5em, relations
    1.3em) and stacks only when widest formula cell + 1em + condition is
    over 22em (a card line is about 30em; `f(x)=` and the brace take 4–5em).
    A natural-language connective in the condition is still required. The
    V2 template passes `resolveProtectedText` so protected `\text{}` tokens
    are measured by their text. Checked against every `cases` block in
    `pb_questions.stem` (2,306 blocks): 8 questions lose a stacked row (5 mock,
    3 market books), 1 keeps it (formula cell about 12em), none gains one.
    Solution texts were not counted. Cached renders are not refreshed by
    this; a question shows the new layout after its next render.
- Known weakness seen in this run: when the network dropped during
  preparation, `mock_continue` resumed the 나형 section from the AI review
  step and reported it complete with 0 of 0 items. `mock_prepare` with
  `BATCH_ONLY=na` and another `mock_continue` fixed it. After a run, a section
  showing `준비됨 0/0` means preparation did not happen.

## One question, many slots (decided 2026-11-24, in progress)

Owner decision: a question that two papers share is one `pb_questions` row,
so its meta, solutions and learning records exist once. Values that differ by
paper live on the slot (`mock_exam_items`). The 14 remaining 가형·나형 exams
are not run until this is in place.

Why not two crops on one question: `textbook_crop_question_links.pb_question_id`
is unique; `textbook_review_apply_staged` writes kind, answer key, meta and
solutions to the question per crop (the later crop would win, and an empty
solution deletes the other paper's confirmed one); the extract worker deletes
and recreates a section document's questions on a re-run; publish and the
preset's 30-question check go by `document_id`.

Design:

- One section owns the question: the objective paper when the forms differ
  (it has the printed choices), otherwise 가형. The other paper's slot points
  to it with `pb_question_id` and has no crop or review record of its own, so
  the owner section's confirm writes meta and solutions once.
- Slot values (migration `20261124100000_mock_exam_item_slot_values.sql`),
  written only when they differ from the question: `score` (else
  `meta.score_point`), `choice_order` (slot choice i = question choice
  `choice_order[i]`; reversed is `{5,4,3,2,1}`), `stem_override` (the form
  pair ends "…는?" on one paper and "…를 구하시오." on the other),
  `merged_at`. `problem_number`, `answer_kind` and `answer_text` were already
  per slot. `score` existed and was empty on all 1,440 slots; it stays empty
  for a slot that uses its own question, because the manager edits the score
  on the question and syncs presets from there.

Steps:

1. Slot columns (this migration). Done.
2. Readers take slot values. Done 2026-11-24, not yet seen on a real merged
   paper (no slot is merged before step 3):
   - Preset (`mock_preset.js`, `syncMockExamPresetsForExam`): a paper's own
     questions still come from its section document; each merged slot of that
     section adds the owner's question under the slot's number
     (`slotQuestionRow` in `mock_exam/slot_values.js`). The form follows the
     slot number and the score is the slot's score or the question's. If the
     owner section is not published the paper stays under 30 and gets no
     preset.
   - Print (`mock_exam/paper_slots.js`, called in `processOneJob` of the
     export worker): the job options go through key whitelists in the API and
     the apps, so slot values are not carried in the preset. The worker reads
     them from `mock_exam_items` when the job is one 가형·나형 paper: every
     question is a 가형·나형 question of one exam, more than half belong to
     one section (the paper), and every other question is a merged slot of
     that section. Then that question is printed with the slot's number,
     score, form, `stem_override` and `choice_order` (labels stay, contents
     move, the answer key follows). Any other job reads nothing and is
     unchanged; so are the template and the question rows.
   - Learning-app exam explorer (`_seedMockSlotQuestionModes`): a slot whose
     question belongs to another section (`meta.mock_exam_item.section`)
     starts in the form of its own number. Its number already came from the
     slot.
   - Question cards of a referencing slot: see step 5.
   - Check that existing exams are unchanged:
     `node scripts/mock_preset_compare.mjs` (from `gateway`, read-only)
     rebuilds every preset with the current code and compares it with the
     stored row. 2026-11-24: 101 exams, 63 presets, all identical. Run it
     again after step 3 and step 4.
3. Merge tool, run after both sections are reviewed and before confirm.
   Built 2026-11-24, not applied to any exam yet (the apply needs the owner's
   approval): `node scripts/mock_exam_merge_same.mjs --exam <ids> [--apply]`
   from `gateway`, logic in `mock_exam/merge_same.js`. Without `--apply` it
   only lists what would change.
   - Pairs are the `same_as_item_id` links. The owner question is the
     objective one when the forms differ, otherwise 가형's.
   - It writes to the other slot: `pb_question_id` (the owner's question),
     `score` when the two scores differ, `choice_order` when the choices are
     in another order, `stem_override` when the stems differ after
     `normalizeForMatch`, and `merged_at`. Then it deletes the slot's old
     crop and question; the database cascades the review records, meta,
     solutions and the delivery unit.
   - Before deleting it writes those rows to a JSON file per slot (default
     `%LOCALAPPDATA%\Yggdrasill\merge_backup`, outside the repository).
     The restore script of step 4 reads these files.
   - It refuses a pair when: a section document is published or a question
     is published; the question to delete has learning or homework records
     (`MERGE_RECORD_CHECKS`); the choices cannot be paired one to one; the
     moved answer number is not that paper's answer; the owner's subjective
     answer differs from the short-answer paper's answer; the two stems
     differ and carry a different number of `[그림]` marks.
   - The steps are not one transaction. The slot is repointed first, so a
     stop in the middle leaves a duplicate question that the next run lists
     and removes.
   - Re-running extraction, review preparation or
     `mock_exam_link_legacy.mjs --apply` on a merged exam is covered by
     step 4.
   - Applied to the 2020 수능 on 2026-11-24 (owner approval), 5 pairs:
     나형 7→가형 5 (nothing differs), 나형 11→가형 6
     (`choice_order {5,4,3,2,1}`), 가형 26→나형 15 (owner is 나형,
     `stem_override`), 나형 18→가형 13 and 나형 19→가형 12 (slot score 4,
     question 3). After it: 가형 29 questions and crops, 나형 26, all 60
     slots have a question, no leftover duplicate. Read back with the real
     rows (sections assumed published, nothing written): both presets have
     30 questions in slot order with the slot's form and score, and the print
     path gives each referencing slot its number, score, form, stem and
     choice order (나형 11: answer ② becomes ④). Not seen as a printed PDF:
     the export worker only loads published questions and neither section is
     confirmed. 나형 15 (the owner of 가형 26) still has one open
     solution-logic finding.
4. Review preparation, publish and re-extraction know referencing slots.
   Built 2026-11-24 (`mock_exam/merged_slots.js`), tested with fakes only; no
   real re-extraction or preparation was run on the merged exam:
   - Re-extraction of the slot's section: the extract worker drops the
     questions of merged slots before it writes (`dropMergedSlotQuestions`,
     by `meta.mock_exam_item.item_id`, or by number when the question has no
     slot mark), so the duplicate is not recreated.
   - Re-extraction of the owner's section: the question ids change and the
     foreign key empties `pb_question_id` on both slots. After
     `linkMockExamItems` the worker points every merged slot at its
     partner's current question (`relinkMergedSlots`; the partner is the
     `same_as_item_id` link in either direction).
   - Review preparation goes by the section document's questions, so a
     merged slot gets no crop and needs no change. Publish sets the
     document's questions; a paper's preset needs the owner section
     published too (step 2).
   - `mock_exam_link_legacy.mjs` leaves merged pairs out of the comparison
     and does not touch their links.
   - Undo: `node scripts/mock_exam_merge_restore.mjs --file <backup.json>
     [--apply]` puts the deleted question, crop and review rows back and
     resets the slot. Rows the database recreates by itself are skipped on
     a key conflict. Not run against the real database.
   - Moved to step 5: the slot check that compares a referencing slot's
     card with its paper's original needs the slot-aware card render.
5. Lists, cards, slot check (built 2026-11-24).
   - Cards: `POST /pb/preview/batch-render` takes
     `mockSlotItemByQuestionId` (`{question id or uid: mock_exam_items id}`).
     For a merged slot that points to that question the card is rendered
     with the slot's stem, choice order and score (the number is not part of
     a card) and stored on the staged path, so the owner's own card file is
     untouched. A slot with nothing different gets the owner's card. The
     learning-app exam explorer sends the map for every referencing slot.
   - Learning-app problem bank (`pbMockSlotRows`, `_loadMockSlotRows`):
     when a listed 가형·나형 document has merged slots, each slot is added
     as a row of that document with the slot's number and score
     (`meta.mock_slot`). The row keeps the owner question's id, so a question
     listed in both papers is shown once and the cart holds it once. Only
     published owner questions are added. The interim hiding
     (`pbDropSameQuestionRows`) and the cart guard (`sameQuestionKey`) are
     removed. Known limit: a slot row shows the owner's stem and choice
     order, and a worksheet prints the owner's version.
   - Slot check: `BATCH_STEP=mock_slot_check` (`BATCH_VALUE=<exam ids>`,
     read-only) saves, for every merged slot, the slot's region of its own
     paper (`_original.png`) and the card rendered with the slot values
     (`_slot_card.png`) under `build/textbook_batch/slot`. A referencing slot
     has no review crop, so this is how it is compared with the original.
     Run on the 2020 수능 after the merge: all five slots match their paper
     (나형 11 choice order, 가형 26 short-answer stem, 나형 18·19 4점).
   - Manager section table: a section row shows how many of its slots use
     the other section's question, e.g. "가형 공통 4" on the 나형 row
     (`MockExamReviewSection.sharedSlotNote`, owner 2026-11-24). Those
     questions are not in that section's review list.
6. Run the 14 exams: extract and review, find same questions, merge, report.

Still open: which write branch of the extract worker a mock re-run takes was
not traced; the two guards of step 4 sit before and after all three
branches.

## Print differences found by the slot check (2026-11-24)

Comparing the five merged 2020 수능 slots with their paper showed five causes.
Owner principle: what matters is that a card prints like the original.

1. **Slot check ignored staged values.** `mock_slot_check` now collects every
   section's `previewOverride` and sends it as `questionOverrides`, like the
   review cards do.
2. **Merge copied the stem from before the review fixes.** A duplicate's
   staged stem is lost with the duplicate, so `planSameQuestionMerge` takes
   `stagedStemByQuestionId` (from `textbook_problem_analyses.staged_changes`)
   and uses the staged stem first, for the comparison and for
   `stem_override`. The 가형 26 slot of the 2020 수능 was rewritten from the
   merge backup (owner approval).
3. **A name right after a condition marker stayed italic.** `uprightNames`
   now also accepts a name whose previous character closes a marker such as
   `(가)` (`afterItemMarker`). It applies to questions reviewed from now on.
4. **Table cells lost `\text{P}`.** `unwrapLatexTextCommandsForTextMode`
   keeps `\text{…}` whose content is Latin letters only, so a table header
   prints `P` upright like the stem. Hangul `\text{합계}` is still unwrapped.
5. **Table printed below the stem instead of beside it.** See below.

### Table beside the end of the stem (`xelatex_v2/template.js`)

The papers put the table of a "…오른쪽 표준정규분포표를 이용하여 구한
것은?" question to the right of the last lines of the stem. Owner decision:
print it like the paper, and apply the same rule to every problem-bank
question, because the 수능 question is the standard.

- When: the stem has exactly one raw table (`[표시작]`), says "오른쪽 …표"
  (`stemSaysTableOnRight`; "오른쪽 좌표" does not count), the table is the last
  segment, the segment before it is plain text without sub-question marks, the
  table has at most 5 columns, and the question has no stored table position
  (`meta.table_layout`; a stored position always wins).
- How: `planSideTableCut` cuts the text segment by line and by sentence and
  picks the tail whose estimated height is closest to the table height. The
  head stays full width; the tail goes into a left `minipage` and is printed by
  the normal text path, so display formulas and the `[N점]` mark work as usual;
  the table goes into a right `minipage` (`sideTableWidthFraction`: 0.36 of the
  column for two columns, 0.45 for three, 0.55 for four or five). A stem
  shorter than the table goes to the left as a whole; with an inline question
  number the left box opens after the number and is narrowed by its width.
- A tail line whose formula is wider than the left box is never chosen
  (`sideLineFits`, counted by characters between Hangul and commas), because
  such a formula does not wrap and would run into the table.
- Not covered, printed below as before: a table that follows a box directly,
  a table followed by more text (sub-questions), tables of six or more
  columns, stems with two tables.
- The top rule of the table sits at the top of the Hangul letters of the left
  box's first line (owner 2026-11-24: "표 상단 선과 한글 본문의 상단선이
  일치해야 해"); the table is raised by the height of `가`, not by the strut.
- The left box is not justified on the right (`\rightskip` with stretch): in a
  narrow box justification spreads the words of a line that ends before an
  unbreakable formula.
- Where the cut goes depends on the source (owner 2026-11-24, after comparing
  with the books): a textbook question (`source_type_code = market_book`)
  puts the table beside the stem from its first line when every line fits
  (`planSideTableCut(..., prefer = 'top')`), like 개념원리 and 쎈 do; every
  other source keeps the 수능 layout (table beside the end of the stem).
- Line spacing: the left box is opened inside the stem spacing group
  (`stemLineSpacingTex`: stretch 1.53, `\lineskip` 0.8em), and that group
  closes after the `\par` that ends the side block. Without it the line that
  holds the two boxes is set with the document stretch (1.7) and the gap to
  the previous line is larger than between body lines.
- State: on by default (owner 2026-11-24). `PB_XELATEX_AUTO_TABLE_SIDE=0`
  turns it off. Tests: `gateway/test/xelatex_v2_table_upright_side.test.js`.
- The rule needs `source_type_code` on the question row: the card
  (`batchRenderThumbnails`), export worker and question-render worker selects
  carry it. A row without it prints with the 수능 layout.
- Known difference: the 2019 수능 가형 18 paper has the table mid-stem with
  the last line full width below it; the card keeps the last lines beside the
  table.

### Table fixes (2026-11-24, `xelatex_v2/template.js`)

Tests: `gateway/test/xelatex_v2_table_merge_cells.test.js`.

- **Merged cells.** `renderTableLatex` reads `\multirow{n}{*}{…}` itself (the
  package is not loaded): the cell is printed once, lowered to the middle of
  the rows it spans, and the rule under a row becomes `\cline` runs that skip
  the spanned columns.
- **Diagonal header cell.** `\diagbox{왼쪽 아래}{오른쪽 위}` draws the diagonal
  with tikz and makes that row 1.6 times as high. The stem of 2017 수능 나형 7
  was changed to this form (two header rows → one `\diagbox` row).
- **Row end with one backslash.** `normalizeTabularRowEnds` turns a single
  `\` at the end of a table line into `\\` ("Misplaced \noalign"). The 12
  stored stems with this were also corrected.
- **Absolute value inside braces.** `findTopLevelSetBar` treats an even
  number of top-level bars as absolute-value pairs, so
  `\{1-|-2|^{5}\}` is no longer read as set-builder notation.
- **Hangul in a superscript.** `unwrapLatexTextCommandsForTextMode` keeps
  `\text{…}` that sits inside an open brace group (`50^{\text{이상}}`).
- **Table inside a box.** `parseStemSegments` keeps a `[표시작]` table that
  starts inside a box without `<보기>` in that box (`boxTables` on the `deco`
  segment, one slot line per table); `renderDecoBoxLatex` prints the table at
  the slot. A `<보기>` box still closes before a table.
- Stems changed with owner approval (13 questions): the values before the
  change are in `%LOCALAPPDATA%\Yggdrasill\stem_fix_backup_20261123.json`.
- A local render script must pass `previewIndependentSetCommonStem: true`
  like pb-api does; without it the members of a set render empty ("XeLaTeX
  produced no PDF output").
- After an engine fix, `mock_continue` does not look at engine-held questions
  again (it only re-reviews from the AI step). `textbook_batch.dart`
  `mock_engine_recheck` does what the app button "코드 수정 후 재확인" does:
  only the "코드 수정 필요" questions of unconfirmed sections are printed and
  compared again. Result on 2016–2020 수능 (2026-11-24): the four held
  questions (2019 가18, 2017 가10·나17, 2016 가18) lost the hold; ready
  2016 52/57, 2017 48/57, 2018 49/57, 2019 49/57, 2020 52/55.
- 2019 나형 13: the stored stem has no table (dropped at extraction); the AI
  staged a stem whose table was written as `a | b` lines without
  `\begin{tabular}`, which the engine cannot print (no card). Cause: the fix
  instructions (`textbook_problem_fix.ts`) named the `[표시작]…[표끝]` markers
  but not what goes between them; they now give the tabular form with an
  example (deployed 2026-11-24). The staged stem of this question was replaced
  with the 가형 18 table form as an owner fix (`mock_stem` step) and the
  question is ready. Whether the new instructions make the AI write a
  printable table has not been observed yet.
- The same re-run blocked 2019 나형 18 (small shape figures inside the text
  line; same kind as 2016 나형 17). 2019 stays at 49/57.
- Still open: a `tabular` nested inside `\multirow` (고쟁이 255) does not
  render; the extraction prompt still asks for an image (`[그림]`) when a table
  has merged or diagonal cells.

## 2016–2019 수능 run (2026-11-24)

Ready 203/240: 2019 가형 27·나형 24, 2018 가형 27·나형 25, 2017 가형 23·나형 25,
2016 가형 24·나형 28. Most blocked questions are solution-logic findings.

- **2017 failed at extraction first.** Both solution PDFs have broken object
  references; pdf-lib cannot walk their page list ("Expected instance of
  PDFDict"). `mock_exam_worker.js` `pdfPageCount` now falls back to poppler
  `pdfinfo` for the page count (pages and text are read with poppler anyway).
  The source PDFs are not changed.
- Same questions: 12 pairs (3 per exam) linked by `mock_exam_link_legacy.mjs`
  and merged with owner approval; backups under
  `%LOCALAPPDATA%\Yggdrasill\merge_backup`. Not linked: 2017 나12~가6 (same
  stem, different choice values), 2017 나23~가23 (different questions), 2016
  나29~가18 (asks a different value).
- Slot check after the merge: 11 of 12 slots match their paper. 2019 나16 (=
  가14) prints its box closed before the table although the paper has the
  table inside the box; 2017 나15 has the table below until the side layout
  is on.
- Render problems found on this run (fixed afterwards, see "Table fixes"
  above): `\multirow` in a raw table is unknown to the engine (2017 나형 7 has
  no card); a table row ending with a single backslash ("Misplaced \noalign",
  2023 수능 확통 30); `\{1-|-2|^{5}\}` is read as set-builder notation
  (`normalizeSetBuilderBars`) and breaks the 2018 나형 29 solution card;
  Hangul inside a superscript of a table cell (`50^{미만}`); a table inside a
  box closes the box.

## Not in this build

- Editing crop rectangles in the manager (regions are re-detected by
  re-running).
- Unit classification, student-app delivery.
- Solution pages in the learning app.

## 2020 고3 9월 평가원 pilot (2026-11-28)

- Exam `5f1a1cd4-3474-485f-92e6-7c496afb398b` (2021학년도). One
  `mock` run took 22 min 23 s, from 11:14:10.926 to 11:36:33.608 KST.
  The two section timers overlapped (가형 20 min 06 s, 나형 22 min 01 s).
- Each section has 30 questions, 30 answers and 30 solution locations.
  A separate `mock_status` read returned 가형 26/30 ready and 나형 29/30
  ready. Both sections were left in `reviewing`. No missing metadata
  blocked a question.
- All five remaining slots have a solution-logic finding. 가형 18 lacks
  justification for the rectangle bound. 가형 21 drops a cosine-equality
  case in the symmetry argument. 가형 26 and 나형 27 equate the variables
  where the tables establish equality in distribution. 가형 30 has an
  exponent error and omits a case. 가형 18·21 and 나형 27 also have open
  correction notes. 가형 21 has a note only. The other four slots have
  proposed corrected text. The owner decides these in the manager.
- Estimated AI cost was **USD 5.2438** for the 60 slots. The mock worker
  logged 54 page reads (USD 0.29412). The two problem-bank extraction jobs
  used USD 0.420216. Both used Gemini 3.1 Pro Preview, priced from the
  [Google standard token rates](https://ai.google.dev/gemini-api/docs/pricing#gemini-3.1-pro-preview).
  The 53 review calls totalled USD 4.529463 in `ai_runs.cost_usd`.
  Calls were matched by document, finding or render time. Nine solution
  figure calls (USD 0.183358) were attributed by account, feature and run
  window. These figures have not been reconciled to provider invoices.
- Same-question preview, in 가형/나형 order: 3/5, 9/14, 13/15, 16/16,
  26/27, 29/29. Below the linking criteria were 1/1 (different stem)
  and 12/25 (different stem and answer value). No links or merges were
  applied. No exam was confirmed.
- Compared the original paper and the stored review card by eye for two
  slots. 가형 21 shows the original interval `[-2π, 2π]` on the staged
  card. 나형 27 preserves the entries in both probability tables and the
  requested expression. The other 58 slots were not checked by eye.
- Local batch reports: `mock-2026-11-28T11-36-33-013612.json` and
  `mock_status-2026-11-28T11-37-15-195920.json` under
  `apps/yggdrasill_manager/build/textbook_batch/`.

## 2016–2020 6월·9월 평가원 순차 실행 (2026-11-28)

2016~2026년 고3 평가원 6·9월 업로드 22회 중, 시작할 때 확정 9회와 검수 완료·미확정 4회가 있었다. 초안 9회에만 기존 매니저 검수 배치를 한 회씩 실행했다. 아래 집계에서 준비됨은 문항 자리 기준이다. 한 회차마다 가형·나형에 각각 30자리가 있다.

### 9월 신규 4회

| 시행 연도 | 가형 준비됨 | 나형 준비됨 | 배치 시간 | Gemini 추출 USD | OpenAI 검수 USD | 합계 USD |
|---|---:|---:|---:|---:|---:|---:|
| 2019 | 25/30 | 29/30 | 23분 41초 | 0.6919 | 4.5242 | 5.2161 |
| 2018 | 26/30 | 28/30 | 24분 51초 | 0.7052 | 4.7116 | 5.4168 |
| 2017 | 24/30 | 26/30 | 28분 24초 | 0.7257 | 5.2759 | 6.0016 |
| 2016 | 28/30 | 23/30 | 27분 40초 | 0.6911 | 4.6155 | 5.3066 |

준비되지 않은 문항 번호다. 한 문항에 여러 검수 사유가 있으면 해당 열에 각각 적었다.

| 연도 | 해설 논리 오류 | 교정 의견 처리 필요 | V2 렌더 이상 | 엔진 수정 필요 | 메타 누락 |
|---|---|---|---|---|---|
| 2019 | 가 19·21·23·26·29 | 가 26 | 나 9 | — | — |
| 2018 | 가 20·21·30, 나 10·21 | 가 30, 나 10·21 | 가 28 | — | — |
| 2017 | 가 18·19·29·30, 나 29·30 | 가 19·30, 나 21 | 가 21·27, 나 20·30 | — | — |
| 2016 | 가 12·15, 나 18·21·25·27·28·29 | 가 12·15 | 나 21·30 | — | — |

원본 PDF와 저장된 카드에서 확인한 내용이다.

- 2019 나형 9번 — 원본 해설 PDF와 카드 양쪽에서 그래프 식의 오른쪽과 높이 표기가 잘린다. 원본 자체의 잘림. 원본 유지 또는 별도 원본/대체 그림 승인.
- 2018 가형 28번 — 프라임 누락 지적은 저장 카드와 원본 모두 (a′, b′, c)로 표시되어 재현되지 않았다.
- 2017 가형 21번 — 원본 해설 9쪽 첫 f(x)와 다음 g(t)가 서로 다른데 카드에는 g(t)가 두 번 실렸다. 첫 그림을 원본 f(x)로 다시 자를 후보.
- 2017 가형 27번 — 원본 해설 11쪽 그래프 아래 x=−a 표기가 카드의 그림 하단에서 잘렸다. 그림 영역 아래쪽 확대 후보.
- 2017 나형 20번 — 원본의 두 인접 그래프를 나누면서 옆 그림의 짧은 선과 t 조각이 카드에 들어갔다. 도함수 y′의 프라임은 카드에서 확인했다.
- 2017 나형 30번 — 원본 가운데에 가로로 놓인 두 그래프가 카드에서 왼쪽으로 치우치고 작아졌다. 별도 해설 논리 지적도 있다.
- 2016 나형 21번 — 원본의 둘째 그래프 바로 아래에 본문이 붙어 있고, 카드에선 그림 하단에 잘린 글자 윗부분이 딸려와 바로 다음 본문과 중복된다. 그림 영역 하단을 줄일 후보. 별도 해설 논리 지적도 있다.
- 2016 나형 30번 — 카드의 (iii) 정사각형 두 개는 원본의 왼쪽 치우친 배치보다 더 가운데에 놓였다. 정사각형과 변 길이 표기는 확인했다.

동일 문항 미리보기의 번호는 가형/나형 순서다.

| 연도 | 연결 후보 | 유사하지만 연결하지 않은 쌍 |
|---|---|---|
| 2019 | 4/5, 18/20, 28/29 | 5/8 (본문이 일부 다름) |
| 2018 | 4/5, 22/22, 24/27 | — |
| 2017 | 12/14, 10/15, 22/22 | 14/28 (본문이 일부 다름, 정답 값이 다름) |
| 2016 | 17/18, 15/19, 22/22, 24/26 | — |

2019년 9월 가형 19·21·23·29번 재풀이 호출이 150초 제한으로 504를 반환했다. 4문항 모두 최종 수학·문항 품질 판정과 해설 논리 지적이 저장됐다. 이 재풀이 호출의 성공은 확인하지 못했다. 9월 신규 4회 모두 문제·정답·해설 위치는 가형·나형 각 30/30이었다.

9월의 문항 검수 미통과는 2019년 나형 9번, 2017년 가형 21·27번과 나형 20·30번, 2016년 나형 21·30번이다. 모두 위 표의 V2 렌더 이상과 겹친다.

### 6월 신규 5회

| 시행 연도 | 가형 준비됨 | 나형 준비됨 | 배치 시간 | Gemini 추출 USD | OpenAI 검수 USD | 합계 USD |
|---|---:|---:|---:|---:|---:|---:|
| 2020 | 27/30 | 29/30 | 34분 14초 | 0.6891 | 4.6058 | 5.2950 |
| 2019 | 28/30 | 26/30 | 26분 27초 | 0.7108 | 5.0454 | 5.7562 |
| 2018 | 25/30 | 28/30 | 26분 27초 | 0.7156 | 4.7860 | 5.5015 |
| 2017 | 25/30 | 28/30 | 21분 46초 | 0.6779 | 4.5804 | 5.2583 |
| 2016 | 26/30 | 27/30 | 24분 23초 | 0.6711 | 4.6325 | 5.3036 |

준비되지 않은 문항 번호다. 한 문항에 여러 검수 사유가 있으면 해당 열에 각각 적었다.

| 연도 | 해설 논리 오류 | 교정 의견 처리 필요 | V2 렌더 이상 | 엔진 수정 필요 | 메타 누락 | 정합성 | 문항 검수 미통과 |
|---|---|---|---|---|---|---|---|
| 2020 | 가 26·30, 나 25 | 나 25 | 가 18 | — | — | — | — |
| 2019 | 가 20, 나 18·20·30 | 나 18·30 | 가 18·20, 나 30 | — | — | 나 17 | 가 18·20, 나 30 |
| 2018 | 가 4·19·21·24·30, 나 20·29 | 가 21, 나 29 | 가 21 | — | — | — | 가 21 |
| 2017 | 가 10·13·19·21·29, 나 17·18 | 가 10, 나 18 | 가 29 | — | — | — | — |
| 2016 | 가 18·19·20·21, 나 29 | 가 20 | 나 21·30 | — | — | 가 18 | 나 21·30 |

원본 PDF와 저장된 카드에서 확인한 내용이다.

- 2020 가형 18번 — 원본 해설의 ㄱ 첫 두 줄은 한 번뿐이다. 카드에서는 그래프에 같이 잘린 두 줄이 바로 아래 본문과 중복된다. 그림의 아래 경계를 줄일 후보.
- 2020 가형 27번 — 기본 배치의 카드에는 정답 46만 있었다. 재시도 후 카드에서 원본 해설의 조합식, 조건부확률 계산과 최종 p+q=46을 확인했다.
- 2020 가형 30번 — 기본 배치의 카드에는 정답 331만 있었다. 재시도 후 원본 해설 14쪽의 도입부터 16쪽의 그래프와 최종 계산 21+310=331까지 카드가 생성됐다. 해설 논리 지적은 남았다.
- 2020 나형 13번 — 기본 배치의 로컬 연결 종료로 비었던 해설 카드가 재시도 후 저장됐다. 원본과 카드의 곡선, 넓이 4/3, 정답 ②를 직접 대조했다.
- 2019 가형 18번 — 그림에 아래의 ‘(i) 두 원’과 방정식 한 줄이 함께 들어가 카드 본문과 중복된다. 원본에는 한 번만 나온다.
- 2019 가형 20번 — 원본 해설 PDF 8쪽과 카드 모두 세 수식에 RIGHT가 그대로 찍혔다. 교정 여부는 원본 해설 오류로 판단할 사항이다.
- 2019 나형 17번 — 그림 3개와 본문의 [그림] 자리 2개로 정합성 지적이 열려 있다. 최종 카드에서는 글줄 속 도형 두 개와 하단 R₁·R₂ 그림이 모두 보였다. 하단 그림에 명시적으로 자리를 지정할지 판단할 사항이다.
- 2019 나형 30번 — 원본 12·13쪽의 두 그래프에는 x=1이 있으나 카드에서는 두 그래프 모두 해당 아래 표기가 빠졌다. 그림 하단 확대 후보. 별도 해설 논리 지적이 있다.
- 2018 가형 21번 — 원본 해설 10~11쪽과 카드에서 여러 그림 하단에 다음 문장의 윗조각이 들어간 것을 확인했다. 특히 (vii) 아래에는 바로 다음 본문과 같은 글자 조각이 있다. 별도 해설 논리 지적도 있다.
- 2017 가형 29번 — 원본 해설 12쪽 왼쪽 전개식은 열 경계까지 이어져 ‘=20’으로 끝난다. 카드에는 등호만 남았다. 원본과 대조한 교정 후보는 우변 20이다.
- 2016 가형 18번 — 문제 원본과 카드 모두 쌍곡선 그림 한 개가 발문 아래·선지 위에 있다. 저장된 정합성 지적은 그림 1개에 명시적인 본문 자리 0개다. 수정할 경우 원본의 그림 위치에 자리를 명시할 수 있다. 해설의 ‘타원’ 표현에는 별도 논리 지적이 있다.
- 2016 나형 21번 — 해설 7쪽 오른쪽 (ii)에는 α≠2, (iii)에는 α≠0으로 인쇄되어 있다. 저장 카드에서도 두 조건이 해당 단락에 각각 맞게 표시된다. (iii)의 숫자가 다르다는 지적은 재현되지 않았다.
- 2016 나형 30번 — 해설 11쪽 그래프의 직선 아래에 b=−a+n이 인쇄되어 있다. 카드에서 직선 끝 아래의 식이 잘렸다. 그림 아래쪽 경계를 늘릴 후보.

동일 문항 미리보기의 번호는 가형/나형 순서다.

| 연도 | 연결 후보 | 유사하지만 연결하지 않은 쌍 |
|---|---|---|
| 2020 | 1/1, 23/5 (객관식·주관식만 다름), 8/12, 13/16, 26/18 (객관식·주관식만 다름), 18/21 | 22/8 (본문이 일부 다름), 27/20 (본문이 일부 다름, 정답 값이 다름) |
| 2019 | 4/6, 17/19 | 19/29 (본문이 일부 다름, 정답 값이 다름) |
| 2018 | 20/20, 24/25 | 4/12 (본문이 일부 다름, 정답 값이 다름, 선지 값이 다름) |
| 2017 | 4/5, 7/8, 19/19, 22/22 | — |
| 2016 | 6/6, 8/11, 24/24 | — |

2020년 6월의 시간과 비용에는 승인받은 `mock_continue` 1회가 들어 있다. 기본 배치는 25분 59초, 52/60, USD 4.480941이었다. 가형 검수 요청이 150초에 시간 초과됐고 나형 13번 해설 카드 저장 중 로컬 연결이 끊겼다. 이어서 검수하는 데 8분 15초, OpenAI 11건 USD 0.814034가 들었다. 가형 25·26·27·29·30번은 풀이 시각·전사·렌더 판정이 저장됐고 나형 13번은 해설 카드가 복구됐다. 가형 28번은 기존 AI 풀이 611자, 원본 해설 전사 2,302자, 렌더 판정이 있었다. AI 답과 시험지 정답은 모두 15다. 앱은 준비됨으로 판정해 재시도에서 건너뛰었고, 개별 풀이 시각(`solved_at`)과 자동 답 일치 필드(`answer_matched`)는 비어 있다.

2018년 6월 가형 19~24번에도 150초 시간 초과 문구가 남았다. 여섯 문항 모두 풀이 시각·원본 해설 전사·렌더 판정을 저장한 것을 확인해 재시도 대상에서 제외했다.

### 전체 결과와 비용

- 최종 조회에서 2016~2026년 고3 6·9월 업로드는 22회, 모든 구간이 확정된 회차는 10회, 검수 완료 후 미확정인 회차는 12회였다. 실행 중 2021년 9월도 확정 상태로 바뀌었다. 이번 배치가 확정한 회차는 0회다.
- 신규 9회 540자리에서 문제 연결·문제 위치, 정답, 해설 위치가 각각 540개였다. AI 풀이 본문, 원본 해설 전사, 렌더 검수 시각도 각각 540개였다. 준비됨은 9월 209/240, 6월 269/300으로 합계 478/540이다. 62자리에서 해설 논리 50건, 교정 의견 17건, V2 렌더 16건, 문항 검수 미통과 13건, 그림 자리 정합성 2건을 확인했다(중복 포함). 준비를 막는 메타 누락과 렌더 엔진 수정 필요는 각각 0건이었다. 원본과 저장 카드의 눈대조 범위는 위에 열거한 문항이다.
- 기존 미확정 3회는 2021년 6월 43/46(공통 6·22, 기하 30), 2022년 6월 41/46(공통 8·20·22, 미적 29, 기하 29), 2023년 6월 43/46(공통 21, 확통 26, 기하 28)이었다. 이 11자리 모두 해설 논리 지적이다. 신규 회차와 합해 미확정 12회에서 73자리가 판단을 기다린다.
- 가·나형 동일 문항 연결 후보는 신규 9회에서 30쌍, 본문이나 정답 등을 따로 확인할 유사 후보는 6쌍이다. 별도 병합 미리보기에서도 이미 연결된 쌍은 0개였다. 연결 적용과 병합은 각각 0쌍이다.
- 배치 실행 시간 합계는 기본 9회 3시간 49분 37초, 재시도 포함 3시간 57분 52초다. 첫 배치 시작 12:52:54부터 최종 상태 파일 생성 16:53:18까지 약 4시간이었다(한국 시간).
- Gemini 3.1 Pro Preview 추출 USD 6.278398, 매니저 OpenAI 검수 465건 USD 42.777409, 합계 USD 49.055807이다. Gemini는 시험지·해설 위치 판독 476건과 구간 추출 작업 18개의 토큰 기록에 [표준 단가](https://ai.google.dev/gemini-api/docs/pricing#gemini-3.1-pro-preview)를 적용했다. OpenAI 비용은 검수 문서·지적·렌더 시각으로 연결했고, 그중 USD 2.381371은 같은 계정의 검수 종류와 단독 실행 시간대로 배정했다. 공급사 청구서 및 사용량이 기록되지 않은 실패 요청의 과금 여부는 확인하지 못했다.
- 앞서 별도로 실행한 2020년 9월 시범 1회까지 포함한 2016~2020년 10회 누계는 Gemini USD 6.992734, 매니저 OpenAI USD 47.306872, 합계 USD 54.299606이다. 이후 최종 확정 여부와 관계없이 각 배치가 끝난 때의 결과를 사용했다.
- 이번 신규 9회를 감독한 Codex 계정 주간 사용량은 시작 2%에서 최종 보고 직전 6%로, 그동안 약 4%p 늘었다. 계정 전체가 공유하는 수치다. 이 대화의 토큰 차이에 GPT-6.2 Astra Standard 단가를 적용한 참고 환산액은 약 USD 22다. 실제 구독 추가 청구액은 확인하지 못했다. [Codex 사용 한도 및 단가](https://developers.openai.com/codex/pricing)
- 9회 기본 배치 직후 상태 파일은 `mock_status-2026-11-28T16-43-10-185843.json`, 재시도 파일은 `mock_continue-2026-11-28T16-52-39-034517.json`, 기존 4회까지 포함한 마지막 상태 파일은 `mock_status-2026-11-28T16-53-18-438005.json`이다. 모두 `apps/yggdrasill_manager/build/textbook_batch/`에 있다.

매니저에서 해설 논리 지적은 원본 유지 또는 교정본 반영을 고를 수 있다. 그림 잘림·중복에는 위 목록의 문항만 원본에 맞게 다시 자르는 선택지가 있다. 원본과 카드가 일치한 지적은 해당 문항을 원본과 함께 확인한 뒤 처리할 수 있다. 문항 교정 및 그림 수정은 적용하지 않았다.

### 2017년 9월 평가원 나형 20·30번 재검수 (2026-11-28)

- 20번은 승인 후 해설지 6쪽의 인접 그래프를 한 장으로 다시 잘라 넣고 연속된 그림 표시 두 개를 하나로 합쳤다. 저장 카드에서 그래프 사이의 사선·문자 조각이 사라지고 ㄷ의 도함수 기호 (y′)가 보이는 것을 확인했다.
- 30번은 기존 문항 그림의 가로 정렬을 가운데로 바꿨다. 저장 카드에서 두 그래프가 원본처럼 본문 아래 가운데에 놓인 것을 확인했다.
- 두 문항만 V2 원본 대조를 다시 실행해 모두 통과했다. 18시 50분 매니저 상태 조회에서 20·30번의 준비를 막는 항목은 각각 0개였다. 나형은 준비됨 28/30에서 30/30이 됐고 미확정 상태다. 조회 파일은 `mock_status-2026-11-28T18-50-15-805157.json`이다.

### 2016년 9월 평가원 나형 21·30번 재검수 (2026-11-28)

- 21번 해설의 두 번째 그래프를 해설 PDF 7쪽에 포함된 그림으로 교체했다. 저장된 해설 카드에서 그래프 아래 ‘따라서’ 문장이 한 번만 보였다. 문항 카드에서는 다섯 선지 아래에 그래프가 놓인 것을 확인했다.
- 30번 해설 (iii)에서 변의 길이가 √2와 2인 두 정사각형의 크기를 유지하고 원본의 왼쪽 여백에 맞춰 배치했다. 저장 카드에서 두 길이 표기와 위치를 확인했다.
- 두 문항만 V2 원본 대조를 다시 실행해 모두 통과했다. 두 문항에 열린 지적은 0개였다. 19시 23분 매니저 상태 조회에서 나형은 준비됨 28/30에서 30/30이 됐고 미확정 상태였다. 조회 파일은 `mock_status-2026-11-28T19-23-49-349740.json`이다.

### 2020년 6월 평가원 가형 18번 재검수 (2026-11-28)

- 해설 PDF 7쪽에서 그래프 아래 경계를 줄였다. 저장된 카드에서 두 곡선의 식과 교점 표기가 보이고 ㄱ의 첫 두 부등식이 본문에 한 번만 나오는 것을 확인했다.
- 18번만 V2 원본 대조를 다시 실행해 통과했다. 22시 27분 매니저 상태 조회에서 가형은 준비됨 29/30에서 30/30이 됐고 미확정 상태였다. 조회 파일은 `mock_status-2026-11-28T22-27-16-031723.json`이다.

### 2019년 6월 평가원 가형 18·20번 재검수 (2026-11-28)

- 18번 해설 PDF 6쪽에서 그래프의 아래 경계를 줄였다. 저장 카드에서 두 원호와 (i)·(ii) 표기가 보이고 ‘(i) 두 원’과 두 원의 방정식이 본문에 한 번만 나오는 것을 확인했다.
- 20번은 기존 운영자 교정본을 사용했다. 원본 해설 8쪽의 세 수식에 인쇄된 `RIGHT` 자리에 닫는 중괄호와 제곱이 표시되는 것을 해설 카드에서 확인했다.
- 두 문항만 V2 원본 대조를 실행해 모두 통과했다. 22시 52분 매니저 조회에서 가형은 준비됨 28/30에서 30/30이 됐고 미확정 상태였다. 두 문항에 남은 검수 지적은 0건이다. 조회 파일은 `mock_status-2026-11-28T22-52-43-005352.json`이다.

### 2019년 6월 평가원 나형 30번 재검수 (2026-11-28)

- 해설 PDF 12·13쪽에서 그래프 두 장의 아래 경계를 늘렸다. 저장된 해설 카드에서 두 세로 점근선 아래의 `x=1` 표기와 기존 교정본 (i)의 `t>a` 조건을 확인했다.
- 30번만 V2 원본 대조를 실행해 통과했다. 23시 9분 매니저 조회에서 나형은 준비됨 29/30에서 30/30이 됐고 미확정 상태였다. 30번에 남은 검수 지적은 0건이다. 조회 파일은 `mock_status-2026-11-28T23-09-20-094608.json`이다.

### 2018년 6월 평가원 가형 21번 재검수 (2026-11-28)

- 해설 PDF 9~11쪽에 포함된 원본 이미지로 첫 그래프와 (i)~(vii) 그래프를 교체했다. 학생용 카드에서 첫 그래프와 (ii)의 오른쪽 눈금 `5`가 보이고, 그래프 하단에 섞였던 다음 문장의 글자 조각이 사라진 것을 확인했다. 기존 운영자 교정문과 마지막 `g(t)` 그래프는 그대로다.
- 21번만 V2 원본 대조를 실행해 통과했다. 열린 지적은 0건이며 23시 28분 매니저 조회에서 가형 30문항 모두 준비됨, 미확정 상태였다. 조회 파일은 `mock_status-2026-11-28T23-28-09-676019.json`이다.

### 2017년 6월 평가원 가형 29번 재검수 (2026-11-28)

- 원본 해설 12쪽과 운영자 교정본에서 조건 (나)의 벡터 전개식이 `=20`으로 끝나는 것을 확인했다. 해당 교정본으로 29번만 V2 원본 대조를 1회 실행해 통과했다. 열린 지적은 0건이다.
- 23시 51분 매니저 조회에서 가형은 준비됨 30/30, 미확정 상태였다. 조회 파일은 `mock_status-2026-11-28T23-51-41-474618.json`이다.

### 2016년 6월 평가원 나형 21·30번 재검수 (2026-11-29)

- 30번은 원본 해설 11쪽의 그래프 아래 경계를 872에서 885로 넓혔다(쪽 높이 1000 기준). 저장된 학생용 카드에서 직선의 식 `b=−a+n`이 온전히 보였다. V2 원본 대조 1회 통과, 열린 지적 0건이다.
- 21번은 학생용 카드를 그대로 재검수했다. 원본 해설 7쪽과 카드 모두 ㄴ의 (ii)는 `α≠2`, (iii)는 `α≠0`이다. V2는 다시 (iii)를 `α≠2`로 판정했다. 열린 지적은 이 한 건이다. 10시 35분 매니저 조회에서 나형은 준비됨 29/30, 미확정 상태였다. 조회 파일은 `mock_status-2026-11-29T10-35-48-090697.json`이다.
- 운영 `ai_think` 144에서 21번 한 문항을 다시 대조했다. 원본 해설 확대본 6장과 학생 카드 확대본 5장을 전체 이미지와 함께 보냈다. `gpt-6.1-sol` 1회 검수 비용은 $0.074414였고 해설을 포함한 모든 항목이 통과했다. 11시 08분 매니저 조회에서 나형은 준비됨 30/30, 미확정이었다. 21·30번의 열린 지적과 보류 지적은 각각 0건이었다. 조회 파일은 `mock_status-2026-11-29T11-08-16-910162.json`이다.

### 고3 10월 교육청 2016~2023 추출·검수 (2026-11-29~30)

미확정 8회차 22개 구간의 기본 배치를 한 회차씩 실행했다. 11월 29일 11시 21분부터 14시 12분까지 약 2시간 50분이 걸렸다. 438문항 모두 문항·정답·해설과 문제은행 연결이 있으며 학생 문항 카드·정답 해설 카드·원본을 대조한 기록이 있다. 기본 배치 직후 410문항이 준비됨이었다. 2024~2026년은 각 회차 4개 구간 모두 이미 확정된 상태였다.

11월 30일 03시 17분 운영 매니저에서 428/438문항이 준비됨이었다. 연도순으로 57/60, 58/60, 60/60, 58/60, 57/60, 46/46, 46/46, 46/46이다. 이번 22개 구간은 모두 미확정이다. 최종 조회 파일은 `mock_status-2026-11-30T03-17-39-161990.json`이다.

- 2016 나형 30번은 해설의 네 줄에서 각각 세 좌석 배치와 번호를 복원했다. 업로드가 네 그림 모두에 1번을 준 것을 발견해 고유 순번 1~4를 복구했다. 이후 원본과 같이 왼쪽 여백이 전체 여백의 29.3%가 되도록 네 줄을 각각 52픽셀 왼쪽으로 옮겼고 운영 재검수를 통과했다.
- 2017 나형 10번은 가로·세로 동시 병합 표의 합계 90을 확인했다. 30번은 두 그래프를 해당 풀이 오른쪽에 배치했다. 2020 가형 18번은 해설 문장 안에 음영 그림을 복원했다. 세 문항 모두 운영 재검수를 통과했다.
- 2019 가형 25·29, 나형 13·19·27번은 조판 후 해설 단을 기준으로 잰 위치를 원본과 대조해 통과했다. 2023 공통 12번은 학생 카드의 `a≥0`을 확대 대조해 통과했다. 2020 나형 2번은 중복조합 등호와 양옆 항이 보이는 실측 확대본 4장을 전송해 통과했다.
- 2019 가형 28번은 해설 결론의 ○를 원본과 같은 ◎로 교정했다. 본문에서도 AI 수정안이 최초 추출의 ☆ 한 곳과 ◎ 두 곳을 각각 `\star`와 `\odot`로 바꿔 놓아 세 곳을 원본대로 복원했다. 같은 치환은 이 438문항에서 28번 한 건이었다. 새 AI 수정안과 이전 수정안 적용 시 이 치환을 검사하도록 운영에 반영했다. 학생 카드에서 첫 문단과 마지막 조건, 해설과 그림을 모두 재검수해 통과했다.
- 기본 배치 후 18문항 재검수 $0.379466, 좌표·수식 확대로 9문항 재검수 $0.484575, 등호·결론 교정 후 2문항 재검수 $0.116355, 마지막 28번 재검수 $0.082161이 들었다. 네 차례 재검수는 합계 $1.062557이다. Gemini 추출 추정액은 문서 추출 22건 $3.151296과 페이지 판독 238건 $1.602158이다.
- OpenAI 검수·교정 API 실행 기록 중 회차와 연결되거나 개별 실행 영수증을 확인한 금액은 $23.144027이다. 기본 작업 시간대의 같은 계정에서 회차를 특정할 수 없는 검수 기록이 $8.474411 있어 이를 전부 포함하면 $31.618438이다. 재검수 비용은 이 금액에 포함돼 있다.

| 연도 | 원본 대조 후 남겨 둔 문제·해설 지적 |
|---|---|
| 2016 | 가29는 제시한 평면 배치가 최댓값을 주는 근거가 생략됐다. 나20은 우극한에 대한 교점 개수 논증이 생략됐다. 나29는 문제의 ‘어떤 x,y에 대하여 p이면 q’와 해설이 계산한 두 조건의 교집합이 다르다. |
| 2017 | 가16은 두 구간의 적분상수를 연결하는 연속성 논증이 생략됐다. 가30은 도함수의 중간 줄에 sinθ 대신 cosθ가 인쇄됐다. |
| 2019 | 가11은 OH에서 OF를 구하는 중점 관계가 생략됐다. 나8은 근지수 2와 3이 서로소인 점을 이용해 각 근호가 정수가 되는 이유가 생략됐다. |
| 2020 | 가21은 극한 중간식의 sinθ/θ에 불필요한 제곱이 붙었다. 나15는 1~4의 값을 갖는 X의 기댓값을 6으로 제시했고 출제기관이 모두 정답으로 처리했다. 나25는 나눗셈의 제외 조건에서 x=−1이 빠졌다. |

### 고3 7월 교육청 2016~2023 추출·검수 (2026-12-01~02)

미확정 8회차 26개 구간(2016~2020 가형·나형, 2021~2023 공통·확통·미적·기하)을 `mock` 으로 한 회차씩 돌렸다. 확정은 하지 않았다. 12월 2일 기준 준비됨은 연도순으로 60/60, 59/60, 58/60, 59/60, 59/60, 44/46, 46/46, 44/46 이다(합치기 전 438문항 기준 429). 남은 9문항은 모두 해설 논리 오류·교정 의견으로, 운영자가 판단한다: 2017 가30, 2018 가15·나30, 2019 가26, 2020 가28, 2021 공통14·확통30, 2023 공통22·미적30.

첫 실행은 Gemini 선불 크레딧 소진(`mock_vlm_http_402`)으로 실패했고, 다시 돌려 이어졌다. 2018 나형 7문항은 정답·해설 카드 업로드가 끊겨(`upload_failed:fetch failed`) "코드 수정 필요"로 남았다가 `mock_engine_recheck` 로 풀렸다.

고친 것(원인별):

- **상자 안 여러 줄 aligned (2020 나16).** 상자 줄은 줄마다 따로 조판해 `$\displaystyle \begin{aligned}$` 가 되어 카드가 실패했다. `collapseBoxedAlignedLines` 가 상자 안의 여러 줄 aligned 를 한 줄짜리 `[수식제시]` 로 잇는다.
- **상자 안 수식 묶음 (2016 나19, 2022 공통12).** `[수식제시시작]…[수식제시끝]` 묶음은 상자를 닫는다. 같은 함수가 상자 안 묶음을 등호 맞춤 `[수식제시]\begin{aligned}…` 로 바꿔 상자를 지키고 들여쓴다. 증명 유형 상자의 한 줄 `[수식제시]` 도 같은 폭(2em)으로 따로 한 줄에 둔다.
- **수식 제시줄 오추출 (13문항).** 추출이 "키 큰 수식으로 시작하고 발문이 이어지는 줄"에 `[수식제시]` 를 붙여 원본에 없는 들여쓰기가 생겼다. 엔진 규칙으로 처리하지 않고(제시줄에 한글이 붙는 정상 경우가 있다) 문항마다 원본과 대조해 `mock_stem` 으로 표시만 지웠다: 2016 가30, 2017 나8·25·26·29, 2018 나12·30, 2019 나26, 2020 나13·14·28, 2022 미적26, 2023 미적24. 원본도 들여쓴 2019 가26, 2020 나20, 2023 확통30 은 그대로 두었다.
- **해설 줄 `$…\end{cases}$ $\cdots$ ㉠` (2023 미적30).** `renderExplanationParagraph` 가 짝이 맞는 뒷조각의 `$` 를 벗겨 컴파일이 멈췄다. `$` 가 짝수인 조각은 가장자리 `$` 를 벗기지 않는다.
- **해설 가로 묶음 그림 (2018 가30·나21, 2023 공통22).** 묶음 그림 사이에 짧은 글이 끼면 묶음이 풀려 세로로 쌓였다. `explanationBody` 가 이름표("(ⅱ) $a<0$", 첫 그림 앞에도 있다)는 그림 위 줄로, 그림 밑 설명(한두 줄씩)은 각 그림의 설명으로 옮긴다. 매니저의 `arrangeSolutionFigureMarkers` 에도 같은 규칙을 넣었다(이쪽은 이름표를 설명으로 둔다).
- **해설 그림을 잘못 자른 문항.** 2018 나16(눈금 분모), 2023 미적27(꼭짓점 A), 2022 미적27(글 속 모양 기호에 아랫줄이 섞임)은 다시 잘랐고, 2021 미적26 은 글 속 모양 기호를 새로 넣었다. 2022 미적27 은 문항 본문의 모양 기호 둘도 다시 잘랐다. 배치 도구에 `mock_solfig_recrop` 단계를 더했다(해설 그림 다시 자르기·추가·순서·정렬, 문항 그림 다시 자르기·폭, 한 문항만 다시 검수, 렌더 지적 넘기기, 서비스 경로 카드 받기).
- **그림 크기 (2020 나13).** 글줄 높이를 두 배쯤으로 재서 그림이 절반 폭으로 들어갔다. 재검수에서 맞춰졌다. 측정 상한은 넣지 않았다.

세트 문항(2016 가형·나형 13~14번):

- 모의고사에는 공통 지시문을 둘 자리가 없어 원본 대조에 머리가 빠지고 머리 그림을 자를 좌표도 없었다. `mock_exam_set_headers` 표(20261201210000)를 더하고, 문제지 쪽 판독이 `set_headers` 를 같이 읽어 저장한다. 검수 준비가 머리 크롭(`is_set_header`)을 만들고, 추출이 범위를 넘겨 `set_model` 에 `range_from`·`range_to` 를 쓴다. 세트 키에는 회차·구간을 넣는다(새 추출부터).
- 세트의 일부만 찍을 때 머리 번호는 원본 범위를 쓴다(13번 카드도 `[13~14]`). 세트 문항에도 배점을 찍는다.
- 나14 는 공통 그래프와 자기 그림(주머니)을 둘 다 가진다. 확정 전 카드는 본문에 자기 그림 자리가 없는 형제 문항의 그림을 공통 그림으로 얹어 찍는다(`borrowSetCommonFigure`). 확정 함수 `textbook_review_apply_problem_fix` 도 공통 그림을 그런 문항에서 먼저 고르게 했다(20261202003000). 종전 순서로는 나14 를 반영할 때 주머니 그림이 세트 공통 그림으로 퍼진다.
- 2016 은 `crops` 요청으로 다시 추출했다. 문항은 제자리에서 갱신됐고 검수 기록은 지워지지 않았다. 재추출 뒤에는 `mock_prepare` 를 따로 돌려야 머리 크롭이 생긴다.

운영자 판단으로 넘긴 렌더 지적: 2022 미적27 의 해설 첫 그림 정렬(원본도 단 안에서 가운데), 2016 나13 의 공통 그래프 정렬(같은 종류의 오판).

가형·나형 연결과 합치기: 2017~2020 의 같은 문항 10쌍을 잇고 합쳤다(2017 나5·15·19, 2018 나6·10·18·28, 2019 가27·나18, 2020 나16 자리). `mock_slot_check` 로 열 자리의 원본과 자리 카드를 대조했고 내용이 같았다. 2017 나19 자리는 상자 첫 문장들이 한 문단으로 이어지고 빈칸이 "가"로 찍힌다(합치기 전 본문 그대로). 2020 나9~가23(객관식·단답형만 다름)과 나17~가17(조건 (가)가 다름)은 잇지 않았다. 2016 은 2쌍(나16=가12, 나23=가22)을 잇고 합쳤다. 두 자리 카드도 원본과 같았고, 나16 자리는 자리 배점 4점이 찍힌다(문항은 3점).

확인하지 못한 것: 확정 함수 수정은 실제 확정으로 시험하지 않았다. 세트 키 수정과 `[13~14]` 머리 번호는 테스트로만 확인했다. 준비됨 문항 가운데 위에서 다루지 않은 카드는 눈으로 보지 않았다. OpenAI·Gemini 사용 금액은 조회하지 않았다.

### 고3 4월 교육청 2016~2023 추출·검수 (2026-12-03)

미확정 8회차 26개 구간을 `mock` 으로 한 회차씩 돌렸다(2024·2025 4월과 2026 5월은 이미 확정이라 뺐다). 확정은 하지 않았다. 첫 실행 뒤 준비됨은 연도순으로 59/60, 58/60, 59/60, 59/60, 59/60, 46/46, 44/46, 44/46 이었고(438문항 중 428), 손본 뒤에는 60/60, 59/60, 60/60, 59/60, 59/60, 46/46, 46/46, 46/46 이다(435). 남은 3문항은 원본 해설의 논리 문제로 운영자가 판단한다: 2017 가18(h(n) 증가 근거 누락), 2019 나30(b=2 경계 분류), 2020 나28(좌·우 미분계수 마지막 식의 부호). 셋 다 정답에는 영향이 없다.

실행 전 작업 폴더가 7월 수정이 없는 브랜치로 바뀌어 있었고 재부팅으로 pm2 가 그 코드로 떠 있었다. `main` 을 합치고 게이트웨이 테스트를 돌린 뒤 워커를 재시작하고 시작했다. 배치 전에는 작업 폴더에 `main` 의 추출·엔진 수정이 들어 있는지 먼저 본다.

고친 것(원인별):

- **해설 그림을 잘못 자른 문항.** 2019 나30(해설 (ⅰ) 자리에 (ⅱ) 그래프가 중복), 2018 가28(오른쪽 잘림), 2017 나26(아래 `x=a` 잘림), 2016 나29(격자점 그림 셋 중 하나만), 2022 기하30(왼쪽 위 식 잘림)을 다시 잘랐다. 다시 자를 때 옆 글줄이 끼어들면 경계를 1k 단위 몇 칸씩 좁혀 해설 카드로 확인한다.
- **해설에 `[그림]` 자리만 있고 그림이 없는 문항 (2023 확통28).** `∨□∨□∨` 도식 두 곳이 글자 "[그림]"으로 찍혔다. 한 문항 재검수로는 그림이 생기지 않아 해설 쪽에서 도식을 잘라 새 그림으로 넣었다.
- **재검수로 풀린 해설 옮김 오류 (2022 기하30).** `±` 가 `+` 로 옮겨진 줄은 `rerun` 에서 바로잡혔다.
- **해설 글을 원본대로 고친 문항.** 2022 미적28 은 ∠G₁B₁E₁ 이 ∠G₁B₁F₁ 로 옮겨져 있었다. 2020 가29 는 원본 해설에 중복조합 기호가 `HLSUB3₁` 로 깨져 인쇄돼 있어 운영자 결정으로 ₃H₁ 로 고쳤다.
- **보기의 긴 식이 카드 밖으로 넘친 문항 (2023 공통14).** 원본은 한 줄이지만 카드 폭에서 `=5` 가 잘렸다. 엔진은 두고 그 식만 `\begin{aligned}[t]` 두 줄로 나눠 `mock_stem` 으로 넣었다.
- **빈칸 증명 본문 (2017 가18).** 수정안의 여러 줄 식 뒤 "이므로"가 줄 끝에서 갈라져 `\text{이므로}` 로 식 안에 넣었다.

배치 도구 `mock_solfig_recrop` 에 더한 것: `newview|쪽|영역`·`new|쪽|영역`(해설 그림이 하나도 없을 때 미리보기·추가), `solcard`(정답·해설 카드를 서비스 경로로 받기), `soltext|원래 글|바꿀 글`(해설 글 한 곳을 운영자 수정으로 반영 대기), `qualityok`(검수 화면의 품질 "해결됨으로 승인"과 같은 함수).

운영자 판단으로 넘긴 것: 2022 미적28 의 해설 그림 정렬 지적(원본도 단 폭을 가득 채운 그림)과 문항 그림 크기 지적(품질 승인). 이 문항의 해설 둘째 그림은 원본에서 `D_{n+1}` 글자가 단 경계선에 붙어 있어 경계선이 세로줄로 함께 찍힌다. 그림은 나중에 새로 그릴 예정이다. `mock_continue` 를 다시 돌리면 넘긴 렌더 지적이 되살아나므로, 넘기기는 마지막에 한다.

세트 문항 머리는 2016(가형 11~12, 나형 13~14)만 읽혔다.

가형·나형 연결과 합치기: 2016 의 2쌍(나7=가6, 나28=가28)과 2017 의 1쌍(나11=가7)을 잇고 합쳤다. `mock_slot_check` 로 세 자리의 원본과 자리 카드를 대조했고 내용이 같았다. 2016 나22~가2 는 본문이 일부 달라 잇지 않았다. 2018~2020 은 같은 문항이 없었다.

확인하지 못한 것: 첫 실행에서 네트워크가 끊겼다고 기록된 2016 가11(수정안 단계)은 따로 다시 보지 않았다. 세트 머리 번호가 카드에 찍히는 모습, 고친 뒤의 2020 가29 해설 카드, 준비됨 문항 가운데 위에서 다루지 않은 카드는 눈으로 보지 않았다. OpenAI·Gemini 사용 금액은 조회하지 않았다.

### 고3 3월 교육청 2016~2023 추출·검수 (2026-12-04)

미확정 8회차를 `mock` 으로 한 회차씩 돌렸다. 확정은 하지 않았다. 손본 뒤 준비됨은 연도순으로 59/60, 55/60, 60/60, 58/60, 57/60, 46/46, 46/46, 46/46 이다(438문항 중 427). 남은 11문항은 원본 해설의 논리 지적 10건(2016 가30, 2017 가18·가20·나15·나19·나20, 2019 나24·나30, 2020 가21·나16)과 문항 오류 1건(2020 나8)으로 운영자가 판단한다.

고친 것(원인별):

- **복사·편집 제한이 걸린 PDF (2019).** 열람 암호는 없지만 제한(RC4)이 걸려 있어 추출이 `PDFDocument.load is encrypted` 로 실패했다. `gateway/src/problem_bank/pdf_unlock.js` 가 `/Encrypt` 가 있는 PDF 를 `pdftocairo -pdf` 로 제한 없는 사본으로 바꿔 넘긴다(원본 파일은 그대로 둔다). 실패하면 원본을 그대로 쓴다.
- **선택과목 해설이 옆 과목 것으로 붙은 회차 (2022 기하 ← 미적분).** 해설지 한 쪽에 과목 머리가 둘 이상일 때 워커가 글자 층에서 찾은 머리를 모두 첫 23번 위에 붙였다. `ensureElectiveHeadersFromText` 로 k번째 머리를 k번째 "번호가 다시 시작하는 블록" 위에 붙이게 고쳤다. `assignSolutionSections` 도 머리가 한 과목을 건너뛴 경우와 같은 과목에서 받은 번호가 다시 나오는 경우를 다음 과목으로 넘긴다. 고친 뒤 해설지만 다시 읽히고(`progress.request='solutions'`) `mock_restart` 로 미적분·기하 16문항 해설을 다시 옮겼다.
- **`\degree` 로 옮겨진 각도 기호.** 엔진 템플릿에 없는 명령이라 조판이 실패했다. 새 명령을 정의하지 않고 두 템플릿에서 기존에 쓰던 `^{\circ}` 로 정규화한다.
- **해설 그림이 다른 쪽에 있는 문항 (2022 기하29).** `mock_solfig_recrop` 의 다시 자르기에 쪽을 더했다(`순번|영역|쪽`).
- **세트 공통 발문이 빠진 문항 (2016 가13·14).** 재검수해도 AI 가 같은 값을 쌓아 `commonstem|공통 발문` 으로 직접 넣었다.
- **본문 글 줄 안에 그림이 놓이는 문항 (2017 가20).** "이어 붙지 않은 경우 : [그림]" 처럼 글 오른쪽에 그림이 오는 배치는 엔진의 기존 `inline-text` 자리를 쓴다. `figpos|그림번호|자리|정렬[|폭 em; inline-text 는 높이 em]` 을 더해 그림마다 자리를 정한다.
- **그 밖.** 2020 나21 문항 그림 셋 다시 자르기, 2019 가30 해설에 `[그림]` 자리 6곳을 넣고 중복 캡션 삭제, 2023 기하30 과 2017 의 네트워크 끊김 5문항 재검수.

가형·나형 연결: 2016~2020 다섯 회차 미리보기에서 같은 문항이 0쌍이라 잇거나 합치지 않았다. 2020 나9~가4 는 닮음 0.821 이지만 정답과 선지 값이 달라 다른 문항이다.

실행 중 겪은 것: 매니저앱 `build` 폴더가 지워지면 배치가 `package_config` 없음으로 실패한다(다시 빌드된 뒤 실행). `mock_solfig_recrop` 의 `accept` 가 시작 표시만 남기고 4시간 넘게 멈춘 적이 있다. 원인은 확인하지 못했고, 그 과정만 끝낸 뒤 다시 돌리니 정상이었다. 2019 가30 의 검수 지적은 재검수에서 사라져 넘길 필요가 없었다.

확인하지 못한 것: 2017 가13~16 의 화면 검수가 다시 돌았는지, 2017 나19 본문 속 작은 모양 그림, 중복 캡션을 지운 뒤의 2019 가30 해설 카드, 준비됨 문항 가운데 위에서 다루지 않은 카드는 눈으로 보지 않았다. 가형·나형에 같은 문항이 정말 없는지는 미리보기 결과만 보았다. OpenAI·Gemini 사용 금액은 조회하지 않았다.
