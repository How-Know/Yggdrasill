// 모의고사 문제지·해설 지면 판독: 프롬프트, 응답 정규화, 해설 구간 배정.
//
// 좌표는 교재 크롭과 같은 [ymin, xmin, ymax, xmax] (0~1000) 이다.

export const ELECTIVES = ['probstats', 'calculus', 'geometry'];
// 2020년 시행분까지의 고3 시험지 유형(가형·나형). 시험지 한 부(1~30번)가 구간 하나다. 공통 구간이 없다.
export const LEGACY_TYPES = ['ga', 'na'];
export const SECTIONS = ['common', ...ELECTIVES, ...LEGACY_TYPES];

export const SECTION_LABELS = {
  common: '공통',
  probstats: '확률과 통계',
  calculus: '미적분',
  geometry: '기하',
  ga: '가형',
  na: '나형',
};

// 고3 공통은 1~22, 선택은 23~30. 고1·고2 는 1~30 이 모두 공통이다. 가형·나형은 1~30 이 그 유형 구간이다.
export const GRADE3_COMMON_LAST = 22;
export const ITEM_COUNT = 30;

export function isLegacyType(elective) {
  return LEGACY_TYPES.includes(String(elective ?? '').trim());
}

export function sectionFromLabel(label) {
  const text = String(label || '').replace(/\s+/g, '');
  if (!text) return '';
  if (/확률|통계|확통/.test(text)) return 'probstats';
  if (/미적/.test(text)) return 'calculus';
  if (/기하/.test(text)) return 'geometry';
  if (/공통|수학Ⅰ|수학I|수학Ⅱ|수학II/.test(text)) return 'common';
  return '';
}

/// 학년·번호·지면 선택과목으로 문항이 속한 구간을 정한다.
export function sectionForNumber(grade, number, elective) {
  if (Number(grade) !== 3) return 'common';
  if (isLegacyType(elective)) return elective;
  if (number <= GRADE3_COMMON_LAST) return 'common';
  return ELECTIVES.includes(elective) ? elective : '';
}

export function expectedNumbers(grade, section) {
  if (isLegacyType(section)) return Number(grade) === 3 ? range(1, ITEM_COUNT) : [];
  if (Number(grade) !== 3) {
    return section === 'common' ? range(1, ITEM_COUNT) : [];
  }
  return section === 'common'
    ? range(1, GRADE3_COMMON_LAST)
    : range(GRADE3_COMMON_LAST + 1, ITEM_COUNT);
}

function range(from, to) {
  const out = [];
  for (let n = from; n <= to; n += 1) out.push(n);
  return out;
}

export function parseRegion(raw) {
  const unwrapped =
    Array.isArray(raw) && raw.length === 1 && Array.isArray(raw[0]) && raw[0].length === 4
      ? raw[0]
      : raw;
  if (!Array.isArray(unwrapped) || unwrapped.length !== 4) return null;
  const values = unwrapped.map((v) => Math.round(Number(v)));
  if (values.some((v) => !Number.isFinite(v))) return null;
  const [y1, x1, y2, x2] = values.map((v) => Math.min(1000, Math.max(0, v)));
  if (y2 - y1 < 5 || x2 - x1 < 5) return null;
  return [y1, x1, y2, x2];
}

function parseNumber(raw) {
  const match = String(raw ?? '').match(/\d{1,2}/);
  if (!match) return null;
  const n = Number.parseInt(match[0], 10);
  return n >= 1 && n <= 60 ? n : null;
}

const CIRCLED = ['①', '②', '③', '④', '⑤'];

/// 객관식은 원문자, 단답형은 정수 문자열로 맞춘다.
export function normalizeAnswer(raw) {
  const text = String(raw ?? '').replace(/\s+/g, '').trim();
  if (!text) return null;
  const circled = CIRCLED.find((c) => text.includes(c));
  if (circled) return { kind: 'objective', text: circled };
  const paren = text.match(/^\(?([1-5])\)$/);
  if (paren) return { kind: 'objective', text: CIRCLED[Number(paren[1]) - 1] };
  const number = text.match(/^-?\d{1,4}$/);
  if (number) return { kind: 'subjective', text: number[0] };
  return { kind: 'subjective', text };
}

export function buildProblemPagePrompt({ grade, page }) {
  return [
    '이 이미지는 한국 고등학교 수학 모의고사(교육청 학력평가·평가원 모의평가·수능) 문제지의 한 쪽이다.',
    `학년: 고${grade}. 쪽: ${page}.`,
    '지면은 보통 좌우 2단이다. 이 쪽에 인쇄된 문항을 모두 찾아라.',
    '',
    '규칙',
    '- number: 문항 번호(정수). "1." "23." 처럼 인쇄된 번호다.',
    '- region: 그 문항 하나를 감싸는 사각형 [ymin, xmin, ymax, xmax], 0~1000 좌표.',
    '  번호부터 발문·조건 상자·그림·표·선택지(①~⑤)까지 모두 넣는다.',
    '  아래쪽 끝은 그 문항의 마지막 인쇄 줄(보통 선택지 줄, 단답형은 발문 끝) 바로 아래다.',
    '  문항 아래 풀이용 빈 여백은 넣지 않는다. 다른 단이나 다른 문항을 넣지 않는다.',
    '- 머리글(시험 이름, 교시, "홀수형"), "5지선다형"·"단답형" 같은 구간 이름, 쪽 번호,',
    '  저작권 문구는 문항이 아니다.',
    '- page_title: 지면 맨 위 과목 제목을 그대로 적는다(예: "수학 영역", "수학 영역(확률과 통계)").',
    '- 문항이 없는 쪽(표지, 안내문)이면 items 를 빈 배열로 둔다.',
    '- set_headers: 두 문항 이상이 함께 쓰는 공통 지시문("[13~14] … 13번과 14번의 두 물음에 답하시오.")이 있으면 적는다.',
    '  from·to 는 그 지시문이 가리키는 첫 번호와 끝 번호, region 은 "[13~14]" 머리부터 지시문 글과 그에 딸린',
    '  그림·표·상자까지를 감싸는 사각형이다. 첫 문항의 번호("13.")부터는 넣지 않는다.',
    '  공통 지시문과 거기에 딸린 그림은 문항의 region 에 넣지 않는다. 공통 지시문이 없으면 빈 배열로 둔다.',
    '',
    'JSON 만 출력한다.',
    '{"page_title": "...", "items": [{"number": 1, "region": [ymin, xmin, ymax, xmax]}],',
    ' "set_headers": [{"from": 13, "to": 14, "region": [ymin, xmin, ymax, xmax]}]}',
  ].join('\n');
}

export function normalizeProblemPage(parsed) {
  const out = { pageTitle: '', elective: '', items: [], setHeaders: [] };
  if (!parsed || typeof parsed !== 'object') return out;
  out.pageTitle = String(parsed.page_title ?? '').trim();
  const titleSection = sectionFromLabel(out.pageTitle.replace(/수학\s*영역/g, ''));
  out.elective = ELECTIVES.includes(titleSection) ? titleSection : '';
  const seen = new Set();
  for (const raw of Array.isArray(parsed.items) ? parsed.items : []) {
    const number = parseNumber(raw?.number);
    const region = parseRegion(raw?.region);
    if (!number || !region || seen.has(number)) continue;
    seen.add(number);
    out.items.push({ number, region });
  }
  out.items.sort((a, b) => a.number - b.number);
  // 공통 지시문(세트 머리): 이 쪽에서 찾은 문항 번호로 시작하는 2~5문항 범위만 받는다.
  const seenHeads = new Set();
  for (const raw of Array.isArray(parsed.set_headers) ? parsed.set_headers : []) {
    const from = parseNumber(raw?.from);
    const to = parseNumber(raw?.to);
    const region = parseRegion(raw?.region);
    if (!from || !to || !region || to <= from || to - from > 4) continue;
    if (!seen.has(from) || seenHeads.has(from)) continue;
    seenHeads.add(from);
    out.setHeaders.push({ from, to, region });
  }
  return out;
}

/// lookFor: 앞서 읽었을 때 시작점을 찾지 못한 해설 번호들(다시 읽을 때만 준다).
export function buildSolutionPagePrompt({ grade, page, lookFor = null }) {
  const hint = Array.isArray(lookFor) && lookFor.length > 0
    ? [
        `앞서 이 해설지를 읽었을 때 ${lookFor.join(', ')}번 해설의 시작점을 찾지 못했다.`,
        '이 쪽의 모든 단을 맨 위부터 맨 아래까지 빠짐없이 보고, 그 번호가 이 쪽에 있으면 blocks 에 반드시 넣어라.',
        '이 쪽에 없는 번호는 지어내지 않는다.',
      ]
    : [];
  return [
    '이 이미지는 한국 고등학교 수학 모의고사 "정답 및 해설(풀이)" 지면의 한 쪽이다.',
    `학년: 고${grade}. 쪽: ${page}.`,
    ...hint,
    '지면은 보통 2단~4단이다. 세 가지를 찾아라.',
    '',
    '1) answer_tables: 빠른 정답 상자. "01. ⑤ 02. ④ … 16. 7" 처럼 번호와 정답이 나열된 상자다.',
    '   - label: 상자 머리에 적힌 구간 이름을 그대로 적는다(예: "[공통: 수학Ⅰ·수학Ⅱ]", "[선택: 확률과 통계]").',
    '     머리가 없으면 빈 문자열.',
    '   - region: 상자 전체 [ymin, xmin, ymax, xmax].',
    '   - entries: 상자 안의 모든 번호와 정답. 객관식은 원문자(①~⑤), 단답형은 인쇄된 수 그대로.',
    '2) section_headers: 해설 본문 중간에 새 구간이 시작됨을 알리는 머리(예: "■ [선택: 미적분]",',
    '   "확률과 통계" 큰 제목). 정답 상자 머리는 여기에 다시 적지 않는다.',
    '   - label, region.',
    '3) blocks: 문항별 해설 시작점. 보통 "12. 출제의도 :" 처럼 번호로 시작한다.',
    '   - number: 해설 번호(정수).',
    '   - number_region: 번호 글자만 감싸는 작은 사각형.',
    '   - content_region: 그 번호부터 같은 단에서 다음 해설 번호 바로 위(또는 단의 끝)까지.',
    '     해설이 다음 단이나 다음 쪽으로 이어져도 이 쪽 이 단에 있는 부분만 넣는다.',
    '   - 단 맨 위에서 번호 없이 앞 해설이 이어지는 부분은 블록이 아니다.',
    '- 머리글·꼬리말·쪽 번호·출판사 로고는 무시한다.',
    '',
    'JSON 만 출력한다.',
    '{"answer_tables": [{"label": "", "region": [0,0,0,0], "entries": [{"number": 1, "answer": "⑤"}]}],',
    ' "section_headers": [{"label": "", "region": [0,0,0,0]}],',
    ' "blocks": [{"number": 1, "number_region": [0,0,0,0], "content_region": [0,0,0,0]}]}',
  ].join('\n');
}

export function normalizeSolutionPage(parsed) {
  const out = { answerTables: [], headers: [], blocks: [] };
  if (!parsed || typeof parsed !== 'object') return out;
  for (const raw of arrayOf(parsed.answer_tables)) {
    const entries = [];
    for (const entry of arrayOf(raw?.entries)) {
      const number = parseNumber(entry?.number);
      const answer = normalizeAnswer(entry?.answer);
      if (!number || !answer) continue;
      entries.push({ number, ...answer });
    }
    if (entries.length === 0) continue;
    out.answerTables.push({
      label: String(raw?.label ?? '').trim(),
      region: parseRegion(raw?.region),
      entries,
    });
  }
  for (const raw of arrayOf(parsed.section_headers)) {
    const label = String(raw?.label ?? '').trim();
    const region = parseRegion(raw?.region);
    if (!sectionFromLabel(label) || !region) continue;
    out.headers.push({ label, region });
  }
  for (const raw of arrayOf(parsed.blocks)) {
    const number = parseNumber(raw?.number);
    const numberRegion = parseRegion(raw?.number_region);
    if (!number || !numberRegion) continue;
    out.blocks.push({
      number,
      numberRegion,
      contentRegion: parseRegion(raw?.content_region),
    });
  }
  return out;
}

function arrayOf(value) {
  return Array.isArray(value) ? value : [];
}

/// 한 쪽의 요소들을 왼쪽 끝 x 좌표(`region[1]`) 기준으로 다단(2~4단) 클러스터로 묶는다.
/// 같은 단 안에서는 x 가 약간의 들여쓰기 차이(120 이내)만 나고, 다른 단으로 넘어가면
/// 보통 200 이상 벌어진다.
export function assignColumnsForEvents(events, gapThreshold = 140) {
  const xs = events
    .map((e) => (Array.isArray(e?.region) ? Number(e.region[1]) : NaN))
    .filter((x) => Number.isFinite(x))
    .sort((a, b) => a - b);
  const anchors = [];
  for (const x of xs) {
    if (anchors.length === 0 || x - anchors[anchors.length - 1] >= gapThreshold) {
      anchors.push(x);
    }
  }
  return (region) => {
    if (!Array.isArray(region) || anchors.length <= 1) return 0;
    const x = Number(region[1]);
    if (!Number.isFinite(x)) return 0;
    let bestIdx = 0;
    let bestDist = Infinity;
    for (let i = 0; i < anchors.length; i += 1) {
      const dist = Math.abs(x - anchors[i]);
      if (dist < bestDist) {
        bestDist = dist;
        bestIdx = i;
      }
    }
    return bestIdx;
  };
}

/// 해설 지면들을 읽는 차례(왼쪽 단 위→아래, 오른쪽 단 위→아래, 다음 쪽)로
/// 훑으며 각 정답·해설을 구간에 배정한다.
///
/// [pages] 는 `{ page, result }` 목록(result 는 normalizeSolutionPage 결과)이다.
/// 고3 은 번호 22 이하를 공통으로 두고, 23 이상은 마지막으로 본 선택과목 머리나
/// 정답 상자의 구간을 따른다. 머리를 못 봤으면 [paperElective] 로 둔다. 해설에
/// 세 선택과목이 모두 실린 지면도 머리마다 구간이 바뀌므로 셋 다 채워진다.
///
/// 같은 구간·번호가 다시 나오면 처음 것만 남긴다.
export function assignSolutionSections({ grade, paperElective = '', pages }) {
  const answers = new Map();
  const solutions = new Map();
  let currentElective = '';
  const keyOf = (section, number) => `${section}|${number}`;
  const resolve = (number, labelSection) => {
    if (Number(grade) !== 3) return 'common';
    // 가형·나형 해설지는 한 부가 통째로 그 유형의 해설이다.
    if (isLegacyType(paperElective)) return paperElective;
    if (number <= GRADE3_COMMON_LAST) return 'common';
    if (ELECTIVES.includes(labelSection)) return labelSection;
    return currentElective || (ELECTIVES.includes(paperElective) ? paperElective : '');
  };
  // 한 부에 세 과목 해설이 차례로(확통→미적분→기하) 실린 해설지에서 AI 가 과목 머리를 잘못 읽어도
  // 번호 흐름으로 바로잡는다(2022 고3 3월: 미적분 해설이 기하로 붙었다).
  const hasBlocksOf = (section) => [...solutions.keys()].some((key) => key.startsWith(`${section}|`));
  let lastElectiveNumber = 0;
  const switchElective = (section) => {
    let next = section;
    const from = ELECTIVES.indexOf(currentElective);
    const to = ELECTIVES.indexOf(section);
    // 머리가 한 과목을 건너뛰었는데 그 과목 해설이 아직 하나도 없으면, 건너뛴 과목의 머리로 본다.
    if (from >= 0 && to > from + 1 && !hasBlocksOf(ELECTIVES[from + 1])) next = ELECTIVES[from + 1];
    if (next !== currentElective) lastElectiveNumber = 0;
    currentElective = next;
  };
  const farApart = (a, b) =>
    !a || !b || Math.abs((a[0] ?? 0) - (b[0] ?? 0)) > 30 || Math.abs((a[1] ?? 0) - (b[1] ?? 0)) > 30;

  for (const { page, result } of pages || []) {
    if (!result) continue;
    const events = [];
    for (const table of result.answerTables || []) {
      events.push({ kind: 'table', region: table.region, table });
    }
    for (const header of result.headers || []) {
      events.push({ kind: 'header', region: header.region, header });
    }
    for (const block of result.blocks || []) {
      events.push({ kind: 'block', region: block.numberRegion, block });
    }
    const colOf = assignColumnsForEvents(events);
    events.sort((a, b) => {
      const col = colOf(a.region) - colOf(b.region);
      if (col !== 0) return col;
      return (a.region?.[0] ?? 0) - (b.region?.[0] ?? 0);
    });
    for (const event of events) {
      if (event.kind === 'header') {
        const section = sectionFromLabel(event.header.label);
        if (ELECTIVES.includes(section)) switchElective(section);
        continue;
      }
      if (event.kind === 'table') {
        const labelSection = sectionFromLabel(event.table.label);
        // 같은 쪽에 해설 블록(23~30)이 함께 있는 상자만 구간 전환에 쓴다.
        // 1쪽 빠른 정답 모아보기(확통·미적·기하 3상자)가 뒤쪽 해설 구간을 오염시키지 않게 한다.
        const hasElectiveBlocksOnPage = (result.blocks || []).some((b) => b.number > GRADE3_COMMON_LAST);
        if (hasElectiveBlocksOnPage && ELECTIVES.includes(labelSection)) {
          switchElective(labelSection);
        }
        for (const entry of event.table.entries) {
          const section = resolve(entry.number, labelSection);
          if (!section) continue;
          const key = keyOf(section, entry.number);
          if (answers.has(key)) continue;
          answers.set(key, {
            section,
            number: entry.number,
            kind: entry.kind,
            text: entry.text,
            page,
            region: event.table.region,
          });
        }
        continue;
      }
      const { block } = event;
      let section = resolve(block.number, '');
      if (!section) continue;
      let key = keyOf(section, block.number);
      if (ELECTIVES.includes(section)) {
        // 같은 과목에서 이미 받은 번호가, 더 뒤 번호까지 지난 다음 다른 자리에서 다시 나오면
        // 다음 과목 해설이 시작된 것이다(머리를 못 읽었거나 엉뚱한 자리에 읽은 경우).
        const prev = solutions.get(key);
        const nextSection = ELECTIVES[ELECTIVES.indexOf(section) + 1];
        if (
          prev &&
          nextSection &&
          lastElectiveNumber >= block.number &&
          (prev.page !== page || farApart(prev.numberRegion, block.numberRegion)) &&
          !solutions.has(keyOf(nextSection, block.number))
        ) {
          currentElective = nextSection;
          section = nextSection;
          key = keyOf(section, block.number);
        }
        lastElectiveNumber = block.number;
      }
      if (solutions.has(key)) continue;
      solutions.set(key, {
        section,
        number: block.number,
        page,
        numberRegion: block.numberRegion,
        contentRegion: block.contentRegion,
      });
    }
  }
  return { answers, solutions };
}

/// 문제지 판독 결과를 구간별 문항으로 모은다.
///
/// 고3 공통은 첫 문제지에서만 받는다. 나머지 문제지는 선택 문항만 낸다.
export function assignProblemItems({ grade, paperElective, pages, takeCommon }) {
  const out = [];
  for (const { page, result } of pages || []) {
    if (!result) continue;
    const elective = paperElective || result.elective;
    for (const item of result.items) {
      const section = sectionForNumber(grade, item.number, elective);
      if (!section) continue;
      if (section === 'common' && !takeCommon) continue;
      out.push({ section, number: item.number, page, region: item.region });
    }
  }
  const seen = new Set();
  return out.filter((item) => {
    const key = `${item.section}|${item.number}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

/// 문제지 판독 결과에서 공통 지시문(세트 머리)을 구간별로 모은다. 구간은 첫 문항 번호로 정한다.
export function assignProblemSetHeaders({ grade, paperElective, pages, takeCommon }) {
  const out = [];
  const seen = new Set();
  for (const { page, result } of pages || []) {
    if (!result) continue;
    const elective = paperElective || result.elective;
    for (const header of result.setHeaders || []) {
      const section = sectionForNumber(grade, header.from, elective);
      if (!section || sectionForNumber(grade, header.to, elective) !== section) continue;
      if (section === 'common' && !takeCommon) continue;
      const key = `${section}|${header.from}`;
      if (seen.has(key)) continue;
      seen.add(key);
      out.push({ section, from: header.from, to: header.to, page, region: header.region });
    }
  }
  return out;
}

/// 해설 PDF 텍스트에서 선택과목 해설이 시작하는 쪽을 찾는다(1부터).
/// 평가원의 `■ [선택: 미적분]`, 교육청의 `[미적분]`, `확률과 통계 해설` 등을 모두 찾는다.
/// 텍스트 층이 없거나 못 찾으면 null.
/// 글자 층에 '[기하]' 같은 선택과목 머리가 있는 쪽은 그 과목의 23번 블록 바로 위에 머리표를 보장한다.
/// AI 가 머리를 엉뚱한 단에 찍었거나 빠뜨렸어도 23번 바로 위에서 구간이 바뀌게 한다.
///
/// 한 쪽에 머리가 둘 이상이면(앞 과목 해설이 끝나고 다음 과목이 같은 쪽에서 시작) 읽는 차례로
/// k 번째 머리를 k 번째 "번호가 다시 시작하는 블록"에 붙인다. 예전에는 모든 머리를 첫 23번 위에 놓아
/// 앞 과목 해설이 통째로 뒤 과목으로 붙었다(2022 고3 3월: 미적분 해설이 기하로).
export function ensureElectiveHeadersFromText(pageEntry, pageText) {
  const result = pageEntry?.result;
  if (!result) return [];
  const labeled = ELECTIVES.filter((el) => electiveStartPageFromText([pageText || ''], el) === 1);
  if (labeled.length === 0) return [];
  const electiveBlocks = (result.blocks || []).filter((b) => b.number > GRADE3_COMMON_LAST && b.numberRegion);
  const colOf = assignColumnsForEvents(electiveBlocks.map((b) => ({ region: b.numberRegion })));
  const ordered = [...electiveBlocks].sort((a, b) => {
    const col = colOf(a.numberRegion) - colOf(b.numberRegion);
    if (col !== 0) return col;
    return a.numberRegion[0] - b.numberRegion[0];
  });
  // 과목이 시작하는 블록: 23번, 또는 번호가 앞 블록보다 작아지는 블록.
  const starts = ordered.filter((b, i) => b.number === 23 || (i > 0 && b.number < ordered[i - 1].number));
  // 23번이 없는 쪽(앞 쪽에서 넘어온 해설만 있는 쪽 등)은 예전처럼 22 뒤 가장 작은 번호를 쓴다.
  if (starts.length === 0 && labeled.length === 1 && ordered.length > 0) {
    starts.push([...ordered].sort((a, b) => a.number - b.number)[0]);
  }
  const added = [];
  labeled.forEach((el, i) => {
    // 머리가 하나뿐이면 예전처럼 첫 시작 블록에 붙인다(마지막 과목인 기하만 마지막 시작 블록).
    const target =
      labeled.length === 1
        ? el === ELECTIVES[ELECTIVES.length - 1]
          ? starts[starts.length - 1]
          : starts[0]
        : starts[i];
    if (!target) return;
    const region = [
      Math.max(0, target.numberRegion[0] - 10),
      target.numberRegion[1],
      target.numberRegion[0],
      target.numberRegion[3],
    ];
    result.headers = (result.headers || []).filter((h) => sectionFromLabel(h.label) !== el);
    result.headers.push({ label: SECTION_LABELS[el], region });
    added.push({ elective: el, region });
  });
  return added;
}

export function electiveStartPageFromText(pageTexts, elective) {
  // 가형·나형 해설지는 1쪽부터 그 유형의 해설이다.
  if (!ELECTIVES.includes(elective)) return null;
  const label = SECTION_LABELS[elective];
  if (!label) return null;
  const spaced = label.replace(/\s+/g, '\\s*');
  const patterns = [
    new RegExp(`선택\\s*[:：]?\\s*${spaced}`),
    new RegExp(`\\[\\s*${spaced}\\s*\\]`),
    new RegExp(`${spaced}\\s*(?:정답|해설)`),
  ];
  for (let i = 0; i < (pageTexts || []).length; i += 1) {
    const text = pageTexts[i] || '';
    if (patterns.some((p) => p.test(text))) return i + 1;
  }
  return null;
}
