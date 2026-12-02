-- 10월에 시행한 고3 교육청 수학 문제지의 본문 그림 (읽기 전용).
select
  e.org, e.exam_year, e.school_year, e.exam_month,
  i.section, i.problem_number, i.id as item_id, i.same_as_item_id,
  i.raw_page, i.item_region_1k, p.elective, p.file_name,
  i.pb_question_id, pq.stem, pq.choices,
  pq.meta -> 'figure_assets' as figure_assets,
  pq.meta -> 'figure_layout' as figure_layout
from public.mock_exams e
join public.mock_exam_items i on i.exam_id = e.id
join public.mock_exam_papers p on p.id = i.paper_id
join public.pb_questions pq on pq.id = i.pb_question_id
where e.org = 'edu' and e.grade = 3 and e.exam_month = 10
  and e.exam_year between 2016 and 2026
  and jsonb_typeof(pq.meta -> 'figure_assets') = 'array'
  and jsonb_array_length(pq.meta -> 'figure_assets') > 0
order by e.exam_year, i.section, i.problem_number;
