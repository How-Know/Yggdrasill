create or replace function public.student_checkpoint_auto_arithmetic_v1(p_run uuid, p_revision integer, p_change jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  who record;
  s public.auto_arithmetic_runs;
  ev jsonb := nullif(p_change->'event','null'::jsonb);
  active integer := (p_change->>'activeMs')::int;
  item integer;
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
  if active is null or active not between s.active_ms and s.budget_ms or octet_length(p_change::text)>8192 then
    raise exception 'invalid activity clock';
  end if;
  -- The activity delta belongs entirely to the current item. Older clients
  -- sampled the two stopwatches independently when sending heartbeats.
  item := s.item_ms + (active - s.active_ms);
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
