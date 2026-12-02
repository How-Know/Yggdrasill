import { createHash } from "node:crypto";

// 교재 검수의 반영 대기 값(확정 전 수정안)을 문제은행 문항 행에 덮어 V2 카드를 찍는다. DB 는 바꾸지 않는다.
// override 키: stem, choices, blank_choice_labels, common_stem, figure_assets, figure_layout, common_figure_layout, question_type,
// allow_objective, allow_subjective
export function applyQuestionOverride(row, override) {
  if (!row || !override || typeof override !== "object") return row;
  const out = { ...row };
  const meta = { ...(row.meta && typeof row.meta === "object" ? row.meta : {}) };
  if (typeof override.stem === "string") out.stem = override.stem;
  if (Array.isArray(override.choices)) out.choices = override.choices;
  if (typeof override.question_type === "string" && override.question_type.trim()) {
    out.question_type = override.question_type.trim();
  }
  if (typeof override.allow_objective === "boolean") out.allow_objective = override.allow_objective;
  if (typeof override.allow_subjective === "boolean") out.allow_subjective = override.allow_subjective;
  if (Array.isArray(override.figure_assets)) {
    meta.figure_assets = override.figure_assets;
    const count = new Set(
      override.figure_assets
        .map((a) => String(a?.figure_index ?? "").trim())
        .filter((v) => /^[1-9][0-9]*$/.test(v)),
    ).size;
    meta.figure_count = count;
    out.figure_refs = Array.from({ length: count }, () => "[그림]");
  }
  if (override.figure_layout && typeof override.figure_layout === "object") {
    meta.figure_layout = override.figure_layout;
  }
  // 표 모양 선지의 제목 행(2~4개)
  if (Array.isArray(override.blank_choice_labels)) {
    const labels = override.blank_choice_labels.map((v) => String(v ?? "").trim()).filter(Boolean);
    if (labels.length >= 2 && labels.length <= 4) meta.blank_choice_labels = labels;
  }
  const hasCommonStem = typeof override.common_stem === "string";
  const hasCommonLayout = override.common_figure_layout && typeof override.common_figure_layout === "object";
  if (hasCommonStem || hasCommonLayout) {
    const setModel = { ...(meta.set_model && typeof meta.set_model === "object" ? meta.set_model : {}) };
    if (hasCommonStem) {
      delete setModel.commonStem;
      setModel.common_stem = override.common_stem;
    }
    if (hasCommonLayout) setModel.common_figure_layout = override.common_figure_layout;
    meta.set_model = setModel;
  }
  out.meta = meta;
  return out;
}

// 덮어쓴 카드는 실제 문항 카드 캐시(card/<id>.png)를 덮지 않게 내용별 경로에 둔다.
export function overridePreviewKey(qid, override) {
  const hash = createHash("sha256").update(JSON.stringify(override ?? {})).digest("hex").slice(0, 16);
  return `${qid}-${hash}`;
}

const FIGURE_MARKER_RE = /\[\s*(?:그림|도형|도표)\s*\]|\[\[PB_FIG_/;

/// 자기 그림과 공통 그림을 둘 다 가진 세트 문항인가: 공통 발문과 본문에 모두 그림 자리가 있고, 세트 공통 그림은 아직 없다.
export function needsBorrowedCommonFigure(row) {
  const model = row?.meta?.set_model;
  if (!model || typeof model !== "object" || String(model.set_type || "") !== "independent_set") return false;
  if (!String(model.set_key || "").trim()) return false;
  if (Array.isArray(model.common_figure_assets) && model.common_figure_assets.length > 0) return false;
  return FIGURE_MARKER_RE.test(String(model.common_stem || "")) && FIGURE_MARKER_RE.test(String(row?.stem || ""));
}

/// 형제 문항들(반영 대기 값을 얹은 것) 가운데 본문에 그림 자리가 없고 그림을 가진 첫 문항의 그림이 공통 그림이다
/// (그 문항의 그림은 공통 그림을 잘라 둔 사본이다). 없으면 null.
export function commonFigureDonor(siblings) {
  for (const s of siblings || []) {
    const assets = Array.isArray(s?.meta?.figure_assets) ? s.meta.figure_assets : [];
    if (assets.length === 0 || FIGURE_MARKER_RE.test(String(s?.stem || ""))) continue;
    const layout = s.meta.figure_layout && typeof s.meta.figure_layout === "object" ? s.meta.figure_layout : {};
    return { assets, layout };
  }
  return null;
}

// 확정 전 카드: 자기 그림과 공통 그림을 둘 다 가진 세트 문항에 형제 문항의 공통 그림을 얹는다(DB 는 바꾸지 않는다).
// 확정하면 세트 공통 그림(set_model.common_figure_assets)이 생기지만, 그 전에는 이 문항 카드에 공통 그림을 그릴 값이 없어
// 공통 발문의 그림 자리가 비어 찍힌다(2016 고3 7월 나형 14번: 공통 그래프 + 주머니 그림).
// 돌려주는 값: { row, borrowed } — borrowed 는 카드 캐시 키에 넣을 그림 경로들(얹지 않았으면 null).
export async function borrowSetCommonFigure(supa, academyId, row) {
  if (!supa || !needsBorrowedCommonFigure(row)) return { row, borrowed: null };
  const model = row.meta.set_model;
  const { data: rows } = await supa
    .from("pb_questions")
    .select("id,question_uid,stem,meta,source_order")
    .eq("academy_id", academyId)
    .eq("document_id", row.document_id)
    .neq("id", row.id)
    .eq("meta->set_model->>set_key", String(model.set_key).trim())
    .order("source_order", { ascending: true });
  const siblings = Array.isArray(rows) ? rows : [];
  if (siblings.length === 0) return { row, borrowed: null };
  const uids = siblings.map((s) => String(s.question_uid || "").trim()).filter(Boolean);
  const stagedByUid = new Map();
  if (uids.length > 0) {
    const { data: crops } = await supa
      .from("textbook_problem_crops")
      .select("id,pb_question_uid")
      .in("pb_question_uid", uids);
    const cropIds = (crops || []).map((c) => c.id);
    if (cropIds.length > 0) {
      const { data: analyses } = await supa
        .from("textbook_problem_analyses")
        .select("crop_id,staged_changes")
        .in("crop_id", cropIds);
      for (const a of analyses || []) {
        const crop = (crops || []).find((c) => c.id === a.crop_id);
        if (crop && a.staged_changes && typeof a.staged_changes === "object") {
          stagedByUid.set(String(crop.pb_question_uid), a.staged_changes);
        }
      }
    }
  }
  const donor = commonFigureDonor(
    siblings.map((s) => applyQuestionOverride(s, stagedByUid.get(String(s.question_uid || "")) || null)),
  );
  if (!donor) return { row, borrowed: null };
  return {
    row: {
      ...row,
      meta: {
        ...row.meta,
        set_model: { ...model, common_figure_assets: donor.assets, common_figure_layout: donor.layout },
      },
    },
    borrowed: donor.assets.map((a) => String(a?.path || "")),
  };
}
