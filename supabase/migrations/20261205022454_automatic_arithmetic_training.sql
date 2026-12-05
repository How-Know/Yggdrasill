-- Each assigned duration is a daily activity budget in the academy's time zone.
create table public.auto_arithmetic_runs (
  id uuid primary key default gen_random_uuid(),
  homework_item_id uuid not null references public.homework_items(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  academy_id uuid not null,
  training_day date not null,
  opened_at timestamptz not null default clock_timestamp(),
  budget_ms integer not null check (budget_ms between 60000 and 900000),
  target_grade integer,
  revision integer not null default 0,
  active_ms integer not null default 0,
  item_ms integer not null default 0,
  done boolean not null default false,
  closing_item jsonb,
  last_change jsonb,
  unique(homework_item_id, training_day)
);
create index auto_arithmetic_student_days on public.auto_arithmetic_runs(academy_id, student_id, training_day);
create table public.auto_arithmetic_events (
  run_id uuid not null references public.auto_arithmetic_runs(id) on delete cascade,
  ordinal integer not null,
  received_at timestamptz not null default clock_timestamp(),
  evidence jsonb not null,
  primary key(run_id, ordinal)
);
alter table public.auto_arithmetic_runs enable row level security;
alter table public.auto_arithmetic_events enable row level security;
revoke all on public.auto_arithmetic_runs, public.auto_arithmetic_events from public, anon, authenticated;

create function public.clear_reassigned_auto_arithmetic_v1() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.auto_arithmetic_runs where homework_item_id=old.id;
  if found and new.content=old.content then
    begin
      if old.content::jsonb->>'kind'='automatic_arithmetic_assessment_v1' then
        new.content := (old.content::jsonb - 'result')::text;
      end if;
    exception when invalid_text_representation then
      null; -- An assignment may already have been edited into plain text.
    end;
  end if;
  return new;
end;
$$;
revoke all on function public.clear_reassigned_auto_arithmetic_v1() from public,anon,authenticated;
create trigger clear_reassigned_auto_arithmetic before update of student_id,academy_id on public.homework_items
for each row when (old.student_id is distinct from new.student_id or old.academy_id is distinct from new.academy_id)
execute function public.clear_reassigned_auto_arithmetic_v1();

create function public.student_open_auto_arithmetic_v1(p_item uuid, p_grade integer default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  who record;
  plan jsonb;
  s public.auto_arithmetic_runs;
  today date := (statement_timestamp() at time zone 'Asia/Seoul')::date;
  history jsonb;
  current_events jsonb;
begin
  select * into strict who from public.student_app_identity();
  select h.content::jsonb into strict plan from public.homework_items h
    where h.id=p_item and h.student_id=who.student_id and h.academy_id=who.academy_id;
  if plan->>'kind' is distinct from 'automatic_arithmetic_assessment_v1'
    or plan->>'scope' is distinct from 'middle_rational_completed_v1'
    or (plan->>'timeLimitSec')::int not in (180,300,600,900) then
    raise exception 'unsupported training plan';
  end if;
  insert into public.auto_arithmetic_runs(homework_item_id,student_id,academy_id,training_day,budget_ms,target_grade)
    values(p_item,who.student_id,who.academy_id,today,(plan->>'timeLimitSec')::int*1000,
      case when p_grade between 1 and 9 then p_grade end)
    on conflict(homework_item_id,training_day) do nothing;
  select * into strict s from public.auto_arithmetic_runs where homework_item_id=p_item and training_day=today
    and student_id=who.student_id and academy_id=who.academy_id for share;
  -- Freeze the external evidence set at opening, so another device or another
  -- assignment cannot change an already displayed unanswered problem.
  select coalesce(jsonb_agg(x.evidence order by x.received_at,x.run_id,x.ordinal),'[]') into history from (
    select e.* from public.auto_arithmetic_runs r join public.auto_arithmetic_events e on e.run_id=r.id
    where r.academy_id=who.academy_id and r.student_id=who.student_id and r.id<>s.id
      and r.training_day between today-27 and today and e.received_at < s.opened_at
    order by e.received_at desc,e.run_id desc,e.ordinal desc limit 1600) x;
  select coalesce(jsonb_agg(e.evidence order by e.ordinal),'[]') into current_events
    from public.auto_arithmetic_events e where e.run_id=s.id;
  return (to_jsonb(s)-'last_change'-'student_id'-'academy_id') ||
    jsonb_build_object('history',history,'events',current_events);
end;
$$;

create function public.student_checkpoint_auto_arithmetic_v1(p_run uuid, p_revision integer, p_change jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  who record;
  s public.auto_arithmetic_runs;
  ev jsonb := nullif(p_change->'event','null'::jsonb);
  active integer := (p_change->>'activeMs')::int;
  item integer := (p_change->>'itemMs')::int;
  n integer;
  report jsonb;
  ops text[] := array['add','sub','mul','div','integerAdd','integerSub','integerMul','integerDiv','rationalAdd','rationalSub','rationalMul','rationalDiv'];
  focuses text[] := array['sign','denominator','reciprocal','magnitude','pace'];
begin
  select * into strict who from public.student_app_identity();
  select r.* into strict s from public.auto_arithmetic_runs r join public.homework_items h on h.id=r.homework_item_id
    where r.id=p_run and r.student_id=who.student_id and r.academy_id=who.academy_id
      and h.student_id=who.student_id and h.academy_id=who.academy_id for update of r;
  if p_revision = s.revision-1 and p_change=s.last_change then return true; end if;
  if p_revision is distinct from s.revision or s.done then return false; end if;
  if active is null or active not between s.active_ms and s.budget_ms or item is null
    or item <> s.item_ms + active - s.active_ms or octet_length(p_change::text)>8192 then
    raise exception 'invalid activity clock';
  end if;
  if ev is not null then
    select count(*) into n from public.auto_arithmetic_events where run_id=s.id;
    if ev->>'key' is distinct from (s.id::text||':'||n::text)
      or ev->>'version' is distinct from 'common-12-v1' or ev->>'domain' is distinct from 'common'
      or ev->>'day' is distinct from s.training_day::text
      or (ev->>'targetGrade')::int is distinct from s.target_grade
      or not (coalesce(ev->>'op','') = any(ops)) or not (coalesce(ev->>'root','') = any(ops))
      or not ((ev->>'focus') is null or (ev->>'focus') = any(focuses))
      or not ((ev->>'hypothesis') is null or (ev->>'hypothesis') = any(focuses))
      or jsonb_typeof(ev->'independent') is distinct from 'boolean'
      or jsonb_typeof(ev->'timeValid') is distinct from 'boolean'
      or coalesce((ev->>'targetMs')::int,0) <= 0 or coalesce((ev->>'commonMs')::int,0) <= 0
      or coalesce(length(ev->>'expression'),0) not between 1 and 256
      or coalesce(ev->>'intent','') not in ('diagnose','probe','practice','transfer','fluency','review')
      or coalesce(ev->>'outcome','') not in ('correct','wrong','unknown')
      or coalesce((ev->>'inputMs')::int,0) not between 0 and item
      or (ev->>'timeValid')::boolean and coalesce((ev->>'inputMs')::int,0)<=0 then
      raise exception 'invalid training evidence';
    end if;
    insert into public.auto_arithmetic_events(run_id,ordinal,evidence) values(s.id,n,ev);
  end if;
  update public.auto_arithmetic_runs set active_ms=active,item_ms=case when ev is null then item else 0 end,
    revision=revision+1,done=active=budget_ms,last_change=p_change,
    closing_item=case when active=budget_ms and ev is null then p_change->'closingItem' end where id=s.id;
  if ev is not null or active=s.budget_ms then
    select jsonb_build_object('mode','automatic','status',case when active=s.budget_ms then 'completed' else 'in_progress' end,
      'trainingDay',s.training_day,'activeMs',active,'answered',count(*) filter(where evidence->>'outcome'<>'unknown'),
      'correct',count(*) filter(where evidence->>'outcome'='correct'),'skipped',count(*) filter(where evidence->>'outcome'='unknown'),
      'lateCorrect',count(*) filter(where evidence->>'outcome'='correct' and (evidence->>'timeValid')::boolean
        and (evidence->>'inputMs')::int>(evidence->>'targetMs')::int)) into report
      from public.auto_arithmetic_events where run_id=s.id;
    update public.homework_items set content=jsonb_set(content::jsonb,'{result}',report)::text
      where id=s.homework_item_id and coalesce(content::jsonb#>>'{result,trainingDay}','')<=s.training_day::text;
  end if;
  return true;
end;
$$;
revoke all on function public.student_open_auto_arithmetic_v1(uuid,integer),public.student_checkpoint_auto_arithmetic_v1(uuid,integer,jsonb) from public,anon;
grant execute on function public.student_open_auto_arithmetic_v1(uuid,integer),public.student_checkpoint_auto_arithmetic_v1(uuid,integer,jsonb) to authenticated;
