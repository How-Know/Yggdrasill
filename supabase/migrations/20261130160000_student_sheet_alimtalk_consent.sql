-- 학생 본인 번호로 오늘 수업 요약을 보낼지. 학부모 알림장 동의와 별도다.

alter table public.student_basic_info
  add column if not exists student_sheet_alimtalk_consent boolean not null default false;
