import "dotenv/config";
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { createHash, randomUUID } from "node:crypto";
import { execFile as execFileCb } from "node:child_process";
import { promisify } from "node:util";
import { URL, fileURLToPath } from "node:url";
import { createClient } from "@supabase/supabase-js";
import sharp from "sharp";
import { attachFigureBounds } from './problem_bank/render_engine/xelatex_v2/figure_bounds.js';
import {
  renderPdfWithXeLatex,
  renderAnswerWithXeLatex,
} from "./problem_bank/render_engine/xelatex_v2/renderer.js";
import { createMathSvgRenderer } from "./problem_bank/render_engine/math/mathjax_svg_renderer.js";
import { renderThumbnailGroups } from "./problem_bank/preview_batch_fallback.js";
import { generateObjectiveDraftForQuestion } from "./problem_bank_extract_worker.js";
import { syncMiddleSchoolPresetForDocument } from "./problem_bank/naesin_preset.js";
import { readExamLayout } from "./problem_bank/school_exam/layout.js";
import { prepareExamReview } from "./problem_bank/school_exam/review_staging.js";
import {
  prepareMockReview,
  prepareMockReviewIdentity,
  previewMockSolutionRefs,
  publishMockReview,
} from "./mock_exam/review_staging.js";
import { applyQuestionOverride, borrowSetCommonFigure, overridePreviewKey } from "./problem_bank/preview_overrides.js";
import { applySlotValuesToQuestion } from "./mock_exam/slot_values.js";
import { slotValuesOf } from "./mock_exam/paper_slots.js";
import { explanationCardPageHeightMm } from "./problem_bank/explanation_card_page.js";
import {
  createConceptPageStore,
  createConceptPageWorker,
  renderPdfPagePng,
} from "./concept_source_page_worker.js";

const __api_dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__api_dirname, "..", "..");

function resolveBatchPreviewFont() {
  const kopubPath = path.resolve(
    REPO_ROOT,
    "apps",
    "yggdrasill",
    "assets",
    "fonts",
    "kopub",
    "KoPubWorldBatangProLight.otf",
  );
  if (fs.existsSync(kopubPath)) {
    return { family: "KoPubWorldBatangPro", path: kopubPath };
  }
  const hcrPath = path.resolve(
    REPO_ROOT,
    "apps",
    "yggdrasill",
    "assets",
    "fonts",
    "hancom",
    "HCRBatang.ttf",
  );
  if (fs.existsSync(hcrPath)) {
    return { family: "HCRBatang", path: hcrPath };
  }
  return { family: "Malgun Gothic", path: "" };
}

const execFileAsync = promisify(execFileCb);
import {
  generateQuestionPreviews,
  getStoredPreviewUrls,
  buildPreviewHtmlBatch,
  buildDocumentHtmlForPreview,
} from "./problem_bank_preview_service.js";
import {
  createUploadUrl as storageCreateUploadUrl,
  createDownloadUrl as storageCreateDownloadUrl,
  statObject as storageStatObject,
  uploadBytes as storageUploadBytes,
  removeObjectsByPrefix as storageRemoveByPrefix,
  removeObjectsByPrefixInFolder as storageRemoveByNamePrefix,
  buildTextbookStorageKey,
  buildTextbookCropStorageKey,
  DEFAULT_TEXTBOOK_BUCKET,
  DEFAULT_TEXTBOOK_CROPS_BUCKET,
  DEFAULT_TEXTBOOK_DRIVER,
} from "./storage/driver.js";
import {
  detectItemGeometryOnPage,
  detectProblemsOnPage,
  detectRpmSetHeadersOnPage,
  detectSsenBasicDrillOnPage,
  detectSuryeokMarksOnPage,
  detectSuryeokRangeHeadersOnPage,
  detectWonriMiddleStepHeadersOnPage,
  classifyWonriPage,
  mergeWonriMiddleStepHeaders,
  mergeSuryeokMarks,
  mergeSuryeokRangeHeaders,
  mergeItemGeometry,
  normalizeDetectResult,
  numberBboxesLookTemplated,
  overwriteItemGeometry,
  repairSuryeokItemRegions,
  shouldTreatWonriPageAsConcept,
  suryeokMarksNeedRepair,
  suryeokNumbersLookInterpolated,
  suryeokRangeHeadersMayBeMissing,
} from "./textbook/vlm_detect_client.js";
import {
  extractAnswersOnPage,
  normalizeAnswerResult,
} from "./textbook/vlm_answer_client.js";
import {
  extractAnswerLayoutOnPage,
  normalizeAnswerLayoutResult,
} from "./textbook/vlm_answer_layout_client.js";
import {
  answerLayoutMissingHalf,
  mergeAnswerLayoutHalf,
  remapAnswerLayoutHalf,
} from "./textbook/answer_layout_columns.js";
import {
  detectSolutionRefsOnPage,
  normalizeSolutionRefsResult,
} from "./textbook/vlm_solution_refs_client.js";
import { wrongBadgeLabels } from "./textbook/vlm_corner_guard.js";
import {
  detectSolutionBlocksOnPage,
  normalizeSolutionBlocksResult,
} from "./textbook/vlm_solution_blocks_client.js";
import { logVlmUsage } from "./textbook/vlm_usage_log.js";
import { normalizeProblemNumberKey } from "./textbook/problem_number_key.js";
import {
  currentAnswerRenderHashMap,
  partitionFreshAnswerRenderRows,
} from "./problem_bank/answer_render_freshness.js";
import {
  answerRenderKindForMode,
  effectiveQuestionMode,
  filterUidsBySnapshot,
  presetForcesOriginalMode,
  presetQuestionModeMap,
  presetSelectedQuestionUids,
  textbookAnswerKindNeedsRender,
} from "./problem_bank/homework_answer_prebake.js";
import {
  dropRowsCoveredByManualCrops,
  fetchManualMarkers,
  isMissingRegionSourceColumn,
  partitionStaleCrops,
  skippedCropIds,
} from "./textbook/manual_guard.js";
import {
  parseTocPages,
  normalizeTocResult,
} from "./textbook/vlm_toc_client.js";
import {
  classifyRpmSectionPages,
  normalizeGojaengiWorkbookResult,
  normalizeRpmSectionResult,
  normalizeWonriMiddleStructureResult,
} from "./textbook/vlm_rpm_section_client.js";
import {
  extractBodySolutionsOnPage,
  normalizeBodySolutionsResult,
} from "./textbook/vlm_body_solution_client.js";
import {
  extractWonriMiddleSolutionsOnPage,
  normalizeWonriMiddleSolutionResult,
  filterWonriMiddleItemsByBox,
  wonriMiddleLeadingRetryRegion,
  mapWonriMiddleItemsFromCrop,
} from "./textbook/vlm_wonri_middle_solution_client.js";
import { assessHandwritingSample } from "./textbook/handwriting_review_client.js";

const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_SERVICE_ROLE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
const API_PORT = Number.parseInt(process.env.PB_API_PORT || "8787", 10);
const API_HOST = process.env.PB_API_HOST || "0.0.0.0";
const API_KEY = (process.env.PB_API_KEY || "").trim();

if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
  console.error(
    "[pb-api] Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY in env",
  );
  process.exit(1);
}

const supa = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const answerMathRenderer = createMathSvgRenderer();

function sendJson(res, statusCode, body) {
  const payload = JSON.stringify(body);
  res.writeHead(statusCode, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": Buffer.byteLength(payload),
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type,x-api-key",
  });
  res.end(payload);
}

function notFound(res) {
  sendJson(res, 404, { ok: false, error: "not_found" });
}

function compact(value, max = 240) {
  const s = String(value ?? "")
    .replace(/\s+/g, " ")
    .trim();
  if (s.length <= max) return s;
  return `${s.slice(0, max)}...`;
}

async function readJson(req) {
  const chunks = [];
  for await (const chunk of req) {
    chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
  }
  const raw = Buffer.concat(chunks).toString("utf8").trim();
  if (!raw) return {};
  try {
    return JSON.parse(raw);
  } catch {
    throw new Error("invalid_json");
  }
}

function requireApiKey(req) {
  if (!API_KEY) return true;
  const incoming = String(req.headers["x-api-key"] || "").trim();
  return incoming === API_KEY;
}

function normalizeLimit(raw, fallback = 30, max = 100) {
  const n = Number.parseInt(String(raw || fallback), 10);
  if (!Number.isFinite(n) || n <= 0) return fallback;
  return Math.min(max, n);
}

function normalizeBool(raw, fallback = false) {
  if (raw == null) return fallback;
  if (typeof raw === "boolean") return raw;
  const s = String(raw).trim().toLowerCase();
  if (["1", "true", "yes", "y"].includes(s)) return true;
  if (["0", "false", "no", "n"].includes(s)) return false;
  return fallback;
}

function normalizeWhitespace(value) {
  return String(value || "")
    .replace(/\s+/g, " ")
    .trim();
}

function normalizePresetDisplayName(raw, fallback = "") {
  const normalized = normalizeWhitespace(raw);
  const safeFallback = normalizeWhitespace(fallback);
  const value = normalized || safeFallback;
  if (!value) return "";
  return value.slice(0, 120);
}

function normalizePresetKind(raw, fallback = "settings") {
  const value = String(raw || fallback || "settings")
    .trim()
    .toLowerCase();
  if (
    value === "assignment" ||
    value === "generated_assignment" ||
    value === "homework"
  ) {
    return "assignment";
  }
  return "settings";
}

function normalizeTemplateProfile(raw) {
  const s = String(raw || "")
    .trim()
    .toLowerCase();
  if (s === "gyeongsin" || s === "경신중") {
    return "gyeongsin";
  }
  if (s === "neungin" || s === "능인중") {
    return "neungin";
  }
  if (s === "daeryun" || s === "대륜중") {
    return "daeryun";
  }
  if (s === "dongdo" || s === "동도중") {
    return "dongdo";
  }
  if (s === "soseon" || s === "소선여중") {
    return "soseon";
  }
  if (s === "oseong" || s === "오성중") {
    return "oseong";
  }
  if (s === "jeonghwa" || s === "정화중") {
    return "jeonghwa";
  }
  if (s === "hwanggeum" || s === "황금중") {
    return "hwanggeum";
  }
  if (
    s === "csat" ||
    s === "mock" ||
    s === "naesin" ||
    s === "assignment" ||
    s === "homework" ||
    s === "review_compact"
  ) {
    return s === "homework" ? "assignment" : s;
  }
  return "naesin";
}

function templateProfileForPbExportsColumn(profile) {
  const normalized = normalizeTemplateProfile(profile);
  // DB check constraint currently allows only naesin/csat/mock.
  return normalized === "assignment" ||
    normalized === "review_compact" ||
    normalized === "gyeongsin" ||
    normalized === "neungin" ||
    normalized === "daeryun" ||
    normalized === "dongdo" ||
    normalized === "soseon" ||
    normalized === "oseong" ||
    normalized === "jeonghwa" ||
    normalized === "hwanggeum"
    ? "naesin"
    : normalized;
}

const CURRICULUM_CODES = new Set([
  "legacy_1to6",
  "k7_1997",
  "k7_2007",
  "rev_2009",
  "rev_2015",
  "rev_2022",
]);

const SOURCE_TYPE_CODES = new Set([
  "market_book",
  "lecture_book",
  "ebs_book",
  "school_past",
  "mock_past",
  "original_item",
]);

function normalizeCurriculumCode(raw, fallback = "") {
  const code = String(raw || "").trim();
  if (CURRICULUM_CODES.has(code)) return code;
  return fallback;
}

function normalizeSourceTypeCode(raw, fallback = "") {
  const code = String(raw || "").trim();
  if (SOURCE_TYPE_CODES.has(code)) return code;
  return fallback;
}

function normalizeSemesterLabel(raw) {
  const value = String(raw || "").trim();
  if (value === "1학기" || value === "2학기") return value;
  return "";
}

function normalizeExamTermLabel(raw) {
  const value = String(raw || "").trim();
  if (value === "중간" || value === "기말") return value;
  return "";
}

function normalizePaper(raw) {
  const v = String(raw || "")
    .trim()
    .toUpperCase();
  if (v === "A4" || v === "B4" || v === "8\uC808") return v;
  if (v === "8K" || v === "8JEOL") return "8\uC808";
  return "A4";
}

function normalizeMathEngine(raw) {
  const v = String(raw || "")
    .trim()
    .toLowerCase();
  if (v === "mathjax-svg") return "mathjax-svg";
  return "xelatex-v2";
}

function normalizeNumeric(raw, fallback, min, max) {
  const n = Number.parseFloat(String(raw ?? ""));
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, n));
}

function normalizeUuidListOrdered(raw) {
  if (!Array.isArray(raw)) return [];
  const seen = new Set();
  const out = [];
  for (const item of raw) {
    const id = String(item || "").trim();
    if (!isUuid(id) || seen.has(id)) continue;
    seen.add(id);
    out.push(id);
  }
  return out;
}

function normalizeJsonObject(raw, fallback = {}) {
  if (raw && typeof raw === "object" && !Array.isArray(raw)) {
    return raw;
  }
  return fallback;
}

function normalizeJsonArray(raw, fallback = []) {
  if (Array.isArray(raw)) return raw;
  return fallback;
}

function chunkArray(input, chunkSize = 200) {
  const safeChunk =
    Number.isFinite(chunkSize) && chunkSize > 0 ? chunkSize : 200;
  if (!Array.isArray(input) || input.length === 0) return [];
  const out = [];
  for (let i = 0; i < input.length; i += safeChunk) {
    out.push(input.slice(i, i + safeChunk));
  }
  return out;
}

function normalizeLayoutColumns(raw) {
  const v = String(raw ?? "").trim();
  if (v === "2" || v === "2\uB2E8" || v.toLowerCase() === "two") return 2;
  return 1;
}

function normalizeLayoutMode(raw) {
  const v = String(raw ?? "")
    .trim()
    .toLowerCase();
  if (v === "custom_columns" || v === "custom-columns" || v === "custom") {
    return "custom_columns";
  }
  return "legacy";
}

function normalizeMaxQuestionsPerPage(raw, columns) {
  const defaults = columns === 2 ? 8 : 4;
  const text = String(raw ?? "").trim();
  if (text === "많이" || text === "기본") return 99;
  const parsed = Number.parseInt(text, 10);
  if (!Number.isFinite(parsed) || parsed <= 0) return defaults;
  if (parsed >= 99) return 99;
  const allowed = columns === 2 ? [1, 2, 4, 6, 8, 99] : [1, 2, 3, 4, 99];
  if (allowed.includes(parsed)) return parsed;
  return defaults;
}

function normalizeColumnQuestionCounts(
  raw,
  layoutColumns,
  maxQuestionsPerPage,
) {
  if (!Array.isArray(raw)) return [];
  const targetColumns = Math.max(1, Number(layoutColumns || 1));
  const counts = raw
    .slice(0, targetColumns)
    .map((one) => Number.parseInt(String(one ?? ""), 10))
    .filter((one) => Number.isFinite(one) && one > 0);
  if (counts.length !== targetColumns) return [];
  const total = counts.reduce((sum, one) => sum + one, 0);
  if (total <= 0) return [];
  if (
    Number.isFinite(maxQuestionsPerPage) &&
    maxQuestionsPerPage > 0 &&
    total !== maxQuestionsPerPage
  ) {
    return [];
  }
  return counts;
}

function normalizePageColumnQuestionCounts(raw, layoutColumns) {
  if (!Array.isArray(raw)) return [];
  if (Number(layoutColumns || 1) !== 2) return [];
  const out = [];
  for (const one of raw) {
    if (!one || typeof one !== "object") continue;
    const pageIndexRaw = Number.parseInt(
      String(one.pageIndex ?? one.page ?? one.pageNo ?? one.pageNumber ?? ""),
      10,
    );
    const leftRaw = Number.parseInt(
      String(one.left ?? one.leftCount ?? one.col1 ?? one.l ?? ""),
      10,
    );
    const rightRaw = Number.parseInt(
      String(one.right ?? one.rightCount ?? one.col2 ?? one.r ?? ""),
      10,
    );
    if (!Number.isFinite(leftRaw) || !Number.isFinite(rightRaw)) continue;
    if (leftRaw < 0 || rightRaw < 0) continue;
    const pageIndex = Number.isFinite(pageIndexRaw)
      ? Math.max(0, pageIndexRaw - 1)
      : out.length;
    if (leftRaw + rightRaw <= 0) continue;
    out.push({
      pageIndex: pageIndex + 1,
      left: leftRaw,
      right: rightRaw,
    });
  }
  const dedup = new Map();
  for (const one of out) {
    dedup.set(one.pageIndex, one);
  }
  return [...dedup.values()].sort((a, b) => a.pageIndex - b.pageIndex);
}

function normalizeTitlePageIndices(raw) {
  const out = new Set([1]);
  if (Array.isArray(raw)) {
    for (const one of raw) {
      const page = Number.parseInt(String(one ?? ""), 10);
      if (!Number.isFinite(page) || page < 1) continue;
      out.add(page);
    }
  }
  return [...out].sort((a, b) => a - b);
}

function normalizeTitlePageHeaders(
  raw,
  titlePageIndices,
  fallbackTitle = "수학 영역",
) {
  const titlePages = normalizeTitlePageIndices(titlePageIndices);
  const titlePageSet = new Set(titlePages);
  const out = new Map();
  if (Array.isArray(raw)) {
    for (const one of raw) {
      if (!one || typeof one !== "object") continue;
      const page = Number.parseInt(
        String(one.page ?? one.pageIndex ?? one.pageNo ?? one.pageNumber ?? ""),
        10,
      );
      if (!Number.isFinite(page) || page < 1) continue;
      if (!titlePageSet.has(page)) continue;
      const title = String(one.title ?? one.subjectTitleText ?? "")
        .replace(/\s+/g, " ")
        .trim();
      const subtitle = String(one.subtitle ?? one.subTitle ?? one.sub ?? "")
        .replace(/\s+/g, " ")
        .trim();
      if (!title && !subtitle) continue;
      out.set(page, { page, title, subtitle });
    }
  }
  const defaultTitle =
    String(fallbackTitle || "수학 영역")
      .replace(/\s+/g, " ")
      .trim() || "수학 영역";
  const pageOneTitle = out.get(1)?.title || defaultTitle;
  for (const page of titlePages) {
    const prev = out.get(page);
    const title = String(prev?.title || "").trim() || pageOneTitle;
    out.set(page, {
      page,
      title,
      subtitle: String(prev?.subtitle || "")
        .replace(/\s+/g, " ")
        .trim(),
    });
  }
  return [...out.values()].sort((a, b) => a.page - b.page);
}

function normalizeCoverPageItems(rawItems, fallbackItems = []) {
  const src = Array.isArray(rawItems) ? rawItems : [];
  const out = [];
  for (const one of src) {
    if (!one || typeof one !== "object") continue;
    const name = normalizeWhitespace(one.name || one.label || "");
    const pages = normalizeWhitespace(one.pages || one.pageRange || "");
    if (!name && !pages) continue;
    out.push({ name, pages });
    if (out.length >= 24) break;
  }
  if (out.length > 0) return out;
  return (Array.isArray(fallbackItems) ? fallbackItems : [])
    .map((one) => ({
      name: normalizeWhitespace(one?.name || one?.label || ""),
      pages: normalizeWhitespace(one?.pages || one?.pageRange || ""),
    }))
    .filter((one) => one.name || one.pages)
    .slice(0, 24);
}

function normalizeCoverPageTexts(raw, defaults = {}) {
  const src = raw && typeof raw === "object" ? raw : {};
  const seed = defaults && typeof defaults === "object" ? defaults : {};
  const defaultElectiveItemsSrc = Array.isArray(seed.electiveItems)
    ? seed.electiveItems
    : [];
  const defaultElectiveItems = [0, 1, 2].map((index) => {
    const item =
      defaultElectiveItemsSrc[index] &&
      typeof defaultElectiveItemsSrc[index] === "object"
      ? defaultElectiveItemsSrc[index]
      : {};
    const fallbackName =
      index === 0 ? "확률과 통계" : index === 1 ? "미적분" : "기하";
    const fallbackPages =
      index === 0 ? "9~12쪽" : index === 1 ? "13~16쪽" : "17~20쪽";
    return {
      name: normalizeWhitespace(item.name || fallbackName) || fallbackName,
      pages: normalizeWhitespace(item.pages || fallbackPages) || fallbackPages,
    };
  });
  const defaultCommonItems = Array.isArray(seed.commonItems)
    ? normalizeCoverPageItems(seed.commonItems, [])
    : [];
  const topTitle =
    normalizeWhitespace(
      src.topTitle || seed.topTitle || "2026학년도 대학수학능력시험 문제지",
    ) || "2026학년도 대학수학능력시험 문제지";
  const subjectTitle =
    normalizeWhitespace(src.subjectTitle || seed.subjectTitle || "수학 영역") ||
    "수학 영역";
  const handwritingPhrase =
    normalizeWhitespace(
      src.handwritingPhrase ||
        seed.handwritingPhrase ||
        "이 많은 별빛이 내린 언덕 위에",
    ) || "이 많은 별빛이 내린 언덕 위에";
  const fallbackGroups = [
    {
      label:
        normalizeWhitespace(
          src.commonLabel || seed.commonLabel || "공통과목",
        ) || "공통과목",
      pageRange:
        normalizeWhitespace(
          src.commonPageRange ||
            src.commonPages ||
            seed.commonPageRange ||
            "1~12쪽",
        ) || "1~12쪽",
      items: normalizeCoverPageItems(src.commonItems, defaultCommonItems),
    },
    {
      label:
        normalizeWhitespace(
          src.electiveLabel || seed.electiveLabel || "선택과목",
        ) || "선택과목",
      pageRange: normalizeWhitespace(
        src.electivePageRange ||
          src.electivePages ||
          seed.electivePageRange ||
          "",
      ),
      items: normalizeCoverPageItems(src.electiveItems, defaultElectiveItems),
    },
  ];
  const hasExplicitGroups = Array.isArray(src.subjectGroups);
  let subjectGroups = [];
  if (hasExplicitGroups) {
    const rawGroups = Array.isArray(src.subjectGroups) ? src.subjectGroups : [];
    subjectGroups = rawGroups
      .filter((group) => group && typeof group === "object")
      .map((group, index) => {
        const fallbackLabel =
          normalizeWhitespace(
          fallbackGroups[index]?.label || `대분류 ${index + 1}`,
        ) || `대분류 ${index + 1}`;
        return {
          label: normalizeWhitespace(group.label || "") || fallbackLabel,
          pageRange: normalizeWhitespace(group.pageRange || group.pages || ""),
          items: normalizeCoverPageItems(group.items, []),
        };
      })
      .slice(0, 24);
  } else {
    subjectGroups = fallbackGroups;
  }
  const commonGroup = subjectGroups[0] || fallbackGroups[0];
  const electiveGroup = subjectGroups[1] || fallbackGroups[1];
  const commonLabel = commonGroup.label || "공통과목";
  const commonPageRange = commonGroup.pageRange || "1~12쪽";
  const commonItems = normalizeCoverPageItems(
    commonGroup.items,
    defaultCommonItems,
  );
  const electiveLabel = electiveGroup.label || "선택과목";
  const electivePageRange = normalizeWhitespace(electiveGroup.pageRange || "");
  const electiveItems = normalizeCoverPageItems(
    electiveGroup.items,
    defaultElectiveItems,
  );
  const organization =
    normalizeWhitespace(
      src.organization ||
        src.organizationName ||
        seed.organization ||
        "한국교육과정평가원",
    ) || "한국교육과정평가원";
  const examDate = normalizeWhitespace(src.examDate ?? seed.examDate ?? "");
  const coverExamTitle = normalizeWhitespace(
    src.coverExamTitle ?? seed.coverExamTitle ?? "",
  );
  const headerExamTitle = normalizeWhitespace(
    src.headerExamTitle ?? seed.headerExamTitle ?? "",
  );
  const subjectName = normalizeWhitespace(
    src.subjectName ?? seed.subjectName ?? "",
  );
  const objectiveCount = normalizeWhitespace(
    src.objectiveCount ?? seed.objectiveCount ?? "",
  );
  const subjectiveCount = normalizeWhitespace(
    src.subjectiveCount ?? seed.subjectiveCount ?? "",
  );
  const essayCount = normalizeWhitespace(
    src.essayCount ?? seed.essayCount ?? "",
  );
  const periodLabel = normalizeWhitespace(
    src.periodLabel ?? seed.periodLabel ?? "",
  );
  const subjectCode = normalizeWhitespace(
    src.subjectCode ?? seed.subjectCode ?? "",
  );
  const sheetTypeLabel = normalizeWhitespace(
    src.sheetTypeLabel ?? seed.sheetTypeLabel ?? "",
  );
  const objectiveScore = normalizeWhitespace(
    src.objectiveScore ?? seed.objectiveScore ?? "",
  );
  const essayScore = normalizeWhitespace(
    src.essayScore ?? seed.essayScore ?? "",
  );
  const totalPageCount = normalizeWhitespace(
    src.totalPageCount ?? seed.totalPageCount ?? "",
  );
  const footerLabel = normalizeWhitespace(
    src.footerLabel ?? seed.footerLabel ?? "",
  );
  const pageStartNumber = normalizeWhitespace(
    src.pageStartNumber ?? seed.pageStartNumber ?? "",
  );
  const hasExplicitQuickAnswerTopText =
    src.quickAnswerTopText !== undefined || seed.quickAnswerTopText !== undefined;
  const quickAnswerTopText = normalizeWhitespace(
    src.quickAnswerTopText ?? seed.quickAnswerTopText ?? "",
  );
  const rawCoverBlank = src.includeCoverBlankPage ?? seed.includeCoverBlankPage;
  const hasExplicitCoverBlank =
    rawCoverBlank !== undefined &&
    rawCoverBlank !== null &&
    rawCoverBlank !== "";
  const includeCoverBlankPage = hasExplicitCoverBlank
    ? normalizeBool(rawCoverBlank, true)
    : undefined;
  return {
    topTitle,
    subjectTitle,
    handwritingPhrase,
    commonLabel,
    commonPageRange,
    commonItems,
    electiveLabel,
    electivePageRange,
    electiveItems,
    subjectGroups,
    organization,
    ...(examDate ? { examDate } : {}),
    ...(coverExamTitle ? { coverExamTitle } : {}),
    ...(headerExamTitle ? { headerExamTitle } : {}),
    ...(subjectName ? { subjectName } : {}),
    ...(objectiveCount ? { objectiveCount } : {}),
    ...(subjectiveCount ? { subjectiveCount } : {}),
    ...(essayCount ? { essayCount } : {}),
    ...(periodLabel ? { periodLabel } : {}),
    ...(subjectCode ? { subjectCode } : {}),
    ...(sheetTypeLabel ? { sheetTypeLabel } : {}),
    ...(objectiveScore ? { objectiveScore } : {}),
    ...(essayScore ? { essayScore } : {}),
    ...(totalPageCount ? { totalPageCount } : {}),
    ...(footerLabel ? { footerLabel } : {}),
    ...(pageStartNumber ? { pageStartNumber } : {}),
    ...(hasExplicitQuickAnswerTopText ? { quickAnswerTopText } : {}),
    ...(includeCoverBlankPage !== undefined ? { includeCoverBlankPage } : {}),
  };
}

function normalizeAnchorPage(raw) {
  const v = String(raw || "")
    .trim()
    .toLowerCase();
  if (!v || v === "first" || v === "1") return "first";
  if (v === "all" || v === "every") return "all";
  const n = Number.parseInt(v, 10);
  if (Number.isFinite(n) && n >= 1) return n;
  return "first";
}

function normalizeColumnLabelAnchors(raw, layoutColumns) {
  if (!Array.isArray(raw)) return [];
  const maxColumns = Math.max(1, Number(layoutColumns || 1));
  const out = [];
  for (const one of raw) {
    if (!one || typeof one !== "object") continue;
    const columnIndex = Number.parseInt(String(one.columnIndex ?? ""), 10);
    if (
      !Number.isFinite(columnIndex) ||
      columnIndex < 0 ||
      columnIndex >= maxColumns
    )
      continue;
    const parsedRowIndex = Number.parseInt(String(one.rowIndex ?? ""), 10);
    const rowIndex =
      Number.isFinite(parsedRowIndex) && parsedRowIndex >= 0
      ? parsedRowIndex
      : 0;
    const label = String(one.label || one.text || "")
      .replace(/\s+/g, " ")
      .trim();
    const sourceRaw = String(one.source || "")
      .trim()
      .toLowerCase();
    // 'suppressed' 마커는 사용자가 × 로 제거한 slot. label 은 비어있지만 entry 가 있어야
    //   다음 렌더링에서 auto 재생성을 차단할 수 있다.
    const isSuppressed = sourceRaw === "suppressed";
    if (!label && !isSuppressed) continue;
    const topPt = Number.parseFloat(String(one.topPt ?? ""));
    const paddingTopPt = Number.parseFloat(String(one.paddingTopPt ?? ""));
    const source = isSuppressed
      ? "suppressed"
      : sourceRaw === "auto"
        ? "auto"
        : "manual";
    out.push({
      columnIndex,
      rowIndex,
      label,
      source,
      page: normalizeAnchorPage(one.page),
      topPt: Number.isFinite(topPt) ? topPt : 8,
      paddingTopPt: Number.isFinite(paddingTopPt) ? paddingTopPt : 46,
    });
  }
  return out;
}

function normalizeAlignPolicy(raw) {
  const src = raw && typeof raw === "object" ? raw : {};
  const pairRaw = String(src.pairAlignment || src.pairMode || "")
    .trim()
    .toLowerCase();
  return {
    pairAlignment: pairRaw === "none" ? "none" : "row",
    skipAnchorRows: src.skipAnchorRows !== false,
  };
}

function normalizeQuestionMode(raw) {
  const v = String(raw || "")
    .trim()
    .toLowerCase();
  if (v === "objective" || v === "\uAC1D\uAD00\uC2DD" || v === "mcq")
    return "objective";
  if (v === "subjective" || v === "\uC8FC\uAD00\uC2DD") return "subjective";
  if (v === "essay" || v === "\uC11C\uC220\uD615") return "essay";
  return "original";
}

function normalizeQuestionNumberPlacement(raw, fallback = "inline") {
  const v = String(raw || "")
    .trim()
    .toLowerCase();
  if (v === "above" || v === "top" || v === "block") return "above";
  return fallback === "above" ? "above" : "inline";
}

function normalizeQuestionNumberFormat(raw, fallback = "source") {
  const v = String(raw || "")
    .trim()
    .toLowerCase();
  if (v === "two_digit" || v === "two-digit" || v === "2digit" || v === "02") {
    return "two_digit";
  }
  return fallback === "two_digit" ? "two_digit" : "source";
}

function normalizeQuestionModeMap(raw, selectedIds, fallbackMode = "original") {
  const out = {};
  const src = raw && typeof raw === "object" ? raw : {};
  for (const id of selectedIds) {
    const mode = normalizeQuestionMode(src[id] || fallbackMode);
    out[id] = mode;
  }
  return out;
}

function normalizeQuestionScoreMap(raw, selectedIds, fallbackScores = {}) {
  const out = {};
  const src = raw && typeof raw === "object" ? raw : {};
  const fallback =
    fallbackScores && typeof fallbackScores === "object" ? fallbackScores : {};
  for (const id of selectedIds) {
    const candidate = src[id] ?? fallback[id];
    const parsed = Number.parseFloat(String(candidate ?? ""));
    if (!Number.isFinite(parsed) || parsed < 0) continue;
    out[id] = Math.min(999, parsed);
  }
  return out;
}

function questionScoreFromMeta(metaRaw) {
  const meta = metaRaw && typeof metaRaw === "object" ? metaRaw : {};
  if (Array.isArray(meta.score_parts)) {
    const total = meta.score_parts.reduce((sum, item) => {
      const value = item && typeof item === "object" ? item.value : null;
      const parsed = Number.parseFloat(String(value ?? ""));
      return Number.isFinite(parsed) && parsed > 0 ? sum + parsed : sum;
    }, 0);
    if (total > 0) return total;
  }
  const parsed = Number.parseFloat(
    String(meta.score_point ?? meta.scorePoint ?? ""),
  );
  return Number.isFinite(parsed) && parsed > 0 ? parsed : null;
}

function questionScoreMapFromRows(questionRows, selectedQuestionUidsOrdered) {
  const byKey = new Map();
  for (const row of Array.isArray(questionRows) ? questionRows : []) {
    const uid = String(row?.question_uid || "").trim();
    const id = String(row?.id || "").trim();
    if (uid) byKey.set(uid, row);
    if (id) byKey.set(id, row);
  }
  const out = {};
  for (const uid of selectedQuestionUidsOrdered) {
    const row = byKey.get(uid);
    const score = questionScoreFromMeta(row?.meta);
    if (score != null) out[uid] = Math.min(999, score);
  }
  return out;
}

function normalizeSelectedQuestionIdsOrdered(raw, fallbackSelectedIds) {
  const fallback = Array.isArray(fallbackSelectedIds)
    ? fallbackSelectedIds.filter((v) => isUuid(v))
    : [];
  const src = Array.isArray(raw) ? raw.filter((v) => isUuid(v)) : [];
  if (src.length === 0) return fallback;
  const set = new Set(fallback);
  const ordered = src.filter((id) => set.has(id));
  const orderedSet = new Set(ordered);
  for (const id of fallback) {
    if (!orderedSet.has(id)) ordered.push(id);
  }
  return ordered;
}

function normalizeLayoutTuning(rawLayoutTuning, options = {}) {
  const src =
    rawLayoutTuning && typeof rawLayoutTuning === "object"
    ? rawLayoutTuning
    : {};
  return {
    pageMargin: normalizeNumeric(
      src.pageMargin ?? options.pageMargin,
      46,
      20,
      96,
    ),
    columnGap: normalizeNumeric(src.columnGap ?? options.columnGap, 18, 0, 72),
    questionGap: normalizeNumeric(
      src.questionGap ?? options.questionGap,
      12,
      0,
      64,
    ),
    numberLaneWidth: normalizeNumeric(
      src.numberLaneWidth ?? options.numberLaneWidth,
      26,
      10,
      80,
    ),
    numberGap: normalizeNumeric(src.numberGap ?? options.numberGap, 6, 0, 30),
    hangingIndent: normalizeNumeric(
      src.hangingIndent ?? options.hangingIndent,
      22,
      0,
      96,
    ),
    lineHeight: normalizeNumeric(
      src.lineHeight ?? options.lineHeight,
      15.4,
      10,
      32,
    ),
    choiceSpacing: normalizeNumeric(
      src.choiceSpacing ?? options.choiceSpacing,
      2.2,
      0,
      24,
    ),
  };
}

function normalizeFigureQuality(rawFigureQuality, options = {}) {
  const src =
    rawFigureQuality && typeof rawFigureQuality === "object"
    ? rawFigureQuality
    : {};
  const targetDpi = Math.round(
    normalizeNumeric(src.targetDpi ?? options.targetDpi, 450, 300, 1200),
  );
  const minDpi = Math.round(
    normalizeNumeric(src.minDpi ?? options.minDpi, 300, 180, targetDpi),
  );
  return { targetDpi, minDpi };
}

const EXPORT_RENDER_CONFIG_VERSION = "pb_render_v103_subq_wrap_27";
// V2 (xelatex-v2) 엔진 전용 캐시 네임스페이스. V1 의 캐시/렌더 결과와 절대로 충돌하지
//   않도록 완전히 별도의 키를 사용한다. 새 매크로(\YggV2InlineMath, 한글 시각 중심 정렬,
//   수식 줄 strut 대칭, 박스 안팎 통일)가 들어 있는 xelatex_v2/ 파이프라인 결과물의
//   캐시 키 prefix 로 쓰인다.
const EXPORT_RENDER_CONFIG_VERSION_V2 = "pb_render_v5_ind_set_split_1";
const DEFAULT_TITLE_PAGE_TOP_TEXT = "2026학년도 대학수학능력시험 문제지";
const DEFAULT_TITLE_PAGE_GOAL_TEXT = "다시 풀기";

const QUESTION_COPY_SELECT_COLUMNS = [
  "id",
  "academy_id",
  "document_id",
  "source_page",
  "source_order",
  "question_number",
  "question_type",
  "stem",
  "choices",
  "figure_refs",
  "equations",
  "source_anchors",
  "confidence",
  "flags",
  "is_checked",
  "is_published",
  "reviewed_by",
  "reviewed_at",
  "reviewer_notes",
  "meta",
  "curriculum_code",
  "source_type_code",
  "school_level",
  "grade_key",
  "course_key",
  "course_label",
  "grade_label",
  "exam_year",
  "semester_label",
  "exam_term_label",
  "school_name",
  "publisher_name",
  "material_name",
  "classification_detail",
  "allow_objective",
  "allow_subjective",
  "objective_choices",
  "objective_answer_key",
  "subjective_answer",
  "objective_generated",
].join(",");

function normalizeExportRenderConfig(
  options,
  selectedQuestionUids,
  defaults = {},
) {
  const src = options && typeof options === "object" ? options : {};
  const layoutColumns = normalizeLayoutColumns(
    src.layoutColumns ||
      src.layout_columns ||
      src.columnCount ||
      src.columns ||
      defaults.layoutColumns ||
      1,
  );
  const maxQuestionsPerPage = normalizeMaxQuestionsPerPage(
    src.maxQuestionsPerPage ||
      src.max_questions_per_page ||
      src.perPage ||
      src.questionsPerPage ||
      defaults.maxQuestionsPerPage ||
      "",
    layoutColumns,
  );
  const layoutMode = normalizeLayoutMode(
    src.layoutMode || defaults.layoutMode || "legacy",
  );
  const columnQuestionCounts = normalizeColumnQuestionCounts(
    src.columnQuestionCounts,
    layoutColumns,
    maxQuestionsPerPage,
  );
  const columnLabelAnchors = normalizeColumnLabelAnchors(
    src.columnLabelAnchors,
    layoutColumns,
  );
  const pageColumnQuestionCounts = normalizePageColumnQuestionCounts(
    src.pageColumnQuestionCounts || src.pageColumnCounts,
    layoutColumns,
  );
  const titlePageIndices = normalizeTitlePageIndices(
    src.titlePageIndices || src.titlePages,
  );
  const alignPolicy = normalizeAlignPolicy(src.alignPolicy);
  const questionMode = normalizeQuestionMode(
    src.questionMode || src.question_mode || src.mode || defaults.questionMode,
  );
  const selectedQuestionUidsOrdered = normalizeSelectedQuestionIdsOrdered(
    src.selectedQuestionUidsOrdered || src.selectedQuestionIdsOrdered,
    selectedQuestionUids,
  );
  const questionModeByQuestionUid = normalizeQuestionModeMap(
    src.questionModeByQuestionUid || src.questionModeByQuestionId,
    selectedQuestionUidsOrdered,
    questionMode,
  );
  const includeQuestionScore = normalizeBool(
    src.includeQuestionScore ?? src.includeScore,
    normalizeBool(defaults.includeQuestionScore, false),
  );
  const questionScoreByQuestionUid = normalizeQuestionScoreMap(
    src.questionScoreByQuestionUid || src.questionScoreByQuestionId,
    selectedQuestionUidsOrdered,
    defaults.questionScoreByQuestionUid || defaults.questionScoreByQuestionId,
  );
  const subjectTitleText =
    String(
      src.subjectTitleText ||
        defaults.subjectTitleText ||
        "\uC218\uD559 \uC601\uC5ED",
    )
      .replace(/\s+/g, " ")
      .trim() || "\uC218\uD559 \uC601\uC5ED";
  const titlePageTopText =
    String(
      src.titlePageTopText ||
        defaults.titlePageTopText ||
        DEFAULT_TITLE_PAGE_TOP_TEXT,
    )
      .replace(/\s+/g, " ")
    .trim() || DEFAULT_TITLE_PAGE_TOP_TEXT;
  const titlePageGoalText =
    String(
      src.titlePageGoalText ||
        defaults.titlePageGoalText ||
        DEFAULT_TITLE_PAGE_GOAL_TEXT,
    )
      .replace(/\s+/g, " ")
      .trim() || DEFAULT_TITLE_PAGE_GOAL_TEXT;
  const timeLimitText = String(
    src.timeLimitText || src.examTimeLimitText || defaults.timeLimitText || "",
  )
    .replace(/\s+/g, " ")
    .trim();
  const includeAcademyLogo = normalizeBool(
    src.includeAcademyLogo ?? src.showAcademyLogo,
    normalizeBool(defaults.includeAcademyLogo, false),
  );
  const includeCoverPage = normalizeBool(
    src.includeCoverPage ?? src.coverPage,
    normalizeBool(defaults.includeCoverPage, false),
  );
  const hidePreviewHeader = normalizeBool(
    src.hidePreviewHeader ?? src.hideDocumentHeader ?? src.previewHideHeader,
    normalizeBool(defaults.hidePreviewHeader, false),
  );
  const hideQuestionNumber = normalizeBool(
    src.hideQuestionNumber ?? src.previewHideQuestionNumber,
    normalizeBool(defaults.hideQuestionNumber, false),
  );
  const coverPageTexts = normalizeCoverPageTexts(
    src.coverPageTexts || src.coverTexts || src.coverPageTextConfig,
    defaults.coverPageTexts,
  );
  const titlePageHeaders = normalizeTitlePageHeaders(
    src.titlePageHeaders || src.titleHeaders,
    titlePageIndices,
    subjectTitleText,
  );
  // 클라이언트(Flutter) 가 '새로고침' 이나 'PDF 생성' 시 true 로 넘겨주는 플래그.
  //   true 이면 렌더 엔진은 객관식/유형 전환 기반 자동 라벨을 더 이상 생성하지 않고,
  //   columnLabelAnchors 에 들어있는 항목만 그대로 사용한다.
  //   (최초 미리보기 생성 경로에서는 이 플래그가 없으므로 기존 auto-gen 동작 유지)
  const disableAutoLabels = normalizeBool(
    src.disableAutoLabels ??
      src.suppressAutoLabels ??
      src.disableAutoColumnLabels,
    normalizeBool(defaults.disableAutoLabels, false),
  );
  const profileHint = normalizeTemplateProfile(
    src.templateProfile || defaults.templateProfile,
  );
  const defaultCoverBlankForProfile =
    profileHint === "mock" ||
    profileHint === "csat" ||
    profileHint === "gyeongsin" ||
    profileHint === "naesin";
  const rawCoverBlank =
    src.includeCoverBlankPage ??
    src.coverBlankPage ??
    coverPageTexts?.includeCoverBlankPage ??
    defaults.includeCoverBlankPage ??
    defaults.coverPageTexts?.includeCoverBlankPage;
  const includeCoverBlankPage =
    rawCoverBlank !== undefined && rawCoverBlank !== null && rawCoverBlank !== ""
      ? normalizeBool(rawCoverBlank, defaultCoverBlankForProfile)
      : defaultCoverBlankForProfile;
  const questionNumberPlacement = normalizeQuestionNumberPlacement(
    src.questionNumberPlacement ?? src.question_number_placement,
    defaults.questionNumberPlacement ||
      (profileHint === "assignment" ? "above" : "inline"),
  );
  const questionNumberFormat = normalizeQuestionNumberFormat(
    src.questionNumberFormat ?? src.question_number_format,
    defaults.questionNumberFormat ||
      (profileHint === "assignment" ? "two_digit" : "source"),
  );
  const renumberQuestions = normalizeBool(
    src.renumberQuestions ?? src.renumber_questions,
    normalizeBool(
      defaults.renumberQuestions ?? defaults.renumber_questions,
      false,
    ),
  );
  // mathEngine 을 미리 결정해 V2 (xelatex-v2) 엔진이 선택되면 렌더 캐시 namespace 자체를
  //   별도(EXPORT_RENDER_CONFIG_VERSION_V2)로 분리한다. V1 결과물이 절대로 V2 캐시에
  //   섞이지 않도록 한다.
  const mathEngineRaw = String(src.mathEngine || "")
    .trim()
    .toLowerCase();
  const mathEngineNormalized =
    mathEngineRaw === "mathjax-svg" ? "mathjax-svg" : "xelatex-v2";
  const isV2Engine = mathEngineNormalized === "xelatex-v2";
  const naesinLinkKey = String(
    src.naesinLinkKey ||
      src.naesin_link_key ||
      defaults.naesinLinkKey ||
      defaults.naesin_link_key ||
      "",
  ).trim();
  const mockExamLinkKey = String(
    src.mockExamLinkKey ||
      src.mock_exam_link_key ||
      defaults.mockExamLinkKey ||
      defaults.mock_exam_link_key ||
      "",
  ).trim();
  const mockExamMeta =
    src.mockExamMeta && typeof src.mockExamMeta === "object"
      ? normalizeJsonObject(src.mockExamMeta, {})
      : defaults.mockExamMeta && typeof defaults.mockExamMeta === "object"
        ? normalizeJsonObject(defaults.mockExamMeta, {})
        : null;
  return {
    // Force server-side renderer to latest stable path even if older app build
    // sends a stale renderConfigVersion.
    renderConfigVersion: isV2Engine
      ? EXPORT_RENDER_CONFIG_VERSION_V2
      : EXPORT_RENDER_CONFIG_VERSION,
    layoutColumns,
    maxQuestionsPerPage,
    layoutMode,
    columnQuestionCounts,
    pageColumnQuestionCounts,
    columnLabelAnchors,
    titlePageIndices,
    titlePageHeaders,
    includeCoverPage,
    includeCoverBlankPage,
    hidePreviewHeader,
    hideQuestionNumber,
    questionNumberPlacement,
    questionNumberFormat,
    renumberQuestions,
    coverPageTexts,
    alignPolicy,
    questionMode,
    layoutTuning: normalizeLayoutTuning(src.layoutTuning, src),
    figureQuality: normalizeFigureQuality(src.figureQuality, src),
    subjectTitleText,
    titlePageTopText,
    titlePageGoalText,
    timeLimitText,
    includeAcademyLogo,
    includeQuestionScore,
    questionScoreByQuestionUid,
    font:
      src.font && typeof src.font === "object"
        ? {
            family: String(src.font.family || "").trim(),
            size: normalizeNumeric(src.font.size, 11.3, 8, 28),
          }
        : {
            family: "",
            size: 11.3,
          },
    selectedQuestionUidsOrdered,
    questionModeByQuestionUid,
    // Legacy aliases kept during rollout.
    selectedQuestionIdsOrdered: selectedQuestionUidsOrdered,
    questionModeByQuestionId: questionModeByQuestionUid,
    questionScoreByQuestionId: questionScoreByQuestionUid,
    hideDocumentHeader: hidePreviewHeader,
    mathEngine: mathEngineNormalized || undefined,
    disableAutoLabels,
    ...(naesinLinkKey ? { naesinLinkKey } : {}),
    ...(mockExamLinkKey ? { mockExamLinkKey } : {}),
    ...(mockExamMeta ? { mockExamMeta } : {}),
  };
}

function canonicalizeJson(value) {
  if (Array.isArray(value)) {
    return value.map((item) => canonicalizeJson(item));
  }
  if (value && typeof value === "object") {
    const out = {};
    for (const key of Object.keys(value).sort()) {
      out[key] = canonicalizeJson(value[key]);
    }
    return out;
  }
  return value;
}

function computeRenderHash(renderPayload) {
  const canonical = JSON.stringify(canonicalizeJson(renderPayload));
  return createHash("sha256").update(canonical).digest("hex");
}

function isUuid(v) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(
    String(v || "").trim(),
  );
}

function buildDerivedSourceFilename(sourceFilename) {
  const raw = String(sourceFilename || "").trim();
  if (!raw) return `saved_settings_${Date.now()}.hwpx`;
  const dotIndex = raw.lastIndexOf(".");
  const hasExt = dotIndex > 0 && dotIndex < raw.length - 1;
  const base = hasExt ? raw.slice(0, dotIndex) : raw;
  const ext = hasExt ? raw.slice(dotIndex) : ".hwpx";
  return `${base}_세팅저장${ext}`;
}

async function ensureDocumentBelongs(academyId, documentId) {
  const { data, error } = await supa
    .from("pb_documents")
    .select(
      [
        "id",
        "academy_id",
        "status",
        "source_filename",
        "source_storage_bucket",
        "source_storage_path",
        "source_sha256",
        "source_size_bytes",
        "source_pdf_storage_bucket",
        "source_pdf_storage_path",
        "source_pdf_filename",
        "source_pdf_sha256",
        "source_pdf_size_bytes",
        "meta",
        "curriculum_code",
        "source_type_code",
        "school_level",
        "grade_key",
        "course_key",
        "course_label",
        "grade_label",
        "exam_year",
        "semester_label",
        "exam_term_label",
        "school_name",
        "publisher_name",
        "material_name",
        "classification_detail",
      ].join(","),
    )
    .eq("id", documentId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (error) {
    throw new Error(`document_lookup_failed:${error.message}`);
  }
  return data;
}

function parseJsonObjectSafely(raw) {
  if (!raw) return {};
  if (typeof raw === "string") {
    try {
      const parsed = JSON.parse(raw);
      return parsed && typeof parsed === "object" && !Array.isArray(parsed)
        ? parsed
        : {};
    } catch (_) {
      return {};
    }
  }
  if (raw && typeof raw === "object" && !Array.isArray(raw)) return raw;
  return {};
}

function buildRenderHashPayload({
  renderConfig,
  templateProfile,
  paperSize,
  includeAnswerSheet,
  includeExplanation,
}) {
  return {
    renderConfigVersion: renderConfig.renderConfigVersion,
    templateProfile,
    paperSize,
    includeAnswerSheet,
    includeExplanation,
    includeQuestionScore: renderConfig.includeQuestionScore === true,
    questionScoreByQuestionUid: renderConfig.questionScoreByQuestionUid,
    questionScoreByQuestionId: renderConfig.questionScoreByQuestionUid,
    includeCoverPage: renderConfig.includeCoverPage,
    includeCoverBlankPage: renderConfig.includeCoverBlankPage,
    hidePreviewHeader: renderConfig.hidePreviewHeader === true,
    hideQuestionNumber: renderConfig.hideQuestionNumber === true,
    questionNumberPlacement: renderConfig.questionNumberPlacement,
    questionNumberFormat: renderConfig.questionNumberFormat,
    renumberQuestions: renderConfig.renumberQuestions === true,
    coverPageTexts: renderConfig.coverPageTexts,
    layoutColumns: renderConfig.layoutColumns,
    maxQuestionsPerPage: renderConfig.maxQuestionsPerPage,
    layoutMode: renderConfig.layoutMode,
    columnQuestionCounts: renderConfig.columnQuestionCounts,
    pageColumnQuestionCounts: renderConfig.pageColumnQuestionCounts,
    columnLabelAnchors: renderConfig.columnLabelAnchors,
    titlePageIndices: renderConfig.titlePageIndices,
    titlePageHeaders: renderConfig.titlePageHeaders,
    alignPolicy: renderConfig.alignPolicy,
    subjectTitleText: renderConfig.subjectTitleText,
    titlePageTopText: renderConfig.titlePageTopText,
    titlePageGoalText: renderConfig.titlePageGoalText,
    timeLimitText: renderConfig.timeLimitText,
    includeAcademyLogo: renderConfig.includeAcademyLogo === true,
    questionMode: renderConfig.questionMode,
    font: renderConfig.font,
    layoutTuning: renderConfig.layoutTuning,
    figureQuality: renderConfig.figureQuality,
    selectedQuestionUidsOrdered: renderConfig.selectedQuestionUidsOrdered,
    selectedQuestionIdsOrdered: renderConfig.selectedQuestionUidsOrdered,
    questionModeByQuestionUid: renderConfig.questionModeByQuestionUid,
    questionModeByQuestionId: renderConfig.questionModeByQuestionUid,
    mathEngine: renderConfig.mathEngine,
    // disableAutoLabels 가 true 이면 서버가 auto 라벨을 만들지 않아 출력 PDF 가 달라진다.
    //   캐시 오염을 막기 위해 hash 에 포함.
    disableAutoLabels: renderConfig.disableAutoLabels === true,
    // 독립형 세트 공통발문 처리 플래그도 출력 PDF 를 바꾸므로 hash 에 포함.
    previewIndependentSetCommonStem:
      renderConfig.previewIndependentSetCommonStem === true,
    disableIndependentSetGrouping:
      renderConfig.disableIndependentSetGrouping === true,
  };
}

function buildExportOptions({
  rawOptions,
  sourceDocumentIds,
  renderConfig,
  templateProfile,
  paperSize,
  includeAnswerSheet,
  includeExplanation,
  renderHash,
  previewOnly,
}) {
  return {
    ...rawOptions,
    sourceDocumentIds,
    renderConfigVersion: renderConfig.renderConfigVersion,
    templateProfile,
    paperSize,
    includeAnswerSheet,
    includeExplanation,
    includeQuestionScore: renderConfig.includeQuestionScore === true,
    questionScoreByQuestionUid: renderConfig.questionScoreByQuestionUid,
    questionScoreByQuestionId: renderConfig.questionScoreByQuestionUid,
    includeCoverPage: renderConfig.includeCoverPage,
    includeCoverBlankPage: renderConfig.includeCoverBlankPage,
    hidePreviewHeader: renderConfig.hidePreviewHeader === true,
    hideQuestionNumber: renderConfig.hideQuestionNumber === true,
    questionNumberPlacement: renderConfig.questionNumberPlacement,
    questionNumberFormat: renderConfig.questionNumberFormat,
    renumberQuestions: renderConfig.renumberQuestions === true,
    coverPageTexts: renderConfig.coverPageTexts,
    layoutColumns: renderConfig.layoutColumns,
    maxQuestionsPerPage: renderConfig.maxQuestionsPerPage,
    layoutMode: renderConfig.layoutMode,
    columnQuestionCounts: renderConfig.columnQuestionCounts,
    pageColumnQuestionCounts: renderConfig.pageColumnQuestionCounts,
    columnLabelAnchors: renderConfig.columnLabelAnchors,
    titlePageIndices: renderConfig.titlePageIndices,
    titlePageHeaders: renderConfig.titlePageHeaders,
    alignPolicy: renderConfig.alignPolicy,
    subjectTitleText: renderConfig.subjectTitleText,
    titlePageTopText: renderConfig.titlePageTopText,
    titlePageGoalText: renderConfig.titlePageGoalText,
    timeLimitText: renderConfig.timeLimitText,
    includeAcademyLogo: renderConfig.includeAcademyLogo === true,
    questionMode: renderConfig.questionMode,
    layoutTuning: renderConfig.layoutTuning,
    figureQuality: renderConfig.figureQuality,
    font: renderConfig.font,
    selectedQuestionUidsOrdered: renderConfig.selectedQuestionUidsOrdered,
    selectedQuestionIdsOrdered: renderConfig.selectedQuestionUidsOrdered,
    questionModeByQuestionUid: renderConfig.questionModeByQuestionUid,
    questionModeByQuestionId: renderConfig.questionModeByQuestionUid,
    mathEngine: renderConfig.mathEngine,
    // 워커가 옵션을 다시 정규화할 때도 플래그를 살리기 위해 함께 저장.
    disableAutoLabels: renderConfig.disableAutoLabels === true,
    previewIndependentSetCommonStem:
      renderConfig.previewIndependentSetCommonStem === true,
    disableIndependentSetGrouping:
      renderConfig.disableIndependentSetGrouping === true,
    renderHash,
    previewOnly,
  };
}

async function insertExportJobWithFallback(payload) {
  let { data: job, error } = await supa
    .from("pb_exports")
    .insert(payload)
    .select("*")
    .maybeSingle();
  if (error && /render_hash|preview_only/i.test(String(error.message || ""))) {
    const fallbackPayload = { ...payload };
    delete fallbackPayload.render_hash;
    delete fallbackPayload.preview_only;
    ({ data: job, error } = await supa
      .from("pb_exports")
      .insert(fallbackPayload)
      .select("*")
      .maybeSingle());
  }
  if (error || !job) {
    throw new Error(`export_job_insert_failed:${error?.message || "unknown"}`);
  }
  return job;
}

async function loadExistingPreviewJobsByRenderHashes(academyId, renderHashes) {
  const uniqueHashes = [
    ...new Set(renderHashes.filter((h) => String(h || "").trim())),
  ];
  const out = new Map();
  if (!uniqueHashes.length) return out;

  for (const hashChunk of chunkArray(uniqueHashes, 120)) {
    let rows = null;
    {
      const { data, error } = await supa
        .from("pb_exports")
        .select("*")
        .eq("academy_id", academyId)
        .eq("preview_only", true)
        .in("render_hash", hashChunk)
        .order("created_at", { ascending: false })
        .limit(Math.max(200, hashChunk.length * 4));
      if (error && /preview_only/i.test(String(error.message || ""))) {
        const fallback = await supa
          .from("pb_exports")
          .select("*")
          .eq("academy_id", academyId)
          .in("render_hash", hashChunk)
          .order("created_at", { ascending: false })
          .limit(Math.max(200, hashChunk.length * 4));
        if (fallback.error) {
          throw new Error(
            `preview_jobs_lookup_failed:${fallback.error.message}`,
          );
        }
        rows = fallback.data || [];
      } else if (error) {
        throw new Error(`preview_jobs_lookup_failed:${error.message}`);
      } else {
        rows = data || [];
      }
    }

    for (const row of rows) {
      const hash = String(row?.render_hash || "").trim();
      if (!hash || out.has(hash)) continue;
      out.set(hash, row);
    }
  }
  return out;
}

async function createSignedStorageUrl(
  bucket,
  objectPath,
  expiresInSeconds = 60 * 30,
) {
  const safeBucket = String(bucket || "").trim();
  const safePath = String(objectPath || "").trim();
  if (!safeBucket || !safePath) return "";
  try {
    const { data, error } = await supa.storage
      .from(safeBucket)
      .createSignedUrl(safePath, expiresInSeconds);
    if (error) return "";
    return String(data?.signedUrl || "");
  } catch (_) {
    return "";
  }
}

async function handleStorageSignedUrl(body, res) {
  const bucket = String(body?.bucket || "").trim();
  const objectPath = String(body?.path || body?.object_path || "").trim();
  const ttl = Number.parseInt(
    String(body?.expires_in_seconds ?? body?.ttl_seconds ?? 3600),
    10,
  );
  if (!bucket || !objectPath) {
    sendJson(res, 400, { ok: false, error: "missing_bucket_or_path" });
    return;
  }
  const signedUrl = await createSignedStorageUrl(
    bucket,
    objectPath,
    Number.isFinite(ttl) && ttl > 0 ? ttl : 3600,
  );
  if (!signedUrl) {
    sendJson(res, 404, { ok: false, error: "signed_url_unavailable" });
    return;
  }
  sendJson(res, 200, {
    ok: true,
    bucket,
    path: objectPath,
    signed_url: signedUrl,
  });
}

function extractPreviewThumbnailMeta(summaryRaw) {
  const summary = parseJsonObjectSafely(summaryRaw);
  const fromObject = parseJsonObjectSafely(summary.previewThumbnail);
  const bucket = String(
    fromObject.bucket || summary.previewThumbnailBucket || "",
  ).trim();
  const path = String(
    fromObject.path || summary.previewThumbnailPath || "",
  ).trim();
  const url = String(
    fromObject.url || summary.previewThumbnailUrl || "",
  ).trim();
  const width = Number(fromObject.width || summary.previewThumbnailWidth || 0);
  const height = Number(
    fromObject.height || summary.previewThumbnailHeight || 0,
  );
  const error = String(
    fromObject.error || summary.previewThumbnailError || "",
  ).trim();
  return {
    bucket,
    path,
    url,
    width: Number.isFinite(width) ? width : 0,
    height: Number.isFinite(height) ? height : 0,
    error,
  };
}

async function buildPdfArtifactFromJob(job) {
  const safeJob = job && typeof job === "object" ? job : {};
  const status = String(safeJob.status || "queued")
    .trim()
    .toLowerCase();
  const jobId = String(safeJob.id || "").trim();
  const summary = parseJsonObjectSafely(safeJob.result_summary);
  const options = parseJsonObjectSafely(safeJob.options);
  const previewOnly =
    safeJob.preview_only === true || options.previewOnly === true;

  let pdfUrl = String(safeJob.output_url || "").trim();
  const pdfBucket = String(safeJob.output_storage_bucket || "").trim();
  const pdfPath = String(safeJob.output_storage_path || "").trim();
  const refreshedPdfUrl = await createSignedStorageUrl(
    pdfBucket,
    pdfPath,
    60 * 30,
  );
  if (refreshedPdfUrl) pdfUrl = refreshedPdfUrl;

  const thumb = extractPreviewThumbnailMeta(summary);
  let thumbnailUrl = thumb.url;
  const refreshedThumbUrl = await createSignedStorageUrl(
    thumb.bucket,
    thumb.path,
    60 * 30,
  );
  if (refreshedThumbUrl) thumbnailUrl = refreshedThumbUrl;

  const errorMessage = String(
    safeJob.error_message || summary.error || thumb.error || "",
  ).trim();
  const effectiveStatus =
    status === "completed" &&
    !String(thumbnailUrl || "").trim() &&
    errorMessage.length > 0
      ? "failed"
      : status || "queued";
  return {
    jobId,
    status: effectiveStatus,
    previewOnly,
    pdfUrl,
    thumbnailUrl,
    thumbnailBucket: thumb.bucket,
    thumbnailPath: thumb.path,
    thumbnailWidth: thumb.width,
    thumbnailHeight: thumb.height,
    error: errorMessage,
  };
}

// 내신 시험지를 교재 검수 테이블에 올린다(책 행·본문 PDF 연결·문항 영역·정답·해설 없음).
// 여러 번 불러도 같은 결과가 난다. 문항 영역이 없는 문항만 시험지 PDF 에서 찾는다.
async function handleExamReviewPrepare(body, res) {
  const academyId = String(body?.academyId || body?.academy_id || "").trim();
  const documentId = String(
    body?.documentId || body?.document_id || "",
  ).trim();
  if (!isUuid(academyId) || !isUuid(documentId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/documentId must be uuid",
    });
    return;
  }
  const log = (event, payload) => {
    try {
      console.log(`[pb-api] ${event}`, JSON.stringify(payload));
    } catch (_) {
      // 로그 실패는 무시한다.
    }
  };
  const result = await prepareExamReview({
    supa,
    academyId,
    documentId,
    refreshAnswers: body?.refreshAnswers === true,
    redetect: body?.redetect === true,
    identityOnly: body?.identityOnly === true,
    log,
    loadPdf: async (doc) => {
      const bucket = String(
        doc.source_pdf_storage_bucket ||
          doc.source_storage_bucket ||
          "problem-documents",
      ).trim();
      const { data, error } = await supa.storage
        .from(bucket)
        .download(String(doc.source_pdf_storage_path || "").trim());
      if (error || !data) {
        throw new Error(
          `exam_review_pdf_download_failed:${error?.message || "empty"}`,
        );
      }
      return Buffer.from(await data.arrayBuffer());
    },
    readLayout: ({ pdfBuffer, questions }) =>
      readExamLayout({
        pdfBuffer,
        questions,
        apiKey: (
          process.env.GEMINI_API_KEY ||
          process.env.GOOGLE_API_KEY ||
          ""
        ).trim(),
        log,
      }),
  });
  if (!result.ok) {
    sendJson(res, result.status || 400, { ok: false, error: result.error });
    return;
  }
  sendJson(res, 200, result);
}

// 모의고사 한 구간(공통·선택과목)을 교재 검수 테이블에 올린다.
// 모의고사 시험지·해설지 PDF 를 저장소에서 받는다.
async function loadMockPaperPdf(paper) {
  const bucket = String(paper.storage_bucket || "problem-documents").trim();
  const { data, error } = await supa.storage
    .from(bucket)
    .download(String(paper.storage_path || "").trim());
  if (error || !data) {
    throw new Error(
      `mock_review_pdf_download_failed:${error?.message || "empty"}`,
    );
  }
  return Buffer.from(await data.arrayBuffer());
}

// 모의고사 구간의 해설 위치를 지금 규칙으로 다시 계산해 달라지는 문항만 돌려준다.
// 아무것도 쓰지 않는다(확정된 구간에도 쓸 수 있다). 준비(/pb/mock-review/prepare)와 경로를 따로 둔다:
// 이 경로를 모르는 옛 게이트웨이가 준비를 돌리는 일이 없다.
async function handleMockSolutionPreview(body, res) {
  const academyId = String(body?.academyId || body?.academy_id || "").trim();
  const documentId = String(body?.documentId || body?.document_id || "").trim();
  if (!isUuid(academyId) || !isUuid(documentId)) {
    sendJson(res, 400, { ok: false, error: "academyId/documentId must be uuid" });
    return;
  }
  const result = await previewMockSolutionRefs({
    supa,
    academyId,
    documentId,
    loadPaperPdf: loadMockPaperPdf,
  });
  if (!result.ok) {
    sendJson(res, result.status || 400, {
      ok: false,
      error: result.error,
      message: result.message || "",
    });
    return;
  }
  sendJson(res, 200, result);
}

//   examId + identityOnly: 회차의 구간마다 검수 범위(구간 문서·책 행)를 만들어 돌려준다.
//   documentId: 그 구간을 올린다. 추출이 끝나지 않았으면 state 'waiting' 으로 답한다.
async function handleMockReviewPrepare(body, res) {
  const academyId = String(body?.academyId || body?.academy_id || "").trim();
  const identityOnly = body?.identityOnly === true;
  const targetId = String(
    identityOnly
      ? body?.examId || body?.exam_id || ""
      : body?.documentId || body?.document_id || "",
  ).trim();
  if (!isUuid(academyId) || !isUuid(targetId)) {
    sendJson(res, 400, {
      ok: false,
      error: identityOnly
        ? "academyId/examId must be uuid"
        : "academyId/documentId must be uuid",
    });
    return;
  }
  const log = (event, payload) => {
    try {
      console.log(`[pb-api] ${event}`, JSON.stringify(payload));
    } catch (_) {
      // 로그 실패는 무시한다.
    }
  };
  const result = identityOnly
    ? await prepareMockReviewIdentity({ supa, academyId, examId: targetId, log })
    : await prepareMockReview({
        supa,
        academyId,
        documentId: targetId,
        allowExtract: body?.allowExtract === true,
        refreshAnswers: body?.refreshAnswers === true,
        log,
        loadPaperPdf: loadMockPaperPdf,
      });
  if (!result.ok) {
    sendJson(res, result.status || 400, {
      ok: false,
      error: result.error,
      message: result.message || "",
    });
    return;
  }
  sendJson(res, 200, result);
}

// 검수에서 확정한 모의고사 구간을 공개한다(문항 공개 + 학습앱 모의고사 프리셋).
async function handleMockReviewPublish(body, res) {
  const academyId = String(body?.academyId || body?.academy_id || "").trim();
  const documentId = String(
    body?.documentId || body?.document_id || "",
  ).trim();
  if (!isUuid(academyId) || !isUuid(documentId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/documentId must be uuid",
    });
    return;
  }
  const result = await publishMockReview({
    supa,
    academyId,
    documentId,
    log: (event, payload) => {
      try {
        console.log(`[pb-api] ${event}`, JSON.stringify(payload));
      } catch (_) {
        // 로그 실패는 무시한다.
      }
    },
  });
  if (!result.ok) {
    sendJson(res, result.status || 400, { ok: false, error: result.error });
    return;
  }
  sendJson(res, 200, result);
}

async function createExtractJob(body, res) {
  const academyId = String(body.academyId || "").trim();
  const documentId = String(body.documentId || "").trim();
  const createdBy = String(body.createdBy || "").trim();
  const rawTargetQuestionIds = Array.isArray(body.targetQuestionIds)
    ? body.targetQuestionIds.map((v) => String(v || "").trim()).filter(Boolean)
    : [];
  const invalidTargetQuestionIds = rawTargetQuestionIds.filter(
    (v) => !isUuid(v),
  );
  const safeTargetQuestionIds = Array.from(
    new Set(rawTargetQuestionIds.filter((v) => isUuid(v))),
  );
  if (!isUuid(academyId) || !isUuid(documentId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/documentId must be uuid",
    });
    return;
  }
  if (invalidTargetQuestionIds.length > 0) {
    sendJson(res, 400, {
      ok: false,
      error: "targetQuestionIds must be uuid[]",
    });
    return;
  }
  const doc = await ensureDocumentBelongs(academyId, documentId);
  if (!doc) {
    sendJson(res, 404, { ok: false, error: "document_not_found" });
    return;
  }
  const textbookPdfOnly =
    body?.textbookPdfOnly === true ||
    body?.textbook_pdf_only === true ||
    String(doc?.meta?.extract_mode || "").trim() === "textbook_pdf_only" ||
    String(doc?.meta?.textbook_scope?.mode || "").trim() ===
      "textbook_pdf_only";
  // 교재 메뉴에서 올린 내신 시험지는 PDF 만으로 추출한다(그림도 PDF 에서 자른다).
  const examPdfOnly =
    !!doc?.meta?.exam_review && typeof doc.meta.exam_review === "object";
  if (
    !textbookPdfOnly &&
    !examPdfOnly &&
    !String(doc.source_storage_path || "").trim()
  ) {
    sendJson(res, 400, { ok: false, error: "hwpx_source_required" });
    return;
  }
  if (!String(doc.source_pdf_storage_path || "").trim()) {
    sendJson(res, 400, { ok: false, error: "pdf_source_required" });
    return;
  }
  let targetQuestionIds = [];
  if (safeTargetQuestionIds.length > 0) {
    const { data: targets, error: targetErr } = await supa
      .from("pb_questions")
      .select("id")
      .eq("academy_id", academyId)
      .eq("document_id", documentId)
      .in("id", safeTargetQuestionIds);
    if (targetErr) {
      sendJson(res, 500, {
        ok: false,
        error: `target_question_lookup_failed:${targetErr.message}`,
      });
      return;
    }
    const matched = new Set(
      (targets || []).map((row) => String(row.id || "").trim()),
    );
    targetQuestionIds = safeTargetQuestionIds.filter((id) => matched.has(id));
    if (targetQuestionIds.length === 0) {
      sendJson(res, 404, { ok: false, error: "target_questions_not_found" });
      return;
    }
  }
  const initialSummary =
    targetQuestionIds.length > 0
    ? {
        partialReextract: true,
        targetQuestionCount: targetQuestionIds.length,
        targetQuestionIds,
      }
    : {};

  const { data: job, error: insertErr } = await supa
    .from("pb_extract_jobs")
    .insert({
      academy_id: academyId,
      document_id: documentId,
      created_by: isUuid(createdBy) ? createdBy : null,
      status: "queued",
      retry_count: 0,
      max_retries: 3,
      worker_name: "",
      source_version:
        targetQuestionIds.length > 0 ? "api_v1_partial" : "api_v1",
      result_summary: initialSummary,
      error_code: "",
      error_message: "",
      started_at: null,
      finished_at: null,
    })
    .select("*")
    .maybeSingle();
  if (insertErr || !job) {
    sendJson(res, 500, {
      ok: false,
      error: `extract_job_insert_failed:${insertErr?.message || "unknown"}`,
    });
    return;
  }

  await supa
    .from("pb_documents")
    .update({
      status: "extract_queued",
      updated_at: new Date().toISOString(),
    })
    .eq("id", documentId);

  sendJson(res, 201, { ok: true, job });
}

async function listExtractJobs(url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academyId must be uuid" });
    return;
  }
  const status = String(url.searchParams.get("status") || "").trim();
  const documentId = String(url.searchParams.get("documentId") || "").trim();
  const limit = normalizeLimit(url.searchParams.get("limit"), 30, 120);

  let q = supa
    .from("pb_extract_jobs")
    .select("*")
    .eq("academy_id", academyId)
    .order("created_at", { ascending: false })
    .limit(limit);
  if (status) q = q.eq("status", status);
  if (documentId) q = q.eq("document_id", documentId);

  const { data, error } = await q;
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `extract_job_list_failed:${error.message}`,
    });
    return;
  }
  sendJson(res, 200, { ok: true, jobs: data || [] });
}

async function getExtractJob(jobId, url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(jobId) || !isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "jobId/academyId must be uuid" });
    return;
  }
  const { data, error } = await supa
    .from("pb_extract_jobs")
    .select("*")
    .eq("id", jobId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `extract_job_get_failed:${error.message}`,
    });
    return;
  }
  if (!data) {
    sendJson(res, 404, { ok: false, error: "extract_job_not_found" });
    return;
  }
  sendJson(res, 200, { ok: true, job: data });
}

async function retryExtractJob(jobId, body, res) {
  const academyId = String(body.academyId || "").trim();
  if (!isUuid(jobId) || !isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "jobId/academyId must be uuid" });
    return;
  }
  const { data: oldJob, error: oldErr } = await supa
    .from("pb_extract_jobs")
    .select("*")
    .eq("id", jobId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (oldErr) {
    sendJson(res, 500, {
      ok: false,
      error: `extract_job_lookup_failed:${oldErr.message}`,
    });
    return;
  }
  if (!oldJob) {
    sendJson(res, 404, { ok: false, error: "extract_job_not_found" });
    return;
  }
  if (oldJob.status === "extracting") {
    // 워커가 정상 동작 중이면 진짜로 진행 중일 가능성이 높지만, 비정상 종료된
    // 경우 'extracting' 락이 영구히 남아 UI 가 무한 로딩 상태가 된다. 마지막
    // 업데이트가 충분히 오래됐으면(=stale) 사용자의 재시도 요청을 받아 다시
    // queued 로 풀어준다. 기본 임계값은 워커의 stale reclaim 과 동일(5분).
    // 짧게 낮추려면 PB_EXTRACT_STALE_MS 환경변수를 양쪽에 공유.
    const staleMs = Math.max(
      60_000,
      Number.parseInt(process.env.PB_EXTRACT_STALE_MS || "300000", 10),
    );
    const lastTouchIso = oldJob.updated_at || oldJob.started_at || null;
    const ageMs = lastTouchIso
      ? Date.now() - new Date(lastTouchIso).getTime()
      : Number.POSITIVE_INFINITY;
    if (ageMs < staleMs) {
      sendJson(res, 409, {
        ok: false,
        error: "extract_job_in_progress",
        ageMs,
        staleThresholdMs: staleMs,
      });
      return;
    }
    // stale → 진행 허용. 아래의 queued 전환 update 가 락을 해제한다.
  }
  const oldSummary =
    oldJob && typeof oldJob.result_summary === "object" && oldJob.result_summary
      ? oldJob.result_summary
      : {};
  const preservedTargetIds = Array.isArray(oldSummary.targetQuestionIds)
    ? Array.from(
        new Set(
          oldSummary.targetQuestionIds
            .map((v) => String(v || "").trim())
            .filter((v) => isUuid(v)),
        ),
      )
    : [];
  const retrySummary =
    preservedTargetIds.length > 0
    ? {
        partialReextract: true,
        targetQuestionCount: preservedTargetIds.length,
        targetQuestionIds: preservedTargetIds,
      }
    : {};
  const { data: updated, error: updErr } = await supa
    .from("pb_extract_jobs")
    .update({
      status: "queued",
      error_code: "",
      error_message: "",
      result_summary: retrySummary,
      started_at: null,
      finished_at: null,
      updated_at: new Date().toISOString(),
    })
    .eq("id", jobId)
    .select("*")
    .maybeSingle();
  if (updErr || !updated) {
    sendJson(res, 500, {
      ok: false,
      error: `extract_job_retry_failed:${updErr?.message || "unknown"}`,
    });
    return;
  }
  await supa
    .from("pb_documents")
    .update({
      status: "extract_queued",
      updated_at: new Date().toISOString(),
    })
    .eq("id", updated.document_id);
  sendJson(res, 200, { ok: true, job: updated });
}

async function ensureQuestionBelongs(academyId, documentId, questionId) {
  const { data, error } = await supa
    .from("pb_questions")
    .select("id,academy_id,document_id,figure_refs,meta")
    .eq("id", questionId)
    .eq("academy_id", academyId)
    .eq("document_id", documentId)
    .maybeSingle();
  if (error) {
    throw new Error(`question_lookup_failed:${error.message}`);
  }
  return data;
}

async function createFigureJob(body, res) {
  const academyId = String(body.academyId || "").trim();
  const documentId = String(body.documentId || "").trim();
  const questionId = String(body.questionId || "").trim();
  const createdBy = String(body.createdBy || "").trim();
  const forceRegenerate = normalizeBool(body.forceRegenerate, false);
  const provider = String(body.provider || "gemini").trim() || "gemini";
  const modelName = String(body.modelName || "").trim();
  if (!isUuid(academyId) || !isUuid(documentId) || !isUuid(questionId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/documentId/questionId must be uuid",
    });
    return;
  }
  const doc = await ensureDocumentBelongs(academyId, documentId);
  if (!doc) {
    sendJson(res, 404, { ok: false, error: "document_not_found" });
    return;
  }
  const question = await ensureQuestionBelongs(
    academyId,
    documentId,
    questionId,
  );
  if (!question) {
    sendJson(res, 404, { ok: false, error: "question_not_found" });
    return;
  }
  const figureRefs = Array.isArray(question.figure_refs)
    ? question.figure_refs
    : [];
  if (figureRefs.length === 0) {
    sendJson(res, 409, { ok: false, error: "question_has_no_figure_refs" });
    return;
  }

  if (!forceRegenerate) {
    const { data: existing } = await supa
      .from("pb_figure_jobs")
      .select("*")
      .eq("academy_id", academyId)
      .eq("document_id", documentId)
      .eq("question_id", questionId)
      .in("status", ["queued", "rendering"])
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();
    if (existing) {
      sendJson(res, 200, { ok: true, job: existing, reused: true });
      return;
    }
  }

  const { data: job, error: insertErr } = await supa
    .from("pb_figure_jobs")
    .insert({
      academy_id: academyId,
      document_id: documentId,
      question_id: questionId,
      created_by: isUuid(createdBy) ? createdBy : null,
      status: "queued",
      provider,
      model_name: modelName,
      options: {
        ...(typeof body.options === "object" && body.options
          ? body.options
          : {}),
        ...(forceRegenerate ? { forceRegenerate: true } : {}),
      },
      prompt_text: String(body.promptText || "").trim(),
      worker_name: "",
      result_summary: {},
      output_storage_bucket: "problem-previews",
      output_storage_path: "",
      error_code: "",
      error_message: "",
      started_at: null,
      finished_at: null,
    })
    .select("*")
    .maybeSingle();
  if (insertErr || !job) {
    sendJson(res, 500, {
      ok: false,
      error: `figure_job_insert_failed:${insertErr?.message || "unknown"}`,
    });
    return;
  }
  sendJson(res, 201, { ok: true, job });
}

async function listFigureJobs(url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academyId must be uuid" });
    return;
  }
  const documentId = String(url.searchParams.get("documentId") || "").trim();
  const questionId = String(url.searchParams.get("questionId") || "").trim();
  const status = String(url.searchParams.get("status") || "").trim();
  const limit = normalizeLimit(url.searchParams.get("limit"), 30, 120);
  let q = supa
    .from("pb_figure_jobs")
    .select("*")
    .eq("academy_id", academyId)
    .order("created_at", { ascending: false })
    .limit(limit);
  if (documentId) q = q.eq("document_id", documentId);
  if (questionId) q = q.eq("question_id", questionId);
  if (status) q = q.eq("status", status);
  const { data, error } = await q;
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `figure_job_list_failed:${error.message}`,
    });
    return;
  }
  sendJson(res, 200, { ok: true, jobs: data || [] });
}

async function getFigureJob(jobId, url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(jobId) || !isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "jobId/academyId must be uuid" });
    return;
  }
  const { data, error } = await supa
    .from("pb_figure_jobs")
    .select("*")
    .eq("id", jobId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `figure_job_get_failed:${error.message}`,
    });
    return;
  }
  if (!data) {
    sendJson(res, 404, { ok: false, error: "figure_job_not_found" });
    return;
  }
  sendJson(res, 200, { ok: true, job: data });
}

// 한 문서에 쌓인 status='failed' 인 figure_jobs 를 일괄 queued 로 되돌린다.
// 사용 시나리오: 워커 측 transient 실패(예: HWPX BMP 디코드 실패) 가 fix 된 직후,
// 이미 failed 로 굳어 자동 재시도되지 않는 잡들을 한 번에 복구하기 위함.
// body:
//   academyId:  uuid (필수)
//   documentId: uuid (필수)
//   errorMessageContains?: string — 실패 메시지 substring 일치 건만 재큐
//     (빈 값이면 모든 failed 재큐). e.g. "bmp_to_png_failed"
async function requeueFailedFigureJobs(body, res) {
  const academyId = String(body.academyId || "").trim();
  const documentId = String(body.documentId || "").trim();
  const pattern = String(body.errorMessageContains || "").trim();
  if (!isUuid(academyId) || !isUuid(documentId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/documentId must be uuid",
    });
    return;
  }
  const selectFields = "id,error_code,error_message";
  let q = supa
    .from("pb_figure_jobs")
    .select(selectFields)
    .eq("academy_id", academyId)
    .eq("document_id", documentId)
    .eq("status", "failed");
  if (pattern) {
    q = q.ilike("error_message", `%${pattern}%`);
  }
  const { data: rows, error: listErr } = await q.limit(500);
  if (listErr) {
    sendJson(res, 500, {
      ok: false,
      error: `figure_job_list_failed:${listErr.message}`,
    });
    return;
  }
  const targetIds = (rows || []).map((r) => r.id);
  if (targetIds.length === 0) {
    sendJson(res, 200, { ok: true, requeued: 0, total: 0 });
    return;
  }
  const nowIso = new Date().toISOString();
  const { data: updatedRows, error: updErr } = await supa
    .from("pb_figure_jobs")
    .update({
      status: "queued",
      error_code: "",
      error_message: "",
      result_summary: {},
      output_storage_path: "",
      started_at: null,
      finished_at: null,
      updated_at: nowIso,
    })
    .in("id", targetIds)
    .eq("status", "failed")
    .select("id");
  if (updErr) {
    sendJson(res, 500, {
      ok: false,
      error: `figure_job_requeue_failed:${updErr.message}`,
    });
    return;
  }
  sendJson(res, 200, {
    ok: true,
    requeued: (updatedRows || []).length,
    total: targetIds.length,
  });
}

async function retryFigureJob(jobId, body, res) {
  const academyId = String(body.academyId || "").trim();
  if (!isUuid(jobId) || !isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "jobId/academyId must be uuid" });
    return;
  }
  const { data: oldJob, error: oldErr } = await supa
    .from("pb_figure_jobs")
    .select("*")
    .eq("id", jobId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (oldErr) {
    sendJson(res, 500, {
      ok: false,
      error: `figure_job_lookup_failed:${oldErr.message}`,
    });
    return;
  }
  if (!oldJob) {
    sendJson(res, 404, { ok: false, error: "figure_job_not_found" });
    return;
  }
  if (oldJob.status === "rendering") {
    sendJson(res, 409, { ok: false, error: "figure_job_in_progress" });
    return;
  }
  const { data: updated, error: updErr } = await supa
    .from("pb_figure_jobs")
    .update({
      status: "queued",
      error_code: "",
      error_message: "",
      result_summary: {},
      output_storage_path: "",
      started_at: null,
      finished_at: null,
      updated_at: new Date().toISOString(),
    })
    .eq("id", jobId)
    .select("*")
    .maybeSingle();
  if (updErr || !updated) {
    sendJson(res, 500, {
      ok: false,
      error: `figure_job_retry_failed:${updErr?.message || "unknown"}`,
    });
    return;
  }
  sendJson(res, 200, { ok: true, job: updated });
}

async function createExportJob(body, res) {
  const academyId = String(body.academyId || "").trim();
  const documentId = String(body.documentId || "").trim();
  const requestedBy = String(body.requestedBy || "").trim();
  if (!isUuid(academyId) || !isUuid(documentId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/documentId must be uuid",
    });
    return;
  }
  const doc = await ensureDocumentBelongs(academyId, documentId);
  if (!doc) {
    sendJson(res, 404, { ok: false, error: "document_not_found" });
    return;
  }

  const selectedQuestionUidsRaw = normalizeUuidListOrdered(
    body.selectedQuestionUids || body.selectedQuestionIds,
  );
  const selectedDeliveryUnitIdsRaw = normalizeUuidListOrdered(
    body.selectedDeliveryUnitIdsOrdered || body.selectedDeliveryUnitIds,
  );
  let selectedQuestionUids = selectedQuestionUidsRaw;
  let selectedQuestionIds = [];
  let sourceDocumentIds = [];
  if (selectedDeliveryUnitIdsRaw.length > 0) {
    const { data: unitRows, error: unitErr } = await supa
      .from("pb_delivery_units")
      .select("id,source_document_id,question_id")
      .eq("academy_id", academyId)
      .in("id", selectedDeliveryUnitIdsRaw);
    if (unitErr) {
      sendJson(res, 500, {
        ok: false,
        error: `export_delivery_unit_lookup_failed:${unitErr.message}`,
      });
      return;
    }
    const unitById = new Map(
      (unitRows || []).map((row) => [String(row.id || ""), row]),
    );
    const orderedUnits = selectedDeliveryUnitIdsRaw
      .map((id) => unitById.get(id))
      .filter(Boolean);
    selectedQuestionIds = Array.from(
      new Set(
        orderedUnits
          .map((row) => String(row?.question_id || "").trim())
          .filter((id) => isUuid(id)),
      ),
    );
    if (selectedQuestionIds.length === 0) {
      sendJson(res, 400, {
        ok: false,
        error: "selected_delivery_units_invalid",
      });
      return;
    }
    const { data: selectedRows, error: selectedErr } = await supa
      .from("pb_questions")
      .select("id,document_id,question_uid")
      .eq("academy_id", academyId)
      .eq("is_published", true)
      .in("id", selectedQuestionIds);
    if (selectedErr) {
      sendJson(res, 500, {
        ok: false,
        error: `export_delivery_unit_question_lookup_failed:${selectedErr.message}`,
      });
      return;
    }
    const rowById = new Map(
      (selectedRows || []).map((row) => [String(row.id || ""), row]),
    );
    selectedQuestionUids = selectedQuestionIds
      .map((id) => String(rowById.get(id)?.question_uid || "").trim())
      .filter((uid) => isUuid(uid));
    const seenDocIds = new Set();
    for (const unit of orderedUnits) {
      const docId = String(unit?.source_document_id || "").trim();
      if (!isUuid(docId) || seenDocIds.has(docId)) continue;
      seenDocIds.add(docId);
      sourceDocumentIds.push(docId);
    }
  } else if (selectedQuestionUidsRaw.length > 0) {
    const { data: selectedRows, error: selectedErr } = await supa
      .from("pb_questions")
      .select("id,document_id,question_uid")
      .eq("academy_id", academyId)
      .eq("is_published", true)
      .in("question_uid", selectedQuestionUidsRaw);
    if (selectedErr) {
      sendJson(res, 500, {
        ok: false,
        error: `export_selected_question_uids_lookup_failed:${selectedErr.message}`,
      });
      return;
    }
    const rowByUid = new Map(
      (selectedRows || []).map((row) => [String(row.question_uid || ""), row]),
    );
    selectedQuestionUids = selectedQuestionUidsRaw.filter((uid) =>
      rowByUid.has(uid),
    );
    selectedQuestionIds = selectedQuestionUids
      .map((uid) => String(rowByUid.get(uid)?.id || "").trim())
      .filter((id) => isUuid(id));
    if (selectedQuestionUids.length === 0 || selectedQuestionIds.length === 0) {
      sendJson(res, 400, {
        ok: false,
        error: "selected_question_uids_invalid",
      });
      return;
    }
    const seenDocIds = new Set();
    for (const uid of selectedQuestionUids) {
      const row = rowByUid.get(uid);
      const docId = String(row?.document_id || "").trim();
      if (!isUuid(docId) || seenDocIds.has(docId)) continue;
      seenDocIds.add(docId);
      sourceDocumentIds.push(docId);
    }
  }
  if (!sourceDocumentIds.includes(documentId)) {
    sourceDocumentIds = [documentId, ...sourceDocumentIds];
  }
  const rawOptions =
    typeof body.options === "object" && body.options ? { ...body.options } : {};
  const templateProfile = normalizeTemplateProfile(body.templateProfile);
  const storageTemplateProfile =
    templateProfileForPbExportsColumn(templateProfile);
  const paperSize = normalizePaper(body.paperSize);
  const includeAnswerSheet = normalizeBool(body.includeAnswerSheet, true);
  const includeExplanation = normalizeBool(body.includeExplanation, false);
  const previewOnly = normalizeBool(
    body.previewOnly,
    normalizeBool(rawOptions.previewOnly, false),
  );
  const renderConfig = normalizeExportRenderConfig(
    rawOptions,
    selectedQuestionUids,
    {
      questionMode:
        rawOptions.questionMode || rawOptions.question_mode || rawOptions.mode,
    layoutColumns:
      rawOptions.layoutColumns ||
      rawOptions.layout_columns ||
      rawOptions.columnCount ||
      rawOptions.columns,
    maxQuestionsPerPage:
      rawOptions.maxQuestionsPerPage ||
      rawOptions.max_questions_per_page ||
      rawOptions.perPage ||
      rawOptions.questionsPerPage,
    },
  );

  const renderHashPayload = {
    renderConfigVersion: renderConfig.renderConfigVersion,
    templateProfile,
    paperSize,
    includeAnswerSheet,
    includeExplanation,
    includeQuestionScore: renderConfig.includeQuestionScore === true,
    questionScoreByQuestionUid: renderConfig.questionScoreByQuestionUid,
    questionScoreByQuestionId: renderConfig.questionScoreByQuestionUid,
    includeCoverPage: renderConfig.includeCoverPage,
    includeCoverBlankPage: renderConfig.includeCoverBlankPage,
    coverPageTexts: renderConfig.coverPageTexts,
    layoutColumns: renderConfig.layoutColumns,
    maxQuestionsPerPage: renderConfig.maxQuestionsPerPage,
    layoutMode: renderConfig.layoutMode,
    columnQuestionCounts: renderConfig.columnQuestionCounts,
    pageColumnQuestionCounts: renderConfig.pageColumnQuestionCounts,
    columnLabelAnchors: renderConfig.columnLabelAnchors,
    titlePageIndices: renderConfig.titlePageIndices,
    titlePageHeaders: renderConfig.titlePageHeaders,
    alignPolicy: renderConfig.alignPolicy,
    subjectTitleText: renderConfig.subjectTitleText,
    titlePageTopText: renderConfig.titlePageTopText,
    titlePageGoalText: renderConfig.titlePageGoalText,
    timeLimitText: renderConfig.timeLimitText,
    includeAcademyLogo: renderConfig.includeAcademyLogo === true,
    questionMode: renderConfig.questionMode,
    font: renderConfig.font,
    layoutTuning: renderConfig.layoutTuning,
    figureQuality: renderConfig.figureQuality,
    selectedQuestionUidsOrdered: renderConfig.selectedQuestionUidsOrdered,
    selectedQuestionIdsOrdered: renderConfig.selectedQuestionUidsOrdered,
    selectedDeliveryUnitIdsOrdered: selectedDeliveryUnitIdsRaw,
    questionModeByQuestionUid: renderConfig.questionModeByQuestionUid,
    questionModeByQuestionId: renderConfig.questionModeByQuestionUid,
    mathEngine: renderConfig.mathEngine,
    ...(renderConfig.naesinLinkKey
      ? { naesinOriginalModePolicyVersion: 1 }
      : {}),
    ...(normalizeBool(
      rawOptions.omitQuestionBody ?? rawOptions.omit_question_body,
      false,
    )
      ? { omitQuestionBody: true }
      : {}),
    ...(String(
      rawOptions.explanationSource || rawOptions.explanation_source || "",
    ).trim() === "original_then_ai"
      ? { explanationSource: "original_then_ai", explanationAttachVersion: 2 }
      : {}),
  };
  const renderHash = computeRenderHash(renderHashPayload);

  const options = {
    ...rawOptions,
    sourceDocumentIds,
    renderConfigVersion: renderConfig.renderConfigVersion,
    templateProfile,
    paperSize,
    includeAnswerSheet,
    includeExplanation,
    includeQuestionScore: renderConfig.includeQuestionScore === true,
    questionScoreByQuestionUid: renderConfig.questionScoreByQuestionUid,
    questionScoreByQuestionId: renderConfig.questionScoreByQuestionUid,
    includeCoverPage: renderConfig.includeCoverPage,
    includeCoverBlankPage: renderConfig.includeCoverBlankPage,
    coverPageTexts: renderConfig.coverPageTexts,
    layoutColumns: renderConfig.layoutColumns,
    maxQuestionsPerPage: renderConfig.maxQuestionsPerPage,
    layoutMode: renderConfig.layoutMode,
    columnQuestionCounts: renderConfig.columnQuestionCounts,
    pageColumnQuestionCounts: renderConfig.pageColumnQuestionCounts,
    columnLabelAnchors: renderConfig.columnLabelAnchors,
    titlePageIndices: renderConfig.titlePageIndices,
    titlePageHeaders: renderConfig.titlePageHeaders,
    alignPolicy: renderConfig.alignPolicy,
    subjectTitleText: renderConfig.subjectTitleText,
    titlePageTopText: renderConfig.titlePageTopText,
    titlePageGoalText: renderConfig.titlePageGoalText,
    timeLimitText: renderConfig.timeLimitText,
    includeAcademyLogo: renderConfig.includeAcademyLogo === true,
    questionMode: renderConfig.questionMode,
    layoutTuning: renderConfig.layoutTuning,
    figureQuality: renderConfig.figureQuality,
    font: renderConfig.font,
    selectedQuestionUidsOrdered: renderConfig.selectedQuestionUidsOrdered,
    selectedQuestionIdsOrdered: renderConfig.selectedQuestionUidsOrdered,
    selectedDeliveryUnitIdsOrdered: selectedDeliveryUnitIdsRaw,
    questionModeByQuestionUid: renderConfig.questionModeByQuestionUid,
    questionModeByQuestionId: renderConfig.questionModeByQuestionUid,
    mathEngine: renderConfig.mathEngine,
    ...(renderConfig.naesinLinkKey
      ? { naesinOriginalModePolicyVersion: 1 }
      : {}),
    ...(normalizeBool(
      rawOptions.omitQuestionBody ?? rawOptions.omit_question_body,
      false,
    )
      ? { omitQuestionBody: true }
      : {}),
    ...(String(
      rawOptions.explanationSource || rawOptions.explanation_source || "",
    ).trim() === "original_then_ai"
      ? { explanationSource: "original_then_ai", explanationAttachVersion: 2 }
      : {}),
    renderHash,
    previewOnly,
  };
  if (!normalizeBool(
    rawOptions.omitQuestionBody ?? rawOptions.omit_question_body,
    false,
  )) {
    delete options.omitQuestionBody;
    delete options.omit_question_body;
  }
  if (
    String(
      rawOptions.explanationSource || rawOptions.explanation_source || "",
    ).trim() !== "original_then_ai"
  ) {
    delete options.explanationSource;
    delete options.explanation_source;
  }

  const payload = {
    academy_id: academyId,
    document_id: documentId,
    requested_by: isUuid(requestedBy) ? requestedBy : null,
    status: "queued",
    template_profile: storageTemplateProfile,
    paper_size: paperSize,
    include_answer_sheet: includeAnswerSheet,
    include_explanation: includeExplanation,
    selected_question_ids: selectedQuestionIds,
    render_hash: renderHash,
    preview_only: previewOnly,
    options,
    output_storage_bucket: "problem-exports",
    output_storage_path: "",
    output_url: "",
    page_count: 0,
    worker_name: "",
    error_code: "",
    error_message: "",
    started_at: null,
    finished_at: null,
  };

  let { data: job, error } = await supa
    .from("pb_exports")
    .insert(payload)
    .select("*")
    .maybeSingle();
  if (error && /render_hash|preview_only/i.test(String(error.message || ""))) {
    const fallbackPayload = { ...payload };
    delete fallbackPayload.render_hash;
    delete fallbackPayload.preview_only;
    ({ data: job, error } = await supa
      .from("pb_exports")
      .insert(fallbackPayload)
      .select("*")
      .maybeSingle());
  }
  if (error || !job) {
    sendJson(res, 500, {
      ok: false,
      error: `export_job_insert_failed:${error?.message || "unknown"}`,
    });
    return;
  }
  sendJson(res, 201, { ok: true, job });
}

async function listExportJobs(url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academyId must be uuid" });
    return;
  }
  const status = String(url.searchParams.get("status") || "").trim();
  const documentId = String(url.searchParams.get("documentId") || "").trim();
  const renderHash = String(url.searchParams.get("renderHash") || "").trim();
  const previewOnlyRaw = String(
    url.searchParams.get("previewOnly") || "",
  ).trim();
  const previewOnlyFilter =
    previewOnlyRaw.length > 0 ? normalizeBool(previewOnlyRaw, false) : null;
  const limit = normalizeLimit(url.searchParams.get("limit"), 30, 120);
  let data = null;
  {
    let q = supa
      .from("pb_exports")
      .select("*")
      .eq("academy_id", academyId)
      .order("created_at", { ascending: false })
      .limit(limit);
    if (status) q = q.eq("status", status);
    if (documentId) q = q.eq("document_id", documentId);
    if (renderHash) q = q.eq("render_hash", renderHash);
    if (previewOnlyFilter != null) q = q.eq("preview_only", previewOnlyFilter);

    const result = await q;
    if (
      result.error &&
      /render_hash|preview_only/i.test(String(result.error.message || ""))
    ) {
      let fallback = supa
        .from("pb_exports")
        .select("*")
        .eq("academy_id", academyId)
        .order("created_at", { ascending: false })
        .limit(limit);
      if (status) fallback = fallback.eq("status", status);
      if (documentId) fallback = fallback.eq("document_id", documentId);
      const fallbackResult = await fallback;
      if (fallbackResult.error) {
        sendJson(res, 500, {
          ok: false,
          error: `export_job_list_failed:${fallbackResult.error.message}`,
        });
        return;
      }
      data = fallbackResult.data || [];
    } else if (result.error) {
      sendJson(res, 500, {
        ok: false,
        error: `export_job_list_failed:${result.error.message}`,
      });
      return;
    } else {
      data = result.data || [];
    }
  }
  let jobs = data || [];
  if (renderHash) {
    jobs = jobs.filter((job) => {
      const rowHash = String(
        job?.render_hash || job?.options?.renderHash || "",
      ).trim();
      return rowHash === renderHash;
    });
  }
  if (previewOnlyFilter != null) {
    jobs = jobs.filter((job) => {
      const rowPreviewOnly =
        job?.preview_only === true || job?.options?.previewOnly === true;
      return rowPreviewOnly === previewOnlyFilter;
    });
  }
  sendJson(res, 200, { ok: true, jobs });
}

async function getExportJob(jobId, url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(jobId) || !isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "jobId/academyId must be uuid" });
    return;
  }
  const { data, error } = await supa
    .from("pb_exports")
    .select("*")
    .eq("id", jobId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `export_job_get_failed:${error.message}`,
    });
    return;
  }
  if (!data) {
    sendJson(res, 404, { ok: false, error: "export_job_not_found" });
    return;
  }
  sendJson(res, 200, { ok: true, job: data });
}

async function retryExportJob(jobId, body, res) {
  const academyId = String(body.academyId || "").trim();
  if (!isUuid(jobId) || !isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "jobId/academyId must be uuid" });
    return;
  }
  const { data: oldJob, error: oldErr } = await supa
    .from("pb_exports")
    .select("*")
    .eq("id", jobId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (oldErr) {
    sendJson(res, 500, {
      ok: false,
      error: `export_job_lookup_failed:${oldErr.message}`,
    });
    return;
  }
  if (!oldJob) {
    sendJson(res, 404, { ok: false, error: "export_job_not_found" });
    return;
  }
  if (oldJob.status === "rendering") {
    sendJson(res, 409, { ok: false, error: "export_job_in_progress" });
    return;
  }
  const { data: updated, error: updErr } = await supa
    .from("pb_exports")
    .update({
      status: "queued",
      error_code: "",
      error_message: "",
      output_storage_path: "",
      output_url: "",
      page_count: 0,
      started_at: null,
      finished_at: null,
      updated_at: new Date().toISOString(),
    })
    .eq("id", jobId)
    .select("*")
    .maybeSingle();
  if (updErr || !updated) {
    sendJson(res, 500, {
      ok: false,
      error: `export_job_retry_failed:${updErr?.message || "unknown"}`,
    });
    return;
  }
  sendJson(res, 200, { ok: true, job: updated });
}

async function cleanupExportArtifact(jobId, body, res) {
  const academyId = String(body.academyId || "").trim();
  if (!isUuid(jobId) || !isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "jobId/academyId must be uuid" });
    return;
  }
  const { data: job, error: lookupErr } = await supa
    .from("pb_exports")
    .select("id,output_storage_bucket,output_storage_path,result_summary")
    .eq("id", jobId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (lookupErr) {
    sendJson(res, 500, {
      ok: false,
      error: `export_job_lookup_failed:${lookupErr.message}`,
    });
    return;
  }
  if (!job) {
    sendJson(res, 404, { ok: false, error: "export_job_not_found" });
    return;
  }

  const bucket = String(job.output_storage_bucket || "").trim();
  const path = String(job.output_storage_path || "").trim();
  if (bucket && path) {
    try {
      await supa.storage.from(bucket).remove([path]);
    } catch (_) {
      // ignore storage remove failures
    }
  }

  const nowIso = new Date().toISOString();
  const { data: updated, error: updErr } = await supa
    .from("pb_exports")
    .update({
      output_storage_bucket: "",
      output_storage_path: "",
      output_url: "",
      updated_at: nowIso,
      result_summary: {
        ...(job.result_summary && typeof job.result_summary === "object"
          ? job.result_summary
          : {}),
        local_saved_at: nowIso,
      },
    })
    .eq("id", jobId)
    .eq("academy_id", academyId)
    .select("*")
    .maybeSingle();
  if (updErr || !updated) {
    sendJson(res, 500, {
      ok: false,
      error: `export_cleanup_failed:${updErr?.message || "unknown"}`,
    });
    return;
  }
  sendJson(res, 200, { ok: true, job: updated });
}

function normalizeSignedUrlTtlSeconds(raw, fallbackSeconds = 60 * 15) {
  const parsed = Number.parseInt(String(raw ?? ""), 10);
  if (!Number.isFinite(parsed) || parsed <= 0) return fallbackSeconds;
  return Math.max(60, Math.min(60 * 60 * 24 * 7, parsed));
}

async function regenerateExportSignedUrl(exportJobId, url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(academyId) || !isUuid(exportJobId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/exportJobId must be uuid",
    });
    return;
  }
  const ttlSeconds = normalizeSignedUrlTtlSeconds(
    url.searchParams.get("ttlSeconds"),
  );
  const { data: job, error: jobErr } = await supa
    .from("pb_exports")
    .select("*")
    .eq("id", exportJobId)
    .eq("academy_id", academyId)
    .maybeSingle();
  if (jobErr) {
    sendJson(res, 500, {
      ok: false,
      error: `export_job_lookup_failed:${jobErr.message}`,
    });
    return;
  }
  if (!job) {
    sendJson(res, 404, { ok: false, error: "export_job_not_found" });
    return;
  }
  if (String(job.status || "").trim() !== "completed") {
    sendJson(res, 409, { ok: false, error: "export_job_not_completed" });
    return;
  }
  const bucket =
    String(job.output_storage_bucket || "problem-exports").trim() ||
    "problem-exports";
  const path = String(job.output_storage_path || "").trim();
  if (!path) {
    sendJson(res, 409, { ok: false, error: "export_output_path_empty" });
    return;
  }
  const { data: signed, error: signErr } = await supa.storage
    .from(bucket)
    .createSignedUrl(path, ttlSeconds);
  if (signErr) {
    sendJson(res, 500, {
      ok: false,
      error: `export_signed_url_failed:${signErr.message}`,
    });
    return;
  }
  const signedUrl = String(signed?.signedUrl || "").trim();
  if (!signedUrl) {
    sendJson(res, 500, { ok: false, error: "export_signed_url_empty" });
    return;
  }

  const nowIso = new Date().toISOString();
  const summary = normalizeJsonObject(job.result_summary, {});
  const issuedCountRaw = Number.parseInt(
    String(
      summary.signed_url_issued_count ?? summary.signedUrlIssuedCount ?? "0",
    ),
    10,
  );
  const issuedCount =
    Number.isFinite(issuedCountRaw) && issuedCountRaw > 0
    ? issuedCountRaw + 1
    : 1;
  try {
    await supa
      .from("pb_exports")
      .update({
        updated_at: nowIso,
        result_summary: {
          ...summary,
          signed_url_issued_count: issuedCount,
          signed_url_last_issued_at: nowIso,
        },
      })
      .eq("id", exportJobId)
      .eq("academy_id", academyId);
  } catch (_) {
    // audit update best-effort
  }

  sendJson(res, 200, {
    ok: true,
    exportJobId,
    signedUrl,
    expiresInSeconds: ttlSeconds,
    outputStorageBucket: bucket,
    outputStoragePath: path,
  });
}

function isSavedSettingsDocumentMeta(rawMeta) {
  const meta = normalizeJsonObject(rawMeta, {});
  const saved = meta.saved_settings || meta.savedSettings;
  return saved && typeof saved === "object";
}

async function cleanupLegacySavedSettings(body, res) {
  const academyId = String(body?.academyId || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academyId must be uuid" });
    return;
  }
  const dryRun = normalizeBool(body?.dryRun, true);
  const limit = normalizeLimit(body?.limit, 300, 5000);
  const { data: rows, error: listErr } = await supa
    .from("pb_documents")
    .select("id,source_filename,created_at,meta")
    .eq("academy_id", academyId)
    .order("created_at", { ascending: false })
    .limit(limit);
  if (listErr) {
    sendJson(res, 500, {
      ok: false,
      error: `legacy_documents_list_failed:${listErr.message}`,
    });
    return;
  }
  const legacyDocs = (rows || [])
    .filter((row) => isSavedSettingsDocumentMeta(row?.meta))
    .map((row) => ({
      id: String(row?.id || "").trim(),
      sourceFilename: String(row?.source_filename || "").trim(),
      createdAt: row?.created_at || null,
    }))
    .filter((row) => isUuid(row.id));

  if (legacyDocs.length === 0) {
    sendJson(res, 200, {
      ok: true,
      dryRun,
      scanned: Number(rows?.length || 0),
      legacyDocumentCount: 0,
      deletedDocumentCount: 0,
      deletedPresetCount: 0,
      documents: [],
    });
    return;
  }

  if (dryRun) {
    sendJson(res, 200, {
      ok: true,
      dryRun: true,
      scanned: Number(rows?.length || 0),
      legacyDocumentCount: legacyDocs.length,
      deletedDocumentCount: 0,
      deletedPresetCount: 0,
      documents: legacyDocs,
    });
    return;
  }

  const legacyIds = legacyDocs.map((row) => row.id);
  let deletedPresetCount = 0;
  for (const idChunk of chunkArray(legacyIds, 200)) {
    const { data: deletedPresets } = await supa
      .from("pb_export_presets")
      .delete()
      .eq("academy_id", academyId)
      .in("document_id", idChunk)
      .select("id");
    deletedPresetCount += Number(
      Array.isArray(deletedPresets) ? deletedPresets.length : 0,
    );
  }
  let deletedDocumentCount = 0;
  for (const idChunk of chunkArray(legacyIds, 150)) {
    const { data: deletedDocs, error: delErr } = await supa
      .from("pb_documents")
      .delete()
      .eq("academy_id", academyId)
      .in("id", idChunk)
      .select("id");
    if (delErr) {
      sendJson(res, 500, {
        ok: false,
        error: `legacy_documents_delete_failed:${delErr.message}`,
      });
      return;
    }
    deletedDocumentCount += Number(
      Array.isArray(deletedDocs) ? deletedDocs.length : 0,
    );
  }

  sendJson(res, 200, {
    ok: true,
    dryRun: false,
    scanned: Number(rows?.length || 0),
    legacyDocumentCount: legacyDocs.length,
    deletedDocumentCount,
    deletedPresetCount,
    documents: legacyDocs,
  });
}

async function saveSettingsAsDocument(body, res) {
  const academyId = String(body.academyId || "").trim();
  const sourceDocumentId = String(body.sourceDocumentId || "").trim();
  const createdBy = String(body.createdBy || "").trim();
  const rawDisplayName = body.displayName;
  // 선택적 presetId — 전달되면 기존 preset 행을 update 하고, 없으면 새로 insert 한다.
  const presetIdToUpdate = String(body.presetId || "").trim();
  const rawRenderConfig = normalizeJsonObject(body.renderConfig, {});
  const selectedQuestionUidsOrderedInput = normalizeUuidListOrdered(
    body.selectedQuestionUidsOrdered || body.selectedQuestionUids,
  );
  const selectedQuestionIdsOrderedInput = normalizeUuidListOrdered(
    body.selectedQuestionIdsOrdered || body.selectedQuestionIds,
  );
  if (!isUuid(academyId) || !isUuid(sourceDocumentId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/sourceDocumentId must be uuid",
    });
    return;
  }
  if (
    selectedQuestionUidsOrderedInput.length === 0 &&
    selectedQuestionIdsOrderedInput.length === 0
  ) {
    sendJson(res, 400, {
      ok: false,
      error:
        "selectedQuestionUidsOrdered or selectedQuestionIdsOrdered must be uuid[]",
    });
    return;
  }

  const sourceDoc = await ensureDocumentBelongs(academyId, sourceDocumentId);
  if (!sourceDoc) {
    sendJson(res, 404, { ok: false, error: "source_document_not_found" });
    return;
  }

  try {
    const sourceQuestionRowsByUid = new Map();
    const sourceQuestionRowsById = new Map();
    if (selectedQuestionUidsOrderedInput.length > 0) {
      for (const uidChunk of chunkArray(
        selectedQuestionUidsOrderedInput,
        200,
      )) {
        const { data: rows, error: rowErr } = await supa
          .from("pb_questions")
          .select("id,question_uid,document_id,meta")
          .eq("academy_id", academyId)
          .eq("is_published", true)
          .in("question_uid", uidChunk);
        if (rowErr) {
          sendJson(res, 500, {
            ok: false,
            error: `save_settings_question_uid_lookup_failed:${rowErr.message}`,
          });
          return;
        }
        for (const row of rows || []) {
          const uid = String(row?.question_uid || "").trim();
          if (!isUuid(uid)) continue;
          sourceQuestionRowsByUid.set(uid, row);
        }
      }
    } else {
      for (const idChunk of chunkArray(selectedQuestionIdsOrderedInput, 200)) {
        const { data: rows, error: rowErr } = await supa
          .from("pb_questions")
          .select("id,question_uid,document_id,meta")
          .eq("academy_id", academyId)
          .eq("is_published", true)
          .in("id", idChunk);
        if (rowErr) {
          sendJson(res, 500, {
            ok: false,
            error: `save_settings_question_id_lookup_failed:${rowErr.message}`,
          });
          return;
        }
        for (const row of rows || []) {
          const id = String(row?.id || "").trim();
          if (!isUuid(id)) continue;
          sourceQuestionRowsById.set(id, row);
        }
      }
    }

    const orderedSourceRows = [];
    const missingQuestionUids = [];
    const missingQuestionIds = [];
    if (selectedQuestionUidsOrderedInput.length > 0) {
      for (const uid of selectedQuestionUidsOrderedInput) {
        const row = sourceQuestionRowsByUid.get(uid);
        if (!row) {
          missingQuestionUids.push(uid);
          continue;
        }
        orderedSourceRows.push(row);
      }
    } else {
      for (const id of selectedQuestionIdsOrderedInput) {
        const row = sourceQuestionRowsById.get(id);
        if (!row) {
          missingQuestionIds.push(id);
          continue;
        }
        orderedSourceRows.push(row);
      }
    }
    if (missingQuestionUids.length > 0) {
      sendJson(res, 404, {
        ok: false,
        error: "selected_question_uids_not_found",
        missingQuestionUids: missingQuestionUids,
      });
      return;
    }
    if (missingQuestionIds.length > 0) {
      sendJson(res, 404, {
        ok: false,
        error: "selected_question_ids_not_found",
        missingQuestionIds: missingQuestionIds,
      });
      return;
    }
    if (orderedSourceRows.length === 0) {
      sendJson(res, 400, {
        ok: false,
        error: "selected_questions_empty_after_validation",
      });
      return;
    }

    const selectedQuestionIdsOrdered = orderedSourceRows
      .map((row) => String(row?.id || "").trim())
      .filter((id) => isUuid(id));
    const selectedQuestionUidsOrdered = orderedSourceRows
      .map((row) => {
        const uid = String(row?.question_uid || "").trim();
        if (isUuid(uid)) return uid;
        return String(row?.id || "").trim();
      })
      .filter((uid) => isUuid(uid));
    const sourceQuestionDocIds = Array.from(
      new Set(
        orderedSourceRows
          .map((row) => String(row?.document_id || "").trim())
          .filter((id) => isUuid(id)),
      ),
    );
    const templateProfile = normalizeTemplateProfile(
      body.templateProfile || rawRenderConfig.templateProfile,
    );
    const paperSize = normalizePaper(
      body.paperSize || rawRenderConfig.paperSize || "A4",
    );
    const includeAnswerSheet = normalizeBool(
      body.includeAnswerSheet ?? rawRenderConfig.includeAnswerSheet,
      true,
    );
    const includeExplanation = normalizeBool(
      body.includeExplanation ?? rawRenderConfig.includeExplanation,
      false,
    );
    const includeQuestionScore = normalizeBool(
      body.includeQuestionScore ?? rawRenderConfig.includeQuestionScore,
      false,
    );
    const fallbackQuestionMode = normalizeQuestionMode(
      body.questionMode || rawRenderConfig.questionMode || "original",
    );
    const sourceQuestionModeByQuestionUid = normalizeQuestionModeMap(
      body.questionModeByQuestionUid || body.questionModeByQuestionId,
      selectedQuestionUidsOrdered,
      fallbackQuestionMode,
    );
    const requestedQuestionScoreByQuestionUid =
      body.questionScoreByQuestionUid ||
      body.questionScoreByQuestionId ||
      rawRenderConfig.questionScoreByQuestionUid ||
      rawRenderConfig.questionScoreByQuestionId;
    const currentQuestionScoreByQuestionUid = questionScoreMapFromRows(
      orderedSourceRows,
      selectedQuestionUidsOrdered,
    );
    const sourceQuestionScoreByQuestionUid = normalizeQuestionScoreMap(
      currentQuestionScoreByQuestionUid,
      selectedQuestionUidsOrdered,
      requestedQuestionScoreByQuestionUid,
    );

    const normalizedRenderConfig = normalizeExportRenderConfig(
      {
        ...rawRenderConfig,
        questionMode: fallbackQuestionMode,
        selectedQuestionUidsOrdered,
        questionModeByQuestionUid: sourceQuestionModeByQuestionUid,
        includeQuestionScore,
        questionScoreByQuestionUid: sourceQuestionScoreByQuestionUid,
      },
      selectedQuestionUidsOrdered,
      {
        questionMode: fallbackQuestionMode,
        subjectTitleText:
          String(rawRenderConfig.subjectTitleText || "").trim() || "수학 영역",
        titlePageTopText:
          String(rawRenderConfig.titlePageTopText || "")
            .replace(/\s+/g, " ")
            .trim() || DEFAULT_TITLE_PAGE_TOP_TEXT,
        titlePageGoalText:
          String(rawRenderConfig.titlePageGoalText || "")
            .replace(/\s+/g, " ")
            .trim() || DEFAULT_TITLE_PAGE_GOAL_TEXT,
        timeLimitText: String(
          rawRenderConfig.timeLimitText ||
            rawRenderConfig.examTimeLimitText ||
            "",
        )
          .replace(/\s+/g, " ")
            .trim(),
        includeAcademyLogo: normalizeBool(
          rawRenderConfig.includeAcademyLogo,
          false,
        ),
        includeCoverPage: normalizeBool(
          rawRenderConfig.includeCoverPage,
          false,
        ),
        coverPageTexts: normalizeJsonObject(rawRenderConfig.coverPageTexts, {}),
        includeQuestionScore,
        questionScoreByQuestionUid: sourceQuestionScoreByQuestionUid,
      },
    );

    const renderConfig = {
      ...normalizedRenderConfig,
      templateProfile,
      paperSize,
      includeAnswerSheet,
      includeExplanation,
      includeQuestionScore,
      selectedQuestionUidsOrdered,
      questionModeByQuestionUid: sourceQuestionModeByQuestionUid,
      questionScoreByQuestionUid: sourceQuestionScoreByQuestionUid,
      // Legacy aliases kept during rollout.
      selectedQuestionIdsOrdered: selectedQuestionUidsOrdered,
      questionModeByQuestionId: sourceQuestionModeByQuestionUid,
      questionScoreByQuestionId: sourceQuestionScoreByQuestionUid,
    };
    const presetKind = normalizePresetKind(
      body.presetKind || body.preset_kind || rawRenderConfig.presetKind,
      "settings",
    );
    renderConfig.presetKind = presetKind;
    if (presetKind === "assignment") {
      renderConfig.assignmentLibraryKind = "generated_assignment";
      const assignmentStringKeys = [
        "assignmentBookLabel",
        "assignmentBookName",
        "assignmentBookId",
        "assignmentBookGradeLabel",
        "assignmentGradeLabel",
        "assignmentCourseLabel",
        "assignmentSchoolName",
        "assignmentFlowName",
        "assignmentFlowId",
        "flowName",
        "preferredFlowName",
        "assignmentFlow",
      ];
      for (const key of assignmentStringKeys) {
        const value = String(rawRenderConfig[key] || "")
          .replace(/\s+/g, " ")
          .trim();
        if (value) renderConfig[key] = value;
      }
      const assignmentQuestionCount = Number.parseInt(
        String(rawRenderConfig.assignmentQuestionCount || ""),
        10,
      );
      if (
        Number.isFinite(assignmentQuestionCount) &&
        assignmentQuestionCount > 0
      ) {
        renderConfig.assignmentQuestionCount = assignmentQuestionCount;
      }
    }
    const presetDisplayName = normalizePresetDisplayName(
      rawDisplayName,
      String(sourceDoc.source_filename || "").trim() || "문제은행 프리셋",
    );

    let preset;
    let presetErr;
    let responseMode = "reference_preset";
    let responseStatus = 201;
    if (isUuid(presetIdToUpdate)) {
      // 기존 preset 업데이트 흐름 — academy_id 일치 여부 확인 후 덮어쓴다.
      const { data: existingPreset, error: existingErr } = await supa
        .from("pb_export_presets")
        .select("id")
        .eq("academy_id", academyId)
        .eq("id", presetIdToUpdate)
        .maybeSingle();
      if (existingErr) {
        sendJson(res, 500, {
          ok: false,
          error: `save_settings_preset_lookup_failed:${existingErr.message}`,
        });
        return;
      }
      if (!existingPreset) {
        sendJson(res, 404, { ok: false, error: "preset_not_found" });
        return;
      }
      const updateResult = await supa
        .from("pb_export_presets")
        .update({
          source_document_id: sourceDocumentId,
          source_document_ids: sourceQuestionDocIds,
          preset_kind: presetKind,
          render_config: renderConfig,
          selected_question_uids: selectedQuestionUidsOrdered,
          selected_question_ids: selectedQuestionIdsOrdered,
          question_mode_by_question_uid: sourceQuestionModeByQuestionUid,
          question_mode_by_question_id: sourceQuestionModeByQuestionUid,
          display_name: presetDisplayName,
          updated_at: new Date().toISOString(),
        })
        .eq("academy_id", academyId)
        .eq("id", presetIdToUpdate)
        .select("*")
        .maybeSingle();
      preset = updateResult.data;
      presetErr = updateResult.error;
      responseMode = "reference_preset_update";
      responseStatus = 200;
    } else {
      const insertResult = await supa
        .from("pb_export_presets")
        .insert({
          academy_id: academyId,
          source_document_id: sourceDocumentId,
          document_id: null,
          source_document_ids: sourceQuestionDocIds,
          preset_kind: presetKind,
          render_config: renderConfig,
          selected_question_uids: selectedQuestionUidsOrdered,
          selected_question_ids: selectedQuestionIdsOrdered,
          question_mode_by_question_uid: sourceQuestionModeByQuestionUid,
          question_mode_by_question_id: sourceQuestionModeByQuestionUid,
          display_name: presetDisplayName,
          created_by: isUuid(createdBy) ? createdBy : null,
        })
        .select("*")
        .maybeSingle();
      preset = insertResult.data;
      presetErr = insertResult.error;
    }
    if (presetErr || !preset) {
      throw new Error(
        `save_settings_preset_save_failed:${presetErr?.message || "unknown"}`,
      );
    }

    sendJson(res, responseStatus, {
      ok: true,
      preset,
      copiedQuestionCount: 0,
      selectedQuestionIds: selectedQuestionIdsOrdered,
      selectedQuestionUids: selectedQuestionUidsOrdered,
      sourceDocumentIds: sourceQuestionDocIds,
      sourceDocumentId,
      mode: responseMode,
    });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `save_settings_failed:${compact(err?.message || err, 400)}`,
    });
  }
}

async function getDocumentExportPreset(documentId, url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(documentId) || !isUuid(academyId)) {
    sendJson(res, 400, {
      ok: false,
      error: "documentId/academyId must be uuid",
    });
    return;
  }
  const doc = await ensureDocumentBelongs(academyId, documentId);
  if (!doc) {
    sendJson(res, 404, { ok: false, error: "document_not_found" });
    return;
  }
  const { data, error } = await supa
    .from("pb_export_presets")
    .select("*")
    .eq("academy_id", academyId)
    .eq("preset_kind", "settings")
    .or(
      [
        `source_document_id.eq.${documentId}`,
        `source_document_ids.cs.{${documentId}}`,
      ].join(","),
    )
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `export_preset_get_failed:${error.message}`,
    });
    return;
  }
  sendJson(res, 200, { ok: true, preset: data || null });
}

async function handleSyncNaesinPresetForDocument(documentId, body, res) {
  if (!isUuid(documentId)) {
    sendJson(res, 400, { ok: false, error: "documentId must be uuid" });
    return;
  }
  try {
    const preserveCustomLayout = body?.preserveCustomLayout !== false;
    const result = await syncMiddleSchoolPresetForDocument(supa, documentId, {
      preserveCustomLayout,
    });
    sendJson(res, 200, { ok: true, ...result });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `naesin_preset_sync_failed:${compact(err?.message || err, 400)}`,
    });
  }
}

async function listExportPresets(url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academyId must be uuid" });
    return;
  }
  const limit = normalizeLimit(url.searchParams.get("limit"), 100, 500);
  const presetKind = normalizePresetKind(
    url.searchParams.get("presetKind") || url.searchParams.get("kind"),
    "settings",
  );
  const offsetRaw = Number.parseInt(
    String(url.searchParams.get("offset") || "0"),
    10,
  );
  const offset = Number.isFinite(offsetRaw) && offsetRaw > 0 ? offsetRaw : 0;

  let query = supa
    .from("pb_export_presets")
    .select(
      [
        "id",
        "academy_id",
        "source_document_id",
        "source_document_ids",
        "document_id",
        "preset_kind",
        "display_name",
        "render_config",
        "selected_question_uids",
        "selected_question_ids",
        "question_mode_by_question_uid",
        "question_mode_by_question_id",
        "assignment_library_order",
        "created_at",
        "updated_at",
      ].join(","),
    )
    .eq("academy_id", academyId)
    .eq("preset_kind", presetKind)
    .order("assignment_library_order", {
      ascending: true,
      nullsFirst: false,
    })
    .order("created_at", { ascending: false })
    .range(offset, offset + limit - 1);
  const { data: rows, error } = await query;
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `export_presets_list_failed:${error.message}`,
    });
    return;
  }

  const documentIds = Array.from(
    new Set(
      (rows || [])
        .flatMap((row) => [
          String(row?.source_document_id || "").trim(),
          ...(Array.isArray(row?.source_document_ids)
            ? row.source_document_ids.map((one) => String(one || "").trim())
            : []),
          String(row?.document_id || "").trim(),
        ])
        .filter((id) => isUuid(id)),
    ),
  );
  const documentNameMap = new Map();
  for (const chunk of chunkArray(documentIds, 250)) {
    const { data: docs, error: docErr } = await supa
      .from("pb_documents")
      .select("id,source_filename")
      .eq("academy_id", academyId)
      .in("id", chunk);
    if (docErr) {
      sendJson(res, 500, {
        ok: false,
        error: `export_presets_document_lookup_failed:${docErr.message}`,
      });
      return;
    }
    for (const doc of docs || []) {
      const id = String(doc?.id || "").trim();
      if (!isUuid(id)) continue;
      documentNameMap.set(id, String(doc?.source_filename || "").trim());
    }
  }

  const presets = (rows || []).map((row) => {
    const sourceDocumentId = String(row?.source_document_id || "").trim();
    const sourceDocumentIds = Array.isArray(row?.source_document_ids)
      ? row.source_document_ids
          .map((one) => String(one || "").trim())
        .filter((id) => isUuid(id))
      : [];
    const documentId = String(row?.document_id || "").trim();
    const renderConfig = normalizeJsonObject(row?.render_config, {});
    const selectedQuestionUids = Array.isArray(row?.selected_question_uids)
      ? row.selected_question_uids
      : [];
    const selectedQuestionIds = Array.isArray(row?.selected_question_ids)
      ? row.selected_question_ids
      : [];
    const fallbackName =
      documentNameMap.get(sourceDocumentId) ||
      documentNameMap.get(sourceDocumentIds[0]) ||
      documentNameMap.get(documentId) ||
      `세팅저장 ${String(row?.created_at || "").slice(0, 10)}`;
    const questionModeByQuestionUid = normalizeJsonObject(
      row?.question_mode_by_question_uid || row?.question_mode_by_question_id,
      {},
    );
    return {
      id: String(row?.id || "").trim(),
      academyId: String(row?.academy_id || "").trim(),
      sourceDocumentId,
      sourceDocumentIds,
      documentId,
      presetKind: normalizePresetKind(row?.preset_kind, "settings"),
      preset_kind: normalizePresetKind(row?.preset_kind, "settings"),
      displayName: normalizePresetDisplayName(row?.display_name, fallbackName),
      sourceDocumentName:
        documentNameMap.get(sourceDocumentId) ||
        documentNameMap.get(sourceDocumentIds[0]) ||
        "",
      documentName: documentNameMap.get(documentId) || "",
      selectedQuestionUids,
      selectedQuestionIds: selectedQuestionUids,
      selectedQuestionCount:
        selectedQuestionUids.length || selectedQuestionIds.length,
      renderConfig,
      questionModeByQuestionUid,
      questionModeByQuestionId: questionModeByQuestionUid,
      templateProfile: String(renderConfig.templateProfile || "").trim(),
      paperSize: String(renderConfig.paperSize || "").trim(),
      includeAnswerSheet: renderConfig.includeAnswerSheet === true,
      includeExplanation: renderConfig.includeExplanation === true,
      includeQuestionScore: renderConfig.includeQuestionScore === true,
      includeAcademyLogo: renderConfig.includeAcademyLogo === true,
      assignmentLibraryOrder: Number.isFinite(row?.assignment_library_order)
        ? row.assignment_library_order
        : null,
      assignment_library_order: Number.isFinite(row?.assignment_library_order)
        ? row.assignment_library_order
        : null,
      createdAt: row?.created_at || null,
      updatedAt: row?.updated_at || null,
    };
  });

  sendJson(res, 200, {
    ok: true,
    presets,
    paging: { offset, limit },
  });
}

async function renameExportPreset(presetId, body, res) {
  const academyId = String(body?.academyId || "").trim();
  const displayName = normalizePresetDisplayName(body?.displayName);
  if (!isUuid(academyId) || !isUuid(presetId)) {
    sendJson(res, 400, { ok: false, error: "academyId/presetId must be uuid" });
    return;
  }
  if (!displayName) {
    sendJson(res, 400, { ok: false, error: "displayName required" });
    return;
  }

  const { data: preset, error: presetErr } = await supa
    .from("pb_export_presets")
    .update({
      display_name: displayName,
      updated_at: new Date().toISOString(),
    })
    .eq("id", presetId)
    .eq("academy_id", academyId)
    .select("*")
    .maybeSingle();
  if (presetErr) {
    sendJson(res, 500, {
      ok: false,
      error: `export_preset_rename_failed:${presetErr.message}`,
    });
    return;
  }
  if (!preset) {
    sendJson(res, 404, { ok: false, error: "export_preset_not_found" });
    return;
  }

  sendJson(res, 200, { ok: true, preset });
}

async function updateExportPresetOrder(body, res) {
  const academyId = String(body?.academyId || "").trim();
  const presetKind = normalizePresetKind(
    body?.presetKind || body?.kind,
    "assignment",
  );
  const orderedPresetIds = Array.isArray(body?.orderedPresetIds)
    ? body.orderedPresetIds
        .map((one) => String(one || "").trim())
        .filter((id) => isUuid(id))
    : [];
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academyId must be uuid" });
    return;
  }
  if (orderedPresetIds.length === 0) {
    sendJson(res, 400, { ok: false, error: "orderedPresetIds required" });
    return;
  }

  const { data: rows, error: lookupErr } = await supa
    .from("pb_export_presets")
    .select("id,render_config")
    .eq("academy_id", academyId)
    .eq("preset_kind", presetKind)
    .in("id", orderedPresetIds);
  if (lookupErr) {
    sendJson(res, 500, {
      ok: false,
      error: `export_preset_order_lookup_failed:${lookupErr.message}`,
    });
    return;
  }

  const orderById = new Map(orderedPresetIds.map((id, index) => [id, index]));
  const now = new Date().toISOString();
  for (const row of rows || []) {
    const id = String(row?.id || "").trim();
    const order = orderById.get(id);
    if (!isUuid(id) || !Number.isFinite(order)) continue;
    const renderConfig = normalizeJsonObject(row?.render_config, {});
    renderConfig.assignmentLibraryOrder = order;
    const { error: updateErr } = await supa
      .from("pb_export_presets")
      .update({
        assignment_library_order: order,
        render_config: renderConfig,
        updated_at: now,
      })
      .eq("academy_id", academyId)
      .eq("preset_kind", presetKind)
      .eq("id", id);
    if (updateErr) {
      sendJson(res, 500, {
        ok: false,
        error: `export_preset_order_update_failed:${updateErr.message}`,
      });
      return;
    }
  }

  sendJson(res, 200, { ok: true, updatedCount: (rows || []).length });
}

async function deleteExportPreset(presetId, body, res) {
  const academyId = String(body?.academyId || "").trim();
  if (!isUuid(academyId) || !isUuid(presetId)) {
    sendJson(res, 400, { ok: false, error: "academyId/presetId must be uuid" });
    return;
  }
  const { data, error } = await supa
    .from("pb_export_presets")
    .delete()
    .eq("academy_id", academyId)
    .eq("id", presetId)
    .select("id")
    .limit(1);
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `export_preset_delete_failed:${error.message}`,
    });
    return;
  }
  if (!Array.isArray(data) || data.length === 0) {
    sendJson(res, 404, { ok: false, error: "export_preset_not_found" });
    return;
  }
  sendJson(res, 200, { ok: true, deletedPresetId: presetId });
}

async function documentSummary(url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  const documentId = String(url.searchParams.get("documentId") || "").trim();
  if (!isUuid(academyId) || !isUuid(documentId)) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId/documentId must be uuid",
    });
    return;
  }
  const doc = await ensureDocumentBelongs(academyId, documentId);
  if (!doc) {
    sendJson(res, 404, { ok: false, error: "document_not_found" });
    return;
  }
  const { data: latestExtractJob } = await supa
    .from("pb_extract_jobs")
    .select("*")
    .eq("academy_id", academyId)
    .eq("document_id", documentId)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  const { data: latestExportJob } = await supa
    .from("pb_exports")
    .select("*")
    .eq("academy_id", academyId)
    .eq("document_id", documentId)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  const { count: questionCount } = await supa
    .from("pb_questions")
    .select("id", { count: "exact", head: true })
    .eq("academy_id", academyId)
    .eq("document_id", documentId);

  sendJson(res, 200, {
    ok: true,
    summary: {
      document: doc,
      latestExtractJob: latestExtractJob || null,
      latestExportJob: latestExportJob || null,
      questionCount,
    },
  });
}

// ---------------------------------------------------------------------------
// 단일 문항의 객관식 보기 + 정답 라벨을 AI(Gemini) 로 자동 생성해 pb_questions 에 기록한다.
//
// 매니저 UI 에서 사용자가 "객관식 허용" 을 새로 켜는 순간 호출된다. 보기가 이미 저장되어
// 있는 문항에는 기본적으로 손대지 않고(skip), 사용자가 force=true 를 명시할 때만 재생성한다.
// ---------------------------------------------------------------------------
async function generateObjectiveForQuestion(questionId, body, res) {
  if (!isUuid(questionId)) {
    sendJson(res, 400, { ok: false, error: "questionId must be uuid" });
    return;
  }
  const force = body?.force === true;

  const { data: row, error: fetchError } = await supa
    .from("pb_questions")
    .select(
      "id,academy_id,document_id,question_number,question_type,stem," +
        "allow_objective,allow_subjective,objective_choices,objective_answer_key," +
        "objective_generated,subjective_answer,flags,source_type_code,meta",
    )
    .eq("id", questionId)
    .maybeSingle();

  if (fetchError) {
    sendJson(res, 500, {
      ok: false,
      error: `question_fetch_failed:${fetchError.message}`,
    });
    return;
  }
  if (!row) {
    sendJson(res, 404, { ok: false, error: "question_not_found" });
    return;
  }

  const existingChoices = Array.isArray(row.objective_choices)
    ? row.objective_choices
    : [];
  const existingAnswerKey = String(row.objective_answer_key || "").trim();
  const hasUsableChoices =
    existingChoices.filter((c) => String(c?.text || "").trim().length > 0)
      .length >= 2 && existingAnswerKey.length > 0;

  if (!force && hasUsableChoices) {
    sendJson(res, 200, {
      ok: true,
      skipped: true,
      reason: "choices_already_exist",
      objective_choices: existingChoices,
      objective_answer_key: existingAnswerKey,
      objective_generated: row.objective_generated === true,
      allow_objective: row.allow_objective === true,
    });
    return;
  }

  const examProfileHint =
    row.source_type_code === "susi_sunsi" ? "susi_sunsi" : "naesin";

  let draft;
  try {
    draft = await generateObjectiveDraftForQuestion({
      questionNumber: row.question_number || "1",
      stem: row.stem || "",
      subjectiveAnswer: row.subjective_answer || "",
      examProfileHint,
    });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `objective_generation_failed:${compact(err?.message || err)}`,
    });
    return;
  }

  if (
    !draft ||
    !Array.isArray(draft.choices) ||
    draft.choices.length < 5 ||
    !draft.answerKey
  ) {
    // 생성 실패 — DB 는 건드리지 않는다. 매니저 UI 가 스낵바로 알림.
    const flags = Array.from(
      new Set([
        ...(Array.isArray(row.flags) ? row.flags : []),
        "objective_generation_failed",
      ]),
    );
    sendJson(res, 200, {
      ok: true,
      skipped: false,
      success: false,
      error: draft?.error || "insufficient_choices",
      flags,
    });
    return;
  }

  const generated = draft.generated === true || draft.usedFallback === true;
  const prevFlags = Array.isArray(row.flags) ? row.flags : [];
  const flagSet = new Set(
    prevFlags.filter(
      (f) =>
        f !== "objective_generation_failed" &&
        f !== "objective_generation_error",
    ),
  );
  if (draft.usedFallback) flagSet.add("objective_generated_fallback");
  if (draft.error) flagSet.add("objective_generation_warning");
  const newFlags = Array.from(flagSet);

  const prevMeta = row.meta && typeof row.meta === "object" ? row.meta : {};
  const newMeta = {
    ...prevMeta,
    allow_objective: true,
    objective_answer_key: draft.answerKey,
    objective_generated: generated,
  };

  const { data: updated, error: updateError } = await supa
    .from("pb_questions")
    .update({
      allow_objective: true,
      objective_choices: draft.choices,
      objective_answer_key: draft.answerKey,
      objective_generated: generated,
      flags: newFlags,
      meta: newMeta,
    })
    .eq("id", questionId)
    .select(
      "id,allow_objective,objective_choices,objective_answer_key,objective_generated,flags,meta",
    )
    .single();

  if (updateError) {
    sendJson(res, 500, {
      ok: false,
      error: `question_update_failed:${updateError.message}`,
    });
    return;
  }

  sendJson(res, 200, {
    ok: true,
    skipped: false,
    success: true,
    used_fallback: draft.usedFallback === true,
    objective_choices: updated.objective_choices,
    objective_answer_key: updated.objective_answer_key,
    objective_generated: updated.objective_generated === true,
    allow_objective: updated.allow_objective === true,
    flags: updated.flags,
  });
}

async function listQuestions(url, res) {
  const academyId = String(url.searchParams.get("academyId") || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academyId must be uuid" });
    return;
  }

  const documentId = String(url.searchParams.get("documentId") || "").trim();
  const curriculumCode = normalizeCurriculumCode(
    url.searchParams.get("curriculumCode"),
  );
  const sourceTypeCode = normalizeSourceTypeCode(
    url.searchParams.get("sourceTypeCode"),
  );
  const gradeLabel = String(url.searchParams.get("gradeLabel") || "").trim();
  const schoolName = String(url.searchParams.get("schoolName") || "").trim();
  const questionType = String(
    url.searchParams.get("questionType") || "",
  ).trim();
  const examYearRaw = String(url.searchParams.get("examYear") || "").trim();
  const examYear = Number.parseInt(examYearRaw, 10);
  const limit = normalizeLimit(url.searchParams.get("limit"), 80, 400);
  const offsetRaw = Number.parseInt(
    String(url.searchParams.get("offset") || "0"),
    10,
  );
  const offset = Number.isFinite(offsetRaw) && offsetRaw > 0 ? offsetRaw : 0;

  let q = supa.from("pb_questions").select("*").eq("academy_id", academyId);
  if (documentId) q = q.eq("document_id", documentId);
  if (curriculumCode) q = q.eq("curriculum_code", curriculumCode);
  if (sourceTypeCode) q = q.eq("source_type_code", sourceTypeCode);
  if (gradeLabel) q = q.ilike("grade_label", `%${gradeLabel}%`);
  if (schoolName) q = q.ilike("school_name", `%${schoolName}%`);
  if (questionType) q = q.eq("question_type", questionType);
  if (Number.isFinite(examYear) && examYear > 0)
    q = q.eq("exam_year", examYear);

  q = q
    .order("created_at", { ascending: false })
    .range(offset, offset + limit - 1);

  const { data, error } = await q;
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `question_list_failed:${error.message}`,
    });
    return;
  }

  let questions = data || [];
  const includeDeliveryUnits =
    String(url.searchParams.get("include_delivery_units") || "").trim() ===
      "1" ||
    String(url.searchParams.get("includeDeliveryUnits") || "").trim() === "1";
  if (includeDeliveryUnits && questions.length > 0) {
    try {
      let unitQ = supa
        .from("pb_delivery_units")
        .select(
          "id,source_document_id,set_id,question_id,delivery_key,delivery_type,title,selectable,item_refs,render_policy,source_meta",
        )
        .eq("academy_id", academyId);
      if (documentId) unitQ = unitQ.eq("source_document_id", documentId);
      else
        unitQ = unitQ.in(
          "question_id",
          questions.map((qRow) => qRow.id).filter(Boolean),
        );
      const { data: units, error: unitErr } = await unitQ;
      if (!unitErr && Array.isArray(units) && units.length > 0) {
        const byQuestion = new Map();
        for (const unit of units) {
          const qid = String(unit?.question_id || "").trim();
          if (!qid) continue;
          const bucket = byQuestion.get(qid) || [];
          bucket.push(unit);
          byQuestion.set(qid, bucket);
        }
        questions = questions.map((qRow) => ({
          ...qRow,
          delivery_units: byQuestion.get(String(qRow.id || "").trim()) || [],
        }));
      }
    } catch (_) {
      // Delivery units are an additive model; never fail the legacy question list.
    }
  }

  sendJson(res, 200, {
    ok: true,
    questions,
    paging: { offset, limit },
  });
}

async function previewQuestions(res, req) {
  let body;
  try {
    body = await readJson(req);
  } catch (_) {
    sendJson(res, 400, { ok: false, error: "invalid_json" });
    return;
  }

  const academyId = String(body?.academyId || "").trim();
  const questionIds = Array.isArray(body?.questionIds)
    ? body.questionIds.map(String)
    : [];
  const layout = body?.layout || {};
  const renderConfig = body?.renderConfig || {};
  const force = body?.force === true;
  const mathEngine = body?.mathEngine || "xelatex";

  if (!academyId || questionIds.length === 0) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId and questionIds[] required",
    });
    return;
  }

  const { data: rows, error: fetchErr } = await supa
    .from("pb_questions")
    .select("*")
    .eq("academy_id", academyId)
    .in("id", questionIds);

  if (fetchErr) {
    sendJson(res, 500, {
      ok: false,
      error: `fetch_failed:${fetchErr.message}`,
    });
    return;
  }

  try {
    const previews = await generateQuestionPreviews({
      questions: rows || [],
      academyId,
      layout,
      renderConfig,
      supabaseClient: supa,
      force,
      mathEngine,
    });
    sendJson(res, 200, { ok: true, previews });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `preview_failed:${compact(err?.message || err)}`,
    });
  }
}

async function previewHtml(res, req) {
  let body;
  try {
    body = await readJson(req);
  } catch (_) {
    sendJson(res, 400, { ok: false, error: "invalid_json" });
    return;
  }

  const academyId = String(body?.academyId || "").trim();
  const questionIds = Array.isArray(body?.questionIds)
    ? body.questionIds.map(String)
    : [];
  const layout = body?.layout || {};
  const mode = String(body?.mode || "single");

  if (mode === "document") {
    try {
      const { data: rows, error: fetchErr } = await supa
        .from("pb_questions")
        .select("*")
        .eq("academy_id", academyId)
        .in("id", questionIds);
      if (fetchErr) {
        sendJson(res, 500, {
          ok: false,
          error: `fetch_failed:${fetchErr.message}`,
        });
        return;
      }
      const html = await buildDocumentHtmlForPreview({
        questions: rows || [],
        renderConfig: body?.renderConfig || {},
        profile: body?.profile || "naesin",
        paper: body?.paper || "B4",
        baseLayout: body?.baseLayout || {},
        maxQuestionsPerPage: body?.maxQuestionsPerPage || 4,
        supabaseClient: supa,
      });
      sendJson(res, 200, { ok: true, html });
    } catch (err) {
      sendJson(res, 500, {
        ok: false,
        error: `html_failed:${compact(err?.message || err)}`,
      });
    }
    return;
  }

  if (!academyId || questionIds.length === 0) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId and questionIds[] required",
    });
    return;
  }

  const { data: rows, error: fetchErr } = await supa
    .from("pb_questions")
    .select("*")
    .eq("academy_id", academyId)
    .in("id", questionIds);

  if (fetchErr) {
    sendJson(res, 500, {
      ok: false,
      error: `fetch_failed:${fetchErr.message}`,
    });
    return;
  }

  try {
    const results = await buildPreviewHtmlBatch({
      questions: rows || [],
      layout,
      supabaseClient: supa,
    });
    sendJson(res, 200, { ok: true, questions: results });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `html_failed:${compact(err?.message || err)}`,
    });
  }
}

async function previewUrls(res, req) {
  let body;
  try {
    body = await readJson(req);
  } catch (_) {
    sendJson(res, 400, { ok: false, error: "invalid_json" });
    return;
  }

  const academyId = String(body?.academyId || "").trim();
  const questionIds = Array.isArray(body?.questionIds)
    ? body.questionIds.map(String)
    : [];

  if (!academyId || questionIds.length === 0) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId and questionIds[] required",
    });
    return;
  }

  const { data: rows, error: fetchErr } = await supa
    .from("pb_questions")
    .select("id,stem,choices,equations,figure_refs,meta")
    .eq("academy_id", academyId)
    .in("id", questionIds);

  if (fetchErr) {
    sendJson(res, 500, {
      ok: false,
      error: `fetch_failed:${fetchErr.message}`,
    });
    return;
  }

  try {
    const previews = await getStoredPreviewUrls({
      questions: rows || [],
      academyId,
      supabaseClient: supa,
      mathEngine: body?.mathEngine || "xelatex",
      renderConfig: body?.renderConfig || {},
    });
    sendJson(res, 200, { ok: true, previews });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `urls_failed:${compact(err?.message || err)}`,
    });
  }
}

function inferQuestionModeFromRow(row) {
  const rawType = String(row?.question_type || row?.questionType || "")
    .replace(/\s+/g, "")
    .toLowerCase();
  if (rawType.includes("서술") || rawType.includes("essay")) return "essay";
  if (rawType.includes("객관") || rawType.includes("objective"))
    return "objective";
  if (rawType.includes("주관") || rawType.includes("subjective"))
    return "subjective";
  const choices = Array.isArray(row?.choices) ? row.choices : [];
  return choices.length >= 2 ? "objective" : "subjective";
}

async function previewPdfArtifacts(res, req) {
  let body;
  try {
    body = await readJson(req);
  } catch (_) {
    sendJson(res, 400, { ok: false, error: "invalid_json" });
    return;
  }

  const academyId = String(body?.academyId || "").trim();
  const rawQuestionIds = Array.isArray(body?.questionIds)
    ? body.questionIds.map((v) => String(v || "").trim())
    : [];
  const invalidQuestionIds = rawQuestionIds.filter((id) => !isUuid(id));
  const questionIds = normalizeUuidListOrdered(rawQuestionIds);
  const requestedDocumentId = String(body?.documentId || "").trim();
  const createJobs = body?.createJobs !== false;

  if (!isUuid(academyId) || questionIds.length === 0) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId must be uuid and questionIds[] must be non-empty",
    });
    return;
  }
  if (invalidQuestionIds.length > 0) {
    sendJson(res, 400, { ok: false, error: "questionIds must be uuid[]" });
    return;
  }
  if (requestedDocumentId && !isUuid(requestedDocumentId)) {
    sendJson(res, 400, { ok: false, error: "documentId must be uuid" });
    return;
  }
  if (requestedDocumentId) {
    const doc = await ensureDocumentBelongs(academyId, requestedDocumentId);
    if (!doc) {
      sendJson(res, 404, { ok: false, error: "document_not_found" });
      return;
    }
  }

  const { data: questionRowsById, error: fetchErr } = await supa
    .from("pb_questions")
    .select("id,question_uid,document_id,question_type,choices")
    .eq("academy_id", academyId)
    .in("id", questionIds);
  if (fetchErr) {
    sendJson(res, 500, {
      ok: false,
      error: `fetch_failed:${fetchErr.message}`,
    });
    return;
  }

  let questionRows = questionRowsById || [];
  const foundById = new Set(
    questionRows.map((r) => String(r?.id || "").trim()),
  );
  const missingByIdIds = questionIds.filter((id) => !foundById.has(id));
  if (missingByIdIds.length > 0) {
    const { data: byUidRows } = await supa
      .from("pb_questions")
      .select("id,question_uid,document_id,question_type,choices")
      .eq("academy_id", academyId)
      .in("question_uid", missingByIdIds);
    if (byUidRows && byUidRows.length > 0) {
      questionRows = [...questionRows, ...byUidRows];
    }
  }

  const rowById = new Map();
  for (const row of questionRows) {
    const id = String(row?.id || "").trim();
    const uid = String(row?.question_uid || "").trim();
    if (id) rowById.set(id, row);
    if (uid && uid !== id) rowById.set(uid, row);
  }
  const baseOptions = {
    ...normalizeJsonObject(body?.options, {}),
    ...normalizeJsonObject(body?.renderConfig, {}),
    ...normalizeJsonObject(body?.layout, {}),
  };
  const templateProfile = normalizeTemplateProfile(
    body?.templateProfile || body?.profile || baseOptions.templateProfile,
  );
  const storageTemplateProfile =
    templateProfileForPbExportsColumn(templateProfile);
  const paperSize = normalizePaper(
    body?.paperSize ||
      body?.paper ||
      baseOptions.paperSize ||
      baseOptions.paper,
  );
  const includeAnswerSheet = normalizeBool(
    body?.includeAnswerSheet ?? baseOptions.includeAnswerSheet,
    false,
  );
  const includeExplanation = normalizeBool(
    body?.includeExplanation ?? baseOptions.includeExplanation,
    false,
  );
  const forcedMathEngine = normalizeMathEngine(
    body?.mathEngine || baseOptions.mathEngine || "xelatex",
  );

  const descriptors = [];
  const immediateArtifacts = [];
  for (const questionId of questionIds) {
    const row = rowById.get(questionId);
    if (!row) {
      immediateArtifacts.push({
        questionId,
        questionUid: "",
        status: "failed",
        jobId: "",
        previewOnly: true,
        pdfUrl: "",
        thumbnailUrl: "",
        thumbnailBucket: "",
        thumbnailPath: "",
        thumbnailWidth: 0,
        thumbnailHeight: 0,
        error: "question_not_found",
      });
      continue;
    }
    const questionUid = String(row?.question_uid || row?.id || "").trim();
    const questionDocumentId = String(row?.document_id || "").trim();
    if (!questionUid || !questionDocumentId) {
      immediateArtifacts.push({
        questionId,
        questionUid,
        status: "failed",
        jobId: "",
        previewOnly: true,
        pdfUrl: "",
        thumbnailUrl: "",
        thumbnailBucket: "",
        thumbnailPath: "",
        thumbnailWidth: 0,
        thumbnailHeight: 0,
        error: "invalid_question_row",
      });
      continue;
    }
    if (requestedDocumentId && requestedDocumentId !== questionDocumentId) {
      immediateArtifacts.push({
        questionId,
        questionUid,
        status: "failed",
        jobId: "",
        previewOnly: true,
        pdfUrl: "",
        thumbnailUrl: "",
        thumbnailBucket: "",
        thumbnailPath: "",
        thumbnailWidth: 0,
        thumbnailHeight: 0,
        error: "question_document_mismatch",
      });
      continue;
    }

    const inferredMode = inferQuestionModeFromRow(row);
    const selectedQuestionUids = [questionUid];
    const sourceDocumentIds = [questionDocumentId];
    const optionsForRender = {
      ...baseOptions,
      questionMode:
        baseOptions.questionMode || baseOptions.question_mode || inferredMode,
      layoutColumns:
        baseOptions.layoutColumns ||
        baseOptions.layout_columns ||
        baseOptions.columns ||
        (templateProfile === "mock" || templateProfile === "csat" ? 2 : 1),
      maxQuestionsPerPage:
        baseOptions.maxQuestionsPerPage ||
        baseOptions.max_questions_per_page ||
        baseOptions.perPage ||
        baseOptions.questionsPerPage ||
        4,
      includeCoverPage: false,
      includeAcademyLogo: false,
      hidePreviewHeader: true,
      hideQuestionNumber: true,
      includeAnswerSheet,
      includeExplanation,
      mathEngine: forcedMathEngine,
    };
    const renderConfig = normalizeExportRenderConfig(
      optionsForRender,
      selectedQuestionUids,
      {
      questionMode: optionsForRender.questionMode,
      layoutColumns: optionsForRender.layoutColumns,
      maxQuestionsPerPage: optionsForRender.maxQuestionsPerPage,
      },
    );
    if (!renderConfig.mathEngine) {
      renderConfig.mathEngine = forcedMathEngine;
    }
    const renderHash = computeRenderHash(
      buildRenderHashPayload({
        renderConfig,
        templateProfile,
        paperSize,
        includeAnswerSheet,
        includeExplanation,
      }),
    );
    const options = buildExportOptions({
      rawOptions: optionsForRender,
      sourceDocumentIds,
      renderConfig,
      templateProfile,
      paperSize,
      includeAnswerSheet,
      includeExplanation,
      renderHash,
      previewOnly: true,
    });

    descriptors.push({
      questionId,
      questionUid,
      renderHash,
      payload: {
        academy_id: academyId,
        document_id: questionDocumentId,
        requested_by: null,
        status: "queued",
        template_profile: storageTemplateProfile,
        paper_size: paperSize,
        include_answer_sheet: includeAnswerSheet,
        include_explanation: includeExplanation,
        selected_question_ids: [questionId],
        render_hash: renderHash,
        preview_only: true,
        options,
        output_storage_bucket: "problem-exports",
        output_storage_path: "",
        output_url: "",
        page_count: 0,
        worker_name: "",
        error_code: "",
        error_message: "",
        started_at: null,
        finished_at: null,
      },
    });
  }

  const existingByHash = await loadExistingPreviewJobsByRenderHashes(
    academyId,
    descriptors.map((one) => one.renderHash),
  );
  const artifacts = [...immediateArtifacts];
  for (const one of descriptors) {
    let job = existingByHash.get(one.renderHash) || null;
    const status = String(job?.status || "")
      .trim()
      .toLowerCase();
    const existingThumb = extractPreviewThumbnailMeta(job?.result_summary);
    const completedThumbBroken =
      status === "completed" &&
      !existingThumb.path &&
      !existingThumb.url &&
      String(existingThumb.error || "").trim().length > 0;
    const shouldCreateNew =
      !job ||
      status === "failed" ||
      status === "cancelled" ||
      status === "error" ||
      completedThumbBroken;
    if (shouldCreateNew && createJobs) {
      try {
        job = await insertExportJobWithFallback(one.payload);
      } catch (err) {
        artifacts.push({
          questionId: one.questionId,
          questionUid: one.questionUid,
          status: "failed",
          jobId: "",
          previewOnly: true,
          pdfUrl: "",
          thumbnailUrl: "",
          thumbnailBucket: "",
          thumbnailPath: "",
          thumbnailWidth: 0,
          thumbnailHeight: 0,
          error: compact(err?.message || err),
        });
        continue;
      }
    }
    if (!job) {
      artifacts.push({
        questionId: one.questionId,
        questionUid: one.questionUid,
        status: "queued",
        jobId: "",
        previewOnly: true,
        pdfUrl: "",
        thumbnailUrl: "",
        thumbnailBucket: "",
        thumbnailPath: "",
        thumbnailWidth: 0,
        thumbnailHeight: 0,
        error: createJobs ? "job_unavailable" : "",
      });
      continue;
    }

    const artifact = await buildPdfArtifactFromJob(job);
    artifacts.push({
      questionId: one.questionId,
      questionUid: one.questionUid,
      ...artifact,
    });
  }

  const hasPending = artifacts.some((one) => {
    const status = String(one?.status || "")
      .trim()
      .toLowerCase();
    return (
      status === "queued" || status === "running" || status === "processing"
    );
  });
  sendJson(res, 200, {
    ok: true,
    artifacts,
    pollAfterMs: hasPending ? 1800 : 0,
  });
}

const BATCH_THUMB_BUCKET =
  process.env.PB_PREVIEW_THUMB_BUCKET || "problem-previews";
const BATCH_THUMB_WIDTH_PX = 820;
const BATCH_THUMB_EXPIRES_SEC = 60 * 60 * 24 * 7;
const ANSWER_RENDER_BUCKET =
  process.env.PB_ANSWER_RENDER_BUCKET || "problem-previews";
const ANSWER_RENDER_EXPIRES_SEC = 60 * 60 * 24 * 7;
const ANSWER_RENDER_STYLE_VERSION = "answer-xelatex-v6-rightsheet-bold-hires";
const ANSWER_RENDER_PIXEL_RATIO = 8;
// 답지가 코너·소단원 블록으로 쪼개져 번호가 블록마다 1번부터 다시 시작하는
// 시리즈. 기대 항목마다 코너·본문 페이지 배지를 함께 보내 대조한다.
const ANSWER_BADGE_SERIES = new Set([
  "gaeyu",
  "gaeyu_high",
  "suryeok",
  "gojaengi",
]);
const TEXTBOOK_ANSWER_RENDER_BUCKET =
  process.env.TEXTBOOK_ANSWER_RENDER_BUCKET || "textbook-answer-renders";
const TEXTBOOK_ANSWER_RENDER_STYLE_VERSION = "textbook-answer-xelatex-v2-hires";
const TEXTBOOK_ANSWER_RENDER_ENGINE = "xelatex";
const TEXTBOOK_ANSWER_RENDER_FONT_SIZE = 17;
const TEXTBOOK_ANSWER_RENDER_TEXT_COLOR = "EAF2F7";
const TEXTBOOK_ANSWER_RENDER_PIXEL_RATIO = 6;
const UNIFIED_ANSWER_RENDER_BUCKET =
  process.env.UNIFIED_ANSWER_RENDER_BUCKET || "answer-renders";
const UNIFIED_ANSWER_RENDER_STYLE_VERSION =
  process.env.UNIFIED_ANSWER_RENDER_STYLE_VERSION ||
  "answer-xelatex-v10-rightsheet-asset-driven";
const UNIFIED_ANSWER_RENDER_ENGINE = "xelatex";
const UNIFIED_ANSWER_RENDER_FONT_SIZE =
  Number.parseFloat(process.env.UNIFIED_ANSWER_RENDER_FONT_SIZE || "15") || 15;
const UNIFIED_ANSWER_RENDER_MAX_WIDTH_CM = Math.max(
  4,
  Math.min(
    18,
    Number.parseFloat(
      process.env.UNIFIED_ANSWER_RENDER_MAX_WIDTH_CM || "6.25",
    ) || 6.25,
  ),
);
const UNIFIED_ANSWER_RENDER_TEXT_COLOR = normalizeAnswerRenderColor(
  process.env.UNIFIED_ANSWER_RENDER_TEXT_COLOR || "EAF2F7",
);
const UNIFIED_ANSWER_RENDER_BACKGROUND_COLOR = normalizeAnswerRenderColor(
  process.env.UNIFIED_ANSWER_RENDER_BACKGROUND_COLOR || "151C21",
);
const UNIFIED_ANSWER_RENDER_PIXEL_RATIO = Math.max(
  1,
  Math.min(
    10,
    Number.parseFloat(process.env.UNIFIED_ANSWER_RENDER_PIXEL_RATIO || "1") ||
      1,
  ),
);
const UNIFIED_ANSWER_RENDER_TRANSPARENT_OPTIONS = {
  paddingPx: 20,
  topPaddingPx: 18,
  bottomPaddingPx: 14,
  alphaGamma: 0.56,
  cropAlphaThreshold: 1,
  topBleedPx: 0,
  strokePx: 0,
};
// v11 uniform-line 파일럿 스타일:
//   * 모든 줄에 고정 스트럿을 깔고(uniformLineBox), 잉크 크롭 대신
//     TeX 박스(=페이지) 기준으로 잘라 한 줄짜리 정답 높이를 통일한다.
//   * 세트형 정답은 파트별 이미지를 추가로 렌더한다 (answer_kind 'subjective#(1)').
//   * 행 높이는 줄 단위 사다리로 양자화해 내려준다.
const UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11 =
  "answer-xelatex-v11-uniform-line";
const UNIFIED_ANSWER_RENDER_SUPPORTED_STYLE_VERSIONS = [
  UNIFIED_ANSWER_RENDER_STYLE_VERSION,
  UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11,
];
// 새로 굽는 자산의 스타일. 읽기 쪽 폴백 기본값인
// UNIFIED_ANSWER_RENDER_STYLE_VERSION(v10)과 분리해 둔다. 이 값을 v10 으로
// 두면 신규·수정 문항이 계속 구버전으로만 구워져 앱이 폴백을 반복한다.
const UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION =
  process.env.UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION ||
  UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11;
const UNIFIED_ANSWER_RENDER_V11_TRANSPARENT_OPTIONS = {
  // 세로는 스트럿이 만든 고정 높이를 유지하고, 가로만 잉크 기준으로 크롭한다.
  // (가로를 페이지 전체로 두면 클라이언트에서 컨테이너에 맞춰 축소되어
  //  세트형 파트/일반형 간 글자 크기가 달라 보이는 문제가 있었음)
  cropToInk: "horizontal",
  paddingPx: 3,
  topPaddingPx: 0,
  bottomPaddingPx: 0,
  alphaGamma: 0.56,
  cropAlphaThreshold: 1,
  topBleedPx: 0,
  strokePx: 0,
};
// v11 행 높이 양자화 상수 (pt == dp, dpi = 72 * pixel_ratio 기준).
// 템플릿 rev2(상하 보더 2.5pt) 실측: 일반 한 줄 27.6dp, dfrac 한 줄 34.4dp,
// 두 줄 wrap 57.5dp.
// base: 분수 한 줄까지 같은 행 높이로 통일 → 35.
// step: 줄이 하나 늘 때 증가분 → 30.
const UNIFIED_ANSWER_RENDER_V11_ROW_BASE_DP =
  Number.parseFloat(
    process.env.UNIFIED_ANSWER_RENDER_V11_ROW_BASE_DP || "35",
  ) || 35;
const UNIFIED_ANSWER_RENDER_V11_ROW_STEP_DP =
  Number.parseFloat(
    process.env.UNIFIED_ANSWER_RENDER_V11_ROW_STEP_DP || "30",
  ) || 30;
// 개념원리 '확인 체크'류는 (1)~(10)까지 있어 상한 12 (SQL/Edge 파서와 동일).
const UNIFIED_ANSWER_RENDER_MAX_SET_PARTS = 12;
const ANSWER_RENDER_CONCURRENCY = Math.max(
  1,
  Math.min(
    4,
    Number.parseInt(process.env.PB_ANSWER_RENDER_CONCURRENCY || "2", 10) || 2,
  ),
);

function normalizeAnswerRenderColor(raw, fallback = "EAF2F7") {
  const cleaned = String(raw || fallback)
    .replace(/[^0-9A-Fa-f]/g, "")
    .slice(0, 6);
  return cleaned.length === 6 ? cleaned.toUpperCase() : fallback;
}

function normalizeAnswerRenderFontSize(raw) {
  const parsed = Number(raw);
  if (!Number.isFinite(parsed)) return 19;
  return Math.max(10, Math.min(30, Math.round(parsed)));
}

function normalizeAnswerRenderEngine(raw) {
  const value = String(raw || "")
    .trim()
    .toLowerCase();
  if (value === "mathjax" || value === "svg") return "mathjax";
  return "xelatex";
}

function svgNumberAttr(svg, name) {
  const match = String(svg || "").match(
    new RegExp(`${name}="([\\d.]+)(em|px)?"`, "i"),
  );
  if (!match) return null;
  const value = Number.parseFloat(match[1]);
  if (!Number.isFinite(value) || value <= 0) return null;
  return { value, unit: match[2] || "" };
}

async function renderAnswerWithMathJax({
  answer,
  deviceScaleFactor = 3,
  fontSizePt = 19,
  textColor = "EAF2F7",
}) {
  const rendered = answerMathRenderer.renderInline(answer || "-", {
    displayFractions: false,
  });
  if (!rendered?.ok || !rendered.svg) {
    throw new Error("mathjax render failed");
  }
  const pixelRatio = Number(deviceScaleFactor || 3);
  const fontPx = Math.max(1, Number(fontSizePt || 19) * (96 / 72));
  const widthAttr = svgNumberAttr(rendered.svg, "width");
  const heightAttr = svgNumberAttr(rendered.svg, "height");
  const viewBoxMatch = rendered.svg.match(/viewBox="([^"]+)"/i);
  const viewBoxParts = viewBoxMatch
    ? viewBoxMatch[1]
        .trim()
        .split(/\s+/)
        .map((v) => Number.parseFloat(v))
    : [];
  const viewBoxWidth =
    Number.isFinite(viewBoxParts[2]) && viewBoxParts[2] > 0
    ? viewBoxParts[2]
    : 1000;
  const viewBoxHeight =
    Number.isFinite(viewBoxParts[3]) && viewBoxParts[3] > 0
    ? viewBoxParts[3]
    : 1000;
  const widthCssPx =
    widthAttr?.unit === "px"
    ? widthAttr.value
      : (widthAttr?.value || viewBoxWidth / 1000) * fontPx;
  const heightCssPx =
    heightAttr?.unit === "px"
    ? heightAttr.value
      : (heightAttr?.value || viewBoxHeight / 1000) * fontPx;
  const width = Math.max(1, Math.ceil(widthCssPx * pixelRatio));
  const height = Math.max(1, Math.ceil(heightCssPx * pixelRatio));
  const color = normalizeAnswerRenderColor(textColor);
  let svg = rendered.svg
    .replace(/currentColor/g, `#${color}`)
    .replace(/<svg\b[^>]*>/i, (tag) =>
      tag
        .replace(/\swidth="[^"]*"/i, "")
        .replace(/\sheight="[^"]*"/i, "")
        .replace(/\sstyle="[^"]*"/i, "")
        .replace(/>$/, ` width="${width}" height="${height}">`),
    );
  if (!/xmlns=/.test(svg.slice(0, 200))) {
    svg = svg.replace("<svg", '<svg xmlns="http://www.w3.org/2000/svg"');
  }
  const pngBuffer = await sharp(Buffer.from(svg)).png().toBuffer();
  return {
    pngBuffer,
    width,
    height,
    pixelRatio,
    svg,
  };
}

async function loadAnswerRenderStorageMeta(storagePath) {
  try {
    const { data, error } = await supa.storage
      .from(ANSWER_RENDER_BUCKET)
      .download(storagePath);
    if (error || !data) return null;
    const bytes = Buffer.from(await data.arrayBuffer());
    const meta = await sharp(bytes).metadata();
    return {
      width: Number(meta.width || 0),
      height: Number(meta.height || 0),
    };
  } catch (_) {
    return null;
  }
}

async function createAnswerRenderSignedUrl(storagePath) {
  const { data } = await supa.storage
    .from(ANSWER_RENDER_BUCKET)
    .createSignedUrl(storagePath, ANSWER_RENDER_EXPIRES_SEC);
  return String(data?.signedUrl || "").trim();
}

function normalizeTextbookAnswerForRender(answerRow) {
  const kind = String(answerRow?.answer_kind || "")
    .trim()
    .toLowerCase();
  if (kind === "image") return "";
  if (kind === "objective" || kind === "choice" || kind === "multiple_choice")
    return "";
  const latex2d = normalizeAnswerValueForTexRender(answerRow?.answer_latex_2d);
  if (kind === "subjective" && latex2d) return latex2d;
  const text = normalizeAnswerValueForTexRender(answerRow?.answer_text);
  if (text) return text;
  return latex2d;
}

function normalizeAnswerValueForTexRender(input) {
  let out = String(input ?? "");
  for (let i = 0; i < 4; i += 1) {
    const next = out
      .replace(/\\textstyle\b/g, "")
      .replace(/\\displaystyle\b/g, "")
      .replace(
        /\\(?:dfrac|tfrac|frac)\s*\{([^{}]+)\}\s*\{([^{}]+)\}/g,
        (_, a, b) => `\\frac{${String(a).trim()}}{${String(b).trim()}}`,
      );
    if (next === out) break;
    out = next;
  }
  return out
    .replace(/\\(angle|triangle)(?=[A-Z])/g, "\\$1 ")
    .replace(/\r\n/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .replace(/[ \t]+/g, " ")
    .trim();
}

function normalizeUnifiedAnswerKind(raw) {
  const kind = String(raw || "")
    .trim()
    .toLowerCase();
  if (kind === "essay" || kind.includes("서술")) return "essay";
  if (kind === "subjective" || kind.includes("주관")) return "subjective";
  if (
    kind === "objective" ||
    kind === "choice" ||
    kind === "multiple_choice" ||
    kind.includes("객관")
  ) {
    return "objective";
  }
  if (kind === "image") return "image";
  return "unknown";
}

function normalizePbAnswerForUnifiedRender(questionRow) {
  const answerKind = normalizeUnifiedAnswerKind(questionRow?.question_type);
  if (answerKind === "image") return "";
  const allowObjective = questionRow?.allow_objective !== false;
  const allowSubjective = questionRow?.allow_subjective !== false;
  const objective = normalizeAnswerValueForTexRender(
    questionRow?.objective_answer_key ||
      questionRow?.meta?.objective_answer_key,
  );
  if (allowObjective && !allowSubjective) return objective;
  const subjective = normalizeAnswerValueForTexRender(
    questionRow?.subjective_answer,
  );
  if (subjective) return subjective;
  if (answerKind === "objective") return objective;
  return "";
}

function answerTokenToChoiceIndex(token) {
  const trimmed = String(token || "").trim();
  if (!trimmed) return null;
  const circled = new Map([
    ["①", 0],
    ["②", 1],
    ["③", 2],
    ["④", 3],
    ["⑤", 4],
    ["⑥", 5],
    ["⑦", 6],
    ["⑧", 7],
    ["⑨", 8],
    ["⑩", 9],
  ]);
  if (circled.has(trimmed)) return circled.get(trimmed);
  const numeric = Number.parseInt(trimmed.replace(/[^0-9]/g, ""), 10);
  return Number.isFinite(numeric) && numeric > 0 ? numeric - 1 : null;
}

function normalizeChoiceLine(raw) {
  return normalizeAnswerValueForTexRender(raw).replace(/\s+/g, " ").trim();
}

function pbSubjectiveAnswerFromObjectiveChoiceText(questionRow) {
  const answer = normalizeAnswerValueForTexRender(
    questionRow?.objective_answer_key,
  );
  if (!answer) return "";
  const choices =
    Array.isArray(questionRow?.objective_choices) &&
    questionRow.objective_choices.length > 0
    ? questionRow.objective_choices
      : Array.isArray(questionRow?.choices)
        ? questionRow.choices
        : [];
  if (choices.length === 0) return answer;
  const tokens = answer
    .split(/[,\s/]+/)
    .map((v) => String(v || "").trim())
    .filter(Boolean);
  if (tokens.length === 0) return answer;
  const converted = tokens.map((token) => {
    const idx = answerTokenToChoiceIndex(token);
    if (idx != null && idx >= 0 && idx < choices.length) {
      const choice = choices[idx];
      const text = normalizeChoiceLine(
        typeof choice === "string"
          ? choice
          : choice?.text || choice?.label || "",
      );
      if (text) return text;
    }
    return token;
  });
  return normalizeAnswerValueForTexRender(converted.join(", "));
}

function pbAnswerTextForUnifiedRenderKind(questionRow, answerKindRaw) {
  const answerKind = normalizeUnifiedAnswerKind(answerKindRaw);
  if (answerKind === "objective" || answerKind === "image") return "";
  const subjective = normalizePbAnswerForUnifiedRender(questionRow);
  if (subjective) return subjective;
  return pbSubjectiveAnswerFromObjectiveChoiceText(questionRow);
}

// 세트형 정답 파서 — grading.ts(splitSetAnswerParts) / SQL(_split_set_answer_parts)과
// 동일 규칙: (1)부터 1씩 증가하는 순차 마커 또는 (가)부터 가나다순 마커만 인정
// (첫 마커로 모드 결정), 마커는 시작 또는 공백 뒤,
// 파트 내용이 비면 그 후보는 이전 파트의 내용으로 취급. 애매하면 null.
const SET_PART_KOREAN_KEYS = [
  "가",
  "나",
  "다",
  "라",
  "마",
  "바",
  "사",
  "아",
  "자",
  "차",
  "카",
  "타",
];

function splitSetAnswerPartsForRender(raw) {
  const text = String(raw || "").trim();
  if (!text) return null;
  const numRe = /^[(（]\s*(\d{1,2})\s*[)）]/;
  const korRe = /^[(（]\s*([가-힣])\s*[)）]/;
  const parts = [];
  let expected = 1;
  let contentStart = null;
  let i = 0;
  let korean = false; // 첫 마커가 (가)면 한글 시퀀스 모드
  const keyOf = (n) => (korean ? `(${SET_PART_KOREAN_KEYS[n - 1]})` : `(${n})`);
  while (i < text.length) {
    const head = text.slice(i);
    let markerLen = 0;
    if (expected === 1) {
      const mn = head.match(numRe);
      if (mn && Number.parseInt(mn[1], 10) === 1) {
        markerLen = mn[0].length;
        korean = false;
      } else {
        const mk = head.match(korRe);
        if (mk && mk[1] === SET_PART_KOREAN_KEYS[0]) {
          markerLen = mk[0].length;
          korean = true;
        }
      }
    } else if (korean) {
      const mk = head.match(korRe);
      if (
        mk &&
        expected <= SET_PART_KOREAN_KEYS.length &&
        mk[1] === SET_PART_KOREAN_KEYS[expected - 1]
      ) {
        markerLen = mk[0].length;
      }
    } else {
      const mn = head.match(numRe);
      if (mn && Number.parseInt(mn[1], 10) === expected) {
        markerLen = mn[0].length;
      }
    }
    if (markerLen > 0) {
      const prevCh = i === 0 ? " " : text[i - 1];
      if (/\s/.test(prevCh)) {
        if (expected === 1) {
          if (text.slice(0, i).trim() === "") {
            contentStart = i + markerLen;
            expected = 2;
            i += markerLen;
            continue;
          }
        } else {
          const partText = text.slice(contentStart, i).trim();
          if (partText !== "") {
            parts.push({ key: keyOf(expected - 1), text: partText });
            contentStart = i + markerLen;
            expected += 1;
            i += markerLen;
            continue;
          }
        }
      }
    }
    i += 1;
  }
  if (expected < 3) return null;
  const last = text.slice(contentStart).trim();
  if (!last) return null;
  parts.push({ key: keyOf(expected - 1), text: last });
  if (parts.length > UNIFIED_ANSWER_RENDER_MAX_SET_PARTS) return null;
  return parts;
}

function normalizeUnifiedAnswerRenderStyleVersion(raw) {
  const style = String(raw || "").trim();
  return UNIFIED_ANSWER_RENDER_SUPPORTED_STYLE_VERSIONS.includes(style)
    ? style
    : UNIFIED_ANSWER_RENDER_STYLE_VERSION;
}

function pbAnswerFigureFingerprint(questionRow) {
  const meta =
    questionRow?.meta && typeof questionRow.meta === "object"
      ? questionRow.meta
      : {};
  const assets = Array.isArray(meta.answer_figure_assets)
    ? meta.answer_figure_assets
    : [];
  const normalized = assets
    .map((asset) => ({
      index: Number.parseInt(String(asset?.figure_index ?? ""), 10) || 0,
      bucket: String(asset?.bucket || "").trim(),
      path: String(asset?.path || "").trim(),
      hash: String(asset?.content_hash || "").trim(),
    }))
    .filter((asset) => asset.path)
    .sort((a, b) => a.index - b.index || a.path.localeCompare(b.path));
  return normalized.length > 0 ? normalized : null;
}

function pbAnswerFigureLayout(questionRow) {
  const meta =
    questionRow?.meta && typeof questionRow.meta === "object"
      ? questionRow.meta
      : {};
  return meta.answer_figure_layout &&
    typeof meta.answer_figure_layout === "object"
    ? meta.answer_figure_layout
    : null;
}

function unifiedAnswerRenderDescriptor({
  sourceKind,
  sourceId,
  answerKind,
  answerText,
  styleVersion = UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION,
  partKey = "",
  answerFigureAssets = null,
  answerFigureLayout = null,
  answerFigureFingerprint = null,
}) {
  const safeSourceKind = String(sourceKind || "").trim();
  const safeSourceId = String(sourceId || "").trim();
  const safeAnswerKind = normalizeUnifiedAnswerKind(answerKind);
  const safeAnswerText = normalizeAnswerValueForTexRender(answerText);
  const safeStyle = normalizeUnifiedAnswerRenderStyleVersion(styleVersion);
  const safePartKey = String(partKey || "").trim();
  if (!["textbook_crop", "pb_question"].includes(safeSourceKind)) return null;
  if (!isUuid(safeSourceId) || !safeAnswerText) return null;
  const isV11 = safeStyle === UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11;
  const sourceHash = createHash("sha256")
    .update(
      JSON.stringify({
      source_kind: safeSourceKind,
      source_id: safeSourceId,
      answer_kind: safeAnswerKind,
      answer: safeAnswerText,
      engine: UNIFIED_ANSWER_RENDER_ENGINE,
        style_version: safeStyle,
      font_size_pt: UNIFIED_ANSWER_RENDER_FONT_SIZE,
      max_width_cm: UNIFIED_ANSWER_RENDER_MAX_WIDTH_CM,
      text_color: UNIFIED_ANSWER_RENDER_TEXT_COLOR,
      background_color: UNIFIED_ANSWER_RENDER_BACKGROUND_COLOR,
      pixel_ratio: UNIFIED_ANSWER_RENDER_PIXEL_RATIO,
        // v11 은 배경 없는 알파 글리프 PNG 로 굽고 앱에서 테마 색을 입힌다
        // (라이트=검정, 다크=흰색). v10 해시는 그대로 유지된다.
        transparent: isV11,
        transparent_options: isV11
          ? UNIFIED_ANSWER_RENDER_V11_TRANSPARENT_OPTIONS
          : UNIFIED_ANSWER_RENDER_TRANSPARENT_OPTIONS,
        // v10 해시 불변 유지: v11에서만 추가 필드를 포함한다.
        // uniform_line 은 v11 템플릿 리비전 — 템플릿(보더/지수분수 강등 등)이
        // 바뀌면 값을 올려 기존 v11 자산을 재렌더시킨다.
        ...(isV11 ? { part_key: safePartKey, uniform_line: 2 } : {}),
        ...(answerFigureFingerprint
          ? { answer_figures: answerFigureFingerprint }
          : {}),
      }),
    )
    .digest("hex");
  return {
    sourceKind: safeSourceKind,
    sourceId: safeSourceId,
    // 파트 렌더는 answer_kind 에 '#(n)' 을 붙여 기존 유니크 키를 재사용한다.
    answerKind: safePartKey
      ? `${safeAnswerKind}#${safePartKey}`
      : safeAnswerKind,
    answerText: safeAnswerText,
    styleVersion: safeStyle,
    sourceHash,
    storagePath: `academies/${safeSourceKind}/${safeSourceId}/${safeStyle}/${sourceHash}.png`,
    answerFigureAssets: Array.isArray(answerFigureAssets)
      ? answerFigureAssets
      : [],
    answerFigureLayout:
      answerFigureLayout && typeof answerFigureLayout === "object"
        ? answerFigureLayout
        : null,
  };
}

// 세트형이면 파트별 파일럿 렌더 디스크립터를 추가로 만든다 (v11 전용).
function unifiedAnswerPartDescriptors({
  sourceKind,
  sourceId,
  answerKind,
  answerText,
  styleVersion,
}) {
  if (
    normalizeUnifiedAnswerRenderStyleVersion(styleVersion) !==
    UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11
  ) {
    return [];
  }
  if (normalizeUnifiedAnswerKind(answerKind) !== "subjective") return [];
  const parts = splitSetAnswerPartsForRender(answerText);
  if (!parts) return [];
  return (
    parts
      // answer_render_assets_answer_kind_chk currently permits numeric part
      // suffixes only (for example, subjective#(1)). Korean markers such as
      // #(가) must not be queued here: every failed upsert otherwise gets
      // rendered first and makes a save request wait for work that cannot be
      // persisted. The unsplit main answer asset is still generated.
      .filter((part) => /^\(\d{1,2}\)$/.test(part.key))
      .map((part) =>
        unifiedAnswerRenderDescriptor({
          sourceKind,
          sourceId,
          answerKind,
          answerText: part.text,
          styleVersion,
          partKey: part.key,
        }),
      )
      .filter(Boolean)
  );
}

function textbookAnswerUnifiedDescriptor(
  answerRow,
  { styleVersion = UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION } = {},
) {
  const cropId = String(answerRow?.crop_id || "").trim();
  const answerText = normalizeTextbookAnswerForRender(answerRow);
  if (!isUuid(cropId) || !answerText) return null;
  return unifiedAnswerRenderDescriptor({
    sourceKind: "textbook_crop",
    sourceId: cropId,
    answerKind: answerRow?.answer_kind,
    answerText,
    styleVersion,
  });
}

function textbookAnswerUnifiedDescriptorsWithParts(
  answerRow,
  { styleVersion } = {},
) {
  const main = textbookAnswerUnifiedDescriptor(answerRow, { styleVersion });
  if (!main) return [];
  return [
    main,
    ...unifiedAnswerPartDescriptors({
      sourceKind: "textbook_crop",
      sourceId: String(answerRow?.crop_id || "").trim(),
      answerKind: answerRow?.answer_kind,
      answerText: normalizeTextbookAnswerForRender(answerRow),
      styleVersion,
    }),
  ];
}

function pbAnswerUnifiedDescriptors(
  questionRow,
  {
    styleVersion = UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION,
    answerKinds = ["subjective", "essay"],
  } = {},
) {
  const sourceId = String(questionRow?.id || "").trim();
  if (!isUuid(sourceId)) return [];
  const meta =
    questionRow?.meta && typeof questionRow.meta === "object"
      ? questionRow.meta
      : {};
  const answerFigureAssets = Array.isArray(meta.answer_figure_assets)
    ? meta.answer_figure_assets
    : [];
  const answerFigureLayout = pbAnswerFigureLayout(questionRow);
  const answerFigureFingerprint = pbAnswerFigureFingerprint(questionRow);
  const out = [];
  const normalizedAnswerKinds = [
    ...new Set(
      (Array.isArray(answerKinds) ? answerKinds : [])
        .map((kind) => normalizeUnifiedAnswerKind(kind))
        .filter((kind) => kind === "subjective" || kind === "essay"),
    ),
  ];
  for (const answerKind of normalizedAnswerKinds) {
    const answerText = pbAnswerTextForUnifiedRenderKind(
      questionRow,
      answerKind,
    );
    const descriptor = unifiedAnswerRenderDescriptor({
      sourceKind: "pb_question",
      sourceId,
      answerKind,
      answerText,
      styleVersion,
      answerFigureAssets,
      answerFigureLayout,
      answerFigureFingerprint,
    });
    if (descriptor) {
      out.push(descriptor);
      out.push(
        ...unifiedAnswerPartDescriptors({
          sourceKind: "pb_question",
          sourceId,
          answerKind,
          answerText,
          styleVersion,
        }),
      );
    }
  }
  return out;
}

async function createUnifiedAnswerRenderSignedUrl(storagePath) {
  const { data } = await supa.storage
    .from(UNIFIED_ANSWER_RENDER_BUCKET)
    .createSignedUrl(storagePath, ANSWER_RENDER_EXPIRES_SEC);
  return String(data?.signedUrl || "").trim();
}

async function createAnswerRenderAssetSignedUrl(bucket, storagePath) {
  const safeBucket = String(bucket || UNIFIED_ANSWER_RENDER_BUCKET).trim();
  const safePath = String(storagePath || "").trim();
  if (!safeBucket || !safePath) return "";
  const { data } = await supa.storage
    .from(safeBucket)
    .createSignedUrl(safePath, ANSWER_RENDER_EXPIRES_SEC);
  return String(data?.signedUrl || "").trim();
}

function answerRenderAssetSignKey(bucket, storagePath) {
  return `${String(bucket || UNIFIED_ANSWER_RENDER_BUCKET).trim()}\n${String(storagePath || "").trim()}`;
}

/// Signs every asset in one request per bucket. Signing one-by-one costs a
/// round trip per question, which dominated the right-sheet answer list load.
async function createAnswerRenderAssetSignedUrls(rows) {
  const pathsByBucket = new Map();
  for (const row of Array.isArray(rows) ? rows : []) {
    const bucket = String(
      row?.storage_bucket || UNIFIED_ANSWER_RENDER_BUCKET,
    ).trim();
    const storagePath = String(row?.storage_path || "").trim();
    if (!bucket || !storagePath) continue;
    if (!pathsByBucket.has(bucket)) pathsByBucket.set(bucket, new Set());
    pathsByBucket.get(bucket).add(storagePath);
  }
  const urlBySignKey = new Map();
  await Promise.all(
    [...pathsByBucket.entries()].map(async ([bucket, pathSet]) => {
      const paths = [...pathSet];
      try {
        const { data, error } = await supa.storage
          .from(bucket)
          .createSignedUrls(paths, ANSWER_RENDER_EXPIRES_SEC);
        if (error) throw error;
        for (const entry of Array.isArray(data) ? data : []) {
          const signedUrl = String(
            entry?.signedUrl || entry?.signedURL || "",
          ).trim();
          const entryPath = String(entry?.path || "").trim();
          if (!signedUrl || !entryPath) continue;
          urlBySignKey.set(
            answerRenderAssetSignKey(bucket, entryPath),
            signedUrl,
          );
        }
      } catch (err) {
        console.warn(
          "[answer-render] batch sign failed, falling back to per-path:",
          err?.message || err,
        );
        for (const storagePath of paths) {
          const url = await createAnswerRenderAssetSignedUrl(
            bucket,
            storagePath,
          );
          if (url) {
            urlBySignKey.set(
              answerRenderAssetSignKey(bucket, storagePath),
              url,
            );
          }
        }
      }
    }),
  );
  return urlBySignKey;
}

function computeRightSheetAnswerDisplayMetrics(row) {
  const widthPx = Math.max(0, Number(row?.width_px || row?.width || 0));
  const heightPx = Math.max(0, Number(row?.height_px || row?.height || 0));
  const pixelRatio = Math.max(
    1,
    Number(row?.pixel_ratio || row?.pixelRatio || 1),
  );
  const naturalWidth = widthPx > 0 ? widthPx / pixelRatio : 48;
  const naturalHeight = heightPx > 0 ? heightPx / pixelRatio : 38;
  const displayHeight = naturalHeight;
  const displayWidth = naturalWidth;
  const styleVersion = String(
    row?.style_version || row?.styleVersion || "",
  ).trim();
  if (styleVersion === UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11) {
    // 줄 수 사다리로 행 높이를 양자화한다. 스트럿보다 큰 콘텐츠(분수 등)는
    // 위로 올림해 절대 잘리지 않게 한다.
    const base = UNIFIED_ANSWER_RENDER_V11_ROW_BASE_DP;
    const step = UNIFIED_ANSWER_RENDER_V11_ROW_STEP_DP;
    const tolerance = 3;
    const lines = Math.max(
      1,
      Math.ceil((displayHeight - base - tolerance) / step) + 1,
    );
    const snapped = Math.max(displayHeight, base + step * (lines - 1));
    return {
      display_width_dp: Number(displayWidth.toFixed(2)),
      display_height_dp: Number(displayHeight.toFixed(2)),
      row_height_dp: Number(Math.max(46, snapped + 18).toFixed(2)),
      layout_profile: "rightsheet_xelatex_uniform_line_v11",
    };
  }
  const rowHeight = Math.max(46, displayHeight + 18);
  return {
    display_width_dp: Number(displayWidth.toFixed(2)),
    display_height_dp: Number(displayHeight.toFixed(2)),
    row_height_dp: Number(rowHeight.toFixed(2)),
    layout_profile: "rightsheet_xelatex_asset_driven",
  };
}

async function handleUnifiedAnswerRenderAssetsResolve(body, res) {
  const academyId = String(body?.academy_id || body?.academyId || "").trim();
  const sourceKind = String(body?.source_kind || body?.sourceKind || "").trim();
  const sourceIds = (
    Array.isArray(body?.source_ids)
    ? body.source_ids
    : Array.isArray(body?.sourceIds)
      ? body.sourceIds
        : []
  )
    .map((id) => String(id || "").trim())
    .filter((id) => isUuid(id));
  const styleVersions = (
    Array.isArray(body?.style_versions)
    ? body.style_versions
    : Array.isArray(body?.styleVersions)
      ? body.styleVersions
        : []
  )
    .map((style) => String(style || "").trim())
    .filter((style) =>
      UNIFIED_ANSWER_RENDER_SUPPORTED_STYLE_VERSIONS.includes(style),
    );
  // 요청한 스타일(허용 목록 내)을 우선순위대로 존중한다. 지정이 없으면 최신
  // 스타일을 우선하고 아직 재렌더 전인 자산은 구버전으로 폴백한다.
  const orderedStyles =
    styleVersions.length > 0
      ? [...new Set(styleVersions)]
      : [
          ...new Set([
            UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION,
            UNIFIED_ANSWER_RENDER_STYLE_VERSION,
          ]),
        ];
  const requestedAnswerKind = normalizeUnifiedAnswerKind(
    body?.answer_kind || body?.answerKind || "subjective",
  );
  const wantsV11 = orderedStyles[0] === UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11;

  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academy_id(uuid) required" });
    return;
  }
  if (!["textbook_crop", "pb_question"].includes(sourceKind)) {
    sendJson(res, 400, {
      ok: false,
      error: "source_kind must be textbook_crop or pb_question",
    });
    return;
  }
  if (sourceIds.length === 0) {
    sendJson(res, 200, { ok: true, renders: [] });
    return;
  }
  if (!["subjective", "essay", "unknown"].includes(requestedAnswerKind)) {
    sendJson(res, 400, {
      ok: false,
      error: "answer_kind must be subjective, essay, or unknown",
    });
    return;
  }

  // 파트 렌더(answer_kind 'subjective#(1)'…)도 함께 조회한다 (v11 전용 행).
  const answerKindCandidates = [
    requestedAnswerKind,
    ...Array.from(
      { length: UNIFIED_ANSWER_RENDER_MAX_SET_PARTS },
      (_, idx) => `${requestedAnswerKind}#(${idx + 1})`,
    ),
  ];
  const { data, error } = await supa
    .from("answer_render_assets")
    .select(
      "source_id, answer_kind, engine, storage_bucket, storage_path, width_px, height_px, " +
        "pixel_ratio, style_version, render_error, transparent, source_hash",
    )
    .eq("academy_id", academyId)
    .eq("source_kind", sourceKind)
    .in("answer_kind", answerKindCandidates)
    .eq("engine", UNIFIED_ANSWER_RENDER_ENGINE)
    .eq("render_error", "")
    .in("source_id", sourceIds)
    .in("style_version", orderedStyles);
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `answer_render_assets_resolve_failed: ${error.message || error}`,
    });
    return;
  }

  // 정답을 고친 뒤 재렌더 전(또는 실패)인 옛 PNG 는 내보내지 않는다. 앱은
  // 이미지가 없으면 현재 정답 텍스트를 그리고, 아래 백필이 새 PNG 를 굽는다.
  const currentHashByKey = await loadCurrentUnifiedAnswerRenderHashes({
    academyId,
    sourceKind,
    sourceIds,
    styleVersions: orderedStyles,
    answerKind: requestedAnswerKind,
  });
  const { fresh: freshRows, stale: staleRows } =
    partitionFreshAnswerRenderRows(data, currentHashByKey);

  const styleRank = new Map(
    orderedStyles.map((style, index) => [style, index]),
  );
  // 키 = `${sourceId}\n${answerKind}` — 파트 행은 별도 엔트리로 유지된다.
  const bestByEntryKey = new Map();
  for (const row of freshRows) {
    const sourceId = String(row?.source_id || "").trim();
    const style = String(row?.style_version || "").trim();
    const answerKind = String(row?.answer_kind || "").trim();
    if (!sourceId || !style || !answerKind) continue;
    const entryKey = `${sourceId}\n${answerKind}`;
    const previous = bestByEntryKey.get(entryKey);
    const rank = styleRank.get(style) ?? 999;
    const previousRank = previous
      ? (styleRank.get(previous.style_version) ?? 999)
      : 999;
    if (!previous || rank < previousRank) bestByEntryKey.set(entryKey, row);
  }

  const renders = [];
  const v11MissingSourceIds = [];
  const emitTargets = [];
  for (const sourceId of sourceIds) {
    const mainRow = bestByEntryKey.get(`${sourceId}\n${requestedAnswerKind}`);
    if (wantsV11) {
      const mainStyle = String(mainRow?.style_version || "").trim();
      if (mainStyle !== UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11) {
        v11MissingSourceIds.push(sourceId);
      }
    }
    for (const answerKind of answerKindCandidates) {
      const row = bestByEntryKey.get(`${sourceId}\n${answerKind}`);
    if (!row) continue;
      emitTargets.push({ sourceId, answerKind, row });
    }
  }
  const signedUrlBySignKey = await createAnswerRenderAssetSignedUrls(
    emitTargets.map((target) => target.row),
  );
  for (const { sourceId, answerKind, row } of emitTargets) {
    const url =
      signedUrlBySignKey.get(
        answerRenderAssetSignKey(row.storage_bucket, row.storage_path),
      ) || "";
    if (!url) continue;
    const partKey = answerKind.includes("#")
      ? answerKind.slice(answerKind.indexOf("#") + 1)
      : "";
    const displayMetrics = computeRightSheetAnswerDisplayMetrics(row);
    renders.push({
      key: partKey ? `${sourceId}#${partKey}` : sourceId,
      source_id: sourceId,
      answer_kind: String(row.answer_kind || "").trim(),
      part_key: partKey,
      url,
      width: Number(row.width_px || 0),
      height: Number(row.height_px || 0),
      pixelRatio: Number(row.pixel_ratio || UNIFIED_ANSWER_RENDER_PIXEL_RATIO),
      styleVersion: String(row.style_version || "").trim(),
      engine: String(row.engine || "").trim(),
      // 알파 글리프 PNG 여부 — true 면 앱이 테마 색으로 틴트해 그린다.
      transparent: row.transparent === true,
      ...displayMetrics,
      cached: true,
      error: "",
    });
  }

  // v11 파일럿: 요청 소스 전체를 백그라운드 백필에 넘긴다. 백필이 소스 해시를
  // 비교해 (a) v11 자산이 없거나 (b) 템플릿 리비전이 바뀌어 해시가 달라졌거나
  // (c) 파트 렌더가 아직 없는 것만 실제로 렌더하므로, 최신 상태면 조회만 하고
  // 끝난다. (이번 응답은 기존/폴백 자산을 그대로 내려주고 다음 열람부터 반영)
  if (wantsV11 && sourceIds.length > 0) {
    scheduleUnifiedAnswerRenderV11Backfill({
      academyId,
      sourceKind,
      sourceIds,
      answerKind: requestedAnswerKind,
      // 렌더에 실패한 자산은 render_error 로 걸러져 여기 오지 않으므로,
      // 실패를 열람마다 재시도하지는 않는다.
      ignoreCooldown: staleRows.some(
        (row) =>
          String(row?.style_version || "").trim() ===
          UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11,
      ),
    });
  }

  sendJson(res, 200, {
    ok: true,
    style_versions: orderedStyles,
    source_kind: sourceKind,
    answer_kind: requestedAnswerKind,
    requested: sourceIds.length,
    v11_pending: wantsV11 ? v11MissingSourceIds.length : 0,
    stale_dropped: staleRows.length,
    renders,
  });
}

async function loadCurrentUnifiedAnswerRenderHashes({
  academyId,
  sourceKind,
  sourceIds,
  styleVersions,
  answerKind,
}) {
  try {
    const descriptors = [];
    for (const styleVersion of styleVersions) {
      const page =
        sourceKind === "textbook_crop"
          ? await fetchUnifiedTextbookAnswerDescriptors({
              academyId,
              limit: sourceIds.length,
              offset: 0,
              sourceIds,
              styleVersion,
            })
          : await fetchUnifiedPbAnswerDescriptors({
              academyId,
              limit: sourceIds.length,
              offset: 0,
              sourceIds,
              styleVersion,
              answerKinds: ["subjective", "essay"].includes(answerKind)
                ? [answerKind]
                : undefined,
            });
      descriptors.push(...(page.descriptors || []));
    }
    return currentAnswerRenderHashMap(descriptors);
  } catch (err) {
    console.warn(
      "[answer-render] current answer hash lookup failed:",
      err?.message || err,
    );
    return null;
  }
}

// v11 백그라운드 렌더 — 동일 대상 중복 트리거 방지용 인플라이트 키 집합.
const unifiedAnswerV11InflightKeys = new Set();
// 같은 대상을 다시 열 때마다 디스크립터 조회가 반복되지 않도록 하는 쿨다운.
// 객관식처럼 렌더할 정답이 없는 소스는 영원히 'v11 없음'으로 남기 때문에
// 이 가드가 없으면 열람할 때마다 빈 백필이 실행된다.
const UNIFIED_ANSWER_V11_BACKFILL_COOLDOWN_MS = 10 * 60 * 1000;
const unifiedAnswerV11BackfillCheckedAt = new Map();
// 여러 소단원 저장이 연속으로 들어와도 XeLaTeX 배치를 동시에 띄우지 않는다.
// 저장 응답과는 분리하되 서버 자원은 한 배치씩 순차 사용한다.
let unifiedAnswerV11BackfillQueue = Promise.resolve();

function scheduleUnifiedAnswerRenderV11Backfill({
  academyId,
  sourceKind,
  sourceIds,
  answerKind = "",
  ignoreCooldown = false,
}) {
  const ids = [...new Set(sourceIds)].sort();
  if (ids.length === 0) return false;
  const inflightKey = `${academyId}\n${sourceKind}\n${ids.join(",")}`;
  if (unifiedAnswerV11InflightKeys.has(inflightKey)) return false;
  const now = Date.now();
  const checkedAt = unifiedAnswerV11BackfillCheckedAt.get(inflightKey) || 0;
  if (
    !ignoreCooldown &&
    now - checkedAt < UNIFIED_ANSWER_V11_BACKFILL_COOLDOWN_MS
  ) {
    return false;
  }
  unifiedAnswerV11BackfillCheckedAt.set(inflightKey, now);
  if (unifiedAnswerV11BackfillCheckedAt.size > 500) {
    for (const [key, at] of unifiedAnswerV11BackfillCheckedAt) {
      if (now - at >= UNIFIED_ANSWER_V11_BACKFILL_COOLDOWN_MS) {
        unifiedAnswerV11BackfillCheckedAt.delete(key);
      }
    }
  }
  unifiedAnswerV11InflightKeys.add(inflightKey);
  unifiedAnswerV11BackfillQueue = unifiedAnswerV11BackfillQueue
    .then(async () => {
      const styleVersion = UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11;
      const descriptorPage =
        sourceKind === "textbook_crop"
          ? await fetchUnifiedTextbookAnswerDescriptors({
              academyId,
              limit: ids.length,
              offset: 0,
              sourceIds: ids,
              styleVersion,
            })
          : await fetchUnifiedPbAnswerDescriptors({
              academyId,
              limit: ids.length,
              offset: 0,
              sourceIds: ids,
              styleVersion,
              answerKinds: answerKind ? [answerKind] : undefined,
            });
      const targets = await filterUnifiedDescriptorsNeedingRender({
        academyId,
        descriptors: descriptorPage.descriptors || [],
      });
      const result = await renderUnifiedAnswerAssetsForDescriptors({
        academyId,
        descriptors: targets,
      });
      console.log(
        "[answer-render-v11] background backfill done:",
        JSON.stringify({ sourceKind, requested: ids.length, ...result }),
      );
    })
    .catch((err) => {
      console.warn(
        "[answer-render-v11] background backfill failed:",
        err?.message || err,
      );
    })
    .finally(() => {
      unifiedAnswerV11InflightKeys.delete(inflightKey);
    });
  return true;
}

// ---------------------------------------------------------------------------
// 과제를 낼 때 정답 PNG 미리 굽기.
// 이미 최신 PNG가 있는 문항은 백필이 해시로 건너뛰고, 없는 것만 굽는다.
// 앱 저장 직후 요청과 주기 스캔이 같은 경로를 쓴다.
// ---------------------------------------------------------------------------
const HOMEWORK_ANSWER_PREBAKE_CHUNK = 150;
const HOMEWORK_ANSWER_PREBAKE_SCAN_MS = Math.max(
  0,
  Number.parseInt(
    process.env.PB_HOMEWORK_ANSWER_PREBAKE_SCAN_MS || String(5 * 60 * 1000),
    10,
  ) || 0,
);
const HOMEWORK_ANSWER_PREBAKE_LOOKBACK_MS = Math.max(
  60 * 1000,
  Number.parseInt(
    process.env.PB_HOMEWORK_ANSWER_PREBAKE_LOOKBACK_MS ||
      String(6 * 60 * 60 * 1000),
    10,
  ) || 6 * 60 * 60 * 1000,
);
const HOMEWORK_ANSWER_PREBAKE_SCAN_LIMIT = 2000;
const HOMEWORK_ANSWER_PREBAKE_RESCAN_MS = 30 * 60 * 1000;

async function resolveHomeworkAnswerPrebakeTargets({
  academyId,
  homeworkItemIds,
}) {
  const itemIds = [...new Set(homeworkItemIds)].filter((id) => isUuid(id));
  const cropIds = new Set();
  const snapshotUidsByItem = new Map();
  for (const chunk of chunkArray(itemIds, HOMEWORK_ANSWER_PREBAKE_CHUNK)) {
    const { data, error } = await supa
      .from("homework_item_problems")
      .select("homework_item_id, crop_id, pb_question_uid")
      .eq("academy_id", academyId)
      .in("homework_item_id", chunk);
    if (error) {
      throw new Error(
        `homework_item_problems_fetch_failed: ${error.message || error}`,
      );
    }
    for (const row of data || []) {
      const cropId = String(row?.crop_id || "").trim();
      if (isUuid(cropId)) cropIds.add(cropId);
      const uid = String(row?.pb_question_uid || "").trim();
      const itemId = String(row?.homework_item_id || "").trim();
      if (uid && itemId) {
        if (!snapshotUidsByItem.has(itemId)) {
          snapshotUidsByItem.set(itemId, new Set());
        }
        snapshotUidsByItem.get(itemId).add(uid);
      }
    }
  }

  const textbookCropIds = [];
  for (const chunk of chunkArray([...cropIds], HOMEWORK_ANSWER_PREBAKE_CHUNK)) {
    const { data, error } = await supa
      .from("textbook_problem_answers")
      .select("crop_id, answer_kind")
      .eq("academy_id", academyId)
      .in("crop_id", chunk);
    if (error) {
      throw new Error(
        `textbook_problem_answers_fetch_failed: ${error.message || error}`,
      );
    }
    for (const row of data || []) {
      if (!textbookAnswerKindNeedsRender(row?.answer_kind)) continue;
      const cropId = String(row?.crop_id || "").trim();
      if (isUuid(cropId)) textbookCropIds.push(cropId);
    }
  }

  // 그룹 과제는 학생마다 같은 프리셋을 쓰므로 프리셋 단위로 한 번만 푼다.
  const itemIdsByPreset = new Map();
  for (const chunk of chunkArray(itemIds, HOMEWORK_ANSWER_PREBAKE_CHUNK)) {
    const { data, error } = await supa
      .from("homework_items")
      .select("id, pb_preset_id")
      .eq("academy_id", academyId)
      .in("id", chunk)
      .not("pb_preset_id", "is", null);
    if (error) {
      throw new Error(`homework_items_fetch_failed: ${error.message || error}`);
    }
    for (const row of data || []) {
      const presetId = String(row?.pb_preset_id || "").trim();
      if (!isUuid(presetId)) continue;
      if (!itemIdsByPreset.has(presetId)) itemIdsByPreset.set(presetId, []);
      itemIdsByPreset.get(presetId).push(String(row.id));
    }
  }

  const pbIdsByKind = { subjective: new Set(), essay: new Set() };
  for (const [presetId, presetItemIds] of itemIdsByPreset) {
    const { data: preset, error } = await supa
      .from("pb_export_presets")
      .select("*")
      .eq("academy_id", academyId)
      .eq("id", presetId)
      .maybeSingle();
    if (error || !preset) continue;
    const snapshotUids = new Set();
    for (const itemId of presetItemIds) {
      for (const uid of snapshotUidsByItem.get(itemId) || []) {
        snapshotUids.add(uid);
      }
    }
    const uids = filterUidsBySnapshot(
      presetSelectedQuestionUids(preset),
      [...snapshotUids],
    );
    if (uids.length === 0) continue;
    const modeByQuestionUid = presetQuestionModeMap(preset);
    const forceOriginalMode = presetForcesOriginalMode(preset);
    const questions = new Map();
    const foundKeys = new Set();
    for (const field of ["question_uid", "id"]) {
      const pending = uids.filter((uid) => isUuid(uid) && !foundKeys.has(uid));
      for (const chunk of chunkArray(pending, HOMEWORK_ANSWER_PREBAKE_CHUNK)) {
        const { data, error: questionError } = await supa
          .from("pb_questions")
          .select(
            "id, question_uid, question_type, choices, objective_choices, " +
              "allow_objective, allow_subjective, meta",
          )
          .eq("academy_id", academyId)
          .eq("is_published", true)
          .in(field, chunk);
        if (questionError) {
          throw new Error(
            `pb_questions_fetch_failed: ${questionError.message || questionError}`,
          );
        }
        for (const row of data || []) {
          if (!isUuid(row?.id)) continue;
          questions.set(row.id, row);
          foundKeys.add(row.id);
          if (row.question_uid) foundKeys.add(String(row.question_uid));
        }
      }
    }
    for (const question of questions.values()) {
      const kind = answerRenderKindForMode(
        effectiveQuestionMode(question, {
          modeByQuestionUid,
          forceOriginalMode,
        }),
      );
      if (kind) pbIdsByKind[kind].add(question.id);
    }
  }

  return {
    textbookCropIds: [...new Set(textbookCropIds)],
    pbSubjectiveIds: [...pbIdsByKind.subjective],
    pbEssayIds: [...pbIdsByKind.essay],
  };
}

async function scheduleHomeworkAnswerPrebake({
  academyId,
  homeworkItemIds,
  reason = "",
}) {
  const targets = await resolveHomeworkAnswerPrebakeTargets({
    academyId,
    homeworkItemIds,
  });
  let scheduled = 0;
  const schedule = (sourceKind, sourceIds, answerKind = "") => {
    for (const chunk of chunkArray(
      [...sourceIds].sort(),
      HOMEWORK_ANSWER_PREBAKE_CHUNK,
    )) {
      if (
        scheduleUnifiedAnswerRenderV11Backfill({
          academyId,
          sourceKind,
          sourceIds: chunk,
          answerKind,
        })
      ) {
        scheduled += 1;
      }
    }
  };
  schedule("textbook_crop", targets.textbookCropIds);
  schedule("pb_question", targets.pbSubjectiveIds, "subjective");
  schedule("pb_question", targets.pbEssayIds, "essay");
  const summary = {
    reason,
    homework_items: homeworkItemIds.length,
    textbook_crops: targets.textbookCropIds.length,
    pb_subjective: targets.pbSubjectiveIds.length,
    pb_essay: targets.pbEssayIds.length,
    scheduled_batches: scheduled,
  };
  if (
    summary.textbook_crops + summary.pb_subjective + summary.pb_essay > 0
  ) {
    console.log("[answer-prebake] scheduled", JSON.stringify(summary));
  }
  return summary;
}

async function handleHomeworkAnswerPrebake(body, res) {
  const academyId = String(body?.academy_id || body?.academyId || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academy_id(uuid) required" });
    return;
  }
  const homeworkItemIds = (
    Array.isArray(body?.homework_item_ids)
      ? body.homework_item_ids
      : Array.isArray(body?.homeworkItemIds)
        ? body.homeworkItemIds
        : []
  )
    .map((id) => String(id || "").trim())
    .filter((id) => isUuid(id));
  if (homeworkItemIds.length === 0) {
    sendJson(res, 200, { ok: true, homework_items: 0, scheduled_batches: 0 });
    return;
  }
  try {
    const summary = await scheduleHomeworkAnswerPrebake({
      academyId,
      homeworkItemIds,
      reason: "app",
    });
    sendJson(res, 200, { ok: true, ...summary });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `homework_answer_prebake_failed: ${err?.message || err}`,
    });
  }
}

// 앱이 게이트웨이에 닿지 못한 기기(외부망 태블릿 등)에서 낸 과제도 굽도록
// 최근 생긴 과제를 주기적으로 찾아 같은 경로로 넘긴다.
let homeworkAnswerPrebakeScanSince = Date.now() - HOMEWORK_ANSWER_PREBAKE_LOOKBACK_MS;
let homeworkAnswerPrebakeScanRunning = false;

async function runHomeworkAnswerPrebakeScan() {
  if (homeworkAnswerPrebakeScanRunning) return;
  homeworkAnswerPrebakeScanRunning = true;
  const startedAt = Date.now();
  const sinceIso = new Date(homeworkAnswerPrebakeScanSince).toISOString();
  try {
    const itemIdsByAcademy = new Map();
    const add = (academyId, itemId) => {
      const a = String(academyId || "").trim();
      const i = String(itemId || "").trim();
      if (!isUuid(a) || !isUuid(i)) return;
      if (!itemIdsByAcademy.has(a)) itemIdsByAcademy.set(a, new Set());
      itemIdsByAcademy.get(a).add(i);
    };
    const itemRows = await supa
      .from("homework_items")
      .select("academy_id, id")
      .gte("created_at", sinceIso)
      .order("created_at", { ascending: false })
      .limit(HOMEWORK_ANSWER_PREBAKE_SCAN_LIMIT);
    if (itemRows.error) throw itemRows.error;
    for (const row of itemRows.data || []) add(row.academy_id, row.id);

    for (const [academyId, itemIds] of itemIdsByAcademy) {
      try {
        await scheduleHomeworkAnswerPrebake({
          academyId,
          homeworkItemIds: [...itemIds],
          reason: "scan",
        });
      } catch (err) {
        console.warn(
          "[answer-prebake] scan academy failed:",
          academyId,
          err?.message || err,
        );
      }
    }
    // 문항 스냅샷은 과제 행보다 늦게 저장될 수 있어 최근 구간을 다시 본다.
    // 이미 구운 문항은 해시 비교로 건너뛰므로 다시 봐도 굽지는 않는다.
    homeworkAnswerPrebakeScanSince =
      startedAt - HOMEWORK_ANSWER_PREBAKE_RESCAN_MS;
  } catch (err) {
    console.warn("[answer-prebake] scan failed:", err?.message || err);
  } finally {
    homeworkAnswerPrebakeScanRunning = false;
  }
}

function startHomeworkAnswerPrebakeScanner() {
  if (HOMEWORK_ANSWER_PREBAKE_SCAN_MS <= 0) {
    console.log("[answer-prebake] scan disabled");
    return;
  }
  setTimeout(() => void runHomeworkAnswerPrebakeScan(), 30 * 1000);
  setInterval(
    () => void runHomeworkAnswerPrebakeScan(),
    HOMEWORK_ANSWER_PREBAKE_SCAN_MS,
  );
}

async function upsertUnifiedAnswerRenderAsset({ academyId, descriptor, font }) {
  if (!isUuid(academyId) || !descriptor) return { ok: false, skipped: true };
  const styleVersion = normalizeUnifiedAnswerRenderStyleVersion(
    descriptor.styleVersion,
  );
  const isV11 = styleVersion === UNIFIED_ANSWER_RENDER_STYLE_VERSION_V11;
  const baseRow = {
    academy_id: academyId,
    source_kind: descriptor.sourceKind,
    source_id: descriptor.sourceId,
    answer_kind: descriptor.answerKind,
    source_hash: descriptor.sourceHash,
    engine: UNIFIED_ANSWER_RENDER_ENGINE,
    style_version: styleVersion,
    storage_bucket: UNIFIED_ANSWER_RENDER_BUCKET,
    storage_path: descriptor.storagePath,
    pixel_ratio: UNIFIED_ANSWER_RENDER_PIXEL_RATIO,
    font_size_pt: UNIFIED_ANSWER_RENDER_FONT_SIZE,
    text_color: UNIFIED_ANSWER_RENDER_TEXT_COLOR,
    transparent: isV11,
  };
  try {
    const rendered = await renderAnswerWithXeLatex({
      answer: descriptor.answerText,
      viewportWidth: 640,
      deviceScaleFactor: UNIFIED_ANSWER_RENDER_PIXEL_RATIO,
      fontFamily: font.family,
      fontBold: `${font.family} Bold`,
      fontRegularPath: font.path || "",
      fontSizePt: UNIFIED_ANSWER_RENDER_FONT_SIZE,
      maxWidthCm: UNIFIED_ANSWER_RENDER_MAX_WIDTH_CM,
      textColor: UNIFIED_ANSWER_RENDER_TEXT_COLOR,
      backgroundColor: UNIFIED_ANSWER_RENDER_BACKGROUND_COLOR,
      transparent: isV11,
      transparentOptions: isV11
        ? UNIFIED_ANSWER_RENDER_V11_TRANSPARENT_OPTIONS
        : UNIFIED_ANSWER_RENDER_TRANSPARENT_OPTIONS,
      uniformLineBox: isV11,
      answerFigureAssets: descriptor.answerFigureAssets,
      answerFigureLayout: descriptor.answerFigureLayout,
      supabaseClient: supa,
    });
    const uploaded = await storageUploadBytes({
      driver: DEFAULT_TEXTBOOK_DRIVER,
      bucket: UNIFIED_ANSWER_RENDER_BUCKET,
      key: descriptor.storagePath,
      contentType: "image/png",
      bytes: rendered.pngBuffer,
    });
    if (!uploaded.ok) {
      throw new Error(uploaded.error || "unified_render_asset_upload_failed");
    }
    const { error } = await supa.from("answer_render_assets").upsert(
      {
        ...baseRow,
        width_px: rendered.width || 0,
        height_px: rendered.height || 0,
        pixel_ratio: rendered.pixelRatio || UNIFIED_ANSWER_RENDER_PIXEL_RATIO,
        render_error: "",
        rendered_at: new Date().toISOString(),
      },
      {
        onConflict:
          "academy_id,source_kind,source_id,answer_kind,engine,style_version",
      },
    );
    if (error) throw error;
    return {
      ok: true,
      sourceKind: descriptor.sourceKind,
      sourceId: descriptor.sourceId,
      cached: false,
    };
  } catch (err) {
    try {
      await supa.from("answer_render_assets").upsert(
        {
          ...baseRow,
          width_px: 0,
          height_px: 0,
          render_error: compact(err?.message || err, 500),
          rendered_at: new Date().toISOString(),
        },
        {
          onConflict:
            "academy_id,source_kind,source_id,answer_kind,engine,style_version",
        },
      );
    } catch (_) {
      // Migration may not be deployed yet; keep save/backfill resilient.
    }
    return {
      ok: false,
      sourceKind: descriptor.sourceKind,
      sourceId: descriptor.sourceId,
      error: compact(err?.message || err, 300),
    };
  }
}

async function renderUnifiedAnswerAssetsForDescriptors({
  academyId,
  descriptors,
}) {
  const targets = (Array.isArray(descriptors) ? descriptors : []).filter(
    Boolean,
  );
  if (!isUuid(academyId) || targets.length === 0) {
    return { attempted: 0, rendered: 0, failed: 0, errors: [] };
  }
  const font = resolveBatchPreviewFont();
  let cursor = 0;
  let rendered = 0;
  let failed = 0;
  const errors = [];
  const workerCount = Math.min(ANSWER_RENDER_CONCURRENCY, targets.length);
  await Promise.all(
    Array.from({ length: workerCount }, async () => {
    while (cursor < targets.length) {
      const descriptor = targets[cursor];
      cursor += 1;
      const result = await upsertUnifiedAnswerRenderAsset({
        academyId,
        descriptor,
        font,
      });
      if (result.ok) {
        rendered += 1;
      } else if (!result.skipped) {
        failed += 1;
        if (errors.length < 8) {
          errors.push({
            source_kind: result.sourceKind,
            source_id: result.sourceId,
            error: result.error,
          });
        }
      }
    }
    }),
  );
  return { attempted: targets.length, rendered, failed, errors };
}

async function filterUnifiedDescriptorsNeedingRender({
  academyId,
  descriptors,
  force = false,
}) {
  const candidates = (Array.isArray(descriptors) ? descriptors : []).filter(
    Boolean,
  );
  if (force || !isUuid(academyId) || candidates.length === 0) return candidates;
  const out = [];
  for (const sourceKind of ["textbook_crop", "pb_question"]) {
    for (const styleVersion of UNIFIED_ANSWER_RENDER_SUPPORTED_STYLE_VERSIONS) {
      const group = candidates.filter(
        (item) =>
          item.sourceKind === sourceKind &&
          normalizeUnifiedAnswerRenderStyleVersion(item.styleVersion) ===
            styleVersion,
      );
    if (group.length === 0) continue;
    const { data, error } = await supa
        .from("answer_render_assets")
        .select("source_id, answer_kind, source_hash, render_error")
        .eq("academy_id", academyId)
        .eq("source_kind", sourceKind)
        .eq("engine", UNIFIED_ANSWER_RENDER_ENGINE)
        .eq("style_version", styleVersion)
        .in("source_id", [...new Set(group.map((item) => item.sourceId))]);
    if (error) {
      out.push(...group);
      continue;
    }
    const existingBySourceId = new Map();
    for (const asset of Array.isArray(data) ? data : []) {
        const sourceId = String(asset?.source_id || "").trim();
        // 파트 렌더('subjective#(1)')는 answer_kind 를 그대로 키로 사용한다.
        const answerKind = String(asset?.answer_kind || "").trim();
        if (sourceId)
          existingBySourceId.set(`${sourceId}\n${answerKind}`, asset);
    }
    for (const item of group) {
        const asset = existingBySourceId.get(
          `${item.sourceId}\n${item.answerKind}`,
        );
        const storedHash = String(asset?.source_hash || "").trim();
        const renderError = String(asset?.render_error || "").trim();
        if (
          !asset ||
          storedHash !== item.sourceHash ||
          renderError.length > 0
        ) {
        out.push(item);
        }
      }
    }
  }
  return out;
}

function textbookAnswerRenderSourceHash(answerRow, answerText) {
  return createHash("sha256")
    .update(
      JSON.stringify({
        crop_id: String(answerRow?.crop_id || "").trim(),
        answer_kind: String(answerRow?.answer_kind || "")
          .trim()
          .toLowerCase(),
      answer: answerText,
      engine: TEXTBOOK_ANSWER_RENDER_ENGINE,
      style_version: TEXTBOOK_ANSWER_RENDER_STYLE_VERSION,
      font_size_pt: TEXTBOOK_ANSWER_RENDER_FONT_SIZE,
      text_color: TEXTBOOK_ANSWER_RENDER_TEXT_COLOR,
      pixel_ratio: TEXTBOOK_ANSWER_RENDER_PIXEL_RATIO,
      transparent: true,
      }),
    )
    .digest("hex");
}

async function upsertTextbookAnswerRenderAsset({ academyId, answerRow, font }) {
  const cropId = String(answerRow?.crop_id || "").trim();
  if (!isUuid(academyId) || !isUuid(cropId))
    return { ok: false, skipped: true };
  const answerText = normalizeTextbookAnswerForRender(answerRow);
  if (!answerText) return { ok: false, skipped: true };

  const sourceHash = textbookAnswerRenderSourceHash(answerRow, answerText);
  const storagePath = `academies/${academyId}/answer-renders/${cropId}/${sourceHash}.png`;
  const baseRow = {
    academy_id: academyId,
    crop_id: cropId,
    source_hash: sourceHash,
    engine: TEXTBOOK_ANSWER_RENDER_ENGINE,
    style_version: TEXTBOOK_ANSWER_RENDER_STYLE_VERSION,
    storage_bucket: TEXTBOOK_ANSWER_RENDER_BUCKET,
    storage_path: storagePath,
    pixel_ratio: TEXTBOOK_ANSWER_RENDER_PIXEL_RATIO,
    font_size_pt: TEXTBOOK_ANSWER_RENDER_FONT_SIZE,
    text_color: TEXTBOOK_ANSWER_RENDER_TEXT_COLOR,
    transparent: true,
  };

  try {
    const rendered = await renderAnswerWithXeLatex({
      answer: answerText,
      viewportWidth: 640,
      deviceScaleFactor: TEXTBOOK_ANSWER_RENDER_PIXEL_RATIO,
      fontFamily: font.family,
      fontBold: `${font.family} Bold`,
      fontRegularPath: font.path || "",
      fontSizePt: TEXTBOOK_ANSWER_RENDER_FONT_SIZE,
      textColor: TEXTBOOK_ANSWER_RENDER_TEXT_COLOR,
    });
    const uploaded = await storageUploadBytes({
      driver: DEFAULT_TEXTBOOK_DRIVER,
      bucket: TEXTBOOK_ANSWER_RENDER_BUCKET,
      key: storagePath,
      contentType: "image/png",
      bytes: rendered.pngBuffer,
    });
    if (!uploaded.ok) {
      throw new Error(uploaded.error || "render_asset_upload_failed");
    }
    const { error } = await supa.from("textbook_answer_render_assets").upsert(
      {
        ...baseRow,
        width_px: rendered.width || 0,
        height_px: rendered.height || 0,
        render_error: "",
        rendered_at: new Date().toISOString(),
      },
      {
        onConflict: "academy_id,crop_id,engine,style_version",
      },
    );
    if (error) throw error;
    return { ok: true, cropId, cached: false };
  } catch (err) {
    try {
      await supa.from("textbook_answer_render_assets").upsert(
        {
          ...baseRow,
          width_px: 0,
          height_px: 0,
          render_error: compact(err?.message || err, 500),
          rendered_at: new Date().toISOString(),
        },
        {
          onConflict: "academy_id,crop_id,engine,style_version",
        },
      );
    } catch (_) {
      // Migration may not be deployed yet; never fail answer save.
    }
    return { ok: false, cropId, error: compact(err?.message || err, 300) };
  }
}

async function renderTextbookAnswerAssetsForRows({ academyId, answerRows }) {
  const rows = Array.isArray(answerRows) ? answerRows : [];
  const targets = rows.filter((row) => normalizeTextbookAnswerForRender(row));
  if (!isUuid(academyId) || targets.length === 0) {
    return { attempted: 0, rendered: 0, failed: 0, errors: [] };
  }
  const font = resolveBatchPreviewFont();
  let cursor = 0;
  let rendered = 0;
  let failed = 0;
  const errors = [];
  const workerCount = Math.min(ANSWER_RENDER_CONCURRENCY, targets.length);
  await Promise.all(
    Array.from({ length: workerCount }, async () => {
    while (cursor < targets.length) {
      const row = targets[cursor];
      cursor += 1;
      const result = await upsertTextbookAnswerRenderAsset({
        academyId,
        answerRow: row,
        font,
      });
      if (result.ok) rendered += 1;
      else if (!result.skipped) {
        failed += 1;
          if (errors.length < 5) errors.push(result.error || "render_failed");
      }
    }
    }),
  );
  return { attempted: targets.length, rendered, failed, errors };
}

async function renderUnifiedTextbookAnswerAssetsForRows({
  academyId,
  answerRows,
  force = false,
}) {
  // 세트형 정답은 파트별 렌더까지 함께 굽는다 (v11 전용 디스크립터).
  const descriptors = (Array.isArray(answerRows) ? answerRows : [])
    .flatMap((row) => textbookAnswerUnifiedDescriptorsWithParts(row))
    .filter(Boolean);
  const targets = await filterUnifiedDescriptorsNeedingRender({
    academyId,
    descriptors,
    force,
  });
  return renderUnifiedAnswerAssetsForDescriptors({
    academyId,
    descriptors: targets,
  });
}

async function filterTextbookAnswerRowsNeedingRender({
  academyId,
  answerRows,
}) {
  const candidates = (Array.isArray(answerRows) ? answerRows : [])
    .map((row) => {
      const answerText = normalizeTextbookAnswerForRender(row);
      const cropId = String(row?.crop_id || "").trim();
      if (!answerText || !isUuid(cropId)) return null;
      return {
        row,
        cropId,
        sourceHash: textbookAnswerRenderSourceHash(row, answerText),
      };
    })
    .filter(Boolean);
  if (!isUuid(academyId) || candidates.length === 0) return [];

  const { data, error } = await supa
    .from("textbook_answer_render_assets")
    .select("crop_id, source_hash, render_error")
    .eq("academy_id", academyId)
    .eq("engine", TEXTBOOK_ANSWER_RENDER_ENGINE)
    .eq("style_version", TEXTBOOK_ANSWER_RENDER_STYLE_VERSION)
    .in(
      "crop_id",
      candidates.map((item) => item.cropId),
    );
  if (error) return candidates.map((item) => item.row);

  const existingByCropId = new Map();
  for (const asset of Array.isArray(data) ? data : []) {
    const cropId = String(asset?.crop_id || "").trim();
    if (cropId) existingByCropId.set(cropId, asset);
  }
  return candidates
    .filter((item) => {
      const asset = existingByCropId.get(item.cropId);
      if (!asset) return true;
      const storedHash = String(asset?.source_hash || "").trim();
      const renderError = String(asset?.render_error || "").trim();
      return storedHash !== item.sourceHash || renderError.length > 0;
    })
    .map((item) => item.row);
}

async function previewAnswerRenders(res, req) {
  console.log("[pb-api] POST /pb/preview/answer-renders");
  let body;
  try {
    body = await readJson(req);
  } catch (_) {
    sendJson(res, 400, { ok: false, error: "invalid_json" });
    return;
  }

  const academyId = String(body?.academyId || "").trim();
  const rawItems = Array.isArray(body?.items) ? body.items : [];
  if (!isUuid(academyId) || rawItems.length === 0) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId(uuid) and items[] required",
    });
    return;
  }

  const style = normalizeJsonObject(body?.style, {});
  const textColor = normalizeAnswerRenderColor(
    style.textColor || style.color || "EAF2F7",
  );
  const backgroundColor = normalizeAnswerRenderColor(
    style.backgroundColor ||
      style.background ||
      UNIFIED_ANSWER_RENDER_BACKGROUND_COLOR,
    UNIFIED_ANSWER_RENDER_BACKGROUND_COLOR,
  );
  const fontSize = normalizeAnswerRenderFontSize(
    style.fontSize || style.fontSizePt || 19,
  );
  const transparent = style.transparent !== false;
  const engine = normalizeAnswerRenderEngine(body?.engine || style.engine);
  const font = resolveBatchPreviewFont();
  const fontFamily = String(
    style.fontFamily || font.family || "Malgun Gothic",
  ).trim();
  const fontRegularPath = String(
    style.fontFamily ? "" : font.path || "",
  ).trim();
  const fontBold = String(style.fontBold || `${fontFamily} Bold`).trim();
  const limit = Math.min(rawItems.length, 120);
  const descriptors = [];
  const renderByHash = new Map();

  for (let i = 0; i < limit; i += 1) {
    const rawItem = rawItems[i];
    const key = String(rawItem?.key ?? "").trim();
    const answer = String(rawItem?.answer ?? "").trim();
    if (!key) continue;

    const renderHash = createHash("sha256")
      .update(
        JSON.stringify({
        version: ANSWER_RENDER_STYLE_VERSION,
        engine,
        answer,
        textColor,
        backgroundColor,
        fontSize,
        transparent,
        fontFamily,
        fontRegularPath,
        }),
      )
      .digest("hex");
    const storagePath = `${academyId}/answer-renders/${renderHash}.png`;
    const descriptor = { key, answer, renderHash, storagePath };
    descriptors.push(descriptor);
    if (!renderByHash.has(renderHash)) renderByHash.set(renderHash, descriptor);
  }

  const renderOne = async (descriptor) => {
    try {
      const cachedMeta = await loadAnswerRenderStorageMeta(
        descriptor.storagePath,
      );
      if (cachedMeta) {
        const url = await createAnswerRenderSignedUrl(descriptor.storagePath);
        return {
          url,
          width: cachedMeta.width || 0,
          height: cachedMeta.height || 0,
        pixelRatio: ANSWER_RENDER_PIXEL_RATIO,
          cached: true,
          storagePath: descriptor.storagePath,
        };
      }

      let rendered;
      if (engine === "mathjax") {
        try {
          rendered = await renderAnswerWithMathJax({
            answer: descriptor.answer || "-",
            deviceScaleFactor: ANSWER_RENDER_PIXEL_RATIO,
            fontSizePt: fontSize,
            textColor,
          });
        } catch (err) {
          console.warn(
            "[answer-renders] mathjax failed, fallback to xelatex:",
            err?.message || err,
          );
        }
      }
      if (!rendered) {
        rendered = await renderAnswerWithXeLatex({
          answer: descriptor.answer || "-",
          viewportWidth: 640,
          deviceScaleFactor: ANSWER_RENDER_PIXEL_RATIO,
          fontFamily,
          fontBold,
          fontRegularPath,
          fontSizePt: fontSize,
          textColor,
          backgroundColor,
          transparent,
          transparentOptions: UNIFIED_ANSWER_RENDER_TRANSPARENT_OPTIONS,
        });
      }
      const { error: upErr } = await supa.storage
        .from(ANSWER_RENDER_BUCKET)
        .upload(descriptor.storagePath, rendered.pngBuffer, {
          contentType: "image/png",
          upsert: true,
        });
      if (upErr) throw upErr;
      const url = await createAnswerRenderSignedUrl(descriptor.storagePath);
      return {
        url,
        width: rendered.width || 0,
        height: rendered.height || 0,
        pixelRatio: rendered.pixelRatio || ANSWER_RENDER_PIXEL_RATIO,
        cached: false,
        storagePath: descriptor.storagePath,
      };
    } catch (err) {
      return {
        url: "",
        width: 0,
        height: 0,
        cached: false,
        error: compact(err?.message || err),
      };
    }
  };

  const byHashResult = new Map();
  const uniqueDescriptors = Array.from(renderByHash.values());
  let cursor = 0;
  const workerCount = Math.min(
    ANSWER_RENDER_CONCURRENCY,
    uniqueDescriptors.length,
  );
  await Promise.all(
    Array.from({ length: workerCount }, async () => {
    while (cursor < uniqueDescriptors.length) {
      const descriptor = uniqueDescriptors[cursor];
      cursor += 1;
      byHashResult.set(descriptor.renderHash, await renderOne(descriptor));
    }
    }),
  );

  const renders = descriptors.map((descriptor) => ({
    key: descriptor.key,
    ...(byHashResult.get(descriptor.renderHash) || {
      url: "",
      width: 0,
      height: 0,
      cached: false,
      error: "render_unavailable",
    }),
  }));

  sendJson(res, 200, { ok: true, renders });
}

async function batchRenderThumbnails(res, req) {
  console.log("[pb-api] POST /pb/preview/batch-render");
  let body;
  try {
    body = await readJson(req);
  } catch (_) {
    sendJson(res, 400, { ok: false, error: "invalid_json" });
    return;
  }

  const academyId = String(body?.academyId || "").trim();
  const rawQuestionIds = Array.isArray(body?.questionIds)
    ? body.questionIds.map((v) => String(v || "").trim())
    : [];
  const questionIds = normalizeUuidListOrdered(rawQuestionIds);
  const requestedDocumentId = String(body?.documentId || "").trim();

  if (!isUuid(academyId) || questionIds.length === 0) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId(uuid) and questionIds(uuid[]) required",
    });
    return;
  }

  const { data: questionRowsById } = await supa
    .from("pb_questions")
    .select(
      // source_type_code: 표 옆 배치가 출처(교재/기출)에 따라 자르는 자리를 고른다.
      "id,question_uid,document_id,question_type,stem,choices,allow_objective,allow_subjective,objective_choices,objective_answer_key,subjective_answer,objective_generated,figure_refs,equations,confidence,flags,reviewer_notes,source_page,source_order,meta,question_number,source_type_code",
    )
    .eq("academy_id", academyId)
    .in("id", questionIds);
  let questionRows = questionRowsById || [];
  const foundById = new Set(
    questionRows.map((r) => String(r?.id || "").trim()),
  );
  const missingByIdIds = questionIds.filter((id) => !foundById.has(id));
  if (missingByIdIds.length > 0) {
    const { data: byUidRows } = await supa
      .from("pb_questions")
      .select(
        "id,question_uid,document_id,question_type,stem,choices,allow_objective,allow_subjective,objective_choices,objective_answer_key,subjective_answer,objective_generated,figure_refs,equations,confidence,flags,reviewer_notes,source_page,source_order,meta,question_number,source_type_code",
      )
      .eq("academy_id", academyId)
      .in("question_uid", missingByIdIds);
    if (byUidRows?.length) questionRows = [...questionRows, ...byUidRows];
  }

  const rowById = new Map();
  for (const row of questionRows) {
    const id = String(row?.id || "").trim();
    const uid = String(row?.question_uid || "").trim();
    if (id) rowById.set(id, row);
    if (uid && uid !== id) rowById.set(uid, row);
  }

  const clientModeMap = body?.questionModeByQuestionUid || {};
  const overrides =
    body?.questionOverrides && typeof body.questionOverrides === "object"
      ? body.questionOverrides
      : {};
  // 가형·나형에 같이 실린 문항: 다른 구간의 문항을 가리키는 자리(mock_exam_items.merged_at)의 카드는
  // 그 시험지의 본문·선지 순서·배점으로 찍는다. 요청은 { 문항 id: 자리 id } 만 보낸다.
  const slotItemByQid =
    body?.mockSlotItemByQuestionId && typeof body.mockSlotItemByQuestionId === "object"
      ? body.mockSlotItemByQuestionId
      : {};
  const slotItemById = new Map();
  const slotItemIds = normalizeUuidListOrdered(
    Object.values(slotItemByQid).map((v) => String(v || "").trim()),
  );
  if (slotItemIds.length > 0) {
    const { data: slotRows } = await supa
      .from("mock_exam_items")
      .select("id,problem_number,pb_question_id,score,choice_order,stem_override")
      .eq("academy_id", academyId)
      .in("id", slotItemIds)
      .not("merged_at", "is", null);
    for (const slotRow of slotRows || []) slotItemById.set(String(slotRow.id), slotRow);
  }
  const orderedQuestions = [];
  const qidOrder = [];
  const unresolvedQuestionIds = [];
  for (const qid of questionIds) {
    const dbRow = rowById.get(qid);
    if (!dbRow) {
      unresolvedQuestionIds.push(qid);
      continue;
    }
    let row = applyQuestionOverride(dbRow, overrides[qid]);
    // 확정 전 카드(반영 대기 값을 얹은 카드)에만: 세트 공통 그림이 아직 없으면 형제 문항의 공통 그림을 얹는다.
    if (overrides[qid]) {
      const lent = await borrowSetCommonFigure(supa, academyId, row);
      if (lent.borrowed) {
        row = lent.row;
        overrides[qid] = { ...overrides[qid], borrowed_common_figure: lent.borrowed };
      }
    }
    const slotItem = slotItemById.get(String(slotItemByQid[qid] || "").trim());
    if (slotItem && String(slotItem.pb_question_id) === String(dbRow.id)) {
      // 카드에는 번호가 찍히지 않으므로 번호는 입히지 않는다(번호만 다른 자리는 문항의 저장 카드를 그대로 쓴다).
      const { number: _slotNumber, ...slotValues } = slotValuesOf(slotItem);
      const slotRow = applySlotValuesToQuestion(row, slotValues);
      if (slotRow !== row) {
        row = slotRow;
        // 자리 값으로 찍은 카드는 문항의 저장 카드를 덮지 않게 내용별 경로에 둔다(아래 overridePreviewKey).
        overrides[qid] = {
          ...(overrides[qid] || {}),
          mock_slot: { item_id: String(slotItem.id), ...slotValues },
        };
      }
    }
    const uid = String(row?.question_uid || row?.id || "").trim();
    const clientMode = clientModeMap[qid] || clientModeMap[uid] || "";
    const mode =
      clientMode === "subjective" || clientMode === "essay"
      ? clientMode
      : inferQuestionModeFromRow(row);
    orderedQuestions.push({ ...row, mode, questionMode: mode });
    qidOrder.push(qid);
  }
  if (
    unresolvedQuestionIds.length > 0 ||
    qidOrder.length !== questionIds.length
  ) {
    console.warn(
      "[pb-api] batch-thumb unresolved questions",
      JSON.stringify({
        requested: questionIds.length,
        found: qidOrder.length,
        unresolved: unresolvedQuestionIds.slice(0, 20),
        unresolvedCount: unresolvedQuestionIds.length,
        documentId: requestedDocumentId,
      }),
    );
  }

  if (orderedQuestions.length === 0) {
    sendJson(res, 200, { ok: true, thumbnails: {} });
    return;
  }

  // 문항카드 썸네일은 "시험지 양식" 미리보기가 아니라 단일 문항 식별용 이미지다.
  // 클라이언트의 과제형/모의고사형 설정이 섞이면 새로고침 시 2단 시험지 레이아웃이
  // 썸네일 캐시에 덮어써질 수 있으므로 batch thumbnail 렌더는 고정 단문항 프로필을 쓴다.
  const templateProfile = "naesin";
  const paperSize = "A4";

  const PREVIEW_PAGE_WIDTH_MM = 115;
  const PREVIEW_PAGE_HEIGHT_MM = 800;
  const previewGeometry = `paperwidth=${PREVIEW_PAGE_WIDTH_MM}mm,paperheight=${PREVIEW_PAGE_HEIGHT_MM}mm,left=5mm,right=5mm,top=5mm,bottom=5mm`;
  const batchFont = resolveBatchPreviewFont();

  const renderCfg =
    body?.renderConfig &&
    typeof body.renderConfig === "object" &&
    !Array.isArray(body.renderConfig)
      ? body.renderConfig
      : {};
  const previewIndependentSetCommonStem =
    renderCfg.previewIndependentSetCommonStem === false ||
    renderCfg.preview_independent_set_common_stem === false
      ? false
      : true;
  // 모의고사 검수 카드는 원본처럼 배점([N점])을 찍어 원본과 대조한다(배점은 meta.score_point).
  // 문제은행·학습앱이 쓰는 저장 카드(card/)를 덮어쓰지 않게 따로 저장한다.
  const previewQuestionScore = renderCfg.includeQuestionScore === true;

  // 한 묶음(groupQuestions, groupQids 같은 순서)을 한 문서로 조판해 문항별 카드를 올린다.
  // 조판이 실패하면 던진다. 반환: { thumbnails, pageCount }
  const renderGroup = async (groupQuestions, groupQids) => {
    const rendered = await renderPdfWithXeLatex({
      questions: groupQuestions,
      renderConfig: {
        hidePreviewHeader: true,
        hideQuestionNumber: true,
        mathEngine: "xelatex",
        disableIndependentSetGrouping: true,
        previewIndependentSetCommonStem,
        includeCoverPage: false,
        includeAcademyLogo: false,
        includeAnswerSheet: false,
        includeExplanation: false,
        includeQuestionScore: previewQuestionScore,
        layoutColumns: 1,
        maxQuestionsPerPage: 1,
        geometryOverride: previewGeometry,
      },
      profile: templateProfile,
      paper: paperSize,
      modeByQuestionId: Object.fromEntries(
        groupQuestions.map((q) => [String(q.question_uid || q.id), q.mode]),
      ),
      questionMode: "objective",
      layoutColumns: 1,
      maxQuestionsPerPage: 1,
      renderConfigVersion: EXPORT_RENDER_CONFIG_VERSION_V2,
      fontFamilyRequested: batchFont.family,
      fontFamilyResolved: batchFont.family,
      fontRegularPath: batchFont.path,
      fontBoldPath: "",
      fontSize: 11,
      supabaseClient: supa,
    });

    const pdfBytes = rendered.bytes;
    const pageCount = rendered.pageCount || 0;

    const tmpDir = path.join(os.tmpdir(), `pb-batch-${randomUUID()}`);
    fs.mkdirSync(tmpDir, { recursive: true });
    const tmpPdf = path.join(tmpDir, "doc.pdf");
    fs.writeFileSync(tmpPdf, pdfBytes);

    try {
      const dpi = Math.max(
        150,
        Math.round((BATCH_THUMB_WIDTH_PX / PREVIEW_PAGE_WIDTH_MM) * 25.4),
      );
      const pngBase = path.join(tmpDir, "page");
      await execFileAsync(
        "pdftoppm",
        ["-png", "-r", String(dpi), tmpPdf, pngBase],
        { timeout: 120_000, windowsHide: true },
      );

      const allFiles = fs
        .readdirSync(tmpDir)
        .filter((f) => /^page-\d+\.png$/.test(f))
        .sort();
      let pngFiles = allFiles.map((f) => path.join(tmpDir, f));

      if (pngFiles.length === 0) {
        const singlePath = `${pngBase}.png`;
        pngFiles = fs.existsSync(singlePath) ? [singlePath] : [];
      }

      const thumbnails = {};
      const uploadPromises = [];

      if (pngFiles.length !== groupQids.length) {
        const missTail =
          pngFiles.length < groupQids.length
            ? groupQids.slice(pngFiles.length).join(",")
            : "(extra-pages)";
        console.warn(
          `[pb-api] batch-thumb page/question mismatch: pages=${pngFiles.length} ` +
            `questions=${groupQids.length} missingOrExtra=${missTail}`,
        );
      }

      for (let i = 0; i < Math.min(pngFiles.length, groupQids.length); i++) {
        const qid = groupQids[i];
        const pngPath = pngFiles[i];
        if (!fs.existsSync(pngPath)) continue;

        uploadPromises.push(
          (async () => {
            const raw = fs.readFileSync(pngPath);
            const meta = await sharp(raw).metadata();
            const origW = meta.width || 1;
            const origH = meta.height || 1;

            let contentBottom = origH;
            try {
              const trimResult = await sharp(raw)
                .trim({
                  background: { r: 255, g: 255, b: 255, alpha: 1 },
                  threshold: 10,
                })
                .toBuffer({ resolveWithObject: true });
              const tTop = Number(trimResult.info.trimOffsetTop) || 0;
              const tH = Number(trimResult.info.height) || origH;
              const padding = Math.max(100, Math.round(origH * 0.03));
              contentBottom = Math.min(origH, tTop + tH + padding);
            } catch (_) {
              /* keep full height */
            }

            const minH = Math.max(80, Math.round(origH * 0.05));
            const cropH = Math.max(minH, contentBottom);
            const cropped = await sharp(raw)
              .extract({ left: 0, top: 0, width: origW, height: cropH })
              .resize({ width: BATCH_THUMB_WIDTH_PX })
              .png({ compressionLevel: 9 })
              .toBuffer();

            const cardDir = previewQuestionScore ? "card-score" : "card";
            const storagePath = overrides[qid]
              ? `${academyId}/batch-preview/${EXPORT_RENDER_CONFIG_VERSION_V2}/${cardDir}-staged/${overridePreviewKey(qid, overrides[qid])}.png`
              : `${academyId}/batch-preview/${EXPORT_RENDER_CONFIG_VERSION_V2}/${cardDir}/${qid}.png`;
            // 저장소 연결이 잠깐 끊기면("fetch failed") 카드가 없어 앱이 그 문항의
            // 재검수를 건너뛴다. 잠깐 쉬고 다시 올린다.
            let upErr = null;
            for (let attempt = 0; attempt < 3; attempt += 1) {
              try {
                const up = await supa.storage
              .from(BATCH_THUMB_BUCKET)
                  .upload(storagePath, cropped, {
                    contentType: "image/png",
                    upsert: true,
                  });
                upErr = up.error || null;
              } catch (err) {
                upErr = { message: String(err?.message || err) };
              }
              if (!upErr) break;
              await new Promise((r) => setTimeout(r, 700 * (attempt + 1)));
            }
            if (upErr) {
              console.warn(
                "[pb-api] batch-thumb upload failed",
                JSON.stringify({
                  questionId: qid,
                  storagePath,
                  message: upErr.message,
                }),
              );
              thumbnails[qid] = { error: upErr.message };
              return;
            }
            let signedData = null;
            for (let attempt = 0; attempt < 3 && !signedData?.signedUrl; attempt += 1) {
              try {
                signedData = (
                  await supa.storage
              .from(BATCH_THUMB_BUCKET)
                    .createSignedUrl(storagePath, BATCH_THUMB_EXPIRES_SEC)
                ).data;
              } catch (_) {
                signedData = null;
              }
              if (!signedData?.signedUrl) {
                await new Promise((r) => setTimeout(r, 700 * (attempt + 1)));
              }
            }
            if (!signedData?.signedUrl) {
              console.warn(
                "[pb-api] batch-thumb signed url missing",
                JSON.stringify({
                  questionId: qid,
                  storagePath,
                }),
              );
            }
            thumbnails[qid] = {
              url: signedData?.signedUrl || "",
              width: BATCH_THUMB_WIDTH_PX,
              storagePath,
            };
          })(),
        );
      }

      await Promise.all(uploadPromises);
      return { thumbnails, pageCount };
    } finally {
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  };

  try {
    // 한 문항이 조판 오류를 내면 묶음 전체가 실패한다. 반으로 나눠 다시 찍어 그 문항만 카드 없이 남긴다.
    const out = await renderThumbnailGroups({
      questions: orderedQuestions,
      qids: qidOrder,
      renderGroup,
    });
    const thumbnails = out.thumbnails;
    const thumbnailCount = Object.values(thumbnails).filter(
      (v) => v && typeof v === "object" && String(v.url || "").trim(),
    ).length;
    if (out.failed.length > 0) {
      console.warn(
        "[pb-api] batch-thumb render failed for some questions",
        JSON.stringify({
          documentId: requestedDocumentId,
          requested: qidOrder.length,
          failed: out.failed.slice(0, 20),
          failedCount: out.failed.length,
          firstError: out.firstError,
        }),
      );
    }
    // 한 장도 못 찍었으면 전처럼 실패로 알린다(엔진이 죽었거나 문항이 하나뿐인 요청).
    if (thumbnailCount === 0 && out.failed.length > 0) {
      sendJson(res, 500, {
        ok: false,
        error: `render_failed: ${compact(out.firstError)}`,
      });
      return;
    }
    if (thumbnailCount !== qidOrder.length) {
      console.warn(
        "[pb-api] batch-thumb incomplete response",
        JSON.stringify({
          requested: questionIds.length,
          found: qidOrder.length,
          thumbnails: thumbnailCount,
          missingAfterRender: qidOrder
            .filter((id) => !thumbnails[id]?.url)
            .slice(0, 20),
        }),
      );
    }
    sendJson(res, 200, {
      ok: true,
      thumbnails,
      pageCount: out.pageCount,
      questionCount: qidOrder.length,
      failedQuestionIds: out.failed,
    });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `render_failed: ${compact(err?.message || err)}`,
    });
  }
}

async function renderCustomPreviewThumbnail(res, req) {
  console.log("[pb-api] POST /pb/preview/custom-thumbnail");
  let body;
  try {
    body = await readJson(req);
  } catch (_) {
    sendJson(res, 400, { ok: false, error: "invalid_json" });
    return;
  }

  const academyId = String(body?.academyId || "").trim();
  const rawQuestion =
    body?.question && typeof body.question === "object" ? body.question : null;
  if (!isUuid(academyId) || !rawQuestion) {
    sendJson(res, 400, {
      ok: false,
      error: "academyId(uuid) and question required",
    });
    return;
  }

  const qid = String(
    rawQuestion.id || rawQuestion.question_uid || randomUUID(),
  ).trim();
  const question = {
    id: qid,
    question_uid: String(rawQuestion.question_uid || qid).trim(),
    academy_id: academyId,
    document_id: String(rawQuestion.document_id || "").trim(),
    question_type:
      String(rawQuestion.question_type || "주관식").trim() || "주관식",
    stem: String(rawQuestion.stem || "").trim(),
    choices: Array.isArray(rawQuestion.choices) ? rawQuestion.choices : [],
    allow_objective: rawQuestion.allow_objective === true,
    allow_subjective: rawQuestion.allow_subjective !== false,
    objective_choices: Array.isArray(rawQuestion.objective_choices)
      ? rawQuestion.objective_choices
      : [],
    objective_answer_key: String(rawQuestion.objective_answer_key || ""),
    subjective_answer: String(rawQuestion.subjective_answer || ""),
    objective_generated: rawQuestion.objective_generated === true,
    figure_refs: Array.isArray(rawQuestion.figure_refs)
      ? rawQuestion.figure_refs
      : [],
    equations: Array.isArray(rawQuestion.equations)
      ? rawQuestion.equations
      : [],
    confidence: Number(rawQuestion.confidence || 0.9),
    flags: Array.isArray(rawQuestion.flags) ? rawQuestion.flags : [],
    reviewer_notes: "",
    source_page: Number(rawQuestion.source_page || 1),
    source_order: Number(rawQuestion.source_order || 1),
    meta:
      rawQuestion.meta && typeof rawQuestion.meta === "object"
      ? rawQuestion.meta
      : {},
    question_number: String(rawQuestion.question_number || "").trim(),
    mode: "subjective",
    questionMode: "subjective",
  };
  // 검수용 해설 카드: 학생용 PDF 해설지와 같은 조판(한 단 폭, 수식 줄바꿈 허용)으로 정답·해설만 찍는다.
  const explanationCard = String(body?.cardKind || "").trim() === "explanation";
  if (explanationCard) {
    question.explanation = String(rawQuestion.explanation || "").trim();
    question.export_answer = String(rawQuestion.export_answer || "").trim();
    question.explanation_figure_assets = Array.isArray(
      rawQuestion.explanation_figure_assets,
    )
      ? rawQuestion.explanation_figure_assets.filter(
          (a) => a && a.bucket && a.path,
        )
      : [];
  }
  if (
    explanationCard
      ? !question.explanation && !question.export_answer
      : !question.stem
  ) {
    sendJson(res, 400, { ok: false, error: "question.stem required" });
    return;
  }

  const PREVIEW_PAGE_WIDTH_MM = 115;
  // 해설 카드는 쪽을 넘기지 못하므로 긴 해설은 쪽을 길게 잡는다(explanation_card_page.js).
  const PREVIEW_PAGE_HEIGHT_MM = explanationCard
    ? explanationCardPageHeightMm(
        question.explanation,
        question.explanation_figure_assets.length,
      )
    : 800;
  const previewGeometry = `paperwidth=${PREVIEW_PAGE_WIDTH_MM}mm,paperheight=${PREVIEW_PAGE_HEIGHT_MM}mm,left=5mm,right=5mm,top=5mm,bottom=5mm`;
  const batchFont = resolveBatchPreviewFont();

  try {
    const rendered = await renderPdfWithXeLatex({
      questions: [question],
      renderConfig: {
        hidePreviewHeader: true,
        hideQuestionNumber: true,
        mathEngine: "xelatex",
        disableIndependentSetGrouping: true,
        includeCoverPage: false,
        includeAcademyLogo: false,
        includeAnswerSheet: false,
        includeExplanation: false,
        explanationCardOnly: explanationCard,
        includeQuestionScore: false,
        layoutColumns: 1,
        maxQuestionsPerPage: 1,
        geometryOverride: previewGeometry,
      },
      profile: "naesin",
      paper: "A4",
      modeByQuestionId: { [question.question_uid]: "subjective" },
      questionMode: "subjective",
      layoutColumns: 1,
      maxQuestionsPerPage: 1,
      renderConfigVersion: EXPORT_RENDER_CONFIG_VERSION_V2,
      fontFamilyRequested: batchFont.family,
      fontFamilyResolved: batchFont.family,
      fontRegularPath: batchFont.path,
      fontBoldPath: "",
      fontSize: 11,
      supabaseClient: supa,
    });

    // 해설 카드가 한 쪽에 들어가지 않으면 첫 쪽이 빈 채로 나온다. 빈 카드를 돌려주지 않고 이유를 알린다.
    if (explanationCard && (rendered.pageCount || 0) > 1) {
      sendJson(res, 500, {
        ok: false,
        error: `render_failed: explanation_card_overflow 해설이 카드 한 쪽(${PREVIEW_PAGE_HEIGHT_MM}mm)에 들어가지 않습니다`,
      });
      return;
    }

    const tmpDir = path.join(os.tmpdir(), `pb-custom-thumb-${randomUUID()}`);
    fs.mkdirSync(tmpDir, { recursive: true });
    const tmpPdf = path.join(tmpDir, "doc.pdf");
    fs.writeFileSync(tmpPdf, rendered.bytes);
    try {
      const dpi = Math.max(
        150,
        Math.round((BATCH_THUMB_WIDTH_PX / PREVIEW_PAGE_WIDTH_MM) * 25.4),
      );
      const pngBase = path.join(tmpDir, "page");
      await execFileAsync(
        "pdftoppm",
        ["-png", "-r", String(dpi), tmpPdf, pngBase],
        { timeout: 120_000, windowsHide: true },
      );
      const singlePath = fs.existsSync(`${pngBase}-1.png`)
        ? `${pngBase}-1.png`
        : `${pngBase}.png`;
      if (!fs.existsSync(singlePath)) {
        sendJson(res, 500, {
          ok: false,
          error: "render_failed: thumbnail_not_found",
        });
        return;
      }
      const raw = fs.readFileSync(singlePath);
      const meta = await sharp(raw).metadata();
      const origW = meta.width || 1;
      const origH = meta.height || 1;
      let contentBottom = origH;
      try {
        const trimResult = await sharp(raw)
          .trim({
            background: { r: 255, g: 255, b: 255, alpha: 1 },
            threshold: 10,
          })
          .toBuffer({ resolveWithObject: true });
        const tTop = Number(trimResult.info.trimOffsetTop) || 0;
        const tH = Number(trimResult.info.height) || origH;
        const padding = Math.max(100, Math.round(origH * 0.03));
        contentBottom = Math.min(origH, tTop + tH + padding);
      } catch (_) {
        /* keep full height */
      }
      const cropH = Math.max(
        Math.max(80, Math.round(origH * 0.05)),
        contentBottom,
      );
      const cropped = await sharp(raw)
        .extract({ left: 0, top: 0, width: origW, height: cropH })
        .resize({ width: BATCH_THUMB_WIDTH_PX })
        .png({ compressionLevel: 9 })
        .toBuffer();
      const sourceHash = createHash("sha256")
        .update(JSON.stringify({ academyId, question }))
        .update(rendered.figureBounds?.length ? JSON.stringify(rendered.figureBounds) : "")
        .digest("hex")
        .slice(0, 20);
      const storagePath = `${academyId}/batch-preview/${EXPORT_RENDER_CONFIG_VERSION_V2}/custom/${qid}_${sourceHash}.png`;
      const { error: upErr } = await supa.storage
        .from(BATCH_THUMB_BUCKET)
        .upload(storagePath, attachFigureBounds(cropped, rendered.figureBounds), {
          contentType: "image/png",
          upsert: true,
        });
      if (upErr) {
        sendJson(res, 500, {
          ok: false,
          error: `upload_failed:${upErr.message}`,
        });
        return;
      }
      const { data: signedData } = await supa.storage
        .from(BATCH_THUMB_BUCKET)
        .createSignedUrl(storagePath, BATCH_THUMB_EXPIRES_SEC);
      sendJson(res, 200, {
        ok: true,
        thumbnail: {
          url: signedData?.signedUrl || "",
          width: BATCH_THUMB_WIDTH_PX,
          storagePath,
        },
        pageCount: rendered.pageCount || 0,
      });
    } finally {
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: `render_failed: ${compact(err?.message || err)}`,
    });
  }
}

// ---------------------------------------------------------------------------
// Textbook PDF dual-track endpoints
// ---------------------------------------------------------------------------
// These endpoints cover the Dropbox -> Supabase Storage migration for
// `resource_file_links` rows. They are intentionally permissive on input:
// the manager app can pass either `link_id` (preferred, once the row exists)
// or the logical tuple (academy_id + file_id + grade_label + kind) to
// provision a fresh key before the row has a `storage_key`.
//
// AUTH TODO (pre-release):
// - Replace the bare `requireApiKey` gate with per-user JWT validation so we
//   can scope uploads/downloads to the caller's academy memberships.

const VALID_TEXTBOOK_KINDS = new Set(["body", "ans", "sol"]);
const UPLOAD_URL_TTL_SEC = 60 * 30;
const DOWNLOAD_URL_TTL_SEC = 60 * 60;

// Single-page (lossless) solution PDF serving. Large solution PDFs
// (143~318MB) are far too heavy for the viewer to open even from a local
// cache. Instead we lazily split out the exact page the grader jumped to with
// poppler's `pdfseparate` (verbatim object copy → identical resolution) and
// cache the tiny per-page PDF in Storage so later opens skip the big original
// entirely.
const TEXTBOOK_PAGE_CACHE_PREFIX = "textbook-pages";
// Persistent-ish disk cache of original PDFs so we download each big source at
// most once (per server lifetime) to split future pages from it.
const TEXTBOOK_SRC_CACHE_DIR =
  process.env.TEXTBOOK_PDF_CACHE_DIR ||
  path.join(os.tmpdir(), "ygg-textbook-src");
// De-dupe concurrent downloads of the same big original.
const _textbookSrcDownloads = new Map();

function parseGradeComposite(raw) {
  const s = String(raw || "").trim();
  if (!s) return { gradeLabel: "", kind: "" };
  const idx = s.indexOf("#");
  if (idx < 0) return { gradeLabel: s, kind: "" };
  return {
    gradeLabel: s.slice(0, idx).trim(),
    kind: s
      .slice(idx + 1)
      .trim()
      .toLowerCase(),
  };
}

function buildGradeComposite(gradeLabel, kind) {
  return `${String(gradeLabel || "").trim()}#${String(kind || "")
    .trim()
    .toLowerCase()}`;
}

function inferTextbookCourse(rawLabel) {
  const label = String(rawLabel || "")
    .trim()
    .replace(/\s+/g, "")
    .replace(/중등|고등|과정|학년/g, "");
  const rows = [
    ["M1", "M1-1", "1-1"],
    ["M1", "M1-2", "1-2"],
    ["M2", "M2-1", "2-1"],
    ["M2", "M2-2", "2-2"],
    ["M3", "M3-1", "3-1"],
    ["M3", "M3-2", "3-2"],
    ["H1", "H1-c1", "공통수학1"],
    ["H1", "H1-c2", "공통수학2"],
    ["H2", "H-algebra", "대수"],
    ["H2", "H-calc1", "미적분1"],
    ["H2", "H-probstats", "확률과통계"],
    ["H2", "H-calc2", "미적분2"],
    ["H2", "H-geometry", "기하"],
  ];
  for (const [gradeKey, courseKey, courseLabel] of rows) {
    if (label === courseLabel.replace(/\s+/g, "")) {
      return { gradeKey, courseKey, courseLabel };
    }
  }
  return {
    gradeKey: "",
    courseKey: "",
    courseLabel: String(rawLabel || "").trim(),
  };
}

async function resolveTextbookLink({
  linkId,
  academyId,
  fileId,
  gradeLabel,
  kind,
  storageKey,
}) {
  // storage_key is the canonical, unambiguous identifier. Prefer it because
  // the grade composite stored in the row (e.g. `공통수학1#sol`) can differ
  // from the courseKey segment used in the storage path (e.g. `H1-c1`), which
  // breaks the tuple lookup for high-school books.
  const skey = String(storageKey || "").trim();
  if (skey) {
    const { data, error } = await supa
      .from("resource_file_links")
      .select(
        "id, academy_id, file_id, grade, url, storage_driver, storage_bucket, storage_key, migration_status, file_size_bytes, content_hash, uploaded_at",
      )
      .eq("storage_key", skey)
      .maybeSingle();
    if (error)
      return { ok: false, error: `link_lookup_failed: ${error.message}` };
    if (data) return { ok: true, row: data };
    // fall through to other identifiers when storage_key did not match
  }
  if (linkId != null && String(linkId).trim() !== "") {
    const { data, error } = await supa
      .from("resource_file_links")
      .select(
        "id, academy_id, file_id, grade, url, storage_driver, storage_bucket, storage_key, migration_status, file_size_bytes, content_hash, uploaded_at",
      )
      .eq("id", Number(linkId))
      .maybeSingle();
    if (error)
      return { ok: false, error: `link_lookup_failed: ${error.message}` };
    if (!data) return { ok: false, error: "link_not_found" };
    return { ok: true, row: data };
  }
  if (!academyId || !fileId || !gradeLabel || !kind) {
    return { ok: false, error: "missing_identifiers" };
  }
  const composite = buildGradeComposite(gradeLabel, kind);
  const { data, error } = await supa
    .from("resource_file_links")
    .select(
      "id, academy_id, file_id, grade, url, storage_driver, storage_bucket, storage_key, migration_status, file_size_bytes, content_hash, uploaded_at",
    )
    .eq("academy_id", academyId)
    .eq("file_id", fileId)
    .eq("grade", composite)
    .maybeSingle();
  if (error)
    return { ok: false, error: `link_lookup_failed: ${error.message}` };
  return { ok: true, row: data || null, composite };
}

async function handleTextbookUploadUrl(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  const fileId = String(body?.file_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();
  const inferredCourse = inferTextbookCourse(gradeLabel);
  const gradeKey = String(
    body?.grade_key || inferredCourse.gradeKey || "",
  ).trim();
  const courseKey = String(
    body?.course_key || inferredCourse.courseKey || "",
  ).trim();
  const courseLabel = String(
    body?.course_label || inferredCourse.courseLabel || gradeLabel,
  ).trim();
  const kind = String(body?.kind || "")
    .trim()
    .toLowerCase();
  if (!academyId || !fileId || !gradeLabel || !kind) {
    sendJson(res, 400, {
      ok: false,
      error: "missing_required_fields",
      required: ["academy_id", "file_id", "grade_label", "kind"],
    });
    return;
  }
  if (!VALID_TEXTBOOK_KINDS.has(kind)) {
    sendJson(res, 400, { ok: false, error: `invalid_kind: ${kind}` });
    return;
  }
  const driver = DEFAULT_TEXTBOOK_DRIVER;
  const bucket = DEFAULT_TEXTBOOK_BUCKET;
  let storageKey;
  try {
    storageKey = buildTextbookStorageKey({
      academyId,
      fileId,
      gradeLabel,
      courseKey,
      kind,
    });
  } catch (e) {
    sendJson(res, 400, { ok: false, error: `invalid_key: ${e?.message || e}` });
    return;
  }
  const signed = await storageCreateUploadUrl({
    driver,
    bucket,
    key: storageKey,
    upsert: true,
    expiresIn: UPLOAD_URL_TTL_SEC,
  });
  if (!signed.ok) {
    sendJson(res, 500, { ok: false, error: signed.error });
    return;
  }
  sendJson(res, 200, {
    ok: true,
    upload: {
      url: signed.url,
      method: signed.method || "PUT",
      headers: signed.headers || {},
      token: signed.token || null,
    },
    storage: {
      driver,
      bucket,
      key: storageKey,
    },
    grade_composite: buildGradeComposite(gradeLabel, kind),
    expires_in: UPLOAD_URL_TTL_SEC,
  });
}

async function handleTextbookFinalize(body, res) {
  const linkId = body?.link_id;
  const academyId = String(body?.academy_id || "").trim();
  const fileId = String(body?.file_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();
  const kind = String(body?.kind || "")
    .trim()
    .toLowerCase();
  const storageDriver = String(
    body?.storage_driver || DEFAULT_TEXTBOOK_DRIVER,
  ).trim();
  const storageBucket = String(
    body?.storage_bucket || DEFAULT_TEXTBOOK_BUCKET,
  ).trim();
  const storageKey = String(body?.storage_key || "").trim();
  const fileSizeBytesRaw = body?.file_size_bytes;
  const contentHash = String(body?.content_hash || "").trim() || null;
  const rawDropboxUrl =
    body?.legacy_url != null ? String(body.legacy_url) : null;
  const desiredStatus = String(body?.migration_status || "dual").trim();
  const inferredCourse = inferTextbookCourse(gradeLabel);
  const gradeKey = String(
    body?.grade_key || inferredCourse.gradeKey || "",
  ).trim();
  const courseKey = String(
    body?.course_key || inferredCourse.courseKey || "",
  ).trim();
  const courseLabel = String(
    body?.course_label || inferredCourse.courseLabel || gradeLabel,
  ).trim();

  if (!storageKey) {
    sendJson(res, 400, {
      ok: false,
      error: "missing_storage_key",
    });
    return;
  }
  if (!["legacy", "dual", "migrated"].includes(desiredStatus)) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_migration_status: ${desiredStatus}`,
    });
    return;
  }

  // Verify the object really exists before we flip the DB row.
  const stat = await storageStatObject({
    driver: storageDriver,
    bucket: storageBucket,
    key: storageKey,
  });
  if (!stat.ok) {
    sendJson(res, 409, {
      ok: false,
      error: `object_not_found: ${stat.error}`,
    });
    return;
  }
  const objectSize = Number.isFinite(Number(fileSizeBytesRaw))
    ? Number(fileSizeBytesRaw)
    : Number(stat.size || 0);

  const resolved = await resolveTextbookLink({
    linkId,
    academyId,
    fileId,
    gradeLabel,
    kind,
  });
  if (!resolved.ok) {
    sendJson(res, 400, { ok: false, error: resolved.error });
    return;
  }

  const nowIso = new Date().toISOString();
  const payload = {
    storage_driver: storageDriver,
    storage_bucket: storageBucket,
    storage_key: storageKey,
    migration_status: desiredStatus,
    file_size_bytes: objectSize,
    content_hash: contentHash,
    uploaded_at: nowIso,
    grade_key: gradeKey,
    course_key: courseKey,
    course_label: courseLabel,
  };

  let updatedRow = null;
  if (resolved.row) {
    const { data, error } = await supa
      .from("resource_file_links")
      .update(payload)
      .eq("id", resolved.row.id)
      .select()
      .maybeSingle();
    if (error) {
      sendJson(res, 500, {
        ok: false,
        error: `db_update_failed: ${error.message}`,
      });
      return;
    }
    updatedRow = data;
  } else {
    if (!academyId || !fileId || !gradeLabel || !kind) {
      sendJson(res, 400, {
        ok: false,
        error: "missing_identifiers_for_insert",
      });
      return;
    }
    const insertPayload = {
      academy_id: academyId,
      file_id: fileId,
      grade: buildGradeComposite(gradeLabel, kind),
      url: rawDropboxUrl || "",
      ...payload,
    };
    const { data, error } = await supa
      .from("resource_file_links")
      .insert(insertPayload)
      .select()
      .maybeSingle();
    if (error) {
      sendJson(res, 500, {
        ok: false,
        error: `db_insert_failed: ${error.message}`,
      });
      return;
    }
    updatedRow = data;
  }

  sendJson(res, 200, {
    ok: true,
    link: updatedRow,
  });
}

async function handleTextbookStatusPatch(body, res) {
  const linkId = body?.link_id;
  const desiredStatus = String(body?.migration_status || "").trim();
  if (linkId == null || String(linkId).trim() === "") {
    sendJson(res, 400, { ok: false, error: "missing_link_id" });
    return;
  }
  if (!["legacy", "dual", "migrated"].includes(desiredStatus)) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_migration_status: ${desiredStatus}`,
    });
    return;
  }
  const { data, error } = await supa
    .from("resource_file_links")
    .update({ migration_status: desiredStatus })
    .eq("id", Number(linkId))
    .select()
    .maybeSingle();
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `db_update_failed: ${error.message}`,
    });
    return;
  }
  if (!data) {
    sendJson(res, 404, { ok: false, error: "link_not_found" });
    return;
  }
  sendJson(res, 200, { ok: true, link: data });
}

async function handleTextbookDownloadUrl(url, res) {
  const linkIdRaw = url.searchParams.get("link_id");
  const academyId = (url.searchParams.get("academy_id") || "").trim();
  const fileId = (url.searchParams.get("file_id") || "").trim();
  const gradeLabel = (url.searchParams.get("grade_label") || "").trim();
  const kind = (url.searchParams.get("kind") || "").trim().toLowerCase();
  const storageKey = (url.searchParams.get("storage_key") || "").trim();

  const resolved = await resolveTextbookLink({
    linkId: linkIdRaw,
    academyId,
    fileId,
    gradeLabel,
    kind,
    storageKey,
  });
  if (!resolved.ok) {
    sendJson(res, 400, { ok: false, error: resolved.error });
    return;
  }
  const row = resolved.row;
  if (!row) {
    sendJson(res, 404, { ok: false, error: "link_not_found" });
    return;
  }
  const status = String(row.migration_status || "legacy");
  const hasStorage =
    !!row.storage_key && !!row.storage_bucket && !!row.storage_driver;

  // legacy rows always resolve to Dropbox URL.
  if (status === "legacy" || !hasStorage) {
    const legacyUrl = String(row.url || "").trim();
    if (!legacyUrl) {
      sendJson(res, 404, { ok: false, error: "no_url_available" });
      return;
    }
    if (/^academies\/.+\.pdf(?:\?.*)?$/i.test(legacyUrl)) {
      const signedLegacyStorage = await storageCreateDownloadUrl({
        driver: DEFAULT_TEXTBOOK_DRIVER,
        bucket: DEFAULT_TEXTBOOK_BUCKET,
        key: legacyUrl.split("?")[0],
        expiresIn: DOWNLOAD_URL_TTL_SEC,
      });
      if (signedLegacyStorage.ok) {
        sendJson(res, 200, {
          ok: true,
          kind: "storage",
          url: signedLegacyStorage.url,
          expires_in: signedLegacyStorage.expires_in,
          migration_status: status,
          link_id: row.id,
          file_size_bytes: Number(row.file_size_bytes || 0) || null,
          content_hash: row.content_hash || null,
        });
        return;
      }
    }
    sendJson(res, 200, {
      ok: true,
      kind: "legacy",
      url: legacyUrl,
      migration_status: status,
      link_id: row.id,
    });
    return;
  }

  // dual or migrated rows: prefer storage, fall back to legacy only when dual.
  const signed = await storageCreateDownloadUrl({
    driver: row.storage_driver,
    bucket: row.storage_bucket,
    key: row.storage_key,
    expiresIn: DOWNLOAD_URL_TTL_SEC,
  });
  if (signed.ok) {
    sendJson(res, 200, {
      ok: true,
      kind: "storage",
      url: signed.url,
      expires_in: signed.expires_in,
      migration_status: status,
      link_id: row.id,
      file_size_bytes: Number(row.file_size_bytes || 0) || null,
      content_hash: row.content_hash || null,
    });
    return;
  }
  if (status === "dual") {
    const legacyUrl = String(row.url || "").trim();
    if (legacyUrl) {
      sendJson(res, 200, {
        ok: true,
        kind: "legacy",
        url: legacyUrl,
        migration_status: status,
        link_id: row.id,
        fallback_reason: signed.error,
      });
      return;
    }
  }
  sendJson(res, 500, {
    ok: false,
    error: `download_url_failed: ${signed.error}`,
  });
}

function textbookContentHashShort(row) {
  const raw = String(row?.content_hash || "").replace(/[^a-z0-9]/gi, "");
  return raw.slice(0, 16) || "nohash";
}

// Downloads the big source PDF to a local disk cache exactly once and returns
// its path. Subsequent calls reuse the cached file (size-validated against
// `file_size_bytes`). Concurrent callers share a single in-flight download.
async function ensureTextbookOriginalCached(row) {
  const cacheName = `${row.id}_${textbookContentHashShort(row)}.pdf`;
  const cachePath = path.join(TEXTBOOK_SRC_CACHE_DIR, cacheName);
  const expected = Number(row.file_size_bytes || 0);
  try {
    const st = await fs.promises.stat(cachePath);
    if (expected === 0 || st.size === expected) return cachePath;
    await fs.promises.rm(cachePath, { force: true });
  } catch {
    // not cached yet
  }
  const inFlight = _textbookSrcDownloads.get(cachePath);
  if (inFlight) return inFlight;
  const job = (async () => {
    await fs.promises.mkdir(TEXTBOOK_SRC_CACHE_DIR, { recursive: true });
    const signed = await storageCreateDownloadUrl({
      driver: row.storage_driver,
      bucket: row.storage_bucket,
      key: row.storage_key,
      expiresIn: DOWNLOAD_URL_TTL_SEC,
    });
    if (!signed.ok) throw new Error(`src_signed_url_failed: ${signed.error}`);
    const resp = await fetch(signed.url);
    if (!resp.ok) throw new Error(`src_download_failed: ${resp.status}`);
    const buf = Buffer.from(await resp.arrayBuffer());
    const tmp = `${cachePath}.${randomUUID()}.part`;
    await fs.promises.writeFile(tmp, buf);
    await fs.promises.rename(tmp, cachePath);
    return cachePath;
  })();
  _textbookSrcDownloads.set(cachePath, job);
  try {
    return await job;
  } finally {
    _textbookSrcDownloads.delete(cachePath);
  }
}

// Lossless single-page extraction via poppler pdfseparate. Returns the page
// PDF bytes; caller is responsible for cleaning up `tmpDir`.
async function extractTextbookPagePdf(srcPath, page) {
  const tmpDir = await fs.promises.mkdtemp(
    path.join(os.tmpdir(), "ygg-pgsep-"),
  );
  // pdfseparate substitutes %d with the actual page number it writes.
  const outPattern = path.join(tmpDir, "p-%d.pdf");
  try {
    await execFileAsync(
      "pdfseparate",
      ["-f", String(page), "-l", String(page), srcPath, outPattern],
      { maxBuffer: 64 * 1024 * 1024, windowsHide: true },
    );
    const outFile = path.join(tmpDir, `p-${page}.pdf`);
    const bytes = await fs.promises.readFile(outFile);
    return { bytes, tmpDir };
  } catch (e) {
    await fs.promises
      .rm(tmpDir, { recursive: true, force: true })
      .catch(() => {});
    throw e;
  }
}

// GET /textbook/pdf/page?link_id=N&page=P
// Returns a signed URL to a tiny single-page PDF (full original resolution)
// extracted from the large solution PDF. Lazily splits + caches in Storage on
// first access; later opens are served straight from Storage.
async function handleTextbookPagePdf(url, res) {
  const linkIdRaw = (url.searchParams.get("link_id") || "").trim();
  const academyId = (url.searchParams.get("academy_id") || "").trim();
  const fileId = (url.searchParams.get("file_id") || "").trim();
  const gradeLabel = (url.searchParams.get("grade_label") || "").trim();
  const kind = (url.searchParams.get("kind") || "").trim().toLowerCase();
  const storageKey = (url.searchParams.get("storage_key") || "").trim();
  const page = Number((url.searchParams.get("page") || "").trim());
  if (
    !linkIdRaw &&
    !storageKey &&
    !(academyId && fileId && gradeLabel && kind)
  ) {
    sendJson(res, 400, { ok: false, error: "missing_identifiers" });
    return;
  }
  if (!Number.isInteger(page) || page < 1) {
    sendJson(res, 400, { ok: false, error: "invalid_page" });
    return;
  }
  const resolved = await resolveTextbookLink({
    linkId: linkIdRaw,
    academyId,
    fileId,
    gradeLabel,
    kind,
    storageKey,
  });
  if (!resolved.ok || !resolved.row) {
    sendJson(res, 404, {
      ok: false,
      error: resolved.error || "link_not_found",
    });
    return;
  }
  const row = resolved.row;
  const status = String(row.migration_status || "legacy");
  const hasStorage =
    !!row.storage_key && !!row.storage_bucket && !!row.storage_driver;
  if (status === "legacy" || !hasStorage) {
    // Caller should fall back to the full download-url flow.
    sendJson(res, 409, { ok: false, error: "page_split_unsupported_legacy" });
    return;
  }
  const bucket = DEFAULT_TEXTBOOK_BUCKET;
  const pageKey =
    `${TEXTBOOK_PAGE_CACHE_PREFIX}/${row.id}/` +
    `${textbookContentHashShort(row)}_p${page}.pdf`;

  const existing = await storageStatObject({
    driver: DEFAULT_TEXTBOOK_DRIVER,
    bucket,
    key: pageKey,
  });
  if (!existing.ok) {
    let srcPath;
    try {
      srcPath = await ensureTextbookOriginalCached(row);
    } catch (e) {
      sendJson(res, 502, {
        ok: false,
        error: `src_cache_failed: ${e?.message || e}`,
      });
      return;
    }
    let extracted;
    try {
      extracted = await extractTextbookPagePdf(srcPath, page);
    } catch (e) {
      sendJson(res, 500, {
        ok: false,
        error: `page_extract_failed: ${e?.message || e}`,
      });
      return;
    }
    try {
      const up = await storageUploadBytes({
        driver: DEFAULT_TEXTBOOK_DRIVER,
        bucket,
        key: pageKey,
        contentType: "application/pdf",
        bytes: extracted.bytes,
      });
      if (!up.ok) throw new Error(up.error || "page_upload_failed");
    } catch (e) {
      await fs.promises
        .rm(extracted.tmpDir, { recursive: true, force: true })
        .catch(() => {});
      sendJson(res, 500, {
        ok: false,
        error: `page_upload_failed: ${e?.message || e}`,
      });
      return;
    }
    await fs.promises
      .rm(extracted.tmpDir, { recursive: true, force: true })
      .catch(() => {});
  }

  const signed = await storageCreateDownloadUrl({
    driver: DEFAULT_TEXTBOOK_DRIVER,
    bucket,
    key: pageKey,
    expiresIn: DOWNLOAD_URL_TTL_SEC,
  });
  if (!signed.ok) {
    sendJson(res, 500, {
      ok: false,
      error: `page_url_failed: ${signed.error}`,
    });
    return;
  }
  sendJson(res, 200, {
    ok: true,
    url: signed.url,
    expires_in: signed.expires_in,
    link_id: row.id,
    source_page: page,
    local_page: 1,
    migration_status: status,
  });
}

// ----- Textbook VLM (page-level problem number detection) -----
//
// Test-only endpoint that lets the manager UI render a single PDF page to
// PNG and ask Gemini Vision "where are the problem numbers on this page".
// This is *not* a batch job — each call analyzes exactly one rendered page.
//
// SECURITY TODO (pre-release): this route currently shares the `requireApiKey`
// gate at the top of `handler`. Before we expose this beyond internal manager
// testing, add per-user JWT validation + academy membership check here.

const TEXTBOOK_VLM_MODEL = (
  process.env.TEXTBOOK_VLM_MODEL ||
  process.env.PB_VLM_MODEL ||
  "gemini-3.1-pro-preview"
).trim();
const TEXTBOOK_VLM_TIMEOUT_MS = Number.parseInt(
  process.env.TEXTBOOK_VLM_TIMEOUT_MS || "120000",
  10,
);
// TEXTBOOK_VLM_DUMP_DIR 를 지정하면 문항 탐지 요청의 입력 이미지와 모델 원본
// 응답을 그 폴더에 남긴다. 좌표가 틀어졌을 때 앱이 보낸 이미지 그대로를 다시
// 돌려 보기 위한 진단용이며, 값이 없으면 아무 일도 하지 않는다.
const TEXTBOOK_VLM_DUMP_DIR = (() => {
  const raw = (process.env.TEXTBOOK_VLM_DUMP_DIR || "").trim();
  return ["", "0", "off", "false", "none"].includes(raw.toLowerCase())
    ? ""
    : raw;
})();

function dumpTextbookDetectInput({
  imageBase64,
  rawPage,
  gradeLabel,
  result,
  normalized,
}) {
  if (!TEXTBOOK_VLM_DUMP_DIR) return;
  try {
    fs.mkdirSync(TEXTBOOK_VLM_DUMP_DIR, { recursive: true });
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    const safeGrade = String(gradeLabel || "grade").replace(/[^\w-]+/g, "_");
    const base = path.join(
      TEXTBOOK_VLM_DUMP_DIR,
      `detect_${safeGrade}_p${rawPage}_${stamp}`,
    );
    fs.writeFileSync(`${base}.png`, Buffer.from(imageBase64, "base64"));
    fs.writeFileSync(
      `${base}.json`,
      JSON.stringify({ raw: result?.parsedJson ?? null, normalized }, null, 2),
    );
  } catch (err) {
    console.warn(
      "[textbook-vlm-detect] dump_failed",
      compact(err?.message || err),
    );
  }
}

// PNG 머리(IHDR)에서 가로·세로 픽셀을 읽는다. 앱이 지면을 얼마나 크게 렌더해
// 보냈는지는 판독 성패를 가르는데, 로그에 남는 게 없으면 "앱이 새 해상도로
// 보내는 중인지" 를 추측만 하게 된다.
function pngPixelSize(imageBase64) {
  try {
    const head = Buffer.from(String(imageBase64).slice(0, 64), "base64");
    if (head.length < 24 || head.toString("ascii", 12, 16) !== "IHDR") {
      return "";
    }
    return `${head.readUInt32BE(16)}x${head.readUInt32BE(20)}`;
  } catch {
    return "";
  }
}

// 정답지/해설지는 한 페이지에 수십~수백 개 번호가 밀집해 일반 문항 탐지보다
// 응답 생성 시간이 길다. 수력충전 3-1 빠른 정답 1쪽(소단원 8개·정답 190개)은
// 2400px 판독에 150초 넘게 걸려, 180초 상한에서는 정상 응답이 코앞에서 끊긴다.
const TEXTBOOK_ANSWER_VLM_TIMEOUT_MS = Number.parseInt(
  process.env.TEXTBOOK_ANSWER_VLM_TIMEOUT_MS || "300000",
  10,
);
const TEXTBOOK_ANSWER_VLM_MAX_RETRIES = Number.parseInt(
  process.env.TEXTBOOK_ANSWER_VLM_MAX_RETRIES || "2",
  10,
);
const TEXTBOOK_VLM_VALID_MIMES = new Set([
  "image/png",
  "image/jpeg",
  "image/webp",
]);

function isTextbookVlmQuotaError(input) {
  const text = String(input || "").toLowerCase();
  return (
    text.includes("resource_exhausted") &&
    (text.includes("generate_requests_per_model_per_day") ||
      text.includes("please retry in"))
  );
}

async function handleTextbookVlmDetectProblems(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, {
      ok: false,
      error: "gemini_api_key_missing",
      hint: "Set GEMINI_API_KEY or GOOGLE_API_KEY in the gateway env.",
    });
    return;
  }

  const imageBase64 = String(body?.image_base64 || "").trim();
  if (!imageBase64) {
    sendJson(res, 400, { ok: false, error: "missing_image_base64" });
    return;
  }
  const mimeType = String(body?.mime_type || "image/png").trim();
  if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_mime_type: ${mimeType}`,
      allowed: Array.from(TEXTBOOK_VLM_VALID_MIMES),
    });
    return;
  }

  const rawPage = Number.parseInt(String(body?.raw_page ?? ""), 10);
  if (!Number.isFinite(rawPage) || rawPage <= 0) {
    sendJson(res, 400, { ok: false, error: "invalid_raw_page" });
    return;
  }

  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();
  const requestedExpectedStartNumber = normalizeTextbookExpectedStartNumber(
    body?.expected_start_number ?? body?.expectedStartNumber,
  );
  const rawSectionHint = String(body?.section_hint || "").trim();
  const sectionHint = [
    "basic_drill",
    "type_practice",
    "mastery",
    // 개념원리 전용 섹션 (sub_key A~E 슬롯 대응).
    "concept_drill",
    "type_example",
    "check",
    "exercise",
    "special_lecture",
    // 중등 개념원리 전용 섹션 (sub_key A~F 슬롯 대응).
    "middle_concept_check",
    "middle_core_problem",
    "middle_exam_problem",
    "middle_unit_review",
    "middle_descriptive",
    "middle_calculation",
    // 개념+유형 전용 섹션 (sub_key A~F 슬롯 대응).
    "concept_check",
    "essential_problem",
    "step_drill",
    "unit_drill",
    "descriptive",
    "extra_practice",
    // 수력충전 전용 섹션 (sub_key A/B 슬롯 대응).
    "type_problem",
    "unit_review",
    "skill_test",
    // 고쟁이 전용 섹션 (sub_key A~F 슬롯 대응).
    "core_type",
    "advanced_type",
    "top_type",
    "creative_type",
    "mid_unit_test",
    "big_unit_test",
  ].includes(rawSectionHint)
    ? rawSectionHint
    : "";
  // 교재 시리즈 (ssen | rpm | wonri | wonri_middle | gaeyu | suryeok | gojaengi).
  // 미지정/미지원 값이면 프롬프트 빌더가 쎈으로 fallback.
  const series = String(body?.series || "")
    .trim()
    .toLowerCase();
  // 쎈 A의 4자리 번호는 지면에서 충분히 선명하다. 첫 문제 지면에 이전 단원의
  // 다음 번호 힌트를 함께 주면 실제 문항을 모두 읽고도 concept_page로 판정하는
  // 회귀가 재현됐다(공통수학2 p185: 힌트 없음 24개, 힌트 있음 0개).
  // RPM A의 교대 지면 보조에는 계속 사용하되 쎈에서는 서버가 무시한다.
  const expectedStartNumber =
    series === "ssen" ? "" : requestedExpectedStartNumber;
  const contentGroupRequired =
    sectionHint === "type_practice" && (series === "ssen" || series === "rpm");

  // Textbook authoring VLM uses operator-entered PDF raw pages directly.
  // page_offset is a learning-app display concern and must not shift VLM ranges.
  const displayPage = rawPage;
  const pageOffset = 0;
  const offsetFound = false;

  let result;
  let usedFallbackPrompt = false;
  try {
    result = await detectProblemsOnPage({
      imageBase64,
      mimeType,
      rawPage,
      displayPage,
      pageOffset,
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
      expectedStartNumber,
      series,
      sectionHint,
    });
  } catch (err) {
    const initialMessage = compact(err?.message || err);
    if (isTextbookVlmQuotaError(initialMessage)) {
      console.warn(
        "[textbook-vlm-detect] quota_exceeded",
        JSON.stringify({
          rawPage,
          displayPage,
          academyId,
          bookId,
          gradeLabel,
          message: initialMessage,
        }),
      );
      sendJson(res, 429, {
        ok: false,
        error: "vlm_daily_quota_exceeded",
        message: initialMessage,
      });
      return;
    }
    try {
      result = await detectProblemsOnPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
        // 쎈/RPM B단계는 모든 문항이 유형에 속한다. 좌표 추출용 간소화
        // 재시도에서도 유형 정보를 끄면 성공처럼 보이는 불완전 결과가 된다.
        includeContentGroups: contentGroupRequired,
        expectedStartNumber,
        series,
        sectionHint,
      });
      usedFallbackPrompt = true;
    } catch (fallbackErr) {
      const fallbackMessage = compact(fallbackErr?.message || fallbackErr);
      console.warn(
        "[textbook-vlm-detect] failed",
        JSON.stringify({
          rawPage,
          displayPage,
          academyId,
          bookId,
          gradeLabel,
          message: initialMessage,
          fallbackMessage,
        }),
      );
      if (isTextbookVlmQuotaError(fallbackMessage)) {
        sendJson(res, 429, {
          ok: false,
          error: "vlm_daily_quota_exceeded",
          message: fallbackMessage,
          first_message: initialMessage,
        });
        return;
      }
      sendJson(res, 502, {
        ok: false,
        error: "vlm_detect_failed",
        message: initialMessage,
        fallback_message: fallbackMessage,
      });
      return;
    }
  }

  let normalized = normalizeDetectResult(result.parsedJson, {
    sectionHint,
    expectedStartNumber,
    series,
    // 개념+유형 개념확인은 번호가 없어 본문 인쇄 페이지를 번호로 쓴다.
    displayPage,
    rawPage,
  });
  // 쎈 A에서 모델이 수천 토큰의 문항 JSON을 반환했는데 공통 정규화 결과만
  // 0개가 되는 모순 응답이 일부 지면에서 반복된다(p169, p185, 확통 p87).
  // 실제 개념 페이지 응답은 약 50토큰으로 짧으므로, 원본 items가 있거나 긴
  // 응답인데 0개가 된 경우에만 A 전용 짧은 프롬프트로 즉시 한 번 재판독한다.
  const primaryRawItems = Array.isArray(result?.parsedJson?.items)
    ? result.parsedJson.items
    : [];
  const primaryOutputTokens = Number(
    result?.usageMetadata?.candidatesTokenCount ??
      result?.usageMetadata?.candidates_token_count ??
      0,
  );
  if (
    series === "ssen" &&
    sectionHint === "basic_drill" &&
    normalized.items.length === 0 &&
    (primaryRawItems.length > 0 || primaryOutputTokens >= 500)
  ) {
    try {
      const rescued = await detectSsenBasicDrillOnPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
      });
      const rescuedNormalized = normalizeDetectResult(rescued.parsedJson, {
        sectionHint: "basic_drill",
        series: "ssen",
        displayPage,
        rawPage,
      });
      console.warn(
        "[textbook-vlm-detect] ssen_basic_rescue",
        JSON.stringify({
          rawPage,
          primaryRawItems: primaryRawItems.length,
          primaryOutputTokens,
          rescuedItems: rescuedNormalized.items.length,
        }),
      );
      if (rescuedNormalized.items.length > 0) {
        normalized = rescuedNormalized;
        result = rescued;
        usedFallbackPrompt = true;
      }
    } catch (err) {
      console.warn(
        "[textbook-vlm-detect] ssen_basic_rescue_failed",
        JSON.stringify({ rawPage, message: compact(err?.message || err) }),
      );
    }
  }
  // 수력충전은 (1) 도움말 아래의 초록 번호를 개념 설명으로 오인하거나,
  // (2) 단원 마무리의 작고 복수인 특수 배지를 누락하는 경우가 있다.
  // 의심스러운 유형 지면과 모든 마무리 지면은 번호·배지만 묻는 짧은 2차
  // 판독으로 보완한다. 문항 본문/분류를 다시 추측시키지는 않는다.
  if (series === "suryeok" && suryeokMarksNeedRepair(normalized, sectionHint)) {
    // (3) 한 줄짜리 문항이 길게 이어지면 좌표를 읽지 않고 등간격으로 채워
    // 넣는다. 그때는 2차 판독의 좌표로 기존 번호까지 갈아 끼운다.
    const interpolated = suryeokNumbersLookInterpolated(normalized);
    try {
      const marks = await detectSuryeokMarksOnPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
        sectionHint,
      });
      const merged = mergeSuryeokMarks(
        normalized,
        marks.parsedJson,
        sectionHint,
        { fixCoordinates: interpolated },
      );
      if (merged.added > 0 || merged.breaks > 0 || merged.moved > 0) {
        repairSuryeokItemRegions(normalized, series);
      }
      if (interpolated) {
        console.log(
          `[textbook-vlm-detect] p${rawPage} 번호 등간격 의심 → 재판독 ` +
            `추가=${merged.added} 좌표교정=${merged.moved}`,
        );
      }
    } catch (err) {
      console.warn(
        "[textbook-vlm-detect] suryeok_mark_repair_failed",
        JSON.stringify({
          rawPage,
          bookId,
          gradeLabel,
          message: compact(err?.message || err),
        }),
      );
    }
  }
  // 여러 문항이 함께 쓰는 범위 지문("[14-17] …")을 1차 판독이 통째로 흘리는
  // 일이 있다(1-2 p137 좌단). 그러면 그 아래 문항들이 공통 지문 없이 저장되어
  // 무슨 문제인지 알 수 없게 되므로, 자리가 비어 보이면 범위 지문만 되묻는다.
  if (series === "suryeok" && suryeokRangeHeadersMayBeMissing(normalized)) {
    try {
      const ranges = await detectSuryeokRangeHeadersOnPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
      });
      if (mergeSuryeokRangeHeaders(normalized, ranges.parsedJson) > 0) {
        repairSuryeokItemRegions(normalized, series);
      }
    } catch (err) {
      console.warn(
        "[textbook-vlm-detect] suryeok_range_header_repair_failed",
        JSON.stringify({
          rawPage,
          bookId,
          gradeLabel,
          message: compact(err?.message || err),
        }),
      );
    }
  }
  // 중등 개념원리 마무리 전환 지면은 한쪽 단에서 STEP2가 이어지고 다른
  // 단에서 STEP3가 시작될 수 있다. 문항별 판독만으로는 작은 "실력 UP"
  // 머리말을 놓쳐 직전 STEP이 페이지 끝까지 승계되므로, 실제 머리말 좌표를
  // 짧은 2차 판독으로 확인해 같은 단의 아래 문항에 덮어쓴다.
  if (
    series === "wonri_middle" &&
    normalized.items.some(
      (item) => item?.category === "middle_unit_review",
    )
  ) {
    try {
      const stepHeaders = await detectWonriMiddleStepHeadersOnPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
      });
      const changed = mergeWonriMiddleStepHeaders(
        normalized,
        stepHeaders.parsedJson,
      );
      logVlmUsage("wonri_middle_step_headers", stepHeaders.usageMetadata, {
        page: rawPage,
        changed,
        elapsed: `${stepHeaders.elapsedMs}ms`,
      });
    } catch (err) {
      // 머리말 보충 판독 실패가 본 문항 좌표까지 버리게 하지는 않는다.
      console.warn(
        "[textbook-vlm-detect] wonri_middle_step_header_failed",
        JSON.stringify({
          rawPage,
          bookId,
          gradeLabel,
          message: compact(err?.message || err),
        }),
      );
    }
  }
  // 좌표가 틀어졌을 때 "앱이 보낸 이미지"와 "모델 원본 응답"을 그대로 떠 놓는다.
  // 로컬에서 같은 이미지를 다시 돌려 봐야 렌더 차이인지 모델 흔들림인지 갈린다.
  dumpTextbookDetectInput({
    imageBase64,
    rawPage,
    gradeLabel,
    result,
    normalized,
  });
  // 문항 번호는 다 찾았는데 좌표를 빼먹은 응답이 드물게 온다. 크롭할 영역이
  // 없으면 클라이언트가 그 지면을 실패로 처리하고 재판독해도 같은 결과가
  // 반복되므로(예: 쓱쓱 서술형 152쪽), 좌표만 다시 물어 채운다.
  if (
    normalized.page_kind !== "concept_page" &&
    normalized.items.length > 0 &&
    normalized.items.some(
      (item) =>
        !Array.isArray(item?.bbox) ||
        item.bbox.length !== 4 ||
        !Array.isArray(item?.item_region) ||
        item.item_region.length !== 4,
    )
  ) {
    try {
      const geometry = await detectItemGeometryOnPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
        series,
        numbers: normalized.items.map((item) => item?.number),
      });
      const merged = mergeItemGeometry(normalized, geometry.parsedJson);
      // 2차 판독 좌표는 정규화를 거치지 않으므로 시리즈별 좌표 보정을 다시
      // 태운다. (수력충전은 모델이 준 영역을 번호 기준으로 다시 잡는다.)
      if (merged > 0) repairSuryeokItemRegions(normalized, series);
    } catch (err) {
      // 보정에 실패해도 1차 결과는 그대로 돌려준다. 좌표가 없는 문항은
      // 클라이언트가 재시도/실패로 처리한다.
      console.warn(
        "[textbook-vlm-detect] item_geometry_repair_failed",
        JSON.stringify({
          rawPage,
          bookId,
          gradeLabel,
          message: compact(err?.message || err),
        }),
      );
    }
  }
  // 수력충전 크롭은 번호 위치를 기준으로 잘리는데, 모델이 드물게 번호를 재지
  // 않고 같은 크기 상자를 복사해 내놓는다. 그러면 지면 전체가 한 줄씩 밀려
  // 크롭이 어긋나므로, 그런 낌새가 보이면 좌표만 다시 물어 갈아 끼운다.
  if (
    series === "suryeok" &&
    normalized.page_kind !== "concept_page" &&
    numberBboxesLookTemplated(normalized.items)
  ) {
    try {
      const geometry = await detectItemGeometryOnPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
        series,
        numbers: normalized.items.map((item) => item?.number),
      });
      // 2차 판독도 같은 식으로 찍어 왔으면 그대로 두는 편이 낫다.
      const retryItems = geometry?.parsedJson?.items;
      if (Array.isArray(retryItems) && !numberBboxesLookTemplated(retryItems)) {
        const replaced = overwriteItemGeometry(normalized, geometry.parsedJson);
        if (replaced > 0) repairSuryeokItemRegions(normalized, series);
      } else {
        console.warn(
          "[textbook-vlm-detect] templated_geometry_retry_gave_up",
          JSON.stringify({ rawPage, bookId, gradeLabel }),
        );
      }
    } catch (err) {
      console.warn(
        "[textbook-vlm-detect] templated_geometry_retry_failed",
        JSON.stringify({
          rawPage,
          bookId,
          gradeLabel,
          message: compact(err?.message || err),
        }),
      );
    }
  }
  // 개념원리: 문항이 감지된 페이지는 전용 2차 판독으로 페이지 종류를 확정한다.
  //   concept("개념원리 이해" 개념 페이지)이면 참조 라벨("필수 04" 등) 오인
  //   문항을 전부 버리고, 익히기/필수유형/기타 문제 페이지는 문항을 보존한다.
  if (series === "wonri" && normalized.items.length > 0) {
    let classResult;
    try {
      classResult = await classifyWonriPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
      });
    } catch (err) {
      const message = compact(err?.message || err);
      console.warn(
        "[textbook-vlm-detect] wonri_page_class_failed",
        JSON.stringify({ rawPage, bookId, gradeLabel, message }),
      );
      sendJson(res, isTextbookVlmQuotaError(message) ? 429 : 502, {
        ok: false,
        error: isTextbookVlmQuotaError(message)
          ? "vlm_daily_quota_exceeded"
          : "vlm_wonri_page_class_failed",
        message,
      });
      return;
    }
    const pageClass = String(classResult?.parsedJson?.page_class || "")
      .trim()
      .toLowerCase();
    const visibleHeader = String(
      classResult?.parsedJson?.visible_header || "",
    ).trim();
    const treatAsConcept = shouldTreatWonriPageAsConcept(
      pageClass,
      visibleHeader,
    );
    const classNote =
      `wonri_page_class=${pageClass || "unknown"}` +
      (treatAsConcept && pageClass !== "concept"
        ? "; wonri_concept_header=확인하기"
        : "");
    normalized.notes = normalized.notes
      ? `${normalized.notes}; ${classNote}`
      : classNote;
    if (treatAsConcept) {
      normalized.page_kind = "concept_page";
      normalized.items = [];
      normalized.concept_drill_header_visible = false;
    } else if (pageClass === "concept_drill") {
      normalized.concept_drill_header_visible = true;
      if (normalized.page_kind === "concept_page") {
        normalized.page_kind = "problem_page";
      }
    } else if (pageClass === "type_example" || pageClass === "other") {
      // 필수유형/연습문제 페이지에는 "개념원리 익히기" 헤더가 없다. 문항을
      // 보존하고 개념 페이지로 오분류된 page_kind만 바로잡는다.
      if (normalized.page_kind === "concept_page") {
        normalized.page_kind = "problem_page";
      }
    }
  }
  let rpmSetHeaderCount = 0;
  let rpmComplexRegionCount = 0;
  if (
    series === "rpm" &&
    sectionHint === "basic_drill" &&
    normalized.items.length > 0
  ) {
    let setHeaderResult;
    try {
      setHeaderResult = await detectRpmSetHeadersOnPage({
        imageBase64,
        mimeType,
        rawPage,
        displayPage,
        pageOffset,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
      });
    } catch (err) {
      const message = compact(err?.message || err);
      console.warn(
        "[textbook-vlm-detect] rpm_set_header_failed",
        JSON.stringify({ rawPage, bookId, gradeLabel, message }),
      );
      sendJson(res, isTextbookVlmQuotaError(message) ? 429 : 502, {
        ok: false,
        error: isTextbookVlmQuotaError(message)
          ? "vlm_daily_quota_exceeded"
          : "vlm_rpm_set_header_failed",
        message,
      });
      return;
    }
    const setHeaderNormalized = normalizeDetectResult(
      setHeaderResult.parsedJson,
      { sectionHint: "basic_drill", series: "rpm" },
    );
    const existing = new Set(
      normalized.items
        .filter((item) => item?.is_set_header === true)
        .map((item) =>
          String(item?.number || "")
            .replace(/[\[\]【】()\s]/g, "")
            .replace(/[\u2013\u2014\u301c-]/g, "~"),
        ),
    );
    const numberKey = (value) =>
      String(value || "")
        .trim()
        .replace(/^0+(?=\d)/, "");
    const existingProblemByNumber = new Map(
      normalized.items
        .filter((item) => item?.is_set_header !== true)
        .map((item) => [numberKey(item?.number), item]),
    );
    const regionArea = (region) =>
      Array.isArray(region) && region.length === 4
        ? Math.max(0, Number(region[2]) - Number(region[0])) *
          Math.max(0, Number(region[3]) - Number(region[1]))
        : 0;
    for (const item of setHeaderNormalized.items) {
      if (item?.is_set_header !== true) {
        const existingProblem = existingProblemByNumber.get(
          numberKey(item?.number),
        );
        if (
          existingProblem &&
          regionArea(item?.item_region) >
            regionArea(existingProblem.item_region)
        ) {
          existingProblem.item_region = item.item_region;
          rpmComplexRegionCount += 1;
        }
        continue;
      }
      const key = String(item?.number || "")
        .replace(/[\[\]【】()\s]/g, "")
        .replace(/[\u2013\u2014\u301c-]/g, "~");
      if (!key || existing.has(key)) continue;
      existing.add(key);
      normalized.items.push(item);
      rpmSetHeaderCount += 1;
    }
    normalized.items.sort((a, b) => {
      const aCol = a?.column === 2 ? 2 : 1;
      const bCol = b?.column === 2 ? 2 : 1;
      if (aCol !== bCol) return aCol - bCol;
      return Number(a?.bbox?.[0] || 0) - Number(b?.bbox?.[0] || 0);
    });
    if (rpmSetHeaderCount > 0 || rpmComplexRegionCount > 0) {
      const suffix = [
        rpmSetHeaderCount > 0
          ? `rpm_set_headers_merged=${rpmSetHeaderCount}`
          : "",
        rpmComplexRegionCount > 0
          ? `rpm_complex_regions_merged=${rpmComplexRegionCount}`
          : "",
      ]
        .filter(Boolean)
        .join("; ");
      normalized.notes = normalized.notes
        ? `${normalized.notes}; ${suffix}`
        : suffix;
    }
  }
  const hasContentGroup = normalized.items.some(
    (item) =>
      item?.content_group_kind === "type" &&
      (String(item?.content_group_label || "").trim() ||
        String(item?.content_group_title || "").trim()),
  );
  logVlmUsage("detect", result.usageMetadata, {
    page: rawPage,
    items: normalized.items.length,
    elapsed: `${result.elapsedMs}ms`,
  });
  sendJson(res, 200, {
    ok: true,
    raw_page: rawPage,
    display_page: displayPage,
    page_offset: pageOffset,
    page_offset_found: offsetFound,
    expected_start_number: expectedStartNumber || null,
    content_group_fallback: usedFallbackPrompt,
    content_group_required: contentGroupRequired,
    content_group_missing:
      contentGroupRequired && normalized.items.length > 0 && !hasContentGroup,
    rpm_set_header_count: rpmSetHeaderCount,
    rpm_complex_region_count: rpmComplexRegionCount,
    section: normalized.section,
    page_kind: normalized.page_kind,
    concept_drill_header_visible:
      normalized.concept_drill_header_visible === true,
    layout: normalized.page_layout,
    items: normalized.items,
    notes: normalized.notes,
    model: TEXTBOOK_VLM_MODEL,
    elapsed_ms: result.elapsedMs,
    usage: result.usageMetadata || null,
    finish_reason: result.finishReason || "",
  });
}

// 목차(차례) 페이지 이미지들에서 단원 트리를 추출한다.
// body: { images: [{ image_base64, mime_type? }], series? }
async function handleTextbookVlmParseToc(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, {
      ok: false,
      error: "gemini_api_key_missing",
      hint: "Set GEMINI_API_KEY or GOOGLE_API_KEY in the gateway env.",
    });
    return;
  }
  const rawImages = Array.isArray(body?.images) ? body.images : [];
  const images = [];
  for (const raw of rawImages) {
    const b64 = String(raw?.image_base64 || "").trim();
    if (!b64) continue;
    const mime = String(raw?.mime_type || "image/png").trim();
    if (!TEXTBOOK_VLM_VALID_MIMES.has(mime)) {
      sendJson(res, 400, {
        ok: false,
        error: `invalid_mime_type: ${mime}`,
        allowed: Array.from(TEXTBOOK_VLM_VALID_MIMES),
      });
      return;
    }
    images.push({ imageBase64: b64, mimeType: mime });
  }
  if (images.length === 0) {
    sendJson(res, 400, { ok: false, error: "missing_images" });
    return;
  }
  if (images.length > 12) {
    sendJson(res, 413, { ok: false, error: "too_many_toc_pages", limit: 12 });
    return;
  }
  const series = String(body?.series || "")
    .trim()
    .toLowerCase();

  let result;
  try {
    result = await parseTocPages({
      images,
      series,
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
    });
  } catch (err) {
    const message = compact(err?.message || err);
    if (isTextbookVlmQuotaError(message)) {
      sendJson(res, 429, {
        ok: false,
        error: "vlm_daily_quota_exceeded",
        message,
      });
      return;
    }
    sendJson(res, 502, { ok: false, error: "vlm_toc_failed", message });
    return;
  }

  const normalized = normalizeTocResult(result.parsedJson);
  sendJson(res, 200, {
    ok: true,
    big_units: normalized.big_units,
    appendix_boundary_page: normalized.appendix_boundary_page,
    workbook_mid_test_page: normalized.workbook_mid_test_page,
    workbook_big_test_page: normalized.workbook_big_test_page,
    notes: normalized.notes,
    model: TEXTBOOK_VLM_MODEL,
    elapsed_ms: result.elapsedMs,
    usage: result.usageMetadata || null,
    finish_reason: result.finishReason || "",
  });
}

// 쎈/RPM 중단원 본문 이미지 묶음에서 A/B/C 파트 경계를 경량 분류한다.
// body: { images: [{ image_base64, mime_type?, raw_page }], series? }
async function handleTextbookVlmClassifyRpmSections(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, { ok: false, error: "gemini_api_key_missing" });
    return;
  }
  const rawImages = Array.isArray(body?.images) ? body.images : [];
  if (rawImages.length === 0) {
    sendJson(res, 400, { ok: false, error: "missing_images" });
    return;
  }
  const seriesRaw = String(body?.series || "rpm")
    .trim()
    .toLowerCase();
  const allowedSeries = [
    "ssen",
    "rpm",
    "gojaengi",
    "gojaengi_high",
    "wonri_middle",
  ];
  const series = allowedSeries.includes(seriesRaw) ? seriesRaw : "";
  if (!series) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_problem_book_series: ${seriesRaw}`,
      allowed: allowedSeries,
    });
    return;
  }
  if (rawImages.length > 24) {
    sendJson(res, 413, {
      ok: false,
      error: "too_many_rpm_section_pages",
      limit: 24,
    });
    return;
  }
  // 고쟁이 워크북은 본문과 달리 묶음들이 교재 맨 뒤에 몰려 있어서, 단계 경계가
  // 아니라 지면 머리말의 "중단원/대단원 TEST" 배지와 단원 이름을 읽어야 한다.
  const scopeRaw = String(body?.scope || "body")
    .trim()
    .toLowerCase();
  const workbookScope = scopeRaw === "workbook";
  const middleStructureScope =
    scopeRaw === "structure" && series === "wonri_middle";
  if (workbookScope && series !== "gojaengi") {
    sendJson(res, 400, {
      ok: false,
      error: `workbook_scope_unsupported_for_series: ${series}`,
    });
    return;
  }
  if (
    series === "wonri_middle" &&
    !middleStructureScope
  ) {
    sendJson(res, 400, {
      ok: false,
      error: "wonri_middle_requires_structure_scope",
    });
    return;
  }
  const images = [];
  for (const raw of rawImages) {
    const imageBase64 = String(raw?.image_base64 || "").trim();
    const mimeType = String(raw?.mime_type || "image/png").trim();
    const rawPage = Number.parseInt(String(raw?.raw_page ?? ""), 10);
    if (!imageBase64) continue;
    if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
      sendJson(res, 400, {
        ok: false,
        error: `invalid_mime_type: ${mimeType}`,
        allowed: Array.from(TEXTBOOK_VLM_VALID_MIMES),
      });
      return;
    }
    if (!Number.isFinite(rawPage) || rawPage <= 0) {
      sendJson(res, 400, { ok: false, error: "invalid_raw_page" });
      return;
    }
    images.push({ imageBase64, mimeType, rawPage });
  }
  if (images.length === 0) {
    sendJson(res, 400, { ok: false, error: "missing_images" });
    return;
  }

  let result;
  try {
    result = await classifyRpmSectionPages({
      images,
      series,
      scope: workbookScope
        ? "workbook"
        : middleStructureScope
          ? "wonri_middle_structure"
          : "body",
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
    });
  } catch (err) {
    const message = compact(err?.message || err);
    if (isTextbookVlmQuotaError(message)) {
      sendJson(res, 429, {
        ok: false,
        error: "vlm_daily_quota_exceeded",
        message,
      });
      return;
    }
    sendJson(res, 502, {
      ok: false,
      error: "vlm_rpm_section_failed",
      message,
    });
    return;
  }

  const normalized = workbookScope
    ? normalizeGojaengiWorkbookResult(
        result.parsedJson,
        images.map((image) => image.rawPage),
      )
    : middleStructureScope
      ? normalizeWonriMiddleStructureResult(
          result.parsedJson,
          images.map((image) => image.rawPage),
        )
    : normalizeRpmSectionResult(
        result.parsedJson,
        images.map((image) => image.rawPage),
        series,
      );
  sendJson(res, 200, {
    ok: true,
    pages: normalized.pages,
    notes: normalized.notes,
    model: TEXTBOOK_VLM_MODEL,
    elapsed_ms: result.elapsedMs,
    usage: result.usageMetadata || null,
    finish_reason: result.finishReason || "",
  });
}

// 개념원리 필수유형: 본문 페이지에서 "풀이" 좌표 + 굵은 정답을 추출한다.
// body: { image_base64, mime_type?, raw_page, expected_numbers? }
async function handleTextbookVlmExtractBodySolutions(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, {
      ok: false,
      error: "gemini_api_key_missing",
      hint: "Set GEMINI_API_KEY or GOOGLE_API_KEY in the gateway env.",
    });
    return;
  }
  const imageBase64 = String(body?.image_base64 || "").trim();
  if (!imageBase64) {
    sendJson(res, 400, { ok: false, error: "missing_image_base64" });
    return;
  }
  const mimeType = String(body?.mime_type || "image/png").trim();
  if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_mime_type: ${mimeType}`,
      allowed: Array.from(TEXTBOOK_VLM_VALID_MIMES),
    });
    return;
  }
  const rawPage = Number.parseInt(String(body?.raw_page ?? ""), 10);
  if (!Number.isFinite(rawPage) || rawPage <= 0) {
    sendJson(res, 400, { ok: false, error: "invalid_raw_page" });
    return;
  }
  const expectedNumbers = Array.isArray(body?.expected_numbers)
    ? body.expected_numbers.map((n) => String(n || "").trim()).filter(Boolean)
    : [];

  let result;
  try {
    result = await extractBodySolutionsOnPage({
      imageBase64,
      mimeType,
      rawPage,
      displayPage: rawPage,
      expectedNumbers,
      // 개념원리 필수유형·특강과 개념+유형 쓱쓱 예제는 지면 구성이 달라
      // 프롬프트를 시리즈별로 분기한다.
      series: String(body?.series || "wonri")
        .trim()
        .toLowerCase(),
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
    });
  } catch (err) {
    const message = compact(err?.message || err);
    if (isTextbookVlmQuotaError(message)) {
      sendJson(res, 429, {
        ok: false,
        error: "vlm_daily_quota_exceeded",
        message,
      });
      return;
    }
    sendJson(res, 502, {
      ok: false,
      error: "vlm_body_solutions_failed",
      message,
    });
    return;
  }

  const normalized = normalizeBodySolutionsResult(result.parsedJson);
  sendJson(res, 200, {
    ok: true,
    raw_page: rawPage,
    display_page: rawPage,
    items: normalized.items,
    notes: normalized.notes,
    model: TEXTBOOK_VLM_MODEL,
    elapsed_ms: result.elapsedMs,
    usage: result.usageMetadata || null,
    finish_reason: result.finishReason || "",
  });
}

// 중등 개념원리: 같은 해설 PDF 안의 빠른 정답 박스와 상세 해설을
// mode 로 분리해 판독한다.
async function handleTextbookVlmExtractWonriMiddleSolutions(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, { ok: false, error: "gemini_api_key_missing" });
    return;
  }
  const imageBase64 = String(body?.image_base64 || "").trim();
  if (!imageBase64) {
    sendJson(res, 400, { ok: false, error: "missing_image_base64" });
    return;
  }
  const mimeType = String(body?.mime_type || "image/png").trim();
  if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_mime_type: ${mimeType}`,
      allowed: Array.from(TEXTBOOK_VLM_VALID_MIMES),
    });
    return;
  }
  const rawPage = Number.parseInt(String(body?.raw_page ?? ""), 10);
  if (!Number.isFinite(rawPage) || rawPage <= 0) {
    sendJson(res, 400, { ok: false, error: "invalid_raw_page" });
    return;
  }
  const requestedMode = String(body?.mode || "combined")
    .trim()
    .toLowerCase();
  const mode = ["answers", "solution_refs", "combined"].includes(
    requestedMode,
  )
    ? requestedMode
    : "";
  if (!mode) {
    sendJson(res, 400, { ok: false, error: "invalid_wonri_middle_mode" });
    return;
  }
  const expectedEntries = Array.isArray(body?.expected_entries)
    ? body.expected_entries
        .slice(0, 400)
        .map((entry) => ({
          problem_number: String(
            entry?.problem_number ?? entry?.number ?? "",
          ).trim(),
          category: String(entry?.category ?? entry?.corner ?? "").trim(),
          item_role: String(entry?.item_role ?? "").trim(),
          title: String(entry?.title ?? "").trim(),
          page: Number.parseInt(String(entry?.page ?? ""), 10),
        }))
        .filter((entry) => entry.problem_number)
    : [];

  let result;
  try {
    result = await extractWonriMiddleSolutionsOnPage({
      imageBase64,
      mimeType,
      rawPage,
      displayPage: rawPage,
      expectedEntries,
      mode,
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
    });
  } catch (err) {
    const message = compact(err?.message || err);
    console.warn(
      `[textbook-vlm] wonri_middle ${mode} page=${rawPage} expected=${expectedEntries.length} failed: ${message.slice(0, 200)}`,
    );
    if (isTextbookVlmQuotaError(message)) {
      sendJson(res, 429, {
        ok: false,
        error: "vlm_daily_quota_exceeded",
        message,
      });
      return;
    }
    sendJson(res, 502, {
      ok: false,
      error: "vlm_wonri_middle_solution_failed",
      message,
    });
    return;
  }

  const normalized = normalizeWonriMiddleSolutionResult(result.parsedJson);
  // 같은 코너 박스가 소단원마다 같은 번호로 반복된다. 모델이 남의 박스를
  // 읽어 온 응답은 여기서 버린다.
  // 박스 없는 지면 맨 위 풀이는 번호만으로 코너를 가를 수 없다. 앞 지면에서
  // 시작도 안 한 코너가 01~04를 가져가지 않도록 관리자 앱이 막을 수 있다.
  const allowContinuation =
    mode !== "answers" && body?.allow_continuation !== false;
  let guarded = filterWonriMiddleItemsByBox({
    items: normalized.items,
    box: normalized.box,
    boxes: normalized.boxes,
    expectedEntries,
    allowContinuation,
  });
  const leadingRegion =
    allowContinuation && guarded.items.length === 0
      ? wonriMiddleLeadingRetryRegion({
          boxes: normalized.boxes,
          expectedEntries,
        })
      : null;
  if (leadingRegion) {
    try {
      const source = sharp(Buffer.from(imageBase64, "base64"));
      const { width = 0, height = 0 } = await source.metadata();
      const crop = {
        left: Math.round((leadingRegion[1] / 1000) * width),
        top: Math.round((leadingRegion[0] / 1000) * height),
        width: Math.max(1, Math.round(((leadingRegion[3] - leadingRegion[1]) / 1000) * width)),
        height: Math.max(1, Math.round(((leadingRegion[2] - leadingRegion[0]) / 1000) * height)),
      };
      const cropped = await source.extract(crop).png().toBuffer();
      const retry = await extractWonriMiddleSolutionsOnPage({
        imageBase64: cropped.toString("base64"),
        mimeType: "image/png",
        rawPage,
        displayPage: rawPage,
        expectedEntries,
        mode,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
      });
      const retryGuarded = filterWonriMiddleItemsByBox({
        items: mapWonriMiddleItemsFromCrop(
          normalizeWonriMiddleSolutionResult(retry.parsedJson).items,
          leadingRegion,
        ),
        box: normalized.box,
        boxes: normalized.boxes,
        expectedEntries,
        allowContinuation,
      });
      console.log(
        `[textbook-vlm] wonri_middle ${mode} page=${rawPage} leading_retry region=${leadingRegion.join(",")} ` +
          `items=${retryGuarded.items.length} numbers=${retryGuarded.items.map((item) => item.problem_number).join(",")}`,
      );
      if (retryGuarded.items.length > 0) guarded = retryGuarded;
    } catch (err) {
      console.warn(
        `[textbook-vlm] wonri_middle ${mode} page=${rawPage} leading_retry failed: ${compact(err?.message || err).slice(0, 200)}`,
      );
    }
  }
  if (guarded.dropped > 0) {
    console.warn(
      `[textbook-vlm] wonri_middle ${mode} page=${rawPage} dropped=${guarded.dropped} ${guarded.reason}`,
    );
  }
  const expectedLabel = expectedEntries.length
    ? `${expectedEntries[0].category}:${expectedEntries[0].problem_number}~${expectedEntries[expectedEntries.length - 1].problem_number}`
    : "-";
  const boxLabel = (normalized.boxes || [])
    .map((one) => `${one.title}:${one.body_page_from ?? "?"}-${one.body_page_to ?? "?"}`)
    .join(",");
  console.log(
    `[textbook-vlm] wonri_middle ${mode} page=${rawPage} expected=${expectedEntries.length}(${expectedLabel}) ` +
      `continuation=${body?.allow_continuation !== false} items=${guarded.items.length} ` +
      `numbers=${guarded.items.map((item) => item.problem_number).join(",")} boxes=[${boxLabel}]`,
  );
  sendJson(res, 200, {
    ok: true,
    raw_page: rawPage,
    display_page: rawPage,
    mode,
    items: guarded.items,
    box: normalized.box,
    boxes: normalized.boxes,
    notes: [normalized.notes, guarded.reason].filter(Boolean).join(' · '),
    model: TEXTBOOK_VLM_MODEL,
    elapsed_ms: result.elapsedMs,
    usage: result.usageMetadata || null,
    finish_reason: result.finishReason || "",
  });
}

function normalizeTextbookExpectedStartNumber(input) {
  const raw = String(input || "").trim();
  if (!raw) return "";
  const match = raw.match(/\d+/);
  if (!match) return "";
  const value = Number.parseInt(match[0], 10);
  if (!Number.isFinite(value) || value <= 0 || value > 9999) return "";
  return String(value).padStart(4, "0");
}

// ---------------------------------------------------------------------------
// Textbook problem crops (PNG + VLM metadata) batch upsert
// ---------------------------------------------------------------------------
//
// Body shape:
// {
//   academy_id, book_id, grade_label,
//   big_order, mid_order, sub_key, big_name?, mid_name?,
//   crops: [
//     {
//       raw_page, display_page, section, problem_number, label,
//       is_set_header, set_from, set_to, column_index,
//       content_group_kind, content_group_label, content_group_title, content_group_order,
//       bbox_1k, item_region_1k,
//       crop_rect_px, padding_px, crop_long_edge_px, deskew_angle_deg,
//       width_px, height_px,
//       png_base64,        // preferred; uploaded to Storage by the gateway
//       content_hash,      // sha256 hex of the PNG bytes (required for dedup)
//       // OR: storage_key — already uploaded via pre-signed URL
//     },
//     ...
//   ]
// }

const MAX_CROP_BATCH = 120;
const MAX_CROP_BYTES = 25 * 1024 * 1024; // matches the bucket limit

// textbook_problem_crops / textbook_pb_extract_runs 의 sub_key CHECK 제약과
// 반드시 같은 집합이어야 한다. 슬롯을 늘리는 마이그레이션을 넣으면 여기도 같이
// 늘려라 — 한쪽만 바뀌면 DB 는 받아주는데 API 가 400 으로 막는다.
//   A~C  쎈/RPM 3단계
//   A~E  개념원리 (익히기·필수유형·확인체크·연습문제·특강)
//   A~F  개념+유형 (개념확인·필수문제·쏙쏙·탄탄·쓱쓱·한 번 더 연습)
const TEXTBOOK_CROP_SUB_KEYS = Object.freeze(["A", "B", "C", "D", "E", "F"]);

function parseIntArray(input, expectedLen) {
  if (!Array.isArray(input)) return null;
  if (typeof expectedLen === "number" && input.length !== expectedLen) {
    return null;
  }
  const out = [];
  for (const v of input) {
    const n = Number.parseInt(String(v), 10);
    if (!Number.isFinite(n)) return null;
    out.push(n);
  }
  return out;
}

async function handleTextbookCropsBatchUpsert(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();
  const bigOrder = Number.parseInt(String(body?.big_order ?? ""), 10);
  const midOrder = Number.parseInt(String(body?.mid_order ?? ""), 10);
  const subKeyRaw = String(body?.sub_key || "")
    .trim()
    .toUpperCase();
  // 개념원리 필수유형(B) 소단원 순번. 그 외 카테고리/시리즈는 0.
  const subIndexParsed = Number.parseInt(String(body?.sub_index ?? ""), 10);
  const subIndex =
    Number.isFinite(subIndexParsed) && subIndexParsed > 0 ? subIndexParsed : 0;
  const bigName = body?.big_name != null ? String(body.big_name) : null;
  const midName = body?.mid_name != null ? String(body.mid_name) : null;
  const crops = Array.isArray(body?.crops) ? body.crops : [];
  // New: "regions only" mode. The manager app can now persist the VLM
  // detection coordinates without uploading the PNG. The original crop
  // pipeline (PNG -> Storage -> row) is a superset and still supported;
  // regions_only just skips the Storage upload while reusing the same
  // canonical key as a placeholder. This lets the student app's PDF
  // viewer do tap-to-identify using the `item_region_1k` column without
  // ever downloading images.
  const regionsOnly = body?.regions_only === true;

  if (!academyId || !bookId || !gradeLabel) {
    sendJson(res, 400, {
      ok: false,
      error: "missing_required_fields",
      required: ["academy_id", "book_id", "grade_label"],
    });
    return;
  }
  if (!Number.isFinite(bigOrder) || !Number.isFinite(midOrder)) {
    sendJson(res, 400, { ok: false, error: "invalid_unit_order" });
    return;
  }
  if (!TEXTBOOK_CROP_SUB_KEYS.includes(subKeyRaw)) {
    sendJson(res, 400, { ok: false, error: `invalid_sub_key: ${subKeyRaw}` });
    return;
  }
  if (crops.length === 0) {
    sendJson(res, 400, { ok: false, error: "empty_crops" });
    return;
  }
  if (crops.length > MAX_CROP_BATCH) {
    sendJson(res, 413, {
      ok: false,
      error: "crop_batch_too_large",
      limit: MAX_CROP_BATCH,
      got: crops.length,
    });
    return;
  }
  const includesCompanionRegions = crops.some(
    (crop) =>
      crop &&
      typeof crop === "object" &&
      Object.prototype.hasOwnProperty.call(crop, "companion_regions"),
  );
  // 수동 크롭이 하나도 없는 배치는 region_source 를 보내지 않는다. 마이그레이션
  // 전 DB 에서도 AI 크롭 저장이 그대로 되고, 행마다 컬럼 집합도 같게 유지된다.
  const includesManualCrops = crops.some(
    (crop) => crop && typeof crop === "object" && crop.region_source === "manual",
  );

  const bucket = DEFAULT_TEXTBOOK_CROPS_BUCKET;
  const uploadedKeys = [];
  const rows = [];
  for (let i = 0; i < crops.length; i += 1) {
    const c = crops[i] || {};
    const rawPage = Number.parseInt(String(c.raw_page ?? ""), 10);
    const problemNumber = String(c.problem_number || "").trim();
    if (!Number.isFinite(rawPage) || rawPage <= 0 || !problemNumber) {
      sendJson(res, 400, {
        ok: false,
        error: `invalid_crop_row_at_${i}`,
        hint: "raw_page (>0) and problem_number are required",
      });
      return;
    }

    let storageKey;
    try {
      storageKey = buildTextbookCropStorageKey({
        academyId,
        bookId,
        gradeLabel,
        bigOrder,
        midOrder,
        subKey: subKeyRaw,
        subIndex,
        problemNumber,
      });
    } catch (e) {
      sendJson(res, 400, {
        ok: false,
        error: `invalid_storage_key_at_${i}: ${e?.message || e}`,
      });
      return;
    }

    const pngBase64 = typeof c.png_base64 === "string" ? c.png_base64 : "";
    const preUploadedKey =
      typeof c.storage_key === "string" ? c.storage_key.trim() : "";

    let fileSizeBytes = null;
    if (pngBase64) {
      let bytes;
      try {
        bytes = Buffer.from(pngBase64, "base64");
      } catch (e) {
        sendJson(res, 400, {
          ok: false,
          error: `invalid_base64_at_${i}: ${e?.message || e}`,
        });
        return;
      }
      if (!bytes || bytes.length === 0) {
        sendJson(res, 400, {
          ok: false,
          error: `empty_png_at_${i}`,
        });
        return;
      }
      if (bytes.length > MAX_CROP_BYTES) {
        sendJson(res, 413, {
          ok: false,
          error: `crop_too_large_at_${i}`,
          limit_bytes: MAX_CROP_BYTES,
          got_bytes: bytes.length,
        });
        return;
      }
      const uploaded = await storageUploadBytes({
        driver: DEFAULT_TEXTBOOK_DRIVER,
        bucket,
        key: storageKey,
        contentType: "image/png",
        bytes,
      });
      if (!uploaded.ok) {
        sendJson(res, 502, {
          ok: false,
          error: `storage_upload_failed_at_${i}`,
          detail: uploaded.error,
        });
        return;
      }
      fileSizeBytes = bytes.length;
      uploadedKeys.push(storageKey);
    } else if (preUploadedKey) {
      storageKey = preUploadedKey;
    } else if (regionsOnly) {
      // Regions-only path: keep the canonical storage_key as a placeholder
      // so a later image upload (if we ever resume the crop feature) can
      // overwrite in place. No Storage write here. `file_size_bytes` stays
      // null; the student app knows `storage_key` without file bytes means
      // "coordinates present, image not stored".
    } else {
      sendJson(res, 400, {
        ok: false,
        error: `missing_png_and_key_at_${i}`,
        hint: "Provide either png_base64, storage_key, or set regions_only=true.",
      });
      return;
    }

    const bbox1k = parseIntArray(c.bbox_1k, 4);
    const itemRegion1k = parseIntArray(c.item_region_1k, 4);
    const cropRectPx = parseIntArray(c.crop_rect_px, 4);

    const displayPage = Number.parseInt(String(c.display_page ?? ""), 10);
    const setFrom = Number.parseInt(String(c.set_from ?? ""), 10);
    const setTo = Number.parseInt(String(c.set_to ?? ""), 10);
    const columnIndex = Number.parseInt(String(c.column_index ?? ""), 10);
    const contentGroupKindRaw = String(c.content_group_kind || "").trim();
    const contentGroupKind = ["basic_subtopic", "type", "none"].includes(
      contentGroupKindRaw,
    )
      ? contentGroupKindRaw
      : "none";
    const contentGroupOrder = Number.parseInt(
      String(c.content_group_order ?? ""),
      10,
    );
    const paddingPx = Number.parseInt(String(c.padding_px ?? ""), 10);
    const cropLongEdgePx = Number.parseInt(
      String(c.crop_long_edge_px ?? ""),
      10,
    );
    const widthPx = Number.parseInt(String(c.width_px ?? ""), 10);
    const heightPx = Number.parseInt(String(c.height_px ?? ""), 10);
    const deskewAngle = Number(c.deskew_angle_deg);
    const companionRegions = [];
    for (const rawCompanion of Array.isArray(c.companion_regions)
      ? c.companion_regions.slice(0, 12)
      : []) {
      if (!rawCompanion || typeof rawCompanion !== "object") continue;
      const kind = String(rawCompanion.kind || "").trim();
      if (!["key_point", "hint", "reference"].includes(kind)) continue;
      const companionBbox = parseIntArray(
        rawCompanion.bbox ?? rawCompanion.bbox_1k,
        4,
      );
      if (!companionBbox) continue;
      companionRegions.push({
        kind,
        bbox: companionBbox,
        text: String(rawCompanion.text || "").trim().slice(0, 1000),
      });
    }

    rows.push({
      academy_id: academyId,
      book_id: bookId,
      grade_label: gradeLabel,
      big_order: bigOrder,
      mid_order: midOrder,
      sub_key: subKeyRaw,
      // 정규화 단원 트리/학생 화면의 카테고리 라벨은 category_code를
      // 사용한다. 신규 업로드도 과거 일괄 backfill에 의존하지 않게 한다.
      category_code: subKeyRaw,
      sub_index: subIndex,
      big_name: bigName,
      mid_name: midName,
      raw_page: rawPage,
      display_page: Number.isFinite(displayPage) ? displayPage : null,
      section: c.section != null ? String(c.section) : null,
      problem_number: problemNumber,
      label: c.label != null ? String(c.label) : "",
      // 개념서 문항이름(개념원리 익히기 / 필수유형 / 확인 체크 / STEP1 등).
      // 난이도(label)와 별개 컬럼. 다른 시리즈는 빈 문자열.
      item_name: c.item_name != null ? String(c.item_name) : "",
      // 개념+유형 탄탄 단원 다지기의 "중요" 표시. 난이도와 별개로 함께 둔다.
      is_important: Boolean(c.is_important),
      is_set_header: Boolean(c.is_set_header),
      set_from: Number.isFinite(setFrom) ? setFrom : null,
      set_to: Number.isFinite(setTo) ? setTo : null,
      content_group_kind: contentGroupKind,
      content_group_label:
        contentGroupKind === "none"
          ? ""
          : String(c.content_group_label || "").trim(),
      content_group_title:
        contentGroupKind === "none"
          ? ""
          : String(c.content_group_title || "").trim(),
      content_group_order: Number.isFinite(contentGroupOrder)
        ? contentGroupOrder
        : null,
      column_index: Number.isFinite(columnIndex) ? columnIndex : null,
      bbox_1k: bbox1k,
      item_region_1k: itemRegion1k,
      ...(includesCompanionRegions
        ? { companion_regions: companionRegions }
        : {}),
      storage_bucket: bucket,
      storage_key: storageKey,
      file_size_bytes: fileSizeBytes,
      content_hash: c.content_hash != null ? String(c.content_hash) : null,
      width_px: Number.isFinite(widthPx) ? widthPx : null,
      height_px: Number.isFinite(heightPx) ? heightPx : null,
      crop_rect_px: cropRectPx,
      padding_px: Number.isFinite(paddingPx) ? paddingPx : null,
      crop_long_edge_px: Number.isFinite(cropLongEdgePx)
        ? cropLongEdgePx
        : null,
      deskew_angle_deg: Number.isFinite(deskewAngle) ? deskewAngle : null,
      ...(includesManualCrops
        ? { region_source: c.region_source === "manual" ? "manual" : "vlm" }
        : {}),
      updated_at: new Date().toISOString(),
    });
  }

  // 한 배치 안에 같은 problem_number 가 두 번 있으면 Postgres upsert 가
  // "ON CONFLICT DO UPDATE command cannot affect row a second time" 로
  // 통째로 실패한다 (예: 개념원리 특강 01 이 필수 01 과 충돌). 원인을 알 수
  // 있도록 여기서 중복 번호를 찾아 명확한 오류로 돌려준다.
  {
    const seen = new Set();
    const dup = new Set();
    for (const row of rows) {
      const key = row.problem_number;
      if (seen.has(key)) dup.add(key);
      seen.add(key);
    }
    if (dup.size > 0) {
      sendJson(res, 400, {
        ok: false,
        error: "duplicate_problem_numbers_in_batch",
        duplicates: [...dup],
        hint:
          "같은 번호의 문항이 한 범위(sub_key/sub_index)에 두 번 담겼습니다. " +
          "특강 예제 오인식 등 크롭 결과를 확인하세요.",
        uploaded_keys: uploadedKeys,
      });
      return;
    }
  }

  // sub_key/raw_page/display_page/section 은 개념원리(wonri) 단일 패스가
  // 카테고리(sub_key)별 후속 작업(필수유형 본문 정답·풀이 추출, Stage 시드)
  // 에서 행을 다시 분류하는 데 필요하다.
  const returnColumns =
    "id, storage_key, problem_number, sub_key, sub_index, raw_page, display_page, section";

  // 사람이 추가하거나 고친 크롭은 AI 재분석 결과로 덮지 않는다. 그 번호의 AI 행은
  // 빼고, 앱이 범위 안 번호를 모두 알 수 있게 수동 행을 결과에 함께 돌려준다.
  let manualRows = [];
  const aiNumbers = rows
    .filter((row) => row.region_source !== "manual")
    .map((row) => row.problem_number);
  if (aiNumbers.length > 0) {
    const { data: manualData, error: manualErr } = await supa
      .from("textbook_problem_crops")
      .select(returnColumns)
      .eq("academy_id", academyId)
      .eq("book_id", bookId)
      .eq("grade_label", gradeLabel)
      .eq("big_order", bigOrder)
      .eq("mid_order", midOrder)
      .eq("sub_key", subKeyRaw)
      .eq("sub_index", subIndex)
      .eq("region_source", "manual")
      .in("problem_number", aiNumbers);
    if (manualErr && !isMissingRegionSourceColumn(manualErr)) {
      sendJson(res, 500, {
        ok: false,
        error: `manual_crop_fetch_failed: ${manualErr.message || manualErr}`,
        uploaded_keys: uploadedKeys,
      });
      return;
    }
    manualRows = manualErr ? [] : manualData || [];
  }
  const { rows: upsertRows, skippedNumbers: manualKeptNumbers } =
    dropRowsCoveredByManualCrops(
      rows,
      manualRows.map((row) => row.problem_number),
    );

  let data = [];
  if (upsertRows.length > 0) {
    const { data: upserted, error } = await supa
      .from("textbook_problem_crops")
      .upsert(upsertRows, {
      onConflict:
          "academy_id,book_id,grade_label,big_order,mid_order,sub_key,sub_index,problem_number",
    })
      .select(returnColumns);
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `db_upsert_failed: ${error.message || error}`,
      uploaded_keys: uploadedKeys,
    });
    return;
  }
    data = upserted || [];
  }
  const keptManualRows = manualRows.filter((row) =>
    manualKeptNumbers.includes(String(row.problem_number || "").trim()),
  );

  sendJson(res, 200, {
    ok: true,
    upserted: data.length,
    bucket,
    rows: [...data, ...keptManualRows],
    manual_kept: keptManualRows.length,
    manual_kept_numbers: manualKeptNumbers,
  });
}

async function handleTextbookCropsSyncScope(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();
  const bigOrder = Number.parseInt(String(body?.big_order ?? ""), 10);
  const midOrder = Number.parseInt(String(body?.mid_order ?? ""), 10);
  const subKey = String(body?.sub_key || "")
    .trim()
    .toUpperCase();
  const subIndexParsed = Number.parseInt(String(body?.sub_index ?? ""), 10);
  const subIndex =
    Number.isFinite(subIndexParsed) && subIndexParsed > 0 ? subIndexParsed : 0;
  const rawPages = [
    ...new Set(
      (Array.isArray(body?.raw_pages) ? body.raw_pages : [])
        .map((value) => Number.parseInt(String(value), 10))
        .filter((value) => Number.isFinite(value) && value > 0),
    ),
  ];
  const keepNumbers = new Set(
    (Array.isArray(body?.keep_problem_numbers) ? body.keep_problem_numbers : [])
      .map((value) => String(value || "").trim())
      .filter(Boolean),
  );
  if (
    !academyId ||
    !bookId ||
    !gradeLabel ||
    !Number.isFinite(bigOrder) ||
    !Number.isFinite(midOrder) ||
    !TEXTBOOK_CROP_SUB_KEYS.includes(subKey) ||
    rawPages.length === 0 ||
    rawPages.length > 120
  ) {
    sendJson(res, 400, { ok: false, error: "invalid_crop_sync_scope" });
    return;
  }

  const fetchScopeCrops = (columns) =>
    supa
      .from("textbook_problem_crops")
      .select(columns)
      .eq("academy_id", academyId)
      .eq("book_id", bookId)
      .eq("grade_label", gradeLabel)
      .eq("big_order", bigOrder)
      .eq("mid_order", midOrder)
      .eq("sub_key", subKey)
      .eq("sub_index", subIndex)
      .in("raw_page", rawPages);
  let { data: existing, error: fetchError } = await fetchScopeCrops(
    "id,problem_number,pb_question_uid,region_source",
  );
  if (fetchError && isMissingRegionSourceColumn(fetchError)) {
    ({ data: existing, error: fetchError } = await fetchScopeCrops(
      "id,problem_number,pb_question_uid",
    ));
  }
  if (fetchError) {
    sendJson(res, 500, {
      ok: false,
      error: `crop_sync_fetch_failed: ${fetchError.message || fetchError}`,
    });
    return;
  }
  const stale = (existing || []).filter(
    (row) => !keepNumbers.has(String(row?.problem_number || "").trim()),
  );
  // crop 을 지우면 정답·해설 좌표·문항 연결이 연쇄 삭제된다. 문제은행 문항이
  // 걸렸거나 사람이 고친 자료가 있는 crop 은 남기고, 어떤 번호가 왜 남았는지
  // 알려줘야 사람이 정리할 수 있다. 표시를 확인하지 못하면 아무것도 지우지 않는다.
  let markers;
  try {
    markers = await fetchManualMarkers({
      supa,
      cropIds: stale.map((row) => row.id),
    });
  } catch (e) {
    sendJson(res, 500, {
      ok: false,
      error: `crop_sync_guard_failed: ${e?.message || e}`,
    });
    return;
  }
  const {
    deletable,
    kept,
    questionNumbers: protectedNumbers,
    manualNumbers,
  } = partitionStaleCrops(stale, markers);
  if (deletable.length > 0) {
    const { error: deleteError } = await supa
      .from("textbook_problem_crops")
      .delete()
      .eq("academy_id", academyId)
      .in(
        "id",
        deletable.map((row) => row.id),
      );
    if (deleteError) {
      sendJson(res, 500, {
        ok: false,
        error: `crop_sync_delete_failed: ${deleteError.message || deleteError}`,
      });
      return;
    }
  }
  sendJson(res, 200, {
    ok: true,
    deleted: deletable.length,
    protected: protectedNumbers.length,
    protected_numbers: protectedNumbers,
    manual_protected: manualNumbers.length,
    manual_protected_numbers: manualNumbers,
    protected_reasons: Object.fromEntries(
      kept.map((row) => [row.problemNumber, row.reasons]),
    ),
  });
}

// expected_numbers can be either ["0001","12"] or
// [{problem_number:"0001", corner:"필수 문제", page:107}, ...].
//
// 개념+유형은 코너(필수 문제 / 쏙쏙 / 한번 더 연습 / 탄탄 / 쓱쓱)마다 번호가
// 1번부터 다시 시작하고 답지도 코너별 박스로 인쇄된다. 번호 문자열만 넘기면
// 같은 "1" 이 어느 박스의 1번인지 모델도, 결과를 받는 앱도 고를 수 없으므로
// 코너 이름과 본문 페이지를 프롬프트까지 그대로 들고 간다.
//
// `position` 은 앱이 보낸 배열에서의 위치다. 아래에서 번호가 빈 항목을
// 걸러내므로 이 값을 붙여 두지 않으면 결과에 실어 보내는 expected_index 가
// 앱의 목록과 어긋난다.
function parseTextbookExpectedEntries(input) {
  const raw = Array.isArray(input) ? input : [];
  return raw
    .map((v, position) => {
      if (v == null) return null;
      if (typeof v === "string") {
        return { number: v.trim(), corner: "", page: 0, position };
      }
      if (typeof v !== "object") return null;
      const page = Number.parseInt(
        String(v.page ?? v.display_page ?? v.body_page ?? ""),
        10,
      );
      return {
        number: String(v.problem_number || v.number || "").trim(),
        corner: String(v.corner || v.item_name || "").trim(),
        // 답지 묶음 머리에 인쇄된 이름("여러 가지 사각형"). 한 지면에 같은
        // 코너 배지의 묶음이 여러 개 서면 쪽 배지보다 이 이름이 훨씬 크고
        // 읽기 쉬워서, 모델이 옆 묶음을 집는 사고를 막아 준다.
        title: String(v.title || v.block_title || "")
          .trim()
          .slice(0, 60),
        page: Number.isFinite(page) && page > 0 ? page : 0,
        // 같은 번호·코너 후보 중 해설 차례상 다음 문항(앱이 짚는다).
        frontier: v.frontier === true,
        position,
      };
    })
    .filter((e) => e && e.number.length > 0);
}

// 이미 다 읽은 답지·해설 블록의 배지("p.10~11"). 앱이 같은 지면을 다음 블록
// 창으로 다시 물을 때 함께 보낸다. 안 보내면 모델이 지면 맨 위 블록만 되풀이해
// 읽어 올린다.
function parseTextbookSkipBadges(input) {
  const raw = Array.isArray(input) ? input : [];
  return raw
    .map((v) => String(v ?? "").trim())
    .filter((v) => v.length > 0 && v.length <= 40)
    .slice(0, 40);
}

async function handleTextbookVlmExtractAnswers(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, {
      ok: false,
      error: "gemini_api_key_missing",
      hint: "Set GEMINI_API_KEY or GOOGLE_API_KEY in the gateway env.",
    });
    return;
  }

  const imageBase64 = String(body?.image_base64 || "").trim();
  if (!imageBase64) {
    sendJson(res, 400, { ok: false, error: "missing_image_base64" });
    return;
  }
  const mimeType = String(body?.mime_type || "image/png").trim();
  if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_mime_type: ${mimeType}`,
      allowed: Array.from(TEXTBOOK_VLM_VALID_MIMES),
    });
    return;
  }

  const rawPage = Number.parseInt(String(body?.raw_page ?? ""), 10);
  if (!Number.isFinite(rawPage) || rawPage <= 0) {
    sendJson(res, 400, { ok: false, error: "invalid_raw_page" });
    return;
  }

  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();

  const expectedEntries = parseTextbookExpectedEntries(body?.expected_numbers);
  const expectedNumbers = expectedEntries.map((e) => e.number);
  const skipBadges = parseTextbookSkipBadges(body?.skip_badges);
  const series = String(body?.series || "")
    .trim()
    .toLowerCase();

  const displayPage = rawPage;
  const pageOffset = 0;
  const offsetFound = false;

  // 고쟁이 워크북 답지는 한 지면에 "중단원 TEST" 묶음이 일곱 개까지 서고 쪽
  // 배지(174~177 / 178~181 / 182~185)가 서로 붙어 있다. 실지면 2-2 답지 6쪽에서
  // 모델은 절반쯤 옆 묶음을 골랐고(178~181 을 찾다가 182~185 의 24개를 올림),
  // 출처 대조가 그 24개를 전부 버려 0건이 되었다. 프롬프트로 이름·문항 수를
  // 알려줘도 흔들리므로, 모델이 스스로 밝힌 잘못된 배지를 건너뛸 목록에 넣고
  // 같은 지면을 다시 묻는다. 지어낸 좌표를 저장하는 길은 열지 않는다.
  const retryBadges = [];
  let result;
  let normalized;
  for (let attempt = 0; attempt < 3; attempt += 1) {
  try {
    result = await extractAnswersOnPage({
      imageBase64,
      mimeType,
      rawPage,
      displayPage,
      pageOffset,
      expectedNumbers,
        expectedEntries,
        skipBadges: [...skipBadges, ...retryBadges],
        series,
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
        timeoutMs: TEXTBOOK_ANSWER_VLM_TIMEOUT_MS,
        maxRetries: TEXTBOOK_ANSWER_VLM_MAX_RETRIES,
    });
  } catch (err) {
    sendJson(res, 502, {
      ok: false,
        error: "vlm_answer_failed",
      message: compact(err?.message || err),
    });
    return;
  }
    normalized = normalizeAnswerResult(result.parsedJson, {
    expectedNumbers,
      expectedEntries,
      series,
      rawPage,
      displayPage,
    });
    if (normalized.items.length > 0) break;
    const wrong = wrongBadgeLabels(result.parsedJson, expectedEntries);
    if (series !== "gojaengi" || wrong.length === 0) break;
    // 같은 배지를 또 골라도 한 번 더 물어본다. 건너뛸 목록은 그대로 두고
    // 다시 굴리는 것만으로 제 묶음으로 넘어가는 경우가 있다.
    for (const label of wrong) {
      if (!retryBadges.includes(label)) retryBadges.push(label);
    }
    console.log(
      `[answers-retry] page=${rawPage} skip=[${retryBadges.join(" ")}]`,
    );
  }
  logVlmUsage("answers", result.usageMetadata, {
    page: rawPage,
    expected: expectedEntries.length,
    items: normalized.items.length,
    elapsed: `${result.elapsedMs}ms`,
  });
  // 개념+유형·수력충전은 코너·배지 삼중 대조라 한 건이라도 비면 원인 추적이
  // 필요하다.
  if (
    ANSWER_BADGE_SERIES.has(series) &&
    normalized.items.length < expectedEntries.length
  ) {
    const want = expectedEntries
      .map((e) => `${e.number}@${e.corner || "-"}/P.${e.page || "-"}`)
      .join(" ");
    const got = (
      Array.isArray(result.parsedJson?.items) ? result.parsedJson.items : []
    )
      .map(
        (it) =>
          `${it?.problem_number}@${it?.source_corner || "-"}/P.${
            it?.source_page || "-"
          }`,
      )
      .join(" ");
    console.log(
      `[answers-gap] page=${rawPage} want=[${want}] raw=[${got}] ` +
        `notes="${String(result.parsedJson?.notes || "").slice(0, 300)}"`,
    );
  }
  sendJson(res, 200, {
    ok: true,
    raw_page: rawPage,
    display_page: displayPage,
    page_offset: pageOffset,
    page_offset_found: offsetFound,
    items: normalized.items,
    notes: normalized.notes,
    model: TEXTBOOK_VLM_MODEL,
    elapsed_ms: result.elapsedMs,
    usage: result.usageMetadata || null,
    finish_reason: result.finishReason || "",
  });
}

// 수력충전 빠른 정답 지면을 소단원 머리 + 번호/정답 순서로 읽는다.
// 모델은 OCR만 하고 실제 본문 크롭과의 대응은 소단원별 기대 문항을 가진 앱이 한다.
async function handleTextbookVlmExtractAnswerLayout(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, { ok: false, error: "gemini_api_key_missing" });
    return;
  }
  const imageBase64 = String(body?.image_base64 || "").trim();
  if (!imageBase64) {
    sendJson(res, 400, { ok: false, error: "missing_image_base64" });
    return;
  }
  const mimeType = String(body?.mime_type || "image/png").trim();
  if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
    sendJson(res, 400, { ok: false, error: `invalid_mime_type: ${mimeType}` });
    return;
  }
  const rawPage = Number.parseInt(String(body?.raw_page ?? ""), 10);
  if (!Number.isFinite(rawPage) || rawPage <= 0) {
    sendJson(res, 400, { ok: false, error: "invalid_raw_page" });
    return;
  }

  let result;
  try {
    result = await extractAnswerLayoutOnPage({
      imageBase64,
      mimeType,
      rawPage,
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_ANSWER_VLM_TIMEOUT_MS,
      maxRetries: TEXTBOOK_ANSWER_VLM_MAX_RETRIES,
    });
  } catch (err) {
    sendJson(res, 502, {
      ok: false,
      error: "vlm_answer_layout_failed",
      message: compact(err?.message || err),
    });
    return;
  }

  const normalized = normalizeAnswerLayoutResult(result.parsedJson);
  logVlmUsage("answer_layout", result.usageMetadata, {
    page: rawPage,
    px: pngPixelSize(imageBase64),
    entries: normalized.entries.length,
    finish: result.finishReason || "",
  });
  // 한 단만 읽고 왔으면 나머지 단을 잘라 다시 물어본다. 그냥 두면 그 단에
  // 실린 소단원은 머리조차 못 만나 정답이 통째로 빈 채로 넘어간다.
  const missingHalf = answerLayoutMissingHalf(normalized.entries);
  if (missingHalf) {
    try {
      const repaired = await readAnswerLayoutHalf({
        imageBase64,
        rawPage,
        half: missingHalf,
        apiKey,
      });
      const merged = mergeAnswerLayoutHalf(
        normalized.entries,
        remapAnswerLayoutHalf(repaired?.entries ?? [], missingHalf),
        missingHalf,
      );
      console.log(
        `[answer-layout] page=${rawPage} ${missingHalf} 단 재판독: ` +
          `${normalized.entries.length} → ${merged.length}`,
      );
      normalized.entries = merged;
      // 왼쪽 단을 되찾았다면 지면은 그 단의 머리에서 시작한 것이다.
      if (missingHalf === "left" && repaired) {
        normalized.leading_continuation = repaired.leading_continuation;
      }
    } catch (err) {
      console.warn(
        `[answer-layout] page=${rawPage} ${missingHalf} 단 재판독 실패:`,
        compact(err?.message || err),
      );
    }
  }
  dumpTextbookDetectInput({
    imageBase64,
    rawPage,
    gradeLabel: "answer_layout",
    result,
    normalized,
  });
  sendJson(res, 200, {
    ok: true,
    raw_page: rawPage,
    leading_continuation: normalized.leading_continuation,
    entries: normalized.entries,
    model: TEXTBOOK_VLM_MODEL,
    finish_reason: result.finishReason || "",
  });
}

// 지면을 반으로 잘라 그 단만 다시 읽는다. 요소 수가 절반이라 응답도 빠르고,
// 애초에 한 단밖에 없으니 모델이 단을 건너뛸 수가 없다.
async function readAnswerLayoutHalf({ imageBase64, rawPage, half, apiKey }) {
  const buf = Buffer.from(imageBase64, "base64");
  const meta = await sharp(buf).metadata();
  const splitPx = Math.round((meta.width || 0) / 2);
  if (!splitPx) return null;
  const cropped = await sharp(buf)
    .extract({
      left: half === "left" ? 0 : splitPx,
      top: 0,
      width: half === "left" ? splitPx : meta.width - splitPx,
      height: meta.height,
    })
    .png()
    .toBuffer();
  // 원래 한 단만 쓰는 지면이면 나머지 반쪽은 백지다. 물어봐야 1분만 버린다.
  const stats = await sharp(cropped).stats();
  const mean =
    stats.channels.reduce((sum, ch) => sum + ch.mean, 0) /
    Math.max(1, stats.channels.length);
  if (mean > 250) return null;
  const result = await extractAnswerLayoutOnPage({
    imageBase64: cropped.toString("base64"),
    mimeType: "image/png",
    rawPage,
    model: TEXTBOOK_VLM_MODEL,
    apiKey,
    timeoutMs: TEXTBOOK_ANSWER_VLM_TIMEOUT_MS,
    maxRetries: TEXTBOOK_ANSWER_VLM_MAX_RETRIES,
  });
  const normalized = normalizeAnswerLayoutResult(result.parsedJson);
  logVlmUsage("answer_layout_half", result.usageMetadata, {
    page: rawPage,
    half,
    px: `${half === "left" ? splitPx : meta.width - splitPx}x${meta.height}`,
    entries: normalized.entries.length,
    finish: result.finishReason || "",
  });
  return normalized;
}

async function handleTextbookVlmDetectSolutionRefs(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, {
      ok: false,
      error: "gemini_api_key_missing",
      hint: "Set GEMINI_API_KEY or GOOGLE_API_KEY in the gateway env.",
    });
    return;
  }

  const imageBase64 = String(body?.image_base64 || "").trim();
  if (!imageBase64) {
    sendJson(res, 400, { ok: false, error: "missing_image_base64" });
    return;
  }
  const mimeType = String(body?.mime_type || "image/png").trim();
  if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_mime_type: ${mimeType}`,
      allowed: Array.from(TEXTBOOK_VLM_VALID_MIMES),
    });
    return;
  }

  const rawPage = Number.parseInt(String(body?.raw_page ?? ""), 10);
  if (!Number.isFinite(rawPage) || rawPage <= 0) {
    sendJson(res, 400, { ok: false, error: "invalid_raw_page" });
    return;
  }

  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();

  // 답지와 같은 이유로 개념+유형은 코너·본문 페이지까지 들고 간다.
  const expectedEntries = parseTextbookExpectedEntries(body?.expected_numbers);
  const expectedNumbers = expectedEntries.map((e) => e.number);
  const skipBadges = parseTextbookSkipBadges(body?.skip_badges);
  const series = String(body?.series || "")
    .trim()
    .toLowerCase();

  const displayPage = rawPage;
  const pageOffset = 0;
  const offsetFound = false;

  let result;
  try {
    result = await detectSolutionRefsOnPage({
      imageBase64,
      mimeType,
      rawPage,
      displayPage,
      pageOffset,
      expectedNumbers,
      expectedEntries,
      skipBadges,
      series,
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_ANSWER_VLM_TIMEOUT_MS,
      maxRetries: TEXTBOOK_ANSWER_VLM_MAX_RETRIES,
    });
  } catch (err) {
    sendJson(res, 502, {
      ok: false,
      error: "vlm_solref_failed",
      message: compact(err?.message || err),
    });
    return;
  }

  const normalized = normalizeSolutionRefsResult(result.parsedJson, {
    expectedNumbers,
    expectedEntries,
    series,
    // 배지 없는 이어지는 지면에서 모델이 꼬리말 쪽번호를 출처로 적는 것을
    // 걸러내려면, 지금 물어본 지면 번호를 알려 줘야 한다.
    rawPage,
    displayPage,
  });
  logVlmUsage("solution_refs", result.usageMetadata, {
    page: rawPage,
    expected: expectedEntries.length,
    items: normalized.items.length,
    elapsed: `${result.elapsedMs}ms`,
  });
  // 답지와 같은 이유로, 한 건이라도 비면 어느 번호가 어느 배지에서 새는지
  // 남겨야 추적이 된다. 해설은 재훑기가 여러 번 도니 더 필요하다.
  if (
    ANSWER_BADGE_SERIES.has(series) &&
    normalized.items.length < expectedEntries.length
  ) {
    const want = expectedEntries
      .map((e) => `${e.number}@${e.corner || "-"}/P.${e.page || "-"}`)
      .join(" ");
    const got = (
      Array.isArray(result.parsedJson?.items) ? result.parsedJson.items : []
    )
      .map(
        (it) =>
          `${it?.problem_number}@${it?.source_corner || "-"}/P.${
            it?.source_page || "-"
          }#n${JSON.stringify(it?.number_region ?? null)}c${JSON.stringify(
            it?.content_region ?? null,
          )}`,
      )
      .join(" ");
    console.log(
      `[solrefs-gap] page=${rawPage} want=[${want}] raw=[${got}] ` +
        `notes="${String(result.parsedJson?.notes || "").slice(0, 300)}"`,
    );
  }
  sendJson(res, 200, {
    ok: true,
    raw_page: rawPage,
    display_page: displayPage,
    page_offset: pageOffset,
    page_offset_found: offsetFound,
    items: normalized.items,
    notes: normalized.notes,
    model: TEXTBOOK_VLM_MODEL,
    elapsed_ms: result.elapsedMs,
    usage: result.usageMetadata || null,
    finish_reason: result.finishReason || "",
  });
}

// 해설 지면에 실려 있는 소단원 블록 머리 목록만 먼저 읽는다 (Stage 3 준비).
//
// 이어지는 지면에는 블록 머리가 안 찍히기 때문에, 문항을 바로 물으면 모델이
// 그 지면에 실제로 있는 다른 소단원 풀이를 번호만 맞춰 돌려준다. 지면마다
// 블록 목록을 먼저 확정해 두면 어느 블록을 어느 지면에서 물을지 정해진다.
async function handleTextbookVlmDetectSolutionBlocks(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, { ok: false, error: "gemini_api_key_missing" });
    return;
  }
  const imageBase64 = String(body?.image_base64 || "").trim();
  if (!imageBase64) {
    sendJson(res, 400, { ok: false, error: "missing_image_base64" });
    return;
  }
  const mimeType = String(body?.mime_type || "image/png").trim();
  if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
    sendJson(res, 400, { ok: false, error: `invalid_mime_type: ${mimeType}` });
    return;
  }
  const rawPage = Number.parseInt(String(body?.raw_page ?? ""), 10);
  if (!Number.isFinite(rawPage) || rawPage <= 0) {
    sendJson(res, 400, { ok: false, error: "invalid_raw_page" });
    return;
  }

  let result;
  try {
    result = await detectSolutionBlocksOnPage({
      imageBase64,
      mimeType,
      rawPage,
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_ANSWER_VLM_TIMEOUT_MS,
      maxRetries: TEXTBOOK_ANSWER_VLM_MAX_RETRIES,
    });
  } catch (err) {
    sendJson(res, 502, {
      ok: false,
      error: "vlm_solblocks_failed",
      message: compact(err?.message || err),
    });
    return;
  }

  let normalized = normalizeSolutionBlocksResult(result.parsedJson);
  // 머리 없는 이어짐 지면에서 모델이 "블록 없음"을 "문항 없음"으로 오해해
  // numbers=[]를 내는 경우가 있다. 실제 p.38(15~26), p.44(10~22)가 통째로
  // 빠졌다. 번호만 묻는 단순 프롬프트로 즉시 한 번 보완한다.
  if (normalized.numbers.length === 0) {
    console.warn(
      `[solution-blocks] p${rawPage} 전체 판독에 번호 없음. 원문: ` +
        JSON.stringify(result.parsedJson).slice(0, 700),
    );
    try {
      const fallback = await detectSolutionBlocksOnPage({
        imageBase64,
        mimeType,
        rawPage,
        model: TEXTBOOK_VLM_MODEL,
        apiKey,
        timeoutMs: TEXTBOOK_ANSWER_VLM_TIMEOUT_MS,
        maxRetries: TEXTBOOK_ANSWER_VLM_MAX_RETRIES,
        numbersOnly: true,
      });
      // 번호만 다시 읽은 결과에는 머리가 없다. 처음 읽은 머리를 합쳐야 그 지면의
      // 블록 경계가 남는다(해설 p.36: 머리 2개가 사라져 단원 마무리 평가 16문항을 통째로 놓쳤다).
      const mainJson =
        result.parsedJson && typeof result.parsedJson === "object" ? result.parsedJson : {};
      let repaired = normalizeSolutionBlocksResult({
        ...(fallback.parsedJson || {}),
        blocks: mainJson.blocks,
        leading_continuation: mainJson.leading_continuation === true,
      });
      let repairedResult = fallback;
      // 머리가 없는데 번호가 되돌아가면(…15 다음 01) 머리를 놓친 판독이다. 전체 판독을 한 번 더 한다.
      const restarts = (seq) => {
        let prev = 0;
        for (const one of seq) {
          if (one.kind !== "number") continue;
          const value = Number.parseInt(String(one.text).replace(/\D+.*$/, ""), 10);
          if (!Number.isFinite(value)) continue;
          if (value <= prev) return true;
          prev = value;
        }
        return false;
      };
      if (repaired.blocks.length === 0 && restarts(repaired.sequence)) {
        const again = await detectSolutionBlocksOnPage({
          imageBase64,
          mimeType,
          rawPage,
          model: TEXTBOOK_VLM_MODEL,
          apiKey,
          timeoutMs: TEXTBOOK_ANSWER_VLM_TIMEOUT_MS,
          maxRetries: TEXTBOOK_ANSWER_VLM_MAX_RETRIES,
        });
        const full = normalizeSolutionBlocksResult(again.parsedJson);
        if (full.numbers.length > 0) {
          repaired = full;
          repairedResult = again;
        } else if (full.blocks.length > 0) {
          repaired = normalizeSolutionBlocksResult({
            ...(fallback.parsedJson || {}),
            blocks: again.parsedJson?.blocks,
            leading_continuation: again.parsedJson?.leading_continuation === true,
          });
        }
      }
      if (repaired.numbers.length > 0) {
        normalized = repaired;
        result = repairedResult;
      }
    } catch (err) {
      console.warn(
        `[solution-blocks] number-only fallback failed page=${rawPage}:`,
        compact(err?.message || err),
      );
    }
  }
  logVlmUsage("solution_blocks", result.usageMetadata, {
    page: rawPage,
    px: pngPixelSize(imageBase64),
    blocks: normalized.blocks.length,
    numbers: normalized.numbers.length,
  });
  // 앱이 좌표를 붙이는 근거는 이 "차례"뿐이다. 번호가 튕길 때 이유를 지면에서
  // 바로 읽을 수 있게, 머리와 번호를 읽은 순서대로 한 줄로 남긴다.
  console.log(
    `[solution-blocks] p${rawPage} 이어짐=${normalized.leading_continuation} ` +
      `머리=${normalized.blocks.length} 번호=${normalized.numbers.length} 차례: ` +
      normalized.sequence
        .map((one) =>
          one.kind === "header"
            ? `[머리 ${compact(one.title).slice(0, 24)} p.${one.page_start}~${one.page_end}]`
            : `${one.text}${one.column ? "(단" + one.column + ")" : ""}`,
        )
        .join(" "),
  );
  sendJson(res, 200, {
    ok: true,
    raw_page: rawPage,
    leading_continuation: normalized.leading_continuation,
    blocks: normalized.blocks,
    numbers: normalized.numbers,
    sequence: normalized.sequence,
    model: TEXTBOOK_VLM_MODEL,
  });
}

// ---------------------------------------------------------------------------
// textbook_problem_answers batch upsert (Stage 2 sidecar)
// ---------------------------------------------------------------------------
//
// Body shape:
// {
//   academy_id, book_id (optional, for log),
//   answers: [
//     {
//       crop_id,                   // required — FK to textbook_problem_crops.id
//       answer_kind: 'objective'|'subjective'|'image',
//       answer_text,               // "①" or 1D LaTeX
//       answer_latex_2d,           // optional 2D render LaTeX
//       answer_image_png_base64,    // optional when answer_kind='image'
//       answer_image_region_1k,     // optional bbox of the image answer
//       answer_source: 'vlm'|'manual',
//       raw_page, display_page,    // where in 답지 PDF this answer was found
//       bbox_1k,                   // optional
//       note,                      // optional (e.g. VLM confidence)
//     },
//     ...
//   ]
// }

const MAX_ANSWER_BATCH = 300;
const MAX_ANSWER_IMAGE_BYTES = 10 * 1024 * 1024;
const TEXTBOOK_ANSWER_IMAGE_BUCKET = "textbook-answer-images";
const TEXTBOOK_ANSWER_IMAGE_MARKER_RE =
  /(?:\[\s*image\s*\]|\(\s*image\s*\)|\[그림\])/i;

function normalizeTextbookAnswerValue(input) {
  let out = String(input ?? "");
  for (let i = 0; i < 6; i += 1) {
    const next = out
      .replace(/\\(?:text|mathrm)\s*\{([^{}]*)\}/g, "$1")
      .replace(/\\textstyle\b/g, "")
      .replace(/\\displaystyle\b/g, "");
    if (next === out) break;
    out = next;
  }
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
  return out
    .replace(/\\(angle|triangle)(?=[A-Z])/g, "\\$1 ")
    .replace(/\(\s*image\s*\)/gi, "[image]")
    .replace(/\[\s*image\s*\]/gi, "[image]")
    .replace(/\s+/g, " ")
    .trim();
}

// 번호 정규화 규칙은 답지·해설·문제은행 추출과 한 곳에서 공유한다.
function textbookProblemNumberKey(value) {
  return normalizeProblemNumberKey(value);
}

function parseTextbookAnswerPartsFromText(value) {
  const text = String(value || "")
    .replace(/\s+/g, " ")
    .trim();
  if (!text) return [];
  const matches = [...text.matchAll(/\((\d{1,2})\)\s*/g)];
  if (matches.length < 2) return [];
  const parts = [];
  for (let i = 0; i < matches.length; i += 1) {
    const match = matches[i];
    const sub = String(match[1] || "").trim();
    const start = match.index + match[0].length;
    const end = i + 1 < matches.length ? matches[i + 1].index : text.length;
    const partValue = text.slice(start, end).trim();
    if (sub && partValue) {
      parts.push({ sub, value: partValue });
    }
  }
  return parts.length >= 2 ? parts : [];
}

function buildPbAnswerPatchFromSidecar(question, answer) {
  const kindRaw = String(answer?.answer_kind || "")
    .trim()
    .toLowerCase();
  const rawText = normalizeTextbookAnswerValue(answer?.answer_text);
  const rawLatex = normalizeTextbookAnswerValue(answer?.answer_latex_2d);
  const text = rawText || rawLatex;
  const kind =
    kindRaw === "image" ||
    TEXTBOOK_ANSWER_IMAGE_MARKER_RE.test(`${rawText} ${rawLatex}`)
      ? "image"
      : kindRaw;
  const meta =
    question?.meta && typeof question.meta === "object"
      ? { ...question.meta }
      : {};
  const choices = Array.isArray(question?.objective_choices)
    ? question.objective_choices
    : [];
  const canUseObjective =
    kind === "objective" &&
    choices.length > 0;

  let objectiveAnswerKey = canUseObjective ? text : "";
  let subjectiveAnswer = canUseObjective
    ? pbSubjectiveAnswerFromObjectiveChoiceText({
        ...question,
        objective_answer_key: objectiveAnswerKey,
      })
    : text;
  let answerAsset = null;

  if (kind === "image") {
    const marker = "[[PB_ANSWER_FIG_1]]";
    const withMarker = text
      ? text
          .replace(/\[\s*image\s*\]/gi, marker)
          .replace(/\(\s*image\s*\)/gi, marker)
          .replace(/\[그림\]/g, marker)
          .replace(/\[\[PB_ANSWER_FIG_[^\]]+\]\]/g, marker)
      : marker;
    subjectiveAnswer = withMarker.includes(marker)
      ? withMarker
      : `${withMarker} ${marker}`.trim();
    objectiveAnswerKey = "";
    const imagePath = String(answer?.answer_image_path || "").trim();
    if (imagePath) {
      answerAsset = {
        figure_index: 1,
        bucket:
          String(answer?.answer_image_bucket || "").trim() ||
          TEXTBOOK_ANSWER_IMAGE_BUCKET,
        path: imagePath,
        mime_type: "image/png",
        approved: true,
        source:
          String(answer?.answer_source || "").trim() || "textbook_answer_vlm",
        created_at:
          String(answer?.updated_at || "").trim() || new Date().toISOString(),
        ...(answer?.answer_image_width_px
          ? { width_px: answer.answer_image_width_px }
          : {}),
        ...(answer?.answer_image_height_px
          ? { height_px: answer.answer_image_height_px }
          : {}),
        ...(answer?.answer_image_size_bytes
          ? { size_bytes: answer.answer_image_size_bytes }
          : {}),
        ...(answer?.answer_image_content_hash
          ? { content_hash: answer.answer_image_content_hash }
          : {}),
      };
    }
  }

  meta.answer_key = subjectiveAnswer || objectiveAnswerKey || "";
  meta.objective_answer_key = objectiveAnswerKey;
  meta.subjective_answer = subjectiveAnswer;
  meta.allow_objective = canUseObjective;
  meta.allow_subjective = true;
  meta.answer_source = String(answer?.answer_source || "").trim() || "vlm";
  const parsedAnswerParts = parseTextbookAnswerPartsFromText(subjectiveAnswer);
  if (parsedAnswerParts.length > 0) {
    meta.answer_parts = parsedAnswerParts;
  } else {
    delete meta.answer_parts;
  }
  if (answerAsset) {
    meta.answer_figure_assets = [answerAsset];
    meta.answer_figure_layout =
      meta.answer_figure_layout && typeof meta.answer_figure_layout === "object"
        ? meta.answer_figure_layout
        : {
            version: 1,
            verticalAlign: "top",
            items: [
              {
                assetKey: "idx:1",
                widthEm: 10,
                verticalAlign: "top",
                topOffsetEm: 0.55,
              },
            ],
          };
  }
  meta.vlm = {
    ...(meta.vlm && typeof meta.vlm === "object" ? meta.vlm : {}),
    answer_sidecar: {
      kind,
      source: meta.answer_source,
      raw_page: answer?.raw_page ?? null,
      display_page: answer?.display_page ?? null,
      updated_at: String(answer?.updated_at || "").trim(),
      has_image_asset: !!answerAsset,
    },
  };

  return {
    objective_answer_key: objectiveAnswerKey,
    subjective_answer: subjectiveAnswer,
    allow_objective: meta.allow_objective,
    allow_subjective: true,
    meta,
  };
}

async function syncTextbookAnswersToProblemBankScope({
  academyId,
  bookId,
  gradeLabel,
  scope,
}) {
  const scopeSubIndex = Number.isFinite(scope.sub_index) ? scope.sub_index : 0;
  // 런 행은 문서 위치를 알려주는 보조 정보로만 쓴다. 같은 키의 런이 덮어써지며
  // 문서와의 연결이 끊긴 경우가 많아(개념원리 문서의 1/3), 런만 믿으면 그
  // 문서들의 문항은 영구히 정답이 비어 있게 된다.
  const { data: runs, error: runErr } = await supa
    .from("textbook_pb_extract_runs")
    .select("pb_document_id,status")
    .eq("academy_id", academyId)
    .eq("book_id", bookId)
    .eq("grade_label", gradeLabel)
    .eq("big_order", scope.big_order)
    .eq("mid_order", scope.mid_order)
    .eq("sub_key", scope.sub_key)
    .eq("sub_index", scopeSubIndex);
  if (runErr)
    throw new Error(`sync_pb_run_fetch_failed: ${runErr.message || runErr}`);
  const runRows = Array.isArray(runs) ? runs : [];
  const documentIds = [
    ...new Set(
      runRows
        .map((row) => String(row?.pb_document_id || "").trim())
        .filter(Boolean),
    ),
  ];

  const { data: crops, error: cropErr } = await supa
    .from("textbook_problem_crops")
    .select("id,problem_number,is_set_header")
    .eq("academy_id", academyId)
    .eq("book_id", bookId)
    .eq("grade_label", gradeLabel)
    .eq("big_order", scope.big_order)
    .eq("mid_order", scope.mid_order)
    .eq("sub_key", scope.sub_key)
    .eq("sub_index", scopeSubIndex);
  if (cropErr)
    throw new Error(
      `sync_pb_crops_fetch_failed: ${cropErr.message || cropErr}`,
    );
  const cropRows = Array.isArray(crops) ? crops : [];
  const cropIds = cropRows
    .map((crop) => String(crop?.id || "").trim())
    .filter(Boolean);
  if (cropIds.length === 0) return { updated: 0, skipped: "missing_crops" };

  const { data: answers, error: answerErr } = await supa
    .from("textbook_problem_answers")
    .select(
      "crop_id,answer_kind,answer_text,answer_latex_2d,answer_source," +
        "answer_image_bucket,answer_image_path,answer_image_width_px," +
        "answer_image_height_px,answer_image_size_bytes,answer_image_content_hash," +
        "raw_page,display_page,updated_at",
    )
    .in("crop_id", cropIds);
  if (answerErr)
    throw new Error(
      `sync_pb_answers_fetch_failed: ${answerErr.message || answerErr}`,
    );
  const answerByCropId = new Map();
  for (const answer of answers || []) {
    const cropId = String(answer?.crop_id || "").trim();
    if (cropId) answerByCropId.set(cropId, answer);
  }
  if (answerByCropId.size === 0)
    return { updated: 0, skipped: "missing_answers" };

  // crop → 문항 정규 링크로 정확히 짝지운다. 문항 번호로 맞추면 번호가
  // 소단원마다 01부터 새로 시작하는 카테고리(필수유형·특강)에서 다른 소단원의
  // 정답이 들어갈 수 있고, 문서를 특정하지 못하면 아예 건너뛰게 된다.
  const answerByQuestionId = new Map();
  const linkedCropIds = new Set();
  for (const cropChunk of chunkArray(cropIds, 100)) {
    const { data: links, error: linkErr } = await supa
      .from("textbook_crop_question_links")
      .select("crop_id,pb_question_id")
      .eq("academy_id", academyId)
      .in("crop_id", cropChunk);
    if (linkErr)
      throw new Error(
        `sync_pb_links_fetch_failed: ${linkErr.message || linkErr}`,
      );
    for (const link of links || []) {
      const cropId = String(link?.crop_id || "").trim();
      const questionId = String(link?.pb_question_id || "").trim();
      const answer = answerByCropId.get(cropId);
      if (!cropId || !questionId || !answer) continue;
      answerByQuestionId.set(questionId, answer);
      linkedCropIds.add(cropId);
    }
  }

  // 링크가 없는 옛 데이터는 기존 방식(문서 안에서 번호 매칭)으로 보완한다.
  const answerByNumber = new Map();
  for (const crop of cropRows) {
    if (crop?.is_set_header === true) continue;
    const cropId = String(crop?.id || "").trim();
    if (linkedCropIds.has(cropId)) continue;
    const key = textbookProblemNumberKey(crop?.problem_number);
    const answer = answerByCropId.get(cropId);
    if (key && answer) answerByNumber.set(key, answer);
  }

  const questionRows = [];
  for (const idChunk of chunkArray([...answerByQuestionId.keys()], 100)) {
    const { data, error: linkedErr } = await supa
      .from("pb_questions")
    .select(
        "id,question_number,question_type,objective_choices,objective_answer_key," +
          "subjective_answer,allow_objective,allow_subjective,meta",
      )
      .eq("academy_id", academyId)
      .in("id", idChunk);
    if (linkedErr) {
      throw new Error(
        `sync_pb_questions_fetch_failed: ${linkedErr.message || linkedErr}`,
      );
    }
    questionRows.push(...(data || []));
  }
  if (answerByNumber.size > 0 && documentIds.length > 0) {
    const { data, error: questionErr } = await supa
      .from("pb_questions")
      .select(
        "id,question_number,question_type,objective_choices,objective_answer_key," +
          "subjective_answer,allow_objective,allow_subjective,meta",
      )
      .eq("academy_id", academyId)
      .in("document_id", documentIds);
  if (questionErr) {
      throw new Error(
        `sync_pb_questions_fetch_failed: ${questionErr.message || questionErr}`,
      );
    }
    questionRows.push(...(data || []));
  }
  if (questionRows.length === 0) {
    return { updated: 0, skipped: "missing_pb_questions", documentIds };
  }

  let updated = 0;
  const updatedQuestionIds = [];
  const seenQuestionIds = new Set();
  for (const question of questionRows) {
    const questionId = String(question?.id || "").trim();
    if (!questionId || seenQuestionIds.has(questionId)) continue;
    const numberKey = textbookProblemNumberKey(question?.question_number);
    const answer =
      answerByQuestionId.get(questionId) ??
      (numberKey ? answerByNumber.get(numberKey) : null);
    if (!answer) continue;
    seenQuestionIds.add(questionId);
    const patch = buildPbAnswerPatchFromSidecar(question, answer);
    const { error: updateErr } = await supa
      .from("pb_questions")
      .update(patch)
      .eq("id", questionId);
    if (updateErr) {
      throw new Error(
        `sync_pb_question_update_failed: ${updateErr.message || updateErr}`,
      );
    }
    updated += 1;
    updatedQuestionIds.push(questionId);
  }

  return {
    updated,
    updatedQuestionIds,
    documentId: documentIds[0],
    documentIds,
    linkedMatches: answerByQuestionId.size,
    status: leastFinishedTextbookRunStatus(runRows),
  };
}

/// 소단원별 런 여러 개를 하나의 상태로 합칠 때, 가장 덜 끝난 것을 남긴다.
/// 아직 대기 중인 소단원이 '완료' 뒤에 숨지 않게 하는 것이 목적이다.
function leastFinishedTextbookRunStatus(rows) {
  const rank = (status) => {
    switch (
      String(status || "")
        .trim()
        .toLowerCase()
    ) {
      case "":
        return 0;
      case "queued":
        return 1;
      case "extracting":
        return 2;
      case "failed":
        return 3;
      case "cancelled":
        return 4;
      case "review_required":
        return 5;
      case "completed":
        return 6;
      default:
        return 0;
    }
  };
  let best = null;
  for (const row of Array.isArray(rows) ? rows : []) {
    const status = String(row?.status || "").trim();
    if (best === null || rank(status) < rank(best)) best = status;
  }
  return best ?? "";
}

async function handleTextbookAnswersBatchUpsert(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  if (!academyId) {
    sendJson(res, 400, { ok: false, error: "missing_academy_id" });
    return;
  }
  const list = Array.isArray(body?.answers) ? body.answers : [];
  if (list.length === 0) {
    sendJson(res, 400, { ok: false, error: "empty_answers" });
    return;
  }
  if (list.length > MAX_ANSWER_BATCH) {
    sendJson(res, 413, {
      ok: false,
      error: "answer_batch_too_large",
      limit: MAX_ANSWER_BATCH,
      got: list.length,
    });
    return;
  }
  // 기존 시리즈 요청에는 새 컬럼을 전혀 보내지 않아, 앱/게이트웨이가
  // 마이그레이션보다 먼저 배포돼도 종전 정답 저장은 계속 동작하게 한다.
  // 한 배치에서 한 행이라도 구조화 필드를 쓰면 모든 행에 기본값을 실어
  // PostgREST bulk-upsert의 행별 컬럼 집합도 동일하게 유지한다.
  const includesStructuredSolutionFields = list.some(
    (answer) =>
      answer &&
      typeof answer === "object" &&
      (Object.prototype.hasOwnProperty.call(answer, "rubric_steps") ||
        Object.prototype.hasOwnProperty.call(answer, "solution_metadata")),
  );

  const rows = [];
  for (let i = 0; i < list.length; i += 1) {
    const a = list[i] || {};
    const cropId = String(a.crop_id || "").trim();
    if (!cropId) {
      sendJson(res, 400, {
        ok: false,
        error: `missing_crop_id_at_${i}`,
      });
      return;
    }
    let kindRaw = String(a.answer_kind || "")
      .trim()
      .toLowerCase();
    const normalizedAnswerText = normalizeTextbookAnswerValue(a.answer_text);
    const normalizedAnswerLatex2d = normalizeTextbookAnswerValue(
      a.answer_latex_2d,
    );
    if (
      kindRaw !== "objective" &&
      TEXTBOOK_ANSWER_IMAGE_MARKER_RE.test(
        `${normalizedAnswerText} ${normalizedAnswerLatex2d}`,
      )
    ) {
      kindRaw = "image";
    }
    if (!["objective", "subjective", "image"].includes(kindRaw)) {
      sendJson(res, 400, {
        ok: false,
        error: `invalid_answer_kind_at_${i}: ${kindRaw}`,
      });
      return;
    }
    const sourceRaw = String(a.answer_source || "vlm")
      .trim()
      .toLowerCase();
    if (!["vlm", "manual"].includes(sourceRaw)) {
      sendJson(res, 400, {
        ok: false,
        error: `invalid_answer_source_at_${i}: ${sourceRaw}`,
      });
      return;
    }
    const rawPage = Number.parseInt(String(a.raw_page ?? ""), 10);
    const displayPage = Number.parseInt(String(a.display_page ?? ""), 10);
    const bbox1k = parseIntArray(a.bbox_1k, 4);
    const imageRegion1k = parseIntArray(a.answer_image_region_1k, 4);
    const imageWidthPx = Number.parseInt(
      String(a.answer_image_width_px ?? ""),
      10,
    );
    const imageHeightPx = Number.parseInt(
      String(a.answer_image_height_px ?? ""),
      10,
    );
    const rubricSteps = [];
    for (const [stepIndex, rawStep] of (
      Array.isArray(a.rubric_steps) ? a.rubric_steps.slice(0, 30) : []
    ).entries()) {
      if (!rawStep || typeof rawStep !== "object") continue;
      const step = Number.parseInt(String(rawStep.step ?? ""), 10);
      const points =
        rawStep.points == null || String(rawStep.points).trim() === ""
          ? null
          : Number(rawStep.points);
      rubricSteps.push({
        step: Number.isFinite(step) && step > 0 ? step : stepIndex + 1,
        label: String(rawStep.label || "").trim().slice(0, 300),
        text: String(rawStep.text || "").trim().slice(0, 4000),
        points: Number.isFinite(points) ? points : null,
      });
    }
    const solutionMetadata =
      a.solution_metadata &&
      typeof a.solution_metadata === "object" &&
      !Array.isArray(a.solution_metadata)
        ? {
            solution_kind:
              String(a.solution_metadata.solution_kind || "") === "answer_only"
                ? "answer_only"
                : "full",
            item_role: String(a.solution_metadata.item_role || "")
              .trim()
              .slice(0, 100),
            total_points:
              a.solution_metadata.total_points == null ||
              String(a.solution_metadata.total_points).trim() === ""
                ? null
                : Number.isFinite(Number(a.solution_metadata.total_points))
                  ? Number(a.solution_metadata.total_points)
                  : null,
          }
        : {};
    let imageBucket = "";
    let imagePath = "";
    let imageSizeBytes = null;
    let imageHash = "";
    if (kindRaw === "image") {
      const imageBase64 =
        typeof a.answer_image_png_base64 === "string"
          ? a.answer_image_png_base64
          : "";
      const preUploadedPath =
        typeof a.answer_image_path === "string"
          ? a.answer_image_path.trim()
          : "";
      if (imageBase64) {
        let bytes;
        try {
          bytes = Buffer.from(imageBase64, "base64");
        } catch (e) {
          sendJson(res, 400, {
            ok: false,
            error: `invalid_answer_image_base64_at_${i}: ${e?.message || e}`,
          });
          return;
        }
        if (!bytes || bytes.length === 0) {
          sendJson(res, 400, {
            ok: false,
            error: `empty_answer_image_at_${i}`,
          });
          return;
        }
        if (bytes.length > MAX_ANSWER_IMAGE_BYTES) {
          sendJson(res, 413, {
            ok: false,
            error: `answer_image_too_large_at_${i}`,
            limit_bytes: MAX_ANSWER_IMAGE_BYTES,
            got_bytes: bytes.length,
          });
          return;
        }
        imageHash = createHash("sha256").update(bytes).digest("hex");
        imagePath = `academies/${academyId}/answers/${cropId}.png`;
        const uploaded = await storageUploadBytes({
          driver: DEFAULT_TEXTBOOK_DRIVER,
          bucket: TEXTBOOK_ANSWER_IMAGE_BUCKET,
          key: imagePath,
          contentType: "image/png",
          bytes,
        });
        if (!uploaded.ok) {
          sendJson(res, 502, {
            ok: false,
            error: `answer_image_upload_failed_at_${i}`,
            detail: uploaded.error,
          });
          return;
        }
        imageBucket = TEXTBOOK_ANSWER_IMAGE_BUCKET;
        imageSizeBytes = bytes.length;
      } else if (preUploadedPath) {
        imageBucket =
          typeof a.answer_image_bucket === "string"
            ? a.answer_image_bucket.trim()
            : TEXTBOOK_ANSWER_IMAGE_BUCKET;
        imagePath = preUploadedPath;
      }
    }

    const nowIso = new Date().toISOString();
    const row = {
      crop_id: cropId,
      academy_id: academyId,
      answer_kind: kindRaw,
      answer_text: a.answer_text != null ? normalizedAnswerText : null,
      answer_latex_2d:
        a.answer_latex_2d != null ? normalizedAnswerLatex2d : null,
      answer_source: sourceRaw,
      raw_page: Number.isFinite(rawPage) ? rawPage : null,
      display_page: Number.isFinite(displayPage) ? displayPage : null,
      bbox_1k: bbox1k,
      answer_image_bucket: imageBucket,
      answer_image_path: imagePath,
      answer_image_region_1k: imageRegion1k,
      answer_image_width_px: Number.isFinite(imageWidthPx)
        ? imageWidthPx
        : null,
      answer_image_height_px: Number.isFinite(imageHeightPx)
        ? imageHeightPx
        : null,
      answer_image_size_bytes: imageSizeBytes,
      answer_image_content_hash: imageHash,
      note: a.note != null ? String(a.note) : null,
      ...(includesStructuredSolutionFields
        ? {
            rubric_steps: rubricSteps,
            solution_metadata: solutionMetadata,
          }
        : {}),
    };
    if (sourceRaw === "manual") {
      row.edited_at = nowIso;
    }
    rows.push(row);
  }

  const { data, error } = await supa
    .from("textbook_problem_answers")
    .upsert(rows, { onConflict: "crop_id" })
    .select("crop_id, answer_kind, answer_source");
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `db_upsert_failed: ${error.message || error}`,
    });
    return;
  }

  // 사람이 고친 정답은 DB 가 건너뛴다. 그 행의 요청 값으로 정답 그림을 구우면
  // 학생 화면에 저장되지 않은 VLM 정답이 보이므로 실제로 저장된 행만 굽는다.
  const protectedCropIds = skippedCropIds(
    rows.map((row) => row.crop_id),
    data,
  );
  const skipped = new Set(protectedCropIds);
  const writtenRows = rows.filter((row) => !skipped.has(row.crop_id));
  queueTextbookAnswerRender({ academyId, answerRows: writtenRows });

  sendJson(res, 200, {
    ok: true,
    upserted: Array.isArray(data) ? data.length : 0,
    protected: protectedCropIds.length,
    protected_crop_ids: protectedCropIds,
    render_assets: { queued: writtenRows.length },
    unified_render_assets: { queued: writtenRows.length },
    rows: data || [],
  });
}

// 정답 그림 렌더를 응답 밖에서 한 묶음씩 돌린다.
//
// 예전에는 batch-upsert 가 렌더를 끝까지 기다린 뒤에야 응답했다. 200건을
// LaTeX 로 굽는 데 몇 분이 걸려 저장 단추가 계속 돌기만 했고, 그동안 다음
// 묶음이 나가지 못해 정답이 반만 저장된 채로 본문 추출이 "런없음" 에서
// 멈췄다. 렌더가 늦어도 학습 앱은 backfill 이 채워 주므로 응답을 붙잡을
// 이유가 없다. 다만 LaTeX 를 여러 묶음이 한꺼번에 돌리면 CPU 를 물어뜯으니
// 한 줄로 세워 차례로 굽는다.
let textbookAnswerRenderChain = Promise.resolve();

function queueTextbookAnswerRender({ academyId, answerRows }) {
  const rows = Array.isArray(answerRows) ? answerRows : [];
  if (!isUuid(academyId) || rows.length === 0) return;
  textbookAnswerRenderChain = textbookAnswerRenderChain
    .then(async () => {
      const basic = await renderTextbookAnswerAssetsForRows({
    academyId,
    answerRows: rows,
  });
      const unified = await renderUnifiedTextbookAnswerAssetsForRows({
    academyId,
    answerRows: rows,
  });
      console.log(
        `[answer-render] background done: ${JSON.stringify({
          rows: rows.length,
          basic,
          unified,
        })}`,
      );
    })
    .catch((e) => {
      console.error(`[answer-render] background failed: ${e?.message || e}`);
  });
}

async function handleTextbookAnswerRenderAssetsBackfill(body, res) {
  const academyId = String(body?.academy_id || body?.academyId || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academy_id(uuid) required" });
    return;
  }
  const rawCropIds = Array.isArray(body?.crop_ids)
    ? body.crop_ids.map((v) => String(v || "").trim()).filter(isUuid)
    : [];
  const limit = Math.max(
    1,
    Math.min(200, Number.parseInt(String(body?.limit || "80"), 10) || 80),
  );
  const offset = Math.max(
    0,
    Number.parseInt(String(body?.offset || "0"), 10) || 0,
  );

  let query = supa
    .from("textbook_problem_answers")
    .select(
      "crop_id, academy_id, answer_kind, answer_text, answer_latex_2d, " +
        "answer_source, raw_page, display_page, answer_image_path, updated_at",
    )
    .eq("academy_id", academyId)
    .neq("answer_kind", "image")
    .order("updated_at", { ascending: true })
    .range(offset, offset + limit - 1);
  if (rawCropIds.length > 0) {
    query = query.in("crop_id", rawCropIds);
  }
  const { data, error } = await query;
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `answer_fetch_failed: ${error.message || error}`,
    });
    return;
  }

  const rows = Array.isArray(data) ? data : [];
  const rowsNeedingRender = await filterTextbookAnswerRowsNeedingRender({
    academyId,
    answerRows: rows,
  });
  const renderAssets = await renderTextbookAnswerAssetsForRows({
    academyId,
    answerRows: rowsNeedingRender,
  });
  sendJson(res, 200, {
    ok: true,
    fetched: rows.length,
    offset,
    skipped_existing: rows.length - rowsNeedingRender.length,
    render_assets: renderAssets,
  });
}

async function fetchUnifiedTextbookAnswerDescriptors({
  academyId,
  limit,
  offset,
  sourceIds = [],
  styleVersion = UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION,
}) {
  let query = supa
    .from("textbook_problem_answers")
    .select(
      "crop_id, academy_id, answer_kind, answer_text, answer_latex_2d, " +
        "answer_source, raw_page, display_page, answer_image_path, updated_at",
    )
    .eq("academy_id", academyId)
    .neq("answer_kind", "image");
  if (Array.isArray(sourceIds) && sourceIds.length > 0) {
    query = query.in("crop_id", sourceIds);
  } else {
    query = query
      .order("updated_at", { ascending: true })
      .range(offset, offset + limit - 1);
  }
  const { data, error } = await query;
  if (error)
    throw new Error(`textbook_answer_fetch_failed: ${error.message || error}`);
  const rawRows = Array.isArray(data) ? data : [];
  return {
    rawFetched: rawRows.length,
    hasMore: sourceIds.length === 0 && rawRows.length >= limit,
    descriptors: rawRows
      .flatMap((row) =>
        textbookAnswerUnifiedDescriptorsWithParts(row, { styleVersion }),
      )
      .filter(Boolean),
  };
}

async function fetchUnifiedPbAnswerDescriptors({
  academyId,
  limit,
  offset,
  sourceIds = [],
  styleVersion = UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION,
  answerKinds,
}) {
  let query = supa
    .from("pb_questions")
    .select(
      "id, question_uid, question_type, choices, objective_choices, " +
        "objective_answer_key, subjective_answer, updated_at, created_at, meta",
    )
    .eq("academy_id", academyId);
  if (Array.isArray(sourceIds) && sourceIds.length > 0) {
    query = query.in("id", sourceIds);
  } else {
    query = query
      .order("updated_at", { ascending: true, nullsFirst: false })
      .order("created_at", { ascending: true })
      .range(offset, offset + limit - 1);
  }
  const { data, error } = await query;
  if (error)
    throw new Error(`pb_question_fetch_failed: ${error.message || error}`);
  const rawRows = Array.isArray(data) ? data : [];
  return {
    rawFetched: rawRows.length,
    hasMore: sourceIds.length === 0 && rawRows.length >= limit,
    descriptors: rawRows
      .flatMap((row) =>
        pbAnswerUnifiedDescriptors(row, { styleVersion, answerKinds }),
      )
      .filter(Boolean),
  };
}

async function handleUnifiedAnswerRenderAssetsBackfill(body, res) {
  const academyId = String(body?.academy_id || body?.academyId || "").trim();
  if (!isUuid(academyId)) {
    sendJson(res, 400, { ok: false, error: "academy_id(uuid) required" });
    return;
  }
  const sourceKindRaw = String(body?.source_kind || body?.sourceKind || "all")
    .trim()
    .toLowerCase();
  const sourceKinds =
    sourceKindRaw === "all" || sourceKindRaw === ""
      ? ["textbook_crop", "pb_question"]
    : [sourceKindRaw];
  const invalid = sourceKinds.find(
    (kind) => !["textbook_crop", "pb_question"].includes(kind),
  );
  if (invalid) {
    sendJson(res, 400, {
      ok: false,
      error: "source_kind must be textbook_crop, pb_question, or all",
    });
    return;
  }
  const limit = Math.max(
    1,
    Math.min(200, Number.parseInt(String(body?.limit || "80"), 10) || 80),
  );
  const offset = Math.max(
    0,
    Number.parseInt(String(body?.offset || "0"), 10) || 0,
  );
  const force = body?.force === true;
  const styleVersion = normalizeUnifiedAnswerRenderStyleVersion(
    body?.style_version ||
      body?.styleVersion ||
      UNIFIED_ANSWER_RENDER_GENERATION_STYLE_VERSION,
  );
  const requestedAnswerKindRaw = String(
    body?.answer_kind || body?.answerKind || "",
  ).trim();
  const requestedAnswerKind = requestedAnswerKindRaw
    ? normalizeUnifiedAnswerKind(requestedAnswerKindRaw)
    : "";
  if (
    requestedAnswerKind &&
    !["subjective", "essay"].includes(requestedAnswerKind)
  ) {
    sendJson(res, 400, {
      ok: false,
      error: "answer_kind must be subjective or essay",
    });
    return;
  }
  const requestedSourceIds = (
    Array.isArray(body?.source_ids)
    ? body.source_ids
    : Array.isArray(body?.sourceIds)
      ? body.sourceIds
        : []
  )
    .map((id) => String(id || "").trim())
    .filter((id) => isUuid(id));

  const bySourceKind = {};
  let rawFetched = 0;
  let fetched = 0;
  let hasMore = false;
  let skippedExisting = 0;
  let attempted = 0;
  let rendered = 0;
  let failed = 0;
  const errors = [];

  try {
    for (const sourceKind of sourceKinds) {
      const descriptorPage =
        sourceKind === "textbook_crop"
        ? await fetchUnifiedTextbookAnswerDescriptors({
          academyId,
          limit,
          offset,
          sourceIds: requestedSourceIds,
              styleVersion,
        })
        : await fetchUnifiedPbAnswerDescriptors({
          academyId,
          limit,
          offset,
          sourceIds: requestedSourceIds,
              styleVersion,
              answerKinds: requestedAnswerKind
                ? [requestedAnswerKind]
                : undefined,
        });
      const descriptors = descriptorPage.descriptors || [];
      rawFetched += descriptorPage.rawFetched || 0;
      hasMore = hasMore || descriptorPage.hasMore === true;
      fetched += descriptors.length;
      const targets = await filterUnifiedDescriptorsNeedingRender({
        academyId,
        descriptors,
        force,
      });
      skippedExisting += descriptors.length - targets.length;
      const result = await renderUnifiedAnswerAssetsForDescriptors({
        academyId,
        descriptors: targets,
      });
      bySourceKind[sourceKind] = {
        raw_fetched: descriptorPage.rawFetched || 0,
        descriptor_fetched: descriptors.length,
        has_more: descriptorPage.hasMore === true,
        fetched: descriptors.length,
        skipped_existing: descriptors.length - targets.length,
        ...result,
      };
      attempted += result.attempted;
      rendered += result.rendered;
      failed += result.failed;
      errors.push(...(result.errors || []));
    }
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: compact(err?.message || err, 500),
      source_kind: sourceKindRaw,
    });
    return;
  }

  sendJson(res, 200, {
    ok: true,
    style_version: styleVersion,
    source_kind: sourceKindRaw,
    answer_kind: requestedAnswerKind || "all",
    limit,
    offset,
    raw_fetched: rawFetched,
    descriptor_fetched: fetched,
    fetched,
    has_more: hasMore,
    skipped_existing: skippedExisting,
    render_assets: {
      attempted,
      rendered,
      failed,
      errors: errors.slice(0, 8),
    },
    by_source_kind: bySourceKind,
  });
}

async function handleTextbookAnswersSyncProblemBank(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();
  const scope = parseStageScope(body);
  if (!academyId || !bookId || !gradeLabel || !scope) {
    sendJson(res, 400, { ok: false, error: "missing_scope_identity" });
    return;
  }

  try {
    const result = await syncTextbookAnswersToProblemBankScope({
      academyId,
      bookId,
      gradeLabel,
      scope,
    });
    const updatedQuestionIds = Array.isArray(result.updatedQuestionIds)
      ? result.updatedQuestionIds
      : [];
    // 최종 저장의 본 작업은 여기까지다. 정답 PNG 생성은 문항 수와 TeX 난이도에
    // 따라 수 분 걸릴 수 있으므로 HTTP 응답을 막지 않고 백그라운드에서 보완한다.
    // 렌더 실패 역시 정답 텍스트 동기화 성공을 저장 실패로 바꾸면 안 된다.
    const renderScheduled =
      updatedQuestionIds.length > 0 &&
      scheduleUnifiedAnswerRenderV11Backfill({
        academyId,
        sourceKind: "pb_question",
        sourceIds: updatedQuestionIds,
      });
    sendJson(res, 200, {
      ok: true,
      scope,
      pb_document_id: result.documentId || "",
      status: result.status || "",
      updated_questions: result.updated || 0,
      render_assets: {
        scheduled: renderScheduled === true,
        requested: updatedQuestionIds.length,
      },
      skipped: result.skipped || "",
    });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: compact(err?.message || err, 500),
    });
  }
}

// ---------------------------------------------------------------------------
// textbook_problem_solution_refs batch upsert (Stage 3 sidecar)
// ---------------------------------------------------------------------------
//
// Body shape:
// {
//   academy_id,
//   solution_refs: [
//     {
//       crop_id,                   // required — FK to textbook_problem_crops.id
//       raw_page, display_page,
//       number_region_1k,          // required [ymin,xmin,ymax,xmax]
//       content_region_1k,         // optional
//     },
//     ...
//   ]
// }

const MAX_SOLREF_BATCH = 300;

async function handleTextbookSolutionRefsBatchUpsert(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  if (!academyId) {
    sendJson(res, 400, { ok: false, error: "missing_academy_id" });
    return;
  }
  const list = Array.isArray(body?.solution_refs) ? body.solution_refs : [];
  if (list.length === 0) {
    sendJson(res, 400, { ok: false, error: "empty_solution_refs" });
    return;
  }
  if (list.length > MAX_SOLREF_BATCH) {
    sendJson(res, 413, {
      ok: false,
      error: "solref_batch_too_large",
      limit: MAX_SOLREF_BATCH,
      got: list.length,
    });
    return;
  }

  const rows = [];
  for (let i = 0; i < list.length; i += 1) {
    const r = list[i] || {};
    const cropId = String(r.crop_id || "").trim();
    if (!cropId) {
      sendJson(res, 400, { ok: false, error: `missing_crop_id_at_${i}` });
      return;
    }
    const sourceKindRaw = String(r.source_kind || "")
      .trim()
      .toLowerCase();
    const sourceKind = ["sol", "body", "none"].includes(sourceKindRaw)
      ? sourceKindRaw
      : "sol";
    const noSolution = sourceKind === "none";
    const rawPage = Number.parseInt(String(r.raw_page ?? ""), 10);
    if (!noSolution && (!Number.isFinite(rawPage) || rawPage <= 0)) {
      sendJson(res, 400, {
        ok: false,
        error: `invalid_raw_page_at_${i}: ${r.raw_page}`,
      });
      return;
    }
    const displayPage = Number.parseInt(String(r.display_page ?? ""), 10);
    const numberRegion = parseIntArray(r.number_region_1k, 4);
    if (!noSolution && !numberRegion) {
      sendJson(res, 400, {
        ok: false,
        error: `invalid_number_region_1k_at_${i}`,
      });
      return;
    }
    const contentRegion = parseIntArray(r.content_region_1k, 4);

    rows.push({
      crop_id: cropId,
      academy_id: academyId,
      // 기존 스키마의 NOT NULL을 유지하면서 source_kind로 센티널임을 명시한다.
      // 소비자는 'none'을 먼저 확인하고 이 좌표를 절대 사용하지 않는다.
      raw_page: noSolution ? 0 : rawPage,
      display_page: noSolution
        ? null
        : Number.isFinite(displayPage)
          ? displayPage
          : null,
      number_region_1k: noSolution ? [0, 0, 0, 0] : numberRegion,
      content_region_1k: noSolution ? null : contentRegion,
      source_kind: sourceKind,
      edited_at: r.source === "manual" ? new Date().toISOString() : null,
    });
  }

  const { data, error } = await supa
    .from("textbook_problem_solution_refs")
    .upsert(rows, { onConflict: "crop_id" })
    .select("crop_id, raw_page");
  if (error) {
    sendJson(res, 500, {
      ok: false,
      error: `db_upsert_failed: ${error.message || error}`,
    });
    return;
  }

  const protectedCropIds = skippedCropIds(
    rows.map((row) => row.crop_id),
    data,
  );
  sendJson(res, 200, {
    ok: true,
    upserted: Array.isArray(data) ? data.length : 0,
    protected: protectedCropIds.length,
    protected_crop_ids: protectedCropIds,
    rows: data || [],
  });
}

function parseStageScope(raw) {
  const bigOrder = Number.parseInt(
    String(raw?.big_order ?? raw?.bigOrder ?? ""),
    10,
  );
  const midOrder = Number.parseInt(
    String(raw?.mid_order ?? raw?.midOrder ?? ""),
    10,
  );
  const subKey = String(raw?.sub_key ?? raw?.subKey ?? "").trim();
  if (!Number.isFinite(bigOrder) || bigOrder < 0) return null;
  if (!Number.isFinite(midOrder) || midOrder < 0) return null;
  if (!subKey) return null;
  // 개념원리 필수유형(B) 소단원 순번. 미지정/음수는 0 (그 외 카테고리·시리즈).
  const subIndexParsed = Number.parseInt(
    String(raw?.sub_index ?? raw?.subIndex ?? ""),
    10,
  );
  const subIndex =
    Number.isFinite(subIndexParsed) && subIndexParsed > 0 ? subIndexParsed : 0;
  const scopeKind = String(raw?.scope_kind ?? raw?.scopeKind ?? "").trim();
  const bodyStartParsed = Number.parseInt(
    String(raw?.body_start_page ?? raw?.bodyStartPage ?? ""),
    10,
  );
  const bodyEndParsed = Number.parseInt(
    String(raw?.body_end_page ?? raw?.bodyEndPage ?? ""),
    10,
  );
  const isWonriSubUnit =
    scopeKind === "wonri_sub_unit" &&
    Number.isFinite(bodyStartParsed) &&
    bodyStartParsed > 0 &&
    Number.isFinite(bodyEndParsed) &&
    bodyEndParsed >= bodyStartParsed;
  return {
    big_order: bigOrder,
    mid_order: midOrder,
    sub_key: subKey,
    sub_index: subIndex,
    ...(isWonriSubUnit
      ? {
          scope_kind: "wonri_sub_unit",
          body_start_page: bodyStartParsed,
          body_end_page: bodyEndParsed,
          unit_row_index:
            Number.parseInt(
              String(raw?.unit_row_index ?? raw?.unitRowIndex ?? "0"),
              10,
            ) || 0,
        }
      : {}),
  };
}

// Supabase 로 가는 소켓은 이따금 끊긴다. 그때 supabase-js 는 상태 코드 없이
// `TypeError: fetch failed` 만 돌려주므로, 읽기는 짧게 두 번 더 되짚는다.
async function supaSelectWithRetry(run, label) {
  let last = null;
  for (let attempt = 1; attempt <= 3; attempt += 1) {
    try {
      const result = await run();
      const message = String(result?.error?.message || "");
      if (
        !result?.error ||
        !/fetch failed|socket|ECONN|ETIMEDOUT/i.test(message)
      ) {
        return result;
      }
      last = result;
    } catch (err) {
      last = { data: null, error: { message: String(err?.message || err) } };
    }
    if (attempt < 3) {
      console.log(
        `[${label}] 재시도 ${attempt}: ${last?.error?.message || ""}`,
      );
      await new Promise((resolve) => setTimeout(resolve, 400 * attempt));
    }
  }
  return last ?? { data: null, error: { message: "unknown" } };
}

// 소단원 하나마다 크롭·정답·해설을 따로 물으면 왕복이 소단원 수의 세 배로
// 늘어난다. 수력충전 2-1 은 소단원이 81개라 한 번 열 때마다 243번을 줄줄이
// 던지고, 그러다 소켓 하나가 끊기면 `TypeError: fetch failed` 로 전체가
// 무너져 이미 다 뽑아 둔 단원까지 "0/3 완료" 로 보인다. 그래서 책 단위로 한
// 번에 받아 와 메모리에서 나눈다.
async function fetchStageStatusCropRows({ academyId, bookId, gradeLabel }) {
  const rows = [];
  const pageSize = 1000;
  for (let from = 0; ; from += pageSize) {
    const { data, error } = await supaSelectWithRetry(
      () =>
        supa
          .from("textbook_problem_crops")
          .select("id,big_order,mid_order,sub_key,raw_page,is_set_header")
          .eq("academy_id", academyId)
          .eq("book_id", bookId)
          .eq("grade_label", gradeLabel)
          .order("id")
          .range(from, from + pageSize - 1),
      "stage_status_crops_failed",
    );
    if (error)
      throw new Error(`stage_status_crops_failed: ${error.message || error}`);
    const chunk = Array.isArray(data) ? data : [];
    rows.push(...chunk);
    if (chunk.length < pageSize) break;
  }
  return rows;
}

async function fetchStageStatusSidecarIds(cropIds) {
  const answers = new Set();
  const solutions = new Set();
  for (let i = 0; i < cropIds.length; i += 200) {
    const chunk = cropIds.slice(i, i + 200);
    const { data: answerRows, error: answerErr } = await supaSelectWithRetry(
      () =>
        supa
          .from("textbook_problem_answers")
          .select("crop_id")
          .in("crop_id", chunk),
      "stage_status_answers_failed",
    );
    if (answerErr) {
      throw new Error(
        `stage_status_answers_failed: ${answerErr.message || answerErr}`,
      );
    }
    for (const row of answerRows ?? [])
      answers.add(String(row?.crop_id || "").trim());
    const { data: solutionRows, error: solutionErr } =
      await supaSelectWithRetry(
        () =>
          supa
            .from("textbook_problem_solution_refs")
            .select("crop_id")
            .in("crop_id", chunk),
        "stage_status_solution_refs_failed",
      );
      if (solutionErr) {
      throw new Error(
        `stage_status_solution_refs_failed: ${solutionErr.message || solutionErr}`,
      );
    }
    for (const row of solutionRows ?? [])
      solutions.add(String(row?.crop_id || "").trim());
  }
  return { answers, solutions };
}

function stageStatusCropsForScope(cropRows, scope) {
  return cropRows.filter((row) => {
    if (Number(row?.big_order) !== Number(scope.big_order)) return false;
    if (Number(row?.mid_order) !== Number(scope.mid_order)) return false;
    if (scope.scope_kind === "wonri_sub_unit") {
      // 개념원리는 목차 소단원 페이지 범위가 실제 작업 단위다. 범위 안의
      // 익히기/필수유형/확인체크/연습문제/특강(A~E)을 모두 합쳐 상태를
      // 계산한다. 존재하지 않는 고정 카테고리가 미완료로 잡히는 일을 막는다.
      const page = Number(row?.raw_page);
      if (!Number.isFinite(page)) return false;
      return page >= scope.body_start_page && page <= scope.body_end_page;
    }
    return String(row?.sub_key || "") === String(scope.sub_key);
  });
}

async function fetchTextbookStageStatusRows({
  academyId,
  bookId,
  gradeLabel,
  scopes,
}) {
  const cropRowsAll = await fetchStageStatusCropRows({
    academyId,
    bookId,
    gradeLabel,
  });
  const perScope = scopes.map((scope) =>
    stageStatusCropsForScope(cropRowsAll, scope),
  );
  const needed = new Set();
  for (const rows of perScope) {
    for (const row of rows) {
      if (row?.is_set_header === true) continue;
      const id = String(row?.id || "").trim();
      if (id) needed.add(id);
    }
  }
  const { answers, solutions } = await fetchStageStatusSidecarIds([...needed]);

  const statuses = [];
  for (let i = 0; i < scopes.length; i += 1) {
    const scope = scopes[i];
    const cropRows = perScope[i];
    const cropIds = cropRows
      .map((r) => String(r?.id || "").trim())
      .filter(Boolean);
    const answerTargetIds = cropRows
      .filter((r) => r?.is_set_header !== true)
      .map((r) => String(r?.id || "").trim())
      .filter(Boolean);
    const answerDone = answerTargetIds.filter((id) => answers.has(id)).length;
    const solutionDone = answerTargetIds.filter((id) =>
      solutions.has(id),
    ).length;

    statuses.push({
      scope,
      crop_ids: cropIds,
      body: { done: cropRows.length, total: cropRows.length },
      answer: { done: answerDone, total: answerTargetIds.length },
      solution: { done: solutionDone, total: answerTargetIds.length },
      completed_stages:
        (cropRows.length > 0 ? 1 : 0) +
        (answerTargetIds.length > 0 && answerDone >= answerTargetIds.length
          ? 1
          : 0) +
        (answerTargetIds.length > 0 && solutionDone >= answerTargetIds.length
          ? 1
          : 0),
      total_stages: 3,
    });
  }
  return statuses;
}

async function handleTextbookStageStatus(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();
  const rawScopes = Array.isArray(body?.scopes) ? body.scopes : [];
  const scopes = rawScopes.map(parseStageScope).filter(Boolean);
  if (!academyId || !bookId || !gradeLabel) {
    sendJson(res, 400, { ok: false, error: "missing_scope_identity" });
    return;
  }
  if (scopes.length === 0) {
    sendJson(res, 200, { ok: true, statuses: [] });
    return;
  }
  try {
    const statuses = await fetchTextbookStageStatusRows({
      academyId,
      bookId,
      gradeLabel,
      scopes,
    });
    sendJson(res, 200, { ok: true, statuses });
  } catch (err) {
    sendJson(res, 500, { ok: false, error: compact(err?.message || err, 500) });
  }
}

async function removeStoragePaths(bucket, paths, warnings, label) {
  const unique = Array.from(
    new Set((paths || []).map((p) => String(p || "").trim()).filter(Boolean)),
  );
  if (!bucket || unique.length === 0) return 0;
  let removed = 0;
  for (let i = 0; i < unique.length; i += 200) {
    const chunk = unique.slice(i, i + 200);
    // eslint-disable-next-line no-await-in-loop
    const { error } = await supa.storage.from(bucket).remove(chunk);
    if (error) {
      warnings.push(`${label}: ${error.message || error}`);
    } else {
      removed += chunk.length;
    }
  }
  return removed;
}

async function deleteTextbookPdfOnlyDocumentsForScope({
  academyId,
  bookId,
  gradeLabel,
  scope,
  warnings,
}) {
  const contains = {
    textbook_scope: {
      book_id: bookId,
      grade_label: gradeLabel,
      big_order: scope.big_order,
      mid_order: scope.mid_order,
      sub_key: scope.sub_key,
      sub_index: scope.sub_index,
    },
  };
  const { data: docs, error: docErr } = await supa
    .from("pb_documents")
    .select("id")
    .eq("academy_id", academyId)
    .contains("meta", contains);
  if (docErr) {
    warnings.push(`pb_documents_lookup: ${docErr.message || docErr}`);
    return 0;
  }
  const ids = (docs || [])
    .map((d) => String(d?.id || "").trim())
    .filter(Boolean);
  return deleteTextbookDocumentsByIds({ academyId, ids, warnings });
}

async function deleteTextbookDocumentsByIds({ academyId, ids, warnings }) {
  const documentIds = Array.from(
    new Set((ids || []).map((id) => String(id || "").trim()).filter(isUuid)),
  );
  if (documentIds.length === 0) return 0;
  const { data: deleted, error: delErr } = await supa
    .from("pb_documents")
    .delete()
    .eq("academy_id", academyId)
    .in("id", documentIds)
    .select("id");
  if (!delErr) {
    return Array.isArray(deleted) ? deleted.length : documentIds.length;
  }

  // 큰 문서는 cascade 한 번이 statement timeout에 걸릴 수 있다. 문항을
  // 하나씩 먼저 지운 뒤 문서를 지우면 같은 데이터를 작은 트랜잭션으로 정리한다.
  warnings.push(`pb_documents_bulk_delete_retry: ${delErr.message || delErr}`);
  let removed = 0;
  for (const documentId of documentIds) {
    // eslint-disable-next-line no-await-in-loop
    const { data: questions, error: qLookupErr } = await supa
      .from("pb_questions")
      .select("id")
      .eq("document_id", documentId);
    if (qLookupErr) {
      warnings.push(
        `pb_questions_lookup:${documentId}: ${qLookupErr.message || qLookupErr}`,
      );
      continue;
    }
    let questionDeleteFailed = false;
    for (const question of questions || []) {
      const questionId = String(question?.id || "").trim();
      if (!questionId) continue;
      // eslint-disable-next-line no-await-in-loop
      const { error: qDeleteErr } = await supa
        .from("pb_questions")
        .delete()
        .eq("id", questionId);
      if (qDeleteErr) {
        warnings.push(
          `pb_question_delete:${questionId}: ${qDeleteErr.message || qDeleteErr}`,
        );
        questionDeleteFailed = true;
        break;
      }
    }
    if (questionDeleteFailed) continue;
    // eslint-disable-next-line no-await-in-loop
    const { data: oneDeleted, error: oneDeleteErr } = await supa
      .from("pb_documents")
      .delete()
      .eq("academy_id", academyId)
      .eq("id", documentId)
      .select("id");
    if (oneDeleteErr) {
      warnings.push(
        `pb_document_delete:${documentId}: ${oneDeleteErr.message || oneDeleteErr}`,
      );
      continue;
    }
    removed += Array.isArray(oneDeleted) ? oneDeleted.length : 1;
  }
  return removed;
}

async function deleteTextbookDocumentsForPageRange({
  academyId,
  bookId,
  gradeLabel,
  scope,
  warnings,
}) {
  const { data: docs, error: docErr } = await supa
    .from("pb_documents")
    .select("id,meta")
    .eq("academy_id", academyId)
    .contains("meta", {
      textbook_scope: {
        book_id: bookId,
        grade_label: gradeLabel,
        big_order: scope.big_order,
        mid_order: scope.mid_order,
      },
    });
  if (docErr) {
    warnings.push(`pb_documents_range_lookup: ${docErr.message || docErr}`);
    return 0;
  }
  const from = scope.body_start_page;
  const to = scope.body_end_page;
  const ids = (docs || [])
    .filter((doc) => {
      const textbookScope = doc?.meta?.textbook_scope || {};
      const docFrom = Number(textbookScope.raw_page_from);
      const docTo = Number(textbookScope.raw_page_to);
      return (
        Number.isFinite(docFrom) &&
        Number.isFinite(docTo) &&
        docFrom <= to &&
        docTo >= from
      );
    })
    .map((doc) => String(doc?.id || "").trim())
    .filter(Boolean);
  return deleteTextbookDocumentsByIds({ academyId, ids, warnings });
}

async function handleTextbookStageDelete(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  const gradeLabel = String(body?.grade_label || "").trim();
  const scope = parseStageScope(body);
  const stage = String(body?.stage || "")
    .trim()
    .toLowerCase();
  if (!academyId || !bookId || !gradeLabel || !scope) {
    sendJson(res, 400, { ok: false, error: "missing_scope_identity" });
    return;
  }
  if (!["body", "answer", "solution"].includes(stage)) {
    sendJson(res, 400, { ok: false, error: `invalid_stage: ${stage}` });
    return;
  }

  const removed = {
    crops: 0,
    answers: 0,
    solution_refs: 0,
    answer_images: 0,
    crop_images: 0,
    pb_documents: 0,
    pb_extract_runs: 0,
  };
  const warnings = [];
  try {
    const isPageRangeScope =
      scope.scope_kind === "wonri_sub_unit" &&
      Number.isFinite(scope.body_start_page) &&
      Number.isFinite(scope.body_end_page);
    let cropQuery = supa
      .from("textbook_problem_crops")
      .select("id,storage_bucket,storage_key,big_order,mid_order,sub_key")
      .eq("academy_id", academyId)
      .eq("book_id", bookId)
      .eq("grade_label", gradeLabel)
      .eq("big_order", scope.big_order)
      .eq("mid_order", scope.mid_order);
    if (isPageRangeScope) {
      cropQuery = cropQuery
        .gte("raw_page", scope.body_start_page)
        .lte("raw_page", scope.body_end_page);
    } else {
      cropQuery = cropQuery
        .eq("sub_key", scope.sub_key)
        .eq("sub_index", scope.sub_index);
    }
    const { data: crops, error: cropErr } = await cropQuery;
    if (cropErr)
      throw new Error(
        `stage_delete_crops_lookup_failed: ${cropErr.message || cropErr}`,
      );
    const cropRows = Array.isArray(crops) ? crops : [];
    const affectedSubKeys = Array.from(
      new Set(
        cropRows.map((r) => String(r?.sub_key || "").trim()).filter(Boolean),
      ),
    );
    const expectedSubKey = String(scope.sub_key || "").trim();
    if (
      !isPageRangeScope &&
      affectedSubKeys.some((k) => k !== expectedSubKey)
    ) {
      sendJson(res, 409, {
        ok: false,
        error: "stage_delete_scope_mismatch",
        requested_scope: scope,
        affected_sub_keys: affectedSubKeys,
        removed,
        warnings,
      });
      return;
    }
    const cropIds = cropRows
      .map((r) => String(r?.id || "").trim())
      .filter(Boolean);
    if (cropIds.length === 0 && !isPageRangeScope) {
      sendJson(res, 200, {
        ok: true,
        stage,
        scope,
        affected_sub_keys: [],
        removed,
        warnings,
      });
      return;
    }

    if (cropIds.length > 0 && (stage === "body" || stage === "answer")) {
      const { data: answers } = await supa
        .from("textbook_problem_answers")
        .select("answer_image_bucket,answer_image_path")
        .in("crop_id", cropIds);
      const byBucket = new Map();
      for (const answer of answers || []) {
        const bucket = String(answer?.answer_image_bucket || "").trim();
        const imagePath = String(answer?.answer_image_path || "").trim();
        if (!bucket || !imagePath) continue;
        if (!byBucket.has(bucket)) byBucket.set(bucket, []);
        byBucket.get(bucket).push(imagePath);
      }
      for (const [bucket, paths] of byBucket.entries()) {
        // eslint-disable-next-line no-await-in-loop
        removed.answer_images += await removeStoragePaths(
          bucket,
          paths,
          warnings,
          "textbook-answer-images",
        );
      }
    }

    if (
      cropIds.length > 0 &&
      (stage === "body" || stage === "answer" || stage === "solution")
    ) {
      const { data: deletedRefs, error: refErr } = await supa
        .from("textbook_problem_solution_refs")
        .delete()
        .in("crop_id", cropIds)
        .select("crop_id");
      if (refErr)
        throw new Error(
          `solution_refs_delete_failed: ${refErr.message || refErr}`,
        );
      removed.solution_refs = Array.isArray(deletedRefs)
        ? deletedRefs.length
        : 0;
    }

    if (cropIds.length > 0 && (stage === "body" || stage === "answer")) {
      const { data: deletedAnswers, error: ansErr } = await supa
        .from("textbook_problem_answers")
        .delete()
        .in("crop_id", cropIds)
        .select("crop_id");
      if (ansErr)
        throw new Error(`answers_delete_failed: ${ansErr.message || ansErr}`);
      removed.answers = Array.isArray(deletedAnswers)
        ? deletedAnswers.length
        : 0;
    }

    if (stage === "body") {
      const cropPathsByBucket = new Map();
      for (const crop of cropRows) {
        const bucket = String(crop?.storage_bucket || "").trim();
        const key = String(crop?.storage_key || "").trim();
        if (!bucket || !key) continue;
        if (!cropPathsByBucket.has(bucket)) cropPathsByBucket.set(bucket, []);
        cropPathsByBucket.get(bucket).push(key);
      }
      for (const [bucket, paths] of cropPathsByBucket.entries()) {
        // eslint-disable-next-line no-await-in-loop
        removed.crop_images += await removeStoragePaths(
          bucket,
          paths,
          warnings,
          "textbook-crops",
        );
      }
      removed.pb_documents = isPageRangeScope
        ? await deleteTextbookDocumentsForPageRange({
            academyId,
            bookId,
            gradeLabel,
            scope,
            warnings,
          })
        : await deleteTextbookPdfOnlyDocumentsForScope({
        academyId,
        bookId,
        gradeLabel,
        scope,
        warnings,
      });
      let runDeleteQuery = supa
        .from("textbook_pb_extract_runs")
        .delete()
        .eq("academy_id", academyId)
        .eq("book_id", bookId)
        .eq("grade_label", gradeLabel)
        .eq("big_order", scope.big_order)
        .eq("mid_order", scope.mid_order);
      if (isPageRangeScope) {
        runDeleteQuery = runDeleteQuery
          .lte("raw_page_from", scope.body_end_page)
          .gte("raw_page_to", scope.body_start_page);
      } else {
        runDeleteQuery = runDeleteQuery
          .eq("sub_key", scope.sub_key)
          .eq("sub_index", scope.sub_index);
      }
      const { data: deletedRuns, error: runDelErr } =
        await runDeleteQuery.select("id");
      if (runDelErr)
        warnings.push(
          `textbook_pb_extract_runs_delete: ${runDelErr.message || runDelErr}`,
        );
      removed.pb_extract_runs = Array.isArray(deletedRuns)
        ? deletedRuns.length
        : 0;
      if (cropIds.length > 0) {
      const { data: deletedCrops, error: cropDelErr } = await supa
          .from("textbook_problem_crops")
        .delete()
          .in("id", cropIds)
          .select("id");
        if (cropDelErr)
          throw new Error(
            `crops_delete_failed: ${cropDelErr.message || cropDelErr}`,
          );
      removed.crops = Array.isArray(deletedCrops) ? deletedCrops.length : 0;
      }
    }

    sendJson(res, 200, {
      ok: true,
      stage,
      scope,
      affected_sub_keys: affectedSubKeys,
      removed,
      warnings,
    });
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: compact(err?.message || err, 500),
      removed,
      warnings,
    });
  }
}

/**
 * Delete a textbook in three phases:
 *   1) Remove every artifact in Storage:
 *      - textbook-crops: `academies/<academy>/books/<book_id>/` (recursive)
 *      - textbooks:      `academies/<academy>/files/<book_id>/` (recursive)
 *      - resource-covers: `<academy>/resource-covers/<book_id>_*`
 *   2) Delete the `resource_files` row. All related rows
 *      (textbook_metadata, resource_file_links, textbook_problem_crops)
 *      cascade via ON DELETE CASCADE.
 *   3) Return counts for the UI to display.
 */
async function handleTextbookBookDelete(body, res) {
  const academyId = String(body?.academy_id || "").trim();
  const bookId = String(body?.book_id || "").trim();
  if (!academyId || !bookId) {
    sendJson(res, 400, {
      ok: false,
      error: "missing_required_fields",
      required: ["academy_id", "book_id"],
    });
    return;
  }

  const driver = DEFAULT_TEXTBOOK_DRIVER;
  const removed = { crops: 0, pdfs: 0, covers: 0 };
  const warnings = [];

  // (1) textbook-crops: academies/<academy>/books/<book_id>/
  {
    const prefix = `academies/${academyId}/books/${bookId}`;
    const r = await storageRemoveByPrefix({
      driver,
      bucket: DEFAULT_TEXTBOOK_CROPS_BUCKET,
      prefix,
    });
    if (!r.ok) {
      warnings.push(`textbook-crops: ${r.error}`);
    } else {
      removed.crops = r.removed || 0;
    }
  }

  // (2) textbooks: academies/<academy>/files/<book_id>/
  {
    const prefix = `academies/${academyId}/files/${bookId}`;
    const r = await storageRemoveByPrefix({
      driver,
      bucket: DEFAULT_TEXTBOOK_BUCKET,
      prefix,
    });
    if (!r.ok) {
      warnings.push(`textbooks: ${r.error}`);
    } else {
      removed.pdfs = r.removed || 0;
    }
  }

  // (3) resource-covers: <academy>/resource-covers/<book_id>_*
  {
    const r = await storageRemoveByNamePrefix({
      driver,
      bucket: "resource-covers",
      folder: `${academyId}/resource-covers`,
      nameStartsWith: `${bookId}_`,
    });
    if (!r.ok) {
      warnings.push(`resource-covers: ${r.error}`);
    } else {
      removed.covers = r.removed || 0;
    }
  }

  // (4) Delete the DB row (cascade).
  const { error: delErr } = await supa
    .from("resource_files")
    .delete()
    .match({ id: bookId, academy_id: academyId });
  if (delErr) {
    sendJson(res, 500, {
      ok: false,
      error: "resource_files_delete_failed",
      detail: delErr.message || String(delErr),
      removed,
      warnings,
    });
    return;
  }

  sendJson(res, 200, {
    ok: true,
    book_id: bookId,
    removed,
    warnings,
  });
}

// 매니저앱 필기 탭의 「AI 판단」 — 학생 필기 렌더 이미지를 Gemini 에 보내
// 인식 실패 원인 분류(verdict) + 원인 설명(cause) + 개선 방향(improvement)을 받는다.
async function handleHandwritingReview(body, res) {
  const apiKey = (
    process.env.GEMINI_API_KEY ||
    process.env.GOOGLE_API_KEY ||
    ""
  ).trim();
  if (!apiKey) {
    sendJson(res, 500, {
      ok: false,
      error: "gemini_api_key_missing",
      hint: "Set GEMINI_API_KEY or GOOGLE_API_KEY in the gateway env.",
    });
    return;
  }

  const imageBase64 = String(body?.image_base64 || "").trim();
  if (!imageBase64) {
    sendJson(res, 400, { ok: false, error: "missing_image_base64" });
    return;
  }
  const mimeType = String(body?.mime_type || "image/png").trim();
  if (!TEXTBOOK_VLM_VALID_MIMES.has(mimeType)) {
    sendJson(res, 400, {
      ok: false,
      error: `invalid_mime_type: ${mimeType}`,
      allowed: Array.from(TEXTBOOK_VLM_VALID_MIMES),
    });
    return;
  }

  const recognizedCandidates = Array.isArray(body?.recognized_candidates)
    ? body.recognized_candidates
        .map((c) => String(c ?? "").trim())
        .filter(Boolean)
    : [];

  try {
    const { assessment, model } = await assessHandwritingSample({
      imageBase64,
      mimeType,
      recognizedText: String(body?.recognized_text || "").trim(),
      recognizedCandidates,
      expectedAnswer: String(body?.expected_answer || "").trim(),
      expectedAnswerKind: String(body?.expected_answer_kind || "").trim(),
      submittedAnswer: String(body?.submitted_answer || "").trim(),
      note: String(body?.note || "").trim(),
      model: TEXTBOOK_VLM_MODEL,
      apiKey,
      timeoutMs: TEXTBOOK_VLM_TIMEOUT_MS,
    });
    sendJson(res, 200, {
      ok: true,
      assessment: { ...assessment, model },
    });
  } catch (err) {
    const message = compact(err?.message || err);
    if (isTextbookVlmQuotaError(message)) {
      sendJson(res, 429, {
        ok: false,
        error: "vlm_daily_quota_exceeded",
        message,
      });
      return;
    }
    console.warn("[handwriting-review] failed", message);
    sendJson(res, 502, {
      ok: false,
      error: "handwriting_review_failed",
      message,
    });
  }
}

const ACCESS_LOG_ENABLED = String(process.env.PB_API_ACCESS_LOG || "") === "1";

async function handler(req, res) {
  if (req.method === "OPTIONS") {
    sendJson(res, 200, { ok: true });
    return;
  }

  if (!requireApiKey(req)) {
    sendJson(res, 401, { ok: false, error: "invalid_api_key" });
    return;
  }

  const url = new URL(
    req.url || "/",
    `http://${req.headers.host || "localhost"}`,
  );
  const method = req.method || "GET";

  if (ACCESS_LOG_ENABLED && url.pathname !== "/health") {
    const startedAt = Date.now();
    res.once("finish", () => {
      console.log(
        `[pb-api][access] ${method} ${url.pathname}${url.search} -> ${res.statusCode} (${Date.now() - startedAt}ms)`,
      );
    });
  }

  try {
    if (method === "GET" && url.pathname === "/health") {
      sendJson(res, 200, { ok: true, service: "problem_bank_api" });
      return;
    }

    if (method === "POST" && url.pathname === "/pb/jobs/extract") {
      const body = await readJson(req);
      await createExtractJob(body, res);
      return;
    }
    if (method === "GET" && url.pathname === "/pb/jobs/extract") {
      await listExtractJobs(url, res);
      return;
    }
    if (
      method === "POST" &&
      /^\/pb\/jobs\/extract\/[^/]+\/retry$/.test(url.pathname)
    ) {
      const jobId = url.pathname.split("/")[4];
      const body = await readJson(req);
      await retryExtractJob(jobId, body, res);
      return;
    }
    if (method === "GET" && /^\/pb\/jobs\/extract\/[^/]+$/.test(url.pathname)) {
      const jobId = url.pathname.split("/")[4];
      await getExtractJob(jobId, url, res);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/jobs/figure") {
      const body = await readJson(req);
      await createFigureJob(body, res);
      return;
    }
    if (method === "GET" && url.pathname === "/pb/jobs/figure") {
      await listFigureJobs(url, res);
      return;
    }
    if (
      method === "POST" &&
      url.pathname === "/pb/jobs/figure/requeue-failed"
    ) {
      const body = await readJson(req);
      await requeueFailedFigureJobs(body, res);
      return;
    }
    if (
      method === "POST" &&
      /^\/pb\/jobs\/figure\/[^/]+\/retry$/.test(url.pathname)
    ) {
      const jobId = url.pathname.split("/")[4];
      const body = await readJson(req);
      await retryFigureJob(jobId, body, res);
      return;
    }
    if (method === "GET" && /^\/pb\/jobs\/figure\/[^/]+$/.test(url.pathname)) {
      const jobId = url.pathname.split("/")[4];
      await getFigureJob(jobId, url, res);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/jobs/export") {
      const body = await readJson(req);
      await createExportJob(body, res);
      return;
    }
    if (method === "GET" && url.pathname === "/pb/jobs/export") {
      await listExportJobs(url, res);
      return;
    }
    if (
      method === "POST" &&
      /^\/pb\/jobs\/export\/[^/]+\/retry$/.test(url.pathname)
    ) {
      const jobId = url.pathname.split("/")[4];
      const body = await readJson(req);
      await retryExportJob(jobId, body, res);
      return;
    }
    if (
      method === "POST" &&
      /^\/pb\/jobs\/export\/[^/]+\/cleanup$/.test(url.pathname)
    ) {
      const jobId = url.pathname.split("/")[4];
      const body = await readJson(req);
      await cleanupExportArtifact(jobId, body, res);
      return;
    }
    if (method === "GET" && /^\/pb\/jobs\/export\/[^/]+$/.test(url.pathname)) {
      const jobId = url.pathname.split("/")[4];
      await getExportJob(jobId, url, res);
      return;
    }
    if (
      method === "GET" &&
      /^\/pb\/jobs\/export\/[^/]+\/signed-url$/.test(url.pathname)
    ) {
      const jobId = url.pathname.split("/")[4];
      await regenerateExportSignedUrl(jobId, url, res);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/documents/save-settings") {
      const body = await readJson(req);
      await saveSettingsAsDocument(body, res);
      return;
    }
    if (
      method === "GET" &&
      /^\/pb\/documents\/[^/]+\/export-preset$/.test(url.pathname)
    ) {
      const documentId = url.pathname.split("/")[3];
      await getDocumentExportPreset(documentId, url, res);
      return;
    }
    if (
      method === "POST" &&
      /^\/pb\/documents\/[^/]+\/sync-naesin-preset$/.test(url.pathname)
    ) {
      const documentId = url.pathname.split("/")[3];
      const body = await readJson(req);
      await handleSyncNaesinPresetForDocument(documentId, body, res);
      return;
    }
    if (method === "GET" && url.pathname === "/pb/export-presets") {
      await listExportPresets(url, res);
      return;
    }
    if (method === "POST" && url.pathname === "/pb/export-presets/order") {
      const body = await readJson(req);
      await updateExportPresetOrder(body, res);
      return;
    }
    if (
      method === "POST" &&
      /^\/pb\/export-presets\/[^/]+\/rename$/.test(url.pathname)
    ) {
      const presetId = url.pathname.split("/")[3];
      const body = await readJson(req);
      await renameExportPreset(presetId, body, res);
      return;
    }
    if (
      method === "POST" &&
      /^\/pb\/export-presets\/[^/]+\/delete$/.test(url.pathname)
    ) {
      const presetId = url.pathname.split("/")[3];
      const body = await readJson(req);
      await deleteExportPreset(presetId, body, res);
      return;
    }
    if (
      method === "POST" &&
      url.pathname === "/pb/admin/cleanup-legacy-saved-settings"
    ) {
      const body = await readJson(req);
      await cleanupLegacySavedSettings(body, res);
      return;
    }

    if (method === "GET" && url.pathname === "/pb/documents/summary") {
      await documentSummary(url, res);
      return;
    }

    if (method === "GET" && url.pathname === "/pb/questions") {
      await listQuestions(url, res);
      return;
    }

    if (
      method === "POST" &&
      /^\/pb\/questions\/[^/]+\/generate-objective$/.test(url.pathname)
    ) {
      const questionId = url.pathname.split("/")[3];
      const body = await readJson(req);
      await generateObjectiveForQuestion(questionId, body, res);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/preview/questions") {
      await previewQuestions(res, req);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/preview/html") {
      await previewHtml(res, req);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/preview/urls") {
      await previewUrls(res, req);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/preview/pdf-artifacts") {
      await previewPdfArtifacts(res, req);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/preview/answer-renders") {
      await previewAnswerRenders(res, req);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/preview/batch-render") {
      await batchRenderThumbnails(res, req);
      return;
    }

    if (method === "POST" && url.pathname === "/pb/preview/custom-thumbnail") {
      await renderCustomPreviewThumbnail(res, req);
      return;
    }

    if (method === "POST" && url.pathname === "/storage/signed-url") {
      const body = await readJson(req);
      await handleStorageSignedUrl(body, res);
      return;
    }

    // ----- Textbook PDF dual-track endpoints -----
    // SECURITY TODO (pre-release): replace the shared `requireApiKey` gate on
    // these four routes with per-user JWT validation + academy membership
    // check. Each handler should receive a resolved `{ user_id, academy_ids }`
    // context so it can reject requests that target an academy the caller
    // does not belong to. Insertion point for the auth middleware is right
    // before each `await handleTextbookXxx(...)` call below.
    if (method === "POST" && url.pathname === "/textbook/pdf/upload-url") {
      const body = await readJson(req);
      await handleTextbookUploadUrl(body, res);
      return;
    }
    if (method === "POST" && url.pathname === "/textbook/pdf/finalize") {
      const body = await readJson(req);
      await handleTextbookFinalize(body, res);
      return;
    }
    if (method === "POST" && url.pathname === "/textbook/pdf/status") {
      const body = await readJson(req);
      await handleTextbookStatusPatch(body, res);
      return;
    }
    if (method === "GET" && url.pathname === "/textbook/pdf/download-url") {
      await handleTextbookDownloadUrl(url, res);
      return;
    }
    if (method === "GET" && url.pathname === "/textbook/pdf/page") {
      await handleTextbookPagePdf(url, res);
      return;
    }

    // Textbook VLM (test-only) — page-level problem number detection.
    if (method === "POST" && url.pathname === "/textbook/vlm/detect-problems") {
      const body = await readJson(req);
      await handleTextbookVlmDetectProblems(body, res);
      return;
    }

    // Textbook VLM — 목차(차례) 페이지에서 단원 트리 추출.
    if (method === "POST" && url.pathname === "/textbook/vlm/parse-toc") {
      const body = await readJson(req);
      await handleTextbookVlmParseToc(body, res);
      return;
    }

    // Textbook VLM — 쎈/RPM 중단원 본문의 A/B/C 파트 경계 분류.
    if (
      method === "POST" &&
      url.pathname === "/textbook/vlm/classify-problem-book-sections"
    ) {
      const body = await readJson(req);
      await handleTextbookVlmClassifyRpmSections(body, res);
      return;
    }

    // 구 RPM 전용 경로 호환.
    if (
      method === "POST" &&
      url.pathname === "/textbook/vlm/classify-rpm-sections"
    ) {
      const body = await readJson(req);
      await handleTextbookVlmClassifyRpmSections(body, res);
      return;
    }

    // Textbook VLM — 개념원리 필수유형: 본문 페이지 "풀이" 좌표 + 정답 추출.
    if (
      method === "POST" &&
      url.pathname === "/textbook/vlm/extract-body-solutions"
    ) {
      const body = await readJson(req);
      await handleTextbookVlmExtractBodySolutions(body, res);
      return;
    }

    // 중등 개념원리 — 해설 PDF에서 정답·풀이·서술형 채점 구조 통합 추출.
    if (
      method === "POST" &&
      url.pathname === "/textbook/vlm/extract-wonri-middle-solutions"
    ) {
      const body = await readJson(req);
      await handleTextbookVlmExtractWonriMiddleSolutions(body, res);
      return;
    }

    // Textbook crop batch upsert — writes PNG to Storage + row to
    // textbook_problem_crops. Used by the manager app's unit authoring dialog.
    if (method === "POST" && url.pathname === "/textbook/crops/batch-upsert") {
      const body = await readJson(req);
      await handleTextbookCropsBatchUpsert(body, res);
      return;
    }
    if (method === "POST" && url.pathname === "/textbook/crops/sync-scope") {
      const body = await readJson(req);
      await handleTextbookCropsSyncScope(body, res);
      return;
    }

    // VLM answer-key extraction — Stage 2.
    if (method === "POST" && url.pathname === "/textbook/vlm/extract-answers") {
      const body = await readJson(req);
      await handleTextbookVlmExtractAnswers(body, res);
      return;
    }

    // 수력충전 빠른 정답 지면 구조 — Stage 2 결정적 매칭.
    if (
      method === "POST" &&
      url.pathname === "/textbook/vlm/extract-answer-layout"
    ) {
      const body = await readJson(req);
      await handleTextbookVlmExtractAnswerLayout(body, res);
      return;
    }

    // VLM solution-reference detection — Stage 3.
    if (
      method === "POST" &&
      url.pathname === "/textbook/vlm/detect-solution-refs"
    ) {
      const body = await readJson(req);
      await handleTextbookVlmDetectSolutionRefs(body, res);
      return;
    }

    // 해설 지면의 소단원 블록 머리 목록 — Stage 3 준비.
    if (
      method === "POST" &&
      url.pathname === "/textbook/vlm/detect-solution-blocks"
    ) {
      const body = await readJson(req);
      await handleTextbookVlmDetectSolutionBlocks(body, res);
      return;
    }

    // Stage 2 sidecar upsert.
    if (
      method === "POST" &&
      url.pathname === "/textbook/answers/batch-upsert"
    ) {
      const body = await readJson(req);
      await handleTextbookAnswersBatchUpsert(body, res);
      return;
    }

    if (
      method === "POST" &&
      url.pathname === "/textbook/answers/render-assets/backfill"
    ) {
      const body = await readJson(req);
      await handleTextbookAnswerRenderAssetsBackfill(body, res);
      return;
    }

    if (
      method === "POST" &&
      url.pathname === "/answers/render-assets/backfill"
    ) {
      const body = await readJson(req);
      await handleUnifiedAnswerRenderAssetsBackfill(body, res);
      return;
    }

    if (
      method === "POST" &&
      url.pathname === "/answers/render-assets/resolve"
    ) {
      const body = await readJson(req);
      await handleUnifiedAnswerRenderAssetsResolve(body, res);
      return;
    }

    if (
      method === "POST" &&
      url.pathname === "/answers/render-assets/prebake-homework"
    ) {
      const body = await readJson(req);
      await handleHomeworkAnswerPrebake(body, res);
      return;
    }

    if (method === "POST" && url.pathname === "/textbook/answers/sync-pb") {
      const body = await readJson(req);
      await handleTextbookAnswersSyncProblemBank(body, res);
      return;
    }

    // 내신 시험지 → 교재 검수 테이블 준비.
    if (method === "POST" && url.pathname === "/pb/exam-review/prepare") {
      const body = await readJson(req);
      await handleExamReviewPrepare(body, res);
      return;
    }

    // 모의고사 구간 → 교재 검수 테이블 준비.
    if (method === "POST" && url.pathname === "/pb/mock-review/prepare") {
      const body = await readJson(req);
      await handleMockReviewPrepare(body, res);
      return;
    }

    // 모의고사 구간의 해설 위치 미리 계산(쓰기 없음).
    if (
      method === "POST" &&
      url.pathname === "/pb/mock-review/solution-preview"
    ) {
      const body = await readJson(req);
      await handleMockSolutionPreview(body, res);
      return;
    }

    // 확정한 모의고사 구간 공개.
    if (method === "POST" && url.pathname === "/pb/mock-review/publish") {
      const body = await readJson(req);
      await handleMockReviewPublish(body, res);
      return;
    }

    // Stage 3 sidecar upsert.
    if (
      method === "POST" &&
      url.pathname === "/textbook/solution-refs/batch-upsert"
    ) {
      const body = await readJson(req);
      await handleTextbookSolutionRefsBatchUpsert(body, res);
      return;
    }

    // 매니저 필기 탭: 학생 필기 렌더 이미지 AI 판단.
    if (method === "POST" && url.pathname === "/handwriting/review") {
      const body = await readJson(req);
      await handleHandwritingReview(body, res);
      return;
    }

    // Textbook authoring Stage 1/2/3 status and hard-delete operations.
    if (method === "POST" && url.pathname === "/textbook/stage/status") {
      const body = await readJson(req);
      await handleTextbookStageStatus(body, res);
      return;
    }
    if (method === "POST" && url.pathname === "/textbook/stage/delete") {
      const body = await readJson(req);
      await handleTextbookStageDelete(body, res);
      return;
    }

    // Delete an entire textbook — sweeps Storage (textbooks, textbook-crops,
    // resource-covers) and deletes the `resource_files` row (cascade).
    if (method === "POST" && url.pathname === "/textbook/book/delete") {
      const body = await readJson(req);
      await handleTextbookBookDelete(body, res);
      return;
    }

    notFound(res);
  } catch (err) {
    sendJson(res, 500, {
      ok: false,
      error: "internal_error",
      message: compact(err?.message || err),
    });
  }
}

const server = http.createServer((req, res) => {
  void handler(req, res);
});

// Think 개념 출처 원본 쪽 이미지. 본문 PDF 원본 캐시(ensureTextbookOriginalCached)를 함께 쓴다.
function startConceptPageWorker() {
  if (String(process.env.CONCEPT_PAGE_WORKER || "1").trim() === "0") return;
  const workerName = (
    process.env.CONCEPT_PAGE_WORKER_NAME || `pb-api@${os.hostname()}`
  ).slice(0, 80);
  createConceptPageWorker({
    store: createConceptPageStore(supa),
    workerName,
    contentKeyOf: textbookContentHashShort,
    ensureOriginal: ensureTextbookOriginalCached,
    renderPage: ({ srcPath, page, longEdge }) =>
      renderPdfPagePng({ execFile: execFileAsync, srcPath, page, longEdge }),
  }).start();
  console.log("[concept-page] worker started", JSON.stringify({ workerName }));
}

server.listen(API_PORT, API_HOST, () => {
  console.log(
    "[pb-api] listening",
    JSON.stringify({
      host: API_HOST,
      port: API_PORT,
      apiKeyRequired: Boolean(API_KEY),
    }),
  );
  startHomeworkAnswerPrebakeScanner();
  startConceptPageWorker();
});
