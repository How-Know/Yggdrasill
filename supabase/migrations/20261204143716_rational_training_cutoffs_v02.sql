-- Both released clients and revised rational models can save their original cutoff version.
create or replace function public.student_save_rational_result_v1(p_item uuid, p_run text, p_result jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  academy uuid;
  student uuid;
  plan jsonb;
  op text;
  version_prefix text;
begin
  if auth.uid() is null then raise exception 'student login required'; end if;
  select i.academy_id, i.student_id into strict academy, student from public.student_app_identity() i;
  select h.content::jsonb into strict plan from public.homework_items h
    where h.id = p_item and h.academy_id = academy and h.student_id = student for update;
  op := case plan->>'kind'
    when 'rational_addition_assessment_v1' then 'rationalAdd'
    when 'rational_subtraction_assessment_v1' then 'rationalSub'
    when 'rational_multiplication_assessment_v1' then 'rationalMul'
    when 'rational_division_assessment_v1' then 'rationalDiv' end;
  version_prefix := 'rational-' || split_part(plan->>'kind', '_', 2) || '-v';
  if op is null
    or p_run is null or p_run !~ '^[a-f0-9]{32}$'
    or jsonb_typeof(p_result->'reviewItems') is distinct from 'array'
    or jsonb_typeof(p_result->'itemOutcomes') is distinct from 'array'
    or coalesce(p_result->>'cutoffVersion','') not in (version_prefix || '0.1', version_prefix || '0.2') then
    raise exception 'invalid rational result';
  end if;
  p_result := p_result || jsonb_build_object('reviewPoints',jsonb_array_length(p_result->'reviewItems'));
  insert into public.rational_assessment_runs(homework_item_id,run_key,academy_id,student_id,operation,result)
    values(p_item,p_run,academy,student,op,p_result) on conflict do nothing;
  if found then
    update public.homework_items set content = jsonb_set(plan,'{result}',p_result)::text where id = p_item;
  end if;
end;
$$;
