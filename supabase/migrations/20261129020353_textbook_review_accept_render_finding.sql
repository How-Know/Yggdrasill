-- Keep the AI evidence and record the operator's decision for the exact card reviewed.
create or replace function public.textbook_review_accept_render_finding(
  p_crop_id uuid, p_checked_at timestamptz, p_checks jsonb, p_card_signature text, p_field text
) returns void
language plpgsql security definer set search_path = public
as $$
declare
  a public.textbook_problem_analyses%rowtype;
  fields jsonb;
  remaining boolean;
  receipt jsonb;
  workflow record;
begin
  if not coalesce(public.is_superadmin(), false) then
    raise exception 'textbook_review_forbidden';
  end if;
  for workflow in
    select w.confirmed_at, w.pipeline_status
      from public.textbook_subunit_workflows w join public.textbook_problem_crops c
        on (w.academy_id,w.book_id,w.grade_label,w.big_order,w.mid_order) =
           (c.academy_id,c.book_id,c.grade_label,c.big_order,c.mid_order)
     where c.id = p_crop_id
       and (coalesce(w.work_order->'review_sub_keys','[]') = '[]' or w.work_order->'review_sub_keys' ? c.sub_key)
       and case when coalesce(w.work_order->'indexed_sub_keys','[]') ? c.sub_key
                then c.sub_index = coalesce((w.work_order->>'review_sub_index')::int,0)
                else w.work_order->>'raw_page_from' is null or w.work_order->>'raw_page_to' is null
                     or c.raw_page between (w.work_order->>'raw_page_from')::int and (w.work_order->>'raw_page_to')::int end
     for share of w
  loop
    if workflow.confirmed_at is not null or workflow.pipeline_status in ('queued','running') then
      raise exception '확정됐거나 검수 중인 범위입니다.';
    end if;
  end loop;
  select * into strict a from public.textbook_problem_analyses where crop_id = p_crop_id for update;
  if p_checked_at is null or a.render_checked_at is distinct from p_checked_at
      or p_checks is distinct from a.render_checks
      or coalesce(p_card_signature, '') !~ '^[0-9a-f]{64}$'
      or (p_checks ? 'card_signature' and p_checks->>'card_signature' is distinct from p_card_signature)
      or a.quality_status not in ('issue', 'clean') then
    raise exception '카드 또는 검수 결과가 바뀌었습니다. 다시 열어 확인해 주세요.';
  end if;
  if not (p_checks @> '{"checked_problem":true,"checked_answer_solution":true,"original_compared":true}')
      or nullif(p_checks->>'answer_solution_error','') is not null
      or nullif(p_checks->>'issue_title','') is null then
    raise exception '카드와 원본을 먼저 재검수해 주세요.';
  end if;
  if p_field is null or p_field not in ('problem_ok','answer_ok','solution_ok','fidelity_ok',
      'figure_position_ok','solution_figures_ok','solution_figure_position_ok')
      or p_checks->p_field is distinct from 'false'::jsonb then
    raise exception '확인할 렌더 지적이 없습니다.';
  end if;
  if p_checks ? 'owner_review' and p_checks#>>'{owner_review,card_signature}' is distinct from p_card_signature then
    raise exception '카드가 바뀌었습니다. 다시 검수해 주세요.';
  end if;
  fields := coalesce(p_checks#>'{owner_review,fields}', '[]'::jsonb);
  if not fields ? p_field then fields := fields || jsonb_build_array(p_field); end if;
  select exists(select 1 from jsonb_each(p_checks) where value = 'false'::jsonb and
    key in ('problem_ok','answer_ok','solution_ok','fidelity_ok','figure_position_ok',
      'solution_figures_ok','solution_figure_position_ok') and not fields ? key) into remaining;
  receipt := jsonb_build_object('card_signature', p_card_signature, 'fields', fields,
      'reviewed_at', now(), 'reviewed_by', auth.uid());
  update public.textbook_review_findings
     set status = 'resolved', resolution = 'manual_edit', resolved_at = now()
     where not remaining and crop_id = p_crop_id and check_key = 'ai_v2_render_student_view' and status = 'open';
  update public.textbook_problem_analyses
     set render_checks = p_checks || jsonb_build_object('owner_review', receipt),
         quality_status = case when remaining or exists (
           select 1 from public.textbook_review_findings f where f.crop_id = p_crop_id
             and f.axis in ('fidelity','output') and f.status in ('open','held')
             and coalesce(f.proposal->>'target','') <> 'correction_note'
         ) then a.quality_status else 'clean' end,
         updated_at = now()
     where crop_id = p_crop_id;
end;
$$;
revoke all on function public.textbook_review_accept_render_finding(uuid,timestamptz,jsonb,text,text) from public,anon;
grant execute on function public.textbook_review_accept_render_finding(uuid,timestamptz,jsonb,text,text) to authenticated;
