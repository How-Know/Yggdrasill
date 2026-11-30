import { type AuthContext, errorResponse, jsonResponse, safetyIdentifier } from '../_shared/ai/auth.ts';
import { getBudgetStatus } from '../_shared/ai/budget.ts';
import { estimateCostUsd, modelFor, reasoningFor, thinkWallClockMs } from '../_shared/ai/config.ts';
import { createAiProvider } from '../_shared/ai/provider.ts';
import { type AiContentPart, finalText } from '../_shared/ai/types.ts';
import { recordAiRun } from '../_shared/ai/usage.ts';
import {
  cleanSolutionTranscribedText,
  changesFigureLabel,
  figureMarkerCount,
  foldCommonStemIntoStem,
  isDataFixableSymptom,
  isDependentSetItem,
  isFillInBlankProblem,
  mathDelimiterInsensitive,
  normalizeProposedChoices,
  parseProblems,
  parseReviewImages,
  sameRenderedMath,
  sanitizeProblemMarkup,
  SOLUTION_LOGIC_REASON,
  SOLUTION_TEXT_MAX_CHARS,
  solutionLinesToParagraphs,
  sourceCorrectionInput,
  stripCommonStem,
  stripGuidedSolution,
  stripScoreMarks,
  TEXTBOOK_REVIEW_PROMPT_VERSION,
  withoutDependentSetCommonStem,
} from './textbook_problem_review.ts';
import { uuidOrNull } from './validate.ts';

type Rec = Record<string, unknown>;

// ── 그림 배치 계산(순수 함수) ─────────────────────────────────────────────

/** V2 본문 줄 간격(em). 원본의 줄 간격도 비슷하다고 보고 본문 글줄 묶음 높이에서 글자 크기를 잰다. */
export const LINE_PITCH_EM = 1.7;
const GLYPH_EM = 1.0;
const MIN_WIDTH_EM = 4;
// 가장 좁은 양식(과제형 한 단) 폭. Manager kCardColumnWidthEm 과 같다.
const MAX_WIDTH_EM = 22;

export type FigurePlacement = 'right_of_text' | 'left_of_text' | 'below_text' | 'inline';
export type FigureAlign = 'left' | 'center' | 'right';
export type FigureV2State = 'ok' | 'missing' | 'cut' | 'dirty' | 'size' | 'position' | 'unknown';

export interface FigureMeasure {
  /** 원본 이미지 기준 [ymin, xmin, ymax, xmax] 0..1000 */
  bbox: [number, number, number, number];
  placement: FigurePlacement;
  align: FigureAlign;
  v2State: FigureV2State;
  /** 칸 안에 그림이 있는 표 전체를 그림 하나로 잰 항목 */
  wholeTable?: boolean;
}

export function normalizeBox(v: unknown): [number, number, number, number] | null {
  if (!Array.isArray(v) || v.length !== 4) return null;
  const n = v.map((x) => Number(x));
  if (n.some((x) => !Number.isFinite(x))) return null;
  const [ymin, xmin, ymax, xmax] = n.map((x) => Math.max(0, Math.min(1000, Math.round(x))));
  if (ymax - ymin < 5 || xmax - xmin < 5) return null;
  return [ymin, xmin, ymax, xmax];
}

export function parseFigureMeasures(v: unknown): FigureMeasure[] {
  const out: FigureMeasure[] = [];
  for (const f of Array.isArray(v) ? v : []) {
    if (!f || typeof f !== 'object') continue;
    const r = f as Rec;
    const bbox = normalizeBox(r.bbox_1k);
    if (!bbox) continue;
    const placement = ['right_of_text', 'left_of_text', 'below_text', 'inline'].includes(String(r.placement))
      ? r.placement as FigurePlacement
      : 'below_text';
    const align = ['left', 'center', 'right'].includes(String(r.align)) ? r.align as FigureAlign : 'center';
    const v2State = ['ok', 'missing', 'cut', 'dirty', 'size', 'position'].includes(String(r.v2_state))
      ? r.v2_state as FigureV2State
      : 'unknown';
    out.push({ bbox, placement, align, v2State, ...(r.whole_table === true ? { wholeTable: true } : {}) });
  }
  return out;
}

/**
 * 원본 이미지에서 본문 글자 1em 의 픽셀 크기. 연속한 본문 글줄 묶음(상자 높이, 줄 수)으로 잰다:
 * 높이 = (줄 수 - 1) × 줄 간격 + 글자 높이(1em).
 */
export function emPxFromTextSample(sample: unknown, imageHeightPx: number): number | null {
  if (!sample || typeof sample !== 'object' || !(imageHeightPx > 0)) return null;
  const r = sample as Rec;
  const box = normalizeBox(r.bbox_1k);
  const lines = Math.round(Number(r.lines));
  if (!box || !Number.isFinite(lines) || lines < 1 || lines > 30) return null;
  const hPx = ((box[2] - box[0]) / 1000) * imageHeightPx;
  const em = hPx / ((lines - 1) * LINE_PITCH_EM + GLYPH_EM);
  return em >= 4 ? em : null;
}

/** 원본 배치 → V2 figure_layout 항목(widthEm·position·anchor). 글자 크기를 못 쟀으면 기존 폭을 쓴다. */
export function figureLayoutItem(
  m: FigureMeasure,
  emPx: number | null,
  imageWidthPx: number,
  fallbackWidthEm: number,
): { widthEm: number; position: string; anchor: string; offsetXEm: number; offsetYEm: number } {
  // 'inline'(글줄 안에 낀 작은 그림)은 엔진의 글 줄 안 배치(inline-text)로 보낸다. 그 크기는 heightEm 이 정한다.
  const position = m.placement === 'right_of_text'
    ? 'inline-right'
    : m.placement === 'left_of_text'
    ? 'inline-left'
    : m.placement === 'inline'
    ? 'inline-text'
    : 'below-stem';
  const anchor = m.placement === 'right_of_text' ? 'right' : m.placement === 'left_of_text' ? 'left' : m.align;
  let widthEm = fallbackWidthEm;
  if (emPx && imageWidthPx > 0) {
    widthEm = (((m.bbox[3] - m.bbox[1]) / 1000) * imageWidthPx) / emPx;
  }
  widthEm = Math.round(Math.max(MIN_WIDTH_EM, Math.min(MAX_WIDTH_EM, widthEm)) * 2) / 2;
  return { widthEm, position, anchor, offsetXEm: 0, offsetYEm: 0 };
}

/** 글 줄 안 그림의 높이(em). 원본에서 잰 높이를 쓰고(1~4em), 글자 크기를 못 쟀으면 1.6em. */
export function inlineFigureHeightEm(m: { bbox: number[] }, emPx: number | null, imageHeightPx: number): number {
  if (!emPx || !(imageHeightPx > 0)) return 1.6;
  const h = (((m.bbox[2] - m.bbox[0]) / 1000) * imageHeightPx) / emPx;
  return Math.round(Math.max(1, Math.min(4, h)) * 10) / 10;
}

/** 렌더러(hydrateFiguresForXeLatex)와 같은 규칙: figure_index 별로 approved 우선 · 최신 우선 하나만, figure_index 순. */
export function orderedFigureAssets(assets: unknown): Rec[] {
  const byIdx = new Map<number, Rec>();
  for (const a of Array.isArray(assets) ? assets : []) {
    if (!a || typeof a !== 'object') continue;
    const r = a as Rec;
    const idx = Number.parseInt(String(r.figure_index ?? ''), 10);
    if (!Number.isFinite(idx) || idx <= 0) continue;
    const prev = byIdx.get(idx);
    if (!prev) {
      byIdx.set(idx, r);
      continue;
    }
    const pa = prev.approved === true ? 1 : 0;
    const ca = r.approved === true ? 1 : 0;
    if (ca > pa || (ca === pa && String(r.created_at ?? '') > String(prev.created_at ?? ''))) byIdx.set(idx, r);
  }
  return [...byIdx.entries()].sort((x, y) => x[0] - y[0]).map(([, r]) => r);
}

export interface FigureCropRequest {
  figure_index: number;
  /** 원본 이미지 기준 [ymin, xmin, ymax, xmax] 0..1000 */
  bbox_1k: number[];
  reason: 'missing' | 'cut';
  /** 'set_header' 면 bbox_1k 는 세트 머리 원본 이미지 기준이다(공통 발문 그림). */
  source?: 'set_header';
}

export interface FigureProposal {
  /** bogiColumns: 2 면 엔진이 보기 상자를 2단으로 짠다(원본 보기에서 그림이 좌우로 나란할 때). */
  layout: { version: number; items: Rec[]; groups: unknown[]; bogiColumns?: number };
  crops: FigureCropRequest[];
}

/**
 * 보기 상자 안 그림이 원본에서 좌우로 나란하면 2(보기 2단), 아니면 null.
 * 본문의 그림이 모두 보기 안에 있고 둘 이상이며, 읽는 순서로 이웃한 두 그림이 같은 높이에 좌우로 놓였을 때만 2 다.
 */
export function bogiFigureColumns(stem: string, measures: Array<{ bbox: number[] }>): 2 | null {
  const box = /\[보기시작\]([\s\S]*?)\[보기끝\]/.exec(stem);
  if (!box) return null;
  const inBox = figureMarkerCount(box[1]);
  if (inBox < 2 || inBox !== figureMarkerCount(stem) || measures.length < inBox) return null;
  for (let i = 1; i < measures.length; i += 1) {
    const a = measures[i - 1].bbox;
    const b = measures[i].bbox;
    const overlap = Math.min(a[2], b[2]) - Math.max(a[0], b[0]);
    const minHeight = Math.min(a[2] - a[0], b[2] - b[0]);
    if (minHeight > 0 && overlap >= minHeight * 0.5 && b[1] >= a[3] - 10) return 2;
  }
  return null;
}

/**
 * 원본에서 잰 그림들(읽는 순서)을 문제은행 그림 자산(figure_index 순)에 차례로 짝지어 figure_layout 을 만든다.
 * 자산이 모자라면 새 figure_index 로, V2 에서 없거나 잘린 그림은 같은 figure_index 로 원본에서 다시 잘라 등록하도록 crops 에 남긴다.
 */
export function buildFigureProposal(args: {
  measures: FigureMeasure[];
  emPx: number | null;
  imageWidthPx: number;
  /** 글 줄 안 그림의 높이를 재는 데 쓴다. 없으면 기본 높이. */
  imageHeightPx?: number;
  assets: unknown;
  currentLayout: unknown;
}): FigureProposal | null {
  const { measures, emPx, imageWidthPx } = args;
  const ordered = orderedFigureAssets(args.assets);
  if (measures.length === 0 && ordered.length === 0) return null;
  const maxIdx = ordered.reduce((m, a) => Math.max(m, Number.parseInt(String(a.figure_index), 10) || 0), 0);
  const cur = args.currentLayout && typeof args.currentLayout === 'object' ? args.currentLayout as Rec : {};
  const curItems = (Array.isArray(cur.items) ? cur.items : []).filter((x): x is Rec => !!x && typeof x === 'object');
  const curByKey = new Map(curItems.map((it) => [String(it.assetKey ?? ''), it]));
  const items: Rec[] = [];
  const crops: FigureCropRequest[] = [];
  const used = new Set<string>();
  const measureByKey = new Map<string, FigureMeasure>();
  let extra = 0;
  if (measures.length === 0) {
    ordered.forEach((asset, i) => {
      const idx = Number.parseInt(String(asset.figure_index), 10);
      const key = `idx:${idx}`;
      const prev = curByKey.get(key) ?? curByKey.get(`ord:${i + 1}`);
      const prevWidth = Number(prev?.widthEm);
      const prevHeight = Number(prev?.heightEm);
      items.push({
        assetKey: key,
        widthEm: Number.isFinite(prevWidth) && prevWidth > 0 ? prevWidth : 16,
        position: typeof prev?.position === 'string' && prev.position ? prev.position : 'below-stem',
        anchor: typeof prev?.anchor === 'string' && prev.anchor ? prev.anchor : 'center',
        offsetXEm: Number(prev?.offsetXEm) || 0,
        offsetYEm: Number(prev?.offsetYEm) || 0,
        heightEm: Number.isFinite(prevHeight) && prevHeight > 0 ? prevHeight : 1.6,
      });
      used.add(key);
    });
  } else {
    measures.forEach((m, i) => {
      const asset = ordered[i];
      const idx = asset ? Number.parseInt(String(asset.figure_index), 10) : maxIdx + (++extra);
      const key = `idx:${idx}`;
      const prev = curByKey.get(key) ?? curByKey.get(`ord:${i + 1}`);
      const prevWidth = Number(prev?.widthEm);
      const colFallback = Math.round(Math.max(MIN_WIDTH_EM, Math.min(MAX_WIDTH_EM, ((m.bbox[3] - m.bbox[1]) / 1000) * 26)) * 2) / 2;
      const item = figureLayoutItem(m, emPx, imageWidthPx, Number.isFinite(prevWidth) && prevWidth > 0 ? prevWidth : colFallback);
      // 시험지 PDF 에서 읽은 자리로 선지 아래에 둔 그림(모의고사 정합성 점검)은 그대로 둔다.
      // AI 가 재는 배치에는 '선지 아래'가 없어 '글 아래'로 재지고, 그대로 쓰면 본문 아래로 돌아간다.
      if (prev?.position === 'below-choices' && item.position === 'below-stem') item.position = 'below-choices';
      const prevHeight = Number(prev?.heightEm);
      const heightEm = item.position === 'inline-text' && prev?.position !== 'inline-text'
        ? inlineFigureHeightEm(m, emPx, args.imageHeightPx ?? 0)
        : Number.isFinite(prevHeight) && prevHeight > 0
        ? prevHeight
        : 1.6;
      items.push({ assetKey: key, ...item, heightEm });
      used.add(key);
      measureByKey.set(key, m);
      if (!asset) crops.push({ figure_index: idx, bbox_1k: [...m.bbox], reason: 'missing' });
      else if (m.v2State === 'cut' || m.v2State === 'dirty' || m.v2State === 'missing') crops.push({ figure_index: idx, bbox_1k: [...m.bbox], reason: 'cut' });
    });
  }
  for (const it of curItems) {
    const k = String(it.assetKey ?? '');
    if (k && !used.has(k)) items.push(it);
  }
  const groups = (Array.isArray(cur.groups) ? cur.groups : []).filter((g) => horizontalGroupMatchesSource(g, measureByKey));
  return {
    layout: { version: 1, items, groups },
    crops,
  };
}

/**
 * 그림이 공통 발문에만 있는 세트 문항은 개별 문항 원본에서 그림을 잴 수 없으므로,
 * 세트 머리 원본에서 본 그림 자리(공통 지시문 글 기준)로 그림 배치의 위치·정렬만 바꾼다.
 */
export function applyCommonFigurePlacement(
  proposal: FigureProposal | null,
  placement: unknown,
  { commonStem, stem, measured }: { commonStem: string; stem: string; measured: boolean },
): FigureProposal | null {
  if (!proposal || measured) return proposal;
  if (!['right_of_text', 'left_of_text', 'below_text'].includes(String(placement))) return proposal;
  if (figureMarkerCount(commonStem) === 0 || figureMarkerCount(stem) > 0) return proposal;
  const position = placement === 'right_of_text' ? 'inline-right' : placement === 'left_of_text' ? 'inline-left' : 'below-stem';
  const anchor = placement === 'right_of_text' ? 'right' : placement === 'left_of_text' ? 'left' : 'center';
  return {
    ...proposal,
    layout: { ...proposal.layout, items: proposal.layout.items.map((it) => ({ ...it, position, anchor })) },
  };
}

/**
 * 세트 머리 원본에 그림이 있는데 공통 발문과 이 문항 본문 어디에도 그림 자리가 없고 이 문항이 그림을 가졌으면,
 * 그 그림은 세트 공통 그림이다. 공통 발문 끝에 그림 자리를 붙인 공통 발문을 돌려준다(반영 시 그림이 공통 그림으로 퍼진다).
 */
export function commonStemWithFigureMarker(
  { commonStem, stem, placement, assets }: { commonStem: string; stem: string; placement: unknown; assets: unknown },
): string | null {
  if (!commonStem.trim()) return null;
  if (!['right_of_text', 'left_of_text', 'below_text'].includes(String(placement))) return null;
  if (figureMarkerCount(commonStem) > 0 || figureMarkerCount(stem) > 0) return null;
  if (orderedFigureAssets(assets).length === 0) return null;
  return `${commonStem.trimEnd()}[문단][그림]`;
}

/**
 * 수정 단계가 원본에서 문항 그림이 아니라고 본 V2 그림 순서(1부터)를 그림 번호(figure_index)로 바꾼다.
 * 빼고 남는 그림이 본문 그림 자리보다 적어지면 자리만 남으므로 제안하지 않는다. 사장님이 확인하고 뺀다.
 */
export function figureRemovalIndexes(ordinals: unknown, assets: unknown, stem: string): number[] {
  const ordered = orderedFigureAssets(assets);
  const out: number[] = [];
  for (const o of Array.isArray(ordinals) ? ordinals : []) {
    const a = ordered[Math.round(Number(o)) - 1];
    const idx = a ? Number.parseInt(String(a.figure_index), 10) : NaN;
    if (Number.isFinite(idx) && !out.includes(idx)) out.push(idx);
  }
  if (out.length === 0 || figureMarkerCount(stem) > ordered.length - out.length) return [];
  return out;
}

const FIGURE_THEN_BLANK_RE = /^\s*(?:\[그림\]|\[도형\]|\[도표\])\s*(?:\[문단\]\s*)*\(\s*(?:\[공백:\d+\]|\s)*\)\s*$/;

/**
 * 본문이 "그림 + 바로 아래 답란 괄호"뿐인 문항은 그림을 왼쪽에 둬 답란과 붙인다.
 * 한 줄에 문항이 나란히 있는 원본에서는 오른쪽 칸 문항의 그림이 이미지 전체 기준 "오른쪽"으로 재지기 때문이다.
 */
export function anchorFigureWithBlank(proposal: FigureProposal | null, stem: string): FigureProposal | null {
  if (!proposal || !FIGURE_THEN_BLANK_RE.test(stem)) return proposal;
  return {
    ...proposal,
    layout: {
      ...proposal.layout,
      items: proposal.layout.items.map((it) => (String(it.position ?? 'below-stem') === 'below-stem' ? { ...it, anchor: 'left' } : it)),
    },
  };
}

/**
 * 공통 발문에만 그림 자리가 있는데 이 문항에 그림 자산이 하나도 없으면(처음 추출 때 세트 머리 그림을 놓친 경우)
 * 세트 머리 원본에서 찾은 그림 상자로 새 그림을 잘라 등록하도록 제안한다. 본문 마커는 붙이지 않는다(공통 발문 몫).
 * 자산이 있어도 V2 의 공통 그림이 잘리거나(cut) 다른 조각이 섞였으면(dirty) 같은 번호로 세트 머리에서 다시 자른다.
 * emPx 는 세트 머리 이미지 픽셀 기준 글자 크기다.
 */
export function commonFigureProposal(args: {
  boxes: unknown;
  placement: unknown;
  state?: unknown;
  commonStem: string;
  stem: string;
  assets: unknown;
  currentLayout: unknown;
  emPx: number | null;
  headerWidthPx: number;
}): FigureProposal | null {
  const recrop = args.state === 'cut' || args.state === 'dirty';
  const existing = orderedFigureAssets(args.assets);
  if (existing.length > 0 && !recrop) return null;
  if (figureMarkerCount(args.commonStem) === 0 || figureMarkerCount(args.stem) > 0) return null;
  const placement = ['right_of_text', 'left_of_text'].includes(String(args.placement))
    ? args.placement as FigurePlacement
    : 'below_text';
  const measures: FigureMeasure[] = [];
  for (const b of Array.isArray(args.boxes) ? args.boxes : []) {
    const bbox = normalizeBox(b && typeof b === 'object' ? (b as Rec).bbox_1k : null);
    if (bbox) measures.push({ bbox, placement, align: 'center', v2State: existing.length > 0 ? 'cut' : 'missing' });
  }
  if (measures.length === 0) return null;
  const p = buildFigureProposal({
    measures,
    emPx: args.emPx,
    imageWidthPx: args.headerWidthPx,
    assets: existing,
    currentLayout: args.currentLayout,
  });
  if (!p) return null;
  return { ...p, crops: p.crops.map((c) => ({ ...c, source: 'set_header' as const })) };
}

/** 문항 원본에서 잰 1em 픽셀을 세트 머리 이미지 픽셀로 옮긴다(두 이미지의 쪽 좌표 폭 대비 픽셀 폭이 다르다). */
export function emPxForHeader(args: {
  emPx: number | null;
  originalWidthPx: number;
  originalRegion1k: number[] | null;
  headerWidthPx: number;
  headerRegion1k: number[] | null;
}): number | null {
  const { emPx, originalRegion1k: o, headerRegion1k: h } = args;
  if (!emPx || !o || !h || !(args.originalWidthPx > 0) || !(args.headerWidthPx > 0)) return null;
  const ow = o[3] - o[1];
  const hw = h[3] - h[1];
  if (!(ow > 0) || !(hw > 0)) return null;
  return emPx * (args.headerWidthPx / hw) / (args.originalWidthPx / ow);
}

/**
 * 가로 묶음은 원본에서 잰 멤버 그림들이 같은 높이대(세로 범위가 겹침)에 있을 때만 유지한다.
 * 원본에서 위아래로 떨어진 그림(1) 아래 그림, 2) 아래 그림)을 한 줄에 묶으면 소문항 대응이 깨진다.
 * 멤버를 다 재지 못했으면 판단할 근거가 없으므로 그대로 둔다.
 */
export function horizontalGroupMatchesSource(group: unknown, measureByKey: Map<string, FigureMeasure>): boolean {
  if (!group || typeof group !== 'object') return false;
  const g = group as Rec;
  if (String(g.type ?? 'horizontal') !== 'horizontal') return true;
  const members = Array.isArray(g.members) ? g.members.map(String) : [];
  const boxes = members.map((k) => measureByKey.get(k)?.bbox);
  if (members.length < 2 || boxes.some((b) => !b)) return true;
  const top = Math.max(...boxes.map((b) => b![0]));
  const bottom = Math.min(...boxes.map((b) => b![2]));
  return bottom > top;
}

export interface NormalizedTextFix {
  stem: string | null;
  commonStem: string | null;
  choices: Array<{ label: string; text: string }> | null;
  textSame: boolean;
}

/**
 * 모델이 낸 본문·공통 발문·선지 수정안을 정리한다.
 * - 모델이 text_matches_original=true 를 찍었어도 실제 corrected_* 를 적었으면 그 값을 그대로 쓴다.
 * - 공통 발문이 비어 있던 세트 문항도 세트 머리에서 읽은 corrected_common_stem 을 받는다.
 * - 개별 발문에 공통 지시문이 또 들어갔으면 떼어 내고, 떼어낸 뒤에도 바뀌었을 때만 stem 을 남긴다.
 */
/** 점 이름을 \text{} 로 감쌌는지와 공백만 다른 글은 같은 글로 본다(인쇄본으로 되돌리는 수정안을 가려낼 때 쓴다). */
function printedTextKey(text: unknown): string {
  return mathDelimiterInsensitive(String(text ?? '').replace(/\\(?:text|mathrm)\s*\{([A-Za-z0-9']*)\}/g, '$1'))
    .replace(/\s+/g, '');
}

/**
 * 운영자가 "원본 오류 교정"으로 표시한 문항에서, 본문·선지를 교정 전(인쇄된) 글로 되돌리는 수정안을 버린다.
 * 인쇄본과 다른 글로 고치는 수정안(고치지 않은 부분의 오타 등)은 그대로 둔다.
 */
export function dropPrintedRevert(fix: NormalizedTextFix, sourceCorrection: unknown): NormalizedTextFix & { reverted: boolean } {
  if (!sourceCorrection || typeof sourceCorrection !== 'object' || Array.isArray(sourceCorrection)) {
    return { ...fix, reverted: false };
  }
  const sc = sourceCorrection as Rec;
  const choiceKey = (arr: unknown) =>
    (Array.isArray(arr) ? arr : [])
      .map((c) => printedTextKey(c && typeof c === 'object' ? (c as Rec).text ?? '' : c ?? ''))
      .join('\u0001');
  const stemReverts = !!fix.stem && printedTextKey(fix.stem) === printedTextKey(sc.stem);
  const choicesRevert = !!fix.choices && Array.isArray(sc.choices) && sc.choices.length > 0 &&
    choiceKey(fix.choices) === choiceKey(sc.choices);
  if (!stemReverts && !choicesRevert) return { ...fix, reverted: false };
  const stem = stemReverts ? null : fix.stem;
  const choices = choicesRevert ? null : fix.choices;
  return {
    stem,
    commonStem: fix.commonStem,
    choices,
    textSame: !(stem || fix.commonStem || choices),
    reverted: true,
  };
}

/**
 * 빈칸형 선지(표 모양 선지) 문항의 표 제목. 엔진은 meta.choice_layout='blank_table'(또는 is_blank_choice_question)일 때
 * 선지 글을 쉼표로 나눠 칸에 넣는다. 제목이 2~4개가 아니면 엔진 기본값(3칸)을 따른다. 빈칸형이 아니면 null.
 */
export function blankChoiceLabelsOf(meta: unknown): string[] | null {
  const m = meta && typeof meta === 'object' ? meta as Rec : {};
  if (m.is_blank_choice_question !== true && m.choice_layout !== 'blank_table') return null;
  const labels = (Array.isArray(m.blank_choice_labels) ? m.blank_choice_labels : [])
    .map((x) => String(x ?? '').trim()).filter((x) => x.length > 0);
  return labels.length >= 2 && labels.length <= 4 ? labels : ['(가)', '(나)', '(다)'];
}

/** 지금 표 제목: 반영 대기 값이 있으면 그 값, 없으면 문제은행 값. 빈칸형이 아니면 null. */
export function currentBlankChoiceLabels(meta: unknown, stagedChanges: unknown): string[] | null {
  const base = blankChoiceLabelsOf(meta);
  if (!base) return null;
  const st = stagedChanges && typeof stagedChanges === 'object' ? (stagedChanges as Rec).blank_choice_labels : null;
  const staged = (Array.isArray(st) ? st : []).map((x) => String(x ?? '').trim()).filter((x) => x.length > 0);
  return staged.length >= 2 && staged.length <= 4 ? staged : base;
}

/**
 * 모델이 낸 표 제목 수정안을 정리한다. 제목 수가 지금과 같고(칸 수는 선지 글이 정한다) 화면에 보이는 글이 달라질 때만 낸다.
 */
export function normalizeBlankChoiceLabelsFix(corrected: unknown, current: string[] | null): string[] | null {
  if (!current || !Array.isArray(corrected)) return null;
  const next = corrected.map((x) => String(x ?? '').replace(/\s+/g, ' ').trim());
  if (next.length !== current.length || next.some((x) => x.length === 0 || x.length > 80)) return null;
  const same = next.every((x, i) => mathDelimiterInsensitive(x) === mathDelimiterInsensitive(current[i]));
  return same ? null : next;
}

/**
 * 한 줄짜리 array/tabular 로 쓴 선지 글을 엔진의 빈칸형 형식("칸1, 칸2, 칸3")으로 바꾼다.
 * 칸 수가 맞지 않거나 여러 줄이거나 칸 안에 쉼표가 있으면 null(바꾸지 않는다).
 */
export function blankChoiceTextFromArray(text: string, columnCount: number): string | null {
  const m = /^\$?\s*\\begin\{(array|tabular)\}\s*\{[^}]*\}([\s\S]*?)\\end\{\1\}\s*\$?$/.exec(text.trim());
  if (!m) return null;
  const body = m[2].replace(/\\\\\s*$/, '').trim();
  if (/\\\\|\\hline/.test(body)) return null;
  const cells = body.split('&').map((c) => {
    const t = c.trim();
    const inner = /^\\(?:text|mathrm)\{([^{}]*)\}$/.exec(t);
    return (inner ? inner[1] : t).trim();
  });
  if (cells.length !== columnCount || cells.some((c) => c.length === 0 || c.includes(','))) return null;
  return cells.join(', ');
}

/** 빈칸형 선지 문항의 선지 배열에서 array 로 쓴 글을 쉼표 형식으로 바꾼다. 바뀐 것이 없으면 null. */
export function blankChoicesFromArrays(
  choices: Array<{ label: string; text: string }> | null,
  columnCount: number,
): Array<{ label: string; text: string }> | null {
  if (!choices || columnCount < 2) return null;
  let changed = false;
  const out = choices.map((c) => {
    const t = blankChoiceTextFromArray(c.text, columnCount);
    if (t === null) return c;
    changed = true;
    return { ...c, text: t };
  });
  return changed ? out : null;
}

export function normalizeTextFix(args: {
  textMatchesOriginal: unknown;
  correctedStem: unknown;
  correctedCommonStem: unknown;
  correctedChoices: unknown;
  currentStem: unknown;
  currentCommonStem: unknown;
  currentChoices: unknown;
  /** 빈칸형 선지 문항의 칸 수(표 제목 개수). 있으면 array 로 쓴 선지를 쉼표 형식으로 바꾼다. */
  blankChoiceColumns?: number;
}): NormalizedTextFix {
  const curStem = String(args.currentStem ?? '');
  const curCommon = String(args.currentCommonStem ?? '').trim();
  const sanitizedCurStem = sanitizeProblemMarkup(curStem);
  const rawStem = typeof args.correctedStem === 'string' && args.correctedStem.trim()
    ? sanitizeProblemMarkup(args.correctedStem.trim())
    : (sanitizedCurStem !== curStem ? sanitizedCurStem : null);
  // 상자·보기·표가 들어 있는 글은 그 문항만의 조건이라 공통 발문 수정안으로 받지 않는다.
  const blockRe = /\[(?:박스시작|보기시작|표시작)\]|\\begin\{tabular\}/;
  const rawCommon = typeof args.correctedCommonStem === 'string' && args.correctedCommonStem.trim() &&
      !blockRe.test(args.correctedCommonStem)
    ? sanitizeProblemMarkup(args.correctedCommonStem.trim())
    : null;
  let stem = rawStem && rawStem !== curStem.trim() ? rawStem : null;
  const commonStem = rawCommon && rawCommon !== curCommon ? rawCommon : null;
  const effectiveCommon = commonStem ?? curCommon;
  if (stem && effectiveCommon && !blockRe.test(effectiveCommon)) {
    const stripped = stripCommonStem(effectiveCommon, stem);
    if (stripped !== null) stem = stripped.trim() !== curStem.trim() ? stripped : null;
  } else if (!stem && commonStem) {
    // 공통 발문이 새로 생기거나 바뀌면서 기존 stem 앞머리에 그 지시문이 중복돼 있던 경우 함께 떼어낸다.
    const stripped = stripCommonStem(commonStem, curStem);
    if (stripped !== null && stripped.trim() !== curStem.trim()) stem = stripped;
  }
  const unguided = stripGuidedSolution(stem ?? curStem, { afterCommonStem: !!effectiveCommon?.trim() });
  if (unguided !== (stem ?? curStem).trim()) stem = unguided;
  if (stem && sameRenderedMath(stem, curStem)) stem = null;
  const finalCommon = commonStem && !sameRenderedMath(commonStem, curCommon) ? commonStem : null;
  let proposedChoices = normalizeProposedChoices(args.correctedChoices);
  const blankCols = args.blankChoiceColumns ?? 0;
  if (blankCols >= 2) {
    // 수정안이 없어도 지금 선지가 array 로 저장돼 있으면 쉼표 형식으로 고치는 수정안을 낸다.
    const base = proposedChoices ?? normalizeProposedChoices(args.currentChoices);
    proposedChoices = blankChoicesFromArrays(base, blankCols) ?? proposedChoices;
  }
  const choiceTexts = (arr: unknown) =>
    JSON.stringify(
      (Array.isArray(arr) ? arr : []).map((c) =>
        mathDelimiterInsensitive(String(c && typeof c === 'object' ? (c as Rec).text ?? '' : c ?? ''))
      ),
    );
  const choices = proposedChoices && choiceTexts(proposedChoices) !== choiceTexts(args.currentChoices)
    ? proposedChoices
    : null;
  const hasAny = !!(stem || finalCommon || choices);
  return {
    stem,
    commonStem: finalCommon,
    choices,
    textSame: !hasAny && args.textMatchesOriginal === true,
  };
}

/** 그림 자리가 모자라면 본문 끝에 [그림] 마커를 붙인다(렌더러는 마커 순서대로 그림을 놓는다). */
export function ensureFigureMarkers(stem: string, figureCount: number): string {
  const missing = figureCount - figureMarkerCount(stem);
  if (missing <= 0) return stem;
  return `${stem.replace(/\s+$/, '')}${'\n[그림]'.repeat(missing)}`;
}

/** 핀셋 결과를 반영 대기 값(textbook_review_stage_changes 의 p_patch)으로 만든다. 빈 값은 넣지 않는다. */
export function pincettePatch(v: {
  stem: string | null;
  commonStem: string | null;
  choices: unknown;
  figureLayout: unknown;
  answer: string | null;
  solutionTranscribed: string | null;
  solutionAnswer: string | null;
}): Rec {
  const patch: Rec = {};
  if (v.stem) patch.stem = v.stem;
  if (v.commonStem) patch.common_stem = v.commonStem;
  if (Array.isArray(v.choices) && v.choices.length > 0) patch.choices = v.choices;
  if (v.figureLayout && typeof v.figureLayout === 'object') patch.figure_layout = v.figureLayout;
  if (v.answer) patch.answer = v.answer;
  if (v.solutionTranscribed) patch.solution_transcribed = v.solutionTranscribed;
  if (v.solutionAnswer) patch.solution_answer = v.solutionAnswer;
  return patch;
}

/** 반영 대기의 그림 자산을 사장님이 넣었는가(직접 올린 그림 등). */
export function ownerStagedFigures(staged: unknown): boolean {
  if (!staged || typeof staged !== 'object') return false;
  const s = staged as Rec;
  const sources = s.sources && typeof s.sources === 'object' ? s.sources as Rec : {};
  return Array.isArray(s.figure_assets) && sources.figure_assets === 'owner';
}

/** 본문의 그림 자리가 보기 상자([보기시작]~[보기끝]) 또는 박스 안에 하나뿐인가. */
export function singleFigureInsideBox(stem: unknown): boolean {
  const s = String(stem ?? '');
  if (figureMarkerCount(s) !== 1) return false;
  return /\[(보기|박스)시작\](?:(?!\[\1끝\])[\s\S])*\[그림\](?:(?!\[\1시작\])[\s\S])*\[\1끝\]/.test(s);
}

/** 원본 이미지 기준 상자를 쪽 기준(0..1000)으로 옮긴다. region 은 원본 이미지가 차지한 쪽 영역 [ymin, xmin, ymax, xmax]. */
function boxToPage(region: number[], box: number[]): number[] {
  const h = region[2] - region[0];
  const w = region[3] - region[1];
  return [
    region[0] + (box[0] / 1000) * h,
    region[1] + (box[1] / 1000) * w,
    region[0] + (box[2] / 1000) * h,
    region[1] + (box[3] / 1000) * w,
  ];
}

const BOX_UNION_PAD_1K = 20;

/**
 * 보기 상자 안에 그림 자리가 하나뿐인데 AI 가 도형을 여러 개로 나눠 쟀으면, 나누지 않고 전부를 감싸는 그림 하나로 합친다
 * (2026-11-17 사장님 결정: 보기 상자 안 그림은 통째로 한 장).
 * 이미 있는 그림이 그 영역을 거의 그대로 담고 있으면 다시 자르지 않는다(v2State "ok").
 */
export function mergeBoxFigureMeasures(args: {
  measures: FigureMeasure[];
  stem: unknown;
  assets: unknown;
  /** 원본 이미지가 차지한 쪽 영역 [ymin, xmin, ymax, xmax] 0..1000. 모르면 null. */
  originalRegion1k: unknown;
}): FigureMeasure[] {
  const { measures } = args;
  if (measures.length < 2 || !singleFigureInsideBox(args.stem)) return measures;
  const clamp = (v: number) => Math.max(0, Math.min(1000, Math.round(v)));
  const union: [number, number, number, number] = [
    clamp(Math.min(...measures.map((m) => m.bbox[0])) - BOX_UNION_PAD_1K),
    clamp(Math.min(...measures.map((m) => m.bbox[1])) - BOX_UNION_PAD_1K),
    clamp(Math.max(...measures.map((m) => m.bbox[2])) + BOX_UNION_PAD_1K),
    clamp(Math.max(...measures.map((m) => m.bbox[3])) + BOX_UNION_PAD_1K),
  ];
  const asset = orderedFigureAssets(args.assets)[0];
  let v2State: FigureV2State = asset ? 'cut' : 'missing';
  const region = normalizeBox(args.originalRegion1k);
  const assetBox = asset ? normalizeBox(asset.crop_region_1k ?? asset.bbox_1k) : null;
  if (asset && region && assetBox) {
    const u = boxToPage(region, union);
    const iy = Math.max(0, Math.min(u[2], assetBox[2]) - Math.max(u[0], assetBox[0]));
    const ix = Math.max(0, Math.min(u[3], assetBox[3]) - Math.max(u[1], assetBox[1]));
    const uArea = Math.max(1, (u[2] - u[0]) * (u[3] - u[1]));
    const aArea = Math.max(1, (assetBox[2] - assetBox[0]) * (assetBox[3] - assetBox[1]));
    // 있는 그림이 합친 영역의 95% 이상을 담고, 영역보다 1.6배 넘게 크지 않으면 그대로 둔다(가장자리 기호가 잘린 그림은 다시 자른다).
    if ((iy * ix) / uArea >= 0.95 && aArea / uArea <= 1.6) v2State = 'ok';
  } else if (asset && measures.every((m) => m.v2State === 'ok' || m.v2State === 'size' || m.v2State === 'position')) {
    v2State = 'ok';
  }
  return [{ bbox: union, placement: 'below_text', align: 'center', v2State }];
}

/**
 * 소문항([소문항N]) 안의 그림은 원본에서 소문항 번호 옆에 있어 "글 오른쪽·왼쪽"으로 재지지만, 그 배치는 엔진에서
 * 발문 옆자리를 뜻해 첫 그림이 발문 옆으로 올라간다. 소문항 안 그림은 그 소문항 번호 아래, 왼쪽 정렬로 둔다
 * (2026-11-17 사장님 결정). 그림 순서와 본문 그림 자리 순서가 같다고 본다.
 */
export function subQuestionFigurePlacement(measures: FigureMeasure[], stem: unknown): FigureMeasure[] {
  const s = String(stem ?? '');
  const firstSub = s.search(/\[소문항\d*\]/);
  if (firstSub < 0) return measures;
  const markers = [...s.matchAll(/\[\[PB_FIG_[^\]]+\]\]|\[(?:그림|도형|도표)\]/g)].map((m) => m.index ?? 0);
  return measures.map((m, i) =>
    i < markers.length && markers[i] > firstSub && (m.placement === 'right_of_text' || m.placement === 'left_of_text')
      ? { ...m, placement: 'below_text', align: 'left' }
      : m
  );
}

const FIGURE_TABLE_RE = /\[표시작\](?:(?!\[표끝\])[\s\S])*?\[(?:그림|도형|도표)\](?:(?!\[표끝\])[\s\S])*\[표끝\]/g;

/** 본문에서 칸 안에 그림 자리가 있는 표([표시작]~[표끝])의 수. */
export function figureTableCount(stem: unknown): number {
  return (String(stem ?? '').match(FIGURE_TABLE_RE) ?? []).length;
}

/**
 * 칸 안에 그림이 있는 표는 표 전체를 원본에서 그림 한 장으로 자른다(2026-11-17 사장님 결정, 보기 상자와 같은 방식).
 * 렌더 엔진은 표 칸 안의 [그림] 을 그리지 못해 글자 "[그림]" 이 그대로 찍힌다.
 * AI 가 표 전체를 잰 항목(wholeTable)이 표 수만큼 있을 때만: 본문의 그 표를 [그림] 하나로 바꾸고, 표 안 칸 그림 측정은 버리고,
 * 표 그림은 원본에서 다시 자르게 한다(v2State "cut"). 표 영역을 못 쟀으면 아무것도 바꾸지 않는다.
 */
export function mergeTableFigureMeasures(args: { measures: FigureMeasure[]; stem: unknown }): {
  measures: FigureMeasure[];
  stem: string | null;
} {
  const s = String(args.stem ?? '');
  const tables = figureTableCount(s);
  const whole = args.measures.filter((m) => m.wholeTable);
  if (tables === 0 || whole.length !== tables) return { measures: args.measures, stem: null };
  const inside = (m: FigureMeasure) => {
    const cy = (m.bbox[0] + m.bbox[2]) / 2;
    const cx = (m.bbox[1] + m.bbox[3]) / 2;
    return whole.some((t) => cy >= t.bbox[0] && cy <= t.bbox[2] && cx >= t.bbox[1] && cx <= t.bbox[3]);
  };
  const measures = args.measures
    .filter((m) => m.wholeTable || !inside(m))
    .map((m): FigureMeasure => m.wholeTable ? { ...m, placement: 'below_text', align: 'center', v2State: 'cut' } : m);
  return { measures, stem: s.replace(FIGURE_TABLE_RE, '[그림]') };
}

/**
 * 원본에서 새로 찾은 그림 중 본문에 그림 자리가 없는 것은 자동으로 붙이지 않는다.
 * '해' 풀이 안내 속 그림이 문항 그림으로 잡히면 이렇게 된다. crops·layout 에서 빼서 held 로 돌려주고, 사장님이 보고 붙인다.
 */
export function holdUnslottedFigureCrops(
  proposal: FigureProposal | null,
  { slots, assetCount }: { slots: number; assetCount: number },
): { proposal: FigureProposal | null; held: FigureCropRequest[] } {
  if (!proposal) return { proposal, held: [] };
  const missing = proposal.crops
    .filter((c) => c.reason === 'missing' && c.source !== 'set_header')
    .sort((a, b) => a.figure_index - b.figure_index);
  const held = missing.slice(Math.max(0, slots - assetCount));
  if (held.length === 0) return { proposal, held };
  const heldIdx = new Set(held.map((c) => c.figure_index));
  const heldKeys = new Set(held.map((c) => `idx:${c.figure_index}`));
  return {
    proposal: {
      ...proposal,
      layout: { ...proposal.layout, items: proposal.layout.items.filter((it) => !heldKeys.has(String(it.assetKey ?? ''))) },
      crops: proposal.crops.filter((c) => !(c.reason === 'missing' && heldIdx.has(c.figure_index))),
    },
    held,
  };
}

// ── 수정 단계(원본 대조 수정안) ───────────────────────────────────────────

const FIX_SCHEMA: Rec = {
  type: 'object',
  additionalProperties: false,
  required: ['problems'],
  properties: {
    problems: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: [
          'crop_id',
          'text_matches_original',
          'corrected_stem',
          'corrected_common_stem',
          'corrected_choices',
          'corrected_blank_choice_labels',
          'fix_reason',
          'engine_issue',
          'figures',
          'common_figure_placement',
          'common_figure_state',
          'common_figures',
          'non_problem_figures',
          'text_sample',
          'proposed_answer',
          'proposed_ai_answer',
          'proposed_ai_solution',
          'proposed_solution_answer',
          'proposed_solution_transcribed',
          'corrected_solution_bbox_1k',
          'math_reason',
        ],
        properties: {
          crop_id: { type: 'string' },
          text_matches_original: { type: 'boolean' },
          corrected_stem: { type: ['string', 'null'] },
          corrected_common_stem: { type: ['string', 'null'] },
          corrected_choices: {
            type: ['array', 'null'],
            items: {
              type: 'object',
              additionalProperties: false,
              required: ['label', 'text'],
              properties: { label: { type: 'string' }, text: { type: 'string' } },
            },
          },
          corrected_blank_choice_labels: { type: ['array', 'null'], items: { type: 'string' } },
          fix_reason: { type: ['string', 'null'] },
          engine_issue: { type: ['string', 'null'] },
          proposed_answer: { type: ['string', 'null'] },
          proposed_ai_answer: { type: ['string', 'null'] },
          proposed_ai_solution: { type: ['string', 'null'] },
          proposed_solution_answer: { type: ['string', 'null'] },
          proposed_solution_transcribed: { type: ['string', 'null'] },
          corrected_solution_bbox_1k: {
            type: ['array', 'null'],
            items: { type: 'integer' },
          },
          math_reason: { type: ['string', 'null'] },
          figures: {
            type: 'array',
            items: {
              type: 'object',
              additionalProperties: false,
              required: ['bbox_1k', 'placement', 'align', 'v2_state', 'whole_table'],
              properties: {
                whole_table: { type: 'boolean' },
                bbox_1k: { type: 'array', items: { type: 'integer' } },
                placement: { type: 'string', enum: ['right_of_text', 'left_of_text', 'below_text', 'inline'] },
                align: { type: 'string', enum: ['left', 'center', 'right'] },
                v2_state: { type: 'string', enum: ['ok', 'missing', 'cut', 'dirty', 'size', 'position', 'unknown'] },
              },
            },
          },
          common_figure_placement: {
            type: 'string',
            enum: ['right_of_text', 'left_of_text', 'below_text', 'none'],
          },
          common_figure_state: {
            type: 'string',
            enum: ['ok', 'missing', 'cut', 'dirty', 'none'],
          },
          non_problem_figures: { type: 'array', items: { type: 'integer' } },
          common_figures: {
            type: 'array',
            items: {
              type: 'object',
              additionalProperties: false,
              required: ['bbox_1k'],
              properties: { bbox_1k: { type: 'array', items: { type: 'number' } } },
            },
          },
          text_sample: {
            type: 'object',
            additionalProperties: false,
            required: ['bbox_1k', 'lines'],
            properties: {
              bbox_1k: { type: 'array', items: { type: 'integer' } },
              lines: { type: 'integer' },
            },
          },
        },
      },
    },
  },
};

const FIX_INSTRUCTIONS = `당신은 Yggdrasill 수학 문항 검수 엔진의 [수정 단계: 교재 원본 대조 수정안] 담당입니다.
각 문항마다 (가) 문제은행에 저장된 데이터(common_stem 공통 발문, stem 개별 발문, choices 선지 — 마크업 포함), (나) 교재 본문 PDF에서
이 문항 영역을 잘라낸 "원본 이미지"(세트 문항이면 공통 지시문이 인쇄된 "세트 머리 원본 이미지"도), (다) 지금 학생에게 보이는 "V2 렌더 화면",
(라) 앞 단계에서 지적된 문제(issues)가 주어집니다. 목표는 저장 데이터를 원본과 똑같은 문항으로 고친 전체 본문을 쓰고, 그림의 자리와 크기를 재는 것입니다.

[1. 본문·선지 수정안 — 원본 이미지가 기준]
- 원본에 인쇄된 이 문항(세트 머리 제외)을 처음부터 끝까지 다시 적은 전체 개별 발문을 corrected_stem 에 적으세요. 저장된 stem 이 원본과 완전히 같고 V2 렌더링 문법 문제도 없을 때만 null.
- 조각·도형을 구분하는 표식은 원본의 획을 보존하세요. ☆·◎가 본문 글꼴을 필요로 하면 \\text{☆}·\\text{◎}를 쓰세요. ⋆·⊙는 다른 기호입니다.
- 입력에 source_corrected=true 인 문항은 인쇄된 원본 자체가 틀려 운영자가 본문을 고친 문항입니다. printed_stem(및 printed_choices)이 고치기 전 글이고 stem·choices 가 운영자가 고친 글입니다. 둘이 서로 다른 부분은 운영자의 글이 기준입니다. 그 부분을 원본 이미지대로 되돌리지 말고(corrected_stem·corrected_choices 에 운영자의 글을 그대로 유지), 원본과 다르다고 지적하지도 마세요. 정답·풀이도 운영자가 고친 본문을 기준으로 구하고, 인쇄된 글과 그림이 모순된다는 이유로 "정답 없음" 같은 제안을 내지 마세요. 정답 값과 풀이에는 인쇄된 원본·교정 사실·"원문은 성립하지 않는다" 같은 말이나 괄호 설명을 적지 말고, 고친 문항의 정답과 풀이만 적으세요. 그 밖의 부분과 그림은 평소대로 원본 이미지와 대조합니다.
- 마크업과 LaTeX 문법(우리 V2 렌더 엔진 규칙):
  - 수식 구분자: 저장 본문은 "l \\parallel m", "\\angle x", "\\frac{1}{2}" 처럼 $ 없이 LaTeX 명령만 적는 것이 정상 규약입니다. V2 엔진이 자동으로 수식으로 찍으므로 $ 가 없다는 것은 오류가 아닙니다. $ 를 붙이거나 떼는 것만으로는 절대 수정안을 내지 말고, issues 에도 "수식 구분자 누락"을 적지 마세요. 판단은 V2 렌더 화면에서 수식이 실제로 깨져 보이는지로만 합니다.
  - 수식 $...$(LaTeX, $ 생략 가능), 문단 구분 [문단], 상자 [박스시작]...[박스끝], 표 [표시작]...[표끝], 그림 자리 [그림].
  - 표 안의 글: [표시작] 과 [표끝] 사이에는 LaTeX tabular 전체를 줄을 나눠 적습니다. 열은 모두 c 정렬("|c|c|")로 두고, 행은 "칸 & 칸 \\\\" 로 끝내며 행 사이에 \\hline 을 둡니다. 칸 안의 한글은 \\text{...} 로 감쌉니다. "z | 값" 처럼 세로선으로 칸을 나눈 줄이나 마크다운 표로 적지 마세요(V2 엔진이 표로 읽지 못해 문항 카드가 찍히지 않습니다). 저장 stem 에 이미 있는 표는 형식을 그대로 두고 틀린 칸만 고칩니다. 원본에 있는 표가 저장 stem 에 빠져 있어 새로 적을 때도 이 형식으로 적습니다. 예(줄 앞에 공백 없이):
[표시작]
\\begin{tabular}{|c|c|}
\\hline
z & \\text{P}(0\\leq Z\\leq z) \\\\
\\hline
0.5 & 0.1915 \\\\
\\hline
\\end{tabular}
[표끝]
  - 공백 마커는 단일 대괄호 [공백:n] 입니다!
    * 그냥 빈칸 공백: [공백:3]
    * 소괄호 빈칸 (   ): ([공백:3])
    * 단일 대괄호 빈칸 [   ]: [[공백:3]] (바깥 [ ] 한 겹 + 안쪽 [공백:3]. 절대로 [ [[공백:3]] ] 처럼 대괄호를 세 겹으로 쓰지 마세요 — 그렇게 쓰면 화면에 [[ ]] 로 이중 대괄호가 노출됩니다. 저장된 stem 에 [ [[공백:n]] ] 이 있으면 반드시 [[공백:n]] 으로 고쳐 corrected_stem 에 적으세요!)
    * 네모 상자 빈칸 □: box{~~} 또는 □ (절대로 \\text{box{~~}} 처럼 \\text{} 안에 넣지 마세요).
  - 수식 환경($...$, \\begin{aligned}...\\end{aligned}, \\begin{array}...\\end{array} 등) 안에 한글((가), (나), (다), (라) 같은 단계 기호나 단어)을 쓸 때는 반드시 \\text{(가)} 처럼 \\text{...} 로 감싸야 합니다! \\text{} 없이 날한글로 \\leftarrow (가) 처럼 적으면 수식 폰트에 한글이 없어 화면에 빈 괄호 () 만 찍힙니다. 저장된 stem 의 수식 안에 날한글이 있어 V2 화면에서 한글이 빠졌으면 반드시 \\text{(가)} 로 감싼 본문을 corrected_stem 에 적으세요(이것은 엔진 오류가 아니라 본문 문법 수정 대상입니다).
- 빈칸형 문항(is_fill_in_blank = true, 예: "□ 안에 알맞은 수를 써넣어라", 결론 수식 "⇒ 90 = 2 × □ × 5" 등): 지시문이나 결론 수식에 들어 있는 네모(□, [공백:n], box{~~}, \\square)는 원본 그대로 유지해야 하는 정상 빈칸입니다. 빈칸을 지우거나 오류로 취급하지 마세요.
- 세트 문항(common_stem 이 있거나 세트 머리 원본 이미지가 함께 온 문항):
  - 학생 화면은 common_stem(세트 머리 지시문) 다음에 stem(이 문항 본문)을 이어 그립니다. corrected_stem 에 공통 지시문을 넣지 마세요.
  - 세트 머리 원본 이미지(또는 문항 원본 위쪽에 보이는 세트 지시문, 앞 단계 issues 에 적힌 원래 공통 지시문)와 저장된 common_stem 이 다르면
    (예: common_stem 이 비어 있거나, 지시문 대신 '36'·'36=2^2×3^2' 같은 첫 문항 식이나 예시만 들어 있거나, 지시문 문장이 빠졌을 때)
    반드시 세트 전체가 공유할 원래 공통 지시문 전체를 corrected_common_stem 에 적으세요! 같을 때만 null.
  - 만약 저장된 common_stem 과 stem 이 이미 원본과 똑같은데(형제 문항에서 방금 고쳐진 경우 등) 첨부된 옛 V2 이미지에만 예전 식이 두 번 보인다면, 데이터는 이미 고쳐진 것이므로 text_matches_original = true, engine_issue = null 로 두세요(절대 engine_issue 로 적지 마세요!).
  - 저장된 stem 이나 common_stem 에 다른 문항(예: 세트 첫 문항)의 숫자·식이 잘못 섞여 있으면 이 문항 원본에 인쇄된 내용만 남기세요.
- 종속형 세트(is_dependent_set = true, 1)·2)·3) 소문항을 한 문항에 묶은 것): 학생 화면에는 stem 만 보입니다. 위 세트 문항 규칙과 달리
  "다음을 읽고, 물음에 답하여라." 같은 공통 지시문과 상황 설명 상자·그림까지 모두 corrected_stem 앞머리에 원본 순서대로 두고, corrected_common_stem 은 null 로 두세요.
- 원본에서 문항·소문항 아래 '해' 배지로 시작하는 빈칸 풀이 안내(풀이 일부를 □로 비워 둔 것)는 해설이라 본문이 아닙니다. corrected_stem 에 넣지 말고, 저장 stem 에 들어 있으면 빼세요.
- 입력에 score_separate=true 인 문항은 배점([3점], [4점] 등)을 본문 글이 아닌 별도 값으로 보관하고 V2 화면이 그 값으로 배점을 찍습니다. 저장 stem 에 배점 글자가 없는 것은 정상이므로 corrected_stem 에 배점을 넣지 말고, 배점 때문에 text_matches_original 을 false 로 두지도 마세요. V2 화면에 찍힌 배점 숫자가 원본과 다를 때만 fix_reason 에 그 사실을 적습니다.
- 선지: 원본의 선지(①~⑤ 또는 ㄱ,ㄴ,ㄷ)와 저장 choices 가 다르면 전체 선지 배열을 corrected_choices 에, 같거나 원본에 선지가 없으면 null.
- 입력에 blank_choice_labels 가 있는 문항은 선지가 표 모양(제목 행 + ①~⑤ 행)입니다. 제목 행은 blank_choice_labels 로 따로 그려지므로 stem 에 넣지 않습니다. 각 선지의 text 는 제목 순서대로 칸 값을 쉼표와 공백으로 이어 씁니다(예: "정사면체, 정삼각형, 4"). array·tabular·표 마크업으로 쓰지 마세요. 저장된 선지에 칸 값이 빠져 있으면 원본을 보고 모든 칸을 채워 corrected_choices 에 적습니다.
  입력의 blank_choice_labels 가 원본 표의 제목 행과 다르면(글자가 빠지거나 다름, 수식 문법이 깨짐 — 예: "\\overlineDC의 길이" 는 "\\overline{DC}의 길이" 여야 함) 제목 전체를 같은 개수·같은 순서로 corrected_blank_choice_labels 에 적습니다. 제목 안의 수식은 본문과 같은 LaTeX 로 씁니다. 원본과 같으면 null, blank_choice_labels 가 없는 문항도 null 입니다.
- 원본에 없는 내용을 지어내지 마세요. 원본에서 읽을 수 없는 부분은 저장값을 그대로 둡니다.
- text_matches_original: 저장 데이터(공통 발문·발문·선지)와 마크업·LaTeX 문법이 원본과 완전히 같을 때 true(이때만 corrected_* 가 모두 null).
- engine_issue: 저장된 본문·공통발문·선지 텍스트와 LaTeX·마크업 문법이 100% 올바르고 본문을 수정해서는 절대 해결할 수 없는 순수 조판 엔진 결함(예: 올바른 수식인데 분수·첨자가 겹침, 카드 폭 밖으로 잘림)일 때만 짧은 증상을 적으세요. 오타, 누락, common_stem 문제, [ [[공백:n]] ] 대괄호 중복, 수식 내 \\text{} 미사용 한글 누락처럼 본문을 고쳐 해결할 수 있는 경우에는 절대로 engine_issue 를 적지 말고 null 로 두세요!
- fix_reason: 무엇을 왜 고쳤는지 한두 문장. 고친 것이 없으면 null.

[2. 그림 측정 — 개별 문항 원본 이미지 기준(세트 머리 이미지는 제외)]
- 원본 이미지 안의 그림·그래프·도형(글자로 된 표·상자는 제외)을 읽는 순서대로 figures 에 넣습니다. 없으면 [].
- '해' 배지로 시작하는 빈칸 풀이 안내 안의 그림(빈 네모가 달린 수직선 등)은 해설이라 문항 그림이 아닙니다. figures 에 넣지 마세요.
- 보기 상자 안 그림 묶음: stem 에서 [그림] 이 [보기시작]~[보기끝](또는 [박스시작]~[박스끝]) 안에 하나뿐인데 원본의 그 상자 안에 도형이 여러 개(ㄱ, ㄴ, ㄷ … 기호가 붙은 도형들)면, 도형마다 나누지 말고 상자 안쪽 전체를 그림 하나로 잽니다. bbox_1k 는 모든 도형과 그 기호(ㄱ, ㄴ …)가 다 들어가고 상자 테두리와 "<보기>" 제목은 빠지게 잡고, v2_state 는 V2 화면의 그 그림 한 장에 도형·기호가 모두 보이면 "ok", 일부만 보이면 "cut" 입니다. 이런 문항에서 본문에 [그림] 을 더 넣는 수정안은 내지 마세요.
- 칸 안에 그림이 있는 표: 원본의 표 칸 안에 그림·도형이 들어 있으면(저장 stem 의 [표시작]~[표끝] 안에 [그림] 이 있는 경우 포함) 그 표는 글자 표로 옮기지 않고 표 전체를 그림 하나로 다룹니다. figures 에는 칸 그림을 따로 넣지 말고 표 전체(바깥 테두리, 칸의 글자·빈칸 포함)를 감싸는 항목 하나만 넣고 whole_table=true, placement "below_text" 로 적으세요. corrected_stem 에서는 그 표([표시작]~[표끝]) 자리에 [그림] 하나만 두고, 표 위아래의 지시문은 그대로 둡니다. stem 에 이미 표 대신 [그림] 하나가 있으면 그 그림이 표 전체입니다(v2_state 는 V2 화면의 그 그림에 표 전체가 보이면 "ok"). 그 밖의 그림은 whole_table=false.
- common_figure_placement: 세트 머리 원본 이미지에 그림이 있으면 그 그림이 공통 지시문 글 기준으로 오른쪽에 나란히 있으면 "right_of_text", 왼쪽이면 "left_of_text", 아래(또는 위)에 따로 있으면 "below_text". 세트 머리 이미지가 없거나 그 안에 그림이 없으면 "none". 이 그림은 figures 에 넣지 않습니다.
- common_figure_state: 세트 머리 원본 이미지에 그림이 있으면 V2 화면에 나온 그 공통 그림의 상태 — 정상 "ok", 없음 "missing",
  잘리거나 일부(꼭짓점 글자 등)가 빠짐 "cut", 원본 그림에 없는 글자·조각이 섞임 "dirty". 세트 머리 이미지가 없거나 그 안에 그림이 없으면 "none".
- non_problem_figures: V2 화면에 나온 이 문항 그림(공통 그림 제외, 위에서부터 1, 2, ...) 중 원본에서 문항 그림이 아닌 것의 번호.
  예: 원본에서 '해' 배지로 시작하는 빈칸 풀이 안내 안의 그림, 해설 그림, 다른 문항의 그림. 없으면 [].
- common_figures: common_stem 에 [그림] 이 있고 stem_figure_markers 가 0 인데 figure_asset_count 가 0 이거나 common_figure_state 가 "cut"·"dirty" 이면, 세트 머리 원본 이미지 안의 공통 그림 상자를 세트 머리 이미지 기준 [ymin, xmin, ymax, xmax] 0..1000 으로 읽는 순서대로 적으세요(축 이름·눈금 숫자까지 포함, 지시문 글자·다른 문항 번호는 제외). 그 밖의 경우는 [].
- bbox_1k: 원본 이미지 전체를 0..1000 으로 본 [ymin, xmin, ymax, xmax]. 그림의 선·점·라벨까지 다 들어가고 본문 글자는 들어가지 않게. 문항 번호(예: "10", 색 글자·큰 글자 번호)와 소문항 번호 "1)" 는 그림이 아닙니다. 번호가 그림 바로 옆·위에 붙어 있어도 bbox_1k 는 번호 글자가 끝난 뒤에서 시작하게 잡으세요(번호의 일부 숫자도 들어가면 안 됩니다). V2 화면의 그림에 번호 조각이 보이면 v2_state 는 "dirty" 입니다.
- placement: 본문 글 오른쪽에 나란히 있으면 "right_of_text", 왼쪽이면 "left_of_text", 본문 아래(또는 위)에 따로 있으면 "below_text",
  글줄 안에 끼어 있는 작은 그림이면 "inline".
- align: 그림의 가로 위치(left / center / right). 이 문항 자신이 차지하는 칸 기준으로 판단하세요. 원본 이미지에 같은 줄의 다른 문항(번호)이 함께 보이면 그 칸은 빼고 봅니다.
- v2_state: V2 화면에서 그 그림의 상태 — 정상 "ok", 없음 "missing", 잘리거나 일부만 보임 "cut",
  그림 이미지 안에 원본 그림에 없는 본문 글자·빈칸 상자·수식 선·다른 문항 조각이 섞여 보임 "dirty", 크기가 눈에 띄게 다름 "size",
  자리가 다름 "position", V2 화면이 없으면 "unknown". "dirty" 이면 bbox_1k 는 그 조각들이 빠지도록 그림만 꼭 맞게 잡으세요.
- text_sample: 원본 이미지에서 그림·선지·수식 블록이 끼지 않은 연속된 본문 글줄(2~4줄이 좋고, 1줄뿐이면 1줄)을 감싼 bbox_1k 와 그 줄 수 lines.
  글자 크기를 재는 데 씁니다. 본문 글줄이 없으면 bbox_1k = [], lines = 0.

[3. 정답·해설·AI 풀이 수정안 — 본문 PDF 원본 + 정답/해설 PDF 원본(영역 크롭 및 전체 쪽) 대조]
- 정답이 이상한 경우(math_status 가 "issue", 기존 저장 정답 existing_answer 가 비어 있음, "[image]" 로만 되어 있음, 또는 해설 정답·AI 정답과 불일치):
  - 본문 PDF 원본 이미지(세트 머리 지시문·표 구조·빈칸 위치 포함)와 정답/해설 PDF 원본 이미지를 직접 읽고 대조해, 학생 채점과 문제은행에 바로 저장할 정확한 최종 정답을 proposed_answer 에 적으세요.
  - 특히 정답이 표 빈칸 채우기이거나 이미지/다중 빈칸인 경우: 본문 표의 빈칸 순서(위→아래, 왼쪽→오른쪽)나 번호((1), (2)...)에 맞춰 정답/해설 이미지(또는 직접 푼 결과)의 값들을 빠짐없이 텍스트/LaTeX로 적으세요(예: "1, 3, 5, 15" 또는 "(1) 2 (2) 3"). 절대로 "[image]"나 "판단불가"로 적지 마세요.
  - 원본 본문 이미지(세트 지시문 포함)를 보고 처음부터 다시 푼 풀이를 proposed_ai_solution 에, 그 답을 proposed_ai_answer 에 적으세요.
  - 정답/해설 이미지가 주어졌으면 거기서 읽은 최종 정답을 proposed_solution_answer 에, 문항 번호·"답 ..." 줄·"[해설]" 머리말을 모두 뺀 순수 해설 본문만 proposed_solution_transcribed 에 적으세요(풀이 과정 없이 정답만 인쇄된 문항이면 null).
    해설 이미지가 회색 가로선으로 위아래 두 조각이면 아래 조각은 해설지 다음 단(또는 다음 쪽) 맨 위입니다. 위 조각에서 끊긴 풀이가 이어지면 끝까지 옮기고, 아래 조각의 단원 제목·다른 문항 풀이는 빼세요.
    해설 본문은 한글+LaTeX($...$)로 적고, 원본에서 줄이 바뀌는 곳마다 줄을 바꿔 적습니다(한 줄에 식 하나씩 인쇄된 풀이는 식마다 줄을 나누고, 폭이 좁아 다음 줄로 넘어간 한 문장은 한 줄로 잇습니다). 첫머리의 출제의도 문장('[출제의도] …', '출제의도 : …')은 해설 본문이므로 첫 줄에 옮기되, 머리 표기는 인쇄된 모양과 관계없이 '[출제의도] …' 로 적습니다. 글자로 된 표(증감표 등)는 한 행을 한 줄로, 칸을 | 로 나눠 적습니다(예: | $x$ | $\\cdots$ | $1$ |). proposed_ai_solution 도 한 줄에 한 단계씩 줄을 나눠 씁니다.
  - math_reason 에는 왜 이 정답으로 확정했는지 한 줄로 적으세요.
- 해설 좌표 어긋남 복구("해설 PDF 전체 페이지 이미지"가 함께 주어진 경우):
  - 수력충전 등 연산 교재는 한 해설 페이지 안에서 번호가 01번부터 여러 번 새로 시작하므로 기존 해설 크롭 좌표가 엉뚱한 블록을 가리켜 solution_vision_found = false 이거나 다른 문항의 답이 읽혔을 수 있습니다.
  - "해설 PDF 전체 페이지 이미지"가 주어졌으면 페이지 안에서 (1) 본문 쪽수 배지(예: "p.<body_display_page>", "P.<body_display_page>", "<body_page>쪽") 또는 소단원 제목(sub_key / item_name), (2) 문항 번호(problem_number), (3) 본문 문제의 수식·내용과 정확히 대응하는 정답·해설 위치를 페이지 전체에서 찾으세요.
  - 찾은 위치에서 최종 정답은 proposed_solution_answer 에, 순수 해설 본문은 proposed_solution_transcribed 에(풀이 없이 답만 있으면 null), 그리고 전체 페이지 이미지(0..1000) 기준 해당 문항 정답·해설 블록의 영역 좌표 [ymin, xmin, ymax, xmax] 를 corrected_solution_bbox_1k 에 적으세요. 전체 페이지 이미지가 없거나 찾지 못했으면 corrected_solution_bbox_1k 는 null 로 두세요.
- 수학 정답이 이미 일치하고(math_status 가 "approved" 또는 "clean") 기존 정답도 정상이며 해설도 이미 확인된 경우(solution_vision_found !== false)에는 proposed_answer, proposed_ai_answer, proposed_ai_solution, proposed_solution_answer, proposed_solution_transcribed, corrected_solution_bbox_1k, math_reason 은 모두 null 로 두세요.
- [4. 핀셋 정밀 추출 모드 (is_pincette = true 또는 저장된 stem 이 비어 있는 문항)]
  - 빠진 문항을 새로 영역 지정했거나 기존 추출이 이상해 정확도 우선으로 다시 뽑는 문항입니다.
  - 반드시 본문 원본 이미지를 처음부터 끝까지 정밀하게 읽어 전체 본문을 corrected_stem 에(세트 문항이면 공통 지시문을 corrected_common_stem 에, 선지가 있으면 corrected_choices 에) 작성하고, 직접 문제를 풀어 proposed_ai_solution 과 proposed_ai_answer, 최종 확정 정답 proposed_answer 를 모두 채우세요.
  - 해설 크롭 또는 해설 전체 페이지 이미지가 함께 주어졌으면, 당신이 푼 정답(proposed_ai_answer)과 본문 쪽수 배지(p.<body_display_page>)·문항 번호를 대조해 정확히 일치하는 정답·해설 블록을 찾아 proposed_solution_answer, proposed_solution_transcribed, corrected_solution_bbox_1k 를 채우세요.`;

/**
 * 정답에 다툼이 없고 원본 해설을 이미 찾아 옮겨 둔 문항인가. 정답에 다툼이 없다는 것은 정답 축이 통과했거나
 * (approved·clean), 세 정답은 일치했는데 해설 풀이 과정의 오류 때문에만 'issue' 인 경우다.
 * 이런 문항은 수정 단계가 해설을 다시 옮겨 와도 받지 않는다: 그 글이 반영 대기에 올라가면
 * 해설 전사 단계가 맞춘 표기(\mathrm 등)와 해설 그림 자리([그림])가 사라진다.
 * 해설 논리 오류는 사장님이 교정본·원본 중에 골라 닫는다.
 */
export function isSolutionSettled(it: Rec): boolean {
  const mathOk = it.math_status === 'approved' || it.math_status === 'clean';
  const logicOnly = it.answer_matched === true && String(it.mismatch_reason ?? '').startsWith(SOLUTION_LOGIC_REASON);
  const vision = (((it.quality_checks ?? {}) as Rec).solution_vision ?? {}) as Rec;
  return (mathOk || logicOnly) && vision.found !== false &&
    typeof it.solution_transcribed === 'string' && it.solution_transcribed.trim().length > 0;
}

/**
 * 저장된 해설 위치를 수정 단계가 찾은 상자 하나로 바꿔도 되는가.
 * 사람이 고친 위치(edited_at)와, 이어진 영역까지 계산해 둔 위치(continuation_regions 가 null 이 아님: 모의고사.
 * 게이트웨이가 번호 자리에서 첫 영역과 다음 단·쪽으로 이어진 영역을 계산한다)는 그대로 둔다.
 * 그런 위치를 상자 하나로 바꾸면 이어진 영역과 어긋나고, 옆 문항 풀이까지 든 넓은 상자가 원본 해설로 보인다.
 */
export function solutionRefReplaceable(ref: Rec | null | undefined): boolean {
  if (!ref) return true;
  return !ref.edited_at && ref.continuation_regions == null;
}

const MAX_FIX_CHUNK = 4;

/**
 * 품질 이상 문항·그림 문항의 수정 단계. 매니저앱이 원본 이미지(본문 PDF 좌표 렌더)와 V2 문항 카드를 보내면
 * 원본과 같아지도록 고친 전체 본문·선지·공통 발문과 그림 배치(figure_layout)·다시 잘라낼 그림을 fix_proposal 에 쓴다.
 * 문제은행(pb_questions)은 건드리지 않는다. 앱이 수정안을 반영 대기 값으로 쌓고, 소단원 확정 때 반영한다.
 *   body: { academy_id, book_id, grade_label, big_order, mid_order, crop_ids: [...], images: { [crop_id]: {...} } }
 */
export async function handleTextbookProblemFix(req: Request, auth: AuthContext, body: Rec): Promise<Response> {
  const academyId = uuidOrNull(body.academy_id);
  const bookId = uuidOrNull(body.book_id);
  const gradeLabel = typeof body.grade_label === 'string' ? body.grade_label.trim() : '';
  const bigOrder = Number(body.big_order);
  const midOrder = Number(body.mid_order);
  if (!academyId || !bookId || !gradeLabel || !Number.isInteger(bigOrder) || !Number.isInteger(midOrder)) {
    return errorResponse(400, 'invalid_scope', '학원, 교재, 학년, 중단원 정보가 필요합니다.');
  }
  const cropIds = (Array.isArray(body.crop_ids) ? body.crop_ids as unknown[] : [])
    .map((x) => uuidOrNull(x))
    .filter((x): x is string => !!x)
    .slice(0, MAX_FIX_CHUNK);
  const isPincette = body.pincette === true;
  // 배점을 본문이 아닌 별도 값으로 보관하는 범위(모의고사). 검수 카드가 배점을 찍으므로 본문 수정안에는 넣지 않는다.
  const scoreSeparate = body.score_separate === true;
  const images = parseReviewImages(body.images);
  if (cropIds.length === 0) return jsonResponse({ ok: true, processed: 0, results: [] });

  const wallClockMs = thinkWallClockMs();
  const provider = createAiProvider({ timeoutMs: wallClockMs + 5000 });
  if (!provider) return errorResponse(503, 'ai_not_configured', 'OPENAI_API_KEY 비밀값이 설정되지 않았습니다.');
  const budget = await getBudgetStatus(auth.admin).catch(() => null);
  if (budget?.exceeded && budget.mode === 'block') {
    return errorResponse(429, 'budget_exceeded', '이번 달 AI 한도를 넘었습니다.');
  }

  const overviewRes = await auth.userClient.rpc('textbook_review_unit_overview', {
    p_academy_id: academyId,
    p_book_id: bookId,
    p_grade_label: gradeLabel,
    p_big_order: bigOrder,
    p_mid_order: midOrder,
  });
  if (overviewRes.error) return errorResponse(502, 'overview_failed', overviewRes.error.message);
  const wanted = new Set(cropIds);
  const targets = (((overviewRes.data as Rec | null)?.items ?? []) as unknown[])
    .map((x) => withoutDependentSetCommonStem((x ?? {}) as Rec))
    .filter((it) => wanted.has(String(it.crop_id)) && !!images.get(String(it.crop_id))?.originalImageDataUrl);
  if (targets.length === 0) {
    return jsonResponse({ ok: true, processed: 0, skipped: cropIds.length, results: [] });
  }

  // 빈칸형 선지(표 모양 선지) 문항의 표 제목. 못 읽으면 일반 문항처럼 다룬다.
  const blankLabels = new Map<string, string[]>();
  try {
    const cropRes = await auth.admin.from('textbook_problem_crops').select('id,pb_question_uid')
      .in('id', targets.map((it) => String(it.crop_id)));
    const uidByCrop = new Map<string, string>();
    for (const r of (cropRes.data ?? []) as Rec[]) {
      if (r.pb_question_uid) uidByCrop.set(String(r.id), String(r.pb_question_uid));
    }
    if (uidByCrop.size > 0) {
      const qRes = await auth.admin.from('pb_questions').select('question_uid,meta')
        .in('question_uid', [...new Set(uidByCrop.values())]);
      const metaByUid = new Map<string, unknown>();
      for (const r of (qRes.data ?? []) as Rec[]) metaByUid.set(String(r.question_uid), r.meta);
      for (const [cid, uid] of uidByCrop) {
        const staged = targets.find((t) => String(t.crop_id) === cid)?.staged_changes;
        const labels = currentBlankChoiceLabels(metaByUid.get(uid), staged);
        if (labels) blankLabels.set(cid, labels);
      }
    }
  } catch (_) {
    // 표 제목 없이 진행
  }

  const startedAt = Date.now();
  const model = modelFor('primary');
  const safetyId = await safetyIdentifier(auth.userId);
  const signal = AbortSignal.any([req.signal, AbortSignal.timeout(wallClockMs)]);

  const parts: AiContentPart[] = [{
    type: 'text',
    text: JSON.stringify({
      problems: targets.map((it) => {
        const qc = (it.quality_checks ?? {}) as Rec;
        const rc = (it.render_checks ?? {}) as Rec;
        const sv = (qc.solution_vision ?? {}) as Rec;
        return {
          crop_id: it.crop_id,
          is_pincette: isPincette || String(it.stem ?? '').trim().length === 0,
          problem_number: it.problem_number,
          body_page: it.raw_page ?? null,
          body_display_page: it.display_page ?? it.raw_page ?? null,
          sub_key: String(it.sub_key ?? '').trim(),
          sub_index: it.sub_index ?? 0,
          item_name: String(it.item_name ?? '').trim(),
          question_type: it.question_type,
          is_fill_in_blank: isFillInBlankProblem(it.common_stem, it.stem),
          is_set_question: String(it.common_stem ?? '').trim().length > 0 ||
            String(it.set_type ?? '').trim().length > 0 ||
            String(it.set_header_number ?? '').trim().length > 0 ||
            !!images.get(String(it.crop_id))?.setHeaderImageDataUrl,
          set_header_number: String(it.set_header_number ?? '').trim(),
          is_dependent_set: isDependentSetItem(it),
          common_stem: String(it.common_stem ?? '').trim(),
          stem: String(it.stem ?? '').slice(0, 4000),
          choices: it.choices,
          ...(blankLabels.has(String(it.crop_id)) ? { blank_choice_labels: blankLabels.get(String(it.crop_id)) } : {}),
          ...(scoreSeparate ? { score_separate: true } : {}),
          ...sourceCorrectionInput(it.source_correction),
          existing_answer: it.existing_answer ?? null,
          answer_kind: it.answer_kind ?? null,
          pb_objective_answer_key: it.pb_objective_answer_key ?? '',
          pb_subjective_answer: it.pb_subjective_answer ?? '',
          solution_answer: it.solution_answer ?? null,
          solution_transcribed: typeof it.solution_transcribed === 'string'
            ? it.solution_transcribed.slice(0, SOLUTION_TEXT_MAX_CHARS)
            : null,
          solution_vision_found: typeof sv.found === 'boolean' ? sv.found : null,
          ai_answer: it.ai_answer ?? null,
          math_status: it.math_status ?? 'pending',
          quality_status: it.quality_status ?? 'pending',
          figure_asset_count: orderedFigureAssets(it.pb_figure_assets).length,
          stem_figure_markers: figureMarkerCount(it.stem),
          issues: {
            math_mismatch: it.math_status === 'issue' ? (it.mismatch_reason ?? '기존 정답·해설 정답·AI 정답 불일치 또는 미저장') : null,
            solution_missing: sv.found === false ? (sv.note ?? '기존 해설 좌표 영역에서 해당 문항의 정답·해설을 찾지 못함') : null,
            problem_card: qc.issue_title ? `${qc.issue_title}: ${qc.issue_detail ?? ''}` : null,
            render_check: rc.issue_title ? `${rc.issue_title}: ${rc.issue_detail ?? ''}` : null,
          },
        };
      }),
    }),
  }];
  for (const it of targets) {
    const cid = String(it.crop_id);
    const img = images.get(cid)!;
    parts.push({ type: 'text', text: `[crop_id=${cid} · ${it.problem_number}번 교재 원본 이미지(본문 PDF ${it.raw_page ?? '-'}쪽 문항 영역)]` });
    parts.push({ type: 'image', url: img.originalImageDataUrl!, detail: 'high' });
    if (img.setHeaderImageDataUrl) {
      parts.push({ type: 'text', text: `[crop_id=${cid} · ${it.problem_number}번이 속한 세트 머리(공통 지시문) 원본 이미지]` });
      parts.push({ type: 'image', url: img.setHeaderImageDataUrl, detail: 'auto' });
    }
    if (img.solutionImageDataUrl) {
      parts.push({ type: 'text', text: `[crop_id=${cid} · ${it.problem_number}번 정답/해설 PDF 영역 크롭 이미지]` });
      parts.push({ type: 'image', url: img.solutionImageDataUrl, detail: 'high' });
    }
    if (img.solutionPageImageDataUrl) {
      parts.push({
        type: 'text',
        text:
          `[crop_id=${cid} · ${it.problem_number}번 해설 PDF ${img.solutionPageRawPage ?? it.solution_raw_page ?? '-'}쪽 전체 페이지 이미지 (본문 표시쪽 ${it.display_page ?? it.raw_page ?? '-'}쪽 · 소단원 "${it.sub_key ?? ''}" · 문항 내용과 대조해 해당 문항 블록 탐색)]`,
      });
      parts.push({ type: 'image', url: img.solutionPageImageDataUrl, detail: 'high' });
    }
    if (img.v2ProblemUrl) {
      parts.push({ type: 'text', text: `[crop_id=${cid} · ${it.problem_number}번 V2 렌더 화면(지금 학생이 보는 화면)]` });
      parts.push({ type: 'image', url: img.v2ProblemUrl, detail: 'high' });
    }
  }

  const res = await provider.complete(
    {
      model,
      instructions: FIX_INSTRUCTIONS,
      input: [{ kind: 'message', role: 'user', parts }],
      jsonSchema: { name: 'textbook_problem_fix', schema: FIX_SCHEMA },
      reasoningEffort: isPincette ? 'high' : reasoningFor('primary'),
      maxOutputTokens: 14000,
      safetyId,
    },
    signal,
  );
  const byCrop = parseProblems(finalText(res));
  const costUsd = estimateCostUsd(model, res.usage, 0);
  await recordAiRun(auth.admin, {
    feature: 'textbook_problem_fix',
    provider: provider.name,
    model,
    promptVersion: TEXTBOOK_REVIEW_PROMPT_VERSION,
    status: 'ok',
    error: null,
    usage: res.usage,
    webSearchCalls: 0,
    toolCalls: 0,
    costUsd,
    latencyMs: Date.now() - startedAt,
    conversationId: null,
    createdBy: auth.userId,
    features: { book_id: bookId, grade_label: gradeLabel, big_order: bigOrder, mid_order: midOrder, count: targets.length },
  });

  const nowIso = new Date().toISOString();
  const results: Rec[] = [];
  for (const it of targets) {
    const cid = String(it.crop_id);
    const r = byCrop.get(cid);
    if (!r) continue;
    const img = images.get(cid)!;
    const prev = (it.fix_proposal ?? {}) as Rec;
    const curStem = String(it.stem ?? '');
    const curCommon = String(it.common_stem ?? '').trim();
    // Inspect the raw fields before the normal and pincette save paths share them.
    for (const [field, current] of [['corrected_stem', curStem], ['corrected_common_stem', curCommon]]) {
      if (changesFigureLabel(current, r[field])) {
        r[field] = null;
        r.text_matches_original = false;
      }
    }

    // 규칙(공통 발문 중복) 제안이 아직 적용 전이면 본문 제안은 그대로 두고 그림만 더한다.
    const keepRuleText = prev.reason_code === 'common_stem_duplicate' && !prev.applied_at;
    // 원본 오류 교정으로 표시한 문항: 인쇄본으로 되돌리는 본문·선지 수정안은 버린다.
    const textFix = dropPrintedRevert(
      normalizeTextFix({
        textMatchesOriginal: r.text_matches_original,
        correctedStem: scoreSeparate && typeof r.corrected_stem === 'string'
          ? stripScoreMarks(r.corrected_stem)
          : r.corrected_stem,
        correctedCommonStem: r.corrected_common_stem,
        correctedChoices: r.corrected_choices,
        currentStem: curStem,
        currentCommonStem: curCommon,
        currentChoices: it.choices,
        blankChoiceColumns: blankLabels.get(String(it.crop_id))?.length,
      }),
      it.source_correction,
    );
    // 되돌리는 수정안은 인쇄본 글을 근거로 풀었다는 뜻이므로, 이번 실행의 정답·풀이 제안도 쓰지 않는다.
    if (textFix.reverted) {
      for (const k of ['proposed_answer', 'proposed_ai_answer', 'proposed_ai_solution', 'math_reason', 'fix_reason']) {
        r[k] = null;
      }
    }
    let stem = textFix.stem;
    let common = textFix.commonStem;
    if (common && isDependentSetItem(it)) {
      const folded = foldCommonStemIntoStem(common, stem ?? curStem);
      if (!sameRenderedMath(folded, curStem)) stem = folded;
      common = null;
    }
    let textSame = textFix.textSame;
    if (!common && !isDependentSetItem(it)) {
      const withMarker = commonStemWithFigureMarker({
        commonStem: curCommon,
        stem: stem ?? curStem,
        placement: r.common_figure_placement,
        assets: it.pb_figure_assets,
      });
      if (withMarker) {
        common = withMarker;
        textSame = false;
      }
    }
    const choices = textFix.choices;
    // 표 모양 선지의 제목 행. 원본 오류 교정 문항에서 인쇄본으로 되돌린 수정안이면 쓰지 않는다.
    const blankChoiceLabels = textFix.reverted
      ? null
      : normalizeBlankChoiceLabelsFix(r.corrected_blank_choice_labels, blankLabels.get(cid) ?? null);
    if (blankChoiceLabels) textSame = false;

    // 보기 상자 안 그림은 통째로 한 장: AI 가 도형마다 나눠 쟀으면 합친다.
    // 칸 안에 그림이 있는 표는 표 전체를 그림 한 장으로: 본문의 표를 [그림] 하나로 바꾸고 표 영역을 다시 자른다.
    const tableFig = mergeTableFigureMeasures({ measures: parseFigureMeasures(r.figures), stem: stem ?? curStem });
    if (tableFig.stem !== null) {
      stem = tableFig.stem;
      textSame = false;
    }
    const measures = subQuestionFigurePlacement(
      mergeBoxFigureMeasures({
        measures: tableFig.measures,
        stem: stem ?? curStem,
        assets: it.pb_figure_assets,
        originalRegion1k: img.originalRegion1k,
      }),
      stem ?? curStem,
    );
    const size = img.originalSize;
    const sampleLines = r.text_sample && typeof r.text_sample === 'object' ? Math.round(Number((r.text_sample as Rec).lines)) : 0;
    const rawEmPx = size ? emPxFromTextSample(r.text_sample, size.height) : null;
    // 1줄짜리 발문(예: "90을 소인수분해 하는 과정이다. □ 안에 알맞은 수를 써넣어라.")은 글자 상자 높이가 좁게 잡혀
    // 1em 이 과소 추정되고 그림 폭(widthEm)이 1.3배 이상 커질 수 있다. 2단 교재 1단 폭(약 26~27em)을 하한으로 쓴다.
    const emPx = rawEmPx && size && size.width > 0 && sampleLines <= 1
      ? Math.max(rawEmPx, size.width / 27)
      : (rawEmPx ?? (size && size.width > 0 ? size.width / 26 : null));
    const commonCtx = { commonStem: common ?? curCommon, stem: stem ?? curStem, measured: measures.length > 0 };
    const headerFigure = measures.length > 0 ? null : commonFigureProposal({
      boxes: r.common_figures,
      placement: r.common_figure_placement,
      state: r.common_figure_state,
      commonStem: commonCtx.commonStem,
      stem: commonCtx.stem,
      assets: it.pb_figure_assets,
      currentLayout: it.pb_figure_layout,
      emPx: emPxForHeader({
        emPx,
        originalWidthPx: size?.width ?? 0,
        originalRegion1k: img.originalRegion1k,
        headerWidthPx: img.setHeaderSize?.width ?? 0,
        headerRegion1k: img.setHeaderRegion1k,
      }),
      headerWidthPx: img.setHeaderSize?.width ?? 0,
    });
    const measuredFigure = anchorFigureWithBlank(applyCommonFigurePlacement(
      buildFigureProposal({
        measures,
        emPx,
        imageWidthPx: size?.width ?? 0,
        imageHeightPx: size?.height ?? 0,
        assets: it.pb_figure_assets,
        currentLayout: it.pb_figure_layout,
      }),
      r.common_figure_placement,
      commonCtx,
    ), stem ?? curStem);
    const markerBase = keepRuleText && typeof prev.stem === 'string' ? prev.stem : (stem ?? curStem);
    const unslotted = headerFigure
      ? { proposal: null, held: [] as FigureCropRequest[] }
      : holdUnslottedFigureCrops(measuredFigure, {
        slots: figureMarkerCount(markerBase),
        assetCount: orderedFigureAssets(it.pb_figure_assets).length,
      });
    const figure = headerFigure ?? unslotted.proposal;
    // 보기 안 그림이 원본에서 좌우로 나란하면 보기 2단으로 낸다. 이미 2단인 배치는 그림을 못 쟀어도 유지한다.
    if (figure && (bogiFigureColumns(stem ?? curStem, measures) === 2 || Number((it.pb_figure_layout as Rec | null)?.bogiColumns) === 2)) {
      figure.layout = { ...figure.layout, bogiColumns: 2 };
    }
    // 사장님이 직접 올리거나 고른 그림(반영 대기 출처 owner)은 AI 가 다시 잘라 바꾸지 않는다.
    if (figure && ownerStagedFigures(it.staged_changes)) {
      figure.crops = [];
      unslotted.held = [];
    }
    // 새로 등록할 그림이 있는데 본문에 그림 자리가 모자라면 마커를 붙인다.
    if (figure && !headerFigure && figure.crops.some((c) => c.reason === 'missing')) {
      const withMarkers = ensureFigureMarkers(markerBase, measures.length - unslotted.held.length);
      if (withMarkers !== markerBase) stem = withMarkers;
    }
    const figureRemovals = figureRemovalIndexes(r.non_problem_figures, it.pb_figure_assets, stem ?? curStem);
    // 표를 그림 한 장으로 바꿨으면 남는 칸 그림 자산은 뺀다.
    if (tableFig.stem !== null) {
      for (const a of orderedFigureAssets(it.pb_figure_assets).slice(measures.length)) {
        const idx = Number.parseInt(String(a.figure_index), 10);
        if (Number.isFinite(idx) && !figureRemovals.includes(idx)) figureRemovals.push(idx);
      }
      if (figure) {
        const gone = new Set(figureRemovals.map((i) => `idx:${i}`));
        figure.layout = { ...figure.layout, items: figure.layout.items.filter((x) => !gone.has(String(x.assetKey ?? ''))) };
      }
    }

    const trimOrNull = (v: unknown) => typeof v === 'string' && v.trim() && v.trim() !== '판단불가' ? v.trim() : null;
    const proposedAnswer = trimOrNull(r.proposed_answer) ??
      (it.math_status === 'issue'
        ? (trimOrNull(r.proposed_solution_answer) ?? trimOrNull(r.proposed_ai_answer) ??
          trimOrNull(prev.proposed_answer) ?? trimOrNull(it.solution_answer) ?? trimOrNull(it.ai_answer))
        : trimOrNull(prev.proposed_answer));
    const proposedAiAnswer = trimOrNull(r.proposed_ai_answer);
    // AI 가 새로 쓴 풀이·다시 옮긴 해설은 원본처럼 한 줄씩 보이게 줄마다 문단으로 나눠 둔다.
    const proposedAiSolution = solutionLinesToParagraphs(trimOrNull(r.proposed_ai_solution) ?? '') || null;
    // 정답이 통과했고 원본 해설도 이미 옮겨 둔 문항은 해설을 다시 옮기지 않는다(지시문 3번의 null 규칙을 모델이 어겨도 지킨다).
    const solutionSettled = !isPincette && curStem.trim().length > 0 && isSolutionSettled(it);
    const proposedSolAnswer = solutionSettled ? null : trimOrNull(r.proposed_solution_answer);
    const cleanedSolText = !solutionSettled && typeof r.proposed_solution_transcribed === 'string' &&
        r.proposed_solution_transcribed.trim()
      ? solutionLinesToParagraphs(
        cleanSolutionTranscribedText(r.proposed_solution_transcribed, it.problem_number, proposedSolAnswer ?? proposedAnswer ?? it.solution_answer),
      )
      : '';
    const proposedSolTranscribed = cleanedSolText || null;
    const correctedSolBox = normalizeBox(r.corrected_solution_bbox_1k);
    const mathReason = trimOrNull(r.math_reason) ?? trimOrNull(prev.math_reason);

    const hasText = !!(stem || common || choices || blankChoiceLabels);
    const rawEngineSymptom = typeof r.engine_issue === 'string' && r.engine_issue.trim() ? r.engine_issue.trim() : null;
    const isFakeEngine = rawEngineSymptom !== null &&
      isDataFixableSymptom(r.fix_reason, rawEngineSymptom, rawEngineSymptom, curStem, curCommon);
    const engineSymptom = isFakeEngine ? null : rawEngineSymptom;
    const effectiveTextSame = textSame || (!hasText && isFakeEngine);
    const fixProposal: Rec = {
      kind: hasText ? 'data' : figure || figureRemovals.length > 0 ? 'figure' : engineSymptom ? 'engine' : 'none',
      stem,
      common_stem: common,
      choices,
      blank_choice_labels: blankChoiceLabels,
      proposed_answer: proposedAnswer,
      proposed_ai_answer: proposedAiAnswer,
      proposed_ai_solution: proposedAiSolution,
      proposed_solution_answer: proposedSolAnswer,
      proposed_solution_transcribed: proposedSolTranscribed,
      corrected_solution_bbox_1k: correctedSolBox,
      math_reason: mathReason,
      reason: typeof r.fix_reason === 'string' && r.fix_reason.trim() ? r.fix_reason.trim() : null,
      reason_code: null,
      source: 'fix_pass',
      text_matches_original: effectiveTextSame,
      engine_issue: engineSymptom,
      figure_layout: figure?.layout ?? null,
      figure_crops: figure?.crops ?? [],
      figure_crops_unslotted: unslotted.held,
      figure_removals: figureRemovals,
      figure_measure: {
        figures: measures.map((m) => ({ bbox_1k: m.bbox, placement: m.placement, align: m.align, v2_state: m.v2State })),
        text_sample: r.text_sample ?? null,
        common_figure_placement: typeof r.common_figure_placement === 'string' ? r.common_figure_placement : null,
        common_figure_state: typeof r.common_figure_state === 'string' ? r.common_figure_state : null,
        em_px: emPx === null ? null : Math.round(emPx * 10) / 10,
        image_px: size ? [size.width, size.height] : null,
        region_1k: img.originalRegion1k,
        raw_page: img.originalRawPage,
        common_figures: Array.isArray(r.common_figures) ? r.common_figures : [],
        set_header_region_1k: img.setHeaderRegion1k,
        set_header_raw_page: img.setHeaderRawPage,
      },
      fix_pass_at: nowIso,
      created_at: nowIso,
    };
    if (keepRuleText && !hasText) {
      const prevStemContent = String(prev.stem ?? '')
        .replace(/\[(?:문단|박스시작|박스끝|보기시작|보기끝)\]/g, '')
        .trim();
      if (prevStemContent) {
        for (const k of ['kind', 'stem', 'common_stem', 'choices', 'blank_choice_labels', 'reason', 'reason_code', 'source']) {
          fixProposal[k] = prev[k] ?? null;
        }
        if (stem && !headerFigure && figure?.crops.some((c) => c.reason === 'missing')) fixProposal.stem = stem;
      }
    }

    // 본문·그림 수정이 전혀 필요 없고 조판 엔진 문제만 있는 문항은 바로 보류(held)로 전환한다.
    const autoHoldEngine = !hasText && !figure && !!engineSymptom &&
      it.quality_status !== 'approved' && it.quality_status !== 'held';
    const keepManualSol = it.solution_source === 'manual' && typeof it.solution_transcribed === 'string' && it.solution_transcribed.trim();
    const curQc = (it.quality_checks ?? {}) as Rec;
    const curSv = (curQc.solution_vision ?? {}) as Rec;
    const recoveredSol = !keepManualSol && !!(proposedSolAnswer || proposedSolTranscribed);
    const updatePatch: Rec = {
      fix_proposal: fixProposal,
      updated_at: nowIso,
      ...(proposedAiAnswer && (!it.ai_answer || it.ai_answer === '판단불가' || it.math_status === 'issue')
        ? {
          ai_answer: proposedAiAnswer,
          ...(proposedAiSolution ? { ai_solution: proposedAiSolution } : {}),
        }
        : {}),
      ...(recoveredSol
        ? {
          ...(proposedSolAnswer && (!it.solution_answer || curSv.found === false || it.math_status === 'issue')
            ? { solution_answer: proposedSolAnswer }
            : {}),
          ...(proposedSolTranscribed && (!it.solution_transcribed || curSv.found === false)
            ? { solution_transcribed: proposedSolTranscribed }
            : {}),
          solution_source: it.solution_source ?? 'textbook_vision',
          solution_extracted_at: nowIso,
          quality_checks: {
            ...curQc,
            solution_vision: {
              found: true,
              confidence: 'high',
              note: img.solutionPageImageDataUrl
                ? '해설 PDF 전체 페이지에서 블록·문항 대조로 탐색 완료'
                : (curSv.note ?? null),
            },
          },
        }
        : {}),
      ...(autoHoldEngine
        ? {
          quality_status: 'held',
          engine_held_at: nowIso,
          engine_held_by: auth.userId,
          engine_hold_note: engineSymptom,
        }
        : {}),
    };

    await auth.admin.from('textbook_problem_analyses').update(updatePatch).eq('crop_id', cid);
    if (recoveredSol) {
      await auth.admin
        .from('textbook_review_findings')
        .update({ status: 'resolved', resolution: 'auto_cleared', resolved_at: nowIso })
        .eq('crop_id', cid)
        .eq('check_key', 'ai_solution_vision')
        .in('status', ['open', 'held']);
    }
    const solPage = img.solutionPageRawPage ?? (Number(it.solution_raw_page) || 0);
    if (correctedSolBox && solPage > 0) {
      const { data: existingRef } = await auth.admin
        .from('textbook_problem_solution_refs')
        .select('crop_id,edited_at,continuation_regions')
        .eq('crop_id', cid)
        .maybeSingle();
      if (!existingRef) {
        await auth.admin.from('textbook_problem_solution_refs').insert({
          crop_id: cid,
          academy_id: academyId,
          source_kind: 'sol',
          raw_page: solPage,
          number_region_1k: correctedSolBox,
          content_region_1k: correctedSolBox,
          updated_at: nowIso,
        });
      } else if (solutionRefReplaceable(existingRef as Rec)) {
        await auth.admin
          .from('textbook_problem_solution_refs')
          .update({
            raw_page: solPage,
            content_region_1k: correctedSolBox,
            updated_at: nowIso,
          })
          .eq('crop_id', cid)
          .is('edited_at', null);
      }
    }
    if (isPincette) {
      const pincetteStem = stem ?? (typeof r.corrected_stem === 'string' && r.corrected_stem.trim()
        ? sanitizeProblemMarkup(scoreSeparate ? stripScoreMarks(r.corrected_stem) : r.corrected_stem.trim())
        : (curStem.trim() || null));
      const pincetteCommon = common ?? (typeof r.corrected_common_stem === 'string' && r.corrected_common_stem.trim()
        ? sanitizeProblemMarkup(r.corrected_common_stem.trim())
        : null);
      // 핀셋 결과도 반영 대기 값으로만 쌓는다. 문제은행·정답 반영은 소단원 확정 때 한다.
      const pincetteAns = proposedAnswer ?? proposedSolAnswer ?? proposedAiAnswer;
      const patch = pincettePatch({
        stem: pincetteStem,
        commonStem: pincetteCommon,
        choices,
        figureLayout: figure?.layout ?? null,
        answer: pincetteAns,
        solutionTranscribed: proposedSolTranscribed,
        solutionAnswer: proposedSolAnswer,
      });
      if (Object.keys(patch).length > 0) {
        const { error } = await auth.userClient.rpc('textbook_review_stage_changes', {
          p_crop_id: cid,
          p_patch: patch,
          p_source: 'ai',
          p_note: '핀셋 정밀 추출',
          p_math_status: pincetteAns ? 'clean' : null,
        });
        if (error) console.error('[textbook_problem_fix] pincette stage failed:', error.message);
      }
    }
    if (autoHoldEngine) {
      await auth.admin
        .from('textbook_review_findings')
        .update({ status: 'held' })
        .eq('crop_id', cid)
        .in('axis', ['fidelity', 'output'])
        .eq('status', 'open');
    }
    results.push({
      crop_id: cid,
      has_text_fix: !!(fixProposal.stem || fixProposal.common_stem || fixProposal.choices),
      has_math_fix: !!proposedAnswer,
      figures: measures.length,
      figure_crops: figure?.crops.length ?? 0,
      text_matches_original: textSame,
      held_engine: autoHoldEngine,
    });
  }

  return jsonResponse({ ok: true, processed: results.length, results, cost_usd: costUsd });
}
