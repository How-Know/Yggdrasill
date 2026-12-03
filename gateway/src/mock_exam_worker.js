// 모의고사 기출 추출 워커.
//
// status='queued' 인 mock_exams 를 하나씩 집어 다음을 차례로 한다.
//   1) 문제지 지면마다 문항 번호·영역(크롭)을 판독해 mock_exam_items 에 쓴다.
//   2) 해설 지면마다 빠른 정답 상자·구간 머리·문항별 해설 시작점을 판독해
//      정답과 해설 위치를 채운다. 사람이 고친 값(manual)은 건드리지 않는다.
//   3) 구간(공통·선택과목)마다 pb_documents + pb_extract_jobs 를 만들어
//      문제은행 추출 워커에 넘긴다.
// docs/architecture/mock-exam.md 참고.

import 'dotenv/config';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFile as execFileCb } from 'node:child_process';
import { promisify } from 'node:util';
import { pathToFileURL } from 'node:url';
import { createClient } from '@supabase/supabase-js';
import { PDFDocument } from 'pdf-lib';
import { callGeminiImageJson } from './mock_exam/gemini_image.js';
import {
  ELECTIVES,
  LEGACY_TYPES,
  SECTIONS,
  SECTION_LABELS,
  assignProblemItems,
  assignProblemSetHeaders,
  assignSolutionSections,
  buildProblemPagePrompt,
  buildSolutionPagePrompt,
  electiveStartPageFromText,
  expectedNumbers,
  isLegacyType,
  normalizeProblemPage,
  normalizeSolutionPage,
  sectionFromLabel,
} from './mock_exam/mock_pages.js';
import { fillMissingSolutionBlocks } from './mock_exam/solution_anchor.js';
import { readSolutionEvidence } from './mock_exam/solution_evidence.js';
import { logVlmUsage } from './textbook/vlm_usage_log.js';
import { syncMockExamFolder } from './mock_exam/register_files.js';
import { syncMockExamPresetsForExam } from './mock_exam/mock_preset.js';

const execFileAsync = promisify(execFileCb);

const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_SERVICE_ROLE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
const GEMINI_API_KEY = String(
  process.env.GEMINI_API_KEY || process.env.GOOGLE_API_KEY || '',
).trim();
const MODEL = String(
  process.env.MOCK_EXAM_VLM_MODEL ||
    process.env.TEXTBOOK_VLM_MODEL ||
    process.env.PB_VLM_MODEL ||
    'gemini-3.1-pro-preview',
).trim();
const INTERVAL_MS = Math.max(
  2000,
  Number.parseInt(process.env.MOCK_EXAM_WORKER_INTERVAL_MS || '5000', 10) || 5000,
);
const STALE_MS = Math.max(
  5 * 60_000,
  Number.parseInt(process.env.MOCK_EXAM_STALE_MS || '1800000', 10) || 1800000,
);
const PAGE_CONCURRENCY = Math.max(
  1,
  Number.parseInt(process.env.MOCK_EXAM_PAGE_CONCURRENCY || '3', 10) || 3,
);
const RENDER_DPI = Number.parseInt(process.env.MOCK_EXAM_RENDER_DPI || '130', 10) || 130;
const PROCESS_ONCE = process.argv.includes('--once');
const SYNC_MS = Math.max(
  0,
  Number.parseInt(process.env.MOCK_EXAM_SYNC_MS || '30000', 10) || 30000,
);
const PB_SOURCE_VERSION = 'mock_exam_pdf_v1';
const ELECTIVE_ORDER = ['', ...ELECTIVES, ...LEGACY_TYPES];
const ORG_LABELS = { edu: '교육청', kice: '평가원', csat: '수능' };
const COURSE_KEYS = {
  probstats: 'H-probstats',
  calculus: 'H-calculus',
  geometry: 'H-geometry',
};

let supa = null;

function compact(v) {
  return String(v ?? '').trim();
}

function log(event, payload = {}) {
  console.log(`[mock-exam-worker] ${event}`, JSON.stringify(payload));
}

export function mockExamTitle(exam) {
  return `${exam.exam_year} 고${exam.grade} ${exam.exam_month}월 ${ORG_LABELS[exam.org] || ''}`.trim();
}

async function mapLimit(items, limit, fn) {
  const out = new Array(items.length);
  let next = 0;
  const run = async () => {
    while (next < items.length) {
      const i = next;
      next += 1;
      out[i] = await fn(items[i], i);
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, run));
  return out;
}

async function withTempPdf(buffer, fn) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mock-exam-'));
  const pdfPath = path.join(dir, 'source.pdf');
  fs.writeFileSync(pdfPath, buffer);
  try {
    return await fn(pdfPath, dir);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

async function renderPage(pdfPath, dir, page) {
  const outBase = path.join(dir, `p${page}`);
  await execFileAsync(
    'pdftoppm',
    ['-png', '-f', String(page), '-l', String(page), '-singlefile', '-r', String(RENDER_DPI), pdfPath, outBase],
    { timeout: 60_000, windowsHide: true },
  );
  return fs.readFileSync(`${outBase}.png`);
}

async function pageTexts(pdfPath) {
  try {
    const { stdout } = await execFileAsync('pdftotext', ['-layout', pdfPath, '-'], {
      timeout: 60_000,
      windowsHide: true,
      maxBuffer: 64 * 1024 * 1024,
    });
    return String(stdout || '').split('\f');
  } catch (_) {
    return [];
  }
}

async function downloadPaper(paper) {
  const { data, error } = await supa.storage
    .from(paper.storage_bucket || 'problem-documents')
    .download(paper.storage_path);
  if (error || !data) {
    throw new Error(`mock_paper_download_failed:${paper.id}:${error?.message || 'no_data'}`);
  }
  return Buffer.from(await data.arrayBuffer());
}

async function updateExam(examId, patch) {
  const { error } = await supa
    .from('mock_exams')
    .update({ ...patch, locked_at: new Date().toISOString() })
    .eq('id', examId);
  if (error) throw new Error(`mock_exam_update_failed:${error.message}`);
}

async function setProgress(exam, stage, progress) {
  exam.progress = { ...(exam.progress || {}), ...progress };
  await updateExam(exam.id, { stage, progress: exam.progress });
}

async function readPages({ paper, buffer, pages, prompt, normalize, stage }) {
  return withTempPdf(buffer, async (pdfPath, dir) =>
    mapLimit(pages, PAGE_CONCURRENCY, async (page) => {
      const png = await renderPage(pdfPath, dir, page);
      let lastResult = { page, result: normalize(null) };
      for (let attempt = 0; attempt < 2; attempt += 1) {
        const res = await callGeminiImageJson({
          imageBuffer: png,
          prompt: prompt(page),
          model: MODEL,
          apiKey: GEMINI_API_KEY,
        });
        logVlmUsage(stage, res.usageMetadata, {
          paper: paper.id.slice(0, 8),
          page,
          elapsed: `${res.elapsedMs}ms`,
        });
        const result = normalize(res.parsedJson);
        lastResult = { page, result };
        const hasContent =
          (result?.items?.length || 0) > 0 ||
          (result?.blocks?.length || 0) > 0 ||
          (result?.answerTables?.length || 0) > 0 ||
          (result?.headers?.length || 0) > 0;
        if (hasContent) break;
      }
      return lastResult;
    }),
  );
}

function sortPapers(papers, kind) {
  return papers
    .filter((p) => p.kind === kind)
    .sort((a, b) => ELECTIVE_ORDER.indexOf(a.elective) - ELECTIVE_ORDER.indexOf(b.elective));
}

async function loadItems(examId) {
  const { data, error } = await supa
    .from('mock_exam_items')
    .select('*')
    .eq('exam_id', examId);
  if (error) throw new Error(`mock_items_fetch_failed:${error.message}`);
  const map = new Map();
  for (const row of data || []) map.set(`${row.section}|${row.problem_number}`, row);
  return map;
}

// 이번에 읽은 구간의 공통 지시문(세트 머리)을 새로 읽은 것으로 바꾼다. 표가 아직 없는 DB(마이그레이션 전)에서는
// 머리 없이 추출이 이어지도록 실패를 기록만 한다.
async function replaceSetHeaders(examId, sections, rows) {
  if (sections.length === 0) return;
  const removed = await supa.from('mock_exam_set_headers').delete().eq('exam_id', examId).in('section', sections);
  if (removed.error) {
    console.warn(`[mock-exam] set_headers_skip: ${removed.error.message}`);
    return;
  }
  if (rows.length === 0) return;
  const { error } = await supa.from('mock_exam_set_headers').insert(rows);
  if (error) console.warn(`[mock-exam] set_headers_insert_failed: ${error.message}`);
}

async function upsertItems(rows) {
  if (rows.length === 0) return;
  const { error } = await supa
    .from('mock_exam_items')
    .upsert(rows, { onConflict: 'exam_id,section,problem_number' });
  if (error) throw new Error(`mock_items_upsert_failed:${error.message}`);
}

// 쪽수를 센다. pdf-lib 이 쪽 목록을 읽지 못하는 PDF 가 있다(2017 수능 해설지: 객체 참조가 깨져 있어
// "Expected instance of PDFDict" 로 실패). 쪽 그림과 글자는 poppler 로 읽으므로 그때는 poppler 로 센다.
function pdfInfoPageCount(stdout) {
  return Number((String(stdout || '').match(/^Pages:\s+(\d+)/m) || [])[1] || 0);
}

async function pdfPageCount(buffer) {
  try {
    const doc = await PDFDocument.load(buffer, { ignoreEncryption: true });
    return doc.getPageCount();
  } catch (error) {
    const count = await withTempPdf(buffer, async (pdfPath) => {
      const { stdout } = await execFileAsync('pdfinfo', [pdfPath], { timeout: 60_000, windowsHide: true });
      return pdfInfoPageCount(stdout);
    }).catch(() => 0);
    if (!(count > 0)) throw error;
    return count;
  }
}

async function savePageCount(paper, buffer) {
  const count = await pdfPageCount(buffer);
  if (paper.page_count !== count) {
    await supa.from('mock_exam_papers').update({ page_count: count }).eq('id', paper.id);
    paper.page_count = count;
  }
  return count;
}

// only: 뽑을 구간(Set). 주면 그 구간의 문제지만 읽고 다른 구간의 문항 영역은 건드리지 않는다.
async function stageCrops(exam, papers, { only = null } = {}) {
  const problems = sortPapers(papers, 'problem');
  if (problems.length === 0) throw new Error('mock_problem_paper_missing');
  const rows = [];
  const headerRows = [];
  let commonLastPage = 0;
  if (only && !only.has('common')) {
    // 공통이 끝나는 쪽은 이미 뽑아 둔 공통 문항에서 읽는다.
    for (const row of (await loadItems(exam.id)).values()) {
      if (row.section === 'common' && row.paper_id === problems[0].id) {
        commonLastPage = Math.max(commonLastPage, Number(row.raw_page) || 0);
      }
    }
  }
  for (let i = 0; i < problems.length; i += 1) {
    const paper = problems[i];
    const takeCommon = i === 0 && (!only || only.has('common'));
    if (only && !takeCommon && !only.has(paper.elective)) continue;
    const buffer = await downloadPaper(paper);
    const pageCount = await savePageCount(paper, buffer);
    const pages = [];
    for (let p = 1; p <= pageCount; p += 1) {
      if (!takeCommon && p <= commonLastPage) continue;
      pages.push(p);
    }
    await setProgress(exam, 'crops', {
      crops: { paper: paper.elective || 'common', done: i, total: problems.length },
    });
    const read = await readPages({
      paper,
      buffer,
      pages,
      prompt: (page) => buildProblemPagePrompt({ grade: exam.grade, page }),
      normalize: normalizeProblemPage,
      stage: 'mock-crops',
    });
    const items = assignProblemItems({
      grade: exam.grade,
      paperElective: paper.elective,
      pages: read,
      takeCommon,
    });
    if (takeCommon) {
      commonLastPage = items
        .filter((item) => item.section === 'common')
        .reduce((max, item) => Math.max(max, item.page), 0);
    }
    for (const item of items) {
      if (only && !only.has(item.section)) continue;
      rows.push({
        academy_id: exam.academy_id,
        exam_id: exam.id,
        section: item.section,
        problem_number: item.number,
        paper_id: paper.id,
        raw_page: item.page,
        item_region_1k: item.region,
        // 문항 영역을 새로 잡았다: 선지 번호 자리는 다음 검수 준비 때 다시 읽는다(review_staging.js 4-1).
        choice_number_region_1k: null,
      });
    }
    for (const header of assignProblemSetHeaders({
      grade: exam.grade,
      paperElective: paper.elective,
      pages: read,
      takeCommon,
    })) {
      if (only && !only.has(header.section)) continue;
      headerRows.push({
        academy_id: exam.academy_id,
        exam_id: exam.id,
        section: header.section,
        paper_id: paper.id,
        raw_page: header.page,
        set_from: header.from,
        set_to: header.to,
        region_1k: header.region,
      });
    }
  }
  await upsertItems(rows);
  await replaceSetHeaders(exam.id, [...new Set(rows.map((row) => row.section))], headerRows);
  return rows.length;
}

// only: 뽑을 구간(Set). 주면 그 구간의 정답·해설 위치만 쓰고 다른 구간의 값은 건드리지 않는다.
async function stageSolutions(exam, papers, { replaceVlm = false, only = null } = {}) {
  const solutions = sortPapers(papers, 'solution');
  if (solutions.length === 0) return { answers: 0, solutions: 0 };
  const existing = await loadItems(exam.id);
  const answers = new Map();
  const positions = new Map();
  const readBySha = new Map();
  for (let i = 0; i < solutions.length; i += 1) {
    const paper = solutions[i];
    // 공통 해설은 첫 해설지에서 받는다. 선택과목만 뽑을 때는 그 과목 해설지만 본다.
    const fromFirstPage = i === 0 && (!only || only.has('common'));
    if (only && !fromFirstPage && !only.has(paper.elective)) continue;
    const shaKey = compact(paper.sha256);
    let read = shaKey ? readBySha.get(shaKey) : null;
    if (!read) {
      const buffer = await downloadPaper(paper);
      const pageCount = await savePageCount(paper, buffer);
      const texts = await withTempPdf(buffer, (pdfPath) => pageTexts(pdfPath));
      // 공통 해설은 첫 해설지에서 받는다. 나머지는 선택과목 머리가 있는 쪽부터 본다.
      let startPage = 1;
      if (!fromFirstPage && paper.elective) {
        startPage = electiveStartPageFromText(texts, paper.elective) || 1;
      }
      const pages = [];
      // 선택과목만 뽑을 때는 1쪽의 빠른 정답 상자도 읽는다(그 과목 정답이 거기에만 있는 해설지가 있다).
      if (only && startPage > 1) pages.push(1);
      for (let p = startPage; p <= pageCount; p += 1) pages.push(p);
      await setProgress(exam, 'solutions', {
        solutions: { paper: paper.elective || 'common', done: i, total: solutions.length },
      });
      read = await readPages({
        paper,
        buffer,
        pages,
        prompt: (page) => buildSolutionPagePrompt({ grade: exam.grade, page }),
        normalize: normalizeSolutionPage,
        stage: 'mock-solutions',
      });
      // 텍스트 층에 '[기하]' 등이 있는 쪽은 23번 블록 바로 위에 머리표를 보장한다.
      // VLM 이 머리를 엉뚱한 단에 찍었거나 빠뜨렸어도 23번 바로 위에서 구간이 바뀌게 한다.
      for (const pageEntry of read) {
        // 가형·나형 해설지에는 선택과목 구간이 없다.
        if (isLegacyType(paper.elective)) break;
        const pageText = texts[pageEntry.page - 1] || '';
        for (const el of ELECTIVES) {
          if (electiveStartPageFromText([pageText], el) !== 1) continue;
          const b23 = (pageEntry.result?.blocks || []).find((b) => b.number === 23);
          const firstAfter22 =
            b23 ||
            (pageEntry.result?.blocks || [])
              .filter((b) => b.number > 22)
              .sort((a, b) => a.number - b.number)[0];
          if (!firstAfter22?.numberRegion) continue;
          const synthRegion = [
            Math.max(0, firstAfter22.numberRegion[0] - 10),
            firstAfter22.numberRegion[1],
            firstAfter22.numberRegion[0],
            firstAfter22.numberRegion[3],
          ];
          pageEntry.result.headers = (pageEntry.result.headers || []).filter(
            (h) => sectionFromLabel(h.label) !== el,
          );
          pageEntry.result.headers.push({ label: SECTION_LABELS[el], region: synthRegion });
        }
      }
      // AI 가 빠뜨린 해설 시작점(한 단을 통째로 건너뛰는 일이 있다)을 채운다:
      // 글자 층의 "12. [출제의도]" → 그래도 없으면 그 쪽만 한 번 더 읽는다(solution_anchor.js).
      const filled = await fillMissingSolutionBlocks({
        grade: exam.grade,
        paperElective: paper.elective,
        fromFirstPage,
        only,
        pages: read,
        known: positions,
        assign: (list) =>
          assignSolutionSections({ grade: exam.grade, paperElective: paper.elective, pages: list }).solutions,
        loadEvidence: () => readSolutionEvidence(buffer),
        reread: (pageList, numbers) =>
          readPages({
            paper,
            buffer,
            pages: pageList,
            prompt: (page) => buildSolutionPagePrompt({ grade: exam.grade, page, lookFor: numbers }),
            normalize: normalizeSolutionPage,
            stage: 'mock-solutions-reread',
          }),
      });
      read = filled.pages;
      if (filled.textLayer.length + filled.rereadPages.length + filled.missing.length + filled.errors.length > 0) {
        const label = (list) => list.map((x) => `${x.section ? `${x.section} ` : `p${x.page} `}${x.number}`);
        log('solution_fill', {
          exam: exam.id.slice(0, 8),
          paper: paper.id.slice(0, 8),
          text_layer: label(filled.textLayer),
          reread_pages: filled.rereadPages,
          reread: label(filled.reread),
          still_missing: label(filled.missing),
          errors: filled.errors,
        });
      }
      if (shaKey && startPage === 1) readBySha.set(shaKey, read);
    } else {
      await setProgress(exam, 'solutions', {
        solutions: { paper: paper.elective || 'common', done: i, total: solutions.length },
      });
    }
    const assigned = assignSolutionSections({
      grade: exam.grade,
      paperElective: paper.elective,
      pages: read,
    });
    for (const [key, value] of assigned.answers) {
      if (!answers.has(key)) answers.set(key, value);
    }
    for (const [key, value] of assigned.solutions) {
      if (!positions.has(key)) positions.set(key, { ...value, paperId: paper.id });
    }
  }

  const rows = [];
  const keys = new Set([...answers.keys(), ...positions.keys()]);
  if (replaceVlm) {
    for (const key of existing.keys()) keys.add(key);
  }
  for (const key of keys) {
    const [section, numberText] = key.split('|');
    if (only && !only.has(section)) continue;
    const number = Number(numberText);
    const prev = existing.get(key);
    const row = {
      academy_id: exam.academy_id,
      exam_id: exam.id,
      section,
      problem_number: number,
    };
    const answer = answers.get(key);
    if (answer && prev?.answer_source !== 'manual') {
      row.answer_kind = answer.kind;
      row.answer_text = answer.text;
      row.answer_source = 'vlm';
    }
    const position = positions.get(key);
    if (prev?.solution_source !== 'manual') {
      if (position) {
        row.solution_paper_id = position.paperId;
        row.solution_raw_page = position.page;
        row.solution_number_region_1k = position.numberRegion;
        row.solution_content_region_1k = position.contentRegion;
        row.solution_source = 'vlm';
      } else if (replaceVlm && prev?.solution_raw_page != null) {
        row.solution_paper_id = null;
        row.solution_raw_page = null;
        row.solution_number_region_1k = null;
        row.solution_content_region_1k = null;
        row.solution_source = 'vlm';
      }
    }
    if (Object.keys(row).length > 4) rows.push(row);
  }
  // upsert 는 행마다 컬럼이 같아야 하므로 바뀌는 컬럼 묶음별로 나눠 쓴다.
  const groups = new Map();
  for (const row of rows) {
    const signature = Object.keys(row).sort().join(',');
    if (!groups.has(signature)) groups.set(signature, []);
    groups.get(signature).push(row);
  }
  for (const group of groups.values()) await upsertItems(group);
  return { answers: answers.size, solutions: positions.size };
}

function missingReport(exam, items) {
  const sections = Number(exam.grade) === 3
    ? ['common', ...ELECTIVES, ...LEGACY_TYPES]
    : ['common'];
  // 가형·나형 회차에는 공통 구간이 없다.
  const legacy = [...items.values()].some((row) => isLegacyType(row.section));
  const out = {};
  for (const section of sections) {
    const rows = [...items.values()].filter((row) => row.section === section);
    if (section !== 'common' && rows.length === 0) continue;
    if (section === 'common' && legacy && rows.length === 0) continue;
    const want = expectedNumbers(exam.grade, section);
    const crop = want.filter(
      (n) => !rows.some((r) => r.problem_number === n && Array.isArray(r.item_region_1k)),
    );
    const answer = want.filter(
      (n) => !rows.some((r) => r.problem_number === n && compact(r.answer_text)),
    );
    const solution = want.filter(
      (n) => !rows.some((r) => r.problem_number === n && r.solution_raw_page),
    );
    out[section] = { crop, answer, solution };
  }
  return out;
}

async function ensureSectionDocument(exam, section, sectionItems, papersById) {
  const withCrop = sectionItems.filter((row) => row.paper_id && row.raw_page);
  if (withCrop.length === 0) return null;
  const paper = papersById.get(withCrop[0].paper_id);
  if (!paper) return null;
  const pagesOfPaper = withCrop
    .filter((row) => row.paper_id === paper.id)
    .map((row) => row.raw_page);
  const mockScope = {
    exam_id: exam.id,
    section,
    paper_id: paper.id,
    raw_page_from: Math.min(...pagesOfPaper),
    raw_page_to: Math.max(...pagesOfPaper),
  };
  const title = mockExamTitle(exam);
  const sectionLabel = SECTION_LABELS[section];
  const mockDetail = {
    exam_id: exam.id,
    org: exam.org,
    grade: exam.grade,
    exam_year: exam.exam_year,
    school_year: exam.school_year,
    exam_month: exam.exam_month,
    section,
  };
  const now = new Date().toISOString();
  const docFields = {
    source_filename: `${title} · ${sectionLabel}`,
    source_storage_bucket: 'problem-documents',
    source_storage_path: '',
    source_pdf_storage_bucket: paper.storage_bucket,
    source_pdf_storage_path: paper.storage_path,
    source_pdf_filename: paper.file_name,
    source_pdf_sha256: paper.sha256 || '',
    source_pdf_size_bytes: Number(paper.size_bytes || 0),
    status: 'extract_queued',
    curriculum_code: exam.curriculum_code || 'rev_2015',
    source_type_code: 'mock_past',
    school_level: 'high',
    grade_key: `H${exam.grade}`,
    grade_label: `고${exam.grade}`,
    course_key: COURSE_KEYS[section] || '',
    course_label: sectionLabel,
    exam_year: exam.exam_year,
    semester_label: '',
    exam_term_label: '',
    school_name: '',
    publisher_name: '',
    material_name: title,
    classification_detail: { mock_exam: mockDetail },
    updated_at: now,
  };

  const { data: link } = await supa
    .from('mock_exam_sections')
    .select('pb_document_id')
    .eq('exam_id', exam.id)
    .eq('section', section)
    .maybeSingle();
  let documentId = compact(link?.pb_document_id);
  const meta = {
    source_classification: {
      private_material: false,
      school_past_exam: false,
      mock_past_exam: true,
      mock_exam: mockDetail,
    },
    extract_mode: 'mock_exam_pdf',
    mock_scope: mockScope,
  };
  if (documentId) {
    const { data: prev } = await supa
      .from('pb_documents')
      .select('meta')
      .eq('id', documentId)
      .maybeSingle();
    if (!prev) documentId = '';
    else {
      const { error } = await supa
        .from('pb_documents')
        .update({ ...docFields, meta: { ...(prev.meta || {}), ...meta } })
        .eq('id', documentId);
      if (error) throw new Error(`mock_pb_document_update_failed:${error.message}`);
    }
  }
  if (!documentId) {
    const { data, error } = await supa
      .from('pb_documents')
      .insert({
        academy_id: exam.academy_id,
        created_by: exam.created_by,
        source_sha256: '',
        source_size_bytes: 0,
        ...docFields,
        meta: { ...meta, created_at: now },
      })
      .select('id')
      .single();
    if (error) throw new Error(`mock_pb_document_insert_failed:${error.message}`);
    documentId = data.id;
  }
  const { data: job, error: jobErr } = await supa
    .from('pb_extract_jobs')
    .insert({
      academy_id: exam.academy_id,
      document_id: documentId,
      created_by: exam.created_by,
      status: 'queued',
      source_version: PB_SOURCE_VERSION,
      result_summary: { engine: 'vlm_pdf_only', mock_scope: mockScope },
    })
    .select('id')
    .single();
  if (jobErr) throw new Error(`mock_pb_job_insert_failed:${jobErr.message}`);
  const { error: linkErr } = await supa.from('mock_exam_sections').upsert(
    {
      exam_id: exam.id,
      section,
      academy_id: exam.academy_id,
      pb_document_id: documentId,
      extract_job_id: job.id,
    },
    { onConflict: 'exam_id,section' },
  );
  if (linkErr) throw new Error(`mock_section_link_failed:${linkErr.message}`);
  return { documentId, jobId: job.id };
}

// only: 뽑을 구간(Set). 주면 그 구간만 문제은행 추출을 걸고 다른 구간의 문항은 그대로 둔다.
async function stageProblemBank(exam, papers, { requeue, only = null }) {
  const items = await loadItems(exam.id);
  const papersById = new Map(papers.map((p) => [p.id, p]));
  const { data: links } = await supa
    .from('mock_exam_sections')
    .select('section, pb_document_id, extract_job_id')
    .eq('exam_id', exam.id);
  const linked = new Map((links || []).map((row) => [row.section, row]));
  const out = {};
  for (const section of SECTIONS) {
    const sectionItems = [...items.values()].filter((row) => row.section === section);
    if (sectionItems.length === 0) continue;
    const prev = linked.get(section);
    // 해설만 다시 읽을 때는 검수 중인 문제은행 문항을 다시 뽑지 않는다.
    const keep = only ? !only.has(section) : !requeue;
    if (keep && compact(prev?.pb_document_id)) {
      out[section] = { documentId: prev.pb_document_id, jobId: prev.extract_job_id };
      continue;
    }
    const created = await ensureSectionDocument(exam, section, sectionItems, papersById);
    if (created) out[section] = created;
  }
  return { items, sections: out };
}

export async function processExam(exam) {
  const { data: papers, error } = await supa
    .from('mock_exam_papers')
    .select('*')
    .eq('exam_id', exam.id);
  if (error) throw new Error(`mock_papers_fetch_failed:${error.message}`);
  const request = compact(exam.progress?.request) || 'all';
  // 'sections': 아직 뽑지 않은 구간만 뽑는다(검수 시작이 건다). 이미 뽑은 구간의 문항·정답·해설 위치는 그대로다.
  const only =
    request === 'sections'
      ? new Set((exam.progress?.sections || []).map(compact).filter((s) => SECTIONS.includes(s)))
      : null;
  if (only && only.size === 0) throw new Error('mock_sections_request_empty');
  exam.progress = {
    request,
    ...(only ? { sections: [...only] } : {}),
    started_at: new Date().toISOString(),
  };
  if (request === 'all' || request === 'crops' || only) {
    const cropCount = await stageCrops(exam, papers || [], { only });
    await setProgress(exam, 'crops', { crop_count: cropCount });
  }
  if (request === 'all' || request === 'solutions' || only) {
    const counts = await stageSolutions(exam, papers || [], {
      replaceVlm: request === 'solutions',
      only,
    });
    await setProgress(exam, 'solutions', { answer_count: counts.answers, solution_count: counts.solutions });
  }
  const { items, sections } = await stageProblemBank(exam, papers || [], {
    requeue: request === 'all' || request === 'crops' || request === 'problem_bank',
    only,
  });
  let presetSync = { synced: 0 };
  try {
    presetSync = await syncMockExamPresetsForExam(supa, exam.id);
  } catch (err) {
    log('preset_sync_skip', { examId: exam.id, message: compact(err?.message || err) });
  }
  exam.progress = {
    ...exam.progress,
    missing: missingReport(exam, items),
    sections,
    presets_synced: presetSync.synced,
    finished_at: new Date().toISOString(),
  };
  await updateExam(exam.id, {
    status: 'review',
    stage: 'extracting',
    progress: exam.progress,
    last_error: '',
    title: mockExamTitle(exam),
  });
  return exam.progress;
}

async function claimNext() {
  const { data, error } = await supa
    .from('mock_exams')
    .select('*')
    .eq('status', 'queued')
    .order('updated_at', { ascending: true })
    .limit(1);
  if (error) throw new Error(`mock_queue_fetch_failed:${error.message}`);
  const row = (data || [])[0];
  if (!row) return null;
  const { data: locked, error: lockErr } = await supa
    .from('mock_exams')
    .update({ status: 'running', stage: 'starting', locked_at: new Date().toISOString(), last_error: '' })
    .eq('id', row.id)
    .eq('status', 'queued')
    .select('*')
    .maybeSingle();
  if (lockErr) throw new Error(`mock_lock_failed:${lockErr.message}`);
  return locked || null;
}

async function reclaimStale() {
  const cutoff = new Date(Date.now() - STALE_MS).toISOString();
  const { data } = await supa
    .from('mock_exams')
    .update({ status: 'failed', last_error: 'worker_stale' })
    .eq('status', 'running')
    .lt('locked_at', cutoff)
    .select('id');
  for (const row of data || []) log('reclaimed_stale', { examId: row.id });
}

async function tick() {
  const exam = await claimNext();
  if (!exam) return false;
  log('start', { examId: exam.id, title: mockExamTitle(exam) });
  try {
    const progress = await processExam(exam);
    log('done', { examId: exam.id, missing: progress.missing });
  } catch (err) {
    const message = compact(err?.message || err).slice(0, 1000);
    log('fail', { examId: exam.id, message });
    await supa
      .from('mock_exams')
      .update({ status: 'failed', last_error: message })
      .eq('id', exam.id);
  }
  return true;
}

async function main() {
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    throw new Error('SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY missing');
  }
  supa = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  log('boot', { model: MODEL, dpi: RENDER_DPI, concurrency: PAGE_CONCURRENCY });
  await reclaimStale().catch(() => {});
  let lastReclaim = Date.now();
  let lastSync = 0;
  let syncing = false;
  const maybeSyncFolder = () => {
    if (PROCESS_ONCE || SYNC_MS === 0 || syncing || Date.now() - lastSync < SYNC_MS) return;
    syncing = true;
    lastSync = Date.now();
    syncMockExamFolder(supa)
      .then((summary) => {
        if (summary.pending > 0) log('folder_sync', summary);
      })
      .catch((err) => log('folder_sync_error', { message: compact(err?.message || err) }))
      .finally(() => {
        syncing = false;
      });
  };
  while (true) {
    let worked = false;
    try {
      maybeSyncFolder();
      if (Date.now() - lastReclaim > STALE_MS / 2) {
        await reclaimStale().catch(() => {});
        lastReclaim = Date.now();
      }
      worked = await tick();
    } catch (err) {
      log('tick_error', { message: compact(err?.message || err) });
    }
    if (PROCESS_ONCE) break;
    if (!worked) await new Promise((resolve) => setTimeout(resolve, INTERVAL_MS));
  }
}

const isDirectRun =
  (typeof process.argv[1] === 'string' &&
    process.argv[1].length > 0 &&
    import.meta.url === pathToFileURL(process.argv[1]).href) ||
  (typeof process.env.pm_exec_path === 'string' &&
    process.env.pm_exec_path.length > 0 &&
    import.meta.url === pathToFileURL(process.env.pm_exec_path).href);

if (isDirectRun) {
  main().catch((err) => {
    console.error('[mock-exam-worker] fatal', compact(err?.message || err));
    process.exit(1);
  });
}
