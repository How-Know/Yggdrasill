/**
 * question data -> .tex source file content
 *
 * Two modes:
 *   buildTexSource(question)         — single question (standalone, for PNG preview)
 *   buildDocumentTexSource(questions) — full document (for PDF export)
 *
 * Strategy:
 *   1. Parse [박스시작]/[박스끝] segments and detect <보기> boxes
 *   2. Split text into Korean-text segments and non-Korean (math) segments
 *   3. Korean segments → escapeLatexText
 *   4. Math segments   → $\displaystyle ...$
 *   5. Render boxes with tcolorbox, apply hanging indent via \leftskip
 */

import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

import { resolveFigureLayout, withFigureLayoutContext } from '../utils/figure_layout.js';
import {
  applyInlineAlignmentMarkers,
  expandCasesEnvironmentToDisplayArray,
  normalizeArcNotation,
  normalizeLineAlignValue,
  splitBySpaceMarkers,
  splitByUnderlineMarkers,
  SPACE_MARKER_REGEX,
} from '../utils/text.js';
// V2 전용 매직넘버. V1(xelatex/template.js) 와 격리된 별도 namespace.
//   여기에 들어가지 않은 literal 매직값은 V2 코드 안에서 *금지* — 회귀 추적성을 위해
//   모든 경험값은 v2_constants.js 한 곳에서만 정의한다.
import { v2ConstantMacroLines } from './v2_constants.js';

function measuredWrapMacroLines() {
  return [
    '\\newsavebox{\\YggWrapObjectBox}',
    '\\newsavebox{\\YggWrapTextBox}',
    '\\newcount\\YggWrapLineCount',
    '\\newcount\\YggWrapTextLineCount',
    '\\newcount\\YggWrapClearCount',
    '\\newdimen\\YggWrapObjectHeight',
    // 그림 옆에 좁혀 찍기로 한 줄이 아직 남았으면 빈 줄로 채워, 뒤에 오는 것이 그림 아래에서 시작하게 한다.
    //   남은 줄 수는 잰 값(#1 - #2)과 wrapfig 가 세고 있는 값 중 큰 쪽이다. 문단 사이 간격이 든 글은
    //   높이로 잰 줄 수가 실제보다 많게 나와, 잰 값만 쓰면 좁힌 줄이 남은 채 다음 글로 넘어간다.
    '\\newcommand{\\YggWrapClearRemaining}[2]{%',
    '  \\YggWrapClearCount=#1\\relax',
    '  \\advance\\YggWrapClearCount by -#2\\relax',
    '  \\ifnum\\numexpr\\value{WF@wrappedlines}-1\\relax>\\YggWrapClearCount',
    '    \\YggWrapClearCount=\\numexpr\\value{WF@wrappedlines}-1\\relax',
    '  \\fi',
    '  \\ifnum\\YggWrapClearCount>0',
    '    \\ifnum\\YggWrapClearCount>8 \\YggWrapClearCount=8\\fi',
    '    \\loop\\ifnum\\YggWrapClearCount>0',
    '      \\par\\noindent\\mbox{}%',
    '      \\advance\\YggWrapClearCount by -1\\relax',
    '    \\repeat',
    '  \\fi',
    '}',
    '\\long\\def\\YggMeasuredWrapBegin#1#2#3#4{%',
    '  \\par\\begingroup',
    '  \\setlength{\\columnsep}{#4}%',
    '  \\setlength{\\intextsep}{0pt}%',
    '  \\sbox{\\YggWrapObjectBox}{\\begin{minipage}{#2}\\vspace{0pt}#3\\end{minipage}}%',
    '  \\YggWrapObjectHeight=\\dimexpr\\ht\\YggWrapObjectBox+\\dp\\YggWrapObjectBox+0.35\\baselineskip\\relax',
    '  \\YggWrapLineCount=0\\relax',
    '  \\loop\\ifdim\\YggWrapObjectHeight>0pt',
    '    \\advance\\YggWrapLineCount by 1\\relax',
    '    \\advance\\YggWrapObjectHeight by -\\baselineskip',
    '  \\repeat',
    '  \\ifnum\\YggWrapLineCount<2 \\YggWrapLineCount=2\\fi',
    '  \\begin{wrapfigure}[\\the\\YggWrapLineCount]{#1}{#2}',
    '    \\vspace{-0.35\\baselineskip}',
    '    \\usebox{\\YggWrapObjectBox}',
    '    \\vspace{-0.15\\baselineskip}',
    '  \\end{wrapfigure}',
    '}',
    '\\long\\def\\YggMeasuredWrapBeginFixed#1#2#3#4#5{%',
    '  \\par\\begingroup',
    '  \\setlength{\\columnsep}{#4}%',
    '  \\setlength{\\intextsep}{0pt}%',
    '  \\sbox{\\YggWrapObjectBox}{\\begin{minipage}{#2}\\vspace{0pt}#3\\end{minipage}}%',
    '  \\YggWrapLineCount=#5\\relax',
    '  \\ifnum\\YggWrapLineCount<2 \\YggWrapLineCount=2\\fi',
    '  \\ifnum\\YggWrapLineCount>16 \\YggWrapLineCount=16\\fi',
    '  \\begin{wrapfigure}[\\the\\YggWrapLineCount]{#1}{#2}',
    '    \\vspace{-0.35\\baselineskip}',
    '    \\usebox{\\YggWrapObjectBox}',
    '    \\vspace{-0.15\\baselineskip}',
    '  \\end{wrapfigure}',
    '}',
    '\\newcommand{\\YggMeasuredWrapEnd}[1]{%',
    '  \\YggWrapClearRemaining{\\the\\YggWrapLineCount}{#1}%',
    '  \\par\\endgroup',
    '}',
    // 본문 줄 수를 JS 로 추정하지 않고 TeX 에서 직접 측정하는 통합 매크로.
    //   #1 side, #2 그림폭, #3 columnsep(gap), #4 그림객체, #5 본문.
    //   1) 그림 높이 → 예약 줄 수(\YggWrapLineCount)
    //   2) "좁아진 폭(\linewidth-그림폭-gap)" 에서 본문 실제 높이 → 본문 줄 수(\YggWrapTextLineCount)
    //   3) 그림보다 본문이 짧으면 그 차이만큼 빈 줄을 채워, 후속(선지)이 항상 그림 하단 아래에서
    //      시작하도록 보장한다. (본문/그림 하단 중 더 아래를 기준으로 배치)
    '\\long\\def\\YggMeasuredWrapAuto#1#2#3#4#5{%',
    '  \\par\\begingroup',
    '  \\setlength{\\columnsep}{#3}%',
    '  \\setlength{\\intextsep}{0pt}%',
    '  \\sbox{\\YggWrapObjectBox}{\\begin{minipage}{#2}\\vspace{0pt}#4\\end{minipage}}%',
    // 줄 수를 셀 때의 한 줄 높이(\YggWrapLinePitch). 평소에는 지금 자리의 \baselineskip 이다.
    //   엔진 그림(\YggWrapTight>0)은 본문을 재는 동안 본문 문단의 실제 줄 간격을 받아 쓴다. 본문 문단은
    //   자기 줄 간격을 따로 정하므로(바깥보다 좁다), 바깥 값으로 세면 좁힌 줄이 모자라 그림 아래가 본문과 겹친다.
    '  \\global\\YggWrapLinePitch=\\baselineskip',
    '  \\ifnum\\YggWrapTight>0 \\YggWrapProbetrue\\fi',
    '  \\sbox{\\YggWrapTextBox}{\\begin{minipage}{\\dimexpr\\linewidth-#2-#3\\relax}\\vspace{0pt}\\noindent #5\\end{minipage}}%',
    '  \\YggWrapProbefalse',
    // 그림 높이에 0.5\baselineskip 버퍼를 더한 뒤 줄 단위로 올림(ceil)한다. 정수-줄
    //   예약 구조상 그림 하단↔후속(선지) 여백을 "정확히 0.5줄"로 고정할 수는 없으나,
    //   이 버퍼가 "최소 약 0.5줄 이상" 을 보장한다(상단 -0.10\baselineskip 보정 포함).
    //   엔진 그림은 본문 줄 간격으로 세므로 그림 아래에 1/3줄만 더 둔다(그림 아래 여백은 1/3줄 이상).
    '  \\ifnum\\YggWrapTight>0',
    '    \\YggWrapObjectHeight=\\dimexpr\\ht\\YggWrapObjectBox+\\dp\\YggWrapObjectBox+0.3333\\YggWrapLinePitch\\relax',
    '  \\else',
    '    \\YggWrapObjectHeight=\\dimexpr\\ht\\YggWrapObjectBox+\\dp\\YggWrapObjectBox+0.5\\baselineskip\\relax',
    '  \\fi',
    '  \\YggWrapLineCount=0\\relax',
    '  \\loop\\ifdim\\YggWrapObjectHeight>0pt',
    '    \\advance\\YggWrapLineCount by 1\\relax',
    '    \\advance\\YggWrapObjectHeight by -\\YggWrapLinePitch',
    '  \\repeat',
    '  \\ifnum\\YggWrapLineCount<2 \\YggWrapLineCount=2\\fi',
    // 배치 상자의 wrapLines: 좁혀 찍을 줄 수를 정해 두었으면 그림 높이로 잰 값 대신 쓴다.
    '  \\ifnum\\YggWrapForceLines>0 \\YggWrapLineCount=\\YggWrapForceLines\\fi',
    '  \\YggWrapObjectHeight=\\dimexpr\\ht\\YggWrapTextBox+\\dp\\YggWrapTextBox\\relax',
    '  \\YggWrapTextLineCount=0\\relax',
    '  \\loop\\ifdim\\YggWrapObjectHeight>0pt',
    '    \\advance\\YggWrapTextLineCount by 1\\relax',
    '    \\advance\\YggWrapObjectHeight by -\\YggWrapLinePitch',
    '  \\repeat',
    '  \\begin{wrapfigure}[\\the\\YggWrapLineCount]{#1}{#2}',
    '    \\vspace{-0.10\\baselineskip}',
    '    \\usebox{\\YggWrapObjectBox}',
    '    \\vspace{-0.15\\baselineskip}',
    '  \\end{wrapfigure}',
    '  \\noindent #5\\par',
    '  \\YggWrapClearRemaining{\\the\\YggWrapLineCount}{\\the\\YggWrapTextLineCount}%',
    '  \\par\\endgroup',
    '}',
    '\\newcount\\YggWrapForceLines',
    '\\YggWrapForceLines=0\\relax',
    // 엔진 그림을 어울림으로 실을 때만 1 로 둔다(위 \YggMeasuredWrapAuto 설명).
    '\\newcount\\YggWrapTight',
    '\\YggWrapTight=0\\relax',
    // 엔진 그림: 그리는 글(TikZ)을 이 문서 안에서 조판한다. 그림 속 글자가 이 문서의 본문 글꼴로 찍히고,
    //   너비(#1, 본문 글자 기준)에 맞춰 통째로 줄이거나 키우므로 글자·선 굵기가 본문 글자 크기에 비례한다.
    //   #1 너비, #2 그리는 글 파일, #3 같은 그림의 PDF(tikz 를 쓰지 않는 문서에서 대신 찍는다).
    '\\def\\YggEnginePdf{\\includegraphics}',
    '\\newcommand{\\YggEngineFigure}[3]{%',
    '  \\ifcsname tikzpicture\\endcsname',
    '    \\adjustbox{width=#1,max width=\\linewidth}{\\normalfont\\input{#2}}%',
    '  \\else',
    '    \\YggEnginePdf[width=#1,max width=\\linewidth,keepaspectratio]{#3}%',
    '  \\fi',
    '}',
    // 자유 배치 상자: 지금 자리(문단 사이)에 높이 0 인 상자를 두고 그 안에 내용을 찍는다.
    //   #1 본문 왼쪽 끝에서 오른쪽으로, #2 지금 자리에서 아래로, #3 내용.
    //   앞뒤 줄 간격(\prevdepth)을 그대로 돌려놓아 본문 줄바꿈·쪽 나눔이 상자가 없을 때와 같다.
    '\\newdimen\\YggFreePrevDepth',
    '\\long\\def\\YggFreeBox#1#2#3{%',
    '  \\par\\YggFreePrevDepth=\\prevdepth',
    '  \\nointerlineskip',
    '  \\vbox to 0pt{\\vskip #2\\relax\\hbox to 0pt{\\hskip\\leftskip\\hskip #1\\relax #3\\hss}\\vss}%',
    '  \\prevdepth=\\YggFreePrevDepth',
    '}',
  ];
}

function tableColumnLengthLines() {
  return [
    ...Array.from({ length: 26 }, (_, i) => (
      `\\newlength{\\tblcelwd${String.fromCharCode(0x41 + i)}}`
    )),
    // 수식 셀 자연 폭 측정용 임시 레지스터.
    '\\newlength{\\YggCellNat}',
  ];
}

// 어울림 그림 뒤 문단을 그림 옆으로 이어 흘린다. 기본으로 켜져 있다.
//   문제가 생기면 환경 변수 PB_XELATEX_WRAP_CONTINUE=0 으로 끈다(그림 뒤 문단은 예전처럼 그림 아래에서 시작한다).
function wrapContinuationEnabled() {
  return String(process.env.PB_XELATEX_WRAP_CONTINUE || '').trim() !== '0';
}

function useLegacyInlineWrapMode() {
  const mode = String(process.env.PB_XELATEX_INLINE_WRAP_MODE || '').trim().toLowerCase();
  return mode === 'legacy' || mode === 'minipage';
}

// -----------------------------------------------------------------------------
// LaTeX 제어문자 복구 (렌더 시점 safety net).
//   VLM 경로에서 Gemini 가 \frac / \bullet / \vec / \t... 를 single-escape(\f ..)
//   로 내보내면 JSON.parse 가 이를 제어문자(Form Feed / Backspace / Vertical Tab /
//   Tab)로 "정상 해석" 해서 문자열에 박아버린다. 이 경우 기존 repairLatexBackslashes
//   는 파싱 실패가 아니므로 호출되지 않아 복구 기회를 놓친다.
//   - 1차 방어선: vlm/client.js 의 recoverMangledLatexControls (추출 시점)
//   - 2차 방어선(여기): 이미 DB 에 박혀 저장된 기존 데이터도 LaTeX 로 흘러가기 전에
//                       무조건 복구해서 "! Missing $ inserted" / "^^L rac{...}"
//                       컴파일 실패를 막는다.
//   Form Feed (\x0c) / Backspace (\x08) / VT (\x0b) 는 합법 LaTeX 본문에 등장할
//   이유가 없으므로 무조건 \f / \b / \v 로 되돌린다. Tab (\x09) 은 tabular 사이
//   공백으로 쓰이므로 "뒤에 영문자" 인 경우에만 \t<cmd> 로 복구.
//   CR (\x0d) / LF (\x0a) 는 자연 줄바꿈으로도 쓰이므로 "뒤에 LaTeX 명령 이름 패턴
//   (소문자 영문자들 + `\`/`{`/`^`/`_`)" 인 경우에만 \r<cmd> / \n<cmd> 로 복구.
//   대표 사례: \right\} → JSON.parse → \x0dight\} → "l.120 ight\}$" 컴파일 실패.
function sanitizeLatexControlChars(value) {
  if (typeof value === 'string') {
    const displayBlockLfToken = '__YGG_DISPLAY_MATH_BLOCK_LF__';
    const displayBlockRe = /(\[(?:수식제시시작|수식제시줄시작|displaymath:start|displaymath-start|mathline:start|mathline-start)\])([\s\S]*?)(\[(?:수식제시끝|수식제시줄끝|displaymath:end|displaymath-end|mathline:end|mathline-end)\])/gi;
    let s = value;
    s = s.replace(displayBlockRe, (_match, start, body, end) => (
      `${start}${String(body || '').replace(/\x0d?\x0a/g, displayBlockLfToken)}${end}`
    ));
    s = s.replace(/\x0c/g, '\\f');
    s = s.replace(/\x08/g, '\\b');
    s = s.replace(/\x0b/g, '\\v');
    s = s.replace(/\x09(?=[A-Za-z])/g, '\\t');
    // 한 글자만 남는 \ne(≠) · \ni(∋) · \nu(ν) 는 되돌리지 않는다(2026-11-21 사장님 결정).
    // 줄 첫머리의 e·i·u("i^2", "i=j인 …", 표의 행 "e & 0 & f", "u\cdot v")와 구분할 수 없고,
    // 저장된 문항에서 이 복구가 맞았던 경우는 없고 틀리게 찍힌 본문만 28개 있었다.
    s = s.replace(
      /\x0a(?=(?:abla|atural|e(?:q|g|arrow)|otin|warrow)(?![A-Za-z]))/g,
      '\\n',
    );
    // terminator 는 LaTeX 명령 뒤에 자주 오는 문자들 전부 커버: \ {} () [] ^ _
    // 과거 실수: ")" terminator 를 빠뜨려 "\right)" 가 "ight)" 로 깨져 재발한 적 있음.
    s = s.replace(/\x0d(?=[a-z][a-zA-Z]*[\\{}()\[\]^_])/g, '\\r');
    s = s.replace(/\x0a(?![eiu][\\{}()\[\]^_])(?=[a-z][a-zA-Z]*[\\{}()\[\]^_])/g, '\\n');
    s = s.replaceAll(displayBlockLfToken, '\n');
    return normalizeArcNotation(s);
  }
  if (Array.isArray(value)) return value.map(sanitizeLatexControlChars);
  if (value && typeof value === 'object') {
    const out = {};
    for (const k of Object.keys(value)) {
      out[k] = sanitizeLatexControlChars(value[k]);
    }
    return out;
  }
  return value;
}

// `[문단]` + 속성부 포함 변형 `[문단:가운데]`, `[문단:center]` 등을 모두 매칭.
// 전처리 단계(applyInlineAlignmentMarkers)에서 이미 plain `[문단]` 으로 정규화되지만,
// safety net 으로 속성 변형도 strip/split 대상에 포함해 속성이 LaTeX 본문에 새어
// 나가지 않도록 한다.
const PARAGRAPH_MARKER_RE = /\[문단(?::[^\]]*)?\]/g;
const MATH_LINE_BREAK_MARKER_RE = /\[수식줄바꿈(?::([^\]]*))?\]/gi;
const MATH_DISPLAY_LINE_MARKER_RE = /\[(?:수식제시|수식제시줄|displaymath|mathline)\]/gi;
const MATH_DISPLAY_BLOCK_START_RE = /\[(?:수식제시시작|수식제시줄시작|displaymath:start|displaymath-start|mathline:start|mathline-start)\]/i;
const MATH_DISPLAY_BLOCK_END_RE = /\[(?:수식제시끝|수식제시줄끝|displaymath:end|displaymath-end|mathline:end|mathline-end)\]/i;
const BOX_ALIGN_MARKER_RE = /^\s*\[(?:정렬|align)\s*:\s*(왼쪽|좌측|left|가운데|중앙|center|오른쪽|우측|right)\]\s*$/i;
const BOGI_MARKER_RE = /\[박스시작\]|\[박스끝\]/g;
const BOX_PARAGRAPH_BREAK = '__PB_BOX_PARAGRAPH_BREAK__';
const RIGHT_TAIL_MARKER = '[우측꼬리]';
// 세트형 문제에서 추출기가 주입하는 하위문항 경계 표식. 라인 하나를 단독으로 차지한다.
// 렌더러는 이 마커를 "소비" 하되 화면에는 표시하지 않고, 마커 사이에 수직 간격만 주입한다.
const SUBQ_MARKER_LINE_RE = /^\s*\[\s*소문항\s*\d+\s*\]\s*$/;
const CARD_SECTION_LABEL_LINE_RE = /^\s*\[(?:해설|AI 풀이)\]\s*$/;

/**
 * 정답+해설 카드 본문 줄들을 마지막 [해설]·[AI 풀이] 머리말 바로 뒤에서 나눈다(머리말은 앞쪽에 남긴다).
 * 머리말은 "정답 …[문단][해설][문단]풀이…" 처럼 한 줄 안에 [문단]으로 이어져 있을 수 있다.
 * 머리말이 없거나 뒤에 풀이 글이 없으면 null.
 */
export function splitAfterCardSectionLabel(lines) {
  const list = Array.isArray(lines) ? lines.map((l) => String(l ?? '')) : [];
  const blank = (s) => !String(s).replace(PARAGRAPH_MARKER_RE, '').trim();
  for (let k = list.length - 1; k >= 0; k -= 1) {
    const pieces = list[k].split(/(\[문단(?::[^\]]*)?\])/);
    const p = pieces.findLastIndex((x) => CARD_SECTION_LABEL_LINE_RE.test(x));
    if (p < 0) continue;
    const headLine = pieces.slice(0, p + 1).join('');
    const tailLine = pieces.slice(p + 1).join('').replace(/^(?:\s*\[문단(?::[^\]]*)?\])+\s*/, '');
    const tail = [...(tailLine ? [tailLine] : []), ...list.slice(k + 1)];
    if (tail.every(blank)) return null;
    return { head: [...list.slice(0, k), headLine], tail, tailFrom: tailLine ? k : k + 1 };
  }
  return null;
}
// 본문 그림 마커 정규식.
//   - 기존 plain 마커: [그림], [도형], [도표]
//   - HWPX binaryItemIDRef 를 보존한 토큰: [[PB_FIG_<itemID>]]
//   두 형태 모두 하나의 "그림 한 장" 슬롯을 가리킨다.
//   capture group 1: 값이 있으면 PB_FIG itemID, 없으면 plain 마커.
const FIGURE_MARKER_RE = /\[\[PB_FIG_([^\]]+)\]\]|\[(?:그림|도형|도표)\]/g;
const FIGURE_SINGLE_RE = /^\[\[PB_FIG_[^\]]+\]\]$|^\[(?:그림|도형|도표)\]$/;

// "\n" 두 글자를 줄바꿈으로 풀 때 지켜야 하는, n 으로 시작하는 수식 명령(앞의 "\n" 을 뗀 나머지).
// 증감표의 \nearrow 가 'earrow' 글자로 찍히던 원인.
const N_PREFIXED_MATH_COMMAND_RE =
  /^(?:earrow|warrow|mid|parallel|leq(?:slant)?|geq(?:slant)?|less|gtr|sim|cong|subseteq|supseteq|exists|(?:[lL]eft|[rR]ight|[lL]eftright)arrow)(?![A-Za-z])/;

function normalizeLiteralJsonNewlineText(input) {
  const src = String(input || '');
  if (!src.includes('\\n')) return src;
  const preserves = [
    /^abla(?![A-Za-z])/,
    /^atural(?![A-Za-z])/,
    /^e(?![A-Za-z])/,
    /^eq(?![A-Za-z])/,
    /^eg(?![A-Za-z])/,
    /^i(?![A-Za-z)])/,
    /^ot(?:in)?(?![A-Za-z])/,
    /^u(?![A-Za-z])/,
    N_PREFIXED_MATH_COMMAND_RE,
    /^ew(?:command|length|page|line|theorem)\b/,
    /^oindent\b/,
    /^onumber\b/,
    /^ormal(?:font|size)\b/,
    /^obreakspace\b/,
    /^ull\b/,
  ];
  let out = '';
  for (let i = 0; i < src.length; i += 1) {
    if (src[i] === '\\' && src[i + 1] === 'n') {
      const rest = src.slice(i + 2);
      if (preserves.some((re) => re.test(rest))) {
        out += '\\n';
      } else {
        out += '\n';
      }
      i += 1;
      continue;
    }
    out += src[i];
  }
  return out;
}

// tabular 셀을 안전한 수식/텍스트 모드로 변환.
//   - "\text{...}" 셀: 그대로 (LaTeX 가 tabular 바깥 mode 에서도 문제없이 처리)
//   - "$...$"   셀: 그대로
//   - LaTeX 백슬래시 명령( \times, \frac, \pm, \leq ... ) 이 들어있는 셀: "$...$" 로 감싼다
//   - 한글이 포함된 셀: "\text{...}" 로 감싼다 (tabular bare 한글은 XeTeX 에서도 안전하지만
//     Math-ISH 주변 셀과 시각 정렬을 맞추기 위해 동일 처리).
//   - 빈 셀 / 단순 숫자·기호 셀: 그대로 둠.
// 표의 행 끝이 `\` 하나로 저장된 것(줄 끝의 홑 역슬래시)을 `\\` 로 읽는다. 그대로 두면 두 행이 한 행으로
//   붙어 뒤 행의 \hline 이 칸 안으로 들어가고 "Misplaced \noalign" 으로 조판이 멈춘다.
export function normalizeTabularRowEnds(body) {
  return String(body || '').replace(/(?<!\\)\\[ \t]*(?=\r?\n)/g, '\\\\');
}

function autoWrapTabularCells(rawTexBlock) {
  return rawTexBlock.replace(/\\begin\{tabular\}(\{[^}]*\})([\s\S]*?)\\end\{tabular\}/g, (_, colSpec, body) => {
    body = normalizeTabularRowEnds(normalizeLiteralJsonNewlineText(body));
    const rows = body.split(/\\\\/); // 행 구분은 \\ (LaTeX)
    const patchedRows = rows.map((row) => {
      // tabular 맨 끝의 공백/개행 row 는 그대로.
      if (!row.trim()) return row;
      // \hline / \cline 같은 tabular 행 규칙은 셀 내용으로 감싸지 않는다.
      if (/^\s*(?:(?:\\hline|\\cline\s*\{\s*\d+\s*-\s*\d+\s*\})\s*)+$/.test(row)) return row;
      const cells = splitTabularRowCells(row);
      const patchedCells = cells.map((cellRaw) => {
        // 셀 앞뒤 공백/개행은 보존.
        const leading = cellRaw.match(/^\s*/)[0];
        const trailing = cellRaw.match(/\s*$/)[0];
        let inner = cellRaw.slice(leading.length, cellRaw.length - trailing.length);

        // 행 처음 셀 앞에 \hline / \cline 이 붙어 있을 수 있음 → 분리 보존.
        // 특히 `\\ ... \\cline{2-3}\n & ...` 형태의 \cline 을 수식 셀로
        // 감싸면 alignment 전용 \omit 이 parbox 안에 들어가 XeLaTeX가 실패한다.
        const ruleMatch = inner.match(
          /^((?:(?:\\hline|\\cline\s*\{\s*\d+\s*-\s*\d+\s*\})\s*)+)([\s\S]*)$/,
        );
        let rulePrefix = '';
        if (ruleMatch) {
          rulePrefix = ruleMatch[1];
          inner = ruleMatch[2];
        }

        if (!inner.trim()) return leading + rulePrefix + inner + trailing;
        // \multicolumn must remain a top-level tabular command. Wrapping it in
        // $...$ or \text{...} turns the underlying \omit into invalid TeX.
        if (/^\s*\\multicolumn\s*\{/.test(inner)) {
          return leading + rulePrefix + inner + trailing;
        }
        // 세로 병합 칸(\multirow)·대각선 칸(\diagbox)은 표를 짤 때 따로 읽는다. 감싸면 칸 내용으로 찍힌다.
        if (/^\s*\\(?:multirow|diagbox)\s*\{/.test(inner)) {
          return leading + rulePrefix + inner + trailing;
        }

        // 이미 $...$ 혹은 \text{...} 로 감싸진 셀: 그대로.
        if (/^\s*\$[\s\S]*\$\s*$/.test(inner)) return leading + rulePrefix + inner + trailing;
        if (/^\s*\\text\{[\s\S]*\}\s*$/.test(inner)) return leading + rulePrefix + inner + trailing;

        const hasLatexCmd = /\\[a-zA-Z]+/.test(inner);
        // 한글 음절(가-힣)뿐 아니라 호환 자모(ㄱ,ㄴ,...)·옛한글 자모 영역까지 포함해
        //   "(ㄱ)~(ㅂ)" 같은 셀이 수식 모드($...$)로 감싸져 글리프가 사라지는 것을 막는다.
        const hasHangul = /[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣]/.test(inner);
        // 한글이 섞여 있으면 LaTeX 명령이 같이 있어도 텍스트 모드로 처리해야 한글이 보인다.
        if (hasHangul) return leading + rulePrefix + `\\text{${inner.trim()}}` + trailing;
        if (hasLatexCmd) return leading + rulePrefix + `$${inner.trim()}$` + trailing;
        // 나머지(숫자/영문 알파벳/+,- 등 단순 기호) 도 수식 모드로 감싼다 → 서체 일관성.
        return leading + rulePrefix + `$${inner.trim()}$` + trailing;
      });
      return patchedCells.join('&');
    });
    return `\\begin{tabular}${colSpec}${patchedRows.join('\\\\')}\\end{tabular}`;
  });
}

function splitTabularRowCells(row) {
  // '&' 로 분리하되 중괄호 깊이를 추적해 \text{a & b} 같은 내부 & 는 분리하지 않는다.
  // \{ \} 는 리터럴 중괄호라 깊이에 넣지 않는다. 넣으면 그 행의 열 구분자가
  // 칸 내용으로 남아 \settowidth 안에서 "Misplaced alignment tab character &" 가 난다.
  const cells = [];
  let depth = 0;
  let buf = '';
  for (let i = 0; i < row.length; i += 1) {
    const ch = row[i];
    if (ch === '\\') {
      const next = row[i + 1];
      if (next === '\\' || next === '{' || next === '}') {
        buf += ch + next;
        i += 1;
        continue;
      }
    }
    if (ch === '{') depth += 1;
    else if (ch === '}') depth = Math.max(0, depth - 1);
    if (ch === '&' && depth === 0) {
      cells.push(buf);
      buf = '';
    } else {
      buf += ch;
    }
  }
  cells.push(buf);
  return cells;
}

const BOX_START_RE = /\[박스시작\]/;
const BOX_END_RE = /\[박스끝\]/;
// 상자 안에 든 raw 표의 자리 표시(상자 줄 하나). n 은 그 상자 안에서의 순번(1부터).
const BOX_TABLE_SLOT_RE = /^\s*\[\[YGG_BOX_TABLE_(\d+)\]\]\s*$/;
const boxTableSlot = (n) => `[[YGG_BOX_TABLE_${n}]]`;
// VLM 추출 경로에서 넣는 "보기" 박스 경계 마커. 기존 HWPX 파이프라인은 `<보기>` 기호가 있는
// [박스시작]...[박스끝] 을 bogi 로 분류하지만, VLM 경로는 [보기시작]/[보기끝] 한 쌍으로
// 내려보낸다. 전처리 단계에서 [박스시작]+<보기>/[박스끝] 로 정규화해 기존 분기를 재사용한다.
const BOGI_MARKER_START_RE = /\[보기시작\]/g;
const BOGI_MARKER_END_RE = /\[보기끝\]/g;
// VLM 추출 경로에서 넣는 "이미 LaTeX tabular 로 재현된 표" 경계 마커.
// parseStemSegments 가 이 마커를 만나면 사이 내용을 그대로 raw LaTeX 블록으로 내보낸다.
const RAW_TABLE_START_RE = /\[표시작\]/;
const RAW_TABLE_END_RE = /\[표끝\]/;
const BOGI_RE = /<\s*보\s*기\s*>/;
// 원문자(동그라미) 라벨: 동그라미 한글 ㉠–㉭(U+3260–U+326D), 동그라미 숫자 ①–⑳.
// 조건제시박스에서 `㉠ y=...` 처럼 항목 머리표로 자주 쓰인다. 라벨 뒤 공백이 있어야 항목으로 인식.
const BOGI_ITEM_SPLIT_RE =
  /(?=(?:[ㄱ-ㅎ]\.\s*|(?:\(|（)\s*[ㄱ-ㅎ가나다라마바사아자차카타파하]\s*(?:\)|）)\s*|[\u3260-\u326D\u2460-\u2473]\s+))/;
const BOGI_ITEM_RE =
  /^(?:([ㄱ-ㅎ])\.\s*|(?:\(|（)\s*([ㄱ-ㅎ가나다라마바사아자차카타파하]|\d{1,2})\s*(?:\)|）)\s*|([\u3260-\u326D\u2460-\u2473])\s+)/;

function bogiLabelTextFromMatch(match) {
  if (!match) return '';
  // match[3] = 원문자(㉠/①…) 라벨. 장식 없이 글자 그대로 라벨로 사용.
  if (match[3]) return match[3];
  const label = match[1] || match[2] || '';
  return match[1] ? `${label}.` : `(${label})`;
}

function stripMarkers(text) {
  return String(text || '')
    .replace(PARAGRAPH_MARKER_RE, ' ')
    .replace(MATH_LINE_BREAK_MARKER_RE, ' ')
    .replace(MATH_DISPLAY_LINE_MARKER_RE, ' ')
    .replace(MATH_DISPLAY_BLOCK_START_RE, ' ')
    .replace(MATH_DISPLAY_BLOCK_END_RE, ' ')
    .replace(BOGI_MARKER_RE, '');
}

// 방어적 전처리: 외부에서 흘러들어온 MathJax 스타일 수식 구분자(\(...\), \[...\], $...$, $$...$$)
// 를 모두 "구분자만 벗기고 내부 내용은 그대로" 남긴다.
//
// 배경: 이 렌더러의 smartTexLine 은 한국어가 아닌 모든 연속 구간을 자동으로
//   $\displaystyle ...$ 로 감싼다. 그래서 stem/choice 본문에 이미 $...$ 나 \(...\)
//   가 들어 있으면 이중 감싸기가 발생해 xelatex 에서 "Bad math environment" 로 실패한다.
//   DB 에 들어오는 정상 경로(HWPX 추출기)는 구분자 없이 raw LaTeX 명령만 남기므로
//   이 전처리는 "그 규약을 지키지 않은 입력을 한 번 정리" 하는 역할.
function stripMathDelimiters(text) {
  let s = String(text || '');
  if (!s) return s;
  // "\\(" → "\(" / "\\[" → "\[" (오탈자 방어)
  s = s.replace(/\\\\\(/g, '\\(').replace(/\\\\\)/g, '\\)');
  s = s.replace(/\\\\\[/g, '\\[').replace(/\\\\\]/g, '\\]');
  // \[...\] → inner / \(...\) → inner
  s = s.replace(/\\\[([\s\S]*?)\\\]/g, (_, inner) => inner);
  s = s.replace(/\\\(([\s\S]*?)\\\)/g, (_, inner) => inner);
  // $$...$$ → inner / $...$ → inner (개행 미포함, 너무 긴 매치 방지)
  s = s.replace(/\$\$([\s\S]*?)\$\$/g, (_, inner) => inner);
  s = s.replace(/\$([^$\n]+?)\$/g, (_, inner) => inner);
  return s;
}

function escapeLatexText(text) {
  return String(text || '')
    .replace(/\\/g, '\x00BK\x00')
    .replace(/[&%$#_{}]/g, (ch) => `\\${ch}`)
    .replace(/~/g, '\\textasciitilde{}')
    .replace(/\^/g, '\\textasciicircum{}')
    .replace(/\x00BK\x00/g, '\\textbackslash{}');
}

/**
 * Korean segment regex — MUST start with a Hangul syllable.
 * Then continues through Hangul + whitespace + common Korean punctuation.
 * Standalone spaces/commas between non-Korean chars do NOT match,
 * so "x = 6, y = -2" stays as one contiguous math segment.
 */
const KOREAN_SEG_RE =
  /[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣][\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣\s,.\u3001\u3002?!:;·…\u00B7]*/g;

/**
 * 수식 바로 뒤에 띄어쓰기 없이 붙은 한글("A에서", "(단,") 앞에 넣는 줄바꿈 벌점.
 *
 * 본문은 어절 사이(공백)에서만 줄을 바꾸지만, TeX 은 수식이 끝난 자리도 줄바꿈 지점으로
 * 삼는다. 그래서 "상자 A" 에서 줄이 끝나고 "에서" 가 다음 줄로 떨어지거나 여는 괄호만 줄
 * 끝에 남았다. 벌점을 넣으면 그 자리는 다른 끊을 곳이 없을 때만 끊긴다.
 * `\nobreak`(10000) 로 완전히 막으면 긴 수식 + 조사가 한 줄에 안 들어갈 때 줄 밖으로 넘친다.
 */
const MATH_GLUED_HANGUL_PENALTY = '\\penalty9999{}';

function wrapHangulRunsForMath(input) {
  return String(input || '').replace(KOREAN_SEG_RE, (match) => `\\text{${escapeLatexText(match)}}`);
}

/**
 * 수식 명령(\xrightarrow, \overset 등) 인자 안의 한글을 \text{}로 감싼다.
 *
 * VLM 추출물에서 `\xrightarrow{(가)}` 처럼 화살표/액센트 명령의 라벨에 한글이
 * 그대로 들어오는 경우, smartTexLineCore 의 KOREAN_SEG_RE 분할 단계에서 한글만
 * 떨어져 나와 `\xrightarrow{($가$\displaystyle )}` 같은 깨진 LaTeX 가 생성되고
 * "Missing } inserted" 컴파일 오류가 난다. 분할 이전에 인자 속 한글을 \text{} 로
 * 감싸 두면 이후 protectLatexTextBlocks 가 보호해 KOREAN_SEG_RE 가 건드리지 못한다.
 *
 * - 인자에 한글이 없으면 변환하지 않는다(순수 수식 라벨은 그대로 유지).
 * - `[under]{over}` 형태의 선택 인자/필수 인자 모두 처리한다(명령당 최대 2개).
 */
const MATH_LABEL_COMMAND_RE =
  /^\\(xrightarrow|xleftarrow|xRightarrow|xLeftarrow|xrightleftharpoons|xleftrightarrow|overset|underset|stackrel)(?![A-Za-z])/;
const HANGUL_RUN_RE = /[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣]+/g;

function wrapKoreanRunsInLabelArg(content) {
  if (!/[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣]/.test(content)) return content;
  return content.replace(HANGUL_RUN_RE, (run) => `\\text{${escapeLatexText(run)}}`);
}

function wrapKoreanInMathLabelArgs(input) {
  const source = String(input || '');
  if (!/[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣]/.test(source)) return source;
  if (!source.includes('\\')) return source;

  let out = '';
  let i = 0;
  while (i < source.length) {
    const m = source.slice(i).match(MATH_LABEL_COMMAND_RE);
    if (!m) {
      out += source[i];
      i += 1;
      continue;
    }
    out += m[0];
    i += m[0].length;

    let argsConsumed = 0;
    while (argsConsumed < 2 && i < source.length) {
      let j = i;
      while (j < source.length && /\s/.test(source[j])) j += 1;
      const open = source[j];
      if (open !== '{' && open !== '[') break;
      const close = open === '{' ? '}' : ']';
      let depth = 0;
      let k = j;
      let end = -1;
      while (k < source.length) {
        const ch = source[k];
        if (ch === '\\') {
          k += 2;
          continue;
        }
        if (ch === open) depth += 1;
        else if (ch === close) {
          depth -= 1;
          if (depth === 0) {
            end = k;
            break;
          }
        }
        k += 1;
      }
      if (end < 0) break;
      out += source.slice(i, j);
      out += open + wrapKoreanRunsInLabelArg(source.slice(j + 1, end)) + close;
      i = end + 1;
      argsConsumed += 1;
    }
  }
  return out;
}

function firstUnmatchedRightParenDelimiter(source) {
  const src = String(source || '');
  const re = /\\(left|right)\s*([()])/g;
  let depth = 0;
  let match;
  while ((match = re.exec(src)) !== null) {
    const [, side, delim] = match;
    if (side === 'left' && delim === '(') {
      depth += 1;
      continue;
    }
    if (side === 'right' && delim === ')') {
      if (depth === 0) return { index: match.index, length: match[0].length };
      depth -= 1;
    }
  }
  return null;
}

function downgradeKoreanSplitLeftRightParens(parts) {
  if (!Array.isArray(parts) || parts.length < 3) return parts;
  for (let i = 0; i + 2 < parts.length; i += 1) {
    const leftSeg = parts[i];
    const textSeg = parts[i + 1];
    const rightSeg = parts[i + 2];
    if (leftSeg?.type !== 'math' || textSeg?.type !== 'text' || rightSeg?.type !== 'math') {
      continue;
    }
    const leftMatch = String(leftSeg.value || '').match(/\\left\s*\((\s*)$/);
    if (!leftMatch) continue;
    const right = firstUnmatchedRightParenDelimiter(rightSeg.value);
    if (!right) continue;

    // A Korean text segment can split `\left( 단, ... \right)` into separate
    // math modes. Only that compile-failing boundary case is downgraded.
    leftSeg.value = String(leftSeg.value || '').replace(/\\left\s*\((\s*)$/, `($1`);
    rightSeg.value =
      String(rightSeg.value || '').slice(0, right.index) +
      ')' +
      String(rightSeg.value || '').slice(right.index + right.length);
  }
  return parts;
}

function buildEquationLookup(equations) {
  if (!Array.isArray(equations) || equations.length === 0) return [];
  return equations
    .filter((eq) => eq?.latex && (eq.raw || eq.latex))
    .map((eq) => ({ raw: String(eq.raw || eq.latex), latex: String(eq.latex) }))
    .sort((a, b) => b.raw.length - a.raw.length);
}

function applyEquationLookup(mathContent, lookup) {
  if (lookup.length === 0) return mathContent;
  let result = mathContent;
  for (const { raw, latex } of lookup) {
    if (raw === latex) continue;
    if (!result.includes(raw)) continue;
    if (latex === `\\${raw}` && result.includes(latex)) continue;
    const escaped = raw.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const re = new RegExp(`(?<!\\\\)${escaped}`, 'g');
    result = result.replace(re, latex);
  }
  return result;
}

function splitMathAtTopLevelCommaSpace(math) {
  const chunks = [];
  let start = 0;
  let depth = 0;
  for (let i = 0; i < math.length; i++) {
    const ch = math[i];
    // \left ... \right 는 논리적 괄호 쌍이므로 depth 로 추적.
    if (ch === '\\') {
      if (math.startsWith('\\left', i)) {
        depth += 1;
        i += 4;
        continue;
      }
      if (math.startsWith('\\right', i)) {
        depth = Math.max(0, depth - 1);
        i += 5;
        continue;
      }
      // 백슬래시만 건너뛰면 `\, ` 의 쉼표가 목록 구분자로 오인되어
      // `$A_k \$` 처럼 닫는 $ 가 이스케이프되고 문서 컴파일이 실패한다.
      const next = math[i + 1];
      if (next && /[A-Za-z]/.test(next)) {
        i += 1;
        while (i + 1 < math.length && /[A-Za-z]/.test(math[i + 1])) i += 1;
      } else if (next) {
        i += 1;
      }
      continue;
    }
    if (ch === '{' || ch === '(' || ch === '[') depth += 1;
    else if (ch === '}' || ch === ')' || ch === ']') depth = Math.max(0, depth - 1);
    else if (depth === 0 && ch === ',' && i + 1 < math.length && /\s/.test(math[i + 1])) {
      const piece = math.substring(start, i).trim();
      if (piece) chunks.push(piece);
      let j = i + 1;
      while (j < math.length && /\s/.test(math[j])) j += 1;
      start = j;
      i = j - 1;
    }
  }
  const tail = math.substring(start).trim();
  if (tail) chunks.push(tail);
  if (chunks.length === 0) chunks.push(math);
  return chunks;
}

// `\left( … \right)` 로 감싼 조건문의 자동 줄바꿈 최소 길이(내용 문자 기준).
//   좌표 `(a, b)` 나 순서쌍처럼 짧은 괄호식이 쉼표에서 두 줄로 갈라지지 않게 한다.
const PAREN_AUTO_BREAK_MIN_INNER_LEN = 40;

// 세그먼트 전체가 하나의 `\left( … \right)` 쌍일 때만 그 내용을 돌려준다.
//   중간에서 닫히고 다시 열리는 경우(`\left(a\right)+\left(b\right)`)나 바깥 구분자가
//   괄호가 아닌 경우는 대상이 아니므로 null.
function outerLeftRightParenInner(math) {
  const src = String(math || '').trim();
  if (!/^\\left\s*\(/.test(src)) return null;
  const re = /\\(left|right)\s*(\\[a-zA-Z]+|\\.|[^\s])/g;
  let depth = 0;
  let innerStart = -1;
  let match;
  while ((match = re.exec(src)) !== null) {
    if (match[1] === 'left') {
      depth += 1;
      if (depth === 1) {
        if (match.index !== 0 || match[2] !== '(') return null;
        innerStart = match.index + match[0].length;
      }
      continue;
    }
    depth -= 1;
    if (depth === 0) {
      if (match[2] !== ')') return null;
      if (match.index + match[0].length !== src.length) return null;
      return src.slice(innerStart, match.index);
    }
  }
  return null;
}

/**
 * `\left( … \right)` 는 TeX 이 하나의 부분식으로 묶어 내부 줄바꿈을 금지한다.
 * 그래서 `(단, sin 75° = …, tan 75° = … 으로 계산한다.)` 같은 긴 조건문이 좁은 단
 * (예: 오른쪽 어울림 그림 옆 본문)에 오면 줄 끝을 넘겨도 끊기지 않고 그대로 흘러
 * 그림 영역을 침범한다.
 *
 * 최상위 `, ` 마다 빈 구분자(`\right.` / `\left.`)로 부분식을 끊어 쉼표 뒤에 줄바꿈
 * 지점을 만든다. 각 조각에 원본 내용 전체의 `\vphantom` 을 넣어, 조각별로 높이가
 * 달라 여는 괄호와 닫는 괄호 크기가 어긋나는 것을 막는다.
 *
 * 대상이 아니면 null 을 돌려주고 호출부가 기존 경로를 그대로 쓴다.
 */
function splitBreakableParenthesizedMath(math) {
  const inner = outerLeftRightParenInner(math);
  if (!inner) return null;
  if (inner.length < PAREN_AUTO_BREAK_MIN_INNER_LEN) return null;
  // array/cases 처럼 행·열 구분자를 가진 구조는 \vphantom 복제 대상이 아니다.
  if (/\\begin\{|&|\\\\/.test(inner)) return null;
  const chunks = splitMathAtTopLevelCommaSpace(inner);
  if (chunks.length < 2) return null;
  const phantom = `\\vphantom{${inner}}`;
  const lastIdx = chunks.length - 1;
  return chunks.map((chunk, idx) => {
    const open = idx === 0 ? '\\left(' : '\\left.';
    const close = idx === lastIdx ? '\\right)' : '\\right.';
    // 빈 구분자(`.`)도 \nulldelimiterspace(기본 1.2pt) 만큼 자리를 차지해, 조각
    //   경계에서 텍스트 모드 쉼표 앞이 벌어진다. 조각별 math 그룹 안에서만 0 으로 둔다.
    return `\\nulldelimiterspace=0pt ${open}${phantom}${chunk}${close}`;
  });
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

function stripLatexTextWrappers(input) {
  let out = String(input || '');
  for (let i = 0; i < 6; i += 1) {
    const next = out
      .replace(/\\(?:text|mathrm)\s*\{([^{}]*)\}/g, '$1')
      .replace(/\\textstyle\b/g, '')
      .replace(/\\displaystyle\b/g, '');
    if (next === out) break;
    out = next;
  }
  return out.replace(/\s+/g, ' ').trim();
}

function findMatchingCurlyBrace(src, openIdx) {
  if (src[openIdx] !== '{') return -1;
  let depth = 0;
  for (let i = openIdx; i < src.length; i += 1) {
    const ch = src[i];
    if (ch === '\\') {
      i += 1;
      continue;
    }
    if (ch === '{') depth += 1;
    else if (ch === '}') {
      depth -= 1;
      if (depth === 0) return i;
    }
  }
  return -1;
}

function isFractionOnlySqrtArgument(arg) {
  const body = String(arg || '').trim().replace(/^\\displaystyle\s+/, '');
  return /^\\(?:dfrac|frac|tfrac)\s*\{[\s\S]*\}\s*\{[\s\S]*\}$/.test(body);
}

function padSqrtFractionContent(math) {
  const src = String(math || '');
  if (!src.includes('\\sqrt')) return src;
  let out = '';
  let pos = 0;

  while (pos < src.length) {
    const idx = src.indexOf('\\sqrt', pos);
    if (idx < 0) {
      out += src.slice(pos);
      break;
    }
    out += src.slice(pos, idx);
    let cursor = idx + '\\sqrt'.length;
    while (cursor < src.length && /\s/.test(src[cursor])) cursor += 1;
    // n-th roots have separate visual constraints; leave them unchanged for now.
    if (src[cursor] === '[') {
      out += src.slice(idx, cursor + 1);
      pos = cursor + 1;
      continue;
    }
    if (src[cursor] !== '{') {
      out += src.slice(idx, cursor);
      pos = cursor;
      continue;
    }
    const close = findMatchingCurlyBrace(src, cursor);
    if (close < 0) {
      out += src.slice(idx);
      break;
    }
    const inner = src.slice(cursor + 1, close);
    if (isFractionOnlySqrtArgument(inner)) {
      const normalizedInner = inner.trim().replace(/^\\displaystyle\s+/, '');
      out += `\\mtsqrtpad{${normalizedInner}}`;
    } else {
      out += src.slice(idx, close + 1);
    }
    pos = close + 1;
  }
  return out;
}

// 집합의 조건 막대 자리. 맨 바깥의 막대가 짝수 개면 절댓값 쌍뿐이라고 보고 -1 을 돌려준다
//   (예: \{1-|-2|^{5}\} 는 집합이 아니라 중괄호로 묶은 식이다. 첫 막대를 조건 막대로 잡으면
//   남은 막대가 식 밖의 것과 짝을 지어 조판이 깨진다).
function findTopLevelSetBar(body) {
  let braceDepth = 0;
  let parenDepth = 0;
  let bracketDepth = 0;
  let first = -1;
  let count = 0;
  for (let i = 0; i < body.length; i += 1) {
    const ch = body[i];
    if (ch === '\\') {
      const command = body.slice(i).match(/^\\[A-Za-z]+/);
      if (command) {
        i += command[0].length - 1;
        continue;
      }
      i += 1;
      continue;
    }
    if (ch === '{') braceDepth += 1;
    else if (ch === '}') braceDepth = Math.max(0, braceDepth - 1);
    else if (ch === '(') parenDepth += 1;
    else if (ch === ')') parenDepth = Math.max(0, parenDepth - 1);
    else if (ch === '[') bracketDepth += 1;
    else if (ch === ']') bracketDepth = Math.max(0, bracketDepth - 1);
    else if (ch === '|' && braceDepth === 0 && parenDepth === 0 && bracketDepth === 0) {
      if (/\\middle\s*$/.test(body.slice(0, i))) continue;
      if (first < 0) first = i;
      count += 1;
    }
  }
  return count % 2 === 1 ? first : -1;
}

function normalizeSetBuilderBars(math) {
  const src = String(math || '');
  if (!src.includes('\\{') || !src.includes('|') || !src.includes('\\}')) return src;
  let out = '';
  let cursor = 0;
  while (cursor < src.length) {
    const start = src.indexOf('\\{', cursor);
    if (start < 0) {
      out += src.slice(cursor);
      break;
    }
    out += src.slice(cursor, start);
    if (/\\(?:left|right)\s*$/.test(src.slice(0, start))) {
      out += '\\{';
      cursor = start + 2;
      continue;
    }
    let pos = start + 2;
    let nested = 0;
    let end = -1;
    while (pos < src.length) {
      if (src.startsWith('\\{', pos)) {
        nested += 1;
        pos += 2;
        continue;
      }
      if (src.startsWith('\\}', pos)) {
        if (nested === 0) {
          end = pos;
          break;
        }
        nested -= 1;
        pos += 2;
        continue;
      }
      pos += 1;
    }
    if (end < 0) {
      out += src.slice(start);
      break;
    }
    const body = src.slice(start + 2, end);
    const bar = findTopLevelSetBar(body);
    if (bar < 0) {
      out += src.slice(start, end + 2);
    } else {
      const left = body.slice(0, bar).trim();
      const right = body.slice(bar + 1).trim();
      if (left && right) {
        out += `\\YggSetBuilder{${wrapHangulRunsForMath(left)}}{${wrapHangulRunsForMath(right)}}`;
      } else {
        out += src.slice(start, end + 2);
      }
    }
    cursor = end + 2;
  }
  return out;
}

function readBracedArgument(src, start) {
  let cursor = start;
  while (cursor < src.length && /\s/.test(src[cursor])) cursor += 1;
  if (src[cursor] !== '{') return null;
  const close = findMatchingCurlyBrace(src, cursor);
  if (close < 0) return null;
  return {
    body: src.slice(cursor + 1, close),
    end: close + 1,
  };
}

function readDfracExpression(src, start) {
  if (!String(src || '').startsWith('\\dfrac', start)) return null;
  const cursor = start + '\\dfrac'.length;
  if (/[A-Za-z]/.test(src[cursor] || '')) return null;
  const num = readBracedArgument(src, cursor);
  if (!num) return null;
  const den = readBracedArgument(src, num.end);
  if (!den) return null;
  return {
    num: num.body.trim(),
    den: den.body.trim(),
    end: den.end,
  };
}

function shrinkLogDenominatorFractions(input) {
  const src = String(input || '');
  if (!src.includes('\\dfrac') || !src.includes('\\log')) return src;
  let out = '';
  let pos = 0;
  const fracRe = /\\dfrac(?![A-Za-z])/g;
  while (pos < src.length) {
    fracRe.lastIndex = pos;
    const match = fracRe.exec(src);
    if (!match) {
      out += src.slice(pos);
      break;
    }
    const idx = match.index;
    out += src.slice(pos, idx);
    const num = readBracedArgument(src, fracRe.lastIndex);
    if (!num) {
      out += src.slice(idx, fracRe.lastIndex);
      pos = fracRe.lastIndex;
      continue;
    }
    const den = readBracedArgument(src, num.end);
    if (!den) {
      out += src.slice(idx, num.end);
      pos = num.end;
      continue;
    }
    const original = src.slice(idx, den.end);
    if (/\\log(?![A-Za-z])/.test(den.body)) {
      out += `\\YggSmallFrac{${num.body.trim()}}{${den.body.trim()}}`;
    } else {
      out += original;
    }
    pos = den.end;
  }
  return out;
}

function readOptionalLogSubscriptEnd(src, start) {
  let cursor = start;
  while (cursor < src.length && /\s/.test(src[cursor])) cursor += 1;
  if (src[cursor] !== '_') return start;
  cursor += 1;
  while (cursor < src.length && /\s/.test(src[cursor])) cursor += 1;
  if (src[cursor] === '{') {
    const arg = readBracedArgument(src, cursor);
    return arg ? arg.end : start;
  }
  if (src[cursor] === '\\') {
    cursor += 1;
    while (cursor < src.length && /[A-Za-z]/.test(src[cursor])) cursor += 1;
    return cursor;
  }
  return cursor < src.length ? cursor + 1 : start;
}

function shrinkLogArgumentFractions(input) {
  const src = String(input || '');
  if (!src.includes('\\dfrac') || !src.includes('\\log')) return src;
  let out = '';
  let pos = 0;
  while (pos < src.length) {
    const idx = src.indexOf('\\log', pos);
    if (idx < 0) {
      out += src.slice(pos);
      break;
    }
    if (/[A-Za-z]/.test(src[idx + '\\log'.length] || '')) {
      out += src.slice(pos, idx + '\\log'.length);
      pos = idx + '\\log'.length;
      continue;
    }
    out += src.slice(pos, idx);
    const subEnd = readOptionalLogSubscriptEnd(src, idx + '\\log'.length);
    let cursor = subEnd;
    while (cursor < src.length && /\s/.test(src[cursor])) cursor += 1;
    const head = src.slice(idx, cursor);
    if (src[cursor] === '{') {
      const arg = readBracedArgument(src, cursor);
      if (arg) {
        const body = arg.body.trim();
        const frac = readDfracExpression(body, 0);
        if (frac && frac.end === body.length) {
          out += `${head}{\\YggSmallFrac{${frac.num}}{${frac.den}}}`;
          pos = arg.end;
          continue;
        }
      }
    } else {
      const frac = readDfracExpression(src, cursor);
      if (frac) {
        out += `${head}\\YggSmallFrac{${frac.num}}{${frac.den}}`;
        pos = frac.end;
        continue;
      }
    }
    out += head;
    pos = cursor;
  }
  return out;
}

function shrinkExponentFractions(input) {
  const src = String(input || '');
  if (!src.includes('^') || !src.includes('\\dfrac')) return src;
  let out = '';
  let pos = 0;
  while (pos < src.length) {
    const idx = src.indexOf('^', pos);
    if (idx < 0) {
      out += src.slice(pos);
      break;
    }
    out += src.slice(pos, idx);
    let cursor = idx + 1;
    while (cursor < src.length && /\s/.test(src[cursor])) cursor += 1;
    if (src[cursor] === '{') {
      const arg = readBracedArgument(src, cursor);
      if (arg) {
        const body = arg.body.trim();
        const frac = readDfracExpression(body, 0);
        if (frac && frac.end === body.length) {
          out += `^{\\YggSmallFrac{${frac.num}}{${frac.den}}}`;
          pos = arg.end;
          continue;
        }
      }
    } else {
      const frac = readDfracExpression(src, cursor);
      if (frac) {
        out += `^{\\YggSmallFrac{${frac.num}}{${frac.den}}}`;
        pos = frac.end;
        continue;
      }
    }
    out += src.slice(idx, cursor);
    pos = cursor;
  }
  return out;
}

// resolveProtectedText: \text{...} 를 보호 토큰으로 바꿔 둔 호출처가 토큰을 원래 글로 되돌리는 함수를 넘긴다.
//   구간별 식의 조건 칸 폭을 잴 때만 쓰고, 출력에는 토큰이 그대로 남는다.
function normalizeMathSegment(mathContent, { resolveProtectedText } = {}) {
  let out = String(mathContent || '');

  out = out.replace(/×/g, '\\times');
  out = out.replace(/÷/g, '\\div');
  out = out.replace(/(?<!\\)%/g, '\\%');
  // VLM/answer text may save Celsius as "\circC". TeX reads that as one
  // undefined command (\circC), so separate the unit letter before compile.
  out = out.replace(/℃/g, '^{\\circ}C');
  // 각도는 ^{\circ} 로 쓴다. AI 가 가끔 엔진에 없는 \degree 로 옮기므로 같은 표기로 맞춘다.
  out = out.replace(/\^\s*\{\s*\\degree\s*\}/g, '^{\\circ}');
  out = out.replace(/\^?\s*\\degree(?![A-Za-z])/g, '^{\\circ}');
  out = out.replace(/\\circ(?=[CFKcfk]\b)/g, '\\circ ');
  out = out.replace(/\\pi(?=(?:cm|mm|m|km|g|kg)\b)/g, '\\pi ');
  out = out.replace(/[∅]/g, '\\YggEmptySet{}');
  out = out.replace(/\\(?:emptyset|varnothing)(?![A-Za-z])/g, '\\YggEmptySet{}');
  out = normalizeCompactFractionCommands(out);
  // Some extracted box/display lines carry a LaTeX line-break marker at the
  // very end of a standalone math segment. Once wrapped as "$...$", that
  // becomes "$... \\$" and XeLaTeX fails with "There's no line here to end".
  // Keep internal row breaks intact; only trim orphaned final breaks.
  out = out.replace(/(?:\\\\\s*)+$/g, '');

  // 분수 크기 일관성: \frac 은 주변 math style(text/display) 에 따라 크기가 바뀐다.
  //   본문은 $\displaystyle ...$ 로 감싸지만, 중첩 분수(분자/분모 안의 \frac)는
  //   자동으로 \textstyle 로 축소되어 '큰 분수 안의 작은 분수' 가 생긴다.
  //   → \dfrac 은 어느 컨텍스트에서도 강제 displaystyle 이므로 모든 \frac 을 \dfrac 로 통일.
  //   이미 \dfrac 또는 \tfrac 로 명시된 경우는 건드리지 않는다.
  out = out.replace(/\\frac(?![a-zA-Z])/g, '\\dfrac');
  out = shrinkLogDenominatorFractions(out);
  out = shrinkLogArgumentFractions(out);
  out = shrinkExponentFractions(out);

  // 지수 자리에 들어간 빈칸은 일반 답안 빈칸보다 작은 정사각형으로 렌더링.
  out = out.replace(/\^\s*\{\s*box\s*\{\s*~~\s*\}\s*\}/gi, '^{\\mtexponentemptybox{}}');
  out = out.replace(/\^\s*\{\s*box\s*\{\s*\}\s*\}/gi, '^{\\mtexponentemptybox{}}');
  out = out.replace(/\^\s*box\s*\{\s*~~\s*\}/gi, '^{\\mtexponentemptybox{}}');
  out = out.replace(/\^\s*box\s*\{\s*\}/gi, '^{\\mtexponentemptybox{}}');
  out = out.replace(/\^\s*\{\s*\\square\s*\}/g, '^{\\mtexponentemptybox{}}');
  out = out.replace(/\^\s*\\square(?!\s*[A-Za-z가-힣])(?![a-zA-Z])/g, '^{\\mtexponentemptybox{}}');

  // box{~~} (빈 박스) → 정사각형 빈칸 네모.
  out = out.replace(/\[(?:BOX|box|blank|빈칸|네모)\]/g, '\\mtemptybox{}');
  out = out.replace(/\bBOX\b/g, '\\mtemptybox{}');
  out = out.replace(/(?<![\\A-Za-z])box\s*\{\s*(?:~~)?\s*\}/gi, '\\mtemptybox{}');
  // □ABFE / □CDEF 처럼 도형 이름 앞의 사각형 기호는 빈칸이 아니라 \square 로 유지.
  // 도형 이름은 \text{ABCD} 처럼 서체 매크로로 감싸져 들어오는 경우가 대부분이다.
  out = out.replace(/[□▢◻](?=\s*(?:[A-Z]{2,}|\\(?:text|mathrm|mathit|mathsf|mbox|rm)\s*\{\s*[A-Z]))/g, '\\square ');
  out = out.replace(/[□▢◻]/g, '\\mtemptybox{}');
  // \square ABCD / \square \text{ABCD} 처럼 도형 이름 앞에 붙은 사각형 기호는
  // 빈칸이 아니라 "사각형 ABCD" 를 뜻하는 도형 기호이므로 정사각형으로 렌더한다.
  // 이 단계에서는 \text{ABCD} 가 이미 protectLatexTextBlocks 의 센티널로 치환돼 있으므로
  // 센티널도 도형 이름으로 인정해야 한다.
  out = out.replace(
    /\\square(?![a-zA-Z])\s*(?=[A-Za-z가-힣]|\u0000LATEXTEXT|\\(?:text|mathrm|mathit|mathsf|mbox|rm)\s*\{)/g,
    '\\mtshapesquare{}',
  );
  out = out.replace(/\\square(?![a-zA-Z])/g, '\\mtemptybox{}');
  // ◆ x^2 같은 마름모 라벨 뒤 일반 공백은 math mode 에서 사라진다.
  // 라벨 기호 뒤의 추출 공백은 수식 공백 명령으로 고정해 보이게 유지한다.
  out = out.replace(/([◆◇⬦⬥⋄])\s+/g, '\\text{$1}\\;');
  out = out.replace(/(?<!\\text\{)([◆◇])/g, '\\text{$1}');
  out = out.replace(/\\(?:diamond|lozenge|blacklozenge)(?![A-Za-z])\s+/g, (m) => `${m.trim()}\\;`);
  // 채운 도형 기호는 Latin Modern Math 에 글리프가 없어 빈칸으로 찍힌다(▲ 꼴 일반식 등). 본문 폰트 글자로 출력.
  const filledShapes = { blacktriangle: '▲', blacktriangledown: '▼', blacksquare: '■', bigstar: '★' };
  out = out.replace(/\\(blacktriangle|blacktriangledown|blacksquare|bigstar)(?![A-Za-z])\s*/g, (_, name) => `\\text{${filledShapes[name]}}`);
  // 명령이 아니라 글자로 적힌 채운 도형("(★)에 의하여" 같은 식 참조 기호)도 같은 이유로 본문 폰트 글자로 출력.
  out = out.replace(/(?<!\\text\{)([▲▼■★])/g, '\\text{$1}');
  // ① 7처럼 박스 안에서 동그라미 번호 바로 뒤에 숫자/수식이 오면 해당 조각이
  // math mode 로 감싸져 일반 공백이 사라진다. 라벨 뒤 공백을 명시적 수식 공백으로 고정.
  out = out.replace(/([①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳])\s+(?=[+\-−]?\d|\\(?:d?frac|text)(?![A-Za-z]))/g, '$1\\;');
  // 원문자 범위 표기 "㉠~㉧" 의 물결(~)은 math mode 에서 공백으로 사라지므로 ∼(\sim) 으로 고정.
  out = out.replace(/([\u2460-\u24FF\u3200-\u321E\u3260-\u327F])\s*~\s*([\u2460-\u24FF\u3200-\u321E\u3260-\u327F])/g, '$1\\sim $2');
  // 원문자·괄호 문자는 수식 폰트에 글리프가 없어 math mode 로 들어가면 서버 PDF 에서 통째로 누락된다
  // (본문 폰트엔 글리프 존재). \text{} 로 감싸 본문 폰트로 강제 출력.
  //   동그라미·괄호 숫자와 알파벳(①–⑳, ⑴, ⒜, Ⓐ, ⓐ–ⓩ), 괄호·동그라미 한글(㈀–㈛, ㉠–㉻).
  out = out.replace(/[\u2460-\u24FF\u3200-\u321E\u3260-\u327F]/g, (ch) => `\\text{${ch}}`);
  // 로마 숫자(Ⅰ–Ⅻ, ⅰ–ⅻ)도 수식 폰트에 글리프가 없어 "( )" 처럼 빈칸으로 찍힌다.
  // 경우 나누기 번호 "(ⅰ)"·"ⅰ)" 는 괄호째 본문 폰트로 찍고, 번호 뒤 공백을 수식 공백으로 지킨다.
  out = out.replace(/([(（]?)([\u2160-\u217F]+)([)）]?)(\s*)/g, (_m, open, roman, close, space) => (
    close
      ? `\\text{${open}${roman}${close}}${space ? '\\;' : ''}`
      : `${open}\\text{${roman}}${space}`
  ));
  // 여러 단계 경우 번호 "(ⅰ-ⓐ)"·"(ⅰ-ⓐ-①)" 는 한 덩어리 글자로 찍는다. 조각마다 수식으로 두면
  // 붙임표가 뺄셈 기호로 찍히고 번호 뒤 공백이 사라진다.
  out = out.replace(
    /([(（])\s*(\\text\{[^{}]{1,3}\}(?:\s*[-‐–−]\s*(?:\\text\{[^{}]{1,3}\}|\d{1,2}|[A-Za-z]))+)\s*([)）])(\s*)/g,
    (_m, open, label, close, space) => {
      const plain = label.replace(/\\text\{([^{}]{1,3})\}/g, '$1').replace(/\s*[-‐–−]\s*/g, '-');
      return `\\text{${open}${plain}${close}}${space ? '\\;' : ''}`;
    },
  );
  // DB 에 이미 들어가 있는 \boxed{\phantom{...}} 또는 \boxed{~~} 형태도 정사각형 빈칸 네모로 치환.
  out = out.replace(/\\boxed\s*\{\s*\\phantom\s*\{[^}]*\}\s*\}/g, '\\mtemptybox{}');
  out = out.replace(/\\boxed\s*\{\s*(?:~+|\s*)\s*\}/g, '\\mtemptybox{}');
  // VLM 추출에서 \times·\div 등 연산자 매크로가 box{} placeholder 와 공백 없이 붙어
  //   \timesbox{(나)} 처럼 미정의 제어열이 되는 경우가 있다. 분리해 placeholder 변환이
  //   되도록 연산자 매크로 뒤에 공백을 넣어 box{} 를 노출시킨다.
  out = out.replace(/\\(times|div|cdot|pm|mp|ast|star|circ|bullet)box\{/g, '\\$1 box{');
  // box{X} (내용이 있는 박스) → \boxed{X}. 한글 라벨이 들어간 box{(가)}류는
  // math mode 안에서 한글이 깨지지 않도록 \text{}로 감싼다.
  out = out.replace(/(?<![\\A-Za-z])box\{([^}]+)\}/g, (_match, inner) => {
    const content = String(inner || '');
    if (/^\s*(?:\(|（)\s*[ㄱ-ㅎ가나다라마바사아자차카타파하]\s*(?:\)|）)\s*$/.test(content)) {
      return `\\boxed{\\text{\\hspace{0.5em}${escapeLatexText(content.trim())}\\hspace{0.5em}}}`;
    }
    if (/[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣]/.test(content)) {
      return `\\boxed{\\text{${escapeLatexText(content)}}}`;
    }
    return `\\boxed{${content}}`;
  });
  out = out.replace(/\\mtexponentempty\\mtemptybox\{\}/g, '\\mtexponentemptybox{}');

  // 한국식 평행기호: slash 두 개를 쓰되 줄 높이에 영향을 주지 않게 격리한다.
  out = out.replace(/∥/g, '\\mtparallel{}');
  out = out.replace(/\\parallel(?![a-zA-Z])/g, '\\mtparallel{}');

  out = out.replace(/\\left\s*\{/g, '\\left\\{');
  out = out.replace(/\\left\s*\}/g, '\\left\\}');
  out = out.replace(/\\right\s*\{/g, '\\right\\{');
  out = out.replace(/\\right\s*\}/g, '\\right\\}');

  out = out.replace(/\\left\s+([()\[\]|.])/g, '\\left$1');
  out = out.replace(/\\right\s+([()\[\]|.])/g, '\\right$1');

  out = out.replace(/\\left\s+\\([a-zA-Z]+)/g, '\\left\\\\$1');
  out = out.replace(/\\right\s+\\([a-zA-Z]+)/g, '\\right\\\\$1');

  out = normalizeSetBuilderBars(out);

  out = out.replace(/\\left\|/g, '\\left|\\,');
  out = out.replace(/\\right\|/g, '\\,\\right|');
  out = out.replace(/(?<!\\left|\\right)\|([^|]+)\|/g, '\\left|\\,$1\\,\\right|');
  out = out.replace(
    /\\left\s*(?:\\\{|\\lbrace)\s*\\begin\{array\}\{[^}]*\}([\s\S]*?)\\end\{array\}\s*\\right\s*\./g,
    (_, body) => `\\begin{cases}${body}\\end{cases}`,
  );
  out = expandCasesEnvironmentToDisplayArray(out, {
    thinBrace: true,
    braceXScale: 0.58,
    braceYScale: 0.76,
    braceGap: '\\hspace{0.33em}',
    rowGap: '0em',
    // v98: cases 의 행간을 50% 더 넓힘 (이전 0.88 → 1.32).
    arrayStretch: '1.32',
    wrapCaseConditionCells: true,
    resolveProtectedText,
  });
  out = padSqrtFractionContent(out);

  // 물결표(범위 표시) "(가)~(마)": math mode 에서 ~ 는 비표시 공백(nbsp)이 되어
  //   렌더 시 사라진다. box{~~} 등 ~~ 를 쓰는 패턴은 위에서 이미 소비되었으므로,
  //   남아있는 리터럴 ~ 는 보이는 물결 기호로 치환한다. relation 간격이 붙지 않도록
  //   \mathord 로 감싼다.
  out = out.replace(/~/g, '\\mathord{\\sim}');

  return out;
}

function shouldSymmetrizeTallMathChunk(mathContent) {
  const src = String(mathContent || '');
  if (!src || src.includes('\\mtsymmathbox')) return false;
  // 큰 수식(분수/극한/시그마/적분/루트/array/큰 집합 묶음 등)이 inline math 에
  // 들어가면 자연 ht/dp 가 비대칭이라 줄 위/아래 간격이 어긋난다. 해당 chunk 를
  // `\mtsymmathbox` 로 감싸 math axis 중심으로 ht=dp 정규화한다.
  // `\b` 는 `_` 를 word char 로 보기 때문에 `\lim_{...}` 같은 subscript 직결 형태가
  // 매치되지 않는다. → letter 만 boundary 로 인정하는 `(?![A-Za-z])` 사용.
  return (
    /\\sqrt(?![A-Za-z])/.test(src) ||
    /\\left\\\{/.test(src) ||
    /\\begin\{array\}/.test(src) ||
    /\\(?:dfrac|frac|tfrac|cfrac|binom|dbinom|tbinom)(?![A-Za-z])/.test(src) ||
    /\\(?:lim|sum|prod|int|oint|iint|iiint|bigcup|bigcap|bigvee|bigwedge)(?![A-Za-z])/.test(src) ||
    /\\(?:overbrace|underbrace)(?![A-Za-z])/.test(src)
  );
}

function symmetrizeTallMathChunk(mathContent) {
  const src = String(mathContent || '').trim();
  return src;
}

/**
 * `[공백:N]` 마커를 `\hspace*{Nem}` 로 치환.
 *   - star 버전(`\hspace*`) 을 써서 줄 시작/끝에서도 collapse 되지 않도록 보장.
 *   - `Nem` 은 em 단위 → 본문 폰트 크기에 비례해 한글 글자 폭과 일관.
 */
function spaceMarkerToTex(amount) {
  const n = Number.isFinite(amount) ? amount : 1;
  return `\\hspace*{${n}em}`;
}

function normalizeBlankParenthesisSpaceMarkers(input) {
  return String(input || '')
    .replace(/\(\s*\[공백:3\]\s*\)/g, '([공백:1.5])')
    .replace(/（\s*\[공백:3\]\s*）/g, '（[공백:1.5]）')
    .replace(/\[\s*\[공백:3\]\s*\]/g, '[[공백:1.5]]');
}

function normalizeBlankBoxNotation(input) {
  return String(input || '')
    // 증명형 문항의 빈칸 박스가 추출 단계에서 `\text{box{(가)}}` 처럼 `\text{}` 로
    //   덧싸여 들어오는 경우가 있다. 이대로 두면 protectLatexTextBlocks 가 `\text{}`
    //   블록을 통째로 보호→원복하여 내부 box{} 마커가 \boxed 로 치환될 기회를 잃고,
    //   결국 math mode 에서 "box(가)" 리터럴로 렌더된다. box{} 변환부(normalizeMathSegment)
    //   가 이미 한글 라벨을 \text{} 로 감싸므로, 군더더기 \text{} 래퍼만 벗겨 box{} 를
    //   노출시킨다. (\text{} 내용 전체가 box{} 마커 하나일 때만 안전하게 적용.)
    .replace(/\\text\s*\{\s*(box\s*\{[^{}]*\})\s*\}/gi, '$1')
    // VLM 추출에서 \times·\div 등 연산자 매크로가 box{} placeholder 와 공백 없이 붙어
    //   \timesbox{(나)} 처럼 들어오는 경우가 있다. 한글 기준 math 분할 및
    //   protectLatexBoxBlocks 보호 이전인 이 단계에서 먼저 분리해 두어야 box{} 가
    //   정상적으로 보호·\boxed 변환된다.
    .replace(/\\(times|div|cdot|pm|mp|ast|star|circ|bullet)box\s*\{/g, '\\$1 box{')
    .replace(/[□▢◻](?=\s*(?:[A-Z]{2,}|\\(?:text|mathrm|mathit|mathsf|mbox|rm)\s*\{\s*[A-Z]))/g, '\\square ')
    .replace(/\[(?:BOX|box|blank|빈칸|네모)\]/g, 'box{~~}')
    .replace(/\bBOX\b/g, 'box{~~}')
    .replace(/\bbox\s*\{\s*(?:~~)?\s*\}/gi, 'box{~~}')
    .replace(/[□▢◻]/g, 'box{~~}');
}

function bogiLabelFullTex(labelTex) {
  // A TeX control space at the end of an hbox can visually collapse before
  // a following pure-math segment. Use explicit hspace so "(ㄱ) x^2" never
  // renders as "(ㄱ)x^2" in <보기> boxes.
  return `\\hspace{0.5em}${escapeLatexText(labelTex)}\\hspace{0.5em}`;
}

function renderBoxLabeledParagraph(labelTex, contentTex) {
  return `{\\setbox0=\\hbox{${labelTex}}\\hangindent=\\wd0\\hangafter=1\\noindent\\YggVtwoBaselineGuide{}\\makebox[\\wd0][l]{${labelTex}}${contentTex}\\par}`;
}

function renderBoxLabelContinuationParagraph(labelTex, contentTex) {
  return `{\\setbox0=\\hbox{${labelTex}}\\leftskip=\\wd0\\relax\\noindent\\YggVtwoBaselineGuide{}${contentTex}\\par}`;
}

function renderSubQuestionIndentedBlock(labelTex, blockTex) {
  const body = String(blockTex || '').trim();
  if (!body) return '';
  return `{\\setbox0=\\hbox{${labelTex}}\\noindent\\hspace*{\\wd0}\\begin{minipage}[t]{\\dimexpr\\linewidth-\\wd0\\relax}\n${body}\n\\end{minipage}\\par}`;
}

function subQuestionLabelTex(value) {
  return `\\hspace{0.5em}(${value})\\hspace{1em}`;
}

/**
 * 텍스트를 [공백:N] 마커로 분해한 뒤, 텍스트 조각은 smartTexLineCore 로,
 * 공백 조각은 `\hspace*{Nem}` 로 각각 변환해 이어 붙인다.
 *
 * 마커를 smartTexLineCore 안쪽까지 흘려보내면 KOREAN_SEG_RE 가 `[` / `]` / 숫자에서
 * 세그먼트를 끊어서 math 모드로 잘못 분류되거나 사라질 수 있다. 최상단에서 미리
 * 분리해 처리하면 rendering hint 가 안전하게 LaTeX 공간 명령으로 치환된다.
 */
function smartTexLine(text, equations, options = {}) {
  const raw = normalizeBlankParenthesisSpaceMarkers(text);
  if (!raw) return '';

  if (raw.includes(RIGHT_TAIL_MARKER)) {
    const markerIdx = raw.indexOf(RIGHT_TAIL_MARKER);
    const left = smartTexLine(raw.slice(0, markerIdx), equations);
    const right = smartTexLine(raw.slice(markerIdx + RIGHT_TAIL_MARKER.length), equations);
    return `${left}\\hfill ${right}`;
  }

  if (raw.includes('[밑줄]')) {
    const pieces = splitByUnderlineMarkers(raw);
    if (!pieces.some((piece) => piece.type === 'underline')) {
      return smartTexLineCore(raw.replace(/\[\/?밑줄\]/g, ''), equations);
    }
    const edgeSpaceTex = (value, atStart) => {
      const match = atStart
        ? String(value || '').match(/^\s+/)
        : String(value || '').match(/\s+$/);
      if (!match) return '';
      return '\\hspace*{0.33em}';
    };
    const renderPieceWithEdgeSpaces = (value) => {
      const source = String(value || '');
      const body = source.trim();
      const tex = body ? smartTexLine(body, equations, options) : '';
      return `${edgeSpaceTex(source, true)}${tex}${edgeSpaceTex(source, false)}`;
    };
    const rendered = [];
    for (const piece of pieces) {
      if (piece.type === 'underline') {
        const source = String(piece.value || '');
        const inner = smartTexLine(source.trim(), equations, options);
        if (inner) rendered.push(`${edgeSpaceTex(source, true)}\\uline{${inner}}${edgeSpaceTex(source, false)}`);
        continue;
      }
      const tex = renderPieceWithEdgeSpaces(piece.value);
      if (tex) rendered.push(tex);
    }
    return rendered.join('');
  }

  // 공백 마커가 없는 일반 경로: 기존 동작과 완전히 동일.
  if (!raw.includes('[공백:')) {
    return smartTexLineCore(raw, equations, options);
  }

  const pieces = splitBySpaceMarkers(raw);
  const parts = [];
  for (const piece of pieces) {
    if (piece.type === 'space') {
      parts.push(spaceMarkerToTex(piece.amount));
      continue;
    }
    const tex = smartTexLineCore(piece.value, equations, options);
    if (tex) parts.push(tex);
  }
  return parts.join('');
}

// 문장 전체가 하나의 수식으로 추출된 줄(`m\text{이 집합 }A\text{의 원소이면, }…`)은
//   `\text{}` 보호 때문에 통째로 `$…$` 한 덩어리가 되어 TeX 가 줄바꿈 지점을 찾지 못하고
//   박스/단 밖으로 넘친다. 최상위(중괄호·괄호·\left 밖)에 놓인 한글 문장형 `\text{}` 만
//   풀어서 일반 "한글 + 수식" 혼합 줄로 되돌린다.
//   - 첨자(^/_) 바로 뒤, 괄호·집합기호 안, 정렬 환경이 있는 줄은 건드리지 않는다.
//   - `3\text{개}` 같은 짧은 단위 표기는 유지하도록 한글 총량 하한을 둔다.
const SENTENCE_TEXT_UNWRAP_MIN_HANGUL = 10;
const SENTENCE_TEXT_CONTENT_RE = /^[\s가-힣ㄱ-ㅎ0-9,.?!:;·]+$/;

function unwrapTopLevelSentenceTextBlocks(input) {
  const source = String(input || '');
  if (!source.includes('\\text{')) return source;
  if (/\\begin\{|\\\\|&|\[수식줄바꿈/.test(source)) return source;

  const blocks = [];
  let curly = 0;
  let paren = 0;
  let setBrace = 0;
  let leftRight = 0;
  let i = 0;
  while (i < source.length) {
    const ch = source[i];
    if (ch === '\\') {
      const rest = source.slice(i);
      if (rest.startsWith('\\text{')) {
        let j = i + '\\text{'.length;
        let depth = 1;
        while (j < source.length && depth > 0) {
          const c = source[j];
          if (c === '\\') { j += 2; continue; }
          if (c === '{') depth += 1;
          if (c === '}') depth -= 1;
          j += 1;
        }
        if (depth !== 0) return source;
        const content = source.slice(i + '\\text{'.length, j - 1);
        const afterScript = /[\^_]\s*$/.test(source.slice(0, i));
        if (
          curly === 0 && paren === 0 && setBrace === 0 && leftRight === 0
          && !afterScript
          && /[가-힣]/.test(content)
          && SENTENCE_TEXT_CONTENT_RE.test(content)
        ) {
          blocks.push({ start: i, end: j, content });
        }
        i = j;
        continue;
      }
      if (rest.startsWith('\\{')) { setBrace += 1; i += 2; continue; }
      if (rest.startsWith('\\}')) { setBrace = Math.max(0, setBrace - 1); i += 2; continue; }
      const command = rest.match(/^\\[A-Za-z]+/);
      if (command) {
        if (command[0] === '\\left') leftRight += 1;
        else if (command[0] === '\\right') leftRight = Math.max(0, leftRight - 1);
        i += command[0].length;
        continue;
      }
      i += 2;
      continue;
    }
    if (ch === '{') curly += 1;
    else if (ch === '}') curly = Math.max(0, curly - 1);
    else if (ch === '(' || ch === '[') paren += 1;
    else if (ch === ')' || ch === ']') paren = Math.max(0, paren - 1);
    i += 1;
  }

  if (blocks.length === 0) return source;
  const hangulCount = blocks.reduce(
    (sum, block) => sum + (block.content.match(/[가-힣]/g) || []).length,
    0,
  );
  if (hangulCount < SENTENCE_TEXT_UNWRAP_MIN_HANGUL) return source;

  let out = '';
  let cursor = 0;
  for (const block of blocks) {
    out += source.slice(cursor, block.start);
    // `\sim\text{9 이하}` → `\sim 9 이하`: 명령 뒤에 영숫자가 붙어 다른 명령이 되지 않게 한다.
    if (/\\[A-Za-z]+$/.test(out) && /^[0-9]/.test(block.content)) out += ' ';
    out += block.content;
    cursor = block.end;
  }
  out += source.slice(cursor);
  return out;
}

function protectLatexTextBlocks(input) {
  const source = String(input || '');
  if (!source.includes('\\text{')) {
    return {
      text: source,
      restore: (value) => value,
    };
  }

  const blocks = [];
  let out = '';
  let cursor = 0;
  while (cursor < source.length) {
    const start = source.indexOf('\\text{', cursor);
    if (start < 0) {
      out += source.slice(cursor);
      break;
    }

    let i = start + '\\text{'.length;
    let depth = 1;
    while (i < source.length && depth > 0) {
      const ch = source[i];
      if (ch === '\\') {
        i += 2;
        continue;
      }
      if (ch === '{') depth += 1;
      if (ch === '}') depth -= 1;
      i += 1;
    }

    if (depth !== 0) {
      out += source.slice(cursor);
      break;
    }

    const token = `\u0000LATEXTEXT${blocks.length}\u0000`;
    blocks.push(source.slice(start, i));
    out += source.slice(cursor, start) + token;
    cursor = i;
  }

  return {
    text: out,
    restore(value) {
      let restored = String(value || '');
      for (let i = 0; i < blocks.length; i += 1) {
        restored = restored.replaceAll(`\u0000LATEXTEXT${i}\u0000`, blocks[i]);
      }
      return restored;
    },
  };
}

function protectLatexBoxBlocks(input) {
  const source = String(input || '');
  if (!/box\s*\{/.test(source)) {
    return {
      text: source,
      restore: (value) => value,
    };
  }

  const blocks = [];
  const text = source.replace(/(?<![\\A-Za-z])box\s*\{[^{}]*[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣][^{}]*\}/gi, (match) => {
    const token = `\u0000LATEXBOX${blocks.length}\u0000`;
    blocks.push(match);
    return token;
  });

  return {
    text,
    restore(value) {
      let restored = String(value || '');
      for (let i = 0; i < blocks.length; i += 1) {
        restored = restored.replaceAll(`\u0000LATEXBOX${i}\u0000`, blocks[i]);
      }
      return restored;
    },
  };
}

function protectLatexSetBuilderBlocks(input) {
  const source = String(input || '');
  if (!source.includes('\\{') || !source.includes('|') || !source.includes('\\}')) {
    return {
      text: source,
      restore: (value) => value,
    };
  }

  const blocks = [];
  let out = '';
  let cursor = 0;
  while (cursor < source.length) {
    const start = source.indexOf('\\{', cursor);
    if (start < 0) {
      out += source.slice(cursor);
      break;
    }
    out += source.slice(cursor, start);
    let pos = start + 2;
    let nested = 0;
    let end = -1;
    while (pos < source.length) {
      if (source.startsWith('\\{', pos)) {
        nested += 1;
        pos += 2;
        continue;
      }
      if (source.startsWith('\\}', pos)) {
        if (nested === 0) {
          end = pos;
          break;
        }
        nested -= 1;
        pos += 2;
        continue;
      }
      pos += 1;
    }
    if (end < 0) {
      out += source.slice(start);
      break;
    }

    const block = source.slice(start, end + 2);
    if (block.includes('|') && /[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F가-힣]/.test(block)) {
      const token = `\u0000LATEXSET${blocks.length}\u0000`;
      blocks.push(block);
      out += token;
    } else {
      out += block;
    }
    cursor = end + 2;
  }

  return {
    text: out,
    restore(value) {
      let restored = String(value || '');
      for (let i = 0; i < blocks.length; i += 1) {
        restored = restored.replaceAll(`\u0000LATEXSET${i}\u0000`, blocks[i]);
      }
      return restored;
    },
  };
}

function normalizeLiteralEscapedNewlines(input) {
  const src = String(input || '');
  if (!src.includes('\\n')) return src;

  const preserves = [
    /^abla(?![A-Za-z])/,       // \nabla
    /^atural(?![A-Za-z])/,     // \natural
    /^e(?![A-Za-z])/,          // \ne
    /^eq(?![A-Za-z])/,         // \neq
    /^eg(?![A-Za-z])/,         // \neg
    /^i(?![A-Za-z)])/,         // \ni (줄 첫머리 "i)" 번호는 제외)
    /^ot(?:in)?(?![A-Za-z])/,  // \not, \notin
    /^u(?![A-Za-z])/,          // \nu
    N_PREFIXED_MATH_COMMAND_RE, // \nearrow, \nmid, \nleq …
    /^ew(?:command|length|page|line|theorem)\b/,
    /^oindent\b/,
    /^onumber\b/,
    /^ormal(?:font|size)\b/,
    /^obreakspace\b/,
    /^ull\b/,
  ];

  let out = '';
  for (let i = 0; i < src.length; i += 1) {
    if (src[i] === '\\' && src[i + 1] === 'n') {
      const rest = src.slice(i + 2);
      if (preserves.some((re) => re.test(rest))) {
        out += '\\n';
      } else {
        // VLM/JSON 경로에서 줄바꿈이 실제 LF가 아니라 두 글자 "\n" 으로
        // 저장된 경우. 그대로 두면 "\na", "\nf", "\nx" 같은 미정의
        // LaTeX 명령이 되므로, 수식 경계 보존을 위해 공백 하나로 치환한다.
        out += ' ';
      }
      i += 1;
      continue;
    }
    out += src[i];
  }
  return out.replace(/[ \t]{2,}/g, ' ');
}

function normalizeSoftLineBreakArtifacts(input) {
  return String(input || '')
    // VLM sometimes drops the backslash of \neq at a visual line break:
    //   "a\neq0" in source PDF -> "a\neq0" in stored text.
    // Rebuild it before Korean/math segmentation so the condition renders as
    // the intended "a \ne 0" instead of leaking "eq0" into the body.
    .replace(/([A-Za-z])[\r\n]+\s*eq\s*0\b/g, '$1\\neq 0')
    // Some extracted rows preserve a visual line break before a plain function
    // call as leading "n\" on the continued line. The intended content is the
    // function call itself: n\f(12) -> f(12).
    .replace(/(^|[\r\n])\s*n\\(?=\s*[A-Za-z]\s*\()/g, '$1');
}

// 줄 내에 큰 수식(분수/√/lim/Σ 등)이 나타나면 위·아래에 vskip 을 추가하는 마커
// `\mtvisuallinetallpad` 를 삽입한다. 과거에는 "수식 앞 텍스트가 34글자 이상" 일
// 때만 삽입했지만 (페이지 첫 줄에 짧은 수식이 등장할 때 위로 튀는 것을 막기 위해),
// 이로 인해 Q2 (= 수식이 줄 맨앞에 오는 경우)에서 패딩이 누락되어 [수식제시] 줄과
// 비교했을 때 비대칭으로 보이는 문제가 발생했다. → 0 으로 낮춰서 줄 위치에
// 상관없이 같은 규칙이 적용되도록 한다. (한 줄 내 중복 emit 은 아래 padEmitted
// 플래그로 1회로 제한.)
const VISUAL_LINE_TALL_MATH_PAD_MIN_PREFIX = 0;

function smartTexLineCore(text, equations, options = {}) {
  // 외부 경로로 들어온 \(...\)/$...$ 이중 감싸기 방지를 위해 진입 시 한 번 벗긴다.
  const clean = normalizeBlankBoxNotation(
    normalizeSoftLineBreakArtifacts(
      normalizeLiteralEscapedNewlines(stripMathDelimiters(stripMarkers(text))),
    ).trim(),
  );
  if (!clean) return '';

  const lookup = buildEquationLookup(equations);

  const subQMatch = clean.match(/^\((\d+)\)\s+/);
  let prefix = '';
  let body = clean;
  if (subQMatch) {
    prefix = `\\text{(${subQMatch[1]})}\\;`;
    body = clean.substring(subQMatch[0].length);
  }
  body = unwrapTopLevelSentenceTextBlocks(body);
  body = wrapKoreanInMathLabelArgs(body);
  const protectedText = protectLatexTextBlocks(body);
  body = protectedText.text;
  const protectedBoxes = protectLatexBoxBlocks(body);
  body = protectedBoxes.text;
  const protectedSetBuilders = protectLatexSetBuilderBlocks(body);
  body = protectedSetBuilders.text;

  const parts = [];
  let lastEnd = 0;

  for (const m of body.matchAll(KOREAN_SEG_RE)) {
    if (m.index > lastEnd) {
      parts.push({ type: 'math', value: body.substring(lastEnd, m.index) });
    }
    parts.push({ type: 'text', value: m[0] });
    lastEnd = m.index + m[0].length;
  }
  if (lastEnd < body.length) {
    parts.push({ type: 'math', value: body.substring(lastEnd) });
  }
  if (parts.length === 0) {
    parts.push({ type: 'math', value: body });
  }
  downgradeKoreanSplitLeftRightParens(parts);

  const enableVisualLineTallMathPad = options?.visualLineTallMathPad === true;
  const visualLineTallMathPadMinPrefix = Number.isFinite(Number(options?.visualLineTallMathPadMinPrefix))
    ? Math.max(0, Number(options.visualLineTallMathPadMinPrefix))
    : VISUAL_LINE_TALL_MATH_PAD_MIN_PREFIX;
  const allowBreakAroundMath = options?.allowBreakAroundMath === true;
  let accumulatedVisualLength = 0;
  // 한 줄(=smartTexLineCore 1회 호출) 내에서 \mtvisuallinetallpad 는 단 한 번만
  // emit. (여러 번 emit 되면 \vadjust pre/post 가 누적되어 패딩이 배가됨.)
  let padEmittedThisLine = false;
  const result = parts
    .map((seg, segIndex) => {
      if (seg.type === 'text') {
        accumulatedVisualLength += visualLength(seg.value);
        return escapeLatexText(seg.value);
      }

      const raw = seg.value;
      const leadSp = /^\s/.test(raw) ? ' ' : '';
      const trailSp = /\s$/.test(raw) ? ' ' : '';
      // 뒤에 한글이 띄어쓰기 없이 붙으면 한 어절이므로 그 사이에서 줄이 바뀌지 않게 한다.
      const gluedHangul = !trailSp && parts[segIndex + 1]?.type === 'text' ? MATH_GLUED_HANGUL_PENALTY : '';
      let math = raw.trim();
      if (!math) return (leadSp || trailSp) ? ' ' : '';
      math = protectedSetBuilders.restore(math);
      math = protectedBoxes.restore(math);
      math = applyEquationLookup(math, lookup);
      math = normalizeMathSegment(math, { resolveProtectedText: protectedText.restore });
      const addVisualLinePad = enableVisualLineTallMathPad
        && !padEmittedThisLine
        && accumulatedVisualLength >= visualLineTallMathPadMinPrefix
        && texHasTallInlineMath(math);
      if (addVisualLinePad) padEmittedThisLine = true;
      const addBreakAroundMath = allowBreakAroundMath && accumulatedVisualLength > 0;
      // 최상위 깊이의 ", "는 math mode 안에서 좁게 붙어서, 한글 띄어쓰기 폭과
      // 맞지 않는다. 괄호/대괄호/중괄호 밖 `, `는 math를 빠져나와 text mode
      // 콤마+공백으로 렌더한 뒤 다시 math 로 진입한다. (`x, y` → `$x$, $y$`)
      // 세그먼트 전체가 `\left( … \right)` 인 긴 조건문은 최상위 `, ` 가 괄호 안에
      // 갇혀 있어 위 분할이 걸리지 않는다. 이때만 괄호를 빈 구분자로 끊어 준다.
      const mathChunks = splitBreakableParenthesizedMath(math)
        || splitMathAtTopLevelCommaSpace(math);
      const rendered = mathChunks
        .map((chunk) => `$\\displaystyle ${symmetrizeTallMathChunk(chunk)}$`)
        .join(', ');
      accumulatedVisualLength += visualLength(math);
      return `${leadSp}${addBreakAroundMath ? '\\allowbreak{}' : ''}${addVisualLinePad ? '\\mtvisuallinetallpad{}' : ''}${rendered}${gluedHangul}${trailSp}`;
    })
    .join('');

  if (prefix) {
    return protectedText.restore(protectedBoxes.restore(protectedSetBuilders.restore(`$\\displaystyle ${prefix}$${result}`)));
  }
  return protectedText.restore(protectedBoxes.restore(protectedSetBuilders.restore(result)));
}

/**
 * 본문에서 세트형 하위문항 마커 "(N) " 가 중간에 오는 경우 (문장 중간에 (1), (2))
 * 을 별개의 paragraph 로 분리한다. "(N)" 은 반드시 앞뒤가 공백이어야 하며,
 * "(1)을 이용하여" 처럼 뒤가 한글 조사로 붙는 경우는 분할하지 않는다.
 */
function splitAtSubQuestionMarkers(sub) {
  const re = /(?:^|\s)(\(\d+\))(?=\s)/g;
  const cuts = [];
  let m;
  while ((m = re.exec(sub)) !== null) {
    // 매치의 시작을 "(" 위치로 맞춤 (앞 공백은 제외).
    const parenIdx = sub.indexOf('(', m.index);
    if (parenIdx >= 0) cuts.push(parenIdx);
  }
  if (cuts.length === 0) return [sub];
  if (cuts[0] !== 0) cuts.unshift(0);
  const pieces = [];
  for (let i = 0; i < cuts.length; i += 1) {
    const start = cuts[i];
    const end = i + 1 < cuts.length ? cuts[i + 1] : sub.length;
    const piece = sub.substring(start, end).trim();
    if (piece) pieces.push(piece);
  }
  return pieces;
}

// 자동 줄바꿈 대상이 되는 긴 수식의 최소 길이(소스 문자 기준). 이보다 짧으면
//   `a_1+\cdots+a_n` 같은 짧은 수식이 불필요하게 두 줄로 나뉘지 않게 한다.
const ELLIPSIS_AUTO_BREAK_MIN_LEN = 50;

// 중괄호 깊이 0(최상위)에서 처음 등장하는 생략기호(…/⋯/\cdots/\ldots/\dots/...) 위치.
function findTopLevelEllipsisIndex(math) {
  const src = String(math || '');
  let depth = 0;
  for (let i = 0; i < src.length; i += 1) {
    const ch = src[i];
    if (ch === '{') { depth += 1; continue; }
    if (ch === '}') { depth = Math.max(0, depth - 1); continue; }
    if (depth !== 0) continue;
    if (ch === '⋯' || ch === '…') return i;
    if (ch === '.' && /^\.{3,}/.test(src.slice(i))) return i;
    if (ch === '\\' && /^\\(?:cdots|ldots|dotsb|dotsc|dotsi|dotsm|dots)\b/.test(src.slice(i))) return i;
  }
  return -1;
}

// 긴 순수 수식 줄에 생략기호(...)가 있으면, 그 앞(직전 이항연산자 포함)에서
//   `[수식줄바ꈈ:오른쪽]` 마커를 자동 주입한다. 한글/표/그림/cases 등이 섞인 줄과
//   이미 수동 마커가 있는 줄은 제외한다. 기존 수동 마커 렌더 경로를 그대로 재사용한다.
function maybeInjectEllipsisBreak(rawLine) {
  const src = String(rawLine || '');
  if (!src.trim()) return src;
  if (src.includes('[수식줄바꿈')) return src;            // 수동 마커 우선
  if (/[가-힣ㄱ-ㅎ]/.test(src)) return src;               // 문장(한글) 보호
  if (/\\begin\{/.test(src)) return src;                  // cases/array 등 자체 레이아웃
  if (/\[(?:그림|표|도형|도표)\]|\\includegraphics/.test(src)) return src;
  const content = src.trim();
  if (content.length < ELLIPSIS_AUTO_BREAK_MIN_LEN) return src;
  const idx = findTopLevelEllipsisIndex(content);
  if (idx <= 0 || idx > content.length - 3) return src;
  let j = idx - 1;
  while (j >= 0 && /\s/.test(content[j])) j -= 1;
  let cut;
  if (j >= 0 && (content[j] === '+' || content[j] === '-')) {
    cut = j;
    while (cut > 0 && /\s/.test(content[cut - 1])) cut -= 1;
  } else {
    cut = j + 1;
  }
  if (cut <= 0) return src;
  const lead = src.length - src.trimStart().length;
  const at = lead + cut;
  return `${src.slice(0, at)}[수식줄바꿈:오른쪽]${src.slice(at)}`;
}

function normalizeMathLineBreakAlign(value) {
  const raw = String(value || '오른쪽').trim().toLowerCase();
  if (raw === '가운데' || raw === '중앙' || raw === 'center' || raw === 'middle') return 'center';
  if (raw === '왼쪽' || raw === '좌측' || raw === 'left') return 'left';
  return 'right';
}

function splitByMathLineBreakMarkers(input) {
  const src = String(input || '');
  MATH_LINE_BREAK_MARKER_RE.lastIndex = 0;
  if (!src.match(MATH_LINE_BREAK_MARKER_RE)) return [{ text: src, align: null }];
  MATH_LINE_BREAK_MARKER_RE.lastIndex = 0;
  const out = [];
  let cursor = 0;
  let pendingAlign = null;
  let match;
  while ((match = MATH_LINE_BREAK_MARKER_RE.exec(src)) !== null) {
    out.push({
      text: src.slice(cursor, match.index),
      align: pendingAlign,
    });
    pendingAlign = normalizeMathLineBreakAlign(match[1]);
    cursor = match.index + match[0].length;
  }
  out.push({
    text: src.slice(cursor),
    align: pendingAlign,
  });
  return out.filter((part) => part.text.trim() || part.align !== null);
}

function renderMathLineBreakContinuation(text, align, equations, texOptions = {}) {
  const body = smartTexLine(text, equations, texOptions);
  if (!body.trim()) return '';
  if (align === 'center') return `\\noindent\\YggVtwoBaselineGuide{}\\makebox[\\linewidth][c]{${body}}\\par`;
  if (align === 'left') return `\\noindent\\YggVtwoBaselineGuide{} ${body}\\par`;
  return `\\noindent\\YggVtwoBaselineGuide{}\\hfill ${body}\\par`;
}

function renderBoxMathLineBreakContinuation(text, align, equations, labelTex = '') {
  if (!labelTex) return renderMathLineBreakContinuation(text, align, equations, BOX_TEX_OPTIONS);
  const body = smartTexLine(text, equations, BOX_TEX_OPTIONS);
  if (!body.trim()) return '';
  let content = `\\hfill ${body}`;
  if (align === 'left') content = body;
  if (align === 'center') content = `\\makebox[\\dimexpr\\linewidth-\\wd0\\relax][c]{${body}}`;
  return `{\\setbox0=\\hbox{${labelTex}}\\leftskip=\\wd0\\relax\\noindent ${content}\\par}`;
}

function renderBoxMathLineBreakLine(text, equations, labelTex = '') {
  const pieces = splitByMathLineBreakMarkers(text);
  if (pieces.length <= 1) return '';
  const lines = [];
  const firstTex = smartTexLine(pieces[0].text, equations, BOX_TEX_OPTIONS);
  if (firstTex.trim()) {
    if (labelTex) {
      lines.push(renderBoxLabeledParagraph(labelTex, firstTex));
    } else {
      lines.push(`\\noindent ${firstTex}\\par`);
    }
  }
  for (let idx = 1; idx < pieces.length; idx += 1) {
    const rendered = renderBoxMathLineBreakContinuation(
      pieces[idx].text,
      pieces[idx].align || 'right',
      equations,
      labelTex,
    );
    if (rendered) lines.push(rendered);
  }
  return lines.map(withBaselineGuide).join('\\nobreak\\vspace{0.05em}\n');
}

function hasMathDisplayLineMarker(text) {
  MATH_DISPLAY_LINE_MARKER_RE.lastIndex = 0;
  return MATH_DISPLAY_LINE_MARKER_RE.test(String(text || ''));
}

function stripMathDisplayLineMarker(text) {
  MATH_DISPLAY_LINE_MARKER_RE.lastIndex = 0;
  return String(text || '').replace(MATH_DISPLAY_LINE_MARKER_RE, ' ');
}

function stripMathDisplayBlockMarkers(text) {
  return String(text || '')
    .replace(MATH_DISPLAY_BLOCK_START_RE, ' ')
    .replace(MATH_DISPLAY_BLOCK_END_RE, ' ');
}

function withBaselineGuide(tex) {
  const value = String(tex || '');
  if (!value.trim() || value.includes('\\YggVtwoBaselineGuide')) return value;
  if (value.includes('\\noindent')) {
    return value.replace(/\\noindent(?!\\YggVtwoBaselineGuide)/g, '\\noindent\\YggVtwoBaselineGuide{}');
  }
  return `\\YggVtwoBaselineGuide{}${value}`;
}

function fontSelectTex(sizePt) {
  const size = Math.max(7, Number(sizePt) || 11);
  const lead = Math.max(size * 1.18, size + 1);
  return `\\fontsize{${size.toFixed(2)}pt}{${lead.toFixed(2)}pt}\\selectfont`;
}

function stretchWithFontTex(stretch, sizePt) {
  return `\\setstretch{${stretch}}${fontSelectTex(sizePt)}`;
}

// 문항 본문 한 문단의 줄 간격 설정. 본문 줄과 같은 간격으로 놓아야 하는 것(표 옆 배치의 줄 등)도 이것을 쓴다.
function stemLineSpacingTex(sizePt) {
  return `${stretchWithFontTex('1.53', sizePt)}\\parskip=0pt\\lineskiplimit=0.4em\\lineskip=0.8em`;
}

function renderDisplayMathStemLine(sub, equations, firstPrefix = '', options = {}) {
  const source = stripMathDisplayLineMarker(sub).trim();
  const body = smartTexLine(source, equations);
  if (!body.trim()) return '';
  const prefix = firstPrefix ? `${firstPrefix}\\hspace*{0.4em}` : '';
  return `{${stretchWithFontTex('1.53', options.fontSizePt)}\\lineskiplimit=0.4em\\lineskip=0.8em\\parskip=0pt\\par\\noindent\\hspace*{2.55em}\\YggVtwoBaselineGuide{}${prefix}${body}\\par}`;
}

function renderDisplayMathStemBlock(lines, equations, options = {}) {
  const renderedLines = (Array.isArray(lines) ? lines : [])
    .flatMap((line) => stripMathDisplayBlockMarkers(line).split(/\r?\n/))
    .map((line) => smartTexLine(line.trim(), equations))
    .filter((line) => line && line.trim())
    .map((line) => `\\noindent\\hspace*{2.55em}\\YggVtwoBaselineGuide{}${line}\\par`);
  if (renderedLines.length === 0) return '';
  return [
    `{${stretchWithFontTex('1.53', options.fontSizePt)}\\lineskiplimit=0.4em\\lineskip=0.8em\\parskip=0pt`,
    '\\par',
    '\\noindent\\begin{minipage}[t]{\\linewidth}',
    renderedLines.join('\n'),
    '\\end{minipage}\\par}',
  ].join('\n');
}

// 여러 줄 aligned 가 텍스트 줄 사이에 있으면, 줄마다 $...$ 로 닫히면서
// \begin 와 \end 가 서로 다른 식이 된다. 시작 줄의 인덱스를 돌려주고,
// 그 구간만 renderStandaloneMathEnvironmentBlock 에 넘긴다.
function alignedEnvironmentEndIndex(lines, startIdx) {
  const source = Array.isArray(lines) ? lines : [];
  const first = String(source[startIdx] || '').trim();
  if (!/^\\begin\{aligned\}/.test(first)) return -1;
  let depth = 0;
  for (let i = startIdx; i < source.length; i += 1) {
    const line = String(source[i] || '');
    const begins = line.match(/\\begin\{aligned\}/g);
    const ends = line.match(/\\end\{aligned\}/g);
    depth += (begins ? begins.length : 0) - (ends ? ends.length : 0);
    if (ends && ends.length > 0 && depth <= 0) {
      if (!/\\end\{aligned\}\s*$/.test(line.trim())) return -1;
      return i;
    }
  }
  return -1;
}

// 추출 본문은 행 나눔을 줄바꿈만으로 두는 경우가 있다. 수식 안의 줄바꿈은
// 공백이라, 다음 행이 이어질 줄 끝에 \\ 가 없으면 행 나눔을 보탠다.
function joinAlignedEnvironmentLines(lines) {
  const trimmed = (Array.isArray(lines) ? lines : [])
    .map((line) => String(line || '').trim())
    .filter((line) => line.length > 0);
  const joined = [];
  for (let i = 0; i < trimmed.length; i += 1) {
    const line = trimmed[i];
    const next = trimmed[i + 1] || '';
    const bareBegin = /^\\begin\{aligned\}(?:\[[^\]]*\])?\s*$/.test(line);
    const bareEnd = /^\\end\{aligned\}\s*$/.test(line);
    const bareHline = /^\\hline\s*$/.test(line);
    const endsWithBreak = /\\\\(?:\s*\[[^\]]*\])?\s*$/.test(line);
    const nextIsEnd = /^\\end\{aligned\}/.test(next);
    if (!bareBegin && !bareEnd && !bareHline && !endsWithBreak && next && !nextIsEnd) {
      joined.push(`${line} \\\\`);
    } else {
      joined.push(line);
    }
  }
  return joined.join('\n');
}

/**
 * aligned 블록 줄 끝의 그림 표시를 그 줄 오른쪽 그림으로 바꾼다.
 * [rowFigure] 는 표시 하나를 받아 수식 안에 넣을 TeX 를 돌려주고, 그 표시를 쓰지 않으면 null.
 */
function renderStandaloneMathEnvironmentBlock(lines, { rowFigure = null } = {}) {
  const rowFigures = [];
  // aligned 블록이 아닌 본문은 그림 표시를 건드리지 않는다. rowFigure 는 그림 순번을 소비하므로,
  // 블록이 아닌 줄에서 부르면 글 줄 안 그림(inline-text)이 사라지고 뒤 그림이 한 칸씩 당겨진다.
  const nonEmpty = (Array.isArray(lines) ? lines : []).map((line) => String(line || '').trim()).filter(Boolean);
  if (nonEmpty.length === 0 || !/^\\begin\{aligned\}/.test(nonEmpty[0]) || !/\\end\{aligned\}$/.test(nonEmpty[nonEmpty.length - 1])) {
    return '';
  }
  const source = typeof rowFigure === 'function'
    ? (Array.isArray(lines) ? lines : []).map((line) => String(line || '').replace(FIGURE_MARKER_RE, (marker) => {
      const tex = rowFigure(marker);
      if (!tex) return marker;
      rowFigures.push(tex);
      return `\\YggAlignedRowFig{${rowFigures.length - 1}}`;
    }))
    : lines;
  // 줄 단위 본문은 smartTexLine 이 "\n" 두 글자를 공백으로 되돌린 뒤 box{~~} 를
  // 빈칸으로 바꾼다. 이 경로는 그 앞처리를 거치지 않으면, 줄바꿈 복구가 만든
  // \nbox{~~} 가 그대로 남아 컴파일이 멈춘다.
  const raw = normalizeBlankBoxNotation(
    normalizeSoftLineBreakArtifacts(
      normalizeLiteralEscapedNewlines(joinAlignedEnvironmentLines(source)),
    ),
  ).trim();
  const aligned = raw.match(/^\\begin\{aligned\}([\s\S]*?)\\end\{aligned\}$/);
  if (!aligned) return '';

  let math = raw;
  const body = String(aligned[1] || '').trim();
  if (/\\hline/.test(body)) {
    const rows = body.split(/\\\\/);
    const maxAmpersands = Math.max(
      1,
      ...rows.map((row) => (String(row).match(/(?<!\\)&/g) || []).length
        + (/\\YggAlignedRowFig\{/.test(row) ? 2 : 0)),
    );
    const colSpec = `r${'l'.repeat(maxAmpersands)}`;
    math = `\\begin{array}{${colSpec}}\n${body}\n\\end{array}`;
  }

  let normalized = symmetrizeTallMathChunk(normalizeMathSegment(math));
  if (rowFigures.length > 0) {
    normalized = normalized.replace(/\\YggAlignedRowFig\{(\d+)\}/g, (_m, n) => rowFigures[Number(n)] || '');
  }
  return `\\par\\noindent\\YggVtwoBaselineGuide{}\\mtlinesymbox{$\\displaystyle ${normalized}$}\\par`;
}

function texHasTallInlineMath(tex) {
  const value = String(tex || '');
  return /\\(?:dfrac|frac|tfrac|over|sqrt|mtsqrtpad|mtsymmathbox|mtlinesymbox|sum|prod|int|iint|iiint)\b/.test(value)
    || /\\begin\{(?:cases|array|matrix|pmatrix|bmatrix|vmatrix|Vmatrix|smallmatrix|aligned|gathered|split)\}/.test(value);
}

function boxMathVisualCenterMacroLines() {
  return [
    '\\newcommand{\\YggBoxMathVisualCenter}{}',
  ];
}

function setBuilderMacroLines() {
  return [
    '\\newcommand{\\YggSetBuilder}[2]{\\left\\{\\,#1\\;\\middle|\\;#2\\,\\right\\}}',
  ];
}

function labelColonMacroLines() {
  return [
    // 이 렌더러에서 \colon 은 항상 본문과 같은 텍스트 폰트의 `:` 글리프를 사용한다.
    // 점 크기와 위·아래 점 간격을 일반 본문 콜론과 통일하고, 수학 레이블과의
    // 좌우 간격은 명시적인 kern 으로 안정화한다.
    '\\renewcommand{\\colon}{\\mkern2mu\\mathord{\\textnormal{:}}\\mkern3mu}',
  ];
}

// 한국식 행렬 모양: 기본 amsmath 행렬은 열간격이 좁고 괄호가 성분에 바짝 붙는다.
//   교과서(한국식) 스타일에 맞춰 (1) 열간격(\arraycolsep)을 넓히고 (2) 괄호와 성분
//   사이에 얇은 여백(\mkern)을 두며 (3) 행간(\arraystretch)을 살짝 키운다.
//   - 각 환경 본문을 `{...}` 그룹으로 감싸 \arraycolsep/\arraystretch 변경을 지역화 →
//     같은 수식의 다른 array/cases 나 표 조판에 누설되지 않는다.
//   - amsmath `matrix` 의 선행 `\hskip -\arraycolsep` 가 새 \arraycolsep 값으로 좌측
//     패딩을 정확히 상쇄하므로, 괄호 옆 여백은 우리가 넣는 \mkern 만 남는다.
// [V3 실험] 수식 구분자(괄호/대괄호/중괄호/세로바)만 다른 OpenType 수식 폰트로 교체.
//   - 본문 수식 글리프(숫자/연산자/문자)는 Latin Modern Math(=현재 CM과 사실상 동일)로
//     유지하고, 구분자 코드포인트 범위만 STIX Two Math 로 덮어써 행렬 괄호 벽을 더 얇고
//     균일하게(가운데 불룩함·위아래 삐져나감 완화) 만든다.
//   - amsmath 뒤에 로드해야 한다. amssymb 와 함께 쓰면 redefining 경고가 다수 뜨지만
//     컴파일에는 문제 없다.
//   - 적용 범위: ( ) [ ] { } | ‖
//   - 구분자 폰트: Cambria Math (곡률이 뚜렷한 둥근 괄호 → 한국 교과서식). 곡선 강조.
function unicodeMathDelimiterLines() {
  const range = '"0028,"0029,"005B,"005D,"007B,"007D,"007C,"2016';
  return [
    '\\usepackage{unicode-math}',
    '\\setmathfont{Latin Modern Math}',
    `\\setmathfont[range={${range}}]{Cambria Math}`,
  ];
}

function koreanMatrixMacroLines() {
  const setup = '\\setlength{\\arraycolsep}{7pt}\\renewcommand{\\arraystretch}{1.2}';
  const gap = '\\mkern4mu';
  const renew = (name, open, close) =>
    `\\renewenvironment{${name}}{\\begingroup${setup}${open}${gap}\\begin{matrix}}{\\end{matrix}${gap}${close}\\endgroup}`;
  return [
    renew('pmatrix', '\\left(', '\\right)'),
    renew('bmatrix', '\\left[', '\\right]'),
    renew('Bmatrix', '\\left\\{', '\\right\\}'),
    renew('vmatrix', '\\left|', '\\right|'),
    renew('Vmatrix', '\\left\\|', '\\right\\|'),
  ];
}

// 큰 수식 줄 위/아래 vskip(`\mtvisuallinetallpad`) 정의.
//   - 기본 동작: 호출 위치를 둘러싼 줄의 위/아래에 0.5em vskip 을 동등하게 추가
//                해 큰 수식 줄을 시각적으로 대칭 padding.
//   - 짝슬롯 보호 예외:
//       * `\vadjust pre {\vskip}` 가 paragraph 첫 줄에서 호출되면 paragraph
//         baseline 자체가 vskip 만큼 minipage top 에서 떨어진다. minipage [t]
//         의 reference baseline 도 같이 밀려서, 짝슬롯 두 쪽이 \hfill 로 묶일
//         때 한쪽이 통째로 내려간 것처럼 보인다 (라벨/슬롯 시작 위치 어긋남).
//       * 그래서 paragraph 안 *첫* `\mtvisuallinetallpad` 호출에서는 위/아래
//         vskip 을 모두 생략한다. 그러면 paragraph baseline 이 안 밀려 짝슬롯
//         정렬이 깨지지 않고, 동시에 위/아래 비대칭(위 좁고 아래 넓음)도 안
//         생긴다 — 두 쪽 다 자연 lineskip 만 적용되어 좁지만 대칭이다.
//       * 같은 paragraph 안의 둘째+ 호출은 paragraph baseline 에 영향을 주지
//         않으므로 (해당 줄 위쪽 vskip 만 키움) 정상적으로 0.5em vskip 양쪽에
//         추가한다.
//   - `\everypar` 에 `\global\YggMtPadPendingtrue` 를 append 해 paragraph 진입
//     시 flag 를 항상 다시 켠다 (\protected@edef 로 기존 \everypar 토큰을 보존).
function visualLineTallMathPadMacroLines() {
  return [
    '\\newcommand{\\mtvisuallinetallpad}{}',
  ];
}

function visualCenterMacroLines() {
  return [
    // V2 매직넘버 LaTeX 상수 (v2_constants.js 미러). 아래 매크로들이 참조한다.
    ...v2ConstantMacroLines(),
    '\\newcommand{\\YggVtwoGuideRule}[2]{}',
    '\\newcommand{\\YggVtwoHangulLineGuide}[1]{}',
    // 본문 문단이 시작될 때마다 불린다. 평소에는 아무 일도 하지 않고, 어울림 그림이 본문 줄 간격을
    //   재는 동안(\YggWrapProbetrue)에만 가장 좁은 줄 간격을 \YggWrapLinePitch 에 적어 둔다.
    '\\newif\\ifYggWrapProbe',
    '\\newdimen\\YggWrapLinePitch',
    '\\newcommand{\\YggVtwoBaselineGuide}{\\ifYggWrapProbe\\ifdim\\baselineskip<\\YggWrapLinePitch\\global\\YggWrapLinePitch=\\baselineskip\\fi\\fi}',
    '\\let\\YggOrigDfrac\\dfrac',
    '\\renewcommand{\\dfrac}[2]{\\YggOrigDfrac{\\mkern4.5mu #1\\mkern4.5mu}{\\mkern4.5mu #2\\mkern4.5mu}}',
    '\\newcommand{\\YggSmallFrac}[2]{\\mathchoice{\\vcenter{\\hbox{\\scalebox{0.75}{$\\displaystyle\\dfrac{#1}{#2}$}}}}{\\vcenter{\\hbox{\\scalebox{0.75}{$\\displaystyle\\dfrac{#1}{#2}$}}}}{\\vcenter{\\hbox{\\scalebox{0.75}{$\\displaystyle\\dfrac{#1}{#2}$}}}}{\\vcenter{\\hbox{\\scalebox{0.75}{$\\displaystyle\\dfrac{#1}{#2}$}}}}}',
    '\\newcommand{\\YggEmptySet}{\\mathord{\\varnothing}}',
    '\\newcommand{\\YggInlineMathBox}[1]{#1}',
    '\\newcommand{\\mtsymmathbox}[1]{#1}',
    '\\newcommand{\\mtlinesymbox}[1]{#1}',
    '\\newcommand{\\YggVisualCenterBox}[1]{#1}',
    '\\newcommand{\\YggDispMathBotPad}{0pt}',
  ];
}

/**
 * 본문 텍스트 라인 하나에 대해 대화형/세트형 하위문항 패턴을 감지해
 * 2번째 줄부터 들여쓰기(hangindent) 되도록 LaTeX 을 생성한다.
 * hangindent 는 paragraph 단위로만 유효하므로, 결과 말미에 반드시 \par 을 넣어
 * 그룹/마진이 닫히기 전에 현재 paragraph 의 line-break 가 결정되도록 한다.
 */
function renderStemTextLine(sub, equations, firstPrefix = '', options = {}) {
  // 사용자 요청 23차: 문항 본문(stem text) 줄간격을 본문 기본(\setstretch{1.7}) 대비
  //   10% 축소하여 `\setstretch{1.53}` (=1.7×0.9) 로 조판한다.
  //   → 보기박스/조건박스/그림/표/5지선다형 보기는 별도 경로로 조판되므로 영향 없음
  //     (이들은 renderStemTextLine 을 거치지 않음 — seg.type !== 'text').
  //   래퍼: `{\setstretch{1.53} <inner> \par}` 로 감싸 해당 paragraph 스코프에만 적용.
  //   grouping `{}` 로 외부 stretch(1.7) 로 정확히 원복 → 이후 다른 요소에 오염 없음.
  //
  // 사용자 요청 24차: stem 줄간격 축소(1.7→1.53) 로 `\baselineskip` 이 10% 줄어들면서
  //   분수/큰 수식이 포함된 행의 위·아래 여백이 TeX 의 `\lineskip` fallback 값(기본 1pt)
  //   으로 떨어져 붙어 보이는 부작용이 발생. → 본문 stem 영역에서도 `\lineskip` 과
  //   `\lineskiplimit` 를 em 기반으로 설정해, baseline 부족 상황에서 최소 간격을 보장한다.
  //   (choice 영역의 `\lineskip=1.2em` 과 유사한 접근, 값은 보수적으로 0.6em 로 설정해
  //    일반 본문 행간까지 과도하게 늘어나지 않도록.)
  const STEM_STRETCH = '1.53';
  const enableVisualLineTallMathPad = false;
  const stemTexOptions = { visualLineTallMathPad: enableVisualLineTallMathPad };
  // \parskip=0pt: [문단] 강제 단락마다 문서 기본 \parskip 이 끼어 자동 줄바꿈보다
  //   간격이 넓어지는 것을 막아, 강제/자동 줄바꿈 간격을 동일하게 맞춘다.
  const wrapStem = (inner) => `{${stemLineSpacingTex(options.fontSizePt)}${withBaselineGuide(inner)}\\par}`;
  // inline-text(글 중간) 그림: 텍스트는 smartTexLine, 그림 sentinel 은 resolver 가
  // 텍스트 모드 그대로 끼워넣어 줄 흐름 안에 둔다.
  const inlineFigResolver = typeof options?.inlineFigureResolver === 'function'
    ? options.inlineFigureResolver
    : null;
  const renderBodyTex = (text) => {
    if (!inlineFigResolver || !String(text).includes('\u0000YGGINLFIG')) {
      return smartTexLine(text, equations, stemTexOptions);
    }
    const segs = String(text).split(/\u0000YGGINLFIG(\d+)\u0000/g);
    let acc = '';
    for (let s = 0; s < segs.length; s += 1) {
      if (s % 2 === 1) {
        // smartTexLineCore 가 세그먼트 leading/trailing 공백을 trim 하므로,
        // 마커 양옆 원본 띄어쓰기(글자와 그림 사이 간격)가 사라진다. 원본에 공백이
        // 있었으면 정식 어절 공백(\ )을 복원한다.
        const leftSpace = /\s$/.test(segs[s - 1] || '') ? '\\ ' : '';
        const rightSpace = /^\s/.test(segs[s + 1] || '') ? '\\ ' : '';
        acc += leftSpace + inlineFigResolver(Number(segs[s])) + rightSpace;
        continue;
      }
      if (segs[s]) acc += smartTexLine(segs[s], equations, stemTexOptions);
    }
    return acc;
  };
  const renderManualMathLineBreak = (source, manualFirstPrefix = '') => {
    const pieces = splitByMathLineBreakMarkers(source);
    if (pieces.length <= 1) return '';
    const lines = [];
    const first = pieces[0];
    const firstTex = smartTexLine(first.text, equations, stemTexOptions);
    const firstBody = `${manualFirstPrefix}${firstTex}`;
    if (manualFirstPrefix || firstTex.trim()) {
      lines.push(`\\noindent ${firstBody}\\par`);
    }
    for (let idx = 1; idx < pieces.length; idx += 1) {
      const rendered = renderMathLineBreakContinuation(
        pieces[idx].text,
        pieces[idx].align || 'right',
        equations,
      );
      if (rendered) lines.push(rendered);
    }
    const renderedLines = lines.join('\\nobreak\\vspace{0.05em}\n');
    return lines.length > 0 ? wrapStem(renderedLines, { tallMath: texHasTallInlineMath(renderedLines) }) : '';
  };
  // 세트형 하위문항 (1), (2), ...
  const subQ = sub.match(/^\((\d+)\)\s+(.*)$/);
  if (subQ) {
    const labelTex = subQuestionLabelTex(subQ[1]);
    if (subQ[2].includes('[수식줄바꿈')) {
      return renderManualMathLineBreak(subQ[2], labelTex);
    }
    if (hasMathDisplayLineMarker(subQ[2])) {
      return renderDisplayMathStemLine(subQ[2], equations, labelTex, {
        fontSizePt: options.fontSizePt,
      });
    }
    const restTex = smartTexLine(subQ[2], equations, stemTexOptions);
    return wrapStem(
      renderBoxLabeledParagraph(labelTex, restTex),
      { tallMath: texHasTallInlineMath(restTex) },
    );
  }
  if (sub.includes('[수식줄바꿈')) {
    return renderManualMathLineBreak(sub, firstPrefix);
  }
  if (hasMathDisplayLineMarker(sub)) {
    return renderDisplayMathStemLine(sub, equations, firstPrefix, {
      fontSizePt: options.fontSizePt,
    });
  }
  // 대화형 "이름 : 내용" (이름은 12자 이내).
  const dialogue = sub.match(/^([^:\n]{1,12}?)\s*:\s+(.*)$/);
  if (dialogue) {
    const namePart = dialogue[1].trim();
    const rest = dialogue[2];
    if (namePart) {
      const nameTex = smartTexLine(namePart, equations, stemTexOptions);
      const restTex = smartTexLine(rest, equations, stemTexOptions);
      const labelTex = `${nameTex}\\ :\\ `;
      return wrapStem(
        renderBoxLabeledParagraph(labelTex, restTex),
        { tallMath: texHasTallInlineMath(restTex) },
      );
    }
  }
  const bodyTex = renderBodyTex(sub);
  return wrapStem(`${firstPrefix}${bodyTex}`, {
    tallMath: texHasTallInlineMath(bodyTex),
  });
}

/* ------------------------------------------------------------------ */
/*  Box parsing: [박스시작]/[박스끝] segment detection                  */
/* ------------------------------------------------------------------ */

/**
 * [박스끝] 이 든 줄을 상자 안 글(inside)과 상자 밖 글(after)로 나눈다.
 * 상자 끝과 다음 문장 사이에 문단 표시가 없는 발문은 둘이 한 줄로 들어온다. 그 뒤 글은 상자 밖 본문이다.
 * 같은 줄에서 상자가 다시 시작하면([박스시작]) 나누지 않고 예전처럼 모두 상자 안에 둔다.
 */
export function splitAfterBoxEnd(line) {
  const src = String(line || '');
  const at = src.indexOf('[박스끝]');
  const strip = (s) => s.replace(/\[박스끝\]/g, '').trim();
  if (at < 0) return { inside: src.trim(), after: '' };
  const tail = src.slice(at + '[박스끝]'.length);
  if (BOX_START_RE.test(tail)) return { inside: strip(src), after: '' };
  return { inside: strip(src.slice(0, at)), after: strip(tail) };
}

// 한 줄 안에서 닫히는 환경(cases·matrix)의 & 를 뺀, 줄끼리 맞추는 정렬 표시(&)가 있는가.
function hasAlignmentTab(line) {
  let s = String(line || '');
  let prev;
  do {
    prev = s;
    s = s.replace(/\\begin\{([a-zA-Z*]+)\}(?:(?!\\begin\{)[\s\S])*?\\end\{\1\}/g, ' ');
  } while (s !== prev);
  return /(^|[^\\])&/.test(s);
}

/**
 * [수식제시시작]…[수식제시끝] 블록 가운데 줄끼리 등호를 맞춘 것(& 정렬, 또는 여러 줄에 걸친 aligned)을
 * 한 줄짜리 수식 제시줄 "[수식제시]\begin{aligned} … \\ … \end{aligned}" 로 바꾼다.
 *
 * 블록은 줄마다 따로 조판하므로 & 가 있으면 "Misplaced alignment tab character &", aligned 를 줄로 나누면
 * "Missing } inserted" 로 문서 전체가 실패한다(2026 고3 7월 공통 20번). 한 줄 제시줄은 cases 처럼 한 식으로
 * 조판되고, 블록과 달리 상자([박스시작]) 안에서도 상자를 닫지 않는다.
 * 정렬 표시가 없는 블록, 표시 앞뒤에 글이 붙은 블록, 끝 표시가 없는 블록은 그대로 둔다.
 */
export function collapseAlignedDisplayBlocks(lines, lineAligns = []) {
  const outLines = [];
  const outAligns = [];
  const count = (text, re) => (String(text).match(re) || []).length;
  for (let i = 0; i < lines.length; i += 1) {
    const keep = () => {
      outLines.push(lines[i]);
      outAligns.push(lineAligns[i] || 'left');
    };
    const line = String(lines[i] ?? '');
    if (!MATH_DISPLAY_BLOCK_START_RE.test(line) || line.trim().search(MATH_DISPLAY_BLOCK_START_RE) !== 0) {
      keep();
      continue;
    }
    let end = -1;
    for (let j = i; j < lines.length; j += 1) {
      if (MATH_DISPLAY_BLOCK_END_RE.test(String(lines[j] ?? ''))) {
        end = j;
        break;
      }
    }
    const endLine = end < 0 ? '' : String(lines[end] ?? '').trim();
    const endMatch = endLine.match(MATH_DISPLAY_BLOCK_END_RE);
    if (end < 0 || !endMatch || endMatch.index + endMatch[0].length !== endLine.length) {
      keep();
      continue;
    }
    const body = lines
      .slice(i, end + 1)
      .map((l) => stripMathDisplayBlockMarkers(l).trim())
      .filter(Boolean);
    const splitAligned = body.length > 1 && body.some((l) =>
      count(l, /\\begin\{aligned\}/g) !== count(l, /\\end\{aligned\}/g));
    const tabbed = !splitAligned && body.some(hasAlignmentTab);
    if (!splitAligned && !tabbed) {
      keep();
      continue;
    }
    const math = splitAligned
      ? body.join(' ')
      : `\\begin{aligned} ${body.map((l) => l.replace(/\\\\\s*$/, '').trim()).join(' \\\\ ')} \\end{aligned}`;
    outLines.push(`[수식제시]${math}`);
    outAligns.push(lineAligns[i] || 'left');
    i = end;
  }
  return { lines: outLines, lineAligns: outAligns };
}

/**
 * 상자([박스시작]…[박스끝]) 안에서 표시 없이 여러 줄에 걸쳐 적힌 aligned 를 한 줄짜리 수식 제시줄
 * "[수식제시]\begin{aligned} … \\ … \end{aligned}" 로 바꾼다.
 *
 * 상자 밖의 같은 모양은 본문 조판이 한 식으로 묶지만(alignedEnvironmentEndIndex), 상자 줄은 줄마다 따로
 * 조판해 "$\displaystyle \begin{aligned}$" 가 되고 "Missing } inserted" 로 카드가 실패한다
 * (2020 고3 7월 나형 16번). 그림 표시가 든 블록과 끝이 없는 블록은 그대로 둔다.
 */
/// 중괄호 밖의 첫 등호 위치(없으면 -1).
function topLevelEqualsIndex(text) {
  let depth = 0;
  for (let k = 0; k < text.length; k += 1) {
    const ch = text[k];
    if (ch === '\\') { k += 1; continue; }
    if (ch === '{') depth += 1;
    else if (ch === '}') depth = Math.max(0, depth - 1);
    else if (ch === '=' && depth === 0) return k;
  }
  return -1;
}

/// 수식 묶음의 줄들을 aligned 한 식으로 잇는다. 첫 줄에 등호가 있으면 "="로 시작하는 뒷줄을 그 등호에
/// 맞추고, 없으면 모든 줄을 왼쪽에 맞춘다.
function boxedDisplayBlockAsAligned(body) {
  const rows = body.map((l) => l.replace(/\\\\\s*$/, '').trim());
  const eq = topLevelEqualsIndex(rows[0]);
  const aligned = eq > 0
    ? rows.map((r, idx) => {
      if (idx === 0) return `${r.slice(0, eq)}&${r.slice(eq)}`;
      return r.startsWith('=') ? `&${r}` : `&\\quad ${r}`;
    })
    : rows.map((r) => `&${r}`);
  return `\\begin{aligned} ${aligned.join(' \\\\ ')} \\end{aligned}`;
}

export function collapseBoxedAlignedLines(lines, lineAligns = []) {
  const outLines = [];
  const outAligns = [];
  let inBox = false;
  for (let i = 0; i < lines.length; i += 1) {
    const line = String(lines[i] ?? '');
    // 상자 안의 수식 묶음([수식제시시작]…[수식제시끝]): 묶음은 상자를 닫으므로(본문 조판) 한 줄짜리
    //   등호 맞춤 제시줄로 바꾼다. 상자 안에서 따로 한 줄을 차지하고 들여쓴다(2016 고3 7월 나형 19번).
    if (inBox && line.trim().search(MATH_DISPLAY_BLOCK_START_RE) === 0) {
      let blockEnd = -1;
      for (let j = i; j < lines.length; j += 1) {
        const l = String(lines[j] ?? '');
        if (j > i && /\[박스(?:시작|끝)\]/.test(l)) break;
        if (MATH_DISPLAY_BLOCK_END_RE.test(l)) { blockEnd = j; break; }
      }
      const endLine = blockEnd < 0 ? '' : String(lines[blockEnd] ?? '').trim();
      const endMatch = endLine.match(MATH_DISPLAY_BLOCK_END_RE);
      const body = blockEnd < 0 ? [] : lines.slice(i, blockEnd + 1)
        .map((l) => stripMathDisplayBlockMarkers(String(l ?? '')).trim()).filter(Boolean);
      const plain = body.length > 0
        && endMatch && endMatch.index + endMatch[0].length === endLine.length
        && !body.some((l) => /\[(?:그림|PB_FIG_|박스|문단|수식줄바꿈)|\\(?:begin|end)\{/.test(l) || hasAlignmentTab(l));
      if (plain) {
        outLines.push(`[수식제시]${boxedDisplayBlockAsAligned(body)}`);
        outAligns.push(lineAligns[i] || 'left');
        i = blockEnd;
        continue;
      }
    }
    const end = inBox && /^\\begin\{aligned\}/.test(line.trim()) ? alignedEnvironmentEndIndex(lines, i) : -1;
    const block = end > i ? lines.slice(i, end + 1).map((l) => String(l ?? '')) : null;
    if (block && !block.some((l) => /\[(?:그림|\[PB_FIG_)|\[박스(?:시작|끝)\]/.test(l))) {
      outLines.push(`[수식제시]${joinAlignedEnvironmentLines(block).replace(/\n/g, ' ')}`);
      outAligns.push(lineAligns[i] || 'left');
      i = end;
      continue;
    }
    // 한 줄에 시작·끝 표시가 같이 있으면 마지막 표시가 그 줄 뒤의 상태다.
    const lastStart = line.lastIndexOf('[박스시작]');
    const lastEnd = line.lastIndexOf('[박스끝]');
    if (lastStart >= 0 || lastEnd >= 0) inBox = lastStart > lastEnd;
    outLines.push(lines[i]);
    outAligns.push(lineAligns[i] || 'left');
  }
  return { lines: outLines, lineAligns: outAligns };
}

function parseStemSegments(stem, stemLineAligns = [], opts = {}) {
  const onFigureMarker = typeof opts.onFigureMarker === 'function' ? opts.onFigureMarker : null;
  // VLM 이 보내는 [보기시작]/[보기끝] 을 기존 [박스시작]+<보기> 표기로 정규화.
  //   [보기시작]          →  [박스시작]\n<보기>
  //   [보기끝]            →  [박스끝]
  // 이렇게 바꾸면 아래 기존 분기(BOGI_RE) 가 자연스럽게 bogi 세그먼트로 분류해 준다.
  //
  // stemLineAligns 는 stem 을 "\n 기준" 으로 split 했을 때 각 라인의 문단 정렬값
  // ('left'|'center'|'right'|'justify') 병렬 배열. 여기서는 BOGI 정규화로 라인 수가
  // 변할 수 있으므로, 원본 라인 기준으로 정렬값을 한 번 매핑한 뒤 확장 라인에 전파.
  const rawLines = String(stem).split('\n');
  const rawAligns = Array.isArray(stemLineAligns) ? stemLineAligns.slice() : [];
  while (rawAligns.length < rawLines.length) rawAligns.push('left');
  rawAligns.length = rawLines.length;

  const lines = [];
  const lineAligns = [];
  for (let i = 0; i < rawLines.length; i += 1) {
    const one = rawLines[i];
    const align = String(rawAligns[i] || 'left').toLowerCase();
    const expanded = one
      .replace(BOGI_MARKER_START_RE, '[박스시작]\n<보기>')
      .replace(BOGI_MARKER_END_RE, '[박스끝]')
      .split('\n');
    for (const piece of expanded) {
      lines.push(piece);
      lineAligns.push(align);
    }
  }
  {
    const displayCollapsed = collapseAlignedDisplayBlocks(lines, lineAligns);
    const collapsed = collapseBoxedAlignedLines(displayCollapsed.lines, displayCollapsed.lineAligns);
    lines.length = 0;
    lineAligns.length = 0;
    lines.push(...collapsed.lines);
    lineAligns.push(...collapsed.lineAligns);
  }
  const segments = [];
  let inBox = false;
  let boxLines = [];
  let boxLineAligns = [];
  // 상자 안에 든 raw 표들. 상자 줄에는 자리 표시(BOX_TABLE_SLOT)만 두고 표 줄들은 여기에 모은다.
  let boxTables = [];
  let inBoxTable = false;
  let boxTableLines = [];
  let inRawTable = false;
  let rawTableLines = [];
  let rawTableLineAligns = [];
  let inDisplayMathBlock = false;
  let displayMathLines = [];
  let displayMathLineAligns = [];
  let textLines = [];
  let textLineAligns = [];

  function flushText() {
    if (textLines.length > 0) {
      segments.push({
        type: 'text',
        lines: [...textLines],
        lineAligns: [...textLineAligns],
      });
      textLines = [];
      textLineAligns = [];
    }
  }

  function flushBox() {
    if (boxLines.length === 0) return;
    const hasTable = boxLines.some((l) => /^\[표행\]$/.test(l.trim()));
    if (hasTable) {
      segments.push({
        type: 'table',
        lines: [...boxLines],
        lineAligns: [...boxLineAligns],
      });
    } else {
      const hasBogi = boxLines.some((l) => BOGI_RE.test(l));
      segments.push({
        // 표가 든 상자는 항목 단위로 짜는 <보기> 경로가 아니라 줄 단위 상자로 찍는다.
        type: hasBogi && boxTables.length === 0 ? 'bogi' : 'deco',
        lines: [...boxLines],
        lineAligns: [...boxLineAligns],
        ...(boxTables.length > 0 ? { boxTables: boxTables.map((t) => [...t]) } : {}),
      });
    }
    boxLines = [];
    boxLineAligns = [];
    boxTables = [];
  }

  function closeBoxTable() {
    inBoxTable = false;
    if (boxTableLines.length === 0) return;
    boxTables.push([...boxTableLines]);
    boxLines.push(boxTableSlot(boxTables.length));
    boxLineAligns.push('left');
    boxTableLines = [];
  }

  function flushRawTable() {
    if (rawTableLines.length === 0) return;
    segments.push({
      type: 'raw_tabular',
      lines: [...rawTableLines],
      lineAligns: [...rawTableLineAligns],
    });
    rawTableLines = [];
    rawTableLineAligns = [];
  }

  function flushDisplayMathBlock() {
    if (displayMathLines.length === 0) return;
    segments.push({
      type: 'display_math_block',
      lines: [...displayMathLines],
      lineAligns: [...displayMathLineAligns],
    });
    displayMathLines = [];
    displayMathLineAligns = [];
  }

  for (let lineIdx = 0; lineIdx < lines.length; lineIdx += 1) {
    const line = lines[lineIdx];
    const lineAlign = lineAligns[lineIdx] || 'left';
    const displayBlockStarts = MATH_DISPLAY_BLOCK_START_RE.test(line);
    const displayBlockEnds = MATH_DISPLAY_BLOCK_END_RE.test(line);

    if (!inDisplayMathBlock && displayBlockStarts) {
      flushText();
      if (inBox) {
        inBox = false;
        flushBox();
      }
      if (inRawTable) {
        inRawTable = false;
        flushRawTable();
      }
      inDisplayMathBlock = true;
      const cleaned = stripMathDisplayBlockMarkers(line).trim();
      if (cleaned) { displayMathLines.push(cleaned); displayMathLineAligns.push(lineAlign); }
      if (displayBlockEnds) {
        inDisplayMathBlock = false;
        flushDisplayMathBlock();
      }
      continue;
    }

    if (inDisplayMathBlock) {
      const cleaned = stripMathDisplayBlockMarkers(line).trim();
      if (cleaned) { displayMathLines.push(cleaned); displayMathLineAligns.push(lineAlign); }
      if (displayBlockEnds) {
        inDisplayMathBlock = false;
        flushDisplayMathBlock();
      }
      continue;
    }

    // 상자 안의 표: 원본 지면은 표를 상자 안에 둔다(예: 2019 수능 가형 14). 상자를 닫지 않고 표 줄들을
    //   따로 모아 상자 안의 한 자리로 둔다. <보기> 상자는 항목 단위로 짜므로 예전처럼 상자부터 닫는다.
    if (inBoxTable && BOX_END_RE.test(line) && !RAW_TABLE_END_RE.test(line)) {
      // [표끝] 없이 상자가 끝난다: 표를 여기서 닫고 이 줄은 아래에서 상자 끝으로 처리한다.
      closeBoxTable();
    } else if (inBoxTable) {
      if (RAW_TABLE_END_RE.test(line)) {
        const cleaned = line.replace(RAW_TABLE_END_RE, '').trim();
        if (cleaned) boxTableLines.push(cleaned);
        closeBoxTable();
      } else {
        boxTableLines.push(line);
      }
      continue;
    }
    if (
      !inRawTable
      && inBox
      && RAW_TABLE_START_RE.test(line)
      && !BOX_END_RE.test(line)
      && !boxLines.some((l) => BOGI_RE.test(l) || /^\[표행\]$/.test(l.trim()))
    ) {
      inBoxTable = true;
      const cleaned = line.replace(RAW_TABLE_START_RE, '').trim();
      if (cleaned) boxTableLines.push(cleaned);
      if (RAW_TABLE_END_RE.test(cleaned)) {
        boxTableLines[boxTableLines.length - 1] = cleaned.replace(RAW_TABLE_END_RE, '').trim();
        closeBoxTable();
      }
      continue;
    }

    // [표시작]/[표끝] 은 "VLM 이 이미 LaTeX tabular 를 써 둔" 구간. 그대로 통과시킨다.
    if (!inRawTable && RAW_TABLE_START_RE.test(line)) {
      flushText();
      if (inBox) {
        // <보기> 상자 등: 박스부터 닫는다.
        inBox = false;
        flushBox();
      }
      inRawTable = true;
      const cleaned = line.replace(RAW_TABLE_START_RE, '').trim();
      if (cleaned) { rawTableLines.push(cleaned); rawTableLineAligns.push(lineAlign); }
      if (RAW_TABLE_END_RE.test(cleaned)) {
        const idx = rawTableLines.length - 1;
        if (idx >= 0) rawTableLines[idx] = rawTableLines[idx].replace(RAW_TABLE_END_RE, '').trim();
        inRawTable = false;
        flushRawTable();
      }
      continue;
    }
    if (inRawTable) {
      if (RAW_TABLE_END_RE.test(line)) {
        const cleaned = line.replace(RAW_TABLE_END_RE, '').trim();
        if (cleaned) { rawTableLines.push(cleaned); rawTableLineAligns.push(lineAlign); }
        inRawTable = false;
        flushRawTable();
      } else {
        rawTableLines.push(line);
        rawTableLineAligns.push(lineAlign);
      }
      continue;
    }

    const hasStart = BOX_START_RE.test(line);
    const hasEnd = BOX_END_RE.test(line);

    if (hasStart && !inBox) {
      flushText();
      inBox = true;
      const cleaned = line.replace(/\[박스시작\]/g, '').trim();
      if (cleaned) { boxLines.push(cleaned); boxLineAligns.push(lineAlign); }

      if (hasEnd) {
        const idx = boxLines.length - 1;
        let after = '';
        if (idx >= 0) {
          const split = splitAfterBoxEnd(boxLines[idx]);
          after = split.after;
          boxLines[idx] = split.inside;
          if (!boxLines[idx]) { boxLines.pop(); boxLineAligns.pop(); }
        }
        inBox = false;
        flushBox();
        if (after) { textLines.push(after); textLineAligns.push(lineAlign); }
      }
      continue;
    }

    if (hasEnd && inBox) {
      const split = splitAfterBoxEnd(line);
      if (split.inside) { boxLines.push(split.inside); boxLineAligns.push(lineAlign); }
      inBox = false;
      flushBox();
      if (split.after) { textLines.push(split.after); textLineAligns.push(lineAlign); }
      continue;
    }

    if (inBox) {
      boxLines.push(line);
      boxLineAligns.push(lineAlign);
    } else {
      textLines.push(line);
      textLineAligns.push(lineAlign);
    }
  }

  if (inRawTable && rawTableLines.length > 0) {
    segments.push({
      type: 'raw_tabular',
      lines: [...rawTableLines],
      lineAligns: [...rawTableLineAligns],
    });
  }
  if (inDisplayMathBlock && displayMathLines.length > 0) {
    flushDisplayMathBlock();
  }
  if (inBoxTable) closeBoxTable();
  if (inBox && boxLines.length > 0) {
    flushBox();
  }

  // 꼬리 정리: text 세그먼트의 마지막 라인이 공백이거나 [문단]만 남아있으면 제거.
  // 박스/표/그림 뒤에 불필요한 \par 가 붙어 세로 간격이 벌어지는 것을 방지한다.
  for (const seg of segments) {
    if (seg.type !== 'text') continue;
    while (seg.lines.length > 0) {
      const last = seg.lines[seg.lines.length - 1];
      const stripped = String(last || '').replace(PARAGRAPH_MARKER_RE, '').trim();
      if (stripped === '') {
        seg.lines.pop();
        if (Array.isArray(seg.lineAligns)) seg.lineAligns.pop();
      } else {
        break;
      }
    }
    // 마지막 라인 내부의 꼬리 [문단] 도 제거 (abc[문단][문단][문단] -> abc).
    if (seg.lines.length > 0) {
      const idx = seg.lines.length - 1;
      seg.lines[idx] = String(seg.lines[idx] || '').replace(/(?:\s*\[문단\]\s*)+\s*$/, '');
    }
  }
  // 완전히 빈 text 세그먼트는 제거.
  for (let i = segments.length - 1; i >= 0; i--) {
    if (segments[i].type === 'text' && segments[i].lines.length === 0) {
      segments.splice(i, 1);
    }
  }
  flushText();

  // ─── 후처리: text 세그먼트 안에 섞여 있는 [그림] 마커를 별도 'figure' segment 로 승격 ───
  //   목적: 표/박스와 동일하게 블록 전환 gap 로직(isBigBlockType / gapBefore·gapAfter)이
  //         그림에도 그대로 적용되도록 한다. 그림 앞쪽 gap 이 0.40em (outerPendingEmpty)
  //         로 들어가고 뒤쪽이 6pt (BLOCK_GAP) 로 끝나던 문제 해결.
  //   규칙:
  //     - seg.lines 를 순회하며 각 라인을 [그림] 마커 경계로 split.
  //     - 마커가 있으면 그 앞 텍스트 조각 → text seg flush, 마커 자체 → figure seg,
  //       마커 뒤 조각 → 다음 text seg 에 이어붙임.
  //     - 원래 [그림] 마커는 한 개씩 다시 방출(여러 개 그림은 각각 별도 figure seg) →
  //       replaceFigureMarkers 가 기존대로 figIdx 를 순차 소비.
  //     - 마커가 없는 라인은 그대로 현재 text seg 에 누적.
  // split 경계에는 plain [그림]/[도형]/[도표] 와 [[PB_FIG_id]] 두 형태 모두 포함.
  //   split() 은 capture group 을 결과에 남기므로 단순 (그룹) 하나로 감쌌다.
  const FIGURE_SPLIT_RE = /(\[\[PB_FIG_[^\]]+\]\]|\[(?:그림|도형|도표)\])/g;
  const FIGURE_ANY_RE = /\[\[PB_FIG_[^\]]+\]\]|\[(?:그림|도형|도표)\]/;
  const out = [];
  for (const seg of segments) {
    if (seg.type !== 'text') {
      if (onFigureMarker) {
        for (const l of (seg.lines || [])) {
          const ms = String(l || '').match(FIGURE_SPLIT_RE);
          if (ms) for (const tk of ms) { if (FIGURE_SINGLE_RE.test(tk)) onFigureMarker(tk); }
        }
      }
      out.push(seg);
      continue;
    }
    let bufLines = [];
    let bufAligns = [];
    const flushTextBuf = () => {
      const hasContent = bufLines.some((l) => {
        const s = String(l || '').replace(PARAGRAPH_MARKER_RE, '').trim();
        return s.length > 0;
      });
      if (hasContent) {
        out.push({
          type: 'text',
          lines: bufLines.slice(),
          lineAligns: bufAligns.slice(),
        });
      }
      bufLines = [];
      bufAligns = [];
    };
    const segAligns = Array.isArray(seg.lineAligns) ? seg.lineAligns : [];
    for (let rawIdx = 0; rawIdx < seg.lines.length; rawIdx += 1) {
      const rawLine = seg.lines[rawIdx];
      const rawAlign = segAligns[rawIdx] || 'left';
      const line = String(rawLine || '');
      if (!FIGURE_ANY_RE.test(line)) {
        bufLines.push(line);
        bufAligns.push(rawAlign);
        continue;
      }
      const pieces = line.split(FIGURE_SPLIT_RE);
      // inline-text 마커와 주변 텍스트는 같은 라인으로 유지(줄 흐름 안 삽입).
      let lineAcc = '';
      const flushLineAcc = () => {
        if (lineAcc) {
          bufLines.push(lineAcc);
          bufAligns.push(rawAlign);
          lineAcc = '';
        }
      };
      for (let i = 0; i < pieces.length; i += 1) {
        const piece = pieces[i];
        if (!piece) continue;
        if (FIGURE_SINGLE_RE.test(piece)) {
          const decision = onFigureMarker ? onFigureMarker(piece) : 'block';
          if (decision === 'inline') {
            lineAcc += piece;
          } else {
            flushLineAcc();
            flushTextBuf();
            out.push({ type: 'figure', lines: [piece], lineAligns: [rawAlign] });
          }
        } else {
          lineAcc += piece;
        }
      }
      flushLineAcc();
    }
    flushTextBuf();
  }
  return out;
}

/* ------------------------------------------------------------------ */
/*  Box rendering: tcolorbox environments                              */
/* ------------------------------------------------------------------ */

const BOX_TEX_OPTIONS = {
  visualLineTallMathPad: false,
  visualLineTallMathPadMinPrefix: 0,
  allowBreakAroundMath: true,
};

const BOX_TALL_LINE_PAD_TEX = '';
// 박스 안에서 따로 한 줄을 차지하는 등호 맞춤 수식 제시줄의 들여쓰기(em).
const BOX_ALIGNED_DISPLAY_INDENT_EM = 2;

function boxTallLinePad(contentTex) {
  return '';
}

function wrapBoxLineWithTallPad(contentTex, inner) {
  return withBaselineGuide(inner);
}

// 하위 호환: 이전 호출부가 top-only 패딩을 기대하던 자리를 양쪽 패딩으로 교체했지만,
// 일부 경로에서 여전히 top 만 호출할 가능성이 있어 보존한다. (현재는 wrap 으로 대체.)
function boxTallLineTopPad(contentTex) {
  return '';
}

function flattenBoxParagraphLines(lines, { stripBogi = false } = {}) {
  const out = [];
  for (const l of lines) {
    let src = String(l || '');
    if (stripBogi) src = src.replace(BOGI_RE, '');
    if (!src.trim()) continue;
    const pieces = src.split(PARAGRAPH_MARKER_RE);
    const markers = src.match(PARAGRAPH_MARKER_RE) || [];
    for (let i = 0; i < pieces.length; i += 1) {
      const text = pieces[i].trim();
      if (text) out.push(text);
      if (i < markers.length) out.push(BOX_PARAGRAPH_BREAK);
    }
  }
  return out;
}

// 박스(조건/보기) 내부 항목들을 2단으로 배치한다. 항목 수가 적으면 1단 유지.
//   - 좌/우 minipage 폭 0.48\linewidth. minipage 안에서 \linewidth 가 재정의되므로
//     항목의 hangindent/\makebox[\wd0] 라벨 정렬은 그대로 유지된다.
function layoutBoxContentColumns(contentParts, columns) {
  // 행(row) 우선 배치: 항목을 좌→우 순서로 채우고 다음 줄로 내려간다.
  //   ㉠ ㉡
  //   ㉢ ㉣
  //   ...
  // 각 줄은 좌/우 minipage 한 쌍이며 [t](상단 정렬)로 두 항목의 윗선을 맞춘다.
  const all = (contentParts || []).filter((p) => p && String(p).trim());
  // 문단 구분 sentinel(\par\vspace…) 은 2단 페어링 대상에서 제외(플랫 항목만 배치).
  const items = all.filter((p) => !/^\\par\\vspace/.test(String(p).trim()));
  if (Number(columns) !== 2 || items.length < 2) return all.join('\n');
  const rows = [];
  for (let i = 0; i < items.length; i += 2) {
    const left = items[i];
    const right = items[i + 1] || '';
    rows.push(
      `\\noindent\\begin{minipage}[t]{0.48\\linewidth}\n${left}\n\\end{minipage}\\hfill\\begin{minipage}[t]{0.48\\linewidth}\n${right}\n\\end{minipage}`,
    );
  }
  return rows.join('\n\\par\n');
}

function renderBogiItems(lines, equations, replaceFigureMarkers = null) {
  const cleaned = flattenBoxParagraphLines(lines, { stripBogi: true })
    .map((line) => (line === BOX_PARAGRAPH_BREAK ? line : maybeInjectEllipsisBreak(line)));
  const items = [];
  for (const line of cleaned) {
    if (line === BOX_PARAGRAPH_BREAK) {
      items.push(line);
      continue;
    }
    items.push(...line.split(BOGI_ITEM_SPLIT_RE).filter((s) => s.trim()));
  }

  const rendered = [];
  let activeLabelTex = '';
  for (const item of items) {
    if (item === BOX_PARAGRAPH_BREAK) {
      rendered.push('\\par\\vspace{0.45em}');
      activeLabelTex = '';
      continue;
    }
    const withFigs = replaceFigureMarkers ? replaceFigureMarkers(item) : item;
    if (replaceFigureMarkers && FIGURE_SINGLE_RE.test(item.trim())) {
      rendered.push(withFigs);
      continue;
    }
    // figure 마커만 있었던 항목은 \includegraphics 블록으로 바뀌어 내려온다.
    // smartTexLine을 거치면 백슬래시가 이스케이프되어 버리므로 그대로 삽입한다.
    if (/\\includegraphics/.test(withFigs)) {
      rendered.push(withFigs);
      continue;
    }
    const match = withFigs.match(BOGI_ITEM_RE);
    if (match) {
      const text = withFigs.replace(BOGI_ITEM_RE, '').trim();
      const labelTex = bogiLabelTextFromMatch(match);
      // 대화형/조건제시박스와 동일한 \wd0 측정 방식으로 통일 → 정확히 "라벨 + 1공백" 폭.
      const labelFull = bogiLabelFullTex(labelTex);
      activeLabelTex = labelFull;
      if (text.includes('[수식줄바꿈')) {
        const manual = renderBoxMathLineBreakLine(text, equations, labelFull);
        if (manual.trim()) rendered.push(manual);
        continue;
      }
      const contentTex = smartTexLine(text, equations, BOX_TEX_OPTIONS);
      rendered.push(
        wrapBoxLineWithTallPad(
          contentTex,
          renderBoxLabeledParagraph(labelFull, contentTex),
        ),
      );
    } else {
      if (activeLabelTex) {
        if (withFigs.includes('[수식줄바꿈')) {
          const manual = renderBoxMathLineBreakLine(withFigs.trim(), equations, activeLabelTex);
          if (manual.trim()) rendered.push(manual);
          continue;
        }
        const continuation = renderDecoContinuationLine(
          withFigs.trim(),
          activeLabelTex,
          equations,
          replaceFigureMarkers,
        );
        if (continuation.trim()) rendered.push(continuation);
        continue;
      }
      if (withFigs.includes('[수식줄바꿈')) {
        const manual = renderBoxMathLineBreakLine(withFigs.trim(), equations);
        if (manual.trim()) rendered.push(manual);
        continue;
      }
      const tex = smartTexLine(withFigs.trim(), equations, BOX_TEX_OPTIONS);
      if (tex.trim()) rendered.push(wrapBoxLineWithTallPad(tex, `\\noindent ${tex}\\par`));
    }
  }
  return rendered;
}

function renderBogiBoxLatex(lines, equations, replaceFigureMarkers = null, options = {}) {
  const columns = Number(options?.columns) === 2 ? 2 : 1;
  const renderedItems = renderBogiItems(lines, equations, replaceFigureMarkers);
  let content;
  // 보기박스 본문에 "정렬 힌트가 될 글자" 가 전혀 없으면 가운데 정렬.
  // (예: Q5 보기박스의 `-0.7, -\frac{6}{3}, 0, ...` 처럼 숫자/수식만 있는 케이스)
  if (boxContentIsCenteredOnly(lines)) {
    const cleaned = renderedItems
      .join('\n')
      .replace(/\\noindent\s*/g, '')
      .replace(/\\par\s*$/g, '');
    content = `\\begin{center}${cleaned}\\end{center}`;
  } else {
    content = layoutBoxContentColumns(renderedItems, columns);
  }
  if (typeof options?.contentWrapper === 'function') {
    content = options.contentWrapper(content);
  }
  // 사용자 요청 27차: "보 기" 사이 공백을 한 글자 폭(≈1em) 으로 확장.
  //   `smartTexLine` 은 기본적으로 Hangul 구간 내 공백을 그대로 넘기기 때문에
  //   xetexko 의 Hangul glue 로 좁게 조판됨. text-mode `\hspace{1em}` 으로 치환해
  //   시각적 한 글자 만큼 간격을 확보한다.
  let bogiLabelTex = smartTexLine('<보 기>', []);
  bogiLabelTex = bogiLabelTex.replace('보 기', '보\\hspace{0.8em}기');
  // 사용자 요청 29차: 꺽쇠 양쪽 여백이 과하게 보이는 문제 해결.
  //   원인 (중첩):
  //     (a) TikZ 노드의 `inner xsep=3pt` 가 fill=white 영역을 bbox 기준 좌·우 3pt 씩 확장
  //         → 선이 글리프에서 3pt 떨어진 지점에서 끊어진 것처럼 보임 (주범).
  //     (b) math-mode `<`/`>` 글리프의 자연 side-bearing. math 경계라 `\thickmuskip` 은
  //         추가되지 않으나, 폰트 고유의 sidebearing 이 약간 남음.
  //   해결:
  //     1) 아래 overlay 에서 `inner xsep=0pt` 로 노드 좌우 패딩 제거.
  //     2) 여기서 label 양 끝에 `\kern-0.5pt` 를 넣어 bbox 를 소폭 당겨, 남아있는 글리프
  //        side-bearing 까지 상쇄 → 꺽쇠 꼬리가 선 안쪽으로 박히는 느낌을 만든다.
  //   사용자 요청 30차: "보 기" 문자 간격을 1em → 0.8em 으로 축소 (기존 대비 80%).
  bogiLabelTex = `\\kern-0.5pt ${bogiLabelTex}\\kern-0.5pt`;
  return [
    '\\begin{tcolorbox}[',
    '  enhanced,',
    '  width=\\dimexpr\\linewidth-1em\\relax,',
    '  colback=white, colframe=black, boxrule=0.4pt,',
    '  arc=0pt, outer arc=0pt,',
    '  before skip=0pt, after skip=0pt,',
    // 사용자 요청 25차: `boxed title` / `attach boxed title to top center` 조합은
    //   내부 padding 과 `\tcboxedtitleheight` 연산식 때문에 상단선과 〈 기호 사이 gap 을
    //   완벽히 제거하기 어렵고, `fonttitle` 로도 late styling 이 간헐적으로 적용되어
    //   본문 폰트와 일치시키는 것도 불안정했다. → `overlay` + TikZ node 방식으로 전환.
    //   - TikZ `\node` 를 frame.north 중앙에 배치하고 `fill=white` 로 선을 덮어 박힌 형태
    //     재현.
    //   - `anchor=center` + `inner ysep=1pt` 로 상단선이 타이틀 y-center 를 가로지르게
    //     → 〈/〉 상·하단이 선과 맞닿아 보이도록.
    //   - `inner xsep=3pt` 로 좌우 패딩만 미세하게 확보 (상단선 끊어지는 폭).
    //   - 미세 조정이 필요하면 `at ([yshift=...pt]frame.north)` 의 yshift 값으로 수직 위치
    //     조절 가능.
    // 사용자 요청 26차: 꺽쇠 글리프가 본문 stem 과 달라 보이는 문제 해결.
    //   원인: 본문의 비-한글 문자(꺽쇠 포함)는 `smartTexLine` 에서 math-mode `$\displaystyle …$`
    //     로 분기되어 "math font 의 < >" 로 조판되는 반면, 라벨은 text-mode `\normalfont`
    //     경로로 "main hangul font 의 〈 〉" 가 되어 문자 자체와 글리프 디자인 모두 다르다.
    //   해결: 라벨 원문을 본문에서 실제로 사용되는 ASCII `<` `>` 로 교체하고, 동일한
    //     `smartTexLine` 경로를 통과시켜 본문과 같은 조판 파이프라인을 그대로 따르게 한다.
    //     결과 LaTeX = `$\displaystyle <$보 기$\displaystyle >$`
    //     → 꺽쇠는 본문 math-mode 와 동일 폰트/글리프, "보 기" 는 본문과 동일 hangul font.
    // 사용자 요청 28차: 라벨이 상단선과 "박혀 있는" 느낌이 되도록 `\raisebox` 트릭으로
    //   노드 content 의 bbox 크기를 0 으로 선언하고, TikZ anchor 계산을 확정화.
    //   - `\raisebox{-0.5ex}[0pt][0pt]{...}`:
    //       실제 글리프는 baseline 기준 -0.5ex 로 내려 배치되지만, 외부가 인식하는 ht/dp 는 0.
    //       → TikZ 노드 bbox 가 inner ysep 만큼만 확장 → anchor=center 계산이
    //         "bbox center = baseline" 으로 확정되어 frame.north 에 정확히 정렬.
    //   - `inner ysep=0.5ex` + `fill=white`:
    //       bbox 가 상하 0.5ex 씩 확장되고 흰 배경으로 채워져, 글자 영역에서 박스 상단선이
    //       정확히 가려져 "선에 박힌 느낌" 이 연출된다.
    //   - 수직 위치 미세 조정: `\raisebox{-0.5ex}` 값 하나만 ±0.1ex 단위로 조절하면 됨.
    //     (ex 단위라 폰트 크기에 비례해 자동 스케일)
    //   - 수평 여백 미세 조정: `inner xsep` (노드 패딩) + label 양끝 `\kern` 값으로 제어.
    //     현재는 `inner xsep=0pt` + 양끝 `\kern-0.5pt` → 꺽쇠가 선에 박힌 느낌.
    //     더 박히게: kern 을 -1pt 로 / 덜 박히게 (여백 확보): xsep 을 1~2pt 로 상향.
    //   - 수직 위치 미세 조정: `at ([yshift=-Npt]frame.north)` 의 yshift 값으로 라벨을
    //     위/아래로 이동 (음수 = 아래). 사용자 요청 30/31/32/33차 누적 조정: -0.5pt.
    '  overlay={\\node[anchor=center, fill=white, inner xsep=0pt, inner ysep=0.5ex]'
      + ' at ([yshift=-0.5pt]frame.north)'
      + ` {\\raisebox{-0.5ex}[0pt][0pt]{\\normalfont\\mdseries\\normalsize ${bogiLabelTex}}};},`,
    // 내부 위/아래 여백을 12pt 로 확대 → 항목과 박스 선의 숨통 확보.
    '  left=8pt, right=8pt, top=12pt, bottom=12pt',
    ']',
    '\\setlength{\\parskip}{0pt}',
    stretchWithFontTex('1.53', options.fontSizePt),
    '\\lineskiplimit=0.4em\\lineskip=0.8em',
    '\\raggedright',
    '\\rightskip=0pt plus 1fil\\relax',
    '\\parfillskip=0pt plus 1fil\\relax',
    '\\spaceskip=\\fontdimen2\\font plus 0pt minus 0pt\\relax',
    '\\xspaceskip=\\spaceskip',
    // 〈보 기〉 타이틀이 윗변에 걸쳐 있으므로, 첫 항목과의 수직 간격을 미세하게 더 확보.
    '\\vspace*{2pt}',
    '{\\YggBoxMathVisualCenter',
    content,
    '}',
    '\\end{tcolorbox}',
  ].join('\n');
}

function renderDecoLine(text, equations, replaceFigureMarkers = null) {
  const withFigs = replaceFigureMarkers ? replaceFigureMarkers(text) : text;
  // 그림만 있는 줄은 PDF 또는 TikZ 배치까지 끝난 문단이다.
  if (replaceFigureMarkers && FIGURE_SINGLE_RE.test(text.trim())) return withFigs;
  // [그림] 마커가 \includegraphics 로 치환된 경우: smartTexLine 우회 후 그대로 삽입.
  if (/\\includegraphics/.test(withFigs)) {
    // figure 앞뒤 텍스트가 섞여 있을 수 있으므로, \begin{center}...\end{center} 블록과
    // 일반 텍스트를 순서대로 분리해 별도의 \par 로 배치한다.
    const segments = withFigs.split(/(\n?\\begin\{center\}[\s\S]*?\\end\{center\}\n?)/);
    const lines = [];
    for (const seg of segments) {
      if (!seg) continue;
      if (/\\includegraphics/.test(seg)) {
        lines.push(seg.trim());
      } else {
        const tex = smartTexLine(seg.trim(), equations, BOX_TEX_OPTIONS);
        if (tex.trim()) lines.push(`\\noindent ${tex}`);
      }
    }
    return lines.join('\n\\par\n');
  }

  // 정렬수식(aligned/array 등) 단독 줄: 선행 `[공백:N]` 마커를 제외하면 단일 수식
  //   환경만 남는 경우(증명형 박스의 정렬 유도식 등), 박스 내부 폭을 넘칠 때만
  //   블록 전체를 한 배율로 균일 축소한다.
  //     - aligned/array 는 하나의 수식 박스라 한 배율 축소 시 `=` 정렬이 보존된다.
  //     - adjustbox `max width` 는 자연폭이 한계폭보다 넓을 때만 비례 축소하므로
  //       넘치지 않는 식은 손대지 않는다(표 오버플로우 처리와 동일 메커니즘).
  //     - 정규화(smartTexLine)는 그대로 거쳐 답칸/간격 처리 일관성을 유지한다.
  {
    // "[수식제시]\begin{aligned}…\end{aligned}" (등호를 맞춘 여러 줄 수식 제시줄,
    //   collapseAlignedDisplayBlocks 가 만든 줄 포함)은 박스 안에서도 앞뒤 글과 이어 붙지 않고
    //   따로 한 줄을 차지한다. 그 밖의 [수식제시] 줄은 종전대로 글에 이어진다.
    const displayMarked = hasMathDisplayLineMarker(withFigs);
    const unmarked = displayMarked ? stripMathDisplayLineMarker(withFigs) : withFigs;
    const leadMarkers = (unmarked.match(/^\s*((?:\[공백:[\d.]+\]\s*)*)/) || [])[1] || '';
    const leadEm = (leadMarkers.match(/\[공백:([\d.]+)\]/g) || [])
      .reduce((sum, m) => sum + parseFloat(m.replace(/[^\d.]/g, '')), 0);
    const core = unmarked
      .replace(/^\s*(?:\[공백:[\d.]+\]\s*)*/, '')
      .replace(/\s*(?:\[공백:[\d.]+\]\s*)*$/, '')
      .trim();
    const envMatch = core.match(/^\\begin\{(array|matrix|pmatrix|bmatrix|vmatrix|Vmatrix|smallmatrix|aligned|gathered|split)\}[\s\S]*\\end\{\1\}$/);
    if (displayMarked && envMatch && envMatch[1] === 'aligned' && !core.includes('[수식줄바꿈')) {
      const inner = smartTexLine(core, equations, BOX_TEX_OPTIONS);
      if (inner.trim()) {
        const ownLineEm = leadEm > 0 ? leadEm : BOX_ALIGNED_DISPLAY_INDENT_EM;
        const target = `\\dimexpr\\linewidth-${(ownLineEm + 0.6).toFixed(2)}em\\relax`;
        return `\\par\\noindent\\hspace*{${ownLineEm.toFixed(2)}em}\\adjustbox{max width=${target}}{${inner}}\\par`;
      }
    }
    if (!displayMarked && envMatch && !core.includes('[수식줄바꿈')) {
      const inner = smartTexLine(core, equations, BOX_TEX_OPTIONS);
      if (inner.trim()) {
        const indent = leadEm > 0 ? `\\hspace*{${leadEm.toFixed(2)}em}` : '';
        const target = `\\dimexpr\\linewidth-${(leadEm + 0.6).toFixed(2)}em\\relax`;
        return `\\noindent ${indent}\\adjustbox{max width=${target}}{${inner}}\\par`;
      }
    }
  }

  const labelMatch = withFigs.match(BOGI_ITEM_RE);
  if (labelMatch) {
    const rest = withFigs.replace(BOGI_ITEM_RE, '');
    const labelTex = bogiLabelTextFromMatch(labelMatch);
    // 레이블 + 1공백 폭(\wd0) 을 측정해 hangindent/첫줄 label 영역에 동일 적용 →
    // 내용 1행의 좌단과 2행+의 좌단이 정확히 일치.
    const labelFull = bogiLabelFullTex(labelTex);
    if (rest.includes('[수식줄바꿈')) {
      return renderBoxMathLineBreakLine(rest, equations, labelFull);
    }
    const content = smartTexLine(rest, equations, BOX_TEX_OPTIONS);
    return wrapBoxLineWithTallPad(
      content,
      renderBoxLabeledParagraph(labelFull, content),
    );
  }

  // 대화형(이름 : 내용) 라인 처리.
  // - "이름:", "이름 :", "이름  :  " 등 공백/콜론 조합을 허용.
  // - 레이블(이름 + " : ")의 픽셀 폭을 측정해 2행부터 내용 시작 위치에 맞춰 hangindent.
  // - 콜론 뒤 공백은 \hbox 말미에서 drop 되므로, 마지막 공백을 \ (고정폭 공백)으로 치환한다.
  const dialogueMatch = withFigs.match(/^([^:\n]{1,12}?)\s*:\s+(.*)$/);
  if (dialogueMatch) {
    const namePart = dialogueMatch[1].trim();
    const restPart = dialogueMatch[2];
    if (namePart) {
      const nameTex = smartTexLine(namePart, equations, BOX_TEX_OPTIONS);
      // "\ :\ " = 고정폭 공백 + 콜론 + 고정폭 공백. \hbox 내에서도 trailing space 손실 없이 폭이 보존됨.
      const labelTex = `${nameTex}\\ :\\ `;
      if (restPart.includes('[수식줄바꿈')) {
        return renderBoxMathLineBreakLine(restPart, equations, labelTex);
      }
      const contentTex = smartTexLine(restPart, equations, BOX_TEX_OPTIONS);
      // \makebox[\wd0][l] 로 레이블 영역의 실제 폭을 고정 → 1행 content 의 좌측선과
      // hangindent 에 따른 2행+ 좌측선이 정확히 일치하도록 보장한다.
      return wrapBoxLineWithTallPad(
        contentTex,
        renderBoxLabeledParagraph(labelTex, contentTex),
      );
    }
  }

  if (withFigs.includes('[수식줄바꿈')) {
    return renderBoxMathLineBreakLine(withFigs, equations);
  }

  return smartTexLine(withFigs, equations, BOX_TEX_OPTIONS);
}

// 박스(보기/조건) 내용에 "정렬 힌트가 될 만한 글자" — 한글 낱자(문장부호 제외), ㄱㄴㄷ 라벨,
// \bullet/\circ, (가)/(나) 라벨, ㄱ./ㄴ. 라벨 — 이 하나도 없으면 "가운데 정렬" 모드로 렌더.
// 입력: 이미 flush 된 텍스트 라인(Array<string>). 마커(\[그림\] 등)는 무시하고 순수 본문만 본다.
function boxContentIsCenteredOnly(lines) {
  const joined = lines
    .map((l) =>
      String(l || '')
        .replace(PARAGRAPH_MARKER_RE, ' ')
        .replace(BOGI_RE, ''),
    )
    .join('\n')
    .trim();
  if (!joined) return false;
  if (joined.includes('[수식줄바꿈')) return false;
  if (/[가-힣ㄱ-ㅎ]/.test(joined)) return false;
  if (/\\(?:bullet|circ|cdot)\b/.test(joined)) return false;
  if (/[•●∙◦○]/.test(joined)) return false;
  if (/[❶❷❸❹❺❻❼❽❾❿]/.test(joined)) return false;
  if (BOGI_ITEM_RE.test(joined)) return false;
  return true;
}

// "\bullet" / "\circ" / 리터럴 글머리표(•●∙◦○) 로 시작하는 라인 여부. 앞쪽에 공백만 허용.
// HWPX 추출본은 \bullet 명령 대신 리터럴 가운데점 문자(U+2022 등)를 그대로 내려보내므로
// 이들도 (가)/(나) 라벨과 동일하게 "구역 시작" 신호로 인식해 줄바꿈+들여쓰기를 적용한다.
const SYMBOL_LABEL_LINE_RE = /^\s*(?:\\(bullet|circ|cdot)\b|([❶❷❸❹❺❻❼❽❾❿])|([•●∙◦○]))\s*/;
const BULLET_LINE_RE = /^\s*\\(?:bullet|cdot)\b\s*/;

function symbolLabelTex(symbol) {
  // 빈 동그라미(○/◦) 와 \circ 는 빈 원으로, 채워진 점(•/●/∙) 과 \bullet 은 채워진 점으로.
  if (symbol === 'circ' || symbol === '○' || symbol === '◦') return `$\\circ$\\ `;
  if (/^[❶❷❸❹❺❻❼❽❾❿]$/.test(symbol)) return `${escapeLatexText(symbol)}\\hspace{0.45em}`;
  return `$\\bullet$\\ `;
}

// 한 줄짜리 \bullet/\circ 항목 → "기호 + 고정폭 공백 + 본문" 형태의 LaTeX 라인으로 렌더.
//   - \wd0 = "기호\ " 의 폭으로 측정 → hangindent/첫줄 라벨 영역을 동일 폭으로 고정
//   - 본문은 smartTexLine 을 거쳐 수식/텍스트 자동 처리
//   - \ (backslash-space) 를 뒤에 붙여 기호 뒤 1공백을 LaTeX 에서 절대 소멸하지 않도록 보장
function renderSymbolLabelLine(rawLine, equations, replaceFigureMarkers = null) {
  const match = String(rawLine || '').match(SYMBOL_LABEL_LINE_RE);
  const symbol = match ? (match[1] || match[2] || match[3]) : 'bullet';
  const stripped = String(rawLine || '').replace(SYMBOL_LABEL_LINE_RE, '');
  const withFigs = replaceFigureMarkers
    ? replaceFigureMarkers(stripped)
    : stripped;
  const contentTex = smartTexLine(withFigs, equations, BOX_TEX_OPTIONS);
  const labelTex = symbolLabelTex(symbol);
  return wrapBoxLineWithTallPad(
    contentTex,
    renderBoxLabeledParagraph(labelTex, contentTex),
  );
}

function decoSectionLabelTex(rawLine) {
  const line = String(rawLine || '').trim();
  const symbol = line.match(SYMBOL_LABEL_LINE_RE);
  if (symbol) return symbolLabelTex(symbol[1] || symbol[2] || symbol[3]);
  const labelMatch = line.match(BOGI_ITEM_RE);
  if (!labelMatch) return '';
  const labelText = bogiLabelTextFromMatch(labelMatch);
  return bogiLabelFullTex(labelText);
}

function renderDecoContinuationLine(
  rawLine,
  labelTex,
  equations,
  replaceFigureMarkers = null,
) {
  if (!labelTex) return renderDecoLine(rawLine, equations, replaceFigureMarkers);
  const withFigs = replaceFigureMarkers ? replaceFigureMarkers(rawLine) : rawLine;
  if (replaceFigureMarkers && FIGURE_SINGLE_RE.test(rawLine.trim())) return withFigs;
  // 그림 블록은 자체 center 환경을 포함하므로 라벨 폭 들여쓰기와 섞지 않는다.
  if (/\\includegraphics/.test(withFigs)) {
    // 마커는 바로 위에서 이미 그림으로 치환되었다. rawLine과 치환 함수를 다시 넘기면
    // 같은 [그림]을 두 번 소비해 다음 figure index를 찾고, 마지막 자산은 사라진다.
    return renderDecoLine(withFigs, equations);
  }
  if (withFigs.includes('[수식줄바꿈')) {
    return renderBoxMathLineBreakLine(withFigs, equations, labelTex);
  }
  const contentTex = smartTexLine(withFigs, equations, BOX_TEX_OPTIONS);
  if (!contentTex.trim()) return '';
  return wrapBoxLineWithTallPad(
    contentTex,
    `{\\setbox0=\\hbox{${labelTex}}\\leftskip=\\wd0\\relax\\noindent ${contentTex}\\par}`,
  );
}

function renderRawBoxLatexEnvironment(lines) {
  const raw = normalizeLiteralEscapedNewlines((lines || [])
    .filter((line) => line !== BOX_PARAGRAPH_BREAK)
    .map((line) => String(line || '').trim())
    .filter(Boolean)
    .join('\n')
    .trim());
  if (!raw) return '';
  const envMatch = raw.match(/^\\begin\{(array|matrix|pmatrix|bmatrix|vmatrix|Vmatrix|smallmatrix|aligned|gathered|split)\}[\s\S]*\\end\{\1\}$/);
  if (!envMatch) return '';
  // 정렬수식(aligned/array 등)이 박스 내부 폭(\linewidth)을 넘치면 통째로 균일 축소한다.
  //   - aligned/array 는 "하나의 수식 박스" 라 한 배율 축소 시 `=` 정렬이 그대로 보존된다.
  //   - adjustbox 의 `max width` 는 자연폭이 \linewidth 보다 넓을 때만 비례 축소하므로,
  //     넘치지 않는 일반 수식은 손대지 않는다(표 오버플로우 처리와 동일 메커니즘).
  //   - 수동 줄바꿈/마커가 필요 없어 정렬 흔들림이 발생하지 않는다.
  return `\\begin{center}\\adjustbox{max width=\\dimexpr\\linewidth-0.6em\\relax}{$\\displaystyle ${normalizeMathSegment(raw)}$}\\end{center}`;
}

// 증명 유형: "다음은 …을 구하는(증명하는) 과정이다." 뒤에 오는 상자. 풀이 글 속에 (가)·(나)·(다) 빈칸이 들어 있다.
//   원본 시험지는 이 상자 안에서 문장이 끝날 때마다 줄을 바꾼다. 저장된 줄바꿈이 곧 원본의 줄바꿈이므로
//   상자 안에서도 그대로 지킨다(다른 상자는 저장된 줄들을 한 문단으로 이어 흘린다).
//   들여쓰기는 저장된 `[공백:N]` 표시를 그대로 따른다.
const PROOF_BLANK_RE = /(?<![\\A-Za-z])box\{\s*[（(]\s*[가-하]\s*[)）]\s*\}|\\boxed\s*\{\s*(?:\\text\s*\{)?\s*[（(]\s*[가-하]\s*[)）]/;
const PROOF_LEAD_RE = /(?:과정|증명)(?:의\s*일부)?이다|증명한\s*것이다/;

/// [lines] 가 증명 유형의 상자인가. [leadText] 는 상자 바로 앞 본문이다.
export function isProofBox(lines, leadText = '') {
  if ((lines || []).some((l) => PROOF_BLANK_RE.test(String(l || '')))) return true;
  return PROOF_LEAD_RE.test(String(leadText || ''));
}

function renderDecoBoxLatex(lines, equations, replaceFigureMarkers = null, options = {}) {
  const columns = Number(options?.columns) === 2 ? 2 : 1;
  // 1) 박스 내부의 "본문 라인" 목록을 평탄화하되, [문단] 마커는 간격 sentinel 로 보존한다.
  const rawFlatLines = flattenBoxParagraphLines(lines);
  let forcedAlign = '';
  const flatLines = rawFlatLines.filter((line) => {
    const marker = String(line || '').match(BOX_ALIGN_MARKER_RE);
    if (!marker) return true;
    forcedAlign = normalizeLineAlignValue(marker[1]);
    return false;
  }).map((line) => (line === BOX_PARAGRAPH_BREAK ? line : maybeInjectEllipsisBreak(line)));

  // 2) \bullet / (가) / ㄱ. 라벨은 구역 시작 신호다.
  //    이후 새 라벨이 나오기 전까지의 라인은 같은 구역의 후속 줄로 보고,
  //    라벨 폭만큼 들여써서 본문 시작 위치에 맞춘다.
  const hasSectionLabels = flatLines.some((l) => decoSectionLabelTex(l));
  // 상자 안의 표 자리(BOX_TABLE_SLOT)에는 미리 짜 둔 표(options.boxTables)를 넣는다.
  const boxTables = Array.isArray(options?.boxTables) ? options.boxTables : [];
  const boxTableTexForLine = (line) => {
    const slot = String(line || '').match(BOX_TABLE_SLOT_RE);
    if (!slot) return null;
    const tableTex = boxTables[Number(slot[1]) - 1] || '';
    return tableTex ? `\\par\\vspace{0.4em}${tableTex}\\vspace{0.4em}` : '';
  };
  const textLines = flatLines.filter((l) => !BOX_TABLE_SLOT_RE.test(String(l || '')));
  const hasBoxTable = textLines.length !== flatLines.length;
  // 3) 가운데 정렬 여부: 한글/ㄱㄴㄷ/bullet/라벨 모두 없으면 가운데 정렬.
  const centerMode = forcedAlign === 'left' ? false : boxContentIsCenteredOnly(textLines);

  const contentParts = [];
  const rawLatexEnvironment = hasSectionLabels || hasBoxTable ? '' : renderRawBoxLatexEnvironment(flatLines);
  if (rawLatexEnvironment) {
    contentParts.push(rawLatexEnvironment);
  } else if (hasSectionLabels) {
    let activeLabelTex = '';
    for (const line of flatLines) {
      if (line === BOX_PARAGRAPH_BREAK) {
        contentParts.push('\\par\\vspace{0.45em}');
        activeLabelTex = '';
        continue;
      }
      const boxTableTex = boxTableTexForLine(line);
      if (boxTableTex !== null) {
        if (boxTableTex) contentParts.push(boxTableTex);
        activeLabelTex = '';
        continue;
      }
      if (SYMBOL_LABEL_LINE_RE.test(line)) {
        activeLabelTex = decoSectionLabelTex(line);
        contentParts.push(
          renderSymbolLabelLine(line, equations, replaceFigureMarkers),
        );
      } else if (BOGI_ITEM_RE.test(line)) {
        activeLabelTex = decoSectionLabelTex(line);
        const rendered = renderDecoLine(line, equations, replaceFigureMarkers);
        if (rendered.trim()) contentParts.push(rendered);
      } else if (activeLabelTex) {
        const rendered = renderDecoContinuationLine(
          line,
          activeLabelTex,
          equations,
          replaceFigureMarkers,
        );
        if (rendered.trim()) contentParts.push(rendered);
      } else {
        const rendered = renderDecoLine(line, equations, replaceFigureMarkers);
        if (rendered.trim()) contentParts.push(rendered);
      }
    }
  } else {
    for (const line of flatLines) {
      if (line === BOX_PARAGRAPH_BREAK) {
        contentParts.push('\\par\\vspace{0.45em}');
        continue;
      }
      const boxTableTex = boxTableTexForLine(line);
      if (boxTableTex !== null) {
        if (boxTableTex) contentParts.push(boxTableTex);
        continue;
      }
      const rendered = renderDecoLine(line, equations, replaceFigureMarkers);
      if (rendered.trim()) {
        if (centerMode) {
          // \noindent/hangindent 계열 prefix 가 있으면 가운데 정렬이 씹히므로 제거.
          // 단 renderDecoLine 가 이미 \begin{center}... 를 넣은 경우는 손대지 않는다.
          if (/\\begin\{center\}/.test(rendered)) {
            contentParts.push(rendered);
          } else {
            const cleaned = rendered
              .replace(/\\noindent\s*/g, '')
              .replace(/\\par\s*$/g, '');
            contentParts.push(`\\begin{center}${cleaned}\\end{center}`);
          }
        } else if (options?.proof && hasMathDisplayLineMarker(line)
          && !/^\s*\[공백:/.test(stripMathDisplayLineMarker(line))
          && !/^\s*\\(?:par|begin\{center\})/.test(rendered)) {
          // 증명 유형의 수식 제시줄: 원본처럼 따로 한 줄에 들여쓴다(등호 맞춤 제시줄과 같은 폭).
          const shown = rendered.trim().replace(/^\\noindent\s*/, '').replace(/\\par\s*$/, '');
          contentParts.push(`\\par\\noindent\\hspace*{${BOX_ALIGNED_DISPLAY_INDENT_EM.toFixed(2)}em}${shown}\\par`);
        } else if (options?.proof && !/\\(?:par|end\{center\})\s*$/.test(rendered)) {
          // 증명 유형: 저장된 줄마다 줄을 바꾼다.
          contentParts.push(`${rendered}\\par`);
        } else {
          contentParts.push(rendered);
        }
      }
    }
  }

  // 2단 배치는 라벨/항목 기반 좌측정렬(가운데 정렬·raw 환경이 아닌 경우)에만 적용.
  let decoContent = (!centerMode && !rawLatexEnvironment)
    ? layoutBoxContentColumns(contentParts, columns)
    : contentParts.join('\n');
  if (typeof options?.contentWrapper === 'function') {
    decoContent = options.contentWrapper(decoContent);
  }

  return [
    '\\begin{tcolorbox}[',
    '  enhanced,',
    `  width=${options?.widthTex || '\\dimexpr\\linewidth-1em\\relax'},`,
    '  colback=white, colframe=black, boxrule=0.4pt,',
    '  arc=0pt, left=8pt, right=8pt, top=12pt, bottom=12pt,',
    '  before skip=0pt, after skip=0pt',
    ']',
    '\\setlength{\\parskip}{0pt}',
    stretchWithFontTex('1.53', options.fontSizePt),
    '\\lineskiplimit=0.4em\\lineskip=0.8em',
    '\\raggedright',
    '\\rightskip=0pt plus 1fil\\relax',
    '\\parfillskip=0pt plus 1fil\\relax',
    '\\spaceskip=\\fontdimen2\\font plus 0pt minus 0pt\\relax',
    '\\xspaceskip=\\spaceskip',
    '{\\YggBoxMathVisualCenter',
    decoContent,
    '}',
    '\\end{tcolorbox}',
  ].join('\n');
}

/* ------------------------------------------------------------------ */
/*  Table rendering: [표행]/[표셀] → LaTeX tabular                     */
/* ------------------------------------------------------------------ */

function parseTableLines(lines) {
  const rows = [];
  let currentRow = null;
  let currentCell = null;
  for (const line of lines) {
    const trimmed = line.trim();
    if (trimmed === '[표행]') {
      if (currentRow) rows.push(currentRow);
      currentRow = [];
      currentCell = null;
    } else if (trimmed === '[표셀]') {
      if (currentRow) {
        currentCell = [];
        currentRow.push(currentCell);
      }
    } else if (currentCell !== null && trimmed) {
      currentCell.push(trimmed);
    }
  }
  if (currentRow) rows.push(currentRow);
  return rows;
}

// raw tabular block (\begin{tabular}{...} ... \end{tabular}) 을
// struct 와 같은 rows 구조(List<List<string[]>>) 로 해체한다.
// - 셀 자동 감싸기(autoWrapTabularCells) 는 호출 전에 이미 수행됐다고 가정.
// - `\\\\` 로 행 구분, `&` 로 셀 구분(중괄호 깊이 추적), 행 규칙은 무시.
// - 반환: rows[][cells][lines] 형태로 parseTableLines 결과와 호환.
function parseRawTabularToRows(rawTexBlock) {
  const match = String(rawTexBlock).match(/\\begin\{tabular\}\{[^}]*\}([\s\S]*?)\\end\{tabular\}/);
  if (!match) return [];
  const body = match[1];
  // 행 구분. \\ 두 개가 연속일 때 행 경계. 정규식은 \\\\\\\\ (JS 문자열) = \\\\ (실제 문자열).
  const rawRows = body.split(/\\\\/);
  const rows = [];
  for (const rowSrc of rawRows) {
    // 라인 끝에 공백/개행만 있는 빈 row 는 스킵.
    const trimmed = rowSrc.trim();
    if (!trimmed) continue;
    // \hline / \cline 만 있는 row 도 스킵 (구분자만을 가진 행).
    if (/^\s*(?:(?:\\hline|\\cline\s*\{\s*\d+\s*-\s*\d+\s*\})\s*)+$/.test(trimmed)) continue;
    // 셀 분리.
    const cells = splitTabularRowCells(rowSrc);
    // 각 셀 앞의 행 규칙 제거(뒤따르는 실제 내용만 취함).
    // renderTableLatex가 모든 행 경계를 자체 \hline으로 다시 구성한다.
    const cleanedCells = cells.map((raw) => {
      let s = raw;
      s = s.replace(
        /^\s*(?:(?:\\hline|\\cline\s*\{\s*\d+\s*-\s*\d+\s*\})\s*)+/,
        '',
      );
      return [s.trim()];
    });
    rows.push(cleanedCells);
  }
  return rows;
}

// tableScale: { widthScale, heightScale, fontSizeDeltaPt?, fontSizePt?, tabColSepPt?, columnScales? } — 사용자 지정 크기 배율.
//   widthScale      : 표 전체 폭 (× \linewidth).
//   heightScale     : 셀 고정 높이 (2.2em × 배수).
//   fontSizeDeltaPt : 본문 폰트 크기 대비 표 내부 폰트 보정값(pt). 예: -1 = 1pt 축소.
//   fontSizePt      : 표 내부 폰트 절대값(pt). 있으면 fontSizeDeltaPt 보다 우선.
//   tabColSepPt     : 셀 좌우 내부 여백(pt). LaTeX 기본은 6pt.
//   columnScales[i] : 컬럼별 상대 가중치. 합으로 정규화되어 각 컬럼 폭 비율을 정한다.
//
// rows 는 parseTableLines 결과 또는 parseRawTabularToRows 결과. 둘 다 동일한
// `rows[][cells][lines]` 구조이므로 이 함수 내부에서는 구분 없이 처리.
function tableWidthFraction(rows, tableScale = null, { forceWidthFrac = null } = {}) {
  if (!Array.isArray(rows) || rows.length === 0) return '';
  const maxCols = Math.max(...rows.map((r) => r.length));
  if (maxCols === 0) return '';
  const widthScale = clampTableScale(tableScale?.widthScale);
  const forced = Number(forceWidthFrac);
  if (Number.isFinite(forced) && forced > 0) {
    return Math.max(0.05, Math.min(1.0, forced));
  }
  // '최대' 옵션: 슬롯 본문 폭(\linewidth) 전체를 사용. 표 래퍼의 좌우 \hfill 이
  //   0 으로 collapse 되어 표 우측선이 본문 텍스트 우측선(=우측/1단에서는 상단
  //   가로 디바이더 오른쪽 선)과 정확히 일치한다.
  if (tableScale?.widthMax === true) {
    return 1.0;
  }
  const baseWidthFrac = maxCols <= 3 ? 0.5 : maxCols <= 5 ? 0.7 : 0.9;
  return Math.max(0.05, Math.min(1.0, baseWidthFrac * widthScale));
}

function parseMulticolumnCell(cellLines) {
  if (!Array.isArray(cellLines) || cellLines.length !== 1) return null;
  const raw = String(cellLines[0] || '').trim();
  const match = raw.match(
    /^\\multicolumn\s*\{\s*(\d+)\s*\}\s*\{([^{}]*)\}\s*\{([\s\S]*)\}$/,
  );
  if (!match) return null;
  const span = Number.parseInt(match[1], 10);
  if (!Number.isFinite(span) || span <= 0) return null;
  return {
    span,
    spec: match[2],
    body: match[3],
  };
}

/** 중괄호 인자 하나를 읽는다. { 가 아니면 null. 돌려주는 값: { body, end(닫는 중괄호 다음 자리) } */
function readTableBraceArg(src, start) {
  let i = start;
  while (i < src.length && /\s/.test(src[i])) i += 1;
  if (src[i] !== '{') return null;
  let depth = 0;
  for (let j = i; j < src.length; j += 1) {
    if (src[j] === '\\') {
      j += 1;
      continue;
    }
    if (src[j] === '{') depth += 1;
    else if (src[j] === '}') {
      depth -= 1;
      if (depth === 0) return { body: src.slice(i + 1, j), end: j + 1 };
    }
  }
  return null;
}

/** 칸 전체가 `\이름{…}{…}…` 꼴이면 인자들을 돌려준다(인자 수가 맞고 뒤에 남는 글이 없을 때만). */
function parseTableCommandCell(cellLines, name, argCount) {
  if (!Array.isArray(cellLines) || cellLines.length !== 1) return null;
  const raw = String(cellLines[0] || '').trim();
  if (!raw.startsWith(`\\${name}`) || /[A-Za-z]/.test(raw[name.length + 1] || '')) return null;
  const args = [];
  let cursor = name.length + 1;
  for (let k = 0; k < argCount; k += 1) {
    const arg = readTableBraceArg(raw, cursor);
    if (!arg) return null;
    args.push(arg.body);
    cursor = arg.end;
  }
  return raw.slice(cursor).trim() ? null : args;
}

/** 세로 병합 칸 `\multirow{행 수}{폭}{내용}`. 아래 행들의 같은 열은 빈 칸으로 적혀 있어야 한다. */
function parseMultirowCell(cellLines) {
  const args = parseTableCommandCell(cellLines, 'multirow', 3);
  if (!args) return null;
  const span = Number.parseInt(String(args[0]).trim(), 10);
  if (!Number.isFinite(span) || span < 2) return null;
  return { span, body: args[2] };
}

/** 대각선으로 나뉜 머리 칸 `\diagbox{왼쪽 아래 글}{오른쪽 위 글}`. */
function parseDiagboxCell(cellLines) {
  const args = parseTableCommandCell(cellLines, 'diagbox', 2);
  return args ? { lower: args[0], upper: args[1] } : null;
}

// 대각선 칸이 든 행은 글이 위아래 두 줄로 놓이므로 보통 행보다 높게 잡는다.
const TABLE_DIAG_ROW_HEIGHT_FACTOR = 1.6;

function renderTableLatex(
  rows,
  equations,
  tableScale = null,
  stemSizePt = 11,
  tableLayout = null,
  renderOptions = {},
) {
  if (!Array.isArray(rows) || rows.length === 0) return '';
  const maxCols = Math.max(...rows.map((r) => r.length));
  if (maxCols === 0) return '';

  const heightScale = clampTableScale(tableScale?.heightScale);
  const tableFontSizePt = resolveTableFontSizePt(tableScale, stemSizePt);
  const tableFontLeadPt = Math.max(tableFontSizePt * 1.15, tableFontSizePt + 1).toFixed(2);
  const tabColSepPt = resolveTableTabColSepPt(tableScale);
  const autoWrap = tableScale?.autoWrap === true;
  // 표 전체 폭 분수. 1.0(=\linewidth) 이 상한.
  const effWidthFrac = tableWidthFraction(rows, tableScale, renderOptions);
  const baseCellHeightEm = 2.2 * heightScale;
  const rowScales = Array.isArray(tableScale?.rowScales)
    ? tableScale.rowScales
    : Array.isArray(tableScale?.rows)
      ? tableScale.rows
      : [];
  // 세로 병합 칸과 대각선 칸의 자리를 먼저 읽어 둔다(행 높이와 행 사이 가로선을 정할 때 쓴다).
  //   covered[r][c] : 위 행의 세로 병합 칸이 내려와 덮은 자리
  //   multirowAt    : "행:열" → { span, body } (span 은 표 끝을 넘지 않게 자른 값)
  const covered = rows.map(() => new Array(maxCols).fill(false));
  const multirowAt = new Map();
  const diagRows = new Set();
  rows.forEach((row, r) => {
    let c = 0;
    for (const cellLines of row) {
      if (c >= maxCols) break;
      const multicolumn = parseMulticolumnCell(cellLines);
      const across = multicolumn ? Math.min(multicolumn.span, maxCols - c) : 1;
      const multirow = parseMultirowCell(multicolumn ? [multicolumn.body] : cellLines);
      if (multirow) {
        const span = Math.min(multirow.span, rows.length - r);
        if (span >= 2) {
          multirowAt.set(`${r}:${c}`, { span, body: multirow.body });
          for (let k = 1; k < span; k += 1) covered[r + k].fill(true, c, c + across);
        }
      } else if (parseDiagboxCell(cellLines)) {
        diagRows.add(r);
      }
      c += across;
    }
  });
  const rowHeightEm = (rowIndex) => {
    const raw = Number(rowScales[rowIndex]);
    const hasRowScale = Number.isFinite(raw) && raw > 0;
    const rowScale = hasRowScale ? clampTableScale(raw) : 1.0;
    // 대각선 칸이 든 행은 높게 잡는다. 사람이 그 행의 높이를 정해 두었으면 그 값을 따른다.
    const diagFactor = diagRows.has(rowIndex) && !hasRowScale ? TABLE_DIAG_ROW_HEIGHT_FACTOR : 1.0;
    return (baseCellHeightEm * rowScale * diagFactor).toFixed(2);
  };
  const centerSpanningRows = (content, rowIndex, rowSpan, width) => {
    // 아래 행들까지 합친 높이의 가운데에 놓는다: 이 행의 가운데에서 (아래 행들 높이의 절반)만큼 내린다.
    //   크기 0 인 상자로 내려 찍으므로 이 행의 높이는 달라지지 않는다.
    let lowerEm = 0;
    for (let k = 1; k < rowSpan; k += 1) lowerEm += Number(rowHeightEm(rowIndex + k));
    const dropEm = (lowerEm / 2).toFixed(2);
    const rulePt = ((rowSpan - 1) * 0.2).toFixed(1);
    return `\\setbox0\\hbox{\\parbox[b]{${width}}{\\centering ${content}\\par}}`
      + `\\raisebox{\\dimexpr-${dropEm}em-${rulePt}pt-0.5\\ht0+0.5\\dp0\\relax}[0pt][0pt]{\\copy0}`;
  };
  // 행 r 과 r+1 사이의 가로선. 세로 병합 칸이 지나가는 열에는 긋지 않는다.
  const ruleBelowRow = (r) => {
    const below = covered[r + 1];
    if (!below || !below.some(Boolean)) return '\\hline';
    const runs = [];
    let from = -1;
    for (let c = 0; c <= maxCols; c += 1) {
      const open = c < maxCols && !below[c];
      if (open && from < 0) from = c;
      if (!open && from >= 0) {
        runs.push(`\\cline{${from + 1}-${c}}`);
        from = -1;
      }
    }
    return runs.join('');
  };
  // 칸의 글(줄들)을 찍을 수 있는 LaTeX 줄들로 바꾼다.
  //   raw tabular 의 \text{...} 안에 [문단] 을 넣는 경우가 많으므로 먼저 text wrapper 를 벗긴 뒤 마커 기준으로 나눈다.
  const renderCellLines = (lines) => lines
    .flatMap((l) => unwrapLatexTextCommandsForTextMode(l).split(PARAGRAPH_MARKER_RE))
    .map((l) => renderCellContent(l, equations))
    .filter((s) => s && s.trim());

  // 컬럼별 상대 가중치. meta.table_scales[...].columnScales 가 있으면 그것을,
  // 없거나 길이가 다르면 전부 1.0 (균등) 으로.
  const rawColScales = Array.isArray(tableScale?.columnScales)
    ? tableScale.columnScales
    : null;
  const colWeights = [];
  for (let i = 0; i < maxCols; i += 1) {
    // columnScales 길이가 실제 열 수와 정확히 같지 않아도 인덱스별로 최대한 반영하고,
    // 값이 없는 컬럼만 1.0(균등)으로 둔다. (예전엔 길이 불일치 시 전부 무시했음)
    const w = rawColScales && rawColScales.length > 0 && rawColScales[i] != null
      ? clampTableScale(rawColScales[i])
      : 1.0;
    colWeights.push(w);
  }
  const weightSum = colWeights.reduce((a, b) => a + b, 0) || maxCols;
  // 각 컬럼 폭 분수 (0~1). 모두 합하면 effWidthFrac.
  const colFracs = colWeights.map((w) => (w / weightSum) * effWidthFrac);

  // 컬럼 스펙은 `c` 유지 — 각 셀을 \parbox 로 고정 폭 감싸므로 실제 컬럼 폭은 \parbox 폭.
  const colSpec = '|' + Array(maxCols).fill('c|').join('');

  // 컬럼별 개별 폭 레지스터 이름 \tblcelwdA..\tblcelwdZ.
  const colWidthVar = (i) => `\\tblcelwd${String.fromCharCode(0x41 + i)}`;

  // 각 셀 내용을 "한 줄로 폈을 때"의 자연 폭을 측정하기 위한 수집 버킷.
  // 매니저앱에서 한 줄로 맞춰둔 표가 과제형의 좁은 폭에서 줄바꿈되며 깨지는 것을
  // 막기 위함: 컬럼을 자연 폭까지 넓힌 뒤(아래 measureLines) 표 전체를 \linewidth 로
  // 균일 축소(adjustbox)한다. → 줄바꿈 없이, 모든 셀 폰트 크기는 동일하게 유지된다.
  const cellMeasureByCol = Array.from({ length: maxCols }, () => []);

  const latexRows = rows.map((row, rowIndex) => {
    const cellHeightEm = rowHeightEm(rowIndex);
    const wrapVerticalPaddingEm = Math.max(
      0.15,
      (Number(cellHeightEm) - 1.15) / 2,
    ).toFixed(2);
    const singleRawCell = row.length === 1 && Array.isArray(row[0]) && row[0].length === 1
      ? String(row[0][0] || '').trim()
      : '';
    // Raw tabular headers such as \multicolumn{5}{|c|}{...} must be emitted
    // directly as alignment cells. Measuring or wrapping them in \parbox would
    // place \omit outside tabular alignment and fail with "Misplaced \omit".
    if (/^\\multicolumn\s*\{/.test(singleRawCell) && !parseMultirowCell([parseMulticolumnCell([singleRawCell])?.body || ''])) {
      return `${singleRawCell} \\\\`;
    }
    const cells = [];
    let sourceCellIndex = 0;
    let columnIndex = 0;
    while (columnIndex < maxCols) {
      const hasSourceCell = sourceCellIndex < row.length;
      const cellLines = hasSourceCell ? (row[sourceCellIndex] || ['']) : [''];
      const multicolumn = parseMulticolumnCell(cellLines);
      if (multicolumn) {
        // \multicolumn expands to TeX's alignment primitive \omit. It must stay
        // directly inside tabular: putting it in \parbox or \settowidth causes
        // "Misplaced \omit". Its body is deliberately excluded from per-column
        // natural-width measurement because it spans multiple width registers.
        const span = Math.min(multicolumn.span, maxCols - columnIndex);
        const vertical = parseMultirowCell([multicolumn.body]);
        let body = multicolumn.body;
        if (vertical) {
          const height = Math.min(vertical.span, rows.length - rowIndex);
          const widths = Array.from({ length: span }, (_, k) => colWidthVar(columnIndex + k));
          const width = `\\dimexpr${widths.join('+')}+${2 * (span - 1)}\\tabcolsep\\relax`;
          const label = renderCellLines([vertical.body]).join('\\par ');
          body = height > 1 ? centerSpanningRows(label, rowIndex, height, width) : label;
        }
        cells.push(`\\multicolumn{${span}}{${multicolumn.spec}}{${body}}`);
        sourceCellIndex += 1;
        columnIndex += span;
        continue;
      }
      // raw tabular 해체 경로에서는 셀이 이미 $...$ / \text{...} 로 감싸져 있을 수 있다.
      // struct 경로에서는 평문 셀이므로 smartTexLine 을 적용. 두 경로 모두 안전하도록
      // "이미 수식 구분자로 감싸진 셀은 smartTexLine 을 건너뛴다" 로직이 필요하지만
      // smartTexLine 은 이중 감싸기를 방어하므로 그대로 통과시켜도 동작함.
      const diag = parseDiagboxCell(cellLines);
      if (diag) {
        // 대각선으로 나뉜 머리 칸: 오른쪽 위와 왼쪽 아래에 글을 두고, 칸의 왼쪽 위 모서리에서 오른쪽 아래
        //   모서리까지 선을 긋는다. 칸은 글 칸(\parbox) 좌우에 \tabcolsep 만큼 더 넓다.
        const upperTex = renderCellLines([diag.upper]).join(' ');
        const lowerTex = renderCellLines([diag.lower]).join(' ');
        const width = colWidthVar(columnIndex);
        if (!autoWrap) {
          // 두 글이 서로 겹치지 않게 열 폭을 글보다 넉넉히 잡는다.
          cellMeasureByCol[columnIndex].push(`${upperTex}\\hspace{2em}`, `${lowerTex}\\hspace{2em}`);
        }
        const diagLine = '\\ifcsname tikzpicture\\endcsname'
          + `\\dimen0=\\dimexpr${width}+\\tabcolsep\\relax\\dimen2=${cellHeightEm}em\\relax`
          + '\\tikz[overlay]\\draw[line width=0.4pt] (-\\the\\tabcolsep,0pt) -- (\\the\\dimen0,-\\the\\dimen2);\\fi';
        cells.push(
          `\\parbox[c][${cellHeightEm}em][s]{${width}}{\\noindent\\smash{\\rlap{${diagLine}}}\\par\\nointerlineskip`
          + `\\vspace*{0.25em}\\raggedleft ${upperTex}\\par\\vfill\\raggedright ${lowerTex}\\par\\vspace*{0.25em}}`,
        );
        sourceCellIndex += 1;
        columnIndex += 1;
        continue;
      }
      // 세로 병합 칸은 내용만 꺼내 찍는다. 출력은 \par 로 이어 셀 안 줄바꿈을 만들고, 폭 측정은 아래에서 줄별로 한다.
      const multirow = parseMultirowCell(cellLines);
      const renderedCellLines = cellLines.length > 0
        ? renderCellLines(multirow ? [multirow.body] : cellLines)
        : [];
      const spanDown = multirow ? multirowAt.get(`${rowIndex}:${columnIndex}`) : null;
      let content = renderedCellLines.join('\\par ');
      if (spanDown && content) content = centerSpanningRows(content, rowIndex, spanDown.span, colWidthVar(columnIndex));
      // 세로·가로 정가운데 배치 (LaTeX 관용구):
      //   - \parbox[c][h][c]{w} : 외부 baseline c, 고정 높이 h, 내부 수직 정렬 c
      //   - \vspace*{\fill} 위아래 : 남는 세로 공간을 균등 분배 → 한 줄/여러 줄 모두 정확히 중앙
      //       (* 는 페이지 끝에서도 공간 흡수되지 않게 강제)
      //   - \centering : paragraph-level 가로 중앙 (content 가 길어 줄바꿈 돼도 중앙)
      //   - vphantom 사용 X : baseline 에 붙은 phantom 이 시각적 하향 쏠림 유발.
      if (!autoWrap && renderedCellLines.length > 0) {
        cellMeasureByCol[columnIndex].push(...renderedCellLines);
      }
      if (autoWrap) {
        // 고정 열 너비 안에서 TeX의 한글/공백 줄바꿈을 허용한다. 높이 인수를
        // 생략한 parbox는 내용 줄 수만큼 자연스럽게 늘어나며, 위아래 padding은
        // 기존 heightScale/rowScales를 최소 행 여백으로 계속 반영한다.
        cells.push(
          `\\parbox[c]{${colWidthVar(columnIndex)}}{\\vspace*{${wrapVerticalPaddingEm}em}\\centering ${content}\\par\\vspace*{${wrapVerticalPaddingEm}em}}`,
        );
      } else {
        cells.push(
          `\\parbox[c][${cellHeightEm}em][c]{${colWidthVar(columnIndex)}}{\\vspace*{\\fill}\\centering ${content}\\par\\vspace*{\\fill}}`,
        );
      }
      if (hasSourceCell) sourceCellIndex += 1;
      columnIndex += 1;
    }
    return cells.join(' & ') + ' \\\\';
  });

  // 컬럼 폭 레지스터 선언 + 할당.
  // 각 컬럼 폭 = (colFrac_i × \linewidth) - 좌우 tabcolsep - 1.2pt (보더/여백 보정).
  const lengthDefs = [];
  for (let i = 0; i < maxCols; i += 1) {
    const name = colWidthVar(i);
    lengthDefs.push(
      `\\setlength{${name}}{\\dimexpr ${colFracs[i].toFixed(6)}\\linewidth - ${(2 * tabColSepPt).toFixed(2)}pt - 1.2pt\\relax}`,
    );
  }

  // 셀 자연 폭 측정 → 컬럼이 내용보다 좁으면(=한 줄로 안 들어가 줄바꿈이 생길 폭이면)
  // 컬럼을 자연 폭까지 넓힌다. 측정은 표 폰트 크기에서 수행하고 \global 로 그룹 밖
  // 폭 레지스터에 반영한다. (폰트 크기는 건드리지 않으므로 모든 셀 글자 크기가 동일)
  // 넓힌 결과 표 전체가 \linewidth 를 넘으면 아래 adjustbox 가 균일 축소한다.
  const measureLines = [];
  if (cellMeasureByCol.some((arr) => arr.length > 0)) {
    measureLines.push(
      `{\\fontsize{${tableFontSizePt.toFixed(2)}pt}{${tableFontLeadPt}pt}\\selectfont%`,
    );
    for (let i = 0; i < maxCols; i += 1) {
      for (const cellTex of cellMeasureByCol[i]) {
        measureLines.push(
          `\\global\\settowidth{\\YggCellNat}{${cellTex}}\\ifdim\\YggCellNat>${colWidthVar(i)}\\relax\\global\\setlength{${colWidthVar(i)}}{\\dimexpr\\YggCellNat+0.5em\\relax}\\fi%`,
        );
      }
    }
    measureLines.push('}');
  }

  // 표 전체를 \linewidth 안으로 균일 비율 축소(폭 초과 시에만)하는 안전망.
  // adjustbox 의 max width 는 자연폭이 \linewidth 보다 클 때만 비례 축소하므로
  // 폭이 충분하면 그대로, 넘칠 때만 표 전체가 같은 비율로 작아진다.
  // → 어떤 경우에도 모든 셀의 글자 크기는 서로 동일하게 유지되고 오버플로우는 사라진다.
  const tableInner = [
    // max width 는 \linewidth 가 아니라 "현재 들여쓰기(\leftskip)를 뺀 실제 본문 가용폭"
    //   으로 잡는다. inline 문항번호 경로에서는 본문 전체에 \leftskip=1em 이 걸리므로
    //   1.0\linewidth 폭(=최대) 표가 그대로면 오른쪽으로 \leftskip 만큼 삐져나간다.
    //   \dimexpr 는 glue(\leftskip/\rightskip)를 자연폭(dimen)으로 강제 변환하므로 안전하다.
    '\\adjustbox{max width=\\dimexpr\\linewidth-\\leftskip-\\rightskip\\relax}{%',
    `{\\fontsize{${tableFontSizePt.toFixed(2)}pt}{${tableFontLeadPt}pt}\\selectfont\\setlength{\\tabcolsep}{${tabColSepPt.toFixed(2)}pt}\\renewcommand{\\arraystretch}{1}%`,
    '\\begin{tabular}{' + colSpec + '}',
    '\\hline',
    ...latexRows.flatMap((rowTex, r) => (r < latexRows.length - 1 ? [rowTex, ruleBelowRow(r)] : [rowTex]))
      .filter((line) => line !== ''),
    '\\hline',
    '\\end{tabular}}%',
    '}',
  ].join('\n');
  const position = normalizeTableLayoutPosition(tableLayout?.position);
  const anchor = normalizeTableLayoutAnchor(tableLayout?.anchor);
  const offsetXEm = clampTableOffsetEm(tableLayout?.offsetXEm);
  const align = position === 'inline-right' || anchor === 'right'
    ? 'right'
    : position === 'inline-left' || anchor === 'left'
      ? 'left'
      : 'center';
  const shiftedTable = offsetXEm === 0
    ? tableInner
    : `\\hspace*{${offsetXEm.toFixed(2)}em}${tableInner}`;
  const alignedTable = align === 'right'
    ? `\\hfill ${shiftedTable}`
    : align === 'left'
      ? `${shiftedTable}\\hfill\\null`
      : `\\hfill ${shiftedTable}\\hfill\\null`;
  return [
    ...lengthDefs,
    ...measureLines,
    renderOptions.omitOuterPar
      ? `\\noindent ${alignedTable}`
      : `\\par\\noindent ${alignedTable}\\par`,
  ].join('\n');
}

/** 글의 끝에서 아직 닫히지 않은 중괄호의 수(\{ \} 는 세지 않는다). */
function openBraceDepth(text) {
  let depth = 0;
  for (let i = 0; i < text.length; i += 1) {
    if (text[i] === '\\') {
      i += 1;
      continue;
    }
    if (text[i] === '{') depth += 1;
    else if (text[i] === '}') depth = Math.max(0, depth - 1);
  }
  return depth;
}

function unwrapLatexTextCommandsForTextMode(input) {
  const source = String(input || '');
  if (!source.includes('\\text{')) return source;
  let out = '';
  let cursor = 0;
  while (cursor < source.length) {
    const start = source.indexOf('\\text{', cursor);
    if (start < 0) {
      out += source.slice(cursor);
      break;
    }
    out += source.slice(cursor, start);
    let i = start + '\\text{'.length;
    let depth = 1;
    let content = '';
    while (i < source.length && depth > 0) {
      const ch = source[i];
      if (ch === '\\') {
        content += source.slice(i, Math.min(i + 2, source.length));
        i += 2;
        continue;
      }
      if (ch === '{') {
        depth += 1;
        content += ch;
        i += 1;
        continue;
      }
      if (ch === '}') {
        depth -= 1;
        if (depth > 0) content += ch;
        i += 1;
        continue;
      }
      content += ch;
      i += 1;
    }
    // Preserve a command boundary when math commands are followed by \text{...}.
    // Example: \text{A 지점}\sim\text{B 지점} -> A 지점\sim B 지점.
    // Without the inserted space, smartTexLine sees "\simB" as one undefined
    // control sequence during raw tabular rendering.
    // 영문자만 든 \text{P}, \text{AB} 는 "곧은 글자로 찍는 이름" 이다. 벗기면 수식 글자(기울임)로 찍혀
    // 본문의 \text{P}(…) 와 표 칸의 P(…) 가 다르게 나온다. 그대로 두면 smartTexLine 이 본문과 같이 찍는다.
    if (/^[A-Za-z]+$/.test(content)) {
      out += `\\text{${content}}`;
      cursor = i;
      continue;
    }
    // 수식의 인자 안(윗첨자·아래첨자·분수 등, 예: 50^{\text{이상}})에 든 \text{…} 는 벗기지 않는다.
    //   벗기면 50^{이상} 이 되어, 한글을 수식 밖으로 빼는 단계가 중괄호 한가운데에서 수식을 끊는다
    //   ("Missing } inserted").
    if (openBraceDepth(out) > 0) {
      out += `\\text{${content}}`;
      cursor = i;
      continue;
    }
    if (/\\[A-Za-z]+$/.test(out) && content) out += ' ';
    out += content;
    cursor = i;
  }
  return out;
}

// 셀 내용 1 줄을 렌더 가능한 LaTeX 텍스트로 변환.
// - 이미 $...$ 로 감싸진 경우: 그대로 둔다 (raw tabular 해체 경로).
// - \text{...} 는 math mode 전용 명령이므로 표 셀(text mode)에서는 풀어서 smartTexLine 에 맡긴다.
// - 그 외: smartTexLine 으로 한국어/수식 분리 처리.
function renderCellContent(line, equations) {
  const s = String(line || '').trim();
  if (!s) return '';
  // $...$ 로 시작해서 $...$ 로 끝나면서 내부에 $가 한 쌍만 있는 단순 수식 셀.
  if (/^\$[\s\S]*\$$/.test(s)) {
    // 안쪽에 중첩된 $가 있으면 이상한 셀 → 그대로 smartTexLine 에 맡긴다.
    const inner = s.slice(1, -1);
    if (!/\$/.test(inner)) {
      const math = inner.trim();
      return /^\\displaystyle(?![A-Za-z])/.test(math)
        ? `$${math}$`
        : `$\\displaystyle ${math}$`;
    }
  }
  // 그 외는 struct 경로처럼 smartTexLine.
  return smartTexLine(unwrapLatexTextCommandsForTextMode(s), equations);
}

// 표 스케일 값 정규화. 0.3 ~ 2.5 사이로 clamp. 비정상 값은 1.0.
// struct 표는 cellwd/cellht 에, raw 표는 \tabcolsep/\arraystretch 에 반영된다.
function clampTableScale(v) {
  const n = Number(v);
  if (!Number.isFinite(n) || n <= 0) return 1.0;
  return Math.max(0.3, Math.min(2.5, n));
}

function clampTableFontDeltaPt(v) {
  const n = Number(v);
  if (!Number.isFinite(n)) return 0;
  return Math.max(-4, Math.min(4, n));
}

function resolveTableFontSizePt(tableScale, stemSizePt = 11) {
  const base = Math.max(7, Math.min(36, Number(stemSizePt) || 11));
  const absolute = Number(tableScale?.fontSizePt ?? tableScale?.fontPt);
  if (Number.isFinite(absolute) && absolute > 0) {
    return Math.max(6, Math.min(36, absolute));
  }
  const delta = clampTableFontDeltaPt(
    tableScale?.fontSizeDeltaPt
      ?? tableScale?.fontDeltaPt
      ?? tableScale?.fontSizeOffsetPt
      ?? 0,
  );
  return Math.max(6, Math.min(36, base + delta));
}

function resolveTableTabColSepPt(tableScale) {
  const n = Number(
    tableScale?.tabColSepPt
      ?? tableScale?.tabcolsep
      ?? tableScale?.cellPaddingPt
      ?? 6,
  );
  if (!Number.isFinite(n) || n <= 0) return 6;
  return Math.max(0.5, Math.min(12, n));
}

// meta.table_scales 에서 특정 표(type: 'struct' | 'raw', index: 1-based)의
// 스케일 { widthScale, heightScale, fontSizeDeltaPt?, fontSizePt?, tabColSepPt?, columnScales? } 을 찾아 반환.
// 없으면 table_scale_default, 그것도 없으면 { widthScale: 1, heightScale: 1 }.
// columnScales 는 struct 표에서만 의미가 있고, 길이는 renderTableLatex 에서 maxCols 와 비교해 검증.
function resolveTableScale(question, type, index) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const scales = meta.table_scales && typeof meta.table_scales === 'object'
    ? meta.table_scales
    : {};
  const def = meta.table_scale_default && typeof meta.table_scale_default === 'object'
    ? meta.table_scale_default
    : null;
  // 탐색 우선순위:
  //   1) 타입별 키: struct:1 / raw:1
  //   2) 통합 키   : table:1 (struct+raw 를 하나로 세는 외부 네임스페이스 사용 케이스)
  const keys = [`${type}:${index}`];
  const lookup = (k) => (scales[k] && typeof scales[k] === 'object' ? scales[k] : null);

  const toColumnScales = (raw) => {
    if (!Array.isArray(raw)) return null;
    const out = [];
    for (const v of raw) {
      const n = Number(v);
      if (Number.isFinite(n) && n > 0) {
        out.push(clampTableScale(n));
      } else {
        out.push(1.0);
      }
    }
    return out.length ? out : null;
  };
  const toRowScales = (raw) => {
    if (!Array.isArray(raw)) return null;
    const out = [];
    for (const v of raw) {
      const n = Number(v);
      if (Number.isFinite(n) && n > 0) {
        out.push(clampTableScale(n));
      } else {
        out.push(1.0);
      }
    }
    return out.length ? out : null;
  };

  for (const k of keys) {
    const hit = lookup(k);
    if (hit) return {
      widthScale: clampTableScale(hit.widthScale ?? hit.w ?? 1),
      heightScale: clampTableScale(hit.heightScale ?? hit.h ?? 1),
      fontSizeDeltaPt: clampTableFontDeltaPt(
        hit.fontSizeDeltaPt ?? hit.fontDeltaPt ?? hit.fontSizeOffsetPt ?? 0,
      ),
      fontSizePt: Number.isFinite(Number(hit.fontSizePt ?? hit.fontPt))
        ? Number(hit.fontSizePt ?? hit.fontPt)
        : null,
      tabColSepPt: resolveTableTabColSepPt(hit),
      columnScales: toColumnScales(hit.columnScales ?? hit.cols ?? null),
      rowScales: toRowScales(hit.rowScales ?? hit.rows ?? null),
      widthMax: hit.widthMax === true,
      autoWrap: hit.autoWrap === true,
    };
  }
  if (def) return {
    widthScale: clampTableScale(def.widthScale ?? def.w ?? 1),
    heightScale: clampTableScale(def.heightScale ?? def.h ?? 1),
    fontSizeDeltaPt: clampTableFontDeltaPt(
      def.fontSizeDeltaPt ?? def.fontDeltaPt ?? def.fontSizeOffsetPt ?? 0,
    ),
    fontSizePt: Number.isFinite(Number(def.fontSizePt ?? def.fontPt))
      ? Number(def.fontSizePt ?? def.fontPt)
      : null,
    tabColSepPt: resolveTableTabColSepPt(def),
    columnScales: toColumnScales(def.columnScales ?? def.cols ?? null),
    rowScales: toRowScales(def.rowScales ?? def.rows ?? null),
    widthMax: def.widthMax === true,
    autoWrap: def.autoWrap === true,
  };
  return {
    widthScale: 1.0,
    heightScale: 1.0,
    fontSizeDeltaPt: 0,
    fontSizePt: null,
    tabColSepPt: 6,
    columnScales: null,
    rowScales: null,
    widthMax: false,
    autoWrap: false,
  };
}

// ── 표를 본문 끝부분 옆(오른쪽)에 두는 배치 (2026-11-24 사장님 결정) ──────────────────────────
// 수능·평가원 원본은 "…오른쪽 표준정규분포표를 이용하여 구한 것은?" 문항의 표를 본문 끝 몇 줄의 오른쪽에 둔다.
// 표 위치를 따로 저장하지 않은 문항에서 본문이 그렇게 적고 있으면: 본문 앞부분은 온 폭으로, 표 높이만큼의
// 끝부분은 왼쪽 칸에 넣고 표를 오른쪽 칸에 둔다. 저장된 위치(meta.table_layout)가 있으면 그 값이 먼저다.
// 교재 문항(source_type_code = market_book)은 교재 지면처럼 표를 본문 첫 줄 옆에서 시작한다.
// 기본으로 켜져 있다. 문제가 생기면 환경 변수 PB_XELATEX_AUTO_TABLE_SIDE=0 으로 끈다.
function autoTableSideEnabled() {
  return String(process.env.PB_XELATEX_AUTO_TABLE_SIDE || '').trim() !== '0';
}

const SIDE_TABLE_PHRASE_RE = /오른쪽\s*[가-힣]{0,10}(?<!좌)표(?=[를을은는의에와과로\s,.])/;

/** 본문에 raw 표가 하나뿐이고 "오른쪽 …표" 라고 적혀 있는가. "오른쪽 좌표" 는 표가 아니다. */
function stemSaysTableOnRight(stem) {
  const text = String(stem || '');
  if ((text.match(/\[표시작\]/g) || []).length !== 1) return false;
  if (/\[표행\]|\[표\]/.test(text)) return false;
  return SIDE_TABLE_PHRASE_RE.test(text);
}

/**
 * 표 옆 왼쪽 칸에 글 위의 조건 상자까지 넣을지(상자를 좁히고 표를 상자 위 선에서 시작한다).
 * 시험지는 옆 글이 표보다 뚜렷이 짧고 상자 내용이 짧을 때만 그렇게 짠다(2016학년도 수능 가형 18번).
 *   boxLines   상자 안의 줄들
 *   rowCount   표의 행 수
 *   tailLines  표 옆으로 가는 글의 어림 줄 수
 *   lineCount  (상자 줄) → 좁힌 상자 안에서의 어림 줄 수
 */
export function sideTableTakesBox(boxLines, rowCount, tailLines, lineCount) {
  const lines = (Array.isArray(boxLines) ? boxLines : []).map((l) => String(l ?? '')).filter((l) => l.trim() !== '');
  if (lines.length === 0) return false;
  // 글이 이미 표 높이에 가까우면 상자는 온 폭에 둔다.
  if (rowCount - tailLines < 2) return false;
  // 그림·표가 든 상자, 좁히면 줄이 넘어가 더 길어지는 상자는 좁히지 않는다.
  if (lines.some((l) => /\[\[|\[(?:그림|도형|도표|표)[^\]]*\]/.test(l))) return false;
  return lines.every((l) => lineCount(l) <= 1);
}

const SIDE_TABLE_ROW_EM = 2.2;
const SIDE_TABLE_LINE_EM = 1.8;
const SIDE_TABLE_MARKER_ONLY_RE = /^\s*(?:\[문단\]\s*)*$/;
// 왼쪽 칸은 좁아서 양쪽 맞춤을 하면 수식 앞 줄의 낱말 사이가 크게 벌어진다. 오른쪽 끝을 맞추지 않는다.
//   늘어날 수 있는 양을 3em 처럼 정해 두면 모자란 폭의 일부가 낱말·수식 사이로 나뉘어 들어가
//   "V(X)  =  4" 처럼 벌어진다. 남는 폭은 모두 줄 끝으로 보낸다.
const SIDE_TABLE_LEFT_SETUP = '\\rightskip=0pt plus 1fil\\relax ';

/**
 * 표 옆에 둘 본문 끝부분을 고른다. 줄 단위로, 그리고 줄 안에서는 문장 단위로 뒤에서부터 늘려 가며
 * 어림한 줄 수가 표 높이에 가장 가까운 자리에서 자른다. 본문이 표보다 짧으면 전체가 옆으로 간다(head 가 빈다).
 *   lines        본문 조각의 줄들
 *   rowCount     표의 행 수
 *   estimate     (줄들) → 왼쪽 칸 폭에서의 어림 줄 수
 *   fits         (본문 한 줄) → 그 줄의 수식이 왼쪽 칸 폭에 들어가는가. 안 주면 모두 들어간다고 본다.
 * 돌려주는 값: { head: 줄들, tail: 줄들, headFrom: 각 head 줄의 원래 줄 번호, tailFrom: 각 tail 줄의 원래 줄 번호 }
 * 고를 자리가 없으면 null.
 */
export function planSideTableCut(lines, rowCount, estimate, fits = () => true, prefer = 'end') {
  const src = (Array.isArray(lines) ? lines : []).map((l) => String(l ?? ''));
  let end = src.length;
  while (end > 0 && SIDE_TABLE_MARKER_ONLY_RE.test(src[end - 1])) end -= 1;
  if (end === 0 || rowCount <= 0) return null;
  const index = (from, to) => Array.from({ length: to - from }, (_, k) => from + k);
  // 끝부분이 짧은 것부터 차례로: 줄 k 안의 문장 경계에서 자르기 → 줄 k 앞에서 자르기.
  const options = [];
  for (let k = end - 1; k >= 0; k -= 1) {
    const line = src[k];
    if (!/^\s*\[수식제시\]/.test(line) && !SIDE_TABLE_MARKER_ONLY_RE.test(line)) {
      // 넓은 수식이 들어 옆 칸에 못 넣는 문장은 "…일 때," 같은 쉼표 뒤에서 한 번 더 나눈다. 시험지도 넓은 수식이
      //   든 앞 구절은 온 폭에 두고 그 뒤 구절부터 표 옆에 둔다(2026학년도 10월 교육청 확통 29번).
      const sentences = line.split(/(?<=[가-힣]\.\)?)\s+(?=\S)/)
        .flatMap((sentence) => (fits(sentence) ? [sentence] : sentence.split(/(?<=[가-힣],)\s+(?=\S)/)));
      for (let s = sentences.length - 1; s >= 1; s -= 1) {
        options.push({
          head: [...src.slice(0, k), sentences.slice(0, s).join(' ')],
          tail: [sentences.slice(s).join(' '), ...src.slice(k + 1, end)],
          headFrom: index(0, k + 1),
          tailFrom: index(k, end),
        });
      }
    }
    // k = 0 이면 본문 전체가 표 옆으로 간다(교재의 "오른쪽 표는 …" 처럼 글이 표보다 짧을 때).
    options.push({
      head: src.slice(0, k), tail: src.slice(k, end), headFrom: index(0, k), tailFrom: index(k, end),
    });
  }
  const target = (rowCount * SIDE_TABLE_ROW_EM) / SIDE_TABLE_LINE_EM;
  const tall = (tail) => tail.filter((l) => /^\s*\[수식제시\]/.test(l) && /\\d?frac/.test(l)).length * 0.7;
  let best = null;
  // prefer = 'top': 표를 본문 첫 줄 옆에서 시작한다(교재 지면 방식). 본문 전체가 왼쪽 칸에 들어갈 때만.
  const whole = options[options.length - 1];
  if (prefer === 'top' && whole && whole.tail.every((l) => fits(l))) return whole;
  for (const option of options) {
    if (option.tail.every((l) => SIDE_TABLE_MARKER_ONLY_RE.test(l))) continue;
    // 왼쪽 칸보다 넓은 수식은 줄이 바뀌지 않아 표와 겹친다. 그런 줄이 끝부분에 들어가는 자리는 고르지 않는다.
    if (option.tail.some((l) => !fits(l))) continue;
    const diff = Math.abs(estimate(option.tail) + tall(option.tail) - target);
    if (!best || diff < best.diff - 1e-9) best = { ...option, diff };
  }
  if (!best) return null;
  const { diff: _diff, ...plan } = best;
  return plan;
}

/** 옆에 두는 표의 폭(단 폭 대비). 열이 많아 옆에 둘 수 없으면 0. */
export function sideTableWidthFraction(rows, tableScale = null) {
  const cols = Math.max(0, ...(Array.isArray(rows) ? rows : []).map((r) => (Array.isArray(r) ? r.length : 0)));
  if (cols === 0 || cols > 5) return 0;
  const base = cols <= 2 ? 0.36 : cols === 3 ? 0.45 : 0.55;
  return Math.max(0.24, Math.min(0.58, base * clampTableScale(tableScale?.widthScale)));
}

/**
 * 본문 한 줄(제시 수식 줄 포함)의 수식이 왼쪽 칸(단 폭 × leftFrac)에 들어가는지 글자 수로 어림한다.
 * 글 줄은 한글과 쉼표 뒤에서 바뀐다고 보고, 그 사이의 조각(수식 덩어리)마다 길이를 본다. 제시 수식 줄은
 * 쉼표 뒤에서만, cases·행렬 같은 묶음(\begin{…})이 든 줄은 어디서도 바뀌지 않는다고 본다(한글은 두 글자 폭).
 * 2단 시험지의 좁은 단에서도 겹치지 않게 넉넉히 잡는다(2단 A4 와 카드에서 31글자 수식이 넘친 것을 보고 정한 값).
 */
export function sideLineFits(line, leftFrac) {
  const charsPerLine = Math.max(10, Math.round(34 * Math.max(0.25, Math.min(0.85, Number(leftFrac) || 0))));
  const text = String(line || '');
  const body = text.replace(/\[[가-힣]+\d*\]/g, ' ');
  const pieces = /\\begin\{/.test(text)
    ? [body]
    : /^\s*\[수식제시\]/.test(text) ? body.split(/,\s+/) : body.split(/[가-힣]+|,\s+/);
  const width = (piece) => Array.from(piece.replace(/\\[a-zA-Z]+/g, 'x').replace(/[{}\s]/g, ''))
    .reduce((sum, ch) => sum + (/[가-힣]/.test(ch) ? 2 : 1), 0);
  return pieces.every((piece) => width(piece) <= charsPerLine * 1.2);
}

function hasStoredTableLayout(question, type, index) {
  const items = question?.meta?.table_layout?.items;
  if (!Array.isArray(items)) return false;
  const key = `${type}:${index}`;
  return items.some((item) => item && typeof item === 'object'
    && String(item.tableKey ?? item.key ?? item.assetKey ?? '').trim() === key);
}

function resolveTableLayout(question, type, index) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const raw = meta.table_layout && typeof meta.table_layout === 'object'
    ? meta.table_layout
    : null;
  const items = Array.isArray(raw?.items) ? raw.items : [];
  const key = `${type}:${index}`;
  const match = items.find((item) => {
    if (!item || typeof item !== 'object') return false;
    const itemKey = String(item.tableKey ?? item.key ?? item.assetKey ?? '').trim();
    return itemKey === key;
  });
  if (!match) {
    return {
      position: 'below-stem',
      anchor: 'center',
      offsetXEm: 0,
    };
  }
  return {
    position: normalizeTableLayoutPosition(match.position),
    anchor: normalizeTableLayoutAnchor(match.anchor),
    offsetXEm: clampTableOffsetEm(match.offsetXEm ?? match.offsetX ?? 0),
  };
}

function normalizeTableLayoutPosition(value) {
  const s = String(value || '').trim().toLowerCase();
  return ['below-stem', 'inline-right', 'inline-left', 'between-stem-choices', 'above-choices'].includes(s)
    ? s
    : 'below-stem';
}

function normalizeTableLayoutAnchor(value) {
  const s = String(value || '').trim().toLowerCase();
  return ['center', 'left', 'right', 'top'].includes(s) ? s : 'center';
}

function clampTableOffsetEm(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) return 0;
  return Math.max(-8, Math.min(8, n));
}

/* ------------------------------------------------------------------ */
/*  Choices                                                            */
/* ------------------------------------------------------------------ */

const CIRCLED_DIGITS = ['①', '②', '③', '④', '⑤', '⑥', '⑦', '⑧', '⑨', '⑩'];

// 선택지 시각폭 측정 — HTML 엔진 `choice_block.js` 의 visualLength 와 동일한
//   전처리(LaTeX 토큰 스트리핑) 를 적용해 두 엔진의 레이아웃 결정 기준을 통일한다.
//
// 전처리 후 남은 "가시 글리프 근사 문자열" 에 대해 XeLaTeX 본 렌더 스케일에
//   맞춘 가중치(Hangul=2, Non-ASCII=1.5, ASCII=0.6) 로 합산한다.
//
//   - `\frac`/`\dfrac`/`\tfrac`/`\over` : 가로로 넓고 세로가 큰 분수 → "FRAC"
//   - `\sqrt` : 제곱근 기호 → "SQRT"
//   - `\times`/`\div`/`\le`/`\ge`/…     : 단일 연산자 기호 → "X"
//   - `\left`/`\right`/`\mathrm`/`\text{}` 류: 폭 기여 거의 없음 → 제거
//   - 기타 `\[a-zA-Z]+` 매크로         : 일반 기호 1개 → "S"
function visualLength(text) {
  const stripped = stripMarkers(text)
    .replace(/\\(?:times|div|cdot|pm|mp|le|ge|leq|geq|neq|approx|equiv|sim|lt|gt)\b/g, ' X ')
    .replace(/\\(?:frac|dfrac|tfrac|over)\b/g, ' FRAC ')
    .replace(/\\sqrt\b/g, ' SQRT ')
    .replace(/\\(?:left|right|mathrm|mathbf|mathit|text|operatorname|displaystyle|textstyle)\b/g, '')
    .replace(/\\[a-zA-Z]+/g, ' S ')
    .replace(/[{}$\\^_]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
  let len = 0;
  for (const ch of stripped) {
    const code = ch.codePointAt(0);
    if (code >= 0xAC00 && code <= 0xD7AF) len += 2;
    else if (code >= 0x3130 && code <= 0x318F) len += 2;
    else if (code > 0x7F) len += 1.5;
    else len += 0.6;
  }
  return Math.round(len);
}

// 레이아웃 결정 전에 equation placeholder 를 실제 LaTeX 로 펼친 뒤 측정한다.
//   choice.text 에는 DB 규약상 짧은 raw 토큰(예: "R1") 이 들어있을 수 있고,
//   실제 렌더는 smartTexLine → applyEquationLookup 으로 긴 수식으로 확장된다.
//   측정이 그 확장을 무시하면 row1 로 잘못 내려가 \makebox 에서 오버플로우가 발생한다.
//
// Tier 2 — 칼럼 폭 인지:
//   row1 cell = 0.2 × \linewidth. 1단에서는 \linewidth ≈ textwidth, 2단에서는 그 절반.
//   즉 2단 페이지에서는 같은 선택지라도 "보기 셀 대비 차지하는 비율" 이 2배.
//   임계값을 고정한 채 **측정 길이에 widthFactor(=layoutColumns) 를 곱해** 동일 폭 기준으로
//   정규화한다. 결과: 2단에서는 더 쉽게 row2/stack 으로 내려간다.
function chooseChoiceLayout(choices, equations, layoutColumns = 1) {
  if (choices.length !== 5) return 'stack';
  const lookup = buildEquationLookup(equations);
  const widthFactor = Math.max(1, Number(layoutColumns) || 1);
  const lengths = choices.map((c) => {
    const raw = typeof c === 'string' ? c : c?.text || c?.label || '';
    const expanded = applyEquationLookup(raw, lookup);
    return visualLength(expanded) * widthFactor;
  });
  const maxLen = Math.max(...lengths);
  if (maxLen > 18) return 'stack';
  if (maxLen > 8) return 'row2';
  return 'row1';
}

function isBlankChoiceQuestion(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  return meta.is_blank_choice_question === true || meta.choice_layout === 'blank_table';
}

function isImageChoiceQuestion(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const choices = Array.isArray(question?.choices) ? question.choices : [];
  return meta.is_image_choice_question === true
    || meta.choice_layout === 'image_table'
    || (
      choices.length === 5
      && choices.every((choice) => /^\s*\[(?:그림|도형|도표)\]\s*$/.test(String(choice?.text || '')))
    );
}

function isMixedImageChoiceQuestion(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  return meta.choice_layout === 'image_text_table' || meta.is_mixed_image_choice === true;
}

function stripImageChoiceFigureMarkers(stem) {
  return String(stem || '')
    .replace(FIGURE_MARKER_RE, '')
    .replace(/^\s*\[문단(?::[^\]]*)?\]\s*$/gm, '')
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{2,}/g, '\n')
    .trim();
}

function blankChoiceLabels(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const raw = Array.isArray(meta.blank_choice_labels) ? meta.blank_choice_labels : [];
  const configured = raw
    .map((label) => String(label || '').trim())
    .filter(Boolean);
  if (configured.length >= 2 && configured.length <= 4) return configured;
  const fallback = ['(가)', '(나)', '(다)'];
  return fallback.map((label, idx) => {
    const value = String(raw[idx] || '').trim();
    return value || label;
  });
}

function blankChoiceCells(text, columnCount) {
  const raw = String(text || '').trim();
  let parts = raw.split(/\s*,\s*/).map((v) => v.trim());
  if (parts.length > columnCount && columnCount > 1) {
    const trailing = parts.slice(-(columnCount - 1));
    const leading = parts.slice(0, parts.length - trailing.length).join(', ').trim();
    parts = [leading].concat(trailing);
  }
  // 추출 시 쉼표 구분자가 누락된 표형 보기 처리:
  //   "(ㄴ)(ㄱ)(ㄷ)" 또는 "(ㄴ) (ㄱ) (ㄷ)" 처럼 괄호 그룹이 열 개수만큼 연속하면
  //   쉼표 대신 괄호 그룹 단위로 분리한다. (쉼표가 정상이면 폴백을 타지 않음)
  if (parts.filter(Boolean).length < columnCount) {
    const groups = raw.match(/[(（][^()（）]*[)）]/g);
    if (groups && groups.length >= columnCount) {
      parts = groups.map((g) => g.trim());
    }
  }
  while (parts.length < columnCount) parts.push('');
  return parts.slice(0, columnCount);
}

function blankChoiceWidthScale(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const scales = meta.table_scales && typeof meta.table_scales === 'object'
    ? meta.table_scales
    : {};
  const raw = scales['blank_choice:1'] || meta.blank_choice_scale || null;
  const parsed = Number(raw?.widthScale ?? raw?.w ?? raw);
  return clampTableScale(Number.isFinite(parsed) ? parsed : 1.0);
}

function blankChoiceHeightScale(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const scales = meta.table_scales && typeof meta.table_scales === 'object'
    ? meta.table_scales
    : {};
  const raw = scales['blank_choice:1'] || null;
  const parsed = Number(raw?.heightScale ?? raw?.h ?? 1.0);
  return clampTableScale(Number.isFinite(parsed) ? parsed : 1.0);
}

function blankChoiceColumnScales(question, columnCount) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const scales = meta.table_scales && typeof meta.table_scales === 'object'
    ? meta.table_scales
    : {};
  const raw = scales['blank_choice:1'] || null;
  const values = Array.isArray(raw?.columnScales) ? raw.columnScales : [];
  return Array.from({ length: columnCount }, (_, idx) => {
    const parsed = Number(values[idx]);
    return clampTableScale(Number.isFinite(parsed) ? parsed : 1.0);
  });
}

function blankChoiceRowScales(question, rowCount) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const scales = meta.table_scales && typeof meta.table_scales === 'object'
    ? meta.table_scales
    : {};
  const raw = scales['blank_choice:1'] || null;
  const values = Array.isArray(raw?.rowScales) ? raw.rowScales : [];
  return Array.from({ length: rowCount }, (_, idx) => {
    const parsed = Number(values[idx]);
    return clampTableScale(Number.isFinite(parsed) ? parsed : 1.0);
  });
}

function renderBlankChoicesLatex(question, choices, equations, options = {}) {
  if (!Array.isArray(choices) || choices.length !== 5) return renderChoicesLatex(choices, equations, 1, options);
  const labels = blankChoiceLabels(question);
  const widthScale = blankChoiceWidthScale(question);
  const heightScale = blankChoiceHeightScale(question);
  const columnScales = blankChoiceColumnScales(question, labels.length);
  const rowScales = blankChoiceRowScales(question, choices.length);
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const blankChoiceFigurePaths = Array.isArray(options.figurePaths) ? options.figurePaths : [];
  let blankChoiceFigureIdx = Number.isInteger(options.figureOffset) && options.figureOffset > 0
    ? options.figureOffset
    : 0;
  const renderBlankChoiceCell = (cell, rowVisualScale = 1.0) => {
    const raw = String(cell || '').trim();
    if (/^\[(?:그림|도형|도표)\]$/.test(raw)) {
      const p = blankChoiceFigurePaths[blankChoiceFigureIdx];
      blankChoiceFigureIdx += 1;
      if (p) {
        const normalized = String(p).replace(/\\/g, '/');
        const rawHeight = Number(meta.blank_choice_image_height_em ?? meta.blank_choice_image_heightEm);
        const baseHeightEm = Number.isFinite(rawHeight) ? Math.max(2.0, Math.min(7.0, rawHeight)) : 4.2;
        const heightEm = Math.max(2.0, Math.min(9.0, baseHeightEm * Math.max(0.5, Math.min(2.0, rowVisualScale))));
        return `\\includegraphics[height=${heightEm.toFixed(2)}em,keepaspectratio]{${normalized}}`;
      }
    }
    return smartTexLine(cell, equations);
  };
  const hasCustomColumns = columnScales.some((v) => Math.abs(v - 1.0) > 0.001);
  const hasWidthScale = Math.abs(widthScale - 1.0) > 0.001;
  const shouldBoxCells = hasWidthScale || hasCustomColumns;
  // makebox 가 열 "너비" 를 책임지더라도, 열 사이 간격(tabcolsep)이 2pt 로 붙으면
  //   넓은 열들이 서로 달라붙어 "왼쪽으로 몰린" 것처럼 보인다. 너비 배율에 비례해
  //   간격도 함께 키워 열이 시각적으로 분리되도록 한다.
  const tabColSepPt = shouldBoxCells
    ? Math.max(6, 6 * widthScale).toFixed(2)
    : '6.00';
  // 표형 보기의 "가로"는 번호열을 제외한 데이터 열 전체에 균등하게 적용한다.
  // 개별 열 차이는 columnScales 로만 조절한다.
  const baseDataColumnEm = 5.8;
  // 데이터 열은 고정폭 + 가운데 정렬 컬럼(`>{\centering\arraybackslash}m{W}`)으로 그린다.
  //   과거 `c` + \makebox[W][c] 방식은 셀 내부에서 내용이 좌측으로 치우쳐 보이는 문제가
  //   있었으므로, 열 타입 자체가 가로/세로 중앙정렬을 보장하도록 바꾼다.
  //   열 폭은 기본 폭에서 시작해, 그 열의 칸(제목 포함) 중 가장 넓은 내용이 들어가도록 TeX 가 재서 넓힌다.
  //   (고정 폭만 쓰면 "△ABC∽△ACD" 같은 넓은 수식이 옆 칸으로 넘쳐 두 칸이 붙어 보인다.)
  //   넓히는 한도는 표가 한 단 폭을 넘지 않게 "남는 폭을 열 수로 나눈 값"이다(기본 폭이 더 크면 기본 폭).
  const colDimNames = ['\\YggBlankColA', '\\YggBlankColB', '\\YggBlankColC', '\\YggBlankColD'];
  const baseColWidths = labels.map((_, idx) => (baseDataColumnEm * widthScale * columnScales[idx]).toFixed(2));
  const dataColSpec = labels
    .map((_, idx) => `>{\\centering\\arraybackslash}m{${colDimNames[idx]}}`)
    .join('');
  // 제목에 수식(\overline{DC} 등)이 있으면 선지 칸과 같이 수식으로 조판한다.
  const headerCells = labels.map((label) => (
    /\\[A-Za-z]|\$/.test(label) ? smartTexLine(label, equations) : escapeLatexText(label)
  ));
  const header = [''].concat(headerCells).join(' & ');
  const columnCells = labels.map((_, idx) => [headerCells[idx]]);
  const rows = choices.map((choice, idx) => {
    const label = typeof choice === 'string'
      ? (CIRCLED_DIGITS[idx] || String(idx + 1))
      : (String(choice?.label || '').trim() || CIRCLED_DIGITS[idx] || String(idx + 1));
    const rawText = typeof choice === 'string' ? choice : choice?.text || '';
    const effectiveHeight = heightScale * rowScales[idx];
    const cells = blankChoiceCells(rawText, labels.length)
      .map((cell) => renderBlankChoiceCell(cell, effectiveHeight));
    cells.forEach((cell, colIdx) => columnCells[colIdx]?.push(cell));
    // 분수가 든 줄은 한 줄 높이를 넘는다. 보이지 않는 버팀대로 줄 높이를 늘려 위아래 줄의 분수와 닿지 않게 한다.
    const tallStrut = /\\[dt]?frac\b/.test(String(rawText)) ? '\\rule[-1.05em]{0pt}{2.8em}' : '';
    const rowTex = [`${label}${tallStrut}`].concat(cells).join(' & ');
    const extraEm = Math.max(0, (effectiveHeight - 1.0) * 1.8);
    return {
      tex: rowTex,
      gap: extraEm > 0.01 ? `[${extraEm.toFixed(2)}em]` : '',
    };
  });
  const usedDims = colDimNames.slice(0, labels.length);
  const sepTotalPt = (Number(tabColSepPt) * 2 * labels.length).toFixed(2);
  const measureLines = [
    '\\ifdefined\\YggBlankColMax\\else'
      + ['\\YggBlankColMax'].concat(colDimNames).map((n) => `\\csname newdimen\\endcsname${n}`).join('')
      + '\\csname newbox\\endcsname\\YggBlankMeasureBox\\fi%',
    `\\YggBlankColMax=\\dimexpr(\\linewidth-2em-${sepTotalPt}pt)/${labels.length}\\relax%`,
  ];
  usedDims.forEach((dim, idx) => {
    measureLines.push(`${dim}=${baseColWidths[idx]}em%`);
    for (const cell of columnCells[idx]) {
      if (!String(cell || '').trim()) continue;
      measureLines.push(
        `\\setbox\\YggBlankMeasureBox=\\hbox{${cell}}\\dimen0=\\dimexpr\\wd\\YggBlankMeasureBox+0.8em\\relax`
          + `\\ifdim\\dimen0>\\YggBlankColMax \\dimen0=\\YggBlankColMax\\fi`
          + `\\ifdim\\dimen0>${dim} ${dim}=\\dimen0\\fi%`,
      );
    }
  });
  return [
    `{${stretchWithFontTex('1.7', options.fontSizePt)}\\parskip=0pt\\lineskiplimit=0.4em\\lineskip=1.2em`,
    `\\setlength{\\tabcolsep}{${tabColSepPt}pt}`,
    ...measureLines,
    `\\noindent\\begin{tabular}{@{}l${dataColSpec}@{}}`,
    header + ' \\\\',
    rows.map((row) => `${row.tex} \\\\${row.gap}`).join('\n'),
    '\\end{tabular}\\par}',
  ].join('\n');
}

function renderChoicesLatex(choices, equations, layoutColumns = 1, options = {}) {
  if (!Array.isArray(choices) || choices.length === 0) return '';

  const rawChoiceText = (c) => (typeof c === 'string' ? c : c?.text || c?.label || '');
  const isCasesChoice = (c) => /\\begin\s*\{cases\}/.test(rawChoiceText(c));
  const renderItem = (c, idx) => {
    const text = rawChoiceText(c);
    const label = CIRCLED_DIGITS[idx] || String(idx + 1);
    const content = smartTexLine(text, equations);
    return `${label}\\enspace ${content}`;
  };

  // 본문(setstretch 1.7) 과 동일 줄 간격을 사용해 분수/위첨자 포함 줄의
  // 베이스라인 간격이 두 영역에서 동일하게 맞추도록 한다.
  // lineskip / lineskiplimit 을 em 기반으로 → 폰트 크기에 비례해 분수 포함 줄의 여유 간격도 스케일.
  const CHOICE_STRETCH = `${stretchWithFontTex('1.7', options.fontSizePt)}\\parskip=0pt\\lineskiplimit=0.4em\\lineskip=1.2em`;

  if (choices.length === 5) {
    const cells = choices.map((c, i) => renderItem(c, i));
    const softFitCases = choices.map((c) => isCasesChoice(c));
    const row1W = '\\dimexpr0.2\\linewidth-0.2em\\relax';
    const row2W = '\\dimexpr0.3333\\linewidth-0.3333em\\relax';
    const row3W = '\\dimexpr0.5\\linewidth-0.5em\\relax';
    // `cases` 선지는 TeX 상 하나의 큰 박스로 측정되어 2+2+1 한 칸을 아주 조금 넘어도
    //   전체가 세로 5줄로 떨어진다. 3줄 폭을 "조금" 넘는 cases 만 3줄 배치로 유지하고,
    //   실제 출력 시 해당 셀 내부에서만 max width 로 미세 축소한다.
    const row3SoftMaxW = '\\dimexpr0.62\\linewidth\\relax';
    const row3Cell = (cell, idx) => (softFitCases[idx]
      ? `\\adjustbox{max width=${row3W}}{${cell}}`
      : cell);
    const measureCells = cells.flatMap((cell, idx) => [
      `\\sbox{\\YggChoiceMeasureBox}{${cell}}%`,
      `\\ifdim\\wd\\YggChoiceMeasureBox>${row1W} \\ifnum\\YggChoiceLayout<2 \\YggChoiceLayout=2 \\fi\\fi%`,
      `\\ifdim\\wd\\YggChoiceMeasureBox>${row2W} \\ifnum\\YggChoiceLayout<3 \\YggChoiceLayout=3 \\fi\\fi%`,
      softFitCases[idx]
        ? `\\ifdim\\wd\\YggChoiceMeasureBox>${row3W} \\ifdim\\wd\\YggChoiceMeasureBox>${row3SoftMaxW} \\YggChoiceLayout=4 \\else \\ifnum\\YggChoiceLayout<3 \\YggChoiceLayout=3 \\fi\\fi\\fi%`
        : `\\ifdim\\wd\\YggChoiceMeasureBox>${row3W} \\YggChoiceLayout=4 \\fi%`,
    ]);
    const row1 = cells.map((cell) => `\\makebox[${row1W}][l]{${cell}}`).join('%\n');
    const row2Top = cells.slice(0, 3).map((cell) => `\\makebox[${row2W}][l]{${cell}}`).join('%\n');
    const row2Bot = cells.slice(3, 5).map((cell) => `\\makebox[${row2W}][l]{${cell}}`).join('%\n');
    // 3줄 레이아웃: 2 + 2 + 1 배치 (각 칸 0.5\linewidth).
    const row3a = cells.slice(0, 2).map((cell, i) => `\\makebox[${row3W}][l]{${row3Cell(cell, i)}}`).join('%\n');
    const row3b = cells.slice(2, 4).map((cell, i) => `\\makebox[${row3W}][l]{${row3Cell(cell, i + 2)}}`).join('%\n');
    const row3c = `\\makebox[${row3W}][l]{${row3Cell(cells[4], 4)}}`;
    const stack = choices.map((c, i) => {
      const text = rawChoiceText(c);
      const label = CIRCLED_DIGITS[i] || String(i + 1);
      const content = smartTexLine(text, equations);
      return `\\hangindent=1.5em\\hangafter=1\\noindent\\makebox[1.5em][l]{${label}}${content}`;
    }).join('\\par\n');

    return [
      '{' + CHOICE_STRETCH,
      '\\YggChoiceLayout=1',
      ...measureCells,
      '\\ifnum\\YggChoiceLayout=1',
      '  \\noindent%',
      `  ${row1}%`,
      '  \\par',
      '\\else\\ifnum\\YggChoiceLayout=2',
      '  \\noindent%',
      `  ${row2Top}%`,
      '  \\par\\noindent%',
      `  ${row2Bot}%`,
      '  \\par',
      '\\else\\ifnum\\YggChoiceLayout=3',
      '  \\noindent%',
      `  ${row3a}%`,
      '  \\par\\noindent%',
      `  ${row3b}%`,
      '  \\par\\noindent%',
      `  ${row3c}%`,
      '  \\par',
      '\\else',
      stack,
      '  \\par',
      '\\fi\\fi\\fi',
      '}',
    ].join('\n');
  }

  const items = choices.map((c, i) => {
    const text = typeof c === 'string' ? c : c?.text || c?.label || '';
    const label = CIRCLED_DIGITS[i] || String(i + 1);
    const content = smartTexLine(text, equations);
    return `\\hangindent=1.5em\\hangafter=1\\noindent\\makebox[1.5em][l]{${label}}${content}`;
  });
  return [
    '{' + CHOICE_STRETCH,
    items.join('\\par\n'),
    '\\par}',
  ].join('\n');
}

function choiceTextHasUnderline(choice) {
  const text = typeof choice === 'string' ? choice : choice?.text || '';
  return String(text || '').includes('[밑줄]');
}

function resolveRenderableChoices(question) {
  const choices = Array.isArray(question?.choices) ? question.choices : [];
  const objectiveChoices = Array.isArray(question?.objective_choices) ? question.objective_choices : [];
  if (
    objectiveChoices.length === choices.length
    && objectiveChoices.some(choiceTextHasUnderline)
    && !choices.some(choiceTextHasUnderline)
  ) {
    return objectiveChoices;
  }
  return choices;
}

/* ------------------------------------------------------------------ */
/*  Page geometry & fonts                                              */
/* ------------------------------------------------------------------ */

// 8절은 Konica 8K(270x390mm). b4paper 는 ISO B4(250x353mm)다.
function geometryPaperOption(paper) {
  const p = String(paper || 'B4').trim().toUpperCase();
  if (p === 'A4') return 'a4paper';
  if (p === 'A3') return 'a3paper';
  if (p === '8절' || p === '8K') return 'paperwidth=270mm,paperheight=390mm';
  return 'b4paper';
}

function paperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  // 좌/우 여백은 사용자 요청으로 30% 축소 (20mm * 0.7 = 14mm).
  // 상단 여백(top) :
  //   - 기본 20mm → 초기 28mm 확장(가로선 위 영역 ~50% 증가) → 추가 +5pt 조정(사용자 요청 2차).
  //   - 최종 84.4pt ≈ 29.76mm. 일반 페이지 body top 과 가로선(=body top - 14pt) 이 함께 +5pt 하향.
  //   - 제목 페이지는 overlay 의 VRuleStartY offset(28pt → 13pt) + 콘텐츠 앞 `\vspace*{-15pt}` 삽입으로
  //     **-10pt** 순 이동(본 geometry 증가분 +5pt 를 상쇄하고도 -10pt 추가로 올라감).
  //   - 하단 여백(bottom)은 20mm 유지 → \mockLayBotY / 세로선 끝 / 페이지박스 위치 **불변**.
  // 일반페이지 헤더/디바이더 간격 조정:
  //   - top 을 34mm → 32.06mm 로 줄여 slot 시작점을 위로 이동
  //   - headsep 을 25pt → 19.5pt 로 줄여 페이지라벨과 가로선 간격을 약 절반 수준으로 축소
  //   - (사용자 요청 17차) top 을 32.06mm → 29.95mm 로 추가 6pt 축소. 헤더/본문/디바이더가
  //     통째로 6pt 위로 이동한다. 페이지번호는 뒤쪽에서 `\raisebox` 값을 6pt 줄여(9.37→3.37)
  //     절대 위치를 고정. 홀수형/수학영역은 보정 없이 6pt 상승.
  // headheight 54pt : 페이지번호/홀수형 박스를 \raisebox 로 올릴 공간 확보.
  const vmargins = 'top=29.95mm,bottom=20mm,headheight=54pt,headsep=19.5pt';
  return `${geometryPaperOption(p)},hmargin=14mm,${vmargins}`;
}

function assignmentPaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const vmargins = 'top=26.5mm,bottom=20mm,headheight=54pt,headsep=17pt';
  return `${geometryPaperOption(p)},hmargin=11.34mm,${vmargins}`;
}

function gyeongsinPaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  // 좌우 여백은 모의고사형(hmargin=14mm)을 그대로 따르고, 상하 여백은 원본보다 좁게 잡아
  // 문제 본문 가용 높이를 넉넉하게 확보한다.
  const vmargins = 'top=18.5mm,bottom=21.5mm,headheight=12pt,headsep=8pt';
  return `${geometryPaperOption(p)},hmargin=14mm,${vmargins}`;
}

function neunginPaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  // 능인중 문제 페이지는 모든 쪽에 상단 과목명·학년 박스와 가로선이 들어가므로
  // 상단 여백을 35mm(≈99pt)로 확보하고 하단은 22.5mm(≈64pt)로 잡는다.
  const vmargins = 'top=35mm,bottom=22.5mm,headheight=12pt,headsep=8pt';
  return `${geometryPaperOption(p)},hmargin=14mm,${vmargins}`;
}

function daeryunPaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  // 대륜중 일반 문제 페이지(2쪽~): 우상단 큰 쪽 번호와 상단 가로선 아래 본문 시작.
  const vmargins = 'top=29mm,bottom=22mm,headheight=12pt,headsep=8pt';
  return `${geometryPaperOption(p)},hmargin=14mm,${vmargins}`;
}

function daeryunTitlePaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const paperOpt = geometryPaperOption(p);
  // 대륜중 1쪽(제목 페이지): 상단 시험명 + 입체 과목 상자 + 좌측 교시/답안지형/과목코드/시험일시 아래 가로선.
  return `${paperOpt},hmargin=14mm,top=162pt,bottom=22mm,headheight=12pt,headsep=8pt`;
}

function dongdoPaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const vmargins = 'top=18.5mm,bottom=21.5mm,headheight=12pt,headsep=8pt';
  return `${geometryPaperOption(p)},hmargin=14mm,${vmargins}`;
}

function dongdoTitlePaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const paperOpt = geometryPaperOption(p);
  // 동도중 1쪽(제목 페이지): 일반 페이지 상단 테두리 높이에 맞춰 상단 헤더 박스(117.1pt) + 본문 여백(14pt) 확보.
  return `${paperOpt},hmargin=14mm,top=169.5pt,bottom=21.5mm,headheight=12pt,headsep=8pt`;
}

function soseonPaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const vmargins = 'top=18.5mm,bottom=21.5mm,headheight=12pt,headsep=8pt';
  return `${geometryPaperOption(p)},hmargin=14mm,${vmargins}`;
}

function soseonTitlePaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const paperOpt = geometryPaperOption(p);
  // 소선여중 첫 문제 페이지: 일반 페이지 상단 테두리 높이에 맞춰 상단 헤더 표(113.4pt) + 본문 여백(14pt) 확보.
  return `${paperOpt},hmargin=14mm,top=165.8pt,bottom=21.5mm,headheight=12pt,headsep=8pt`;
}

function oseongPaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const vmargins = 'top=18.5mm,bottom=21.5mm,headheight=12pt,headsep=8pt';
  return `${geometryPaperOption(p)},hmargin=14mm,${vmargins}`;
}

function oseongTitlePaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const paperOpt = geometryPaperOption(p);
  // 오성중 첫 문제 페이지: 상단 시험명 + 과목명/코드 알약 + 선택형/서답형 배점표 + 가로 구분선 + 본문 여백 확보.
  return `${paperOpt},hmargin=14mm,top=176pt,bottom=21.5mm,headheight=12pt,headsep=8pt`;
}

function jeonghwaPaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const vmargins = 'top=18.5mm,bottom=23.5mm,headheight=12pt,headsep=8pt';
  return `${geometryPaperOption(p)},hmargin=14mm,${vmargins}`;
}

function gyeongsinTitlePaperGeometry(paper) {
  const p = String(paper || 'B4').toUpperCase();
  const paperOpt = geometryPaperOption(p);
  // 테두리 상단은 일반 페이지(본문 상단 18.5mm - 14pt)와 같은 높이에 두고, 그 아래
  // 제목 칸(104.8pt)과 과목명·실시일자 칸(31.8pt), 본문 여백(14pt)을 원본 스캔 비율대로 확보한다.
  return `${paperOpt},hmargin=14mm,top=189.04pt,bottom=21.5mm,headheight=12pt,headsep=8pt`;
}

function fontSpecDirective(fontPath, fontFamily, fontBold) {
  if (fontPath) {
    const escapedPath = fontPath.replace(/\\/g, '/');
    return `\\setmainfont{${fontFamily}}[
  Path = ${escapedPath.replace(/[^/]+$/, '')},
  Extension = .${escapedPath.split('.').pop()},
  UprightFont = ${escapedPath.split('/').pop()},
  BoldFont = ${escapedPath.split('/').pop()},
  BoldFeatures = {FakeBold=1.5},
]`;
  }
  return `\\setmainfont{${fontFamily}}[
  BoldFont = ${fontBold || fontFamily + ' Bold'},
]`;
}

function hangulFontDirective(fontPath, fontFamily, fontBold) {
  if (fontPath) {
    const escapedPath = fontPath.replace(/\\/g, '/');
    return `\\setmainhangulfont{${fontFamily}}[
  Path = ${escapedPath.replace(/[^/]+$/, '')},
  Extension = .${escapedPath.split('.').pop()},
  UprightFont = ${escapedPath.split('/').pop()},
  BoldFont = ${escapedPath.split('/').pop()},
  BoldFeatures = {FakeBold=1.5},
]`;
  }
  return `\\setmainhangulfont{${fontFamily}}[
  BoldFont = ${fontBold || fontFamily + ' Bold'},
]`;
}

/* ------------------------------------------------------------------ */
/*  Preamble (document PDF)                                            */
/* ------------------------------------------------------------------ */

function buildPreamble({
  paper, fontFamily, fontBold, fontRegularPath, fontSize,
  subjectFontPath = '',
  subjectTitle, profile,
  hidePreviewHeader = false,
  geometryOverride = '',
  includeAcademyLogo = false,
  academyLogoPath = '',
  academyName = '',
  titlePageTopText = '',
  titlePageGoalText = '',
  pairAnchorSupport = false,
}) {
  const isAssignmentForGeometry = profile === 'assignment';
  const isGyeongsinForGeometry = profile === 'gyeongsin';
  const isNeunginForGeometry = profile === 'neungin';
  const isDaeryunForGeometry = profile === 'daeryun';
  const isDongdoForGeometry = profile === 'dongdo';
  const isSoseonForGeometry = profile === 'soseon';
  const isOseongForGeometry = profile === 'oseong';
  const isJeonghwaForGeometry = profile === 'jeonghwa';
  const isHwanggeumForGeometry = profile === 'hwanggeum';
  const geom = geometryOverride || (isAssignmentForGeometry
    ? assignmentPaperGeometry(paper)
    : (isGyeongsinForGeometry
        ? gyeongsinPaperGeometry(paper)
        : (isNeunginForGeometry
            ? neunginPaperGeometry(paper)
            : (isDaeryunForGeometry
                ? daeryunPaperGeometry(paper)
                : (isDongdoForGeometry
                    ? dongdoPaperGeometry(paper)
                    : (isSoseonForGeometry
                        ? soseonPaperGeometry(paper)
                        : (isOseongForGeometry
                            ? oseongPaperGeometry(paper)
                            : (isJeonghwaForGeometry
                                ? jeonghwaPaperGeometry(paper)
                                : (isHwanggeumForGeometry ? gyeongsinPaperGeometry(paper) : paperGeometry(paper))))))))));
  const mainFont = fontFamily || 'Malgun Gothic';
  const boldFont = fontBold || `${mainFont} Bold`;
  const size = fontSize || 11;
  const mainDirective = fontSpecDirective(fontRegularPath, mainFont, boldFont);
  const hangulDirective = hangulFontDirective(fontRegularPath, mainFont, boldFont);
  // 사용자 요청 7차: HTML/MathJax 엔진의 `YggSubject` 폰트(기본 AppleSDGothicNeoB.ttf)
  //   를 XeLaTeX 에도 `\YggSubject` 로 등록. subjectFontPath 가 빈 값이면
  //   noop 매크로로 선언 (폴백 = 메인 폰트).
  const resolvedSubjectFontPath = (() => {
    for (const candidate of [
      subjectFontPath,
      process.env.PB_PDF_FONT_SUBJECT_PATH,
      'C:\\Users\\harry\\Downloads\\apple산돌고딕네오2\\apple산돌고딕네오2\\AppleSDGothicNeoB.ttf',
    ]) {
      const safe = String(candidate || '').trim();
      if (safe && fs.existsSync(safe)) return safe;
    }
    return '';
  })();
  const subjectFontDirective = resolvedSubjectFontPath
    ? (() => {
      const normalized = resolvedSubjectFontPath.replace(/\\/g, '/');
      const fileName = normalized.split('/').pop();
      const dir = normalized.replace(/[^/]+$/, '');
      const ext = fileName.includes('.') ? fileName.split('.').pop() : 'ttf';
      return `\\newfontfamily\\YggSubject{${fileName}}[\n`
        + `  Path = ${dir},\n`
        + `  Extension = .${ext},\n`
        + `  UprightFont = ${fileName},\n`
        + `  BoldFont = ${fileName},\n`
        + `]\n`
        + `\\newhangulfontfamily\\YggSubjectHangul{${fileName}}[\n`
        + `  Path = ${dir},\n`
        + `  Extension = .${ext},\n`
        + `  UprightFont = ${fileName},\n`
        + `  BoldFont = ${fileName},\n`
        + `]`;
    })()
    : '\\newcommand{\\YggSubject}{}\n\\newcommand{\\YggSubjectHangul}{}';
  // 제목페이지 부제/메인타이틀/큰 홀수형 박스는 HTML `.mock-first-subject`, `.mock-chip-type`
  // 와 같은 YggSubject 계열을 명시적으로 사용한다.
  const subjectDisplayFontDirective = resolvedSubjectFontPath
    ? (() => {
      const normalized = resolvedSubjectFontPath.replace(/\\/g, '/');
      const fileName = normalized.split('/').pop();
      const dir = normalized.replace(/[^/]+$/, '');
      const ext = fileName.includes('.') ? fileName.split('.').pop() : 'ttf';
      return `\\newfontfamily\\YggSubjectDisplay{${fileName}}[\n`
        + `  Path = ${dir},\n`
        + `  Extension = .${ext},\n`
        + `  UprightFont = ${fileName},\n`
        + `  BoldFont = ${fileName},\n`
        + `  BoldFeatures = {FakeBold=0.25},\n`
        + `]\n`
        + `\\newhangulfontfamily\\YggSubjectDisplayHangul{${fileName}}[\n`
        + `  Path = ${dir},\n`
        + `  Extension = .${ext},\n`
        + `  UprightFont = ${fileName},\n`
        + `  BoldFont = ${fileName},\n`
        + `  BoldFeatures = {FakeBold=0.25},\n`
        + `]`;
    })()
    : '\\newcommand{\\YggSubjectDisplay}{\\YggSubject}\n\\newcommand{\\YggSubjectDisplayHangul}{}';
  const topLabelFontDirective = '\\newfontfamily\\YggTopLabel{Malgun Gothic}[\n'
    + '  BoldFont = {Malgun Gothic Bold},\n'
    + ']';
  // 과제형 제목페이지 타이틀("수학 영역") 전용 Pretendard 폰트.
  //   레포의 폰트 루트(apps/yggdrasill/assets/fonts/...)는 fontRegularPath 가 가리키는
  //   디렉터리와 동일한 뿌리를 공유하므로, fontRegularPath 의 `.../fonts/` 세그먼트를
  //   `.../fonts/pretendard/Pretendard-Bold.otf` 로 치환해 안전하게 경로를 파생한다.
  //   파생 실패(빈 fontRegularPath 등) 시에는 기존 \YggSubjectDisplay 로 폴백 → 폰트
  //   변경이 적용되지 않을 뿐 레이아웃/렌더는 종전과 동일(롤백 안전).
  //   주의: kotex(xetexko) 에서 `\newfontfamily` 는 Latin 글리프 전용이라 한글 타이틀에는
  //   영향이 없다(한글은 main hangul 폰트로 라우팅). 따라서 한글까지 Pretendard 로 바꾸려면
  //   `\newhangulfontfamily` 로 한글 폰트 패밀리도 함께 등록해야 한다.
  const pretendardFontDirective = (() => {
    const base = String(fontRegularPath || '').replace(/\\/g, '/');
    const m = base.match(/^(.*\/fonts)\//);
    const fallbackDir = fileURLToPath(
      new URL('../../../../../apps/yggdrasill/assets/fonts/pretendard/', import.meta.url),
    ).replace(/\\/g, '/');
    const dir = m
      ? `${m[1]}/pretendard/`
      : (fs.existsSync(`${fallbackDir}Pretendard-Regular.otf`) ? fallbackDir : '');
    if (!dir) {
      return '\\newcommand{\\YggPretendard}{\\YggSubjectDisplay}\n'
        + '\\newcommand{\\YggPretendardHangul}{}\n'
        + '\\newcommand{\\YggPretendardRegular}{\\YggSubjectDisplay}\n'
        + '\\newcommand{\\YggPretendardRegularHangul}{}';
    }
    return `\\newfontfamily\\YggPretendard{Pretendard-Bold.otf}[\n`
      + `  Path = ${dir},\n`
      + `  UprightFont = Pretendard-Bold.otf,\n`
      + `  BoldFont = Pretendard-Bold.otf,\n`
      + `]\n`
      + `\\newhangulfontfamily\\YggPretendardHangul{Pretendard-Bold.otf}[\n`
      + `  Path = ${dir},\n`
      + `  UprightFont = Pretendard-Bold.otf,\n`
      + `  BoldFont = Pretendard-Bold.otf,\n`
      + `]\n`
      // 얇은(Regular) 두께 — 하단 학원명 등 가벼운 표기에 사용.
      + `\\newfontfamily\\YggPretendardRegular{Pretendard-Regular.otf}[\n`
      + `  Path = ${dir},\n`
      + `  UprightFont = Pretendard-Regular.otf,\n`
      + `  BoldFont = Pretendard-SemiBold.otf,\n`
      + `]\n`
      + `\\newhangulfontfamily\\YggPretendardRegularHangul{Pretendard-Regular.otf}[\n`
      + `  Path = ${dir},\n`
      + `  UprightFont = Pretendard-Regular.otf,\n`
      + `  BoldFont = Pretendard-SemiBold.otf,\n`
      + `]`;
  })();
  const isMockExamProfile = profile === 'mock' || profile === 'csat';
  const isAssignmentProfile = profile === 'assignment';
  const isGyeongsinProfile = profile === 'gyeongsin';
  const isNeunginProfile = profile === 'neungin';
  const isDaeryunProfile = profile === 'daeryun';
  const isDongdoProfile = profile === 'dongdo';
  const isSoseonProfile = profile === 'soseon';
  const isOseongProfile = profile === 'oseong';
  const isJeonghwaProfile = profile === 'jeonghwa';
  const isHwanggeumProfile = profile === 'hwanggeum';
  const isNaesinSchoolProfile = isGyeongsinProfile || isNeunginProfile || isDaeryunProfile || isDongdoProfile || isSoseonProfile || isOseongProfile || isJeonghwaProfile || isHwanggeumProfile;
  const isMock = isMockExamProfile || isAssignmentProfile || isNaesinSchoolProfile;
  // 모의고사형 표지는 본문 글꼴과 무관하게 함초롬바탕(HCR Batang)으로 그린다.
  const mockCoverFontDirective = (() => {
    const dir = MOCK_COVER_FONT_DIR;
    if (!isMockExamProfile || !fs.existsSync(`${dir}HCRBatang.ttf`)) return '\\newcommand{\\YggMockCover}{}';
    return '\\newfontfamily\\YggMockCoverLatin{HCRBatang.ttf}[\n'
      + `  Path = ${dir},\n`
      + '  UprightFont = HCRBatang.ttf,\n'
      + '  BoldFont = HCRBatang-Bold.ttf,\n'
      + ']\n'
      + '\\newhangulfontfamily\\YggMockCoverHangul{HCRBatang.ttf}[\n'
      + `  Path = ${dir},\n`
      + '  UprightFont = HCRBatang.ttf,\n'
      + '  BoldFont = HCRBatang-Bold.ttf,\n'
      + ']\n'
      + '\\newcommand{\\YggMockCover}{\\YggMockCoverLatin\\YggMockCoverHangul}';
  })();

  const lines = [];
  // 모의고사형은 일반 페이지 헤더가 짝수/홀수 페이지 레이아웃이 달라야 하므로 `twoside` 활성화.
  //   - 좌/우 여백은 hmargin=14mm 으로 대칭이라 twoside 전환이 시각적 여백에는 영향을 주지 않음.
  //   - fancyhdr `[LE,LO,RE,RO,CE,CO]` 구분이 활성화된다.
  const docClassOpts = isMock ? `${size}pt,twoside` : `${size}pt`;
  lines.push(`\\documentclass[${docClassOpts}]{article}`);
  lines.push(`\\usepackage[${geom}]{geometry}`);
  // geometry 의 \newgeometry / \restoregeometry 는 내부에서 \clearpage 를 호출한다.
  // 문항 페이지 루프가 이미 page break 를 제어하므로, 제목페이지 geometry 전환 시
  // 내부 \clearpage 만 억제해 빈 페이지가 끼지 않도록 한다.
  lines.push('\\newcommand{\\YggNewGeometryNoClear}[1]{\\let\\YggSavedClearpage\\clearpage\\let\\clearpage\\relax\\newgeometry{#1}\\let\\clearpage\\YggSavedClearpage}');
  lines.push('\\newcommand{\\YggRestoreGeometryNoClear}{\\let\\YggSavedClearpage\\clearpage\\let\\clearpage\\relax\\restoregeometry\\let\\clearpage\\YggSavedClearpage}');
  lines.push('\\usepackage{fontspec}');
  lines.push('\\usepackage{amsmath,amssymb}');
  lines.push('\\usepackage{cancel}');
  lines.push(...unicodeMathDelimiterLines());
  lines.push('\\setmathfont[version=bold,FakeBold=1.8]{Latin Modern Math}');
  lines.push(...koreanMatrixMacroLines());
  lines.push(...boxMathVisualCenterMacroLines());
  lines.push(...setBuilderMacroLines());
  lines.push(...labelColonMacroLines());
  lines.push(...visualCenterMacroLines());
  // 큰 수식이 포함된 인라인 행 위/아래 vskip(`\mtvisuallinetallpad`).
  //   - 정의 본문은 visualLineTallMathPadMacroLines() 참조.
  //   - 핵심: paragraph 안 *첫* 호출에서는 vskip 을 양쪽 모두 생략해 짝슬롯
  //     첫 줄 baseline 이 안 밀리도록 보호한다. 둘째+ 호출은 0.5em 양쪽 vskip.
  lines.push(...visualLineTallMathPadMacroLines());
  lines.push('\\usepackage{array}');
  lines.push('\\usepackage{kotex}');
  // 어절 중간에서 줄바꿈 금지: kotex 가 기본 설정한 ICU 한국어 줄바꿈 로케일을
  // 비워 공백(어절 경계)에서만 개행하도록 한다.
  lines.push('\\XeTeXlinebreaklocale ""');
  lines.push('\\XeTeXlinebreakskip=0pt plus 0pt minus 0pt');
  // 자간(띄어쓰기 포함)은 항상 균일. 줄 끝에 공간이 남으면 \raggedright 로
  // 좌측 정렬한 채 비워둔다 (양쪽 정렬로 인한 공백 스트레칭 방지).
  // 인라인 수식 내부에서 binary op(+,-,×,÷)/relation(=,<,>,≤,≥) 자리에서의
  // 자동 줄바꿈을 전면 차단 → \{h(t)-2\}h(t-k) 같은 표현이 - 에서 끊기지 않는다.
  lines.push('\\binoppenalty=10000');
  lines.push('\\relpenalty=10000');
  lines.push('\\tolerance=9999');
  lines.push('\\emergencystretch=0pt');
  lines.push('\\usepackage{graphicx}');
  lines.push('\\usepackage{wrapfig}');
  // adjustbox: \includegraphics 에 'max width' 같은 확장 키 사용.
  lines.push('\\usepackage[export]{adjustbox}');
  lines.push('\\usepackage[table]{xcolor}');
  lines.push('\\usepackage[normalem]{ulem}');
  lines.push('\\usepackage{enumitem}');
  lines.push('\\usepackage{multicol}');
  lines.push('\\usepackage{paracol}');
  lines.push('\\newlength{\\tblcellwd}');
  lines.push('\\newlength{\\tblcellht}');
  lines.push(...tableColumnLengthLines());
  lines.push('\\newsavebox{\\YggChoiceMeasureBox}');
  lines.push('\\newcount\\YggChoiceLayout');
  lines.push(...measuredWrapMacroLines());
  // \mtemptybox : 1:1 정사각형 빈칸 네모 (math/text 모두 안전). 원본의 짧은·넓은 네모를 모두 이 모양으로 통일한다.
  // 한 변 0.92em 은 렌더된 한글 글자 높이와 같아 보이는 크기다.
  // \ensuremath + \vcenter 로 수식축(math axis) 에 중앙이 오도록 → 인접 글자와 시각적 정렬.
  lines.push('\\newcommand{\\mtemptybox}{\\ensuremath{\\mathord{\\mkern2mu\\vcenter{\\hbox{\\setlength{\\fboxsep}{0pt}\\framebox[0.92em][c]{\\rule{0pt}{0.92em}}}}\\mkern2mu}}}');
  // \mtshapesquare : "사각형 ABCD" 의 도형 기호(□ABCD). 값을 채우는 빈칸(\mtemptybox)
  // 과 같은 정사각형이지만 대문자 높이에 맞춘 조금 작은 크기다.
  lines.push('\\newcommand{\\mtshapesquare}{\\ensuremath{\\mathord{\\mkern1mu\\vcenter{\\hbox{\\setlength{\\fboxsep}{0pt}\\framebox[0.88em][c]{\\rule{0pt}{0.88em}}}}\\mkern1mu}}}');
  // 지수 전용 빈칸: 정사각형이며 일반 빈칸보다 작다.
  lines.push('\\newcommand{\\mtexponentemptybox}{\\vcenter{\\hbox{\\scriptsize\\setlength{\\fboxsep}{0pt}\\framebox[0.72em][c]{\\rule{0pt}{0.72em}}}}}');
  lines.push('\\newcommand{\\mtsqrtpad}[1]{\\sqrt{\\vphantom{\\raisebox{0.10em}{$\\displaystyle #1$}}\\smash{\\lower0.16em\\hbox{$\\displaystyle #1$}}}\\mkern2mu}');
  lines.push('\\newcommand{\\mtparallel}{\\mathbin{\\smash{\\raisebox{0.06em}{$/\\mkern-2mu/$}}}}');
  // 독립세트 렌더러는 preview/batch 문서에서도 같은 번호 스타일 매크로를 사용한다.
  lines.push('\\providecommand{\\questionnumber}[1]{\\textbf{#1}}');
  lines.push('\\usepackage{fancyhdr}');
  lines.push('\\usepackage{setspace}');
  lines.push('\\usepackage[most]{tcolorbox}');
  // 모의고사형 페이지박스의 "/ 전체페이지" 표기에 \pageref{LastPage} 를 쓰기 위함.
  lines.push('\\usepackage{lastpage}');
  // 모의고사형 페이지박스(대각선 + 좌상/우하 숫자) 용 tikz.
  // tcolorbox 가 tikz 를 이미 적재하지만 명시적으로 추가해도 안전.
  lines.push('\\usepackage{tikz}');
  // 검은 동그라미 번호(❶–❿, 작도 순서 등)는 본문·수식 폰트에 글리프가 없어 빈칸으로 찍힌다.
  //   글자 자체를 "검은 원 + 흰 숫자" 그림으로 바꿔, 줄 머리든 문장 속이든 수식 안이든 같은 모양으로 찍는다.
  lines.push('\\usepackage{newunicodechar}');
  lines.push(
    '\\newcommand{\\YggNegCircled}[1]{\\mbox{\\tikz[baseline=(n.base)]'
      + '\\node[circle,fill=black,text=white,inner sep=0pt,minimum size=1em,font=\\bfseries\\scriptsize](n){#1};}}',
  );
  ['❶', '❷', '❸', '❹', '❺', '❻', '❼', '❽', '❾', '❿'].forEach((ch, i) => {
    lines.push(`\\newunicodechar{${ch}}{\\YggNegCircled{${i + 1}}}`);
  });
  // tikz overlay 를 모든 페이지 배경/전경에 자동 삽입하기 위한 훅.
  //   \AddToShipoutPictureFG : 페이지 본문 위(전경) 에 그림 — overlay 용도로 적합.
  //   모의고사형 절대좌표 레이아웃(상단 rule + 세로 단구분선 + 페이지박스) 에 사용.
  lines.push('\\usepackage{eso-pic}');
  // \AtBeginShipoutNext 훅 (eso-pic 이 이미 requires 로 불러오지만 명시적 로드로
  //   가용성 보장). 특정 페이지(제목페이지) 의 overlay 분기 플래그를
  //   shipout 타이밍에 세팅/리셋하는 데 사용.
  lines.push('\\usepackage{atbegshi}');
  if (pairAnchorSupport) {
    lines.push('\\usepackage{zref-savepos}');
    lines.push('\\newcommand{\\YggPairAnchor}[1]{\\zsavepos{#1}}');
    lines.push('\\newcommand{\\YggPairAnchorOffset}[1]{\\ifdim#1pt>0pt\\relax\\kern#1pt\\relax\\fi}');
  } else {
    lines.push('\\newcommand{\\YggPairAnchor}[1]{}');
    lines.push('\\newcommand{\\YggPairAnchorOffset}[1]{}');
  }
  lines.push('');
  lines.push(mainDirective);
  lines.push(hangulDirective);
  lines.push(subjectFontDirective);
  lines.push(subjectDisplayFontDirective);
  lines.push(topLabelFontDirective);
  lines.push(pretendardFontDirective);
  lines.push(mockCoverFontDirective);
  // ── 숫자를 한글(HG) charclass 로 국지 편입하는 래퍼 ──────────────────────
  //   배경: xetexko 는 유니코드 charclass (HG/CJ/Latin 등) 에 따라 font instance 를
  //     자동 분기한다. `\newfontfamily\YggTopLabel{Malgun Gothic}` 같은 선언이 있어도
  //     본문에서 ASCII 숫자를 만나면 Latin instance 로, 한글을 만나면 Hangul instance
  //     로 나눠 렌더되어 "같은 Malgun Gothic 이지만 한글-숫자 글리프 디자인 이질성"
  //     문제가 드러난다 (probe 로 instance #1 vs #2 직접 확인).
  //   해결: 숫자 0-9 의 charclass 를 HG 로 임시 편입하면 xetexko 가 숫자도 hangul
  //     instance 로 routing → 한글과 **동일 instance** 에서 렌더되어 시각 이질성 최소화.
  //   주의: `\XeTeXcharclass` 는 **글로벌** 할당이라 `\begingroup…\endgroup` 만으로는
  //     원복되지 않는다. 반드시 `\YggRestoreDigits` 를 명시 호출해 원복해야 본문 숫자가
  //     본문 Latin instance (KoPubWorldBatangPro 등) 로 돌아가 영향이 없다.
  //   적용 범위: 제 2 교시 박스 / 제목페이지 부제(2026…) / 라벨박스(5지선다형…) 등
  //     **헤더·라벨 블록에만** `\YggWithUnifiedDigits{…}` 로 감싸 적용. 본문은 미적용.
  lines.push('\\newcommand{\\YggUnifyDigits}{%');
  lines.push('  \\XeTeXcharclass`\\0=\\XeTeXcharclassHG \\XeTeXcharclass`\\1=\\XeTeXcharclassHG');
  lines.push('  \\XeTeXcharclass`\\2=\\XeTeXcharclassHG \\XeTeXcharclass`\\3=\\XeTeXcharclassHG');
  lines.push('  \\XeTeXcharclass`\\4=\\XeTeXcharclassHG \\XeTeXcharclass`\\5=\\XeTeXcharclassHG');
  lines.push('  \\XeTeXcharclass`\\6=\\XeTeXcharclassHG \\XeTeXcharclass`\\7=\\XeTeXcharclassHG');
  lines.push('  \\XeTeXcharclass`\\8=\\XeTeXcharclassHG \\XeTeXcharclass`\\9=\\XeTeXcharclassHG');
  lines.push('}');
  lines.push('\\newcommand{\\YggRestoreDigits}{%');
  lines.push('  \\XeTeXcharclass`\\0=0 \\XeTeXcharclass`\\1=0 \\XeTeXcharclass`\\2=0 \\XeTeXcharclass`\\3=0');
  lines.push('  \\XeTeXcharclass`\\4=0 \\XeTeXcharclass`\\5=0 \\XeTeXcharclass`\\6=0 \\XeTeXcharclass`\\7=0');
  lines.push('  \\XeTeXcharclass`\\8=0 \\XeTeXcharclass`\\9=0');
  lines.push('}');
  lines.push('\\newcommand{\\YggWithUnifiedDigits}[1]{%');
  lines.push('  \\begingroup\\YggUnifyDigits #1\\YggRestoreDigits\\endgroup');
  lines.push('}');
  lines.push('');

  // 학원 로고를 사용할 경우 \includegraphics 에 넘길 정규화된 경로.
  const logoEnabled = includeAcademyLogo && academyLogoPath;
  const logoPathTex = logoEnabled ? String(academyLogoPath).replace(/\\/g, '/') : '';
  // 오른쪽 헤더에 삽입할 로고 이미지 — height=1.4em 로 본문 줄 높이보다 살짝 큼.
  const logoHeadGraphic = logoEnabled
    ? `\\raisebox{-0.2em}{\\includegraphics[height=1.4em,keepaspectratio]{${logoPathTex}}}`
    : '';
  const assignmentHeaderLogoGraphic = '';
  const assignmentTitleLogoGraphic = logoEnabled
    ? `\\raisebox{\\dimexpr 1.29375\\mockTitleLead/2-\\height/2\\relax}[0pt][0pt]{\\includegraphics[height=4.332em,keepaspectratio]{${logoPathTex}}}`
    : '';
  const safeAcademyName = escapeLatexText(String(academyName || '').trim());
  const safeAssignmentFooterTitle = escapeLatexText(String(titlePageTopText || '').trim());

  // 일반/제목 페이지 공통으로 사용하는 헤더 스펙 (모의고사형에서만 의미 있음).
  //   - pageNumSpec : **28.6pt** bold 페이지번호.
  //     사용자 요청 10차: HTML/MathJax 렌더엔진의 `.mock-page-no` 는 body 의
  //     `YggMain` (KoPubWorldBatangPro Light = 본문 명조) 을 상속한다. → XeLaTeX 에서도
  //     `\YggSubject` (고딕) 이 아닌 기본 메인 폰트(동일 = KoPubWorld) 를 쓰도록 제거.
  //     크기도 22pt → **28.6pt (+30%)** 로 증가.
  //   - formBoxSpec : 일반 페이지용 12pt bold "홀수형" + fbox.
  //     (HTML `.mock-chip-type` 이 YggSubject 를 명시 지정하고 있음).
  //   이 두 값은 일반 페이지 `\pagestyle{fancy}` 와 제목 페이지 `mocktitle` 양쪽에서 동일 재사용.
  const pageNumSpec = '{\\fontsize{28.6pt}{34pt}\\selectfont\\bfseries\\thepage}';
  const assignmentPageNumSpec = '{\\fontsize{22.88pt}{27.5pt}\\selectfont\\bfseries\\thepage}';
  // 사용자 요청 20차: 비제목 페이지 홀수형 박스를 제목 페이지 스타일(titleFormBoxSpec)
  //   참조 tikz 스타일로 교체. 크기는 70% 로 축소.
  //     titleFormBoxSpec : line width=0.8pt, rounded corners=3.0pt, minimum height=35.2pt,
  //                       inner xsep=8.6pt, font=20.7pt, scalebox=0.95
  // 사용자 요청 21차: 높이만 추가 5% 증가 (min-height 24.6 → 25.83pt, rounded corners 2.1 → 2.205pt).
  //     폭/폰트/장평은 그대로 유지.
  const formBoxSpec = '{\\tikz[baseline=(box.center)]'
    + '\\node[draw=black,line width=0.56pt,line join=round,line cap=round,'
    + 'rounded corners=2.205pt,minimum height=25.83pt,inner xsep=6pt,inner ysep=0pt,outer sep=0pt] (box) '
    + '{{\\YggSubjectDisplay\\YggSubjectDisplayHangul\\fontsize{14.5pt}{14.5pt}\\selectfont\\bfseries'
    + '\\scalebox{0.95}[1]{홀수형}}};}';
  // 제목페이지 전용 큰 홀수형 박스. 스크린샷 기준으로 오른쪽에 별도로 배치되며,
  // 텍스트는 장평 95% + 박스 안 수직 중앙 정렬.
  const titleFormBoxSpec = '{\\tikz[baseline=(box.center)]'
    + '\\node[draw=black,line width=0.8pt,line join=round,line cap=round,'
    + 'rounded corners=3.0pt,minimum height=35.2pt,inner xsep=8.6pt,inner ysep=0pt,outer sep=0pt] (box) '
    + '{{\\YggSubjectDisplay\\YggSubjectDisplayHangul\\fontsize{20.7pt}{20.7pt}\\selectfont\\bfseries'
    + '\\scalebox{0.95}[1]{홀수형}}};}';
  // 사용자 요청 20차: 제2교시 박스 높이만 10% 증가 (위치 = box.center baseline 유지).
  //   minimum height: 26pt → 28.6pt, rounded corners: 13pt → 14.3pt (height/2 유지, pill).
  //   폰트/장평/raisebox 는 변경 없음 (위치 그대로).
  // 사용자 요청 22차: '제 2 교시' 의 숫자 '2' 가 한글과 다른 font instance (Malgun Gothic Latin)
  //   로 렌더되는 이질감을 제거하기 위해 박스 내부 텍스트를 `\YggWithUnifiedDigits` 로 감싼다.
  //   → 숫자도 한글 instance (MalgunGothic(1)) 에서 렌더. 래퍼는 지역 scope 에서만 charclass 를
  //     변경 후 즉시 원복하므로 본문 숫자에는 전혀 영향 없음.
  const titleSessionBoxSpec = '{\\tikz[baseline=(box.center)]'
    + '\\node[draw=black,line width=0.8pt,line join=round,line cap=round,'
    + 'rounded corners=14.3pt,minimum height=28.6pt,inner xsep=8pt,inner ysep=0pt,outer sep=0pt] (box) '
    + '{\\YggWithUnifiedDigits{{\\YggTopLabel\\fontsize{20pt}{20pt}\\selectfont\\scalebox{0.90}[1]{제\\,2\\,교시}}}};}';
  const titleRightHeaderSpec = '{'
    + `\\makebox[0pt][r]{\\raisebox{47.53pt}[0pt][0pt]{${pageNumSpec}}}`
    + `\\makebox[0pt][r]{\\raisebox{1.37pt}[0pt][0pt]{${titleFormBoxSpec}}}`
    + '}';
  const assignmentTitleRightHeaderSpec = '{}';
  const titleTopScale = isAssignmentProfile ? '1.0692' : '1.1';
  const titleMainScale = isAssignmentProfile ? '1.29375' : '1.452';
  // 과제목표 라벨: 제목페이지타이틀의 1/3 크기, 회색.
  const titleGoalScale = (parseFloat(titleMainScale) / 3).toFixed(5);

  if (hidePreviewHeader) {
    // 미리보기 헤더를 숨기는 경우에도 로고는 상단에 찍고자 fancy 를 쓰되 테두리 없음.
    if (logoEnabled) {
      lines.push('\\pagestyle{fancy}');
      lines.push('\\fancyhf{}');
      lines.push(`\\fancyhead[R]{${logoHeadGraphic}}`);
      lines.push('\\renewcommand{\\headrulewidth}{0pt}');
      lines.push('\\fancyfoot{}');
    } else {
      lines.push('\\pagestyle{empty}');
    }
  } else if (isMock && subjectTitle) {
    // 모의고사형 레이아웃: 상단 rule / 세로 단구분선 / 하단 페이지박스를
    //   \fancyhead/\fancyfoot 의 '본문 흐름 기반' 위치에 두면 페이지별 콘텐츠 양에
    //   따라 위치가 미세하게 흔들린다(특히 overfull/underfull \vbox 보정 시).
    //
    //   → 이 세 요소를 '절대 좌표' 에 고정한다:
    //     - header rule / column rule / pagebox : \AddToShipoutPictureFG + tikz overlay.
    //     - fancyhdr 는 '헤더 텍스트' (좌: 큰 페이지번호, 중앙: 수학 영역, 우: 홀수형 박스) 만 담당.
    //
    // 사용자 요청(3차) — 수능 시험지 스타일 헤더:
    //   - 짝수 페이지 : [L] 페이지번호(큰 글자), [C] "수학 영역", [R] [홀수형] 박스.
    //   - 홀수 페이지 : [L] [홀수형] 박스, [C] "수학 영역",     [R] 페이지번호(큰 글자).
    //   - documentclass 의 `twoside` 옵션과 함께 [LE,LO,CE,CO,RE,RO] 지시자 사용.
    // 사용자 요청 19차: 비제목 페이지 "수학 영역" 폰트를 페이지라벨(28.6pt) 의 80% 로 맞춤.
    //   28.6 × 0.8 = 22.88pt. lead 는 동일한 비율(1.2×) 유지 → 27.5pt.
    // 사용자 요청 23차: subjectTitle 에 숫자가 포함될 경우(예: "수학 1", "물리 2") 한글/숫자
    //   instance 분기가 일어나지 않도록 `\YggWithUnifiedDigits` 로 감싼다. 래퍼는 scope
    //   종료 시 charclass 를 원복하므로 본문에 영향 없음.
    const centerTitleSpec = '\\YggWithUnifiedDigits{{\\YggSubject\\YggSubjectHangul\\fontsize{22.88pt}{27.5pt}\\selectfont\\bfseries \\mockRunningTitle}}';
    lines.push('\\pagestyle{fancy}');
    lines.push('\\fancyhf{}');
    if (!isNaesinSchoolProfile) {
      lines.push(isAssignmentProfile
        ? `\\fancyhead[LE,RO]{\\raisebox{10.5pt}[0pt][0pt]{${assignmentPageNumSpec}}}`
        : `\\fancyhead[LE,RO]{\\raisebox{3.37pt}[0pt][0pt]{${pageNumSpec}}}`);
      lines.push(isAssignmentProfile
        ? `\\fancyhead[C]{\\raisebox{10.5pt}[0pt][0pt]{${centerTitleSpec}}}`
        : `\\fancyhead[C]{\\raisebox{3pt}[0pt][0pt]{${centerTitleSpec}}}`);
      lines.push(isAssignmentProfile
        ? `\\fancyhead[LO,RE]{${assignmentHeaderLogoGraphic}}`
        : `\\fancyhead[LO,RE]{\\raisebox{11pt}[0pt][0pt]{${formBoxSpec}}}`);
    }
    // header rule / footer pagebox 는 절대 좌표로 그리므로 fancyhdr 의 기본 rule 은 끈다.
    lines.push('\\renewcommand{\\headrulewidth}{0pt}');
    lines.push('\\renewcommand{\\footrulewidth}{0pt}');
    // \fancyfoot 는 비워둠 (페이지박스는 \AddToShipoutPictureFG 에서 그림).
  } else {
    lines.push('\\pagestyle{fancy}');
    lines.push('\\fancyhf{}');
    if (logoEnabled) {
      lines.push(`\\fancyhead[R]{${logoHeadGraphic}}`);
    }
    lines.push('\\renewcommand{\\headrulewidth}{0pt}');
    lines.push('\\fancyfoot[C]{\\thepage}');
  }

  // 모의고사 첫 페이지에 로고를 크게 띄우는 mockfirst 스타일 — titlepage 옆에 함께 배치되는
  // 경우를 대비해 별도 pagestyle 로 정의만 해둔다. 사용 여부는 본문에서 결정.
  if (logoEnabled) {
    lines.push('\\fancypagestyle{mockfirst}{%');
    lines.push('  \\fancyhf{}%');
    lines.push(`  \\fancyhead[R]{\\raisebox{-0.3em}{\\includegraphics[height=2.2em,keepaspectratio]{${logoPathTex}}}}%`);
    lines.push('  \\renewcommand{\\headrulewidth}{0pt}%');
    lines.push('  \\renewcommand{\\footrulewidth}{0pt}%');
    lines.push('  \\fancyfoot{}%');
    lines.push('}');
  }

  // 모의고사 '제목 페이지' 전용 스타일 (사용자 요청 7차):
  //   - 일반 페이지와 **동일한 좌우 헤더 요소** (페이지번호 / 홀수형박스) 를 상속.
  //   - 가운데 `[C]` 에 **부제(titleTop) + 큰 타이틀(title)** 을 parbox[b] 로 담는다.
  //     ┌ 부제 "2025 경신중 1학년 내신 기출"       (titleTop × 1.1)
  //     │ \\[11.7pt]                              (= X, 부제 ↔ 제목페이지타이틀 여백)
  //     └ 제목페이지타이틀 "수학 영역"             (title × 1.1, 큰 글씨)
  //     → parbox[b] 로 정렬 → 마지막 줄(수학영역) baseline 이 head box 바닥과 맞춰져
  //       fancyhdr [LE,RO] 페이지번호 baseline 과 일치.
  //   - headsep = 24pt 로 설정 (본문 쪽 newgeometry 에서) → head bottom 이 일반 페이지와
  //     같은 y(72.4pt) 에 오도록 함 → 페이지번호도 일반 페이지와 같은 위치.
  //   - overlay 가로선은 "수학영역 baseline + 여백(= X × 1.2)" 위치에 그려진다.
  //     (타이틀↔부제 여백) : (수학영역↔가로선 여백) = 1.0 : 1.2.
  //   - 사용자 요청 7차 : 수학영역 폰트 크기를 \mockTitleFontSize × 1.1 로 10% 증가.
  //   - 부제/타이틀 텍스트는 각 페이지 진입 시 `\gdef\mockTitlePageSubtitle{…}` /
  //     `\gdef\mockTitlePageMain{…}` 로 글로벌 매크로에 세팅해두므로 여기서 참조.
  //   - headheight 은 `\newgeometry` 로 제목페이지에서만 확장 (본문 쪽에서).
  if (isMock) {
    // 기본 매크로를 빈 값으로 선언해두기(제목페이지 아닌 경우 참조 오류 방지).
    lines.push('\\providecommand{\\mockTitlePageSubtitle}{}');
    lines.push('\\providecommand{\\mockTitlePageMain}{}');
    lines.push('\\providecommand{\\mockTitlePageSub}{}');
    lines.push(`\\providecommand{\\mockRunningTitle}{${escapeLatexText(subjectTitle || '수학 영역')}}`);
    // 과제형 전용: 제목페이지타이틀과 같은 줄 가운데에 표시되는 "과제목표" 텍스트.
    lines.push('\\providecommand{\\mockTitlePageGoal}{}');
    lines.push('\\providecommand{\\gyeongsinFooterText}{}');
    lines.push('\\providecommand{\\gyeongsinCopyrightSchool}{경신중학교}');
    lines.push('\\providecommand{\\neunginHeaderSubject}{수\\hspace{0.85em}학}');
    lines.push('\\providecommand{\\neunginHeaderGrade}{3학년}');
    lines.push('\\providecommand{\\neunginPageText}{1 / 1}');
    lines.push('\\providecommand{\\neunginFooterLogo}{}');
    lines.push('\\providecommand{\\daeryunHeaderTitle}{2026학년도 2학기 중간시험 2학년 문제지}');
    lines.push('\\providecommand{\\daeryunHeaderSubject}{수\\hspace{0.6em}학}');
    lines.push('\\providecommand{\\daeryunPeriodLabel}{제 2 교시}');
    lines.push('\\providecommand{\\daeryunSheetType}{답안지 D형}');
    lines.push('\\providecommand{\\daeryunSubjectCode}{04}');
    lines.push('\\providecommand{\\daeryunDateText}{9월 22일 화요일}');
    lines.push('\\providecommand{\\daeryunFooterLeft}{2026학년도 2학기 중간시험}');
    lines.push('\\providecommand{\\daeryunFooterRight}{대륜중학교 2학년 수학}');
    lines.push('\\providecommand{\\daeryunCurrentPage}{1}');
    lines.push('\\providecommand{\\daeryunTotalPages}{1}');
    lines.push('\\providecommand{\\daeryunTotalSheets}{1}');
    lines.push('\\providecommand{\\daeryunObjectiveCount}{12}');
    lines.push('\\providecommand{\\daeryunEssayCount}{4}');
    lines.push('\\providecommand{\\dongdoHeaderTitle}{2024학년도 수학과 제3학년 2학기 기말고사}');
    lines.push('\\providecommand{\\dongdoSubjectCode}{05}');
    lines.push('\\providecommand{\\dongdoTotalCount}{22}');
    lines.push('\\providecommand{\\dongdoObjectiveCount}{20}');
    lines.push('\\providecommand{\\dongdoEssayCount}{2}');
    lines.push('\\providecommand{\\dongdoTotalScore}{100점}');
    lines.push('\\providecommand{\\dongdoObjectiveScore}{80점}');
    lines.push('\\providecommand{\\dongdoEssayScore}{20점}');
    lines.push('\\providecommand{\\dongdoFooterLeft}{(동도중) 3학년 수학}');
    lines.push('\\providecommand{\\dongdoCurrentPage}{1}');
    lines.push('\\providecommand{\\dongdoTotalPages}{1}');
    lines.push('\\providecommand{\\dongdoTotalSheets}{1}');
    lines.push('\\providecommand{\\soseonHeaderExamTitle}{3학년 2학기 기말시험}');
    lines.push('\\providecommand{\\soseonHeaderDatePeriod}{2026년 10월 27일 3교시}');
    lines.push('\\providecommand{\\soseonHeaderSubject}{【\\ 수\\ 학\\ 】}');
    lines.push('\\providecommand{\\soseonSubjectCode}{04}');
    lines.push('\\providecommand{\\soseonObjectiveCount}{18}');
    lines.push('\\providecommand{\\soseonEssayCount}{4}');
    lines.push('\\providecommand{\\soseonTotalCount}{22}');
    lines.push('\\providecommand{\\soseonTotalPages}{5}');
    lines.push('\\providecommand{\\soseonFooterText}{(3학년 수학 교과 5쪽 중 1쪽)}');
    lines.push('\\providecommand{\\oseongHeaderExamTitle}{2026학년도 오성중학교 2학기 기말시험 문제지}');
    lines.push('\\providecommand{\\oseongHeaderSubject}{중3 수학}');
    lines.push('\\providecommand{\\oseongSubjectCode}{04}');
    lines.push('\\providecommand{\\oseongObjectiveBreakdownTex}{3점$\\times$3문항=\\phantom{0}9점\\\\4점$\\times$9문항=36점\\\\5점$\\times$4문항=20점}');
    lines.push('\\providecommand{\\oseongEssayCount}{4}');
    lines.push('\\providecommand{\\oseongEssayScore}{35점}');
    lines.push('\\providecommand{\\oseongFooterText}{중3-수학-1/4}');
    lines.push('\\providecommand{\\jeonghwaFooterLineOne}{정화중학교 2학년 수학 8 - 2}');
    lines.push('\\providecommand{\\jeonghwaFooterLineTwo}{- 이 문제지의 무단 복제를 금합니다. -}');
    lines.push('\\providecommand{\\hwanggeumFooterCenter}{5 - 2}');
    lines.push('\\providecommand{\\hwanggeumFooterRight}{3학년 수학과 황금중학교}');
    if (isNaesinSchoolProfile) {
      lines.push('\\newhangulfontfamily\\gyeongsinGothicHangul{Malgun Gothic}[BoldFont = {Malgun Gothic Bold}]');
      lines.push('\\newcommand{\\gyeongsinGothic}{\\YggTopLabel\\gyeongsinGothicHangul}');
    }
    if (isDaeryunProfile || isOseongProfile || isJeonghwaProfile || isHwanggeumProfile) {
      lines.push('\\newhangulfontfamily\\daeryunHeavyHangul{Malgun Gothic Bold}[BoldFont = {Malgun Gothic Bold}, FakeBold=1.4, BoldFeatures={FakeBold=1.4}]');
      lines.push('\\newcommand{\\jeonghwaBoldLt}{\\tikz[baseline=-0.8pt]\\draw[line width=1.35pt,line cap=round,line join=round] (5.0pt,6.2pt)--(0.4pt,3.1pt)--(5.0pt,0pt);}');
      lines.push('\\newcommand{\\jeonghwaBoldGt}{\\tikz[baseline=-0.8pt]\\draw[line width=1.35pt,line cap=round,line join=round] (0.4pt,6.2pt)--(5.0pt,3.1pt)--(0.4pt,0pt);}');
    }
    if (isHwanggeumProfile) {
      lines.push('\\newfontfamily\\hwanggeumLightBoldLatin{Malgun Gothic}[FakeBold=1.5]');
      lines.push('\\newhangulfontfamily\\hwanggeumLightBoldHangul{Malgun Gothic}[FakeBold=1.5]');
      lines.push('\\newcommand{\\hwanggeumLightBold}{\\hwanggeumLightBoldLatin\\hwanggeumLightBoldHangul}');
      lines.push('\\newcommand{\\hwanggeumBoldLt}{\\tikz[baseline=-0.8pt]\\draw[line width=0.95pt,line cap=round,line join=round] (5.0pt,6.2pt)--(0.4pt,3.1pt)--(5.0pt,0pt);}');
      lines.push('\\newcommand{\\hwanggeumBoldGt}{\\tikz[baseline=-0.8pt]\\draw[line width=0.95pt,line cap=round,line join=round] (0.4pt,6.2pt)--(5.0pt,3.1pt)--(0.4pt,0pt);}');
    }
    if (isDongdoProfile) {
      lines.push('\\newhangulfontfamily\\dongdoTitleHangul{Malgun Gothic}[FakeBold=0.4]');
    }
    lines.push('\\newif\\ifgyeongsinlastpage');
    lines.push('\\gyeongsinlastpagefalse');
    lines.push('\\newif\\ifjeonghwasublastcolleft');
    lines.push('\\jeonghwasublastcolleftfalse');
    lines.push('\\newif\\ifjeonghwasublastcolright');
    lines.push('\\jeonghwasublastcolrightfalse');
    lines.push('\\newif\\ifmockpagenotice');
    lines.push('\\mockpagenoticefalse');
    lines.push('\\newif\\ifmockpagenoticefull');
    lines.push('\\mockpagenoticefullfalse');
    lines.push('\\providecommand{\\mockPageNoticeEmphasis}{}');
    lines.push('\\newlength{\\gyeongsinColFrameW}');
    lines.push('\\fancypagestyle{mocktitle}{%');
    lines.push('  \\fancyhf{}%');
    if (!isNaesinSchoolProfile) {
      lines.push(`  \\fancyhead[LE]{\\raisebox{47.53pt}[0pt][0pt]{${pageNumSpec}}}%`);
      lines.push(isAssignmentProfile
        ? '  \\fancyhead[LO]{}%'
        : `  \\fancyhead[LO]{\\raisebox{13.1pt}[0pt][0pt]{${titleSessionBoxSpec}}}%`);
      lines.push(`  \\fancyhead[RO]{${isAssignmentProfile ? assignmentTitleRightHeaderSpec : titleRightHeaderSpec}}%`);
      lines.push('  \\fancyhead[C]{%');
      if (isAssignmentProfile) {
        lines.push('    \\rlap{\\makebox[\\textwidth][c]{%');
        lines.push('      \\ifx\\mockTitlePageGoal\\empty\\else%');
        lines.push(`      \\textcolor[gray]{0.55}{{\\fontsize{\\the\\dimexpr ${titleGoalScale}\\mockTitleFontSize\\relax}{\\the\\dimexpr ${titleGoalScale}\\mockTitleLead\\relax}`
          + '\\selectfont\\mockTitlePageGoal}}%');
        lines.push('      \\fi%');
        lines.push('    }}%');
        lines.push('    \\makebox[\\textwidth][l]{%');
        lines.push('      \\parbox[b]{\\dimexpr 0.64\\textwidth\\relax}{%');
        lines.push('        \\raggedright%');
      } else {
        lines.push('    \\parbox[b]{\\dimexpr 0.76\\textwidth\\relax}{%');
        lines.push('      \\centering%');
      }
      lines.push('      \\ifx\\mockTitlePageSubtitle\\empty\\else%');
      lines.push(`      \\YggWithUnifiedDigits{{\\YggTopLabel\\fontsize{\\the\\dimexpr ${titleTopScale}\\mockTitleTopFontSize\\relax}{\\the\\dimexpr ${titleTopScale}\\mockTitleTopLead\\relax}`
        + '\\selectfont\\mockTitlePageSubtitle}}\\\\[15.21pt]%');
      lines.push('      \\fi%');
      const titleMainFontMacro = isAssignmentProfile
        ? '\\YggPretendard\\YggPretendardHangul'
        : '\\YggSubjectDisplay\\YggSubjectDisplayHangul';
      const titleSubFontMacro = isAssignmentProfile
        ? '\\YggPretendardRegular\\YggPretendardRegularHangul'
        : '\\YggSubject\\YggSubjectHangul';
      lines.push(`      \\YggWithUnifiedDigits{{\\fontsize{\\the\\dimexpr ${titleMainScale}\\mockTitleFontSize\\relax}{\\the\\dimexpr ${titleMainScale}\\mockTitleLead\\relax}`
        + '\\selectfont\\bfseries\\spaceskip=0.4em\\xspaceskip=0.4em'
        + '\\vphantom{{\\YggSubjectDisplay\\mockTitlePageMain}}'
        + `\\smash{{${titleMainFontMacro}\\mockTitlePageMain}`
        + '\\ifx\\mockTitlePageSub\\empty\\else'
        + `{\\fontsize{\\the\\dimexpr 9\\dimexpr ${titleMainScale}\\mockTitleFontSize\\relax/10\\relax}{\\the\\dimexpr 9\\dimexpr ${titleMainScale}\\mockTitleLead\\relax/10\\relax}\\selectfont\\bfseries\\spaceskip=0.26em\\xspaceskip=0.26em ${titleSubFontMacro}\\mockTitlePageSub}`
        + '\\fi}}}%');
      lines.push(isAssignmentProfile ? '      }%' : '    }%');
      if (isAssignmentProfile) {
        if (logoEnabled) {
          lines.push(`      \\hfill ${assignmentTitleLogoGraphic}%`);
        }
        lines.push('    }%');
      }
      lines.push('  }%');
    }
    lines.push('  \\renewcommand{\\headrulewidth}{0pt}%');
    lines.push('  \\renewcommand{\\footrulewidth}{0pt}%');
    lines.push('  \\fancyfoot{}%');
    lines.push('}');
  }

  lines.push('');
  lines.push('\\setstretch{1.7}');
  // 폰트 크기에 비례해 스케일되도록 em 기반으로 지정 (분수 등 큰 수식 포함 줄의 간격도 폰트 크기에 비례).
  lines.push('\\lineskiplimit=0.4em');
  lines.push('\\lineskip=1.2em');
  lines.push('\\spaceskip=1.2\\fontdimen2\\font plus 1.2\\fontdimen3\\font minus 1.2\\fontdimen4\\font');
  lines.push('\\setlength{\\parindent}{0pt}');
  lines.push('\\setlength{\\parskip}{0.3em}');
  lines.push('\\setlength{\\columnsep}{1.5em}');
  // \columnseprule 는 multicol 용. 본 템플릿의 모의고사 2단은 좌/우 minipage 를
  // 나란히 배치하는 방식이며, 단구분선은 shipout overlay 에서 절대좌표로 그린다.

  if (isMock) {
    // 모의고사형 페이지박스: footer 중앙(=단구분선 바로 아래 세로축) 에 "현재 / 총" 페이지 표시.
    //
    // 크기: 폭 = \paperwidth * 4%  (B4 기본 시 약 10.3mm 세로, 지면 크기에 자동 적응).
    //       높이 = 폭 / 2  (가로:세로 = 2:1 유지).
    //       line width = 0.4pt (단구분선/박스 두께 통일).
    //
    // 레이아웃 (2번 스크린샷 "13 / 20" 형태):
    //   ┌──────────┐
    //   │ 13 ╱ 20 │   대각선(좌하→우상)이 숫자들의 가운데 영역을 가로지른다.
    //   └──────────┘  현재 페이지 숫자의 하단과 총 페이지 숫자의 상단이 대각선에
    //                살짝 걸치도록 좌표/크기를 잡음.
    //
    // 구현 메모:
    //   - \mockPageBoxW / \mockPageBoxH 는 아래 전역 \newlength 로 선언.
    //   - 텍스트 크기는 박스 높이에 비례(0.58×H)해서, 용지 크기가 달라도 자연스럽게 스케일링.
    //   - 기준선(baseline) 0 은 박스 하단 과 맞추어 footer 에 자연스럽게 얹힘.
    lines.push('\\newlength{\\mockPageBoxW}');
    lines.push('\\newlength{\\mockPageBoxH}');
    // 폭 = 용지 "긴 변" 의 4%  ( B4(257x364mm) 세로배치 기준 14.56mm ≈ 41pt ).
    //   - \paperwidth < \paperheight  → portrait: 긴 변은 \paperheight.
    //   - 그 외 (landscape 또는 정사각형)  → 긴 변은 \paperwidth.
    // 사용자 요청 21차 (재수정): 너비 10% 증가 + 높이 5% 감소.
    //   W = 0.04×긴변 × 1.10 = 0.044×긴변.
    //   H = 0.5×W × 0.95 / 1.10 × W (원본 대비) → new H/new W = 0.5 × 0.95 / 1.10 = 0.4318.
    //   즉 new H = 0.4318 × new W (= old H × 0.95 = 원본 대비 5% 감소).
    lines.push('\\AtBeginDocument{%');
    lines.push('  \\ifdim\\paperheight>\\paperwidth%');
    lines.push('    \\setlength{\\mockPageBoxW}{\\dimexpr0.044\\paperheight\\relax}%');
    lines.push('  \\else%');
    lines.push('    \\setlength{\\mockPageBoxW}{\\dimexpr0.044\\paperwidth\\relax}%');
    lines.push('  \\fi%');
    lines.push('  \\setlength{\\mockPageBoxH}{\\dimexpr0.4318\\mockPageBoxW\\relax}%');
    // 제목페이지 타이틀 폰트 크기: title = \paperwidth * 4%, titleTop = title * 55%.
    //   B4 가로 257mm 기준 ⇒ title ≈ 10.28mm ≈ 29.2pt, titleTop ≈ 16.1pt.
    //   행간(lead) 은 각각 글자 크기의 1.15배로 설정.
    lines.push('  \\setlength{\\mockTitleFontSize}{\\dimexpr0.04\\paperwidth\\relax}%');
    lines.push('  \\setlength{\\mockTitleLead}{\\dimexpr1.15\\mockTitleFontSize\\relax}%');
    lines.push('  \\setlength{\\mockTitleTopFontSize}{\\dimexpr0.55\\mockTitleFontSize\\relax}%');
    lines.push('  \\setlength{\\mockTitleTopLead}{\\dimexpr1.15\\mockTitleTopFontSize\\relax}%');
    // 페이지박스는 shipout overlay 에서 절대좌표로 그리므로 \footskip 은 기본값 유지.
    lines.push('}');
    lines.push('\\newcommand{\\mockPageBoxDraw}{%');
    lines.push('  \\begin{tikzpicture}[baseline=0pt]%');
    lines.push('    \\draw[line width=0.4pt] (0,0) rectangle (\\mockPageBoxW,\\mockPageBoxH);%');
    // 대각선: 좌하 → 우상 (= '/' 방향).
    lines.push('    \\draw[line width=0.4pt] (0,0) -- (\\mockPageBoxW,\\mockPageBoxH);%');
    // 글자 크기 / 행간: 박스 높이 기준 비율.
    lines.push('    \\pgfmathsetlengthmacro{\\mockPageBoxFont}{0.46*\\mockPageBoxH}%');
    lines.push('    \\pgfmathsetlengthmacro{\\mockPageBoxLead}{0.55*\\mockPageBoxH}%');
    lines.push('    \\node[anchor=center, inner sep=0pt] at (0.18\\mockPageBoxW,0.65\\mockPageBoxH)%');
    lines.push('      {\\fontsize{\\mockPageBoxFont}{\\mockPageBoxLead}\\selectfont\\thepage};%');
    lines.push('    \\node[anchor=center, inner sep=0pt] at (0.82\\mockPageBoxW,0.35\\mockPageBoxH)%');
    lines.push('      {\\fontsize{\\mockPageBoxFont}{\\mockPageBoxLead}\\selectfont\\pageref{LastPage}};%');
    lines.push('  \\end{tikzpicture}%');
    lines.push('}');

    // ── 절대좌표 레이아웃 오버레이 ────────────────────────────────────────
    //
    // 모든 페이지에 동일 좌표로 다음 세 요소를 그린다.
    //   1) 상단 header rule  : 본문 윗 경계 선 (가로선)
    //   2) 세로 단구분선     : 페이지 중앙, 본문 영역 전체 높이
    //   3) 페이지박스        : 세로 단구분선 바로 아래 중앙 (현재/총 페이지)
    //
    // 좌표계: TikZ `remember picture, overlay` + 기준점 `current page.north west`
    //   (페이지 왼쪽 위 모서리, x → 오른쪽, y → 아래로 음수).
    //
    // geometry 변수:
    //   본문 영역 상단 y  = -(1in + \voffset + \topmargin + \headheight + \headsep)
    //                     = - (상단 여백 + header)
    //   본문 영역 하단 y  = 상단 y - \textheight
    //   좌우 본문 x 시작 = 1in + \oddsidemargin (odd page 기준, even 도 대칭이면 동일)
    //   페이지 중앙 x    = 0.5\paperwidth (실제 시각적 중앙)
    // 절대좌표 레이아웃용 dimen 들 (계산은 \AtBeginDocument 하단에서 수행).
    lines.push('\\newlength{\\mockLayTopY}');
    lines.push('\\newlength{\\mockLayBotY}');
    lines.push('\\newlength{\\mockLayLeftX}');
    lines.push('\\newlength{\\mockLayRightX}');
    lines.push('\\newlength{\\mockLayCenterX}');
    lines.push('\\newlength{\\mockLayBoxX}');
    lines.push('\\newlength{\\mockLayBoxY}');

    lines.push('\\AddToShipoutPictureFG{%');
    // 빠른정답(또는 기타 overlay 비활성) 페이지는 overlay 초입에서 바로 탈출.
    //   → 상단 가로선, 세로 단구분선, 페이지박스가 모두 그려지지 않는다.
    //   \quickanswerpage 플래그는 기본 false, 빠른정답 페이지 콘텐츠에서 true 로 세팅.
    lines.push('  \\ifquickanswerpage\\else');
    lines.push('  % 페이지마다 다시 계산: \\textheight, \\topmargin 등은 geometry 로 고정이지만');
    lines.push('  % \\AtBeginDocument 시점엔 일부 값이 확정 안 될 수 있어 매 페이지 갱신.');
    // 본문 영역 상단 y (north-west 기준 음수). geometry 에서 "top margin from paper edge" =
    //   1in + \voffset + \topmargin + \headheight + \headsep.
    lines.push('  \\setlength{\\mockLayTopY}{-1in}%');
    lines.push('  \\addtolength{\\mockLayTopY}{-\\voffset}%');
    lines.push('  \\addtolength{\\mockLayTopY}{-\\topmargin}%');
    lines.push('  \\addtolength{\\mockLayTopY}{-\\headheight}%');
    lines.push('  \\addtolength{\\mockLayTopY}{-\\headsep}%');
    // 본문 영역 하단 y = 상단 y - \textheight.
    lines.push('  \\setlength{\\mockLayBotY}{\\mockLayTopY}%');
    lines.push('  \\addtolength{\\mockLayBotY}{-\\textheight}%');
    // 좌우 본문 가로 경계 x.
    lines.push('  \\setlength{\\mockLayLeftX}{1in}%');
    lines.push('  \\addtolength{\\mockLayLeftX}{\\oddsidemargin}%');
    lines.push('  \\setlength{\\mockLayRightX}{\\mockLayLeftX}%');
    lines.push('  \\addtolength{\\mockLayRightX}{\\textwidth}%');
    // 페이지 중앙 x.
    lines.push('  \\setlength{\\mockLayCenterX}{0.5\\paperwidth}%');
    // 페이지박스 좌하단.
    lines.push('  \\setlength{\\mockLayBoxX}{\\mockLayCenterX}%');
    lines.push('  \\addtolength{\\mockLayBoxX}{-0.5\\mockPageBoxW}%');
    lines.push('  \\setlength{\\mockLayBoxY}{\\mockLayBotY}%');
    lines.push('  \\addtolength{\\mockLayBoxY}{-4pt}%');
    lines.push('  \\addtolength{\\mockLayBoxY}{-\\mockPageBoxH}%');
    // 세로선 시작 y (제목페이지용). \mockLayTopY 는 위에서 이 overlay 안에 세팅됐고,
    //   \mockHeaderBoxHeight 는 제목페이지 콘텐츠가 shipout 에 포함될 때 이미 글로벌로 세팅됨.
    //   일반 페이지에서는 이 값이 사용되지 않으므로 값이 부정확해도 무방.
    // offset (사용자 요청 6차) :
    //   - 제목페이지의 타이틀/부제 블록이 fancyhdr `[C]` parbox[t] 에 담기며,
    //     구조는 [타이틀 "수학 영역"] → vskip 11.7pt (X) → [부제 "2025 …"] 순.
    //   - `headsep=14pt` 로 설정 → parbox top 이 head 영역 top 에 align.
    //     head 영역 top = body_top - headsep - headheight = body_top - 86pt.
    //     parbox[t]: 타이틀 baseline ≈ head 영역 top + ascent ≈ body_top - 86 + 22 = body_top - 64pt.
    //     부제 baseline = 타이틀 baseline + 11.7pt + (lead 차이 보정 ≈ 20pt)
    //                   ≈ body_top - 64 + 31.7 ≈ body_top - 32pt.
    //   - 사용자 요청 7차 :
    //       parbox[b] + `\\[11.7pt]` 로 head bottom (= 72.4pt, 일반 페이지와 동일) 에
    //       수학영역 baseline 이 align. 수학영역 폰트 = mockTitleFontSize × 1.1 ≈ 32pt,
    //       descender ≈ 3.5pt → 수학영역 bottom ≈ head bottom = 72.4pt.
    //       사용자 요구 (수학영역↔가로선 여백) = X × 1.2 ≈ 14pt
    //         → 가로선 y = 72.4 + 14 ≈ 86.4pt = body_top - 10pt.
    //     ⇒ `\mockLayVRuleStartY = \mockLayTopY + 10pt`.
    //   - 슬롯 첫 줄 ≈ body_top + \topskip (≈ body_top + 11pt) → 가로선 아래 ≈ 21pt 간격.
    //   - `\mockHeaderBoxHeight` = 0pt 유지 (본문에 headerBlock 을 찍지 않음).
    //   - 일반 페이지는 \mockLayRuleY 를 사용하므로 이 값은 무관.
    lines.push('  \\setlength{\\mockLayVRuleStartY}{\\mockLayTopY}%');
    lines.push('  \\addtolength{\\mockLayVRuleStartY}{-\\mockHeaderBoxHeight}%');
    // 제목페이지 디바이더 offset.
    //   과제형은 슬롯 자체를 위로 당기면 첫 페이지 본문이 다음 페이지로 밀릴 수 있어,
    //   슬롯 시작점 대신 디바이더 위치만 조정한다. TikZ north-west shift 좌표계 기준
    //   offset 을 낮추면 실제 디바이더가 아래로 내려가므로, 일반 페이지 gap 에 맞춘다.
    lines.push(isAssignmentProfile
      ? '  \\addtolength{\\mockLayVRuleStartY}{10.7pt}%'
      : '  \\addtolength{\\mockLayVRuleStartY}{14pt}%');

    lines.push('  \\begin{tikzpicture}[remember picture,overlay]%');
    if (isGyeongsinProfile) {
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameLeftX}{\\mockLayLeftX-14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameRightX}{\\mockLayRightX+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      // 본문 테두리 하단. 저작권 박스와 쪽 표기는 이 테두리 밖 아래에 따로 그린다.
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-2pt}%');
      lines.push('    \\ifmocktitlepage%');
      // 첫 문제 페이지: 테두리 상단(일반 페이지와 같은 높이) 아래 104.8pt 제목 칸 + 31.8pt 과목명·실시일자 칸.
      lines.push('      \\pgfmathsetlengthmacro{\\gyeongsinHeaderTopY}{\\mockLayVRuleStartY+136.6pt}%');
      lines.push('      \\pgfmathsetlengthmacro{\\gyeongsinHeaderMidY}{\\mockLayVRuleStartY+31.8pt}%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\gyeongsinHeaderTopY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\gyeongsinHeaderMidY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\gyeongsinHeaderMidY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleStartY)}]current page.north west);%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+48pt,\\gyeongsinHeaderMidY+52.4pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{26pt}{30pt}\\selectfont\\spaceskip=0.42em\\xspaceskip=0.42em \\mockTitlePageSubtitle}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+12.6pt,\\mockLayVRuleStartY+15.9pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12.5pt}{15pt}\\selectfont\\bfseries 과목명:\\ \\mockTitlePageMain}};%');
      lines.push('      \\node[anchor=east,inner sep=0pt] at ([shift={(\\gyeongsinFrameRightX-11.7pt,\\mockLayVRuleStartY+15.9pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12.5pt}{15pt}\\selectfont\\bfseries\\spaceskip=0.75em\\xspaceskip=0.75em \\mockTitlePageGoal}};%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\else%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayRuleY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\fi%');
      // 마지막 문제 페이지: 오른쪽 단 하단 안쪽에 회색 확인 사항 박스.
      lines.push('    \\ifgyeongsinlastpage%');
      lines.push('      \\pgfmathsetlengthmacro{\\gyeongsinCheckBotY}{\\mockLayVRuleEndY+14pt}%');
      lines.push('      \\pgfmathsetlengthmacro{\\gyeongsinCheckTopY}{\\mockLayVRuleEndY+69.6pt}%');
      lines.push('      \\filldraw[fill=black!14,draw=black,line width=0.6pt]%');
      lines.push('        ([shift={(\\mockLayCenterX+7pt,\\gyeongsinCheckBotY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX-12pt,\\gyeongsinCheckTopY)}]current page.north west);%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayCenterX+15pt,\\mockLayVRuleEndY+41.8pt)}]current page.north west)%');
      lines.push('        {\\parbox{\\dimexpr\\gyeongsinFrameRightX-\\mockLayCenterX-35pt\\relax}{\\setstretch{1}\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{11.5pt}{18.6pt}\\selectfont'
        + ' \\makebox[1.35em][l]{⊙}확인 사항\\\\'
        + '\\makebox[1.35em][l]{•}답안지의 해당란에 필요한 내용을 정확히 기입(표기)\\\\'
        + '\\hspace*{1.35em}했는지 확인하시오.}}};%');
      lines.push('      \\global\\gyeongsinlastpagefalse%');
      lines.push('    \\fi%');
      lines.push('    \\draw[line width=0.6pt]%');
      lines.push('      ([shift={(\\gyeongsinFrameLeftX+4pt,\\mockLayVRuleEndY-4.5pt)}]current page.north west) rectangle%');
      lines.push('      ([shift={(\\gyeongsinFrameRightX-4pt,\\mockLayVRuleEndY-21pt)}]current page.north west);%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-12.75pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{8.4pt}{10pt}\\selectfont 이 시험문제의 저작권은 \\gyeongsinCopyrightSchool 에 있습니다. 저작권법에 의해 보호받는 저작물이므로 전재와 복제는 금지되며, 이를 어길 시 저작권법에 의거 처벌될 수 있습니다.}};%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-37pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{13pt}{15pt}\\selectfont\\bfseries \\gyeongsinFooterText}};%');
    } else if (isNeunginProfile) {
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-2pt}%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayRuleY+24pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{24pt}{28pt}\\selectfont\\bfseries \\neunginHeaderSubject}};%');
      lines.push('    \\filldraw[fill=black!14,draw=black,line width=0.6pt,rounded corners=6.5pt]%');
      lines.push('      ([shift={(\\mockLayRightX-56pt,\\mockLayRuleY+8pt)}]current page.north west) rectangle%');
      lines.push('      ([shift={(\\mockLayRightX,\\mockLayRuleY+32pt)}]current page.north west);%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayRightX-28pt,\\mockLayRuleY+20pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12.5pt}{15pt}\\selectfont\\bfseries \\neunginHeaderGrade}};%');
      lines.push('    \\draw[line width=0.7pt]%');
      lines.push('      ([shift={(\\mockLayLeftX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('      ([shift={(\\mockLayRightX,\\mockLayRuleY)}]current page.north west);%');
      lines.push('    \\draw[line width=0.7pt]%');
      lines.push('      ([shift={(\\mockLayCenterX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('      ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\draw[line width=0.7pt]%');
      lines.push('      ([shift={(\\mockLayLeftX,\\mockLayVRuleEndY)}]current page.north west) --%');
      lines.push('      ([shift={(\\mockLayRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\ifgyeongsinlastpage%');
      lines.push('      \\pgfmathsetlengthmacro{\\neunginCheckBotY}{\\mockLayVRuleEndY+18pt}%');
      lines.push('      \\pgfmathsetlengthmacro{\\neunginCheckTopY}{\\neunginCheckBotY+39pt}%');
      lines.push('      \\filldraw[fill=white,draw=black,line width=0.6pt]%');
      lines.push('        ([shift={(\\mockLayCenterX+7pt,\\neunginCheckBotY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\mockLayRightX,\\neunginCheckTopY)}]current page.north west);%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayCenterX+17pt,\\neunginCheckBotY+19.5pt)}]current page.north west)%');
      lines.push('        {\\parbox{\\dimexpr\\mockLayRightX-\\mockLayCenterX-24pt\\relax}{\\setstretch{1}\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{11pt}{16.5pt}\\selectfont\\bfseries'
        + ' *\\ 답안지의 해당란에 필요한 내용을 정확히 기입(표기)했는지\\endgraf'
        + '\\hspace*{0.85em}확인하시오.\\endgraf}}};%');
      lines.push('      \\global\\gyeongsinlastpagefalse%');
      lines.push('    \\fi%');
      lines.push('    \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayLeftX,\\mockLayVRuleEndY-18pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{9.5pt}{12pt}\\selectfont 이 시험지의 무단 전재 또는 복제를 금합니다.}};%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-18pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{11pt}{13pt}\\selectfont\\bfseries \\neunginPageText}};%');
      lines.push('    \\node[anchor=east,inner sep=0pt] at ([shift={(\\mockLayRightX,\\mockLayVRuleEndY-18pt)}]current page.north west)%');
      lines.push('      {\\neunginFooterLogo\\ensuremath{\\vcenter{\\hbox{\\vbox to 17.6pt{\\hbox{\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12pt}{12pt}\\selectfont\\bfseries \\gyeongsinCopyrightSchool}}\\nointerlineskip\\vfill\\hbox{\\gyeongsinGothic\\fontsize{5.4pt}{5.4pt}\\selectfont\\bfseries \\raisebox{0pt}[\\height][0pt]{NEUNGIN MIDDLE SCHOOL}}}}}}};%');
    } else if (isDaeryunProfile) {
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-2pt}%');
      lines.push('    \\ifmocktitlepage%');
      lines.push('      \\pgfmathsetlengthmacro{\\daeryunRuleY}{\\mockLayTopY+14pt}%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\daeryunRuleY+112.5pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{19pt}{22pt}\\selectfont\\bfseries\\spaceskip=0.45em\\xspaceskip=0.45em \\daeryunHeaderTitle}};%');
      lines.push('      \\node[anchor=east,inner sep=0pt] at ([shift={(\\mockLayRightX-2pt,\\daeryunRuleY+114.2pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{20pt}{23pt}\\selectfont\\bfseries \\daeryunCurrentPage}};%');
      lines.push('      \\fill[black!45,rounded corners=9.5pt]%');
      lines.push('        ([shift={(\\mockLayCenterX-88.8pt,\\daeryunRuleY+48.6pt)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\mockLayCenterX+95.8pt,\\daeryunRuleY+89.8pt)}]current page.north west);%');
      lines.push('      \\filldraw[fill=white,draw=black,line width=0.95pt,rounded corners=9.5pt]%');
      lines.push('        ([shift={(\\mockLayCenterX-92.3pt,\\daeryunRuleY+52.1pt)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\mockLayCenterX+92.3pt,\\daeryunRuleY+93.3pt)}]current page.north west);%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\daeryunRuleY+72.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{30pt}{34pt}\\selectfont\\bfseries \\daeryunHeaderSubject}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayLeftX+69pt,\\daeryunRuleY+87.9pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{19pt}{22pt}\\selectfont\\bfseries \\daeryunPeriodLabel}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayLeftX+69.5pt,\\daeryunRuleY+57.8pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{17.5pt}{20pt}\\selectfont\\bfseries \\daeryunSheetType}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayLeftX+7.4pt,\\daeryunRuleY+21.2pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\YggTopLabel\\daeryunHeavyHangul\\fontsize{11.8pt}{12pt}\\selectfont \\vbox{\\baselineskip=13.8pt\\hbox{과목}\\hbox{코드}}}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayLeftX+46.7pt,\\daeryunRuleY+20.6pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{21pt}{24pt}\\selectfont\\bfseries \\daeryunSubjectCode}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayLeftX+93.3pt,\\daeryunRuleY+21.2pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\YggTopLabel\\daeryunHeavyHangul\\fontsize{11.8pt}{12pt}\\selectfont \\vbox{\\baselineskip=13.8pt\\hbox{시험}\\hbox{일시}}}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayLeftX+139.3pt,\\daeryunRuleY+20.6pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{13pt}{15pt}\\selectfont\\bfseries \\daeryunDateText}};%');
      lines.push('      \\draw[line width=1.6pt]%');
      lines.push('        ([shift={(\\mockLayLeftX,\\daeryunRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayRightX,\\daeryunRuleY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\daeryunRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\else%');
      lines.push('      \\node[anchor=east,inner sep=0pt] at ([shift={(\\mockLayRightX-2pt,\\mockLayRuleY+16pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{20pt}{23pt}\\selectfont\\bfseries \\daeryunCurrentPage}};%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\mockLayLeftX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayRightX,\\mockLayRuleY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\fi%');
      lines.push('    \\draw[line width=0.7pt]%');
      lines.push('      ([shift={(\\mockLayLeftX,\\mockLayVRuleEndY)}]current page.north west) --%');
      lines.push('      ([shift={(\\mockLayRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\ifgyeongsinlastpage%');
      lines.push('      \\pgfmathsetlengthmacro{\\daeryunCopyBotY}{\\mockLayVRuleEndY+7pt}%');
      lines.push('      \\pgfmathsetlengthmacro{\\daeryunCopyTopY}{\\daeryunCopyBotY+47.3pt}%');
      lines.push('      \\filldraw[fill=white,draw=black,line width=0.6pt]%');
      lines.push('        ([shift={(\\mockLayCenterX+10pt,\\daeryunCopyBotY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\mockLayRightX-2pt,\\daeryunCopyTopY)}]current page.north west);%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayCenterX+16.1pt,\\daeryunCopyBotY+23.65pt)}]current page.north west)%');
      lines.push('        {\\parbox{\\dimexpr\\mockLayRightX-\\mockLayCenterX-24.8pt\\relax}{\\setstretch{1}\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{8.8pt}{13.2pt}\\selectfont'
        + ' \\noindent ※\\ 이 문제지의 저작권은 \\gyeongsinCopyrightSchool 에 있습니다. 이 문제지는 저작권법에\\linebreak 의해 보호받는 저작물이므로 허락 없이 일부 또는 전부를 무단 복제, 배포,\\linebreak 출판, 전자 출판하는 등 저작권을 침해하는 일체의 행위를 금합니다.\\par}}};%');
      lines.push('      \\global\\gyeongsinlastpagefalse%');
      lines.push('    \\fi%');
      lines.push('    \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayLeftX,\\mockLayVRuleEndY-18pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{10pt}{12pt}\\selectfont\\bfseries \\daeryunFooterLeft}};%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-18pt)}]current page.north west)%');
      lines.push('      {\\begin{tikzpicture}[baseline=0pt]\\draw[line width=0.5pt] (0,0) rectangle (\\mockPageBoxW,\\mockPageBoxH);\\draw[line width=0.5pt] (0,0) -- (\\mockPageBoxW,\\mockPageBoxH);\\pgfmathsetlengthmacro{\\mockPageBoxFont}{0.46*\\mockPageBoxH}\\pgfmathsetlengthmacro{\\mockPageBoxLead}{0.55*\\mockPageBoxH}\\node[anchor=center,inner sep=0pt] at (0.22\\mockPageBoxW,0.66\\mockPageBoxH) {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{\\mockPageBoxFont}{\\mockPageBoxLead}\\selectfont\\bfseries \\daeryunCurrentPage}};\\node[anchor=center,inner sep=0pt] at (0.78\\mockPageBoxW,0.34\\mockPageBoxH) {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{\\mockPageBoxFont}{\\mockPageBoxLead}\\selectfont\\bfseries \\daeryunTotalPages}};\\end{tikzpicture}};%');
      lines.push('    \\node[anchor=east,inner sep=0pt] at ([shift={(\\mockLayRightX,\\mockLayVRuleEndY-18pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{10pt}{12pt}\\selectfont\\bfseries \\daeryunFooterRight}};%');
    } else if (isDongdoProfile) {
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameLeftX}{\\mockLayLeftX-14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameRightX}{\\mockLayRightX+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-2pt}%');
      lines.push('    \\ifmocktitlepage%');
      lines.push('      \\pgfmathsetlengthmacro{\\dongdoHeaderTopY}{\\mockLayVRuleStartY+117.1pt}%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\dongdoHeaderTopY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleStartY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY+100.2pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\YggTopLabel\\dongdoTitleHangul\\fontsize{22pt}{25pt}\\selectfont \\dongdoHeaderTitle}};%');
      // 좌측 4×3 과목코드/문항수/점수 표 (출제자/승인자 우측 칸은 복사 시 가려지는 영역이므로 생략)
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+22pt,\\mockLayVRuleStartY+5.8pt)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+260.4pt,\\mockLayVRuleStartY+83.3pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+22pt,\\mockLayVRuleStartY+64.1pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+260.4pt,\\mockLayVRuleStartY+64.1pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+22pt,\\mockLayVRuleStartY+31.6pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+260.4pt,\\mockLayVRuleStartY+31.6pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+81.6pt,\\mockLayVRuleStartY+5.8pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+81.6pt,\\mockLayVRuleStartY+83.3pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+141.2pt,\\mockLayVRuleStartY+5.8pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+141.2pt,\\mockLayVRuleStartY+83.3pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+200.8pt,\\mockLayVRuleStartY+5.8pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+200.8pt,\\mockLayVRuleStartY+83.3pt)}]current page.north west);%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+51.8pt,\\mockLayVRuleStartY+73.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{9.8pt}{11.5pt}\\selectfont 과목코드}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+111.4pt,\\mockLayVRuleStartY+73.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{9.8pt}{11.5pt}\\selectfont 총문항}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+171.0pt,\\mockLayVRuleStartY+73.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{9.8pt}{11.5pt}\\selectfont 선택형}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+230.6pt,\\mockLayVRuleStartY+73.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{9.8pt}{11.5pt}\\selectfont 서술형}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+51.8pt,\\mockLayVRuleStartY+47.8pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{25pt}{28pt}\\selectfont\\bfseries \\dongdoSubjectCode}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+111.4pt,\\mockLayVRuleStartY+47.8pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{25pt}{28pt}\\selectfont\\bfseries \\dongdoTotalCount}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+171.0pt,\\mockLayVRuleStartY+47.8pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{25pt}{28pt}\\selectfont\\bfseries \\dongdoObjectiveCount}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+230.6pt,\\mockLayVRuleStartY+47.8pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{25pt}{28pt}\\selectfont\\bfseries \\dongdoEssayCount}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+51.8pt,\\mockLayVRuleStartY+18.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12.5pt}{14.5pt}\\selectfont 점수}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+111.4pt,\\mockLayVRuleStartY+18.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12.5pt}{14.5pt}\\selectfont \\dongdoTotalScore}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+171.0pt,\\mockLayVRuleStartY+18.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12.5pt}{14.5pt}\\selectfont \\dongdoObjectiveScore}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+230.6pt,\\mockLayVRuleStartY+18.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12.5pt}{14.5pt}\\selectfont \\dongdoEssayScore}};%');
      lines.push('    \\else%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayRuleY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.7pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\fi%');
      lines.push('    \\ifgyeongsinlastpage%');
      lines.push('      \\pgfmathsetlengthmacro{\\dongdoConfirmBotY}{\\mockLayVRuleEndY+4.2pt}%');
      lines.push('      \\pgfmathsetlengthmacro{\\dongdoConfirmTopY}{\\dongdoConfirmBotY+71.5pt}%');
      lines.push('      \\filldraw[fill=white,draw=black,line width=0.6pt]%');
      lines.push('        ([shift={(\\mockLayCenterX+7pt,\\dongdoConfirmBotY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX-7.7pt,\\dongdoConfirmTopY)}]current page.north west);%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayCenterX+17pt,\\dongdoConfirmBotY+35.75pt)}]current page.north west)%');
      lines.push('        {\\parbox{\\dimexpr\\gyeongsinFrameRightX-\\mockLayCenterX-32pt\\relax}{\\setstretch{1.28}\\YggWithUnifiedDigits{\\fontsize{10pt}{14.5pt}\\selectfont'
        + ' \\noindent $\\ast$\\ \\textbf{확인 사항}\\par\\vspace{2pt}'
        + '\\noindent\\hspace*{0.95em}답안지의 해당란에 필요한 내용을 정확히 기입(표기)\\linebreak\\hspace*{0.95em}했는지 확인하시오.\\par}}};%');
      lines.push('      \\global\\gyeongsinlastpagefalse%');
      lines.push('    \\fi%');
      lines.push('    \\node[anchor=west,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+2pt,\\mockLayVRuleEndY-26pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{11.5pt}{14pt}\\selectfont \\dongdoFooterLeft}};%');
      lines.push('    \\node[anchor=north,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-3.5pt)}]current page.north west)%');
      lines.push('      {\\begin{tikzpicture}[baseline=0pt]\\draw[line width=0.55pt] (0,0) rectangle (58pt,31pt);\\draw[line width=0.55pt] (0,0) -- (58pt,31pt);\\node[anchor=center,inner sep=0pt] at (9.5pt,22.5pt) {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{9.6pt}{11pt}\\selectfont \\dongdoCurrentPage}};\\node[anchor=center,inner sep=0pt] at (48.5pt,7.5pt) {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{9.6pt}{11pt}\\selectfont \\dongdoTotalPages}};\\end{tikzpicture}};%');
      lines.push('    \\node[anchor=east,inner sep=0pt] at ([shift={(\\gyeongsinFrameRightX-4pt,\\mockLayVRuleEndY-26pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{11.5pt}{14pt}\\selectfont 무단 전재 또는 복사 금지}};%');
    } else if (isSoseonProfile) {
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameLeftX}{\\mockLayLeftX-14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameRightX}{\\mockLayRightX+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-2pt}%');
      lines.push('    \\ifmocktitlepage%');
      lines.push('      \\pgfmathsetlengthmacro{\\soseonHeaderTopY}{\\mockLayVRuleStartY+113.4pt}%');
      lines.push('      \\pgfmathsetlengthmacro{\\soseonMidTopY}{\\mockLayVRuleStartY+42.0pt}%');
      lines.push('      \\pgfmathsetlengthmacro{\\soseonMidBotY}{\\mockLayVRuleStartY+22.5pt}%');
      lines.push('      \\draw[line width=1.0pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\soseonHeaderTopY+4.5pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\soseonHeaderTopY+4.5pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.95pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\soseonHeaderTopY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\soseonHeaderTopY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\soseonMidTopY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\soseonMidTopY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleEndY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayVRuleEndY)}]current page.north west) -- cycle;%');
      lines.push('      \\draw[line width=0.75pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\soseonMidTopY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\soseonMidTopY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.75pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\soseonMidBotY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\soseonMidBotY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.85pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleStartY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.75pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\soseonMidTopY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX-8pt,\\soseonMidTopY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX-8pt,\\mockLayVRuleStartY)}]current page.north west);%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+115pt,\\mockLayVRuleStartY+89.9pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\fontsize{16.5pt}{19pt}\\selectfont\\bfseries \\soseonHeaderExamTitle}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+115pt,\\mockLayVRuleStartY+63.9pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\fontsize{13.5pt}{16pt}\\selectfont\\bfseries \\soseonHeaderDatePeriod}};%');
      lines.push('      \\node[anchor=east,inner sep=0pt] at ([shift={(\\mockLayCenterX-10pt,\\mockLayVRuleStartY+77.7pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\fontsize{24pt}{28pt}\\selectfont\\bfseries \\soseonHeaderSubject}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+8.5pt,\\mockLayVRuleStartY+32.25pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\fontsize{10.5pt}{13pt}\\selectfont 과목코드\\ (\\ \\soseonSubjectCode\\ )}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+8.5pt,\\mockLayVRuleStartY+11.25pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\fontsize{10.5pt}{13pt}\\selectfont \\tikz[baseline=-0.5pt]\\fill (0,0)--(0,6.5pt)--(5.5pt,3.25pt)--cycle;\\hspace{0.2em}문항수\\ :\\ 선택형(\\soseonObjectiveCount)\\ \\ 서술형(\\soseonEssayCount)\\ \\ 계\\ (\\soseonTotalCount)문제}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayCenterX+8.5pt,\\mockLayVRuleStartY+29.5pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\fontsize{10.5pt}{13pt}\\selectfont \\tikz[baseline=-0.5pt]\\fill (0,0)--(0,6.5pt)--(5.5pt,3.25pt)--cycle;\\hspace{0.2em}배점\\ :\\ 각\\ 문항에\\ 표시}};%');
      lines.push('      \\node[anchor=west,inner sep=0pt] at ([shift={(\\mockLayCenterX+8.5pt,\\mockLayVRuleStartY+12.5pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\fontsize{10.5pt}{13pt}\\selectfont \\tikz[baseline=-0.5pt]\\fill (0,0)--(0,6.5pt)--(5.5pt,3.25pt)--cycle;\\hspace{0.2em}문제지\\ (\\soseonTotalPages)\\ 면}};%');
      lines.push('    \\else%');
      lines.push('      \\draw[line width=0.95pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayRuleY)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\fi%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-23pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\fontsize{11pt}{13pt}\\selectfont \\soseonFooterText}};%');
    } else if (isOseongProfile) {
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameLeftX}{\\mockLayLeftX-14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameRightX}{\\mockLayRightX+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-2pt}%');
      lines.push('    \\ifmocktitlepage%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY+104pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{21pt}{23pt}\\selectfont\\bfseries \\oseongHeaderExamTitle}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY+72pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{28pt}{30pt}\\selectfont\\bfseries \\oseongHeaderSubject}};%');
      lines.push('      \\draw[line width=0.75pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+26.5pt,\\mockLayVRuleStartY+87.5pt)}]current page.north west) -- ++(55pt,0pt)%');
      lines.push('        arc[start angle=90,end angle=-90,radius=15.5pt] -- ++(-55pt,0pt)%');
      lines.push('        arc[start angle=-90,end angle=-270,radius=15.5pt] -- cycle;%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+54pt,\\mockLayVRuleStartY+72pt)}]current page.north west)%');
      lines.push('        {\\gyeongsinGothic{\\fontsize{19pt}{21pt}\\selectfont\\bfseries 코드}\\hspace{0.22em}{\\fontsize{20pt}{21pt}\\selectfont\\bfseries \\oseongSubjectCode}};%');
      lines.push('      \\draw[line width=0.65pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+11pt,\\mockLayVRuleStartY+3.5pt)}]current page.north west) rectangle%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+255pt,\\mockLayVRuleStartY+48pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+58pt,\\mockLayVRuleStartY+3.5pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+58pt,\\mockLayVRuleStartY+48pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+133pt,\\mockLayVRuleStartY+3.5pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+133pt,\\mockLayVRuleStartY+48pt)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+180pt,\\mockLayVRuleStartY+3.5pt)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX+180pt,\\mockLayVRuleStartY+48pt)}]current page.north west);%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+34.5pt,\\mockLayVRuleStartY+25.75pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{13.5pt}{15pt}\\selectfont\\bfseries 선택형}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+95.5pt,\\mockLayVRuleStartY+25.75pt)}]current page.north west)%');
      lines.push('        {\\parbox{72pt}{\\lineskiplimit=-10pt\\lineskip=0pt\\centering\\setstretch{1}\\gyeongsinGothic\\fontsize{8.0pt}{9.2pt}\\selectfont \\YggWithUnifiedDigits{\\oseongObjectiveBreakdownTex}\\par}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+156.5pt,\\mockLayVRuleStartY+25.75pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{13.5pt}{15pt}\\selectfont\\bfseries 서답형}};%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\gyeongsinFrameLeftX+217.5pt,\\mockLayVRuleStartY+25.75pt)}]current page.north west)%');
      lines.push('        {\\parbox{72pt}{\\lineskiplimit=-10pt\\lineskip=0pt\\centering\\setstretch{1}\\gyeongsinGothic\\fontsize{8.8pt}{9.8pt}\\selectfont \\YggWithUnifiedDigits{서술형\\ \\oseongEssayCount 문항\\\\[-1pt]차등배점\\ \\oseongEssayScore}\\par}};%');
      lines.push('      \\draw[line width=1.1pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleStartY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\else%');
      lines.push('      \\draw[line width=1.1pt]%');
      lines.push('        ([shift={(\\gyeongsinFrameLeftX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\gyeongsinFrameRightX,\\mockLayRuleY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.55pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\fi%');
      lines.push('    \\ifgyeongsinlastpage%');
      lines.push('      \\node[anchor=south west,fill=white,draw=black,line width=0.65pt,inner xsep=5.5pt,inner ysep=5.5pt,outer sep=0pt] at ([shift={(\\mockLayCenterX+14pt,\\mockLayVRuleEndY+2pt)}]current page.north west)%');
      lines.push('        {\\parbox{\\dimexpr\\gyeongsinFrameRightX-\\mockLayCenterX-24.5pt\\relax}{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\YggWithUnifiedDigits{\\fontsize{11.6pt}{15.2pt}\\selectfont\\bfseries'
        + ' {\\centering\\noindent [확인 사항]\\par}\\vspace{2pt}'
        + '\\setbox0=\\hbox{\\tikz[baseline=-2.4pt]\\draw[line width=0.8pt] (0,0) circle (2.0pt);\\hspace{0.35em}}'
        + '\\hangindent=\\wd0\\hangafter=1\\noindent\\copy0 답안지의 해당란에 필요한 내용을 정확히 기입(표기)\\linebreak 했는지 확인하시오.\\par\\vspace{1.5pt}'
        + '\\hangindent=\\wd0\\hangafter=1\\noindent\\copy0 이 문제지에 관한 저작권은 \\gyeongsinCopyrightSchool 에 있습니다.\\par}}};%');
      lines.push('      \\global\\gyeongsinlastpagefalse%');
      lines.push('    \\fi%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-23pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\fontsize{11pt}{13pt}\\selectfont \\oseongFooterText}};%');
    } else if (isJeonghwaProfile) {
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameLeftX}{\\mockLayLeftX-14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameRightX}{\\mockLayRightX+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-2pt}%');
      lines.push('    \\draw[line width=0.8pt]%');
      lines.push('      ([shift={(\\gyeongsinFrameLeftX,\\mockLayRuleY)}]current page.north west) rectangle%');
      lines.push('      ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\draw[line width=0.55pt]%');
      lines.push('      ([shift={(\\mockLayCenterX,\\mockLayRuleY-12pt)}]current page.north west) --%');
      lines.push('      ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY+14pt)}]current page.north west);%');
      lines.push('    \\ifjeonghwasublastcolleft%');
      lines.push('      \\pgfmathsetlengthmacro{\\jeonghwaLeftColCenterX}{0.5*(\\gyeongsinFrameLeftX+\\mockLayCenterX)}%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\jeonghwaLeftColCenterX,\\mockLayVRuleEndY+18pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{10.5pt}{12.5pt}\\selectfont\\bfseries \\jeonghwaBoldLt 뒷면에 문제 있음\\jeonghwaBoldGt}};%');
      lines.push('      \\global\\jeonghwasublastcolleftfalse%');
      lines.push('    \\fi%');
      lines.push('    \\ifjeonghwasublastcolright%');
      lines.push('      \\pgfmathsetlengthmacro{\\jeonghwaRightColCenterX}{0.5*(\\mockLayCenterX+\\gyeongsinFrameRightX)}%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\jeonghwaRightColCenterX,\\mockLayVRuleEndY+18pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{10.5pt}{12.5pt}\\selectfont\\bfseries \\jeonghwaBoldLt 뒷면에 문제 있음\\jeonghwaBoldGt}};%');
      lines.push('      \\global\\jeonghwasublastcolrightfalse%');
      lines.push('    \\fi%');
      lines.push('    \\ifgyeongsinlastpage%');
      lines.push('      \\pgfmathsetlengthmacro{\\jeonghwaRightColCenterX}{0.5*(\\mockLayCenterX+\\gyeongsinFrameRightX)}%');
      lines.push('      \\node[anchor=center,inner sep=0pt] at ([shift={(\\jeonghwaRightColCenterX,\\mockLayVRuleEndY+18pt)}]current page.north west)%');
      lines.push('        {\\YggWithUnifiedDigits{\\fontsize{11pt}{13pt}\\selectfont\\bfseries -\\ 끝\\ -}};%');
      lines.push('      \\global\\gyeongsinlastpagefalse%');
      lines.push('    \\fi%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-11.5pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{10.6pt}{11pt}\\selectfont \\jeonghwaFooterLineOne}};%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-21.7pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{10.6pt}{11pt}\\selectfont \\jeonghwaFooterLineTwo}};%');
    } else if (isHwanggeumProfile) {
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameLeftX}{\\mockLayLeftX-14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\gyeongsinFrameRightX}{\\mockLayRightX+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      lines.push('    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-2pt}%');
      lines.push('    \\draw[line width=0.8pt]%');
      lines.push('      ([shift={(\\gyeongsinFrameLeftX,\\mockLayRuleY)}]current page.north west) rectangle%');
      lines.push('      ([shift={(\\gyeongsinFrameRightX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\draw[line width=0.55pt]%');
      lines.push('      ([shift={(\\mockLayCenterX,\\mockLayRuleY-6pt)}]current page.north west) --%');
      lines.push('      ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY+16pt)}]current page.north west);%');
      lines.push('    \\ifgyeongsinlastpage%');
      lines.push('      \\node[anchor=south,fill=white,draw=black,line width=0.65pt,inner xsep=14pt,inner ysep=7.5pt,outer sep=0pt] at ([shift={({0.5*(\\mockLayCenterX+\\gyeongsinFrameRightX)},\\mockLayVRuleEndY+12pt)}]current page.north west)%');
      lines.push('        {\\vbox{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\YggWithUnifiedDigits{\\fontsize{10.8pt}{14.8pt}\\selectfont\\baselineskip=14.8pt'
        + '\\hbox{이 시험문제의 저작권은 \\gyeongsinCopyrightSchool{}에 있습니다. 저작권법}'
        + '\\hbox{에 의해 보호받는 저작물이므로 전재와 복제는 금지되며,}'
        + '\\hbox{이를 어길 시 저작권법에 의거 처벌될 수 있습니다.}}}};%');
      lines.push('      \\global\\gyeongsinlastpagefalse%');
      lines.push('    \\fi%');
      lines.push('    \\node[anchor=center,inner sep=0pt] at ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY-18pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\fontsize{10.2pt}{12pt}\\selectfont \\hwanggeumFooterCenter}};%');
      lines.push('    \\node[anchor=east,inner sep=0pt] at ([shift={(\\gyeongsinFrameRightX-20pt,\\mockLayVRuleEndY-18pt)}]current page.north west)%');
      lines.push('      {\\YggWithUnifiedDigits{\\fontsize{10.2pt}{12pt}\\selectfont \\hwanggeumFooterRight}};%');
    } else {
      lines.push(isAssignmentProfile
        ? '    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+20pt}%'
        : '    \\pgfmathsetlengthmacro{\\mockLayRuleY}{\\mockLayTopY+14pt}%');
      lines.push(isAssignmentProfile
        ? '    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY-12pt}%'
        : '    \\pgfmathsetlengthmacro{\\mockLayVRuleEndY}{\\mockLayBotY+5pt}%');
      lines.push('    \\ifmocktitlepage%');
      lines.push('      \\draw[line width=0.6pt]%');
      lines.push('        ([shift={(\\mockLayLeftX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayRightX,\\mockLayVRuleStartY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.8pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleStartY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\else%');
      lines.push('      \\draw[line width=0.6pt]%');
      lines.push('        ([shift={(\\mockLayLeftX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayRightX,\\mockLayRuleY)}]current page.north west);%');
      lines.push('      \\draw[line width=0.8pt]%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayRuleY)}]current page.north west) --%');
      lines.push('        ([shift={(\\mockLayCenterX,\\mockLayVRuleEndY)}]current page.north west);%');
      lines.push('    \\fi%');
      if (isAssignmentProfile) {
        lines.push('    \\pgfmathsetlengthmacro{\\mockLayAssignmentFooterY}{\\mockLayVRuleEndY-22pt}%');
        lines.push('    \\node[anchor=base,inner sep=0pt,font=\\fontsize{12.96pt}{14.5pt}\\selectfont\\bfseries] at ([shift={(\\mockLayCenterX,\\mockLayAssignmentFooterY)}]current page.north west) {\\thepage};%');
        if (logoEnabled) {
          lines.push('    \\ifodd\\value{page}%');
          lines.push(`      \\node[anchor=base west,inner sep=0pt,font=\\fontsize{9.8pt}{11pt}\\selectfont] at ([shift={(\\mockLayLeftX,\\mockLayAssignmentFooterY)}]current page.north west) {{\\YggPretendardRegular\\YggPretendardRegularHangul ${safeAcademyName}}};%`);
          lines.push('    \\else%');
          lines.push(`      \\node[anchor=base east,inner sep=0pt,font=\\fontsize{9.8pt}{11pt}\\selectfont] at ([shift={(\\mockLayRightX,\\mockLayAssignmentFooterY)}]current page.north west) {${safeAssignmentFooterTitle}};%`);
          lines.push('    \\fi%');
        }
      } else {
        lines.push('    \\begin{scope}[shift={([shift={(\\mockLayBoxX,\\mockLayBoxY)}]current page.north west)}]%');
        lines.push('      \\draw[line width=0.6pt] (0,0) rectangle (\\mockPageBoxW,\\mockPageBoxH);%');
        lines.push('      \\draw[line width=0.6pt] (0,0) -- (\\mockPageBoxW,\\mockPageBoxH);%');
        lines.push('      \\pgfmathsetlengthmacro{\\mockPageBoxFont}{0.46*\\mockPageBoxH}%');
        lines.push('      \\pgfmathsetlengthmacro{\\mockPageBoxLead}{0.55*\\mockPageBoxH}%');
        lines.push('      \\node[anchor=center, inner sep=0pt] at (0.18\\mockPageBoxW,0.65\\mockPageBoxH)%');
        lines.push('        {\\fontsize{\\mockPageBoxFont}{\\mockPageBoxLead}\\selectfont\\thepage};%');
        lines.push('      \\node[anchor=center, inner sep=0pt] at (0.82\\mockPageBoxW,0.35\\mockPageBoxH)%');
        lines.push('        {\\fontsize{\\mockPageBoxFont}{\\mockPageBoxLead}\\selectfont\\pageref{LastPage}};%');
        lines.push('    \\end{scope}%');
        lines.push('    \\ifmockpagenotice%');
        lines.push('      \\pgfmathsetlengthmacro{\\mockNoticeLeftX}{\\mockLayRightX-0.4775*\\textwidth+4pt}%');
        lines.push('      \\pgfmathsetlengthmacro{\\mockNoticeBotY}{\\mockLayVRuleEndY+0.275pt}%');
        lines.push('      \\ifmockpagenoticefull%');
        lines.push('        \\pgfmathsetlengthmacro{\\mockNoticeTopY}{\\mockNoticeBotY+98pt}%');
        lines.push('      \\else%');
        lines.push('        \\pgfmathsetlengthmacro{\\mockNoticeTopY}{\\mockNoticeBotY+60pt}%');
        lines.push('      \\fi%');
        lines.push('      \\filldraw[fill=white,draw=black,line width=0.55pt]%');
        lines.push('        ([shift={(\\mockNoticeLeftX,\\mockNoticeBotY)}]current page.north west) rectangle%');
        lines.push('        ([shift={(\\mockLayRightX,\\mockNoticeTopY)}]current page.north west);%');
        lines.push('      \\node[anchor=north west,inner sep=0pt] at ([shift={(\\mockNoticeLeftX+10.5pt,\\mockNoticeTopY-8.5pt)}]current page.north west)%');
        lines.push('        {\\parbox{\\dimexpr 0.4775\\textwidth-25pt\\relax}{\\setstretch{1}\\setlength{\\parskip}{0pt}\\YggWithUnifiedDigits{\\fontsize{10.2pt}{15.4pt}\\selectfont '
          + '\\noindent{\\raisebox{-0.22ex}{\\fontsize{10.5pt}{10.5pt}\\selectfont *}}\\hspace{0.38em}확인 사항\\endgraf\\vspace{5.5pt}'
          + '\\hangindent=1.08em\\hangafter=1\\noindent\\makebox[1.08em][l]{\\raisebox{0.12ex}{\\fontsize{7.2pt}{7.2pt}\\selectfont ○}}답안지의 해당란에 필요한 내용을 정확히 기입(표기)했는지 확인\\linebreak 하시오.\\endgraf'
          + '\\ifmockpagenoticefull'
          + '\\vspace{6pt}'
          + '\\hangindent=1.08em\\hangafter=1\\noindent\\makebox[1.08em][l]{\\raisebox{0.12ex}{\\fontsize{7.2pt}{7.2pt}\\selectfont ○}}이어서, {\\YggSubjectDisplay\\YggSubjectDisplayHangul\\bfseries \\mockPageNoticeEmphasis} 문제가 제시되오니, 자신이\\linebreak 선택한 과목인지 확인하시오.\\endgraf'
          + '\\fi'
          + '}}};%');
        lines.push('      \\global\\mockpagenoticefalse%');
        lines.push('      \\global\\mockpagenoticefullfalse%');
        lines.push('    \\fi%');
      }
    }
    lines.push('  \\end{tikzpicture}%');
    lines.push('  \\fi'); // \ifquickanswerpage 닫기
    lines.push('}');
    // 빠른정답 페이지 식별 플래그. 기본 false. 빠른정답 블록 진입 시 \global\quickanswerpagetrue.
    lines.push('\\newif\\ifquickanswerpage');
    lines.push('\\quickanswerpagefalse');
  }
  if (!isMock) {
    lines.push('\\newif\\ifquickanswerpage');
    lines.push('\\quickanswerpagefalse');
    lines.push('\\newif\\ifmocktitlepage');
    lines.push('\\mocktitlepagefalse');
  }
  // 빠른정답·해설은 본문 용지(8절·B4·A4)와 분리해 항상 A4로 내보낸다.
  lines.push('\\AtBeginShipout{\\ifquickanswerpage\\setlength{\\pdfpagewidth}{210mm}\\setlength{\\pdfpageheight}{297mm}\\special{papersize=210mm,297mm}\\fi}');
  lines.push('\\newlength{\\mockColumnHeight}');
  lines.push('\\newlength{\\mockSlotGap}');
  lines.push('\\newlength{\\mockLeftSlotHeight}');
  lines.push('\\newlength{\\mockRightSlotHeight}');
  // 제목 페이지 상단 헤더(타이틀/부제/hrule) 를 담는 box. 헤더 높이를 측정해
  // 본문 가용 높이(\mockColumnHeight) 계산 시 차감하는 용도.
  lines.push('\\newsavebox{\\mockHeaderBox}');
  // ─── 짝슬롯(row-pair) 문항번호 첫 줄 / 라벨 라인 높이 동기화 ───
  // 방식: 각 slot 첫줄 앞에 \vphantom{<좌 content><우 content>} 를 삽입.
  //       \vphantom 은 인자를 invisible 로 typeset 해 ht/dp 만큼의 strut 을 만들어 주므로,
  //       좌/우 slot 에 같은 argument 를 주면 두 slot 의 첫줄 top/bottom 이 정확히 일치.
  // content 는 페이지별 prelude 에서 \gdef\pair@content@<prefix>@<row>@<L|R> 로 미리 저장.
  // (직전의 \xdef + \rule 방식은 XeLaTeX 환경에서 skip/dimen 토큰 유출로 허상 문자열을
  //  페이지에 찍는 문제가 있어 폐기.)
  // 제목페이지 타이틀/서브타이틀 폰트 크기. \AtBeginDocument 에서 \paperwidth 에 비례해 설정.
  if (isMock) {
    lines.push('\\newlength{\\mockTitleFontSize}');
    lines.push('\\newlength{\\mockTitleLead}');
    lines.push('\\newlength{\\mockTitleTopFontSize}');
    lines.push('\\newlength{\\mockTitleTopLead}');
    // 제목페이지 여부 플래그. shipout overlay 의 세로 단구분선을 제목페이지에서만
    //   '헤더 박스 아래' 부터 그리도록 분기 처리.
    lines.push('\\newif\\ifmocktitlepage');
    lines.push('\\mocktitlepagefalse');
    // 제목페이지의 세로선 시작 y 좌표(= 헤더 박스 하단). \mockHeaderBox 높이를 측정해
    //   \ht + \dp + 여유를 \mockLayTopY 에 더해 내린 값.
    lines.push('\\newlength{\\mockLayVRuleStartY}');
    // 헤더 박스 \ht+\dp 의 전역 스냅샷. \setbox 는 기본적으로 로컬이라 scope 종료 후
    //   값이 롤백될 수 있으므로, 헤더 출력 직후 이 dimen 에 한 번 복사해 ship out
    //   시점 overlay 가 안전하게 참조하도록 한다.
    lines.push('\\newlength{\\mockHeaderBoxHeight}');
  }
  lines.push('');

  return lines.join('\n');
}

/* ------------------------------------------------------------------ */
/*  Render one question                                                */
/* ------------------------------------------------------------------ */

function resolveQuestionScore(question, scoreMapByQuestionId) {
  const questionUid = String(question?.question_uid || '').trim();
  const mapScoreByUid = Number.parseFloat(
    String(scoreMapByQuestionId?.[questionUid] ?? ''),
  );
  if (Number.isFinite(mapScoreByUid) && mapScoreByUid >= 0) {
    return Math.min(999, mapScoreByUid);
  }
  const questionId = String(question?.id || '').trim();
  const mapScore = Number.parseFloat(
    String(scoreMapByQuestionId?.[questionId] ?? ''),
  );
  if (Number.isFinite(mapScore) && mapScore >= 0) {
    return Math.min(999, mapScore);
  }
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const metaScore = Number.parseFloat(
    String(meta.score_point ?? meta.scorePoint ?? ''),
  );
  if (Number.isFinite(metaScore) && metaScore >= 0) {
    return Math.min(999, metaScore);
  }
  return 3;
}

function formatQuestionScore(scoreValue) {
  if (!Number.isFinite(scoreValue)) return '3';
  if (Math.abs(scoreValue - Math.round(scoreValue)) < 0.0001) {
    return String(Math.round(scoreValue));
  }
  return scoreValue.toFixed(1).replace(/\.0$/, '');
}

// meta.score_parts (세트형 하위문항별 배점) 을 "sub(숫자문자열) → 점수" 맵으로 정규화한다.
// score_parts 원본: [{ sub: "1", value: 4 }, ...]
// 숫자 문자열로 매핑 (① → "1", (2) → "2" 등은 extractor 가 이미 정규화).
function resolveSetSubScores(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : null;
  if (!meta) return null;
  const raw = meta.score_parts;
  if (!Array.isArray(raw) || raw.length === 0) return null;
  const out = new Map();
  for (const part of raw) {
    if (!part || typeof part !== 'object') continue;
    const sub = String(part.sub ?? '').trim();
    if (!sub) continue;
    const v = Number.parseFloat(String(part.value ?? ''));
    if (!Number.isFinite(v) || v <= 0) continue;
    out.set(sub, Math.min(999, v));
  }
  return out.size > 0 ? out : null;
}

// ─── 짝슬롯 동기화용 "첫 줄 probe" LaTeX 생성 ───
// 슬롯 첫 줄(= 문항번호 라인) 의 최대 height/depth 를 좌/우 slot 사이에 동기화하기 위해,
// 해당 줄 content 를 \sbox 로 측정할 수 있도록 LaTeX 조각을 만들어준다.
//
// 반환 문자열은 한 \hbox 안에 넣을 수 있는 inline content 이며, 줄바꿈·단락 제어문을
// 포함하지 않는다. (호출부가 \sbox 로 감싸 측정한다.)
//
// "stem 의 첫 줄" 을 엄밀히 추출하는 것은 불가능하지만(실제 wrap 위치는 \linewidth 에 의존),
// 분수 등 라인 높이를 키우는 요소는 stem 전체에 퍼져있지 않고 "첫 paragraph 의 앞부분" 에
// 집중되는 경향이 있으므로, "문항번호 + stem 첫 text paragraph 전체" 를 한 \hbox 에 담는
// 것으로 충분한 근사가 된다. \hbox 는 overflow 해도 ht/dp 는 content 의 max 로 계산된다.
function getFirstLineProbeLatex(question, {
  showQuestionNumber = true,
  questionNumberPlacement = 'inline',
  questionNumberFormat = 'source',
  stemSizePt = 11,
  inlineNumberFontPtOverride = null,
} = {}) {
  const qNum = question?.question_number || question?.questionNumber || '';
  const qNumDisplay = formatQuestionNumberForDisplay(qNum, questionNumberFormat);
  const numberAbove = showQuestionNumber && questionNumberPlacement === 'above';
  const stem = question?.stem || '';
  const equations = question?.equations || [];
  // stem 첫 text paragraph 의 첫 source line 만 추출.
  //   - `[문단]` 같은 마커 줄은 skip.
  //   - `[보기]`, `[표...]`, `[그림]` 마커는 첫 줄에 오지 않도록 skip (probe 측정에 부적합).
  //   - 첫 text line 이 없으면 빈 문자열.
  let firstText = '';
  const lines = String(stem).split(/\n/);
  for (const raw of lines) {
    const s = raw.trim();
    if (!s) continue;
    if (/^\[(문단|소문항\d+|보기|조건|표|표행|표셀|그림|도형|도표)/.test(s)) continue;
    if (/^\[표\]/.test(s)) continue;
    firstText = s;
    break;
  }
  const parts = [];
  if (showQuestionNumber && qNumDisplay) {
    const isSplitContinuation = !!(question?.__pb_split_part
      && question.__pb_split_part.isFirst === false);
    if (!isSplitContinuation) {
  const gyeongsinEssayIdx = Number(question?.__gyeongsinEssayIndex || 0);
  const neunginSeodapIdx = Number(question?.__neunginSeodapIndex || 0);
  const daeryunEssayIdx = Number(question?.__daeryunEssayIndex || 0);
  const dongdoEssayIdx = Number(question?.__dongdoEssayIndex || 0);
  const soseonEssayIdx = Number(question?.__soseonEssayIndex || 0);
  const oseongEssayIdx = Number(question?.__oseongEssayIndex || 0);
  const jeonghwaSubIdx = Number(question?.__jeonghwaSubjectiveIndex || 0);
  const jeonghwaEssayIdx = Number(question?.__jeonghwaEssayIndex || 0);
  const hwanggeumEssayIdx = Number(question?.__hwanggeumEssayIndex || 0);
  if (gyeongsinEssayIdx > 0 || dongdoEssayIdx > 0 || soseonEssayIdx > 0 || jeonghwaSubIdx > 0 || jeonghwaEssayIdx > 0 || hwanggeumEssayIdx > 0) {
    const eIdx = gyeongsinEssayIdx || dongdoEssayIdx || soseonEssayIdx || jeonghwaSubIdx || jeonghwaEssayIdx || hwanggeumEssayIdx;
    const fontPt = Math.max(7, Number(stemSizePt) || 11);
    const leadPt = Math.max(fontPt * 1.18, fontPt + 1).toFixed(2);
    const labelStr = jeonghwaSubIdx > 0
      ? `단답형 ${eIdx}.`
      : (jeonghwaEssayIdx > 0
          ? `서술형 ${eIdx}.`
          : (hwanggeumEssayIdx > 0
              ? `【서술형${eIdx}】`
              : (soseonEssayIdx > 0 ? `[서술형${eIdx}]` : `[서술형 ${eIdx}]`)));
    parts.push(`{\\fontsize{${fontPt.toFixed(2)}pt}{${leadPt}pt}\\selectfont\\bfseries ${labelStr}}\\enspace`);
  } else if (neunginSeodapIdx > 0) {
    const fontPt = Math.max(7, Number(stemSizePt) || 11);
    const leadPt = Math.max(fontPt * 1.18, fontPt + 1).toFixed(2);
    const kindLabel = question?.__neunginSeodapKind === 'essay' ? '서·논술형' : '단답형';
    parts.push(`{\\fontsize{${fontPt.toFixed(2)}pt}{${leadPt}pt}\\selectfont\\bfseries 【서답형 ${neunginSeodapIdx}】\\hspace*{0.35em}(${kindLabel})}`);
    return `\\hbox{${parts.join('')}}`;
  } else if (daeryunEssayIdx > 0 || oseongEssayIdx > 0) {
    parts.push(`${inlineQuestionNumberLatex(String(daeryunEssayIdx || oseongEssayIdx), {
      stemSizePt,
      inlineNumberFontPtOverride,
    })}\\enspace`);
  } else if (numberAbove) {
        parts.push(`\\textbf{${escapeLatexText(String(qNumDisplay))}}`);
        return `\\hbox{${parts.join('')}}`;
      } else {
        parts.push(`${inlineQuestionNumberLatex(qNumDisplay, {
          stemSizePt,
          inlineNumberFontPtOverride,
        })}\\enspace`);
      }
    }
  }
  if (firstText) {
    parts.push(smartTexLine(firstText, equations));
  }
  // 최소한 strut 역할을 할 수 있도록 "가" (한글) 한 글자라도 보장.
  if (parts.length === 0) parts.push('\\strut');
  return parts.join('');
}

function formatQuestionNumberForDisplay(raw, format = 'source') {
  const value = String(raw || '').trim();
  if (!value) return '';
  if (String(format || '').trim().toLowerCase() !== 'two_digit') return value;
  const m = value.match(/\d+/);
  if (!m) return value;
  const padded = String(Number.parseInt(m[0], 10)).padStart(2, '0');
  return `${value.slice(0, m.index)}${padded}${value.slice((m.index || 0) + m[0].length)}`;
}

function inlineQuestionNumberFontPt(stemSizePt = 11, inlineNumberFontPtOverride = null) {
  const override = Number(inlineNumberFontPtOverride);
  const base = Number.isFinite(override) && override > 0
    ? override
    : Math.max(7, Number(stemSizePt) || 11);
  return base + 1.0;
}

function inlineQuestionNumberLatex(qNumDisplay, {
  stemSizePt = 11,
  inlineNumberFontPtOverride = null,
} = {}) {
  const fontPt = inlineQuestionNumberFontPt(stemSizePt, inlineNumberFontPtOverride);
  const leadPt = (fontPt * 1.08).toFixed(2);
  return `{\\fontsize{${fontPt.toFixed(2)}pt}{${leadPt}pt}\\selectfont\\bfseries ${escapeLatexText(String(qNumDisplay))}.}`;
}

function formatIndependentSetHeaderLabelLatex(group) {
  const explicit = String(group?.header_label || group?.headerLabel || '').trim();
  if (explicit) return explicit;
  const items = Array.isArray(group?.items) ? group.items : [];
  const labels = items
    .map((item) => formatQuestionNumberForDisplay(item?.question_number || '', 'source'))
    .filter(Boolean);
  if (labels.length === 0) return '';
  const nums = labels.map((label) => Number.parseInt(String(label).replace(/\D/g, ''), 10));
  // 세트의 일부만 찍을 때(문항 카드 한 장 등)는 원본 머리의 범위를 그대로 적는다: 13번 카드도 "[13~14]".
  const model = items[0]?.meta?.set_model && typeof items[0].meta.set_model === 'object' ? items[0].meta.set_model : {};
  const rangeFrom = Number.parseInt(String(model.range_from ?? ''), 10);
  const rangeTo = Number.parseInt(String(model.range_to ?? ''), 10);
  if (Number.isFinite(rangeFrom) && Number.isFinite(rangeTo) && rangeTo > rangeFrom
    && items.length < rangeTo - rangeFrom + 1
    && nums.every((n) => Number.isFinite(n) && n >= rangeFrom && n <= rangeTo)) {
    return `[${rangeFrom}~${rangeTo}]`;
  }
  const continuous = nums.length === labels.length
    && nums.every((n) => Number.isFinite(n))
    && nums.every((n, idx) => idx === 0 || n === nums[idx - 1] + 1);
  if (continuous && labels.length > 1) return `[${labels[0]}~${labels[labels.length - 1]}]`;
  return `[${labels.join(', ')}]`;
}

function commonStemRenderMetaFromItem(item) {
  const meta = item?.meta && typeof item.meta === 'object' ? item.meta : {};
  const model = meta.set_model && typeof meta.set_model === 'object'
    ? meta.set_model
    : {};
  const delivery = meta.delivery_unit && typeof meta.delivery_unit === 'object'
    ? meta.delivery_unit
    : {};
  const deliverySource = delivery.source_meta && typeof delivery.source_meta === 'object'
    ? delivery.source_meta
    : {};
  const commonFigureAssets = Array.isArray(model.common_figure_assets)
    ? model.common_figure_assets
    : (Array.isArray(deliverySource.common_figure_assets)
        ? deliverySource.common_figure_assets
        : []);
  const commonFigureLayout =
    model.common_figure_layout && typeof model.common_figure_layout === 'object'
      ? model.common_figure_layout
      : (deliverySource.common_figure_layout && typeof deliverySource.common_figure_layout === 'object'
          ? deliverySource.common_figure_layout
          : null);
  const commonTableScales =
    model.common_table_scales && typeof model.common_table_scales === 'object'
      ? model.common_table_scales
      : (deliverySource.common_table_scales && typeof deliverySource.common_table_scales === 'object'
          ? deliverySource.common_table_scales
          : null);
  const commonTableLayout =
    model.common_table_layout && typeof model.common_table_layout === 'object'
      ? model.common_table_layout
      : (deliverySource.common_table_layout && typeof deliverySource.common_table_layout === 'object'
          ? deliverySource.common_table_layout
          : null);
  const out = { ...meta };
  if (commonFigureAssets.length > 0) out.figure_assets = commonFigureAssets;
  else delete out.figure_assets;
  if (commonFigureLayout) out.figure_layout = commonFigureLayout;
  else delete out.figure_layout;
  if (commonTableScales) out.table_scales = commonTableScales;
  if (commonTableLayout) out.table_layout = commonTableLayout;
  return out;
}

function renderIndependentSetGroupLatex(group, {
  showQuestionNumber = true,
  questionNumberPlacement = 'inline',
  questionNumberFormat = 'source',
  stemSizePt = 11,
  aboveNumberFontPtOverride = null,
  includeQuestionScore = false,
  questionScoreByQuestionId = null,
} = {}) {
  const items = Array.isArray(group?.items) ? group.items : [];
  const commonStem = String(group?.common_stem || group?.commonStem || '').trim();
  if (!commonStem || items.length === 0) {
    return items.map((item) => renderOneQuestion(item, {
      showQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      stemSizePt,
      aboveNumberFontPtOverride,
    })).join('\n');
  }
  const headerLabel = formatIndependentSetHeaderLabelLatex(group);
  const lines = [];
  const commonFontSizePt = Math.max(7, Number(stemSizePt) || 11);
  const commonLeadPt = Math.max(commonFontSizePt * 1.18, commonFontSizePt + 1).toFixed(2);
  lines.push('\\begingroup');
  lines.push(`\\fontsize{${commonFontSizePt.toFixed(2)}pt}{${commonLeadPt}pt}\\selectfont`);
  if (showQuestionNumber && headerLabel) {
    lines.push(`\\noindent\\questionnumber{${escapeLatexText(headerLabel)}}\\par\\nobreak\\vspace{0.15em}`);
  }
  const firstItem = items[0] || {};
  const figMarkerRe = /\[\s*(?:그림|도형|도표)\s*\]|\[\[PB_FIG_/;
  const commonHasFigMarker = figMarkerRe.test(commonStem);
  const explicitCommonPaths = Array.isArray(firstItem?.common_figure_local_paths)
    ? firstItem.common_figure_local_paths
    : [];
  const donorItem = commonHasFigMarker && explicitCommonPaths.length === 0
    ? items.find(
        (it) =>
          Array.isArray(it?.figure_local_paths) &&
          it.figure_local_paths.length > 0 &&
          !figMarkerRe.test(String(it?.stem || '')),
      ) || null
    : null;
  const commonQuestion = {
    ...firstItem,
    id: `${firstItem?.id || firstItem?.question_uid || 'common'}:common`,
    question_uid: `${firstItem?.question_uid || firstItem?.id || 'common'}:common`,
    question_number: '',
    stem: commonStem,
    __is_common_stem_block: true,
    choices: [],
    objective_choices: [],
    meta: donorItem
      ? {
          ...commonStemRenderMetaFromItem(firstItem),
          ...(Array.isArray(donorItem?.meta?.figure_assets)
            ? { figure_assets: donorItem.meta.figure_assets }
            : {}),
          ...(donorItem?.meta?.figure_layout
            ? { figure_layout: donorItem.meta.figure_layout }
            : {}),
        }
      : commonStemRenderMetaFromItem(firstItem),
    figure_local_paths: donorItem
      ? donorItem.figure_local_paths
      : explicitCommonPaths,
    figure_local_infos: donorItem
      ? (Array.isArray(donorItem?.figure_local_infos) ? donorItem.figure_local_infos : [])
      : (Array.isArray(firstItem?.common_figure_local_infos)
          ? firstItem.common_figure_local_infos
          : []),
  };
  const commonStemGapTex = group?.__denseSetInternalGap === true
    ? `\\vspace{${Number(group.__denseCommonStemGapPt) || DENSE_FLOW_SET_GAP_PT}pt}`
    : '\\vspace{\\baselineskip}';
  const setItemGapTex = group?.__denseSetInternalGap === true
    ? `\\vspace{${Number(group.__denseSetItemGapPt) || DENSE_FLOW_SET_GAP_PT}pt}`
    : '\\vspace{\\baselineskip}';
  lines.push(renderOneQuestion(commonQuestion, {
    showQuestionNumber: false,
    questionNumberPlacement: 'inline',
    questionNumberFormat,
    stemSizePt,
    aboveNumberFontPtOverride,
    inlineNumberFontPtOverride: stemSizePt,
  }));
  lines.push(commonStemGapTex);
  for (let itemIdx = 0; itemIdx < items.length; itemIdx += 1) {
    const rawItem = items[itemIdx];
    const usedCommonPaths = Array.isArray(commonQuestion.figure_local_paths)
      ? commonQuestion.figure_local_paths
      : [];
    // 공통 발문이 그림 자리와 그림을 가지면, 본문에 그림 자리가 없는 하위 문항의 그림은
    // 공통 그림을 따로 잘라 둔 사본이다(파일은 달라도 같은 그림). 공통 블록에서만 그린다.
    const sharesSameFigureAsCommon =
      commonHasFigMarker &&
      usedCommonPaths.length > 0 &&
      !figMarkerRe.test(String(rawItem?.stem || ''));
    const item = sharesSameFigureAsCommon
      ? { ...rawItem, figure_local_paths: [], figure_local_infos: [] }
      : rawItem;
    const hasItemDisplayContent =
      String(item?.stem || '').trim().length > 0
      || (Array.isArray(item?.choices) && item.choices.length > 0)
      || (Array.isArray(item?.objective_choices) && item.objective_choices.length > 0)
      || (Array.isArray(item?.equations) && item.equations.length > 0)
      || (Array.isArray(item?.figure_refs) && item.figure_refs.length > 0);
    if (items.length === 1 && !hasItemDisplayContent) continue;
    if (itemIdx > 0) lines.push(setItemGapTex);
    // 하위 독립 문항도 표/그림/보기 마커를 가질 수 있으므로 일반 문항 렌더 경로를 탄다.
    // 단순 smartTexLine 으로 처리하면 raw tabular preamble 이 수식 정규화되어 깨진다.
    // 문항번호 배치(inline/above)는 호출부에서 전달된 실제 값을 그대로 사용한다.
    //   - 과거 'inline' 하드코딩 때문에, 과제형(above)에서 분할된 머리조각의 Q1 번호만
    //     다른 슬롯(평문항, above)보다 작게 렌더되는 문제가 있었음.
    lines.push(renderOneQuestion(item, {
      showQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      stemSizePt,
      aboveNumberFontPtOverride,
      inlineNumberFontPtOverride: stemSizePt,
      includeQuestionScore,
      questionScoreByQuestionId,
    }));
  }
  lines.push('\\endgroup');
  return lines.join('\n');
}

function renderOneQuestion(question, {
  sectionLabel,
  showQuestionNumber = true,
  questionNumberPlacement = 'inline',
  questionNumberFormat = 'source',
  mode,
  stemSizePt = 11,
  includeQuestionScore = false,
  questionScoreByQuestionId = null,
  // 짝슬롯(row-pair) 동기화용 \vphantom 스니펫. 라벨이 없는 slot 에서 "첫 hbox" 의 ht/dp 를
  // 짝 slot 의 첫 hbox 와 동일하게 맞추기 위해 주입된다.
  //   - 라벨 있는 slot : 라벨박스 자체가 첫 hbox → strut 불필요 (호출부가 빈 문자열 전달).
  //   - 라벨 없는 slot (짝에 라벨 있음) : \vphantom{<labelbox probe>}
  //   - 라벨 없는 slot (짝도 라벨 없음 & 분수 등 ht 편차) : \vphantom{<L stem 첫줄><R stem 첫줄>}
  pairStrutMacro = null,
  // (deprecated) 과거 라벨 라인 전용 strut. 현재는 사용하지 않음(시그니처 호환).
  pairLabelStrutMacro = null,
  // 짝슬롯 공통 상단 vertical padding (pt). row 에 라벨이 하나라도 있으면 양쪽 slot 모두
  // 같은 값을 받아 "첫 hbox 전 공통 간격" 을 대칭으로 확보 → [t] baseline 정렬 유지.
  topPadPt = 0,
  // 문항이 그려지는 페이지의 칼럼 수(1 | 2). 5지선다 레이아웃 선택 시 셀 폭 대비 선택지 길이
  // 비율을 바르게 평가하기 위해 필요. mock/csat 모드는 항상 2단.
  layoutColumns = 1,
  aboveNumberFontPtOverride = null,
  inlineNumberFontPtOverride = null,
  pairAnchorId = '',
  pairAnchorYOffsetPt = 0,
  pairAnchorMeasure = false,
  isGyeongsinProfile = false,
  isNeunginProfile = false,
  isDaeryunProfile = false,
  isDongdoProfile = false,
  isSoseonProfile = false,
  isOseongProfile = false,
  isJeonghwaProfile = false,
  isHwanggeumProfile = false,
  columnIndex = 0,
  slotRowIndex = 0,
} = {}) {
  if (question?.__render_kind === 'independent_set_group') {
    return renderIndependentSetGroupLatex(question, {
      showQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      stemSizePt,
      aboveNumberFontPtOverride,
      // 세트 문항도 배점을 찍는다(모의고사 카드는 원본처럼 배점을 찍어 대조한다).
      includeQuestionScore,
      questionScoreByQuestionId,
    });
  }
  // DB 에 form feed(^^L) 같은 제어문자가 박혀 저장된 경우(과거 VLM 파이프라인 버그)
  // 렌더 시점에서 한 번 더 복구해서 XeLaTeX 컴파일 실패를 막는다.
  // 새 추출은 vlm/client.js 에서 이미 정리되므로 이 단계는 no-op 이 된다.
  // question 객체는 외부 공유 레퍼런스일 수 있으므로 반드시 새 객체로 복사.
  // eslint-disable-next-line no-param-reassign
  question = sanitizeLatexControlChars(question) || {};
  const qNum = question?.question_number || question?.questionNumber || '';
  const qNumDisplay = formatQuestionNumberForDisplay(qNum, questionNumberFormat);
  // 종속형 세트를 다음 단으로 넘긴 조각은 문항번호(19.) 를 다시 찍지 않는다.
  //   번호 레인(\leftskip=1em) 은 그대로 두어 하위문항 (3) 이 앞단 (1)(2) 와
  //   같은 가로 위치에 남게 한다. 첫 조각·비분할 문항은 기존과 동일.
  const isSplitContinuation = !!(question?.__pb_split_part
    && question.__pb_split_part.isFirst === false);
  const emitQuestionNumber = showQuestionNumber && !isSplitContinuation;
  const numberAbove = showQuestionNumber && questionNumberPlacement === 'above';
  const computedAboveNumberFontPt = (Number(stemSizePt || 11) + 1) * 1.21;
  const aboveNumberBaseFontPt = (
    Number.isFinite(Number(aboveNumberFontPtOverride)) && Number(aboveNumberFontPtOverride) > 0
      ? Number(aboveNumberFontPtOverride)
      : computedAboveNumberFontPt
  );
  const aboveNumberFontPt = (aboveNumberBaseFontPt + 1.0).toFixed(2);
  const aboveNumberLeadPt = (Number(aboveNumberFontPt) * 1.08).toFixed(2);
  const questionFontSizePt = Math.max(7, Number(stemSizePt) || 11);
  const questionLeadPt = Math.max(questionFontSizePt * 1.18, questionFontSizePt + 1).toFixed(2);
  // stem 과 stemLineAligns 를 함께 정규화: `[문단:가운데]` 같은 인라인 정렬 마커를
  // plain `[문단]` 으로 바꾸고 속성은 stemLineAligns 에 이식한다. meta 경로(HWPX
  // 추출기가 원본 HWPX textAlign 을 담아둔 값)도 함께 읽어 최종 정렬값을 결정한다.
  const isMixedImageChoice = isMixedImageChoiceQuestion(question);
  // 혼합 선지(텍스트+그림)는 일반 이미지 선지 분기보다 우선한다. is_image_choice_question
  //   플래그가 함께 켜져 있어도 혼합으로 판정되면 텍스트를 보존하는 혼합 렌더를 사용한다.
  const isImageChoice = !isMixedImageChoice && isImageChoiceQuestion(question);
  const mixedChoiceStemFigureCount = isMixedImageChoice
    ? ((String(question?.stem || '').match(FIGURE_MARKER_RE) || []).length)
    : 0;
  // 본문 그림 + 이미지 선지(그림 선지)가 공존하는 경우: stem 의 그림 마커 개수를 세어
  //   앞쪽 N개 그림은 본문 그림으로 그대로 렌더링하고, 그 이후 5개를 선지 ①~⑤ 로 매핑한다.
  //   본문 그림이 없는 일반 이미지 선지(N=0)는 기존처럼 마커를 제거하고 figurePaths[0..4] 사용.
  const imageChoiceStemFigureCount = isImageChoice
    ? ((String(question?.stem || '').match(FIGURE_MARKER_RE) || []).length)
    : 0;
  const rawStemForSet = (() => {
    const src = (isImageChoice && imageChoiceStemFigureCount === 0)
      ? stripImageChoiceFigureMarkers(question?.stem || '')
      : (question?.stem || '');
    const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
    const delivery = meta.delivery_unit && typeof meta.delivery_unit === 'object' ? meta.delivery_unit : {};
    const model = meta.set_model && typeof meta.set_model === 'object' ? meta.set_model : {};
    const isIndSet =
      String(delivery.delivery_type || '').trim() === 'independent_item' ||
      String(model.set_type || '').trim() === 'independent_set';
    const commonStem = String(
      delivery.common_stem || model.common_stem || model.commonStem || '',
    ).trim();
    if (!isIndSet || !commonStem || question?.__is_common_stem_block === true) return src;
    const escaped = commonStem.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const stripped = String(src || '')
      .replace(new RegExp(`^\\s*${escaped}\\s*(?:\\[문단\\]\\s*)*`), '')
      .trim();
    return stripped;
  })();
  const rawStem = rawStemForSet;
  const metaAligns = (() => {
    const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
    if (Array.isArray(meta.stem_line_aligns)) return meta.stem_line_aligns;
    if (Array.isArray(meta.stemLineAligns)) return meta.stemLineAligns;
    if (Array.isArray(question?.stemLineAligns)) return question.stemLineAligns;
    return [];
  })();
  const normalizedAlign = applyInlineAlignmentMarkers(rawStem, metaAligns);
  const stem = normalizedAlign.stem;
  const stemLineAlignsResolved = normalizedAlign.stemLineAligns;
  const equations = question?.equations || [];
  const qMode = mode
    || question?.mode
    || question?.questionMode
    || question?.export_mode
    || question?.exportMode
    || 'objective';
  const choices = qMode === 'objective' ? resolveRenderableChoices(question) : [];
  const figurePaths = question?.figure_local_paths || [];
  const figureInfos = Array.isArray(question?.figure_local_infos)
    ? question.figure_local_infos
    : [];
  // 그림 선지는 figure_index 로 자리를 찾는다. 배열을 앞에서 당기면
  // 가운데 번호를 비웠을 때 뒤 선지가 앞으로 밀린다.
  function figurePathForFigureIndex(figureIndex) {
    const wanted = Number(figureIndex);
    if (!Number.isInteger(wanted) || wanted <= 0) return '';
    let sawIndex = false;
    for (let i = 0; i < figureInfos.length; i += 1) {
      const infoIndex = Number(figureInfos[i]?.figureIndex);
      if (!Number.isInteger(infoIndex) || infoIndex <= 0) continue;
      sawIndex = true;
      if (infoIndex === wanted && figurePaths[i]) return figurePaths[i];
    }
    // figure_index 가 있으면 빈 번호는 비운다. 배열 위치로 당기면
    // ③을 비웠을 때 ④ 그림이 ③ 자리에 들어간다.
    if (sawIndex) return '';
    const positional = wanted - 1;
    return positional >= 0 && positional < figurePaths.length
      ? figurePaths[positional]
      : '';
  }
  const figureLayout = resolveFigureLayout(question, stemSizePt);
  const layoutItems = Array.isArray(figureLayout?.items) ? figureLayout.items : [];
  const figureGroups = Array.isArray(figureLayout?.groups) ? figureLayout.groups : [];
  // [DEBUG] 렌더 진입 시점의 layout/scale 관찰 로그. 표/그림 설정이 실제 DB → 렌더러로
  //        전달됐는지를 한눈에 확인하기 위함. 진단 후 필요 시 제거 가능.
  if (process.env.PB_RENDER_DEBUG === '1'
      || (question?.meta && (question.meta.figure_layout || question.meta.table_scales || question.meta.table_layout))) {
    try {
      const metaSnap = question?.meta && typeof question.meta === 'object'
        ? question.meta : {};
      const flSummary = metaSnap.figure_layout && typeof metaSnap.figure_layout === 'object'
        ? {
            items: Array.isArray(metaSnap.figure_layout.items)
              ? metaSnap.figure_layout.items.length : 0,
            groups: Array.isArray(metaSnap.figure_layout.groups)
              ? metaSnap.figure_layout.groups.map((g) => ({
                  type: g?.type,
                  n: Array.isArray(g?.members) ? g.members.length : 0,
                  members: Array.isArray(g?.members) ? g.members : [],
                }))
              : [],
          }
        : null;
      const resolvedGroupsSummary = figureGroups.map((g) => ({
        type: g.type,
        members: g.members,
      }));
      console.log(
        `[xelatex:render] q=${question?.question_number || question?.id || '?'} `
        + `metaFigLayout=${JSON.stringify(flSummary)} `
        + `resolvedGroups=${JSON.stringify(resolvedGroupsSummary)} `
        + `tableScales=${JSON.stringify(metaSnap.table_scales || null)} `
        + `tableScaleDefault=${JSON.stringify(metaSnap.table_scale_default || null)} `
        + `tableLayout=${JSON.stringify(metaSnap.table_layout || null)}`,
      );
    } catch (e) {
      console.warn('[xelatex:render] debug log failed:', e?.message || e);
    }
  }
  const layoutByAssetKey = new Map();
  for (const it of layoutItems) {
    if (it?.assetKey) layoutByAssetKey.set(String(it.assetKey), it);
  }
  // HWPX binaryItemIDRef → 이 문항의 local figure 인덱스(0-based) 룩업.
  //   figure_worker 가 각 asset 에 item_id 를 박아두었고, hydrateFiguresForXeLatex 가
  //   figure_local_infos[i].itemId 에 그대로 흘려준다. 본문의 [[PB_FIG_<id>]] 토큰은
  //   이 맵으로 직접 해결되어 "토큰 → 파일" 이 1:1 로 확정된다.
  //   - 같은 ID 가 여러 번 등장하면 같은 asset 을 반복 사용 (의도된 중복 참조).
  //   - 매핑이 없으면 plain 마커처럼 positional fallback.
  const itemIdToLocalIdx = new Map();
  for (let i = 0; i < figureInfos.length; i += 1) {
    const id = String(figureInfos[i]?.itemId || '').trim();
    if (id && !itemIdToLocalIdx.has(id)) itemIdToLocalIdx.set(id, i);
  }
  let figIdx = 0;
  // 이미 방출한 local figure 인덱스 집합. positional fallback 이 token 경로로 이미 나간
  //   figure 를 중복 방출하지 않도록 하고, trailing fallback 루프의 "누락된 figure" 재방출도
  //   이 집합 기준으로 판단한다.
  const emittedFigIdxs = new Set();
  // figIdx → assetKey 시퀀스를 미리 계산해 두어 그룹 매칭에 사용한다.
  //  - figure_local_infos 가 있으면 그쪽 assetKey 를 우선 사용
  //  - 없으면 ord:N (N = 1-based) 로 폴백
  const figureTotalCount = Math.max(
    figurePaths.length,
    figureInfos.length,
    layoutItems.length,
  );
  const seqAssetKeys = [];
  for (let i = 0; i < figureTotalCount; i += 1) {
    const info = figureInfos[i];
    if (info?.assetKey) {
      seqAssetKeys.push(String(info.assetKey));
    } else if (info?.figureIndex) {
      seqAssetKeys.push(`idx:${info.figureIndex}`);
    } else {
      seqAssetKeys.push(`ord:${i + 1}`);
    }
  }

  // 그룹 시작 figIdx → { members: [figIdx...], gap: em } 맵. "연속된 figIdx 들의 assetKey 집합"
  // 이 group.members 집합과 정확히 일치하는 경우만 그룹 방출 후보로 등록한다.
  // (group.members 순서는 UI 저장 시 정렬될 수 있어 순서 비교 대신 집합 비교.)
  const groupByStartFigIdx = new Map();
  if (figureGroups.length > 0 && seqAssetKeys.length >= 2) {
    const keyToSeqIdx = new Map();
    seqAssetKeys.forEach((k, idx) => {
      if (!keyToSeqIdx.has(k)) keyToSeqIdx.set(k, idx);
    });
    for (const g of figureGroups) {
      if (!g || g.type !== 'horizontal') continue;
      const members = Array.isArray(g.members) ? g.members : [];
      if (members.length < 2) continue;
      const memberIdxs = members
        .map((m) => keyToSeqIdx.get(String(m)))
        .filter((n) => Number.isInteger(n));
      if (memberIdxs.length !== members.length) continue;
      const sorted = [...memberIdxs].sort((a, b) => a - b);
      // 연속성 검사: sorted[k] === sorted[0] + k
      let contiguous = true;
      for (let k = 1; k < sorted.length; k += 1) {
        if (sorted[k] !== sorted[0] + k) { contiguous = false; break; }
      }
      if (!contiguous) continue;
      const start = sorted[0];
      groupByStartFigIdx.set(start, {
        members: sorted,
        gap: Number.isFinite(g.gap) ? g.gap : 0.5,
      });
    }
  }
  // 이미 그룹으로 방출 "예약" 된 figIdx (그룹 첫 멤버 외의 멤버들). 해당 figIdx 의 마커를
  // 만나면 빈 문자열로 치환해 중복 출력 방지.
  const figIdxConsumedByGroup = new Set();
  for (const g of groupByStartFigIdx.values()) {
    for (let k = 1; k < g.members.length; k += 1) figIdxConsumedByGroup.add(g.members[k]);
  }
  // 박스 내부 어울림은 그림 마커를 정상적으로 소비하되, 마커 위치에 블록 그림을
  // 직접 방출하지 않고 박스 전체 본문을 감싸는 측정 기반 wrap 으로 한 번만 렌더한다.
  const suppressedInlineBoxFigIdxs = new Set();

  function layoutForIndex(i) {
    const info = figureInfos[i];
    if (info?.assetKey && layoutByAssetKey.has(info.assetKey)) {
      return layoutByAssetKey.get(info.assetKey);
    }
    const ordKey = `ord:${i + 1}`;
    if (layoutByAssetKey.has(ordKey)) return layoutByAssetKey.get(ordKey);
    if (info?.figureIndex) {
      const idxKey = `idx:${info.figureIndex}`;
      if (layoutByAssetKey.has(idxKey)) return layoutByAssetKey.get(idxKey);
    }
    return null;
  }

  // 선지 아래 그림(figure_layout position 'below-choices'): 원본이 "본문 → 선지 → 그림" 순서인 문항.
  //   본문 흐름(그림 자리, 본문 끝 보충)에서는 찍지 않고 선지를 찍은 뒤에 찍는다.
  //   글자 선지를 찍지 않는 문항(주관식, 그림 선지, 빈칸 선지)과 가로 묶음에 든 그림은 본문 아래 그림으로 둔다.
  const belowChoiceFigIdxs = new Set();
  const deferredBelowChoiceFigs = [];
  if (choices.length > 0 && !isImageChoice && !isMixedImageChoice && !isBlankChoiceQuestion(question)) {
    const groupedFigIdxs = new Set(figIdxConsumedByGroup);
    for (const g of groupByStartFigIdx.values()) groupedFigIdxs.add(g.members[0]);
    for (let i = 0; i < figurePaths.length; i += 1) {
      if (!figurePaths[i] || groupedFigIdxs.has(i)) continue;
      if (String((layoutForIndex(i) || {}).position || '').toLowerCase() === 'below-choices') {
        belowChoiceFigIdxs.add(i);
      }
    }
  }
  function deferBelowChoiceFigure(i) {
    if (!deferredBelowChoiceFigs.includes(i)) deferredBelowChoiceFigs.push(i);
  }

  function figureIncludeExpr(i) {
    const p = figurePaths[i];
    if (!p) return null;
    const normalized = String(p).replace(/\\/g, '/');
    const layout = layoutForIndex(i) || {};
    const widthEmRaw = Number.isFinite(layout.widthEm) ? Number(layout.widthEm) : 20;
    const widthEm = Math.max(2, Math.min(50, widthEmRaw));
    const widthExpr = `${widthEm.toFixed(2)}em`;
    // 엔진 그림은 제 크기로 찍지만, 단이 그보다 좁으면(A4 2단 등) 단 폭까지만 비례해서 줄인다.
    const engineFigure = figureInfos[i]?.engineFigure || null;
    const fitColumn = engineFigure ? ',max width=\\linewidth,keepaspectratio' : '';
    // 그리는 글(TikZ)까지 받아 둔 엔진 그림은 이 문서 안에서 조판한다(글자가 본문 글꼴로 찍힌다).
    const tikzPath = String(engineFigure?.tikzPath || '').replace(/\\/g, '/');
    const include = tikzPath
      ? `\\YggEngineFigure{${widthExpr}}{${tikzPath}}{${normalized}}`
      : `\\includegraphics[width=${widthExpr}${fitColumn}]{${normalized}}`;
    return {
      widthEm,
      widthExpr,
      include,
    };
  }

  function safeFigureOffsetX(layout) {
    const raw = Number.isFinite(layout?.offsetXEm) ? Number(layout.offsetXEm) : 0;
    const anchor = String(layout?.anchor || 'center').toLowerCase();
    const position = String(layout?.position || '').toLowerCase();
    if (anchor === 'left' || position === 'inline-left') {
      return Math.max(0, raw);
    }
    if (anchor === 'right' || position === 'inline-right') {
      return Math.min(0, raw);
    }
    return raw;
  }

  function inlineFigureOccupiedWidthEm(widthEm, offsetX) {
    const base = Math.max(2, Math.min(50, Number(widthEm) || 20));
    const extra = Math.abs(Number(offsetX) || 0);
    return Math.max(2, Math.min(60, base + extra));
  }

  function estimateFigureWrapLineCount(i, widthEm) {
    const info = figureInfos[i] || {};
    const widthPx = Number(info.widthPx || info.width_px || info.width || 0);
    const heightPx = Number(info.heightPx || info.height_px || info.height || 0);
    if (!Number.isFinite(widthPx) || !Number.isFinite(heightPx) || widthPx <= 0 || heightPx <= 0) {
      return 0;
    }
    const heightEm = Math.max(0.1, (Math.max(2, Number(widthEm) || 20) * heightPx) / widthPx);
    return Math.max(2, Math.min(16, Math.ceil(heightEm / 1.70)));
  }

  // 배치 상자의 세로 미세 이동(본문 옆 배치용): 그림이 차지하는 자리는 그대로 두고 그림만 offsetYEm 만큼 내린다.
  //   자리가 그대로라 좁혀 찍는 줄 수와 뒤따르는 본문 위치는 바뀌지 않는다.
  function verticallyShiftedInclude(include, layout) {
    const offsetY = Number.isFinite(layout?.offsetYEm) ? Number(layout.offsetYEm) : 0;
    if (Math.abs(offsetY) <= 1e-3) return include;
    return `\\raisebox{${(-offsetY).toFixed(2)}em}[\\height][\\depth]{${include}}`;
  }

  // 자유 배치(position: 'free'): 그림 자리의 본문 왼쪽 끝에서 (offsetXEm, offsetYEm) 에 그림의 왼쪽 위를 놓는다.
  //   본문 흐름에는 reserveEm 만큼만 자리를 차지한다(0 이면 차지하지 않는다).
  function renderFreeFigureLatex(i, expr, layout) {
    const x = Number.isFinite(layout.offsetXEm) ? Number(layout.offsetXEm) : 0;
    const y = Number.isFinite(layout.offsetYEm) ? Number(layout.offsetYEm) : 0;
    const reserve = Number.isFinite(layout.reserveEm) ? Math.max(0, Number(layout.reserveEm)) : 0;
    const box = `\\YggFreeBox{${x.toFixed(2)}em}{${y.toFixed(2)}em}{${expr.include}}`;
    const space = reserve > 1e-3 ? `\n\\vspace*{${reserve.toFixed(2)}em}` : '';
    return `\n${box}${space}\n`;
  }

  function renderFigureLatex(i) {
    const expr = figureIncludeExpr(i);
    if (!expr) return '';
    const layout = layoutForIndex(i) || {};
    if (String(layout.position || '').toLowerCase() === 'free') {
      return renderFreeFigureLatex(i, expr, layout);
    }
    const anchor = String(layout.anchor || 'center').toLowerCase();
    const offsetX = safeFigureOffsetX(layout);
    const offsetY = Number.isFinite(layout.offsetYEm) ? Number(layout.offsetYEm) : 0;
    const hOffset = Math.abs(offsetX) > 1e-3 ? `\\hspace*{${offsetX.toFixed(2)}em}` : '';
    const vOffsetPre = offsetY > 1e-3 ? `\\vspace*{${offsetY.toFixed(2)}em}` : '';
    const vOffsetPost = offsetY < -1e-3 ? `\\vspace*{${offsetY.toFixed(2)}em}` : '';
    // 그림 하단 잘림은 렌더러의 그림 정규화(normalizeFigureAssetForXeLatex)에서 하단에
    //   흰색 여백을 덧붙여 방지한다(이미지 가장자리에 내용이 닿지 않게 함).
    const include = expr.include;
    let body;
    if (anchor === 'left') {
      body = `\\par\\noindent ${hOffset}${include}\\par`;
    } else if (anchor === 'right') {
      body = `\\par\\noindent\\hfill${include}${hOffset}\\par`;
    } else {
      body = `\\par\\noindent{\\hfill${hOffset}${include}\\hfill\\null}\\par`;
    }
    const pre = vOffsetPre ? `\n${vOffsetPre}` : '';
    const post = vOffsetPost ? `\n${vOffsetPost}` : '';
    return `${pre}\n${body}${post}\n`;
  }

  // ── inline-text(글 중간) 그림: 본문 줄 흐름 안에 그대로 삽입 ──
  const INLINE_FIG_SENTINEL_PREFIX = '\u0000YGGINLFIG';
  function inlineFigureSentinel(i) {
    return `${INLINE_FIG_SENTINEL_PREFIX}${i}\u0000`;
  }
  function inlineFigureSplitRegex() {
    return /\u0000YGGINLFIG(\d+)\u0000/g;
  }
  function renderInlineTextFigureLatex(i) {
    return inlineTextFigureTex(figurePaths[i], layoutForIndex(i)?.heightEm);
  }
  function isInlineTextFigureIndex(i) {
    const layout = layoutForIndex(i) || {};
    return String(layout.position || '').toLowerCase() === 'inline-text';
  }
  // aligned 줄 끝(\\ 바로 앞)의 inline-text 그림: 줄 높이를 늘리지 않게 높이를 지우고, offsetYEm 만큼 내려
  //   원본처럼 두 줄 사이(변형 화살표 등)에 둘 수 있다. 표시 순서는 replaceFigureMarkersTextPath 와 같다.
  function alignedRowFigureLatex(marker) {
    const token = String(marker || '').match(/\[\[PB_FIG_([^\]]+)\]\]/);
    let i;
    if (token) {
      i = itemIdToLocalIdx.get(String(token[1]).trim());
      if (!Number.isInteger(i)) return null;
    } else {
      i = figIdx;
      while (emittedFigIdxs.has(i)) i += 1;
    }
    if (!isInlineTextFigureIndex(i) || !figurePaths[i]) return null;
    figIdx = token ? figIdx + 1 : i + 1;
    emittedFigIdxs.add(i);
    const layout = layoutForIndex(i) || {};
    const heightEm = Math.max(0.35, Math.min(8, Number.isFinite(layout.heightEm) ? Number(layout.heightEm) : 1.6));
    const offsetY = Math.max(-4, Math.min(4, Number.isFinite(layout.offsetYEm) ? Number(layout.offsetYEm) : 0));
    const offsetX = Math.max(0, Math.min(10, Number.isFinite(layout.offsetXEm) ? Number(layout.offsetXEm) : 0));
    const normalized = String(figurePaths[i]).replace(/\\/g, '/');
    const include = `\\includegraphics[height=${heightEm.toFixed(2)}em]{${normalized}}`;
    // 새 열(&&)에 넣어 여러 줄의 그림이 한 세로줄에 맞는다.
    return `&&\\quad\\mbox{\\hspace*{${offsetX.toFixed(2)}em}\\smash{\\raisebox{\\dimexpr-0.5\\height+0.5ex-${offsetY.toFixed(2)}em\\relax}{${include}}}}`;
  }

  function replaceFigureMarkersTextPath(text) {
    return text.replace(FIGURE_MARKER_RE, (_match, capturedItemId) => {
      const trimmedId = capturedItemId ? String(capturedItemId).trim() : '';
      const resolvedIdx = trimmedId ? itemIdToLocalIdx.get(trimmedId) : undefined;
      let i;
      if (Number.isInteger(resolvedIdx)) {
        i = resolvedIdx;
        figIdx += 1;
      } else {
        while (emittedFigIdxs.has(figIdx)) figIdx += 1;
        i = figIdx;
        figIdx += 1;
      }
      const alreadyEmitted = emittedFigIdxs.has(i);
      emittedFigIdxs.add(i);
      if (figIdxConsumedByGroup.has(i)) return '';
      if (belowChoiceFigIdxs.has(i)) {
        deferBelowChoiceFigure(i);
        return '';
      }
      if (isInlineTextFigureIndex(i)) return inlineFigureSentinel(i);
      const group = groupByStartFigIdx.get(i);
      if (group && !alreadyEmitted) return renderFigureGroupLatex(group);
      return renderFigureLatex(i);
    });
  }

  let probeInlineFigIdx = 0;
  const probeInlineEmitted = new Set();
  function probeFigureMarkerDecision(token) {
    const m = String(token || '').match(/\[\[PB_FIG_([^\]]+)\]\]/);
    let i;
    if (m) {
      const id = String(m[1]).trim();
      const resolved = itemIdToLocalIdx.get(id);
      probeInlineFigIdx += 1;
      if (!Number.isInteger(resolved)) return 'block';
      i = resolved;
    } else {
      while (probeInlineEmitted.has(probeInlineFigIdx)) probeInlineFigIdx += 1;
      i = probeInlineFigIdx;
      probeInlineFigIdx += 1;
    }
    probeInlineEmitted.add(i);
    return isInlineTextFigureIndex(i) ? 'inline' : 'block';
  }

  function resolveFigureIndexForSegment(sIdx, segText) {
    const tokenMatch = String(segText || '').match(/\[\[PB_FIG_([^\]]+)\]\]/);
    if (tokenMatch) {
      const id = String(tokenMatch[1] || '').trim();
      const resolved = itemIdToLocalIdx.get(id);
      figIdx += 1;
      if (Number.isInteger(resolved)) return resolved;
    }
    while (emittedFigIdxs.has(figIdx)) figIdx += 1;
    const resolved = figIdx;
    figIdx += 1;
    return resolved;
  }

  function renderTextSegmentInlineLatex(seg) {
    const lines = Array.isArray(seg?.lines) ? seg.lines : [];
    const out = [];
    let pendingEmpty = 0;
    for (let rawIdx = 0; rawIdx < lines.length; rawIdx += 1) {
      const alignedEnd = alignedEnvironmentEndIndex(lines, rawIdx);
      if (alignedEnd > rawIdx) {
        const block = renderStandaloneMathEnvironmentBlock(
          lines.slice(rawIdx, alignedEnd + 1),
          { rowFigure: alignedRowFigureLatex },
        );
        if (block) {
          if (out.length > 0 || pendingEmpty > 0) {
            out.push('\\par');
            if (pendingEmpty > 0) {
              out.push(`\\vspace{${(0.4 * pendingEmpty).toFixed(2)}em}`);
            }
          }
          pendingEmpty = 0;
          out.push(block);
          rawIdx = alignedEnd;
          continue;
        }
      }
      const rawLine = lines[rawIdx];
      const raw = String(rawLine || '');
      if (SUBQ_MARKER_LINE_RE.test(raw)) {
        if (out.length > 0) out.push('\\par');
        pendingEmpty = 0;
        continue;
      }
      const stripped = raw.replace(PARAGRAPH_MARKER_RE, '').trim();
      if (!stripped) {
        const matches = raw.match(PARAGRAPH_MARKER_RE);
        pendingEmpty += matches ? matches.length : 1;
        continue;
      }
      const subLines = raw.split(PARAGRAPH_MARKER_RE);
      for (const subRaw of subLines) {
        const sub = subRaw.trim();
        if (!sub) {
          pendingEmpty += 1;
          continue;
        }
        if (out.length > 0 || pendingEmpty > 0) {
          out.push('\\par');
          if (pendingEmpty > 0) {
            out.push(`\\vspace{${(0.4 * pendingEmpty).toFixed(2)}em}`);
          }
        }
        pendingEmpty = 0;
        // wrap(어울림) 본문 안에도 inline-text(글 중간) 그림이 섞여 있을 수 있다.
        // 일반 본문 경로와 동일하게 [그림] 마커를 sentinel 로 치환한 뒤 resolver 로
        // 글자 흐름 안에 끼워넣는다. (마커는 figIdx 를 순서대로 소비한다.)
        const withFigs = replaceFigureMarkersTextPath(sub);
        let rendered = renderStemTextLine(withFigs, equations, '', {
          fontSizePt: questionFontSizePt,
          inlineFigureResolver: (figI) => renderInlineTextFigureLatex(figI),
        });
        rendered = rendered.replace(
          inlineFigureSplitRegex(),
          (_m, n) => renderInlineTextFigureLatex(Number(n)),
        );
        if (rendered.trim()) out.push(rendered);
      }
    }
    return out.join('\n');
  }

  function estimateTextWrapLines(seg, contentWidthFrac = 0.55) {
    const lines = Array.isArray(seg?.lines) ? seg.lines : [];
    const charsPerLine = Math.max(10, Math.round(34 * Math.max(0.25, Math.min(0.85, contentWidthFrac))));
    let count = 0;
    for (const rawLine of lines) {
      const raw = String(rawLine || '');
      if (SUBQ_MARKER_LINE_RE.test(raw)) continue;
      const stripped = raw.replace(PARAGRAPH_MARKER_RE, '').trim();
      if (!stripped) {
        count += 1;
        continue;
      }
      const parts = raw.split(PARAGRAPH_MARKER_RE).map((v) => v.trim()).filter(Boolean);
      for (const part of parts) {
        const plain = part
          .replace(/\[\[PB_FIG_[^\]]+\]\]/g, '')
          .replace(/\[(?:그림|도형|도표|표)\]/g, '')
          .replace(/\\[a-zA-Z]+(?:\{[^}]*\})?/g, 'x')
          .trim();
        count += Math.max(1, Math.ceil(Array.from(plain).length / charsPerLine));
      }
    }
    return Math.max(1, count);
  }

  function renderLegacyInlineFigureWithTextLatex(i, textSeg, position, preRenderedText = null) {
    const expr = figureIncludeExpr(i);
    if (!expr) return '';
    const text = (preRenderedText != null ? preRenderedText : renderTextSegmentInlineLatex(textSeg)).trim();
    if (!text) return renderFigureLatex(i);
    const gap = '0.90em';
    const figWidth = expr.widthExpr;
    const textWidth = `\\dimexpr\\linewidth-${figWidth}-${gap}\\relax`;
    const figBox = `\\begin{minipage}[t]{${figWidth}}\\vspace{0pt}\\noindent ${expr.include}\\end{minipage}`;
    const textBox = `\\begin{minipage}[t]{${textWidth}}\\vspace{0pt}\\noindent ${text}\\end{minipage}`;
    if (position === 'inline-right') {
      return `\\par\\noindent${textBox}\\hspace{${gap}}${figBox}\\par\n`;
    }
    return `\\par\\noindent${figBox}\\hspace{${gap}}${textBox}\\par\n`;
  }

  // 소문항 본문 + 좌/우 그림 어울림 전용 렌더.
  //   wrapfigure 는 parshape 를 써서 소문항의 \hangindent(번호 정렬·둘째 줄 들여쓰기)
  //   와 충돌하므로, 소문항 wrap 은 좌우 minipage 로 배치한다. 두 박스 폭 합을
  //   \linewidth 보다 작게 잡고 \hfill 로 그림을 바깥쪽 끝에 붙여, 정확히 \linewidth
  //   일 때 둘째 박스가 다음 줄로 밀리는 현상을 막는다.
  function renderSubQuestionInlineFigureLatex(i, preRenderedText, position, subQ = 0) {
    const expr = figureIncludeExpr(i);
    if (!expr) return '';
    const text = String(preRenderedText || '').trim();
    if (!text) return renderFigureLatex(i);
    const figWidth = expr.widthExpr;
    // 다른 소문항 본문과 같은 들여쓰기(보이지 않는 "(N)" 폭)를 왼쪽에 둔다.
    const indented = Number.isInteger(subQ) && subQ > 0;
    const textWidth = indented
      ? `\\dimexpr\\linewidth-\\wd0-${figWidth}-1.20em\\relax`
      : `\\dimexpr\\linewidth-${figWidth}-1.20em\\relax`;
    const textBox = `\\begin{minipage}[t]{${textWidth}}\\vspace{0pt}\\noindent ${text}\\end{minipage}`;
    const figBox = `\\begin{minipage}[t]{${figWidth}}\\vspace{0pt}\\noindent ${verticallyShiftedInclude(expr.include, layoutForIndex(i))}\\end{minipage}`;
    const row = position === 'inline-left'
      ? `${figBox}\\hfill ${textBox}`
      : `${textBox}\\hfill ${figBox}`;
    if (!indented) return `\\par\\noindent ${row}\\par\n`;
    return `\\par{\\setbox0=\\hbox{\\hspace{0.5em}(${subQ})\\hspace{1em}}\\noindent\\hspace*{\\wd0}${row}\\par}\n`;
  }

  // splitForContinuation: 그림 뒤 문단도 그림 옆에 이어 찍을 때 쓴다. 어울림 글의 끝을 닫지 않은 앞부분(head)과
  //   닫는 뒷부분(tail)을 따로 돌려준다. 호출한 쪽이 그 사이에 이어질 문단을 넣는다.
  function renderInlineFigureWithTextLatex(i, textSeg, position, preRenderedText = null, { splitForContinuation = false } = {}) {
    if (useLegacyInlineWrapMode()) {
      return renderLegacyInlineFigureWithTextLatex(i, textSeg, position, preRenderedText);
    }
    const expr = figureIncludeExpr(i);
    if (!expr) return '';
    const text = (preRenderedText != null ? preRenderedText : renderTextSegmentInlineLatex(textSeg)).trim();
    if (!text) return renderFigureLatex(i);
    const layout = layoutForIndex(i) || {};
    const offsetX = safeFigureOffsetX(layout);
    const side = position === 'inline-right' ? 'r' : 'l';
    const widthEm = Math.max(2, Math.min(50, Number(expr.widthEm) || 20));
    const occupiedWidthEm = inlineFigureOccupiedWidthEm(widthEm, offsetX);
    const occupiedWidthExpr = `${occupiedWidthEm.toFixed(2)}em`;
    // 본문과 그림 사이 여백(columnsep). 사용자 요청: 오른쪽 어울림의 좌/우(본문↔그림)
    //   여백을 "0.5줄"(0.5\baselineskip)로 통일. 0 이면 본문 줄 끝 글자가 그림에 딱
    //   붙으므로 항상 확보한다. (오른쪽 float 은 그림 왼쪽 여백이 됨)
    const figureWrapGapTex = Number.isFinite(layout.gapEm)
      ? `${Math.max(0, Number(layout.gapEm)).toFixed(2)}em`
      : '0.5\\baselineskip';
    // offsetX moves inline figures toward the text column. Reserve the moved
    // visual footprint, then place the image against the inner edge.
    const objectAlign = position === 'inline-right' ? 'l' : 'r';
    const object = `\\makebox[\\linewidth][${objectAlign}]{${verticallyShiftedInclude(expr.include, layout)}}`;
    // 본문 줄 수는 TeX 에서 직접 측정한다(JS 추정은 짧은 본문에서 과대평가 → 그림이 선지와
    // 겹치는 원인이었음). \YggMeasuredWrapAuto 가 본문/그림 하단 중 더 아래를 기준으로 정렬.
    const wrapOpen = `\\YggMeasuredWrapAuto{${side}}{${occupiedWidthExpr}}{${figureWrapGapTex}}{${object}}{${text}`;
    const forcedLines = Number.isInteger(layout.wrapLines) ? Math.max(2, Math.min(16, layout.wrapLines)) : 0;
    // 엔진 그림은 본문의 실제 줄 간격으로 줄 수를 세고 그림 아래에 1/3줄을 둔다(원본 그림은 예전 그대로).
    const tight = figureInfos[i]?.engineFigure ? ['\\YggWrapTight=1\\relax\n', '\\YggWrapTight=0\\relax\n'] : ['', ''];
    const head = `${tight[0]}${forcedLines > 0 ? `\\YggWrapForceLines=${forcedLines}\\relax\n` : ''}${wrapOpen}`;
    const tail = `}\n${forcedLines > 0 ? '\\YggWrapForceLines=0\\relax\n' : ''}${tight[1]}`;
    return splitForContinuation ? { head, tail } : `${head}${tail}`;
  }

  function renderLegacyInlineTableWithTextLatex(rows, scale, layout, textSeg, position) {
    if (!Array.isArray(rows) || rows.length === 0) return '';
    const text = renderTextSegmentInlineLatex(textSeg).trim();
    if (!text) return renderTableLatex(rows, equations, scale, stemSizePt, layout);
    const rawTableWidthFrac = tableWidthFraction(rows, scale);
    const tableWidthFrac = Math.max(0.24, Math.min(0.52, rawTableWidthFrac || 0.42));
    const tableWidth = `${tableWidthFrac.toFixed(2)}\\linewidth`;
    const gap = '0.90em';
    const textWidth = `\\dimexpr\\linewidth-${tableWidth}-${gap}\\relax`;
    const inlineTableLayout = {
      ...(layout || {}),
      position: 'below-stem',
      anchor: 'center',
    };
    const table = renderTableLatex(
      rows,
      equations,
      scale,
      stemSizePt,
      inlineTableLayout,
      { forceWidthFrac: 1.0, omitOuterPar: true },
    ).trim();
    if (!table) return '';
    const tableBox = `\\begin{minipage}[t]{${tableWidth}}\\vspace{0pt}${table}\\end{minipage}`;
    const textBox = `\\begin{minipage}[t]{${textWidth}}\\vspace{0pt}\\noindent ${text}\\end{minipage}`;
    if (position === 'inline-right') {
      return `\\par\\noindent${textBox}\\hspace{${gap}}${tableBox}\\par\n`;
    }
    return `\\par\\noindent${tableBox}\\hspace{${gap}}${textBox}\\par\n`;
  }

  function renderInlineTableWithTextLatex(rows, scale, layout, textSeg, position) {
    if (useLegacyInlineWrapMode()) {
      return renderLegacyInlineTableWithTextLatex(rows, scale, layout, textSeg, position);
    }
    if (!Array.isArray(rows) || rows.length === 0) return '';
    const text = renderTextSegmentInlineLatex(textSeg).trim();
    if (!text) return renderTableLatex(rows, equations, scale, stemSizePt, layout);
    const rawTableWidthFrac = tableWidthFraction(rows, scale);
    const tableWidthFrac = Math.max(0.24, Math.min(0.52, rawTableWidthFrac || 0.42));
    const tableWidth = `${tableWidthFrac.toFixed(2)}\\linewidth`;
    const inlineTableLayout = {
      ...(layout || {}),
      position: 'below-stem',
      anchor: 'center',
    };
    const table = renderTableLatex(
      rows,
      equations,
      scale,
      stemSizePt,
      inlineTableLayout,
      { forceWidthFrac: 1.0, omitOuterPar: true },
    ).trim();
    if (!table) return '';
    const side = position === 'inline-right' ? 'r' : 'l';
    const textLines = estimateTextWrapLines(textSeg, 1 - tableWidthFrac);
    return [
      `\\YggMeasuredWrapBegin{${side}}{${tableWidth}}{${table}}{1.80em}`,
      `\\noindent ${text}`,
      `\\YggMeasuredWrapEnd{${textLines}}`,
    ].join('\n') + '\n';
  }

  // 그룹(가로 배치) 전체를 한 줄 minipage 묶음으로 방출.
  // 각 멤버의 widthEm 을 그대로 존중해서 서로 다른 크기도 한 줄에 배치 가능.
  function renderFigureGroupLatex(group) {
    const gap = Number.isFinite(group?.gap) ? group.gap : 0.5;
    // 멤버 배치에 caption(그림 밑 설명)이 있으면 그림 줄 아래 설명 줄을 둔다(해설 카드의 가로 묶음).
    const captions = group.members.map((i) => String((layoutForIndex(i) || {}).caption || '').trim());
    if (captions.some(Boolean)) {
      const cells = [];
      group.members.forEach((i, k) => {
        const expr = figureIncludeExpr(i);
        if (!expr) return;
        cells.push({
          include: expr.include,
          captionTex: captions[k] ? smartTexLine(captions[k], equations) : '',
        });
      });
      return `${figureRowTex(cells, gap)}\n`;
    }
    const pieces = [];
    for (let k = 0; k < group.members.length; k += 1) {
      const i = group.members[k];
      const expr = figureIncludeExpr(i);
      if (!expr) continue;
      if (pieces.length > 0) {
        pieces.push(`\\hspace{${gap.toFixed(2)}em}`);
      }
      pieces.push(
        `\\begin{minipage}[c]{${expr.widthExpr}}\\centering ${expr.include}\\end{minipage}`,
      );
    }
    if (pieces.length === 0) return '';
    // 한 줄 \hbox 안에서 hfill 로 수평 중앙 정렬.
    return `\\par\\noindent\\hbox to \\linewidth{\\hfill${pieces.join('%\n')}\\hfill\\null}\\par\n`;
  }

  function renderImageChoicesLatex(figureOffset = 0) {
    const offset = Number.isInteger(figureOffset) && figureOffset > 0 ? figureOffset : 0;
    if (!Array.isArray(choices) || choices.length !== 5) return '';
    const choicePaths = [0, 1, 2, 3, 4].map((choicePos) => (
      figurePathForFigureIndex(choicePos + offset + 1)
    ));
    if (!choicePaths.some(Boolean)) return '';
    const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
    const rowsPref = String(meta.image_choice_layout?.rows || '').trim();
    const rowCount = rowsPref === '3' ? 3 : 2;
    const columnCount = rowCount === 3 ? 2 : 3;
    const groups = rowCount === 3
      ? [[0, 1], [2, 3], [4]]
      : [[0, 1, 2], [3, 4]];
    // 선지별 크기: figure_layout 의 widthEm(매니저앱 "선지 크기" 슬라이더)을 읽어
    //   기본폭(0.84/0.78\linewidth)에 비례 스케일로 반영한다. 기본 widthEm(15.5)을
    //   scale 1.0 으로 보고, 0.35~1.0 범위로 제한한다.
    const choiceWidthScale = (choicePos) => {
      const key = `idx:${choicePos + offset + 1}`;
      const item = Array.isArray(layoutItems)
        ? layoutItems.find((it) => it && it.assetKey === key)
        : null;
      const w = item && Number.isFinite(Number(item.widthEm)) ? Number(item.widthEm) : null;
      if (!w) return 1.0;
      return Math.max(0.35, Math.min(1.0, w / 15.5));
    };
    const lines = ['{\\setstretch{1.25}\\parskip=0pt'];
    for (const row of groups) {
      const cellWidth = rowCount === 3 ? 0.47 : 0.31;
      const baseImgFrac = rowCount === 3 ? 0.84 : 0.78;
      const cells = Array.from({ length: columnCount }, (_, pos) => {
        const idx = row[pos];
        if (!Number.isInteger(idx)) {
          return `\\begin{minipage}[t]{${cellWidth.toFixed(2)}\\linewidth}\\strut\\end{minipage}`;
        }
        const p = choicePaths[idx];
        if (!p) return '';
        const normalized = String(p).replace(/\\/g, '/');
        const label = typeof choices[idx] === 'string'
          ? (CIRCLED_DIGITS[idx] || String(idx + 1))
          : (String(choices[idx]?.label || '').trim() || CIRCLED_DIGITS[idx] || String(idx + 1));
        const imgWidth = `${(baseImgFrac * choiceWidthScale(idx)).toFixed(3)}\\linewidth`;
        const include = `\\includegraphics[width=${imgWidth},keepaspectratio]{${normalized}}`;
        // 하단 여유: raisebox 의 depth 를 이미지 실제 깊이보다 0.12em 더 잡아, 박스 경계/
        // baseline 그리드 반올림으로 이미지 마지막 래스터 줄이 잘려 보이는 현상을 방지한다.
        // (렌더러 자체는 이미지를 자르지 않으므로 시각적 안전망 성격의 미세 보정)
        return [
          `\\begin{minipage}[t]{${cellWidth.toFixed(2)}\\linewidth}`,
          `\\noindent ${escapeLatexText(label)}\\enspace`,
          `\\raisebox{\\dimexpr\\ht\\strutbox-\\height-0.55em\\relax}`
            + `[\\dimexpr\\ht\\strutbox-0.55em\\relax]`
            + `[\\dimexpr\\height-\\ht\\strutbox+0.55em+0.12em\\relax]{${include}}`,
          '\\end{minipage}',
        ].join('');
      }).filter(Boolean);
      if (cells.length > 0) {
        lines.push(`\\noindent\\hbox to \\linewidth{${cells.join('\\hfill')}\\hfill\\null}\\par`);
        lines.push('\\vspace{0.25\\baselineskip}');
      }
    }
    lines.push('}');
    return lines.join('\n');
  }

  // 텍스트(식)+그림이 섞인 선지(예: "2-x \leq x-2 ⇒ [수직선그림]") 렌더.
  //   각 선지를 한 줄로 세로 나열한다: ① <식> ⇒ <그림>.
  //   - 식은 smartTexLine 으로 렌더, 말미의 `\Rightarrow [그림]`/`[그림]` 마커는 제거.
  //   - 그림은 figurePaths[i+offset] 를 \vcenter 로 수식축에 맞춰 인라인 배치.
  //   - 그림 높이(em)는 meta.image_choice_layout.heightEm(없으면 2.6em)로 결정.
  function renderMixedImageChoicesLatex(figureOffset = 0) {
    const offset = Number.isInteger(figureOffset) && figureOffset > 0 ? figureOffset : 0;
    if (!Array.isArray(choices) || choices.length === 0) return '';
    const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
    const rawHeightEm = Number(meta.image_choice_layout?.heightEm);
    const heightEm = Number.isFinite(rawHeightEm)
      ? Math.max(1.6, Math.min(5.0, rawHeightEm))
      : 2.6;
    const lines = ['{\\setstretch{1.0}\\parskip=0pt\\lineskip=2pt\\parindent=0pt'];
    for (let i = 0; i < choices.length; i += 1) {
      const c = choices[i];
      const rawText = typeof c === 'string' ? c : (c?.text || '');
      const label = typeof c === 'string'
        ? (CIRCLED_DIGITS[i] || String(i + 1))
        : (String(c?.label || '').trim() || CIRCLED_DIGITS[i] || String(i + 1));
      const eqText = String(rawText)
        .replace(/\\Rightarrow\s*\[(?:그림|도형|도표)\]\s*$/u, '')
        .replace(FIGURE_MARKER_RE, '')
        .trim();
      const content = smartTexLine(eqText, equations);
      const p = figurePathForFigureIndex(i + offset + 1);
      let imgPart = '';
      if (p) {
        const normalized = String(p).replace(/\\/g, '/');
        const include = `\\includegraphics[height=${heightEm.toFixed(2)}em,keepaspectratio]{${normalized}}`;
        imgPart = `\\enspace$\\Rightarrow\\;\\vcenter{\\hbox{${include}}}$`;
      }
      lines.push(
        `\\hangindent=1.9em\\hangafter=1\\noindent\\makebox[1.7em][l]{${escapeLatexText(label)}}${content}${imgPart}\\par`,
      );
      if (i < choices.length - 1) lines.push('\\vspace{0.5em}');
    }
    lines.push('}');
    return lines.join('\n');
  }

  function replaceFigureMarkers(text) {
    return text.replace(FIGURE_MARKER_RE, (_match, capturedItemId) => {
      // capturedItemId 가 값이면 [[PB_FIG_<id>]] 토큰, null 이면 plain [그림] 마커.
      //   토큰 경로: itemId → local idx 직접 해결. figIdx 는 마커 위치 카운터로만 소비.
      //   plain 경로: 아직 방출되지 않은 figIdx 를 찾아 1개 소비.
      const trimmedId = capturedItemId ? String(capturedItemId).trim() : '';
      const resolvedIdx = trimmedId ? itemIdToLocalIdx.get(trimmedId) : undefined;

      let i;
      if (Number.isInteger(resolvedIdx)) {
        i = resolvedIdx;
        // 마커 위치 카운터(figIdx)는 "stem 상 마커 순서" 를 대변한다.
        //   그룹/gap 로직이 이 카운터에 의존하므로 매 마커마다 1씩 증가.
        figIdx += 1;
      } else {
        // 이미 token 경로로 먼저 방출된 idx 는 건너뛰어 중복 방지.
        while (emittedFigIdxs.has(figIdx)) figIdx += 1;
        i = figIdx;
        figIdx += 1;
      }

      // 이미 이 idx 를 한 번 방출한 경우(같은 itemId 를 가진 두 번째 토큰 등) — 그대로 다시 방출.
      //   단, 그룹 처리는 첫 번째 한 번만.
      const alreadyEmitted = emittedFigIdxs.has(i);
      emittedFigIdxs.add(i);

      if (suppressedInlineBoxFigIdxs.has(i)) return '';
      if (figIdxConsumedByGroup.has(i)) return '';
      if (belowChoiceFigIdxs.has(i)) {
        deferBelowChoiceFigure(i);
        return '';
      }
      const group = groupByStartFigIdx.get(i);
      if (group && !alreadyEmitted) return renderFigureGroupLatex(group);
      return renderFigureLatex(i);
    });
  }

  const parts = [];

  parts.push('\\begingroup');
  parts.push(`\\fontsize{${questionFontSizePt.toFixed(2)}pt}{${questionLeadPt}pt}\\selectfont`);
  // minipage/multicols 내부에서도 자간이 늘어나지 않도록 raggedright 의 파라미터를 명시.
  parts.push('\\rightskip=0pt plus 1fil\\relax');
  parts.push('\\parfillskip=0pt plus 1fil\\relax');
  parts.push('\\parindent=0pt');
  parts.push('\\tolerance=9999\\emergencystretch=0pt');
  parts.push(showQuestionNumber && !numberAbove ? '\\leftskip=1em' : '\\leftskip=0pt');

  // ─── (주의) 라벨 상단 padding 을 `\vspace*{Npt}` 로 구현하는 것은 불가 ───
  // 실측 결과: minipage[t][h][t] 의 vlist 첫 item 으로 `\vspace*` 를 넣으면
  //   \vspace* 명령 존재 자체(값이 0pt 이든 5pt 이든 무관)가 vtop baseline 재계산을
  //   트리거해 약 15pt 의 **상수** 수직 이동을 유발한다.
  //   - \vspace*{0pt} → labelbox yMin +15.4pt
  //   - \vspace*{5pt} → labelbox yMin +20.4pt  ( = 상수 15.4pt + 선형 5pt )
  // 따라서 "정확히 Npt 만 추가" 하는 수단으로 사용할 수 없어 기능을 제거한다.
  // 상단 여백을 조정하려면 overlay 의 제목페이지 VRuleStartY 오프셋(현재 28pt) 을 조정하거나
  // `\headheight` / `\headsep` 을 바꾸는 방식(간격 1:1 선형)이 권장된다.
  if (topPadPt > 0) {
    // 현재는 noop. 호출부 호환성을 위해 인자는 보존하되 아무 LaTeX 도 내지 않는다.
  }

  // ─── sectionLabel 라인 & 짝슬롯 첫-표시-라인 동기화 ───
  //
  // 목표:
  //   - 라벨이 있는 slot 의 "라벨 박스" 가 라벨이 없는 짝 slot 의 "문항번호 라인" 과
  //     수직 좌표상 정확히 같은 줄에 놓이게 한다.
  //
  // 구조:
  //   - 양쪽 slot 모두 minipage [t] 에서 시작. [t] 는 "첫 hbox 의 baseline" 을 외부 baseline
  //     과 일치시키므로, 첫 hbox 의 ht/dp 가 같으면 top edge 도 같아진다.
  //   - label 있는 slot : 첫 hbox = 라벨 박스 (fbox + 내부 컨텐츠)
  //     label 없는 slot : 첫 hbox = \vphantom{<라벨박스>} + \textbf{N.}... 
  //       → \vphantom 이 라벨 박스의 ht/dp 를 인자로부터 복사해 첫 줄의 ht/dp 를 라벨박스와
  //         동일하게 만든다.
  //
  // 중요(회피한 함정):
  //   - 과거 `\vspace*{5pt}\par` 를 라벨 앞에 넣으면 [t] minipage 의 "첫 줄 baseline = 외부
  //     baseline" 규칙이 깨져 좌측 slot 이 통째로 아래로 밀렸다 (측정 ~19pt). 따라서 상단
  //     vspace 는 제거. 상단 여백은 페이지 헤더 아래 공통 vspace 로 이미 확보됨.
  //   - \vphantom 인자는 "라벨 박스" 단독으로 둔다. 긴 stem 본문까지 포함시키면 hbox 내
  //     overfull 경고가 발생하고 일부 xetex 패턴에서 ht 전달이 불안정할 수 있다.
  //   - 라벨 박스 뒤에는 라벨-번호 시각적 간격을 위해 \vspace{10pt} 유지 (번호 라인만 내려감,
  //     라벨 자체의 top edge 는 그대로).
  const firstLineStrut = pairStrutMacro || '';
  const safePairAnchorId = String(pairAnchorId || '').replace(/[^A-Za-z0-9_-]/g, '');
  const safePairAnchorOffsetPt = Math.max(
    0,
    Math.min(48, Number.isFinite(Number(pairAnchorYOffsetPt)) ? Number(pairAnchorYOffsetPt) : 0),
  );
  const pairAnchorOffsetTex = safePairAnchorOffsetPt > 0
    ? `\\YggPairAnchorOffset{${safePairAnchorOffsetPt.toFixed(3)}}`
    : '';
  const pairAnchorTex = pairAnchorMeasure && safePairAnchorId
    ? `\\YggPairAnchor{${safePairAnchorId}}`
    : '';
  // 경신중/능인중/대륜중/동도중 서술형·서답형 안내 블록은 열 라벨 설정과 무관하게 첫 문항 바로 위에 항상 붙는다.
  const gyeongsinEssayNotice = isGyeongsinProfile && question?.__gyeongsinFirstEssay === true;
  const neunginSubNotice = isNeunginProfile && question?.__neunginFirstSubjective === true;
  const neunginEssayNotice = isNeunginProfile && question?.__neunginFirstEssay === true;
  const daeryunFirstQuestion = isDaeryunProfile && question?.__daeryunFirstQuestion === true;
  const daeryunEssayNotice = isDaeryunProfile && question?.__daeryunFirstEssay === true && !daeryunFirstQuestion;
  const dongdoFirstQuestion = isDongdoProfile && question?.__dongdoFirstQuestion === true;
  const dongdoEssayNotice = isDongdoProfile && question?.__dongdoFirstEssay === true;
  const soseonFirstQuestion = isSoseonProfile && question?.__soseonFirstQuestion === true;
  const soseonEssayNotice = isSoseonProfile && question?.__soseonFirstEssay === true;
  const oseongEssayNotice = isOseongProfile && question?.__oseongFirstEssay === true;
  const jeonghwaFirstObjective = isJeonghwaProfile && question?.__jeonghwaFirstObjective === true;
  const jeonghwaFirstSeodap = isJeonghwaProfile && question?.__jeonghwaFirstSeodap === true;
  const jeonghwaFirstSubjective = isJeonghwaProfile && question?.__jeonghwaFirstSubjective === true;
  const jeonghwaFirstEssay = isJeonghwaProfile && question?.__jeonghwaFirstEssay === true;
  const hasLeadBlock = !!sectionLabel || gyeongsinEssayNotice || neunginSubNotice || neunginEssayNotice || daeryunFirstQuestion || daeryunEssayNotice || dongdoFirstQuestion || dongdoEssayNotice || soseonFirstQuestion || soseonEssayNotice || oseongEssayNotice || jeonghwaFirstObjective || jeonghwaFirstSeodap || jeonghwaFirstSubjective || jeonghwaFirstEssay;
  const pairAnchorFirstOffsetTex = hasLeadBlock ? pairAnchorOffsetTex : '';
  const pairAnchorNumberOffsetTex = hasLeadBlock ? '' : pairAnchorOffsetTex;
  const pairAnchorLabelTex = hasLeadBlock ? pairAnchorTex : '';
  const pairAnchorNumberTex = hasLeadBlock ? '' : pairAnchorTex;
  if (gyeongsinEssayNotice) {
    const shiftExpr = columnIndex === 1
      ? '\\hspace{-1em}\\hspace*{\\dimexpr\\linewidth+23pt-\\gyeongsinColFrameW\\relax}'
      : '\\hspace{-1em}\\hspace*{-5pt}';
    const noticeBox = '\\makebox[0pt][l]{\\tikz[baseline={([yshift=-12pt]box.north)}]{'
      + '\\node[fill=white,draw=black,line width=0.6pt,inner xsep=10pt,inner ysep=9pt,outer sep=0pt,'
      + 'text width=\\dimexpr\\gyeongsinColFrameW-41pt\\relax,align=left] (box) '
      + '{\\setstretch{1}\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{11pt}{18pt}\\selectfont '
      + '※ 서술형 문항은 반드시 OMR카드에 작성하시오.\\\\\\hspace*{1.15em}교과서에 나오는 표현을 사용하고, 정자로 쓰시오.}};}}';
    parts.push(
      `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}${shiftExpr}${pairAnchorLabelTex}${noticeBox}\\par`,
      '\\vspace{14pt}',
    );
  } else if (neunginSubNotice || neunginEssayNotice) {
    const rangeTxt = neunginEssayNotice
      ? (question?.__neunginEssayRangeText || '1')
      : (question?.__neunginSubRangeText || '1');
    const bodyTxt = neunginEssayNotice
      ? `※\\ 【서답형 ${escapeLatexText(rangeTxt)}】 답안지에 풀이 과정과 답을 모두 작성하시오. 단, 학교에서 배운 교육과정 범위 내에서 서술하시오.`
      : `※\\ 【서답형 ${escapeLatexText(rangeTxt)}】 답안지에 답만 작성하시오.`;
    const noticeLine = `{\\setstretch{1.25}\\YggWithUnifiedDigits{\\fontsize{10.5pt}{15pt}\\selectfont\\bfseries \\hangindent=1.35em\\hangafter=1\\noindent ${bodyTxt}\\par}}`;
    parts.push(
      `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorLabelTex}${noticeLine}`,
      '\\vspace{8pt}',
    );
  } else if (daeryunFirstQuestion) {
    const bulbTex = '\\tikz[baseline=-2.2pt]{\\draw[line width=0.5pt] (0,1.2pt) circle (2.3pt);\\draw[line width=0.5pt] (-1.2pt,-1.2pt) rectangle (1.2pt,-2.3pt);\\draw[line width=0.45pt] (0,4.2pt)--(0,5.5pt) (-2.8pt,3.3pt)--(-3.9pt,4.3pt) (2.8pt,3.3pt)--(3.9pt,4.3pt) (-3.4pt,1.2pt)--(-4.7pt,1.2pt) (3.4pt,1.2pt)--(4.7pt,1.2pt);}\\hspace{0.3em}';
    const openDotTex = '\\tikz[baseline=-2.2pt]\\draw[line width=0.55pt] (0,0) circle (1.7pt);\\hspace{0.2em}';
    const solidDotTex = '\\tikz[baseline=-2.4pt]\\fill (0,0) circle (2.8pt);';
    const topPart = `{\\setstretch{1}\\YggWithUnifiedDigits{\\fontsize{9.2pt}{13pt}\\selectfont `
      + `\\hangindent=1.35em\\hangafter=1\\noindent ${bulbTex}\\uline{\\textbf{문제지는 총 \\daeryunTotalSheets 장 \\daeryunTotalPages 면}}이며, 반드시 총 면수를 꼭 확인하시오.\\par\\vspace{2pt}`
      + `\\hangindent=1.35em\\hangafter=1\\noindent ${bulbTex}\\uline{\\textbf{선택형 문항 \\daeryunObjectiveCount 문항, 서술형 문항은 \\daeryunEssayCount 문항}}입니다. 문항마다 배점이\\linebreak 다를 수 있으니 반드시 확인하시기 바랍니다.\\par}}`;
    const botPart = `{\\setstretch{1}\\leftskip=6pt\\YggWithUnifiedDigits{\\fontsize{8.8pt}{12.6pt}\\selectfont `
      + `\\noindent \\textbf{※ 답안은 다음과 같은 방식으로 작성합니다.}\\par\\vspace{2.2pt}`
      + `\\hangindent=0.85em\\hangafter=1\\noindent ${openDotTex}\\textbf{선택형} : 물음에 알맞은 답을 골라 OMR답안지의 선택형 답란에\\linebreak 컴퓨터용 수성 사인펜으로 “${solidDotTex}”와 같이 표기하시오.\\par\\vspace{2pt}`
      + `\\hangindent=0.85em\\hangafter=1\\noindent ${openDotTex}\\textbf{서술형} : 물음에 알맞은 답을 OMR답안지의 서술형 답란에 연필이나\\linebreak 볼펜을 이용하여 정자로 쓰시오.\\par}}`;
    const instBox = '\\makebox[0pt][l]{\\hspace*{2.7pt}\\raisebox{0pt}[9pt][\\depth]{\\tikz[baseline={([yshift=-16pt]inst.north)}]{'
      + '\\node[fill=white,draw=black,line width=0.6pt,inner xsep=5pt,inner ysep=5.2pt,outer sep=0pt,'
      + 'text width=\\dimexpr\\gyeongsinColFrameW-31.9pt\\relax,align=left] (inst) {'
      + `${topPart}\\vspace{4pt}\\hrule height 0.5pt\\vspace{4.5pt}${botPart}\\vspace{1.5pt}\\hrule height 0pt`
      + '};\\draw[line width=0.5pt] ([yshift=1.9pt]inst.south west) -- ([yshift=1.9pt]inst.south east);}}}';
    const firstPillText = question?.__daeryunFirstEssay === true ? '서\\hspace{0.15em}술\\hspace{0.15em}형' : '선\\hspace{0.15em}택\\hspace{0.15em}형';
    const pillBox = `\\makebox[0pt][l]{\\makebox[\\dimexpr\\gyeongsinColFrameW-18pt\\relax][c]{\\tikz[baseline=(p.base)]{\\node[draw=black,line width=1.35pt,rounded corners=8.5pt,minimum width=153pt,minimum height=30.8pt,inner sep=0pt] (p) {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{15.5pt}{18pt}\\selectfont\\bfseries ${firstPillText}}};}}}`;
    parts.push(
      `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorLabelTex}${instBox}\\par`,
      '\\vspace{12pt}',
      `\\noindent\\hspace{-1em}${pillBox}\\par`,
      '\\vspace{11pt}',
    );
  } else if (daeryunEssayNotice) {
    const pillBox = '\\makebox[0pt][l]{\\makebox[\\dimexpr\\gyeongsinColFrameW-18pt\\relax][c]{\\tikz[baseline={([yshift=-13pt]p.north)}]{\\node[draw=black,line width=1.35pt,rounded corners=8.5pt,minimum width=153pt,minimum height=30.8pt,inner sep=0pt] (p) {\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{15.5pt}{18pt}\\selectfont\\bfseries 서\\hspace{0.15em}술\\hspace{0.15em}형}};}}}';
    parts.push(
      `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorLabelTex}${pillBox}\\par`,
      '\\vspace{11pt}',
    );
  } else if (dongdoFirstQuestion || dongdoEssayNotice) {
    const openDotTex = '\\tikz[baseline=-2.2pt]\\draw[line width=0.55pt] (0,0) circle (1.75pt);\\hspace{0.35em}';
    if (dongdoFirstQuestion) {
      const ruleShiftExpr = columnIndex === 1
        ? '\\hspace{-1em}\\hspace*{\\dimexpr\\linewidth+14pt-\\gyeongsinColFrameW\\relax}'
        : '\\hspace{-1em}\\hspace*{-14pt}';
      const instLines = `{\\setstretch{1}\\leftskip=0pt\\YggWithUnifiedDigits{\\fontsize{9.6pt}{15.8pt}\\selectfont `
        + `\\noindent ${openDotTex}이 문제지는 \\dongdoTotalSheets 장 \\dongdoTotalPages 면으로 되어 있으니 반드시 확인하시오.\\par`
        + `\\noindent ${openDotTex}선택형은 선택형답란에 서술형은 서술형답란에 답을 쓰시오.\\par`
        + `\\noindent ${openDotTex}모든 문항의 답은 정해진 해당 번호 답란에 정확하게 기재하시오.\\par`
        + `\\noindent ${openDotTex}배점은 각 문항에 적혀 있는 점수를 확인하시오.\\par}}`;
      const instBox = '\\makebox[0pt][l]{\\raisebox{0pt}[9pt][\\depth]{\\tikz[baseline={([yshift=-16.5pt]dinst.north)}]{'
        + '\\node[inner sep=0pt,outer sep=0pt,text width=\\dimexpr\\gyeongsinColFrameW-28pt\\relax,align=left] (dinst) {'
        + instLines
        + '};}}}';
      parts.push(
        `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorLabelTex}${instBox}\\par`,
        '\\vspace{4pt}',
        `\\noindent${ruleShiftExpr}\\makebox[0pt][l]{\\rule{\\gyeongsinColFrameW}{0.6pt}}\\par`,
        '\\vspace{10pt}',
      );
    }
    if (dongdoEssayNotice) {
      const essayHead = '\\makebox[0pt][l]{\\makebox[\\dimexpr\\gyeongsinColFrameW-28pt\\relax][c]{\\YggWithUnifiedDigits{\\fontsize{10.5pt}{13pt}\\selectfont $<$지금부터는 서술형 문항입니다$>$}}}';
      const essayBoxInner = `{\\setstretch{1}\\leftskip=0pt\\YggWithUnifiedDigits{\\fontsize{9.5pt}{15.5pt}\\selectfont `
        + `\\noindent ${openDotTex}풀이와 답을 모두 쓸 것.\\par`
        + `\\noindent ${openDotTex}부분 점수 있음.\\par`
        + `\\noindent ${openDotTex}교육과정 내의 풀이 방법 및 기호를 사용할 것.\\par`
        + `\\noindent\\hspace*{1.05em}(그렇지 않은 경우, 감점 및 오답 처리함.)\\par}}`;
      const essayBox = '\\makebox[0pt][l]{\\tikz[baseline={([yshift=-11pt]ebox.north)}]{'
        + '\\node[fill=white,draw=black,line width=0.6pt,inner xsep=6.5pt,inner ysep=5.5pt,outer sep=0pt,'
        + 'text width=\\dimexpr\\gyeongsinColFrameW-39pt\\relax,align=left] (ebox) {'
        + essayBoxInner
        + '};}}';
      parts.push(
        `${dongdoFirstQuestion ? '' : pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${dongdoFirstQuestion ? '' : pairAnchorLabelTex}${essayHead}\\par`,
        '\\vspace{6pt}',
        `\\noindent\\hspace{-1em}${essayBox}\\par`,
        '\\vspace{10pt}',
      );
    }
  } else if (soseonFirstQuestion || soseonEssayNotice) {
    if (soseonFirstQuestion) {
      const soseonInstInner = `{\\setstretch{1}\\leftskip=0pt\\YggWithUnifiedDigits{\\fontsize{9.6pt}{14.8pt}\\selectfont `
        + `\\noindent \\textbf{※ 시험 유의사항}\\par\\vspace{1.5pt}`
        + `\\noindent 1. 선택형 수정 - 수정테이프 사용\\par`
        + `\\noindent 2. 서술형 수정 - 두 줄 긋고 다시 작성\\par`
        + `\\noindent 3. 선택형과 서술형 모두 OMR카드에 표기\\par}}`;
      const soseonInstBox = '\\makebox[0pt][l]{\\hspace*{-7pt}\\raisebox{0pt}[9pt][\\depth]{\\tikz[baseline={([yshift=-16.5pt]sinst.north)}]{'
        + '\\node[fill=white,draw=black,line width=0.6pt,inner xsep=5.5pt,inner ysep=5pt,outer sep=0pt,'
        + 'text width=\\dimexpr\\gyeongsinColFrameW-33pt\\relax,align=left] (sinst) {'
        + soseonInstInner
        + '};}}}';
      parts.push(
        `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorLabelTex}${soseonInstBox}\\par`,
        '\\vspace{10pt}',
      );
    }
    if (soseonEssayNotice) {
      const soseonEssayInner = `{\\setstretch{1}\\leftskip=0pt\\YggWithUnifiedDigits{\\fontsize{9.6pt}{14.5pt}\\selectfont\\bfseries `
        + `\\setbox0=\\hbox{※\\ }\\noindent\\copy0 이후 문제는 서술형 문제입니다.\\par\\vspace{1pt}`
        + `\\noindent\\hspace*{\\dimexpr\\wd0+1.4pt\\relax}풀이과정이 없으면 감점이 있으니 반드시 작성하시오.\\par}}`;
      const soseonEssayBox = '\\makebox[0pt][l]{\\hspace*{-7pt}\\raisebox{0pt}[9pt][\\depth]{\\tikz[baseline={([yshift=-16.5pt]sebox.north)}]{'
        + '\\node[fill=white,draw=black,line width=0.6pt,inner xsep=5.5pt,inner ysep=4.5pt,outer sep=0pt,'
        + 'text width=\\dimexpr\\gyeongsinColFrameW-33pt\\relax,align=left] (sebox) {'
        + soseonEssayInner
        + '};}}}';
      parts.push(
        `${soseonFirstQuestion ? '' : pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${soseonFirstQuestion ? '' : pairAnchorLabelTex}${soseonEssayBox}\\par`,
        '\\vspace{9pt}',
      );
    }
  } else if (oseongEssayNotice) {
    const openDotTex = '\\tikz[baseline=-2.2pt]\\draw[line width=0.55pt] (0,0) circle (1.75pt);\\hspace{0.35em}';
    const rangeTxt = escapeLatexText(String(question?.__oseongEssayRangeText || '1-4'));
    const oseongBotInner = `{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\leftskip=0pt\\YggWithUnifiedDigits{\\fontsize{9.6pt}{12.4pt}\\selectfont `
      + `{\\centering\\noindent $<$서술형 답안 작성시 유의사항$>$\\par}\\vspace{1.2pt}`
      + `\\noindent ${openDotTex}풀이 과정 반드시 포함. 부분 점수 있음.\\par}}`;
    const oseongEssayCombinedBox = '\\makebox[0pt][l]{\\raisebox{0pt}[9pt][\\depth]{\\tikz[baseline={([yshift=-15pt]otop.north)}]{'
      + '\\node[fill=white,draw=black,line width=0.6pt,inner xsep=6pt,inner ysep=5.0pt,outer sep=0pt,'
      + 'text width=\\dimexpr\\gyeongsinColFrameW-34pt\\relax,align=left] (obot) {'
      + oseongBotInner
      + '};'
      + `\\node[anchor=south,fill=white,draw=black,line width=0.6pt,minimum width=164pt,minimum height=22.5pt,inner sep=0pt,outer sep=0pt] (otop) at ([yshift=3.5pt]obot.north) {\\YggWithUnifiedDigits{\\fontsize{11.0pt}{13pt}\\selectfont\\bfseries 서답형(서술형 ${rangeTxt})}};`
      + '}}}';
    parts.push(
      `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorLabelTex}${oseongEssayCombinedBox}\\par`,
      '\\vspace{7pt}',
    );
  } else if (jeonghwaFirstObjective || jeonghwaFirstSeodap || jeonghwaFirstSubjective || jeonghwaFirstEssay) {
    let leadPlaced = false;
    const jeonghwaColShiftExpr = columnIndex === 1
      ? '\\hspace{-1em}\\hspace*{\\dimexpr\\linewidth+28.6pt-\\gyeongsinColFrameW\\relax}'
      : '\\hspace{-1em}\\hspace*{0.6pt}';
    if (jeonghwaFirstObjective) {
      const objHead = '\\makebox[0pt][l]{\\makebox[\\dimexpr\\gyeongsinColFrameW-29.2pt\\relax][c]{\\raisebox{-8pt}[9pt][\\depth]{\\YggWithUnifiedDigits{\\gyeongsinGothic\\fontsize{12pt}{14pt}\\selectfont\\bfseries 【선택형 문항】}}}}';
      parts.push(
        `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}${jeonghwaColShiftExpr}${pairAnchorLabelTex}${objHead}\\par`,
        '\\vspace{22pt}',
      );
      leadPlaced = true;
    }
    if (jeonghwaFirstSeodap) {
      const seodapBoxInner = `{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\YggWithUnifiedDigits{\\gyeongsinGothic`
        + `{\\fontsize{13.5pt}{16.5pt}\\selectfont\\bfseries 서답형 문항}\\par\\vspace{7.5pt}`
        + `{\\fontsize{9.6pt}{16.8pt}\\selectfont 모든 서답형(단답형, 서술형) 정답은\\\\`
        + `답안지 카드 ‘서답형 답란’의 ‘{\\bfseries 문항번호}’칸에 {\\bfseries 문항번호}를\\\\`
        + `반드시 기입한 후 답안을 작성하도록 합니다.\\\\`
        + `답안지 카드는 {\\bfseries 1장}만 사용할 수 있습니다.\\par}}}`;
      const seodapBox = '\\makebox[0pt][l]{\\raisebox{-4pt}[9pt][\\depth]{\\tikz[baseline={([yshift=-15pt]jhseodap.north)}]{'
        + '\\node[fill=white,draw=black,line width=0.65pt,inner xsep=6pt,inner ysep=8pt,outer sep=0pt,'
        + 'text width=\\dimexpr\\gyeongsinColFrameW-41.85pt\\relax,align=center] (jhseodap) {'
        + seodapBoxInner
        + '};}}}';
      parts.push(
        `${leadPlaced ? '' : pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}${jeonghwaColShiftExpr}${leadPlaced ? '' : pairAnchorLabelTex}${seodapBox}\\par`,
        '\\vspace{24pt}',
      );
      leadPlaced = true;
    }
    if (jeonghwaFirstSubjective) {
      const subInner = `{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\leftskip=0pt\\YggWithUnifiedDigits{`
        + `{\\centering\\noindent\\gyeongsinGothic\\fontsize{12pt}{15pt}\\selectfont\\bfseries 【단답형 문항】\\par}\\vspace{9pt}`
        + `{\\fontsize{10.5pt}{23pt}\\selectfont\\noindent ※ 단답형 문항은 답안지의 서답형 답란에 {\\gyeongsinGothic\\fontsize{12.2pt}{23pt}\\selectfont\\bfseries\\uline{문항 번호}}와\\\\`
        + `{\\gyeongsinGothic\\fontsize{12.2pt}{23pt}\\selectfont\\bfseries\\uline{답만}} 쓰도록 합니다.\\par}}}`;
      const subBlock = '\\makebox[0pt][l]{\\raisebox{0pt}[9pt][\\depth]{\\tikz[baseline={([yshift=-14pt]jhsub.north)}]{'
        + '\\node[inner sep=0pt,outer sep=0pt,text width=\\dimexpr\\gyeongsinColFrameW-29.2pt\\relax,align=left] (jhsub) {'
        + subInner
        + '};}}}';
      parts.push(
        `${leadPlaced ? '' : pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}${jeonghwaColShiftExpr}${leadPlaced ? '' : pairAnchorLabelTex}${subBlock}\\par`,
        '\\vspace{15pt}',
      );
      leadPlaced = true;
    }
    if (jeonghwaFirstEssay) {
      const essInner = `{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\leftskip=0pt\\YggWithUnifiedDigits{`
        + `{\\centering\\noindent\\gyeongsinGothic\\fontsize{12pt}{15pt}\\selectfont\\bfseries 【서술형 문항】\\par}\\vspace{9pt}`
        + `{\\fontsize{10.5pt}{22pt}\\selectfont\\noindent ※ 서술형 문항은 답안지의 서술형 답란에 {\\gyeongsinGothic\\fontsize{12.0pt}{22pt}\\selectfont\\bfseries\\uline{문항 번호와}}\\\\`
        + `{\\gyeongsinGothic\\fontsize{12.0pt}{22pt}\\selectfont\\bfseries\\uline{풀이과정, 답}}을 모두 적으시오. 풀이과정에 따라 부분점\\\\`
        + `수가 부여됩니다.\\par}}}`;
      const essBlock = '\\makebox[0pt][l]{\\raisebox{0pt}[9pt][\\depth]{\\tikz[baseline={([yshift=-14pt]jhess.north)}]{'
        + '\\node[inner sep=0pt,outer sep=0pt,text width=\\dimexpr\\gyeongsinColFrameW-29.2pt\\relax,align=left] (jhess) {'
        + essInner
        + '};}}}';
      parts.push(
        `${leadPlaced ? '' : pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}${jeonghwaColShiftExpr}${leadPlaced ? '' : pairAnchorLabelTex}${essBlock}\\par`,
        '\\vspace{15pt}',
      );
    }
  }
  if (sectionLabel && !isGyeongsinProfile && !isNeunginProfile && !isDaeryunProfile && !isDongdoProfile && !isSoseonProfile && !isOseongProfile && !isJeonghwaProfile && !isHwanggeumProfile) {
    const spaced = Array.from(String(sectionLabel)).map((c) => escapeLatexText(c)).join('\\,');
    const labelBoxInner = '{\\setlength{\\fboxrule}{0.55pt}\\setlength{\\fboxsep}{4.4pt}'
      + '\\fbox{\\YggWithUnifiedDigits{\\YggTopLabel\\hspace{13.2pt}\\fontsize{13.2pt}{15.84pt}\\selectfont '
      + spaced
      + '\\hspace{13.2pt}}}}';
    const labelBox = `\\raisebox{0pt}[\\dimexpr\\height-2.3pt\\relax][\\depth]{${labelBoxInner}}`;
    parts.push(
      `${pairAnchorFirstOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorLabelTex}${labelBox}\\par`,
      '\\vspace{7pt}',
    );
  }

  const gyeongsinEssayIdx = Number(question?.__gyeongsinEssayIndex || 0);
  const neunginSeodapIdx = Number(question?.__neunginSeodapIndex || 0);
  const daeryunEssayIdx = Number(question?.__daeryunEssayIndex || 0);
  const dongdoEssayIdx = Number(question?.__dongdoEssayIndex || 0);
  const soseonEssayIdx = Number(question?.__soseonEssayIndex || 0);
  const oseongEssayIdx = Number(question?.__oseongEssayIndex || 0);
  const jeonghwaSubIdx = Number(question?.__jeonghwaSubjectiveIndex || 0);
  const jeonghwaEssayIdx = Number(question?.__jeonghwaEssayIndex || 0);
  const hwanggeumEssayIdx = Number(question?.__hwanggeumEssayIndex || 0);
  const effectiveQNumDisplay = (daeryunEssayIdx > 0 || oseongEssayIdx > 0)
    ? String(daeryunEssayIdx || oseongEssayIdx)
    : qNumDisplay;
  // 표 옆 배치(sideTable)가 본문 첫 조각부터 시작할 때 쓴다: 번호가 본문과 같은 줄에서 문단을 열어 두었는가,
  //   열었다면 그 번호의 폭을 재는 TeX.
  let stemParagraphOpen = false;
  let stemLeadMeasureTex = '';
  if ((gyeongsinEssayIdx > 0 || dongdoEssayIdx > 0 || soseonEssayIdx > 0 || jeonghwaSubIdx > 0 || jeonghwaEssayIdx > 0 || hwanggeumEssayIdx > 0) && emitQuestionNumber) {
    const eIdx = gyeongsinEssayIdx || dongdoEssayIdx || soseonEssayIdx || jeonghwaSubIdx || jeonghwaEssayIdx || hwanggeumEssayIdx;
    const strut = hasLeadBlock ? '' : firstLineStrut;
    const labelStr = jeonghwaSubIdx > 0
      ? `단답형 ${eIdx}.`
      : (jeonghwaEssayIdx > 0
          ? `서술형 ${eIdx}.`
          : (hwanggeumEssayIdx > 0
              ? `【서술형${eIdx}】`
              : (soseonEssayIdx > 0 ? `[서술형${eIdx}]` : `[서술형 ${eIdx}]`)));
    const essayNumTex = `{\\fontsize{${questionFontSizePt.toFixed(2)}pt}{${questionLeadPt}pt}\\selectfont\\bfseries ${labelStr}}`;
    parts.push(
      `${pairAnchorNumberOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorNumberTex}${strut}${essayNumTex}\\enspace`,
    );
    stemParagraphOpen = true;
    stemLeadMeasureTex = `${essayNumTex}\\enspace`;
  } else if (neunginSeodapIdx > 0 && emitQuestionNumber) {
    const strut = hasLeadBlock ? '' : firstLineStrut;
    const kindLabel = question?.__neunginSeodapKind === 'essay' ? '서·논술형' : '단답형';
    const seodapHeadTex = `{\\YggWithUnifiedDigits{\\fontsize{${questionFontSizePt.toFixed(2)}pt}{${questionLeadPt}pt}\\selectfont\\bfseries 【서답형 ${neunginSeodapIdx}】\\hspace*{0.35em}{\\mdseries (${kindLabel})}}}`;
    parts.push(
      `${pairAnchorNumberOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorNumberTex}${strut}${seodapHeadTex}\\par\\nobreak\\vspace{2pt}`,
    );
  } else if (numberAbove && emitQuestionNumber && effectiveQNumDisplay) {
    parts.push(
      `${pairAnchorNumberOffsetTex}\\noindent\\YggVtwoBaselineGuide{}${pairAnchorNumberTex}{\\fontsize{${aboveNumberFontPt}pt}{${aboveNumberLeadPt}pt}\\selectfont\\bfseries ${escapeLatexText(String(effectiveQNumDisplay))}}\\par\\nobreak\\vspace{0.2pt}`,
    );
  } else if (emitQuestionNumber && (qNum || daeryunEssayIdx > 0 || oseongEssayIdx > 0)) {
    // 라벨이 있으면 문항번호는 "두 번째 라인" → 이미 라벨 박스가 라인 ht 결정.
    // 라벨이 없으면 문항번호 라인이 "첫 표시 라인" → firstLineStrut(짝 slot 라벨박스 \vphantom)
    // 을 여기서 소비해 라벨박스와 동일 ht 를 가지도록 한다.
    const strut = hasLeadBlock ? '' : firstLineStrut;
    const inlineNumberTex = inlineQuestionNumberLatex(effectiveQNumDisplay, {
      stemSizePt: questionFontSizePt,
      inlineNumberFontPtOverride,
    });
    parts.push(
      `${pairAnchorNumberOffsetTex}\\noindent\\YggVtwoBaselineGuide{}\\hspace{-1em}${pairAnchorNumberTex}${strut}${inlineNumberTex}\\enspace`,
    );
    stemParagraphOpen = true;
    stemLeadMeasureTex = `${inlineNumberTex}\\enspace`;
  } else if (!hasLeadBlock && firstLineStrut) {
    parts.push(`${pairAnchorNumberOffsetTex}\\noindent\\YggVtwoBaselineGuide{}${pairAnchorNumberTex}${firstLineStrut}`);
    stemParagraphOpen = true;
  }

  // 점수 표기는 더 이상 문항번호 뒤에 두지 않고 "stem 의 마지막 라인 끝" 에 붙인다.
  // - 세트형(meta.score_parts 있음) : 각 (N) 소문항의 마지막 텍스트 파트 끝에 해당 하위문항 배점.
  // - 단문항                          : stem 마지막 텍스트 파트 끝에 총점(=resolveQuestionScore).
  // 아래에서 텍스트 파트를 push 할 때마다 partsMeta 에 { subQ } 를 함께 기록해
  // 후처리로 suffix 를 덧붙인다.
  const setSubScores = includeQuestionScore ? resolveSetSubScores(question) : null;
  // 종속형 세트를 소문항 경계로 쪼갠 조각들은 문항번호를 공유한다. 총점 표기는
  //   마지막 조각에만 붙여 같은 점수가 여러 번 찍히지 않게 한다.
  const isNonFinalSplitPart = !!question?.__pb_split_part
    && question.__pb_split_part.isLast !== true;
  const singleScoreText = includeQuestionScore && !setSubScores && !isNonFinalSplitPart
    ? formatQuestionScore(resolveQuestionScore(question, questionScoreByQuestionId || {}))
    : '';
  // parts 인덱스 → { subQ } 메타. subQ: 0 = 본문/비세트, 1..N = 해당 소문항 구간의 텍스트.
  const partsMeta = new Map();
  let currentSubQ = 0;
  let subQEmittedAny = false;

  const segments = parseStemSegments(stem, stemLineAlignsResolved, {
    onFigureMarker: probeFigureMarkerDecision,
  });

  // 조건제시박스(deco)/보기박스(bogi) 2단 배치 옵션. 매니저앱 토글이 meta 에 저장.
  const boxColMeta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const decoBoxColumns = Number(boxColMeta.deco_box_columns) === 2 ? 2 : 1;
  // 검수 수정 단계는 그림 배치(figure_layout.bogiColumns)로 보기 2단을 낸다(원본 보기에서 그림이 좌우로 나란할 때).
  const bogiBoxColumns =
    Number(boxColMeta.bogi_box_columns) === 2 || Number(boxColMeta.figure_layout?.bogiColumns) === 2 ? 2 : 1;

  // 문항 내 표 등장 순서 카운터 (meta.table_scales 키: struct:N / raw:N 와 대응).
  let structTableIdx = 0;
  let rawTableIdx = 0;

  // 콘텐츠 블록 전환 간격.
  // - BLOCK_GAP (6pt): 표 ↔ text, 그리고 5지선다 앞.
  // - BOX_GAP (보기/조건/데코 박스 위·아래 공통): 0.75\baselineskip.
  //     한글 본문은 \setstretch{1.7} 이므로 한 줄 공간 안에서 "실제 여백(leading)"은 약 0.7\baselineskip.
  //     180% 규칙을 그대로 적용하면 시각적으로 과도 → 0.75\baselineskip 에서 잘라 블록 위아래 여백이
  //     본문 한 줄 분 정도가 되도록 설정. "박스는 위아래 여백 일치" 원칙 적용.
  // - TABLE_GAP_TOP / FIG_GAP_TOP : 블록 위쪽 여백. 본문 descender 가 작아 명시적 보강 필요.
  // - TABLE_GAP_BOTTOM / FIG_GAP_BOTTOM : 0pt. 5지선다 첫 줄 ascender 가 자연 여백 제공.
  // \par 를 앞에 두어 현재 paragraph 를 강제 종료 → vspace 가 vertical mode 에서 동작.
  const BLOCK_GAP = '\\par\\vspace{6pt}';
  const BOX_GAP = '\\par\\vspace{0.75\\baselineskip}';
  // 그림·표 모두 위/아래 비대칭.
  // - "위" (본문 → 블록): 본문 descender 가 작아 자연 여백이 거의 없음 → 0.5\baselineskip 보강.
  // - "아래" (블록 → 5지선다): 5지선다(\setstretch{1.7}) 첫 줄의 자연 ascender 가 이미
  //   충분한 여백을 제공함 → 0pt.
  const TABLE_GAP_TOP = '\\par\\vspace{0.78\\baselineskip}';
  // 표 아래는 \hline 이 paragraph 의 물리적 바닥 → 그림 bitmap 의 여분 공간이 없음.
  // 시각적으로 그림과 비슷한 여백이 되도록 5pt 보정.
  const TABLE_GAP_BOTTOM = '\\par\\vspace{10pt}';
  const FIG_GAP_TOP = '\\par\\vspace{0.5\\baselineskip}';
  // 그림 아래는 5지선다 ascender 덕분에 자연 여백이 있지만, 시각 보강으로 3pt 추가.
  const FIG_GAP_BOTTOM = '\\par\\vspace{3pt}';
  const isBoxType = (t) => t === 'bogi' || t === 'deco';
  const isFigureType = (t) => t === 'figure';
  const isTableType = (t) => t === 'table' || t === 'raw_tabular';
  const isFigOrTableType = (t) => isFigureType(t) || isTableType(t);
  const isBigBlockType = (t) => isBoxType(t) || isFigOrTableType(t);
  const isSelfGappedType = (t) => t === 'display_math_block';
  // 블록의 "앞" (= 해당 블록 앞에 붙이는 여백) 과 "뒤" (= 해당 블록 뒤에 붙이는 여백) 분리.
  const gapBefore = (t) => {
    if (isFigureType(t)) return FIG_GAP_TOP;
    if (isTableType(t)) return TABLE_GAP_TOP;
    return BOX_GAP;
  };
  const gapAfter = (t) => {
    if (isFigureType(t)) return FIG_GAP_BOTTOM;
    if (isTableType(t)) return TABLE_GAP_BOTTOM;
    return BOX_GAP;
  };
  const gapRank = (g) => {
    if (g === TABLE_GAP_TOP) return 5;
    if (g === BOX_GAP) return 4;
    if (g === FIG_GAP_TOP) return 3;
    if (g === TABLE_GAP_BOTTOM) return 2;
    if (g === FIG_GAP_BOTTOM) return 1;
    return 0;
  };
  const maxGap = (a, b) => (gapRank(a) >= gapRank(b) ? a : b);

  // figure segment 가 실제로 본체를 방출할지 사전 판단.
  //   - figIdxConsumedByGroup: 그룹의 2번째 이후 멤버는 본체 렌더 생략 → gap 도 생략해야 함.
  //   - segmentWillEmit: sIdx 기준 해당 seg 가 무언가 push 하게 될지 예측.
  //   이 시점에서 figIdx 는 "지금까지 소비한 마커 수". figure seg 하나 = 마커 하나 소비.
  //   앞 segment 들이 지금까지 소비할 마커 수를 누적 카운트해 정확히 어떤 figIdx 에 닿는지 계산.
  const figMarkerCountUpTo = (upto) => {
    let n = 0;
    for (let i = 0; i < upto; i += 1) {
      const s = segments[i];
      if (!s) continue;
      if (s.type === 'figure') {
        n += 1;
      } else if (s.type === 'text' || s.type === 'bogi' || s.type === 'deco' || s.type === 'display_math_block') {
        // 텍스트/박스 내부에도 마커가 남아있을 수 있음 — parseStemSegments 는 text 만
        // 승격하므로 text 안에는 사실상 더 없지만(분할됐음), bogi/deco 에는 남아있다.
        // plain [그림]/[도형]/[도표] 와 [[PB_FIG_<id>]] 토큰 모두 동등하게 "마커 1개" 로 카운트.
        const joined = (s.lines || []).join('\n');
        const m = joined.match(/\[\[PB_FIG_[^\]]+\]\]|\[(?:그림|도형|도표)\]/g);
        if (m) n += m.length;
      }
    }
    return n;
  };
  // 현재 seg 가 renderFigureLatex/Group 을 실제로 방출할지 판정.
  //   - consumed by group 의 2번째+ 멤버: 방출 안 함.
  //   - [[PB_FIG_<id>]] 토큰: itemId 로 asset 해결 가능하면 방출 함.
  //   - plain [그림] 마커: positional figIdx 가 figurePaths 범위 안이면 방출 함.
  const figureSegWillEmit = (sIdx) => {
    const s = segments[sIdx];
    if (!s || s.type !== 'figure') return false;
    const segText = (s.lines || []).join('\n');
    const tokenMatch = segText.match(/\[\[PB_FIG_([^\]]+)\]\]/);
    if (tokenMatch) {
      const id = String(tokenMatch[1] || '').trim();
      const resolved = itemIdToLocalIdx.get(id);
      if (Number.isInteger(resolved)) {
        if (figIdxConsumedByGroup.has(resolved)) return false;
        if (belowChoiceFigIdxs.has(resolved)) return false;
        return resolved < figurePaths.length;
      }
      // itemId 해결 실패 → positional 로 폴백. 아래 로직으로 합류.
    }
    const thisFigIdx = figMarkerCountUpTo(sIdx);
    if (figIdxConsumedByGroup.has(thisFigIdx)) return false;
    // 선지 아래로 미룬 그림: 이 자리에서는 찍지 않으므로 앞뒤 간격도 넣지 않는다.
    if (belowChoiceFigIdxs.has(thisFigIdx)) return false;
    if (thisFigIdx >= figurePaths.length) return false;
    return true;
  };
  // 이 figure seg 가 선지 아래로 미룬 그림의 자리인가(자리만 있고 여기서는 아무것도 찍지 않는다).
  const isBelowChoiceFigureSeg = (sIdx) => {
    const s = segments[sIdx];
    if (!s || s.type !== 'figure' || belowChoiceFigIdxs.size === 0) return false;
    const tokenMatch = (s.lines || []).join('\n').match(/\[\[PB_FIG_([^\]]+)\]\]/);
    const resolved = tokenMatch ? itemIdToLocalIdx.get(String(tokenMatch[1] || '').trim()) : undefined;
    return belowChoiceFigIdxs.has(Number.isInteger(resolved) ? resolved : figMarkerCountUpTo(sIdx));
  };

  // 소문항 여러 개 뒤에 어울림 그림이 오면(예: 2) 다음 3) 오른쪽 좌표평면) 마지막 소문항만 떼어
  //   그 소문항과 그림을 어울리게 한다(text→text 사이에는 블록 간격이 없어 앞 소문항 렌더는 그대로).
  for (let sIdx = segments.length - 2; sIdx >= 0; sIdx -= 1) {
    const seg = segments[sIdx];
    if (seg?.type !== 'text' || segments[sIdx + 1]?.type !== 'figure' || !figureSegWillEmit(sIdx + 1)) continue;
    const markerIdxs = [];
    seg.lines.forEach((l, k) => { if (SUBQ_MARKER_LINE_RE.test(String(l))) markerIdxs.push(k); });
    if (markerIdxs.length < 2) continue;
    const nextPosition = String((layoutForIndex(figMarkerCountUpTo(sIdx + 1)) || {}).position || '').trim();
    if (nextPosition !== 'inline-left' && nextPosition !== 'inline-right') continue;
    const cut = markerIdxs[markerIdxs.length - 1];
    let headEnd = cut;
    while (headEnd > 0 && /^\s*(?:\[문단\])?\s*$/.test(String(seg.lines[headEnd - 1]))) headEnd -= 1;
    if (headEnd <= 0) continue;
    const aligns = Array.isArray(seg.lineAligns) ? seg.lineAligns : [];
    segments.splice(
      sIdx,
      1,
      { ...seg, lines: seg.lines.slice(0, headEnd), lineAligns: aligns.slice(0, headEnd) },
      { ...seg, lines: seg.lines.slice(cut), lineAligns: aligns.slice(cut) },
    );
  }

  // 정답+해설 카드: 어울림 그림은 [해설]·[AI 풀이] 머리말 아래 풀이 글하고만 어울리게 한다
  //   (원본 해설지처럼 그림 위 끝이 풀이 첫 줄에 맞도록 정답 줄·머리말은 위에 따로 둔다).
  for (let sIdx = segments.length - 2; sIdx >= 0; sIdx -= 1) {
    const seg = segments[sIdx];
    if (seg?.type !== 'text' || segments[sIdx + 1]?.type !== 'figure' || !figureSegWillEmit(sIdx + 1)) continue;
    const nextPosition = String((layoutForIndex(figMarkerCountUpTo(sIdx + 1)) || {}).position || '').trim();
    if (nextPosition !== 'inline-left' && nextPosition !== 'inline-right') continue;
    const split = splitAfterCardSectionLabel(seg.lines);
    if (!split) continue;
    const aligns = Array.isArray(seg.lineAligns) ? seg.lineAligns : [];
    const at = (k) => aligns[Math.min(k, aligns.length - 1)] || 'left';
    segments.splice(
      sIdx,
      1,
      { ...seg, lines: split.head, lineAligns: split.head.map((_, k) => at(k)) },
      { ...seg, lines: split.tail, lineAligns: split.tail.map((_, k) => at(split.tailFrom + k)) },
    );
  }

  // 본문이 "오른쪽 …표" 라고 적는 문항: 본문 끝부분을 왼쪽 칸에, 표를 오른쪽 칸에 둔다(위 planSideTableCut).
  //   앞부분과 끝부분을 두 글 조각으로 나누고, 끝부분은 평소 경로로 찍되 왼쪽 칸(minipage)으로 감싼다.
  //   그래서 배점 표시·수식 제시 줄 같은 본문 규칙이 그대로 적용된다.
  let sideTable = null;
  if (autoTableSideEnabled() && stemSaysTableOnRight(stem) && !hasStoredTableLayout(question, 'raw', 1)) {
    const tableAt = segments.findIndex((s) => s?.type === 'raw_tabular');
    const hasSubQuestion = (s) => s?.type === 'text' && s.lines.some((l) => SUBQ_MARKER_LINE_RE.test(String(l)));
    // 상자가 낀 문항의 두 규칙(아래 boxBetween, sideTableTakesBox)은 시험지 원본과 대조한 수능·평가원·교육청
    //   문항에만 쓴다. 교재 문항은 교재 지면과 대조하기 전이라 예전 배치 그대로 둔다.
    const fromTextbook = String(question?.source_type_code || '').trim() === 'market_book';
    // 글 → 조건 상자 → 표 순서이고 "오른쪽 …표" 가 상자 앞 글에 적혀 있으면, 표는 그 글 옆에 두고 상자를 그 아래에
    //   둔다(2024학년도 10월 교육청 확통 28번).
    const boxBetween = !fromTextbook
      && tableAt >= 2
      && tableAt === segments.length - 1
      && isBoxType(segments[tableAt - 1]?.type)
      && segments[tableAt - 2]?.type === 'text'
      && SIDE_TABLE_PHRASE_RE.test(segments[tableAt - 2].lines.join('\n'));
    const tableIdx = boxBetween ? tableAt - 1 : tableAt;
    const textSeg = segments[tableIdx - 1];
    if (
      tableIdx >= 1
      && tableAt === segments.length - 1
      && textSeg?.type === 'text'
      && !hasSubQuestion(textSeg)
    ) {
      const rows = parseRawTabularToRows(autoWrapTabularCells(segments[tableAt].lines.join('\n')));
      const scale = resolveTableScale(question, 'raw', 1);
      // 원본의 2열 표는 단 폭의 1/3 남짓이다. 아래 배치(0.5)보다 좁게 잡아 왼쪽 글 칸을 넓힌다.
      //   6열 이상인 넓은 표는 옆에 둘 자리가 없어 평소처럼 아래에 둔다.
      const tableFrac = sideTableWidthFraction(rows, scale);
      const leftFrac = 1 - tableFrac - 0.03;
      const cut = rows.length > 0 && tableFrac > 0
        ? planSideTableCut(
          textSeg.lines,
          rows.length,
          (lines) => estimateTextWrapLines({ lines }, leftFrac),
          (line) => sideLineFits(line, leftFrac),
          // 교재 문항은 교재 지면처럼 표를 본문 첫 줄 옆에서 시작하고, 그 밖(수능·평가원·교육청 등)은
          //   시험지처럼 본문 끝부분 옆에 둔다(사장님 2026-11-24).
          fromTextbook ? 'top' : 'end',
        )
        : null;
      if (cut) {
        // 표를 상자 앞 글 옆으로 올린다(위 boxBetween).
        if (boxBetween) segments.splice(tableIdx, 0, ...segments.splice(tableAt, 1));
        const aligns = Array.isArray(textSeg.lineAligns) ? textSeg.lineAligns : [];
        const at = (k) => aligns[Math.min(k, aligns.length - 1)] || 'left';
        const tailSeg = { ...textSeg, lines: cut.tail, lineAligns: cut.tailFrom.map(at) };
        if (cut.head.length > 0) {
          segments.splice(tableIdx - 1, 1, { ...textSeg, lines: cut.head, lineAligns: cut.headFrom.map(at) }, tailSeg);
          sideTable = { textIdx: tableIdx, tableIdx: tableIdx + 1, rows, scale, tableFrac, leftFrac };
        } else {
          segments.splice(tableIdx - 1, 1, tailSeg);
          sideTable = { textIdx: tableIdx - 1, tableIdx, rows, scale, tableFrac, leftFrac };
          // 글 전체가 옆으로 가도 표가 뚜렷이 더 길고 바로 위가 짧은 조건 상자이면, 상자까지 왼쪽 칸에 넣는다.
          const boxSeg = segments[tableIdx - 2];
          if (
            !boxBetween
            && !fromTextbook
            && tableIdx >= 3
            && boxSeg?.type === 'deco'
            && !Array.isArray(boxSeg.boxTables)
            && decoBoxColumns === 1
            && segments[tableIdx - 3]?.type === 'text'
            && !segments.slice(0, tableIdx).some(hasSubQuestion)
            && sideTableTakesBox(
              boxSeg.lines,
              rows.length,
              estimateTextWrapLines({ lines: cut.tail }, leftFrac),
              // 상자 안쪽은 좌우 여백만큼 더 좁다.
              (line) => estimateTextWrapLines({ lines: [line] }, leftFrac * 0.9),
            )
          ) {
            sideTable.boxIdx = tableIdx - 2;
          }
        }
        sideTable.openIdx = sideTable.boxIdx ?? sideTable.textIdx;
      }
    }
  }

  // 어울림 그림 바로 뒤의 글 조각이 그림 옆으로 이어 흘릴 수 있는 글이면 그 조각을 준다.
  //   소문항·가운데/오른쪽 맞춤 줄처럼 본문 경로만 다루는 글, 표 옆 칸으로 가는 글,
  //   다음 그림·표와 어울릴 차례인 글은 예전처럼 그림 아래에 따로 찍는다.
  const wrapContinuationSegment = (k) => {
    const s = segments[k];
    if (!s || s.type !== 'text') return null;
    if (sideTable && k === sideTable.textIdx) return null;
    const after = segments[k + 1];
    if (after && (after.type === 'figure' || after.type === 'table' || after.type === 'raw_tabular')) return null;
    const isSubQuestionLine = (l) => SUBQ_MARKER_LINE_RE.test(l)
      || /^\s*[（(]\s*\d+\s*[)）]/.test(l)
      || splitAtSubQuestionMarkers(l).length > 1;
    if (s.lines.some((l) => isSubQuestionLine(String(l || '')))) return null;
    const aligns = Array.isArray(s.lineAligns) ? s.lineAligns : [];
    if (aligns.some((a) => ['center', 'right'].includes(normalizeLineAlignValue(a)))) return null;
    return s;
  };

  let emittedStemTextLineAny = false;
  for (let sIdx = 0; sIdx < segments.length; sIdx++) {
    const seg = segments[sIdx];
    const prev = segments[sIdx - 1];
    const isSideTableSeg = Boolean(sideTable) && sIdx === sideTable.tableIdx;
    const needsGap = prev
      && !isSideTableSeg
      && !isSelfGappedType(prev.type)
      && !isSelfGappedType(seg.type)
      && (prev.type !== 'text' || seg.type !== 'text');
    // figure seg 가 실제 렌더 생략될 예정이면, 앞쪽 gap 도 생략.
    const segEmits = seg.type === 'figure' ? figureSegWillEmit(sIdx) : true;
    parts.push(`% DBG seg#${sIdx} type=${seg.type} prev=${prev ? prev.type : 'NONE'} needsGap=${needsGap} segEmits=${segEmits} figIdx=${figIdx}`);
    if (needsGap && segEmits) {
      // 블록 전환 gap 선택 규칙:
      //   - 양쪽 모두 Big block 이면 "prev 의 아래 gap" 과 "seg 의 위 gap" 중 더 큰 쪽.
      //     예) 표(TABLE_GAP_TOP=0.78) ↔ 보기박스(BOX_GAP=0.75) → 0.78 (표 기준).
      //   - 한쪽만 Big block 이면 그 쪽의 gap.
      //   - 양쪽 다 Big block 이 아니면 BLOCK_GAP.
      const prevIsBig = isBigBlockType(prev.type);
      const segIsBig = isBigBlockType(seg.type);
      let chosen;
      if (prevIsBig && segIsBig) {
        chosen = maxGap(gapAfter(prev.type), gapBefore(seg.type));
      } else if (segIsBig) {
        chosen = gapBefore(seg.type);
      } else if (prevIsBig) {
        chosen = gapAfter(prev.type);
      } else {
        chosen = BLOCK_GAP;
      }
      parts.push(`% DBG  → chosen=${chosen.replace(/\\/g, '\\\\')}`);
      parts.push(chosen);
    }

    if (sideTable && sIdx === sideTable.openIdx) {
      // 왼쪽 칸을 연다. [t] 라 칸의 첫 줄이 앞부분 마지막 줄 바로 아래 줄처럼 이어진다.
      //   문항 번호가 보이는 지면은 본문이 \leftskip 만큼 들어가 있어, 두 칸의 폭을 그만큼 뺀 폭에서 나눈다.
      const leftWidth = `${sideTable.leftFrac.toFixed(2)}\\dimexpr\\linewidth-\\leftskip\\relax`;
      if (sideTable.boxIdx != null) {
        // 조건 상자부터 왼쪽 칸에 넣는다. 두 칸 모두 위 끝을 기준으로 놓아 표의 위 선이 상자의 위 선과 맞는다.
        //   칸의 위 끝은 온 폭 상자가 놓였을 자리와 같게 둔다(상자는 앞 간격 바로 아래에 줄 간격 없이 놓인다).
        //   칸 안의 줄·문단 간격 값은 칸 밖(온 폭)의 값을 그대로 가져온다. minipage 가 기본값으로 되돌리면
        //   상자와 그 아래 글 사이가 온 폭일 때와 달라진다. 문단 간격은 상자가 스스로 상쇄하는 만큼만 남도록
        //   칸 밖과 칸 안에서 한 번씩 미리 뺀다.
        parts.push(
          '\\par\\nointerlineskip\\vskip-\\parskip'
          + '\\edef\\YggSideSkips{\\baselineskip=\\the\\baselineskip\\lineskip=\\the\\lineskip'
          + '\\lineskiplimit=\\the\\lineskiplimit\\parskip=\\the\\parskip\\relax}'
          + `\\noindent\\begin{minipage}[t]{${leftWidth}}\\YggSideSkips\\vspace{0pt}\\vskip-\\parskip${SIDE_TABLE_LEFT_SETUP}`,
        );
      } else if (sIdx === 0 && stemParagraphOpen && stemLeadMeasureTex) {
        // 본문 전체가 표 옆으로 가고 문항 번호가 같은 줄에 있다: 번호 뒤에 이어서 칸을 열고, 번호 폭만큼 좁힌다.
        //   (번호는 \leftskip 만큼 왼쪽으로 당겨져 있어 그 폭을 되돌려 준다.)
        parts.push(
          `\\setbox0\\hbox{${stemLeadMeasureTex}}`
          + `\\begin{minipage}[t]{\\dimexpr ${leftWidth}+\\leftskip-\\wd0\\relax}${SIDE_TABLE_LEFT_SETUP}`,
        );
      } else if (sIdx === 0 && stemParagraphOpen) {
        parts.push(`\\begin{minipage}[t]{${leftWidth}}${SIDE_TABLE_LEFT_SETUP}`);
      } else {
        // 앞부분 아래에서 시작한다. 이 줄을 본문 문단과 같은 줄 간격 설정 안에서 끝내야
        //   앞부분 마지막 줄과의 간격이 본문의 줄 간격과 같아진다(밖에서 끝내면 문서 기본 간격이 들어가 벌어진다).
        parts.push(
          `\\par{${stemLineSpacingTex(questionFontSizePt)}\\noindent\\begin{minipage}[t]{${leftWidth}}${SIDE_TABLE_LEFT_SETUP}`,
        );
        sideTable.lineGroupOpen = true;
      }
    }
    if (isSideTableSeg) {
      // 왼쪽 칸을 닫고 오른쪽 칸에 표를 둔다. 표의 위 선을 왼쪽 칸 첫 줄 한글의 위 끝에 맞춘다
      //   (사장님 2026-11-24). 줄 높이(\strutbox)로 올리면 표가 글자보다 위로 솟는다.
      rawTableIdx += 1;
      const sideTableTex = renderTableLatex(
        sideTable.rows,
        equations,
        sideTable.scale,
        stemSizePt,
        { position: 'below-stem', anchor: 'center', offsetXEm: 0 },
        { forceWidthFrac: 1.0, omitOuterPar: true },
      ).trim();
      const tableBox = `\\begin{minipage}[t]{${sideTable.tableFrac.toFixed(2)}\\dimexpr\\linewidth-\\leftskip\\relax}`
        + `\\vspace{0pt}${sideTableTex}\\end{minipage}`;
      parts.push(
        `\\end{minipage}\\hfill${
          sideTable.boxIdx != null ? tableBox : `\\setbox0\\hbox{가}\\raisebox{\\ht0}{${tableBox}}`
        }\\par${sideTable.lineGroupOpen ? '}' : ''}`,
      );
      continue;
    }

    if (seg.type === 'text') {
      // 세트형 [소문항N] 마커가 stem 에 이미 경계를 잡아놓은 경우에는
      // 문장 중간 "(N)" splitAtSubQuestionMarkers 중복 분할을 스킵 → 본문 인용 오분할 방지.
      const subQMarkerLines = seg.lines.filter((l) => SUBQ_MARKER_LINE_RE.test(String(l)));
      const hasSubQMarker = subQMarkerLines.length > 0;
      const nextSeg = segments[sIdx + 1];
      // inline-left/right 그림 어울림(wrap):
      //   본문 다음에 오는 그림을 본문과 좌우로 어울리게 배치한다.
      //   세트형 [소문항N] 마커가 들어 있어도, 이 세그먼트가 "단일 소문항"이면
      //   (앞 소문항/표가 별도 세그먼트로 끊겨 있는 경우) 그 소문항 본문과 그림을
      //   wrap 하도록 허용한다. (예: 마지막 하위문항 + 오른쪽 좌표평면 어울림)
      //   소문항이 2개 이상 섞인 세그먼트는 줄간격 처리가 달라 wrap 대상에서 제외한다.
      const figureWrapAllowed = subQMarkerLines.length <= 1;
      if (figureWrapAllowed && nextSeg?.type === 'figure') {
        const nextFigText = nextSeg.lines?.[0] || '[그림]';
        const nextFigIdx = figMarkerCountUpTo(sIdx + 1);
        const nextLayout = layoutForIndex(nextFigIdx) || {};
        const nextPosition = String(nextLayout.position || '').trim();
        if (
          (nextPosition === 'inline-left' || nextPosition === 'inline-right')
          && figureSegWillEmit(sIdx + 1)
        ) {
          // 단일 [소문항N] 세그먼트면, 앞 하위문항과의 세로 간격을 먼저 확보하고
          //   소문항 컨텍스트(currentSubQ/subQEmittedAny)를 갱신한 뒤 wrap 한다.
          if (hasSubQMarker) {
            if (subQEmittedAny) {
              parts.push('\\par\\vspace{3.00\\baselineskip}');
            }
            const subqM = String(subQMarkerLines[0]).match(/\[\s*소문항\s*(\d+)\s*\]/);
            if (subqM) currentSubQ = Number(subqM[1]);
            subQEmittedAny = true;
          }
          // 본문(seg)을 먼저 렌더해 그 안의 inline-text 그림 마커가 wrap 그림보다
          // 먼저 figIdx 슬롯을 소비하도록 한다. (읽는 순서: 본문 마커 → wrap 그림)
          const wrapText = renderTextSegmentInlineLatex(seg);
          const i = resolveFigureIndexForSegment(sIdx + 1, nextFigText);
          if (!figIdxConsumedByGroup.has(i)) {
            emittedFigIdxs.add(i);
            // 그림 뒤 문단도 그림 옆자리가 남는 동안 이어서 흘린다(남은 글은 본문 너비로 돌아간다).
            //   이어진 문단은 따로 한 조각으로 두어 배점 표시([N점])가 예전처럼 그 끝에 붙게 한다.
            const contSeg = hasSubQMarker || useLegacyInlineWrapMode() || !wrapContinuationEnabled()
              ? null
              : wrapContinuationSegment(sIdx + 2);
            const contText = contSeg ? renderTextSegmentInlineLatex(contSeg).trim() : '';
            const split = contText
              ? renderInlineFigureWithTextLatex(i, seg, nextPosition, wrapText, { splitForContinuation: true })
              : null;
            if (split && typeof split === 'object') {
              parts.push(split.head);
              parts.push(contText);
              partsMeta.set(parts.length - 1, { subQ: currentSubQ });
              parts.push(split.tail);
              emittedStemTextLineAny = true;
              sIdx += 2;
              continue;
            }
            // 소문항 본문은 `\hangindent`(번호 좌측 정렬 + 둘째 줄 들여쓰기) 기반인데
            //   wrapfigure 의 parshape 와 충돌해 둘째 줄 들여쓰기가 깨진다.
            //   소문항 wrap 은 좌우 minipage 배치(legacy)로 렌더해 들여쓰기 규칙을 보존한다.
            const renderedInline = hasSubQMarker
              ? renderSubQuestionInlineFigureLatex(i, wrapText, nextPosition, currentSubQ)
              : renderInlineFigureWithTextLatex(i, seg, nextPosition, wrapText);
            if (renderedInline && renderedInline.trim()) {
              parts.push(renderedInline);
              emittedStemTextLineAny = true;
              sIdx += 1;
              continue;
            }
          }
        }
      }
      if (!hasSubQMarker && (nextSeg?.type === 'table' || nextSeg?.type === 'raw_tabular')) {
        const tableType = nextSeg.type === 'table' ? 'struct' : 'raw';
        const nextTableIndex = tableType === 'struct' ? structTableIdx + 1 : rawTableIdx + 1;
        const layout = resolveTableLayout(question, tableType, nextTableIndex);
        const position = String(layout.position || '').trim();
        if (position === 'inline-left' || position === 'inline-right') {
          let rows = [];
          let scale = null;
          if (tableType === 'struct') {
            rows = parseTableLines(nextSeg.lines);
            scale = resolveTableScale(question, 'struct', nextTableIndex);
          } else {
            const raw = nextSeg.lines.join('\n');
            rows = parseRawTabularToRows(autoWrapTabularCells(raw));
            scale = resolveTableScale(question, 'raw', nextTableIndex);
          }
          const renderedInline = renderInlineTableWithTextLatex(
            rows,
            scale,
            layout,
            seg,
            position,
          );
          if (renderedInline && renderedInline.trim()) {
            if (tableType === 'struct') {
              structTableIdx += 1;
            } else {
              rawTableIdx += 1;
            }
            parts.push(renderedInline);
            emittedStemTextLineAny = true;
            sIdx += 1;
            continue;
          }
        }
      }
      // rawLine 간 누적된 "빈 줄 + 단독 [문단] 라인" 수. 다음 실제 콘텐츠/마커 앞에 수직 간격으로 반영.
      const standaloneMathBlock = renderStandaloneMathEnvironmentBlock(seg.lines, { rowFigure: alignedRowFigureLatex });
      if (standaloneMathBlock) {
        parts.push(standaloneMathBlock);
        emittedStemTextLineAny = true;
        continue;
      }
      let outerPendingEmpty = 0;
      const segLineAligns = Array.isArray(seg.lineAligns) ? seg.lineAligns : [];
      for (let rawIdx = 0; rawIdx < seg.lines.length; rawIdx += 1) {
        const alignedEnd = alignedEnvironmentEndIndex(seg.lines, rawIdx);
        if (alignedEnd > rawIdx) {
          const block = renderStandaloneMathEnvironmentBlock(
            seg.lines.slice(rawIdx, alignedEnd + 1),
            { rowFigure: alignedRowFigureLatex },
          );
          if (block) {
            if (outerPendingEmpty > 0) {
              parts.push(`\\par\\vspace{${(0.4 * outerPendingEmpty).toFixed(2)}em}`);
              outerPendingEmpty = 0;
            }
            parts.push(block);
            emittedStemTextLineAny = true;
            partsMeta.set(parts.length - 1, { subQ: currentSubQ });
            rawIdx = alignedEnd;
            continue;
          }
        }
        const rawLine = seg.lines[rawIdx];
        const rawLineAlign = normalizeLineAlignValue(segLineAligns[rawIdx]);
        // [소문항N] 은 독립 라인이므로 여기에서 가로챔. 마커 자체는 출력하지 않고
        // 마커 직전까지 누적된 [문단]/빈 줄 수를 수직 간격으로 반영한다.
        //
        // - 첫 마커(본문 → (1) 사이): outerPendingEmpty 만큼만 반영 → "본문 … 서술하시오."
        //   뒤에 한 줄 띄우고 (1) 이 시작되도록.
        // - 두 번째 이후 마커((1) → (2) 사이): outerPendingEmpty 반영 + 기본 3줄 추가.
        if (SUBQ_MARKER_LINE_RE.test(String(rawLine))) {
          const extra = subQEmittedAny ? 3.0 : 0.0;
          const factor = extra + 0.4 * outerPendingEmpty;
          if (factor > 0.0001) {
            parts.push(`\\par\\vspace{${factor.toFixed(2)}\\baselineskip}`);
          } else {
            // 최소한 paragraph 종료만 해 두어 이후 (N) 라인이 별도 문단으로 시작되도록.
            parts.push('\\par');
          }
          outerPendingEmpty = 0;
          subQEmittedAny = true;
          // [소문항N] 마커의 N 을 현재 소문항 인덱스로 세팅. 이후 push 되는 텍스트 파트가
          // 이 소문항 그룹에 속한 것으로 기록되어 맨 뒤 텍스트에 [N점] suffix 가 붙는다.
          const m = String(rawLine).match(/\[\s*소문항\s*(\d+)\s*\]/);
          if (m) currentSubQ = Number(m[1]);
          continue;
        }
        // 빈 라인 또는 단독 [문단] (ex. "[문단]", "[문단][문단]") → outerPendingEmpty 증가.
        const rawStripped = String(rawLine || '').replace(PARAGRAPH_MARKER_RE, '').trim();
        if (!rawStripped) {
          // 해당 라인 내 [문단] 출현 횟수를 센다.
          const paragraphMatches = String(rawLine || '').match(PARAGRAPH_MARKER_RE);
          outerPendingEmpty += paragraphMatches ? paragraphMatches.length : 1;
          continue;
        }
        const withFigs = replaceFigureMarkersTextPath(rawLine);
        const trimmed = withFigs.trim();
        if (!trimmed) {
          outerPendingEmpty += 1;
          continue;
        }
        const subLines = trimmed.split(PARAGRAPH_MARKER_RE);
        // 연속된 [문단] 마커는 빈 subLine 들로 나타난다. 이를 누적 세어
        // content 사이에 \vspace 로 반영한다 (세트형 (1)/(2) 사이 간격 등).
        // 라인의 첫 콘텐츠 앞에는 outerPendingEmpty 를 선반영한다.
        let pendingEmpty = outerPendingEmpty;
        let emittedAny = false;
        outerPendingEmpty = 0;
        for (let i = 0; i < subLines.length; i++) {
          const sub = subLines[i].trim();
          if (!sub) {
            pendingEmpty += 1;
            continue;
          }
          // 한 sub 안에 "...(1)..." "...(2)..." 가 공백과 함께 섞여있는 경우(HWPX 추출에서
          // [문단] 가 누락되는 케이스)에도, " (N) " 마커 위치에서 분할해 별도 paragraph 로 낸다.
          // 단, 이미 [소문항N] 마커로 경계가 잡혀 있다면 본문 인용 오분할 방지를 위해 스킵.
          const pieces = hasSubQMarker ? [sub] : splitAtSubQuestionMarkers(sub);
          for (let p = 0; p < pieces.length; p += 1) {
            const piece = pieces[p];
            if (emittedAny) {
              parts.push('\\par');
              if (pendingEmpty > 0) {
                parts.push(`\\vspace{${(0.4 * pendingEmpty).toFixed(2)}em}`);
              }
            } else if (pendingEmpty > 0) {
              // 라인 앞쪽에 누적된 빈줄 → 이 라인의 첫 콘텐츠 앞에 반영.
              parts.push(`\\par\\vspace{${(0.4 * pendingEmpty).toFixed(2)}em}`);
            }
            pendingEmpty = 0;
            // extractor 가 [소문항N] 마커를 주입하지 않은 레거시 세트형 대응:
            //   조각이 "(N)" 으로 시작하면 currentSubQ 를 해당 N 으로 갱신.
            if (!hasSubQMarker) {
              const leading = piece.match(/^\s*[（(]\s*(\d+)\s*[)）]/);
              if (leading) {
                if (subQEmittedAny) {
                  parts.push('\\par\\vspace{3.00\\baselineskip}');
                }
                currentSubQ = Number(leading[1]);
                subQEmittedAny = true;
              }
            }
            const explicitSubQLabel = piece.match(/^\s*[（(]\s*(\d+)\s*[)）]/);
            const isExplicitSubQBodyLine =
              hasSubQMarker
              && currentSubQ > 0
              && explicitSubQLabel
              && Number(explicitSubQLabel[1]) === currentSubQ;
            if (piece.includes(INLINE_FIG_SENTINEL_PREFIX)) {
              // inline-text(글 중간) 그림: 라인 전체를 한 paragraph 로 렌더하되,
              // 그림 sentinel 은 resolver 가 텍스트 모드 그대로 끼워넣는다.
              let rendered = renderStemTextLine(piece, equations, '', {
                allowTallMathTopPad: emittedStemTextLineAny,
                fontSizePt: questionFontSizePt,
                inlineFigureResolver: (figI) => renderInlineTextFigureLatex(figI),
              });
              rendered = rendered.replace(
                inlineFigureSplitRegex(),
                (_m, n) => renderInlineTextFigureLatex(Number(n)),
              );
              if (rendered.trim()) {
                const effectiveLineAlign = isExplicitSubQBodyLine ? 'left' : rawLineAlign;
                if (effectiveLineAlign === 'center') {
                  rendered = `\\begin{center}\n${rendered}\n\\end{center}`;
                } else if (effectiveLineAlign === 'right') {
                  rendered = `\\begin{flushright}\n${rendered}\n\\end{flushright}`;
                }
                parts.push(rendered);
                emittedStemTextLineAny = true;
                partsMeta.set(parts.length - 1, { subQ: currentSubQ });
              }
            } else if (/\\includegraphics/.test(piece)) {
              parts.push(piece);
            } else {
              // JS 의 "첫 텍스트 조각" 은 TeX 조판 후의 시각적 첫 줄이 아니다.
              // 큰 수식 패딩은 항상 실제 렌더에 남기고, 짝슬롯 정렬은 2-pass anchor
              // 좌표가 TeX 의 실제 줄 배치를 측정해서 보정하게 둔다.
              let rendered = renderStemTextLine(piece, equations, '', {
                allowTallMathTopPad: emittedStemTextLineAny,
                fontSizePt: questionFontSizePt,
              });
              if (
                hasSubQMarker
                && currentSubQ > 0
                && !isExplicitSubQBodyLine
                && !piece.includes('[수식줄바꿈')
                && !hasMathDisplayLineMarker(piece)
                && rendered.trim()
              ) {
                const contentTex = smartTexLine(piece, equations, {
                  visualLineTallMathPad: false,
                });
                if (contentTex.trim()) {
                  rendered = `{${stretchWithFontTex('1.53', questionFontSizePt)}\\lineskiplimit=0.4em\\lineskip=0.8em${renderBoxLabelContinuationParagraph(subQuestionLabelTex(currentSubQ), contentTex)}\\par}`;
                }
              }
              if (rendered.trim()) {
                // 라인별 정렬값에 따라 center/right/justify 환경으로 감싼다.
                //   - 원본 HWPX 문단 속성으로 center 가 기록되어 있거나,
                //   - 사용자가 리뷰 UI 에서 `[문단:가운데]` 마커를 넣어 정규화된 경우,
                //   두 경로 모두 seg.lineAligns 에 반영되어 여기로 흘러온다.
                //   \begin{center} 환경은 앞뒤로 `\par` 를 추가하지 않아 본문 흐름을
                //   유지하며, `\vspace`/outerPendingEmpty 기반 간격 계산과 독립적이다.
                // 세트형 소문항 본문 `(N) ...` 은 HWPX 원본에서 우측 정렬 메타가 섞여
                // 들어오는 사례가 있다. [소문항N] 마커로 경계가 확정된 경우 이 라인은
                // 레이아웃용 소문항 텍스트이므로 기존 DB 메타와 무관하게 좌측 정렬한다.
                const effectiveLineAlign = isExplicitSubQBodyLine ? 'left' : rawLineAlign;
                if (effectiveLineAlign === 'center') {
                  rendered = `\\begin{center}\n${rendered}\n\\end{center}`;
                } else if (effectiveLineAlign === 'right') {
                  rendered = `\\begin{flushright}\n${rendered}\n\\end{flushright}`;
                }
                parts.push(rendered);
                emittedStemTextLineAny = true;
                // 현재 파트가 속한 소문항 인덱스를 기록.
                partsMeta.set(parts.length - 1, { subQ: currentSubQ });
              }
            }
            emittedAny = true;
          }
        }
      }
    } else if (seg.type === 'display_math_block') {
      parts.push(renderDisplayMathStemBlock(seg.lines, equations, {
        fontSizePt: questionFontSizePt,
      }));
    } else if (seg.type === 'bogi' || seg.type === 'deco') {
      const markerText = (seg.lines || []).join('\n');
      const markers = markerText.match(
        /\[\[PB_FIG_[^\]]+\]\]|\[(?:그림|도형|도표)\]/g,
      ) || [];
      let inlineBoxFigureIdx = null;
      let inlineBoxPosition = '';
      // 한 박스 안에 어울림 그림이 하나인 경우에만 박스 전체 본문과 결합한다.
      // 여러 그림/그룹은 기존 순차 블록 렌더를 유지해 출력 순서를 보존한다.
      if (markers.length === 1) {
        const tokenMatch = markers[0].match(/^\[\[PB_FIG_([^\]]+)\]\]$/);
        const tokenIdx = tokenMatch
          ? itemIdToLocalIdx.get(String(tokenMatch[1] || '').trim())
          : undefined;
        let candidateIdx;
        if (Number.isInteger(tokenIdx)) {
          candidateIdx = tokenIdx;
        } else {
          candidateIdx = figIdx;
          while (emittedFigIdxs.has(candidateIdx)) candidateIdx += 1;
        }
        const candidateLayout = layoutForIndex(candidateIdx) || {};
        const candidatePosition = String(candidateLayout.position || '').trim();
        if (
          (candidatePosition === 'inline-left' || candidatePosition === 'inline-right')
          && candidateIdx < figurePaths.length
          && !figIdxConsumedByGroup.has(candidateIdx)
          && !groupByStartFigIdx.has(candidateIdx)
        ) {
          inlineBoxFigureIdx = candidateIdx;
          inlineBoxPosition = candidatePosition;
          suppressedInlineBoxFigIdxs.add(candidateIdx);
        }
      }
      // 상자 안의 표를 미리 짠다. 표 번호(raw:N)는 본문에 나온 순서 그대로 센다.
      //   상자 안에서는 글 옆에 두는 배치를 쓰지 않고 그 자리에 가운데로 둔다.
      const boxTableTex = (Array.isArray(seg.boxTables) ? seg.boxTables : []).map((tableLines) => {
        rawTableIdx += 1;
        const tableRows = parseRawTabularToRows(autoWrapTabularCells(tableLines.join('\n')));
        const tableScale = resolveTableScale(question, 'raw', rawTableIdx);
        const tableLayout = resolveTableLayout(question, 'raw', rawTableIdx);
        return renderTableLatex(
          tableRows,
          equations,
          tableScale,
          stemSizePt,
          { ...tableLayout, position: 'below-stem' },
        );
      });
      // 상자 바로 앞 본문(사이의 그림은 건너뛴다). 증명 유형인지 가릴 때 본다.
      let boxLeadText = '';
      for (let j = sIdx - 1; j >= 0; j -= 1) {
        if (segments[j]?.type === 'figure') continue;
        if (segments[j]?.type === 'text') boxLeadText = segments[j].lines.join('\n');
        break;
      }
      const boxOptions = {
        fontSizePt: questionFontSizePt,
        boxTables: boxTableTex,
        proof: seg.type === 'deco' && isProofBox(seg.lines, boxLeadText),
        columns: seg.type === 'bogi' ? bogiBoxColumns : decoBoxColumns,
        // 표 옆 왼쪽 칸에 든 상자는 칸 폭을 다 쓴다(칸 안에는 본문 들여쓰기가 없다).
        widthTex: sideTable && sIdx === sideTable.boxIdx ? '\\linewidth' : '',
        contentWrapper: Number.isInteger(inlineBoxFigureIdx)
          ? (content) => renderInlineFigureWithTextLatex(
            inlineBoxFigureIdx,
            null,
            inlineBoxPosition,
            content,
          )
          : null,
      };
      const rendered = seg.type === 'bogi'
        ? renderBogiBoxLatex(seg.lines, equations, replaceFigureMarkers, boxOptions)
        : renderDecoBoxLatex(seg.lines, equations, replaceFigureMarkers, boxOptions);
      if (Number.isInteger(inlineBoxFigureIdx)) {
        suppressedInlineBoxFigIdxs.delete(inlineBoxFigureIdx);
      }
      parts.push(currentSubQ > 0
        ? renderSubQuestionIndentedBlock(subQuestionLabelTex(currentSubQ), rendered)
        : rendered);
    } else if (seg.type === 'table') {
      structTableIdx += 1;
      const scale = resolveTableScale(question, 'struct', structTableIdx);
      const layout = resolveTableLayout(question, 'struct', structTableIdx);
      const rows = parseTableLines(seg.lines);
      const position = String(layout.position || '').trim();
      const nextSeg = segments[sIdx + 1];
      if (
        (position === 'inline-left' || position === 'inline-right')
        && nextSeg?.type === 'text'
      ) {
        const renderedInline = renderInlineTableWithTextLatex(
          rows,
          scale,
          layout,
          nextSeg,
          position,
        );
        if (renderedInline && renderedInline.trim()) {
          parts.push(renderedInline);
          emittedStemTextLineAny = true;
          sIdx += 1;
          continue;
        }
      }
      parts.push(renderTableLatex(rows, equations, scale, stemSizePt, layout));
    } else if (seg.type === 'raw_tabular') {
      // VLM 이 작성한 \begin{tabular}{...}...\end{tabular} 블록.
      // 1) autoWrapTabularCells 로 각 셀을 수식/텍스트 모드로 감싸고
      // 2) parseRawTabularToRows 로 struct 와 같은 rows 구조로 해체한 뒤
      // 3) renderTableLatex 에 넘겨 struct 와 동일한 그리드 렌더 경로로 통일한다.
      //
      // 이렇게 하면 가로 스케일, 세로 스케일, 컬럼별 독립 너비, 셀 정가운데 정렬,
      // 폰트 크기 보정까지 한 가지 메커니즘으로 일관되게 동작한다.
      rawTableIdx += 1;
      const raw = seg.lines.join('\n');
      const patched = autoWrapTabularCells(raw);
      const rows = parseRawTabularToRows(patched);
      const scale = resolveTableScale(question, 'raw', rawTableIdx);
      const layout = resolveTableLayout(question, 'raw', rawTableIdx);
      const position = String(layout.position || '').trim();
      const nextSeg = segments[sIdx + 1];
      if (
        rows.length > 0
        && (position === 'inline-left' || position === 'inline-right')
        && nextSeg?.type === 'text'
      ) {
        const renderedInline = renderInlineTableWithTextLatex(
          rows,
          scale,
          layout,
          nextSeg,
          position,
        );
        if (renderedInline && renderedInline.trim()) {
          parts.push(renderedInline);
          emittedStemTextLineAny = true;
          sIdx += 1;
          continue;
        }
      }
      if (rows.length === 0) {
        // 해체 실패 — 원본을 그대로 중앙 정렬 출력 (fallback).
        const align = layout.position === 'inline-right' || layout.anchor === 'right'
          ? 'right'
          : layout.position === 'inline-left' || layout.anchor === 'left'
            ? 'left'
            : 'center';
        const offset = clampTableOffsetEm(layout.offsetXEm);
        const shifted = offset === 0 ? patched : `\\hspace*{${offset.toFixed(2)}em}${patched}`;
        if (align === 'right') {
          parts.push(`\\par\\noindent\\hfill ${shifted}\\par`);
        } else if (align === 'left') {
          parts.push(`\\par\\noindent ${shifted}\\hfill\\null\\par`);
        } else {
          parts.push(`\\par\\noindent\\hfill ${shifted}\\hfill\\null\\par`);
        }
      } else {
        parts.push(renderTableLatex(rows, equations, scale, stemSizePt, layout));
      }
    } else if (seg.type === 'figure') {
      // parseStemSegments 후처리에서 본문 중간의 [그림] 마커를 별도 figure 세그먼트로 승격시킨다.
      // seg.lines 는 ["[그림]"] 한 줄. replaceFigureMarkers 가 figIdx 를 순차 소비하면서
      // renderFigureLatex / renderFigureGroupLatex 의 출력으로 치환한다.
      //   - figIdxConsumedByGroup 에 포함된 마커(그룹의 2번째 이후 멤버)는 replaceFigureMarkers
      //     가 빈 문자열을 반환 → 이 경우 현재 seg 에서는 아무것도 push 하지 않는다
      //     (그룹 대표 figure seg 가 이미 본체를 방출했기 때문).
      const segText = seg.lines[0] || '[그림]';
      const inlineIdx = figMarkerCountUpTo(sIdx);
      const inlineLayout = layoutForIndex(inlineIdx) || {};
      const inlinePosition = String(inlineLayout.position || '').trim();
      const nextSeg = segments[sIdx + 1];
      if (
        (inlinePosition === 'inline-left' || inlinePosition === 'inline-right')
        && nextSeg?.type === 'text'
        && figureSegWillEmit(sIdx)
      ) {
        const i = resolveFigureIndexForSegment(sIdx, segText);
        if (!figIdxConsumedByGroup.has(i)) {
          emittedFigIdxs.add(i);
          const renderedInline = renderInlineFigureWithTextLatex(
            i,
            nextSeg,
            inlinePosition,
          );
          if (renderedInline && renderedInline.trim()) {
            parts.push(renderedInline);
            sIdx += 1;
            continue;
          }
        }
      }
      const rendered = replaceFigureMarkers(segText);
      if (rendered && rendered.trim()) {
        parts.push(rendered);
      }
    }
  }

  // 마지막으로 방출된 "Big block" 의 타입을 기억해두면, 뒤이어 오는 선택지/5지선다 앞 간격을
  // 그 블록 타입에 맞는 gap (박스/그림·표) 으로 통일할 수 있다.
  // 선지 아래로 미룬 그림의 자리는 본문 끝 블록으로 치지 않는다(그 앞 블록 기준으로 선지 앞 간격을 고른다).
  let trailingSegIdx = segments.length - 1;
  while (trailingSegIdx >= 0 && isBelowChoiceFigureSeg(trailingSegIdx)) trailingSegIdx -= 1;
  let trailingBigType =
    trailingSegIdx >= 0 && isBigBlockType(segments[trailingSegIdx].type)
      ? segments[trailingSegIdx].type
      : null;
  parts.push(`% DBG after-stem: figIdx=${figIdx}/${figurePaths.length} trailingBigType=${trailingBigType}`);
  // Trailing fallback: stem 마커 수가 figurePaths 개수보다 적어 누락된 figure 가 있으면 보충.
  //   기존 로직은 figIdx(마커 카운터) 부터 순차 방출이었으나, token 경로에서 같은 itemId 를
  //   반복 참조하거나 stem 마커가 순서를 뒤집는 케이스에서는 이 기준이 맞지 않는다.
  //   따라서 실제로 "한 번도 방출되지 않은" local idx 만 순서대로 보충한다.
  if (!isImageChoice && !isMixedImageChoice && !isBlankChoiceQuestion(question) && emittedFigIdxs.size < figurePaths.length) {
    for (let i = 0; i < figurePaths.length; i += 1) {
      if (emittedFigIdxs.has(i)) continue;
      if (figIdxConsumedByGroup.has(i)) continue;
      // 본문에 자리가 없는 선지 아래 그림도 선지 뒤로 미룬다.
      if (belowChoiceFigIdxs.has(i)) {
        emittedFigIdxs.add(i);
        deferBelowChoiceFigure(i);
        continue;
      }
      const group = groupByStartFigIdx.get(i);
      let rendered;
      if (group) {
        rendered = renderFigureGroupLatex(group);
        // group members 전체를 한 번에 방출 표시.
        for (const m of group.members) emittedFigIdxs.add(m);
      } else {
        rendered = renderFigureLatex(i);
        emittedFigIdxs.add(i);
      }
      if (rendered && rendered.trim()) {
        parts.push('% DBG trailing-fig push');
        parts.push(FIG_GAP_TOP);
        parts.push(rendered);
        trailingBigType = 'figure';
      }
    }
  }

  // ─── 점수 suffix 부착 ───
  // - 세트형(meta.score_parts 있음) : 각 소문항 그룹의 마지막 텍스트 파트 끝에 " [N점]".
  // - 단문항                        : subQ === 0 그룹의 마지막 텍스트 파트 끝에 " [N점]".
  //   (마지막 텍스트 파트가 없으면, 선택지/박스 뒤로 fallback 은 하지 않음.)
  if (includeQuestionScore) {
    // subQ → parts 의 마지막 인덱스 맵 구성.
    const lastIdxBySubQ = new Map();
    for (const [idx, meta] of partsMeta.entries()) {
      lastIdxBySubQ.set(meta.subQ, idx);
    }
    const appendScoreSuffix = (partIdx, scoreText) => {
      if (partIdx == null || partIdx < 0 || partIdx >= parts.length) return;
      const cur = parts[partIdx];
      if (typeof cur !== 'string' || cur.length === 0) return;
      // "\ [N점]" : \ = 고정폭 공백(hbox 내에서도 유지). \enspace 는 단락 종료 전에는 줄바꿈 허용이라
      // 한 줄 끝에서 점수가 다음 줄로 내려가 보일 수 있음 → \ 를 사용해 마지막 어절과 밀착.
      let scoreLabel;
      let suffix;
      if (isNeunginProfile) {
        const isNeunginEssay = question?.__neunginSeodapKind === 'essay';
        scoreLabel = isNeunginEssay
          ? `(${escapeLatexText(scoreText)}점, 부분 점수 있음)`
          : `(${escapeLatexText(scoreText)}점)`;
        suffix = isNeunginEssay
          ? `\\allowbreak\\hspace*{\\fill}{\\small\\mbox{${scoreLabel}}}`
          : `\\ {\\small\\mbox{${scoreLabel}}}`;
      } else if (isSoseonProfile && soseonEssayIdx > 0) {
        const isSubPartScore = Boolean(setSubScores) && partIdx !== lastIdxBySubQ.get(0);
        scoreLabel = isSubPartScore
          ? `[${escapeLatexText(scoreText)}점, 부분 점수 있음]`
          : `[${escapeLatexText(scoreText)}점]`;
        suffix = `\\ {\\small\\mbox{${scoreLabel}}}`;
      } else {
        scoreLabel = gyeongsinEssayIdx > 0
          ? `[${escapeLatexText(scoreText)}점, 부분점수 있음]`
          : `[${escapeLatexText(scoreText)}점]`;
        suffix = gyeongsinEssayIdx > 0
          ? `\\allowbreak\\hspace*{\\fill}{\\small\\mbox{${scoreLabel}}}`
          : `\\ {\\small\\mbox{${scoreLabel}}}`;
      }
      // 세트형 소문항은 "(N) ..." 을 `{\setbox0=\hbox{...} ... \par}` 한 그룹으로 감싸 렌더한다.
      // 이 경우 `\par}` 바깥에 suffix 를 붙이면 그룹이 이미 paragraph 를 종료한 뒤라
      // 점수가 새 paragraph 로 떨어져 "줄바꿈된 상태"로 보이게 된다.
      // → `\par}` 으로 끝나는 파트는 `\par` 직전(그룹 내부 본문 끝)에 suffix 를 삽입해
      //   본문 마지막 어절과 같은 paragraph 에 포함시킨다.
      //
      // 사용자 요청 34차: 세트형 소문항 `(N) ...` 은 실제로 이중 래핑 구조를 가진다.
      //   `renderStemTextLine` 의 출력 말미:
      //     {\setstretch{...}... {\setbox0=\hbox{(N)\ }\hangindent=\wd0\hangafter=1
      //                          \noindent\makebox[\wd0][l]{(N)\ }<본문>\par}\par}
      //                                                                ^^^^^^^^^^
      //                                                          inner \par} + outer \par}
      //   단일 `\par}` 매칭으로는 OUTER 를 잡아 suffix 가 inner 그룹 **바깥** 에 들어가
      //   → hangindent 가 풀린 새 paragraph 로 `[N점]` 이 떨어져 보이는 버그 발생.
      //   해결: 이중 `\par}\par}` 를 우선 탐지해 inner \par 직전에 삽입.
      const nestedParClose = /\\par\}\s*\\par\}\s*$/;
      const hangingParClose = /\\par\}\s*$/;
      if (nestedParClose.test(cur)) {
        parts[partIdx] = cur.replace(nestedParClose, `${suffix}\\par}\\par}`);
      } else if (hangingParClose.test(cur)) {
        parts[partIdx] = cur.replace(hangingParClose, `${suffix}\\par}`);
      } else {
        parts[partIdx] = `${cur}${suffix}`;
      }
    };
    if (setSubScores) {
      if ((isDongdoProfile || isSoseonProfile) && (dongdoEssayIdx > 0 || soseonEssayIdx > 0) && !isNonFinalSplitPart) {
        let subScoreSum = 0;
        for (const v of setSubScores.values()) {
          if (Number.isFinite(Number(v))) subScoreSum += Number(v);
        }
        const totalScoreVal = subScoreSum > 0
          ? subScoreSum
          : resolveQuestionScore(question, questionScoreByQuestionId || {});
        const totalTxt = formatQuestionScore(totalScoreVal);
        if (totalTxt) {
          const headIdx = lastIdxBySubQ.get(0);
          appendScoreSuffix(headIdx, isSoseonProfile ? totalTxt : `총 ${totalTxt}`);
        }
      }
      // 세트형: 각 소문항별 점수 부착.
      for (const [subKey, value] of setSubScores.entries()) {
        const subNum = Number(subKey);
        if (!Number.isFinite(subNum)) continue;
        const partIdx = lastIdxBySubQ.get(subNum);
        appendScoreSuffix(partIdx, formatQuestionScore(value));
      }
    } else if (singleScoreText) {
      // 단문항: subQ===0 그룹의 마지막 텍스트에 총점.
      // currentSubQ 가 한번도 증가하지 않은 경우 모든 텍스트는 subQ:0 그룹.
      const partIdx = lastIdxBySubQ.get(0);
      appendScoreSuffix(partIdx, singleScoreText);
    }
  }

  if (choices.length > 0) {
    // 5지선다 바로 위 블록이 그림/표/박스면 해당 블록 타입의 "아래" 여백(위 여백과 동일값) 적용.
    const choiceGap = trailingBigType ? gapAfter(trailingBigType) : BLOCK_GAP;
    parts.push(`% DBG choices-gap: trailingBigType=${trailingBigType} gap=${choiceGap.replace(/\\/g, '\\\\')}`);
    parts.push(choiceGap);
    parts.push(isBlankChoiceQuestion(question)
      ? renderBlankChoicesLatex(question, choices, equations, {
        fontSizePt: questionFontSizePt,
        figurePaths,
      })
      : (isMixedImageChoice
        ? renderMixedImageChoicesLatex(mixedChoiceStemFigureCount)
        : (isImageChoice
          ? renderImageChoicesLatex(imageChoiceStemFigureCount)
          : renderChoicesLatex(choices, equations, layoutColumns, {
            fontSizePt: questionFontSizePt,
          }))));
    // 선지 아래 그림: 본문 흐름에서 미뤄 둔 그림을 선지 뒤에 그림 위 간격을 두고 찍는다.
    for (const i of deferredBelowChoiceFigs) {
      const rendered = renderFigureLatex(i);
      if (!rendered || !rendered.trim()) continue;
      parts.push('% DBG below-choices-fig push');
      parts.push(FIG_GAP_TOP);
      parts.push(rendered);
    }
  }

  parts.push('\\par');
  parts.push('\\endgroup');

  return parts.join('\n');
}

/* ------------------------------------------------------------------ */
/*  Single question (standalone, PNG)                                  */
/* ------------------------------------------------------------------ */

export function buildTexSource(question, options = {}) {
  const {
    fontFamily = 'Malgun Gothic',
    fontBold = 'Malgun Gothic Bold',
    stemSizePt = 12,
    previewIndependentSetCommonStem = false,
  } = options;

  const lines = [
    '\\documentclass[12pt,varwidth=16cm]{standalone}',
    '\\usepackage{fontspec}',
    '\\usepackage{amsmath,amssymb}',
    ...unicodeMathDelimiterLines(),
    ...koreanMatrixMacroLines(),
    '\\usepackage{array}',
    '\\usepackage{kotex}',
    // 어절 중간에서 줄바꿈 금지: 공백(어절 경계)에서만 개행.
    '\\XeTeXlinebreaklocale ""',
    '\\XeTeXlinebreakskip=0pt plus 0pt minus 0pt',
    // 공백 폭을 절대 늘리지 않도록 tolerance/emergencystretch 를 0.
    '\\tolerance=9999',
    '\\emergencystretch=0pt',
    // 인라인 수식 내부 binary op / relation 위치에서 자동 줄바꿈 차단.
    '\\binoppenalty=10000',
    '\\relpenalty=10000',
    '\\usepackage{graphicx}',
    '\\usepackage{wrapfig}',
    // adjustbox: \includegraphics 에 'max width' 같은 확장 키 사용.
    '\\usepackage[export]{adjustbox}',
    '\\usepackage{xcolor}',
    '\\usepackage[normalem]{ulem}',
    '\\usepackage{enumitem}',
    '\\usepackage{setspace}',
    '\\usepackage[most]{tcolorbox}',
    '\\newlength{\\tblcellwd}',
    '\\newlength{\\tblcellht}',
    ...tableColumnLengthLines(),
    '\\newsavebox{\\YggChoiceMeasureBox}',
    '\\newcount\\YggChoiceLayout',
    ...measuredWrapMacroLines(),
    '\\newcommand{\\mtemptybox}{\\ensuremath{\\mathord{\\mkern2mu\\vcenter{\\hbox{\\setlength{\\fboxsep}{0pt}\\framebox[0.92em][c]{\\rule{0pt}{0.92em}}}}\\mkern2mu}}}',
    '\\newcommand{\\mtshapesquare}{\\ensuremath{\\mathord{\\mkern1mu\\vcenter{\\hbox{\\setlength{\\fboxsep}{0pt}\\framebox[0.88em][c]{\\rule{0pt}{0.88em}}}}\\mkern1mu}}}',
    '\\newcommand{\\mtexponentemptybox}{\\vcenter{\\hbox{\\scriptsize\\setlength{\\fboxsep}{0pt}\\framebox[0.72em][c]{\\rule{0pt}{0.72em}}}}}',
    '\\newcommand{\\mtsqrtpad}[1]{\\sqrt{\\vphantom{\\raisebox{0.10em}{$\\displaystyle #1$}}\\smash{\\lower0.16em\\hbox{$\\displaystyle #1$}}}\\mkern2mu}',
    ...visualCenterMacroLines(),
    ...visualLineTallMathPadMacroLines(),
    '\\newcommand{\\mtparallel}{\\mathbin{\\smash{\\raisebox{0.06em}{$/\\mkern-2mu/$}}}}',
    ...boxMathVisualCenterMacroLines(),
    ...setBuilderMacroLines(),
    ...labelColonMacroLines(),
    '\\providecommand{\\questionnumber}[1]{\\textbf{#1}}',
    '',
    `\\setmainfont{${fontFamily}}[`,
    `  BoldFont = ${fontBold},`,
    ']',
    `\\setmainhangulfont{${fontFamily}}[`,
    `  BoldFont = ${fontBold},`,
    ']',
    '',
    '\\pagestyle{empty}',
    '\\setstretch{1.7}',
    // em 기반 → 폰트 크기에 비례 스케일 (분수/큰 수식 포함 줄의 여유 간격도 비례).
    '\\lineskiplimit=0.4em',
    '\\lineskip=1.2em',
    '\\spaceskip=1.2\\fontdimen2\\font plus 1.2\\fontdimen3\\font minus 1.2\\fontdimen4\\font',
    '\\setlength{\\parindent}{0pt}',
    '\\setlength{\\parskip}{0.4em}',
    '',
    '\\begin{document}',
    '\\raggedright',
    '\\lineskiplimit=0.4em\\lineskip=1.2em',
  ];

  const renderQuestion = previewIndependentSetCommonStem === true
    ? wrapIndependentSetQuestionsForSinglePreview([question])[0]
    : question;
  return lines.join('\n') + '\n' + renderOneQuestion(renderQuestion, { stemSizePt }) + '\n\\end{document}\n';
}

function splitAnswerRenderLines(answer) {
  const source = String(answer || '').trim();
  if (!source) return ['-'];
  const markerRe = /(?<![A-Za-z가-힣\\])\(\s*\d{1,2}\s*\)|[①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳]/g;
  const matches = [...source.matchAll(markerRe)];
  if (matches.length < 2) return [source];
  const lines = [];
  const firstIndex = matches[0].index ?? 0;
  const prefix = source.slice(0, firstIndex).trim();
  if (prefix) lines.push(prefix);
  for (let i = 0; i < matches.length; i += 1) {
    const start = matches[i].index ?? 0;
    const end = i + 1 < matches.length ? (matches[i + 1].index ?? source.length) : source.length;
    const line = source.slice(start, end).trim();
    if (line) lines.push(line);
  }
  return lines.length > 0 ? lines : [source];
}

function scaleAnswerCjkTextInTex(tex, fontSizePt) {
  const size = Math.max(7, Math.min(36, Number(fontSizePt) || 16));
  const lead = size * 1.35;
  const parts = [];
  let buf = '';
  let inMath = false;
  for (let i = 0; i < String(tex || '').length; i += 1) {
    const ch = tex[i];
    if (ch === '$' && tex[i - 1] !== '\\') {
      if (buf) {
        parts.push({ math: inMath, text: buf });
        buf = '';
      }
      parts.push({ math: inMath, text: ch });
      inMath = !inMath;
      continue;
    }
    buf += ch;
  }
  if (buf) parts.push({ math: inMath, text: buf });
  return parts.map((part) => {
    if (part.math || part.text === '$') return part.text;
    return part.text.replace(
      KOREAN_SEG_RE,
      (match) => `{\\fontsize{${size.toFixed(2)}pt}{${lead.toFixed(2)}pt}\\selectfont ${match}}`,
    );
  }).join('');
}

function answerSubpartLine(line) {
  const match = String(line || '').match(/^\s*((?:\(\s*\d{1,2}\s*\)|[①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳]))\s*([\s\S]*)$/);
  if (!match) return null;
  return {
    label: match[1].replace(/\s+/g, ''),
    value: match[2].trim() || '-',
  };
}

const ANSWER_FIGURE_MARKER_RE = /\[\[PB_ANSWER_FIG_[^\]]+\]\]|\[그림\]|\[\s*image\s*\]/gi;

const EXPLANATION_FIGURE_MARKER_RE = /\[그림(?:\s*:[^\]]*)?\]/g;
const EXPLANATION_SAME_LINE = '@@YGGEXPLSAME@@';

// 마크다운 표 한 줄을 칸으로 나눈다. $…$ 안의 | (절댓값)는 칸 구분이 아니다.
function splitMarkdownTableRow(line) {
  const src = String(line || '').trim().replace(/^\|/, '').replace(/\|$/, '');
  const cells = [];
  let cur = '';
  let inMath = false;
  for (let k = 0; k < src.length; k += 1) {
    const ch = src[k];
    if (ch === '\\' && k + 1 < src.length) {
      cur += ch + src[k + 1];
      k += 1;
    } else if (ch === '|' && !inMath) {
      cells.push(cur.trim());
      cur = '';
    } else {
      if (ch === '$') inMath = !inMath;
      cur += ch;
    }
  }
  cells.push(cur.trim());
  return cells;
}

// 마크다운 표의 각 줄 앞에 넣는 버팀대. 이 표시로 "마크다운 표에서 만든 표"를 알아본다.
const MARKDOWN_TABLE_STRUT = '\\rule[-0.9ex]{0pt}{3.1ex}';

// 표 칸 하나를 수식 모드 글로 바꾼다. $…$ 는 수식 그대로, 그 밖의 글(한글 등)은 \text{} 로 넣는다.
function markdownTableCellToMath(cell) {
  return String(cell || '')
    .split(/(?<!\\)\$/)
    .map((piece, k) => {
      const value = piece.trim();
      if (!value) return '';
      return k % 2 === 1 ? value : `\\text{${escapeLatexText(value)}}`;
    })
    .filter(Boolean)
    .join('\\,');
}

/**
 * 해설 전사본의 마크다운 표("| a | b |" 줄이 두 줄 이상 이어진 것. 증감표 등)를 엔진이 그리는 array 표 한 줄로 바꾼다.
 * 구분 줄(|---|---|)은 버린다. 표가 없으면 본문을 그대로 돌려준다.
 */
export function explanationMarkdownTablesToArray(text) {
  const source = String(text || '');
  if (!/^\s*\|.*\|\s*$/m.test(source)) return source;
  const lines = source.replace(/\r\n/g, '\n').split('\n');
  const isRow = (line) => /^\s*\|.*\|\s*$/.test(line);
  const out = [];
  for (let i = 0; i < lines.length; i += 1) {
    let j = i;
    while (j < lines.length && isRow(lines[j])) j += 1;
    if (j === i) {
      out.push(lines[i]);
      continue;
    }
    const rows = lines.slice(i, j)
      .map(splitMarkdownTableRow)
      .filter((cells) => !cells.every((cell) => /^:?-+:?$/.test(cell)));
    if (j - i < 2 || rows.length === 0) {
      out.push(...lines.slice(i, j));
    } else {
      const cols = Math.max(...rows.map((cells) => cells.length));
      // 줄마다 버팀대를 넣어 분수·화살표가 가로줄에 닿지 않게 한다.
      const body = rows
        .map((cells) => `${MARKDOWN_TABLE_STRUT}${Array.from({ length: cols }, (_, k) => markdownTableCellToMath(cells[k])).join(' & ')}`)
        .join(' \\\\ \\hline ');
      out.push(`$\\begin{array}{|${'c|'.repeat(cols)}} \\hline ${body} \\\\ \\hline \\end{array}$`);
    }
    i = j - 1;
  }
  return out.join('\n');
}

/**
 * 해설 전사본의 [그림] 표시를 해설 그림 자리 표시(@@YGGEXPLFIG<n>@@ 문단)로 바꾼다.
 * 그림이 표시보다 많으면 남은 그림을 해설 끝에 붙이고, 그림 없는 표시는 지운다. 그림이 없으면 본문을 그대로 둔다.
 */
export function placeExplanationFigureTokens(text, figureCount, specs = []) {
  const source = String(text || '');
  const count = Math.max(0, Number(figureCount) || 0);
  if (count === 0) return source;
  let used = 0;
  let out = '';
  let last = 0;
  let previousInline = false;
  for (const match of source.matchAll(EXPLANATION_FIGURE_MARKER_RE)) {
    const [marker] = match;
    const offset = match.index;
    const inline = used < count && specs[used]?.placement === 'inline';
    let before = source.slice(last, offset);
    if (previousInline) before = before.replace(/^\s*\n\s*/, ' ');
    if (inline) before = before.replace(/\s*\n\s*$/, ' ');
    out += before;
    last = offset + marker.length;
    previousInline = inline;
    if (used >= count) continue;
    if (inline) {
      // 그림 파일은 글과 수식을 조판한 뒤 해당 글자의 자리에 넣는다.
      out += String.fromCharCode(EXPLANATION_INLINE_CODE + used++);
      continue;
    }
    // 표시 바로 뒤 같은 줄에 글이 있으면 그 문단 앞에 SAME 표시를 남긴다(왼쪽 그림·가로 묶음 설명이 그 줄만 가져간다).
    const lineEnd = source.indexOf('\n', offset + marker.length);
    const rest = source.slice(offset + marker.length, lineEnd < 0 ? source.length : lineEnd);
    const same = rest.replace(EXPLANATION_FIGURE_MARKER_RE, '').trim() && !/^\s*\[그림/.test(rest)
      ? EXPLANATION_SAME_LINE
      : '';
    const token = `\n\n@@YGGEXPLFIG${used}@@\n\n${same}`;
    used += 1;
    out += token;
  }
  const tail = source.slice(last);
  out += previousInline ? tail.replace(/^\s*\n\s*/, ' ') : tail;
  for (; used < count; used += 1) out += `\n\n@@YGGEXPLFIG${used}@@`;
  return out;
}

/**
 * 내려받은 해설 그림의 경로·폭(원본 해설 쪽 기준 width_em)·자리(원본에서 풀이 오른쪽이면 right, 왼쪽이면 left)·
 * 아래 그림의 정렬(align)·한 줄에 나란히 있던 묶음 번호(row).
 */
export function explanationFigureSpecs(q) {
  const infos = Array.isArray(q?.explanation_figure_local_infos) ? q.explanation_figure_local_infos : [];
  const assets = Array.isArray(q?.explanation_figure_assets) ? q.explanation_figure_assets : [];
  return infos.map((info) => {
    const path = String(info?.path || '').replace(/\\/g, '/');
    if (!path) return null;
    const asset = assets.find((a) => Number(a?.figure_index) === Number(info?.figureIndex)) || {};
    const placement = ['left', 'right', 'inline'].includes(asset.placement) ? asset.placement : 'below';
    return {
      path,
      widthEm: Math.max(3, Math.min(24, Number(asset.width_em) || 10)),
      placement,
      ...(placement === 'inline' ? { heightEm: asset.height_em } : {}),
      ...((placement === 'left' || placement === 'right') && Number.isInteger(asset.side_paragraphs) && asset.side_paragraphs > 0
        ? { sideParagraphs: asset.side_paragraphs } : {}),
      align: asset.align === 'left' || asset.align === 'right' ? asset.align : 'center',
      row: placement === 'below' && asset.row != null && Number.isFinite(Number(asset.row)) ? Number(asset.row) : null,
      ...(Number.isInteger(asset.source_margin_permille) && asset.source_margin_permille >= 0 && asset.source_margin_permille <= 1000
        ? { marginPermille: asset.source_margin_permille } : {}),
    };
  }).filter(Boolean);
}

const EXPLANATION_INLINE_CODE = 0xe100;

function inlineTextFigureTex(path, height) {
  if (!path) return '';
  const normalized = String(path).replace(/\\/g, '/');
  const heightEm = Math.max(0.35, Math.min(8, Number.isFinite(height) ? height : 1.6));
  const include = `\\includegraphics[height=${heightEm.toFixed(2)}em]{${normalized}}`;
  return `\\,\\raisebox{\\dimexpr-0.5\\height+0.5ex\\relax}{${include}}\\,`;
}

/** 해설 그림마다 \includegraphics 블록(정렬은 align, 기본 가운데). */
export function explanationFigureIncludes(q, measure = false) {
  const infos = (q?.explanation_figure_local_infos || []).filter((info) => String(info?.path || '').trim());
  return explanationFigureSpecs(q).map((f, i) => {
    // 해설 본문은 번호 너비만큼 \leftskip 이 걸려 있다. \centering 은 \leftskip 을 지워 그림이 번호 자리까지 포함한
    // 폭의 가운데(글보다 왼쪽)에 놓이므로, \leftskip 을 둔 채 양쪽 \hfill 로 풀이 글 폭의 가운데에 놓는다.
    let include = `\\includegraphics[width=${f.widthEm.toFixed(2)}em,max width=\\dimexpr\\linewidth-\\leftskip\\relax,keepaspectratio]{${f.path}}`;
    const id = Number(infos[i]?.figureIndex);
    const width = '\\dimexpr\\linewidth-\\leftskip\\relax';
    let frame = '';
    if (measure && f.placement === 'below' && f.row === null && Number.isSafeInteger(id) && id > 0) {
      const mark = (edge) => '\\pdfsavepos\\write16{YGGFIG:' + id + ':' + edge + ':\\number\\pdflastxpos}';
      frame = '\\rlap{\\hbox to ' + width + '{' + mark('s') + '\\hfill' + mark('e') + '}}';
      include = mark('l') + include + mark('r');
    }
    if (f.placement === 'below' && f.row === null && f.marginPermille !== undefined) {
      const left = (f.marginPermille / 1000).toFixed(3);
      const right = ((1000 - f.marginPermille) / 1000).toFixed(3);
      return '{\\noindent' + frame + '\\hbox to ' + width + '{\\hskip0pt plus ' + left + 'fil\\relax'
        + include + '\\hskip0pt plus ' + right + 'fil\\relax}\\par}';
    }
    if (frame) {
      const left = f.align === 'left' ? '' : '\\hfill';
      const right = f.align === 'center' ? '\\hfill\\null' : '';
      return '{\\noindent' + frame + left + include + right + '\\par}';
    }
    if (f.align === 'left') return `{\\noindent${include}\\par}`;
    if (f.align === 'right') return `{\\noindent\\hfill${include}\\par}`;
    return `{\\noindent\\hfill${include}\\hfill\\null\\par}`;
  });
}

/** 풀이 글(textTex)과 해설 그림을 위 끝을 맞춰 나란히 놓는다(placement=left 면 그림이 왼쪽). */
export function explanationSideBySideTex(textTex, figure) {
  const w = Math.min(figure.widthEm, 14).toFixed(2);
  // 해설 본문은 번호 너비만큼 \leftskip 이 걸려 있어 \linewidth 만 빼면 줄이 넘쳐 그림이 아래로 밀린다.
  const textBox = `\\begin{minipage}[t]{\\dimexpr\\linewidth-\\leftskip-${w}em-1em\\relax}\\vspace{0pt}${textTex}\\end{minipage}`;
  const figBox = `\\begin{minipage}[t]{${w}em}\\vspace{0pt}`
    + `\\includegraphics[width=\\linewidth,keepaspectratio]{${figure.path}}\\end{minipage}`;
  if (figure.placement === 'left') return `\\noindent${figBox}\\hfill${textBox}\\par`;
  return `\\noindent${textBox}\\hfill${figBox}\\par`;
}

/**
 * 한 줄에 나란히 놓는 그림 묶음. cells: [{ include, captionTex }].
 * 그림은 아래 끝을 맞추고, 설명이 있으면 그림마다 밑에 가운데로 둔다. 줄 폭을 넘으면 묶음 전체를 줄인다.
 */
export function figureRowTex(cells, gapEm = 1) {
  if (!cells.length) return '';
  const cols = cells.map(() => 'c').join(`@{\\hspace{${gapEm.toFixed(2)}em}}`);
  const rows = [cells.map((c) => c.include).join(' & ')];
  // 이름표(headTex)는 그림 위 줄에 왼쪽으로 맞춰 둔다("(ⅰ) $a<1$일 때" 아래에 그래프가 오는 원본 모양).
  if (cells.some((c) => c.headTex)) {
    const spec = (k) => `${k === 0 ? '@{}' : ''}l${k < cells.length - 1 ? `@{\\hspace{${gapEm.toFixed(2)}em}}` : '@{}'}`;
    rows.unshift(cells.map((c, k) => (c.headTex ? `\\multicolumn{1}{${spec(k)}}{${c.headTex}}` : '')).join(' & '));
  }
  if (cells.some((c) => c.captionTex)) rows.push(cells.map((c) => c.captionTex || '').join(' & '));
  return `\\par\\noindent\\adjustbox{max width=\\linewidth,center}{\\begin{tabular}{@{}${cols}@{}}`
    + `${rows.join('\\\\[0.2em]\n')}\\end{tabular}}\\par`;
}

function answerFigureIncludeTex(localPaths, layout, index) {
  const p = Array.isArray(localPaths) ? localPaths[index] : '';
  if (!p) return escapeLatexText('[그림]');
  const normalized = String(p).replace(/\\/g, '/');
  const items = layout && typeof layout === 'object' && Array.isArray(layout.items)
    ? layout.items
    : [];
  const wanted = [`idx:${index + 1}`, `ord:${index + 1}`];
  const item = items.find((it) => wanted.includes(String(it?.assetKey || '').trim())) || {};
  const widthEm = Math.max(
    2,
    Math.min(30, Number.isFinite(Number(item.widthEm)) ? Number(item.widthEm) : 10),
  );
  const verticalAlign = String(item.verticalAlign || layout?.verticalAlign || 'top').toLowerCase();
  const topOffsetEm = Math.max(
    0,
    Math.min(2, Number.isFinite(Number(item.topOffsetEm)) ? Number(item.topOffsetEm) : 0),
  );
  const include = `\\includegraphics[width=${widthEm.toFixed(2)}em,max width=\\linewidth,keepaspectratio]{${normalized}}`;
  if (verticalAlign === 'top') {
    return `\\raisebox{\\dimexpr\\ht\\strutbox-\\height-${topOffsetEm.toFixed(2)}em\\relax}{${include}}`;
  }
  return include;
}

function renderAnswerChunkTex(chunk, {
  answerCjkFontSize,
  answerFigureLocalPaths,
  answerFigureLayout,
  figState,
}) {
  const source = String(chunk || '');
  if (!source) return '';
  const localPaths = Array.isArray(answerFigureLocalPaths) ? answerFigureLocalPaths : [];
  const markerRe = new RegExp(ANSWER_FIGURE_MARKER_RE.source, 'gi');
  if (!markerRe.test(source)) {
    return scaleAnswerCjkTextInTex(smartTexLine(source, []), answerCjkFontSize);
  }
  markerRe.lastIndex = 0;
  const parts = [];
  let last = 0;
  let match = markerRe.exec(source);
  while (match) {
    const before = source.slice(last, match.index);
    if (before.trim()) {
      parts.push(scaleAnswerCjkTextInTex(smartTexLine(before, []), answerCjkFontSize));
    }
    if (localPaths.length > 0) {
      parts.push(answerFigureIncludeTex(localPaths, answerFigureLayout, figState.index));
    } else {
      parts.push(scaleAnswerCjkTextInTex(smartTexLine('[그림]', []), answerCjkFontSize));
    }
    figState.index += 1;
    last = match.index + match[0].length;
    match = markerRe.exec(source);
  }
  const tail = source.slice(last);
  if (tail.trim()) {
    parts.push(scaleAnswerCjkTextInTex(smartTexLine(tail, []), answerCjkFontSize));
  }
  return parts.join('');
}

export function buildAnswerTexSource(answer, options = {}) {
  const {
    fontFamily = 'Malgun Gothic',
    fontBold = 'Malgun Gothic Bold',
    fontRegularPath = '',
    fontSizePt = 18,
    textColor = '000000',
    backgroundColor = 'FFFFFF',
    maxWidthCm = 13.5,
    // v11 uniform-line 모드: 모든 줄에 고정 스트럿(어센더+디센더 박스)을 깔아
    // 한 줄짜리 정답이 내용과 무관하게 동일한 TeX 박스 높이를 갖게 한다.
    // (크롭은 렌더러에서 잉크 기준이 아닌 페이지=박스 기준으로 수행)
    uniformLineBox = false,
    answerFigureLocalPaths = [],
    answerFigureLayout = null,
  } = options;

  const safeFontSize = Math.max(8, Math.min(32, Number(fontSizePt) || 18));
  const answerCjkFontSize = Math.max(7, safeFontSize * 0.9);
  const safeWidth = Math.max(4, Math.min(18, Number(maxWidthCm) || 13.5));
  const colorHex = String(textColor || '000000').replace(/[^0-9A-Fa-f]/g, '').slice(0, 6) || '000000';
  const backgroundHex = String(backgroundColor || 'FFFFFF').replace(/[^0-9A-Fa-f]/g, '').slice(0, 6) || 'FFFFFF';
  // 스트럿: 높이 1.05em / 깊이 0.45em — 한글+수식 혼용 기준으로 어센더·디센더를
  // 모두 덮는 고정 줄박스. 분수 등 tall math 는 자연히 더 커진다(=2줄 취급).
  const strut = uniformLineBox ? '\\YggUniformStrut{}' : '';
  const figState = { index: 0 };
  const renderChunk = (chunk) => renderAnswerChunkTex(chunk, {
    answerCjkFontSize,
    answerFigureLocalPaths,
    answerFigureLayout,
    figState,
  });
  const bodyLines = splitAnswerRenderLines(answer)
    .map((line) => {
      const subpart = answerSubpartLine(line);
      if (!subpart) {
        const tex = renderChunk(line);
        return tex && tex.trim() ? `{${strut}${tex}\\par}` : '';
      }
      const label = escapeLatexText(subpart.label);
      const valueTex = renderChunk(subpart.value);
      return [
        '\\noindent\\begin{tabular}{@{}l@{\\hspace{0.58em}}>{\\raggedright\\arraybackslash}p{\\dimexpr\\linewidth-2.65em\\relax}@{}}',
        `{${strut}${label}} & {${strut}${valueTex}}`,
        '\\end{tabular}\\par',
      ].join('');
    })
    .filter((line) => line && line.trim())
    .join('\n');

  const lines = [
    `\\documentclass[12pt,varwidth=${safeWidth}cm]{standalone}`,
    '\\usepackage{fontspec}',
    '\\usepackage{amsmath,amssymb}',
    ...unicodeMathDelimiterLines(),
    ...koreanMatrixMacroLines(),
    '\\usepackage{array}',
    '\\usepackage{kotex}',
    '\\XeTeXlinebreaklocale ""',
    '\\XeTeXlinebreakskip=0pt plus 0pt minus 0pt',
    '\\tolerance=9999',
    '\\emergencystretch=0pt',
    // 인라인 수식 내부 binary op / relation 위치에서 자동 줄바꿈 차단.
    '\\binoppenalty=10000',
    '\\relpenalty=10000',
    '\\usepackage{xcolor}',
    '\\usepackage{graphicx}',
    '\\usepackage[export]{adjustbox}',
    '\\usepackage{wrapfig}',
    '\\usepackage[normalem]{ulem}',
    '\\usepackage{setspace}',
    '\\newsavebox{\\YggChoiceMeasureBox}',
    '\\newcount\\YggChoiceLayout',
    '\\newcommand{\\mtemptybox}{\\ensuremath{\\mathord{\\mkern2mu\\vcenter{\\hbox{\\setlength{\\fboxsep}{0pt}\\framebox[0.92em][c]{\\rule{0pt}{0.92em}}}}\\mkern2mu}}}',
    '\\newcommand{\\mtshapesquare}{\\ensuremath{\\mathord{\\mkern1mu\\vcenter{\\hbox{\\setlength{\\fboxsep}{0pt}\\framebox[0.88em][c]{\\rule{0pt}{0.88em}}}}\\mkern1mu}}}',
    '\\newcommand{\\mtexponentemptybox}{\\vcenter{\\hbox{\\scriptsize\\setlength{\\fboxsep}{0pt}\\framebox[0.72em][c]{\\rule{0pt}{0.72em}}}}}',
    '\\newcommand{\\mtsqrtpad}[1]{\\sqrt{\\vphantom{\\raisebox{0.10em}{$\\displaystyle #1$}}\\smash{\\lower0.16em\\hbox{$\\displaystyle #1$}}}\\mkern2mu}',
    ...visualCenterMacroLines(),
    ...visualLineTallMathPadMacroLines(),
    '\\newcommand{\\mtparallel}{\\mathbin{\\smash{\\raisebox{0.06em}{$/\\mkern-2mu/$}}}}',
    ...boxMathVisualCenterMacroLines(),
    ...setBuilderMacroLines(),
    ...labelColonMacroLines(),
    '\\providecommand{\\questionnumber}[1]{\\textbf{#1}}',
    // 균일 줄박스 스트럿 (uniformLineBox 모드에서만 본문에 삽입됨).
    '\\newcommand{\\YggUniformStrut}{\\rule[-0.45em]{0pt}{1.5em}}',
    '',
    fontSpecDirective(fontRegularPath, fontFamily, fontBold),
    hangulFontDirective(fontRegularPath, fontFamily, fontBold),
    '',
    '\\pagestyle{empty}',
    '\\setlength{\\parindent}{0pt}',
    '\\setlength{\\parskip}{0.22em}',
    '\\setstretch{1.45}',
    '\\lineskiplimit=0.45em',
    '\\lineskip=1.05em',
    '\\begin{document}',
    `\\pagecolor[HTML]{${backgroundHex}}`,
    `\\color[HTML]{${colorHex}}`,
    `\\fontsize{${safeFontSize}pt}{${(safeFontSize * 1.55).toFixed(2)}pt}\\selectfont\\mdseries`,
    `\\begin{minipage}{${safeWidth}cm}`,
    '\\raggedright',
    '\\noindent\\rule{0pt}{0.92em}\\ignorespaces',
    bodyLines || '-',
    '\\end{minipage}',
    '\\end{document}',
    '',
  ];
  return lines.join('\n');
}

/* ------------------------------------------------------------------ */
/*  Full document (multi-question, PDF)                                */
/* ------------------------------------------------------------------ */

function parsePositiveInt(raw, fallback) {
  const parsed = Number.parseInt(String(raw ?? ''), 10);
  if (!Number.isFinite(parsed) || parsed <= 0) return fallback;
  return parsed;
}

function independentSetRenderKey(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const delivery = meta.delivery_unit && typeof meta.delivery_unit === 'object'
    ? meta.delivery_unit
    : {};
  const model = meta.set_model && typeof meta.set_model === 'object' ? meta.set_model : {};
  const deliveryType = String(delivery.delivery_type || '').trim();
  const modelType = String(model.set_type || '').trim();
  const commonStem = String(
    delivery.common_stem || model.common_stem || model.commonStem || '',
  ).trim();
  if (!commonStem) return null;
  if (deliveryType !== 'independent_item' && modelType !== 'independent_set') return null;
  const key = String(
    delivery.set_id || delivery.set_key || model.set_key || model.setKey || '',
  ).trim();
  return key ? { key, commonStem } : null;
}

function groupIndependentSetQuestionsForRender(questions) {
  const source = Array.isArray(questions) ? questions : [];
  const out = [];
  for (const question of source) {
    const info = independentSetRenderKey(question);
    const last = out[out.length - 1];
    if (info && last?.__render_kind === 'independent_set_group' && last.set_key === info.key) {
      last.items.push(question);
      continue;
    }
    if (info) {
      out.push({
        __render_kind: 'independent_set_group',
        set_key: info.key,
        common_stem: info.commonStem,
        items: [question],
        question_type: question?.question_type || '주관식',
        mode: question?.mode || question?.questionMode || question?.export_mode || question?.exportMode,
      });
      continue;
    }
    out.push(question);
  }
  return out;
}

// 독립형 세트 그룹의 "분할 정책"을 읽는다.
//   매니저앱이 세트 첫 문항 meta 에 set_render_mode = 'split' | 'join' | 'auto' 로 저장한다.
//   - 'split' : 항상 분할 (공통발문+Q1 머리조각 + 나머지 평문항)
//   - 'join'  : 항상 통짜 유지 (절대 분할 안 함)
//   - 'auto'  : 높이 추정으로 슬롯 초과 시에만 분할 (기본)
function independentSetSplitMode(group) {
  const items = Array.isArray(group?.items) ? group.items : [];
  for (const item of items) {
    const meta = item?.meta && typeof item.meta === 'object' ? item.meta : {};
    const raw = String(
      meta.set_render_mode
        ?? meta.setRenderMode
        ?? meta.set_split_mode
        ?? meta.independent_set_render_mode
        ?? '',
    ).trim().toLowerCase();
    if (raw === 'split' || raw === 'join' || raw === 'auto') return raw;
  }
  return 'auto';
}

// 한 슬롯 높이를 넘는 독립형 세트 그룹을 "머리조각 + 평문항"으로 분할한다.
//   머리조각: 공통발문 + 첫 번째 하위문항 (전체 범위 [15~18] 헤더 유지)
//   나머지 하위문항: 공통발문 없는 일반 문항으로 풀어서 다음 슬롯부터 자연스럽게 흐르게 한다.
//   (공통발문 위에 범위 헤더가 있으므로 Q2~ 에는 별도 지문 참조 표시를 달지 않는다.)
function splitOversizedIndependentSetGroups(
  list,
  {
    capacityRatio = 0.55,
    denseFlow = false,
    commonStemGapPt = DENSE_FLOW_SET_GAP_PT,
    setItemGapPt = DENSE_FLOW_SET_GAP_PT,
  } = {},
) {
  const source = Array.isArray(list) ? list : [];
  const figMarkerRe = /\[\s*(?:그림|도형|도표)\s*\]|\[\[PB_FIG_/;
  const denseGapFields = denseFlow
    ? {
        __denseSetInternalGap: true,
        __denseCommonStemGapPt: commonStemGapPt,
        __denseSetItemGapPt: setItemGapPt,
      }
    : { __denseSetInternalGap: false };
  const out = [];
  for (const block of source) {
    if (block?.__render_kind !== 'independent_set_group') {
      out.push(block);
      continue;
    }
    const items = Array.isArray(block.items) ? block.items : [];
    const setKey = String(block.set_key || '').trim();
    if (items.length <= 1) {
      out.push({
        ...block,
        __independentSetKey: setKey,
        ...denseGapFields,
      });
      continue;
    }
    const mode = independentSetSplitMode(block);
    let shouldSplit;
    if (mode === 'join') {
      shouldSplit = false;
    } else if (mode === 'split' || denseFlow) {
      shouldSplit = true;
    } else {
      shouldSplit = estimateAssignmentSlotFillRatio(block) > capacityRatio;
    }
    if (!shouldSplit) {
      out.push({
        ...block,
        __independentSetKey: setKey,
        ...denseGapFields,
      });
      continue;
    }
    // 분할 시 공통발문이 하위문항(donorItem)의 그림을 빌려 쓰는 세트는
    // 머리조각 첫 문항에 공통 그림을 보존하고 나머지 하위문항에서는 중복 그림을 비운다.
    const commonStem = String(block.common_stem || block.commonStem || '').trim();
    const commonHasFigMarker = figMarkerRe.test(commonStem);
    const firstRaw = items[0] || {};
    const explicitCommonPaths = Array.isArray(firstRaw?.common_figure_local_paths)
      ? firstRaw.common_figure_local_paths
      : [];
    const donorItem = commonHasFigMarker && explicitCommonPaths.length === 0
      ? items.find(
          (it) =>
            Array.isArray(it?.figure_local_paths) &&
            it.figure_local_paths.length > 0 &&
            !figMarkerRe.test(String(it?.stem || '')),
        ) || null
      : null;
    const usedCommonPaths = donorItem
      ? donorItem.figure_local_paths
      : explicitCommonPaths;
    const normalizedItems = items.map((rawItem, idx) => {
      const sharesSameFigureAsCommon =
        commonHasFigMarker &&
        usedCommonPaths.length > 0 &&
        !figMarkerRe.test(String(rawItem?.stem || ''));
      let nextItem = sharesSameFigureAsCommon
        ? { ...rawItem, figure_local_paths: [], figure_local_infos: [] }
        : { ...rawItem };
      if (idx === 0 && donorItem) {
        nextItem = {
          ...nextItem,
          common_figure_local_paths: donorItem.figure_local_paths,
          common_figure_local_infos: Array.isArray(donorItem?.figure_local_infos)
            ? donorItem.figure_local_infos
            : [],
        };
      }
      return {
        ...nextItem,
        __independentSetKey: setKey,
      };
    });
    // 머리조각: 전체 범위 헤더를 보존한 채 첫 문항만 그룹으로 유지.
    const fullHeaderLabel = formatIndependentSetHeaderLabelLatex(block);
    out.push({
      ...block,
      items: normalizedItems.slice(0, 1),
      header_label: fullHeaderLabel,
      __independentSetKey: setKey,
      ...denseGapFields,
    });
    // 나머지 하위문항은 평문항으로 풀어 슬롯/단 패커가 자연스럽게 배치하도록 한다.
    for (const rest of normalizedItems.slice(1)) out.push(rest);
  }
  return out;
}

/* ---- 종속형 세트(dependent_set) 의 소문항 단위 분할 -------------------- */
//
// 종속형 세트는 DB 상 pb_questions 한 행이고, 하위문항 경계는 stem 의 [소문항N]
// 마커로만 표현된다. 슬롯은 고정 높이 minipage 라서 한 단(column)을 넘는 세트는
// 초과분이 그대로 잘려 나간다. 그래서 [소문항N] 경계에서만 잘라 조각을 만들고,
// 슬롯 패커가 조각들을 이어서 흘려보내게 한다.
//
// 어디서 자를지는 renderer 의 높이 측정 패스가 정해 dependentSetSplitPlan
//   { questionKey: [잘라낼 소문항 번호, ...] }
// 으로 내려준다. 측정 패스와 최종 패스가 반드시 같은 visualQList 를 봐야 하므로
// 분할 판단을 template 안에서 하지 않고 옵션으로만 받는다.

// 꼬리 조각용 슬롯 채움 임계. 기본 fillRatio(0.7) 는 문항 사이 여백 확보용인데,
// 세트 꼬리는 앞 조각과 이어지는 하나의 문항이라 슬롯을 거의 다 써도 된다.
// 이 값이 없으면 300pt 남짓한 꼬리가 컬럼 하나를 통째로 먹는다.
const DEPENDENT_SET_TAIL_FILL_RATIO = 0.95;

const DEPENDENT_SET_SUBQ_MARKER_RE = /^\s*\[\s*소문항\s*(\d+)\s*\]\s*$/;

function dependentSetQuestionKey(question) {
  return String(question?.question_uid || question?.id || '').trim();
}

function dependentSetSubQuestionMarks(stem) {
  const marks = [];
  String(stem ?? '').split('\n').forEach((line, lineIdx) => {
    const m = String(line).match(DEPENDENT_SET_SUBQ_MARKER_RE);
    if (m) marks.push({ lineIdx, subQNo: Number.parseInt(m[1], 10) });
  });
  return marks;
}

function isSplittableDependentSetQuestion(question) {
  if (!question || question.__render_kind) return false;
  return dependentSetSubQuestionMarks(question.stem).length >= 2;
}

function countFigureMarkers(text) {
  const found = String(text ?? '').match(FIGURE_MARKER_RE);
  return found ? found.length : 0;
}

function dependentSetStemLineAligns(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  if (Array.isArray(meta.stem_line_aligns)) return meta.stem_line_aligns;
  if (Array.isArray(meta.stemLineAligns)) return meta.stemLineAligns;
  if (Array.isArray(question?.stemLineAligns)) return question.stemLineAligns;
  return null;
}

// 조각이 물려받을 그림 자원을 원본의 [startIdx, endIdx) 구간으로 자른다.
//   figure_local_* 는 hydrateFiguresForXeLatex 가 채워둔 배열이라 단순 slice 로 되지만,
//   layout 은 assetKey 로 매칭되므로 ord: 폴백 키는 조각 내 위치로 다시 번호를 매긴다.
function sliceFiguresForDependentSetPiece(question, startIdx, endIdx, stemSizePt) {
  const paths = Array.isArray(question?.figure_local_paths) ? question.figure_local_paths : [];
  const infos = Array.isArray(question?.figure_local_infos) ? question.figure_local_infos : [];
  const layout = resolveFigureLayout(question, stemSizePt) || { items: [], groups: [] };
  const layoutByKey = new Map();
  for (const it of layout.items || []) layoutByKey.set(String(it.assetKey), it);

  const items = [];
  const keyRemap = new Map();
  for (let i = startIdx; i < endIdx; i += 1) {
    const hasAssetKey = !!infos[i]?.assetKey;
    const oldKey = hasAssetKey ? String(infos[i].assetKey) : `ord:${i + 1}`;
    const newKey = hasAssetKey ? oldKey : `ord:${i - startIdx + 1}`;
    keyRemap.set(oldKey, newKey);
    const src = layoutByKey.get(oldKey) || layoutByKey.get(`ord:${i + 1}`);
    items.push(src
      ? { ...src, assetKey: newKey }
      : {
          assetKey: newKey,
          widthEm: 20,
          position: 'below-stem',
          anchor: 'center',
          offsetXEm: 0,
          offsetYEm: 0,
        });
  }
  // 조각 경계를 넘는 그룹(가로 묶음)은 성립하지 않으므로 버린다.
  const groups = [];
  for (const g of layout.groups || []) {
    const src = Array.isArray(g?.members) ? g.members : [];
    const members = src.map((m) => keyRemap.get(String(m))).filter(Boolean);
    if (members.length >= 2 && members.length === src.length) groups.push({ ...g, members });
  }

  const retainedFigureIdxs = new Set();
  for (let i = startIdx; i < endIdx; i += 1) {
    const n = Number(infos[i]?.figureIndex);
    if (Number.isFinite(n) && n > 0) retainedFigureIdxs.add(n);
  }
  const srcAssets = Array.isArray(question?.meta?.figure_assets) ? question.meta.figure_assets : [];
  const figureAssets = srcAssets.filter((a) => retainedFigureIdxs.has(
    Number.parseInt(String(a?.figure_index ?? ''), 10),
  ));

  return {
    figureLocalPaths: paths.slice(startIdx, endIdx),
    figureLocalInfos: infos.slice(startIdx, endIdx),
    figureLayout: { version: 1, items, groups },
    figureAssets,
  };
}

// 종속형 세트 하나를 cutSubQNos 앞에서 잘라 조각 배열로 만든다.
//   조각은 모두 원본 문항번호를 그대로 유지한다 (다음 단 머리에 "19." 가 다시 찍히고
//   그 아래에 남은 (3) 이 이어지는 형태).
function splitDependentSetQuestion(question, cutSubQNos, stemSizePt) {
  const wanted = new Set((Array.isArray(cutSubQNos) ? cutSubQNos : []).map(Number));
  const cutLineIdxs = dependentSetSubQuestionMarks(question?.stem)
    .filter((m) => wanted.has(m.subQNo) && m.lineIdx > 0)
    .map((m) => m.lineIdx)
    .sort((a, b) => a - b);
  if (cutLineIdxs.length === 0) return [question];

  const lines = String(question.stem ?? '').split('\n');
  const aligns = dependentSetStemLineAligns(question);
  const bounds = [0, ...cutLineIdxs, lines.length];
  const pieces = [];
  let figCursor = 0;

  for (let b = 0; b + 1 < bounds.length; b += 1) {
    const segLines = lines.slice(bounds[b], bounds[b + 1]);
    const segAligns = aligns ? aligns.slice(bounds[b], bounds[b + 1]) : null;
    // 조각 끝의 [문단]/빈 줄은 버린다. 남겨두면 조각 하단에 빈 여백만 붙는다.
    while (segLines.length > 0) {
      const last = String(segLines[segLines.length - 1]).trim();
      if (last !== '' && last !== '[문단]') break;
      segLines.pop();
      if (segAligns) segAligns.pop();
    }
    if (segLines.length === 0) continue;

    const figCount = segLines.reduce((n, l) => n + countFigureMarkers(l), 0);
    const figures = sliceFiguresForDependentSetPiece(
      question, figCursor, figCursor + figCount, stemSizePt,
    );
    figCursor += figCount;

    const isFirst = pieces.length === 0;
    const isLast = b + 2 === bounds.length;
    const meta = { ...(question.meta && typeof question.meta === 'object' ? question.meta : {}) };
    meta.figure_assets = figures.figureAssets;
    meta.figure_layout = figures.figureLayout;
    delete meta.figure_horizontal_pairs;
    delete meta.stemLineAligns;
    if (segAligns) meta.stem_line_aligns = segAligns;
    else delete meta.stem_line_aligns;

    pieces.push({
      ...question,
      stem: segLines.join('\n'),
      stemLineAligns: segAligns || undefined,
      figure_refs: Array.from({ length: figCount }, () => '[그림]'),
      figure_local_paths: figures.figureLocalPaths,
      figure_local_infos: figures.figureLocalInfos,
      // 선지·정답그림은 마지막 조각에만 붙인다.
      choices: isLast ? question.choices : [],
      objective_choices: isLast ? question.objective_choices : [],
      answer_figure_local_paths: isLast ? question.answer_figure_local_paths : [],
      answer_figure_local_infos: isLast ? question.answer_figure_local_infos : [],
      meta,
      __pb_split_part: { isFirst, isLast },
      // 꼬리 조각은 앞 조각과 이어지는 한 문항이므로 슬롯을 거의 다 채워도 된다.
      __slotFillRatioOverride: isFirst ? undefined : DEPENDENT_SET_TAIL_FILL_RATIO,
    });
  }
  return pieces.length > 0 ? pieces : [question];
}

function applyDependentSetSplitPlan(list, plan, stemSizePt) {
  const source = Array.isArray(list) ? list : [];
  if (!plan || typeof plan !== 'object' || Object.keys(plan).length === 0) return source;
  const out = [];
  for (const block of source) {
    const key = dependentSetQuestionKey(block);
    const cuts = key ? plan[key] : null;
    if (!Array.isArray(cuts) || cuts.length === 0 || !isSplittableDependentSetQuestion(block)) {
      out.push(block);
      continue;
    }
    out.push(...splitDependentSetQuestion(block, cuts, stemSizePt));
  }
  return out;
}

// 측정 패스 결과를 보고 "아직도 한 단을 넘는 조각" 에 대해 추가 분할점을 잡는다.
//   조각의 마지막 소문항을 다음 조각으로 밀어내는 식으로 한 번에 하나씩만 늘린다.
//   renderer 가 분할점이 늘어나지 않을 때까지 측정을 반복한다.
export function planAdditionalDependentSetSplits(visualQList, measured, plan) {
  const heights = Array.isArray(measured?.heightsPt) ? measured.heightsPt : [];
  const columnHeightPt = Number(measured?.normalColumnHeightPt);
  if (!Number.isFinite(columnHeightPt) || columnHeightPt <= 0) return false;
  let changed = false;
  visualQList.forEach((item, i) => {
    const h = Number(heights[i]);
    if (!Number.isFinite(h) || h <= columnHeightPt) return;
    if (!isSplittableDependentSetQuestion(item)) return;
    const key = dependentSetQuestionKey(item);
    if (!key) return;
    const existing = new Set((Array.isArray(plan[key]) ? plan[key] : []).map(Number));
    // 이 조각 안에서 실제로 잘라낼 수 있는(= 조각 첫 줄이 아닌) 마지막 경계.
    const candidate = dependentSetSubQuestionMarks(item.stem)
      .filter((m) => m.lineIdx > 0 && !existing.has(m.subQNo))
      .pop();
    if (!candidate) return;
    existing.add(candidate.subQNo);
    plan[key] = [...existing].sort((a, b) => a - b);
    changed = true;
  });
  return changed;
}

function wrapIndependentSetQuestionsForSinglePreview(questions) {
  const source = Array.isArray(questions) ? questions : [];
  return source.map((question) => {
    const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
    const delivery = meta.delivery_unit && typeof meta.delivery_unit === 'object'
      ? meta.delivery_unit
      : {};
    const model = meta.set_model && typeof meta.set_model === 'object' ? meta.set_model : {};
    const deliveryType = String(delivery.delivery_type || '').trim();
    const modelType = String(model.set_type || '').trim();
    const commonStem = String(
      delivery.common_stem || model.common_stem || model.commonStem || '',
    ).trim();
    if (!commonStem) return question;
    if (deliveryType !== 'independent_item' && modelType !== 'independent_set') return question;
    return {
      __render_kind: 'independent_set_group',
      set_key: String(
        delivery.set_id
          || delivery.set_key
          || model.set_key
          || model.setKey
          || question?.question_uid
          || question?.id
          || '',
      ).trim(),
      common_stem: commonStem,
      items: [question],
      question_type: question?.question_type || '주관식',
      mode: question?.mode || question?.questionMode || question?.export_mode || question?.exportMode,
    };
  });
}

function resolveQuestionElectiveSubject(question) {
  if (!question || typeof question !== 'object') return '';
  const candidates = [
    question?.meta?.mock_exam_item?.section,
    question?.meta?.mock_scope?.section,
    question?.course_key,
    question?.courseKey,
    question?.course_label,
    question?.courseLabel,
    ...(Array.isArray(question?.__setChildren)
      ? question.__setChildren.flatMap((c) => [
          c?.meta?.mock_exam_item?.section,
          c?.meta?.mock_scope?.section,
          c?.course_key,
          c?.course_label,
        ])
      : []),
  ];
  for (const raw of candidates) {
    const s = String(raw || '').replace(/\s+/g, '').toLowerCase();
    if (!s || s === 'common' || s === '공통') continue;
    if (s.includes('probstats') || s.includes('확률') || s.includes('통계') || s.includes('확통')) {
      return '확률과 통계';
    }
    if (s.includes('geometry') || s.includes('기하')) {
      return '기하';
    }
    if (s.includes('calculus') || s === '미적분' || s === 'h-calculus' || s === '미적분2') {
      return '미적분';
    }
  }
  return '';
}

function parseMockPageNoticeLabel(rawLabel) {
  const raw = String(rawLabel ?? '').replace(/\s+/g, ' ').trim();
  if (!raw) return null;
  const norm = raw.replace(/^[*※◦○\s]+/, '').trim();
  if (!norm) return null;
  if (
    norm === '확인 사항'
    || norm === '확인사항'
    || norm === '단축형'
    || norm === '기본'
  ) {
    return {
      mode: 'compact',
      emphasisText: '',
      reservePt: 68,
      label: '확인 사항',
    };
  }
  let inner = norm.replace(/^[「『]+|[」』]+$/g, '').trim();
  if (!inner.includes('선택과목')) {
    const sub = inner.replace(/^\(|\)$/g, '').trim() || '확률과 통계';
    inner = `선택과목(${sub})`;
  }
  return {
    mode: 'full',
    emphasisText: `「${inner}」`,
    reservePt: 105,
    label: inner,
  };
}

function chunkQuestionsForMockGrid(
  questions,
  questionsPerPage,
  { splitOnElectiveChange = false } = {},
) {
  const list = Array.isArray(questions) ? questions : [];
  const size = Math.max(1, parsePositiveInt(questionsPerPage, 4));
  const pages = [];
  if (!splitOnElectiveChange) {
    for (let i = 0; i < list.length; i += size) {
      pages.push(list.slice(i, i + size));
    }
    return pages;
  }
  let curPage = [];
  let prevElective = null;
  for (let i = 0; i < list.length; i += 1) {
    const q = list[i];
    const curElective = resolveQuestionElectiveSubject(q);
    if (curPage.length > 0 && prevElective !== null && curElective !== prevElective) {
      pages.push(curPage);
      curPage = [];
    }
    curPage.push(q);
    prevElective = curElective;
    if (curPage.length >= size) {
      pages.push(curPage);
      curPage = [];
    }
  }
  if (curPage.length > 0) pages.push(curPage);
  return pages;
}

// 높이 기반 모의고사 2단 배치.
//   각 단(column)을 "추정 높이(fill ratio)" 합이 columnCapacity 를 넘지 않을 때까지 채운다.
//   - 키 큰 조각(largeThreshold 초과: 분할된 [공통발문+Q1] 머리조각 등) 은 단 하나를 독차지.
//   - 작은 문항은 한 단에 여러 개를 쌓는다(기존 2개/단 밀도 유지).
//   기존 균등-분할(chunkQuestionsForMockGrid) 과 달리, 키 큰 조각이 반쪽 슬롯에 들어가
//   넘쳐 겹치는 문제를 막는다. 반환 형식은 chunkQuestionsForAssignmentGrid 와 동일.
function chunkQuestionsForMockGridHeightAware(
  questions,
  {
    columnCapacity = 1.0,
    largeThreshold = 0.55,
    columnsPerPage = 2,
    maxPerColumn = 2,
    splitOnElectiveChange = false,
  } = {},
) {
  const list = Array.isArray(questions) ? questions : [];
  const pages = [];
  const pageColumnCounts = [];
  let columns = [];
  let curCol = [];
  let curFill = 0;
  let prevElective = null;
  const flushCol = () => {
    columns.push(curCol);
    curCol = [];
    curFill = 0;
  };
  const flushPage = () => {
    if (curCol.length > 0) flushCol();
    if (columns.length === 0) return;
    const flat = [];
    const counts = [];
    for (const c of columns) {
      flat.push(...c);
      counts.push(c.length);
    }
    while (counts.length < columnsPerPage) counts.push(0);
    pages.push(flat);
    pageColumnCounts.push({
      left: Math.max(1, counts[0]),
      right: Math.max(0, counts[1] || 0),
    });
    columns = [];
  };
  for (const q of list) {
    const curElective = resolveQuestionElectiveSubject(q);
    if (
      splitOnElectiveChange
      && prevElective !== null
      && curElective !== prevElective
      && (curCol.length > 0 || columns.length > 0)
    ) {
      flushPage();
    }
    prevElective = curElective;
    const ratio = estimateAssignmentSlotFillRatio(q);
    const isLarge = ratio >= largeThreshold;
    // 현재 단에 못 들어가면 단을 넘긴다.
    const wouldOverflow = curCol.length > 0
      && (isLarge || curFill + ratio > columnCapacity || curCol.length >= maxPerColumn);
    if (wouldOverflow) {
      flushCol();
      if (columns.length >= columnsPerPage) flushPage();
    }
    curCol.push(q);
    curFill += ratio;
    // 키 큰 조각은 단을 독차지 → 즉시 단 마감.
    if (isLarge || curFill >= columnCapacity || curCol.length >= maxPerColumn) {
      flushCol();
      if (columns.length >= columnsPerPage) flushPage();
    }
  }
  flushPage();
  return { pages, pageColumnCounts };
}

function estimateAssignmentSlotFillRatio(question) {
  const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
  const explicit = Number(
    meta.assignmentSlotFillRatio
      ?? meta.slotFillRatio
      ?? meta.estimatedSlotFillRatio
      ?? question?.assignmentSlotFillRatio
      ?? question?.slotFillRatio,
  );
  if (Number.isFinite(explicit) && explicit > 0) {
    return explicit > 1 ? explicit / 100 : explicit;
  }
  if (question?.__render_kind === 'independent_set_group') {
    const commonStem = String(question.common_stem || question.commonStem || '').trim();
    const commonLines = commonStem
      ? commonStem
        .replace(/\[(?:문단(?::[^\]]*)?|박스시작|박스끝)\]/g, '')
        .split(/\r?\n/)
        .map((line) => line.replace(/\s+/g, ' ').trim())
        .filter(Boolean)
        .reduce((sum, line) => sum + Math.max(1, Math.ceil(line.length / 34)), 0)
      : 0;
    const items = Array.isArray(question.items) ? question.items : [];
    const itemLines = items.reduce((sum, item) => (
      sum + Math.max(2.0, estimateAssignmentSlotFillRatio(item) * 22)
    ), 0);
    // renderIndependentSetGroupLatex inserts one blank baseline after the common stem
    // and between each independent item, so reserve that vertical space here too.
    const gapLines = items.length > 0 ? items.length : 0;
    const estimatedLines = 1.2 + commonLines + itemLines + gapLines;
    return estimatedLines / 22;
  }
  const stem = String(question?.stem || '');
  const compactLines = stem
    .replace(/\[(?:문단(?::[^\]]*)?|박스시작|박스끝)\]/g, '')
    .split(/\r?\n/)
    .map((line) => line.replace(/\s+/g, ' ').trim())
    .filter(Boolean);
  const wrappedStemLines = compactLines.reduce((sum, line) => (
    sum + Math.max(1, Math.ceil(line.length / 34))
  ), 0);
  const markerCount = (stem.match(FIGURE_MARKER_RE) || []).length;
  const boxCount = (stem.match(/\[박스시작\]|<\s*보\s*기\s*>/g) || []).length;
  const tableCount = (stem.match(/\[표시작\]|\[표행\]|\[표\]/g) || []).length;
  const choices = Array.isArray(question?.choices) ? question.choices : [];
  const choiceLines = choices.length > 0
    ? Math.max(
      3,
      Math.ceil(choices.reduce((sum, one) => {
        const text = typeof one === 'string' ? one : String(one?.text ?? one?.value ?? '');
        return sum + text.replace(/\s+/g, ' ').trim().length;
      }, 0) / 42),
    )
    : 0;
  const figureLayout = resolveFigureLayout(question, 11);
  const figureItems = Array.isArray(figureLayout?.items) ? figureLayout.items.length : 0;
  const estimatedLines =
    1.2 // question number
    + wrappedStemLines
    + choiceLines
    + markerCount * 4.5
    + figureItems * 4.5
    + boxCount * 1.5
    + tableCount * 4;
  return estimatedLines / 22;
}

// ─── 측정 기반(2-pass) 슬롯 배치 ───
//
// XeLaTeX 측정 패스(buildSlotMeasureDocumentLatex)가 문항별 실제 조판 높이(pt)를
// 계산해 온 경우, 휴리스틱(estimateAssignmentSlotFillRatio) 대신 이 패커가
// 페이지/컬럼 배치를 결정한다.
//
// 핵심 규칙 (사용자 요구):
//   문항이 슬롯 안에 물리적으로 들어가더라도, 측정 높이가
//   `fillRatio × 슬롯높이` 를 넘으면 "문항간 최소 간격 미확보" 로 보고
//   그 슬롯에 배치하지 않는다 → 해당 문항이 컬럼을 독차지 (슬롯 1개 = 컬럼 전체).
//
//   슬롯 높이는 computePerSlotHeightExprs 와 동일한 비율(하단 절반 1.1배)로 계산.
//   컬럼에 문항이 1개만 배치되면 최종 렌더에서 그 문항 슬롯 = 컬럼 전체 높이이므로
//   fillRatio 를 초과한 문항도 겹침 없이 안전하게 담긴다.
function chunkQuestionsByMeasuredHeights(
  questions,
  heightsPt,
  {
    slotsPerColumn = 2,
    columnsPerPage = 2,
    slotGapPt = 8,
    fillRatio = 0.7,
    // (pageNo: 1-based) => 그 페이지 컬럼 전체 높이(pt). 제목페이지는 더 작다.
    columnHeightPtForPage,
    splitOnElectiveChange = false,
  } = {},
) {
  const list = Array.isArray(questions) ? questions : [];
  const pages = [];
  const pageColumnCounts = [];
  let pageColumns = [];
  let curCol = [];
  let pageNo = 1;
  let prevElective = null;

  const slotHeightPt = (H, pos) => {
    const n = Math.max(1, slotsPerColumn);
    if (n === 1) return H;
    const lowerStart = Math.floor(n / 2);
    const nums = Array.from({ length: n }, (_, k) => (k >= lowerStart ? 11 : 10));
    const sum = nums.reduce((a, b) => a + b, 0);
    const usable = H - (n - 1) * slotGapPt;
    return usable * (nums[Math.min(Math.max(pos, 0), n - 1)] / sum);
  };
  // 문항별 채움 임계. 종속형 세트의 꼬리 조각처럼 "앞 조각과 이어지는 한 문항" 은
  //   문항간 여백을 따로 확보할 필요가 없어 슬롯을 거의 다 채우도록 완화한다.
  const fillRatioFor = (q) => {
    const raw = Number(q?.__slotFillRatioOverride);
    return Number.isFinite(raw) && raw > 0 ? Math.min(1, raw) : fillRatio;
  };

  const flushPage = () => {
    if (pageColumns.length === 0) return;
    const flat = [];
    const counts = [];
    for (const c of pageColumns) {
      flat.push(...c);
      counts.push(c.length);
    }
    pages.push(flat);
    pageColumnCounts.push({
      left: Math.max(1, counts[0] || 0),
      right: Math.max(0, counts[1] || 0),
    });
    pageColumns = [];
    pageNo += 1;
  };
  const closeColumn = () => {
    if (curCol.length === 0) return;
    pageColumns.push(curCol);
    curCol = [];
    if (pageColumns.length >= columnsPerPage) flushPage();
  };
  const columnHeight = () => {
    const raw = Number(
      typeof columnHeightPtForPage === 'function' ? columnHeightPtForPage(pageNo) : NaN,
    );
    return Number.isFinite(raw) && raw > 0 ? Math.max(120, raw) : 650;
  };

  for (let i = 0; i < list.length; i += 1) {
    const q = list[i];
    const curElective = resolveQuestionElectiveSubject(q);
    if (
      splitOnElectiveChange
      && prevElective !== null
      && curElective !== prevElective
      && (curCol.length > 0 || pageColumns.length > 0)
    ) {
      closeColumn();
      flushPage();
    }
    prevElective = curElective;
    const rawH = Number(heightsPt?.[i]);
    const H = columnHeight();
    // 측정값이 없는 문항은 보수적으로 "컬럼 독차지" 취급.
    const h = Number.isFinite(rawH) && rawH > 0 ? rawH : H;
    const pos = curCol.length;
    const fitsHere = pos < slotsPerColumn && h <= fillRatioFor(q) * slotHeightPt(H, pos);
    if (pos === 0) {
      curCol.push(q);
      // 첫 슬롯 기준조차 못 맞추면 컬럼 독차지로 즉시 마감.
      if (!fitsHere || slotsPerColumn === 1) closeColumn();
      continue;
    }
    if (fitsHere) {
      curCol.push(q);
      if (curCol.length >= slotsPerColumn) closeColumn();
      continue;
    }
    // 현재 슬롯에 최소 간격 미확보 → 컬럼 마감 후 새 컬럼(다음 페이지일 수 있음)에서 재평가.
    closeColumn();
    const H2 = columnHeight();
    curCol.push(q);
    if (h > fillRatioFor(q) * slotHeightPt(H2, 0) || slotsPerColumn === 1) closeColumn();
  }
  closeColumn();
  flushPage();
  return { pages, pageColumnCounts };
}

const DENSE_FLOW_NORMAL_GAP_PT = 32;
const DENSE_FLOW_SET_GAP_PT = 9;
const DENSE_FLOW_SECTION_LABEL_EXTRA_PT = 34;
const DENSE_FLOW_BOTTOM_SAFETY_PT = 10;

function denseFlowGapsForPaper(paper) {
  const normalized = String(paper || '').replace(/\s+/g, '').toUpperCase();
  if (normalized === 'A4') {
    return { commonStemGapPt: 8, setItemGapPt: 12, normalGapPt: 36 };
  }
  return {
    commonStemGapPt: DENSE_FLOW_SET_GAP_PT,
    setItemGapPt: DENSE_FLOW_SET_GAP_PT,
    normalGapPt: DENSE_FLOW_NORMAL_GAP_PT,
  };
}

function areSameContinualSetItems(prevQ, nextQ) {
  if (!prevQ || !nextQ) return false;
  const prevSetKey = String(prevQ?.__independentSetKey || prevQ?.set_key || '').trim();
  const nextSetKey = String(nextQ?.__independentSetKey || nextQ?.set_key || '').trim();
  if (prevSetKey && nextSetKey && prevSetKey === nextSetKey) {
    return true;
  }
  if (prevQ?.__pb_split_part && nextQ?.__pb_split_part) {
    const k1 = dependentSetQuestionKey(prevQ);
    const k2 = dependentSetQuestionKey(nextQ);
    if (k1 && k1 === k2) return true;
  }
  return false;
}

// '많이'(maxQuestionsPerPage >= 99) 전용 실측/추정 누적 높이 패커.
//   고정 높이 슬롯으로 단을 등분하지 않고, 각 단의 가용 높이 안에서
//   - 일반 문항 간 기본 여백: 32pt
//   - 독립형/종속형 세트 연속 조각 간 간격: 9pt
//   을 확보하며 들어갈 수 있는 만큼 순서대로 채운다.
function chunkQuestionsForDenseFlowColumns(
  questions,
  heightsPt,
  {
    columnsPerPage = 2,
    normalGapPt = DENSE_FLOW_NORMAL_GAP_PT,
    setGapPt = DENSE_FLOW_SET_GAP_PT,
    columnHeightPtForPage,
    splitOnElectiveChange = false,
    isMockExamProfile = false,
    includeSectionLabelReserve = true,
  } = {},
) {
  const list = Array.isArray(questions) ? questions : [];
  const pages = [];
  const pageColumnCounts = [];
  let pageColumns = [];
  let curCol = [];
  let curUsedPt = 0;
  let pageNo = 1;
  let prevElective = null;
  let lastLabelMode = null;
  let leftColFirstHasLabel = false;

  const flushPage = () => {
    if (pageColumns.length === 0) return;
    const flat = [];
    const counts = [];
    for (const c of pageColumns) {
      flat.push(...c);
      counts.push(c.length);
    }
    pages.push(flat);
    pageColumnCounts.push({
      left: Math.max(1, counts[0] || 0),
      right: Math.max(0, counts[1] || 0),
    });
    pageColumns = [];
    leftColFirstHasLabel = false;
    pageNo += 1;
  };
  const closeColumn = () => {
    if (curCol.length === 0) return;
    pageColumns.push(curCol);
    curCol = [];
    curUsedPt = 0;
    if (pageColumns.length >= columnsPerPage) flushPage();
  };
  const columnHeight = () => {
    const raw = Number(
      typeof columnHeightPtForPage === 'function' ? columnHeightPtForPage(pageNo) : NaN,
    );
    const base = Number.isFinite(raw) && raw > 0 ? Math.max(160, raw) : 650;
    return Math.max(140, base - DENSE_FLOW_BOTTOM_SAFETY_PT);
  };
  const resolveItemHeightPt = (q, idx) => {
    const measured = Number(heightsPt?.[idx]);
    if (Number.isFinite(measured) && measured > 0) return measured;
    return Math.max(72, estimateAssignmentSlotFillRatio(q) * 320);
  };

  for (let i = 0; i < list.length; i += 1) {
    const q = list[i];
    const curElective = resolveQuestionElectiveSubject(q);
    if (
      splitOnElectiveChange
      && prevElective !== null
      && curElective !== prevElective
      && (curCol.length > 0 || pageColumns.length > 0)
    ) {
      closeColumn();
      flushPage();
    }
    prevElective = curElective;

    const qMode = q?.mode || q?.questionMode || q?.export_mode || q?.exportMode || 'objective';
    const effectiveLabelMode = isMockExamProfile
      ? (qMode === 'objective' ? 'objective' : 'subjective')
      : qMode;
    const hasAutoLabel = includeSectionLabelReserve && effectiveLabelMode !== lastLabelMode;
    lastLabelMode = effectiveLabelMode;

    const baseH = resolveItemHeightPt(q, i);
    const labelExtraPt = hasAutoLabel ? DENSE_FLOW_SECTION_LABEL_EXTRA_PT : 0;
    const itemH = baseH + labelExtraPt;

    if (curCol.length === 0) {
      const H = columnHeight();
      const row0PairLabelExtra =
        pageColumns.length === 1 && leftColFirstHasLabel && !hasAutoLabel
          ? DENSE_FLOW_SECTION_LABEL_EXTRA_PT
          : 0;
      if (pageColumns.length === 0) {
        leftColFirstHasLabel = hasAutoLabel;
      }
      curCol.push(q);
      curUsedPt = itemH + row0PairLabelExtra;
      if (curUsedPt >= H) closeColumn();
      continue;
    }

    const H = columnHeight();
    const prevQ = curCol[curCol.length - 1];
    const gapPt = areSameContinualSetItems(prevQ, q) ? setGapPt : normalGapPt;
    if (curUsedPt + gapPt + itemH <= H) {
      curCol.push(q);
      curUsedPt += gapPt + itemH;
      continue;
    }

    // 현재 단의 남은 공간에 기본 여백 + 다음 문항이 들어가지 않으면 다음 단으로 넘긴다.
    closeColumn();
    const H2 = columnHeight();
    const row0PairLabelExtra =
      pageColumns.length === 1 && leftColFirstHasLabel && !hasAutoLabel
        ? DENSE_FLOW_SECTION_LABEL_EXTRA_PT
        : 0;
    if (pageColumns.length === 0) {
      leftColFirstHasLabel = hasAutoLabel;
    }
    curCol.push(q);
    curUsedPt = itemH + row0PairLabelExtra;
    if (curUsedPt >= H2) closeColumn();
  }
  closeColumn();
  flushPage();
  return { pages, pageColumnCounts };
}

function chunkQuestionsForAssignmentGrid(questions) {
  const list = Array.isArray(questions) ? questions : [];
  const pages = [];
  const pageColumnCounts = [];
  let columns = [[], []];
  let col = 0;
  const hasContent = () => columns.some((items) => items.some(Boolean));
  const flush = () => {
    if (!hasContent()) return;
    const left = columns[0];
    const right = columns[1];
    pages.push([...left, ...right]);
    pageColumnCounts.push({
      left: Math.max(1, left.length),
      right: Math.max(0, right.length),
    });
    columns = [[], []];
    col = 0;
  };
  const ensureColumn = () => {
    if (col >= 2) flush();
  };
  for (const question of list) {
    const isLarge = estimateAssignmentSlotFillRatio(question) >= 0.7;
    ensureColumn();
    if (!isLarge) {
      if (columns[col].length >= 2) {
        col += 1;
        ensureColumn();
      }
      columns[col].push(question);
      if (columns[col].length >= 2) col += 1;
      continue;
    }
    if (columns[col].length === 1) {
      columns[col].push(null);
      col += 1;
      ensureColumn();
    } else if (columns[col].length >= 2) {
      col += 1;
      ensureColumn();
    }
    columns[col].push(question);
    col += 1;
  }
  flush();
  return { pages, pageColumnCounts };
}

function renderMockSlotColumnBody(
  columnQuestions,
  slotCount,
  slotHeightMacro,
  {
    showQuestionNumber = true,
    questionNumberPlacement = 'inline',
    questionNumberFormat = 'source',
    stemSizePt = 11,
    aboveNumberFontPtOverride = null,
    includeQuestionScore = false,
    questionScoreByQuestionId = null,
    // 짝슬롯(row-pair) 동기화 파생 데이터. 길이는 slotCount 와 동일해야 한다.
    sectionLabels = [],            // string | null — 이 slot 이 라벨을 표시해야 하는지
    pairStrutMacros = [],          // \vphantom 스니펫 — 라벨 없는 slot 의 첫 hbox ht 동기화
    pairLabelStrutMacros = [],     // (deprecated) 과거 라벨 전용 strut
    topPadsPt = [],                // row 별 공통 상단 padding (pt). 짝 slot 과 동일 값이어야 함.
    pairAnchorIds = [],
    pairAnchorOffsetsPt = [],
    pairAnchorMeasure = false,
    // 슬롯 개별 높이 표현식(LaTeX dimen 식 또는 길이 매크로). 길이는 slotCount 와 동일.
    // 지정되지 않은(또는 falsy) 원소는 slotHeightMacro 로 폴백.
    perSlotHeightExprs = [],
    isGyeongsinProfile = false,
    isNeunginProfile = false,
    isDaeryunProfile = false,
    isDongdoProfile = false,
    isSoseonProfile = false,
    isOseongProfile = false,
    isJeonghwaProfile = false,
    isHwanggeumProfile = false,
    columnIndex = 0,
    denseFlow = false,
    denseQuestionGapPt = DENSE_FLOW_NORMAL_GAP_PT,
    denseSetGapPt = DENSE_FLOW_SET_GAP_PT,
  } = {},
) {
  const lines = [];
  const safeSlots = Math.max(1, Number(slotCount || 1));
  const qList = Array.isArray(columnQuestions) ? columnQuestions : [];

  if (denseFlow) {
    if (qList.length === 0) {
      lines.push('\\vspace*{0.6\\baselineskip}');
      return lines.join('\n');
    }
    for (let i = 0; i < qList.length; i += 1) {
      const question = qList[i];
      if (!question) continue;
      if (i > 0) {
        const prevQ = qList[i - 1];
        const gapPt = areSameContinualSetItems(prevQ, question)
          ? denseSetGapPt
          : denseQuestionGapPt;
        lines.push(`\\par\\nointerlineskip\\vspace{${gapPt}pt}`);
      }
      lines.push('\\noindent\\begin{minipage}[t]{\\linewidth}');
      lines.push(renderOneQuestion(question, {
        showQuestionNumber,
        questionNumberPlacement,
        questionNumberFormat,
        stemSizePt,
        aboveNumberFontPtOverride,
        includeQuestionScore,
        questionScoreByQuestionId,
        sectionLabel: sectionLabels[i] || null,
        pairStrutMacro: i === 0 ? (pairStrutMacros[0] || null) : null,
        pairLabelStrutMacro: i === 0 ? (pairLabelStrutMacros[0] || null) : null,
        topPadPt: i === 0 ? Number(topPadsPt[0] || 0) : 0,
        layoutColumns: 2,
        pairAnchorId: i === 0 ? (pairAnchorIds[0] || '') : '',
        pairAnchorYOffsetPt: i === 0 ? Number(pairAnchorOffsetsPt[0] || 0) : 0,
        pairAnchorMeasure: i === 0 ? pairAnchorMeasure : false,
        isGyeongsinProfile,
        isNeunginProfile,
        isDaeryunProfile,
        isDongdoProfile,
        isSoseonProfile,
        isOseongProfile,
        isJeonghwaProfile,
        isHwanggeumProfile,
        columnIndex,
        slotRowIndex: i,
      }));
      lines.push('\\end{minipage}\\par');
    }
    return lines.join('\n');
  }

  for (let i = 0; i < safeSlots; i += 1) {
    const slotHeight = perSlotHeightExprs[i] || slotHeightMacro;
    lines.push(`\\begin{minipage}[t][${slotHeight}][t]{\\linewidth}`);
    const question = qList[i];
    if (question) {
      lines.push(renderOneQuestion(question, {
        showQuestionNumber,
        questionNumberPlacement,
        questionNumberFormat,
        stemSizePt,
        aboveNumberFontPtOverride,
        includeQuestionScore,
        questionScoreByQuestionId,
        sectionLabel: sectionLabels[i] || null,
        pairStrutMacro: pairStrutMacros[i] || null,
        pairLabelStrutMacro: pairLabelStrutMacros[i] || null,
        topPadPt: Number(topPadsPt[i] || 0),
        layoutColumns: 2,
        pairAnchorId: pairAnchorIds[i] || '',
        pairAnchorYOffsetPt: Number(pairAnchorOffsetsPt[i] || 0),
        pairAnchorMeasure,
        isGyeongsinProfile,
        isNeunginProfile,
        isDaeryunProfile,
        isDongdoProfile,
        isSoseonProfile,
        isOseongProfile,
        isJeonghwaProfile,
        isHwanggeumProfile,
        columnIndex,
        slotRowIndex: i,
      }));
    } else {
      lines.push('\\vspace*{0.6\\baselineskip}');
    }
    lines.push('\\end{minipage}');
    if (i < safeSlots - 1) {
      lines.push('\\vspace{\\mockSlotGap}');
    }
  }
  return lines.join('\n');
}

/**
 * 슬롯별 높이 표현식을 계산한다.
 *
 * 규칙 (사용자 요청):
 *   - 슬롯이 1 개면 : 전체 높이를 그대로 사용 (차등 없음).
 *   - 슬롯이 2 개 이상이면 : "아래쪽 절반" 슬롯이 위쪽 슬롯보다 10% 더 높게.
 *     시각적 균형을 위해 하단 슬롯에 더 많은 공간을 할당.
 *     전체 합은 (colHeight - gaps) 로 유지.
 *
 * 슬롯 비율:
 *   - n=1 : [1.0]
 *   - n=2 : [1.0, 1.1]
 *   - n=3 : [1.0, 1.0, 1.1]
 *   - n=4 : [1.0, 1.0, 1.1, 1.1]  (아래 절반 = floor(n/2) .. n-1)
 *
 * 반환:
 *   - Array<string> : 각 슬롯의 `\dimexpr` 기반 height 표현식. minipage [t][H][t] 에 그대로 주입 가능.
 *   - colHeightMacro : 컬럼 전체 높이 LaTeX 매크로 (예: '\\mockLeftSlotHeight*n' 아닌 'mockColumnHeight' 자체).
 *   - gapExpr        : 슬롯 간 간격 합 표현식 (예: `(n-1)\\mockSlotGap`).
 */
function computePerSlotHeightExprs(slotCount, colHeightMacro, gapExpr, overflowGuard = null) {
  const n = Math.max(1, Number(slotCount || 1));
  if (n === 1) {
    return [`\\dimexpr${colHeightMacro}-${gapExpr}\\relax`];
  }
  const lowerStart = Math.floor(n / 2);
  const ratios = Array.from({ length: n }, (_, i) => (i >= lowerStart ? 1.1 : 1.0));
  // 정수 스케일: 0.1 단위를 정수화(×10) → 분모 10*sum, 분자 ratio*10.
  const defaultNumerators = ratios.map((r) => Math.round(r * 10));
  const redistributed = redistributeSlotNumeratorsForOverflow(
    defaultNumerators,
    overflowGuard,
  );
  const numerators = redistributed ? redistributed.numerators : defaultNumerators;
  const sumNumerator = numerators.reduce((a, b) => a + b, 0);
  // 각 slot 높이 = (\colHeight - gaps) × numerator / sumNumerator.
  // LaTeX 의 \dimexpr 는 "dimen * int / int" 순서 연산을 지원한다.
  return numerators.map((num) => (
    `\\dimexpr(${colHeightMacro}-${gapExpr})*${num}/${sumNumerator}\\relax`
  ));
}

/**
 * 슬롯 높이 고정 배분(10:11)이 실제 문항 높이를 못 담을 때 배분을 다시 계산한다.
 *
 * minipage[t][H][t] 는 내용이 넘쳐도 잘라내지 않으므로, 측정 높이가 슬롯 높이를
 * 넘으면 초과분이 그대로 아래 문항 위로 흘러 겹친다. 자동 배치(측정 기반) 경로는
 * fillRatio 로 애초에 이런 조합을 만들지 않지만, 클라이언트가 단별 문항 수를
 * 명시한 고정 배치 경로에는 이 가드가 없다.
 *
 * 컬럼 전체에는 들어가는 경우에 한해 슬롯 높이를 측정 높이 비례로 다시 나눈다.
 *   - 기본 배분으로 아무도 넘치지 않으면 null (기존 결과 그대로 보존).
 *   - 컬럼 전체로도 못 담으면 null (어떤 배분으로도 겹침을 막을 수 없음).
 */
function redistributeSlotNumeratorsForOverflow(defaultNumerators, guard) {
  const n = defaultNumerators.length;
  const heights = Array.isArray(guard?.measuredHeightsPt)
    ? guard.measuredHeightsPt.map((h) => Number(h))
    : null;
  const columnHeightPt = Number(guard?.columnHeightPt);
  if (!heights || heights.length !== n) return null;
  if (!Number.isFinite(columnHeightPt) || columnHeightPt <= 0) return null;
  if (!heights.every((h) => Number.isFinite(h) && h > 0)) return null;

  const slotGapPt = Number.isFinite(Number(guard?.slotGapPt)) ? Number(guard.slotGapPt) : 8;
  const usable = columnHeightPt - (n - 1) * slotGapPt;
  if (!(usable > 0)) return null;

  const defaultSum = defaultNumerators.reduce((a, b) => a + b, 0);
  const overflows = heights.some((h, i) => h > usable * (defaultNumerators[i] / defaultSum));
  if (!overflows) return null;

  const totalHeight = heights.reduce((a, b) => a + b, 0);
  // 최소 여유 2pt/슬롯도 못 남기면 재배분해봐야 겹침이 남는다 → 기본 배분 유지.
  if (totalHeight + 2 * n > usable) return null;

  const numerators = heights.map((h) => Math.max(1, Math.round((h * 1000) / totalHeight)));
  return { numerators };
}

/**
 * 제목 페이지(title page) 본문 맨 위에 삽입되는 큰 헤더.
 *
 * 레이아웃:
 *             \small  {titleTop}   (작은 상단 안내, 옵션)
 *             {\huge\bfseries {title}}   (큰 타이틀)
 *             \small  {subtitle}   (옵션)
 *   ────────────────────────────────────────────────  (hrule)
 *
 * 반환 문자열은 다음 순서의 LaTeX 시퀀스:
 *   1. \setbox\mockHeaderBox=\vbox to 0pt{\vss ...}  (헤더 내용을 고정 폭 \vbox 로 담아 측정)
 *   2. \noindent\copy\mockHeaderBox                (페이지에 찍되 box 자체는 그대로 보존)
 *   3. \par\vspace{8pt}                            (본문과의 간격)
 *
 * \copy 를 쓰므로 출력 후에도 \ht\mockHeaderBox / \dp\mockHeaderBox 로 헤더 실제 높이를
 * 읽을 수 있다 → 호출부에서 outer minipage 남은 높이 계산에 그대로 활용.
 *
 * `\thispagestyle{mocktitle}` 는 호출부에서 사전 지정해 fancy 헤더를 끈 상태로 사용한다.
 */
function renderMockTitlePageHeader({ titleTop = '', title = '', subtitle = '' } = {}) {
  const inner = [];
  inner.push('\\hsize=\\linewidth');
  inner.push('\\leftskip=0pt\\rightskip=0pt');
  inner.push('\\parindent=0pt');
  inner.push('\\centering');
  if (titleTop) {
    // titleTop : title 의 70% 크기. \the\dimen 으로 pt 문자열을 뽑아 \fontsize 에 전달.
    // 사용자 요청(3차):
    //   - titleTop 에 `\bfseries` 로 굵게 효과 추가.
    //   - titleTop 자체를 5pt 위로 올림 (\raisebox). [\height][\depth] 지정으로 박스 크기는 원본 유지
    //     → 뒤이은 \vspace/\vbox 수직 배치에 영향 없음, 시각적 이동만.
    //   - titleTop ↔ title 간 간격 `\vspace{6pt}` → `\vspace{9pt}` (지금의 1.5배).
    //     결과적으로 title 도 위로 살짝 올라감 (subtitle -5pt + gap +3pt = net -2pt).
    inner.push(
      `\\raisebox{5pt}[\\height][\\depth]{\\fontsize{\\the\\mockTitleTopFontSize}{\\the\\mockTitleTopLead}\\selectfont\\bfseries ${escapeLatexText(titleTop)}}\\par\\vspace{9pt}`,
    );
  }
  if (title) {
    // title : \paperwidth × 18%.
    inner.push(
      `{\\fontsize{\\the\\mockTitleFontSize}{\\the\\mockTitleLead}\\selectfont\\bfseries ${escapeLatexText(title)}}\\par`,
    );
  }
  if (subtitle) {
    inner.push(`\\vspace{6pt}{\\normalsize ${escapeLatexText(subtitle)}}\\par`);
  }
  // 헤더 아래 자체 가로선은 없음 — shipout overlay 의 상단 rule(페이지 상단 경계선)만 유지.

  return [
    // \global\setbox : 현재 scope 가 끝나도 박스의 \ht/\dp 값을 ship out 시점까지 유지.
    `\\global\\setbox\\mockHeaderBox=\\vbox{%\n${inner.join('\n')}%\n}`,
    '\\noindent\\copy\\mockHeaderBox',
    '\\par',
    '\\vspace{8pt}',
  ].join('\n');
}

function renderMockGridPageLatex(
  pageQuestions,
  {
    leftSlots,
    rightSlots,
    showQuestionNumber = true,
    questionNumberPlacement = 'inline',
    questionNumberFormat = 'source',
    isFirstPage = false,
    stemSizePt = 11,
    aboveNumberFontPtOverride = null,
    includeQuestionScore = false,
    questionScoreByQuestionId = null,
    isAssignmentProfile = false,
    isGyeongsinProfile = false,
    isNeunginProfile = false,
    isDaeryunProfile = false,
    isDongdoProfile = false,
    isSoseonProfile = false,
    isOseongProfile = false,
    isJeonghwaProfile = false,
    isHwanggeumProfile = false,
    isLastProblemPage = false,
    mockNoticeReservePt = 0,
    titleHeader = null, // { titleTop, title, subtitle } (null = 일반 페이지)
    // 페이지 내 문항별 sectionLabel. 길이 = pageQuestions.length. 각 원소는 string | null.
    sectionLabels = [],
    // 페이지 고유 prefix — 여러 페이지에서 중복되지 않는 LaTeX 매크로 이름을 만들기 위해.
    pageMacroPrefix = 'A',
    pairAnchorMeasure = false,
    pairAnchorOffsets = null,
    pairAnchor2Pass = false,
    // 측정 패스로 추정한 이 페이지의 컬럼 높이(pt). 있으면 슬롯 높이 고정 배분이
    //   실제 문항 높이를 못 담는 경우에만 배분을 다시 계산한다(겹침 방지).
    columnHeightPt = null,
    denseFlow = false,
    denseQuestionGapPt = DENSE_FLOW_NORMAL_GAP_PT,
    denseSetGapPt = DENSE_FLOW_SET_GAP_PT,
  },
) {
  const safeLeftSlots = Math.max(1, Number(leftSlots || 1));
  const safeRightSlots = Math.max(1, Number(rightSlots || 1));
  const list = Array.isArray(pageQuestions) ? pageQuestions : [];
  const leftQuestions = list.slice(0, safeLeftSlots);
  const rightQuestions = list.slice(safeLeftSlots, safeLeftSlots + safeRightSlots);
  const leftGapExpr = safeLeftSlots > 1 ? `${safeLeftSlots - 1}\\mockSlotGap` : '0pt';
  const rightGapExpr = safeRightSlots > 1 ? `${safeRightSlots - 1}\\mockSlotGap` : '0pt';

  // ─── 짝슬롯(row-pair) 동기화 준비 ───
  //
  // 규칙:
  //   - 같은 row (상단/하단) 의 좌·우 slot 두 개가 "짝".
  //   - 라벨이 하나라도 있는 row 에서는, 라벨 없는 쪽 slot 의 문항번호 라인이
  //     라벨 있는 쪽의 라벨 박스와 **수평 정렬** 되어야 한다.
  //   - 라벨이 둘 다 없는 row 는 아무 strut 도 필요 없음.
  //
  // 구현:
  //   - row 마다 "이 row 에 나타난 라벨 박스 LaTeX" 를 \gdef 로 macro 에 저장.
  //   - 라벨 **없는** slot 의 문항번호 라인 앞에 \vphantom{<라벨박스macro>} 삽입하여
  //     해당 라인의 ht/dp 를 라벨 박스의 ht/dp 와 동일하게 만든다.
  //   - 라벨 있는 slot 은 그 자체가 라벨박스를 출력 → 별도 strut 필요 없음(빈 문자열).
  //
  // 과거와의 차이:
  //   - 과거에는 \vphantom 인자에 (라벨박스 + 긴 stem 본문) 을 함께 넣었는데, xetex 환경에서
  //     ht 전달이 흐려지는 현상이 관찰되었고, 또 \vspace*{5pt}\par 를 라벨 위에 넣어 [t]
  //     minipage 첫 baseline 기준이 어긋나 좌측 slot 이 통째로 밀렸다(측정 ~19pt).
  //     본 구현은 이 두 요인을 제거한다.
  const maxRows = denseFlow ? 1 : Math.max(safeLeftSlots, safeRightSlots);
  const labelsList = Array.isArray(sectionLabels) ? sectionLabels : [];
  const leftLabels = labelsList.slice(0, safeLeftSlots);
  const rightLabels = labelsList.slice(safeLeftSlots, safeLeftSlots + safeRightSlots);
  const leftStrutMacros = [];
  const rightStrutMacros = [];
  const leftLabelStrutMacros = [];
  const rightLabelStrutMacros = [];
  const leftTopPadsPt = [];
  const rightTopPadsPt = [];
  const leftPairAnchorIds = [];
  const rightPairAnchorIds = [];
  const leftPairAnchorOffsetsPt = [];
  const rightPairAnchorOffsetsPt = [];
  const pairProbePrelude = [];
  // 라벨 박스 probe — 실제 렌더 스타일과 1:1 동일해야 ht/dp 가 맞는다.
  //   사용자 요청 22차: 실제 labelBoxInner 와 똑같이 `\YggWithUnifiedDigits` 를 적용해야
  //   숫자 glyph 의 ht/dp (hangul instance 기반) 측정이 일치한다.
  const buildLabelProbe = (txt) => {
    if (!txt) return '';
    const spaced = Array.from(String(txt)).map((c) => escapeLatexText(c)).join('\\,');
    return '{\\setlength{\\fboxrule}{0.55pt}\\setlength{\\fboxsep}{4.4pt}'
      + '\\fbox{\\YggWithUnifiedDigits{\\YggTopLabel\\hspace{13.2pt}\\fontsize{13.2pt}{15.84pt}\\selectfont '
      + spaced
      + '\\hspace{13.2pt}}}}';
  };
  // 라벨이 있는 row 는 공통 상단 padding.
  //   (주의) `\vspace*{Npt}` 방식은 minipage[t][h][t] vlist 첫 item 에 삽입 시
  //   약 15pt 의 상수 오프셋이 발생해 "정확히 Npt" 제어가 불가하다.
  //   → 현재는 0pt 로 두고, 상단 여백 조정이 필요하면 overlay 의 VRule offset 또는
  //     `\headsep` 을 조정하는 방식(선형 1:1)으로 처리한다.
  const LABEL_ROW_TOP_PAD_PT = 0;
  for (let r = 0; r < maxRows; r += 1) {
    const labelL = leftLabels[r] || '';
    const labelR = rightLabels[r] || '';
    const qL = leftQuestions[r];
    const qR = rightQuestions[r];
    const anchorL = `pair-${pageMacroPrefix}-${r}-L`;
    const anchorR = `pair-${pageMacroPrefix}-${r}-R`;
    leftPairAnchorIds.push(qL ? anchorL : '');
    rightPairAnchorIds.push(qR ? anchorR : '');
    leftPairAnchorOffsetsPt.push(pairAnchorOffsets && qL ? Number(pairAnchorOffsets[anchorL] || 0) : 0);
    rightPairAnchorOffsetsPt.push(pairAnchorOffsets && qR ? Number(pairAnchorOffsets[anchorR] || 0) : 0);

    // --- case 1: row 에 라벨이 하나라도 있음 ---
    //
    // 사용자 요청 21차 (수정본):
    //   목표 ① 가로 구분선 ↔ 라벨박스 상단 gap 을 기존 13pt → 11.7pt (10% 축소).
    //   목표 ② 라벨박스 내부 텍스트 baseline ↔ 짝슬롯 qNum baseline 이 수평 정렬.
    //
    //   구현: strut 을 복원하되 `+5pt` 인플레이션 대신 "baseline 유지 + reported ht 만
    //         2.3pt 축소" 로 바꾼다. 동일한 ht 축소를 labelBox 에도 적용한다.
    //         → line ht = a - 2.3pt (양쪽 동일) 로 line ceiling 이 위로 올라가면서
    //           라벨박스 ink top 이 body_top 보다 2.3pt 위로 돌출 → gap = 14 - 2.3 = 11.7pt ✓
    //         → labelBox external baseline 은 content baseline 그대로 (raise=0) →
    //           짝 slot strut 의 baseline(=labelProbe baseline=labelBox text baseline) 과
    //           외부 line baseline 에서 자동 공유 → qNum baseline = labelBox text baseline ✓
    //   * 짝슬롯 qNum 줄에 분수·큰 수식이 있어 qNum ht 가 strut ht(=a-2.3) 를 초과할 경우
    //     line ceiling 이 그쪽 ht 로 확장 → labelBox 위치도 자연히 그에 맞춰 내려감.
    if (labelL || labelR) {
      if (isGyeongsinProfile || isNeunginProfile || isDaeryunProfile || isDongdoProfile || isSoseonProfile || isOseongProfile || isJeonghwaProfile || isHwanggeumProfile) {
        // 경신중/능인중/대륜중/동도중/소선여중/오성중/정화중 안내 블록은 해당 단 내부 안내로 들어가며, 반대편 단의 슬롯을
        // 아래로 밀어내지 않는다.
        leftStrutMacros.push('');
        rightStrutMacros.push('');
        leftLabelStrutMacros.push(null);
        rightLabelStrutMacros.push(null);
        leftTopPadsPt.push(0);
        rightTopPadsPt.push(0);
        continue;
      }
      const probeText = labelL || labelR;
      const macroName = `pair@labelprobe@${pageMacroPrefix}@${r}`;
      pairProbePrelude.push(
        `% --- pair label probe row ${r} (page ${pageMacroPrefix}) ---`,
        `\\expandafter\\gdef\\csname ${macroName}\\endcsname{${buildLabelProbe(probeText)}}%`,
      );
      const strutSnippet = `\\raisebox{0pt}[\\dimexpr\\height-2.3pt\\relax][\\depth]{\\vphantom{\\csname ${macroName}\\endcsname}}`;
      leftStrutMacros.push(pairAnchor2Pass ? '' : (labelL ? '' : strutSnippet));
      rightStrutMacros.push(pairAnchor2Pass ? '' : (labelR ? '' : strutSnippet));
      leftLabelStrutMacros.push(null);
      rightLabelStrutMacros.push(null);
      leftTopPadsPt.push(LABEL_ROW_TOP_PAD_PT);
      rightTopPadsPt.push(LABEL_ROW_TOP_PAD_PT);
      continue;
    }

    // --- case 2: row 에 라벨 없음 → 양쪽 stem 첫 줄 ht 의 max 로 동기화 ---
    //   분수(\dfrac), 위·아래첨자 등으로 한쪽 첫 줄 ht 가 커질 경우, 짝 slot 에도 동일 ht 가 주입되어
    //   "첫 hbox top edge" 가 수평으로 맞춰진다.
    //   depth 는 복사하지 않는다. 반대쪽에 분수가 없을 때 아래 줄간격까지 커지는 것을 막기 위함.
    const hasCustomLeadL = !!(qL && (
      qL.__gyeongsinFirstEssay
      || qL.__neunginFirstSubjective
      || qL.__neunginFirstEssay
      || qL.__daeryunFirstQuestion
      || qL.__daeryunFirstEssay
      || qL.__dongdoFirstQuestion
      || qL.__dongdoFirstEssay
      || qL.__soseonFirstQuestion
      || qL.__soseonFirstEssay
      || qL.__oseongFirstEssay
      || qL.__jeonghwaFirstObjective
      || qL.__jeonghwaFirstSeodap
      || qL.__jeonghwaFirstSubjective
      || qL.__jeonghwaFirstEssay
    ));
    const hasCustomLeadR = !!(qR && (
      qR.__gyeongsinFirstEssay
      || qR.__neunginFirstSubjective
      || qR.__neunginFirstEssay
      || qR.__daeryunFirstQuestion
      || qR.__daeryunFirstEssay
      || qR.__dongdoFirstQuestion
      || qR.__dongdoFirstEssay
      || qR.__soseonFirstQuestion
      || qR.__soseonFirstEssay
      || qR.__oseongFirstEssay
      || qR.__jeonghwaFirstObjective
      || qR.__jeonghwaFirstSeodap
      || qR.__jeonghwaFirstSubjective
      || qR.__jeonghwaFirstEssay
    ));
    if (hasCustomLeadL || hasCustomLeadR) {
      leftPairAnchorIds[r] = '';
      rightPairAnchorIds[r] = '';
      leftPairAnchorOffsetsPt[r] = 0;
      rightPairAnchorOffsetsPt[r] = 0;
      leftStrutMacros.push('');
      rightStrutMacros.push('');
      leftLabelStrutMacros.push(null);
      rightLabelStrutMacros.push(null);
      leftTopPadsPt.push(0);
      rightTopPadsPt.push(0);
      continue;
    }
    const probeL = qL ? getFirstLineProbeLatex(qL, {
      showQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      stemSizePt,
    }) : '\\strut';
    const probeR = qR ? getFirstLineProbeLatex(qR, {
      showQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      stemSizePt,
    }) : '\\strut';
    const macroL = `pair@content@${pageMacroPrefix}@${r}@L`;
    const macroR = `pair@content@${pageMacroPrefix}@${r}@R`;
    pairProbePrelude.push(
      `% --- pair content probe row ${r} (page ${pageMacroPrefix}) ---`,
      `\\expandafter\\gdef\\csname ${macroL}\\endcsname{${probeL}}%`,
      `\\expandafter\\gdef\\csname ${macroR}\\endcsname{${probeR}}%`,
    );
    const strutSnippet = pairAnchor2Pass
      ? ''
      : `{\\setbox0=\\hbox{\\csname ${macroL}\\endcsname\\csname ${macroR}\\endcsname}\\rule{0pt}{\\ht0}}`;
    leftStrutMacros.push(strutSnippet);
    rightStrutMacros.push(strutSnippet);
    leftLabelStrutMacros.push(null);
    rightLabelStrutMacros.push(null);
    // 라벨 없는 row : 추가 상단 padding 불필요.
    leftTopPadsPt.push(0);
    rightTopPadsPt.push(0);
  }

  // 공통 좌/우 minipage 내용을 함수로 분리.
  //
  // 컬럼 폭 & 구분선 주변 여백:
  //   - 좌/우 minipage 각 (0.4775\linewidth - 4pt) → 합계 (0.955\linewidth - 8pt).
  //   - 남은 (0.045\linewidth + 8pt) 가 \hfill 2개 에 균등 분배(페이지 중앙 기준 대칭).
  //     → 세로선(페이지 중앙) 과 각 컬럼 사이 여백에 추가로 +4pt 씩 확보.
  //   - 세로 단구분선(vrule) 은 이 minipage 사이에 '흐름 기반' 으로 두지 않고,
  //     페이지 중앙 x = \paperwidth/2 에 shipout overlay 로 절대 배치한다.
  //     (페이지별 콘텐츠 양과 무관하게 항상 동일 좌표에 그려지도록.)
  const MOCK_MINIPAGE_WIDTH = '\\dimexpr 0.4775\\linewidth-4pt\\relax';
  // 사용자 요청: 슬롯 ≥2 개이면 "아래쪽 절반" 슬롯 높이를 10% 더 크게 (1개면 차등 없음).
  //   - 좌/우 컬럼 각각 독립적으로 계산 (좌/우 슬롯 수가 다를 수 있음).
  //   - 전체 합은 (mockColumnHeight - gaps) 로 유지 → 페이지 전체 높이 불변.
  //   - 측정 높이가 있으면 "고정 배분으로는 넘치는 컬럼" 에 한해 비례 배분으로 교체.
  const slotOverflowGuard = (slotCount, columnQuestions) => {
    if (!Number.isFinite(Number(columnHeightPt)) || Number(columnHeightPt) <= 0) return null;
    if (columnQuestions.length !== slotCount) return null;
    const measuredHeightsPt = columnQuestions.map((q) => Number(q?.__measuredHeightPt));
    if (!measuredHeightsPt.every((h) => Number.isFinite(h) && h > 0)) return null;
    return { measuredHeightsPt, columnHeightPt: Number(columnHeightPt), slotGapPt: 8 };
  };
  const leftReservePt = isJeonghwaProfile && leftQuestions.some((q) => q?.__jeonghwaLastSubjective === true)
    ? 26
    : 0;
  const leftColHeightExpr = leftReservePt > 0
    ? `\\dimexpr\\mockColumnHeight-${leftReservePt}pt\\relax`
    : '\\mockColumnHeight';
  const rightReservePt = isGyeongsinProfile && isLastProblemPage
    ? 82
    : (isNeunginProfile && isLastProblemPage
        ? 64
        : (isDaeryunProfile && isLastProblemPage
            ? 62
            : ((isDongdoProfile || isOseongProfile || isHwanggeumProfile) && isLastProblemPage
                ? 82
                : (isJeonghwaProfile && (isLastProblemPage || rightQuestions.some((q) => q?.__jeonghwaLastSubjective === true))
                    ? 26
                    : Math.max(0, Number(mockNoticeReservePt) || 0)))));
  const rightColHeightExpr = rightReservePt > 0
    ? `\\dimexpr\\mockColumnHeight-${rightReservePt}pt\\relax`
    : '\\mockColumnHeight';
  const leftPerSlotHeights = computePerSlotHeightExprs(
    safeLeftSlots,
    leftColHeightExpr,
    leftGapExpr,
    slotOverflowGuard(safeLeftSlots, leftQuestions),
  );
  const rightPerSlotHeights = computePerSlotHeightExprs(
    safeRightSlots,
    rightColHeightExpr,
    rightGapExpr,
    slotOverflowGuard(safeRightSlots, rightQuestions),
  );
  const buildColumnsBlock = (heightMacro, leftHeightMacro, rightHeightMacro) => [
    // row-pair strut 매크로 선언 (페이지 내에서 반드시 컬럼 minipage 전에 실행되어야 함).
    pairProbePrelude.join('\n'),
    (isGyeongsinProfile || isDaeryunProfile || isDongdoProfile || isSoseonProfile || isOseongProfile || isJeonghwaProfile || isHwanggeumProfile)
      ? '\\global\\setlength{\\gyeongsinColFrameW}{\\dimexpr 0.5\\linewidth+14pt\\relax}%'
      : '',
    '\\noindent',
    `\\begin{minipage}[t][${heightMacro}][t]{${MOCK_MINIPAGE_WIDTH}}`,
    renderMockSlotColumnBody(leftQuestions, safeLeftSlots, leftHeightMacro, {
      showQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      stemSizePt,
      aboveNumberFontPtOverride,
      includeQuestionScore,
      questionScoreByQuestionId,
      sectionLabels: leftLabels,
      pairStrutMacros: leftStrutMacros,
      pairLabelStrutMacros: leftLabelStrutMacros,
      topPadsPt: leftTopPadsPt,
      pairAnchorIds: leftPairAnchorIds,
      pairAnchorOffsetsPt: leftPairAnchorOffsetsPt,
      pairAnchorMeasure,
      perSlotHeightExprs: leftPerSlotHeights,
      isGyeongsinProfile,
      isNeunginProfile,
      isDaeryunProfile,
      isDongdoProfile,
      isSoseonProfile,
      isOseongProfile,
      isJeonghwaProfile,
      isHwanggeumProfile,
      columnIndex: 0,
      denseFlow,
      denseQuestionGapPt,
      denseSetGapPt,
    }),
    '\\end{minipage}',
    '\\hfill',
    `\\begin{minipage}[t][${heightMacro}][t]{${MOCK_MINIPAGE_WIDTH}}`,
    renderMockSlotColumnBody(rightQuestions, safeRightSlots, rightHeightMacro, {
      showQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      stemSizePt,
      aboveNumberFontPtOverride,
      includeQuestionScore,
      questionScoreByQuestionId,
      sectionLabels: rightLabels,
      pairStrutMacros: rightStrutMacros,
      pairLabelStrutMacros: rightLabelStrutMacros,
      topPadsPt: rightTopPadsPt,
      pairAnchorIds: rightPairAnchorIds,
      pairAnchorOffsetsPt: rightPairAnchorOffsetsPt,
      pairAnchorMeasure,
      perSlotHeightExprs: rightPerSlotHeights,
      isGyeongsinProfile,
      isNeunginProfile,
      isDaeryunProfile,
      isDongdoProfile,
      isSoseonProfile,
      isOseongProfile,
      isJeonghwaProfile,
      isHwanggeumProfile,
      columnIndex: 1,
      denseFlow,
      denseQuestionGapPt,
      denseSetGapPt,
    }),
    '\\end{minipage}',
  ].filter(Boolean).join('\n');

  // --- 제목 페이지 경로: outer minipage 안에 좌/우 minipage. ---
  // outer minipage 는 자기 높이가 고정이므로 중간에 페이지 breaker 가 끼어들지 않는다.
  //
  // 주의:
  //   outer 높이를 \textheight 로 잡으면, TeX page builder 입장에서는 minipage 한 줄의
  //   line/depth/parskip 까지 더해져 첫 페이지가 약 5~6pt 초과할 수 있다. 이 경우 제목
  //   fancyhdr/overlay 만 1페이지에 shipout 되고 실제 문항 minipage 는 2페이지로 밀린다.
  //
  // 해결:
  //   슬롯 배치 기준인 \mockColumnHeight 는 기존과 동일하게 \textheight-8pt 로 유지하고,
  //   outer minipage 높이도 같은 \mockColumnHeight 로 맞춘다. 그러면:
  //   - 슬롯 시작 y 좌표: 변화 없음 (본문 top 에서 바로 시작)
  //   - 상/하단 overlay 선 좌표: 변화 없음 (shipout overlay 는 \textheight/geometry 기반)
  //   - 페이지 빌더가 보는 unbreakable box 높이만 8pt 감소 → 첫 페이지 밀림 방지
  if (titleHeader) {
    return [
      '\\begingroup',
      '\\setlength{\\mockSlotGap}{8pt}',
      '\\global\\setlength{\\mockHeaderBoxHeight}{0pt}%',
      '\\setlength{\\mockColumnHeight}{\\dimexpr\\textheight-8pt\\relax}',
      '\\ifdim\\mockColumnHeight<180pt\\setlength{\\mockColumnHeight}{180pt}\\fi',
      '\\noindent\\begin{minipage}[t][\\mockColumnHeight][t]{\\linewidth}',
      `\\setlength{\\mockLeftSlotHeight}{\\dimexpr(\\mockColumnHeight-${leftGapExpr})/${safeLeftSlots}\\relax}`,
      `\\setlength{\\mockRightSlotHeight}{\\dimexpr(\\mockColumnHeight-${rightGapExpr})/${safeRightSlots}\\relax}`,
      buildColumnsBlock('\\mockColumnHeight', '\\mockLeftSlotHeight', '\\mockRightSlotHeight'),
      '\\end{minipage}',
      '\\par',
      '\\endgroup',
    ].join('\n');
  }

  // --- 일반/첫 페이지 경로: outer minipage 안에 좌/우 minipage 배치. ---
  //   좌/우 첫 줄 높이(예: 연립방정식 array vs 일반 텍스트)가 다를 때 두 컬럼 minipage 의
  //   합성 높이(ht+dp)가 \mockColumnHeight + |ht_L - ht_R| 로 불어나 \textheight 를 넘기면,
  //   \vspace* 뒤에서 페이지 분할이 일어나 빈 프레임 페이지가 먼저 송출되는 문제가 생긴다.
  //   제목 페이지 경로와 동일하게 폭 \linewidth 의 outer minipage[t][\mockColumnHeight][t] 로
  //   한 번 감싸면 내부 첫 줄 높이와 무관하게 페이지 빌더가 보는 박스 총높이가 항상
  //   \mockColumnHeight(\textheight-8pt) 로 고정되어 빈 페이지 분할과 Overfull \vbox 를 막는다.
  const preColumnsVspace = titleHeader
    ? ''
    : (isAssignmentProfile ? '\\vspace*{-34.6pt}\\nopagebreak' : '\\vspace*{-28pt}\\nopagebreak');
  const heightCalc = '\\setlength{\\mockColumnHeight}{\\dimexpr\\textheight-8pt\\relax}';

  return [
    '\\begingroup',
    '\\setlength{\\mockSlotGap}{8pt}',
    heightCalc,
    '\\ifdim\\mockColumnHeight<180pt\\setlength{\\mockColumnHeight}{180pt}\\fi',
    preColumnsVspace,
    '\\noindent\\begin{minipage}[t][\\mockColumnHeight][t]{\\linewidth}',
    `\\setlength{\\mockLeftSlotHeight}{\\dimexpr(\\mockColumnHeight-${leftGapExpr})/${safeLeftSlots}\\relax}`,
    `\\setlength{\\mockRightSlotHeight}{\\dimexpr(\\mockColumnHeight-${rightGapExpr})/${safeRightSlots}\\relax}`,
    buildColumnsBlock('\\mockColumnHeight', '\\mockLeftSlotHeight', '\\mockRightSlotHeight'),
    '\\end{minipage}',
    '\\par',
    '\\endgroup',
  ].join('\n');
}

/**
 * 표지(titlepage) 페이지 LaTeX 을 생성한다. HTML 경로의 renderCoverPages 를 단순화한 버전.
 *
 * 소비 필드 (coverPageTexts):
 *   - topTitle / titleTop    : 상단 안내 (예: "2026학년도 ...")
 *   - subjectTitle / titleMain : 과목명 (크게)
 *   - titleSub                : 부제
 *   - schoolName, subjectName, examType, timeLimit, studentName : 하단 정보표
 */
function renderCoverPageLatex(coverTexts, { academyLogoPath = '', includeCoverBlankPage = true } = {}) {
  const src = (coverTexts && typeof coverTexts === 'object') ? coverTexts : {};
  const topTitle = String(src.titleTop || src.topTitle || '').trim();
  const titleMain = String(src.titleMain || src.subjectTitle || '').trim();
  const titleSub = String(src.titleSub || '').trim();
  const schoolName = String(src.schoolName || '').trim();
  const subjectName = String(src.subjectName || '').trim();
  const examType = String(src.examType || '').trim();
  const timeLimit = String(src.timeLimit || '').trim();
  const studentName = String(src.studentName || '').trim();

  const logoPathTex = academyLogoPath ? String(academyLogoPath).replace(/\\/g, '/') : '';

  const out = [];
  out.push('\\begin{titlepage}');
  out.push('\\thispagestyle{empty}');
  out.push('\\begin{center}');
  if (logoPathTex) {
    out.push(`\\includegraphics[height=3em,keepaspectratio]{${logoPathTex}}\\par`);
    out.push('\\vspace{12pt}');
  }
  if (topTitle) {
    out.push(`{\\large ${escapeLatexText(topTitle)}}\\par`);
    out.push('\\vspace{18pt}');
  }
  // 중앙의 큰 제목/부제 — 수직 중앙에 배치.
  out.push('\\vspace*{\\fill}');
  if (titleMain) {
    out.push(`{\\fontsize{36pt}{42pt}\\selectfont\\bfseries ${escapeLatexText(titleMain)}}\\par`);
  }
  if (titleSub) {
    out.push('\\vspace{12pt}');
    out.push(`{\\LARGE ${escapeLatexText(titleSub)}}\\par`);
  }
  out.push('\\vspace*{\\fill}');
  // 하단 정보표 (있는 항목만 표시).
  const infoRows = [];
  if (schoolName) infoRows.push(['학교', schoolName]);
  if (subjectName) infoRows.push(['과목', subjectName]);
  if (examType) infoRows.push(['유형', examType]);
  if (timeLimit) infoRows.push(['제한시간', timeLimit]);
  infoRows.push(['수험생', studentName || '\\underline{\\hspace{8em}}']);
  if (infoRows.length > 0) {
    out.push('\\vspace{24pt}');
    out.push('\\begin{tabular}{r@{\\hspace{1em}}l}');
    for (const [label, value] of infoRows) {
      // value 가 underline 매크로면 그대로, 아니면 escape.
      const valTex = typeof value === 'string' && value.startsWith('\\underline')
        ? value
        : escapeLatexText(String(value));
      out.push(`${escapeLatexText(label)} : & ${valTex}\\\\[4pt]`);
    }
    out.push('\\end{tabular}\\par');
  }
  out.push('\\end{center}');
  out.push('\\end{titlepage}');
  if (includeCoverBlankPage) {
    // 2페이지: 접지용 빈 페이지 (인쇄 시 속지 보호/접지면 확보용).
    // titlepage 환경 내부에서 \clearpage 를 호출하면 다음 빈 페이지도 같은 pagestyle 이 적용됨.
    out.push('\\begingroup');
    out.push('\\thispagestyle{empty}');
    out.push('\\null');
    out.push('\\clearpage');
    out.push('\\endgroup');
  }
  return out.join('\n');
}

const MOCK_PAPER_SIZE_PT = {
  A4: { w: 595.28, h: 841.89 },
  B4: { w: 708.66, h: 1000.63 },
  A3: { w: 841.89, h: 1190.55 },
  '8절': { w: 765.35, h: 1105.51 },
};
// HTML(MathJax) 엔진 표지를 JIS B4(728.5x1031.8pt)로 찍어 잰 위치.
const MOCK_COVER_FONT_DIR = fileURLToPath(
  new URL('../../../../../apps/yggdrasill/assets/fonts/hancom/', import.meta.url),
).replace(/\\/g, '/');
const MOCK_COVER_REF_W = 728.5;
const MOCK_COVER_REF_H = 1031.8;

/**
 * 모의고사형 표지 + 단면 인쇄용 빈 뒷면. 두 쪽 모두 쪽 번호·머리말을 그리지 않고,
 * 문제 첫 쪽이 1쪽이 되도록 끝에서 쪽 번호를 되돌린다.
 * 가로 위치는 용지 폭 비율, 세로 위치는 용지 높이 비율로 옮겨 여백 비율을 유지한다.
 */
function renderMockCoverPageLatex(coverTexts, { paper = 'B4', subjectTitle = '', includeCoverBlankPage = true } = {}) {
  const src = (coverTexts && typeof coverTexts === 'object') ? coverTexts : {};
  const clean = (v) => String(v ?? '').replace(/\s+/g, ' ').trim();
  const esc = (v) => escapeLatexText(clean(v));
  const size = MOCK_PAPER_SIZE_PT[String(paper || 'B4').trim().toUpperCase()]
    || MOCK_PAPER_SIZE_PT[String(paper || '').trim()]
    || MOCK_PAPER_SIZE_PT.B4;
  const sx = size.w / MOCK_COVER_REF_W;
  const sy = size.h / MOCK_COVER_REF_H;
  const fs = Math.min(sx, sy);
  const n = (v) => v.toFixed(2);
  const X = (x) => `${n(x * sx)}pt`;
  const at = (x, y) => `([shift={(${n(x * sx)}pt,-${n(y * sy)}pt)}]current page.north west)`;
  const font = (pt, lead = pt * 1.2) => `\\fontsize{${n(pt * fs)}pt}{${n(lead * fs)}pt}\\selectfont`;
  const lw = (v) => `line width=${n(v * fs)}pt`;
  const base = (glyphBottom, pt) => glyphBottom - pt * 0.09;
  const fit = (width, body) => `\\mockCoverFit{${X(width)}}{${body}}`;

  const topTitle = clean(src.topTitle) || '2026학년도 대학수학능력시험 문제지';
  const subject = clean(src.subjectTitle) || clean(subjectTitle) || '수학 영역';
  const phrase = clean(src.handwritingPhrase) || '이 많은 별빛이 내린 언덕 위에';
  const organization = clean(src.organization) || '한국교육과정평가원';
  const rawGroups = Array.isArray(src.subjectGroups) && src.subjectGroups.length > 0
    ? src.subjectGroups
    : [
        { label: '공통과목', pageRange: '1~12쪽', items: [] },
        {
          label: '선택과목',
          pageRange: '',
          items: [
            { name: '확률과 통계', pages: '9~12쪽' },
            { name: '미적분', pages: '13~16쪽' },
            { name: '기하', pages: '17~20쪽' },
          ],
        },
      ];

  const boxL = 85.5;
  const boxR = 642;
  const out = [];
  out.push('\\begingroup');
  out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
  out.push('\\thispagestyle{empty}');
  out.push('\\def\\mockCoverFit#1#2{\\setbox0\\hbox{#2}\\ifdim\\wd0>#1\\resizebox{#1}{!}{\\box0}\\else\\box0\\fi}');
  out.push('\\noindent\\null');
  out.push('\\begin{tikzpicture}[remember picture,overlay,every node/.style={inner sep=0pt,outer sep=0pt,font=\\YggMockCover}]');

  // 교시 칩 · 시험명 · 과목명 · 문형
  out.push(`\\draw[${lw(0.6)},draw=black!53,rounded corners=${n(15.25 * fs)}pt] ${at(72.5, 72)} rectangle ${at(156.5, 102.5)};`);
  out.push(`\\node[anchor=center,text=black!80] at ${at(114.5, 87.6)} {\\YggWithUnifiedDigits{${font(14.2)}\\bfseries 제 2 교시}};`);
  out.push(`\\node[anchor=base,text=black!87] at ${at(362.25, base(120.5, 17.16))} {\\YggWithUnifiedDigits{${fit(500, `${font(17.16)}\\bfseries ${esc(topTitle)}`)}}};`);
  out.push(`\\node[anchor=base] at ${at(362, base(190, 47.04))} {${fit(280, `{\\YggSubjectDisplay\\YggSubjectDisplayHangul${font(47.04, 47.04)}\\bfseries ${esc(subject)}}`)}};`);
  out.push(`\\draw[${lw(0.9)},draw=black!40,rounded corners=${n(4 * fs)}pt] ${at(572, 146)} rectangle ${at(661, 188)};`);
  out.push(`\\node[anchor=center] at ${at(616.5, 167)} {{${font(24.5, 24.5)}\\bfseries 홀수형}};`);

  // 성명 · 수험 번호
  const idTop = 213.5;
  const idBot = 244.5;
  const idMid = (idTop + idBot) / 2;
  out.push(`\\draw[${lw(0.8)},draw=black!45] ${at(boxL, idTop)} rectangle ${at(273.5, idBot)};`);
  out.push(`\\draw[${lw(0.8)},draw=black!45] ${at(133.5, idTop)} -- ${at(133.5, idBot)};`);
  out.push(`\\node[anchor=center,text=black!73] at ${at(109.5, idMid)} {${font(14.4)}성명};`);
  out.push(`\\draw[${lw(0.8)},draw=black!45] ${at(283.5, idTop)} rectangle ${at(boxR, idBot)};`);
  out.push(`\\draw[${lw(0.8)},draw=black!45] ${at(357.5, idTop)} -- ${at(357.5, idBot)};`);
  out.push(`\\node[anchor=center,text=black!73] at ${at(320.5, idMid)} {${font(14.4)}수험 번호};`);
  const cellW = (boxR - 357.5) / 10;
  for (let i = 1; i < 10; i += 1) {
    const x = 357.5 + cellW * i;
    out.push(`\\draw[${lw(0.7)},draw=black!44,dash pattern=on ${n(0.7 * fs)}pt off ${n(1.4 * fs)}pt] ${at(x, idTop)} -- ${at(x, idBot)};`);
  }
  out.push(`\\node[anchor=center,text=black!60] at ${at(357.5 + cellW * 5.5, idMid)} {${font(11.6)}—};`);

  // 안내 사항
  const infoPt = 14.92;
  const infoBullet = 109;
  const infoText = 127.5;
  const infoW = boxR - 14 - infoText;
  out.push(`\\draw[${lw(0.8)},draw=black!36] ${at(boxL, 275)} rectangle ${at(boxR, 589.5)};`);
  const infoLine = (bottom, text, { bullet = true } = {}) => {
    const y = base(bottom, infoPt);
    if (bullet) {
      out.push(`\\node[anchor=base west,text=black!77] at ${at(infoBullet, y)} {${font(infoPt)}○};`);
    }
    out.push(`\\node[anchor=base west,text=black!77] at ${at(infoText, y)} {\\YggWithUnifiedDigits{${fit(infoW, `${font(infoPt)}${text}`)}}};`);
  };
  infoLine(310, '문제지의 해당란에 성명과 수험 번호를 정확히 쓰시오.');
  infoLine(341.5, '답안지의 필적 확인란에 다음의 문구를 정자로 기재하시오.');
  out.push(`\\filldraw[${lw(0.8)},draw=black!38,fill=black!9] ${at(132, 354.5)} rectangle ${at(418, 388.5)};`);
  out.push(`\\node[anchor=center,text=black!80] at ${at(275, 371.5)} {${fit(270, `${font(14.6)}\\bfseries ${esc(phrase)}`)}};`);
  infoLine(417, '답안지의 해당란에 성명과 수험 번호를 쓰고, 또 수험 번호,');
  infoLine(446.5, '문형(홀수/짝수), 답을 정확히 표시하시오.', { bullet: false });
  infoLine(478.5, '단답형 답의 숫자에 \\textquotesingle 0\\textquotesingle 이 포함되면 그 \\textquotesingle 0\\textquotesingle 도 답란에 반드시 표시하시오.');
  infoLine(511, '문항에 따라 배점이 다르니, 각 물음의 끝에 표시된 배점을 참고하시오.');
  infoLine(540, '배점은 2점, 3점 또는 4점입니다.', { bullet: false });
  infoLine(572.5, '계산은 문제지의 여백을 활용하시오.');

  // 과목별 쪽 안내
  const subjTop = 609.5;
  const subjBot = 832.5;
  out.push(`\\draw[${lw(0.8)},draw=black!36] ${at(boxL, subjTop)} rectangle ${at(boxR, subjBot)};`);
  out.push(`\\node[anchor=base west,text=black!80] at ${at(97.5, base(640, 14.79))} {${fit(boxR - 10 - 97.5, `${font(14.79)}※ 공통과목 및 자신이 선택한 과목의 문제지를 확인하고, 답을 정확히 표시하시오.`)}};`);
  const rows = [];
  for (const group of rawGroups) {
    if (!group || typeof group !== 'object') continue;
    rows.push({ major: true, name: clean(group.label) || '과목', pages: clean(group.pageRange || group.pages) });
    for (const item of (Array.isArray(group.items) ? group.items : [])) {
      const name = clean(item?.name || item?.label);
      const pages = clean(item?.pages || item?.pageRange);
      if (name || pages) rows.push({ major: false, name, pages });
    }
  }
  const firstBottom = 672.5;
  const lastBottomMax = 822;
  const pitch = rows.length > 1 ? Math.min(37.4, (lastBottomMax - firstBottom) / (rows.length - 1)) : 37.4;
  const rowScale = Math.min(1, pitch / 26);
  const rangeRight = 620.5;
  rows.forEach((row, i) => {
    const namePt = 18.1 * rowScale;
    const rangePt = 16.3 * rowScale;
    const y = base(firstBottom + pitch * i, namePt);
    const nameX = row.major ? 107 : 141;
    const nameTex = row.major
      ? `${font(namePt)}\\bfseries ○ ${esc(row.name)}`
      : `${font(namePt)}${esc(row.name)}`;
    out.push(`\\node[anchor=base west,text=black!80] (mockCoverRowName${i}) at ${at(nameX, y)} {\\YggWithUnifiedDigits{${nameTex}}};`);
    if (row.pages) {
      out.push(`\\node[anchor=base east,text=black!80] (mockCoverRowPages${i}) at ${at(rangeRight, y)} {\\YggWithUnifiedDigits{${font(rangePt)}${esc(row.pages)}}};`);
      out.push(`\\draw[${lw(0.8)},draw=black!44,dash pattern=on ${n(0.8 * fs)}pt off ${n(1.6 * fs)}pt] `
        + `([shift={(${n(5 * fs)}pt,${n(2 * fs)}pt)}]mockCoverRowName${i}.base east) -- `
        + `([shift={(-${n(5 * fs)}pt,${n(2 * fs)}pt)}]mockCoverRowPages${i}.base west);`);
    }
  });

  // 표지 넘김 경고 · 기관명
  out.push(`\\filldraw[${lw(0.8)},draw=black!36,fill=black!7] ${at(boxL, 864)} rectangle ${at(boxR, 913)};`);
  out.push(`\\node[anchor=center,text=black!87] at ${at(363.5, 888.5)} {${font(15.83)}\\bfseries ※ 시험이 시작되기 전까지 표지를 넘기지 마시오.};`);
  out.push(`\\node[anchor=base] at ${at(363, base(965.5, 31.4))} {${fit(560, `${font(31.4)}\\bfseries ${esc(organization)}`)}};`);

  out.push('\\end{tikzpicture}');
  out.push('\\clearpage');
  if (includeCoverBlankPage) {
    out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
    out.push('\\thispagestyle{empty}');
    out.push('\\null');
    out.push('\\clearpage');
  }
  out.push('\\global\\quickanswerpagefalse');
  out.push('\\setcounter{page}{1}');
  out.push('\\endgroup');
  return out.join('\n');
}

const GYEONGSIN_WEEKDAYS = [
  '일요일',
  '월요일',
  '화요일',
  '수요일',
  '목요일',
  '금요일',
  '토요일',
];

function resolveGyeongsinExamMeta({
  coverPageTexts = {},
  titlePageTopText = '',
  subjectTitle = '',
  questions = [],
  problemPageCount = 1,
  schoolName = '',
} = {}) {
  const rawSrc = coverPageTexts && typeof coverPageTexts === 'object' ? coverPageTexts : {};
  // 예전 미리보기 창이 빈 값을 "null" 문자열로 저장한 설정이 남아 있을 수 있다.
  const src = Object.fromEntries(Object.entries(rawSrc).map(([key, value]) => {
    const trimmed = typeof value === 'string' ? value.trim() : value;
    return [key, trimmed === 'null' || trimmed === 'undefined' ? '' : value];
  }));
  const kstNow = new Date(Date.now() + 9 * 60 * 60 * 1000);
  const rawDate = String(src.examDate || '').trim()
    || `${kstNow.getUTCFullYear()}.${kstNow.getUTCMonth() + 1}.${kstNow.getUTCDate()}`;
  let coverDateBoxText = rawDate;
  let headerDateText = `실시일자 : ${rawDate} 2 교시`;
  const dateMatch = rawDate.match(/(\d{4})\s*[.\-/년]\s*(\d{1,2})\s*[.\-/월]\s*(\d{1,2})/);
  if (dateMatch) {
    const y = Number.parseInt(dateMatch[1], 10);
    const m = Number.parseInt(dateMatch[2], 10);
    const d = Number.parseInt(dateMatch[3], 10);
    const explicitWeekdayMatch = rawDate.match(/(일|월|화|수|목|금|토)요일/);
    const weekday = explicitWeekdayMatch
      ? `${explicitWeekdayMatch[1]}요일`
      : GYEONGSIN_WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()] || '월요일';
    const mm = String(m).padStart(2, '0');
    const dd = String(d).padStart(2, '0');
    coverDateBoxText = `${y}.${mm}.${dd}.(${weekday})`;
    headerDateText = `실시일자 : ${y}년 ${m}월 ${d}일 ${weekday} 2 교시`;
  }

  const rawTopText = String(titlePageTopText || '').trim();
  const isDefaultCsatTopText =
    !rawTopText || rawTopText === '2026학년도 대학수학능력시험 문제지';
  const coverExamTitle =
    String(src.coverExamTitle || '').trim()
    || (!isDefaultCsatTopText ? rawTopText : '')
    || '2026학년도 3학년 2학기 기말시험';

  const rawHeaderTitle = String(src.headerExamTitle || '').trim();
  let headerExamTitle = rawHeaderTitle;
  if (!headerExamTitle) {
    const gradeSemMatch = coverExamTitle.match(/(\d+)\s*학년\s*(\d+)\s*학기\s*(.+)$/);
    if (gradeSemMatch) {
      headerExamTitle = `제 ${gradeSemMatch[1]} 학년 ${gradeSemMatch[2]} 학기 ${gradeSemMatch[3].trim()}`;
    } else {
      headerExamTitle = '제 3 학년 2 학기 기말시험';
    }
  }

  const rawSubject = String(src.subjectName || '').trim();
  const cleanSubjectTitle = String(subjectTitle || '').trim().replace(/\s*영역$/, '');
  const subjectName = rawSubject || cleanSubjectTitle || '수학';
  const subjectChars = Array.from(subjectName).map((ch) => escapeLatexText(ch));
  const coverSubjectDisplayTex = subjectChars.length === 2
    ? `(\\hspace{0.9em}${subjectChars[0]}\\hspace{1.4em}${subjectChars[1]}\\hspace{0.9em})`
    : `(\\hspace{0.7em}${escapeLatexText(subjectName)}\\hspace{0.7em})`;

  const qList = Array.isArray(questions) ? questions : [];
  let autoEssayCount = 0;
  let autoSubjectiveCount = 0;
  let autoObjectiveCountRaw = 0;
  let autoObjectiveScoreSum = 0;
  let autoEssayScoreSum = 0;
  const objectiveScoreCounts = new Map();
  for (const q of qList) {
    const qMode = String(
      q?.mode || q?.questionMode || q?.export_mode || q?.exportMode || '',
    ).trim().toLowerCase();
    const qMeta = q?.meta && typeof q.meta === 'object' ? q.meta : {};
    let qScore = Number(qMeta.score_point ?? qMeta.scorePoint ?? q?.score ?? q?.default_score ?? q?.points ?? 0) || 0;
    if (qScore <= 0 && Array.isArray(qMeta.score_parts)) {
      qScore = qMeta.score_parts.reduce((acc, p) => acc + (Number(p?.value ?? p?.score ?? 0) || 0), 0);
    }
    if (qMode === 'essay') {
      autoEssayCount += 1;
      autoEssayScoreSum += qScore;
    } else if (qMode === 'subjective') {
      autoSubjectiveCount += 1;
      autoEssayScoreSum += qScore;
    } else {
      autoObjectiveCountRaw += 1;
      autoObjectiveScoreSum += qScore;
      if (qScore > 0) {
        const roundedScore = Math.round(qScore * 10) / 10;
        objectiveScoreCounts.set(roundedScore, (objectiveScoreCounts.get(roundedScore) || 0) + 1);
      }
    }
  }
  const autoObjectiveCount = Math.max(0, qList.length - autoEssayCount);
  const autoTotalPages = Math.max(1, Number(problemPageCount) || 1);

  const objectiveCountText = String(src.objectiveCount ?? '').trim() || String(autoObjectiveCount);
  const neunginObjectiveCountText = String(src.objectiveCount ?? '').trim() || String(autoObjectiveCountRaw);
  const subjectiveCountText = String(src.subjectiveCount ?? '').trim() || String(autoSubjectiveCount);
  const essayCountText = String(src.essayCount ?? '').trim() || String(autoEssayCount);
  const daeryunEssayCountText = String(src.essayCount ?? '').trim() || String(autoSubjectiveCount + autoEssayCount);
  const totalPageCountText = String(src.totalPageCount ?? '').trim() || String(autoTotalPages);
  const parsedTotalPages = Math.max(1, Number.parseInt(totalPageCountText, 10) || autoTotalPages);
  const totalSheetCountText = String(Math.ceil(parsedTotalPages / 2));
  const parsedTotalQ =
    (Number.parseInt(neunginObjectiveCountText, 10) || 0)
    + (Number.parseInt(subjectiveCountText, 10) || 0)
    + (Number.parseInt(essayCountText, 10) || 0);
  const totalQuestionCountText = String(parsedTotalQ > 0 ? parsedTotalQ : qList.length);
  const periodLabel = String(src.periodLabel || '').trim() || '제 1교시';
  const daeryunPeriodLabel = String(src.periodLabel || '').trim() || '제 2 교시';
  const subjectCode = String(src.subjectCode || '').trim() || '05';
  const daeryunSubjectCode = String(src.subjectCode || '').trim() || '04';
  const sheetTypeLabel = String(src.sheetTypeLabel || src.sheetType || '').trim() || '답안지 D형';
  let neunginDateBoxText = rawDate;
  let daeryunDateText = rawDate;
  if (dateMatch) {
    const y = Number.parseInt(dateMatch[1], 10);
    const m = Number.parseInt(dateMatch[2], 10);
    const d = Number.parseInt(dateMatch[3], 10);
    const explicitWeekdayMatch = rawDate.match(/(일|월|화|수|목|금|토)요일/);
    const weekday = explicitWeekdayMatch
      ? `${explicitWeekdayMatch[1]}요일`
      : GYEONGSIN_WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()] || '월요일';
    neunginDateBoxText = `${y}년 ${m}월 ${d}일`;
    daeryunDateText = `${m}월 ${d}일 ${weekday}`;
  }

  const gradeMatch = (rawHeaderTitle + ' ' + coverExamTitle + ' ' + headerExamTitle).match(/(\d)\s*학년(?!도)/);
  const gradeLabel = gradeMatch ? `${gradeMatch[1]}학년` : '3학년';
  const fullSchoolName = String(schoolName || '').replace(/\s+/g, '') || '경신중학교';
  const shortSchoolName = fullSchoolName
    .replace(/여자중학교$/, '여중')
    .replace(/여자고등학교$/, '여고')
    .replace(/중학교$/, '중')
    .replace(/고등학교$/, '고');
  const footerLabel = String(src.footerLabel || '').trim() || `${shortSchoolName} ${subjectName} ${gradeLabel}`;
  const daeryunFooterRight = String(src.footerLabel || '').trim() || `${fullSchoolName} ${gradeLabel} ${subjectName}`;
  const rawDaeryunTitleCandidate =
    (String(src.headerExamTitle || '').trim().includes('학년도')
      ? String(src.headerExamTitle || '').trim()
      : String(src.coverExamTitle || src.headerExamTitle || '').trim())
    || coverExamTitle;
  let daeryunHeaderTitle = rawDaeryunTitleCandidate.replace(/^제\s*(?=\d\s*학년)/, '').trim();
  const swappedDaeryun = daeryunHeaderTitle.match(/^(.*?)(\d\s*학년)\s+(\d\s*학기\s*\S+)(.*)$/);
  if (swappedDaeryun) {
    daeryunHeaderTitle = `${swappedDaeryun[1]}${swappedDaeryun[3].trim()} ${swappedDaeryun[2].replace(/\s+/g, '')}${swappedDaeryun[4]}`.trim();
  }
  if (!/문제지$/.test(daeryunHeaderTitle)) {
    daeryunHeaderTitle = `${daeryunHeaderTitle} 문제지`;
  }
  const daeryunFooterLeft = daeryunHeaderTitle
    .replace(/\s*문제지$/, '')
    .replace(/\s*\d\s*학년(?!도)/, '')
    .replace(/\s+/g, ' ')
    .trim() || '2026학년도 2학기 중간시험';
  const dongdoTotalCountNum =
    (Number.parseInt(neunginObjectiveCountText, 10) || 0)
    + (Number.parseInt(daeryunEssayCountText, 10) || 0);
  const dongdoTotalCountText = String(dongdoTotalCountNum > 0 ? dongdoTotalCountNum : qList.length);
  const formatDongdoScore = (raw, fallbackNum) => {
    const s = String(raw ?? '').trim();
    if (!s) return `${fallbackNum}점`;
    return s.endsWith('점') ? s : `${s}점`;
  };
  const useAutoScoreSum = Math.round(autoObjectiveScoreSum + autoEssayScoreSum) === 100;
  const defaultObjScore = useAutoScoreSum ? Math.round(autoObjectiveScoreSum) : 80;
  const defaultEssScore = useAutoScoreSum ? Math.round(autoEssayScoreSum) : 20;
  const dongdoObjectiveScoreText = formatDongdoScore(src.objectiveScore, defaultObjScore);
  const dongdoEssayScoreText = formatDongdoScore(src.essayScore, defaultEssScore);
  const parsedObjScore = Number.parseFloat(dongdoObjectiveScoreText.replace(/[^0-9.]/g, '')) || defaultObjScore;
  const parsedEssScore = Number.parseFloat(dongdoEssayScoreText.replace(/[^0-9.]/g, '')) || defaultEssScore;
  const dongdoTotalScoreText = formatDongdoScore(src.totalScore, Math.round(parsedObjScore + parsedEssScore));
  const dongdoFooterLeft = String(src.footerLabel || '').trim() || `(${shortSchoolName}) ${gradeLabel} ${subjectName}`;
  const rawDongdoTitle = String(src.headerExamTitle || '').trim().includes('학년도')
    ? String(src.headerExamTitle || '').trim()
    : String(src.coverExamTitle || '').trim();
  let dongdoHeaderTitle = '';
  if (rawDongdoTitle && rawDongdoTitle.includes('과 ')) {
    dongdoHeaderTitle = rawDongdoTitle;
  } else {
    const yearMatch = (rawDongdoTitle || coverExamTitle).match(/(\d{4})\s*학년도/);
    const yStr = yearMatch ? `${yearMatch[1]}학년도` : `${year}학년도`;
    const semExamMatch = (rawDongdoTitle || headerExamTitle || coverExamTitle).match(/([12])\s*학기\s*(\S+)/);
    const semStr = semExamMatch ? `${semExamMatch[1]}학기` : '2학기';
    const examKindRaw = semExamMatch ? semExamMatch[2].replace(/시험$/, '고사') : '기말고사';
    const gNum = gradeMatch ? gradeMatch[1] : '3';
    dongdoHeaderTitle = `${yStr} ${subjectName}과 제${gNum}학년 ${semStr} ${examKindRaw}`;
  }
  let soseonCoverExamTitle = String(src.coverExamTitle || '').trim() || coverExamTitle;
  const swappedSoseon = soseonCoverExamTitle.match(/^(.*?)(\d\s*학년)\s+(\d\s*학기)\s*(.*)$/);
  if (swappedSoseon) {
    soseonCoverExamTitle = `${swappedSoseon[1]}${swappedSoseon[3].replace(/\s+/g, '')} ${swappedSoseon[2].replace(/\s+/g, '')} ${swappedSoseon[4]}`.trim();
  }
  if (!/문제지$/.test(soseonCoverExamTitle)) {
    soseonCoverExamTitle = `${soseonCoverExamTitle} 문제지`;
  }
  const soseonHeaderExamTitle = headerExamTitle
    .replace(/^제\s*/, '')
    .replace(/(\d)\s*학년/g, '$1학년')
    .replace(/(\d)\s*학기/g, '$1학기')
    .replace(/\s+/g, ' ')
    .trim() || '3학년 2학기 기말시험';
  const rawSoseonPeriod = String(src.periodLabel || '').trim() || '3교시';
  const soseonPeriodShort = rawSoseonPeriod.replace(/^제\s*/, '').replace(/\s+/g, '');
  const soseonHeaderDatePeriod = `${neunginDateBoxText} ${soseonPeriodShort}`;
  const soseonFooterBase = String(src.footerLabel || '').trim() || `${gradeLabel} ${subjectName} 교과`;
  const oseongPeriodLabel = String(src.periodLabel || '').trim() || '제 1 교시';
  const oseongCoverExamTitle = (String(src.coverExamTitle || '').trim() || coverExamTitle)
    .replace(/\s*\d\s*학년(?!도)/g, '')
    .replace(/\s*문제지$/, '')
    .replace(/\s+/g, ' ')
    .trim() || '2026학년도 2학기 기말시험';
  const oseongCoverSubjectLine = `${gradeLabel} ${subjectName}(${daeryunSubjectCode})`;
  let oseongHeaderExamTitle = String(src.headerExamTitle || '').trim();
  if (!oseongHeaderExamTitle || !oseongHeaderExamTitle.includes('중학교')) {
    const yearMatch = oseongCoverExamTitle.match(/(\d{4})\s*학년도/);
    const yStr = yearMatch ? `${yearMatch[1]}학년도` : `${year}학년도`;
    const restExam = oseongCoverExamTitle.replace(/^\d{4}\s*학년도\s*/, '').trim() || '2학기 기말시험';
    oseongHeaderExamTitle = `${yStr} ${fullSchoolName} ${restExam} 문제지`;
  } else if (!/문제지$/.test(oseongHeaderExamTitle)) {
    oseongHeaderExamTitle = `${oseongHeaderExamTitle} 문제지`;
  }
  const gradeNumStr = gradeMatch ? gradeMatch[1] : '3';
  const oseongHeaderSubject = `중${gradeNumStr} ${subjectName}`;
  const oseongFooterBase = String(src.footerLabel || '').trim() || `중${gradeNumStr}-${subjectName}`;
  let oseongObjectiveBreakdownTex = '';
  const customObjBreakdown = String(src.objectiveBreakdown || src.objectiveScore || '').trim();
  if (customObjBreakdown && customObjBreakdown.includes('문항')) {
    oseongObjectiveBreakdownTex = customObjBreakdown
      .split(/\s*[/\n]\s*/)
      .filter(Boolean)
      .map((line) => escapeLatexText(line).replace(/(\d+점)\s*[xX×]\s*(\d+문항)/g, '$1$\\times$$2'))
      .join('\\\\');
  } else if (objectiveScoreCounts.size > 0) {
    const sortedScores = [...objectiveScoreCounts.keys()].sort((a, b) => a - b);
    oseongObjectiveBreakdownTex = sortedScores
      .map((sc) => {
        const cnt = objectiveScoreCounts.get(sc);
        const sumVal = Math.round(sc * cnt * 10) / 10;
        const padTex = sumVal < 10 ? '\\phantom{0}' : '';
        return `${escapeLatexText(String(sc))}점$\\times$${escapeLatexText(String(cnt))}문항=${padTex}${escapeLatexText(String(sumVal))}점`;
      })
      .join('\\\\');
  } else {
    oseongObjectiveBreakdownTex = '3점$\\times$3문항=\\phantom{0}9점\\\\4점$\\times$9문항=36점\\\\5점$\\times$4문항=20점';
  }
  const oseongEssayScoreDefault = autoEssayScoreSum > 0 ? Math.round(autoEssayScoreSum) : 35;
  const oseongEssayScoreText = formatDongdoScore(src.essayScore, oseongEssayScoreDefault);
  const jeonghwaCoverExamTitle = (String(src.coverExamTitle || '').trim() || coverExamTitle)
    .replace(/\s*문제지$/, '')
    .replace(/\s+/g, ' ')
    .trim() || '2026학년도 2학년 2학기 중간시험';
  const rawJeonghwaPeriod = String(src.periodLabel || '').trim() || '1교시';
  const jeonghwaPeriodShort = rawJeonghwaPeriod.replace(/^제\s*/, '').replace(/\s+/g, '');
  let jeonghwaMonthDay = '9월 23일';
  if (dateMatch) {
    const m = Number.parseInt(dateMatch[2], 10);
    const d = Number.parseInt(dateMatch[3], 10);
    jeonghwaMonthDay = `${m}월  ${d}일`;
  }
  const jeonghwaCoverDatePeriod = `${jeonghwaMonthDay}  ${jeonghwaPeriodShort}  시행`;
  const jeonghwaObjScoreDefault = autoObjectiveScoreSum > 0 ? Math.round(autoObjectiveScoreSum) : 40;
  const jeonghwaEssScoreDefault = autoEssayScoreSum > 0 ? Math.round(autoEssayScoreSum) : 60;
  const jeonghwaObjectiveScoreNum = String(src.objectiveScore ?? '').trim().replace(/점$/, '') || String(jeonghwaObjScoreDefault);
  const jeonghwaEssayScoreNum = String(src.essayScore ?? '').trim().replace(/점$/, '') || String(jeonghwaEssScoreDefault);
  const jeonghwaFooterBase = String(src.footerLabel || '').trim() || `${fullSchoolName} ${gradeLabel} ${subjectName}`;
  const hwanggeumYearMatch = coverExamTitle.match(/(\d{4})\s*학년도/);
  const hwanggeumYearNum = hwanggeumYearMatch ? hwanggeumYearMatch[1] : String(year);
  const hwanggeumSemMatch = coverExamTitle.match(/([12])\s*학기/);
  const hwanggeumSemNum = hwanggeumSemMatch ? hwanggeumSemMatch[1] : '1';
  const hwanggeumKindMatch = coverExamTitle.match(/(중간|기말)/);
  const hwanggeumKindStr = hwanggeumKindMatch ? hwanggeumKindMatch[1] : '기말';
  const hwanggeumGradeNum = gradeMatch ? gradeMatch[1] : '3';
  const hwanggeumMonthNum = dateMatch ? String(Number.parseInt(dateMatch[2], 10)) : '6';
  const hwanggeumDayNum = dateMatch ? String(Number.parseInt(dateMatch[3], 10)) : '30';
  const hwanggeumPeriodMatch = String(src.periodLabel || '1교시').match(/(\d+)/);
  const hwanggeumPeriodNum = hwanggeumPeriodMatch ? hwanggeumPeriodMatch[1] : '1';
  const hwanggeumObjScoreDefault = autoObjectiveScoreSum > 0 ? Math.round(autoObjectiveScoreSum) : 65;
  const hwanggeumEssScoreDefault = autoEssayScoreSum > 0 ? Math.round(autoEssayScoreSum) : 35;
  const hwanggeumObjectiveScoreText = formatDongdoScore(src.objectiveScore, hwanggeumObjScoreDefault);
  const hwanggeumEssayScoreText = formatDongdoScore(src.essayScore, hwanggeumEssScoreDefault);
  const hwanggeumFooterRight = String(src.footerLabel || '').trim() || `${gradeLabel} ${subjectName}과 ${fullSchoolName}`;
  const parsedPageStart = Number.parseInt(String(src.pageStartNumber ?? '').trim(), 10);
  const pageStartNumber = Number.isFinite(parsedPageStart) && parsedPageStart >= 1
    ? parsedPageStart
    : 1;

  return {
    coverDateBoxText,
    neunginDateBoxText,
    daeryunDateText,
    headerDateText,
    coverExamTitle,
    headerExamTitle,
    daeryunHeaderTitle,
    daeryunFooterLeft,
    daeryunFooterRight,
    dongdoHeaderTitle,
    dongdoFooterLeft,
    dongdoTotalCountText,
    dongdoObjectiveScoreText,
    dongdoEssayScoreText,
    dongdoTotalScoreText,
    soseonCoverExamTitle,
    soseonHeaderExamTitle,
    soseonHeaderDatePeriod,
    soseonFooterBase,
    oseongPeriodLabel,
    oseongCoverExamTitle,
    oseongCoverSubjectLine,
    oseongHeaderExamTitle,
    oseongHeaderSubject,
    oseongFooterBase,
    oseongObjectiveBreakdownTex,
    oseongEssayScoreText,
    jeonghwaCoverExamTitle,
    jeonghwaCoverDatePeriod,
    jeonghwaObjectiveScoreNum,
    jeonghwaEssayScoreNum,
    jeonghwaFooterBase,
    hwanggeumYearNum,
    hwanggeumSemNum,
    hwanggeumKindStr,
    hwanggeumGradeNum,
    hwanggeumMonthNum,
    hwanggeumDayNum,
    hwanggeumPeriodNum,
    hwanggeumObjectiveScoreText,
    hwanggeumEssayScoreText,
    hwanggeumFooterRight,
    subjectName,
    coverSubjectDisplayTex,
    objectiveCountText,
    neunginObjectiveCountText,
    subjectiveCountText,
    essayCountText,
    daeryunEssayCountText,
    totalQuestionCountText,
    totalPageCountText,
    totalSheetCountText,
    periodLabel,
    daeryunPeriodLabel,
    subjectCode,
    daeryunSubjectCode,
    sheetTypeLabel,
    gradeLabel,
    footerLabel,
    pageStartNumber,
    fullSchoolName,
  };
}

const GYEONGSIN_PAPER_HEIGHT_PT = { A4: 841.89, B4: 1000.63, A3: 1190.55, '8절': 1105.51 };
const GYEONGSIN_COVER_REF_HEIGHT_PT = 1031.81;

// 원본 스캔(26 경신중 기출 1쪽)을 세로 1031.81pt 로 놓고 잰 위치.
// 모든 용지가 같은 세로:가로 비율이므로 실제 용지 높이 비율로 일괄 축척한다.
function renderGyeongsinCoverPageLatex(
  gyeongsinMeta,
  { gyeongsinLogoPath = '', schoolName = '', paper = 'B4', includeCoverBlankPage = true } = {},
) {
  const meta = gyeongsinMeta || resolveGyeongsinExamMeta();
  const paperKey = String(paper || 'B4').toUpperCase();
  const scale = (GYEONGSIN_PAPER_HEIGHT_PT[paperKey] || GYEONGSIN_PAPER_HEIGHT_PT.B4)
    / GYEONGSIN_COVER_REF_HEIGHT_PT;
  const pt = (v) => `${(v * scale).toFixed(2)}pt`;
  const at = (dx, y) => `([xshift=${pt(dx)},yshift=-${pt(y)}]current page.north)`;
  const font = (size, lead = size * 1.2) => `\\fontsize{${pt(size)}}{${pt(lead)}}\\selectfont`;

  const boxHalf = 280.75;
  const boxL = -boxHalf;
  const boxR = boxHalf;
  const textL = boxL + 17;
  const grayL = boxL + 8;
  const grayR = boxR - 8;
  const grayTextL = grayL + 12.4;
  const grayTextW = (grayR - grayL) - 12.4 - 5;
  const tableL = boxL + 17.3;
  const tableR = boxR - 17.3;
  const tableW = tableR - tableL;
  const logoH = 36;
  const logoW = 89;

  const logoPathTex = gyeongsinLogoPath ? String(gyeongsinLogoPath).replace(/\\/g, '/') : '';
  const esc = (v) => escapeLatexText(String(v ?? ''));
  const grayPara = (label, body, hang = 1.25) =>
    `\\hangindent=${hang}em\\hangafter=1\\noindent ${label}\\ ${body}\\par`;

  const out = [];
  out.push('\\begingroup');
  out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
  out.push('\\thispagestyle{empty}');
  out.push('\\setstretch{1}\\setlength{\\parskip}{0pt}');
  out.push('\\noindent\\null');
  out.push('\\begin{tikzpicture}[remember picture,overlay,every node/.style={inner sep=0pt,outer sep=0pt,font=\\gyeongsinGothic}]');

  // 상단 날짜·교시 상자
  out.push(`\\draw[line width=${pt(1)},rounded corners=${pt(13)}] ${at(boxL, 72.5)} rectangle ${at(boxL + 154, 108.6)};`);
  out.push(`\\node[anchor=center] at ${at(boxL + 77, 90.55)} {${font(14.5)}${esc(meta.coverDateBoxText)}};`);
  out.push(`\\draw[line width=${pt(1)},rounded corners=${pt(9)}] ${at(boxR - 117, 72.5)} rectangle ${at(boxR, 108.6)};`);
  out.push(`\\node[anchor=center] at ${at(boxR - 58.5, 90.55)} {${font(14.5)}제\\hspace{${pt(10)}}2\\hspace{${pt(10)}}교시};`);

  // 제목부
  out.push(`\\node[anchor=center] at ${at(0, 155.6)} {${font(36)}\\bfseries [문제지\\hspace{0.35em}표지]};`);
  out.push(`\\node[anchor=center] at ${at(0, 213.8)} {${font(25)}${esc(meta.coverExamTitle)}};`);
  out.push(`\\node[anchor=center] at ${at(0, 256.7)} {${font(28)}\\bfseries (\\hspace{${pt(17)}}${esc(meta.subjectName)}\\hspace{${pt(17)}})};`);

  // 바깥 안내 상자
  out.push(`\\draw[line width=${pt(1)}] ${at(boxL, 281)} rectangle ${at(boxR, 918.2)};`);

  // 1. 문제지 구성
  out.push(`\\node[anchor=west] at ${at(textL, 296)} {${font(16)}1. 이 문제지는 다음과 같이 구성되어 있습니다.};`);
  out.push(`\\fill[black!15] ${at(tableL, 313.5)} rectangle ${at(tableR, 336.1)};`);
  out.push(`\\draw[line width=${pt(0.8)}] ${at(tableL, 313.5)} rectangle ${at(tableR, 359.9)};`);
  out.push(`\\draw[line width=${pt(0.8)}] ${at(tableL, 336.1)} -- ${at(tableR, 336.1)};`);
  out.push(`\\draw[line width=${pt(0.8)}] ${at(tableL + tableW / 3, 313.5)} -- ${at(tableL + tableW / 3, 359.9)};`);
  out.push(`\\draw[line width=${pt(0.8)}] ${at(tableL + (2 * tableW) / 3, 313.5)} -- ${at(tableL + (2 * tableW) / 3, 359.9)};`);
  const colCenters = [tableL + tableW / 6, tableL + tableW / 2, tableL + (5 * tableW) / 6];
  const heads = ['선택형 문항 수', '서술형 문항 수', '전체 문제지 면 수'];
  const values = [
    `(\\hspace{1.8em}${esc(meta.objectiveCountText)}\\hspace{1.8em}) 문항`,
    `(\\hspace{1.8em}${esc(meta.essayCountText)}\\hspace{1.8em}) 문항`,
    `(\\hspace{1.8em}${esc(meta.totalPageCountText)}\\hspace{1.8em}) 쪽`,
  ];
  colCenters.forEach((cx, i) => {
    out.push(`\\node[anchor=center] at ${at(cx, 324.8)} {${font(13)}${heads[i]}};`);
    out.push(`\\node[anchor=center] at ${at(cx, 348)} {${font(13)}${values[i]}};`);
  });
  out.push(`\\node[anchor=west] at ${at(boxL + 19, 376.7)} {${font(13)}※ 문항에 따라 배점이 다르니, 각 물음의 끝에 표시된 배점을 참고하시오.};`);

  // 2. 답안지 표기 유의사항
  out.push(`\\node[anchor=west] at ${at(textL, 412)} {${font(16)}2. 답안지 표기(기입) 유의사항};`);
  // 줄바꿈 위치는 원본 스캔과 같게 고정한다.
  out.push(`\\filldraw[fill=black!18,draw=black,line width=${pt(0.8)}] ${at(grayL, 427.8)} rectangle ${at(grayR, 607.1)};`);
  out.push(`\\node[anchor=west,text width=${pt(grayTextW)},align=justify] at ${at(grayTextL, 517.45)} {${font(12.6, 24)}\\setlength{\\parskip}{0pt}%`);
  out.push(grayPara('가.', '선택형 문항은 컴퓨터용 수성 사인펜을 사용하여 답란을 마킹 할 것.'));
  out.push(grayPara('나.', '서술형 또는 단답형 문항은 \\uline{검은색 볼펜}이나 \\uline{연필}로 답란에 알아볼 수 있도록 작성해야\\linebreak 하며, 문항번호와 서술형 또는 단답형 답안이 서로 반드시 일치해야 함.'));
  out.push(grayPara('다.', '시험 종료가 임박해서 답안지 교체를 하게 된다면 시험 종료령 이후에는 답안 작성을 완\\linebreak{}료할 수 없으니 유의해야 함.'));
  out.push(grayPara('라.', '답란은 잘못 표기하여 수정테이프를 사용한 경우 잘못 마킹한 부분을 모두 정확히 제거\\linebreak{}해야 함.'));
  out.push('};');

  // 3. 부정행위 및 화장실 이용 유의사항
  out.push(`\\node[anchor=west] at ${at(textL, 627.5)} {${font(16)}3. 주의해야 할 부정행위 유형 및 화장실 이용 시 유의사항};`);
  out.push(`\\filldraw[fill=black!18,draw=black,line width=${pt(0.8)}] ${at(grayL, 643.1)} rectangle ${at(grayR, 871.1)};`);
  out.push(`\\node[anchor=west,text width=${pt(grayTextW)},align=justify] at ${at(grayTextL, 757.1)} {${font(12.6, 24)}\\setlength{\\parskip}{0pt}%`);
  out.push(grayPara('가.', '쉬는 시간을 포함한 모든 시험 시간 중에 고사실 반입 금지 물품을 소지하거나 지정된\\linebreak 장소 외 별도의 장소에 보관한 경우'));
  out.push(`{${font(12.2, 24)}\\spaceskip=0.28em plus 0.4em\\setbox0\\hbox{※ 고사실 반입 금지 물품 :\\ }\\hangindent=\\dimexpr1.25em+\\wd0\\relax\\hangafter=1\\noindent\\hspace*{1.25em}\\unhcopy0 휴대전화, 스마트기기(스마트워치 포함), 블루투스 이어폰 등등 모든\\linebreak 전자기기\\par}`);
  out.push(grayPara('나.', '시작종이 울리기 전에 문제지 표지를 넘기거나 종료령 이후 답안지를 작성하는 행위'));
  out.push(grayPara('다.', '시작종이 울리기 전에 시험과 관련된 내용을 책상, 시험지 표지등에 표기하는 행위'));
  out.push(grayPara('라.', '시험 실시 중에는 \\uline{한 교실에서 한 명씩만} 화장실 이용'));
  out.push(grayPara('마.', '화장실을 이용할 때나, 화장실 이용 후 고사실로 복귀 할 때 다른 학생과 마주치더라도\\linebreak 어떠한 의사소통도 금지'));
  out.push('};');

  out.push(`\\node[anchor=west] at ${at(textL, 897.2)} {${font(20.5)}\\bfseries ※ 시작종이 울리기 전에 표지를 넘기면 부정행위입니다.};`);

  // 학교 로고 + 학교명 (로고가 없는 학교는 이름만 가운데에 둔다)
  const schoolChars = Array.from(String(schoolName || '경신중학교').replace(/\s+/g, ''));
  const schoolGap = schoolChars.length <= 5 ? 15 : (schoolChars.length === 6 ? 11 : 8);
  const schoolNameTex = schoolChars.map((ch) => esc(ch)).join(`\\hspace{${pt(schoolGap)}}`);
  const schoolLogoTex = logoPathTex
    ? `\\ensuremath{\\vcenter{\\hbox{\\includegraphics[height=${pt(logoH)},width=${pt(logoW)},keepaspectratio]{${logoPathTex}}}}}\\hspace{${pt(13.8)}}`
    : '';
  out.push(`\\node[anchor=center] at ${at(0, 944.8)} {${font(31)}\\bfseries ${schoolLogoTex}${schoolNameTex}};`);

  out.push('\\end{tikzpicture}');
  out.push('\\clearpage');
  if (includeCoverBlankPage) {
    // 단면 인쇄용 빈 뒷면
    out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
    out.push('\\thispagestyle{empty}');
    out.push('\\null');
    out.push('\\clearpage');
  }
  out.push('\\global\\quickanswerpagefalse');
  out.push('\\setcounter{page}{1}');
  out.push('\\endgroup');
  return out.join('\n');
}

function formatNeunginCoverExamTitleLatex(rawTitle, pt, font) {
  const esc = (v) => escapeLatexText(String(v ?? ''));
  let normalized = String(rawTitle || '').trim() || '2026학년도 2학기 3학년 중간시험 문제지';
  // "2026학년도 3학년 2학기 기말시험" 형태면 능인중 양식 순서("2026학년도 2학기 3학년 기말시험")로 맞춘다.
  const swapped = normalized.match(/^(.*?)(\d\s*학년)\s+(\d\s*학기)\s*(.*)$/);
  if (swapped) {
    normalized = `${swapped[1]}${swapped[3].replace(/\s+/g, '')} ${swapped[2].replace(/\s+/g, '')} ${swapped[4]}`.trim();
  }
  if (!/문제지$/.test(normalized)) {
    normalized = `${normalized} 문제지`;
  }
  const gm = normalized.match(/^(.*?)(\d\s*학년)(?!도)(.*)$/);
  if (!gm) return esc(normalized);
  const pre = esc(gm[1]);
  const grade = esc(gm[2].replace(/\s+/g, ''));
  const post = esc(gm[3]);
  const gradeBox = `\\tikz[baseline=(g.base)]\\node[draw=black,line width=${pt(0.9)},inner xsep=${pt(5)},inner ysep=${pt(3.2)}] (g) {${font(17)}\\bfseries ${grade}};`;
  return `${pre}${gradeBox}${post}`;
}

function renderNeunginCoverPageLatex(
  neunginMeta,
  { gyeongsinLogoPath = '', schoolName = '', paper = 'B4', includeCoverBlankPage = false } = {},
) {
  const meta = neunginMeta || resolveGyeongsinExamMeta({ schoolName: schoolName || '능인중학교' });
  const paperKey = String(paper || 'B4').toUpperCase();
  const scale = (GYEONGSIN_PAPER_HEIGHT_PT[paperKey] || GYEONGSIN_PAPER_HEIGHT_PT.B4)
    / GYEONGSIN_COVER_REF_HEIGHT_PT;
  const pt = (v) => `${(v * scale).toFixed(2)}pt`;
  // 상단 여백(인쇄 시 추가된 윗여백)을 20% 줄이기 위해 전체 기준 y 를 30pt 위로 당긴다.
  const yOff = 30;
  const at = (dx, y) => `([xshift=${pt(dx)},yshift=-${pt(y - yOff)}]current page.north)`;
  const font = (size, lead = size * 1.2) => `\\fontsize{${pt(size)}}{${pt(lead)}}\\selectfont`;

  const boxHalf = 315;
  const boxL = -boxHalf;
  const boxR = boxHalf;
  const boxW = boxR - boxL;
  const textL = boxL + 10;
  const textW = boxW - 20;
  const logoPathTex = gyeongsinLogoPath ? String(gyeongsinLogoPath).replace(/\\/g, '/') : '';
  const esc = (v) => escapeLatexText(String(v ?? ''));
  const circ = `{\\raisebox{0.08ex}{${font(9.5)}○}}`;
  const item = (body, hang = 1.25) =>
    `\\hangindent=${hang}em\\hangafter=1\\noindent\\makebox[${hang}em][l]{${circ}}${body}\\par`;
  const centerHead = (title) =>
    `{\\centering\\gyeongsinGothic${font(12.2, 16)}\\bfseries ${title}\\par}`;

  const out = [];
  out.push('\\begingroup');
  out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
  out.push('\\thispagestyle{empty}');
  out.push('\\setstretch{1}\\setlength{\\parskip}{0pt}');
  out.push('\\noindent\\null');
  out.push('\\begin{tikzpicture}[remember picture,overlay,every node/.style={inner sep=0pt,outer sep=0pt}]');

  // 상단 실시일자 · 교시 상자
  out.push(`\\draw[line width=${pt(0.8)}] ${at(boxL, 152)} rectangle ${at(boxL + 186, 182)};`);
  out.push(`\\node[anchor=center] at ${at(boxL + 93, 167)} {{\\YggWithUnifiedDigits{${font(14.5)}\\bfseries ${esc(meta.neunginDateBoxText)}}}};`);
  out.push(`\\draw[line width=${pt(0.8)}] ${at(boxR - 158, 152)} rectangle ${at(boxR, 182)};`);
  out.push(`\\node[anchor=center] at ${at(boxR - 79, 167)} {{\\YggWithUnifiedDigits{${font(14.5)}\\bfseries ${esc(meta.periodLabel)}}}};`);

  // 시험명 · 과목명 · 과목코드 상자 (이중 밑줄 제거 + 상단 박스와의 줄간격 확보)
  const titleTex = formatNeunginCoverExamTitleLatex(meta.coverExamTitle, pt, font);
  out.push(`\\node[anchor=center] at ${at(0, 211)} {{\\YggWithUnifiedDigits{${font(17)}\\bfseries ${titleTex}}}};`);

  const subjChars = Array.from(String(meta.subjectName || '수학').replace(/\s+/g, '')).map((c) => esc(c));
  const subjTex = subjChars.join(`\\hspace{${pt(14)}}`);
  out.push(`\\node[anchor=center] at ${at(0, 252)} {{\\gyeongsinGothic${font(34)}\\bfseries ${subjTex}}};`);

  out.push(`\\draw[line width=${pt(0.8)}] ${at(-83, 283)} rectangle ${at(83, 312)};`);
  out.push(`\\draw[line width=${pt(0.8)}] ${at(35, 283)} -- ${at(35, 312)};`);
  out.push(`\\node[anchor=center] at ${at(-24, 297.5)} {{\\YggWithUnifiedDigits{${font(14)}\\bfseries 과목\\hspace{0.35em}코드}}};`);
  out.push(`\\node[anchor=center] at ${at(59, 297.5)} {{\\YggWithUnifiedDigits{${font(15)}\\bfseries ${esc(meta.subjectCode)}}}};`);

  // 1) 상단 유의사항 + 문항수 표 상자 (상하 여백 균등 확보, 문항개수 표 아래 여백 확대, 박스 간 간격 확대)
  out.push(`\\draw[line width=${pt(0.8)}] ${at(boxL, 323)} rectangle ${at(boxR, 517.5)};`);
  const tL = -18;
  const tR = boxR - 22;
  const tY0 = 355;
  const tYMid = 373;
  const tY1 = 391;
  const tX1 = tL + 66;
  const tX2 = tX1 + 66;
  const tX3 = tX2 + 58;
  const tX4 = tX3 + 74;
  out.push(`\\draw[line width=${pt(0.65)}] ${at(tL, tY0)} rectangle ${at(tR, tY1)};`);
  out.push(`\\draw[line width=${pt(0.65)}] ${at(tX1, tY0)} -- ${at(tX1, tY1)};`);
  out.push(`\\draw[line width=${pt(0.65)}] ${at(tX2, tY0)} -- ${at(tX2, tY1)};`);
  out.push(`\\draw[line width=${pt(0.65)}] ${at(tX3, tY0)} -- ${at(tX3, tY1)};`);
  out.push(`\\draw[line width=${pt(0.65)}] ${at(tX4, tY0)} -- ${at(tX4, tY1)};`);
  out.push(`\\draw[line width=${pt(0.65)}] ${at(tX3, tYMid)} -- ${at(tR, tYMid)};`);
  out.push(`\\node[anchor=center] at ${at((tL + tX1) / 2, (tY0 + tY1) / 2)} {{\\YggWithUnifiedDigits{${font(11)}선택형}}};`);
  out.push(`\\node[anchor=center] at ${at((tX1 + tX2) / 2, (tY0 + tY1) / 2)} {{\\YggWithUnifiedDigits{${font(11)}${esc(meta.neunginObjectiveCountText)}\\hspace{0.25em}문항}}};`);
  out.push(`\\node[anchor=center] at ${at((tX2 + tX3) / 2, (tY0 + tY1) / 2)} {{\\YggWithUnifiedDigits{${font(11)}서답형}}};`);
  out.push(`\\node[anchor=center] at ${at((tX3 + tX4) / 2, (tY0 + tYMid) / 2)} {{\\YggWithUnifiedDigits{${font(10.6)}단답형}}};`);
  out.push(`\\node[anchor=center] at ${at((tX4 + tR) / 2, (tY0 + tYMid) / 2)} {{\\YggWithUnifiedDigits{${font(10.6)}${esc(meta.subjectiveCountText)}\\hspace{0.25em}문항}}};`);
  out.push(`\\node[anchor=center] at ${at((tX3 + tX4) / 2, (tYMid + tY1) / 2)} {{\\YggWithUnifiedDigits{${font(10.6)}서·논술형}}};`);
  out.push(`\\node[anchor=center] at ${at((tX4 + tR) / 2, (tYMid + tY1) / 2)} {{\\YggWithUnifiedDigits{${font(10.6)}${esc(meta.essayCountText)}\\hspace{0.25em}문항}}};`);

  // 첫 줄은 표 위쪽 전체 폭을 쓰고, 둘째 항목은 표 왼쪽 영역만 써서 표와 절대 겹치지 않는다.
  out.push(`\\node[anchor=north west,text width=${pt(textW)}] at ${at(textL, 333)} {{\\YggWithUnifiedDigits{${font(12.2, 18)}\\setlength{\\parskip}{0pt}%`);
  out.push(item('학년, 과목명, 과목 코드를 확인하고, 감독 선생님의 지시에 따라 문제지 매수와 인쇄 상태 등을 점검하시오.'));
  out.push('}}};');
  const leftOfTableW = tL - textL - 8;
  out.push(`\\node[anchor=north west,text width=${pt(leftOfTableW)}] at ${at(textL, 355)} {{\\YggWithUnifiedDigits{${font(12.2, 16.5)}\\setlength{\\parskip}{0pt}%`);
  out.push(`\\noindent\\makebox[1.25em][l]{${circ}}본 교과목은 {\\bfseries 총\\,${esc(meta.totalPageCountText)}면, 총\\,${esc(meta.totalQuestionCountText)}문항}이니 확인하시오.\\par`);
  out.push(`{\\centering ${font(11.2, 14.5)}(표지제외)\\par}`);
  out.push('}}};');
  out.push(`\\node[anchor=north west,text width=${pt(textW)}] at ${at(textL, 400)} {{\\YggWithUnifiedDigits{${font(12.2, 18.2)}\\setlength{\\parskip}{1.4pt}%`);
  out.push(item('인적 사항의 표기가 바르게 되었는지 반드시 확인하시오.'));
  out.push(item('지정된 필기구 (선택형: 컴퓨터용 수성싸인펜, 수정테이프) (서답형: 컴퓨터용 수성싸인펜, 연필(샤프), 볼펜,\\linebreak 수정테이프, 지우개)를 사용하시오.'));
  out.push(item('서답형 문항은 OMR카드의 서답형 답란에 답안을 작성하시오.'));
  out.push(item('문항에 따라 배점이 다를 수 있으니 각 물음 끝에 표시된 배점을 참고하시오.'));
  out.push(item('선택형 답안 수정 시 수정테이프를 사용하여 수정할 수 있고, 필요한 경우 답안지를 교체하시오.'));
  out.push('}}};');

  // 2) 【부정행위 유형】 + 【0점 처리 사례】 상자 (상하 여백 대칭, 하단 빈 공간 제거)
  out.push(`\\draw[line width=${pt(0.8)}] ${at(boxL, 526)} rectangle ${at(boxR, 823)};`);
  out.push(`\\node[anchor=north west,text width=${pt(textW)}] at ${at(textL, 536)} {{\\YggWithUnifiedDigits{${font(12.0, 17.6)}\\setlength{\\parskip}{0.8pt}%`);
  out.push(centerHead('【부정행위 유형】'));
  out.push('\\vspace{2pt}');
  out.push(item('다른 수험생의 답안지를 보거나 보여주는 행위'));
  out.push(item('다른 수험생과 손동작, 소리 등으로 서로 신호를 하는 행위'));
  out.push(item('부정한 휴대물을 보거나 무선기기 등을 이용하는 행위'));
  out.push(item('대리시험을 의뢰하거나 대리로 시험에 응시한 행위'));
  out.push(item('다른 수험생에게 답을 보여주기를 강요하거나 위협하는 행위'));
  out.push(item('시험 종료령이 울린 후에도 계속 답안지를 작성하는 행위'));
  out.push(item('감독관의 본인 확인 및 소지품 검색 요구에 따르지 않는 행위'));
  out.push(item('시험실 반입 금지 물품을 당일 고사 실시 이전에 제출하지 않고 소지하고 있는 행위'));
  out.push(item('시험시간 동안 휴대 금지 물품(책, 연습장, 메모지 등)을 책상 서랍 등 임의의 장소에 보관한 행위'));
  out.push(item('그 밖에 명시되지 않은 유형은 위원회의 심의를 거쳐 학교장이 결정한다.'));
  out.push('\\vspace{4.5pt}');
  out.push(centerHead('【0점 처리 사례】'));
  out.push('\\vspace{2pt}');
  out.push(item('부정행위자가 부정행위를 한 해당 고사의 해당 과목'));
  out.push(item('부정행위 협조자도 부정행위자와 동일하게 처리'));
  out.push(item('OMR카드의 고의 훼손(학업성적관리위원회의 심의를 거쳐 학교장이 결정)'));
  out.push('}}};');

  // 3) 【시험실 반입 금지 물품】 상자 (상하 여백 대칭 + 박스 간격 확대)
  out.push(`\\draw[line width=${pt(0.8)}] ${at(boxL, 832)} rectangle ${at(boxR, 916)};`);
  out.push(`\\node[anchor=north west,text width=${pt(textW)}] at ${at(textL, 842)} {{\\YggWithUnifiedDigits{${font(11.8, 16.5)}\\setlength{\\parskip}{1.5pt}%`);
  out.push(centerHead('【시험실 반입 금지 물품】'));
  out.push('\\vspace{2pt}');
  out.push('\\noindent 휴대전화, 스마트기기(스마트워치 등), 디지털 카메라, 전자사전, MP3 플레이어, 카메라펜, 전자계산기, 라디오,\\linebreak 휴대용 미디어 플레이어, 통신·결제기능(블루투스 등) 또는 전자식 화면표시기(LED, LCD 등)가 있는 시계,\\linebreak 전자담배, 통신(블루투스) 기능이 있는 이어폰 등 모든 전자기기\\par');
  out.push('}}};');

  // 4) 하단 회색 경고 배너
  out.push(`\\filldraw[fill=black!16,draw=black,line width=${pt(0.8)}] ${at(boxL, 925)} rectangle ${at(boxR, 957)};`);
  out.push(`\\node[anchor=center] at ${at(0, 941)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(16.8)}\\bfseries ※\\hspace{0.35em}본령이 울릴 때까지 표지를 넘기지 마시오.}}};`);

  // 5) 학교 로고 + 학교명 (가로형 로고도 폭 제한에 눌려 작아지지 않도록 width 를 넉넉히 두고 높이 기준으로 맞춘다)
  const schoolChars = Array.from(String(schoolName || '능인중학교').replace(/\s+/g, ''));
  const schoolGap = schoolChars.length <= 5 ? 16 : (schoolChars.length === 6 ? 11 : 8);
  const schoolNameTex = schoolChars.map((ch) => esc(ch)).join(`\\hspace{${pt(schoolGap)}}`);
  const schoolLogoTex = logoPathTex
    ? `\\ensuremath{\\vcenter{\\hbox{\\includegraphics[height=${pt(26.5)},width=${pt(95)},keepaspectratio]{${logoPathTex}}}}}\\hspace{${pt(12)}}`
    : '';
  out.push(`\\node[anchor=center] at ${at(0, 983)} {{\\gyeongsinGothic${font(28)}\\bfseries ${schoolLogoTex}\\ensuremath{\\vcenter{\\hbox{\\raisebox{0pt}[\\height][0pt]{${schoolNameTex}}}}}}};`);

  out.push('\\end{tikzpicture}');
  out.push('\\clearpage');
  if (includeCoverBlankPage) {
    // 단면 인쇄용 빈 뒷면
    out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
    out.push('\\thispagestyle{empty}');
    out.push('\\null');
    out.push('\\clearpage');
  }
  out.push('\\global\\quickanswerpagefalse');
  out.push('\\setcounter{page}{1}');
  out.push('\\endgroup');
  return out.join('\n');
}

function renderSoseonCoverPageLatex(
  soseonMeta,
  { gyeongsinLogoPath = '', schoolName = '', paper = 'B4', includeCoverBlankPage = false } = {},
) {
  const meta = soseonMeta || resolveGyeongsinExamMeta({ schoolName: schoolName || '소선여자중학교' });
  const paperKey = String(paper || 'B4').toUpperCase();
  const scale = (GYEONGSIN_PAPER_HEIGHT_PT[paperKey] || GYEONGSIN_PAPER_HEIGHT_PT.B4)
    / GYEONGSIN_COVER_REF_HEIGHT_PT;
  const pt = (v) => `${(v * scale).toFixed(2)}pt`;
  const at = (dx, y) => `([xshift=${pt(dx)},yshift=-${pt(y)}]current page.north)`;
  const font = (size, lead = size * 1.2) => `\\fontsize{${pt(size)}}{${pt(lead)}}\\selectfont`;

  const boxHalf = 338.5;
  const boxL = -boxHalf;
  const boxR = boxHalf;
  const infoHalf = 248.2;
  const infoL = -infoHalf;
  const infoR = infoHalf;
  const logoPathTex = gyeongsinLogoPath ? String(gyeongsinLogoPath).replace(/\\/g, '/') : '';
  const esc = (v) => escapeLatexText(String(v ?? ''));
  const triBullet = `\\tikz[baseline=${pt(-1)}]\\draw[line width=${pt(0.65)}] (0,0)--(0,${pt(8)})--(${pt(6.8)},${pt(4)})--cycle;\\hspace{${pt(6)}}`;
  const subjChars = Array.from(String(meta.subjectName || '수학').replace(/\s+/g, '')).map((c) => esc(c));
  const subjSpaced = subjChars.join(`\\hspace{${pt(18)}}`);

  const out = [];
  out.push('\\begingroup');
  out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
  out.push('\\thispagestyle{empty}');
  out.push('\\setstretch{1}\\setlength{\\parskip}{0pt}');
  out.push('\\noindent\\null');
  out.push('\\begin{tikzpicture}[remember picture,overlay,every node/.style={inner sep=0pt,outer sep=0pt}]');

  // 바깥 전체 테두리
  out.push(`\\draw[line width=${pt(0.95)}] ${at(boxL, 42)} rectangle ${at(boxR, 995)};`);

  // 상단 시험명 (밑줄 없음, 폰트 확대, 상단 여백 추가 후 요소 간 간격 축소) + 과목명
  out.push(`\\node[anchor=center] at ${at(0, 205)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(28.5)}\\bfseries ${esc(meta.soseonCoverExamTitle)}}}};`);

  out.push(`\\node[anchor=center] at ${at(0, 305)} {{\\gyeongsinGothic${font(46)}\\bfseries ${subjSpaced}}};`);

  // 중앙 학교 엠블럼
  if (logoPathTex) {
    out.push(`\\node[anchor=center] at ${at(0, 480)} {\\includegraphics[height=${pt(138)},width=${pt(155)},keepaspectratio]{${logoPathTex}}};`);
  }

  // 하단 안내 상자 (4줄 — 테두리 진하게, 상하 여백 및 줄간격 축소)
  out.push(`\\draw[line width=${pt(1.15)}] ${at(infoL, 636)} rectangle ${at(infoR, 776)};`);
  out.push(`\\node[anchor=west] at ${at(infoL + 16, 661)} {{\\YggWithUnifiedDigits{${font(15.5)}\\bfseries ${triBullet}문항수 : 선택형 ${esc(meta.neunginObjectiveCountText)}문항, 서술형 ${esc(meta.daeryunEssayCountText)}문항 계 ${esc(meta.dongdoTotalCountText)}문항}}};`);
  out.push(`\\node[anchor=west] at ${at(infoL + 16, 691)} {{\\YggWithUnifiedDigits{${font(15.5)}\\bfseries ${triBullet}문제지 면수 : ${esc(meta.totalPageCountText)}면 (표지면 제외)}}};`);
  out.push(`\\node[anchor=west] at ${at(infoL + 16, 721)} {{\\YggWithUnifiedDigits{${font(15.5)}\\bfseries ${triBullet}과목코드 : ${esc(meta.daeryunSubjectCode)}}}};`);
  out.push(`\\node[anchor=west] at ${at(infoL + 16, 751)} {{\\YggWithUnifiedDigits{${font(15.5)}\\bfseries ${triBullet}배점 : 각 문항에 표시}}};`);

  // 최하단 회색 배너 (좌우 테두리에서 띄움 + 조금 더 진한 배경색)
  out.push(`\\filldraw[fill=black!32,draw=black,line width=${pt(0.75)}] ${at(boxL + 13, 926)} rectangle ${at(boxR - 13, 972)};`);
  out.push(`\\node[anchor=center] at ${at(0, 949)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(18)}\\bfseries ※\\hspace{0.35em}시험이 시작되기 전까지 표지를 넘기지 마시오.}}};`);

  out.push('\\end{tikzpicture}');
  out.push('\\clearpage');
  if (includeCoverBlankPage) {
    // 단면 인쇄용 빈 뒷면
    out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
    out.push('\\thispagestyle{empty}');
    out.push('\\null');
    out.push('\\clearpage');
  }
  out.push('\\global\\quickanswerpagefalse');
  out.push('\\setcounter{page}{1}');
  out.push('\\endgroup');
  return out.join('\n');
}

function renderOseongCoverPageLatex(
  oseongMeta,
  { schoolName = '', paper = 'B4', includeCoverBlankPage = false } = {},
) {
  const meta = oseongMeta || resolveGyeongsinExamMeta({ schoolName: schoolName || '오성중학교' });
  const paperKey = String(paper || 'B4').toUpperCase();
  const scale = (GYEONGSIN_PAPER_HEIGHT_PT[paperKey] || GYEONGSIN_PAPER_HEIGHT_PT.B4)
    / GYEONGSIN_COVER_REF_HEIGHT_PT;
  const pt = (v) => `${(v * scale).toFixed(2)}pt`;
  const at = (dx, y) => `([xshift=${pt(dx)},yshift=-${pt(y)}]current page.north)`;
  const font = (size, lead = size * 1.2) => `\\fontsize{${pt(size)}}{${pt(lead)}}\\selectfont`;

  const boxHalf = 281.5;
  const boxL = -boxHalf;
  const boxR = boxHalf;
  const esc = (v) => escapeLatexText(String(v ?? ''));

  const misconductItemsTex = [
    esc('다른 학생의 답안지를 보거나 보여주는 행위'),
    esc('다른 학생에게 답을 알려주거나 알려주기를 강요·위협하는 행위'),
    esc('손동작, 소리 등으로 다른 학생과 신호를 주고받는 행위'),
    esc('휴대 금지 물품을 소지·사용하거나, 무선기기 등을 이용하는 행위'),
    `${esc('시험과 관련된 내용을 책상, 개인 소지품 등에 기록하거나, 책, 노트, 쪽지 등을')}\\linebreak ${esc('보거나 주고받는 행위')}`,
    esc('본령 전에 시험지(표지 포함)에 낙서, 메모를 하거나 문제를 푸는 행위'),
    esc('종료령 이후에도 답안을 작성하는 행위'),
    esc('시험과 관련한 감독관의 정당한 지시에 불응하는 행위'),
    `${esc('위에 명시한 유형 외에도 공정한 시험 진행을 방해한다고 판단되는 모든 의심')}\\linebreak \\mbox{${esc('행위는 부정행위 대상이 되어 학업성적관리위원회 심의를 거쳐 학교장이 판단함.')}}`,
  ];
  const misconductTex = misconductItemsTex
    .map((itemTex) => `\\setbox0=\\hbox{\\textbullet\\hspace{0.55em}}\\hangindent=\\wd0\\hangafter=1\\noindent\\copy0 ${itemTex}\\par`)
    .join(`\\vspace{${pt(4.2)}}`);
  const prohibitedTex = [
    esc('휴대전화, 스마트기기(스마트워치 등), 디지털카메라, 전자사전, MP3 플레이어,'),
    esc('카메라 펜, 전자계산기, 라디오, 휴대용 미디어 플레이어, 통신·결제 기능(블루투'),
    esc('스 등) 또는 전자식 화면표시기(LCD, LED 등)가 있는 전자시계, 전자담배, 통신'),
    esc('(블루투스) 기능이 있는 이어폰 등 모든 전자기기, 이 외에 시험의 공정성을 저해'),
    esc('한다고 판단되는 모든 물품'),
  ].join('\\linebreak ');

  const pillPath = (xL, yTop, width, height) => {
    const r = height / 2;
    const straightW = Math.max(0, width - height);
    return `${at(xL + r, yTop)} -- ++(${pt(straightW)},0pt) arc[start angle=90,end angle=-90,radius=${pt(r)}] -- ++(-${pt(straightW)},0pt) arc[start angle=-90,end angle=-270,radius=${pt(r)}] -- cycle`;
  };

  const out = [];
  out.push('\\begingroup');
  out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
  out.push('\\thispagestyle{empty}');
  out.push('\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\setlength{\\parskip}{0pt}');
  out.push('\\noindent\\null');
  out.push('\\begin{tikzpicture}[remember picture,overlay,every node/.style={inner sep=0pt,outer sep=0pt}]');

  // 좌상단 교시 알약 박스 (완전한 반원 캡슐 형태)
  out.push(`\\draw[line width=${pt(0.95)}] ${pillPath(boxL, 123, 114, 38)};`);
  out.push(`\\node[anchor=center] at ${at(boxL + 57, 142)} {{\\gyeongsinGothic${font(18.5)}\\bfseries ${esc(meta.oseongPeriodLabel)}}};`);

  // 중앙 시험명 + 학년·과목(과목코드) (2026을 5pt 위로 올려 학년·과목과 간격 +5pt 확보)
  out.push(`\\node[anchor=center] at ${at(0, 215)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(34)}\\bfseries ${esc(meta.oseongCoverExamTitle)}}}};`);
  out.push(`\\node[anchor=center] at ${at(0, 289)} {{\\YggWithUnifiedDigits{\\YggTopLabel\\daeryunHeavyHangul${font(62)}\\bfseries ${esc(meta.oseongCoverSubjectLine)}}}};`);

  // Box 1: 부정행위 유형 (완전한 알약 모양 태그 + 내부 폰트 확대 및 줄바꿈 일치)
  out.push(`\\filldraw[fill=black,draw=black] ${pillPath(boxL, 378, 134, 28)};`);
  out.push(`\\node[anchor=center,text=white] at ${at(boxL + 67, 392)} {{\\gyeongsinGothic${font(16)}\\bfseries 부정행위 유형}};`);
  out.push(`\\draw[line width=${pt(0.75)}] ${at(boxL, 412)} rectangle ${at(boxR, 680)};`);
  out.push(`\\node[anchor=north west] at ${at(boxL + 12, 424.5)} {\\parbox{${pt(boxHalf * 2 - 24)}}{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\gyeongsinGothic${font(13.8, 20.2)}\\YggWithUnifiedDigits{${misconductTex}}\\par}};`);

  // Box 2: 시험 중 휴대 금지 물품 (완전한 알약 모양 태그 + 내부 폰트 확대 및 줄바꿈 일치)
  out.push(`\\filldraw[fill=black,draw=black] ${pillPath(boxL, 698, 198, 28)};`);
  out.push(`\\node[anchor=center,text=white] at ${at(boxL + 99, 712)} {{\\gyeongsinGothic${font(16)}\\bfseries 시험 중 휴대 금지 물품}};`);
  out.push(`\\draw[line width=${pt(0.75)}] ${at(boxL, 732)} rectangle ${at(boxR, 850)};`);
  out.push(`\\node[anchor=north west] at ${at(boxL + 12, 744)} {\\parbox{${pt(boxHalf * 2 - 24)}}{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\gyeongsinGothic${font(14.0, 20.6)}\\YggWithUnifiedDigits{\\noindent ${prohibitedTex}\\par}}};`);

  // Box 3: 하단 회색 주의 문구 박스 (폰트 확대)
  out.push(`\\filldraw[fill=black!16,draw=black,line width=${pt(0.75)}] ${at(boxL, 870)} rectangle ${at(boxR, 912)};`);
  out.push(`\\node[anchor=center] at ${at(0, 891)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(19.5)}\\bfseries ※시험이 시작되기 전까지 표지를 넘기지 마시오.}}};`);

  out.push('\\end{tikzpicture}');
  out.push('\\clearpage');
  if (includeCoverBlankPage) {
    // 단면 인쇄용 빈 뒷면
    out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
    out.push('\\thispagestyle{empty}');
    out.push('\\null');
    out.push('\\clearpage');
  }
  out.push('\\global\\quickanswerpagefalse');
  out.push('\\setcounter{page}{1}');
  out.push('\\endgroup');
  return out.join('\n');
}

function renderJeonghwaCoverPageLatex(
  jeonghwaMeta,
  { gyeongsinLogoPath = '', schoolName = '', paper = 'B4', totalPagesWithCover = '', includeCoverBlankPage = false } = {},
) {
  const meta = jeonghwaMeta || resolveGyeongsinExamMeta({ schoolName: schoolName || '정화중학교' });
  const paperKey = String(paper || 'B4').toUpperCase();
  const scale = (GYEONGSIN_PAPER_HEIGHT_PT[paperKey] || GYEONGSIN_PAPER_HEIGHT_PT.B4)
    / GYEONGSIN_COVER_REF_HEIGHT_PT;
  const pt = (v) => `${(v * scale).toFixed(2)}pt`;
  const at = (dx, y) => `([xshift=${pt(dx)},yshift=-${pt(y)}]current page.north)`;
  const font = (size, lead = size * 1.2) => `\\fontsize{${pt(size)}}{${pt(lead)}}\\selectfont`;

  const boxHalf = 284.0;
  const boxL = -boxHalf;
  const boxR = boxHalf;
  const esc = (v) => escapeLatexText(String(v ?? ''));
  const logoPathTex = gyeongsinLogoPath ? String(gyeongsinLogoPath).replace(/\\/g, '/') : '';
  const totalPagesStr = String(totalPagesWithCover || meta.totalPageCountText || '8');

  // 상단 시험명에서 '2학년'의 숫자만 조금 더 크게 강조 ('2학기'는 기본 폰트 크기 유지)
  const rawTitle = String(meta.jeonghwaCoverExamTitle || '2026학년도 2학년 2학기 중간시험');
  const titleTex = esc(rawTitle)
    .replace(/(\d)(?=\s*학년(?!도))/g, `{${font(33)}$1}`)
    .replace(/\s+/g, '\\hspace{0.55em}');

  const subjChars = Array.from(String(meta.subjectName || '수학').replace(/\s+/g, '')).map((c) => esc(c));
  const subjSpaced = subjChars.join(`\\hspace{${pt(21)}}`);

  const effectiveSchoolName = String(schoolName || meta.fullSchoolName || '정화중학교').replace(/\s+/g, '');
  const schoolSpaced = esc(effectiveSchoolName);

  const rawDatePeriod = String(meta.jeonghwaCoverDatePeriod || '9월 23일 1교시 시행').trim();
  const dpMatch = rawDatePeriod.match(/^(\S+월)\s*(\S+일)\s*(\S+)\s*(시행)$/);
  const datePeriodTex = dpMatch
    ? `${esc(dpMatch[1])}\\hspace{${pt(30)}}${esc(dpMatch[2])}\\hspace{${pt(30)}}${esc(dpMatch[3])}\\hspace{${pt(12.5)}}${esc(dpMatch[4])}`
    : esc(rawDatePeriod).replace(/\s+/g, `\\hspace{${pt(22)}}`);

  const misconductBullets = [
    esc('* 다른 수험생의 답안지를 보거나 보여주는 행위'),
    esc('* 다른 수험생과 손동작, 소리 등으로 서로 신호를 하는 행위'),
    esc('* 부정한 휴대물을 보거나 무선기기 등을 이용하는 행위'),
    esc('* 대리시험을 의뢰하거나 대리로 시험에 응시한 행위'),
    esc('* 다른 수험생에게 답을 보여주기를 강요하거나 위협하는 행위'),
    `{\\daeryunHeavyHangul\\bfseries * \\uline{${esc('시험 본령(타종) 전 문제를 풀거나 시험 종료령(타종)이 울린 후에도 계속 답안지를 작성하는 행위')}}}`,
    esc('* 감독관의 본인 확인 및 소지품 검색 요구에 따르지 않는 행위'),
    esc('* 반입 금지 물품을 당일 고사 실시 이전에 제출하지 않는 행위'),
    esc('* 시험시간 동안 휴대 금지 물품(책, 연습장, 메모지 등)을 책상 서랍 등 임의의 장소에 보관한 행위 등'),
    esc('* 일체의 시험방해행위(교사 지시 미이행 행위, 시험과 무관한 질문을 하는 행위 등)'),
    `{\\daeryunHeavyHangul\\bfseries ${esc('※ 부정행위가 이루어진 과목은 0점 처리되며 학업성적관리위원회의 조치를 받습니다.')}}`,
  ];

  const out = [];
  out.push('\\begingroup');
  out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
  out.push('\\thispagestyle{empty}');
  out.push('\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\setlength{\\parskip}{0pt}');
  out.push('\\noindent\\null');
  out.push('\\begin{tikzpicture}[remember picture,overlay,every node/.style={inner sep=0pt,outer sep=0pt}]');

  // 상단 헤더 (시험명 / 과목명(밑줄 없음, 자간 축소) / 과목 코드 / 시행일시 — 상하 간격 각 60pt)
  out.push(`\\node[anchor=center] at ${at(0, 135)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(24)}\\bfseries ${titleTex}}}};`);
  out.push(`\\node[anchor=center] at ${at(0, 195)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(44)}\\bfseries ${subjSpaced}}}};`);
  out.push(`\\node[anchor=center] at ${at(0, 255)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(17.5)}\\bfseries 과목\\hspace{${pt(11)}}코드\\hspace{${pt(11)}}(\\hspace{${pt(18)}}${esc(meta.subjectCode)}\\hspace{${pt(18)}})}}};`);
  out.push(`\\node[anchor=center] at ${at(0, 282)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(17.5)}\\bfseries ${datePeriodTex}}}};`);

  // Box 1: 구성표 및 안내 1, 2, 3
  out.push(`\\draw[line width=${pt(0.75)}] ${at(boxL, 315)} rectangle ${at(boxR, 507)};`);
  out.push(`\\node[anchor=west] at ${at(boxL + 12, 334)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(12.2)}\\bfseries 1. 이 문제지는 다음과 같이 구성되어 있습니다.}}};`);

  // Box 1 내부 표 (5열: 면수 | 선택형 문항수 | 선택형 총점 | 서답형 문항수(단답형/서술형) | 서답형 총점)
  const tblL = boxL + 19;
  const colW = 103.4;
  const c0 = tblL;
  const c1 = tblL + colW;
  const c2 = tblL + colW * 2;
  const c3 = tblL + colW * 3;
  const c35 = tblL + colW * 3.5;
  const c4 = tblL + colW * 4;
  const c5 = tblL + colW * 5;
  const tTop = 353.0;
  const tSub = 371.0;
  const tMid = 392.5;
  const tBot = 419.5;
  out.push(`\\draw[line width=${pt(0.65)}] ${at(c0, tTop)} rectangle ${at(c5, tBot)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c0, tMid)} -- ${at(c5, tMid)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c3, tSub)} -- ${at(c4, tSub)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c1, tTop)} -- ${at(c1, tBot)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c2, tTop)} -- ${at(c2, tBot)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c3, tTop)} -- ${at(c3, tBot)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c35, tSub)} -- ${at(c35, tBot)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c4, tTop)} -- ${at(c4, tBot)};`);

  out.push(`\\node[anchor=center] at ${at((c0 + c1) / 2, (tTop + tMid) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(11.2)}\\bfseries 문제지 면수}}};`);
  out.push(`\\node[anchor=center] at ${at((c1 + c2) / 2, (tTop + tMid) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(11.2)}\\bfseries 선택형 문항수}}};`);
  out.push(`\\node[anchor=center] at ${at((c2 + c3) / 2, (tTop + tMid) / 2)} {\\parbox{${pt(colW - 4)}}{\\lineskiplimit=-10pt\\lineskip=0pt\\centering\\setstretch{1}\\gyeongsinGothic${font(11.2, 13.2)}\\bfseries 선택형\\\\문제 총점\\par}};`);
  out.push(`\\node[anchor=center] at ${at((c3 + c4) / 2, (tTop + tSub) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(10.8)}\\bfseries 서답형 문항수}}};`);
  out.push(`\\node[anchor=center] at ${at((c3 + c35) / 2, (tSub + tMid) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(10.8)}\\bfseries 단답형}}};`);
  out.push(`\\node[anchor=center] at ${at((c35 + c4) / 2, (tSub + tMid) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(10.8)}\\bfseries 서술형}}};`);
  out.push(`\\node[anchor=center] at ${at((c4 + c5) / 2, (tTop + tMid) / 2)} {\\parbox{${pt(colW - 4)}}{\\lineskiplimit=-10pt\\lineskip=0pt\\centering\\setstretch{1}\\gyeongsinGothic${font(11.2, 13.2)}\\bfseries 서답형\\\\문제 총점\\par}};`);

  out.push(`\\node[anchor=center] at ${at((c0 + c1) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(12.2)}\\bfseries ${esc(totalPagesStr)}쪽}}};`);
  out.push(`\\node[anchor=center] at ${at((c1 + c2) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(12.2)}\\bfseries ${esc(meta.neunginObjectiveCountText)}}}};`);
  out.push(`\\node[anchor=center] at ${at((c2 + c3) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(12.2)}\\bfseries ${esc(meta.jeonghwaObjectiveScoreNum)}}}};`);
  out.push(`\\node[anchor=center] at ${at((c3 + c35) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(12.2)}\\bfseries ${esc(meta.subjectiveCountText)}}}};`);
  out.push(`\\node[anchor=center] at ${at((c35 + c4) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(12.2)}\\bfseries ${esc(meta.essayCountText)}}}};`);
  out.push(`\\node[anchor=center] at ${at((c4 + c5) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(12.2)}\\bfseries ${esc(meta.jeonghwaEssayScoreNum)}}}};`);

  // Box 1 안내 2, 3 (원본과 동일한 어절에서 줄바꿈)
  const box1Items23Tex = `\\setbox0=\\hbox{2.\\ }\\hangindent=\\wd0\\hangafter=1\\noindent\\copy0 문제지 면수와 인쇄 상태를 반드시 확인하시오. 문제지 인쇄 상태 미확인에 따른 불이익은 학생\\linebreak `
    + `에게 있습니다. \\uline{시작종이 울릴 때까지 절대 표지를 넘기지 마시오.}\\par\\vspace{${pt(4.5)}}`
    + `\\setbox0=\\hbox{3.\\ }\\hangindent=\\wd0\\hangafter=1\\noindent\\copy0 OMR 답안지에는 \\uline{컴퓨터용 수성 사인펜만} 사용하시오. 선택형 답을 수정할 경우 개인용 수정\\linebreak `
    + `테이프를 사용하십시오.\\par`;
  out.push(`\\node[anchor=north west] at ${at(boxL + 12, 430)} {\\parbox{${pt(boxHalf * 2 - 24)}}{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\gyeongsinGothic${font(12.2, 16.8)}\\bfseries \\YggWithUnifiedDigits{${box1Items23Tex}}}};`);

  // Box 2: < 반입 금지 물품 > (타이틀 < > 굵게 처리, 원본과 동일한 3줄 줄바꿈)
  out.push(`\\draw[line width=${pt(0.75)}] ${at(boxL, 515)} rectangle ${at(boxR, 590)};`);
  out.push(`\\node[anchor=center] at ${at(0, 531)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic\\daeryunHeavyHangul${font(12.5)}\\bfseries \\jeonghwaBoldLt\\ 반입 금지 물품 \\jeonghwaBoldGt}}};`);
  const box2LinesTex = [
    esc('휴대전화, 스마트기기(스마트워치 등), 디지털 카메라, 전자사전, MP3 플레이어, 카메라펜, 전자계산기, 라디'),
    esc('오, 휴대용 미디어 플레이어, 통신·결제기능(블루투스 등) 또는 전자식 화면표시기(LCD, LED 등)가 있는 전'),
    esc('자시계, 전자담배, 블루투스 이어폰 등 모든 전자기기'),
  ].join('\\linebreak ');
  out.push(`\\node[anchor=north west] at ${at(boxL + 12, 544)} {\\parbox{${pt(boxHalf * 2 - 24)}}{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\gyeongsinGothic${font(11.3, 15.2)}\\bfseries \\YggWithUnifiedDigits{\\noindent ${box2LinesTex}\\par}}};`);

  // Box 3: < 부정행위 유형 > (타이틀 < > 굵게 처리, 폰트 크기·굵기 반입금지박스와 동일, 왼쪽 여백 4pt 축소)
  out.push(`\\draw[line width=${pt(0.75)}] ${at(boxL, 598)} rectangle ${at(boxR, 867)};`);
  out.push(`\\node[anchor=center] at ${at(0, 615)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic\\daeryunHeavyHangul${font(12.5)}\\bfseries \\jeonghwaBoldLt\\ 부정행위 유형 \\jeonghwaBoldGt}}};`);
  misconductBullets.forEach((lineTex, idx) => {
    const yPos = 636 + idx * 21.8;
    out.push(`\\node[anchor=west] at ${at(boxL + 18, yPos)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(11.3)}\\bfseries ${lineTex}}}};`);
  });

  // 하단 교표 + 학교명 (가로로 긴 로고도 폭 제한에 눌려 작아지지 않도록 width 를 넉넉히 부여)
  const logoGraphic = logoPathTex
    ? `\\ensuremath{\\vcenter{\\hbox{\\includegraphics[height=${pt(42)},width=${pt(140)},keepaspectratio]{${logoPathTex}}}}}\\hspace{${pt(18)}}`
    : '';
  out.push(`\\node[anchor=center] at ${at(0, 906)} {${logoGraphic}\\ensuremath{\\vcenter{\\hbox{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(36)}\\bfseries ${schoolSpaced}}}}}};`);

  // 표지 최하단 페이지 번호 및 저작권 문구 (두 줄 모두 10.6pt 동일 크기·동일 기본 굵기, 줄간격 좁게)
  out.push(`\\node[anchor=center] at ${at(0, 944)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(10.6)} ${esc(`${meta.jeonghwaFooterBase} ${totalPagesStr} - 1`)}}}};`);
  out.push(`\\node[anchor=center] at ${at(0, 954.2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(10.6)} - 이 문제지의 무단 복제를 금합니다. -}}};`);

  out.push('\\end{tikzpicture}');
  out.push('\\clearpage');
  if (includeCoverBlankPage) {
    // 단면 인쇄용 빈 뒷면
    out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
    out.push('\\thispagestyle{empty}');
    out.push('\\null');
    out.push('\\clearpage');
  }
  out.push('\\global\\quickanswerpagefalse');
  out.push('\\setcounter{page}{1}');
  out.push('\\endgroup');
  return out.join('\n');
}

function renderHwanggeumCoverPageLatex(
  hwanggeumMeta,
  { gyeongsinLogoPath = '', schoolName = '', paper = 'B4', totalPagesWithCover = '', totalSheetsWithCover = '', includeCoverBlankPage = false } = {},
) {
  const meta = hwanggeumMeta || resolveGyeongsinExamMeta({ schoolName: schoolName || '황금중학교' });
  const paperKey = String(paper || 'B4').toUpperCase();
  const scale = (GYEONGSIN_PAPER_HEIGHT_PT[paperKey] || GYEONGSIN_PAPER_HEIGHT_PT.B4)
    / GYEONGSIN_COVER_REF_HEIGHT_PT;
  const pt = (v) => `${(v * scale).toFixed(2)}pt`;
  const at = (dx, y) => `([xshift=${pt(dx)},yshift=-${pt(y)}]current page.north)`;
  const font = (size, lead = size * 1.2) => `\\fontsize{${pt(size)}}{${pt(lead)}}\\selectfont`;

  const boxHalf = 306.9;
  const boxL = -boxHalf;
  const boxR = boxHalf;
  const esc = (v) => escapeLatexText(String(v ?? ''));
  const logoPathTex = gyeongsinLogoPath ? String(gyeongsinLogoPath).replace(/\\/g, '/') : '';
  const totalPagesStr = String(totalPagesWithCover || meta.totalPageCountText || '5');
  const totalSheetsStr = String(totalSheetsWithCover || Math.max(1, Math.ceil(Number(totalPagesStr || 5) / 2)));

  const yearNum = esc(meta.hwanggeumYearNum || '2026');
  const semNum = esc(meta.hwanggeumSemNum || '1');
  const kindStr = esc(meta.hwanggeumKindStr || '기말');
  const gradeNum = esc(meta.hwanggeumGradeNum || '3');
  const monthNum = esc(meta.hwanggeumMonthNum || '6');
  const dayNum = esc(meta.hwanggeumDayNum || '30');
  const periodNum = esc(meta.hwanggeumPeriodNum || '1');

  const topLine1Tex = `${yearNum}학년도\\hspace{${pt(7)}}(\\hspace{${pt(5)}}${semNum}\\hspace{${pt(5)}})학기\\hspace{${pt(7)}}(\\hspace{${pt(6)}}${kindStr}\\hspace{${pt(6)}})시험\\hspace{${pt(7)}}(\\hspace{${pt(5)}}${gradeNum}\\hspace{${pt(5)}})학년`;
  const subjChars = Array.from(String(meta.subjectName || '수학').replace(/\s+/g, '')).map((c) => esc(c));
  const subjSpaced = subjChars.join(`\\hspace{${pt(14)}}`);
  const topLine2Tex = `(\\hspace{${pt(10)}}${subjSpaced}\\hspace{${pt(10)}})`;
  const topLine3Tex = `(\\hspace{${pt(9)}}${monthNum}\\hspace{${pt(9)}})월\\hspace{${pt(28)}}(\\hspace{${pt(9)}}${dayNum}\\hspace{${pt(9)}})일\\hspace{${pt(28)}}(\\hspace{${pt(9)}}${periodNum}\\hspace{${pt(9)}})교시\\hspace{${pt(8)}}시행`;

  const effectiveSchoolName = String(schoolName || meta.fullSchoolName || '황금중학교').replace(/\s+/g, '');
  const schoolSpaced = esc(effectiveSchoolName);

  const misconductBullets = [
    esc('* 다른 수험생의 답안지를 보거나 보여주는 행위'),
    esc('* 다른 수험생과 손동작, 소리 등으로 서로 신호를 하는 행위'),
    esc('* 부정한 휴대물을 보거나 무선기기 등을 이용하는 행위'),
    esc('* 대리시험을 의뢰하거나 대리로 시험에 응시한 행위'),
    esc('* 다른 수험생에게 답을 보여주기를 강요하거나 위협하는 행위'),
    `* {\\hwanggeumLightBold \\smash{\\uline{${esc('시험 종료령(타종) 시작 후에도 계속 답안지를 작성')}}}하는 행위}`,
    esc('* 감독관의 본인 확인 및 소지품 검색 요구에 따르지 않는 행위'),
    esc('* 반입 금지 물품을 당일 제출하지 않고 반입하는 행위'),
    esc('* 시험시간 동안 휴대 금지 물품(책, 연습장, 메모지 등)을 책상 서랍 등 임의의 장소에 보관한 행위 등 의심 가능 행동 일체 금지'),
    `{\\hwanggeumLightBold ${esc('※ 부정행위가 이루어진 과목은 0점 처리되며 생활교육위원회의 조치를 받습니다.')}}`,
    `{\\hwanggeumLightBold ${esc('(예) 2교시에 반입금지물품 적발 시 1, 2교시 시험 과목 모두 0점 처리됨.')}}`,
  ];

  const out = [];
  out.push('\\begingroup');
  out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
  out.push('\\thispagestyle{empty}');
  out.push('\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\setlength{\\parskip}{0pt}');
  out.push('\\noindent\\null');
  out.push('\\begin{tikzpicture}[remember picture,overlay,every node/.style={inner sep=0pt,outer sep=0pt}]');

  // 상단 헤더 (학년도·학기·시험·학년 / ( 수 학 ) / 월·일·교시 시행 — 모두 위로 10pt 이동)
  out.push(`\\node[anchor=center] at ${at(0, 165)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(20.5)}\\bfseries ${topLine1Tex}}}};`);
  out.push(`\\node[anchor=center] at ${at(0, 198)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(26)}\\bfseries ${topLine2Tex}}}};`);
  out.push(`\\node[anchor=center] at ${at(0, 235)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(20.5)}\\bfseries ${topLine3Tex}}}};`);

  // Box 1: 구성표 및 안내 1~6 (내부 전체 약한 강조 통일, 과목코드 숫자만 강한 강조)
  out.push(`\\draw[line width=${pt(0.75)}] ${at(boxL, 273)} rectangle ${at(boxR, 515.5)};`);
  out.push(`\\node[anchor=west] at ${at(boxL + 13, 288.5)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(11.3)} 1. 이 문제지는 다음과 같이 구성되어 있습니다.}}};`);

  // Box 1 내부 표 (4열: 과목코드 | 문제지 | 선택형 문항수(배점) | 서답형 문항수(배점))
  const c0 = -271.9;
  const c1 = -175.4;
  const c2 = -70.8;
  const c3 = 93.8;
  const c4 = 274.2;
  const tTop = 304.0;
  const tMid = 329.0;
  const tBot = 365.0;
  out.push(`\\draw[line width=${pt(0.65)}] ${at(c0, tTop)} rectangle ${at(c4, tBot)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c0, tMid)} -- ${at(c4, tMid)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c1, tTop)} -- ${at(c1, tBot)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c2, tTop)} -- ${at(c2, tBot)};`);
  out.push(`\\draw[line width=${pt(0.6)}] ${at(c3, tTop)} -- ${at(c3, tBot)};`);

  out.push(`\\node[anchor=center] at ${at((c0 + c1) / 2, (tTop + tMid) / 2)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(13.2)} 과목코드}}};`);
  out.push(`\\node[anchor=center] at ${at((c1 + c2) / 2, (tTop + tMid) / 2)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(13.2)} 문제지}}};`);
  out.push(`\\node[anchor=center] at ${at((c2 + c3) / 2, (tTop + tMid) / 2)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(13.2)} 선택형 문항수(배점)}}};`);
  out.push(`\\node[anchor=center] at ${at((c3 + c4) / 2, (tTop + tMid) / 2)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(13.2)} 서답형 문항수(배점)}}};`);

  out.push(`\\node[anchor=center] at ${at((c0 + c1) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic\\daeryunHeavyHangul${font(23)}\\bfseries ${esc(meta.daeryunSubjectCode)}}}};`);
  out.push(`\\node[anchor=center] at ${at((c1 + c2) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(13.8)} 총${esc(totalSheetsStr)}장,\\ ${esc(totalPagesStr)}면}}};`);
  out.push(`\\node[anchor=center] at ${at((c2 + c3) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(13.8)} ${esc(meta.neunginObjectiveCountText)}문항(${esc(meta.hwanggeumObjectiveScoreText)})}}};`);
  out.push(`\\node[anchor=center] at ${at((c3 + c4) / 2, (tMid + tBot) / 2)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(13.8)} ${esc(meta.daeryunEssayCountText)}문항(${esc(meta.hwanggeumEssayScoreText)})}}};`);

  // Box 1 하단 주의사항 및 2~6번 항목 (약한 강조 통일, 4번 둘째줄 들여쓰기, 6번 아래 여백을 1번 줄 뒤 간격과 일치)
  const box1BodyTex = `\\noindent\\hspace*{${pt(5)}}※ 문제지 면수는 표지를 포함한 면 수입니다. 문항에 따라 배점이 다릅니다.\\par`
    + `\\noindent 2. 문제지 면수와 인쇄 상태만 확인하고, \\uline{시작종이 울릴 때까지 절대 표지를 넘기지 마시오.}\\par`
    + `\\noindent 3. OMR 답안지에 학년, 반, 번호, 과목코드를 정확히 표기하십시오.\\par`
    + `\\setbox0=\\hbox{4.\\ }\\noindent\\copy0 OMR 답안지에는 \\uline{컴퓨터용 수성 사인펜만 사용하십시오.} 선택형 답을 수정할 경우 개인용 수정 테이프를\\\\`
    + `\\hspace*{\\wd0}사용하십시오. (예비마킹 금지)\\par`
    + `\\noindent 5. 서술형 문항의 답은 OMR 답안지의 서술형 답란에 기재하십시오. (답안지 번호 유의)\\par`
    + `\\noindent 6. 서술형 답은 OMR 답안지에 연필 또는 검은색 볼펜을 사용하여 채점 교사가 알아볼 수 있도록 정확하게 작성해야 합니다.\\par`;
  out.push(`\\node[anchor=north west] at ${at(boxL + 11.5, 376)} {\\parbox{${pt(boxHalf * 2 - 20)}}{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\hwanggeumLightBold${font(10.5, 20.0)} \\YggWithUnifiedDigits{${box1BodyTex}}}};`);

  // Box 2: < 반입 금지 물품 > (타이틀 강조 정도를 Box 1과 동일한 약한 강조로 통일, 폰트 -0.5pt 축소, 원본과 동일한 3줄 줄바꿈)
  out.push(`\\draw[line width=${pt(0.75)}] ${at(boxL, 525.0)} rectangle ${at(boxR, 610.4)};`);
  out.push(`\\node[anchor=center] at ${at(0, 545)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(12.2)} \\hwanggeumBoldLt\\ 반입 금지 물품 \\hwanggeumBoldGt}}};`);
  const box2LinesTex = [
    esc('통신(블루투스 기능 포함)·결제 기능이 있는 물품(휴대전화, 스마트워치, 스마트링, 스마트 글라스, 태블릿, 이어폰 등),'),
    esc('전자식 화면표시기(LCD, LED 등)가 있는 물품(전자사전, 전자식 화면표시기가 있는 시계, 텀블러 등), 기타 충전식 물품'),
    esc('(전자담배, 보조배터리 등) 등 모든 전자 물품'),
  ].join('\\\\');
  out.push(`\\node[anchor=north west] at ${at(boxL + 11.5, 559)} {\\parbox{${pt(boxHalf * 2 - 20)}}{\\lineskiplimit=-10pt\\lineskip=0pt\\setstretch{1}\\gyeongsinGothic${font(10.3, 15.8)} \\YggWithUnifiedDigits{\\noindent ${box2LinesTex}\\par}}};`);

  // Box 3: < 부정행위 유형 > (타이틀 및 내부 강조 글자들의 강조 정도를 Box 1과 동일하게 통일)
  out.push(`\\draw[line width=${pt(0.75)}] ${at(boxL, 619.5)} rectangle ${at(boxR, 857.4)};`);
  out.push(`\\node[anchor=center] at ${at(0, 641)} {{\\YggWithUnifiedDigits{\\hwanggeumLightBold${font(12.2)} \\hwanggeumBoldLt\\ 부정행위 유형 \\hwanggeumBoldGt}}};`);
  misconductBullets.forEach((lineTex, idx) => {
    const yPos = 659 + idx * 18.2;
    out.push(`\\node[anchor=west] at ${at(boxL + 16.5, yPos)} {{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(10.3)} ${lineTex}}}};`);
  });

  // 하단 교표 + 학교명 (학교명 폰트 확대 및 Box 3 하단(857.4)과 페이지 번호(980) 정중앙(915)으로 이동)
  const logoGraphic = logoPathTex
    ? `\\ensuremath{\\vcenter{\\hbox{\\includegraphics[height=${pt(40)},width=${pt(125)},keepaspectratio]{${logoPathTex}}}}}\\hspace{${pt(12)}}`
    : '';
  out.push(`\\node[anchor=center] at ${at(0, 915)} {${logoGraphic}\\ensuremath{\\vcenter{\\hbox{\\YggWithUnifiedDigits{\\gyeongsinGothic${font(34)}\\bfseries ${schoolSpaced}}}}}};`);

  // 표지 최하단 페이지 번호 (5 - 1)
  out.push(`\\node[anchor=center] at ${at(0, 980)} {{\\YggWithUnifiedDigits{\\fontsize{10.2pt}{12pt}\\selectfont ${esc(`${totalPagesStr} - 1`)}}}};`);

  out.push('\\end{tikzpicture}');
  out.push('\\clearpage');
  if (includeCoverBlankPage) {
    // 단면 인쇄용 빈 뒷면
    out.push('\\AtBeginShipoutNext{\\global\\quickanswerpagetrue\\global\\mocktitlepagefalse}');
    out.push('\\thispagestyle{empty}');
    out.push('\\null');
    out.push('\\clearpage');
  }
  out.push('\\global\\quickanswerpagefalse');
  out.push('\\setcounter{page}{1}');
  out.push('\\endgroup');
  return out.join('\n');
}

/**
 * '빠른정답' 페이지. 문항 본문 용지와 따로 A4 로 낸다.
 * 정답표는 왼쪽 단이고, 칸 사이에 선을 그어 표로 보인다.
 * 해설을 포함하는 경우에는 단 구분선을 두고, 정답표가 끝나는 높이부터
 * 오른쪽 단에 해설이 있는 문항만 적는다.
 *
 * 왼쪽 단 안에서의 배치:
 *   - 짧은 답(객관식 번호, 짧은 수식)은 같은 높이의 4칸.
 *   - 긴 답이 칸 중간에 나오면 그 줄의 남은 칸은 비우고, 다음 줄에서
 *     왼쪽 단 전체 폭으로 최종 정답만 적는다. 다음 짧은 답은 새 4칸 줄에서 시작한다.
 */
function renderQuickAnswerTableLatex(questions, options = {}) {
  const includeExplanation = options.includeExplanation === true;
  const quickAnswerTopText = String(options.quickAnswerTopText ?? options.titlePageTopText ?? '').trim();
  const showAssignmentFooter = options.showAssignmentFooter === true;
  const quickAnswerAcademyName = escapeLatexText(String(options.academyName || '').trim());
  const quickAnswerAssignmentName = escapeLatexText(String(options.assignmentName || '').trim());
  const qs = Array.isArray(questions) ? questions : [];
  if (qs.length === 0) return '';

  // 정답 소스 해석. 객관식 전용 문항은 과거 subjective_answer 가 남아 있어도 무시한다.
  function resolveAnswer(q) {
    const expAns = String(q?.export_answer || '').trim();
    if (expAns) return expAns;
    const objKey = String(q?.objective_answer_key || '').trim();
    const allowSubjective = q?.allow_subjective !== false;
    const isObjectiveMode = String(q?.export_mode || q?.questionMode || q?.mode || '').trim() === 'objective';
    if (!allowSubjective || isObjectiveMode) {
      if (objKey) return objKey;
      return '-';
    }
    const sub = String(q?.subjective_answer || '').trim();
    if (sub) return sub;
    if (objKey) return objKey;
    return '-';
  }

  // 빠른정답 값 렌더링 정책 (2026-04 개정):
  //
  //   규칙
  //   ────
  //   1) 동그라미 보기 번호(①~⑩) 단독 → 텍스트 그대로.
  //   2) 그 외는 '전체를 수식 모드로 감싸되 한글/CJK 부분만 \text{...} 로 빼기'.
  //      이러면 ^{2}, \frac{}{}, _{n} 같은 기존 math 문법이 그대로 살아난다.
  //
  //   CJK(한글/한자) 판정
  //   ─────────────────
  //     U+AC00..U+D7A3 : 한글 완성형
  //     U+1100..U+11FF : 한글 자모
  //     U+3130..U+318F : 호환 자모 (ㄱ, ㄴ ...)
  //     U+4E00..U+9FFF : CJK 한자
  //   (문장부호 '.', ',', '(', ')' 등은 수식 모드에서도 문제없이 출력되므로 그대로 둔다.)
  //
  //   TIMES 같이 대문자 식별자가 들어오면 그대로 math 에서 이탤릭 출력. 원본
  //   데이터에서 \times 로 변환되지 않은 건 별개 이슈로 HWPX 추출 시 처리.
  // HWPX 추출 단계에서 미변환된 특수 키워드를 LaTeX 수식 명령으로 치환.
  //   - TIMES → \times
  //   - DIV   → \div
  //   - PM    → \pm   (플러스-마이너스)
  //   - LEQ   → \leq  , GEQ → \geq , NEQ → \neq
  // 단어 경계(영문 식별자 경계) 에서만 치환해 변수명 오탐을 피한다.
  const SPECIAL_TOKEN_MAP = {
    TIMES: '\\times ',
    DIV: '\\div ',
    PM: '\\pm ',
    LEQ: '\\leq ',
    GEQ: '\\geq ',
    NEQ: '\\neq ',
  };
  function normalizeSpecialTokens(s) {
    let out = s.replace(/\b(TIMES|DIV|PM|LEQ|GEQ|NEQ)\b/g, (m) => SPECIAL_TOKEN_MAP[m] || m);
    out = stripLatexTextWrappers(out);
    out = normalizeCompactFractionCommands(out);
    // 본문 normalizeMathSegment 와 동일 규칙: 모든 \frac → \dfrac (강제 displaystyle 분수).
    out = out.replace(/\\frac(?![a-zA-Z])/g, '\\dfrac');
    return out;
  }

  function answerFigureLayoutFor(question, index) {
    const meta = question?.meta && typeof question.meta === 'object' ? question.meta : {};
    const layout = meta.answer_figure_layout && typeof meta.answer_figure_layout === 'object'
      ? meta.answer_figure_layout
      : {};
    const items = Array.isArray(layout.items) ? layout.items : [];
    const wantedKeys = [`idx:${index + 1}`, `ord:${index + 1}`];
    const item = items.find((it) => wantedKeys.includes(String(it?.assetKey || '').trim())) || {};
    return {
      widthEm: Math.max(2, Math.min(30, Number.isFinite(item.widthEm) ? Number(item.widthEm) : 10)),
      verticalAlign: String(item.verticalAlign || layout.verticalAlign || 'top').toLowerCase(),
      topOffsetEm: Math.max(0, Math.min(2, Number.isFinite(item.topOffsetEm) ? Number(item.topOffsetEm) : 0)),
    };
  }

  function renderAnswerFigureLatex(question, index) {
    const paths = Array.isArray(question?.answer_figure_local_paths)
      ? question.answer_figure_local_paths
      : [];
    const p = paths[index];
    if (!p) return escapeLatexText('[그림]');
    const normalized = String(p).replace(/\\/g, '/');
    const layout = answerFigureLayoutFor(question, index);
    const include = `\\includegraphics[width=${layout.widthEm.toFixed(2)}em]{${normalized}}`;
    if (layout.verticalAlign === 'top') {
      return `\\raisebox{\\dimexpr\\ht\\strutbox-\\height-${layout.topOffsetEm.toFixed(2)}em\\relax}{${include}}`;
    }
    return include;
  }

  const isCJKCh = (ch) => {
    const code = ch.codePointAt(0);
    if (code === undefined) return false;
    return (
      (code >= 0xAC00 && code <= 0xD7A3) ||
      (code >= 0x1100 && code <= 0x11FF) ||
      (code >= 0x3130 && code <= 0x318F) ||
      (code >= 0x4E00 && code <= 0x9FFF)
    );
  };

  // 한 개 세그먼트(라벨 없는 단순 답) 를 LaTeX 로 포매팅.
  //   - CJK 없음: 전체 $...$.
  //   - CJK 섞임: $ \text{한글} math \text{한글} ... $.
  function formatAnswerPlainSegmentInner(raw) {
    const chunks = [];
    let buf = '';
    let curCJK = null;
    const flush = () => {
      if (buf.length === 0) return;
      chunks.push({ cjk: !!curCJK, text: buf });
      buf = '';
      curCJK = null;
    };
    // chunk 분리 규칙:
    //   - CJK / 비CJK 기준으로 나눈다.
    //   - 공백(\s)은 '현재 chunk' 에 합류시켜 CJK 단어 사이 띄어쓰기가 \text{} 안에 보존되게 한다.
    //     (math mode 는 공백을 모두 무시하므로, 공백을 \text{...} 바깥으로 빼면 결과물에서 띄어쓰기가 사라진다.)
    //   - chunk 가 아직 없고(curCJK==null) 공백으로 시작하면 직후 문자의 성격에 따라 결정되므로,
    //     일단 buf 에만 쌓아두고 다음 '비공백' 문자가 오면 그 성격을 curCJK 로 확정.
    for (const ch of Array.from(raw)) {
      const isSpace = /\s/.test(ch);
      const cjk = isSpace ? null : isCJKCh(ch);
      if (curCJK === null) {
        // 아직 성격 미정: 공백/비공백 모두 buf 에 담아두고, 비공백이면 성격을 이 문자로 확정.
        buf += ch;
        if (!isSpace) curCJK = cjk;
      } else if (isSpace) {
        // 공백은 현재 chunk 에 그대로 흡수.
        buf += ch;
      } else if (curCJK === cjk) {
        buf += ch;
      } else {
        flush();
        curCJK = cjk;
        buf = ch;
      }
    }
    flush();
    // CJK chunk 는 \text{...}, 비CJK chunk 는 math 그대로.
    //   \text{} 와 math 사이 경계에 math 공백(\,) 을 넣어 한글 단어와 수식 기호 사이 간격 보존.
    //   단, CJK chunk 내부(앞뒤) 에 이미 공백이 포함되어 있다면 별도 간격은 불필요.
    const parts = chunks.map((c) => (
      c.cjk
        ? `\\text{${escapeLatexText(c.text)}}`
        : c.text.replace(/\s+/g, ' ')
    ));
    return parts.join('');
  }

  function textFractionLatex(raw) {
    const src = String(raw || '').trim();
    const hasParens = src.startsWith('(') && src.endsWith(')');
    const body = hasParens ? src.slice(1, -1).trim() : src;
    const m = body.match(/^\\(?:dfrac|tfrac|frac)\s*\{([^{}]+)\}\s*\{([^{}]+)\}$/);
    if (!m) return '';
    const wrap = (value) => {
      const v = String(value || '').trim();
      return /[가-힣ㄱ-ㅎㅏ-ㅣ]/.test(v) ? `\\text{${escapeLatexText(v)}}` : v;
    };
    const frac = `\\dfrac{${wrap(m[1])}}{${wrap(m[2])}}`;
    return hasParens ? `\\left(${frac}\\right)` : frac;
  }

  function answerMathLatex(raw) {
    return `$\\displaystyle ${normalizeMathSegment(String(raw || '').trim())}$`;
  }

  function formatAnswerSegmentTextMode(raw) {
    const src = String(raw || '');
    // 한글이 섞인 답에서도 수식만 수식 모드로 뺀다.
    // 명령으로 시작하는 식(\triangle AGC\equiv \triangle HBC)도 포함한다. 괄호 안 한글 설명((SAS합동))은 글자로 남긴다.
    const inlineMathRe = /\\begin\{(cases|array|aligned|alignedat|gathered|matrix|pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|smallmatrix)\}[\s\S]*?\\end\{\1\}|\(?\\(?:dfrac|tfrac|frac)\s*\{[^{}]+\}\s*\{[^{}]+\}\s*\)?|\\[A-Za-z]+(?:\s*\{[^{}]*\})*(?:\s*(?:\\[A-Za-z]+(?:\s*\{[^{}]*\})*|[A-Za-z0-9.]+|[=+\-*/^_<>{}])+)*|[A-Za-z0-9]+(?:\s*(?:\\(?:leq?|geq?|neq?|times|div|cdot|pm|mp)|[=+\-*/^_<>])\s*[-A-Za-z0-9{}\\.]+)+/g;
    const out = [];
    let last = 0;
    let match;
    while ((match = inlineMathRe.exec(src)) !== null) {
      const before = src.slice(last, match.index);
      if (before) out.push(escapeLatexText(before));
      const renderedFraction = textFractionLatex(match[0]);
      out.push(renderedFraction
        ? `$\\displaystyle ${renderedFraction}$`
        : answerMathLatex(match[0]));
      last = match.index + match[0].length;
    }
    const tail = src.slice(last);
    if (tail) out.push(escapeLatexText(tail));
    return out.join('');
  }

  function splitTopLevelAnswerCommas(raw) {
    const src = String(raw || '');
    const parts = [];
    let brace = 0;
    let paren = 0;
    let bracket = 0;
    let last = 0;
    for (let i = 0; i < src.length; i += 1) {
      const ch = src[i];
      if (ch === '\\') {
        i += 1;
        continue;
      }
      if (ch === '{') brace += 1;
      else if (ch === '}') brace = Math.max(0, brace - 1);
      else if (ch === '(') paren += 1;
      else if (ch === ')') paren = Math.max(0, paren - 1);
      else if (ch === '[') bracket += 1;
      else if (ch === ']') bracket = Math.max(0, bracket - 1);
      else if (ch === ',' && brace === 0 && paren === 0 && bracket === 0) {
        parts.push(src.slice(last, i));
        last = i + 1;
      }
    }
    parts.push(src.slice(last));
    return parts.map((part) => part.trim()).filter(Boolean);
  }

  function formatAnswerSingleSegment(raw) {
    if (!raw) return '';
    const src = String(raw || '').trim();
    if (!src) return '';
    if (/[가-힣ㄱ-ㅎㅏ-ㅣ]/.test(src)) {
      return formatAnswerSegmentTextMode(src);
    }
    if (/\\(?:begin\{(?:cases|array|aligned|alignedat|gathered|matrix|pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|smallmatrix)\}|left\s*(?:\\\{|\\lbrace))/.test(src)) {
      return answerMathLatex(src);
    }
    const fractionRe = /\(?\\(?:dfrac|tfrac|frac)\s*\{[^{}]+\}\s*\{[^{}]+\}\s*\)?/g;
    const out = [];
    let last = 0;
    let match;
    while ((match = fractionRe.exec(src)) !== null) {
      const before = src.slice(last, match.index);
      if (before) out.push(formatAnswerPlainSegmentInner(before));
      const renderedFraction = textFractionLatex(match[0]);
      out.push(renderedFraction || formatAnswerPlainSegmentInner(match[0]));
      last = match.index + match[0].length;
    }
    const tail = src.slice(last);
    if (tail) out.push(formatAnswerPlainSegmentInner(tail));
    if (out.length > 0) return `$\\displaystyle ${out.join('')}$`;
    return `$\\displaystyle ${formatAnswerPlainSegmentInner(src)}$`;
  }

  function formatAnswerSegment(raw) {
    if (!raw) return '';
    const src = String(raw || '');
    if (/[가-힣ㄱ-ㅎㅏ-ㅣ]/.test(src)) {
      return formatAnswerSegmentTextMode(src);
    }
    if (/\\(?:begin\{(?:cases|array|aligned|alignedat|gathered|matrix|pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|smallmatrix)\}|left\s*(?:\\\{|\\lbrace))/.test(src)) {
      return answerMathLatex(src);
    }
    // 쉼표로 나열된 답을 한 개의 $...$ 안에 가두면 줄바꿈이 전혀 일어나지 않아
    // 긴 답이 칸과 단 경계를 넘어간다. 최상위 쉼표는 텍스트 모드 `, ` 로 두어 줄바꿈을 허용한다.
    const commaParts = splitTopLevelAnswerCommas(src);
    if (commaParts.length > 1) {
      return commaParts.map((part) => formatAnswerSingleSegment(part)).join(', ');
    }
    return formatAnswerSingleSegment(src);
  }

  // 하위문제 라벨 `(1)` ~ `(9)` 또는 `1)` ~ `9)` 위치를 찾는다.
  function findAnswerSubLabels(raw) {
    const src = String(raw || '');
    const parenMatches = [];
    const labelRe = /\((\d)\)/g;
    let m;
    while ((m = labelRe.exec(src)) !== null) {
      parenMatches.push({ idx: m.index, end: m.index + m[0].length, label: m[0] });
    }
    if (parenMatches.length > 0) return parenMatches;
    if (!/^\s*1\)/.test(src)) return [];
    const bareMatches = [];
    let brace = 0;
    let paren = 0;
    for (let i = 0; i < src.length; i += 1) {
      const ch = src[i];
      if (ch === '\\') {
        i += 1;
        continue;
      }
      if (ch === '{') {
        brace += 1;
        continue;
      }
      if (ch === '}') {
        brace = Math.max(0, brace - 1);
        continue;
      }
      if (ch === '(') {
        paren += 1;
        continue;
      }
      if (ch === ')' && paren > 0) {
        paren -= 1;
        continue;
      }
      if (brace !== 0 || paren !== 0) continue;
      const atBoundary = i === 0 || /\s/.test(src[i - 1]);
      if (!atBoundary) continue;
      const expected = String(bareMatches.length + 1);
      if (src.slice(i, i + expected.length + 1) === `${expected})`) {
        bareMatches.push({
          idx: i,
          end: i + expected.length + 1,
          label: `${expected})`,
        });
        i += expected.length;
      }
    }
    return bareMatches;
  }

  // 하위문제 라벨이 들어있는 답을 처리한다.
  //   - 라벨 자체는 수식 밖(텍스트)으로 뽑아내 그대로 렌더.
  //   - 하위답 사이는 줄바꿈 가능한 간격으로 띄워 긴 답도 칸 안에서 줄바꿈되게 한다.
  function formatAnswerWithSubLabels(raw) {
    const matches = findAnswerSubLabels(raw);
    if (matches.length === 0) return formatAnswerSegment(raw.trim());
    if (matches.length === 1) {
      const { end, label } = matches[0];
      const head = raw.slice(0, matches[0].idx).trim();
      const segment = raw.slice(end).replace(/^\s+/, '').replace(/\s+$/, '');
      return [
        head ? `${formatAnswerSegment(head)}\\hspace{0.35em}` : '',
        escapeLatexText(label),
        '\\hspace{0.33em}',
        segment ? formatAnswerSegment(segment) : '',
      ].join('');
    }

    const segments = matches.map((match, i) => {
      const nextIdx = i + 1 < matches.length ? matches[i + 1].idx : raw.length;
      return {
        label: match.label,
        value: raw.slice(match.end, nextIdx).replace(/^\s+/, '').replace(/\s+$/, ''),
      };
    });
    const prefix = [];
    if (matches[0].idx > 0) {
      const head = raw.slice(0, matches[0].idx).trim();
      if (head) prefix.push(formatAnswerSegment(head), '\\hspace{0.45em}');
    }
    const rendered = segments.map((seg) => (
      `\\mbox{${escapeLatexText(seg.label)}}\\hspace{0.3em}${seg.value ? formatAnswerSegment(seg.value) : ''}`
    ));
    return prefix.join('') + rendered.join('\\hspace{0.85em plus 0.25em minus 0.1em}');
  }

  function formatAnswerTextTex(ans) {
    let raw = String(ans || '').trim();
    if (!raw) return '-';
    raw = normalizeSpecialTokens(raw);
    // 규칙 1. 동그라미 보기 번호 단독.
    if (/^[①②③④⑤⑥⑦⑧⑨⑩]$/.test(raw)) return escapeLatexText(raw);
    // 규칙 2. 하위문제 라벨 `(N)` 또는 `N)` 이 있으면 전용 처리.
    if (findAnswerSubLabels(raw).length > 0) return formatAnswerWithSubLabels(raw);
    // 규칙 3. 단일 세그먼트.
    return formatAnswerSegment(raw);
  }

  function formatAnswerTex(ans, question) {
    // 정답이 "$40^{\circ}$" 처럼 수식 구분자째 저장돼 있으면, 아래에서 다시 $…$ 로 감싸 $$ 가 겹친다.
    const raw = stripLatexTextWrappers(String(ans || '').trim())
      .replace(/(?<!\\)\$+/g, '')
      .replace(/\\\(|\\\)/g, '')
      .replace(/\\[,;:! ]/g, ' ')
      .replace(/ {2,}/g, ' ')
      .trim();
    if (!raw) return '-';
    const markerRe = /(\[\[PB_ANSWER_FIG_[^\]]+\]\]|\[그림\]|\[\s*image\s*\])/gi;
    if (!markerRe.test(raw)) return formatAnswerTextTex(raw);
    const labelMatches = [...raw.matchAll(/\((\d)\)/g)];
    if (labelMatches.length >= 2) {
      const groups = [];
      for (let i = 0; i < labelMatches.length; i += 1) {
        const start = labelMatches[i].index;
        const end = i + 1 < labelMatches.length ? labelMatches[i + 1].index : raw.length;
        groups.push({ start, text: raw.slice(start, end).trim() });
      }
      return groups.map((group, groupIndex) => {
        markerRe.lastIndex = 0;
        const parts = [];
        let last = 0;
        let figIndex = (raw.slice(0, group.start).match(markerRe) || []).length;
        let match;
        while ((match = markerRe.exec(group.text)) !== null) {
          const before = group.text.slice(last, match.index).trim();
          if (before) parts.push(formatAnswerTextTex(before));
          parts.push(renderAnswerFigureLatex(question, figIndex));
          figIndex += 1;
          last = match.index + match[0].length;
        }
        const tail = group.text.slice(last).trim();
        if (tail) parts.push(formatAnswerTextTex(tail));
        const rendered = parts.join('\\hspace{0.45em}');
        return groupIndex === 0 ? rendered : `\\par\\vspace{0.55\\baselineskip}${rendered}`;
      }).join('');
    }
    markerRe.lastIndex = 0;
    const out = [];
    let last = 0;
    let figIndex = 0;
    let match;
    while ((match = markerRe.exec(raw)) !== null) {
      const before = raw.slice(last, match.index).trim();
      if (before) out.push(formatAnswerTextTex(before));
      out.push(renderAnswerFigureLatex(question, figIndex));
      figIndex += 1;
      last = match.index + match[0].length;
    }
    const tail = raw.slice(last).trim();
    if (tail) out.push(formatAnswerTextTex(tail));
    return out.join('\\hspace{0.45em}');
  }

  function compactAnswerTex(q, { forTable = false } = {}) {
    // 빠른정답 표는 분수를 커버할 수 있는 고정 행 높이(25pt)를 쓰므로
    // \YggSmallFrac(0.75배 display 분수)로 또렷하게 그리고, 해설 줄은 \tfrac 을 쓴다.
    return formatAnswerTex(resolveAnswer(q), q)
      .replace(/\\displaystyle\b\s*/g, '\\textstyle ')
      .replace(/\\dfrac\b/g, forTable ? '\\YggSmallFrac' : '\\tfrac');
  }
  function quickAnswerItemTex(q) {
    const rawNum = String(q?.question_number || '?').replace(/\.$/, '').trim() || '?';
    const num = escapeLatexText(rawNum);
    const rawAns = resolveAnswer(q);
    const answer = compactAnswerTex(q, { forTable: true });
    const hasVertical = /\\par\b|\\begin\{|\\includegraphics|\\raisebox/.test(answer);
    if (hasVertical) {
      return `\\YggQaLongParItem{${num}}{${answer}}`;
    }
    const subCount = findAnswerSubLabels(rawAns).length;
    const figCount = (rawAns.match(/\[\[PB_ANSWER_FIG_[^\]]+\]\]|\[그림\]|\[\s*image\s*\]/gi) || []).length;
    if (figCount >= 1 || subCount >= 2) {
      return `\\YggQaForceLongItem{${num}}{${answer}}`;
    }
    return `\\YggQaAutoItem{${num}}{${answer}}`;
  }
  function explanationOf(q) {
    const meta = q?.meta && typeof q.meta === 'object' ? q.meta : {};
    const raw = [
      q?.explanation,
      q?.solution_transcribed,
      meta.solution_transcribed,
      meta.explanation,
      q?.reviewer_notes,
      meta.reviewer_notes,
    ].map((value) => String(value || '').trim()).find((value) => (
      value && !/^(?:-|—|\(미기입\)|미기입|\(검수 메모 없음\)|없음)$/.test(value)
    ));
    return raw || '';
  }
  function renderExplanationParagraph(paragraph, equations) {
    // 해설에 들어 있는 array/tabular 의 {|c|c|} 는 절댓값 세로선이 아니다.
    // smartTexLine 에 통째로 넘기면 표 머리줄이 깨져 컴파일이 멈춘다.
    const envRe = /\\begin\{(array|tabular|cases|aligned|alignedat|gathered|matrix|pmatrix|bmatrix|Bmatrix|vmatrix|Vmatrix|smallmatrix)\}[\s\S]*?\\end\{\1\}/g;
    const parts = [];
    let last = 0;
    let match;
    const edge = (fragment, side) => {
      let value = String(fragment || '');
      // $ 가 짝이 맞는 조각("…\end{cases}$ $\cdots$ ㉠" 의 뒷부분)은 온전한 식들이므로 가장자리 $ 를 벗기지 않는다.
      //   벗기면 "\cdots$ ㉠" 처럼 짝이 어긋나 컴파일이 멈춘다(2023 고3 7월 미적분 30번 해설).
      const paired = (value.match(/(?<!\\)\$/g) || []).length % 2 === 0;
      if (side !== 'start') value = value.replace(paired ? /(?:\\\]|\\\))+\s*$/g : /(?:\\\]|\\\)|\$)+\s*$/g, '');
      if (side !== 'end') value = value.replace(paired ? /^\s*(?:\\\[|\\\()+/g : /^\s*(?:\\\[|\\\(|\$)+/g, '');
      return value.trim();
    };
    const dollarRe = /(?<!\\)\$/g;
    while ((match = envRe.exec(paragraph)) !== null) {
      let beforeRaw = paragraph.slice(last, match.index);
      let end = match.index + match[0].length;
      let lhs = '';
      let rhs = '';
      // "$a_n=\begin{cases}…\end{cases}$" 처럼 한 식 안에서 좌변 뒤에 표·경우 나누기가 오면 여는 $ 가 짝 없이 남아
      // 컴파일이 멈춘다. 그 $ 부터 닫는 $ 까지를 한 식으로 보고 좌변·우변을 블록에 붙인다.
      const opens = [...beforeRaw.matchAll(dollarRe)];
      if (opens.length % 2 === 1) {
        const open = opens[opens.length - 1].index;
        lhs = beforeRaw.slice(open + 1).trim();
        beforeRaw = beforeRaw.slice(0, open);
        const close = paragraph.slice(end).search(dollarRe);
        if (close >= 0) {
          rhs = paragraph.slice(end, end + close).trim();
          end += close + 1;
          envRe.lastIndex = end;
        }
      }
      const before = edge(beforeRaw, 'end');
      if (before) parts.push(smartTexLine(before, equations));
      const env = `${lhs}${match[0]}${rhs}`.replace(/(?<!\\)%/g, '\\%');
      // 마크다운 표에서 만든 줄 있는 표는 아래 글줄이 밑줄에 붙지 않게 조금 띄운다.
      const tableGap = env.includes(MARKDOWN_TABLE_STRUT) ? '\\vspace{0.3em}' : '';
      parts.push(`\\par\\noindent\\adjustbox{max width=\\linewidth}{$\\displaystyle ${env}$}\\par${tableGap}`);
      last = end;
    }
    // 표·행렬이 없으면 문단을 그대로 넘긴다(앞머리 $ 를 벗기면 "$\angle x$ (엇각)" 의 $ 짝이 어긋난다).
    if (last === 0) return smartTexLine(paragraph, equations);
    const tail = edge(paragraph.slice(last), 'start');
    if (tail) parts.push(smartTexLine(tail, equations));
    if (parts.length === 0) return smartTexLine(paragraph, equations);
    return parts.filter(Boolean).join('\n');
  }
  function explanationBody(q, text) {
    const specs = explanationFigureSpecs(q);
    const figures = explanationFigureIncludes(q, options.explanationCardOnly === true);
    const items = String(placeExplanationFigureTokens(explanationMarkdownTablesToArray(text), figures.length, specs) || '')
      .replace(/\r\n/g, '\n')
      .replace(/\[문단(?::[^\]]*)?\]/g, '\n\n')
      .split(/\n{2,}/)
      .filter((paragraph) => paragraph.replace(EXPLANATION_SAME_LINE, '').trim())
      .map((paragraph) => {
        const fig = /^\s*@@YGGEXPLFIG(\d+)@@\s*$/.exec(paragraph);
        return fig ? { fig: Number(fig[1]) } : { raw: paragraph };
      });
    const flat = (raw) => String(raw || '').replace(EXPLANATION_SAME_LINE, '').replace(/\s+/g, ' ').trim();
    // 그림 바로 뒤 같은 줄 글(SAME 표시 문단의 첫 줄)을 떼어 내고 나머지는 그 자리에 남긴다.
    const takeSameLine = (k) => {
      const it = items[k];
      if (!it || it.fig != null || !it.raw.trimStart().startsWith(EXPLANATION_SAME_LINE)) return '';
      const body = it.raw.trimStart().slice(EXPLANATION_SAME_LINE.length);
      const nl = body.indexOf('\n');
      const line = nl < 0 ? body : body.slice(0, nl);
      const rest = nl < 0 ? '' : body.slice(nl + 1);
      if (rest.trim()) it.raw = rest;
      else items.splice(k, 1);
      return flat(line);
    };
    const equations = Array.isArray(q?.equations) ? q.equations : [];
    const resolveInline = (tex) => tex.replace(/[\ue100-\ue1ff]/g, (token) => {
        const f = specs[token.charCodeAt(0) - EXPLANATION_INLINE_CODE];
        return f?.placement === 'inline' ? inlineTextFigureTex(f.path, f.heightEm) : token;
    });
    const paragraphTex = (raw) => resolveInline(renderExplanationParagraph(raw, equations));
    const blocks = [];
    let textSince = 0;
    // 마지막으로 찍은 글 문단의 items 순번과 blocks 순번(가로 묶음 첫 그림 앞 이름표를 되찾는 데 쓴다).
    let lastTextBlock = { item: -1, block: -1 };
    for (let k = 0; k < items.length; k += 1) {
      const item = items[k];
      if (item.fig == null) {
        const tex = paragraphTex(flat(item.raw));
        if (tex) {
          lastTextBlock = { item: k, block: blocks.length };
          blocks.push(tex);
        }
        continue;
      }
      const i = item.fig;
      const spec = specs[i];
      let rowSize = 0;
      while (spec?.row != null && specs[i + rowSize]?.row === spec.row) rowSize += 1;
      if (rowSize >= 2) {
        // 가로 묶음 그림 사이에 낀 짧은 글: 이름표("(ⅱ) $a<0$" 한 줄씩, 첫 그림 앞에도 있다)는 그 뒤 그림의 위 이름표로,
        //   그림 밑 설명(한두 줄씩, 마지막 그림 뒤에도 같은 줄 수)은 그 앞 그림의 설명으로 옮긴다. 글이 사이에 남으면
        //   묶음이 풀려 그림이 세로로 쌓인다(2018 고3 7월 가형 30번·2023 고3 7월 공통 22번 해설).
        const shortText = (it) => (it && it.fig == null && !it.raw.trimStart().startsWith(EXPLANATION_SAME_LINE)
          && flat(it.raw).length <= 40 && !/\n\s*\n/.test(it.raw.trim()) ? flat(it.raw) : '');
        const moved = new Map();
        let labelRow = false;
        {
          const gaps = [];
          let pos = k + 1;
          let ok = true;
          for (let m = 1; m < rowSize && ok; m += 1) {
            const gap = [];
            while (items[pos] && items[pos].fig == null) { gap.push(pos); pos += 1; }
            ok = items[pos]?.fig === i + m && gap.length >= 1 && gap.length <= 2 && gap.every((p) => shortText(items[p]));
            gaps.push(gap);
            pos += 1;
          }
          const n = ok ? gaps[0].length : 0;
          if (ok && gaps.every((gap) => gap.length === n)) {
            const prev = items[k - 1];
            const tail = [];
            for (let p = pos; tail.length < n && shortText(items[p]); p += 1) tail.push(p);
            const labelFirst = n === 1 && shortText(prev) && lastTextBlock.item === k - 1;
            if (labelFirst) {
              labelRow = true;
              moved.set(0, shortText(prev));
              gaps.forEach((gap, g) => moved.set(g + 1, shortText(items[gap[0]])));
              blocks.splice(lastTextBlock.block, 1);
            } else if (tail.length === n) {
              gaps.forEach((gap, g) => moved.set(g, gap.map((p) => shortText(items[p])).join(' ')));
              moved.set(rowSize - 1, tail.map((p) => shortText(items[p])).join(' '));
            }
            if (moved.size > 0) {
              const drop = new Set([...gaps.flat(), ...(labelFirst ? [] : tail)]);
              for (const p of [...drop].sort((a, b) => b - a)) items.splice(p, 1);
            }
          }
        }
        const cells = [];
        for (let m = 0; m < rowSize; m += 1) {
          if (m > 0) {
            if (items[k + 1]?.fig !== i + m) break;
            k += 1;
          }
          const head = labelRow ? moved.get(m) || '' : '';
          const caption = (labelRow ? '' : moved.get(m)) || takeSameLine(k + 1);
          const f = specs[i + m];
          cells.push({
            include: `\\includegraphics[width=${f.widthEm.toFixed(2)}em,keepaspectratio]{${f.path}}`,
            captionTex: caption ? resolveInline(smartTexLine(caption, equations)) : '',
            headTex: head ? resolveInline(smartTexLine(head, equations)) : '',
          });
        }
        blocks.push(figureRowTex(cells));
      } else if (spec?.placement === 'right' || spec?.placement === 'left') {
        // 옆 그림은 앞 풀이 글과 나란히 둔다. 앞 글이 없으면 뒤 글(같은 줄 글이 있으면 그 줄, 없으면 다음 그림 앞까지)과 둔다.
        let textTex = '';
        if (blocks.length > textSince) {
          const start = spec.sideParagraphs ? Math.max(textSince, blocks.length - spec.sideParagraphs) : textSince;
          textTex = blocks.splice(start).join('\\par\\vspace{0.25em}\n');
        } else {
          const line = takeSameLine(k + 1);
          if (line) {
            textTex = paragraphTex(line);
          } else {
            const after = [];
            while (items[k + 1] && items[k + 1].fig == null) {
              k += 1;
              const tex = paragraphTex(flat(items[k].raw));
              if (tex) after.push(tex);
            }
            textTex = after.join('\\par\\vspace{0.25em}\n');
          }
        }
        blocks.push(textTex ? explanationSideBySideTex(textTex, spec) : figures[i]);
      } else if (figures[i]) {
        blocks.push(figures[i]);
      }
      textSince = blocks.length;
    }
    const body = blocks.join('\\par\\vspace{0.25em}\n');
    if (!body) return '';
    // 전사본에 닫는 $ 가 하나 더 있으면 $\displaystyle 7$$이다 가 되어 컴파일이 멈춘다.
    // 바로 뒤에 다음 식이 이어지는 "$\displaystyle \text{(1)}\;$$\displaystyle b_2$" 는 짝이 맞는 것이므로 그대로 둔다.
    return body.replace(/(\$\\displaystyle [^$]*)\$\$+(?!\\displaystyle )/g, '$1$');
  }
  // [정답] 라벨 바로 오른쪽에 진한 정답을 붙이고, 해설이 있으면 다음 줄에 번호 너비만큼 들여 쓴다.
  function explanationEntry(q) {
    const num = escapeLatexText(String(q?.question_number || '?'));
    const answer = compactAnswerTex(q);
    const body = explanationBody(q, explanationOf(q));
    const lines = [
      `\\setbox1=\\hbox{\\textbf{${num}.}\\hspace{0.42em}}%`,
      '\\setbox2=\\hbox{\\copy1\\textbf{[정답]}\\hspace{0.45em}}%',
      '{\\setlength{\\leftskip}{\\wd2}\\setlength{\\parindent}{-\\wd2}\\indent\\box2{\\setlength{\\parindent}{0pt}\\bfseries\\boldmath '
        + `${answer}}\\par}`,
    ];
    if (!body) return `${lines.join('\n')}\\vspace{0.85em}`;
    lines.push(
      '\\nopagebreak\\vspace{0.30em}',
      '{\\setlength{\\leftskip}{\\wd1}\\setlength{\\parindent}{0pt}\\noindent',
      `${body}\\par}`,
      '\\vspace{1.20em}',
    );
    return lines.join('\n');
  }

  // 문항번호는 연한 회색 별도 셀(마침표 제외, Pretendard)에 가운데 정렬하고,
  // 답안 셀은 분수까지 커버하는 넉넉한 고정 높이(25pt)를 기본으로 하되
  // 2줄 이상 긴 수식 등 어쩔 수 없는 경우에만 높이를 자연스럽게 늘린다.
  // 기본(4열) 답안 셀을 1줄로 넘어서는 수식(예: x=-2)은 TeX 실측 폭 비교로
  // 즉시 긴수식(단독 행 차지)으로 승격하고, 긴수식만 전폭을 넘을 때 2줄 이상으로 줄바꿈한다.
  const itemLines = qs.map((q) => quickAnswerItemTex(q));
  const table = [
    '\\begingroup',
    '\\ifdefined\\YggQaSlotWd\\else',
    '\\newdimen\\YggQaSlotWd',
    '\\newdimen\\YggQaNumWd',
    '\\newdimen\\YggQaAnsPad',
    '\\newdimen\\YggQaRuleWd',
    '\\newdimen\\YggQaShortAnsInnerWd',
    '\\newdimen\\YggQaLongAnsInnerWd',
    '\\newdimen\\YggQaMinRowHt',
    '\\newdimen\\YggQaVertPad',
    '\\newdimen\\YggQaRowHt',
    '\\newcount\\YggQaShortCnt',
    '\\newcount\\YggQaRowIdx',
    '\\newbox\\YggQaBoxA',
    '\\newbox\\YggQaBoxB',
    '\\newbox\\YggQaBoxC',
    '\\newbox\\YggQaBoxD',
    '\\fi',
    '\\setstretch{1.0}',
    '\\fontsize{10pt}{13.5pt}\\selectfont',
    '\\binoppenalty=700',
    '\\relpenalty=500',
    '\\setlength{\\parskip}{0pt}',
    '\\setlength{\\parindent}{0pt}',
    '\\setlength{\\lineskip}{0pt}',
    '\\setlength{\\lineskiplimit}{-\\maxdimen}',
    '\\setlength{\\YggQaRuleWd}{0.4pt}',
    '\\setlength{\\YggQaSlotWd}{\\dimexpr(\\linewidth-5\\YggQaRuleWd)/4\\relax}',
    '\\setlength{\\YggQaNumWd}{19.5pt}',
    '\\setlength{\\YggQaAnsPad}{6pt}',
    '\\setlength{\\YggQaShortAnsInnerWd}{\\dimexpr\\YggQaSlotWd-\\YggQaNumWd-2\\YggQaAnsPad\\relax}',
    '\\setlength{\\YggQaLongAnsInnerWd}{\\dimexpr 4\\YggQaSlotWd+3\\YggQaRuleWd-\\YggQaNumWd-2\\YggQaAnsPad\\relax}',
    '\\setlength{\\YggQaMinRowHt}{24.5pt}',
    '\\setlength{\\YggQaVertPad}{4.5pt}',
    '\\YggQaShortCnt=0\\relax',
    '\\YggQaRowIdx=0\\relax',
    '\\def\\YggQaUpdateRowHt#1{%',
    '\\ifdim\\dimexpr\\ht#1+2\\YggQaVertPad\\relax>\\YggQaRowHt',
    '\\setlength{\\YggQaRowHt}{\\dimexpr\\ht#1+2\\YggQaVertPad\\relax}%',
    '\\fi',
    '}%',
    '\\def\\YggQaRenderCell#1#2#3{%',
    '\\hbox to \\YggQaNumWd{%',
    '\\rlap{\\textcolor{black!16}{\\vrule width \\YggQaNumWd height \\YggQaRowHt depth 0pt}}%',
    '\\vbox to \\YggQaRowHt{\\vfill\\hbox to \\YggQaNumWd{\\hss{\\YggPretendardRegular\\YggPretendardRegularHangul\\bfseries\\fontsize{9.5pt}{11pt}\\selectfont #1}\\hss}\\kern0pt\\vfill}%',
    '\\hss\\textcolor{black!28}{\\vrule width 0.3pt height \\YggQaRowHt depth 0pt}}%',
    '\\hbox to \\dimexpr #3\\YggQaSlotWd+#3\\YggQaRuleWd-\\YggQaRuleWd-\\YggQaNumWd\\relax{%',
    '\\hspace{\\YggQaAnsPad}%',
    '\\vbox to \\YggQaRowHt{\\vfill\\box#2\\vfill}%',
    '\\hss}%',
    '}%',
    '\\def\\YggQaEmitRowBody#1{%',
    '\\ifnum\\YggQaRowIdx>0\\relax',
    '\\ifnum\\YggQaRowIdx=1\\relax\\nopagebreak\\else\\penalty0\\fi',
    '\\vskip-\\YggQaRuleWd\\relax',
    '\\fi',
    '\\nointerlineskip',
    '\\vbox{%',
    '\\ifnum\\YggQaRowIdx=0\\relax',
    '\\hbox to \\linewidth{\\textcolor{black!65}{\\vrule width \\linewidth height 0.75pt depth 0pt}}%',
    '\\else',
    '\\hbox to \\linewidth{\\textcolor{black!55}{\\vrule width \\linewidth height \\YggQaRuleWd depth 0pt}}%',
    '\\fi',
    '\\nointerlineskip',
    '\\hbox to \\linewidth{%',
    '\\textcolor{black!55}{\\vrule width \\YggQaRuleWd height \\YggQaRowHt depth 0pt}%',
    '#1%',
    '\\hss\\textcolor{black!55}{\\vrule width \\YggQaRuleWd height \\YggQaRowHt depth 0pt}%',
    '}%',
    '\\nointerlineskip',
    '\\hbox to \\linewidth{\\textcolor{black!55}{\\vrule width \\linewidth height \\YggQaRuleWd depth 0pt}}%',
    '}\\par',
    '\\advance\\YggQaRowIdx by 1\\relax',
    '}%',
    '\\def\\YggQaFlushShorts{%',
    '\\ifnum\\YggQaShortCnt>0\\relax',
    '\\setlength{\\YggQaRowHt}{\\YggQaMinRowHt}%',
    '\\YggQaUpdateRowHt\\YggQaBoxA',
    '\\ifnum\\YggQaShortCnt>1\\relax\\YggQaUpdateRowHt\\YggQaBoxB\\fi',
    '\\ifnum\\YggQaShortCnt>2\\relax\\YggQaUpdateRowHt\\YggQaBoxC\\fi',
    '\\ifnum\\YggQaShortCnt>3\\relax\\YggQaUpdateRowHt\\YggQaBoxD\\fi',
    '\\YggQaEmitRowBody{%',
    '\\ifcase\\YggQaShortCnt',
    '\\or',
    '\\YggQaRenderCell{\\YggQaNumA}{\\YggQaBoxA}{4}%',
    '\\or',
    '\\YggQaRenderCell{\\YggQaNumA}{\\YggQaBoxA}{1}%',
    '\\textcolor{black!55}{\\vrule width \\YggQaRuleWd height \\YggQaRowHt depth 0pt}%',
    '\\YggQaRenderCell{\\YggQaNumB}{\\YggQaBoxB}{3}%',
    '\\or',
    '\\YggQaRenderCell{\\YggQaNumA}{\\YggQaBoxA}{1}%',
    '\\textcolor{black!55}{\\vrule width \\YggQaRuleWd height \\YggQaRowHt depth 0pt}%',
    '\\YggQaRenderCell{\\YggQaNumB}{\\YggQaBoxB}{1}%',
    '\\textcolor{black!55}{\\vrule width \\YggQaRuleWd height \\YggQaRowHt depth 0pt}%',
    '\\YggQaRenderCell{\\YggQaNumC}{\\YggQaBoxC}{2}%',
    '\\else',
    '\\YggQaRenderCell{\\YggQaNumA}{\\YggQaBoxA}{1}%',
    '\\textcolor{black!55}{\\vrule width \\YggQaRuleWd height \\YggQaRowHt depth 0pt}%',
    '\\YggQaRenderCell{\\YggQaNumB}{\\YggQaBoxB}{1}%',
    '\\textcolor{black!55}{\\vrule width \\YggQaRuleWd height \\YggQaRowHt depth 0pt}%',
    '\\YggQaRenderCell{\\YggQaNumC}{\\YggQaBoxC}{1}%',
    '\\textcolor{black!55}{\\vrule width \\YggQaRuleWd height \\YggQaRowHt depth 0pt}%',
    '\\YggQaRenderCell{\\YggQaNumD}{\\YggQaBoxD}{1}%',
    '\\fi',
    '}%',
    '\\YggQaShortCnt=0\\relax',
    '\\fi',
    '}%',
    '\\def\\YggQaPushShort#1{%',
    '\\advance\\YggQaShortCnt by 1\\relax',
    '\\ifcase\\YggQaShortCnt',
    '\\or \\def\\YggQaNumA{#1}\\setbox\\YggQaBoxA=\\box0\\relax',
    '\\or \\def\\YggQaNumB{#1}\\setbox\\YggQaBoxB=\\box0\\relax',
    '\\or \\def\\YggQaNumC{#1}\\setbox\\YggQaBoxC=\\box0\\relax',
    '\\else \\def\\YggQaNumD{#1}\\setbox\\YggQaBoxD=\\box0\\relax\\YggQaFlushShorts',
    '\\fi',
    '}%',
    '\\def\\YggQaEmitLongBox#1{%',
    '\\YggQaFlushShorts',
    '\\def\\YggQaNumA{#1}%',
    '\\setbox\\YggQaBoxA=\\box0\\relax',
    '\\setlength{\\YggQaRowHt}{\\YggQaMinRowHt}%',
    '\\YggQaUpdateRowHt\\YggQaBoxA',
    '\\YggQaEmitRowBody{\\YggQaRenderCell{\\YggQaNumA}{\\YggQaBoxA}{4}}%',
    '}%',
    '\\long\\def\\YggQaLongParItem#1#2{%',
    '\\setbox0=\\vbox{%',
    '\\hsize=\\YggQaLongAnsInnerWd',
    '\\linewidth=\\hsize',
    '\\raggedright',
    '\\setlength{\\parindent}{0pt}%',
    '\\setlength{\\parskip}{0pt}%',
    '\\setstretch{1.0}%',
    '\\fontsize{10pt}{13.5pt}\\selectfont',
    '\\binoppenalty=700\\relpenalty=500\\relax',
    '\\noindent #2\\par\\kern0pt',
    '}%',
    '\\YggQaEmitLongBox{#1}%',
    '}%',
    '\\long\\def\\YggQaForceLongItem#1#2{%',
    '\\setbox0=\\hbox{\\setstretch{1.0}\\fontsize{10pt}{13.5pt}\\selectfont #2}%',
    '\\ifdim\\wd0>\\YggQaLongAnsInnerWd',
    '\\YggQaLongParItem{#1}{#2}%',
    '\\else',
    '\\setbox0=\\vbox{\\box0\\kern0pt}%',
    '\\YggQaEmitLongBox{#1}%',
    '\\fi',
    '}%',
    '\\long\\def\\YggQaAutoItem#1#2{%',
    '\\setbox0=\\hbox{\\setstretch{1.0}\\fontsize{10pt}{13.5pt}\\selectfont #2}%',
    '\\ifdim\\wd0>\\YggQaShortAnsInnerWd',
    '\\ifdim\\wd0>\\YggQaLongAnsInnerWd',
    '\\YggQaLongParItem{#1}{#2}%',
    '\\else',
    '\\setbox0=\\vbox{\\box0\\kern0pt}%',
    '\\YggQaEmitLongBox{#1}%',
    '\\fi',
    '\\else',
    '\\setbox0=\\vbox{\\box0\\kern0pt}%',
    '\\YggQaPushShort{#1}%',
    '\\fi',
    '}%',
    itemLines.join('\n'),
    '\\YggQaFlushShorts',
    '\\nopagebreak\\vskip-\\YggQaRuleWd\\relax\\nointerlineskip',
    '\\hbox to \\linewidth{\\textcolor{black!65}{\\vrule width \\linewidth height 0.75pt depth 0pt}}\\par',
    '\\endgroup',
  ].join('\n');
  const heading = [
    ...(quickAnswerTopText
      ? [
        `{\\setstretch{1.0}\\fontsize{16pt}{20pt}\\selectfont\\color{black!62}\\YggPretendardRegular\\YggPretendardRegularHangul ${escapeLatexText(quickAnswerTopText)}}\\par\\nopagebreak`,
        '\\vspace{6pt}\\nopagebreak',
      ]
      : []),
    '{\\setstretch{1.0}\\YggPretendard\\YggPretendardHangul\\fontsize{16pt}{20pt}\\selectfont\\bfseries 빠른정답}\\par\\nopagebreak',
    '\\vspace{6pt}\\nopagebreak',
  ].join('\n');
  const explanationHeading = [
    '\\par\\vspace{14pt}\\penalty-300',
    '{\\setstretch{1.0}\\YggPretendard\\YggPretendardHangul\\fontsize{16pt}{20pt}\\selectfont\\bfseries 해설}\\par\\nopagebreak',
    '\\vspace{3.5pt}\\nopagebreak',
    '{\\color{black!55}\\hrule height 0.8pt}\\par\\nopagebreak',
    '\\vspace{8pt}\\nopagebreak',
  ].join('\n');

  const pageWidth = '210mm-28mm';
  // 검수용 해설 카드: 해설지의 한 단과 같은 폭·글자 크기·수식 줄바꿈으로 해설 항목만 찍는다.
  //   쪽 설정·빠른정답 표·'해설' 제목은 넣지 않는다. 아래 해설 묶음과 조판 설정이 같아야 한다.
  if (options.explanationCardOnly === true) {
    return [
      `\\noindent\\begin{minipage}[t]{\\dimexpr(${pageWidth}-1.7em)/2\\relax}`,
      '\\parindent=0pt\\parskip=0pt\\raggedright',
      '\\setstretch{1.24}\\fontsize{10pt}{14pt}\\selectfont\\binoppenalty=700\\relpenalty=500',
      qs.map((q) => explanationEntry(q)).join('\n'),
      '\\end{minipage}',
    ].join('\n');
  }
  const omitQuickAnswerTable = options.omitQuickAnswerTable === true;
  const page = [
    '\\clearpage',
    // 빠른정답·해설 묶음은 본문과 별도 부록이므로 첫 장부터 1쪽으로 다시 센다.
    '\\setcounter{page}{1}',
    // 시험지 overlay 는 끄고, 쪽번호만 남긴다. 플래그는 이 페이지부터 문서 끝까지 유지한다.
    '\\global\\quickanswerpagetrue',
    '\\global\\mocktitlepagefalse',
    // newgeometry 는 용지 크기를 바꾸지 못하므로 본문 폭만 맞춘 뒤 미디어 박스를 A4 로 덮는다.
    // 짝수 쪽에서도 제본 여백 때문에 오른쪽으로 밀리지 않게 한다.
    '\\ifdefined\\YggQuickAnswerColWd\\else\\newdimen\\YggQuickAnswerColWd\\fi',
    `\\setlength{\\YggQuickAnswerColWd}{\\dimexpr${pageWidth}\\relax}`,
    '\\YggNewGeometryNoClear{layoutwidth=210mm,layoutheight=297mm,left=14mm,textwidth=\\YggQuickAnswerColWd,top=15mm,bottom=16mm,headheight=12pt,headsep=0pt,footskip=10mm}',
    '\\setlength{\\paperwidth}{210mm}',
    '\\setlength{\\paperheight}{297mm}',
    '\\setlength{\\pdfpagewidth}{210mm}',
    '\\setlength{\\pdfpageheight}{297mm}',
    '\\setlength{\\evensidemargin}{\\oddsidemargin}',
    '\\setlength{\\headwidth}{\\textwidth}',
    '\\fancypagestyle{yggquickanswer}{%',
    '\\fancyhf{}%',
    '\\fancyfoot[C]{\\normalsize\\thepage}%',
    ...(showAssignmentFooter && quickAnswerAcademyName
      ? [`\\fancyfoot[LO]{{\\YggPretendardRegular\\YggPretendardRegularHangul\\fontsize{9.8pt}{11pt}\\selectfont ${quickAnswerAcademyName}}}%`]
      : []),
    ...(showAssignmentFooter && quickAnswerAssignmentName
      ? [`\\fancyfoot[RE]{{\\fontsize{9.8pt}{11pt}\\selectfont ${quickAnswerAssignmentName}}}%`]
      : []),
    '\\renewcommand{\\headrulewidth}{0pt}%',
    '\\renewcommand{\\footrulewidth}{0pt}%',
    '}',
    '\\pagestyle{yggquickanswer}',
    '\\thispagestyle{yggquickanswer}',
    '\\raggedbottom',
    '\\raggedright',
  ];
  if (omitQuickAnswerTable) {
    if (!includeExplanation) return '';
    return [
      ...page,
      '\\setlength{\\columnsep}{1.7em}',
      '\\setlength{\\columnseprule}{0pt}',
      '\\begin{multicols*}{2}',
      explanationHeading,
      '\\begingroup',
      '\\parindent=0pt\\parskip=0pt\\raggedright',
      '\\setstretch{1.24}\\fontsize{10pt}{14pt}\\selectfont\\binoppenalty=700\\relpenalty=500',
      qs.map((q) => explanationEntry(q)).join('\n'),
      '\\endgroup',
      '\\end{multicols*}',
    ].join('\n');
  }
  if (!includeExplanation) {
    return [
      ...page,
      '\\setlength{\\columnsep}{1.7em}',
      '\\setlength{\\columnseprule}{0pt}',
      '\\begin{multicols*}{2}',
      heading,
      table,
      '\\end{multicols*}',
    ].join('\n');
  }
  // 정답표가 끝나면 바로 아래에 '해설' 타이틀을 붙이고 같은 단에서 해설을 이어 그린다.
  return [
    ...page,
    '\\setlength{\\columnsep}{1.7em}',
    '\\setlength{\\columnseprule}{0.4pt}',
    '\\renewcommand{\\columnseprulecolor}{\\color{black!55}}',
    '\\begin{multicols*}{2}',
    heading,
    table,
    explanationHeading,
    '\\begingroup',
    '\\parindent=0pt\\parskip=0pt\\raggedright',
    '\\setstretch{1.24}\\fontsize{10pt}{14pt}\\selectfont\\binoppenalty=700\\relpenalty=500',
    qs.map((q) => explanationEntry(q)).join('\n'),
    '\\endgroup',
    '\\end{multicols*}',
  ].join('\n');
}

function parsePageColumnOverrides(raw) {
  if (!Array.isArray(raw)) return {};
  const out = {};
  for (const entry of raw) {
    const pageIdx = Number(entry?.pageIndex ?? entry?.page ?? entry?.pageNo ?? -1);
    const left = Number(entry?.left ?? entry?.leftCount ?? entry?.col1 ?? -1);
    const right = Number(entry?.right ?? entry?.rightCount ?? entry?.col2 ?? -1);
    if (pageIdx < 1 || left < 0 || right < 0) continue;
    out[pageIdx - 1] = { left: Math.max(1, left), right: Math.max(0, right) };
  }
  return out;
}

// ─── 측정 패스 문서 생성 ───
//
// 본문 렌더와 동일한 preamble/폰트/컬럼폭 조건으로 각 visual block(문항·세트그룹)을
// 조판해 실제 높이(\ht+\dp)를 `\jobname.hgt` 파일에 기록한다. 페이지는 생성하지 않는다.
//
// 기록 형식 (한 줄에 하나):
//   COLW:<pt>pt        — 컬럼 폭 (참고용)
//   NORMALH:<pt>pt     — 일반 페이지 \textheight
//   TITLEH:<pt>pt      — 제목페이지 geometry 의 \textheight
//   Q<i>:<ht>pt:<dp>pt — visualQList[i] 의 조판 높이/깊이
function buildSlotMeasureDocumentLatex(visualQList, {
  preamble,
  paper,
  isAssignmentProfile,
  isGyeongsinProfile = false,
  isNeunginProfile = false,
  isDaeryunProfile = false,
  isDongdoProfile = false,
  isSoseonProfile = false,
  isOseongProfile = false,
  isJeonghwaProfile = false,
  isHwanggeumProfile = false,
  effectiveStemSizePt,
  assignmentAboveNumberFontPt,
  hideQuestionNumber,
  questionNumberPlacement,
  questionNumberFormat,
  includeQuestionScore,
  questionScoreByQuestionId,
}) {
  const parts = [preamble];
  parts.push('\\begin{document}');
  if (isAssignmentProfile) {
    const leadPt = Math.max(effectiveStemSizePt * 1.18, effectiveStemSizePt + 1).toFixed(2);
    parts.push(`\\fontsize{${effectiveStemSizePt.toFixed(2)}pt}{${leadPt}pt}\\selectfont`);
  }
  parts.push('\\raggedright');
  parts.push('\\lineskiplimit=0.4em\\lineskip=1.2em\n');
  if (isGyeongsinProfile || isDaeryunProfile || isDongdoProfile || isSoseonProfile || isOseongProfile || isJeonghwaProfile || isHwanggeumProfile) {
    parts.push('\\global\\setlength{\\gyeongsinColFrameW}{\\dimexpr 0.5\\linewidth+14pt\\relax}');
  }
  parts.push('\\newwrite\\YggSlotHgtOut');
  parts.push('\\immediate\\openout\\YggSlotHgtOut=\\jobname.hgt');
  parts.push('\\newbox\\YggSlotMeasureBox');
  parts.push('\\immediate\\write\\YggSlotHgtOut{COLW:\\the\\dimexpr 0.4775\\linewidth-4pt\\relax}');
  parts.push('\\immediate\\write\\YggSlotHgtOut{NORMALH:\\the\\textheight}');
  // 단일 문항 크롭용 — 일반 페이지에서 본문 텍스트 영역이 시작하는 절대 좌표.
  // (종이 상단/좌측 가장자리 기준. 크롭 시 상단 여백·헤더 영역을 제외하는 데 쓴다.)
  parts.push('\\immediate\\write\\YggSlotHgtOut{BODYTOP:\\the\\dimexpr 1in+\\voffset+\\topmargin+\\headheight+\\headsep\\relax}');
  parts.push('\\immediate\\write\\YggSlotHgtOut{BODYLEFT:\\the\\dimexpr 1in+\\hoffset+\\oddsidemargin\\relax}');
  // 제목페이지 geometry 의 textheight 도 측정 (buildDocumentTexSource 의 titleGeom 과 동일 값).
  const titleTopMm = isAssignmentProfile ? '36.81mm' : '52.59mm';
  const titleHeadSepPt = isAssignmentProfile ? '27.08pt' : '38.68pt';
  const titleHMargin = isAssignmentProfile ? '11.34mm' : '14mm';
  const titleGeom = isGyeongsinProfile
    ? gyeongsinTitlePaperGeometry(paper)
    : (isNeunginProfile
        ? neunginPaperGeometry(paper)
        : (isDaeryunProfile
            ? daeryunTitlePaperGeometry(paper)
            : (isDongdoProfile
                ? dongdoTitlePaperGeometry(paper)
                : (isSoseonProfile
                    ? soseonTitlePaperGeometry(paper)
                    : (isOseongProfile
                        ? oseongTitlePaperGeometry(paper)
                        : (isJeonghwaProfile
                            ? jeonghwaPaperGeometry(paper)
                            : (isHwanggeumProfile
                                ? gyeongsinPaperGeometry(paper)
                                : geometryPaperOption(paper)
                                  + `,hmargin=${titleHMargin},top=${titleTopMm},bottom=20mm,headheight=72pt,headsep=${titleHeadSepPt}`)))))));
  parts.push(`\\YggNewGeometryNoClear{${titleGeom}}`);
  parts.push('\\immediate\\write\\YggSlotHgtOut{TITLEH:\\the\\textheight}');
  parts.push('\\YggRestoreGeometryNoClear');
  visualQList.forEach((q, i) => {
    const body = renderOneQuestion(q, {
      showQuestionNumber: !hideQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      stemSizePt: effectiveStemSizePt,
      aboveNumberFontPtOverride: assignmentAboveNumberFontPt,
      includeQuestionScore,
      questionScoreByQuestionId,
      sectionLabel: null,
      layoutColumns: 2,
      isGyeongsinProfile,
      isNeunginProfile,
      isDaeryunProfile,
      isDongdoProfile,
      isSoseonProfile,
      isOseongProfile,
      isJeonghwaProfile,
      isHwanggeumProfile,
    });
    parts.push('\\setbox\\YggSlotMeasureBox=\\hbox{\\begin{minipage}[t]{\\dimexpr 0.4775\\linewidth-4pt\\relax}');
    parts.push(body);
    parts.push('\\end{minipage}}');
    parts.push(`\\immediate\\write\\YggSlotHgtOut{Q${i}:\\the\\ht\\YggSlotMeasureBox:\\the\\dp\\YggSlotMeasureBox}`);
  });
  parts.push('\\immediate\\closeout\\YggSlotHgtOut');
  parts.push('\\end{document}');
  return parts.join('\n');
}

// 문서 조판에 실제로 투입되는 "시각적 문항 목록" 을 만든다.
//   독립형 세트 그룹핑/분할 + 종속형 세트 소문항 분할까지 반영한 결과이며,
//   높이 측정 패스와 최종 패스가 반드시 같은 목록을 봐야 한다. renderer 가
//   측정 결과를 인덱스로 되짚기 위해 이 함수를 직접 호출한다.
export function buildVisualQuestionList(questions, {
  profile = '',
  reviewPdf = false,
  disableIndependentSetGrouping = false,
  previewIndependentSetCommonStem = false,
  independentSetSplitCapacity = 0.55,
  maxQuestionsPerPage = 0,
  paper = 'B4',
  dependentSetSplitPlan = null,
  stemSizePt = 11,
} = {}) {
  const qList = Array.isArray(questions) ? questions : [];
  if (profile === 'review_compact' || reviewPdf === true) return qList;
  const isDenseFlow = parsePositiveInt(maxQuestionsPerPage, 0) >= 99;
  const denseGaps = denseFlowGapsForPaper(paper);
  // 독립형 세트(independent_set)는 프로필과 무관하게 [15~16] 헤더 + 공통발문 1회 +
  //   하위문항 형태로 "그룹핑"하는 것이 기본 동작이다(PDF 출처 DB 문제와 동일).
  //   오직 disableIndependentSetGrouping 이 명시적으로 켜진 경우에만 그룹핑을 끄고,
  //   이때 previewIndependentSetCommonStem 이 있으면 문항별로 공통발문을 붙인다.
  const grouped = disableIndependentSetGrouping === true
    ? (previewIndependentSetCommonStem === true
        ? wrapIndependentSetQuestionsForSinglePreview(qList)
        : qList)
    : splitOversizedIndependentSetGroups(
        groupIndependentSetQuestionsForRender(qList),
        {
          capacityRatio: independentSetSplitCapacity,
          denseFlow: isDenseFlow,
          commonStemGapPt: denseGaps.commonStemGapPt,
          setItemGapPt: denseGaps.setItemGapPt,
        },
      );
  const splitList = applyDependentSetSplitPlan(grouped, dependentSetSplitPlan, stemSizePt);
  if (profile === 'gyeongsin') {
    let essayIdx = 0;
    return splitList.map((item) => {
      if (!item || typeof item !== 'object') return item;
      const qMode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      if (qMode !== 'essay') return item;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      if (!isSplitContinuation) {
        essayIdx += 1;
      }
      return {
        ...item,
        __gyeongsinEssayIndex: Math.max(1, essayIdx),
        __gyeongsinFirstEssay: essayIdx === 1 && !isSplitContinuation,
      };
    });
  }
  if (profile === 'neungin') {
    let seodapIdx = 0;
    const subIndices = [];
    const essayIndices = [];
    for (const item of splitList) {
      if (!item || typeof item !== 'object') continue;
      const qMode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      if (qMode !== 'subjective' && qMode !== 'essay') continue;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      if (!isSplitContinuation) {
        seodapIdx += 1;
        if (qMode === 'subjective') subIndices.push(seodapIdx);
        else essayIndices.push(seodapIdx);
      }
    }
    const subRangeText = subIndices.length <= 1
      ? String(subIndices[0] || 1)
      : `${subIndices[0]}-${subIndices[subIndices.length - 1]}`;
    const essayRangeText = essayIndices.length <= 1
      ? String(essayIndices[0] || 1)
      : `${essayIndices[0]}-${essayIndices[essayIndices.length - 1]}`;
    seodapIdx = 0;
    let seenSub = false;
    let seenEssay = false;
    return splitList.map((item) => {
      if (!item || typeof item !== 'object') return item;
      const qMode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      if (qMode !== 'subjective' && qMode !== 'essay') return item;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      if (!isSplitContinuation) {
        seodapIdx += 1;
      }
      const isFirstSub = qMode === 'subjective' && !seenSub && !isSplitContinuation;
      const isFirstEssay = qMode === 'essay' && !seenEssay && !isSplitContinuation;
      if (isFirstSub) seenSub = true;
      if (isFirstEssay) seenEssay = true;
      return {
        ...item,
        __neunginSeodapIndex: Math.max(1, seodapIdx),
        __neunginSeodapKind: qMode === 'essay' ? 'essay' : 'subjective',
        __neunginFirstSubjective: isFirstSub,
        __neunginFirstEssay: isFirstEssay,
        __neunginSubRangeText: subRangeText,
        __neunginEssayRangeText: essayRangeText,
      };
    });
  }
  if (profile === 'daeryun') {
    let essayIdx = 0;
    let seenEssay = false;
    let seenFirstQuestion = false;
    return splitList.map((item) => {
      if (!item || typeof item !== 'object') return item;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      const isFirstQuestion = !seenFirstQuestion && !isSplitContinuation;
      if (isFirstQuestion) seenFirstQuestion = true;
      const qMode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      const isEssayOrSub = qMode === 'essay' || qMode === 'subjective';
      if (!isEssayOrSub) {
        return isFirstQuestion
          ? { ...item, __daeryunFirstQuestion: true }
          : item;
      }
      if (!isSplitContinuation) {
        essayIdx += 1;
      }
      const isFirstEssay = !seenEssay && !isSplitContinuation;
      if (isFirstEssay) seenEssay = true;
      return {
        ...item,
        __daeryunFirstQuestion: isFirstQuestion,
        __daeryunEssayIndex: Math.max(1, essayIdx),
        __daeryunFirstEssay: isFirstEssay,
      };
    });
  }
  if (profile === 'dongdo') {
    let essayIdx = 0;
    let seenEssay = false;
    let seenFirstQuestion = false;
    return splitList.map((item) => {
      if (!item || typeof item !== 'object') return item;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      const isFirstQuestion = !seenFirstQuestion && !isSplitContinuation;
      if (isFirstQuestion) seenFirstQuestion = true;
      const qMode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      const isEssayOrSub = qMode === 'essay' || qMode === 'subjective';
      if (!isEssayOrSub) {
        return isFirstQuestion
          ? { ...item, __dongdoFirstQuestion: true }
          : item;
      }
      if (!isSplitContinuation) {
        essayIdx += 1;
      }
      const isFirstEssay = !seenEssay && !isSplitContinuation;
      if (isFirstEssay) seenEssay = true;
      return {
        ...item,
        __dongdoFirstQuestion: isFirstQuestion,
        __dongdoEssayIndex: Math.max(1, essayIdx),
        __dongdoFirstEssay: isFirstEssay,
      };
    });
  }
  if (profile === 'soseon') {
    let essayIdx = 0;
    let seenEssay = false;
    let seenFirstQuestion = false;
    return splitList.map((item) => {
      if (!item || typeof item !== 'object') return item;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      const isFirstQuestion = !seenFirstQuestion && !isSplitContinuation;
      if (isFirstQuestion) seenFirstQuestion = true;
      const qMode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      const isEssayOrSub = qMode === 'essay' || qMode === 'subjective';
      if (!isEssayOrSub) {
        return isFirstQuestion
          ? { ...item, __soseonFirstQuestion: true }
          : item;
      }
      if (!isSplitContinuation) {
        essayIdx += 1;
      }
      const isFirstEssay = !seenEssay && !isSplitContinuation;
      if (isFirstEssay) seenEssay = true;
      return {
        ...item,
        __soseonFirstQuestion: isFirstQuestion,
        __soseonEssayIndex: Math.max(1, essayIdx),
        __soseonFirstEssay: isFirstEssay,
      };
    });
  }
  if (profile === 'oseong') {
    const classifyOseongEssay = (item) => {
      if (!item || typeof item !== 'object') return false;
      const mode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      const rawNum = String(item.question_number || item.number || '').trim();
      return mode === 'essay' || mode === 'subjective' || rawNum.includes('서술') || rawNum.includes('서답');
    };
    let totalEssayCount = 0;
    for (const item of splitList) {
      if (!item || typeof item !== 'object') continue;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      if (!isSplitContinuation && classifyOseongEssay(item)) {
        totalEssayCount += 1;
      }
    }
    const essayRangeText = totalEssayCount > 1 ? `1-${totalEssayCount}` : '1';
    let essayIdx = 0;
    let firstEssayMarked = false;
    return splitList.map((item) => {
      if (!item || typeof item !== 'object') return item;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      if (!classifyOseongEssay(item)) return item;
      if (!isSplitContinuation) {
        essayIdx += 1;
      }
      const isFirstEssay = !firstEssayMarked && !isSplitContinuation;
      if (isFirstEssay) firstEssayMarked = true;
      return {
        ...item,
        __oseongEssayIndex: Math.max(1, essayIdx),
        __oseongFirstEssay: isFirstEssay,
        __oseongEssayRangeText: essayRangeText,
      };
    });
  }
  if (profile === 'jeonghwa') {
    const classifyJeonghwaKind = (item) => {
      if (!item || typeof item !== 'object') return 'objective';
      const mode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      const rawNum = String(item.question_number || item.number || '').trim();
      if (mode === 'essay' || rawNum.includes('서술') || rawNum.includes('논술')) return 'essay';
      if (mode === 'subjective' || rawNum.includes('단답') || rawNum.includes('서답')) return 'subjective';
      return 'objective';
    };
    let lastSubIdxInList = -1;
    splitList.forEach((item, idx) => {
      if (item && typeof item === 'object' && classifyJeonghwaKind(item) === 'subjective') {
        lastSubIdxInList = idx;
      }
    });
    let subIdx = 0;
    let essayIdx = 0;
    let seenObjective = false;
    let seenSeodap = false;
    let seenSubjective = false;
    let seenEssay = false;
    return splitList.map((item, idx) => {
      if (!item || typeof item !== 'object') return item;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      const kind = classifyJeonghwaKind(item);
      if (kind === 'objective') {
        const isFirstObj = !seenObjective && !isSplitContinuation;
        if (isFirstObj) seenObjective = true;
        return isFirstObj
          ? { ...item, __jeonghwaFirstObjective: true }
          : item;
      }
      const isFirstSeodap = !seenSeodap && !isSplitContinuation;
      if (isFirstSeodap) seenSeodap = true;
      if (kind === 'subjective') {
        if (!isSplitContinuation) subIdx += 1;
        const isFirstSub = !seenSubjective && !isSplitContinuation;
        if (isFirstSub) seenSubjective = true;
        return {
          ...item,
          __jeonghwaSubjectiveIndex: Math.max(1, subIdx),
          __jeonghwaFirstSeodap: isFirstSeodap,
          __jeonghwaFirstSubjective: isFirstSub,
          __jeonghwaLastSubjective: idx === lastSubIdxInList,
        };
      }
      if (!isSplitContinuation) essayIdx += 1;
      const isFirstEss = !seenEssay && !isSplitContinuation;
      if (isFirstEss) seenEssay = true;
      return {
        ...item,
        __jeonghwaEssayIndex: Math.max(1, essayIdx),
        __jeonghwaFirstSeodap: isFirstSeodap,
        __jeonghwaFirstEssay: isFirstEss,
      };
    });
  }
  if (profile === 'hwanggeum') {
    let essayIdx = 0;
    return splitList.map((item) => {
      if (!item || typeof item !== 'object') return item;
      const isSplitContinuation = !!(item.__pb_split_part && item.__pb_split_part.isFirst === false);
      const qMode = String(
        item.mode || item.questionMode || item.export_mode || item.exportMode || '',
      ).trim().toLowerCase();
      const rawNum = String(item.question_number || item.number || '').trim();
      const isEssayOrSub = qMode === 'essay' || qMode === 'subjective' || rawNum.includes('서술') || rawNum.includes('서답');
      if (!isEssayOrSub) return item;
      if (!isSplitContinuation) {
        essayIdx += 1;
      }
      return {
        ...item,
        __hwanggeumEssayIndex: Math.max(1, essayIdx),
      };
    });
  }
  return splitList;
}

export function effectiveStemSizePtFor(profile, fontSize) {
  const requested = Math.max(8, Number(fontSize || 11));
  // 모의고사·수능형은 화면의 글자 크기(기본 11pt)를 문항 본문에 그대로 쓴다.
  // 경신중 등 나머지 양식은 0.5pt, 과제형은 1pt 를 뺀다.
  if (profile === 'mock' || profile === 'csat') return requested;
  const trim = profile === 'assignment' ? 1.0 : 0.5;
  return Math.max(8, requested - trim);
}

/** 문서 한 벌의 TeX. 도는 동안 그림 배치는 이 지면(프로필·단 수)의 덮어쓰기 값을 쓴다. */
export function buildDocumentTexSource(questions, options = {}) {
  return withFigureLayoutContext(
    { profile: options?.profile || '', columns: options?.columns ?? 2 },
    () => buildDocumentTexSourceForLayout(questions, options),
  );
}

function buildDocumentTexSourceForLayout(questions, options = {}) {
  const {
    paper = 'B4',
    fontFamily = 'Malgun Gothic',
    fontBold = 'Malgun Gothic Bold',
    fontRegularPath = '',
    subjectFontPath = '',
    fontSize = 11,
    columns = 2,
    subjectTitle = '수학 영역',
    titlePageTopText = '',
    titlePageGoalText = '',
    profile = '',
    maxQuestionsPerPage = 0,
    hidePreviewHeader = false,
    hideQuestionNumber = false,
    questionNumberPlacement = 'inline',
    questionNumberFormat = 'source',
    geometryOverride = '',
    pageColumnQuestionCounts = null,
    includeAcademyLogo = false,
    academyLogoPath = '',
    academyName = '',
    includeCoverPage = false,
    includeCoverBlankPage = undefined,
    coverPageTexts = {},
    gyeongsinLogoPath = '',
    gyeongsinSchoolName = '',
    includeQuestionScore = false,
    questionScoreByQuestionId = null,
    includeQuickAnswer = false,
    includeExplanation = false,
    explanationCardOnly = false,
    omitQuestionBody = false,
    // 제목 페이지 인덱스(1-based). 기본은 [1] 이 아니라 빈 배열 → 호출부에서 정함.
    titlePageIndices = [],
    // 제목 페이지별 타이틀/부제 override. [{ page, title, subtitle }, ...]
    titlePageHeaders = [],
    // UI 가 관리하는 컬럼 라벨 앵커. manual/auto/suppressed 3가지 source 를 가진다.
    //   - manual   : 사용자가 직접 입력한 라벨 (auto 를 덮어씀)
    //   - auto     : 서버 기본 생성. 클라이언트가 payload 에 포함해 보내면 그대로 그려진다.
    //   - suppressed : 사용자가 × 로 '제거' 한 slot. 이 slot 에는 auto 라벨도 출력하지 않는다.
    columnLabelAnchors = [],
    disableIndependentSetGrouping = false,
    previewIndependentSetCommonStem = false,
    reviewPdf = false,
    // 독립형 세트 그룹이 한 슬롯을 넘으면 '공통발문+Q1 머리조각 + 나머지 평문항' 으로
    //   자동 분할한다. 이 임계치(fill ratio)를 넘는 세트가 분할 대상이 된다.
    //   매니저앱에서 세트별 set_render_mode='split'|'join' 으로 강제 오버라이드 가능.
    independentSetSplitCapacity = 0.55,
    // 클라이언트(Flutter) 가 '새로고침' / 'PDF 생성' 경로에서 true 로 넘겨주는 플래그.
    //   true 이면 모드 전환 기반 자동 라벨 생성(예: '5지선다형') 을 전면 중단하고,
    //   columnLabelAnchors 에 들어있는 항목들만 그대로 사용한다.
    disableAutoLabels = false,
    pairAnchorMeasure = false,
    pairAnchorOffsets = null,
    pairAnchor2Pass = false,
    layoutMeta = null,
    // 측정 패스 모드: 페이지를 만들지 않고 문항별 조판 높이만 .hgt 로 기록하는 문서 생성.
    slotHeightMeasure = false,
    // 단일 문항 콘텐츠 페이지 모드(학생앱 문항 뷰). multicols 의 마지막 페이지
    // 균형 배치가 짧은 문항을 좌/우 단으로 갈라놓으면(줄기는 왼쪽, 보기는
    // 오른쪽) 왼쪽 단 크롭에서 보기가 사라지므로, 균형 배치 없는 multicols* 를 쓴다.
    singleQuestionContentPage = false,
    // 측정 패스 결과. { heightsPt: number[], normalColumnHeightPt, titleColumnHeightPt, fillRatio }
    //   있으면 mock/assignment 그리드 배치를 휴리스틱 대신 측정 높이 기반으로 결정한다.
    measuredSlotPlan = null,
    // 측정 패스 결과 원본. measuredSlotPlan 과 달리 "배치 결정" 에는 쓰지 않고,
    //   고정 배치(클라이언트 명시 배치) 에서 슬롯 높이가 문항을 못 담을 때
    //   슬롯 높이를 다시 나누는 겹침 가드 용도로만 쓴다.
    measuredQuestionHeights = null,
    // 종속형 세트를 [소문항N] 경계에서 자를 지점. { questionKey: [소문항번호, ...] }
    //   renderer 의 측정 패스가 "한 단을 넘는 세트" 를 발견하면 채워서 내려준다.
    dependentSetSplitPlan = null,
  } = options;

  const logoEnabled = includeAcademyLogo && !!academyLogoPath;
  const isAssignmentProfile = profile === 'assignment';
  const effectiveStemSizePt = effectiveStemSizePtFor(profile, fontSize);
  const assignmentAboveNumberFontPt = isAssignmentProfile
    ? Math.max(8, ((Number(fontSize || 11) + 1) * 1.21) - 1.0)
    : null;

  const preamble = buildPreamble({
    paper, fontFamily, fontBold, fontRegularPath, fontSize,
    subjectFontPath,
    subjectTitle, profile,
    hidePreviewHeader,
    geometryOverride,
    includeAcademyLogo: logoEnabled,
    academyLogoPath,
    academyName,
    titlePageTopText,
    titlePageGoalText,
    pairAnchorSupport: pairAnchorMeasure || pairAnchor2Pass,
  });

  const parts = [preamble];
  parts.push('\\begin{document}');
  if (isAssignmentProfile) {
    const leadPt = Math.max(effectiveStemSizePt * 1.18, effectiveStemSizePt + 1).toFixed(2);
    parts.push(`\\fontsize{${effectiveStemSizePt.toFixed(2)}pt}{${leadPt}pt}\\selectfont`);
  }
  parts.push('\\raggedright');
  parts.push('\\lineskiplimit=0.4em\\lineskip=1.2em\n');

  // 검수용 해설 카드: 문항 본문 없이 해설지와 같은 조판의 해설 항목만 찍는다.
  if (explanationCardOnly === true) {
    parts.push(renderQuickAnswerTableLatex(Array.isArray(questions) ? questions : [], {
      includeExplanation: true,
      explanationCardOnly: true,
    }));
    parts.push('\\end{document}\n');
    return parts.join('\n');
  }

  const appendQuickAnswerAppendix = (list) => {
    if (!(includeQuickAnswer || includeExplanation) || !Array.isArray(list) || list.length === 0) {
      return;
    }
    const rawQaTop = coverPageTexts && typeof coverPageTexts === 'object'
      ? coverPageTexts.quickAnswerTopText
      : undefined;
    const defaultQaTop = String(
      (coverPageTexts && (coverPageTexts.coverExamTitle || coverPageTexts.headerExamTitle))
      || titlePageTopText
      || '',
    ).trim();
    const quickAnswerTopText = rawQaTop !== undefined
      ? String(rawQaTop || '').trim()
      : defaultQaTop;
    parts.push(renderQuickAnswerTableLatex(list, {
      includeExplanation,
      omitQuickAnswerTable: !includeQuickAnswer,
      quickAnswerTopText,
      showAssignmentFooter: isAssignmentProfile && logoEnabled,
      academyName,
      assignmentName: titlePageTopText,
    }));
  };

  if (omitQuestionBody === true) {
    appendQuickAnswerAppendix(Array.isArray(questions) ? questions : []);
    parts.push('\\end{document}\n');
    return parts.join('\n');
  }

  const qList = Array.isArray(questions) ? questions : [];
  const visualQList = buildVisualQuestionList(qList, {
    profile,
    reviewPdf,
    disableIndependentSetGrouping,
    previewIndependentSetCommonStem,
    independentSetSplitCapacity,
    maxQuestionsPerPage,
    paper,
    dependentSetSplitPlan,
    stemSizePt: effectiveStemSizePt,
  });
  if (profile === 'review_compact' || reviewPdf === true) {
    const resolveReviewAnswer = (q) => {
      const exp = String(q?.export_answer || '').trim();
      if (exp) return exp;
      const obj = String(q?.objective_answer_key || '').trim();
      const allowSubjective = q?.allow_subjective !== false;
      const isObjectiveMode = String(q?.export_mode || q?.questionMode || q?.mode || '').trim() === 'objective';
      if (!allowSubjective || isObjectiveMode) {
        if (obj) return obj;
        return '(미기입)';
      }
      const sub = String(q?.subjective_answer || '').trim();
      if (sub) return sub;
      if (obj) return obj;
      return '(미기입)';
    };
    const renderReviewAnswer = (q) => {
      const raw = resolveReviewAnswer(q)
        .replace(/\[\[PB_ANSWER_FIG_[^\]]+\]\]|\[그림\]|\[\s*image\s*\]/gi, '[그림]');
      return smartTexLine(raw, Array.isArray(q?.equations) ? q.equations : []);
    };
    parts.push('\\setlength{\\columnsep}{1.2em}');
    parts.push('\\begin{multicols}{2}');
    for (const q of qList) {
      parts.push('\\noindent');
      parts.push(renderOneQuestion(q, {
        showQuestionNumber: !hideQuestionNumber,
        questionNumberPlacement,
        questionNumberFormat,
        includeQuestionScore,
        questionScoreByQuestionId,
        stemSizePt: fontSize,
      }));
      parts.push(
        `\\noindent\\fbox{\\begin{minipage}{0.96\\linewidth}\\textbf{정답:} ${renderReviewAnswer(q)}\\end{minipage}}`,
      );
      parts.push('\\par\\vspace{0.8em}');
    }
    parts.push('\\end{multicols}');
    parts.push('\\end{document}');
    return parts.join('\n');
  }
  // 측정 패스: visualQList(그룹핑/분할 반영 후) 를 최종 렌더와 동일한 조건으로 조판해
  //   높이만 기록하는 문서를 반환. 최종 패스와 같은 입력이므로 visualQList 순서가 보장된다.
  const isGyeongsinProfile = profile === 'gyeongsin';
  const isNeunginProfile = profile === 'neungin';
  const isDaeryunProfile = profile === 'daeryun';
  const isDongdoProfile = profile === 'dongdo';
  const isSoseonProfile = profile === 'soseon';
  const isOseongProfile = profile === 'oseong';
  const isJeonghwaProfile = profile === 'jeonghwa';
  const isHwanggeumProfile = profile === 'hwanggeum';
  const isNaesinSchoolProfile = isGyeongsinProfile || isNeunginProfile || isDaeryunProfile || isDongdoProfile || isSoseonProfile || isOseongProfile || isJeonghwaProfile || isHwanggeumProfile;
  if (slotHeightMeasure) {
    return buildSlotMeasureDocumentLatex(visualQList, {
      preamble,
      paper,
      isAssignmentProfile,
      isGyeongsinProfile,
      isNeunginProfile,
      isDaeryunProfile,
      isDongdoProfile,
      isSoseonProfile,
      isOseongProfile,
      isJeonghwaProfile,
      isHwanggeumProfile,
      effectiveStemSizePt,
      assignmentAboveNumberFontPt,
      hideQuestionNumber,
      questionNumberPlacement,
      questionNumberFormat,
      includeQuestionScore,
      questionScoreByQuestionId,
    });
  }

  const isMockExamProfile = profile === 'mock' || profile === 'csat';
  const isMock = isMockExamProfile || isAssignmentProfile || isNaesinSchoolProfile;
  const effectiveLayoutMeta = layoutMeta && typeof layoutMeta === 'object' ? layoutMeta : null;
  let lastMode = null;

  const parseExplicitCoverBlank = (val) => {
    if (typeof val === 'boolean') return val;
    if (typeof val === 'number') return val !== 0;
    const s = String(val ?? '').trim().toLowerCase();
    if (s === 'true' || s === '1' || s === 'yes' || s === 'on') return true;
    if (s === 'false' || s === '0' || s === 'no' || s === 'off') return false;
    return undefined;
  };
  const explicitCoverBlank =
    parseExplicitCoverBlank(includeCoverBlankPage) ??
    parseExplicitCoverBlank(coverPageTexts?.includeCoverBlankPage);
  const resolvedIncludeCoverBlankPage =
    explicitCoverBlank !== undefined
      ? explicitCoverBlank
      : (isMockExamProfile || isGyeongsinProfile);

  // 표지 페이지 삽입 (본문 앞). 경신중/능인중은 전체 문제지 면 수를 계산한 뒤 아래에서 삽입한다.
  if (includeCoverPage && isMockExamProfile) {
    parts.push(renderMockCoverPageLatex(coverPageTexts, {
      paper,
      subjectTitle,
      includeCoverBlankPage: resolvedIncludeCoverBlankPage,
    }));
  } else if (includeCoverPage && !isNaesinSchoolProfile) {
    parts.push(renderCoverPageLatex(coverPageTexts, {
      academyLogoPath: logoEnabled ? academyLogoPath : '',
      includeCoverBlankPage: resolvedIncludeCoverBlankPage,
    }));
  }

  if (isMock && columns >= 2) {
    const rawPerPage = parsePositiveInt(maxQuestionsPerPage, 4);
    const isDenseFlowMode = rawPerPage >= 99;
    const denseGaps = denseFlowGapsForPaper(paper);
    const qPerPage = isDenseFlowMode ? 4 : rawPerPage;
    const leftSlots = Math.max(1, Math.ceil(qPerPage / 2));
    const rightSlots = Math.max(1, qPerPage - leftSlots);

    // 제목 페이지 인덱스/헤더 정규화.
    // - titlePageIndices 가 비어있으면 기본값 [1] 을 사용(첫 페이지를 제목 페이지로).
    // - 각 페이지별 { title, subtitle } 을 Map<pageNo, ...> 로 뽑는다.
    // - title 이 비어있으면 subjectTitle 을, titleTop 은 titlePageTopText 를 폴백으로 사용.
    const titlePageSet = new Set(
      (Array.isArray(titlePageIndices) && titlePageIndices.length > 0
        ? titlePageIndices
        : [1]
      )
        .map((one) => Number.parseInt(String(one ?? ''), 10))
        .filter((n) => Number.isFinite(n) && n >= 1),
    );
    const titlePageHeaderMap = new Map();
    if (Array.isArray(titlePageHeaders)) {
      for (const row of titlePageHeaders) {
        if (!row || typeof row !== 'object') continue;
        const page = Number.parseInt(
          String(row.page ?? row.pageIndex ?? row.pageNo ?? ''),
          10,
        );
        if (!Number.isFinite(page) || page < 1) continue;
        titlePageHeaderMap.set(page, {
          title: String(row.title ?? row.subjectTitle ?? '').trim(),
          subtitle: String(row.subtitle ?? row.sub ?? '').trim(),
          titleTop: String(row.titleTop ?? row.topTitle ?? '').trim(),
          goalText: String(row.goalText ?? row.goal ?? '').trim(),
        });
      }
    }
    const buildTitleHeaderForPage = (pageNo) => {
      if (isNeunginProfile || isJeonghwaProfile || isHwanggeumProfile) return null;
      if (!titlePageSet.has(pageNo)) return null;
      const override = titlePageHeaderMap.get(pageNo) || {};
      const title = override.title || subjectTitle || '';
      const subtitle = override.subtitle || '';
      // titleTop 은 첫 제목페이지뿐 아니라 중간에 추가된 제목페이지에서도 동일하게 표시.
      //   (override.titleTop 이 있으면 우선, 없으면 공용 titlePageTopText 폴백.)
      const titleTop = (override.titleTop || titlePageTopText || '').trim();
      // 과제목표(과제형 전용). override 우선, 없으면 공용 titlePageGoalText 폴백.
      const goalText = isAssignmentProfile
        ? (override.goalText || titlePageGoalText || '').trim()
        : '';
      if (!title && !subtitle && !titleTop) return null;
      return { titleTop, title, subtitle, goalText };
    };

    const overrides = parsePageColumnOverrides(pageColumnQuestionCounts);
    const hasOverrides = Object.keys(overrides).length > 0;

    // 슬롯 높이 겹침 가드용 측정 높이. 배치 경로(자동/고정)와 무관하게 붙여둔다.
    const guardHeights = Array.isArray(measuredQuestionHeights?.heightsPt)
      && measuredQuestionHeights.heightsPt.length === visualQList.length
      ? measuredQuestionHeights.heightsPt
      : null;
    if (guardHeights) {
      visualQList.forEach((item, i) => {
        if (!item || typeof item !== 'object') return;
        const h = Number(guardHeights[i]);
        if (Number.isFinite(h) && h > 0) item.__measuredHeightPt = h;
      });
    }
    const guardNormalH = Number(measuredQuestionHeights?.normalColumnHeightPt);
    const guardTitleH = Number(measuredQuestionHeights?.titleColumnHeightPt);
    // renderMockGridPageLatex 가 실제로 쓰는 컬럼 높이의 근사치.
    //   (chunkQuestionsByMeasuredHeights 의 columnHeightPtForPage 와 동일 계산식)
    const guardColumnHeightPtForPage = (pageNo, titleHeader) => {
      if (!guardHeights || !Number.isFinite(guardNormalH) || guardNormalH <= 0) return null;
      if (titleHeader) {
        return (Number.isFinite(guardTitleH) && guardTitleH > 0 ? guardTitleH : guardNormalH) - 8;
      }
      if (pageNo === 1) return guardNormalH - 6;
      return guardNormalH;
    };

    // 측정 기반 배치 사용 가능 여부.
    //   - 클라이언트 명시 배치(overrides)가 있으면 그것이 항상 우선.
    //   - 측정 높이 배열 길이가 visualQList 와 일치해야 함 (측정/최종 패스 동일 입력 보장).
    const measuredHeights = Array.isArray(measuredSlotPlan?.heightsPt)
      ? measuredSlotPlan.heightsPt
      : null;
    const measuredNormalH = Number(measuredSlotPlan?.normalColumnHeightPt);
    const canUseMeasuredPlan = !hasOverrides
      && measuredHeights
      && measuredHeights.length === visualQList.length
      && Number.isFinite(measuredNormalH)
      && measuredNormalH > 0
      && leftSlots === rightSlots;

    let pages;
    let assignmentPageColumnCounts = null;
    if (hasOverrides) {
      pages = [];
      const appliedCounts = [];
      let cursor = 0;
      let pageNo = 0;
      while (cursor < visualQList.length) {
        const ov = overrides[pageNo];
        const perPage = ov ? (ov.left + ov.right) : qPerPage;
        pages.push(visualQList.slice(cursor, cursor + perPage));
        appliedCounts.push(ov ? { left: ov.left, right: ov.right } : { left: leftSlots, right: rightSlots });
        cursor += perPage;
        pageNo += 1;
      }
      // 고정 배치도 "실제로 적용된 배치" 를 그대로 되돌려준다.
      //   빈 배열을 돌려주면 클라이언트가 배치를 잃어버리고 기본 균등 배치로
      //   되돌아가, 자동 배치 결과가 새로고침 한 번에 날아간다.
      assignmentPageColumnCounts = appliedCounts;
      if (effectiveLayoutMeta) {
        effectiveLayoutMeta.slotPlacement = {
          source: 'client',
          pageColumnCounts: appliedCounts,
        };
      }
    } else if (isDenseFlowMode) {
      const denseHeights = measuredHeights || guardHeights;
      const denseNormalH = Number.isFinite(measuredNormalH) && measuredNormalH > 0
        ? measuredNormalH
        : (Number.isFinite(guardNormalH) && guardNormalH > 0 ? guardNormalH : 650);
      const rawTitleH = Number(
        measuredSlotPlan?.titleColumnHeightPt ?? measuredQuestionHeights?.titleColumnHeightPt,
      );
      const denseTitleH = Number.isFinite(rawTitleH) && rawTitleH > 0
        ? rawTitleH
        : denseNormalH;
      const columnHeightPtForPage = (pageNo) => {
        const th = hidePreviewHeader ? null : buildTitleHeaderForPage(pageNo);
        if (th) return denseTitleH - 8;
        if (pageNo === 1) return denseNormalH - 6;
        return denseNormalH;
      };
      const densePlan = chunkQuestionsForDenseFlowColumns(
        visualQList,
        denseHeights,
        {
          columnsPerPage: 2,
          normalGapPt: denseGaps.normalGapPt,
          setGapPt: denseGaps.setItemGapPt,
          columnHeightPtForPage,
          splitOnElectiveChange: isMockExamProfile,
          isMockExamProfile,
          includeSectionLabelReserve: !disableAutoLabels && !isNaesinSchoolProfile,
        },
      );
      pages = densePlan.pages;
      assignmentPageColumnCounts = densePlan.pageColumnCounts;
      if (effectiveLayoutMeta) {
        effectiveLayoutMeta.slotPlacement = {
          source: 'dense_flow',
          pageColumnCounts: densePlan.pageColumnCounts,
        };
      }
    } else if (canUseMeasuredPlan) {
      const measuredTitleH = Number(measuredSlotPlan?.titleColumnHeightPt);
      const titleH = Number.isFinite(measuredTitleH) && measuredTitleH > 0
        ? measuredTitleH
        : measuredNormalH;
      const fillRatio = (() => {
        const raw = Number(measuredSlotPlan?.fillRatio);
        if (!Number.isFinite(raw) || raw <= 0) return 0.7;
        const norm = raw > 1 ? raw / 100 : raw;
        return Math.min(0.95, Math.max(0.4, norm));
      })();
      // 페이지별 컬럼 높이: renderMockGridPageLatex 의 실제 계산식을 그대로 재현.
      //   - 제목페이지     : titleGeom textheight - 8pt
      //   - 첫 페이지(일반) : \pagegoal-\pagetotal-4pt ≈ textheight - 약간 → -6pt 보수 근사
      //   - 일반 페이지    : textheight
      const columnHeightPtForPage = (pageNo) => {
        const th = hidePreviewHeader ? null : buildTitleHeaderForPage(pageNo);
        if (th) return titleH - 8;
        if (pageNo === 1) return measuredNormalH - 6;
        return measuredNormalH;
      };
      const measuredPlanResult = chunkQuestionsByMeasuredHeights(
        visualQList,
        measuredHeights,
        {
          slotsPerColumn: Math.max(1, leftSlots),
          columnsPerPage: 2,
          slotGapPt: 8,
          fillRatio,
          columnHeightPtForPage,
          splitOnElectiveChange: isMockExamProfile,
        },
      );
      pages = measuredPlanResult.pages;
      assignmentPageColumnCounts = measuredPlanResult.pageColumnCounts;
      if (effectiveLayoutMeta) {
        effectiveLayoutMeta.slotPlacement = {
          source: 'measured',
          fillRatio,
          pageColumnCounts: measuredPlanResult.pageColumnCounts,
        };
      }
    } else if (isAssignmentProfile && qPerPage === 4) {
      const assignmentPlan = chunkQuestionsForAssignmentGrid(visualQList);
      pages = assignmentPlan.pages;
      assignmentPageColumnCounts = assignmentPlan.pageColumnCounts;
    } else if (
      isMockExamProfile
      && leftSlots === rightSlots
      && visualQList.some((q) => estimateAssignmentSlotFillRatio(q) >= 0.55)
    ) {
      // 키 큰 조각(분할된 [공통발문+Q1] 머리조각 등)이 섞인 모의고사 페이지는
      //   균등 슬롯 분할 시 넘쳐 겹치므로, 높이 기반으로 단을 배치한다.
      //   (작은 문항만 있는 일반 문서는 기존 균등 분할을 유지해 레이아웃 변화 없음)
      const mockPlan = chunkQuestionsForMockGridHeightAware(visualQList, {
        columnsPerPage: 2,
        maxPerColumn: Math.max(1, leftSlots),
        splitOnElectiveChange: isMockExamProfile,
      });
      pages = mockPlan.pages;
      assignmentPageColumnCounts = mockPlan.pageColumnCounts;
    } else {
      pages = chunkQuestionsForMockGrid(visualQList, qPerPage, {
        splitOnElectiveChange: isMockExamProfile,
      });
      if (
        isMockExamProfile
        && pages.some((p, idx) => idx < pages.length - 1 && p.length < qPerPage)
      ) {
        assignmentPageColumnCounts = pages.map((p) => ({
          left: Math.max(1, Math.min(leftSlots, p.length)),
          right: Math.max(0, p.length - leftSlots),
        }));
        if (effectiveLayoutMeta) {
          effectiveLayoutMeta.slotPlacement = {
            source: 'elective_split',
            pageColumnCounts: assignmentPageColumnCounts,
          };
        }
      }
    }

    const gyeongsinMeta = isNaesinSchoolProfile
      ? resolveGyeongsinExamMeta({
          coverPageTexts,
          titlePageTopText,
          subjectTitle,
          questions: qList,
          problemPageCount: pages.length,
          schoolName: isDongdoProfile
            ? (gyeongsinSchoolName || '동도중학교')
            : (isSoseonProfile
                ? (gyeongsinSchoolName || '소선여자중학교')
                : (isOseongProfile
                    ? (gyeongsinSchoolName || '오성중학교')
                    : (isJeonghwaProfile
                        ? (gyeongsinSchoolName || '정화중학교')
                        : (isHwanggeumProfile
                            ? (gyeongsinSchoolName || '황금중학교')
                            : (isDaeryunProfile
                                ? (gyeongsinSchoolName || '대륜중학교')
                                : (isNeunginProfile
                                    ? (gyeongsinSchoolName || '능인중학교')
                                    : (gyeongsinSchoolName || '경신중학교'))))))),
        })
      : null;
    if (gyeongsinMeta) {
      parts.push(`\\gdef\\gyeongsinCopyrightSchool{${escapeLatexText(gyeongsinMeta.fullSchoolName)}}`);
      if (isNeunginProfile) {
        const subjChars = Array.from(String(gyeongsinMeta.subjectName || '수학').replace(/\s+/g, '')).map((c) => escapeLatexText(c));
        const subjSpaced = subjChars.join('\\hspace{0.85em}');
        const logoTex = gyeongsinLogoPath
          ? `\\ensuremath{\\vcenter{\\hbox{\\includegraphics[height=18pt,width=55pt,keepaspectratio]{${String(gyeongsinLogoPath).replace(/\\/g, '/')}}}}}\\hspace{4pt}`
          : '';
        parts.push(`\\gdef\\neunginHeaderSubject{${subjSpaced}}`);
        parts.push(`\\gdef\\neunginHeaderGrade{${escapeLatexText(gyeongsinMeta.gradeLabel)}}`);
        parts.push(`\\gdef\\neunginFooterLogo{${logoTex}}`);
      } else if (isDaeryunProfile) {
        const subjChars = Array.from(String(gyeongsinMeta.subjectName || '수학').replace(/\s+/g, '')).map((c) => escapeLatexText(c));
        const subjSpaced = subjChars.join('\\hspace{1.05em}');
        const periodTex = escapeLatexText(gyeongsinMeta.daeryunPeriodLabel).replace(
          /(\d+)/g,
          '{\\fontsize{23.5pt}{26pt}\\selectfont $1}',
        );
        const sheetTypeTex = escapeLatexText(gyeongsinMeta.sheetTypeLabel).replace(
          /([A-Za-z0-9]+)/g,
          '{\\fontsize{19.5pt}{22pt}\\selectfont $1}',
        );
        const codeChars = Array.from(String(gyeongsinMeta.daeryunSubjectCode || '04').replace(/\s+/g, '')).map((c) => escapeLatexText(c));
        const codeTex = codeChars.join('\\hspace{0.12em}');
        parts.push(`\\gdef\\daeryunHeaderTitle{${escapeLatexText(gyeongsinMeta.daeryunHeaderTitle)}}`);
        parts.push(`\\gdef\\daeryunHeaderSubject{${subjSpaced}}`);
        parts.push(`\\gdef\\daeryunPeriodLabel{${periodTex}}`);
        parts.push(`\\gdef\\daeryunSheetType{${sheetTypeTex}}`);
        parts.push(`\\gdef\\daeryunSubjectCode{${codeTex}}`);
        parts.push(`\\gdef\\daeryunDateText{${escapeLatexText(gyeongsinMeta.daeryunDateText)}}`);
        parts.push(`\\gdef\\daeryunFooterLeft{${escapeLatexText(gyeongsinMeta.daeryunFooterLeft)}}`);
        parts.push(`\\gdef\\daeryunFooterRight{${escapeLatexText(gyeongsinMeta.daeryunFooterRight)}}`);
        parts.push(`\\gdef\\daeryunTotalPages{${escapeLatexText(gyeongsinMeta.totalPageCountText)}}`);
        parts.push(`\\gdef\\daeryunTotalSheets{${escapeLatexText(gyeongsinMeta.totalSheetCountText)}}`);
        parts.push(`\\gdef\\daeryunObjectiveCount{${escapeLatexText(gyeongsinMeta.neunginObjectiveCountText)}}`);
        parts.push(`\\gdef\\daeryunEssayCount{${escapeLatexText(gyeongsinMeta.daeryunEssayCountText)}}`);
      } else if (isDongdoProfile) {
        parts.push(`\\gdef\\dongdoHeaderTitle{${escapeLatexText(gyeongsinMeta.dongdoHeaderTitle)}}`);
        parts.push(`\\gdef\\dongdoSubjectCode{${escapeLatexText(gyeongsinMeta.subjectCode)}}`);
        parts.push(`\\gdef\\dongdoTotalCount{${escapeLatexText(gyeongsinMeta.dongdoTotalCountText)}}`);
        parts.push(`\\gdef\\dongdoObjectiveCount{${escapeLatexText(gyeongsinMeta.neunginObjectiveCountText)}}`);
        parts.push(`\\gdef\\dongdoEssayCount{${escapeLatexText(gyeongsinMeta.daeryunEssayCountText)}}`);
        parts.push(`\\gdef\\dongdoTotalScore{${escapeLatexText(gyeongsinMeta.dongdoTotalScoreText)}}`);
        parts.push(`\\gdef\\dongdoObjectiveScore{${escapeLatexText(gyeongsinMeta.dongdoObjectiveScoreText)}}`);
        parts.push(`\\gdef\\dongdoEssayScore{${escapeLatexText(gyeongsinMeta.dongdoEssayScoreText)}}`);
        parts.push(`\\gdef\\dongdoFooterLeft{${escapeLatexText(gyeongsinMeta.dongdoFooterLeft)}}`);
        parts.push(`\\gdef\\dongdoTotalPages{${escapeLatexText(gyeongsinMeta.totalPageCountText)}}`);
        parts.push(`\\gdef\\dongdoTotalSheets{${escapeLatexText(gyeongsinMeta.totalSheetCountText)}}`);
      } else if (isSoseonProfile) {
        const subjChars = Array.from(String(gyeongsinMeta.subjectName || '수학').replace(/\s+/g, '')).map((c) => escapeLatexText(c));
        const subjBracketTex = `【\\ ${subjChars.join('\\hspace{0.55em}')}\\ 】`;
        parts.push(`\\gdef\\soseonHeaderExamTitle{${escapeLatexText(gyeongsinMeta.soseonHeaderExamTitle)}}`);
        parts.push(`\\gdef\\soseonHeaderDatePeriod{${escapeLatexText(gyeongsinMeta.soseonHeaderDatePeriod)}}`);
        parts.push(`\\gdef\\soseonHeaderSubject{${subjBracketTex}}`);
        parts.push(`\\gdef\\soseonSubjectCode{${escapeLatexText(gyeongsinMeta.daeryunSubjectCode)}}`);
        parts.push(`\\gdef\\soseonObjectiveCount{${escapeLatexText(gyeongsinMeta.neunginObjectiveCountText)}}`);
        parts.push(`\\gdef\\soseonEssayCount{${escapeLatexText(gyeongsinMeta.daeryunEssayCountText)}}`);
        parts.push(`\\gdef\\soseonTotalCount{${escapeLatexText(gyeongsinMeta.dongdoTotalCountText)}}`);
        parts.push(`\\gdef\\soseonTotalPages{${escapeLatexText(gyeongsinMeta.totalPageCountText)}}`);
      } else if (isOseongProfile) {
        parts.push(`\\gdef\\oseongHeaderExamTitle{${escapeLatexText(gyeongsinMeta.oseongHeaderExamTitle)}}`);
        parts.push(`\\gdef\\oseongHeaderSubject{${escapeLatexText(gyeongsinMeta.oseongHeaderSubject)}}`);
        parts.push(`\\gdef\\oseongSubjectCode{${escapeLatexText(gyeongsinMeta.daeryunSubjectCode)}}`);
        parts.push(`\\gdef\\oseongObjectiveBreakdownTex{${gyeongsinMeta.oseongObjectiveBreakdownTex}}`);
        parts.push(`\\gdef\\oseongEssayCount{${escapeLatexText(gyeongsinMeta.daeryunEssayCountText)}}`);
        parts.push(`\\gdef\\oseongEssayScore{${escapeLatexText(gyeongsinMeta.oseongEssayScoreText)}}`);
      }
    }
    if (isGyeongsinProfile && includeCoverPage && gyeongsinMeta) {
      parts.push(renderGyeongsinCoverPageLatex(gyeongsinMeta, {
        gyeongsinLogoPath,
        schoolName: gyeongsinSchoolName,
        paper,
        includeCoverBlankPage: resolvedIncludeCoverBlankPage,
      }));
    } else if (isNeunginProfile && includeCoverPage && gyeongsinMeta) {
      parts.push(renderNeunginCoverPageLatex(gyeongsinMeta, {
        gyeongsinLogoPath,
        schoolName: gyeongsinSchoolName,
        paper,
        includeCoverBlankPage: resolvedIncludeCoverBlankPage,
      }));
    } else if (isSoseonProfile && includeCoverPage && gyeongsinMeta) {
      parts.push(renderSoseonCoverPageLatex(gyeongsinMeta, {
        gyeongsinLogoPath,
        schoolName: gyeongsinSchoolName,
        paper,
        includeCoverBlankPage: resolvedIncludeCoverBlankPage,
      }));
    } else if (isOseongProfile && includeCoverPage && gyeongsinMeta) {
      parts.push(renderOseongCoverPageLatex(gyeongsinMeta, {
        schoolName: gyeongsinSchoolName,
        paper,
        includeCoverBlankPage: resolvedIncludeCoverBlankPage,
      }));
    } else if (isJeonghwaProfile && includeCoverPage && gyeongsinMeta) {
      const hasManualTotalPages = String(coverPageTexts?.totalPageCount ?? '').trim().length > 0;
      const totalPagesWithCover = hasManualTotalPages
        ? gyeongsinMeta.totalPageCountText
        : String(pages.length + 1);
      parts.push(renderJeonghwaCoverPageLatex(gyeongsinMeta, {
        gyeongsinLogoPath,
        schoolName: gyeongsinSchoolName,
        paper,
        totalPagesWithCover,
        includeCoverBlankPage: resolvedIncludeCoverBlankPage,
      }));
    } else if (isHwanggeumProfile && includeCoverPage && gyeongsinMeta) {
      const hasManualTotalPages = String(coverPageTexts?.totalPageCount ?? '').trim().length > 0;
      const totalPagesWithCover = hasManualTotalPages
        ? gyeongsinMeta.totalPageCountText
        : String(pages.length + 1);
      const totalSheetsWithCover = String(Math.max(1, Math.ceil(Number(totalPagesWithCover || 5) / 2)));
      parts.push(renderHwanggeumCoverPageLatex(gyeongsinMeta, {
        gyeongsinLogoPath,
        schoolName: gyeongsinSchoolName,
        paper,
        totalPagesWithCover,
        totalSheetsWithCover,
        includeCoverBlankPage: resolvedIncludeCoverBlankPage,
      }));
    }

    // mock 경로 전체에 걸쳐 sectionLabel 결정을 위한 "직전 문항 mode".
    //   페이지 경계를 넘어도 유지되어야, 같은 mode 가 이어지는 경우 중복 라벨을 찍지 않음.
    let lastModeMock = null;
    // 페이지별로 중복되지 않는 macro prefix (알파벳 A, B, C, ... → row 수 늘려야 하면 AA, AB).
    const toPageMacroPrefix = (idx) => {
      // 숫자 → 알파벳 (0 = A, 1 = B, ..., 25 = Z, 26 = AA).
      let n = idx;
      let s = '';
      do {
        s = String.fromCharCode(65 + (n % 26)) + s;
        n = Math.floor(n / 26) - 1;
      } while (n >= 0);
      return s;
    };
    const titleTopMm = isAssignmentProfile ? '36.81mm' : '52.59mm';
    const titleHeadSepPt = isAssignmentProfile ? '27.08pt' : '38.68pt';
    const titleHMargin = isAssignmentProfile ? '11.34mm' : '14mm';
    const titleGeom = isGyeongsinProfile
      ? gyeongsinTitlePaperGeometry(paper)
      : (isNeunginProfile
          ? neunginPaperGeometry(paper)
          : (isDaeryunProfile
              ? daeryunTitlePaperGeometry(paper)
              : (isDongdoProfile
                  ? dongdoTitlePaperGeometry(paper)
                  : (isSoseonProfile
                      ? soseonTitlePaperGeometry(paper)
                      : (isOseongProfile
                          ? oseongTitlePaperGeometry(paper)
                          : geometryPaperOption(paper)
                            + `,hmargin=${titleHMargin},top=${titleTopMm},bottom=20mm,headheight=72pt,headsep=${titleHeadSepPt}`)))));
    // 직전 페이지가 제목페이지였는지 기록 (일반 페이지 진입 시 \restoregeometry 삽입용).
    let activeTitleGeom = false;
    const autoColumnLabelAnchors = [];
    // UI 에서 들어온 columnLabelAnchors 를 page→(col,row) 맵으로 정규화.
    //   manual: 해당 slot 의 auto 라벨을 덮어씀.
    //   suppressed: 해당 slot 의 라벨을 완전히 제거 (auto 재생성도 금지).
    //   auto: 현재 XeLaTeX 경로에선 재생성이 기본이므로 참고용.
    //
    // 주의: 서버(api/worker)의 normalizeColumnLabelAnchors 를 거치면
    //   one.page 는 'first' | 'all' | number 중 하나가 될 수 있다.
    //   'first' 는 1페이지, 'all' 은 모든 페이지로 해석해야 한다.
    //   이전에 Number.parseInt 만 쓰면 'first' 가 NaN 이 되어 suppressed
    //   entry 가 drop 되는 버그가 있었음.
    const resolveAnchorPages = (raw, totalPages) => {
      if (raw === 'all' || raw === 'every') {
        const out = [];
        for (let p = 1; p <= totalPages; p += 1) out.push(p);
        return out;
      }
      if (raw === 'first' || raw === '' || raw === null || raw === undefined) {
        return [1];
      }
      const str = String(raw).trim().toLowerCase();
      if (str === 'all' || str === 'every') {
        const out = [];
        for (let p = 1; p <= totalPages; p += 1) out.push(p);
        return out;
      }
      if (!str || str === 'first') return [1];
      const n = Number.parseInt(str, 10);
      if (Number.isFinite(n) && n >= 1) return [n];
      return [];
    };
    const normalizedAnchorByPage = new Map();
    if (Array.isArray(columnLabelAnchors)) {
      for (const one of columnLabelAnchors) {
        if (!one || typeof one !== 'object') continue;
        const colRaw = Number.parseInt(
          String(one.columnIndex ?? one.column ?? one.col ?? ''),
          10,
        );
        const rowRaw = Number.parseInt(
          String(one.rowIndex ?? one.row ?? ''),
          10,
        );
        if (!Number.isFinite(colRaw) || colRaw < 0) continue;
        const rowIdx = Number.isFinite(rowRaw) && rowRaw >= 0 ? rowRaw : 0;
        const sourceRaw = String(one.source || '').trim().toLowerCase();
        const label = String(one.label ?? one.text ?? '')
          .replace(/\s+/g, ' ')
          .trim();
        const rawPage = one.page ?? one.pageIndex ?? one.pageNo ?? 1;
        const pageNos = resolveAnchorPages(rawPage, pages.length);
        for (const pageNoRaw of pageNos) {
          if (!normalizedAnchorByPage.has(pageNoRaw)) {
            normalizedAnchorByPage.set(pageNoRaw, new Map());
          }
          normalizedAnchorByPage
            .get(pageNoRaw)
            .set(`${colRaw}:${rowIdx}`, {
              source: sourceRaw === 'suppressed'
                ? 'suppressed'
                : sourceRaw === 'auto'
                  ? 'auto'
                  : 'manual',
              label,
            });
        }
      }
    }
    const pageElectives = pages.map((pageQs) => {
      for (const q of (Array.isArray(pageQs) ? pageQs : [])) {
        const el = resolveQuestionElectiveSubject(q);
        if (el) return el;
      }
      return '';
    });
    const firstDetectedElective = pageElectives.find(Boolean) || '';
    if (isMockExamProfile && !hidePreviewHeader && !disableAutoLabels) {
      // 모든 문항이 동일 선택과목(공통 없음)인 경우 1페이지 제목 부제에 자동 반영
      if (
        pageElectives[0]
        && pageElectives.every((el) => el === pageElectives[0])
      ) {
        const existing1 = titlePageHeaderMap.get(1);
        if (!existing1 || !String(existing1.subtitle || '').trim()) {
          titlePageHeaderMap.set(1, {
            title: String(existing1?.title || subjectTitle || '수학 영역').trim(),
            subtitle: pageElectives[0],
            titleTop: String(existing1?.titleTop || titlePageTopText || '').trim(),
            goalText: String(existing1?.goalText || '').trim(),
          });
        }
      }
      // 공통과목(또는 이전 구간) 뒤 선택과목이 시작되는 페이지를 자동으로 제목 페이지로 지정
      for (let i = 1; i < pages.length; i += 1) {
        const curEl = pageElectives[i];
        const prevEl = pageElectives[i - 1];
        if (curEl && curEl !== prevEl) {
          const pNo = i + 1;
          titlePageSet.add(pNo);
          const existing = titlePageHeaderMap.get(pNo);
          if (!existing || !String(existing.subtitle || '').trim()) {
            titlePageHeaderMap.set(pNo, {
              title: String(existing?.title || subjectTitle || '수학 영역').trim(),
              subtitle: curEl,
              titleTop: String(existing?.titleTop || titlePageTopText || '').trim(),
              goalText: String(existing?.goalText || '').trim(),
            });
          }
        }
      }
    }
    if (effectiveLayoutMeta && isMockExamProfile) {
      effectiveLayoutMeta.titlePageIndices = [...titlePageSet].sort((a, b) => a - b);
      effectiveLayoutMeta.titlePageHeaders = [...titlePageSet]
        .sort((a, b) => a - b)
        .map((pNo) => {
          const h = titlePageHeaderMap.get(pNo) || {};
          return {
            page: pNo,
            title: String(h.title || subjectTitle || '수학 영역').trim(),
            subtitle: String(h.subtitle || '').trim(),
          };
        });
    }
    const formatParenSubtitle = (raw) => {
      const s = String(raw || '').trim();
      if (!s) return '';
      return (s.startsWith('(') && s.endsWith(')')) ? s : `(${s})`;
    };
    let currentRunningTitle = (titlePageHeaderMap.get(1)?.title || subjectTitle || '수학 영역').trim();
    let currentRunningSub = formatParenSubtitle(titlePageHeaderMap.get(1)?.subtitle || '');
    for (let i = 0; i < pages.length; i += 1) {
      const pageNo = i + 1;
      let titleHeader = hidePreviewHeader ? null : buildTitleHeaderForPage(pageNo);
      if (isGyeongsinProfile && gyeongsinMeta && titleHeader) {
        const override = titlePageHeaderMap.get(pageNo) || {};
        const customTop = String(override.titleTop || '').trim();
        const customTitle = String(override.title || '').trim();
        titleHeader = {
          titleTop:
            (customTop && customTop !== '2026학년도 대학수학능력시험 문제지')
              ? customTop
              : gyeongsinMeta.headerExamTitle,
          title:
            (customTitle && customTitle !== '수학 영역')
              ? customTitle
              : gyeongsinMeta.subjectName,
          subtitle: '',
          goalText: gyeongsinMeta.headerDateText,
        };
      }
      if (titleHeader) {
        if (i > 0 && activeTitleGeom) {
          parts.push('\\newpage\n');
        } else if (i > 0) {
          parts.push('\\newpage\n');
        }
        if (!activeTitleGeom) {
          parts.push(`\\YggNewGeometryNoClear{${titleGeom}}`);
          activeTitleGeom = true;
        }
        if (pageNo > 1) {
          lastModeMock = null;
        }
        currentRunningTitle = (titleHeader.title || subjectTitle || '수학 영역').trim();
        currentRunningSub = formatParenSubtitle(titleHeader.subtitle);
        parts.push(`\\gdef\\mockTitlePageSubtitle{${escapeLatexText(titleHeader.titleTop || '')}}`);
        parts.push(`\\gdef\\mockTitlePageMain{${escapeLatexText(currentRunningTitle)}}`);
        parts.push(`\\gdef\\mockTitlePageSub{${escapeLatexText(currentRunningSub)}}`);
        parts.push(`\\gdef\\mockRunningTitle{${escapeLatexText(currentRunningTitle + currentRunningSub)}}`);
        parts.push(`\\gdef\\mockTitlePageGoal{${escapeLatexText(titleHeader.goalText || '')}}`);
        parts.push('\\thispagestyle{mocktitle}');
        parts.push('\\AtBeginShipoutNext{\\global\\mocktitlepagetrue}');
      } else {
        if (activeTitleGeom) {
          parts.push('\\newpage\n');
          parts.push('\\YggRestoreGeometryNoClear');
          activeTitleGeom = false;
        } else if (i > 0) {
          parts.push('\\newpage\n');
        }
        parts.push(`\\gdef\\mockRunningTitle{${escapeLatexText(currentRunningTitle + currentRunningSub)}}`);
        parts.push('\\AtBeginShipoutNext{\\global\\mocktitlepagefalse}');
        if (i === 0 && logoEnabled && !includeCoverPage && !isNaesinSchoolProfile) {
          parts.push('\\thispagestyle{mockfirst}');
        }
      }
      if (isNaesinSchoolProfile && gyeongsinMeta) {
        const currentProblemPageNo = gyeongsinMeta.pageStartNumber + i;
        if (isGyeongsinProfile) {
          const footerStr = `(${gyeongsinMeta.footerLabel}) - (${gyeongsinMeta.totalPageCountText}) - (${currentProblemPageNo})`;
          parts.push(`\\gdef\\gyeongsinFooterText{${escapeLatexText(footerStr)}}`);
        } else if (isNeunginProfile) {
          parts.push(`\\gdef\\neunginPageText{${escapeLatexText(`${currentProblemPageNo} / ${gyeongsinMeta.totalPageCountText}`)}}`);
        } else if (isDaeryunProfile) {
          parts.push(`\\gdef\\daeryunCurrentPage{${escapeLatexText(String(currentProblemPageNo))}}`);
        } else if (isDongdoProfile) {
          parts.push(`\\gdef\\dongdoCurrentPage{${escapeLatexText(String(currentProblemPageNo))}}`);
        } else if (isSoseonProfile) {
          const soseonFooterStr = `(${gyeongsinMeta.soseonFooterBase} ${gyeongsinMeta.totalPageCountText}쪽 중 ${currentProblemPageNo}쪽)`;
          parts.push(`\\gdef\\soseonFooterText{${escapeLatexText(soseonFooterStr)}}`);
        } else if (isOseongProfile) {
          const oseongFooterStr = `${gyeongsinMeta.oseongFooterBase}-${currentProblemPageNo}/${gyeongsinMeta.totalPageCountText}`;
          parts.push(`\\gdef\\oseongFooterText{${escapeLatexText(oseongFooterStr)}}`);
        } else if (isJeonghwaProfile) {
          const hasManualTotalPages = String(coverPageTexts?.totalPageCount ?? '').trim().length > 0;
          const hasManualStartPage = String(coverPageTexts?.pageStartNumber ?? '').trim().length > 0;
          const jeonghwaTotalPagesStr = hasManualTotalPages
            ? gyeongsinMeta.totalPageCountText
            : String(pages.length + (includeCoverPage ? 1 : 0));
          const jeonghwaPageNo = hasManualStartPage
            ? currentProblemPageNo
            : (currentProblemPageNo + (includeCoverPage ? 1 : 0));
          const lineOneStr = `${gyeongsinMeta.jeonghwaFooterBase} ${jeonghwaTotalPagesStr} - ${jeonghwaPageNo}`;
          parts.push(`\\gdef\\jeonghwaFooterLineOne{${escapeLatexText(lineOneStr)}}`);
        } else if (isHwanggeumProfile) {
          const hasManualTotalPages = String(coverPageTexts?.totalPageCount ?? '').trim().length > 0;
          const hasManualStartPage = String(coverPageTexts?.pageStartNumber ?? '').trim().length > 0;
          const hwanggeumTotalPagesStr = hasManualTotalPages
            ? gyeongsinMeta.totalPageCountText
            : String(pages.length + (includeCoverPage ? 1 : 0));
          const hwanggeumPageNo = hasManualStartPage
            ? currentProblemPageNo
            : (currentProblemPageNo + (includeCoverPage ? 1 : 0));
          parts.push(`\\gdef\\hwanggeumFooterCenter{${escapeLatexText(`${hwanggeumTotalPagesStr} - ${hwanggeumPageNo}`)}}`);
          parts.push(`\\gdef\\hwanggeumFooterRight{${escapeLatexText(gyeongsinMeta.hwanggeumFooterRight)}}`);
        }
        if (i === pages.length - 1) {
          parts.push('\\AtBeginShipoutNext{\\global\\gyeongsinlastpagetrue}');
        } else {
          parts.push('\\AtBeginShipoutNext{\\global\\gyeongsinlastpagefalse}');
        }
      }
      const ov = overrides[i] || assignmentPageColumnCounts?.[i] || null;
      const pageLeftSlots = ov ? ov.left : leftSlots;
      const pageRightSlots = ov ? ov.right : rightSlots;
      // 페이지 문항들의 sectionLabel 결정. 문항 mode 가 직전 mode 와 다를 때만 라벨 부여.
      const pageQs = pages[i];
      if (isJeonghwaProfile && i < pages.length - 1) {
        const leftQsOnPage = pageQs.slice(0, pageLeftSlots);
        const rightQsOnPage = pageQs.slice(pageLeftSlots, pageLeftSlots + pageRightSlots);
        if (rightQsOnPage.some((q) => q?.__jeonghwaLastSubjective === true)) {
          parts.push('\\AtBeginShipoutNext{\\global\\jeonghwasublastcolrighttrue}');
        } else if (leftQsOnPage.some((q) => q?.__jeonghwaLastSubjective === true)) {
          parts.push('\\AtBeginShipoutNext{\\global\\jeonghwasublastcollefttrue}');
        }
      }
      const pageAnchorMap = normalizedAnchorByPage.get(pageNo) || new Map();
      const pageLabels = (isMockExamProfile || isNaesinSchoolProfile)
        ? pageQs.map((q, idx) => {
          const rawQMode = q?.mode
            || q?.questionMode
            || q?.export_mode
            || q?.exportMode
            || 'objective';
          const qMode = isMockExamProfile
            ? (rawQMode === 'objective' ? 'objective' : 'subjective')
            : rawQMode;
          const modeChanged = qMode !== lastModeMock;
          lastModeMock = qMode;
          if (isNaesinSchoolProfile) return null;
          const columnIndex = idx < pageLeftSlots ? 0 : 1;
          const rowIndex = idx < pageLeftSlots ? idx : (idx - pageLeftSlots);
          const anchorKey = `${columnIndex}:${rowIndex}`;
          const override = pageAnchorMap.get(anchorKey);
          if (override?.source === 'suppressed') return null;
          if (override && override.label) {
            return override.label;
          }
          if (disableAutoLabels) return null;
          if (!modeChanged) return null;
          if (qMode === 'objective') return '5지선다형';
          return '단답형';
        })
        : pageQs.map(() => null);
      const defaultTopPt = titleHeader ? 16 : 9.2;
      const defaultPaddingTopPt = titleHeader ? 27 : 35.8;
      pageLabels.forEach((label, idx) => {
        const columnIndex = idx < pageLeftSlots ? 0 : 1;
        const rowIndex = idx < pageLeftSlots ? idx : (idx - pageLeftSlots);
        const anchorKey = `${columnIndex}:${rowIndex}`;
        const override = pageAnchorMap.get(anchorKey);
        if (override?.source === 'suppressed') {
          autoColumnLabelAnchors.push({
            page: pageNo,
            columnIndex,
            rowIndex,
            label: '',
            source: 'suppressed',
            topPt: defaultTopPt,
            paddingTopPt: defaultPaddingTopPt,
          });
          return;
        }
        if (!label) return;
        autoColumnLabelAnchors.push({
          page: pageNo,
          columnIndex,
          rowIndex,
          label,
          source: override?.source === 'manual' ? 'manual' : 'auto',
          topPt: defaultTopPt,
          paddingTopPt: defaultPaddingTopPt,
        });
      });
      // 모의고사형 하단 확인 사항 박스 결정 (columnIndex: 1, rowIndex: 99).
      //   - 공통 마지막 페이지(다음 페이지가 선택과목/추가 제목 페이지): 선택과목 안내 포함 박스
      //   - 전체 마지막 페이지: 단축형 확인 사항 박스
      let parsedPageNotice = null;
      if (isMockExamProfile && !hidePreviewHeader) {
        const noticeOverride = pageAnchorMap.get('1:99');
        if (noticeOverride?.source === 'suppressed') {
          autoColumnLabelAnchors.push({
            page: pageNo,
            columnIndex: 1,
            rowIndex: 99,
            label: '',
            source: 'suppressed',
            topPt: 0,
            paddingTopPt: 0,
          });
        } else if (noticeOverride && noticeOverride.label) {
          parsedPageNotice = parseMockPageNoticeLabel(noticeOverride.label);
          if (parsedPageNotice) {
            autoColumnLabelAnchors.push({
              page: pageNo,
              columnIndex: 1,
              rowIndex: 99,
              label: noticeOverride.label,
              source: noticeOverride.source === 'manual' ? 'manual' : 'auto',
              topPt: 0,
              paddingTopPt: 0,
            });
          }
        } else if (!disableAutoLabels) {
          const isPreElectivePage = pageNo < pages.length && (
            titlePageSet.has(pageNo + 1)
            || (pageElectives[pageNo] && pageElectives[pageNo] !== pageElectives[pageNo - 1])
          );
          if (isPreElectivePage) {
            const nextHeaderSub = String(titlePageHeaderMap.get(pageNo + 1)?.subtitle || '').trim();
            const nextElective = nextHeaderSub
              || pageElectives[pageNo]
              || firstDetectedElective
              || '확률과 통계';
            const cleanNext = nextElective.replace(/^\(|\)$/g, '').trim() || '확률과 통계';
            const autoLabel = cleanNext.includes('선택과목')
              ? cleanNext
              : `선택과목(${cleanNext})`;
            parsedPageNotice = parseMockPageNoticeLabel(autoLabel);
          } else if (pageNo === pages.length) {
            parsedPageNotice = parseMockPageNoticeLabel('확인 사항');
          }
          if (parsedPageNotice) {
            autoColumnLabelAnchors.push({
              page: pageNo,
              columnIndex: 1,
              rowIndex: 99,
              label: parsedPageNotice.label,
              source: 'auto',
              topPt: 0,
              paddingTopPt: 0,
            });
          }
        }
      }
      if (parsedPageNotice) {
        parts.push(`\\gdef\\mockPageNoticeEmphasis{${escapeLatexText(parsedPageNotice.emphasisText)}}`);
        parts.push(
          `\\AtBeginShipoutNext{\\global\\mockpagenoticetrue\\global\\mockpagenoticefull${parsedPageNotice.mode === 'full' ? 'true' : 'false'}}`,
        );
      } else if (isMockExamProfile) {
        parts.push('\\AtBeginShipoutNext{\\global\\mockpagenoticefalse\\global\\mockpagenoticefullfalse}');
      }
      parts.push(
        renderMockGridPageLatex(pages[i], {
          leftSlots: pageLeftSlots,
          rightSlots: pageRightSlots,
          showQuestionNumber: !hideQuestionNumber,
          questionNumberPlacement,
          questionNumberFormat,
          isFirstPage: i === 0 && !titleHeader,
          stemSizePt: effectiveStemSizePt,
          aboveNumberFontPtOverride: assignmentAboveNumberFontPt,
          includeQuestionScore,
          questionScoreByQuestionId,
          isAssignmentProfile,
          isGyeongsinProfile,
          isNeunginProfile,
          isDaeryunProfile,
          isDongdoProfile,
          isSoseonProfile,
          isOseongProfile,
          isJeonghwaProfile,
          isHwanggeumProfile,
          isLastProblemPage: i === pages.length - 1,
          mockNoticeReservePt: parsedPageNotice ? parsedPageNotice.reservePt : 0,
          titleHeader,
          sectionLabels: pageLabels,
          pageMacroPrefix: toPageMacroPrefix(i),
          pairAnchorMeasure,
          pairAnchorOffsets,
          pairAnchor2Pass,
          columnHeightPt: guardColumnHeightPtForPage(pageNo, titleHeader),
          denseFlow: isDenseFlowMode,
          denseQuestionGapPt: denseGaps.normalGapPt,
          denseSetGapPt: denseGaps.setItemGapPt,
        }),
      );
      parts.push('\n');
    }
    if (effectiveLayoutMeta) {
      effectiveLayoutMeta.columnLabelAnchors = autoColumnLabelAnchors;
    }
  } else {
    if (!hidePreviewHeader && (titlePageTopText || subjectTitle)) {
      parts.push('\\begin{center}');
      if (titlePageTopText) {
        parts.push(`{\\small ${escapeLatexText(titlePageTopText)}}\\\\[4pt]`);
      }
      parts.push(`{\\Large\\bfseries ${escapeLatexText(subjectTitle)}}`);
      parts.push('\\end{center}');
      parts.push('\\vspace{6pt}');
      parts.push('\\hrule\\vspace{8pt}\n');
    }

    const forcePagePerQuestion =
      parsePositiveInt(maxQuestionsPerPage, 0) === 1 && columns < 2;
    const simplePerPage = parsePositiveInt(maxQuestionsPerPage, 0);
    const chunkSimplePages = columns >= 2 && simplePerPage > 0 && simplePerPage < 99;
    const simplePages = [];
    if (chunkSimplePages) {
      for (let start = 0; start < visualQList.length; start += simplePerPage) {
        simplePages.push(visualQList.slice(start, start + simplePerPage));
      }
    } else {
      simplePages.push(visualQList);
    }

    for (let pageIdx = 0; pageIdx < simplePages.length; pageIdx += 1) {
      const pageQuestions = simplePages[pageIdx];
      if (pageIdx > 0) parts.push('\\newpage\n');

      if (columns >= 2) {
        // 학생 단일 문항은 측정·크롭이 쓰는 단 폭(0.4775\linewidth-4pt)에
        // 그대로 조판한다. multicols 절반 폭은 그 값과 달라 한 줄 글자 수가 어긋난다.
        // 그 외 2단은 균형 배치 없는 multicols 가 아니라 일반 multicols 를 쓴다.
        parts.push(
          singleQuestionContentPage
            ? '\\noindent\\begin{minipage}[t]{\\dimexpr 0.4775\\linewidth-4pt\\relax}\n'
            : `\\begin{multicols}{${columns}}\n`,
        );
      }

      for (let i = 0; i < pageQuestions.length; i++) {
        if (i > 0) {
          if (forcePagePerQuestion) {
            parts.push('\\newpage\n');
          } else if (simplePerPage >= 99) {
            const gapPt = areSameContinualSetItems(pageQuestions[i - 1], pageQuestions[i])
              ? denseFlowGapsForPaper(paper).setItemGapPt
              : denseFlowGapsForPaper(paper).normalGapPt;
            parts.push(`\\vspace{${gapPt}pt}\n`);
          } else {
            parts.push('\\vspace{10pt}\n');
          }
        }

        const q = pageQuestions[i];
        let sectionLabel = null;
        const qMode = q?.mode
          || q?.questionMode
          || q?.export_mode
          || q?.exportMode
          || 'objective';

        if (isMock) {
          const effectiveLabelMode = isMockExamProfile
            ? (qMode === 'objective' ? 'objective' : 'subjective')
            : qMode;
          if (effectiveLabelMode !== lastMode) {
            if (effectiveLabelMode === 'objective') sectionLabel = '5지선다형';
            else if (effectiveLabelMode === 'essay') sectionLabel = '서술형';
            else sectionLabel = '단답형';
            lastMode = effectiveLabelMode;
          }
        }

        parts.push(
          renderOneQuestion(q, {
            sectionLabel,
            showQuestionNumber: !hideQuestionNumber,
            questionNumberPlacement,
            questionNumberFormat,
            mode: qMode,
            stemSizePt: effectiveStemSizePt,
            aboveNumberFontPtOverride: assignmentAboveNumberFontPt,
            includeQuestionScore,
            questionScoreByQuestionId,
            layoutColumns: columns,
          }),
        );
        parts.push('\n');
      }

      if (columns >= 2) {
        parts.push(
          singleQuestionContentPage
            ? '\\end{minipage}\n'
            : '\\end{multicols}\n',
        );
      }
    }
  }

  // 빠른정답·해설은 본문 뒤에 기존 부록 양식으로 붙인다. 쪽 나눔은 함수 안에서 한다.
  appendQuickAnswerAppendix(qList);

  parts.push('\\end{document}\n');
  if (effectiveLayoutMeta && !Array.isArray(effectiveLayoutMeta.columnLabelAnchors)) {
    effectiveLayoutMeta.columnLabelAnchors = [];
  }
  return parts.join('\n');
}
