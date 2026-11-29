-- 2016–2020 고3 가형·나형 프리셋에 원본과 같은 12쪽 단 배치와 라벨을 넣는다.
-- 5지선다형은 1쪽 왼쪽 단, 단답형은 9쪽 오른쪽 단, 확인 사항은 12쪽 오른쪽 단 하단.

update public.pb_export_presets
set
  render_config = render_config || jsonb_build_object(
    'pageColumnQuestionCounts',
    '[
      {"pageIndex":1,"left":2,"right":2},
      {"pageIndex":2,"left":2,"right":1},
      {"pageIndex":3,"left":2,"right":1},
      {"pageIndex":4,"left":1,"right":1},
      {"pageIndex":5,"left":1,"right":1},
      {"pageIndex":6,"left":1,"right":1},
      {"pageIndex":7,"left":1,"right":1},
      {"pageIndex":8,"left":1,"right":1},
      {"pageIndex":9,"left":1,"right":2},
      {"pageIndex":10,"left":2,"right":1},
      {"pageIndex":11,"left":1,"right":1},
      {"pageIndex":12,"left":1,"right":1}
    ]'::jsonb,
    'columnLabelAnchors',
    '[
      {"page":1,"columnIndex":0,"rowIndex":0,"label":"5지선다형","source":"auto","topPt":16,"paddingTopPt":27},
      {"page":9,"columnIndex":1,"rowIndex":0,"label":"단답형","source":"auto","topPt":9.2,"paddingTopPt":35.8},
      {"page":12,"columnIndex":1,"rowIndex":99,"label":"확인 사항","source":"auto","topPt":0,"paddingTopPt":0}
    ]'::jsonb
  ),
  updated_at = now()
where preset_kind = 'settings'
  and render_config->>'mockExamLinkKey' ~
    '^H3\|20(16|17|18|19|20)\|[0-9]{1,2}\|(edu|kice|csat)\|(ga|na)$';
