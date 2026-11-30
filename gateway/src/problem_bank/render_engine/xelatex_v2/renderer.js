/**
 * XeLaTeX-based question renderer.
 *
 * Two entry points:
 *   renderQuestionWithXeLatex   — single question -> PNG
 *   renderPdfWithXeLatex        — full document   -> PDF buffer
 */

import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';
import { randomUUID } from 'node:crypto';
import { execFile } from 'node:child_process';
import sharp from 'sharp';
import { readFigureBounds } from './figure_bounds.js';
import { checkXeLatexInstallation, getXeLatexBinary } from './check_installation.js';
import { resolveSchoolBranding } from '../school_branding.js';
import {
  approvedEngineFigureFor,
  figureFormatForProfile,
  isPrintableEngineTikz,
  pickEngineFigureVariant,
  storedFigurePosition,
} from '../../engine_figures.js';
import {
  buildTexSource,
  buildDocumentTexSource,
  buildAnswerTexSource,
  buildVisualQuestionList,
  effectiveStemSizePtFor,
  planAdditionalDependentSetSplits,
} from './template.js';

/**
 * data:<mime>;base64,<...> 형태의 로고 이미지를 workDir 내 파일로 저장하고 경로를 돌려준다.
 * XeLaTeX 은 data URL 을 직접 \includegraphics 로 읽지 못하므로 로컬 파일이 필요.
 * 반환: 절대경로 (저장 성공 시) 또는 ''.
 */
function materializeDataUrlLogo(dataUrl, workDir) {
  if (typeof dataUrl !== 'string') return '';
  const m = dataUrl.match(/^data:image\/(png|jpeg|jpg|gif|webp);base64,([A-Za-z0-9+/=]+)$/);
  if (!m) return '';
  const ext = (m[1] === 'jpeg' ? 'jpg' : m[1]).toLowerCase();
  const bytes = Buffer.from(m[2], 'base64');
  if (!bytes || bytes.length === 0) return '';
  const outPath = path.join(workDir, `academy-logo.${ext}`);
  try {
    fs.writeFileSync(outPath, bytes);
    return outPath;
  } catch (err) {
    console.warn('[xelatex] academy logo materialize failed:', err?.message || err);
    return '';
  }
}

async function normalizeFigureAssetForXeLatex(bytes, { keepMargins = false } = {}) {
  try {
    const meta = await sharp(bytes, { failOn: 'none' }).metadata();
    const width = Number(meta.width || 0);
    const height = Number(meta.height || 0);
    if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
      return { bytes, ext: '', mimeType: '' };
    }
    // keepMargins: 빈칸 자체가 원본 모양인 그림(빈칸 가운데 점 하나 등)은 흰 여백을 자르지 않는다.
    const flattened = sharp(bytes, { failOn: 'none' })
      .flatten({ background: { r: 255, g: 255, b: 255 } });
    const trimmed = await (keepMargins
      ? flattened
      : flattened.trim({ background: { r: 255, g: 255, b: 255 }, threshold: 10 }))
      .png({ compressionLevel: 9, adaptiveFiltering: true })
      .toBuffer();
    const trimmedMeta = await sharp(trimmed, { failOn: 'none' }).metadata();
    const trimmedWidth = Number(trimmedMeta.width || 0) || width;
    const trimmedHeight = Number(trimmedMeta.height || 0) || height;
    // 하단 잘림 방지: trim 으로 내용이 가장자리에 딱 붙으면, PDF 래스터화 단계에서
    //   그림 맨 아래 픽셀 줄이 드롭되어 잘려 보인다. 과거에는 하단 1~3px 에 흰색
    //   사각형을 "덮어써서(composite)" 처리했는데, 이는 좌표평면 격자 하단선처럼 실제
    //   내용을 지워버리는 부작용이 있었다. → 흰색 줄을 "추가(extend)" 하는 방식으로 변경.
    //   - 하단(및 안전상 상단)에 흰색 여백을 덧붙여 내용이 가장자리에 닿지 않게 한다.
    //   - 래스터화가 맨 아래 줄을 드롭해도 그건 추가한 여백이라 내용 손실이 없다.
    const pad = Math.max(2, Math.min(4, Math.round(trimmedHeight * 0.006)));
    const normalized = await sharp(trimmed, { failOn: 'none' })
      .extend({
        top: pad,
        bottom: pad,
        left: 0,
        right: 0,
        background: { r: 255, g: 255, b: 255, alpha: 1 },
      })
      .png({ compressionLevel: 9, adaptiveFiltering: true })
      .toBuffer();
    const normalizedMeta = await sharp(normalized, { failOn: 'none' }).metadata();
    return {
      bytes: normalized,
      ext: 'png',
      mimeType: 'image/png',
      width: Number(normalizedMeta.width || 0) || trimmedWidth,
      height: Number(normalizedMeta.height || 0) || (trimmedHeight + pad * 2),
    };
  } catch (_) {
    return { bytes, ext: '', mimeType: '' };
  }
}

// V2 loads a larger TeX preamble than V1. Tall manager-thumbnail documents
// (115mm × 800mm) can exceed 30 seconds on a cold font/package cache even when
// compilation is healthy, so align this with the API's 120-second PDF timeout.
const XELATEX_TIMEOUT_MS = 120_000;
const FIGURE_DOWNLOAD_CONCURRENCY = 4;
const FIGURE_DOWNLOAD_ATTEMPTS = 3;
let activeFigureDownloads = 0;
const pendingFigureDownloads = [];

async function withFigureDownloadSlot(action) {
  if (activeFigureDownloads >= FIGURE_DOWNLOAD_CONCURRENCY) {
    await new Promise((resolve) => pendingFigureDownloads.push(resolve));
  }
  activeFigureDownloads += 1;
  try {
    return await action();
  } finally {
    activeFigureDownloads -= 1;
    pendingFigureDownloads.shift()?.();
  }
}

async function downloadFigureAsset(supabaseClient, bucket, storagePath) {
  let lastError = null;
  for (let attempt = 1; attempt <= FIGURE_DOWNLOAD_ATTEMPTS; attempt += 1) {
    try {
      const result = await withFigureDownloadSlot(() =>
        supabaseClient.storage.from(bucket).download(storagePath));
      if (!result?.error && result?.data) return result.data;
      lastError = result?.error || new Error('empty storage response');
    } catch (err) {
      lastError = err;
    }
    if (attempt < FIGURE_DOWNLOAD_ATTEMPTS) {
      await new Promise((resolve) => setTimeout(resolve, 150 * attempt));
    }
  }
  throw new Error(
    `figure download failed after ${FIGURE_DOWNLOAD_ATTEMPTS} attempts: ` +
    `${bucket}/${storagePath} (${lastError?.message || lastError || 'unknown error'})`,
  );
}

async function waitForFile(filePath, timeoutMs = 3000) {
  const started = Date.now();
  while (Date.now() - started <= timeoutMs) {
    if (fs.existsSync(filePath)) return true;
    await new Promise((resolve) => setTimeout(resolve, 80));
  }
  return fs.existsSync(filePath);
}

/** xelatex 로그에서 오류 줄("! …")과 그 위치("l.123 …")만 뽑는다. 없으면 빈 문자열. */
export function texErrorSummary(log) {
  const lines = String(log || '').split(/\r?\n/);
  const at = lines.findIndex((line) => line.startsWith('!'));
  if (at < 0) return '';
  const where = lines.slice(at + 1, at + 12).find((line) => /^l\.\d+/.test(line)) || '';
  return [lines[at], where].map((line) => line.trim()).filter(Boolean).join(' / ').slice(0, 400);
}

function runXeLatex(texPath, outDir) {
  const bin = getXeLatexBinary();
  const baseName = path.basename(texPath, '.tex');
  const logPath = path.join(outDir, `${baseName}.log`);
  return new Promise((resolve, reject) => {
    execFile(
      bin,
      [
        '-interaction=nonstopmode',
        '-halt-on-error',
        `-output-directory=${outDir}`,
        texPath,
      ],
      { timeout: XELATEX_TIMEOUT_MS, cwd: outDir, windowsHide: true },
      (err, stdout, stderr) => {
        if (err) {
          let logTail = '';
          if (fs.existsSync(logPath)) {
            logTail = fs.readFileSync(logPath, 'utf-8').slice(-4000);
          }
          const texSnippet = fs.existsSync(texPath)
            ? fs.readFileSync(texPath, 'utf-8').slice(0, 2000)
            : '';
          console.error('[xelatex] compilation failed\n--- .tex head ---\n' + texSnippet + '\n--- log tail ---\n' + logTail);
          // 호출한 쪽은 메시지 앞부분만 남긴다. 긴 명령줄보다 TeX 오류 줄을 먼저 둔다.
          const summary = texErrorSummary(logTail);
          reject(new Error(`xelatex failed: ${summary ? `${summary} :: ` : ''}${err.message}\n--- log tail ---\n${logTail}`));
        } else {
          resolve({ stdout, stderr });
        }
      },
    );
  });
}

const TEX_SP_PER_PT = 65536;

function parsePairAnchorPositions(auxPath) {
  if (!fs.existsSync(auxPath)) return {};
  const text = fs.readFileSync(auxPath, 'utf-8');
  const positions = {};
  for (const line of text.split(/\r?\n/)) {
    const labelMatch = line.match(/\\zref@newlabel\{([^}]+)\}\{(.+)\}/);
    if (!labelMatch) continue;
    const id = labelMatch[1];
    if (!/^pair-[A-Z]+-\d+-[LR]$/.test(id)) continue;
    const payload = labelMatch[2];
    const x = Number.parseInt((payload.match(/\\posx\{(-?\d+)\}/) || [])[1] || '', 10);
    const y = Number.parseInt((payload.match(/\\posy\{(-?\d+)\}/) || [])[1] || '', 10);
    const page = Number.parseInt((payload.match(/\\abspage\{(-?\d+)\}/) || payload.match(/\\page\{(-?\d+)\}/) || [])[1] || '', 10);
    if (!Number.isFinite(x) || !Number.isFinite(y)) continue;
    positions[id] = {
      id,
      x,
      y,
      page: Number.isFinite(page) ? page : null,
    };
  }
  return positions;
}

function computePairAnchorOffsets(positions, {
  thresholdPt = 0.2,
  maxOffsetPt = 30,
} = {}) {
  const rows = new Map();
  for (const [id, pos] of Object.entries(positions || {})) {
    const match = id.match(/^pair-([A-Z]+)-(\d+)-([LR])$/);
    if (!match) continue;
    const rowKey = `${match[1]}-${match[2]}`;
    const side = match[3];
    if (!rows.has(rowKey)) rows.set(rowKey, {});
    rows.get(rowKey)[side] = pos;
  }

  const offsets = {};
  const summary = [];
  for (const [rowKey, row] of rows.entries()) {
    if (!row.L || !row.R) continue;
    if (row.L.page !== null && row.R.page !== null && row.L.page !== row.R.page) continue;
    const deltaSp = row.L.y - row.R.y;
    const deltaPt = Math.abs(deltaSp) / TEX_SP_PER_PT;
    if (!Number.isFinite(deltaPt) || deltaPt < thresholdPt) continue;
    const clamped = Math.min(maxOffsetPt, deltaPt);
    const targetId = deltaSp > 0 ? row.L.id : row.R.id;
    offsets[targetId] = Number(clamped.toFixed(3));
    summary.push({
      rowKey,
      targetId,
      deltaPt: Number(deltaPt.toFixed(3)),
      appliedPt: offsets[targetId],
    });
  }
  return { offsets, summary };
}

function renderPdfPageWithPdftoppm(pdfPath, outDir, {
  dpi = 220,
  baseName = 'answer-page',
} = {}) {
  const pngBase = path.join(outDir, baseName);
  return new Promise((resolve, reject) => {
    execFile(
      'pdftoppm',
      ['-f', '1', '-singlefile', '-png', '-r', String(dpi), pdfPath, pngBase],
      { timeout: 120_000, cwd: outDir, windowsHide: true },
      (err) => {
        if (err) {
          reject(new Error(`pdftoppm failed: ${err.message}`));
          return;
        }
        const pngPath = `${pngBase}.png`;
        if (!fs.existsSync(pngPath)) {
          reject(new Error('pdftoppm produced no PNG output.'));
          return;
        }
        resolve(fs.readFileSync(pngPath));
      },
    );
  });
}

/**
 * Download figure assets from Supabase Storage into the XeLaTeX work
 * directory so that \includegraphics can reference them as local files.
 * Populates question.figure_local_paths = string[] on each question.
 */
export async function hydrateFiguresForXeLatex(
  questions,
  supabaseClient,
  workDir,
  { engineFigures = true, figureFormat = '' } = {},
) {
  if (!supabaseClient || !workDir) return { appliedCount: 0, engineFigureCount: 0 };
  let appliedCount = 0;
  let engineFigureCount = 0;
  for (const q of questions) {
    q.figure_local_paths = [];
    q.figure_local_infos = [];
    q.common_figure_local_paths = [];
    q.common_figure_local_infos = [];
    q.answer_figure_local_paths = [];
    q.answer_figure_local_infos = [];
    q.explanation_figure_local_paths = [];
    q.explanation_figure_local_infos = [];
    const meta = q.meta && typeof q.meta === 'object' ? q.meta : {};
    const model = meta.set_model && typeof meta.set_model === 'object'
      ? meta.set_model
      : {};
    const delivery = meta.delivery_unit && typeof meta.delivery_unit === 'object'
      ? meta.delivery_unit
      : {};
    const deliverySource = delivery.source_meta && typeof delivery.source_meta === 'object'
      ? delivery.source_meta
      : {};
    const assetSets = [
      {
        assets: Array.isArray(meta.figure_assets) ? meta.figure_assets : [],
        paths: q.figure_local_paths,
        infos: q.figure_local_infos,
        prefix: 'fig',
      },
      {
        assets: Array.isArray(model.common_figure_assets)
          ? model.common_figure_assets
          : (Array.isArray(deliverySource.common_figure_assets)
              ? deliverySource.common_figure_assets
              : []),
        paths: q.common_figure_local_paths,
        infos: q.common_figure_local_infos,
        prefix: 'common-fig',
      },
      {
        assets: Array.isArray(meta.answer_figure_assets)
          ? meta.answer_figure_assets
          : [],
        paths: q.answer_figure_local_paths,
        infos: q.answer_figure_local_infos,
        prefix: 'answer-fig',
      },
      {
        assets: Array.isArray(q.explanation_figure_assets)
          ? q.explanation_figure_assets
          : [],
        paths: q.explanation_figure_local_paths,
        infos: q.explanation_figure_local_infos,
        prefix: 'expl-fig',
      },
    ];

    for (const set of assetSets) {
      const assets = set.assets;
      if (assets.length === 0) continue;

      // figure_index 기준 중복 제거 시 approved=true 를 우선, 동률이면 created_at 최신 우선.
      const byIdx = new Map();
      for (const a of assets) {
        const idx = Number.parseInt(String(a?.figure_index ?? ''), 10);
        if (!Number.isFinite(idx) || idx <= 0) continue;
        const prev = byIdx.get(idx);
        if (!prev) { byIdx.set(idx, a); continue; }
        const prevApproved = prev?.approved === true ? 1 : 0;
        const curApproved = a?.approved === true ? 1 : 0;
        if (curApproved > prevApproved) { byIdx.set(idx, a); continue; }
        if (curApproved < prevApproved) continue;
        const prevCreated = String(prev?.created_at || '');
        const curCreated = String(a?.created_at || '');
        if (curCreated.localeCompare(prevCreated) > 0) byIdx.set(idx, a);
      }
      const deduped = [...byIdx.values()].sort(
        (a, b) => (a.figure_index || 0) - (b.figure_index || 0),
      );

      let ordinal = 0;
      for (const asset of deduped) {
        const bucket = String(asset?.bucket || '').trim();
        const storagePath = String(asset?.path || '').trim();
        if (!bucket || !storagePath) continue;
        // 그림 엔진으로 다시 그려 승인한 그림이 있으면 원본 대신 그 벡터 그림을 쓴다.
        //   받지 못하면 인쇄를 멈추지 않고 원본 그림으로 찍는다.
        const engineFigure = engineFigures && set.prefix === 'fig'
          ? approvedEngineFigureFor(meta, asset)
          : null;
        if (engineFigure) {
          // 크기 표대로 다시 그린 그림이 이 양식 × 자리에 있으면 그것을, 없으면 제 크기 그림을 쓴다.
          const sizedFigure = pickEngineFigureVariant(engineFigure, {
            format: figureFormat,
            position: storedFigurePosition(meta, engineFigure.figureIndex, ordinal + 1),
          });
          try {
            const data = await downloadFigureAsset(
              supabaseClient,
              engineFigure.bucket,
              sizedFigure.pdfPath,
            );
            const pdfBytes = Buffer.from(await data.arrayBuffer());
            if (pdfBytes.subarray(0, 5).toString('latin1') !== '%PDF-') {
              throw new Error('not a PDF file');
            }
            const qid = q.id || q.question_uid || randomUUID();
            const filePath = path.join(workDir, `${set.prefix}-${qid}-${engineFigure.figureIndex}.pdf`);
            fs.writeFileSync(filePath, pdfBytes);
            // 그리는 글(TikZ)이 있으면 함께 받아 둔다. 인쇄 문서가 직접 조판해 그림 속 글자가 본문 글꼴로 찍힌다.
            //   받지 못했거나 넣으면 안 되는 글이면 위의 PDF 로 찍는다.
            let tikzFilePath = '';
            if (sizedFigure.tikzPath) {
              try {
                const tikzData = await downloadFigureAsset(
                  supabaseClient,
                  engineFigure.bucket,
                  sizedFigure.tikzPath,
                );
                const tikzText = Buffer.from(await tikzData.arrayBuffer()).toString('utf8');
                if (!isPrintableEngineTikz(tikzText)) throw new Error('not an engine drawing');
                tikzFilePath = path.join(workDir, `${set.prefix}-${qid}-${engineFigure.figureIndex}.tikz`);
                fs.writeFileSync(tikzFilePath, tikzText);
              } catch (err) {
                tikzFilePath = '';
                console.warn(
                  `[xelatex] engine figure drawing unavailable, using its PDF ` +
                  `q=${q.id || q.question_uid || 'unknown'} idx=${engineFigure.figureIndex}: ${err?.message || err}`,
                );
              }
            }
            ordinal += 1;
            set.paths.push(filePath);
            set.infos.push({
              path: filePath,
              assetKey: `idx:${engineFigure.figureIndex}`,
              itemId: String(asset?.item_id || '').trim(),
              figureIndex: engineFigure.figureIndex,
              ordinal,
              mimeType: 'application/pdf',
              // 줄 수 어림에는 가로세로 비율만 쓰인다.
              widthPx: (!sizedFigure.sized && engineFigure.widthPx) || Math.round(sizedFigure.widthEm * 100),
              heightPx: (!sizedFigure.sized && engineFigure.heightPx) || Math.round(sizedFigure.heightEm * 100),
              // 엔진 그림은 본문 글자 크기에 맞춰 그려져 있어 받은 그림의 제 크기로 찍는다(figure_layout.js).
              engineFigure: {
                figureId: engineFigure.figureId,
                widthEm: sizedFigure.widthEm,
                heightEm: sizedFigure.heightEm,
                sized: sizedFigure.sized,
                ...(tikzFilePath ? { tikzPath: tikzFilePath } : {}),
              },
            });
            appliedCount += 1;
            engineFigureCount += 1;
            continue;
          } catch (err) {
            console.warn(
              `[xelatex] engine figure unavailable, using the original ` +
              `q=${q.id || q.question_uid || 'unknown'} idx=${engineFigure.figureIndex}: ${err?.message || err}`,
            );
          }
        }
        try {
          const data = await downloadFigureAsset(
            supabaseClient,
            bucket,
            storagePath,
          );
          const downloadedBytes = Buffer.from(await data.arrayBuffer());
          const normalizedFigure = await normalizeFigureAssetForXeLatex(downloadedBytes, {
            keepMargins: asset?.keep_margins === true,
          });
          const ext = normalizedFigure.ext
            || (asset.mime_type || 'image/png').split('/').pop()
            || 'png';
          const qid = q.id || q.question_uid || randomUUID();
          const filename = `${set.prefix}-${qid}-${asset.figure_index || 0}.${ext}`;
          const filePath = path.join(workDir, filename);
          fs.writeFileSync(filePath, normalizedFigure.bytes);
          ordinal += 1;
          const figIdx = Number.parseInt(String(asset?.figure_index ?? ''), 10);
          const assetKey = Number.isFinite(figIdx) && figIdx > 0
            ? `idx:${figIdx}`
            : (asset?.path ? `path:${asset.path}` : `ord:${ordinal}`);
          set.paths.push(filePath);
          set.infos.push({
            path: filePath,
            assetKey,
            // HWPX binaryItemIDRef. 본문의 [[PB_FIG_<id>]] 토큰 치환 시 item_id 일치하는
            //   asset 을 직접 선택하는 용도. figure_worker 가 생성 시 보존하고, 이 값이
            //   존재하면 순서·개수 추측을 완전히 우회한다.
            itemId: String(asset?.item_id || '').trim(),
            figureIndex: Number.isFinite(figIdx) && figIdx > 0 ? figIdx : ordinal,
            ordinal,
            mimeType: normalizedFigure.mimeType || asset.mime_type || 'image/png',
            widthPx: Number(normalizedFigure.width || asset?.width_px || asset?.width || 0) || null,
            heightPx: Number(normalizedFigure.height || asset?.height_px || asset?.height || 0) || null,
          });
          appliedCount += 1;
        } catch (err) {
          const message =
            `[xelatex] ${set.prefix} hydration failed ` +
            `q=${q.id || q.question_uid || 'unknown'}: ${err?.message || err}`;
          if (set.prefix === 'answer-fig' || set.prefix === 'expl-fig') {
            console.warn(message);
            continue;
          }
          throw new Error(message);
        }
      }
    }
  }
  return { appliedCount, engineFigureCount };
}

function ensureInstalled() {
  return checkXeLatexInstallation().then((status) => {
    if (!status.installed) {
      throw new Error(
        'XeLaTeX이 설치되어 있지 않습니다. TeX Live를 설치해주세요.\n' +
        '다운로드: https://mirror.ctan.org/systems/texlive/tlnet/install-tl-windows.exe\n' +
        `상세: ${status.error || 'xelatex not found in PATH'}`,
      );
    }
    return status;
  });
}

function countPdfPages(pdfPath) {
  try {
    const logPath = pdfPath.replace(/\.pdf$/i, '.log');
    if (fs.existsSync(logPath)) {
      const logStr = fs.readFileSync(logPath, 'utf-8');
      const logMatch = logStr.match(/Output written on [\s\S]*?\((\d+)\s+pages?\)/i);
      if (logMatch) {
        const count = Number.parseInt(logMatch[1], 10);
        if (Number.isFinite(count) && count > 0) return count;
      }
    }
  } catch (_) {
    // ignore log read failure
  }
  const buf = fs.readFileSync(pdfPath);
  const str = buf.toString('latin1');
  const matches = str.match(/\/Type\s*\/Page(?!s)/g);
  if (matches && matches.length > 0) return matches.length;
  const countMatches = [...str.matchAll(/\/Count\s+(\d+)/g)]
    .map((m) => Number.parseInt(m[1], 10))
    .filter((n) => Number.isFinite(n) && n > 0);
  if (countMatches.length > 0) return Math.max(...countMatches);
  return 1;
}

function normalizeHexColor(raw, fallback = 'EAF2F7') {
  const cleaned = String(raw || fallback).replace(/[^0-9A-Fa-f]/g, '').slice(0, 6);
  return cleaned.length === 6 ? cleaned.toUpperCase() : fallback;
}

async function makeWhiteBackgroundTransparent(pngBuffer, {
  textColor = 'EAF2F7',
  backgroundColor = '151C21',
  transparent = true,
  paddingPx = 12,
  topPaddingPx = 22,
  bottomPaddingPx = 14,
  alphaGamma = 0.68,
  cropAlphaThreshold = 3,
  topBleedPx = 0,
  strokePx = 0,
  // false 면 잉크 기준 크롭을 생략하고 페이지(=TeX 콘텐츠 박스) 전체를 유지한다.
  // uniform-line 렌더에서 줄 스트럿이 만든 고정 높이를 보존하기 위한 모드.
  cropToInk = true,
} = {}) {
  const color = normalizeHexColor(textColor);
  const rgb = [
    Number.parseInt(color.slice(0, 2), 16),
    Number.parseInt(color.slice(2, 4), 16),
    Number.parseInt(color.slice(4, 6), 16),
  ];
  const background = normalizeHexColor(backgroundColor, '151C21');
  const bgRgb = [
    Number.parseInt(background.slice(0, 2), 16),
    Number.parseInt(background.slice(2, 4), 16),
    Number.parseInt(background.slice(4, 6), 16),
  ];
  const { data, info } = await sharp(pngBuffer)
    .ensureAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  const { width, height, channels } = info;
  const alphaData = new Uint8Array(width * height);
  let minX = width;
  let minY = height;
  let maxX = -1;
  let maxY = -1;
  const safeGamma = Number.isFinite(Number(alphaGamma))
    ? Math.max(0.35, Math.min(1.2, Number(alphaGamma)))
    : 0.68;

  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const idx = (y * width + x) * channels;
      const r = data[idx];
      const g = data[idx + 1];
      const b = data[idx + 2];
      const darkness = 255 - Math.min(r, g, b);
      const normalized = Math.max(0, Math.min(1, darkness / 255));
      const alpha = normalized <= 0
        ? 0
        : Math.max(0, Math.min(255, Math.round(255 * Math.pow(normalized, safeGamma))));
      alphaData[y * width + x] = alpha;
      if (alpha > cropAlphaThreshold) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }

  const radius = Math.max(0, Math.min(2, Math.round(Number(strokePx) || 0)));
  const finalAlphaData = radius > 0 ? new Uint8Array(alphaData) : alphaData;
  if (radius > 0) {
    for (let y = 0; y < height; y += 1) {
      for (let x = 0; x < width; x += 1) {
        let maxAlpha = alphaData[y * width + x];
        for (let dy = -radius; dy <= radius; dy += 1) {
          const yy = y + dy;
          if (yy < 0 || yy >= height) continue;
          for (let dx = -radius; dx <= radius; dx += 1) {
            const xx = x + dx;
            if (xx < 0 || xx >= width) continue;
            const candidate = alphaData[yy * width + xx];
            if (candidate > maxAlpha) maxAlpha = candidate;
          }
        }
        finalAlphaData[y * width + x] = maxAlpha;
        if (maxAlpha > cropAlphaThreshold) {
          if (x < minX) minX = x;
          if (y < minY) minY = y;
          if (x > maxX) maxX = x;
          if (y > maxY) maxY = y;
        }
      }
    }
  }

  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const idx = (y * width + x) * channels;
      const alpha = finalAlphaData[y * width + x];
      if (transparent) {
        data[idx] = rgb[0];
        data[idx + 1] = rgb[1];
        data[idx + 2] = rgb[2];
        data[idx + 3] = alpha;
      } else {
        const a = alpha / 255;
        data[idx] = Math.round((rgb[0] * a) + (bgRgb[0] * (1 - a)));
        data[idx + 1] = Math.round((rgb[1] * a) + (bgRgb[1] * (1 - a)));
        data[idx + 2] = Math.round((rgb[2] * a) + (bgRgb[2] * (1 - a)));
        data[idx + 3] = 255;
      }
    }
  }

  if (!cropToInk) {
    minX = 0;
    minY = 0;
    maxX = width - 1;
    maxY = height - 1;
  }

  if (maxX < minX || maxY < minY) {
    const empty = await sharp({
      create: {
        width: 16,
        height: 16,
        channels: 4,
        background: transparent
          ? { r: 0, g: 0, b: 0, alpha: 0 }
          : { r: bgRgb[0], g: bgRgb[1], b: bgRgb[2], alpha: 1 },
      },
    }).png({ compressionLevel: 9 }).toBuffer();
    return { pngBuffer: empty, width: 16, height: 16 };
  }

  const safeTopBleedPx = Math.max(0, Math.min(8, Math.round(Number(topBleedPx) || 0)));
  const desiredTop = minY - topPaddingPx - safeTopBleedPx;
  const left = Math.max(0, minX - paddingPx);
  const top = Math.max(0, desiredTop);
  const right = Math.min(width - 1, maxX + paddingPx);
  const bottom = Math.min(height - 1, maxY + bottomPaddingPx);
  const cropWidth = Math.max(1, right - left + 1);
  const cropHeight = Math.max(1, bottom - top + 1);
  const extendTop = desiredTop < 0
    ? Math.min(safeTopBleedPx, Math.round(-desiredTop))
    : 0;
  const extendBackground = transparent
    ? { r: 0, g: 0, b: 0, alpha: 0 }
    : { r: bgRgb[0], g: bgRgb[1], b: bgRgb[2], alpha: 1 };
  let pipeline = sharp(data, { raw: { width, height, channels } })
    .extract({ left, top, width: cropWidth, height: cropHeight });
  if (extendTop > 0) {
    pipeline = pipeline.extend({
      top: extendTop,
      bottom: 0,
      left: 0,
      right: 0,
      background: extendBackground,
    });
  }
  const output = await pipeline
    .png({ compressionLevel: 9, adaptiveFiltering: true })
    .toBuffer();
  return { pngBuffer: output, width: cropWidth, height: cropHeight + extendTop };
}

async function cropOpaqueBackground(pngBuffer, {
  backgroundColor = '151C21',
  paddingPx = 12,
  topPaddingPx = 22,
  bottomPaddingPx = 14,
  cropThreshold = 3,
} = {}) {
  const background = normalizeHexColor(backgroundColor, '151C21');
  const bgRgb = [
    Number.parseInt(background.slice(0, 2), 16),
    Number.parseInt(background.slice(2, 4), 16),
    Number.parseInt(background.slice(4, 6), 16),
  ];
  const { data, info } = await sharp(pngBuffer)
    .ensureAlpha()
    .raw()
    .toBuffer({ resolveWithObject: true });
  const { width, height, channels } = info;
  let minX = width;
  let minY = height;
  let maxX = -1;
  let maxY = -1;
  const threshold = Math.max(0, Math.min(64, Number(cropThreshold) || 3));

  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const idx = (y * width + x) * channels;
      const diff = Math.max(
        Math.abs(data[idx] - bgRgb[0]),
        Math.abs(data[idx + 1] - bgRgb[1]),
        Math.abs(data[idx + 2] - bgRgb[2]),
      );
      data[idx + 3] = 255;
      if (diff > threshold) {
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }

  if (maxX < minX || maxY < minY) {
    const empty = await sharp({
      create: {
        width: 16,
        height: 16,
        channels: 4,
        background: { r: bgRgb[0], g: bgRgb[1], b: bgRgb[2], alpha: 1 },
      },
    }).png({ compressionLevel: 9 }).toBuffer();
    return { pngBuffer: empty, width: 16, height: 16 };
  }

  const left = Math.max(0, minX - paddingPx);
  const top = Math.max(0, minY - topPaddingPx);
  const right = Math.min(width - 1, maxX + paddingPx);
  const bottom = Math.min(height - 1, maxY + bottomPaddingPx);
  const cropWidth = Math.max(1, right - left + 1);
  const cropHeight = Math.max(1, bottom - top + 1);
  const output = await sharp(data, { raw: { width, height, channels } })
    .extract({ left, top, width: cropWidth, height: cropHeight })
    .png({ compressionLevel: 9, adaptiveFiltering: true })
    .toBuffer();
  return { pngBuffer: output, width: cropWidth, height: cropHeight };
}

// --- Single question -> PNG ---

export async function renderQuestionWithXeLatex({
  question,
  viewportWidth = 400,
  deviceScaleFactor = 3,
  fontFamily,
  fontBold,
  renderConfig,
}) {
  await ensureInstalled();

  const workDir = path.join(os.tmpdir(), `pb-xelatex-${randomUUID()}`);
  fs.mkdirSync(workDir, { recursive: true });

  const texPath = path.join(workDir, 'question.tex');
  const pdfPath = path.join(workDir, 'question.pdf');

  try {
    const texSource = buildTexSource(question, {
      fontFamily,
      fontBold,
      previewIndependentSetCommonStem:
        renderConfig?.previewIndependentSetCommonStem === true
        || renderConfig?.preview_independent_set_common_stem === true,
    });
    fs.writeFileSync(texPath, texSource, 'utf-8');
    await runXeLatex(texPath, workDir);

    // \pageref{LastPage} (모의고사 페이지박스) 는 2-pass 가 필요하다.
    // - 1-pass 에서는 .aux 에 LastPage 라벨이 기록되지 않아 "??" 로 렌더.
    // - 2-pass 에서 .aux 로부터 참조 해석 → 정확한 총 페이지 수 출력.
    // 문서 내에 LastPage 참조가 포함된 경우에만 한번 더 돌려 비용을 줄인다.
    const needsSecondPass = /\\pageref\{LastPage\}/.test(texSource)
      || /\\usepackage\{lastpage\}/.test(texSource);
    if (needsSecondPass) {
      await runXeLatex(texPath, workDir);
    }

    if (!(await waitForFile(pdfPath))) {
      throw new Error('XeLaTeX produced no PDF output.');
    }

    const pagePng = await renderPdfPageWithPdftoppm(pdfPath, workDir, {
      dpi: Math.max(150, Math.round(110 * Number(deviceScaleFactor || 3))),
      baseName: 'question-page',
    });
    const { pngBuffer } = await cropOpaqueBackground(pagePng, {
      paddingPx: 0,
      topPaddingPx: 0,
      bottomPaddingPx: 0,
    });
    return { pngBuffer, texSource };
  } finally {
    // 디버그 모드: PB_XELATEX_KEEP_WORKDIR=1 이면 workDir 을 삭제하지 않고 보존.
    //   .tex / .log 파일을 직접 열어볼 수 있도록 (프로덕션에서는 환경변수 설정 안 함).
    // [임시 DEBUG] 원인 파악을 위해 항상 workDir 을 유지. 원인 확인 후 원복 예정.
    // if (!process.env.PB_XELATEX_KEEP_WORKDIR) {
    //   fs.rmSync(workDir, { recursive: true, force: true });
    // } else {
      console.log('[pb-xelatex-doc] workDir kept for debug:', workDir);
    // }
  }
}

// --- Answer fragment -> transparent PNG ---

export async function renderAnswerWithXeLatex({
  answer,
  viewportWidth = 640,
  deviceScaleFactor = 3,
  fontFamily,
  fontBold,
  fontRegularPath = '',
  fontSizePt = 19,
  maxWidthCm = 13.5,
  textColor = 'EAF2F7',
  backgroundColor = '151C21',
  transparent = true,
  transparentOptions = {},
  uniformLineBox = false,
  answerFigureAssets = [],
  answerFigureLayout = null,
  answerFigureLocalPaths = [],
  supabaseClient = null,
}) {
  await ensureInstalled();

  const workDir = path.join(os.tmpdir(), `pb-xelatex-answer-${randomUUID()}`);
  fs.mkdirSync(workDir, { recursive: true });

  const texPath = path.join(workDir, 'answer.tex');
  const pdfPath = path.join(workDir, 'answer.pdf');

  try {
    let localPaths = Array.isArray(answerFigureLocalPaths)
      ? answerFigureLocalPaths.filter((p) => String(p || '').trim())
      : [];
    if (
      localPaths.length === 0
      && supabaseClient
      && Array.isArray(answerFigureAssets)
      && answerFigureAssets.length > 0
    ) {
      const hydrateQuestion = {
        id: 'answer-fig',
        meta: {
          answer_figure_assets: answerFigureAssets,
          ...(answerFigureLayout && typeof answerFigureLayout === 'object'
            ? { answer_figure_layout: answerFigureLayout }
            : {}),
        },
      };
      await hydrateFiguresForXeLatex([hydrateQuestion], supabaseClient, workDir);
      localPaths = Array.isArray(hydrateQuestion.answer_figure_local_paths)
        ? hydrateQuestion.answer_figure_local_paths
        : [];
    }
    const texSource = buildAnswerTexSource(answer, {
      fontFamily,
      fontBold,
      fontRegularPath,
      fontSizePt,
      maxWidthCm,
      // V10 path: render black on white first, then reuse the established
      // alpha/composite pass that looked better in the right sheet.
      textColor: '000000',
      backgroundColor: 'FFFFFF',
      uniformLineBox,
      answerFigureLocalPaths: localPaths,
      answerFigureLayout,
    });
    fs.writeFileSync(texPath, texSource, 'utf-8');
    await runXeLatex(texPath, workDir);

    if (!(await waitForFile(pdfPath))) {
      throw new Error('XeLaTeX produced no PDF output.');
    }

    const dpi = Math.max(160, Math.round(72 * Number(deviceScaleFactor || 3)));
    let whitePng;
    try {
      whitePng = await renderPdfPageWithPdftoppm(pdfPath, workDir, { dpi });
    } catch (err) {
      console.warn('[pb-xelatex-answer] pdftoppm failed, falling back to chrome:', err?.message || err);
      const { renderHtmlToImageBuffer } = await import('../chrome/render_pdf.js');
      const pdfData = fs.readFileSync(pdfPath);
      const base64 = pdfData.toString('base64');
      const html = `<!DOCTYPE html><html><head>
<style>*{margin:0;padding:0}html,body{width:${viewportWidth}px;background:white;overflow:hidden}</style>
</head><body>
<embed src="data:application/pdf;base64,${base64}" type="application/pdf" width="100%">
</body></html>`;
      whitePng = await renderHtmlToImageBuffer(html, viewportWidth, deviceScaleFactor);
    }
    const renderedPng = await makeWhiteBackgroundTransparent(whitePng, {
      textColor,
      backgroundColor,
      transparent,
      ...transparentOptions,
    });
    return {
      ...renderedPng,
      pixelRatio: Number(deviceScaleFactor || 3),
      texSource,
    };
  } finally {
    if (!process.env.PB_XELATEX_KEEP_WORKDIR) {
      fs.rmSync(workDir, { recursive: true, force: true });
    } else {
      console.log('[pb-xelatex-answer] workDir kept for debug:', workDir);
    }
  }
}

// --- Full document -> PDF buffer ---

// 측정 패스가 남긴 `measure.hgt` 를 파싱한다.
//   Q<i>:<ht>pt:<dp>pt / NORMALH:<pt>pt / TITLEH:<pt>pt / COLW:<pt>pt
// 반환: { heightsPt, normalColumnHeightPt, titleColumnHeightPt, columnWidthPt } | null
function parseSlotMeasureFile(hgtPath) {
  if (!fs.existsSync(hgtPath)) return null;
  const text = fs.readFileSync(hgtPath, 'utf-8');
  const heightsPt = [];
  let normalH = null;
  let titleH = null;
  let colW = null;
  let bodyTop = null;
  let bodyLeft = null;
  for (const line of text.split(/\r?\n/)) {
    let m = line.match(/^Q(\d+):(-?[\d.]+)pt:(-?[\d.]+)pt/);
    if (m) {
      heightsPt[Number(m[1])] = Number(m[2]) + Number(m[3]);
      continue;
    }
    m = line.match(/^NORMALH:(-?[\d.]+)pt/);
    if (m) { normalH = Number(m[1]); continue; }
    m = line.match(/^TITLEH:(-?[\d.]+)pt/);
    if (m) { titleH = Number(m[1]); continue; }
    m = line.match(/^COLW:(-?[\d.]+)pt/);
    if (m) { colW = Number(m[1]); continue; }
    m = line.match(/^BODYTOP:(-?[\d.]+)pt/);
    if (m) { bodyTop = Number(m[1]); continue; }
    m = line.match(/^BODYLEFT:(-?[\d.]+)pt/);
    if (m) { bodyLeft = Number(m[1]); continue; }
  }
  if (heightsPt.length === 0 || !Number.isFinite(normalH) || normalH <= 0) return null;
  return {
    heightsPt,
    normalColumnHeightPt: normalH,
    titleColumnHeightPt: Number.isFinite(titleH) && titleH > 0 ? titleH : normalH,
    columnWidthPt: Number.isFinite(colW) ? colW : null,
    // 단일 문항 크롭용 본문 시작 절대 좌표(종이 가장자리 기준, pt).
    bodyTopPt: Number.isFinite(bodyTop) && bodyTop > 0 ? bodyTop : null,
    bodyLeftPt: Number.isFinite(bodyLeft) && bodyLeft > 0 ? bodyLeft : null,
  };
}

export async function renderPdfWithXeLatex({
  questions,
  renderConfig,
  profile,
  paper,
  modeByQuestionId,
  questionMode,
  layoutColumns,
  maxQuestionsPerPage,
  renderConfigVersion,
  fontFamilyRequested,
  fontFamilyResolved,
  fontRegularPath,
  fontBoldPath,
  subjectFontPath,
  fontSize,
  supabaseClient,
}) {
  await ensureInstalled();

  const workDir = path.join(os.tmpdir(), `pb-xelatex-doc-${randomUUID()}`);
  fs.mkdirSync(workDir, { recursive: true });

  const texPath = path.join(workDir, 'document.tex');
  const pdfPath = path.join(workDir, 'document.pdf');

  const subjectTitle = renderConfig?.subjectTitleText || '수학 영역';
  const titlePageTopText = renderConfig?.titlePageTopText || '';
  const titlePageGoalText = renderConfig?.titlePageGoalText || '';
  const hidePreviewHeader = renderConfig?.hidePreviewHeader === true
    || renderConfig?.hideDocumentHeader === true;
  const hideQuestionNumber = renderConfig?.hideQuestionNumber === true;
  const questionNumberPlacement = String(renderConfig?.questionNumberPlacement || 'inline').trim();
  const questionNumberFormat = String(renderConfig?.questionNumberFormat || 'source').trim();
  const geometryOverride = String(renderConfig?.geometryOverride || '').trim();
  const fontFamily = fontFamilyResolved || fontFamilyRequested || 'Malgun Gothic';
  const isMockProfile =
    profile === 'mock' ||
    profile === 'csat' ||
    profile === 'assignment' ||
    profile === 'gyeongsin' ||
    profile === 'neungin' ||
    profile === 'daeryun' ||
    profile === 'dongdo' ||
    profile === 'soseon' ||
    profile === 'oseong' ||
    profile === 'jeonghwa' ||
    profile === 'hwanggeum';
  const cols = (Number(layoutColumns || 1) >= 2 || isMockProfile) ? 2 : 1;

  try {
    // 원본 그림으로만 찍어 보고 싶을 때(비교, 비상시)는 renderConfig.engineFigures=false 나
    //   PB_DISABLE_ENGINE_FIGURES=1 로 엔진 그림을 끈다.
    const figureHydration = await hydrateFiguresForXeLatex(questions || [], supabaseClient, workDir, {
      engineFigures:
        renderConfig?.engineFigures !== false &&
        process.env.PB_DISABLE_ENGINE_FIGURES !== '1',
      // 그림 크기 표는 양식(과제·내신·모의고사)마다 크기가 다르다.
      figureFormat: figureFormatForProfile(profile),
    });
    if (supabaseClient && Array.isArray(questions) && questions.length > 0) {
      const docIds = [...new Set(
        questions
          .filter((q) => !q?.course_label && !q?.courseLabel && !q?.meta?.mock_exam_item?.section)
          .map((q) => String(q?.document_id || q?.documentId || '').trim())
          .filter(Boolean),
      )];
      if (docIds.length > 0) {
        try {
          const { data: docRows } = await supabaseClient
            .from('pb_documents')
            .select('id,course_key,course_label')
            .in('id', docIds);
          if (Array.isArray(docRows)) {
            const byId = new Map(docRows.map((d) => [String(d.id || ''), d]));
            for (const q of questions) {
              const doc = byId.get(String(q?.document_id || q?.documentId || '').trim());
              if (doc) {
                if (!q.course_key) q.course_key = String(doc.course_key || '');
                if (!q.course_label) q.course_label = String(doc.course_label || '');
              }
            }
          }
        } catch (_) {}
      }
    }

    const includeAcademyLogo = renderConfig?.includeAcademyLogo === true;
    const includeCoverPage = renderConfig?.includeCoverPage === true;
    let gyeongsinLogoPath = '';
    let gyeongsinSchoolName = '';
    if (profile === 'gyeongsin' || profile === 'neungin' || profile === 'daeryun' || profile === 'dongdo' || profile === 'soseon' || profile === 'oseong' || profile === 'jeonghwa' || profile === 'hwanggeum') {
      const branding = await resolveSchoolBranding({
        questions,
        supabaseClient,
        workDir,
        includeLogo: profile === 'neungin' ? true : ((profile === 'daeryun' || profile === 'dongdo' || profile === 'oseong') ? false : includeCoverPage),
        defaultSchoolKey: profile === 'neungin'
          ? '능인중'
          : (profile === 'daeryun'
              ? '대륜중'
              : (profile === 'dongdo'
                  ? '동도중'
                  : (profile === 'soseon'
                      ? '소선여중'
                      : (profile === 'oseong'
                          ? '오성중'
                          : (profile === 'jeonghwa'
                              ? '정화중'
                              : (profile === 'hwanggeum' ? '황금중' : '경신중')))))),
      });
      gyeongsinLogoPath = branding.logoPath;
      gyeongsinSchoolName = branding.schoolName;
    }
    const coverPageTexts = (renderConfig?.coverPageTexts && typeof renderConfig.coverPageTexts === 'object')
      ? renderConfig.coverPageTexts
      : {};
    const rawCoverBlank =
      renderConfig?.includeCoverBlankPage ??
      coverPageTexts?.includeCoverBlankPage;
    const defaultCoverBlank =
      profile === 'mock' ||
      profile === 'csat' ||
      profile === 'gyeongsin' ||
      profile === 'naesin';
    const includeCoverBlankPage =
      rawCoverBlank !== undefined && rawCoverBlank !== null && rawCoverBlank !== ''
        ? (rawCoverBlank === true || String(rawCoverBlank).trim().toLowerCase() === 'true')
        : defaultCoverBlank;
    const academyLogoDataUrl = includeAcademyLogo
      ? String(renderConfig?.academyLogoDataUrl || '').trim()
      : '';
    const academyLogoPath = academyLogoDataUrl
      ? materializeDataUrlLogo(academyLogoDataUrl, workDir)
      : '';
    const academyName = includeAcademyLogo
      ? String(renderConfig?.academyName || '').trim()
      : '';
    const includeQuestionScore = renderConfig?.includeQuestionScore === true;
    const questionScoreByQuestionId = (renderConfig?.questionScoreByQuestionId
      && typeof renderConfig.questionScoreByQuestionId === 'object')
      ? renderConfig.questionScoreByQuestionId
      : {};
    const includeQuickAnswer = renderConfig?.includeAnswerSheet === true;
    const omitQuestionBody = renderConfig?.omitQuestionBody === true;
    // 제목 페이지 옵션 — MathJax HTML 경로와 동일 계약으로 renderConfig 에서 수용.
    // titlePageIndices : number[]  (1-based). 빈 배열이면 template 이 [1] 로 기본값.
    // titlePageHeaders : [{ page, title, subtitle }]  (페이지별 override).
    const titlePageIndices = Array.isArray(renderConfig?.titlePageIndices)
      ? renderConfig.titlePageIndices
      : [];
    const titlePageHeaders = Array.isArray(renderConfig?.titlePageHeaders)
      ? renderConfig.titlePageHeaders
      : [];

    const baseBuildOptions = {
      paper: paper || 'B4',
      fontFamily,
      fontBold: fontBoldPath ? '' : `${fontFamily} Bold`,
      fontRegularPath: fontRegularPath || '',
      // 사용자 요청 7차: MathJax HTML 엔진의 YggSubject 폰트(기본 AppleSDGothicNeoB.ttf) 를
      //   XeLaTeX 에도 등록 → 제목페이지 타이틀/제목페이지타이틀/홀수형박스/라벨박스가
      //   HTML 쪽과 동일한 고딕 제목 폰트로 렌더되도록 한다.
      subjectFontPath: subjectFontPath || '',
      fontSize: fontSize || 11,
      columns: cols,
      subjectTitle,
      titlePageTopText,
      titlePageGoalText,
      profile: profile || '',
      maxQuestionsPerPage: maxQuestionsPerPage || 0,
      hidePreviewHeader,
      hideQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      geometryOverride,
      pageColumnQuestionCounts: renderConfig?.pageColumnQuestionCounts || null,
      includeAcademyLogo: includeAcademyLogo && !!academyLogoPath,
      academyLogoPath,
      academyName,
      includeCoverPage,
      includeCoverBlankPage,
      coverPageTexts,
      gyeongsinLogoPath,
      gyeongsinSchoolName,
      includeQuestionScore,
      questionScoreByQuestionId,
      includeQuickAnswer,
      includeExplanation: renderConfig?.includeExplanation === true,
      explanationCardOnly: renderConfig?.explanationCardOnly === true,
      omitQuestionBody,
      titlePageIndices,
      titlePageHeaders,
      columnLabelAnchors: Array.isArray(renderConfig?.columnLabelAnchors)
        ? renderConfig.columnLabelAnchors
        : [],
      disableIndependentSetGrouping:
        renderConfig?.disableIndependentSetGrouping === true ||
        renderConfig?.disable_independent_set_grouping === true,
      previewIndependentSetCommonStem:
        renderConfig?.previewIndependentSetCommonStem === true ||
        renderConfig?.preview_independent_set_common_stem === true,
      reviewPdf: renderConfig?.reviewPdf === true || renderConfig?.review_pdf === true,
      // 새로고침/PDF 생성 경로에서 auto 라벨 생성을 전면 중단.
      disableAutoLabels: renderConfig?.disableAutoLabels === true,
      // 학생앱 단일 문항 모드 — multicols 균형 배치를 끄고(multicols*) 왼쪽
      // 단에만 조판되게 한다 (크롭이 왼쪽 단 기준이므로).
      singleQuestionContentPage: renderConfig?.singleQuestionContentPage === true,
    };
    const buildTex = (extra = {}) => buildDocumentTexSource(questions || [], {
      ...baseBuildOptions,
      ...extra,
    });

    // ─── 슬롯 높이 측정 패스 (2-pass 자동 배치) ───
    //
    // 문항별 실제 조판 높이를 XeLaTeX 로 측정한 뒤, 그 값으로 페이지/컬럼 배치를
    // 결정한다 (fillRatio 초과 시 컬럼 독차지 → 문항간 최소 간격 보장).
    //   - 클라이언트가 pageColumnQuestionCounts 를 명시하면 측정 생략 (수동 배치 우선).
    //   - 실패 시 기존 휴리스틱 배치로 자동 폴백.
    const slotMeasureDisabled =
      process.env.PB_DISABLE_SLOT_MEASURE_2PASS === '1' ||
      renderConfig?.disableSlotMeasure2Pass === true ||
      renderConfig?.slotMeasure2Pass === false;
    const clientColumnCounts = renderConfig?.pageColumnQuestionCounts;
    const hasClientColumnCounts =
      Array.isArray(clientColumnCounts) && clientColumnCounts.length > 0;
    const isReviewPdf =
      renderConfig?.reviewPdf === true || renderConfig?.review_pdf === true;
    const shouldMeasureSlots =
      !omitQuestionBody &&
      !slotMeasureDisabled &&
      (isMockProfile || renderConfig?.singleQuestionContentPage === true) &&
      cols >= 2 &&
      !hasClientColumnCounts &&
      !isReviewPdf;
    // 종속형 세트 분할은 슬롯 자동배치와 별개다. 학습앱 서버 PDF 미리보기는
    //   내신형(multicols) 이거나, 새로고침이 pageColumnQuestionCounts 를 실어 보내
    //   shouldMeasureSlots 가 꺼지는 경우가 많다. 그 경우에도 한 단을 넘는
    //   종속형은 [소문항N] 경계에서 잘라야 한다.
    const shouldSplitDependentSets =
      !omitQuestionBody &&
      !slotMeasureDisabled &&
      cols >= 2 &&
      !isReviewPdf &&
      renderConfig?.singleQuestionContentPage !== true;
    let slotMeasure = null;

    if (shouldMeasureSlots || shouldSplitDependentSets) {
      try {
        // 종속형 세트가 한 단을 넘으면 [소문항N] 경계에서 잘라야 하는데, 어디서 자를지는
        //   조각 높이를 재봐야 알 수 있다. "측정 → 넘치는 조각의 마지막 소문항을 분리 →
        //   재측정" 을 더 이상 분할점이 늘지 않을 때까지 반복한다. 분할이 필요 없는
        //   일반 문서는 첫 패스에서 바로 빠져나가므로 추가 비용이 없다.
        const dependentSetSplitPlan = {};
        const MAX_MEASURE_PASSES = 4;
        let parsed = null;
        for (let pass = 0; pass < MAX_MEASURE_PASSES; pass += 1) {
          const jobName = pass === 0 ? 'measure' : `measure-${pass}`;
          const measureTexPath = path.join(workDir, `${jobName}.tex`);
          const measureTex = buildTex({
            slotHeightMeasure: true,
            dependentSetSplitPlan,
          });
          fs.writeFileSync(measureTexPath, measureTex, 'utf-8');
          await runXeLatex(measureTexPath, workDir);
          parsed = parseSlotMeasureFile(path.join(workDir, `${jobName}.hgt`));
          if (!parsed || parsed.heightsPt.length === 0) break;
          if (!shouldSplitDependentSets) break;
          const visualQList = buildVisualQuestionList(questions || [], {
            profile: baseBuildOptions.profile,
            reviewPdf: baseBuildOptions.reviewPdf,
            disableIndependentSetGrouping: baseBuildOptions.disableIndependentSetGrouping,
            previewIndependentSetCommonStem: baseBuildOptions.previewIndependentSetCommonStem,
            independentSetSplitCapacity: baseBuildOptions.independentSetSplitCapacity,
            maxQuestionsPerPage: baseBuildOptions.maxQuestionsPerPage,
            paper: baseBuildOptions.paper,
            dependentSetSplitPlan,
            stemSizePt: effectiveStemSizePtFor(
              baseBuildOptions.profile,
              baseBuildOptions.fontSize,
            ),
          });
          if (!planAdditionalDependentSetSplits(visualQList, parsed, dependentSetSplitPlan)) break;
          console.log('[pb-xelatex-doc] dependent set split planned', dependentSetSplitPlan);
        }

        if (parsed && parsed.heightsPt.length > 0) {
          slotMeasure = parsed;
          baseBuildOptions.dependentSetSplitPlan = dependentSetSplitPlan;
          // 고정 배치(클라이언트 명시 배치) 에서도 슬롯 높이 겹침 가드를 걸 수 있도록
          //   측정 높이 자체는 항상 내려준다. 배치 결정에는 쓰이지 않는다.
          baseBuildOptions.measuredQuestionHeights = parsed;
          if (shouldMeasureSlots) {
            const rawRatio = Number(renderConfig?.slotFillRatio);
            baseBuildOptions.measuredSlotPlan = {
              ...parsed,
              fillRatio: Number.isFinite(rawRatio) && rawRatio > 0 ? rawRatio : 0.7,
            };
          }
          console.log('[pb-xelatex-doc] slot measure ok', {
            questions: parsed.heightsPt.filter((h) => Number.isFinite(h)).length,
            normalColumnHeightPt: parsed.normalColumnHeightPt,
            titleColumnHeightPt: parsed.titleColumnHeightPt,
            split: dependentSetSplitPlan,
          });
        } else {
          console.warn('[pb-xelatex-doc] slot measure produced no heights, using heuristic');
        }
      } catch (err) {
        console.warn(
          '[pb-xelatex-doc] slot measure failed, falling back to heuristic:',
          err?.message || err,
        );
      }
    }

    const pairAnchor2PassDisabled =
      process.env.PB_DISABLE_PAIR_ANCHOR_2PASS === '1' ||
      renderConfig?.disablePairAnchor2Pass === true ||
      renderConfig?.pairAnchor2Pass === false;
    const shouldMeasurePairAnchors =
      !pairAnchor2PassDisabled &&
      isMockProfile &&
      cols >= 2 &&
      !hideQuestionNumber &&
      renderConfig?.reviewPdf !== true &&
      renderConfig?.review_pdf !== true;

    const layoutMeta = {};
    let pairAnchorOffsets = null;
    let pairAnchorSummary = [];
    let pairAnchor2PassApplied = false;

    if (shouldMeasurePairAnchors) {
      const measureTexSource = buildTex({
        layoutMeta: {},
        pairAnchorMeasure: true,
        pairAnchor2Pass: true,
      });
      fs.writeFileSync(texPath, measureTexSource, 'utf-8');
      await runXeLatex(texPath, workDir);
      const auxPath = path.join(workDir, 'document.aux');
      const positions = parsePairAnchorPositions(auxPath);
      const computed = computePairAnchorOffsets(positions);
      pairAnchorOffsets = computed.offsets;
      pairAnchorSummary = computed.summary;
      pairAnchor2PassApplied = Object.keys(positions).length > 0;
      console.log('[pb-xelatex-doc] pair anchor measure', {
        positions: Object.keys(positions).length,
        corrections: pairAnchorSummary.length,
      });
    }

    const texSource = buildTex({
      layoutMeta,
      pairAnchor2Pass: pairAnchor2PassApplied,
      pairAnchorOffsets: pairAnchor2PassApplied ? pairAnchorOffsets : null,
    });
    fs.writeFileSync(texPath, texSource, 'utf-8');
    await runXeLatex(texPath, workDir);

    // \pageref{LastPage} (모의고사 페이지박스) 는 2-pass 가 필요하다.
    // - 1-pass 에서는 .aux 에 LastPage 라벨이 기록되지 않아 "??" 로 렌더.
    // - 2-pass 에서 .aux 로부터 참조 해석 → 정확한 총 페이지 수 출력.
    // 문서 내에 LastPage 참조가 포함된 경우에만 한번 더 돌려 비용을 줄인다.
    const needsSecondPass = /\\pageref\{LastPage\}/.test(texSource)
      || /\\usepackage\{lastpage\}/.test(texSource);
    if (needsSecondPass) {
      await runXeLatex(texPath, workDir);
    }

    if (!(await waitForFile(pdfPath))) {
      throw new Error('XeLaTeX produced no PDF output.');
    }

    const bytes = fs.readFileSync(pdfPath);
    const pageCount = countPdfPages(pdfPath);

    return {
      ...(renderConfig?.explanationCardOnly && questions.length === 1
        ? { figureBounds: readFigureBounds(fs.readFileSync(path.join(workDir, 'document.log'), 'utf8')) } : {}),
      bytes,
      pageCount,
      profile,
      paper,
      questionMode,
      modeByQuestionId: modeByQuestionId || {},
      layoutColumns,
      maxQuestionsPerPage,
      includeAnswerSheet: includeQuickAnswer,
      includeExplanation: renderConfig?.includeExplanation === true,
      includeQuestionScore,
      questionScoreByQuestionId,
      includeCoverPage,
      includeCoverBlankPage,
      includeAcademyLogo: includeAcademyLogo && !!academyLogoPath,
      coverPageTexts,
      renderConfigVersion,
      fontFamily,
      fontFamilyRequested: fontFamilyRequested || '',
      fontRegularPath: fontRegularPath || '',
      fontBoldPath: fontBoldPath || '',
      fontSize: Number(fontSize || 0),
      mathRequestedCount: 0,
      mathRenderedCount: 0,
      mathFailedCount: 0,
      mathCacheHitCount: 0,
      figureHydration: {
        appliedCount: 0,
        engineFigureCount: figureHydration.engineFigureCount || 0,
        degradedCount: 0,
        resampledCount: 0,
        regenerationQueuedCount: 0,
        effectiveDpiByQuestionId: {},
      },
      columnLabelAnchors: Array.isArray(layoutMeta.columnLabelAnchors)
        ? layoutMeta.columnLabelAnchors
        : (Array.isArray(renderConfig?.columnLabelAnchors) ? renderConfig.columnLabelAnchors : []),
      pairAnchor2Pass: {
        applied: pairAnchor2PassApplied,
        corrections: pairAnchorSummary,
      },
      titlePageIndices: Array.isArray(layoutMeta.titlePageIndices) && layoutMeta.titlePageIndices.length > 0
        ? layoutMeta.titlePageIndices
        : (titlePageIndices.length > 0 ? titlePageIndices : [1]),
      titlePageHeaders: Array.isArray(layoutMeta.titlePageHeaders) && layoutMeta.titlePageHeaders.length > 0
        ? layoutMeta.titlePageHeaders
        : titlePageHeaders,
      // 측정 기반 자동 배치가 적용된 경우 최종 페이지/컬럼 배치를 노출.
      pageColumnQuestionCounts: Array.isArray(layoutMeta?.slotPlacement?.pageColumnCounts)
        ? layoutMeta.slotPlacement.pageColumnCounts.map((one, idx) => ({
            page: idx + 1,
            left: one.left,
            right: one.right,
          }))
        : [],
      slotPlacement: layoutMeta?.slotPlacement || null,
      slotMeasure,
      exportQuestions: questions || [],
      // V2 파이프라인이 자기 자신을 V2 라고 보고. 클라이언트(Flutter) 가 응답의
      //   mathEngine 과 요청 mathEngine 을 비교해 mismatch 시 미리보기를 차단하기 때문에
      //   반드시 'xelatex-v2' 로 응답해야 한다 (V1 복사본 시절의 'xelatex' hardcode).
      mathEngine: 'xelatex-v2',
    };
  } finally {
    // 디버그 모드: PB_XELATEX_KEEP_WORKDIR=1 이면 workDir 을 삭제하지 않고 보존.
    if (!process.env.PB_XELATEX_KEEP_WORKDIR) {
      fs.rmSync(workDir, { recursive: true, force: true });
    } else {
      console.log('[pb-xelatex-doc] workDir kept for debug:', workDir);
    }
  }
}
