// M5 반가워요 화면 둘째 줄: 오늘 등원 후 기준 풀이 지표.
//
//  - sec_per_problem   : (등원 후 경과시간 - 학원 설정 휴식시간) / 오늘 통과한 문항 수
//  - accuracy_percent  : 오늘 처음 채점받은 문항 중 첫 채점에서 맞은 비율
//  - avg_fix_x10       : 틀렸다가 오늘 고쳐서 통과한 문항만 골라, 통과 전까지 틀린 횟수의 평균 × 10
//
// 값이 없으면 -1. 계획(목표) 저장 여부와 무관하게 채점 기록(learning_attempts)만으로 계산한다.
// 숙제 검사로 남은 기록(오늘 첫 검사인 숙제 과제 문항의 오늘 첫 선생님 채점)은
// 등원 후에 푼 것이 아니므로 통과·정답률 계산에서 뺀다. 그 뒤 수업 중에 고쳐서 통과한 것은 센다.

const GRADED = new Set(['correct', 'wrong', 'partial']);

export const EMPTY_TODAY_STATS = Object.freeze({
  sec_per_problem: -1,
  accuracy_percent: -1,
  avg_fix_x10: -1
});

function ms(value) {
  const t = new Date(value).getTime();
  return Number.isFinite(t) ? t : 0;
}

function attemptKey(a) {
  return a.round_id ? `r:${a.round_id}` : (a.crop_id ? `c:${a.crop_id}` : `q:${a.pb_question_uid}`);
}

function byTime(a, b) {
  const d = ms(a.attempted_at) - ms(b.attempted_at);
  if (d !== 0) return d;
  return String(a.id) < String(b.id) ? -1 : (String(a.id) > String(b.id) ? 1 : 0);
}

/**
 * @param {object} p
 * @param {Array} p.todayAttempts  등원 이후 채점 기록 {id, round_id, crop_id, pb_question_uid, result, attempted_at, scored_by, item_id}
 * @param {Array} p.roundHistory   오늘 건드린 회차들의 전체 채점 기록(같은 모양, 과거 포함)
 * @param {Iterable<string>} p.hwCheckItemIds 오늘 숙제 검사를 한 과제 id
 * @param {number} p.productiveSeconds 등원 후 경과시간에서 휴식을 뺀 초
 */
export function computeM5TodayStats({ todayAttempts, roundHistory, hwCheckItemIds, productiveSeconds }) {
  const hwItems = new Set(hwCheckItemIds || []);
  const today = (todayAttempts || []).filter((a) => GRADED.has(a.result)).slice().sort(byTime);
  if (today.length === 0) return { ...EMPTY_TODAY_STATS };

  // 숙제 검사 기록 표시: 검사한 과제의 문항별 오늘 첫 기록이 선생님 채점이면 숙제 검사다.
  const seenItemProblem = new Set();
  const hwCheckIds = new Set();
  for (const a of today) {
    if (!a.item_id || !hwItems.has(a.item_id)) continue;
    const k = `${a.item_id}|${a.crop_id || a.pb_question_uid || ''}`;
    if (seenItemProblem.has(k)) continue;
    seenItemProblem.add(k);
    if (a.scored_by === 'teacher') hwCheckIds.add(a.id);
  }

  // 문항(회차)별 전체 기록. 회차가 없는 기록은 오늘 것만 안다.
  const history = new Map();
  const seenIds = new Set();
  const push = (a) => {
    if (!GRADED.has(a.result) || seenIds.has(a.id)) return;
    seenIds.add(a.id);
    const k = attemptKey(a);
    if (!history.has(k)) history.set(k, []);
    history.get(k).push(a);
  };
  for (const a of roundHistory || []) push(a);
  for (const a of today) push(a);
  for (const list of history.values()) list.sort(byTime);

  const todayIds = new Set(today.map((a) => a.id));
  let passed = 0;
  let firstTotal = 0;
  let firstCorrect = 0;
  let fixedProblems = 0;
  let fixCount = 0;

  for (const list of history.values()) {
    const first = list[0];
    // 정답률: 이 문항의 첫 채점이 오늘이고 숙제 검사가 아닐 때만 센다.
    if (todayIds.has(first.id) && !hwCheckIds.has(first.id)) {
      firstTotal += 1;
      if (first.result === 'correct') firstCorrect += 1;
    }
    // 통과: 이 문항의 첫 정답이 오늘이고 숙제 검사가 아닐 때.
    const passIdx = list.findIndex((a) => a.result === 'correct');
    if (passIdx < 0) continue;
    const pass = list[passIdx];
    if (!todayIds.has(pass.id) || hwCheckIds.has(pass.id)) continue;
    passed += 1;
    if (passIdx > 0) {
      fixedProblems += 1;
      fixCount += passIdx;   // 통과 전까지 틀린(부분 정답 포함) 채점 수 = 고친 횟수
    }
  }

  const seconds = Math.max(0, Math.floor(Number(productiveSeconds) || 0));
  return {
    sec_per_problem: passed > 0 && seconds > 0 ? Math.round(seconds / passed) : -1,
    accuracy_percent: firstTotal > 0 ? Math.round((firstCorrect * 100) / firstTotal) : -1,
    avg_fix_x10: fixedProblems > 0 ? Math.round((fixCount * 10) / fixedProblems) : -1
  };
}

/** 등원~지금 구간에서 학원 설정 휴식시간과 겹치는 초. breakTimes 는 operating_hours.break_times(문자열 또는 배열). */
export function breakOverlapSeconds(arrivalMs, endMs, breakTimesByDow) {
  let total = 0;
  const KST = 9 * 60 * 60 * 1000;
  const dayMs = 24 * 60 * 60 * 1000;
  const firstDay = Math.floor((arrivalMs + KST) / dayMs);
  const lastDay = Math.floor((endMs + KST) / dayMs);
  for (let d = firstDay; d <= lastDay; d += 1) {
    const dayStartUtc = d * dayMs - KST;
    // operating_hours.day_of_week: 월=0 … 일=6. 1970-01-01(d=0)은 목요일.
    const dow = (((d + 3) % 7) + 7) % 7;
    let list = breakTimesByDow.get(dow);
    if (typeof list === 'string') {
      try { list = JSON.parse(list); } catch { list = []; }
    }
    if (!Array.isArray(list)) continue;
    for (const b of list) {
      const s = dayStartUtc + ((Number(b?.startHour) || 0) * 60 + (Number(b?.startMinute) || 0)) * 60000;
      const e = dayStartUtc + ((Number(b?.endHour) || 0) * 60 + (Number(b?.endMinute) || 0)) * 60000;
      const overlap = Math.min(endMs, e) - Math.max(arrivalMs, s);
      if (overlap > 0) total += Math.floor(overlap / 1000);
    }
  }
  return total;
}

/** DB에서 재료를 읽어 지표를 계산한다. 실패하면 빈 값(-1)을 돌려준다(반가워요 화면의 다른 값에는 영향 없음). */
export async function loadM5TodayStats(supa, academy_id, student_id, arrivalTime, now = Date.now()) {
  try {
    const arrivalMs = ms(arrivalTime);
    if (!arrivalMs || arrivalMs >= now) return { ...EMPTY_TODAY_STATS };
    const arrivalIso = new Date(arrivalMs).toISOString();
    const cols = 'id, round_id, crop_id, pb_question_uid, result, attempted_at, scored_by, session_id, homework_item_problem_id';

    const { data: todayRows, error: todayErr } = await supa
      .from('learning_attempts')
      .select(cols)
      .eq('academy_id', academy_id)
      .eq('student_id', student_id)
      .gte('attempted_at', arrivalIso)
      .in('result', [...GRADED])
      .limit(2000);
    if (todayErr) throw todayErr;
    const today = todayRows || [];
    if (today.length === 0) return { ...EMPTY_TODAY_STATS };

    // 기록 → 과제 id (배정 문항 우선, 없으면 풀이 자리의 과제).
    const hipIds = [...new Set(today.map((a) => a.homework_item_problem_id).filter(Boolean))];
    const sessionIds = [...new Set(today.map((a) => a.session_id).filter(Boolean))];
    const hipItem = new Map();
    const sessionItem = new Map();
    if (hipIds.length > 0) {
      const { data, error } = await supa.from('homework_item_problems').select('id, homework_item_id').in('id', hipIds);
      if (error) throw error;
      for (const r of data || []) hipItem.set(r.id, r.homework_item_id);
    }
    if (sessionIds.length > 0) {
      const { data, error } = await supa.from('learning_sessions').select('id, homework_item_id').in('id', sessionIds);
      if (error) throw error;
      for (const r of data || []) sessionItem.set(r.id, r.homework_item_id);
    }
    for (const a of today) {
      a.item_id = hipItem.get(a.homework_item_problem_id) || sessionItem.get(a.session_id) || null;
    }

    // 오늘 숙제 검사를 한 과제: 오늘 검사가 그 배정의 첫 검사이고 실제로 채점했다.
    const itemIds = [...new Set(today.map((a) => a.item_id).filter(Boolean))];
    const hwCheckItemIds = new Set();
    if (itemIds.length > 0) {
      const kstDay = new Date(now + 9 * 60 * 60 * 1000).toISOString().slice(0, 10);
      const dayStart = `${kstDay}T00:00:00+09:00`;
      const { data: checks, error: checkErr } = await supa
        .from('homework_assignment_checks')
        .select('assignment_id, homework_item_id, checked_at, outcome')
        .eq('academy_id', academy_id)
        .eq('student_id', student_id)
        .in('homework_item_id', itemIds);
      if (checkErr) throw checkErr;
      const firstByAssignment = new Map();
      for (const c of checks || []) {
        const prev = firstByAssignment.get(c.assignment_id);
        if (!prev || ms(c.checked_at) < ms(prev.checked_at)) firstByAssignment.set(c.assignment_id, c);
      }
      for (const c of firstByAssignment.values()) {
        const outcome = c.outcome || 'graded';
        if (ms(c.checked_at) >= ms(dayStart) && outcome !== 'not_done' && outcome !== 'left_behind') {
          hwCheckItemIds.add(c.homework_item_id);
        }
      }
    }

    // 오늘 건드린 회차의 과거 기록(틀린 횟수는 이전 수업 것도 포함해서 센다).
    const roundIds = [...new Set(today.map((a) => a.round_id).filter(Boolean))];
    const roundHistory = [];
    for (let i = 0; i < roundIds.length; i += 100) {
      const { data, error } = await supa
        .from('learning_attempts')
        .select('id, round_id, crop_id, pb_question_uid, result, attempted_at, scored_by')
        .in('round_id', roundIds.slice(i, i + 100))
        .lt('attempted_at', arrivalIso)
        .in('result', [...GRADED])
        .limit(5000);
      if (error) throw error;
      roundHistory.push(...(data || []));
    }

    const { data: hours, error: hoursErr } = await supa
      .from('operating_hours')
      .select('day_of_week, break_times')
      .eq('academy_id', academy_id);
    if (hoursErr) throw hoursErr;
    const breaks = new Map((hours || []).map((h) => [Number(h.day_of_week), h.break_times]));
    const gross = Math.floor((now - arrivalMs) / 1000);
    const productiveSeconds = Math.max(0, gross - breakOverlapSeconds(arrivalMs, now, breaks));

    return computeM5TodayStats({ todayAttempts: today, roundHistory, hwCheckItemIds, productiveSeconds });
  } catch (e) {
    console.error('[gateway] welcome today stats error', e);
    return { ...EMPTY_TODAY_STATS };
  }
}
