-- The private ledger is shared by automatic training and teacher-selected assessments.
create table public.arithmetic_followup_cases (
  id uuid primary key default gen_random_uuid(),
  academy_id uuid not null references public.academies on delete cascade,
  student_id uuid not null references public.students on delete cascade,
  type_key text not null, op text not null, exemplar text not null,
  purpose text not null check(purpose in ('accuracy','pace','unanswered')),
  target int not null default 0, passed int not null default 0,
  next_due date, closed boolean not null default false
);
create unique index arithmetic_followup_open on public.arithmetic_followup_cases
  (academy_id,student_id,type_key,purpose) where not closed;
create table public.arithmetic_followup_papers (
  item_id uuid primary key references public.homework_items on delete cascade,
  case_id uuid not null references public.arithmetic_followup_cases on delete cascade
);
create index arithmetic_followup_papers_case on public.arithmetic_followup_papers(case_id);
create table public.arithmetic_followup_attempts (
  item_id uuid not null references public.homework_items on delete cascade,
  academy_id uuid not null references public.academies on delete cascade,
  student_id uuid not null references public.students on delete cascade,
  run_key text not null, step int not null, day date not null,
  type_key text not null, expression text not null, outcome text not null,
  independent boolean not null, added int not null default 0,
  primary key(item_id,student_id,run_key,step)
);
create index arithmetic_followup_recent on public.arithmetic_followup_attempts
  (academy_id,student_id,type_key,day);
alter table public.arithmetic_followup_cases enable row level security;
alter table public.arithmetic_followup_papers enable row level security;
alter table public.arithmetic_followup_attempts enable row level security;
revoke all on public.arithmetic_followup_cases,public.arithmetic_followup_papers,
  public.arithmetic_followup_attempts from public,anon,authenticated;

-- Derive the first due date from the actual teacher inspection, including inspection rollback.
create view public.arithmetic_followup_schedule with (security_invoker=true) as
select f.*, coalesce(f.next_due, c.last_check + 2) as due_on
from public.arithmetic_followup_cases f
cross join lateral (
  select case when count(*)=count(checked.day) then max(checked.day) end as last_check
  from public.arithmetic_followup_papers p
  left join lateral (
    select min((h.checked_at at time zone 'Asia/Seoul')::date) as day
    from public.homework_assignment_checks h
    where h.homework_item_id=p.item_id and h.academy_id=f.academy_id and h.student_id=f.student_id
      and h.outcome='graded'
  ) checked on true where p.case_id=f.id
) c where not f.closed and c.last_check is not null;
revoke all on public.arithmetic_followup_schedule from public,anon,authenticated;

create function public.arithmetic_followup_context(a uuid,s uuid,item uuid,run text,day_of_run date)
returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object('total', coalesce((select sum(added)
    from public.arithmetic_followup_attempts where item_id=item and student_id=s and academy_id=a and run_key=run),0),
    'reviews', coalesce((select jsonb_agg(jsonb_build_object('id',id,'op',op,'expr',exemplar,
      'typeKey',type_key,'stage',passed) order by due_on,id)
      from public.arithmetic_followup_schedule where academy_id=a and student_id=s and due_on<=day_of_run),'[]'::jsonb))
$$;
revoke all on function public.arithmetic_followup_context(uuid,uuid,uuid,text,date) from public,anon,authenticated;

-- Input is already restricted to arithmetic tokens by the print routine.
create function public.arithmetic_followup_stem(expr text)
returns text language sql immutable strict set search_path='' as $$
  select '$'||replace(replace(
    regexp_replace(regexp_replace(expr,'([0-9]+)\.([0-9]*)\(([0-9]+)\)',
      '\1.\2\\overline{\3}','g'),'([0-9]+)[[:space:]]*/[[:space:]]*([-+]?[0-9]+)',
      '\\frac{\1}{\2}','g'),'×',chr(92)||'times '),'÷',chr(92)||'div ')||'=$';
$$;
revoke all on function public.arithmetic_followup_stem(text) from public,anon,authenticated;

-- Publish an ordinary problem-bank assignment preset and an ordinary print homework item.
-- Extra rows extend an untouched sheet. Started or released sheets keep their frozen selection.
create function public.arithmetic_followup_print(f public.arithmetic_followup_cases,source public.homework_items,
  bank jsonb,requested int,day_of_run date)
returns int language plpgsql set search_path='' as $$
declare
  h public.homework_items; doc uuid; preset uuid; grp uuid; title_text text;
  total int; initial int; delta int; n int; q uuid; u uuid; expr text; ans text;
  ids uuid[]:='{}'; uids uuid[]:='{}'; modes jsonb:='{}'; config jsonb; due timestamptz;
begin
  select coalesce(sum(i.count),0)::int into total from public.arithmetic_followup_papers p
    join public.homework_items i on i.id=p.item_id and i.student_id=f.student_id and i.academy_id=f.academy_id where p.case_id=f.id;
  delta:=requested-total;
  if delta<=0 then return 0; end if;
  select i.* into h from public.arithmetic_followup_papers p join public.homework_items i on i.id=p.item_id
    join public.homework_assignments a on a.homework_item_id=i.id and a.student_id=f.student_id and a.academy_id=f.academy_id
    where p.case_id=f.id and i.student_id=f.student_id and i.academy_id=f.academy_id and i.first_started_at is null
      and i.submitted_at is null and i.completed_at is null and a.status='assigned' and a.live_release_id is null
      and a.release_export_job_id is null and not exists(select 1 from public.homework_assignment_checks c where c.homework_item_id=i.id)
    order by i.created_at desc limit 1 for update of i,a;
  title_text:=case f.purpose when 'pace' then '연산 속도 연습' when 'unanswered' then '연산 미응답 복습' else '연산 오답 복습' end || ' · ' ||
    case f.op when 'add' then '자연수 덧셈' when 'sub' then '자연수 뺄셈' when 'mul' then '자연수 곱셈' when 'div' then '자연수 나눗셈'
    when 'integerAdd' then '정수 덧셈' when 'integerSub' then '정수 뺄셈' when 'integerMul' then '정수 곱셈' when 'integerDiv' then '정수 나눗셈'
    when 'rationalAdd' then '유리수 덧셈' when 'rationalSub' then '유리수 뺄셈' when 'rationalMul' then '유리수 곱셈' else '유리수 나눗셈' end;
  if h.id is null then
    doc:=gen_random_uuid(); initial:=0;
    insert into public.pb_documents(id,academy_id,source_filename,source_storage_bucket,source_storage_path,status,curriculum_code,source_type_code,material_name,meta)
      values(doc,f.academy_id,title_text,'problem-documents','generated/arithmetic/'||doc||'.json','ready','rev_2022','original_item',title_text,'{"kind":"arithmetic_followup"}');
  else
    select document_id,selected_question_ids,selected_question_uids,question_mode_by_question_uid into strict doc,ids,uids,modes
      from public.pb_export_presets where id=h.pb_preset_id and academy_id=f.academy_id;
    initial:=cardinality(ids);
  end if;
  for n in 1..delta loop
    expr:=bank->(total+n-1)->>'expr'; ans:=bank->(total+n-1)->>'answer';
    if coalesce(length(expr),0) not between 1 and 256 or expr !~ '^[0-9[:space:]().,+*/×÷−과와-]+$'
       or coalesce(length(ans),0) not between 1 and 180 or ans !~ '^[0-9[:space:]().,+/·몫나머지−-]+$' then raise exception 'invalid printable calculation'; end if;
    q:=gen_random_uuid(); u:=gen_random_uuid();
    insert into public.pb_questions(id,question_uid,academy_id,document_id,source_page,source_order,question_number,question_type,stem,
       subjective_answer,allow_subjective,is_published,is_checked,curriculum_code,source_type_code,material_name)
      values(q,u,f.academy_id,doc,1,initial+n,(initial+n)::text,'주관식',
        public.arithmetic_followup_stem(expr),
        ans,true,true,true,'rev_2022','original_item',title_text);
    ids:=array_append(ids,q); uids:=array_append(uids,u); modes:=modes||jsonb_build_object(u,'subjective');
  end loop;
  config:=jsonb_build_object('templateProfile','assignment','paperSize','A4','layoutColumns',2,'maxQuestionsPerPage',99,
    'questionMode','subjective','layoutMode','legacy','questionNumberPlacement','above','questionNumberFormat','two_digit',
    'renumberQuestions',true,'includeCoverPage',false,'includeAcademyLogo',true,'includeQuestionScore',false,
    'titlePageTopText',title_text,'titlePageGoalText','','selectedQuestionUidsOrdered',uids,'selectedQuestionIdsOrdered',uids,
    'questionModeByQuestionUid',modes,'questionModeByQuestionId',modes);
  insert into public.pb_export_presets(academy_id,source_document_id,document_id,display_name,preset_kind,render_config,
    source_document_ids,selected_question_uids,selected_question_ids,question_mode_by_question_uid,question_mode_by_question_id)
    values(f.academy_id,doc,doc,title_text,'assignment',config,array[doc],uids,ids,modes,modes) returning id into preset;
  if h.id is not null then
    update public.homework_items set count=initial+delta,pb_preset_id=preset where id=h.id;
  else
    insert into public.homework_items(academy_id,student_id,flow_id,title,type,count,pb_preset_id,status,phase,learning_track_code,
      color,body,accumulated_ms,check_count) values(f.academy_id,f.student_id,source.flow_id,title_text,'프린트',delta,preset,2,1,
      source.learning_track_code,source.color,title_text,0,0) returning * into h;
    insert into public.homework_groups(academy_id,student_id,title,flow_id,learning_track_code)
      values(f.academy_id,f.student_id,title_text,source.flow_id,source.learning_track_code) returning id into grp;
    insert into public.homework_group_items(academy_id,student_id,group_id,homework_item_id)
      values(f.academy_id,f.student_id,grp,h.id);
    due:=public._homework_session_plan_next_attendance_at(f.academy_id,f.student_id,now());
    insert into public.homework_assignments(academy_id,student_id,homework_item_id,group_id,group_title_snapshot,
      assigned_at,due_date,due_at,original_due_at,status,learning_track_code_snapshot)
      values(f.academy_id,f.student_id,h.id,grp,title_text,now(),(due at time zone 'Asia/Seoul')::date,due,due,'assigned',source.learning_track_code);
    insert into public.arithmetic_followup_papers values(h.id,f.id);
  end if;
  return delta;
end;
$$;
revoke all on function public.arithmetic_followup_print(public.arithmetic_followup_cases,public.homework_items,jsonb,int,date) from public,anon,authenticated;

-- All student-visible counts are computed from committed rows, never optimistic UI increments.
create function public.arithmetic_followup_apply(source public.homework_items,run text,n int,d date,ev jsonb,bank jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
  f public.arithmetic_followup_cases; review public.arithmetic_followup_schedule;
  k text:=ev->>'typeKey'; op_name text:=ev->>'op'; expr text:=ev->>'expression';
  result text:=ev->>'outcome'; purpose_name text; misses int; attempts int; wanted int:=3; added_count int:=0;
  timed boolean:=coalesce((ev->>'timeValid')::boolean,false) and (ev->>'inputMs')::int>0;
  slow boolean:=timed and (ev->>'inputMs')::int>(ev->>'targetMs')::int;
begin
  if length(run) not between 1 and 80 or n not between 0 and 2000 or octet_length(ev::text)>8192
    or coalesce(length(k),0) not between 1 and 260 or coalesce(length(expr),0) not between 1 and 256
    or op_name is null or op_name not in ('add','sub','mul','div','integerAdd','integerSub','integerMul','integerDiv','rationalAdd','rationalSub','rationalMul','rationalDiv')
    or split_part(k,':',1)<>op_name or result is null or result not in ('correct','wrong','unknown','unreadable') then
    raise exception 'invalid arithmetic followup'; end if;
  perform pg_advisory_xact_lock(hashtextextended(source.academy_id::text||source.student_id::text,0));
  insert into public.arithmetic_followup_attempts values(source.id,source.academy_id,source.student_id,run,n,d,k,expr,result,
    coalesce((ev->>'independent')::boolean,false),0) on conflict do nothing;
  if not found then return public.arithmetic_followup_context(source.academy_id,source.student_id,source.id,run,d); end if;

  -- An accuracy check requires a correct answer. A speed check also needs valid, on-target timing.
  select * into review from public.arithmetic_followup_schedule r where r.academy_id=source.academy_id
    and r.student_id=source.student_id and r.type_key=k and r.due_on<=d
    and r.id::text=ev->>'reviewId' and r.passed=(ev->>'reviewStage')::int;
  if review.id is not null and result='correct' and (review.purpose<>'pace' or (timed and not slow)) then
    update public.arithmetic_followup_cases set passed=passed+1,closed=passed+1>=3,
      next_due=case passed when 0 then d+5 when 1 then d+14 end where id=review.id;
  end if;
  purpose_name:=case when result='wrong' then 'accuracy'
    when result='correct' and slow then 'pace'
    when result='unknown' then 'unanswered' end;
  if purpose_name is not null then
    if jsonb_typeof(bank) is distinct from 'array' or jsonb_array_length(bank)<>25 or octet_length(bank::text)>30000
      or bank->0->>'expr' is distinct from expr then raise exception 'missing practice problems'; end if;
    if review.id is not null and (result in ('wrong','unknown') or (review.purpose='pace' and slow)) then
      update public.arithmetic_followup_cases set closed=true where id=review.id;
      if result='wrong' and review.purpose='accuracy' then wanted:=case when review.target>=10 then 25 else 10 end; end if;
    end if;
    select * into f from public.arithmetic_followup_cases where academy_id=source.academy_id and student_id=source.student_id
      and type_key=k and purpose=purpose_name and not closed for update;
    if not found then
      insert into public.arithmetic_followup_cases(academy_id,student_id,type_key,op,exemplar,purpose)
        values(source.academy_id,source.student_id,k,op_name,expr,purpose_name) returning * into f;
    end if;
    if purpose_name='accuracy' and wanted<6 then
      select count(distinct expression) filter(where outcome='wrong'),count(distinct expression)
        into misses,attempts from public.arithmetic_followup_attempts
        where academy_id=source.academy_id and student_id=source.student_id and type_key=k
          and day between d-27 and d and independent and outcome in ('correct','wrong');
      if misses>=2 and misses*4>=attempts then wanted:=6; end if;
    end if;
    if f.target<wanted and not exists(select 1 from public.arithmetic_followup_schedule where id=f.id) then
      added_count:=public.arithmetic_followup_print(f,source,bank,wanted,d);
      update public.arithmetic_followup_cases set target=wanted where id=f.id;
    end if;
  end if;
  update public.arithmetic_followup_attempts set added=added_count
    where item_id=source.id and student_id=source.student_id and run_key=run and step=n;
  return public.arithmetic_followup_context(source.academy_id,source.student_id,source.id,run,d);
end;
$$;
revoke all on function public.arithmetic_followup_apply(public.homework_items,text,int,date,jsonb,jsonb) from public,anon,authenticated;

create function public.student_open_auto_arithmetic_v2(p_item uuid,p_grade int default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare snapshot jsonb; r public.auto_arithmetic_runs;
begin
  snapshot:=public.student_open_auto_arithmetic_v1(p_item,p_grade);
  select * into strict r from public.auto_arithmetic_runs where id=(snapshot->>'id')::uuid;
  return snapshot||public.arithmetic_followup_context(r.academy_id,r.student_id,p_item,r.id::text,r.training_day);
end;
$$;
create function public.student_checkpoint_auto_arithmetic_v2(p_run uuid,p_revision int,p_change jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.auto_arithmetic_runs; source public.homework_items; ev jsonb:=p_change->'event'; packet jsonb:=p_change-'bank';
begin
  -- v1 verifies the identity, item owner, revision and timing, and holds the run lock through assignment.
  if not public.student_checkpoint_auto_arithmetic_v1(p_run,p_revision,packet) then return null; end if;
  if ev is null or not(ev ? 'typeKey') then return '{}'::jsonb; end if;
  select * into strict r from public.auto_arithmetic_runs where id=p_run;
  select * into strict source from public.homework_items where id=r.homework_item_id and student_id=r.student_id and academy_id=r.academy_id;
  return public.arithmetic_followup_apply(source,p_run::text,split_part(ev->>'key',':',2)::int,r.training_day,ev,p_change->'bank');
end;
$$;
create function public.student_fixed_arithmetic_followup_v1(p_item uuid,p_run text,p_step int default null,p_event jsonb default null,p_bank jsonb default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare who record; source public.homework_items; plan jsonb; op_name text; d date:=(now() at time zone 'Asia/Seoul')::date;
begin
  select * into strict who from public.student_app_identity();
  select * into strict source from public.homework_items where id=p_item and academy_id=who.academy_id and student_id=who.student_id for share;
  plan:=source.content::jsonb;
  op_name:=case plan->>'kind' when 'natural_addition_assessment_v4' then 'add' when 'natural_subtraction_assessment_v1' then 'sub'
    when 'natural_multiplication_assessment_v1' then 'mul' when 'natural_division_assessment_v1' then 'div'
    when 'integer_addition_assessment_v1' then 'integerAdd' when 'integer_subtraction_assessment_v1' then 'integerSub'
    when 'integer_multiplication_assessment_v1' then 'integerMul' when 'integer_division_assessment_v1' then 'integerDiv'
    when 'rational_addition_assessment_v1' then 'rationalAdd' when 'rational_subtraction_assessment_v1' then 'rationalSub'
    when 'rational_multiplication_assessment_v1' then 'rationalMul' when 'rational_division_assessment_v1' then 'rationalDiv' end;
  if op_name is null or p_run is null or p_run !~ '^[0-9a-f]{32}$' then raise exception 'invalid assessment'; end if;
  if p_step is null then return public.arithmetic_followup_context(who.academy_id,who.student_id,p_item,p_run,d); end if;
  if p_event->>'op' is distinct from op_name or (plan->>'mode'='fixed' and not exists(
    select from jsonb_array_elements(plan->'items') i where regexp_replace(i->>'expr','[[:space:]]','','g')=
    regexp_replace(coalesce(p_event->>'presented',p_event->>'expression'),'[[:space:]]','','g'))) then raise exception 'outside assigned operation'; end if;
  return public.arithmetic_followup_apply(source,p_run,p_step,d,p_event,p_bank);
end;
$$;
revoke all on function public.student_open_auto_arithmetic_v2(uuid,int),public.student_checkpoint_auto_arithmetic_v2(uuid,int,jsonb),
  public.student_fixed_arithmetic_followup_v1(uuid,text,int,jsonb,jsonb) from public,anon;
grant execute on function public.student_open_auto_arithmetic_v2(uuid,int),public.student_checkpoint_auto_arithmetic_v2(uuid,int,jsonb),
  public.student_fixed_arithmetic_followup_v1(uuid,text,int,jsonb,jsonb) to authenticated;
