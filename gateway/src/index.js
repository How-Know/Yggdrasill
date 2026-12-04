import 'dotenv/config';
import mqtt from 'mqtt';
import { v4 as uuidv4 } from 'uuid';
import { createClient } from '@supabase/supabase-js';
import { readFileSync, existsSync } from 'fs';
import Ajv from 'ajv';
import sharp from 'sharp';
import {
  createM5HomeworksEnvelope,
  sanitizeGroupsForDevicePayload as sanitizeM5GroupsForDevicePayload
} from './m5_sync_fingerprint.js';
import { isM5SyncAckMatch } from './m5_sync_ack.js';
import { loadM5TodayStats, EMPTY_TODAY_STATS } from './m5_today_stats.js';

const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_ANON = process.env.SUPABASE_ANON_KEY;
const SUPABASE_SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY || SUPABASE_ANON;
const MQTT_URL = process.env.MQTT_URL; // e.g. mqtts://broker:8883
const MQTT_USER = process.env.MQTT_USERNAME;
const MQTT_PASS = process.env.MQTT_PASSWORD;
const MQTT_CA_PATH = process.env.MQTT_CA_PATH;
const MQTT_CLIENT_ID = process.env.MQTT_CLIENT_ID || `ygg-gateway-${uuidv4()}`;
const MQTT_KEEPALIVE_SEC = Number.parseInt(process.env.MQTT_KEEPALIVE_SEC ?? '15', 10);
const MQTT_CONNECT_TIMEOUT_MS = Number.parseInt(process.env.MQTT_CONNECT_TIMEOUT_MS ?? '30000', 10);
const MQTT_RECONNECT_PERIOD_MS = Number.parseInt(process.env.MQTT_RECONNECT_PERIOD_MS ?? '3000', 10);
const MQTT_CLEAN_SESSION = String(process.env.MQTT_CLEAN_SESSION ?? 'false').toLowerCase() === 'true';
const GW_HEALTH_INTERVAL_MS = Number.parseInt(process.env.GW_HEALTH_INTERVAL_MS ?? '10000', 10);
const GW_STALE_WARN_MS = Number.parseInt(process.env.GW_STALE_WARN_MS ?? '90000', 10);
const GW_STALE_HARD_RESET_MS = Number.parseInt(process.env.GW_STALE_HARD_RESET_MS ?? '180000', 10);
// 인바운드 유휴(메시지 없음)만으로 연결을 강제 종료(close+reconnect)하지 않는다.
// 진짜 끊김은 MQTT keepalive가 감지해 자동 재접속하므로, 파괴적 hard reset은
// 명시적 opt-in일 때만 수행한다(기본 비활성). 재접속 순간 in-flight bind 유실 방지.
const GW_STALE_HARD_RESET_ENABLED =
  String(process.env.GW_STALE_HARD_RESET_ENABLED ?? 'false').toLowerCase() === 'true';
const GW_STALE_ACTIVITY_WINDOW_MS = Number.parseInt(process.env.GW_STALE_ACTIVITY_WINDOW_MS ?? '600000', 10);
const GW_RECOVERY_COOLDOWN_MS = Number.parseInt(process.env.GW_RECOVERY_COOLDOWN_MS ?? '60000', 10);
const M5_FULL_RESYNC_DELAY_MS = Number.parseInt(process.env.M5_FULL_RESYNC_DELAY_MS ?? '1500', 10);
const M5_FULL_RESYNC_COOLDOWN_MS = Number.parseInt(process.env.M5_FULL_RESYNC_COOLDOWN_MS ?? '30000', 10);
const M5_SYNC_ACK_TIMEOUT_MS = Number.parseInt(process.env.M5_SYNC_ACK_TIMEOUT_MS ?? '12000', 10);
const M5_REVISION_POLL_MS = Number.parseInt(process.env.M5_REVISION_POLL_MS ?? '15000', 10);
const M5_SAFETY_RESYNC_MS = Number.parseInt(process.env.M5_SAFETY_RESYNC_MS ?? '300000', 10);
// 학생 수가 LVGL 정지의 촉발 조건인지 확인하기 위한 단일 기기 A/B 테스트.
// 다른 M5의 등원 목록은 그대로 유지한다.
const M5_STUDENT_LIST_TEST_DEVICE_ID = 'm5-device-013';
const M5_STUDENT_LIST_TEST_LIMIT = 20;

if (!SUPABASE_URL || !SUPABASE_SERVICE || !MQTT_URL) {
  console.error('[gateway] Missing envs');
  process.exit(1);
}

const supa = createClient(SUPABASE_URL, SUPABASE_SERVICE);

const schema = JSON.parse(readFileSync(new URL('../../infra/messaging/schemas/homework_command.v1.json', import.meta.url)));
const ajv = new Ajv({ allErrors: true, strict: false });
const validate = ajv.compile(schema);

const nowMs = () => Date.now();
const validInt = (value, fallback) =>
  Number.isFinite(value) && value > 0 ? Math.trunc(value) : fallback;

const cfg = {
  keepaliveSec: validInt(MQTT_KEEPALIVE_SEC, 15),
  connectTimeoutMs: validInt(MQTT_CONNECT_TIMEOUT_MS, 30000),
  reconnectPeriodMs: validInt(MQTT_RECONNECT_PERIOD_MS, 3000),
  cleanSession: MQTT_CLEAN_SESSION,
  healthIntervalMs: validInt(GW_HEALTH_INTERVAL_MS, 10000),
  staleWarnMs: validInt(GW_STALE_WARN_MS, 90000),
  staleHardMs: validInt(GW_STALE_HARD_RESET_MS, 180000),
  staleHardEnabled: GW_STALE_HARD_RESET_ENABLED,
  staleActivityWindowMs: validInt(GW_STALE_ACTIVITY_WINDOW_MS, 600000),
  recoveryCooldownMs: validInt(GW_RECOVERY_COOLDOWN_MS, 60000),
  m5FullResyncDelayMs: validInt(M5_FULL_RESYNC_DELAY_MS, 1500),
  m5FullResyncCooldownMs: validInt(M5_FULL_RESYNC_COOLDOWN_MS, 30000),
  m5SyncAckTimeoutMs: validInt(M5_SYNC_ACK_TIMEOUT_MS, 12000),
  m5RevisionPollMs: validInt(M5_REVISION_POLL_MS, 15000),
  m5SafetyResyncMs: validInt(M5_SAFETY_RESYNC_MS, 300000)
};
const GROUP_CMD_V2_DEVICE_ID = process.env.GROUP_CMD_V2_DEVICE_ID || 'm5-device-001';
const GROUP_CMD_V2_LOG_TAG = 'GROUP_CMD_V2';
const GROUP_CMD_V2_SUPPRESS_MS = validInt(
  Number.parseInt(process.env.GROUP_CMD_V2_SUPPRESS_MS ?? '1800', 10),
  1800
);
const HOMEWORK_PUSH_COALESCE_MS = validInt(
  Number.parseInt(process.env.HOMEWORK_PUSH_COALESCE_MS ?? '140', 10),
  140
);
const M5_BIND_CONFIRM_REFRESH_DELAY_MS = validInt(
  Number.parseInt(process.env.M5_BIND_CONFIRM_REFRESH_DELAY_MS ?? '1500', 10),
  1500
);
const M5_GROUP_CHILDREN_LIMIT = validInt(
  Number.parseInt(process.env.M5_GROUP_CHILDREN_LIMIT ?? '3', 10),
  3
);
const M5_GROUP_COUNT_LIMIT = validInt(
  Number.parseInt(process.env.M5_GROUP_COUNT_LIMIT ?? '8', 10),
  8
);

function logEvent(level, message, payload = {}) {
  const body = Object.keys(payload).length ? payload : undefined;
  if (body) console[level](message, body);
  else console[level](message);
}

const sampledLogState = new Map();
function logSampled(key, intervalMs, level, message, payload = {}) {
  const now = nowMs();
  const prev = sampledLogState.get(key) || 0;
  if (now - prev < intervalMs) return;
  sampledLogState.set(key, now);
  logEvent(level, message, payload);
}

const gatewayState = {
  connected: false,
  lastConnectTs: 0,
  lastDisconnectTs: 0,
  lastMessageTs: 0,
  lastPublishTs: 0,
  lastSoftRecoverTs: 0,
  lastHardRecoverTs: 0,
  softRecoveries: 0,
  hardRecoveries: 0,
  lastInboundTopic: ''
};

const BASE_SUBSCRIPTIONS = [
  'academies/+/students/+/homework/+/command',
  'academies/+/devices/+/command',
  'academies/+/devices/+/presence',
  'academies/+/devices/+/diag',
  'academies/+/devices/+/sync_ack'
];

const tlsOpts = {};
if (MQTT_CA_PATH && existsSync(MQTT_CA_PATH)) {
  try {
    tlsOpts.ca = readFileSync(MQTT_CA_PATH);
    console.log('[gateway] TLS CA loaded');
  } catch (e) {
    console.warn('[gateway] TLS CA load failed', e);
  }
}

const client = mqtt.connect(MQTT_URL, {
  username: MQTT_USER,
  password: MQTT_PASS,
  protocolVersion: 5,
  clean: cfg.cleanSession,
  clientId: MQTT_CLIENT_ID,
  keepalive: cfg.keepaliveSec,
  reconnectPeriod: cfg.reconnectPeriodMs,
  connectTimeout: cfg.connectTimeoutMs,
  ...tlsOpts
});

const rawPublish = client.publish.bind(client);
function publish(topic, payload, options = { qos: 1, retain: false }) {
  gatewayState.lastPublishTs = nowMs();
  rawPublish(topic, payload, options);
}

function subscribeBaseTopics(reason = 'connect') {
  for (const topic of BASE_SUBSCRIPTIONS) {
    client.subscribe(topic, { qos: 1 }, (err) => {
      if (err) {
        logEvent('error', '[gateway] subscribe error', { reason, topic, error: err.message ?? String(err) });
      }
    });
  }
}

function softRecover(reason) {
  const now = nowMs();
  if (now - gatewayState.lastSoftRecoverTs < cfg.recoveryCooldownMs) return;
  gatewayState.lastSoftRecoverTs = now;
  gatewayState.softRecoveries += 1;
  logEvent('warn', '[gateway] watchdog soft recover', {
    reason,
    lastMessageAgeMs: gatewayState.lastMessageTs ? now - gatewayState.lastMessageTs : null,
    softRecoveries: gatewayState.softRecoveries
  });
  subscribeBaseTopics(`watchdog:${reason}`);
}

function hardRecover(reason) {
  const now = nowMs();
  if (now - gatewayState.lastHardRecoverTs < cfg.recoveryCooldownMs) return;
  gatewayState.lastHardRecoverTs = now;
  gatewayState.hardRecoveries += 1;
  logEvent('error', '[gateway] watchdog hard recover', {
    reason,
    lastMessageAgeMs: gatewayState.lastMessageTs ? now - gatewayState.lastMessageTs : null,
    hardRecoveries: gatewayState.hardRecoveries
  });
  try {
    client.end(true, () => {
      try {
        client.reconnect();
      } catch (e) {
        logEvent('error', '[gateway] hard recover reconnect failed', { error: e?.message ?? String(e) });
      }
    });
  } catch (e) {
    logEvent('error', '[gateway] hard recover end failed', { error: e?.message ?? String(e) });
    try {
      client.reconnect();
    } catch (ee) {
      logEvent('error', '[gateway] hard recover fallback reconnect failed', { error: ee?.message ?? String(ee) });
    }
  }
}

function maybePublishAck(academyId, idempotencyKey, body) {
  if (!idempotencyKey) {
    logEvent('warn', '[gateway] missing idempotency key for ack', { academyId, action: body?.action });
    return;
  }
  publish(`academies/${academyId}/ack/${idempotencyKey}`, JSON.stringify(body), { qos: 1, retain: false });
}

client.on('connect', (packet = {}) => {
  gatewayState.connected = true;
  gatewayState.lastConnectTs = nowMs();
  logEvent('log', '[gateway] connected', {
    clientId: MQTT_CLIENT_ID,
    sessionPresent: !!packet.sessionPresent,
    keepaliveSec: cfg.keepaliveSec,
    cleanSession: cfg.cleanSession
  });
  subscribeBaseTopics('connect');
  scheduleFullM5HomeworkResync('mqtt:connect', true);
});

// simple idempotency cache (10 minutes TTL)
const processed = new Map(); // key -> timestamp
const IDEMP_TTL_MS = 10 * 60 * 1000;
const groupTransitionInflightUntil = new Map();
setInterval(() => {
  const now = Date.now();
  for (const [k, ts] of processed.entries()) if (now - ts > IDEMP_TTL_MS) processed.delete(k);
  for (const [k, ts] of groupTransitionInflightUntil.entries()) if (ts <= now) groupTransitionInflightUntil.delete(k);
}, 60 * 1000);

setInterval(() => {
  const now = nowMs();
  const lastActivityTs = Math.max(
    gatewayState.lastConnectTs || 0,
    gatewayState.lastMessageTs || 0,
    gatewayState.lastPublishTs || 0
  );

  logEvent('log', '[gateway] health', {
    connected: gatewayState.connected,
    lastConnectAgeMs: gatewayState.lastConnectTs ? now - gatewayState.lastConnectTs : null,
    lastMessageAgeMs: gatewayState.lastMessageTs ? now - gatewayState.lastMessageTs : null,
    lastPublishAgeMs: gatewayState.lastPublishTs ? now - gatewayState.lastPublishTs : null,
    softRecoveries: gatewayState.softRecoveries,
    hardRecoveries: gatewayState.hardRecoveries,
    lastInboundTopic: gatewayState.lastInboundTopic || null
  });

  if (!gatewayState.connected) return;
  if (!gatewayState.lastMessageTs) return;
  if (!lastActivityTs || now - lastActivityTs > cfg.staleActivityWindowMs) return;

  const staleMs = now - gatewayState.lastMessageTs;
  // 유휴(인바운드 없음)만으로는 연결을 강제 종료하지 않는다. 파괴적 hard reset은
  // opt-in일 때만 — 평소엔 비파괴적 재구독(soft)만 수행해 in-flight bind 유실을 막는다.
  if (cfg.staleHardEnabled && staleMs >= cfg.staleHardMs) {
    hardRecover('inbound_message_stale_hard');
    return;
  }
  if (staleMs >= cfg.staleWarnMs) {
    softRecover('inbound_message_stale_soft');
  }
}, cfg.healthIntervalMs);

logEvent('log', '[gateway] mqtt runtime config', {
  cleanSession: cfg.cleanSession,
  keepaliveSec: cfg.keepaliveSec,
  reconnectPeriodMs: cfg.reconnectPeriodMs,
  connectTimeoutMs: cfg.connectTimeoutMs,
  healthIntervalMs: cfg.healthIntervalMs,
  staleWarnMs: cfg.staleWarnMs,
  staleHardMs: cfg.staleHardMs,
  staleHardEnabled: cfg.staleHardEnabled,
  staleActivityWindowMs: cfg.staleActivityWindowMs,
  recoveryCooldownMs: cfg.recoveryCooldownMs,
  m5FullResyncDelayMs: cfg.m5FullResyncDelayMs,
  m5FullResyncCooldownMs: cfg.m5FullResyncCooldownMs,
  m5SyncAckTimeoutMs: cfg.m5SyncAckTimeoutMs,
  m5RevisionPollMs: cfg.m5RevisionPollMs,
  m5SafetyResyncMs: cfg.m5SafetyResyncMs
});

/** 학생 단위로 RPC+푸시를 직렬화해 빠른 연속 DB 이벤트 시 스냅샷 역전·중간 상태 유실 완화 */
const homeworkPublishChains = new Map();
const homeworkPublishCoalesce = new Map();
const m5SyncSequences = new Map();
const m5LatestSnapshots = new Map();
let m5FullResyncTimer = null;
let m5FullResyncInFlight = false;
let m5FullResyncPendingReason = null;
let m5FullResyncLastRunTs = 0;
let m5RevisionPollInFlight = false;
let m5RevisionPollCursorUtc = new Date(Date.now() - 2000);

function sanitizeGroupsForDevicePayload(groups) {
  return sanitizeM5GroupsForDevicePayload(groups, {
    groupLimit: M5_GROUP_COUNT_LIMIT,
    childrenLimit: M5_GROUP_CHILDREN_LIMIT
  });
}

function nextM5SyncSeq(academy_id, device_id, student_id) {
  const key = `${academy_id}::${device_id}::${student_id}`;
  const next = ((m5SyncSequences.get(key) || 0) + 1) >>> 0;
  m5SyncSequences.set(key, next);
  return next;
}

function m5SnapshotKey(academy_id, device_id) {
  return `${academy_id}::${device_id}`;
}

function publishHomeworksToDevice(academy_id, student_id, device_id, groups, source = 'unknown') {
  const payloadGroups = sanitizeGroupsForDevicePayload(groups || []);
  const envelope = createM5HomeworksEnvelope({
    academyId: academy_id,
    deviceId: device_id,
    studentId: student_id,
    groups: payloadGroups,
    source,
    syncSeq: nextM5SyncSeq(academy_id, device_id, student_id)
  });
  const topic = `academies/${academy_id}/devices/${device_id}/homeworks`;
  const payload = JSON.stringify(envelope);
  publish(topic, payload, { qos: 1, retain: false });
  const key = m5SnapshotKey(academy_id, device_id);
  m5LatestSnapshots.set(key, {
    academy_id,
    student_id,
    device_id,
    topic,
    payload,
    envelope,
    publishedAt: nowMs(),
    ackedAt: 0,
    cachedRetrySent: false,
    lastMismatchRecoveryAt: m5LatestSnapshots.get(key)?.lastMismatchRecoveryAt || 0
  });
  logEvent('log', '[gateway][m5-sync] publish', envelope.meta);
  return envelope;
}

function handleM5SyncAck(academy_id, device_id, msg) {
  if (msg?.type !== 'homeworks_apply') return;
  const key = m5SnapshotKey(academy_id, device_id);
  const latest = m5LatestSnapshots.get(key);
  if (!latest) {
    logSampled(
      `m5_sync_ack_without_snapshot:${key}`,
      10000,
      'log',
      '[gateway][m5-sync] status before snapshot',
      { academy_id, device_id, sync_fp: msg?.sync_fp || null }
    );
    return;
  }

  const appliedFp = (msg?.sync_fp || '').toString();
  const expectedFp = latest.envelope?.meta?.sync_fp || '';
  if (isM5SyncAckMatch(expectedFp, msg)) {
    latest.ackedAt = nowMs();
    latest.cachedRetrySent = false;
    logSampled(
      `m5_sync_ack:${key}:${appliedFp}`,
      5000,
      'log',
      '[gateway][m5-sync] ack matched',
      { academy_id, device_id, sync_fp: appliedFp, sync_seq: msg?.sync_seq ?? null }
    );
    return;
  }

  const now = nowMs();
  if (now - latest.lastMismatchRecoveryAt < cfg.m5SyncAckTimeoutMs) return;
  latest.lastMismatchRecoveryAt = now;
  logEvent('warn', '[gateway][m5-sync] ack mismatch; refreshing snapshot', {
    academy_id,
    device_id,
    expected_fp: expectedFp,
    applied_fp: appliedFp || null
  });
  void queueHomeworksToBoundDevices(
    latest.academy_id,
    latest.student_id,
    'sync_ack_mismatch'
  );
}

// Active homework groups + take-home (숙제) groups merged. The homework-only
// RPC is additive; if it's not deployed yet we degrade gracefully to active-only.
async function listM5GroupsWithHomework(academy_id, student_id) {
  const [act, hw, flags, pcFlags] = await Promise.all([
    supa.rpc('m5_list_homework_groups', { p_academy_id: academy_id, p_student_id: student_id }),
    supa.rpc('m5_list_homework_only_groups', { p_academy_id: academy_id, p_student_id: student_id }),
    supa.rpc('m5_group_test_naesin_flags', { p_academy_id: academy_id, p_student_id: student_id }),
    supa.rpc('m5_group_pending_complete_flags', { p_academy_id: academy_id, p_student_id: student_id })
  ]);
  if (act.error) return { data: null, error: act.error };
  const missingFnRe = /42883|PGRST202|does not exist|could not find the function|schema cache/i;
  // group_id → { is_test, is_naesin }
  const flagMap = new Map();
  if (flags.error) {
    const msg = `${flags.error.code || ''} ${flags.error.message || ''}`;
    if (!missingFnRe.test(msg)) {
      console.warn('[gateway] group_test_naesin_flags error', flags.error);
    }
  } else if (Array.isArray(flags.data)) {
    for (const f of flags.data) flagMap.set(f.group_id, { is_test: !!f.is_test, is_naesin: !!f.is_naesin });
  }
  // group_id → pending_complete (확인 vs 완료 구분: 완료 예정이면 인디케이터 4칸)
  const pendingCompleteMap = new Map();
  if (pcFlags.error) {
    const msg = `${pcFlags.error.code || ''} ${pcFlags.error.message || ''}`;
    if (!missingFnRe.test(msg)) {
      console.warn('[gateway] group_pending_complete_flags error', pcFlags.error);
    }
  } else if (Array.isArray(pcFlags.data)) {
    for (const f of pcFlags.data) pendingCompleteMap.set(f.group_id, !!f.pending_complete);
  }
  const applyFlags = (g) => {
    const f = flagMap.get(g.group_id);
    return {
      ...g,
      is_test: !!(f && f.is_test),
      is_naesin: !!(f && f.is_naesin),
      pending_complete: !!pendingCompleteMap.get(g.group_id)
    };
  };
  const active = (Array.isArray(act.data) ? act.data : []).map(applyFlags);
  let homework = [];
  if (hw.error) {
    const msg = `${hw.error.code || ''} ${hw.error.message || ''}`;
    if (!/42883|PGRST202|does not exist|could not find the function|schema cache/i.test(msg)) {
      console.warn('[gateway] homework_only_groups error', hw.error);
    }
  } else if (Array.isArray(hw.data)) {
    homework = hw.data.map((g) => ({ ...applyFlags(g), is_homework: true }));
    homework = await applyHomeworkLivePhase(academy_id, student_id, homework);
  }
  return { data: [...active, ...homework], error: null };
}

// 숙제 전용 목록 RPC는 phase/run_start를 항상 대기·null로 고정한다.
// 항목과 runtime의 실제 수행 상태를 덮어써서 M5가 시작을 실패로 보지 않게 한다.
async function applyHomeworkLivePhase(academy_id, student_id, groups) {
  const ids = [...new Set(groups.map((group) => group.group_id).filter(Boolean))];
  if (ids.length === 0) return groups;
  const kst = new Date(Date.now() + 9 * 60 * 60 * 1000);
  const todayEnd = `${kst.toISOString().slice(0, 10)}T23:59:59+09:00`;
  const [itemRes, runtimeRes, dueRes] = await Promise.all([
    supa
      .from('homework_group_items')
      .select('group_id, homework_items!inner(phase, run_start, completed_at, status)')
      .eq('academy_id', academy_id)
      .in('group_id', ids),
    supa
      .from('homework_group_runtime')
      .select('group_id, phase, run_start')
      .eq('academy_id', academy_id)
      .in('group_id', ids),
    supa
      .from('homework_assignments')
      .select('group_id, due_for_check_at, due_date, status')
      .eq('academy_id', academy_id)
      .eq('student_id', student_id)
      .in('group_id', ids)
      .in('status', ['assigned', 'carried_to_class'])
  ]);
  if (itemRes.error) {
    console.error('[gateway] homework live phase error', itemRes.error);
    return groups;
  }
  if (runtimeRes.error) {
    console.error('[gateway] homework runtime phase error', runtimeRes.error);
  }
  if (dueRes.error) {
    console.error('[gateway] homework due date error', dueRes.error);
  }
  const todayEndMs = new Date(todayEnd).getTime();
  const futureByGroup = new Map();
  for (const row of dueRes.data || []) {
    const dueMs = new Date(row.due_for_check_at || row.due_date || 0).getTime();
    if (!Number.isFinite(dueMs) || dueMs <= 0 || !row.group_id) continue;
    const prev = futureByGroup.get(row.group_id);
    if (prev == null || dueMs < prev) futureByGroup.set(row.group_id, dueMs);
  }
  const byGroup = new Map();
  for (const row of itemRes.data || []) {
    const item = row.homework_items;
    if (!item || item.completed_at || Number(item.status || 0) === 1) continue;
    const list = byGroup.get(row.group_id) || [];
    list.push(item);
    byGroup.set(row.group_id, list);
  }
  const runtimeByGroup = new Map((runtimeRes.data || []).map((row) => [row.group_id, row]));
  return groups.map((group) => {
    const due = futureByGroup.get(group.group_id);
    const homeworkFuture = due != null && due > todayEndMs;
    const items = byGroup.get(group.group_id) || [];
    if (items.length === 0) return { ...group, homework_future: homeworkFuture };
    let phase = 1;
    if (items.some((item) => item.run_start)) phase = 2;
    else if (items.some((item) => Number(item.phase) === 3)) phase = 3;
    else if (items.some((item) => Number(item.phase) === 4)) phase = 4;
    else phase = Math.max(1, ...items.map((item) => Number(item.phase) || 1));
    let runStart = phase === 2
      ? (items.find((item) => item.run_start)?.run_start || null)
      : null;
    const runtime = runtimeByGroup.get(group.group_id);
    if (runtime && Number(runtime.phase) === 2 && runtime.run_start) {
      phase = 2;
      runStart = runtime.run_start;
    }
    const children = Array.isArray(group.children)
      ? group.children.map((child) => ({
        ...child,
        phase,
        run_start: phase === 2 ? runStart : null
      }))
      : group.children;
    return {
      ...group,
      phase,
      run_start: runStart,
      children,
      homework_future: homeworkFuture
    };
  });
}

async function loadM5WelcomeStats(academy_id, student_id) {
  const kst = new Date(Date.now() + 9 * 60 * 60 * 1000);
  const day = kst.toISOString().slice(0, 10);
  const start = `${day}T00:00:00+09:00`;
  const end = `${day}T23:59:59+09:00`;
  const empty = { goal_saved: false, goal_count: 0, homework_due_count: 0, plan_minutes: 0, progress_percent: 0, ...EMPTY_TODAY_STATS };
  try {
    const { data: openRows, error: attErr } = await supa
      .from('attendance_records')
      .select('id, arrival_time, homework_plan_snapshot_minutes, homework_plan_snapshot_groups, homework_plan_snapshot_item_ids, homework_plan_snapshot_at, homework_draft_saved_at')
      .eq('academy_id', academy_id)
      .eq('student_id', student_id)
      .is('departure_time', null)
      .order('arrival_time', { ascending: false, nullsFirst: false })
      .limit(8);
    if (attErr) console.error('[gateway] welcome attendance error', attErr);
    const savedRows = (openRows || []).filter((row) => {
      const groups = row.homework_plan_snapshot_groups;
      return row.homework_plan_snapshot_at || row.homework_draft_saved_at
        || (Array.isArray(groups) && groups.length > 0);
    });
    savedRows.sort((a, b) => {
      const at = new Date(a.homework_plan_snapshot_at || a.homework_draft_saved_at || 0).getTime();
      const bt = new Date(b.homework_plan_snapshot_at || b.homework_draft_saved_at || 0).getTime();
      return bt - at;
    });
    const attendance = savedRows[0] || (openRows && openRows[0]) || null;
    let goal = 0;
    let doneMinutes = 0;
    const snapshotGroups = attendance && attendance.homework_plan_snapshot_groups;
    const snapshotItems = attendance && attendance.homework_plan_snapshot_item_ids;
    const snapshotItemIds = [];
    if (Array.isArray(snapshotGroups)) {
      for (const group of snapshotGroups) {
        const ids = group?.item_ids || group?.itemIds || [];
        if (Array.isArray(ids)) snapshotItemIds.push(...ids);
      }
    }
    if (snapshotItemIds.length === 0 && Array.isArray(snapshotItems)) {
      snapshotItemIds.push(...snapshotItems);
    }
    if (Array.isArray(snapshotGroups) && snapshotGroups.length > 0) {
      goal = snapshotGroups.length;
    } else if (snapshotItemIds.length > 0) {
      goal = snapshotItemIds.length;
    } else if (attendance && attendance.id) {
      const { data: plans, error: planErr } = await supa
        .from('homework_session_plan_items')
        .select('group_id, destination, resolution, recommended_minutes_snapshot')
        .eq('academy_id', academy_id)
        .eq('source_attendance_id', attendance.id)
        .neq('resolution', 'cancelled');
      if (planErr) console.error('[gateway] welcome plan items error', planErr);
      const groups = new Set();
      for (const row of plans || []) {
        if (row.destination === 'in_class' || row.destination === 'next_session') {
          if (row.group_id) groups.add(row.group_id);
          else groups.add(`item:${groups.size}`);
        }
        if (row.resolution === 'completed') {
          doneMinutes += Number(row.recommended_minutes_snapshot || 0);
        }
      }
      goal = groups.size;
    }
    if (snapshotItemIds.length > 0) {
      const { data: itemRows, error: itemErr } = await supa
        .from('homework_items')
        .select('id, recommended_minutes, recommended_minutes_auto, completed_at, status, phase')
        .eq('academy_id', academy_id)
        .eq('student_id', student_id)
        .in('id', snapshotItemIds);
      if (itemErr) console.error('[gateway] welcome completed items error', itemErr);
      const isDone = (item) => {
        const phase = Number(item?.phase ?? 1);
        const status = Number(item?.status ?? 0);
        return !!item?.completed_at || status === 1 || phase === 0;
      };
      const groupRecommended = (rows) => {
        const positive = [];
        for (const item of rows) {
          const minutes = Number(item.recommended_minutes) || Number(item.recommended_minutes_auto) || 0;
          if (minutes > 0) positive.push(minutes);
        }
        const raw = positive.reduce((sum, minutes) => sum + minutes, 0);
        return Math.max(0, raw - Math.max(positive.length - 1, 0) * 10);
      };
      const byId = new Map((itemRows || []).map((item) => [item.id, item]));
      if (Array.isArray(snapshotGroups) && snapshotGroups.length > 0) {
        let grouped = 0;
        for (const group of snapshotGroups) {
          const ids = group?.item_ids || group?.itemIds || [];
          const doneRows = (Array.isArray(ids) ? ids : [])
            .map((id) => byId.get(id))
            .filter((item) => item && isDone(item));
          grouped += groupRecommended(doneRows);
        }
        doneMinutes = grouped;
      } else {
        doneMinutes = groupRecommended((itemRows || []).filter(isDone));
      }
    }
    const { data: dueRows, error: dueErr } = await supa
      .from('homework_assignments')
      .select('group_id, homework_item_id')
      .eq('academy_id', academy_id)
      .eq('student_id', student_id)
      .gte('due_for_check_at', start)
      .lte('due_for_check_at', end);
    if (dueErr) console.error('[gateway] welcome homework due error', dueErr);
    const dueGroups = new Set();
    for (const row of dueRows || []) {
      dueGroups.add(row.group_id || `item:${row.homework_item_id || dueGroups.size}`);
    }
    let homeworkCount = dueGroups.size;
    if (homeworkCount === 0 && attendance && attendance.id) {
      const { data: hwPlans, error: hwErr } = await supa
        .from('homework_session_plan_items')
        .select('group_id')
        .eq('academy_id', academy_id)
        .eq('source_attendance_id', attendance.id)
        .eq('destination', 'homework')
        .neq('resolution', 'cancelled');
      if (hwErr) console.error('[gateway] welcome homework plan error', hwErr);
      homeworkCount = new Set((hwPlans || []).map((row) => row.group_id || row)).size;
    }
    const planMinutes = Number(attendance && attendance.homework_plan_snapshot_minutes) || 0;
    const percent = planMinutes > 0
      ? Math.max(0, Math.min(100, Math.round((doneMinutes * 100) / planMinutes)))
      : 0;
    // 아이패드 student_today_plan_progress: 남은 시간 = 스냅샷 계획분 - (계획분 - 현재 잔여 권장분).
    // 잔여는 그룹별 m5_group_teacher_remaining_minutes (권장분 × (1 - 채점 완료율)).
    let remainingMinutes = planMinutes > 0
      ? Math.max(0, planMinutes - Math.min(planMinutes, doneMinutes))
      : 0;
    if (Array.isArray(snapshotGroups) && snapshotGroups.length > 0 && planMinutes > 0) {
      let currentRemaining = 0;
      let rpcOk = true;
      let usedGroup = false;
      for (const group of snapshotGroups) {
        const ids = [...new Set((group?.item_ids || group?.itemIds || []).filter(Boolean))];
        if (ids.length === 0) continue;
        usedGroup = true;
        const { data, error } = await supa.rpc('m5_group_teacher_remaining_minutes', {
          p_academy_id: academy_id,
          p_student_id: student_id,
          p_item_ids: ids
        });
        if (error) {
          console.error('[gateway] welcome remaining minutes error', error);
          rpcOk = false;
          break;
        }
        currentRemaining += Number(data) || 0;
      }
      if (rpcOk && usedGroup) {
        const gradedCompleted = Math.max(0, Math.min(planMinutes, planMinutes - currentRemaining));
        const completed = Math.max(gradedCompleted, Math.min(planMinutes, doneMinutes));
        remainingMinutes = planMinutes - completed;
      }
    }
    const goalSaved = !!(attendance && (
      attendance.homework_plan_snapshot_at
      || (Array.isArray(snapshotGroups) && snapshotGroups.length > 0)
    ));
    // 오늘 등원 후 풀이 지표(문제당 시간·정답률·고친 횟수). 계획 저장 여부와 무관하다.
    // 오늘 등원한 기록일 때만 계산한다(전날 하원 처리가 안 된 기록이면 비운다).
    const arrivalDay = attendance && attendance.arrival_time
      ? new Date(new Date(attendance.arrival_time).getTime() + 9 * 60 * 60 * 1000).toISOString().slice(0, 10)
      : '';
    const todayStats = arrivalDay === day
      ? await loadM5TodayStats(supa, academy_id, student_id, attendance.arrival_time)
      : { ...EMPTY_TODAY_STATS };
    const stats = {
      ...todayStats,
      goal_saved: goalSaved,
      goal_count: goal,
      homework_due_count: homeworkCount,
      plan_minutes: planMinutes,
      remaining_minutes: remainingMinutes,
      progress_percent: percent
    };
    console.log('[gateway][welcome] stats', { student_id, ...stats, hasSnapshot: Array.isArray(snapshotGroups) });
    return stats;
  } catch (e) {
    console.error('[gateway] welcome stats error', e);
    return empty;
  }
}

const lastPlanNoticeAt = new Map();

async function loadM5AvatarRgb565Base64(url) {
  const raw = (url || '').toString();
  if (!raw.startsWith('https://')) return null;
  const render = raw.includes('/storage/v1/object/public/')
    ? raw.replace('/storage/v1/object/public/', '/storage/v1/render/image/public/')
    : raw;
  const joiner = render.includes('?') ? '&' : '?';
  const fetchUrl = `${render}${joiner}width=96&height=96&resize=cover&quality=70`;
  try {
    const res = await fetch(fetchUrl, { signal: AbortSignal.timeout(8000) });
    if (!res.ok) return null;
    const source = Buffer.from(await res.arrayBuffer());
    // JPEG 디코더/바이트 순서 차이를 없애기 위해 LVGL native RGB565로 완전히 변환한다.
    const { data, info: imageInfo } = await sharp(source)
      .resize(48, 48, { fit: 'cover' })
      .removeAlpha()
      .raw()
      .toBuffer({ resolveWithObject: true });
    if (imageInfo.width !== 48 || imageInfo.height !== 48 || imageInfo.channels < 3) return null;
    const rgb565 = Buffer.allocUnsafe(48 * 48 * 2);
    for (let src = 0, dst = 0; dst < rgb565.length; src += imageInfo.channels, dst += 2) {
      const value =
        ((data[src] & 0xf8) << 8) |
        ((data[src + 1] & 0xfc) << 3) |
        (data[src + 2] >> 3);
      rgb565[dst] = value & 0xff;
      rgb565[dst + 1] = value >> 8;
    }
    return rgb565.toString('base64');
  } catch (e) {
    console.error('[gateway] avatar rgb565 fetch error', e?.message ?? e);
    return null;
  }
}

async function loadOpenAttendance(academy_id, student_id) {
  const { data, error } = await supa
    .from('attendance_records')
    .select('id, planned_departure_at')
    .eq('academy_id', academy_id)
    .eq('student_id', student_id)
    .not('arrival_time', 'is', null)
    .is('departure_time', null)
    .order('arrival_time', { ascending: false })
    .limit(1);
  if (error) {
    console.error('[gateway] open attendance lookup error', error);
    return null;
  }
  return data && data[0] ? data[0] : null;
}

async function publishStudentInfoToDevice(academy_id, device_id, student_id) {
  const { data, error } = await supa.rpc('m5_get_student_info', { p_academy_id: academy_id, p_student_id: student_id });
  if (error) { console.error('[gateway] student_info error', error); return; }
  const info = data && data[0] ? { ...data[0] } : null;
  if (info) {
    const kst = new Date(Date.now() + 9 * 60 * 60 * 1000);
    const day = kst.toISOString().slice(0, 10);
    const { data: rows, error: attErr } = await supa
      .from('attendance_records')
      .select('arrival_time, class_date_time')
      .eq('academy_id', academy_id)
      .eq('student_id', student_id)
      .gte('arrival_time', `${day}T00:00:00+09:00`)
      .lte('arrival_time', `${day}T23:59:59+09:00`)
      .order('arrival_time', { ascending: false })
      .limit(1);
    if (attErr) console.error('[gateway] student arrival lookup error', attErr);
    else if (rows && rows[0] && rows[0].arrival_time) {
      info.arrival_time = rows[0].arrival_time;
      const arrivalMs = new Date(rows[0].arrival_time).getTime();
      const classMs = rows[0].class_date_time ? new Date(rows[0].class_date_time).getTime() : NaN;
      if (Number.isFinite(arrivalMs) && Number.isFinite(classMs)) {
        info.arrival_delta_minutes = Math.round((classMs - arrivalMs) / 60000);
      }
    }
    const openAttendance = await loadOpenAttendance(academy_id, student_id);
    info.planned_departure_at = openAttendance?.planned_departure_at || null;
    const { data: avatarRow, error: avatarErr } = await supa
      .from('students')
      .select('avatar_kind, avatar_url, avatar_emoji, avatar_monogram_style')
      .eq('academy_id', academy_id)
      .eq('id', student_id)
      .maybeSingle();
    if (avatarErr) console.error('[gateway] student avatar lookup error', avatarErr);
    else if (avatarRow) {
      info.avatar_kind = avatarRow.avatar_kind || 'monogram';
      info.avatar_url = avatarRow.avatar_url || '';
      info.avatar_emoji = avatarRow.avatar_emoji || '';
      info.avatar_monogram_style = Number(avatarRow.avatar_monogram_style) || 0;
    }
    const stats = await loadM5WelcomeStats(academy_id, student_id);
    Object.assign(info, stats);
    let avatarRgb565Bytes = 0;
    if (info.avatar_kind === 'photo' && info.avatar_url) {
      const b64 = await loadM5AvatarRgb565Base64(info.avatar_url);
      if (b64) {
        info.avatar_rgb565_b64 = b64;
        avatarRgb565Bytes = Math.floor((b64.length * 3) / 4);
      }
    }
    console.log('[gateway][avatar]', {
      student_id,
      kind: info.avatar_kind || '',
      hasUrl: !!info.avatar_url,
      rgb565Bytes: avatarRgb565Bytes
    });
  }
  publish(`academies/${academy_id}/devices/${device_id}/student_info`, JSON.stringify({ info }), { qos: 1, retain: false });
}

async function publishPlanSavedToBoundDevices(academy_id, student_id, { notify = true } = {}) {
  const { data: binds, error } = await supa
    .from('m5_device_bindings')
    .select('device_id')
    .eq('academy_id', academy_id)
    .eq('student_id', student_id)
    .eq('active', true);
  if (error || !binds || binds.length === 0) return;
  for (const row of binds) {
    const device_id = row.device_id;
    if (!device_id) continue;
    await publishStudentInfoToDevice(academy_id, device_id, student_id);
    if (notify) {
      publish(
        `academies/${academy_id}/devices/${device_id}/notice`,
        JSON.stringify({ text: '오늘 목표 저장됨' }),
        { qos: 1, retain: false }
      );
    }
  }
  await publishHomeworksToBoundDevices(academy_id, student_id, 'plan_saved');
}

async function publishHomeworksToBoundDevicesImpl(academy_id, student_id, source = 'unknown') {
  const { data: binds, error: bErr } = await supa
    .from('m5_device_bindings')
    .select('device_id')
    .eq('academy_id', academy_id)
    .eq('student_id', student_id)
    .eq('active', true)
    .limit(10);
  if (bErr) {
    console.error('[gateway] realtime bindings error', { source, error: bErr });
    return;
  }
  if (!binds || binds.length === 0) return;

  const { data: groups, error } = await listM5GroupsWithHomework(academy_id, student_id);
  if (error) {
    console.error('[gateway] realtime list_homework_groups error', { source, error });
    return;
  }
  const payloadGroups = sanitizeGroupsForDevicePayload(groups || []);

  for (const b of binds) {
    const device_id = b.device_id;
    publishHomeworksToDevice(academy_id, student_id, device_id, payloadGroups, source);
  }
}

// Publish today's student list to a single device, excluding students that are
// actively bound to OTHER devices (matches the historic list_today filter).
function studentsForDevice(students, device_id) {
  if (device_id !== M5_STUDENT_LIST_TEST_DEVICE_ID) return students;
  return students.slice(0, M5_STUDENT_LIST_TEST_LIMIT);
}

async function publishStudentsTodayToDevice(academy_id, device_id, source = 'list') {
  const { data, error } = await supa.rpc('m5_get_students_today_basic', { p_academy_id: academy_id });
  if (error) { console.error('[gateway] students_today error', { source, error }); return 0; }
  const { data: binds, error: bErr } = await supa
    .from('m5_device_bindings')
    .select('student_id,device_id')
    .eq('academy_id', academy_id)
    .eq('active', true);
  if (bErr) { console.error('[gateway] students_today bindings error', { source, error: bErr }); return 0; }
  const boundToOther = new Set(
    (binds || []).filter(b => b.device_id !== device_id).map(b => b.student_id)
  );
  const filtered = (data || []).filter(s => !boundToOther.has(s.student_id));
  const sentStudents = studentsForDevice(filtered, device_id);
  console.log('[gateway][list_today] result', {
    source,
    device_id,
    rpcTotal: (data || []).length,
    boundToOther: boundToOther.size,
    available: filtered.length,
    sent: sentStudents.length
  });
  publish(`academies/${academy_id}/devices/${device_id}/students_today`, JSON.stringify({ students: sentStudents }), { qos: 1, retain: false });
  return sentStudents.length;
}

// After any bind/unbind, push a fresh student list to every UNBOUND online device
// so the just-(un)bound student appears/disappears immediately on all selectors.
async function republishStudentListToUnboundDevices(academy_id, source = 'rebind') {
  try {
    const [studentsRes, devicesRes, bindsRes] = await Promise.all([
      supa.rpc('m5_get_students_today_basic', { p_academy_id: academy_id }),
      supa.from('m5_devices').select('device_id').eq('academy_id', academy_id).eq('is_online', true),
      supa.from('m5_device_bindings').select('student_id,device_id').eq('academy_id', academy_id).eq('active', true)
    ]);
    if (studentsRes.error) { console.error('[gateway][list-resync] students error', { source, error: studentsRes.error }); return; }
    if (devicesRes.error) { console.error('[gateway][list-resync] devices error', { source, error: devicesRes.error }); return; }
    if (bindsRes.error) { console.error('[gateway][list-resync] bindings error', { source, error: bindsRes.error }); return; }
    const binds = bindsRes.data || [];
    const boundStudents = new Set(binds.map(b => b.student_id));
    const boundDevices = new Set(binds.map(b => b.device_id));
    const filtered = (studentsRes.data || []).filter(s => !boundStudents.has(s.student_id));
    const targets = (devicesRes.data || [])
      .map(d => d.device_id)
      .filter(id => id && !boundDevices.has(id));
    for (const device_id of targets) {
      const payload = JSON.stringify({ students: studentsForDevice(filtered, device_id) });
      publish(`academies/${academy_id}/devices/${device_id}/students_today`, payload, { qos: 1, retain: false });
    }
    console.log('[gateway][list-resync] republished', { source, targets: targets.length, students: filtered.length });
  } catch (e) {
    console.error('[gateway][list-resync] error', { source, error: e?.message || e });
  }
}

async function publishHomeworksToBoundDevices(academy_id, student_id, source = 'unknown') {
  if (!academy_id || !student_id) return;
  const key = `${academy_id}::${student_id}`;
  const prev = homeworkPublishChains.get(key) ?? Promise.resolve();
  const job = prev
    .catch(() => {})
    .then(() => publishHomeworksToBoundDevicesImpl(academy_id, student_id, source))
    .catch((e) => {
      console.error('[gateway] publishHomeworksToBoundDevices chain', { source, key, error: e?.message ?? e });
    });
  homeworkPublishChains.set(key, job);
  return job;
}

function scheduleBindConfirmHomeworksRefresh(academy_id, student_id, device_id) {
  if (!academy_id || !student_id || !device_id || M5_BIND_CONFIRM_REFRESH_DELAY_MS <= 0) return;
  setTimeout(async () => {
    try {
      const { data: groups, error } = await listM5GroupsWithHomework(academy_id, student_id);
      if (error) {
        console.error('[gateway] bind confirm list_homework_groups error', {
          academy_id,
          device_id,
          student_id,
          error: error.message
        });
        return;
      }
      publishHomeworksToDevice(
        academy_id,
        student_id,
        device_id,
        groups || [],
        'bind_confirm_refresh'
      );
    } catch (e) {
      console.error('[gateway] bind confirm refresh error', {
        academy_id,
        device_id,
        student_id,
        error: e?.message || e
      });
    }
  }, M5_BIND_CONFIRM_REFRESH_DELAY_MS);
}

async function queueHomeworksToBoundDevices(academy_id, student_id, source = 'unknown') {
  if (!academy_id || !student_id) return;
  if (HOMEWORK_PUSH_COALESCE_MS <= 0) {
    return publishHomeworksToBoundDevices(academy_id, student_id, source);
  }

  const key = `${academy_id}::${student_id}`;
  let slot = homeworkPublishCoalesce.get(key);
  if (!slot) {
    slot = { timer: null, sources: new Set(), waiters: [] };
    homeworkPublishCoalesce.set(key, slot);
  }
  slot.sources.add(source);

  return new Promise((resolve, reject) => {
    slot.waiters.push({ resolve, reject });
    if (slot.timer) return;
    slot.timer = setTimeout(() => {
      const packedSource = Array.from(slot.sources).join(',');
      const waiters = slot.waiters.slice();
      homeworkPublishCoalesce.delete(key);
      publishHomeworksToBoundDevices(academy_id, student_id, packedSource)
        .then(() => waiters.forEach((w) => w.resolve()))
        .catch((err) => waiters.forEach((w) => w.reject(err)));
    }, HOMEWORK_PUSH_COALESCE_MS);
  });
}

async function runFullM5HomeworkResync(source = 'unknown') {
  const startedAt = nowMs();
  const { data: binds, error } = await supa
    .from('m5_device_bindings')
    .select('academy_id,student_id,device_id')
    .eq('active', true);

  if (error) {
    console.error('[gateway][m5-resync] bindings query error', { source, error });
    return;
  }

  const uniqueStudents = new Map();
  for (const row of binds || []) {
    const academy_id = (row?.academy_id || '').toString();
    const student_id = (row?.student_id || '').toString();
    if (!academy_id || !student_id) continue;
    const key = `${academy_id}::${student_id}`;
    const entry = uniqueStudents.get(key) || { academy_id, student_id, deviceCount: 0 };
    entry.deviceCount += 1;
    uniqueStudents.set(key, entry);
  }

  let okStudents = 0;
  let failedStudents = 0;
  let targetDevices = 0;
  for (const entry of uniqueStudents.values()) {
    targetDevices += entry.deviceCount;
    try {
      await publishHomeworksToBoundDevices(
        entry.academy_id,
        entry.student_id,
        `full_resync:${source}`
      );
      okStudents += 1;
    } catch (e) {
      failedStudents += 1;
      console.error('[gateway][m5-resync] student publish failed', {
        source,
        academy_id: entry.academy_id,
        student_id: entry.student_id,
        error: e?.message ?? e
      });
    }
  }

  console.log('[gateway][m5-resync] completed', {
    source,
    students: uniqueStudents.size,
    targetDevices,
    okStudents,
    failedStudents,
    elapsedMs: nowMs() - startedAt
  });
}

function scheduleFullM5HomeworkResync(reason = 'unknown', force = false) {
  const now = nowMs();
  if (!force && m5FullResyncLastRunTs && now - m5FullResyncLastRunTs < cfg.m5FullResyncCooldownMs) {
    logSampled(
      `m5_resync_cooldown:${reason}`,
      5000,
      'log',
      '[gateway][m5-resync] skip cooldown',
      { reason, ageMs: now - m5FullResyncLastRunTs, cooldownMs: cfg.m5FullResyncCooldownMs }
    );
    return;
  }

  if (m5FullResyncTimer) {
    m5FullResyncPendingReason = `${m5FullResyncPendingReason || 'pending'},${reason}`;
    return;
  }

  m5FullResyncPendingReason = reason;
  m5FullResyncTimer = setTimeout(async () => {
    const source = m5FullResyncPendingReason || reason;
    m5FullResyncTimer = null;
    m5FullResyncPendingReason = null;

    if (m5FullResyncInFlight) {
      scheduleFullM5HomeworkResync(`inflight:${source}`, true);
      return;
    }

    m5FullResyncInFlight = true;
    m5FullResyncLastRunTs = nowMs();
    console.log('[gateway][m5-resync] starting', { source });
    try {
      await runFullM5HomeworkResync(source);
    } catch (e) {
      console.error('[gateway][m5-resync] failed', { source, error: e?.message ?? e });
    } finally {
      m5FullResyncInFlight = false;
    }
  }, cfg.m5FullResyncDelayMs);
}

async function pollM5HomeworkRevisions() {
  if (m5RevisionPollInFlight) return;
  m5RevisionPollInFlight = true;
  const pollStartedAt = new Date();
  const sinceIso = m5RevisionPollCursorUtc.toISOString();
  try {
    const { data: binds, error: bindError } = await supa
      .from('m5_device_bindings')
      .select('academy_id,student_id')
      .eq('active', true);
    if (bindError) throw bindError;

    const boundKeys = new Set(
      (binds || [])
        .filter((row) => row?.academy_id && row?.student_id)
        .map((row) => `${row.academy_id}::${row.student_id}`)
    );
    if (boundKeys.size === 0) {
      m5RevisionPollCursorUtc = new Date(pollStartedAt.getTime() - 2000);
      return;
    }

    const tables = ['homework_items', 'homework_groups', 'homework_group_runtime'];
    const results = await Promise.all(
      tables.map((table) =>
        supa
          .from(table)
          .select('academy_id,student_id,updated_at')
          .gt('updated_at', sinceIso)
          .order('updated_at', { ascending: true })
          .limit(1000)
      )
    );
    const failed = results.find((result) => result.error);
    if (failed?.error) throw failed.error;

    const changed = new Map();
    for (const result of results) {
      for (const row of result.data || []) {
        const academy_id = (row?.academy_id || '').toString();
        const student_id = (row?.student_id || '').toString();
        const key = `${academy_id}::${student_id}`;
        if (!academy_id || !student_id || !boundKeys.has(key)) continue;
        changed.set(key, { academy_id, student_id });
      }
    }

    m5RevisionPollCursorUtc = new Date(pollStartedAt.getTime() - 2000);
    for (const entry of changed.values()) {
      void queueHomeworksToBoundDevices(
        entry.academy_id,
        entry.student_id,
        'revision_poll'
      );
    }
    if (changed.size > 0) {
      logEvent('log', '[gateway][m5-sync] revision poll changed', {
        students: changed.size,
        since: sinceIso
      });
    }
  } catch (e) {
    logEvent('warn', '[gateway][m5-sync] revision poll failed', {
      since: sinceIso,
      error: e?.message ?? String(e)
    });
  } finally {
    m5RevisionPollInFlight = false;
  }
}

setInterval(() => {
  const now = nowMs();
  for (const latest of m5LatestSnapshots.values()) {
    if (latest.ackedAt >= latest.publishedAt || latest.cachedRetrySent) continue;
    if (now - latest.publishedAt < cfg.m5SyncAckTimeoutMs) continue;
    latest.cachedRetrySent = true;
    publish(latest.topic, latest.payload, { qos: 1, retain: false });
    logEvent('warn', '[gateway][m5-sync] ack timeout; cached retry', {
      academy_id: latest.academy_id,
      device_id: latest.device_id,
      student_id: latest.student_id,
      sync_fp: latest.envelope?.meta?.sync_fp || null
    });
  }
}, Math.max(1000, Math.floor(cfg.m5SyncAckTimeoutMs / 3)));

setInterval(() => {
  void pollM5HomeworkRevisions();
}, cfg.m5RevisionPollMs);

setInterval(() => {
  scheduleFullM5HomeworkResync('periodic_safety');
}, cfg.m5SafetyResyncMs);

function handleRealtimeSubscribeStatus(label, status) {
  console.log(`[gateway][rt] ${label}`, status);
  if (status === 'SUBSCRIBED') {
    scheduleFullM5HomeworkResync(`rt:${label}:subscribed`);
  }
}

async function syncPauseAllRuntimeState(academy_id, student_id) {
  const { data: runtimeRows, error: listErr } = await supa
    .from('homework_group_runtime')
    .select('group_id,phase,run_start')
    .eq('academy_id', academy_id)
    .eq('student_id', student_id)
    .limit(24);

  if (listErr) {
    console.error('[gateway] pause_all runtime list error', { academy_id, student_id, error: listErr });
    return listErr;
  }

  const runningRows = (runtimeRows || []).filter((row) => {
    const phase = Number(row?.phase ?? 0);
    return phase === 2 || row?.run_start != null;
  });

  for (const row of runningRows) {
    const group_id = row?.group_id;
    if (!group_id) continue;
    const { error: syncErr } = await supa.rpc('m5_group_transition_state_v3', {
      p_academy_id: academy_id,
      p_group_id: group_id,
      p_from_phase: 4
    });
    if (syncErr) {
      console.error('[gateway] pause_all runtime sync error', { academy_id, student_id, group_id, error: syncErr });
      return syncErr;
    }
  }

  const nowIso = new Date().toISOString();
  const { error: itemErr } = await supa
    .from('homework_items')
    .update({ phase: 1, run_start: null, waiting_at: nowIso, updated_at: nowIso })
    .eq('academy_id', academy_id)
    .eq('student_id', student_id)
    .is('completed_at', null)
    .eq('phase', 2);
  if (itemErr) {
    console.error('[gateway] pause_all item phase sync error', { academy_id, student_id, error: itemErr });
    return itemErr;
  }

  const { error: rtErr } = await supa
    .from('homework_group_runtime')
    .update({ phase: 1, run_start: null, updated_at: nowIso })
    .eq('academy_id', academy_id)
    .eq('student_id', student_id)
    .eq('phase', 2);
  if (rtErr) {
    console.error('[gateway] pause_all runtime force error', { academy_id, student_id, error: rtErr });
    return rtErr;
  }

  return null;
}

client.on('message', async (topic, payload) => {
  gatewayState.lastMessageTs = nowMs();
  gatewayState.lastInboundTopic = topic;
  try {
    const parts = topic.split('/');
    if (parts.length >= 5 && parts[0] === 'academies' && parts[2] === 'devices' && parts[4] === 'diag') {
      const text = payload.toString();
      logEvent('info', '[gateway][m5-diag]', {
        academy_id: parts[1],
        device_id: parts[3],
        payload: text.length > 1800 ? `${text.slice(0, 1800)}...` : text
      });
      return;
    }
    const msg = JSON.parse(payload.toString());
    if (parts.length >= 5 && parts[0] === 'academies' && parts[2] === 'devices' && parts[4] === 'sync_ack') {
      handleM5SyncAck(parts[1], parts[3], msg);
      return;
    }
    if (parts.length >= 6 && parts[0] === 'academies' && parts[2] === 'students' && parts[4] === 'homework') {
      if (!validate(msg)) {
        console.warn('[gateway] invalid payload', validate.errors);
        return;
      }
      const [, academy_id, , student_id, , item_id] = parts;
      const action = msg.action;
      const idempotency_key = msg.idempotency_key;
      console.log('[gateway] recv', { action, academy_id, student_id, item_id });

    if (idempotency_key) {
      if (processed.has(idempotency_key)) {
        console.log('[gateway] skip duplicate', idempotency_key);
        return;
      }
      processed.set(idempotency_key, Date.now());
    }

    // TODO: idempotency check storage (e.g., memory + TTL or Redis)

    const rpcMap = {
      start: 'homework_start',
      pause: 'homework_pause',
      submit: 'homework_submit',
      confirm: 'homework_confirm',
      wait: 'homework_wait',
      complete: 'homework_complete',
      pause_all: 'homework_pause_all'
    };
    if (action === 'group_transition') {
      const group_id = (msg.group_id || '').toString().trim();
      if (!group_id) {
        console.error('[gateway] group_transition missing group_id', { academy_id, student_id });
        maybePublishAck(academy_id, idempotency_key, { ok: false, action, error: 'missing_group_id' });
        return;
      }
      const from_phase = Number.isFinite(Number(msg.from_phase))
        ? Number(msg.from_phase)
        : null;
      const { data, error } = await supa.rpc('homework_group_bulk_transition', {
        p_group_id: group_id,
        p_academy_id: academy_id,
        p_from_phase: from_phase
      });
      if (error) {
        console.error('[gateway] group_transition rpc error', error);
      }

      // Non-v2(device scoped) transition path must also keep runtime in sync,
      // otherwise m5_list_homework_groups may render stale phase from runtime.
      let runtimeSyncError = null;
      if (!error) {
        if (from_phase === 99) {
          const { error: commitErr } = await supa.rpc('m5_group_commit_children_v3', {
            p_academy_id: academy_id,
            p_group_id: group_id
          });
          runtimeSyncError = commitErr ?? null;
        } else {
          const { error: runtimeErr } = await supa.rpc('m5_group_transition_state_v3', {
            p_academy_id: academy_id,
            p_group_id: group_id,
            p_from_phase: from_phase
          });
          runtimeSyncError = runtimeErr ?? null;
        }
        if (runtimeSyncError) {
          console.error('[gateway] group_transition runtime sync rpc error', runtimeSyncError);
        }
      }

      const ok = !error && !runtimeSyncError;
      maybePublishAck(academy_id, idempotency_key, {
        ok,
        action,
        changed: data ?? 0,
        error: runtimeSyncError?.message ?? error?.message
      });
      if (ok) {
        // 수행 단일성 보강(방법 A): state_v3가 phase guard로 다른 그룹 pause를
        // 건너뛸 수 있어, 학생의 모든 그룹 runtime을 children 기준 재동기화.
        const { error: recErr } = await supa.rpc('m5_reconcile_student_group_runtimes', {
          p_academy_id: academy_id,
          p_student_id: student_id
        });
        if (recErr) {
          const msg = `${recErr.code || ''} ${recErr.message || ''}`;
          if (!/42883|PGRST202|does not exist|could not find the function|schema cache/i.test(msg)) {
            console.error('[gateway] reconcile runtimes error', recErr);
          }
        }
        await publishHomeworksToBoundDevices(academy_id, student_id, 'group_transition');
      }
      return;
    }
    const rpc = rpcMap[action];
    if (!rpc) return;

    const updated_by = msg.updated_by ?? null;
    let params = { p_item_id: item_id, p_academy_id: academy_id, p_updated_by: updated_by };
    if (action === 'start') params.p_student_id = student_id;
    if (action === 'pause_all') params = { p_student_id: student_id, p_academy_id: academy_id, p_updated_by: updated_by };
    const { error } = await supa.rpc(rpc, params);
    let runtimeSyncError = null;
    if (!error && action === 'pause_all') {
      runtimeSyncError = await syncPauseAllRuntimeState(academy_id, student_id);
    }
    if (error || runtimeSyncError) {
      console.error('[gateway] rpc error', runtimeSyncError ?? error);
    }

    const ok = !error && !runtimeSyncError;
    maybePublishAck(academy_id, idempotency_key, {
      ok,
      action,
      error: runtimeSyncError?.message ?? error?.message
    });
    if (ok) {
      await publishHomeworksToBoundDevices(academy_id, student_id, action);
    }
    return;
    }

    // presence handler: academies/{academy_id}/devices/{device_id}/presence
    if (parts.length >= 4 && parts[0] === 'academies' && parts[2] === 'devices' && parts[4] === 'presence') {
      const academy_id = parts[1];
      const device_id = parts[3];
      const online = !!msg.online;
      const at = msg.at || new Date().toISOString();
      const { error } = await supa.rpc('m5_device_presence', { p_academy_id: academy_id, p_device_id: device_id, p_online: online, p_at: at });
      if (error) console.error('[gateway] presence rpc error', error);
      return;
    }

    // device command: academies/{academy_id}/devices/{device_id}/command
    if (parts.length >= 4 && parts[0] === 'academies' && parts[2] === 'devices' && parts[4] === 'command') {
      const academy_id = parts[1];
      const device_id = parts[3];
      const action = msg.action; // e.g., bind, unbind, list_today
      console.log('[gateway] device command', { action, academy_id, device_id });
      if (action === 'group_transition') {
        const group_id = (msg.group_id || '').toString().trim();
        const student_id = (msg.student_id || '').toString().trim();
        const request_id = (msg.request_id || msg.idempotency_key || '').toString().trim();
        const from_phase = Number.isFinite(Number(msg.from_phase)) ? Number(msg.from_phase) : null;
        const ackTopic = `academies/${academy_id}/devices/${device_id}/ack`;

        if (device_id !== GROUP_CMD_V2_DEVICE_ID) {
          publish(
            ackTopic,
            JSON.stringify({
              ok: false,
              action: 'group_transition',
              request_id: request_id || null,
              error: 'group_transition_v2_disabled_for_device'
            }),
            { qos: 1, retain: false }
          );
          return;
        }

        if (!group_id || !student_id || !request_id) {
          publish(
            ackTopic,
            JSON.stringify({
              ok: false,
              action: 'group_transition',
              request_id: request_id || null,
              error: 'missing_group_or_student_or_request_id'
            }),
            { qos: 1, retain: false }
          );
          return;
        }

        const inflightKey = `${academy_id}::${student_id}::${group_id}`;
        const now = nowMs();
        const inflightUntil = groupTransitionInflightUntil.get(inflightKey) || 0;
        if (inflightUntil > now) {
          publish(
            ackTopic,
            JSON.stringify({
              ok: true,
              action: 'group_transition',
              request_id,
              group_id,
              student_id,
              changed: 0,
              dedup: true,
              suppressed: 'inflight'
            }),
            { qos: 1, retain: false }
          );
          logSampled(
            `${GROUP_CMD_V2_LOG_TAG}:suppressed:${inflightKey}`,
            1000,
            'log',
            `[${GROUP_CMD_V2_LOG_TAG}] suppressed duplicate transition`,
            { academy_id, device_id, student_id, group_id, request_id, inflightUntil }
          );
          return;
        }
        groupTransitionInflightUntil.set(inflightKey, now + GROUP_CMD_V2_SUPPRESS_MS);

        const { data, error } = await supa.rpc('m5_group_transition_command', {
          p_academy_id: academy_id,
          p_group_id: group_id,
          p_from_phase: from_phase,
          p_request_id: request_id,
          p_device_id: device_id
        });
        const row = data && typeof data === 'object' ? data : {};
        const ok = !error && row.ok !== false;
        if (error || !ok) {
          console.error(`[${GROUP_CMD_V2_LOG_TAG}] rpc error`, {
            academy_id,
            device_id,
            student_id,
            group_id,
            request_id,
            error: error?.message ?? row.error ?? 'unknown'
          });
        }

        publish(
          ackTopic,
          JSON.stringify({
            ok,
            action: 'group_transition',
            request_id,
            group_id,
            student_id,
            from_phase,
            mode: row.mode || (from_phase === 99 ? 'commit' : 'state'),
            changed: Number(row.changed ?? 0) || 0,
            dedup: !!row.dedup,
            error: error?.message ?? row.error
          }),
          { qos: 1, retain: false }
        );

        if (ok) {
          // 수행 단일성 보강(방법 A): 전환으로 pause된 다른 그룹들의 runtime이
          // phase=2로 잔존해 M5가 stale 초록불을 보이는 문제를 막는다. 실제
          // 적용된 경우(dedup 아님)에만, 해당 학생의 모든 그룹 runtime을
          // children 기준으로 재동기화한다.
          if (!row.dedup) {
            const { error: recErr } = await supa.rpc('m5_reconcile_student_group_runtimes', {
              p_academy_id: academy_id,
              p_student_id: student_id
            });
            if (recErr) {
              const msg = `${recErr.code || ''} ${recErr.message || ''}`;
              if (!/42883|PGRST202|does not exist|could not find the function|schema cache/i.test(msg)) {
                console.error(`[${GROUP_CMD_V2_LOG_TAG}] reconcile runtimes error`, recErr);
              }
            }
          }
          await queueHomeworksToBoundDevices(academy_id, student_id, `${GROUP_CMD_V2_LOG_TAG}:device_command`);
        }
        return;
      }
      if (action === 'bind') {
        const student_id = msg.student_id;
        const pin = (msg.pin === undefined || msg.pin === null) ? null : String(msg.pin);
        let status = 'ok';
        let bindMeta = {};
        const { data: bindRes, error: bindErr } = await supa.rpc('m5_bind_device_safe', {
          p_academy_id: academy_id, p_device_id: device_id, p_student_id: student_id, p_pin: pin
        });
        if (bindErr) {
          // Rollout safety: if the safe-bind RPC isn't migrated yet, fall back to the
          // legacy bind so logins keep working (no PIN / no race guard in that case).
          const missingFn = bindErr.code === '42883' || bindErr.code === 'PGRST202'
            || /does not exist|could not find the function|schema cache/i.test(bindErr.message || '');
          if (missingFn) {
            console.warn('[gateway] m5_bind_device_safe unavailable → legacy bind fallback');
            const { error: legErr } = await supa.rpc('m5_bind_device', { p_academy_id: academy_id, p_device_id: device_id, p_student_id: student_id });
            if (legErr) {
              console.error('[gateway] legacy bind rpc error', legErr);
              publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({ ok: false, action: 'bind', reason: 'server_error', error: legErr.message, student_id }), { qos: 1, retain: false });
              return;
            }
            status = 'ok';
          } else {
            console.error('[gateway] bind_safe rpc error', bindErr);
            publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({ ok: false, action: 'bind', reason: 'server_error', error: bindErr.message, student_id }), { qos: 1, retain: false });
            return;
          }
        } else {
          status = (bindRes && bindRes.status) || 'error';
          bindMeta = bindRes || {};
        }
        if (status !== 'ok') {
          // bind refused (already_bound / pin_invalid / locked / pin_setup_required):
          // surface the reason and refresh THIS device's (possibly stale) list.
          console.log('[gateway] bind refused', { device_id, student_id, status });
          publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({
            ok: false, action: 'bind', reason: status,
            attempts_left: bindMeta.attempts_left, locked_seconds: bindMeta.locked_seconds,
            student_id
          }), { qos: 1, retain: false });
          await publishStudentsTodayToDevice(academy_id, device_id, `bind:${status}`);
          return;
        }
        // Record arrival time (upsert attendance)
        const { error: arrivalErr } = await supa.rpc('m5_record_arrival', { p_academy_id: academy_id, p_student_id: student_id });
        if (arrivalErr) {
          console.error('[gateway] record_arrival error', arrivalErr);
          const arrivalMsg = String(arrivalErr.message || '');
          if (arrivalMsg.includes('STUDENT_PAUSED')) {
            publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({
              ok: false, action: 'bind', reason: 'student_paused', student_id
            }), { qos: 1, retain: false });
            await publishStudentsTodayToDevice(academy_id, device_id, 'bind:student_paused');
            return;
          }
        }
        // after bind, ensure attendance and list homeworks (active + 숙제)
        const { data: groups, error: lerr } = await listM5GroupsWithHomework(academy_id, student_id);
        if (lerr) console.error('[gateway] list_homework_groups error', lerr);
        publishHomeworksToDevice(academy_id, student_id, device_id, groups || [], 'bind');
        scheduleBindConfirmHomeworksRefresh(academy_id, student_id, device_id);
        publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({ ok: !lerr, action: 'bind', error: lerr?.message, student_id }), { qos: 1, retain: false });
        // refresh other unbound devices so the bound student disappears from their lists
        await republishStudentListToUnboundDevices(academy_id, `bind:${device_id}`);
        return;
      }
      if (action === 'unbind') {
        if (msg.print_notice) {
          const { data: bind, error: bindErr } = await supa
            .from('m5_device_bindings')
            .select('student_id')
            .eq('academy_id', academy_id)
            .eq('device_id', device_id)
            .eq('active', true)
            .maybeSingle();
          if (bindErr || !bind?.student_id) {
            console.error('[gateway] notice print binding missing', { device_id, bindErr });
          } else {
            const { data: openRows, error: openErr } = await supa
              .from('attendance_records')
              .select('id')
              .eq('academy_id', academy_id)
              .eq('student_id', bind.student_id)
              .not('arrival_time', 'is', null)
              .is('departure_time', null)
              .order('arrival_time', { ascending: false })
              .limit(1);
            const open = openRows && openRows[0];
            if (openErr || !open) {
              console.error('[gateway] notice print attendance missing', { student_id: bind.student_id, openErr });
            } else {
              const now = new Date().toISOString();
              const { error: printErr } = await supa
                .from('attendance_records')
                .update({
                  notice_print_requested_at: now,
                  notice_printed_at: null,
                  notice_print_error: null,
                  updated_at: now
                })
                .eq('academy_id', academy_id)
                .eq('id', open.id);
              if (printErr) console.error('[gateway] notice print request error', printErr);
              else console.log('[gateway] notice print requested', { student_id: bind.student_id, attendance_id: open.id });
            }
          }
        }
        const { error } = await supa.rpc('m5_unbind_device', { p_academy_id: academy_id, p_device_id: device_id });
        if (error) console.error('[gateway] unbind rpc error', error);
        publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({ ok: !error, action: 'unbind', error: error?.message }), { qos: 1, retain: false });
        await republishStudentListToUnboundDevices(academy_id, `unbind:${device_id}`);
        return;
      }
      if (action === 'unbind_by_student') {
        const student_id = msg.student_id;
        const { error } = await supa.rpc('m5_unbind_by_student', { p_academy_id: academy_id, p_student_id: student_id });
        if (error) console.error('[gateway] unbind_by_student rpc error', error);
        publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({ ok: !error, action: 'unbind_by_student', error: error?.message, student_id }), { qos: 1, retain: false });
        await republishStudentListToUnboundDevices(academy_id, `unbind_by_student:${student_id}`);
        return;
      }
      if (action === 'list_today') {
        const count = await publishStudentsTodayToDevice(academy_id, device_id, 'list_today');
        publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({ ok: true, action: 'list_today', count }), { qos: 1, retain: false });
        return;
      }
      if (action === 'list_homeworks') {
        const student_id = msg.student_id;
        const { data: groups, error } = await listM5GroupsWithHomework(academy_id, student_id);
        if (error) { console.error('[gateway] list_homework_groups error', error); return; }
        publishHomeworksToDevice(academy_id, student_id, device_id, groups || [], 'list_homeworks');
        publish(`academies/${academy_id}/devices/${device_id}/ack`, JSON.stringify({ ok: true, action: 'list_homeworks', count: (groups||[]).length }), { qos: 1, retain: false });
        return;
      }
      if (action === 'student_info') {
        const student_id = msg.student_id;
        await publishStudentInfoToDevice(academy_id, device_id, student_id);
        return;
      }
      if (action === 'set_avatar') {
        const student_id = (msg.student_id || '').toString().trim();
        const kind = (msg.kind || '').toString().trim();
        const { data: bind, error: bindErr } = await supa
          .from('m5_device_bindings')
          .select('student_id')
          .eq('academy_id', academy_id)
          .eq('device_id', device_id)
          .eq('active', true)
          .maybeSingle();
        if (bindErr || !bind || bind.student_id !== student_id) {
          console.error('[gateway] set_avatar refused', { device_id, student_id, bindErr });
          return;
        }
        if (!['photo', 'emoji', 'monogram'].includes(kind)) return;
        const patch = { avatar_kind: kind };
        if (kind === 'emoji') {
          patch.avatar_emoji = (msg.emoji || '').toString().trim() || null;
          patch.avatar_monogram_style = null;
        } else if (kind === 'monogram') {
          const style = Number(msg.style);
          patch.avatar_monogram_style = Number.isFinite(style) && style >= 0 ? Math.floor(style) : 0;
          patch.avatar_emoji = null;
        } else {
          const url = (msg.url || '').toString().trim();
          if (url.startsWith('https://')) patch.avatar_url = url;
          patch.avatar_emoji = null;
          patch.avatar_monogram_style = null;
        }
        const { error: avatarWriteErr } = await supa
          .from('students')
          .update(patch)
          .eq('academy_id', academy_id)
          .eq('id', student_id);
        if (avatarWriteErr) console.error('[gateway] set_avatar error', avatarWriteErr);
        else await publishStudentInfoToDevice(academy_id, device_id, student_id);
        return;
      }
      if (action === 'set_planned_departure') {
        const student_id = (msg.student_id || '').toString().trim();
        const hour = Number(msg.hour);
        const minute = Number(msg.minute);
        const { data: bind, error: bindErr } = await supa
          .from('m5_device_bindings')
          .select('student_id')
          .eq('academy_id', academy_id)
          .eq('device_id', device_id)
          .eq('active', true)
          .maybeSingle();
        if (bindErr || !bind || bind.student_id !== student_id) {
          console.error('[gateway] set_planned_departure refused', { device_id, student_id, bindErr });
          return;
        }
        if (!Number.isInteger(hour) || hour < 0 || hour > 23 || !Number.isInteger(minute) || minute < 0 || minute > 59) {
          console.error('[gateway] set_planned_departure bad time', { hour, minute });
          return;
        }
        const open = await loadOpenAttendance(academy_id, student_id);
        if (!open) {
          console.error('[gateway] set_planned_departure no open attendance', { academy_id, student_id });
          return;
        }
        const kst = new Date(Date.now() + 9 * 60 * 60 * 1000);
        const day = kst.toISOString().slice(0, 10);
        const at = `${day}T${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}:00+09:00`;
        const { error: writeErr } = await supa
          .from('attendance_records')
          .update({
            planned_departure_at: at,
            planned_departure_set_at: new Date().toISOString(),
            planned_departure_set_by: 'student',
            updated_at: new Date().toISOString()
          })
          .eq('academy_id', academy_id)
          .eq('id', open.id);
        if (writeErr) console.error('[gateway] set_planned_departure error', writeErr);
        else {
          console.log('[gateway] set_planned_departure', { student_id, at });
          await publishStudentInfoToDevice(academy_id, device_id, student_id);
        }
        return;
      }
      if (action === 'raise_question') {
        const student_id = (msg.student_id || '').toString().trim() || null;
        const { data: reqId, error } = await supa.rpc('m5_raise_student_question', {
          p_academy_id: academy_id,
          p_device_id: device_id,
          p_student_id: student_id
        });
        if (error) console.error('[gateway] raise_question rpc error', error);
        publish(
          `academies/${academy_id}/devices/${device_id}/ack`,
          JSON.stringify({
            ok: !error,
            action: 'raise_question',
            error: error?.message,
            request_id: reqId || null
          }),
          { qos: 1, retain: false }
        );
        return;
      }
      if (action === 'create_descriptive_writing') {
        const student_id_opt = (msg.student_id || '').toString().trim() || null;
        const { data: created, error } = await supa.rpc('m5_create_descriptive_writing_group', {
          p_academy_id: academy_id,
          p_device_id: device_id,
          p_student_id: student_id_opt || null
        });
        if (error) console.error('[gateway] create_descriptive_writing rpc error', error);
        const row = created && typeof created === 'object' ? created : null;
        const sid = row && row.student_id ? String(row.student_id) : null;
        const gid = row && row.group_id ? String(row.group_id) : null;
        const iid = row && row.item_id ? String(row.item_id) : null;
        publish(
          `academies/${academy_id}/devices/${device_id}/ack`,
          JSON.stringify({
            ok: !error,
            action: 'create_descriptive_writing',
            error: error?.message,
            group_id: gid,
            item_id: iid,
            student_id: sid
          }),
          { qos: 1, retain: false }
        );
        if (!error && sid) {
          await publishHomeworksToBoundDevices(academy_id, sid, 'create_descriptive_writing');
        }
        return;
      }
      return;
    }
  } catch (e) {
    console.error('[gateway] message error', e);
  }
});

client.on('error', (e) => logEvent('error', '[gateway] error', { error: e?.message ?? String(e) }));
client.on('close', () => {
  gatewayState.connected = false;
  gatewayState.lastDisconnectTs = nowMs();
  logSampled('mqtt_close', 5000, 'warn', '[gateway] close');
});
client.on('reconnect', () => logSampled('mqtt_reconnect', 5000, 'warn', '[gateway] reconnecting'));
client.on('offline', () => logSampled('mqtt_offline', 5000, 'warn', '[gateway] offline'));

// extra realtime connection lifecycle logs
try {
  const rt = supa.realtime;
  rt.onOpen(() => {
    console.log('[gateway][rt] socket open');
    scheduleFullM5HomeworkResync('rt:socket_open', true);
  });
  rt.onClose(() => console.log('[gateway][rt] socket close'));
  rt.onError((e) => console.log('[gateway][rt] socket error', e));
} catch (_) {}


async function queueHomeworksFromDirectStudentPayload(payload, source) {
  const rec = payload?.new ?? payload?.old ?? payload?.record ?? {};
  const academy_id = rec.academy_id;
  const student_id = rec.student_id;
  if (!academy_id || !student_id) {
    console.warn('[gateway][rt] skip homework push; missing owner', {
      source,
      eventType: payload?.eventType,
      id: rec.id ?? null
    });
    return;
  }
  await queueHomeworksToBoundDevices(academy_id, student_id, source);
}

function subscribeDirectStudentHomeworkTable(tableName) {
  try {
    try { supa.realtime.setAuth?.(SUPABASE_SERVICE); } catch (_) {}
    const channel = supa
      .channel(`public:${tableName}:m5`)
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: tableName },
        async (payload) => {
          try {
            await queueHomeworksFromDirectStudentPayload(payload, tableName);
          } catch (e) {
            console.error(`[gateway] realtime ${tableName} handler error`, e);
          }
        }
      )
      .subscribe((status) => handleRealtimeSubscribeStatus(tableName, status));
    console.log(`[gateway] realtime: ${tableName} subscribed init`);
    return channel;
  } catch (e) {
    console.warn(`[gateway] realtime ${tableName} subscribe failed`, e);
    return null;
  }
}

// Realtime: listen homework_items changes and push updated homeworks to bound devices
try {
  // ensure realtime auth is set (especially if anon/service token rotates)
  try { supa.realtime.setAuth?.(SUPABASE_SERVICE); } catch (_) {}
  const channel = supa
    .channel('public:homework_items')
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'homework_items' },
      async (payload) => {
        try {
          const rec = payload?.new ?? payload?.old ?? payload?.record ?? {};
          const academy_id = rec.academy_id;
          const student_id = rec.student_id;
          await queueHomeworksToBoundDevices(academy_id, student_id, 'homework_items');
          const next = payload?.new ?? {};
          const prev = payload?.old ?? {};
          const isDone = (row) => !!row?.completed_at || Number(row?.status ?? 0) === 1 || Number(row?.phase ?? 1) === 0;
          if (academy_id && student_id && isDone(next) && !isDone(prev)) {
            await publishPlanSavedToBoundDevices(academy_id, student_id, { notify: false });
          }
        } catch (e) {
          console.error('[gateway] realtime homework_items handler error', e);
        }
      }
    )
    .subscribe((status) => handleRealtimeSubscribeStatus('homework_items', status));
  console.log('[gateway] realtime: homework_items subscribed init');
} catch (e) {
  console.warn('[gateway] realtime subscribe failed', e);
}

// Realtime: listen homework_assignments changes and push updated homeworks to bound devices
try {
  try { supa.realtime.setAuth?.(SUPABASE_SERVICE); } catch (_) {}
  const assignChannel = supa
    .channel('public:homework_assignments')
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'homework_assignments' },
      async (payload) => {
        try {
          const rec = payload?.new ?? payload?.old ?? payload?.record ?? {};
          const academy_id = rec.academy_id;
          const student_id = rec.student_id;
          await queueHomeworksToBoundDevices(academy_id, student_id, 'homework_assignments');
        } catch (e) {
          console.error('[gateway] realtime homework_assignments handler error', e);
        }
      }
    )
    .subscribe((status) => handleRealtimeSubscribeStatus('homework_assignments', status));
  console.log('[gateway] realtime: homework_assignments subscribed init');
} catch (e) {
  console.warn('[gateway] realtime homework_assignments subscribe failed', e);
}

// Realtime: listen homework_groups changes (order/title/status) and push to bound devices
try {
  try { supa.realtime.setAuth?.(SUPABASE_SERVICE); } catch (_) {}
  const groupChannel = supa
    .channel('public:homework_groups')
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'homework_groups' },
      async (payload) => {
        try {
          const rec = payload?.new ?? payload?.old ?? payload?.record ?? {};
          const academy_id = rec.academy_id;
          const student_id = rec.student_id;
          await queueHomeworksToBoundDevices(academy_id, student_id, 'homework_groups');
        } catch (e) {
          console.error('[gateway] realtime homework_groups handler error', e);
        }
      }
    )
    .subscribe((status) => handleRealtimeSubscribeStatus('homework_groups', status));
  console.log('[gateway] realtime: homework_groups subscribed init');
} catch (e) {
  console.warn('[gateway] realtime homework_groups subscribe failed', e);
}

// Realtime: listen homework_group_items changes (child order/membership) and push updates
try {
  try { supa.realtime.setAuth?.(SUPABASE_SERVICE); } catch (_) {}
  const groupItemsChannel = supa
    .channel('public:homework_group_items')
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'homework_group_items' },
      async (payload) => {
        try {
          const rec = payload?.new ?? payload?.old ?? payload?.record ?? {};
          let academy_id = rec.academy_id;
          let student_id = rec.student_id;
          if ((!academy_id || !student_id) && rec.group_id) {
            const { data: g } = await supa
              .from('homework_groups')
              .select('academy_id,student_id')
              .eq('id', rec.group_id)
              .limit(1)
              .maybeSingle();
            if (g) {
              academy_id = academy_id || g.academy_id;
              student_id = student_id || g.student_id;
            }
          }
          await queueHomeworksToBoundDevices(academy_id, student_id, 'homework_group_items');
        } catch (e) {
          console.error('[gateway] realtime homework_group_items handler error', e);
        }
      }
    )
    .subscribe((status) => handleRealtimeSubscribeStatus('homework_group_items', status));
  console.log('[gateway] realtime: homework_group_items subscribed init');
} catch (e) {
  console.warn('[gateway] realtime homework_group_items subscribe failed', e);
}

// Realtime: homework_group_runtime changes → push updated homeworks to bound devices
try {
  try { supa.realtime.setAuth?.(SUPABASE_SERVICE); } catch (_) {}
  const runtimeChannel = supa
    .channel('public:homework_group_runtime')
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'homework_group_runtime' },
      async (payload) => {
        try {
          const rec = payload?.new ?? payload?.old ?? payload?.record ?? {};
          const academy_id = rec.academy_id;
          const student_id = rec.student_id;
          logSampled(
            `rt_homework_group_runtime:${academy_id}:${student_id}`,
            5000,
            'log',
            '[gateway][rt] homework_group_runtime event',
            { academy_id, student_id, group_id: rec.group_id, eventType: payload?.eventType }
          );
          await queueHomeworksToBoundDevices(academy_id, student_id, 'homework_group_runtime');
        } catch (e) {
          console.error('[gateway] realtime homework_group_runtime handler error', e);
        }
      }
    )
    .subscribe((status) => handleRealtimeSubscribeStatus('homework_group_runtime', status));
  console.log('[gateway] realtime: homework_group_runtime subscribed init');
} catch (e) {
  console.warn('[gateway] realtime homework_group_runtime subscribe failed', e);
}

// Realtime: detailed homework tables also affect the M5 payload. Without these
// subscriptions, M5 only catches up on its stale watchdog refresh.
subscribeDirectStudentHomeworkTable('homework_item_units');
subscribeDirectStudentHomeworkTable('homework_item_pages');
subscribeDirectStudentHomeworkTable('homework_item_problems');
subscribeDirectStudentHomeworkTable('homework_assignment_checks');

// Realtime: listen m5_device_bindings changes → notify device on unbind
try {
  try { supa.realtime.setAuth?.(SUPABASE_SERVICE); } catch (_) {}
  const bindChannel = supa
    .channel('public:m5_device_bindings')
    .on(
      'postgres_changes',
      { event: 'UPDATE', schema: 'public', table: 'm5_device_bindings' },
      async (payload) => {
        try {
          const rec = payload?.new ?? {};
          const old = payload?.old ?? {};
          if (old.active === true && rec.active === false && rec.device_id && rec.academy_id) {
            // Check if device already has a new active binding (rebind case → skip)
            const { data: cur } = await supa
              .from('m5_device_bindings')
              .select('id')
              .eq('academy_id', rec.academy_id)
              .eq('device_id', rec.device_id)
              .eq('active', true)
              .limit(1);
            if (cur && cur.length > 0) {
              console.log('[gateway] binding replaced (rebind), skip unbound', { device_id: rec.device_id });
              return;
            }
            console.log('[gateway] binding deactivated', { device_id: rec.device_id, student_id: rec.student_id });
            publish(
              `academies/${rec.academy_id}/devices/${rec.device_id}/unbound`,
              JSON.stringify({ action: 'unbound', student_id: rec.student_id }),
              { qos: 1, retain: false }
            );
            await republishStudentListToUnboundDevices(rec.academy_id, 'realtime_unbound');
          }
        } catch (e) {
          console.error('[gateway] realtime m5_device_bindings handler error', e);
        }
      }
    )
    .subscribe((status) => handleRealtimeSubscribeStatus('m5_device_bindings', status));
  console.log('[gateway] realtime: m5_device_bindings subscribed init');
} catch (e) {
  console.warn('[gateway] realtime m5_device_bindings subscribe failed', e);
}

// Realtime: listen attendance departures → refresh student lists on unbound devices.
// 매니저가 (바인딩 없이) 하원 처리하면 바인딩 변경이 없어 목록 재발행 트리거가 없다.
// 그 결과 다른 기기의 학생 리스트에 하원 학생이 남아있던 문제를 해결한다.
try {
  try { supa.realtime.setAuth?.(SUPABASE_SERVICE); } catch (_) {}
  const attChannel = supa
    .channel('public:attendance_records')
    .on(
      'postgres_changes',
      { event: 'UPDATE', schema: 'public', table: 'attendance_records' },
      async (payload) => {
        try {
          const rec = payload?.new ?? {};
          const old = payload?.old ?? {};
          const savedAt = rec.homework_draft_saved_at || rec.homework_plan_snapshot_at || null;
          const hasSnapshot = rec.homework_plan_snapshot_minutes != null
            || rec.homework_plan_snapshot_groups != null;
          if (rec.academy_id && rec.student_id && !savedAt && !hasSnapshot) {
            console.log('[gateway] attendance update has no plan fields', { keys: Object.keys(rec) });
          }
          if (rec.academy_id && rec.student_id && (savedAt || hasSnapshot)) {
            const age = savedAt ? Date.now() - new Date(savedAt).getTime() : Number.POSITIVE_INFINITY;
            const key = `${rec.academy_id}::${rec.student_id}`;
            const prev = lastPlanNoticeAt.get(key);
            const freshSave = !!(savedAt && prev !== savedAt && age >= -5000 && age < 20000);
            if (savedAt) lastPlanNoticeAt.set(key, savedAt);
            console.log('[gateway] plan refresh', { student_id: rec.student_id, freshSave, hasSnapshot });
            await publishPlanSavedToBoundDevices(rec.academy_id, rec.student_id, { notify: freshSave });
          }
          // departure_time 이 새로 설정된 경우만(하원 처리)
          if (rec.academy_id && rec.departure_time && !old.departure_time) {
            console.log('[gateway] attendance departure → list resync', { student_id: rec.student_id });
            await republishStudentListToUnboundDevices(rec.academy_id, 'realtime_departure');
          }
        } catch (e) {
          console.error('[gateway] realtime attendance_records handler error', e);
        }
      }
    )
    .on(
      'postgres_changes',
      { event: 'INSERT', schema: 'public', table: 'attendance_records' },
      async (payload) => {
        try {
          const rec = payload?.new ?? {};
          // 새 학생 등원(INSERT). 아직 하원 전이면 다른 기기 리스트에 즉시 반영한다.
          // UPDATE(하원)만 구독하던 기존 로직에선 신규 등원이 다른 기기에 자동 갱신되지 않아
          // "한 M5가 켜져 있으면 다른 M5에서 새 학생을 못 불러오던" 문제가 있었다.
          if (rec.academy_id && !rec.departure_time) {
            console.log('[gateway] attendance arrival → list resync', { student_id: rec.student_id });
            await republishStudentListToUnboundDevices(rec.academy_id, 'realtime_arrival');
          }
        } catch (e) {
          console.error('[gateway] realtime attendance_records insert handler error', e);
        }
      }
    )
    .subscribe((status) => handleRealtimeSubscribeStatus('attendance_records', status));
  console.log('[gateway] realtime: attendance_records subscribed init');
} catch (e) {
  console.warn('[gateway] realtime attendance_records subscribe failed', e);
}

scheduleFullM5HomeworkResync('startup', true);

function shutdown(signal) {
  logEvent('warn', '[gateway] shutdown signal received', { signal });
  try {
    client.end(true, () => process.exit(0));
  } catch (_) {
    process.exit(0);
  }
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));


