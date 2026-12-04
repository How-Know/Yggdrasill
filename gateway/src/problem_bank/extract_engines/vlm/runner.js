// VLM(PDF) 추출 엔진의 런타임 진입점.
//
// 운영 워커(problem_bank_extract_worker.js) 의 processOneJob 이 "문서에 PDF 가 붙어
// 있는 경우" 호출한다. 이 모듈은 다음 책임만 진다:
//
//   1. Supabase Storage 에서 PDF 버퍼 다운로드
//   2. Gemini(VLM) 호출 → JSON 파싱
//   3. 결과 questions[] 를 "기존 HWPX 파이프라인이 기대하는 buildQuestionWritePayload
//      호환 shape" 으로 변환 (stem 포맷·객관식/주관식 구분·allow_* 플래그 포함)
//
// DB write, 잡 상태 전이, figure-job 큐잉 같은 후처리는 호출 측(processOneJob) 이
// 이미 가진 공통 코드로 처리하도록 맡긴다. 즉 이 runner 는 "파서 교체 판" 역할만 함.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFile as execFileCb } from 'node:child_process';
import { promisify } from 'node:util';
import { PDFDocument } from 'pdf-lib';
import { createHash, randomUUID } from 'node:crypto';
import sharp from 'sharp';
import { callGeminiWithPdf } from './client.js';
import { normalizeVlmQuestion, buildRowUpdate } from './writeback.js';
import {
  DEFAULT_TEXT_EM_1K,
  buildPdfFigureLayout,
  calibrateTextEm1k,
  detectFigurePosition,
} from './figure_geometry.js';
import { normalizeProblemNumberKey } from '../../../textbook/problem_number_key.js';
import {
  keepQuestionsWithNumberKeys,
  narrowCropIndexToNumbers,
  problemNumberKeySet,
  textbookOnlyNumbersFromJob,
} from '../../textbook_only_numbers.js';
import { readExamLayout } from '../../school_exam/layout.js';
import { unlockPdfBuffer } from '../../pdf_unlock.js';

const execFileAsync = promisify(execFileCb);

function compact(v) {
  return String(v || '').trim();
}

const TEXTBOOK_ANSWER_IMAGE_BUCKET = 'textbook-answer-images';
const PDF_FIGURE_BUCKET = 'problem-previews';
const SOURCE_PDF_CACHE_DIR = path.join(os.tmpdir(), 'yggdrasill-vlm-pdf-cache');
const SOURCE_PDF_CACHE_MAX_AGE_MS = 7 * 24 * 60 * 60 * 1000;
const sourcePdfDownloadsInFlight = new Map();
let sourcePdfCachePrunePromise = null;
const ANSWER_IMAGE_MARKER_RE = /(?:\[\s*image\s*\]|\(\s*image\s*\)|\[그림\]|\[\[PB_ANSWER_FIG_[^\]]+\]\])/i;
const TEXTBOOK_VLM_CHUNK_MAX_PAGES = Math.max(
  1,
  Number.parseInt(process.env.PB_TEXTBOOK_VLM_CHUNK_PAGES || '2', 10) || 2,
);

function parsePositiveInt(v) {
  const n = Number.parseInt(String(v ?? '').trim(), 10);
  return Number.isFinite(n) && n > 0 ? n : null;
}

// 답지·해설 매칭과 **같은** 규칙을 쓴다. 예전에는 여기만 정수 파싱이라
// "개념확인8"·"예제1" 이 NaN 으로 떨어져 기대 목록이 비었고, 개념+유형의
// 개념확인(A)·쓱쓱(E) 런이 vlm_textbook_crop_scope_empty 로 죽었다.
// "1-1"(따름 문제)이 "1" 로 뭉개져 대표 문항에 덮이는 문제도 같은 원인이다.
function problemNumberKey(v) {
  return normalizeProblemNumberKey(v);
}

function stableShortHash(value) {
  return createHash('sha1').update(String(value || '')).digest('hex').slice(0, 12);
}

async function pruneSourcePdfCache() {
  const cutoff = Date.now() - SOURCE_PDF_CACHE_MAX_AGE_MS;
  await fs.promises.mkdir(SOURCE_PDF_CACHE_DIR, { recursive: true });
  const entries = await fs.promises.readdir(SOURCE_PDF_CACHE_DIR, {
    withFileTypes: true,
  });
  await Promise.all(
    entries
      .filter((entry) => entry.isFile() && entry.name.endsWith('.pdf'))
      .map(async (entry) => {
        const filePath = path.join(SOURCE_PDF_CACHE_DIR, entry.name);
        try {
          const stat = await fs.promises.stat(filePath);
          if (stat.mtimeMs < cutoff) await fs.promises.unlink(filePath);
        } catch (_) {
          // 다른 실행이 교체/삭제한 캐시는 무시한다.
        }
      }),
  );
}

async function downloadSourcePdf({ supa, bucket, objectPath, sha256, sizeBytes, log }) {
  const normalizedHash = compact(sha256).toLowerCase();
  const expectedSize = Number(sizeBytes) > 0 ? Number(sizeBytes) : null;
  // 해시 없는 구데이터는 같은 경로의 파일 교체를 감지할 수 없으므로 캐시하지 않는다.
  if (!/^[a-f0-9]{64}$/.test(normalizedHash)) {
    const { data, error } = await supa.storage.from(bucket).download(objectPath);
    if (error || !data) {
      throw new Error(`vlm_pdf_download_failed:${error?.message || 'no_data'}`);
    }
    return Buffer.from(await data.arrayBuffer());
  }

  await fs.promises.mkdir(SOURCE_PDF_CACHE_DIR, { recursive: true });
  sourcePdfCachePrunePromise ??= pruneSourcePdfCache().catch(() => {});
  await sourcePdfCachePrunePromise;

  const cachePath = path.join(SOURCE_PDF_CACHE_DIR, `${normalizedHash}.pdf`);
  try {
    const stat = await fs.promises.stat(cachePath);
    if (stat.size > 0 && (expectedSize == null || stat.size === expectedSize)) {
      log?.('pdf_cache_hit', { bucket, object_path: objectPath, size_bytes: stat.size });
      return fs.promises.readFile(cachePath);
    }
  } catch (_) {
    // 캐시 미존재.
  }

  let pending = sourcePdfDownloadsInFlight.get(normalizedHash);
  if (!pending) {
    pending = (async () => {
      const { data, error } = await supa.storage.from(bucket).download(objectPath);
      if (error || !data) {
        throw new Error(`vlm_pdf_download_failed:${error?.message || 'no_data'}`);
      }
      const buffer = Buffer.from(await data.arrayBuffer());
      if (expectedSize != null && buffer.length !== expectedSize) {
        throw new Error(`vlm_pdf_size_mismatch:${buffer.length}/${expectedSize}`);
      }
      const partialPath = `${cachePath}.${randomUUID()}.part`;
      await fs.promises.writeFile(partialPath, buffer);
      await fs.promises.rename(partialPath, cachePath);
      log?.('pdf_cache_store', {
        bucket,
        object_path: objectPath,
        size_bytes: buffer.length,
      });
      return buffer;
    })();
    sourcePdfDownloadsInFlight.set(normalizedHash, pending);
  }
  try {
    return await pending;
  } finally {
    sourcePdfDownloadsInFlight.delete(normalizedHash);
  }
}

function parseBbox1k(raw) {
  const source = Array.isArray(raw)
    ? raw
    : Array.isArray(raw?.bbox_1k)
      ? raw.bbox_1k
      : Array.isArray(raw?.bbox)
        ? raw.bbox
        : Array.isArray(raw?.region_1k)
          ? raw.region_1k
          : null;
  if (!source || source.length !== 4) return null;
  const values = source.map((v) => Number(v));
  if (values.some((v) => !Number.isFinite(v))) return null;
  const [y1, x1, y2, x2] = values.map((v) => Math.max(0, Math.min(1000, Math.round(v))));
  if (y2 <= y1 || x2 <= x1) return null;
  if ((y2 - y1) < 8 || (x2 - x1) < 8) return null;
  return [y1, x1, y2, x2];
}

function safeObjectPathPart(value, fallback = 'item') {
  const safe = String(value || '')
    .trim()
    .replace(/[^A-Za-z0-9_.-]+/g, '_')
    .replace(/^_+|_+$/g, '');
  return safe || fallback;
}

function countPlainFigureMarkers(value) {
  return (String(value || '').match(/\[(?:그림|도형)\]/g) || []).length;
}

function isImageChoiceVlmQuestion(vlmQ) {
  const choices = Array.isArray(vlmQ?.choices) ? vlmQ.choices : [];
  if (choices.length !== 5) return false;
  const markerChoices = choices.filter((choice) =>
    /^\s*\[(?:그림|도형)\]\s*$/.test(String(choice?.text || '')),
  );
  return markerChoices.length === 5;
}

async function renderPdfPageToPng(pdfBuffer, pageNumber, { dpi = 360 } = {}) {
  const page = Number.parseInt(String(pageNumber ?? ''), 10);
  if (!Number.isFinite(page) || page <= 0) return null;
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pb-pdf-figure-'));
  const pdfPath = path.join(dir, 'source.pdf');
  const outBase = path.join(dir, 'page');
  try {
    fs.writeFileSync(pdfPath, pdfBuffer);
    await execFileAsync(
      'pdftoppm',
      ['-png', '-f', String(page), '-l', String(page), '-singlefile', '-r', String(dpi), pdfPath, outBase],
      { timeout: 60_000, cwd: dir, windowsHide: true },
    );
    const pngPath = `${outBase}.png`;
    if (!fs.existsSync(pngPath)) return null;
    return fs.readFileSync(pngPath);
  } finally {
    try {
      fs.rmSync(dir, { recursive: true, force: true });
    } catch (_) {}
  }
}

async function cropPdfFigureFromPagePng(pagePng, bbox1k, {
  imageChoiceFigure = false,
} = {}) {
  if (!Buffer.isBuffer(pagePng) || pagePng.length === 0 || !bbox1k) return null;
  const meta = await sharp(pagePng).metadata();
  const width = Number(meta.width || 0);
  const height = Number(meta.height || 0);
  if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
    return null;
  }
  const [y1, x1, y2, x2] = bbox1k;
  // VLM bbox already includes the detected figure; keep only a small guard band
  // so adjacent problem text is not pulled into the initial crop.
  //
  // Image-choice crops need asymmetric handling:
  // - the left side sits next to ①~⑤ labels, so expanding left can pull in a clipped
  //   circled number;
  // - the right/top/bottom sides often contain the actual drawing contour, so a small
  //   outward guard prevents shaving the figure itself.
  const minSide = Math.min(width, height);
  const pad = Math.max(4, Math.round(minSide * 0.006));
  const leftPad = imageChoiceFigure ? 0 : pad;
  const topPad = imageChoiceFigure ? Math.max(8, Math.round(minSide * 0.01)) : pad;
  const rightPad = imageChoiceFigure ? Math.max(12, Math.round(minSide * 0.018)) : pad;
  const bottomPad = imageChoiceFigure ? Math.max(8, Math.round(minSide * 0.01)) : pad;
  const left = Math.max(0, Math.floor((x1 / 1000) * width) - leftPad);
  const top = Math.max(0, Math.floor((y1 / 1000) * height) - topPad);
  const right = Math.min(width, Math.ceil((x2 / 1000) * width) + rightPad);
  const bottom = Math.min(height, Math.ceil((y2 / 1000) * height) + bottomPad);
  const cropWidth = Math.max(1, right - left);
  const cropHeight = Math.max(1, bottom - top);
  if (cropWidth < 16 || cropHeight < 16) return null;
  const bytes = await sharp(pagePng)
    .extract({ left, top, width: cropWidth, height: cropHeight })
    .png({ compressionLevel: 9, adaptiveFiltering: true })
    .toBuffer();
  const croppedMeta = await sharp(bytes).metadata();
  return {
    bytes,
    width: Number(croppedMeta.width || cropWidth),
    height: Number(croppedMeta.height || cropHeight),
    cropRectPx: { left, top, width: cropWidth, height: cropHeight },
  };
}

function textbookSubKey(textbookScope) {
  return compact(textbookScope?.sub_key || textbookScope?.subKey).toUpperCase();
}

function normalizedTextbookSubIndex(textbookScope) {
  const parsed = Number.parseInt(
    String(textbookScope?.sub_index ?? textbookScope?.subIndex ?? ''),
    10,
  );
  return Number.isFinite(parsed) && parsed >= 0 ? parsed : null;
}

// 추출 런은 본질적으로 "페이지 범위" 작업이다. 기대 문항 목록을 sub_index 로만
// 좁히면, 개념원리처럼 한 중단원 안에서 소단원마다 같은 카테고리(확인 체크 등)가
// 반복되는 교재에서 범위 밖 crop 까지 기대 목록에 섞여 들어온다. 그러면 잘라낸
// PDF 에 없는 번호가 계속 미스로 남아 부분 추출인지 실패인지 구분되지 않는다.
function applyTextbookCropScope(cropQuery, textbookScope, subIndex) {
  const from = parsePositiveInt(textbookScope?.raw_page_from);
  const to = parsePositiveInt(textbookScope?.raw_page_to);
  if (from && to && to >= from) {
    return cropQuery.gte('raw_page', from).lte('raw_page', to);
  }
  if (subIndex !== null) return cropQuery.eq('sub_index', subIndex);
  return cropQuery;
}

function stripStructuralPreviewMarkers(lines) {
  return lines.filter((line) => {
    const s = compact(line);
    if (!s) return false;
    return !/^\[(?:문단|박스시작|박스끝)\]$/.test(s);
  });
}

function splitRepeatedIndependentCommonStem(stem) {
  const rawLines = String(stem || '').split(/\r?\n/);
  const lines = stripStructuralPreviewMarkers(rawLines);
  if (lines.length < 2) return null;
  const first = compact(lines[0]);
  if (!first) return null;
  const commonPromptVerbs =
    '(?:나타내|구하|답하|쓰|써넣|채우|계산하|완성하|고르|찾|선택하|서술하|풀|풀이|이항하|비교하|판별하|판단하|말하|그리|그려|표시하|작도하|분류하|연결하|고치|바꾸)(?:시오|여라|어라|아라|으시오|라|자)';
  const trailingCondition = '(?:\\.?\\s*\\([^)]*\\))?\\.?$';
  const looksLikeCommonPrompt =
    new RegExp(`(?:다음|아래|보기|그림).*${commonPromptVerbs}${trailingCondition}`).test(first) ||
    new RegExp(`(?:거듭제곱|제곱근|인수분해|소인수분해|식|값|도형|교점|교선|각|선분|직선|반직선).*${commonPromptVerbs}${trailingCondition}`).test(first);
  if (!looksLikeCommonPrompt) return null;
  const restLines = lines.slice(1);
  while (restLines.length > 0 && /^\[(?:문단|박스시작|박스끝)\]$/.test(compact(restLines[0]))) {
    restLines.shift();
  }
  let commonStemOut = first;
  if (
    /(?:오른쪽|왼쪽|다음|아래)?\s*그림/.test(first) &&
    restLines.length >= 2 &&
    compact(restLines[0]) === '[그림]'
  ) {
    const afterFig = restLines.slice(1);
    while (afterFig.length > 0 && /^\[(?:문단|박스시작|박스끝)\]$/.test(compact(afterFig[0]))) {
      afterFig.shift();
    }
    if (afterFig.join('\n').trim()) {
      commonStemOut = `${first}\n[그림]`;
      restLines.splice(0, restLines.length, ...afterFig);
    }
  }
  const rest = restLines.join('\n').trim();
  if (!rest) return null;
  return { commonStem: commonStemOut, itemStem: rest };
}

function independentCommonStemCompareKey(commonStem) {
  return compact(commonStem)
    .replace(/\[\s*(?:문단|그림)\s*\]/g, ' ')
    .replace(/\[+\s*공백\s*:\s*\d+\s*\]+/g, '[공백]')
    .replace(/\s+/g, ' ')
    .trim();
}

function contentLinesWithoutStructuralMarkers(value) {
  return String(value || '')
    .split(/\r?\n/)
    .map((line) => compact(line))
    .filter((line) => line && !/^\[(?:문단|박스시작|박스끝)\]$/.test(line));
}

function trimTrailingStructuralMarkers(value) {
  const lines = String(value || '')
    .split(/\r?\n/)
    .map((line) => compact(line))
    .filter(Boolean);
  while (lines.length > 0 && /^\[(?:문단|박스시작|박스끝)\]$/.test(lines[lines.length - 1])) {
    lines.pop();
  }
  return lines.join('\n').trim();
}

function stripItemStemFromIndependentCommonStem(commonStem, itemStem) {
  const common = compact(commonStem);
  if (!common) return '';
  const itemLines = contentLinesWithoutStructuralMarkers(itemStem);
  if (itemLines.length === 0) return trimTrailingStructuralMarkers(common);
  const itemText = itemLines.join('\n').trim();
  const commonLines = contentLinesWithoutStructuralMarkers(common);
  const commonText = commonLines.join('\n').trim();
  if (!itemText) return trimTrailingStructuralMarkers(common);
  if (commonText === itemText) {
    const split = splitRepeatedIndependentCommonStem(common);
    return split ? trimTrailingStructuralMarkers(split.commonStem) : '';
  }
  if (!commonText.endsWith(itemText)) {
    return trimTrailingStructuralMarkers(common);
  }
  const prefix = commonText.slice(0, commonText.length - itemText.length).trim();
  return trimTrailingStructuralMarkers(prefix);
}

function normalizeSetHeaderRange(crop) {
  const headerNumber = compact(crop?.problem_number);
  let from = Number.parseInt(String(crop?.set_from ?? ''), 10);
  let to = Number.parseInt(String(crop?.set_to ?? ''), 10);
  if (!Number.isFinite(from) || !Number.isFinite(to)) {
    const match = headerNumber.match(/(\d+)\s*[~\-\u2013\u2014\u301c]\s*(\d+)/);
    if (match) {
      from = Number.parseInt(match[1], 10);
      to = Number.parseInt(match[2], 10);
    }
  }
  if (!Number.isFinite(from) || !Number.isFinite(to) || from <= 0 || to < from) {
    return null;
  }
  return {
    from,
    to,
    headerNumber,
    rawPage: Number.isFinite(Number(crop?.raw_page)) ? Number(crop.raw_page) : null,
    displayPage: Number.isFinite(Number(crop?.display_page)) ? Number(crop.display_page) : null,
  };
}

function emptyTextbookCropIndex() {
  return { byNumber: new Map(), setHeaderRanges: [] };
}

function normalizeIndependentSetPayloadQuestions(
  payloadQuestions,
  textbookScope,
  setHeaderRanges = [],
) {
  const rows = Array.isArray(payloadQuestions) ? payloadQuestions : [];
  const series = compact(textbookScope?.series).toLowerCase();
  if (series === 'gaeyu' || series === 'gaeyu_high') {
    const scopeKey = [
      textbookScope?.book_id || textbookScope?.bookId || '',
      textbookScope?.grade_label || textbookScope?.gradeLabel || '',
      textbookScope?.big_order ?? textbookScope?.bigOrder ?? '',
      textbookScope?.mid_order ?? textbookScope?.midOrder ?? '',
      textbookScope?.sub_key || textbookScope?.subKey || '',
      textbookScope?.sub_index ?? textbookScope?.subIndex ?? '',
    ].join(':');
    for (const row of rows) {
      const subs = Array.isArray(row?.sub_questions) ? row.sub_questions : [];
      if (row?.is_set_question !== true && subs.length < 2) continue;
      const prevMeta = row.meta && typeof row.meta === 'object' ? row.meta : {};
      const prevSet =
        prevMeta.set_model && typeof prevMeta.set_model === 'object'
          ? prevMeta.set_model
          : {};
      row.is_set_question = true;
      row.set_type = 'dependent_set';
      row.meta = {
        ...prevMeta,
        is_set_question: true,
        set_model: {
          ...prevSet,
          version: 1,
          set_type: 'dependent_set',
          set_key:
            compact(prevSet.set_key || prevSet.setKey) ||
            `gaeyu:${stableShortHash(`${scopeKey}:${row.question_number || ''}`)}`,
          item_label: String(row.question_number || '').trim(),
          delivery_policy: 'bundled_dependent_subquestions',
          source: 'gaeyu_parent_with_subquestions',
        },
      };
    }
    return rows;
  }
  const isBasicDrill = textbookSubKey(textbookScope) === 'A';
  if (rows.length < 1) return rows;

  // 공통발문 반복 감지는 A단계 전용 휴리스틱이다. 반면 교재 크롭에서 명시적으로
  // 검출된 범위 헤더(예: 0120~0121)는 단계와 무관한 구조 정보이므로 B/C에서도
  // 아래 범위 보정을 반드시 거쳐야 한다.
  if (isBasicDrill) {
    const candidates = rows.map((row) => {
      const split = splitRepeatedIndependentCommonStem(row?.stem);
      return { row, split };
    });

    let i = 0;
    while (i < candidates.length) {
      const split = candidates[i].split;
      if (!split) {
        i += 1;
        continue;
      }
      let j = i + 1;
      while (
        j < candidates.length &&
        candidates[j].split &&
        independentCommonStemCompareKey(candidates[j].split.commonStem) ===
          independentCommonStemCompareKey(split.commonStem)
      ) {
        j += 1;
      }
      const groupSize = j - i;
      if (groupSize >= 2) {
        const scopeKey = [
          textbookScope?.book_id || textbookScope?.bookId || '',
          textbookScope?.grade_label || textbookScope?.gradeLabel || '',
          textbookScope?.big_order ?? textbookScope?.bigOrder ?? '',
          textbookScope?.mid_order ?? textbookScope?.midOrder ?? '',
          textbookScope?.sub_key || textbookScope?.subKey || '',
        ].join(':');
        const setKey = `independent:${stableShortHash(`${scopeKey}:${independentCommonStemCompareKey(split.commonStem)}:${i}`)}`;
        let groupCommonStem = split.commonStem;
        for (let k = i; k < j; k += 1) {
          const candidateCommon = candidates[k]?.split?.commonStem || '';
          if (/\[그림\]/.test(candidateCommon) && !/\[그림\]/.test(groupCommonStem)) {
            groupCommonStem = candidateCommon;
            break;
          }
        }
        for (let k = i; k < j; k += 1) {
          const { row, split: oneSplit } = candidates[k];
          const prevMeta = row.meta && typeof row.meta === 'object' ? row.meta : {};
          row.stem = oneSplit.itemStem;
          row.meta = {
            ...prevMeta,
            is_set_question: true,
            set_model: {
              ...(prevMeta.set_model && typeof prevMeta.set_model === 'object'
                ? prevMeta.set_model
                : {}),
              version: 1,
              set_type: 'independent_set',
              set_key: setKey,
              common_stem: groupCommonStem,
              item_label: String(row.question_number || '').trim(),
              item_order: k - i + 1,
              delivery_policy: 'independent_items_with_common_stem',
            },
          };
        }
      }
      i = j;
    }
  }

  const rangeByQuestionKey = new Map();
  const scopeKey = [
    textbookScope?.book_id || textbookScope?.bookId || '',
    textbookScope?.grade_label || textbookScope?.gradeLabel || '',
    textbookScope?.big_order ?? textbookScope?.bigOrder ?? '',
    textbookScope?.mid_order ?? textbookScope?.midOrder ?? '',
    textbookScope?.sub_key || textbookScope?.subKey || '',
  ].join(':');
  for (const range of Array.isArray(setHeaderRanges) ? setHeaderRanges : []) {
    const from = Number(range?.from);
    const to = Number(range?.to);
    if (!Number.isFinite(from) || !Number.isFinite(to) || to < from) continue;
    const rangeKey = compact(range?.headerNumber) || `${from}-${to}`;
    // 모의고사는 교재 범위가 없어 scopeKey 가 비므로 회차·구간(setScope)을 넣는다. 안 넣으면 모든 회차의 같은 번호 묶음이 한 키가 된다.
    const setScope = compact(range?.setScope);
    const setKey = `textbook:${stableShortHash(`${setScope ? `${setScope}:` : ''}${scopeKey}:${rangeKey}:${from}:${to}`)}`;
    for (let n = from; n <= to; n += 1) {
      rangeByQuestionKey.set(String(n), { ...range, setKey, itemOrder: n - from + 1 });
    }
  }

  if (rangeByQuestionKey.size > 0) {
    const commonBySetKey = new Map();
    const commonByHeaderSetKey = new Map();
    const renderModeByHeaderSetKey = new Map();
    for (const row of rows) {
      const setModel = row?.meta?.set_model && typeof row.meta.set_model === 'object'
        ? row.meta.set_model
        : {};
      const setKey = compact(setModel.set_key || setModel.setKey);
      const common = stripItemStemFromIndependentCommonStem(
        setModel.common_stem || setModel.commonStem,
        row?.stem,
      );
      if (setKey && common && !commonBySetKey.has(setKey)) {
        commonBySetKey.set(setKey, common);
      }
      const range = rangeByQuestionKey.get(problemNumberKey(row?.question_number));
      if (range) {
        let candidateCommon = common;
        if (!candidateCommon) {
          const splitFromStem = splitRepeatedIndependentCommonStem(row?.stem);
          if (splitFromStem) {
            candidateCommon = splitFromStem.commonStem;
            row.stem = splitFromStem.itemStem;
          }
        }
        if (candidateCommon && !commonByHeaderSetKey.has(range.setKey)) {
          commonByHeaderSetKey.set(range.setKey, candidateCommon);
        }
      }
      const renderMode = compact(row?.meta?.set_render_mode).toLowerCase();
      if (
        range &&
        (renderMode === 'split' || renderMode === 'join' || renderMode === 'auto') &&
        !renderModeByHeaderSetKey.has(range.setKey)
      ) {
        renderModeByHeaderSetKey.set(range.setKey, renderMode);
      }
    }
    for (const row of rows) {
      const qKey = problemNumberKey(row?.question_number);
      const range = rangeByQuestionKey.get(qKey);
      if (!range) continue;
      const prevMeta = row.meta && typeof row.meta === 'object' ? row.meta : {};
      const prevSet = prevMeta.set_model && typeof prevMeta.set_model === 'object'
        ? prevMeta.set_model
        : {};
      const ownCommonStem = stripItemStemFromIndependentCommonStem(
        prevSet.common_stem || prevSet.commonStem,
        row?.stem,
      );
      const sharedCommon = commonBySetKey.get(range.setKey) || commonByHeaderSetKey.get(range.setKey) || '';
      const commonStem =
        (/\[그림\]/.test(sharedCommon) && !/\[그림\]/.test(ownCommonStem || '')
          ? sharedCommon
          : ownCommonStem)
        || sharedCommon
        || '';
      if (commonStem && typeof row?.stem === 'string') {
        const splitFromItem = splitRepeatedIndependentCommonStem(row.stem);
        if (
          splitFromItem &&
          independentCommonStemCompareKey(splitFromItem.commonStem) ===
            independentCommonStemCompareKey(commonStem)
        ) {
          row.stem = splitFromItem.itemStem;
        }
      }
      const nextFlags = Array.from(new Set([
        ...(Array.isArray(row.flags) ? row.flags : []),
        ...(!commonStem ? ['independent_set_common_stem_missing'] : []),
      ]));
      const sharedRenderMode = renderModeByHeaderSetKey.get(range.setKey) || '';
      row.flags = nextFlags;
      row.meta = {
        ...prevMeta,
        ...(sharedRenderMode ? { set_render_mode: sharedRenderMode } : {}),
        is_set_question: true,
        set_model: {
          ...prevSet,
          version: 1,
          set_type: 'independent_set',
          set_key: range.setKey,
          ...(commonStem ? { common_stem: commonStem } : {}),
          item_label: String(row.question_number || '').trim(),
          item_order: range.itemOrder,
          delivery_policy: 'independent_items_with_common_stem',
          source: 'textbook_problem_crops.set_header',
          header_number: range.headerNumber || `${range.from}-${range.to}`,
          range_from: range.from,
          range_to: range.to,
        },
      };
    }
  }
  propagateIndependentSetSharedFigures(rows);
  return rows;
}

function propagateIndependentSetSharedFigures(rows) {
  const bySetKey = new Map();
  for (const row of Array.isArray(rows) ? rows : []) {
    const setModel = row?.meta?.set_model && typeof row.meta.set_model === 'object'
      ? row.meta.set_model
      : null;
    if (!setModel || compact(setModel.set_type) !== 'independent_set') continue;
    const setKey = compact(setModel.set_key || setModel.setKey);
    if (!setKey) continue;
    const list = bySetKey.get(setKey) || [];
    list.push(row);
    bySetKey.set(setKey, list);
  }
  for (const members of bySetKey.values()) {
    if (members.length < 2) continue;
    const commonCandidate = members
      .map((m) => String(m?.meta?.set_model?.common_stem || '').trim())
      .find((c) => /\[그림\]/.test(c))
      || members
        .map((m) => String(m?.meta?.set_model?.common_stem || '').trim())
        .find(Boolean)
      || '';
    if (!commonCandidate) continue;
    // 문항마다 자기 [그림] 자리가 있으면 문항별 그림 세트다("그림에서 l∥m일 때 ∠x를 구하여라" 형).
    // 그림 검출이 첫 문항만 잡았더라도 그 그림을 공통 그림으로 삼으면 형제 문항에 남의 그림이 붙는다.
    const membersWithStemFigure = members.filter((m) => /\[그림\]/.test(String(m?.stem || '')));
    if (membersWithStemFigure.length >= 2) {
      for (const member of members) {
        const prevSet = member?.meta?.set_model;
        if (!prevSet || typeof prevSet !== 'object') continue;
        const cleaned = String(prevSet.common_stem || '')
          .replace(/\s*\[그림\]\s*/g, '\n')
          .replace(/\n{2,}/g, '\n')
          .trim();
        member.meta.set_model = {
          ...prevSet,
          common_stem: cleaned,
          common_figure_assets: [],
          common_figure_layout: null,
        };
      }
      continue;
    }
    const membersWithAssets = members.filter(
      (m) => Array.isArray(m?.meta?.figure_assets) && m.meta.figure_assets.length > 0,
    );
    const commonMentionsFigure = /(?:그림|\[그림\])/.test(commonCandidate);
    const isSharedFigureSet =
      /\[그림\]/.test(commonCandidate) ||
      (commonMentionsFigure &&
        membersWithAssets.length === 1 &&
        compact(membersWithAssets[0]?.stem) !== '[그림]');
    if (!isSharedFigureSet || membersWithAssets.length === 0) continue;
    const donor = membersWithAssets[0];
    const sharedAssets = donor.meta.figure_assets;
    const sharedLayout =
      donor?.meta?.figure_layout && typeof donor.meta.figure_layout === 'object'
        ? donor.meta.figure_layout
        : buildPdfFigureLayout(sharedAssets);
    const sharedCommonStem = /\[그림\]/.test(commonCandidate)
      ? commonCandidate
      : `${commonCandidate}\n[그림]`;
    for (const member of members) {
      const prevMeta = member.meta && typeof member.meta === 'object' ? member.meta : {};
      const prevSet = prevMeta.set_model && typeof prevMeta.set_model === 'object'
        ? prevMeta.set_model
        : {};
      if (typeof member.stem === 'string') {
        const strippedLeadingFig = member.stem
          .replace(/^(?:\s*\[(?:문단|그림)\]\s*\r?\n)+/, '')
          .trim();
        if (strippedLeadingFig) {
          member.stem = strippedLeadingFig;
        }
      }
      const hasOwnAssets =
        Array.isArray(prevMeta.figure_assets) && prevMeta.figure_assets.length > 0;
      member.meta = {
        ...prevMeta,
        ...(!hasOwnAssets
          ? {
              figure_assets: sharedAssets,
              figure_layout: sharedLayout,
            }
          : {}),
        set_model: {
          ...prevSet,
          common_stem: sharedCommonStem,
          common_figure_assets: sharedAssets,
          common_figure_layout: sharedLayout,
        },
      };
    }
  }
}

function expectedQuestionKeys(numbers) {
  return (Array.isArray(numbers) ? numbers : [])
    .map((number) => problemNumberKey(number))
    .filter(Boolean);
}

function missingExpectedQuestionNumbers(questions, expectedNumbers) {
  const expected = expectedQuestionKeys(expectedNumbers);
  if (expected.length === 0) return [];
  const found = new Set(
    (Array.isArray(questions) ? questions : [])
      .map((question) => problemNumberKey(question?.question_number))
      .filter(Boolean),
  );
  return expected.filter((key) => !found.has(key));
}

function selectExpectedQuestions(questions, expectedNumbers) {
  const rows = Array.isArray(questions) ? questions : [];
  const expected = Array.isArray(expectedNumbers)
    ? expectedNumbers.map((number) => compact(number)).filter(Boolean)
    : [];
  if (expected.length === 0) return rows;

  const byNumber = new Map();
  for (const question of rows) {
    const key = problemNumberKey(question?.question_number);
    if (!key || byNumber.has(key)) continue;
    byNumber.set(key, question);
  }
  return expected
    .map((number) => {
      const question = byNumber.get(problemNumberKey(number));
      if (!question) return null;
      return {
        ...(question || {}),
        question_number: number,
      };
    })
    .filter(Boolean);
}

function foundQuestionNumbers(questions) {
  return (Array.isArray(questions) ? questions : [])
    .map((question) => compact(question?.question_number))
    .filter(Boolean);
}

// 개념+유형의 개념확인은 지면에 번호가 없다. 기대 번호는 충돌 방지를 위해
// "개념확인89"처럼 본문 페이지를 붙이지만, 모델이 보이는 배지 그대로
// "개념확인"만 반환하는 경우가 있다. 같은 접두어를 가진 기대 번호와 모델 행이
// 각각 하나뿐일 때만 그 행을 기대 번호로 보정한다. 숫자 문항이나 후보가 여러
// 개인 경우에는 추측하지 않는다.
function alignUniquePrefixedQuestionNumbers(questions, expectedNumbers) {
  const rows = Array.isArray(questions) ? questions : [];
  const expected = Array.isArray(expectedNumbers)
    ? expectedNumbers.map((number) => compact(number)).filter(Boolean)
    : [];
  if (rows.length === 0 || expected.length === 0) return rows;

  const foundKeys = new Set(
    rows
      .map((question) => problemNumberKey(question?.question_number))
      .filter(Boolean),
  );
  const missingByPrefix = new Map();
  for (const number of expected) {
    if (foundKeys.has(problemNumberKey(number))) continue;
    const match = number.replace(/\s+/g, '').match(/^([^\d]+)\d+(?:-\d+)?$/);
    const prefix = compact(match?.[1] || '');
    if (!prefix) continue;
    const candidates = missingByPrefix.get(prefix) || [];
    candidates.push(number);
    missingByPrefix.set(prefix, candidates);
  }

  const rowIndexesByPrefix = new Map();
  rows.forEach((question, index) => {
    const number = compact(question?.question_number);
    if (!number || /\d/.test(number)) return;
    const indexes = rowIndexesByPrefix.get(number) || [];
    indexes.push(index);
    rowIndexesByPrefix.set(number, indexes);
  });

  const replacements = new Map();
  for (const [prefix, numbers] of missingByPrefix.entries()) {
    const indexes = rowIndexesByPrefix.get(prefix) || [];
    if (numbers.length === 1 && indexes.length === 1) {
      replacements.set(indexes[0], numbers[0]);
    }
  }
  if (replacements.size === 0) return rows;

  return rows.map((question, index) => {
    const number = replacements.get(index);
    if (!number) return question;
    return {
      ...(question || {}),
      question_number: number,
      original_question_number: compact(question?.question_number),
      uncertain_fields: Array.from(
        new Set([
          ...(Array.isArray(question?.uncertain_fields)
            ? question.uncertain_fields
            : []),
          'question_number',
        ]),
      ),
    };
  });
}

function alignQuestionNumbersByExpectedOrder(questions, expectedNumbers) {
  const rows = Array.isArray(questions) ? questions : [];
  const expected = Array.isArray(expectedNumbers)
    ? expectedNumbers.map((number) => compact(number)).filter(Boolean)
    : [];
  if (rows.length === 0 || expected.length === 0 || rows.length !== expected.length) {
    return null;
  }

  const expectedKeys = new Set(expectedQuestionKeys(expected));
  const foundKeys = foundQuestionNumbers(rows)
    .map((number) => problemNumberKey(number))
    .filter(Boolean);
  const overlap = foundKeys.filter((key) => expectedKeys.has(key)).length;
  if (overlap > 0) return null;

  return rows.map((question, index) => ({
    ...(question || {}),
    question_number: expected[index],
    original_question_number: compact(question?.question_number),
    uncertain_fields: Array.from(
      new Set([
        ...(Array.isArray(question?.uncertain_fields)
          ? question.uncertain_fields
          : []),
        'question_number',
      ]),
    ),
  }));
}

function mergeRecoveredExpectedQuestions(
  primaryQuestions,
  recoveryQuestions,
  expectedNumbers,
) {
  const primary = Array.isArray(primaryQuestions) ? primaryQuestions : [];
  const expected = Array.isArray(expectedNumbers)
    ? expectedNumbers.map((number) => compact(number)).filter(Boolean)
    : [];
  let recovery = alignUniquePrefixedQuestionNumbers(
    Array.isArray(recoveryQuestions) ? recoveryQuestions : [],
    expected,
  );
  let missing = missingExpectedQuestionNumbers(recovery, expected);
  if (missing.length > 0) {
    const aligned = alignQuestionNumbersByExpectedOrder(recovery, expected);
    if (aligned) {
      recovery = aligned;
      missing = [];
    }
  }
  if (missing.length > 0) return null;

  const recoveredKeys = new Set(expectedQuestionKeys(expected));
  return [
    ...primary.filter(
      (question) =>
        !recoveredKeys.has(problemNumberKey(question?.question_number)),
    ),
    ...selectExpectedQuestions(recovery, expected),
  ];
}

function isDailyQuotaExceededMessage(input) {
  const text = String(input || '').toLowerCase();
  return (
    text.includes('resource_exhausted') &&
    (text.includes('generate_requests_per_model_per_day') ||
      text.includes('please retry in'))
  );
}

// 499 CANCELLED 는 Gemini 가 응답 도중 스트림을 닫을 때 오는 일시적 코드다.
// 우리 쪽 취소(AbortController)는 abort 메시지로 구분되므로 함께 재시도해도
// 중복 호출이 되지 않는다. (RPM 2-2 p62~63 청크가 이 코드로 한 번에 실패했다.)
export function isRetryableVlmChunkError(input) {
  const message = String(input || '');
  return (
    !isDailyQuotaExceededMessage(message) &&
    /aborted|abort|cancell?ed|timeout|deadline|fetch failed|network|econnreset|econnrefused|etimedout|socket hang up|429|499|500|502|503|504|missing_expected_questions|parse_failed/i.test(
      message,
    )
  );
}

function normalizeCompactFractionCommands(input) {
  let out = String(input || '');
  for (let i = 0; i < 4; i += 1) {
    const next = out
      .replace(
        /\\(?:dfrac|tfrac|frac)\s*\{([^{}]+)\}\s*\{([^{}]+)\}/g,
        (_, a, b) => `\\frac{${String(a).trim()}}{${String(b).trim()}}`,
      )
      .replace(
        /\\(?:dfrac|tfrac|frac)\s*\{([^{}]+)\}\s*([A-Za-z0-9])/g,
        (_, a, b) => `\\frac{${String(a).trim()}}{${b}}`,
      )
      .replace(
        /\\(?:dfrac|tfrac|frac)\s*([A-Za-z0-9])\s*\{([^{}]+)\}/g,
        (_, a, b) => `\\frac{${a}}{${String(b).trim()}}`,
      )
      .replace(
        /\\(?:dfrac|tfrac|frac)\s*([A-Za-z0-9])\s*([A-Za-z0-9])/g,
        (_, a, b) => `\\frac{${a}}{${b}}`,
      );
    if (next === out) break;
    out = next;
  }
  return out;
}

function normalizeSidecarAnswerText(input) {
  let out = String(input || '');
  for (let i = 0; i < 6; i += 1) {
    const next = out
      .replace(/\\(?:text|mathrm)\s*\{([^{}]*)\}/g, '$1')
      .replace(/\\textstyle\b/g, '')
      .replace(/\\displaystyle\b/g, '');
    if (next === out) break;
    out = next;
  }
  return normalizeCompactFractionCommands(out)
    .replace(/\(\s*image\s*\)/gi, '[image]')
    .replace(/\[\s*image\s*\]/gi, '[image]')
    .replace(/\s+/g, ' ')
    .trim();
}

function resolveTextbookPageRange(textbookScope, pageCount) {
  const from = parsePositiveInt(textbookScope?.raw_page_from);
  const to = parsePositiveInt(textbookScope?.raw_page_to);
  if (!from || !to || !Number.isFinite(pageCount) || pageCount <= 0) {
    return null;
  }
  const start = Math.min(Math.max(from, 1), pageCount);
  const end = Math.min(Math.max(to, 1), pageCount);
  if (end < start) return null;
  return { start, end };
}

async function slicePdfPages(pdfBuffer, pageRange) {
  if (!pageRange) {
    return {
      buffer: pdfBuffer,
      originalPageCount: null,
      slicedPageCount: null,
      pageRange: null,
    };
  }
  const src = await PDFDocument.load(pdfBuffer);
  const originalPageCount = src.getPageCount();
  const resolved = resolveTextbookPageRange(pageRange, originalPageCount);
  if (!resolved) {
    return {
      buffer: pdfBuffer,
      originalPageCount,
      slicedPageCount: originalPageCount,
      pageRange: null,
    };
  }
  if (resolved.start === 1 && resolved.end === originalPageCount) {
    return {
      buffer: pdfBuffer,
      originalPageCount,
      slicedPageCount: originalPageCount,
      pageRange: resolved,
    };
  }

  // copyPages preserves the source page contents/resources; it does not rasterize.
  const out = await PDFDocument.create();
  const indices = [];
  for (let p = resolved.start; p <= resolved.end; p += 1) {
    indices.push(p - 1);
  }
  const pages = await out.copyPages(src, indices);
  for (const page of pages) out.addPage(page);
  const sliced = Buffer.from(await out.save({ useObjectStreams: false }));
  return {
    buffer: sliced,
    originalPageCount,
    slicedPageCount: pages.length,
    pageRange: resolved,
  };
}

function buildTextbookScopeForPageRange(textbookScope, pageRange) {
  if (!textbookScope || typeof textbookScope !== 'object' || !pageRange) {
    return textbookScope;
  }
  const rawFrom = parsePositiveInt(textbookScope.raw_page_from);
  const displayFrom = parsePositiveInt(textbookScope.display_page_from);
  const pageOffset =
    rawFrom && displayFrom ? rawFrom - displayFrom : null;
  return {
    ...textbookScope,
    raw_page_from: pageRange.start,
    raw_page_to: pageRange.end,
    ...(Number.isFinite(pageOffset)
      ? {
          display_page_from: pageRange.start - pageOffset,
          display_page_to: pageRange.end - pageOffset,
        }
      : {}),
  };
}

async function slicePdfPagesFromLoadedDocument(src, pageRange) {
  // copyPages preserves the source page contents/resources; it does not rasterize.
  const out = await PDFDocument.create();
  const indices = [];
  for (let p = pageRange.start; p <= pageRange.end; p += 1) {
    indices.push(p - 1);
  }
  const pages = await out.copyPages(src, indices);
  for (const page of pages) out.addPage(page);
  return Buffer.from(await out.save({ useObjectStreams: false }));
}

// 여러 쪽을 묶은 청크를 쪽 단위 청크로 쪼갠다. 기대 문항 목록과 세트 지문도
// 쪽 범위에 맞춰 다시 계산하므로, 쪼갠 청크는 원래 청크와 같은 규칙으로 검증된다.
async function splitChunkInputsByPage({
  originalPdfBuffer,
  input,
  cropPagesByNumber,
  setHeaderRanges,
}) {
  const start = Number(input?.pageRange?.start);
  const end = Number(input?.pageRange?.end);
  if (!Number.isFinite(start) || !Number.isFinite(end) || end <= start) return [];
  const src = await PDFDocument.load(originalPdfBuffer);
  const out = [];
  for (let page = start; page <= end; page += 1) {
    const pageRange = { start: page, end: page };
    const sub = {
      buffer: await slicePdfPagesFromLoadedDocument(src, pageRange),
      pageRange,
      slicedPageCount: 1,
      textbookScope: buildTextbookScopeForPageRange(
        input.textbookScope,
        pageRange,
      ),
      mockScope: input.mockScope
        ? { ...input.mockScope, raw_page_from: page, raw_page_to: page }
        : null,
      chunkIndex: input.chunkIndex,
      totalChunks: input.totalChunks,
    };
    sub.expectedQuestionNumbers = expectedQuestionNumbersForInput(
      cropPagesByNumber,
      sub,
    );
    sub.expectedIndependentSetRanges = expectedIndependentSetRangesForInput(
      setHeaderRanges,
      sub,
    );
    if (sub.expectedQuestionNumbers.length === 0) continue;
    out.push(sub);
  }
  return out;
}

async function buildVlmPdfInputs({
  originalPdfBuffer,
  textbookScope,
  mockScope = null,
  maxPagesPerChunk = TEXTBOOK_VLM_CHUNK_MAX_PAGES,
}) {
  const src = await PDFDocument.load(originalPdfBuffer);
  const originalPageCount = src.getPageCount();
  const resolved = resolveTextbookPageRange(
    textbookScope || mockScope,
    originalPageCount,
  );
  if (!resolved) {
    return {
      originalPageCount,
      fullPageRange: null,
      inputs: [
        {
          buffer: originalPdfBuffer,
          pageRange: null,
          slicedPageCount: originalPageCount,
          textbookScope,
          mockScope,
          chunkIndex: 1,
          totalChunks: 1,
        },
      ],
    };
  }

  const ranges = [];
  const maxPages = Math.max(1, Number(maxPagesPerChunk) || 1);
  for (let start = resolved.start; start <= resolved.end; start += maxPages) {
    ranges.push({
      start,
      end: Math.min(resolved.end, start + maxPages - 1),
    });
  }
  const inputs = [];
  for (let i = 0; i < ranges.length; i += 1) {
    const pageRange = ranges[i];
    const buffer =
      ranges.length === 1 &&
      pageRange.start === 1 &&
      pageRange.end === originalPageCount
        ? originalPdfBuffer
        : await slicePdfPagesFromLoadedDocument(src, pageRange);
    inputs.push({
      buffer,
      pageRange,
      slicedPageCount: pageRange.end - pageRange.start + 1,
      textbookScope: buildTextbookScopeForPageRange(textbookScope, pageRange),
      mockScope: mockScope
        ? { ...mockScope, raw_page_from: pageRange.start, raw_page_to: pageRange.end }
        : null,
      chunkIndex: i + 1,
      totalChunks: ranges.length,
    });
  }
  return { originalPageCount, fullPageRange: resolved, inputs };
}

function rebaseSourcePageToOriginal(sourcePage, pageRange, slicedPageCount) {
  const page = Number(sourcePage);
  if (!Number.isFinite(page) || page <= 0 || !pageRange) return sourcePage;
  if (page >= pageRange.start && page <= pageRange.end) return page;
  if (Number.isFinite(slicedPageCount) && page >= 1 && page <= slicedPageCount) {
    return pageRange.start + page - 1;
  }
  return page;
}

function mergeUsageMetadata(usages) {
  const rows = Array.isArray(usages) ? usages.filter(Boolean) : [];
  if (rows.length === 0) return null;
  const out = {};
  const numericKeys = [
    'promptTokenCount',
    'candidatesTokenCount',
    'totalTokenCount',
    'cachedContentTokenCount',
  ];
  for (const key of numericKeys) {
    const sum = rows.reduce((acc, row) => acc + Number(row?.[key] || 0), 0);
    if (sum > 0) out[key] = sum;
  }
  const detailByModality = new Map();
  for (const row of rows) {
    for (const detail of row?.promptTokensDetails || []) {
      const modality = compact(detail?.modality || 'UNKNOWN') || 'UNKNOWN';
      const prev = detailByModality.get(modality) || 0;
      detailByModality.set(modality, prev + Number(detail?.tokenCount || 0));
    }
  }
  if (detailByModality.size > 0) {
    out.promptTokensDetails = Array.from(detailByModality.entries()).map(
      ([modality, tokenCount]) => ({ modality, tokenCount }),
    );
  }
  return out;
}

function mergeVlmDocumentMeta(chunkResults, questionCount, sentPageCount) {
  const metas = (chunkResults || [])
    .map((result) => result?.parsedJson?.document_meta)
    .filter((meta) => meta && typeof meta === 'object');
  const confidenceRank = { low: 0, medium: 1, high: 2 };
  let confidence = 'high';
  for (const meta of metas) {
    const next = compact(meta.confidence || 'high');
    if ((confidenceRank[next] ?? 2) < (confidenceRank[confidence] ?? 2)) {
      confidence = next;
    }
  }
  return {
    total_questions: questionCount,
    page_count: sentPageCount,
    confidence,
  };
}

async function callGeminiChunkWithRetry({
  input,
  model,
  apiKey,
  timeoutMs,
  log = null,
}) {
  const maxAttempts = Math.max(
    1,
    Number.parseInt(process.env.PB_TEXTBOOK_VLM_CHUNK_RETRIES || '2', 10) || 2,
  );
  for (let attempt = 1; attempt <= maxAttempts; attempt += 1) {
    try {
      if (typeof log === 'function') {
        log('vlm_chunk_call_start', {
          chunkIndex: input.chunkIndex,
          totalChunks: input.totalChunks,
          attempt,
          pageRange: input.pageRange,
          pdfBytes: input.buffer.length,
        });
      }
      const result = await callGeminiWithPdf({
        pdfBuffer: input.buffer,
        model,
        apiKey,
        timeoutMs,
        textbookScope: input.textbookScope,
        mockScope: input.mockScope,
        expectedQuestionNumbers: input.expectedQuestionNumbers,
        expectedIndependentSetRanges: input.expectedIndependentSetRanges,
      });
      let chunkQuestions = Array.isArray(result?.parsedJson?.questions)
        ? result.parsedJson.questions
        : [];
      const prefixAlignedQuestions = alignUniquePrefixedQuestionNumbers(
        chunkQuestions,
        input.expectedQuestionNumbers,
      );
      if (prefixAlignedQuestions !== chunkQuestions) {
        result.parsedJson.questions = prefixAlignedQuestions;
        chunkQuestions = prefixAlignedQuestions;
        if (typeof log === 'function') {
          log('vlm_chunk_prefixed_question_number_aligned', {
            chunkIndex: input.chunkIndex,
            totalChunks: input.totalChunks,
            pageRange: input.pageRange,
            expectedHead: (input.expectedQuestionNumbers || []).slice(0, 8),
          });
        }
      }
      let missingExpected = missingExpectedQuestionNumbers(
        chunkQuestions,
        input.expectedQuestionNumbers,
      );
      if (missingExpected.length > 0) {
        const originalNumbers = foundQuestionNumbers(chunkQuestions);
        const alignedQuestions = alignQuestionNumbersByExpectedOrder(
          chunkQuestions,
          input.expectedQuestionNumbers,
        );
        if (alignedQuestions) {
          result.parsedJson.questions = alignedQuestions;
          chunkQuestions = alignedQuestions;
          missingExpected = [];
          if (typeof log === 'function') {
            log('vlm_chunk_question_numbers_aligned', {
              chunkIndex: input.chunkIndex,
              totalChunks: input.totalChunks,
              pageRange: input.pageRange,
              count: chunkQuestions.length,
              expectedHead: (input.expectedQuestionNumbers || []).slice(0, 8),
              originalHead: originalNumbers.slice(0, 8),
            });
          }
        }
      }
      if (missingExpected.length > 0) {
        // 개념원리 핵심문제는 같은 지면에 대표 예제 01·02와 확인1·확인2가
        // 함께 있다. 전체 목록 재시도는 모델이 대표 예제만 반복해서 읽는
        // 경향이 있으므로, 빠진 접두어 문항만 별도 요청해 결과를 합친다.
        // 이 복구는 일반 재시도 전에 한 번만 수행한다.
        const recoveryExpected = [...missingExpected];
        if (typeof log === 'function') {
          log('vlm_chunk_missing_only_recovery_start', {
            chunkIndex: input.chunkIndex,
            totalChunks: input.totalChunks,
            pageRange: input.pageRange,
            missingExpected: recoveryExpected,
          });
        }
        const recovery = await callGeminiWithPdf({
          pdfBuffer: input.buffer,
          model,
          apiKey,
          timeoutMs,
          textbookScope: input.textbookScope,
          mockScope: input.mockScope,
          expectedQuestionNumbers: recoveryExpected,
          expectedIndependentSetRanges: input.expectedIndependentSetRanges,
        });
        const recoveredQuestions = mergeRecoveredExpectedQuestions(
          chunkQuestions,
          recovery?.parsedJson?.questions,
          recoveryExpected,
        );
        if (recoveredQuestions) {
          result.parsedJson.questions = recoveredQuestions;
          chunkQuestions = recoveredQuestions;
          missingExpected = missingExpectedQuestionNumbers(
            chunkQuestions,
            input.expectedQuestionNumbers,
          );
          result.usageMetadata = mergeUsageMetadata([
            result.usageMetadata,
            recovery?.usageMetadata,
          ]);
          result.elapsedMs =
            Number(result.elapsedMs || 0) + Number(recovery?.elapsedMs || 0);
          result.finishReason = [result.finishReason, recovery?.finishReason]
            .map((value) => compact(value))
            .filter(Boolean)
            .join(',');
          if (typeof log === 'function') {
            log('vlm_chunk_missing_only_recovery_done', {
              chunkIndex: input.chunkIndex,
              totalChunks: input.totalChunks,
              pageRange: input.pageRange,
              recoveredCount:
                recoveryExpected.length - missingExpected.length,
              remainingMissing: missingExpected,
            });
          }
        }
      }
      if (missingExpected.length > 0) {
        const found = foundQuestionNumbers(chunkQuestions);
        // finish/out 을 함께 남긴다. 번호만 보면 모델이 지면을 못 읽은 것인지,
        // 표가 많아 출력 한도에 걸려 잘린 것인지(MAX_TOKENS) 구분할 수 없다.
        throw new Error(
          `vlm_missing_expected_questions:${missingExpected.join(',')};found=${found.slice(0, 24).join(',')};count=${found.length}` +
            `;finish=${compact(result?.finishReason) || '-'}` +
            `;out=${Number(result?.usageMetadata?.candidatesTokenCount || 0)}`,
        );
      }
      if (
        Array.isArray(input.expectedQuestionNumbers) &&
        input.expectedQuestionNumbers.length > 0
      ) {
        const beforeCount = chunkQuestions.length;
        chunkQuestions = selectExpectedQuestions(
          chunkQuestions,
          input.expectedQuestionNumbers,
        );
        result.parsedJson.questions = chunkQuestions;
        if (beforeCount !== chunkQuestions.length && typeof log === 'function') {
          log('vlm_chunk_unexpected_questions_dropped', {
            chunkIndex: input.chunkIndex,
            totalChunks: input.totalChunks,
            pageRange: input.pageRange,
            beforeCount,
            keptCount: chunkQuestions.length,
            droppedCount: beforeCount - chunkQuestions.length,
          });
        }
      }
      if (typeof log === 'function') {
        log('vlm_chunk_call_done', {
          chunkIndex: input.chunkIndex,
          totalChunks: input.totalChunks,
          attempt,
          pageRange: input.pageRange,
          expectedQuestionCount: Array.isArray(input.expectedQuestionNumbers)
            ? input.expectedQuestionNumbers.length
            : 0,
          elapsedMs: result?.elapsedMs || 0,
          questionCount: chunkQuestions.length,
          questionNumbers: foundQuestionNumbers(chunkQuestions).slice(0, 120),
          finishReason: result?.finishReason || '',
        });
      }
      return result;
    } catch (err) {
      const msg = compact(err?.message || err);
      const retryable = isRetryableVlmChunkError(msg);
      if (typeof log === 'function') {
        log('vlm_chunk_call_error', {
          chunkIndex: input.chunkIndex,
          totalChunks: input.totalChunks,
          attempt,
          pageRange: input.pageRange,
          retryable,
          message: msg,
        });
      }
      if (!retryable || attempt >= maxAttempts) throw err;
      await new Promise((resolve) => setTimeout(resolve, 1000 * attempt));
    }
  }
  throw new Error('vlm_chunk_retry_exhausted');
}

// 기존 pb_questions 행 리스트를 "question_number → row" 맵으로 구성.
// 같은 번호가 여러 개 있으면 첫 번째만 사용 (메타 보존 목적).
function indexExistingByQuestionNumber(rows) {
  const map = new Map();
  for (const r of rows || []) {
    const key = problemNumberKey(r?.question_number);
    if (!key) continue;
    if (!map.has(key)) map.set(key, r);
  }
  return map;
}

async function fetchTextbookAnswerSidecars({ supa, academyId, textbookScope, log = null }) {
  if (!supa || !textbookScope || typeof textbookScope !== 'object') return new Map();
  const bookId = compact(textbookScope.book_id || textbookScope.bookId);
  const gradeLabel = compact(textbookScope.grade_label || textbookScope.gradeLabel);
  const subKey = compact(textbookScope.sub_key || textbookScope.subKey);
  const bigOrder = Number.parseInt(String(textbookScope.big_order ?? ''), 10);
  const midOrder = Number.parseInt(String(textbookScope.mid_order ?? ''), 10);
  const subIndex = normalizedTextbookSubIndex(textbookScope);
  if (
    !academyId ||
    !bookId ||
    !gradeLabel ||
    !subKey ||
    !Number.isFinite(bigOrder) ||
    !Number.isFinite(midOrder)
  ) {
    return new Map();
  }

  try {
    let cropQuery = supa
      .from('textbook_problem_crops')
      .select('id,problem_number')
      .eq('academy_id', academyId)
      .eq('book_id', bookId)
      .eq('grade_label', gradeLabel)
      .eq('big_order', bigOrder)
      .eq('mid_order', midOrder)
      .eq('sub_key', subKey);
    cropQuery = applyTextbookCropScope(cropQuery, textbookScope, subIndex);
    const { data: crops, error: cropErr } = await cropQuery;
    if (cropErr || !Array.isArray(crops) || crops.length === 0) {
      if (typeof log === 'function') {
        log('vlm_textbook_answer_sidecar_skip', {
          reason: cropErr?.message || 'no_crops',
          bookId,
          gradeLabel,
          subKey,
        });
      }
      return new Map();
    }

    const cropById = new Map();
    const cropIds = [];
    for (const crop of crops) {
      const cropId = compact(crop?.id);
      const key = problemNumberKey(crop?.problem_number);
      if (!cropId || !key) continue;
      cropIds.push(cropId);
      cropById.set(cropId, { key, problemNumber: compact(crop.problem_number) });
    }
    if (cropIds.length === 0) return new Map();

    const { data: answers, error: answerErr } = await supa
      .from('textbook_problem_answers')
      .select(
        'crop_id,answer_kind,answer_text,answer_latex_2d,answer_source,' +
          'answer_image_bucket,answer_image_path,answer_image_width_px,' +
          'answer_image_height_px,answer_image_size_bytes,answer_image_content_hash,' +
          'raw_page,display_page,updated_at',
      )
      .in('crop_id', cropIds);
    if (answerErr || !Array.isArray(answers) || answers.length === 0) {
      if (typeof log === 'function') {
        log('vlm_textbook_answer_sidecar_skip', {
          reason: answerErr?.message || 'no_answers',
          cropCount: cropIds.length,
        });
      }
      return new Map();
    }

    const out = new Map();
    for (const answer of answers) {
      const crop = cropById.get(compact(answer?.crop_id));
      if (!crop) continue;
      out.set(crop.key, answer);
    }
    if (typeof log === 'function') {
      log('vlm_textbook_answer_sidecar_loaded', {
        cropCount: cropIds.length,
        answerCount: out.size,
      });
    }
    return out;
  } catch (err) {
    if (typeof log === 'function') {
      log('vlm_textbook_answer_sidecar_skip', {
        reason: compact(err?.message || err),
      });
    }
    return new Map();
  }
}

async function fetchTextbookCropPages({ supa, academyId, textbookScope, log = null }) {
  if (!supa || !textbookScope || typeof textbookScope !== 'object') {
    return emptyTextbookCropIndex();
  }
  const bookId = compact(textbookScope.book_id || textbookScope.bookId);
  const gradeLabel = compact(textbookScope.grade_label || textbookScope.gradeLabel);
  const subKey = compact(textbookScope.sub_key || textbookScope.subKey);
  const bigOrder = Number.parseInt(String(textbookScope.big_order ?? ''), 10);
  const midOrder = Number.parseInt(String(textbookScope.mid_order ?? ''), 10);
  const subIndex = normalizedTextbookSubIndex(textbookScope);
  if (
    !academyId ||
    !bookId ||
    !gradeLabel ||
    !subKey ||
    !Number.isFinite(bigOrder) ||
    !Number.isFinite(midOrder)
  ) {
    return emptyTextbookCropIndex();
  }
  try {
    let cropQuery = supa
      .from('textbook_problem_crops')
      .select('id,problem_number,raw_page,display_page,label,is_set_header,set_from,set_to,content_group_kind,content_group_label,content_group_title,content_group_order,item_region_1k')
      .eq('academy_id', academyId)
      .eq('book_id', bookId)
      .eq('grade_label', gradeLabel)
      .eq('big_order', bigOrder)
      .eq('mid_order', midOrder)
      .eq('sub_key', subKey);
    cropQuery = applyTextbookCropScope(cropQuery, textbookScope, subIndex);
    const { data: crops, error } = await cropQuery;
    if (error || !Array.isArray(crops) || crops.length === 0) {
      if (typeof log === 'function') {
        log('vlm_textbook_crop_page_skip', {
          reason: error?.message || 'no_crops',
          bookId,
          gradeLabel,
          subKey,
        });
      }
      return emptyTextbookCropIndex();
    }
    const out = new Map();
    const setHeaderRanges = [];
    for (const crop of crops) {
      if (crop?.is_set_header === true) {
        const range = normalizeSetHeaderRange(crop);
        if (range) setHeaderRanges.push(range);
        continue;
      }
      const key = problemNumberKey(crop?.problem_number);
      const rawPage = Number(crop?.raw_page);
      if (!key || !Number.isFinite(rawPage) || rawPage <= 0) continue;
      out.set(key, {
        cropId: compact(crop?.id),
        problemNumber: compact(crop?.problem_number),
        rawPage,
        displayPage: Number.isFinite(Number(crop?.display_page))
          ? Number(crop.display_page)
          : null,
        problemLabel: compact(crop?.label),
        itemRegion1k: parseBbox1k(crop?.item_region_1k),
        contentGroup: {
          kind: compact(crop?.content_group_kind),
          label: compact(crop?.content_group_label),
          title: compact(crop?.content_group_title),
          order: Number.isFinite(Number(crop?.content_group_order))
            ? Number(crop.content_group_order)
            : null,
        },
      });
    }
    if (typeof log === 'function') {
      log('vlm_textbook_crop_page_loaded', {
        cropPageCount: out.size,
        setHeaderRangeCount: setHeaderRanges.length,
      });
    }
    setHeaderRanges.sort((a, b) => {
      const pageDelta = Number(a.rawPage || 0) - Number(b.rawPage || 0);
      if (pageDelta !== 0) return pageDelta;
      return Number(a.from || 0) - Number(b.from || 0);
    });
    return { byNumber: out, setHeaderRanges };
  } catch (err) {
    if (typeof log === 'function') {
      log('vlm_textbook_crop_page_skip', {
        reason: compact(err?.message || err),
      });
    }
    return emptyTextbookCropIndex();
  }
}

function mockScopeOf(doc) {
  const scope = doc?.meta?.mock_scope;
  return scope && typeof scope === 'object' && compact(scope.exam_id) ? scope : null;
}

// 모의고사 문항(mock_exam_items)을 교재 크롭 색인과 같은 모양으로 읽는다.
// 기대 번호는 이 문제지에서 크롭한 문항만, 정답은 해설에서 읽은 값을 쓴다.
async function fetchMockItemIndex({ supa, mockScope, log = null }) {
  const empty = { ...emptyTextbookCropIndex(), answers: new Map() };
  if (!supa || !mockScope) return empty;
  const { data, error } = await supa
    .from('mock_exam_items')
    .select('id,problem_number,paper_id,raw_page,answer_kind,answer_text,answer_source,updated_at')
    .eq('exam_id', mockScope.exam_id)
    .eq('section', mockScope.section);
  if (error || !Array.isArray(data)) {
    log?.('vlm_mock_items_skip', { reason: error?.message || 'no_rows' });
    return empty;
  }
  const byNumber = new Map();
  const answers = new Map();
  for (const row of data) {
    const key = problemNumberKey(row?.problem_number);
    if (!key) continue;
    const rawPage = Number(row?.raw_page);
    if (
      Number.isFinite(rawPage) &&
      rawPage > 0 &&
      (!mockScope.paper_id || compact(row.paper_id) === compact(mockScope.paper_id))
    ) {
      byNumber.set(key, {
        cropId: compact(row.id),
        problemNumber: String(row.problem_number),
        rawPage,
        displayPage: rawPage,
        problemLabel: '',
        contentGroup: {},
        mockItemId: compact(row.id),
      });
    }
    if (compact(row.answer_text) && compact(row.answer_kind)) {
      answers.set(key, {
        answer_kind: row.answer_kind,
        answer_text: row.answer_text,
        answer_source: row.answer_source,
        updated_at: row.updated_at,
      });
    }
  }
  // 공통 지시문(세트 머리): 교재의 머리 크롭과 같은 모양의 범위로 넘긴다. 표가 없으면(마이그레이션 전) 머리 없이 간다.
  const setHeaderRanges = [];
  const headers = await supa
    .from('mock_exam_set_headers')
    .select('paper_id,raw_page,set_from,set_to')
    .eq('exam_id', mockScope.exam_id)
    .eq('section', mockScope.section);
  for (const row of Array.isArray(headers.data) ? headers.data : []) {
    if (mockScope.paper_id && compact(row.paper_id) !== compact(mockScope.paper_id)) continue;
    const range = normalizeSetHeaderRange({
      problem_number: `${row.set_from}~${row.set_to}`,
      set_from: row.set_from,
      set_to: row.set_to,
      raw_page: row.raw_page,
      display_page: row.raw_page,
    });
    if (range && byNumber.has(problemNumberKey(range.from))) {
      setHeaderRanges.push({ ...range, setScope: `mock:${compact(mockScope.exam_id)}:${compact(mockScope.section)}` });
    }
  }
  setHeaderRanges.sort((a, b) => a.from - b.from);
  log?.('vlm_mock_items_loaded', {
    itemCount: byNumber.size,
    answerCount: answers.size,
    setHeaderRangeCount: setHeaderRanges.length,
  });
  return { byNumber, setHeaderRanges, answers };
}

function applyTextbookAnswerSidecar(vlmQ, sidecar) {
  if (!sidecar || typeof sidecar !== 'object') return vlmQ;
  const kindRaw = compact(sidecar.answer_kind).toLowerCase();
  const rawText = normalizeSidecarAnswerText(sidecar.answer_text);
  const rawLatex = normalizeSidecarAnswerText(sidecar.answer_latex_2d);
  // answer_text is the canonical human-facing answer. answer_latex_2d may carry
  // renderer-only wrappers such as \text{...}, so keep it as fallback only.
  const text = rawText || rawLatex;
  const hasImageMarker = ANSWER_IMAGE_MARKER_RE.test(`${rawText} ${rawLatex}`);
  const kind = kindRaw === 'image' || hasImageMarker ? 'image' : kindRaw;
  const next = { ...(vlmQ || {}) };
  const answer = {
    ...(next.answer && typeof next.answer === 'object' ? next.answer : {}),
  };
  if (kind === 'objective' && text) {
    answer.objective_key = text;
  } else if (kind === 'subjective' && text) {
    answer.subjective = text;
  } else if (kind === 'image') {
    const marker = '[[PB_ANSWER_FIG_1]]';
    const withMarker = text
      ? text
          .replace(/\[\s*image\s*\]/gi, marker)
          .replace(/\(\s*image\s*\)/gi, marker)
          .replace(/\[그림\]/g, marker)
          .replace(/\[\[PB_ANSWER_FIG_[^\]]+\]\]/g, marker)
      : marker;
    answer.subjective = withMarker.includes(marker) ? withMarker : `${withMarker} ${marker}`.trim();
    const imagePath = compact(sidecar.answer_image_path);
    if (imagePath) {
      next.answer_figure_assets = [
        {
          figure_index: 1,
          bucket: compact(sidecar.answer_image_bucket) || TEXTBOOK_ANSWER_IMAGE_BUCKET,
          path: imagePath,
          mime_type: 'image/png',
          approved: true,
          source: 'textbook_answer_vlm',
          created_at: compact(sidecar.updated_at) || new Date().toISOString(),
          width_px: sidecar.answer_image_width_px || undefined,
          height_px: sidecar.answer_image_height_px || undefined,
          size_bytes: sidecar.answer_image_size_bytes || undefined,
          content_hash: sidecar.answer_image_content_hash || undefined,
        },
      ];
    }
  }
  next.answer = answer;
  next.textbook_answer_sidecar = {
    kind,
    source: compact(sidecar.answer_source) || 'vlm',
    raw_page: sidecar.raw_page ?? null,
    display_page: sidecar.display_page ?? null,
    updated_at: compact(sidecar.updated_at),
    has_image_asset: !!compact(sidecar.answer_image_path),
  };
  return next;
}

async function attachPdfFigureAssets({
  supa,
  pdfBuffer,
  job,
  doc,
  vlmQ,
  cropPage = null,
  pagePngCache = null,
  log = null,
}) {
  const figures = Array.isArray(vlmQ?.figures) ? vlmQ.figures : [];
  if (figures.length === 0) return vlmQ;
  const candidates = figures
    .map((figure, idx) => ({
      figure,
      index: Number.isFinite(Number(figure?.order)) && Number(figure.order) > 0
        ? Number(figure.order)
        : idx + 1,
      bbox1k: parseBbox1k(figure),
    }))
    .filter((x) => x.bbox1k);
  if (candidates.length === 0) return vlmQ;

  const stemFigureCount = countPlainFigureMarkers(vlmQ?.stem || '');
  const imageChoiceQuestion = isImageChoiceVlmQuestion(vlmQ);

  const rawPage = Number(cropPage?.rawPage || cropPage?.raw_page || vlmQ?.source_page);
  if (!Number.isFinite(rawPage) || rawPage <= 0) return vlmQ;

  let pagePng = null;
  try {
    const cacheKey = String(rawPage);
    if (pagePngCache instanceof Map && pagePngCache.has(cacheKey)) {
      pagePng = pagePngCache.get(cacheKey);
    } else {
      pagePng = await renderPdfPageToPng(pdfBuffer, rawPage, {
        dpi: Number.parseInt(process.env.PB_PDF_FIGURE_RENDER_DPI || '220', 10) || 220,
      });
      if (pagePngCache instanceof Map && pagePng) {
        pagePngCache.set(cacheKey, pagePng);
      }
    }
  } catch (err) {
    if (typeof log === 'function') {
      log('vlm_pdf_figure_render_failed', {
        questionNumber: vlmQ?.question_number,
        rawPage,
        message: compact(err?.message || err),
      });
    }
    return vlmQ;
  }
  if (!pagePng) return vlmQ;

  const nowIso = new Date().toISOString();
  const docPart = safeObjectPathPart(doc?.id || job?.document_id, 'document');
  const jobPart = safeObjectPathPart(job?.id, 'job');
  const questionPart = safeObjectPathPart(vlmQ?.question_number, 'question');
  const assets = [];
  for (const candidate of candidates) {
    try {
      const cropped = await cropPdfFigureFromPagePng(pagePng, candidate.bbox1k, {
        imageChoiceFigure:
          imageChoiceQuestion && Number(candidate.index || 0) > stemFigureCount,
      });
      if (!cropped) continue;
      const hash = createHash('sha256').update(cropped.bytes).digest('hex');
      const objectPath =
        `${job.academy_id}/${docPart}/pdf-figures/${jobPart}/` +
        `${questionPart}_${candidate.index}_${randomUUID()}.png`;
      const { error: uploadErr } = await supa.storage
        .from(PDF_FIGURE_BUCKET)
        .upload(objectPath, cropped.bytes, {
          contentType: 'image/png',
          upsert: true,
        });
      if (uploadErr) {
        throw new Error(uploadErr.message);
      }
      assets.push({
        id: randomUUID(),
        source: 'textbook_pdf_crop',
        status: 'cropped_from_pdf',
        approved: true,
        review_required: false,
        bucket: PDF_FIGURE_BUCKET,
        path: objectPath,
        mime_type: 'image/png',
        figure_index: candidate.index,
        confidence: 0.86,
        bbox_1k: candidate.bbox1k,
        source_page: rawPage,
        width_px: cropped.width,
        height_px: cropped.height,
        size_bytes: cropped.bytes.length,
        content_hash: hash,
        crop_rect_px: cropped.cropRectPx,
        created_at: nowIso,
      });
    } catch (err) {
      if (typeof log === 'function') {
        log('vlm_pdf_figure_crop_failed', {
          questionNumber: vlmQ?.question_number,
          rawPage,
          figureIndex: candidate.index,
          message: compact(err?.message || err),
        });
      }
    }
  }
  if (assets.length === 0) return vlmQ;

  const region1k = cropPage?.itemRegion1k || null;
  let positions = [];
  if (assets.length === 1 && region1k) {
    try {
      positions = [await detectFigurePosition(pagePng, assets[0].bbox_1k, region1k)];
    } catch (_) {
      positions = [];
    }
  }

  if (typeof log === 'function') {
    log('vlm_pdf_figure_crops_uploaded', {
      questionNumber: vlmQ?.question_number,
      rawPage,
      assetCount: assets.length,
      position: positions[0] || null,
    });
  }
  return {
    ...(vlmQ || {}),
    pdf_figure_assets: assets,
    pdf_figure_positions: positions,
    pdf_figure_region_1k: region1k,
  };
}

// 시험지(문항 범위 없이 PDF 전체를 읽는 문서): 문항 영역은 그림 위치(본문 옆·아래) 판단에만 쓴다.
// 그림은 VLM 이 적은 쪽에서 자르므로, 영역이 같은 쪽에 있고 그림 상자를 품을 때만 쓴다.
function examFigurePlacementPage(vlmQ, sourceItem) {
  const region = sourceItem?.region1k;
  const page = Number(vlmQ?.source_page);
  if (!Array.isArray(region) || region.length !== 4) return null;
  if (!(page > 0) || Number(sourceItem?.rawPage) !== page) return null;
  const figures = Array.isArray(vlmQ?.figures) ? vlmQ.figures : [];
  const inside = figures.every((figure) => {
    const box = parseBbox1k(figure);
    if (!box) return true;
    const cy = (box[0] + box[2]) / 2;
    const cx = (box[1] + box[3]) / 2;
    return cy >= region[0] && cy <= region[2] && cx >= region[1] && cx <= region[3];
  });
  return inside ? { rawPage: page, itemRegion1k: region } : null;
}

// 같은 교재의 그림 문항 검수 결과(figure_size_ratio)로 본문 글자 크기(em1k)를 맞춘다. 표본이 부족하면 기본값.
const TEXT_EM_1K_CACHE_TTL_MS = 6 * 60 * 60 * 1000;
const textEm1kCache = new Map();

async function loadTextbookTextEm1k({ supa, academyId, textbookScope, log = null }) {
  const bookId = compact(textbookScope?.book_id || textbookScope?.bookId);
  if (!supa || !academyId || !bookId) return DEFAULT_TEXT_EM_1K;
  const key = `${academyId}|${bookId}`;
  const hit = textEm1kCache.get(key);
  if (hit && Date.now() - hit.at < TEXT_EM_1K_CACHE_TTL_MS) return hit.value;
  let value = DEFAULT_TEXT_EM_1K;
  let sampleCount = 0;
  try {
    const { data: rows, error } = await supa
      .from('textbook_problem_analyses')
      .select('render_checks, textbook_problem_crops!inner(book_id, item_region_1k, pb_question_uid)')
      .eq('academy_id', academyId)
      .eq('textbook_problem_crops.book_id', bookId)
      .not('render_checks->figure_size_ratio', 'is', null)
      .limit(400);
    if (error) throw new Error(error.message);
    const byUid = new Map();
    for (const r of rows || []) {
      const crop = r?.textbook_problem_crops;
      const uid = compact(crop?.pb_question_uid);
      if (uid) byUid.set(uid, { ratio: Number(r?.render_checks?.figure_size_ratio), region1k: parseBbox1k(crop?.item_region_1k) });
    }
    const uids = Array.from(byUid.keys());
    const samples = [];
    for (let i = 0; i < uids.length; i += 150) {
      const { data: qs, error: qErr } = await supa
        .from('pb_questions')
        .select('question_uid, figure_assets:meta->figure_assets, figure_layout:meta->figure_layout')
        .in('question_uid', uids.slice(i, i + 150));
      if (qErr) throw new Error(qErr.message);
      for (const q of qs || []) {
        const assets = Array.isArray(q?.figure_assets) ? q.figure_assets : [];
        const items = Array.isArray(q?.figure_layout?.items) ? q.figure_layout.items : [];
        if (assets.length !== 1 || items.length !== 1) continue;
        const s = byUid.get(q.question_uid);
        samples.push({ bbox1k: parseBbox1k(assets[0]?.bbox_1k), widthEm: Number(items[0]?.widthEm), ratio: s?.ratio, region1k: s?.region1k });
      }
    }
    sampleCount = samples.length;
    value = calibrateTextEm1k(samples) ?? DEFAULT_TEXT_EM_1K;
  } catch (err) {
    if (typeof log === 'function') {
      log('vlm_text_em_calibration_failed', { bookId, message: compact(err?.message || err) });
    }
  }
  if (typeof log === 'function') {
    log('vlm_text_em_calibrated', { bookId, em1k: value, samples: sampleCount });
  }
  textEm1kCache.set(key, { value, at: Date.now() });
  return value;
}

// 문항번호를 "숫자 조각 + 접두어" 로 쪼개 지면 순서대로 비교한다.
//
// 정수 파싱 하나로는 개념+유형의 번호를 줄 세울 수 없다. "예제1"·"유제1" 은
// NaN 이 되고, "1"·"1-1"(따름 문제)은 둘 다 1 이라 순서가 DB 반환 순서에
// 좌우된다. 기대 목록의 순서는 모델이 번호를 못 읽었을 때 순서대로 다시
// 붙이는 근거가 되므로, 어긋나면 엉뚱한 문항에 답이 들어간다.
//
//   "1" < "1-1" < "1-2" < "2"        따름 문제는 대표 문항 바로 뒤.
//   "예제1" < "유제1" < "예제2"        지면이 예제/유제를 한 줄씩 짝지어 싣는다.
//   "개념확인8" < "개념확인9"
function problemNumberSortKey(value) {
  const text = String(value || '').trim();
  return {
    numbers: (text.match(/\d+/g) || []).map((digits) => Number(digits)),
    text,
  };
}

function compareProblemNumbers(a, b) {
  const ka = problemNumberSortKey(a);
  const kb = problemNumberSortKey(b);
  const len = Math.max(ka.numbers.length, kb.numbers.length);
  for (let i = 0; i < len; i += 1) {
    const na = ka.numbers[i];
    const nb = kb.numbers[i];
    if (na === undefined) return -1;
    if (nb === undefined) return 1;
    if (na !== nb) return na - nb;
  }
  return ka.text.localeCompare(kb.text, 'ko');
}

function expectedQuestionNumbersForInput(cropPagesByNumber, input) {
  if (!(cropPagesByNumber instanceof Map) || cropPagesByNumber.size === 0) {
    return [];
  }
  const pageRange = input?.pageRange || null;
  const rows = Array.from(cropPagesByNumber.values()).filter((row) => {
    const rawPage = Number(row?.rawPage);
    if (!Number.isFinite(rawPage) || rawPage <= 0) return false;
    if (!pageRange) return true;
    return rawPage >= Number(pageRange.start) && rawPage <= Number(pageRange.end);
  });
  rows.sort((a, b) => {
    const pageDelta = Number(a.rawPage || 0) - Number(b.rawPage || 0);
    if (pageDelta !== 0) return pageDelta;
    return compareProblemNumbers(a.problemNumber, b.problemNumber);
  });
  return rows.map((row) => row.problemNumber).filter(Boolean);
}

function expectedIndependentSetRangesForInput(setHeaderRanges, input) {
  const ranges = Array.isArray(setHeaderRanges) ? setHeaderRanges : [];
  if (ranges.length === 0) return [];
  const pageRange = input?.pageRange || null;
  return ranges
    .filter((range) => {
      const rawPage = Number(range?.rawPage);
      if (!Number.isFinite(rawPage) || rawPage <= 0) return true;
      if (!pageRange) return true;
      return rawPage >= Number(pageRange.start) && rawPage <= Number(pageRange.end);
    })
    .map((range) => ({
      label: compact(range?.headerNumber) || `${range?.from || ''}~${range?.to || ''}`,
      from: range?.from,
      to: range?.to,
      rawPage: range?.rawPage,
      displayPage: range?.displayPage,
    }))
    .filter((range) => range.label || (range.from && range.to));
}

// VLM question 하나를 "buildQuestionWritePayload" 가 먹을 수 있는 형태로 변환한다.
// existingRow 가 있으면 그쪽의 figure_assets / figure_layout / question_uid 등을 보존.
function toPayloadQuestion({
  vlmQ,
  existingRow,
  sourceOrder,
  modelName,
  reviewConfidenceThreshold,
  textbookScope = null,
  sourcePageRange = null,
  slicedPageCount = null,
  textEm1k = null,
  sourceItem = null,
}) {
  const rebasedVlmQ = {
    ...(vlmQ || {}),
    source_page: rebaseSourcePageToOriginal(
      vlmQ?.source_page,
      sourcePageRange,
      slicedPageCount,
    ),
  };
  const normalized = normalizeVlmQuestion(rebasedVlmQ);
  const update = buildRowUpdate(existingRow || null, normalized, {
    modelName,
    keepTypeFromDb: false,
  });
  const pdfFigureAssets = Array.isArray(normalized?.pdf_figure_assets)
    ? normalized.pdf_figure_assets
    : [];

  // VLM 은 "uncertain_fields" 길이가 0 이면 high, 아니면 medium 이라고 자체 보고한다.
  // 워커의 lowConfidenceCount 집계는 숫자 confidence 기준이므로 여기서도 숫자로 환산.
  //   high    → 0.9  (임계치 위)
  //   medium  → reviewConfidenceThreshold - 0.05  (임계치 바로 아래 → review_required 유도)
  //   low     → 0.4
  const uncertainCount = Array.isArray(normalized?.uncertain_fields)
    ? normalized.uncertain_fields.length
    : 0;
  const declaredConf = compact(normalized?.vlm_confidence || '');
  let confidence =
    declaredConf === 'low'
      ? 0.4
      : uncertainCount > 0 || declaredConf === 'medium'
        ? Math.max(0, Number(reviewConfidenceThreshold || 0.6) - 0.05)
        : 0.9;

  const updateFlags = Array.isArray(update?.flags) ? update.flags : [];
  const flags = Array.from(
    new Set([
      ...(Array.isArray(normalized?.flags) ? normalized.flags : []),
      ...updateFlags,
    ]),
  ).filter(
    (flag) => flag !== 'contains_figure' || updateFlags.includes('contains_figure'),
  );
  if (flags.includes('objective_multi_answer_incomplete_suspected')) {
    confidence = Math.min(
      confidence,
      Math.max(0, Number(reviewConfidenceThreshold || 0.6) - 0.05),
    );
  }
  const sourcePage = Number.isFinite(Number(normalized?.source_page))
    ? Number(normalized.source_page)
    : null;

  return {
    question_number: String(normalized?.question_number ?? '').trim(),
    source_page: sourcePage,
    source_order: sourceOrder,
    question_type: update.question_type,
    stem: update.stem,
    choices: Array.isArray(normalized?.choices) ? normalized.choices : [],
    figure_refs: update.figure_refs,
    equations: [], // VLM 경로는 수식 token/raw 분리 안 함 (stem 안에 LaTeX 로 그대로 표기)
    source_anchors: [],
    confidence,
    flags,
    is_checked: false,
    is_published: existingRow?.is_published !== false,
    reviewed_by: null,
    reviewed_at: null,
    reviewer_notes: '',
    allow_objective: update.allow_objective,
    allow_subjective: update.allow_subjective,
    objective_choices: update.objective_choices,
    objective_answer_key: update.objective_answer_key,
    subjective_answer: update.subjective_answer,
    objective_generated: update.objective_generated,
    meta: {
      ...(update.meta || {}),
      ...(pdfFigureAssets.length > 0
        ? {
            figure_assets: pdfFigureAssets,
            figure_layout: buildPdfFigureLayout(pdfFigureAssets, {
              em1k: textEm1k,
              positions: Array.isArray(normalized?.pdf_figure_positions) ? normalized.pdf_figure_positions : [],
              region1k: normalized?.pdf_figure_region_1k || null,
              stem: update.stem,
            }),
            figure_review_required: false,
            figure_last_generated_at: new Date().toISOString(),
            figure_crop_source: 'textbook_pdf_crop',
          }
        : {}),
      ...(textbookScope ? { textbook_scope: textbookScope } : {}),
      ...(vlmQ?.textbook_difficulty_label
        ? { textbook_difficulty_label: compact(vlmQ.textbook_difficulty_label) }
        : {}),
      ...(vlmQ?.textbook_crop_page ? { textbook_crop_page: vlmQ.textbook_crop_page } : {}),
      ...(vlmQ?.mock_exam_item ? { mock_exam_item: vlmQ.mock_exam_item } : {}),
      // 시험지 PDF 에서 찾은 문항 영역. 검수가 이 좌표로 원본을 그린다.
      ...(sourceItem
        ? {
            source_item: {
              raw_page: sourceItem.rawPage,
              region_1k: sourceItem.region1k,
              source: 'vlm_page_regions',
              detected_at: new Date().toISOString(),
            },
          }
        : {}),
    },
  };
}

function emptyVlmExtraction({ model, pdfInputs, originalPdfBuffer }) {
  return {
    built: {
      questions: [],
      stats: {
        circledChoices: 0,
        viewBlocks: 0,
        figureLines: 0,
        mockMarkers: 0,
        csatMarkers: 0,
        equationRefs: 0,
        questionCount: 0,
        sourceLineCount: 0,
        segmentedLineCount: 0,
        answerHintCount: 0,
        lowConfidenceCount: 0,
        examProfile: '',
      },
    },
    parsed: { hints: { scoreHeaderCount: 0, previewLineCount: 0 } },
    meta: {
      engine: 'vlm',
      model,
      documentMeta: null,
      pdfInput: {
        originalBytes: originalPdfBuffer.length,
        sentBytes: 0,
        originalPageCount: pdfInputs.originalPageCount,
        sentPageCount: 0,
        pageRange: pdfInputs.fullPageRange,
        chunked: false,
        chunkCount: 0,
        chunks: [],
        preservesOriginalPages: true,
      },
      usage: null,
      elapsedMs: 0,
      finishReason: '',
    },
  };
}

// processOneJob 이 호출하는 메인 엔트리.
// 반환 shape 은 HWPX 경로의 buildQuestionRows 결과 + parsed.hints 를 흉내 낸다.
export async function runVlmExtraction({
  job,
  doc,
  supa,
  apiKey,
  model,
  reviewConfidenceThreshold = 0.6,
  timeoutMs = 180000,
  log = null,
}) {
  const pdfBucket = compact(
    doc.source_pdf_storage_bucket || doc.source_storage_bucket || 'problem-documents',
  );
  const pdfPath = compact(doc.source_pdf_storage_path);
  if (!pdfPath) {
    throw new Error('vlm_pdf_path_empty');
  }

  // 편집 제한만 걸린 PDF 는 쪽을 잘라 낼 수 없어, 추출에는 풀어 낸 사본을 쓴다(원본 파일은 그대로).
  const originalPdfBuffer = await unlockPdfBuffer(
    await downloadSourcePdf({
      supa,
      bucket: pdfBucket,
      objectPath: pdfPath,
      sha256: doc.source_pdf_sha256,
      sizeBytes: doc.source_pdf_size_bytes,
      log,
    }),
    { log },
  );
  if (!originalPdfBuffer.length) {
    throw new Error('vlm_pdf_buffer_empty');
  }

  const textbookScope =
    doc?.meta?.textbook_scope && typeof doc.meta.textbook_scope === 'object'
      ? doc.meta.textbook_scope
      : null;
  const mockScope = textbookScope ? null : mockScopeOf(doc);
  const pdfInputs = await buildVlmPdfInputs({
    originalPdfBuffer,
    textbookScope,
    mockScope,
  });

  const scopeCropIndex = mockScope
    ? await fetchMockItemIndex({ supa, mockScope, log })
    : await fetchTextbookCropPages({
        supa,
        academyId: job.academy_id,
        textbookScope,
        log,
      });
  const itemScoped = Boolean(textbookScope || mockScope);
  if (
    itemScoped &&
    !(scopeCropIndex.byNumber instanceof Map && scopeCropIndex.byNumber.size > 0)
  ) {
    throw new Error(mockScope ? 'vlm_mock_item_scope_empty' : 'vlm_textbook_crop_scope_empty');
  }
  // 빠진 번호만 읽는 런은 대상 번호(와 같은 세트 번호)가 있는 쪽만 보낸다.
  const onlyNumbers = textbookScope ? textbookOnlyNumbersFromJob(job) : [];
  const onlyKeys = problemNumberKeySet(onlyNumbers);
  const cropIndex = onlyKeys.size > 0
    ? { ...scopeCropIndex, ...narrowCropIndexToNumbers(scopeCropIndex, onlyKeys) }
    : scopeCropIndex;
  const cropPagesByNumber = cropIndex.byNumber instanceof Map
    ? cropIndex.byNumber
    : new Map();
  const setHeaderRanges = Array.isArray(cropIndex.setHeaderRanges)
    ? cropIndex.setHeaderRanges
    : [];
  for (const input of pdfInputs.inputs) {
    input.expectedQuestionNumbers = expectedQuestionNumbersForInput(
      cropPagesByNumber,
      input,
    );
    input.expectedIndependentSetRanges = expectedIndependentSetRangesForInput(
      setHeaderRanges,
      input,
    );
  }
  const extractionInputs = itemScoped
    ? pdfInputs.inputs.filter(
        (input) =>
          Array.isArray(input.expectedQuestionNumbers) &&
          input.expectedQuestionNumbers.length > 0,
      )
    : pdfInputs.inputs;
  if (itemScoped && extractionInputs.length === 0) {
    if (onlyKeys.size > 0) {
      // 대상 번호가 이 문서의 쪽 범위·크롭에 없다. 지울 것도 쓸 것도 없다.
      if (typeof log === 'function') {
        log('vlm_only_numbers_out_of_scope', {
          jobId: job.id,
          documentId: job.document_id,
          onlyQuestionNumbers: onlyNumbers,
        });
      }
      return emptyVlmExtraction({ model, pdfInputs, originalPdfBuffer });
    }
    throw new Error(mockScope ? 'vlm_mock_chunk_scope_empty' : 'vlm_textbook_chunk_scope_empty');
  }
  const sentKeys = new Set();
  for (const input of extractionInputs) {
    for (const number of input.expectedQuestionNumbers || []) {
      sentKeys.add(problemNumberKey(number));
    }
  }
  const sentOnlyNumbers = onlyNumbers.filter((number) => sentKeys.has(problemNumberKey(number)));

  if (typeof log === 'function') {
    log('vlm_call_start', {
      jobId: job.id,
      documentId: job.document_id,
      originalPdfBytes: originalPdfBuffer.length,
      pdfBytes: extractionInputs.reduce((acc, input) => acc + input.buffer.length, 0),
      originalPageCount: pdfInputs.originalPageCount,
      slicedPageCount: extractionInputs.reduce(
        (acc, input) => acc + Number(input.slicedPageCount || 0),
        0,
      ),
      pageRange: pdfInputs.fullPageRange,
      chunked: extractionInputs.length > 1,
      chunks: extractionInputs.map((input) => ({
        chunkIndex: input.chunkIndex,
        totalChunks: input.totalChunks,
        pageRange: input.pageRange,
        slicedPageCount: input.slicedPageCount,
        pdfBytes: input.buffer.length,
        expectedQuestionCount: Array.isArray(input.expectedQuestionNumbers)
          ? input.expectedQuestionNumbers.length
          : 0,
        independentSetRangeCount: Array.isArray(input.expectedIndependentSetRanges)
          ? input.expectedIndependentSetRanges.length
          : 0,
      })),
      ...(onlyNumbers.length > 0 ? { onlyQuestionNumbers: sentOnlyNumbers } : {}),
      model,
    });
  }

  const chunkResults = [];
  const vlmQuestions = [];
  const collectChunkQuestions = (result, usedInput) => {
    chunkResults.push(result);
    const chunkQuestions = Array.isArray(result?.parsedJson?.questions)
      ? result.parsedJson.questions
      : [];
    for (const rawQuestion of chunkQuestions) {
      vlmQuestions.push({
        ...(rawQuestion || {}),
        source_page: rebaseSourcePageToOriginal(
          rawQuestion?.source_page,
          usedInput.pageRange,
          usedInput.slicedPageCount,
        ),
      });
    }
  };
  for (const input of extractionInputs) {
    try {
      collectChunkQuestions(
        await callGeminiChunkWithRetry({ input, model, apiKey, timeoutMs, log }),
        input,
      );
      continue;
    } catch (err) {
      const message = compact(err?.message || err);
      const subInputs =
        message.includes('vlm_missing_expected_questions') &&
        Number(input.slicedPageCount || 1) > 1
          ? await splitChunkInputsByPage({
              originalPdfBuffer,
              input,
              cropPagesByNumber,
              setHeaderRanges,
            })
          : [];
      // 같은 입력으로 재시도해도 같은 곳에서 무너진다. 표가 빽빽한 지면(1-2
      // p180~181 도수분포표)은 한 번에 두 쪽을 받아쓰다 출력이 잘리므로,
      // 청크를 쪽 단위로 쪼개 부담을 줄여 한 번 더 시도한다.
      if (subInputs.length < 2) throw err;
      if (typeof log === 'function') {
        log('vlm_chunk_split_retry', {
          chunkIndex: input.chunkIndex,
          totalChunks: input.totalChunks,
          pageRange: input.pageRange,
          parts: subInputs.length,
          message,
        });
      }
      for (const sub of subInputs) {
        collectChunkQuestions(
          await callGeminiChunkWithRetry({
            input: sub,
            model,
            apiKey,
            timeoutMs,
            log,
          }),
          sub,
        );
      }
    }
  }

  if (vlmQuestions.length === 0) {
    throw new Error('vlm_no_questions_in_response');
  }

  // 기존 pb_questions 를 한 번 조회해 figure_assets / figure_layout / question_uid 보존.
  // 첫 추출 케이스에서는 rows=[] 라 단순히 새 문항을 insert 하게 된다.
  const { data: existingRows, error: existingErr } = await supa
    .from('pb_questions')
    .select('id,question_number,question_uid,meta,question_type,is_published')
    .eq('academy_id', job.academy_id)
    .eq('document_id', job.document_id);
  if (existingErr) {
    throw new Error(`vlm_existing_fetch_failed:${existingErr.message}`);
  }
  const existingByNum = indexExistingByQuestionNumber(existingRows || []);
  const answerSidecars = mockScope
    ? cropIndex.answers || new Map()
    : await fetchTextbookAnswerSidecars({
        supa,
        academyId: job.academy_id,
        textbookScope,
        log,
      });

  // 문항 번호 기준 오름차순으로 source_order 부여. 번호가 비어있는 케이스는 맨 뒤로 밀어낸다.
  const ordered = vlmQuestions.slice().sort((a, b) => {
    const na = Number.parseInt(String(a?.question_number || '').trim(), 10);
    const nb = Number.parseInt(String(b?.question_number || '').trim(), 10);
    if (!Number.isFinite(na) && !Number.isFinite(nb)) return 0;
    if (!Number.isFinite(na)) return 1;
    if (!Number.isFinite(nb)) return -1;
    return na - nb;
  });

  const payloadQuestionsRaw = [];
  const figurePagePngCache = new Map();
  let textEm1k = textbookScope && ordered.some((q) => Array.isArray(q?.figures) && q.figures.length > 0)
    ? await loadTextbookTextEm1k({ supa, academyId: job.academy_id, textbookScope, log })
    : null;
  // 시험지(교재·모의고사 범위가 아닌 PDF): 본문 글자 크기를 PDF 에서 재고, 문항 영역을 쪽 이미지에서 찾는다.
  // 그림 폭(em)과 위치가 원본 지면과 같은 비율로 나오고, 검수가 같은 영역을 원본으로 쓴다. 실패해도 추출은 계속한다.
  let examSourceItems = new Map();
  if (!itemScoped) {
    try {
      const layout = await readExamLayout({
        pdfBuffer: originalPdfBuffer,
        apiKey,
        timeoutMs,
        log,
        questions: ordered.map((q, idx) => ({
          number: problemNumberKey(q?.question_number),
          sourcePage: q?.source_page,
          sourceOrder: idx + 1,
          stem: q?.stem,
          questionType: q?.question_type,
        })),
      });
      textEm1k = layout.textEm1k;
      examSourceItems = layout.regions;
    } catch (err) {
      if (typeof log === 'function') {
        log('vlm_exam_layout_failed', { documentId: job.document_id, message: compact(err?.message || err) });
      }
    }
  }
  for (let idx = 0; idx < ordered.length; idx += 1) {
    const vlmQ = ordered[idx];
    const qKey = problemNumberKey(vlmQ?.question_number);
    const existingRow = qKey ? existingByNum.get(qKey) || null : null;
    let enrichedVlmQ = qKey
      ? applyTextbookAnswerSidecar(vlmQ, answerSidecars.get(qKey))
      : vlmQ;
    const cropPage = qKey ? cropPagesByNumber.get(qKey) : null;
    if (cropPage?.mockItemId) {
      enrichedVlmQ = {
        ...(enrichedVlmQ || {}),
        source_page: cropPage.rawPage,
        mock_exam_item: {
          item_id: cropPage.mockItemId,
          exam_id: mockScope.exam_id,
          section: mockScope.section,
          raw_page: cropPage.rawPage,
        },
      };
    } else if (cropPage?.rawPage) {
      enrichedVlmQ = {
        ...(enrichedVlmQ || {}),
        source_page: cropPage.displayPage || cropPage.rawPage,
        textbook_crop_page: {
          crop_id: cropPage.cropId,
          raw_page: cropPage.rawPage,
          display_page: cropPage.displayPage,
          ...(cropPage.problemLabel
            ? { difficulty_label: cropPage.problemLabel, label: cropPage.problemLabel }
            : {}),
          ...(cropPage.contentGroup?.kind
            ? { content_group: cropPage.contentGroup }
            : {}),
          source: 'textbook_problem_crops',
        },
        ...(cropPage.problemLabel
          ? { textbook_difficulty_label: cropPage.problemLabel }
          : {}),
        ...(cropPage.contentGroup?.kind
          ? { textbook_content_group: cropPage.contentGroup }
          : {}),
      };
    }
    const examSourceItem = qKey ? examSourceItems.get(qKey) || null : null;
    enrichedVlmQ = await attachPdfFigureAssets({
      supa,
      pdfBuffer: originalPdfBuffer,
      job,
      doc,
      vlmQ: enrichedVlmQ,
      cropPage: cropPage || examFigurePlacementPage(enrichedVlmQ, examSourceItem),
      pagePngCache: figurePagePngCache,
      log,
    });
    const payload = toPayloadQuestion({
      vlmQ: enrichedVlmQ,
      existingRow,
      sourceOrder: idx + 1,
      modelName: model,
      reviewConfidenceThreshold,
      textbookScope,
      sourcePageRange: null,
      slicedPageCount: null,
      textEm1k,
      sourceItem: examSourceItem,
    });
    payloadQuestionsRaw.push(payload);
  }
  const normalizedQuestions = normalizeIndependentSetPayloadQuestions(
    payloadQuestionsRaw,
    textbookScope,
    setHeaderRanges,
  );
  // 세트 정리에 쓴 형제 번호는 여기서 뺀다. 이미 본문이 있는 문항이다.
  const payloadQuestions = onlyKeys.size > 0
    ? keepQuestionsWithNumberKeys(normalizedQuestions, onlyKeys)
    : normalizedQuestions;
  const lowConfidenceCount = payloadQuestions.filter(
    (q) => Number(q.confidence || 0) < Number(reviewConfidenceThreshold || 0.6),
  ).length;

  const stats = {
    circledChoices: payloadQuestions.filter(
      (q) => q.question_type === '객관식' && (q.objective_choices || []).length > 0,
    ).length,
    viewBlocks: payloadQuestions.filter((q) =>
      /\[보기시작\]/.test(String(q.stem || '')),
    ).length,
    figureLines: payloadQuestions.reduce(
      (acc, q) =>
        acc + (String(q.stem || '').match(/\[그림\]/g) || []).length,
      0,
    ),
    mockMarkers: 0,
    csatMarkers: 0,
    equationRefs: 0,
    questionCount: payloadQuestions.length,
    sourceLineCount: 0,
    segmentedLineCount: 0,
    answerHintCount: 0,
    lowConfidenceCount,
    examProfile: '',
  };

  return {
    built: { questions: payloadQuestions, stats },
    parsed: { hints: { scoreHeaderCount: 0, previewLineCount: 0 } },
    meta: {
      engine: 'vlm',
      model,
      documentMeta: mergeVlmDocumentMeta(
        chunkResults,
        payloadQuestions.length,
        extractionInputs.reduce(
          (acc, input) => acc + Number(input.slicedPageCount || 0),
          0,
        ),
      ),
      pdfInput: {
        originalBytes: originalPdfBuffer.length,
        sentBytes: extractionInputs.reduce((acc, input) => acc + input.buffer.length, 0),
        originalPageCount: pdfInputs.originalPageCount,
        sentPageCount: extractionInputs.reduce(
          (acc, input) => acc + Number(input.slicedPageCount || 0),
          0,
        ),
        pageRange: pdfInputs.fullPageRange,
        chunked: extractionInputs.length > 1,
        chunkCount: extractionInputs.length,
        chunks: extractionInputs.map((input, idx) => ({
          chunkIndex: input.chunkIndex,
          pageRange: input.pageRange,
          sentBytes: input.buffer.length,
          sentPageCount: input.slicedPageCount,
          expectedQuestionCount: Array.isArray(input.expectedQuestionNumbers)
            ? input.expectedQuestionNumbers.length
            : 0,
          questionCount: Array.isArray(chunkResults[idx]?.parsedJson?.questions)
            ? chunkResults[idx].parsedJson.questions.length
            : 0,
          elapsedMs: chunkResults[idx]?.elapsedMs || 0,
          finishReason: chunkResults[idx]?.finishReason || '',
        })),
        preservesOriginalPages: true,
      },
      usage: mergeUsageMetadata(chunkResults.map((result) => result?.usageMetadata)),
      elapsedMs: chunkResults.reduce((acc, result) => acc + Number(result?.elapsedMs || 0), 0),
      finishReason: chunkResults.map((result) => result?.finishReason || '').filter(Boolean).join(','),
    },
  };
}

export {
  alignUniquePrefixedQuestionNumbers,
  mergeRecoveredExpectedQuestions,
  expectedQuestionNumbersForInput,
  fetchTextbookAnswerSidecars,
  fetchTextbookCropPages,
  normalizeIndependentSetPayloadQuestions,
  normalizedTextbookSubIndex,
  selectExpectedQuestions,
};
