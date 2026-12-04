-- Store two-term signed subtraction independently of natural-number assessments.
create table public.integer_subtraction_assessment_runs (
  homework_item_id uuid not null references public.homework_items(id) on delete cascade,
  run_key text not null,
  academy_id uuid not null,
  student_id uuid not null references public.students(id) on delete cascade,
  finished_at timestamptz not null default now(),
  result jsonb not null,
  review_points integer generated always as (jsonb_array_length(result->'reviewItems')) stored,
  primary key (homework_item_id, run_key)
);
create index integer_subtraction_runs_student_idx on public.integer_subtraction_assessment_runs
  (student_id, academy_id, finished_at desc, run_key);
alter table public.integer_subtraction_assessment_runs enable row level security;
revoke all on public.integer_subtraction_assessment_runs from public, anon, authenticated;
grant select on public.integer_subtraction_assessment_runs to authenticated;
create policy integer_subtraction_runs_read on public.integer_subtraction_assessment_runs for select to authenticated using (
  exists (select 1 from public.student_app_accounts a where a.user_id = (select auth.uid())
    and a.academy_id = integer_subtraction_assessment_runs.academy_id and a.student_id = integer_subtraction_assessment_runs.student_id)
  or exists (select 1 from public.memberships m where m.user_id = (select auth.uid())
    and m.academy_id = integer_subtraction_assessment_runs.academy_id)
);

create function public.student_save_integer_subtraction_result_v1(p_item uuid, p_run text, p_result jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  academy uuid;
  student uuid;
  plan jsonb;
begin
  if auth.uid() is null then raise exception 'student login required'; end if;
  select i.academy_id, i.student_id into strict academy, student from public.student_app_identity() i;
  select h.content::jsonb into strict plan from public.homework_items h
    where h.id = p_item and h.academy_id = academy and h.student_id = student for update;
  if plan->>'kind' is distinct from 'integer_subtraction_assessment_v1'
    or p_run is null or p_run !~ '^[a-f0-9]{32}$'
    or jsonb_typeof(p_result->'reviewItems') is distinct from 'array'
    or jsonb_typeof(p_result->'itemOutcomes') is distinct from 'array'
    or p_result->>'cutoffVersion' is distinct from 'integer-subtraction-v0.1' then
    raise exception 'invalid integer_subtraction result';
  end if;
  p_result := p_result || jsonb_build_object('reviewPoints',jsonb_array_length(p_result->'reviewItems'));
  insert into public.integer_subtraction_assessment_runs(homework_item_id,run_key,academy_id,student_id,result)
    values(p_item,p_run,academy,student,p_result) on conflict do nothing;
  if found then
    update public.homework_items set content = jsonb_set(plan,'{result}',p_result)::text where id = p_item;
  end if;
end;
$$;
revoke all on function public.student_save_integer_subtraction_result_v1(uuid,text,jsonb) from public, anon;
grant execute on function public.student_save_integer_subtraction_result_v1(uuid,text,jsonb) to authenticated;
