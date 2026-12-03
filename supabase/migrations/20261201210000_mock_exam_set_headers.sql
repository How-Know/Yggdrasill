-- 모의고사 문제지의 공통 지시문(세트 머리): "[13~14] … 13번과 14번의 두 물음에 답하시오." 와 거기에 딸린 그림.
-- 문항(mock_exam_items)은 번호 하나에 영역 하나라 머리를 둘 자리가 없었다. 머리가 없으면 검수 준비가
-- 머리 크롭(textbook_problem_crops.is_set_header)을 만들지 못해 원본 대조에 머리가 빠지고, 머리 그림을 자를
-- 좌표도 없다(2016 고3 7월 가형·나형 13~14번).

create table if not exists public.mock_exam_set_headers (
  id uuid primary key default gen_random_uuid(),
  academy_id uuid not null,
  exam_id uuid not null references public.mock_exams(id) on delete cascade,
  section text not null,
  paper_id uuid references public.mock_exam_papers(id) on delete set null,
  raw_page integer not null,
  set_from integer not null,
  set_to integer not null,
  region_1k integer[] not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint mock_exam_set_headers_range check (set_from >= 1 and set_to > set_from),
  constraint mock_exam_set_headers_region check (array_length(region_1k, 1) = 4),
  unique (exam_id, section, set_from)
);

do $$
begin
  if exists (select 1 from pg_proc where proname = 'set_updated_at' and pronamespace = 'public'::regnamespace) then
    drop trigger if exists trg_mock_exam_set_headers_updated_at on public.mock_exam_set_headers;
    create trigger trg_mock_exam_set_headers_updated_at
      before update on public.mock_exam_set_headers
      for each row execute function public.set_updated_at();
  end if;
end $$;

-- RLS: academy members, the same as the other mock exam tables.
alter table public.mock_exam_set_headers enable row level security;
drop policy if exists "mock_exam_set_headers select" on public.mock_exam_set_headers;
create policy "mock_exam_set_headers select" on public.mock_exam_set_headers for select
  using (exists (select 1 from public.memberships m where m.user_id = auth.uid() and m.academy_id = mock_exam_set_headers.academy_id));
drop policy if exists "mock_exam_set_headers insert" on public.mock_exam_set_headers;
create policy "mock_exam_set_headers insert" on public.mock_exam_set_headers for insert
  with check (exists (select 1 from public.memberships m where m.user_id = auth.uid() and m.academy_id = mock_exam_set_headers.academy_id));
drop policy if exists "mock_exam_set_headers update" on public.mock_exam_set_headers;
create policy "mock_exam_set_headers update" on public.mock_exam_set_headers for update
  using (exists (select 1 from public.memberships m where m.user_id = auth.uid() and m.academy_id = mock_exam_set_headers.academy_id))
  with check (exists (select 1 from public.memberships m where m.user_id = auth.uid() and m.academy_id = mock_exam_set_headers.academy_id));
drop policy if exists "mock_exam_set_headers delete" on public.mock_exam_set_headers;
create policy "mock_exam_set_headers delete" on public.mock_exam_set_headers for delete
  using (exists (select 1 from public.memberships m where m.user_id = auth.uid() and m.academy_id = mock_exam_set_headers.academy_id));

comment on table public.mock_exam_set_headers is
  '모의고사 문제지의 공통 지시문(세트 머리). set_from~set_to 번 문항이 함께 쓰는 지시문·그림의 쪽과 영역.';
