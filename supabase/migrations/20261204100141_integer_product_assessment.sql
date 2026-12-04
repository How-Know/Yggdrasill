alter table public.product_assessment_runs
  drop constraint product_assessment_runs_operation_check,
  add constraint product_assessment_runs_operation_check
    check (operation in ('mul','div','integerMul','integerDiv'));

create or replace function public.student_save_product_result_v1(p_item uuid, p_run text, p_result jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  academy uuid;
  student uuid;
  plan jsonb;
  op text;
begin
  if auth.uid() is null then raise exception 'student login required'; end if;
  select i.academy_id, i.student_id into strict academy, student from public.student_app_identity() i;
  select h.content::jsonb into strict plan from public.homework_items h
    where h.id = p_item and h.academy_id = academy and h.student_id = student for update;
  op := case plan->>'kind'
    when 'natural_multiplication_assessment_v1' then 'mul'
    when 'natural_division_assessment_v1' then 'div'
    when 'integer_multiplication_assessment_v1' then 'integerMul'
    when 'integer_division_assessment_v1' then 'integerDiv' end;
  if op is null
    or p_run is null or p_run !~ '^[a-f0-9]{32}$'
    or jsonb_typeof(p_result->'reviewItems') is distinct from 'array'
    or jsonb_typeof(p_result->'itemOutcomes') is distinct from 'array'
    or p_result->>'cutoffVersion' is distinct from (case op
      when 'mul' then 'multiplication-v0.1' when 'div' then 'division-v0.1'
      when 'integerMul' then 'integer-multiplication-v0.1' when 'integerDiv' then 'integer-division-v0.1' end) then
    raise exception 'invalid product result';
  end if;
  p_result := p_result || jsonb_build_object('reviewPoints',jsonb_array_length(p_result->'reviewItems'));
  insert into public.product_assessment_runs(homework_item_id,run_key,academy_id,student_id,operation,result)
    values(p_item,p_run,academy,student,op,p_result) on conflict do nothing;
  if found then
    update public.homework_items set content = jsonb_set(plan,'{result}',p_result)::text where id = p_item;
  end if;
end;
$$;
revoke all on function public.student_save_product_result_v1(uuid,text,jsonb) from public, anon;
grant execute on function public.student_save_product_result_v1(uuid,text,jsonb) to authenticated;
