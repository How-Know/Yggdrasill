import test from 'node:test';
import assert from 'node:assert/strict';
import { computeM5TodayStats, breakOverlapSeconds } from '../src/m5_today_stats.js';

const at = (min) => new Date(Date.UTC(2026, 11, 4, 7, min)).toISOString();   // 16:00 KST + min
let seq = 0;
const A = (round, result, min, extra = {}) => ({
  id: `a${String(++seq).padStart(4, '0')}`, round_id: round, crop_id: `crop-${round}`, result,
  attempted_at: at(min), scored_by: 'teacher', item_id: 'item-class', ...extra
});

test('기록이 없으면 전부 -1', () => {
  assert.deepEqual(
    computeM5TodayStats({ todayAttempts: [], roundHistory: [], hwCheckItemIds: [], productiveSeconds: 600 }),
    { sec_per_problem: -1, accuracy_percent: -1, avg_fix_x10: -1 }
  );
});

test('문제당 시간, 정답률, 고친 횟수', () => {
  const today = [
    A('r1', 'correct', 10),                      // 한 번에 맞음
    A('r2', 'wrong', 10), A('r2', 'correct', 20), // 1번 고침
    A('r3', 'wrong', 10), A('r3', 'partial', 20), A('r3', 'correct', 30), // 2번 고침
    A('r4', 'wrong', 30),                         // 아직 통과 못 함
    A('r1', 'correct', 40)                        // 다시 저장: 무시
  ];
  const s = computeM5TodayStats({ todayAttempts: today, roundHistory: [], hwCheckItemIds: [], productiveSeconds: 1800 });
  assert.equal(s.sec_per_problem, 600);       // 1800초 / 통과 3문항
  assert.equal(s.accuracy_percent, 25);       // 첫 채점 4문항 중 1문항
  assert.equal(s.avg_fix_x10, 15);            // (1 + 2) / 2문항
});

test('이전 수업에서 틀린 횟수도 고친 횟수에 들어가고, 정답률에서는 빠진다', () => {
  const old = [A('r9', 'wrong', -3000), A('r9', 'wrong', -2000)];
  const today = [A('r9', 'correct', 5)];
  const s = computeM5TodayStats({ todayAttempts: today, roundHistory: old, hwCheckItemIds: [], productiveSeconds: 300 });
  assert.equal(s.sec_per_problem, 300);
  assert.equal(s.accuracy_percent, -1);
  assert.equal(s.avg_fix_x10, 20);
});

test('숙제 검사 기록은 통과·정답률에서 빼고, 수업 중 고친 것은 센다', () => {
  const hw = { item_id: 'item-hw' };
  const today = [
    A('h1', 'correct', 1, hw),                       // 숙제 검사에서 맞음: 등원 후 푼 것이 아님
    A('h2', 'wrong', 1, hw), A('h2', 'correct', 15, hw) // 숙제에서 틀린 것을 수업 중 고침
  ];
  const s = computeM5TodayStats({ todayAttempts: today, roundHistory: [], hwCheckItemIds: ['item-hw'], productiveSeconds: 900 });
  assert.equal(s.sec_per_problem, 900);
  assert.equal(s.accuracy_percent, -1);
  assert.equal(s.avg_fix_x10, 10);
});

test('휴식시간은 등원~지금과 겹치는 만큼만 뺀다', () => {
  // 2026-12-04 는 금요일(월=0 → 4). 18:00~18:30 휴식.
  const breaks = new Map([[4, JSON.stringify([{ startHour: 18, startMinute: 0, endHour: 18, endMinute: 30 }])]]);
  const arrival = Date.parse('2026-12-04T17:00:00+09:00');
  assert.equal(breakOverlapSeconds(arrival, Date.parse('2026-12-04T17:50:00+09:00'), breaks), 0);
  assert.equal(breakOverlapSeconds(arrival, Date.parse('2026-12-04T18:10:00+09:00'), breaks), 600);
  assert.equal(breakOverlapSeconds(arrival, Date.parse('2026-12-04T19:00:00+09:00'), breaks), 1800);
});
