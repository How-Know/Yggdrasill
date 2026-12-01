-- 학생 본인 번호로 보내는 하원 수업 요약 알림톡.

alter table public.academy_alimtalk_settings
  add column if not exists student_departure_template_code text,
  add column if not exists student_departure_message_template text;

update public.academy_alimtalk_settings
set
  student_departure_template_code = 'bizp_2026113016271611910347530',
  student_departure_message_template = $student$오늘도 수고했어.(굿)

오늘은 #{학습분}분 공부했고, 문제 #{푼문제}개를 풀었어.
수정한 문제는 #{수정문제}개, 수정률은 #{수정률}이고 평균 수정 횟수는 #{평균수정}회야.

다음 시간까지 복습 부탁해!$student$;

do $$
declare
  r record;
begin
  for r in
    select conname
    from pg_constraint
    where conrelid = 'public.attendance_notification_queue'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) like '%event_type%'
  loop
    execute format(
      'alter table public.attendance_notification_queue drop constraint %I',
      r.conname
    );
  end loop;
end $$;

alter table public.attendance_notification_queue
  add constraint attendance_notification_queue_event_type_check
  check (event_type in ('arrival', 'departure', 'late', 'student_departure'));
