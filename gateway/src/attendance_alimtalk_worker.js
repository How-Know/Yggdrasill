import 'dotenv/config';
import { randomUUID } from 'node:crypto';
import { createClient } from '@supabase/supabase-js';

const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_SERVICE_ROLE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY;
const BIZ_DOMAIN = (process.env.BIZPPURIO_DOMAIN || 'api.bizppurio.com').trim();
const BIZ_ACCOUNT = (process.env.BIZPPURIO_ACCOUNT || '').trim();
const BIZ_PASSWORD = (process.env.BIZPPURIO_PASSWORD || '').trim();
const BATCH_SIZE = Number.parseInt(process.env.ALIMTALK_BATCH_SIZE || '20', 10);
const MAX_ATTEMPTS = Number.parseInt(process.env.ALIMTALK_MAX_ATTEMPTS || '5', 10);
const WORKER_INTERVAL_MS = Number.parseInt(process.env.WORKER_INTERVAL_MS || '60000', 10);
const ONLY_TODAY = process.env.ALIMTALK_ONLY_TODAY !== '0';
const PROCESS_ONCE = process.argv.includes('--once') || process.env.ALIMTALK_PROCESS_ONCE === '1';
const KST_OFFSET_MS = 9 * 60 * 60 * 1000;

if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
  console.error('[alimtalk-worker] Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY');
  process.exit(1);
}
if (!BIZ_ACCOUNT || !BIZ_PASSWORD) {
  console.error('[alimtalk-worker] Missing BIZPPURIO_ACCOUNT or BIZPPURIO_PASSWORD');
  process.exit(1);
}

const supa = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});

function digitsOnly(value) {
  return String(value ?? '').replace(/[^0-9]/g, '');
}

function formatKstDate(d) {
  return new Intl.DateTimeFormat('ko-KR', {
    timeZone: 'Asia/Seoul',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(d);
}

function formatKstTime(d) {
  return new Intl.DateTimeFormat('ko-KR', {
    timeZone: 'Asia/Seoul',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).format(d);
}

const KST_WEEKDAYS = ['일', '월', '화', '수', '목', '금', '토'];

function formatClassEmphasis(iso, classLabel) {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return classLabel || '정규수업';
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: 'Asia/Seoul',
    month: 'numeric',
    day: 'numeric',
    weekday: 'short',
    hour: 'numeric',
    minute: 'numeric',
    hourCycle: 'h23',
  }).formatToParts(d);
  const pick = (type) => parts.find((part) => part.type === type)?.value ?? '';
  const weekday = { Sun: '일', Mon: '월', Tue: '화', Wed: '수', Thu: '목', Fri: '금', Sat: '토' }[pick('weekday')]
    ?? KST_WEEKDAYS[d.getUTCDay()];
  let hour = Number(pick('hour'));
  const minute = Number(pick('minute'));
  if (!Number.isFinite(hour)) hour = 0;
  let hour12 = hour % 12;
  if (hour12 === 0) hour12 = 12;
  const timeText = minute > 0 ? `${hour12}시 ${minute}분` : `${hour12}시`;
  const label = String(classLabel || '').trim() || '정규수업';
  return `${Number(pick('month'))}/${Number(pick('day'))} (${weekday}) ${timeText} ${label}`;
}

function studentSheetStats(payload) {
  const body = payload && typeof payload === 'object' ? payload : {};
  const rec = body.lesson_record && typeof body.lesson_record === 'object' ? body.lesson_record : {};
  const learningMin = Math.max(0, Math.round(Number(body.learning_ms || 0) / 60000));
  const solved = rec.solved_problem_count;
  const corrTotal = rec.correction_required_count;
  const corrSuccess = Number(rec.correction_success_count ?? 0);
  const pool = Object.prototype.hasOwnProperty.call(rec, 'max_correction_tries');
  const corrDone = corrTotal == null ? 0 : Math.min(corrSuccess, Number(corrTotal));
  const corrected = corrTotal == null || Number(corrTotal) <= 0
    ? '0'
    : String(pool ? Number(corrTotal) : corrDone);
  const rate = corrTotal == null || Number(corrTotal) <= 0
    ? '없음'
    : `${Math.round((corrDone * 100) / Number(corrTotal))}%`;
  const avg = rec.avg_tries_to_pass;
  const avgText = avg == null || Number.isNaN(Number(avg)) ? '0' : Number(avg).toFixed(1);
  return {
    학습분: String(learningMin),
    푼문제: solved == null ? '0' : String(solved),
    수정문제: corrected,
    수정률: rate,
    평균수정: avgText,
  };
}

const EMPHASIS_TITLE = {
  arrival: '등원 안내',
  departure: '하원 안내',
  late: '지각 안내',
};
const SHEET_BUTTON_NAME = '알림장 조회';
const SHEET_LINK_ORIGIN = 'https://mneme.co.kr/s';
const SHEET_WAIT_MS = 5 * 60 * 1000;

function renderTemplate(template, params) {
  let out = template;
  for (const [key, value] of Object.entries(params)) {
    const safe = String(value ?? '');
    out = out.replaceAll(`#{${key}}`, safe);
    out = out.replaceAll(`{{${key}}}`, safe);
    out = out.replaceAll(`{${key}}`, safe);
  }
  return out;
}

function getKstDayStartUtcIso(nowMs = Date.now()) {
  const kstNow = new Date(nowMs + KST_OFFSET_MS);
  const kstDayStartUtcMs = Date.UTC(
    kstNow.getUTCFullYear(),
    kstNow.getUTCMonth(),
    kstNow.getUTCDate(),
    0,
    0,
    0,
  ) - KST_OFFSET_MS;
  return new Date(kstDayStartUtcMs).toISOString();
}

function getKstDateKey(value = Date.now()) {
  if (value == null) return null;
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return null;
  const kst = new Date(d.getTime() + KST_OFFSET_MS);
  const y = kst.getUTCFullYear();
  const m = String(kst.getUTCMonth() + 1).padStart(2, '0');
  const day = String(kst.getUTCDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function normalizeDateColumn(value) {
  if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)) {
    return value;
  }
  return value ? getKstDateKey(value) : null;
}

async function isAcademyNotificationPaused(academyId, eventDateKey) {
  if (!academyId || !eventDateKey) return false;
  const { data, error } = await supa
    .from('academy_notification_pause_dates')
    .select('id')
    .eq('academy_id', academyId)
    .eq('pause_date', eventDateKey)
    .limit(1);
  if (error) {
    console.warn('[alimtalk-worker] pause-date check failed:', error.message);
    return false;
  }
  return Boolean(data && data.length > 0);
}

async function isStudentPausedOn(academyId, studentId, eventDateKey) {
  if (!academyId || !studentId || !eventDateKey) return false;
  const { data, error } = await supa.rpc('student_is_paused_on', {
    p_academy_id: academyId,
    p_student_id: studentId,
    p_day: eventDateKey,
  });
  if (error) {
    console.warn('[alimtalk-worker] student-pause check failed:', error.message);
    return false;
  }
  return data === true;
}

async function fetchEgressIp() {
  const endpoints = [
    'https://api64.ipify.org?format=json',
    'https://api.ipify.org?format=json',
    'https://ifconfig.me/ip',
  ];
  for (const endpoint of endpoints) {
    try {
      const res = await fetch(endpoint, { method: 'GET' });
      if (!res.ok) continue;
      const text = (await res.text()).trim();
      if (!text) continue;
      if (text.startsWith('{')) {
        try {
          const json = JSON.parse(text);
          const ip = String(json?.ip ?? '').trim();
          if (ip) return ip;
        } catch (_) {
          // noop
        }
      }
      const match = text.match(/[0-9a-fA-F:.]{7,}/);
      if (match?.[0]) return match[0];
    } catch (_) {
      // noop
    }
  }
  return null;
}

async function issueBizppurioToken() {
  const basic = Buffer.from(`${BIZ_ACCOUNT}:${BIZ_PASSWORD}`).toString('base64');
  const res = await fetch(`https://${BIZ_DOMAIN}/v1/token`, {
    method: 'POST',
    headers: {
      Authorization: `Basic ${basic}`,
    },
  });
  const text = await res.text();
  let data = {};
  try {
    data = JSON.parse(text);
  } catch (_) {
    // noop
  }
  const code = String(data?.code ?? '');
  const accessToken = String(data?.accesstoken ?? '');
  if (!res.ok || !accessToken || (code && code !== '1000')) {
    throw new Error(`token_issue_failed:${code || res.status}`);
  }
  return accessToken;
}

async function loadTodoSheetSnapshot(attendanceId) {
  const { data, error } = await supa
    .from('student_class_session_todo_sheet_snapshots')
    .select('id, academy_id, student_id, class_name, payload')
    .eq('attendance_id', attendanceId)
    .maybeSingle();
  if (error || !data) return null;
  return data;
}

async function ensureTodoSheetShareToken(attendanceId) {
  const snapshot = await loadTodoSheetSnapshot(attendanceId);
  if (!snapshot) return null;

  const { data: existing } = await supa
    .from('todo_sheet_share_links')
    .select('token')
    .eq('snapshot_id', snapshot.id)
    .order('created_at', { ascending: true })
    .limit(1);
  const found = existing?.[0]?.token;
  if (found) return found;

  const token = `${randomUUID()}${randomUUID()}`.replace(/-/g, '');
  const { error: insertErr } = await supa.from('todo_sheet_share_links').insert({
    token,
    academy_id: snapshot.academy_id,
    student_id: snapshot.student_id,
    snapshot_id: snapshot.id,
  });
  if (!insertErr) return token;

  const { data: again } = await supa
    .from('todo_sheet_share_links')
    .select('token')
    .eq('snapshot_id', snapshot.id)
    .order('created_at', { ascending: true })
    .limit(1);
  return again?.[0]?.token ?? null;
}

function sheetWaitExpired(queuedAt) {
  const createdMs = new Date(queuedAt).getTime();
  if (Number.isNaN(createdMs)) return true;
  return Date.now() - createdMs >= SHEET_WAIT_MS;
}

async function resolveAttendanceTemplate({ target, alimtalkSettings, basicInfo, attendanceId, queuedAt }) {
  if (target === 'arrival' || target === 'late') {
    const codeKey = target === 'arrival' ? 'arrival_template_code' : 'late_template_code';
    const messageKey = target === 'arrival' ? 'arrival_message_template' : 'late_message_template';
    return {
      templateCode: alimtalkSettings[codeKey],
      templateMessage: alimtalkSettings[messageKey],
      title: EMPHASIS_TITLE[target],
      button: null,
    };
  }

  const plain = {
    templateCode: alimtalkSettings.departure_template_code,
    templateMessage: alimtalkSettings.departure_message_template,
    title: EMPHASIS_TITLE.departure,
    button: null,
  };
  if (target === 'student_departure') {
    const templateCode = alimtalkSettings.student_departure_template_code;
    const templateMessage = alimtalkSettings.student_departure_message_template;
    if (!templateCode || !templateMessage) {
      return { templateCode, templateMessage, title: null, button: null };
    }
    const snapshot = await loadTodoSheetSnapshot(attendanceId);
    const shareToken = await ensureTodoSheetShareToken(attendanceId);
    if (!snapshot || !shareToken) {
      if (!sheetWaitExpired(queuedAt)) return { waitForSheet: true };
      return { skipped: 'sheet_snapshot_missing' };
    }
    const stats = studentSheetStats(snapshot.payload);
    const classLabel = String(snapshot.class_name || snapshot.payload?.class_name || '').trim() || '정규수업';
    const classIso = snapshot.payload?.class_date_time;
    const url = `${SHEET_LINK_ORIGIN}?t=${shareToken}`;
    return {
      templateCode,
      templateMessage,
      title: formatClassEmphasis(classIso, classLabel),
      button: [
        { name: '알림장', type: 'WL', url_mobile: url, url_pc: url },
        {
          name: '홈',
          type: 'WL',
          url_mobile: 'https://mneme.co.kr',
          url_pc: 'https://mneme.co.kr',
        },
      ],
      params: {
        ...stats,
        수업일시: formatClassEmphasis(classIso, classLabel),
      },
    };
  }

  if (basicInfo?.todo_sheet_alimtalk_consent !== true) return plain;
  const sheetCode = alimtalkSettings.departure_sheet_template_code;
  const sheetMessage = alimtalkSettings.departure_sheet_message_template;
  if (!sheetCode || !sheetMessage) return plain;
  const shareToken = await ensureTodoSheetShareToken(attendanceId);
  if (!shareToken) {
    if (!sheetWaitExpired(queuedAt)) {
      return { waitForSheet: true };
    }
    console.warn('[alimtalk-worker] sheet snapshot missing after wait, sending plain departure:', attendanceId);
    return plain;
  }
  const url = `${SHEET_LINK_ORIGIN}?t=${shareToken}`;
  return {
    templateCode: sheetCode,
    templateMessage: sheetMessage,
    title: EMPHASIS_TITLE.departure,
    button: [{
      name: SHEET_BUTTON_NAME,
      type: 'WL',
      url_mobile: url,
      url_pc: url,
    }],
  };
}

function buildRefKey(queueId, eventType) {
  const base = String(queueId).replace(/[^0-9a-f]/gi, '').slice(0, 24);
  const suffix = String(eventType || '').slice(0, 2);
  return `${base}${suffix}`;
}

async function sendBizppurioAlimtalk(token, payload) {
  const res = await fetch(`https://${BIZ_DOMAIN}/v3/message`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      charset: 'utf-8',
    },
    body: JSON.stringify(payload),
  });
  const text = await res.text();
  let data = {};
  try {
    data = JSON.parse(text);
  } catch (_) {
    // noop
  }
  const code = String(data?.code ?? '');
  const messageId = String(data?.messagekey ?? data?.messageKey ?? '');
  return {
    ok: res.ok && code === '1000',
    code,
    messageId,
    raw: text,
  };
}

async function setQueueStatus(id, fields) {
  await supa.from('attendance_notification_queue').update(fields).eq('id', id);
}

async function processBatch() {
  const kstDayStartIso = getKstDayStartUtcIso();
  const todayKstDateKey = getKstDateKey();
  const summary = {
    processed: 0,
    sent: 0,
    skipped: 0,
    failed: 0,
    lateEnqueued: 0,
    egressIp: await fetchEgressIp(),
    onlyToday: ONLY_TODAY,
    kstDayStartIso,
    todayKstDateKey,
  };

  try {
    const lateLimit = Math.max(BATCH_SIZE * 5, 50);
    const { data: lateData, error: lateErr } = await supa.rpc(
      'enqueue_due_late_notifications',
      { p_limit: lateLimit },
    );
    if (!lateErr) {
      const parsed = Number(lateData ?? 0);
      if (Number.isFinite(parsed)) summary.lateEnqueued = parsed;
    } else {
      console.warn('[alimtalk-worker] enqueue_due_late_notifications failed:', lateErr.message);
    }
  } catch (e) {
    console.warn('[alimtalk-worker] enqueue_due_late_notifications exception:', String(e));
  }

  let queueQuery = supa
    .from('attendance_notification_queue')
    .select('id, attendance_id, academy_id, student_id, event_type, status, attempts, created_at')
    .in('status', ['pending', 'error'])
    .lt('attempts', MAX_ATTEMPTS);
  if (ONLY_TODAY) {
    queueQuery = queueQuery.gte('created_at', kstDayStartIso);
  }
  queueQuery = queueQuery.order('created_at', { ascending: true }).limit(BATCH_SIZE);
  const { data: queueRows, error: queueErr } = await queueQuery;

  if (queueErr) {
    throw new Error(`queue_fetch_failed:${queueErr.message}`);
  }
  if (!queueRows || queueRows.length === 0) {
    return summary;
  }

  let token = null;

  for (const row of queueRows) {
    summary.processed += 1;
    try {
      const { data: locked } = await supa
        .from('attendance_notification_queue')
        .update({
          status: 'processing',
          attempts: Number(row.attempts || 0) + 1,
          last_error: null,
        })
        .eq('id', row.id)
        .in('status', ['pending', 'error'])
        .select('id')
        .maybeSingle();
      if (!locked) continue;

      const { data: attendance, error: attendanceErr } = await supa
        .from('attendance_records')
        .select('id, academy_id, student_id, date, class_date_time, class_end_time, arrival_time, departure_time')
        .eq('id', row.attendance_id)
        .maybeSingle();
      if (attendanceErr || !attendance) {
        await setQueueStatus(row.id, {
          status: 'error',
          last_error: attendanceErr?.message || 'attendance_not_found',
        });
        summary.failed += 1;
        continue;
      }

      const eventDateKey =
        normalizeDateColumn(attendance.date) ||
        getKstDateKey(attendance.class_date_time || attendance.arrival_time || attendance.departure_time);
      if (eventDateKey && eventDateKey < todayKstDateKey) {
        await setQueueStatus(row.id, { status: 'skipped', last_error: 'expired_event_date' });
        summary.skipped += 1;
        continue;
      }
      if (await isAcademyNotificationPaused(attendance.academy_id, eventDateKey)) {
        await setQueueStatus(row.id, { status: 'skipped', last_error: 'academy_notification_paused' });
        summary.skipped += 1;
        continue;
      }
      if (await isStudentPausedOn(attendance.academy_id, attendance.student_id, eventDateKey)) {
        await setQueueStatus(row.id, { status: 'skipped', last_error: 'student_paused' });
        summary.skipped += 1;
        continue;
      }

      const { data: student } = await supa
        .from('students')
        .select('id, name')
        .eq('id', attendance.student_id)
        .maybeSingle();

      const { data: basicInfo } = await supa
        .from('student_basic_info')
        .select('student_id, phone_number, parent_phone_number, notification_consent, todo_sheet_alimtalk_consent, student_sheet_alimtalk_consent')
        .eq('student_id', attendance.student_id)
        .maybeSingle();

      const { data: paymentInfo } = await supa
        .from('student_payment_info')
        .select('student_id, lateness_threshold')
        .eq('student_id', attendance.student_id)
        .maybeSingle();

      const { data: academySettings } = await supa
        .from('academy_settings')
        .select('academy_id, name')
        .eq('academy_id', attendance.academy_id)
        .maybeSingle();

      const { data: alimtalkSettings } = await supa
        .from('academy_alimtalk_settings')
        .select('academy_id, sender_key, sender_number, arrival_template_code, arrival_message_template, departure_template_code, departure_message_template, departure_sheet_template_code, departure_sheet_message_template, student_departure_template_code, student_departure_message_template, late_template_code, late_message_template, enabled')
        .eq('academy_id', attendance.academy_id)
        .maybeSingle();

      if (!alimtalkSettings) {
        await setQueueStatus(row.id, { status: 'error', last_error: 'missing_academy_alimtalk_settings' });
        summary.failed += 1;
        continue;
      }
      if (!alimtalkSettings.sender_key || !alimtalkSettings.sender_number) {
        await setQueueStatus(row.id, { status: 'error', last_error: 'missing_sender_info' });
        summary.failed += 1;
        continue;
      }

      if (row.event_type === 'departure'
          && basicInfo?.student_sheet_alimtalk_consent === true
          && digitsOnly(basicInfo?.phone_number)) {
        await supa.from('attendance_notification_queue').insert({
          attendance_id: attendance.id,
          academy_id: attendance.academy_id,
          student_id: attendance.student_id,
          event_type: 'student_departure',
          status: 'pending',
        });
      }

      const isStudentSheet = row.event_type === 'student_departure';
      const studentPhone = digitsOnly(basicInfo?.phone_number);
      const consented = basicInfo?.notification_consent === true;
      if (!isStudentSheet && !consented) {
        await setQueueStatus(row.id, { status: 'skipped', last_error: 'notification_consent_required' });
        summary.skipped += 1;
        continue;
      }

      const parentPhone = digitsOnly(basicInfo?.parent_phone_number);
      if (isStudentSheet && basicInfo?.student_sheet_alimtalk_consent !== true) {
        await setQueueStatus(row.id, { status: 'skipped', last_error: 'student_sheet_consent_required' });
        summary.skipped += 1;
        continue;
      }
      if (isStudentSheet && !studentPhone) {
        await setQueueStatus(row.id, { status: 'skipped', last_error: 'missing_student_phone' });
        summary.skipped += 1;
        continue;
      }
      if (!isStudentSheet && !parentPhone) {
        await setQueueStatus(row.id, { status: 'skipped', last_error: 'missing_parent_phone' });
        summary.skipped += 1;
        continue;
      }
      if (!alimtalkSettings.enabled) {
        await setQueueStatus(row.id, { status: 'skipped', last_error: 'alimtalk_disabled' });
        summary.skipped += 1;
        continue;
      }

      const classDt = attendance.class_date_time ? new Date(attendance.class_date_time) : null;
      const arrivalDt = attendance.arrival_time ? new Date(attendance.arrival_time) : null;
      const departureDt = attendance.departure_time ? new Date(attendance.departure_time) : null;
      const threshold = Number(paymentInfo?.lateness_threshold ?? 10);
      const thresholdMs = Math.max(0, threshold) * 60 * 1000;
      const nowMs = Date.now();
      const lateByArrival = Boolean(arrivalDt && classDt && arrivalDt.getTime() > classDt.getTime() + thresholdMs);
      const lateByNoArrival = Boolean(classDt && !arrivalDt && nowMs > classDt.getTime() + thresholdMs);
      const lateReferenceMs = arrivalDt ? arrivalDt.getTime() : nowMs;
      const lateMinutes = classDt
        ? Math.max(0, Math.floor((lateReferenceMs - classDt.getTime()) / 60000))
        : 0;

      const params = {
        academyName: String(academySettings?.name ?? ''),
        studentName: String(student?.name ?? ''),
        date: classDt ? formatKstDate(classDt) : (arrivalDt ? formatKstDate(arrivalDt) : ''),
        classStartTime: classDt ? formatKstTime(classDt) : '',
        arrivalTime: arrivalDt ? formatKstTime(arrivalDt) : '',
        departureTime: departureDt ? formatKstTime(departureDt) : '',
        lateMinutes: lateMinutes ? String(lateMinutes) : '0',
        학원명: String(academySettings?.name ?? ''),
        학생명: String(student?.name ?? ''),
        수업시작시간: classDt ? formatKstTime(classDt) : '',
        등원시간: arrivalDt ? formatKstTime(arrivalDt) : '',
        하원시간: departureDt ? formatKstTime(departureDt) : '',
        지각분: lateMinutes ? String(lateMinutes) : '0',
      };

      const sendTargets = [];
      if (row.event_type === 'arrival') {
        sendTargets.push('arrival');
      }
      if (row.event_type === 'departure') {
        sendTargets.push('departure');
      }
      if (row.event_type === 'student_departure') {
        sendTargets.push('student_departure');
      }
      if (row.event_type === 'late') {
        if (arrivalDt) {
          await setQueueStatus(row.id, { status: 'skipped', last_error: 'already_arrived' });
          summary.skipped += 1;
          continue;
        }
        if (lateByNoArrival) sendTargets.push('late');
      }

      if (sendTargets.length === 0) {
        const reason = row.event_type === 'late'
          ? (lateByArrival ? 'already_arrived_late' : 'late_not_due')
          : 'event_not_applicable';
        await setQueueStatus(row.id, { status: 'skipped', last_error: reason });
        summary.skipped += 1;
        continue;
      }

      const errors = [];
      let anySent = false;
      let lastMessageId = null;
      let waitingForSheet = false;

      for (const target of sendTargets) {
        const { data: alreadySent } = await supa
          .from('attendance_notification_logs')
          .select('id')
          .eq('attendance_id', attendance.id)
          .eq('event_type', target)
          .eq('status', 'sent')
          .limit(1);
        if (alreadySent && alreadySent.length > 0) continue;

        const resolved = await resolveAttendanceTemplate({
          target,
          alimtalkSettings,
          basicInfo,
          attendanceId: attendance.id,
          queuedAt: row.created_at,
        });
        if (resolved.skipped) {
          await setQueueStatus(row.id, { status: 'skipped', last_error: resolved.skipped });
          summary.skipped += 1;
          waitingForSheet = true;
          break;
        }
        if (resolved.waitForSheet) {
          waitingForSheet = true;
          await setQueueStatus(row.id, {
            status: 'pending',
            attempts: Number(row.attempts || 0),
            last_error: 'waiting_for_todo_sheet',
          });
          break;
        }
        const templateCode = resolved.templateCode;
        const templateMessage = resolved.templateMessage;

        if (!templateCode || !templateMessage) {
          errors.push(`missing_template:${target}`);
          await supa.from('attendance_notification_logs').insert({
            queue_id: row.id,
            attendance_id: attendance.id,
            academy_id: attendance.academy_id,
            student_id: attendance.student_id,
            event_type: target,
            status: 'error',
            provider: 'bizppurio',
            template_code: templateCode ?? null,
            phone: isStudentSheet ? studentPhone : parentPhone,
            error: 'missing_template_or_message',
          });
          continue;
        }

        const payload = {
          account: BIZ_ACCOUNT,
          type: 'at',
          to: parentPhone,
          from: alimtalkSettings.sender_number,
          refkey: buildRefKey(row.id, target),
          userinfo: attendance.student_id,
          content: {
            at: {
              message: renderTemplate(String(templateMessage), { ...params, ...(resolved.params || {}) }),
              senderkey: alimtalkSettings.sender_key,
              templatecode: templateCode,
              title: resolved.title,
              ...(resolved.button ? { button: resolved.button } : {}),
            },
          },
        };
        payload.to = isStudentSheet ? studentPhone : parentPhone;

        try {
          if (!token) token = await issueBizppurioToken();
          const result = await sendBizppurioAlimtalk(token, payload);
          await supa.from('attendance_notification_logs').insert({
            queue_id: row.id,
            attendance_id: attendance.id,
            academy_id: attendance.academy_id,
            student_id: attendance.student_id,
            event_type: target,
            status: result.ok ? 'sent' : 'error',
            provider: 'bizppurio',
            message_id: result.messageId || null,
            template_code: templateCode,
            phone: isStudentSheet ? studentPhone : parentPhone,
            payload,
            error: result.ok ? null : `send_failed:${result.code}`,
          });

          if (result.ok) {
            anySent = true;
            lastMessageId = result.messageId || lastMessageId;
          } else {
            errors.push(`send_failed:${result.code || 'unknown'}`);
          }
        } catch (e) {
          let err = String(e?.message || e);
          if (err.startsWith('token_issue_failed:3010') && summary.egressIp) {
            err = `${err}:egress=${summary.egressIp}`;
          }
          errors.push(err);
          await supa.from('attendance_notification_logs').insert({
            queue_id: row.id,
            attendance_id: attendance.id,
            academy_id: attendance.academy_id,
            student_id: attendance.student_id,
            event_type: target,
            status: 'error',
            provider: 'bizppurio',
            template_code: templateCode,
            phone: isStudentSheet ? studentPhone : parentPhone,
            payload,
            error: err,
          });
        }
      }

      if (waitingForSheet) {
        summary.skipped += 1;
        continue;
      }

      if (errors.length > 0) {
        await setQueueStatus(row.id, {
          status: 'error',
          last_error: errors.slice(0, 3).join('|'),
          last_message_id: lastMessageId,
        });
        summary.failed += 1;
        continue;
      }

      await setQueueStatus(row.id, {
        status: anySent ? 'sent' : 'skipped',
        last_error: null,
        last_message_id: lastMessageId,
        sent_at: anySent ? new Date().toISOString() : null,
      });
      if (anySent) summary.sent += 1;
      else summary.skipped += 1;
    } catch (e) {
      const err = String(e?.message || e);
      console.error('[alimtalk-worker] row processing failed:', row?.id, err);
      await setQueueStatus(row.id, { status: 'error', last_error: err });
      summary.failed += 1;
    }
  }

  return summary;
}

let tickRunning = false;

async function runTick() {
  if (tickRunning) {
    console.log('[alimtalk-worker] Previous tick still running. Skip this round.');
    return;
  }
  tickRunning = true;
  const startedAt = Date.now();
  try {
    const summary = await processBatch();
    const elapsedMs = Date.now() - startedAt;
    console.log('[alimtalk-worker] summary:', { ...summary, elapsedMs });
  } catch (e) {
    console.error('[alimtalk-worker] tick failed:', String(e?.message || e));
  } finally {
    tickRunning = false;
  }
}

async function main() {
  console.log('[alimtalk-worker] starting...', {
    batchSize: BATCH_SIZE,
    maxAttempts: MAX_ATTEMPTS,
    intervalMs: WORKER_INTERVAL_MS,
    processOnce: PROCESS_ONCE,
    bizDomain: BIZ_DOMAIN,
  });

  await runTick();

  if (PROCESS_ONCE) {
    console.log('[alimtalk-worker] process-once done.');
    process.exit(0);
  }

  setInterval(runTick, WORKER_INTERVAL_MS);
}

main().catch((e) => {
  console.error('[alimtalk-worker] fatal:', String(e?.message || e));
  process.exit(1);
});

