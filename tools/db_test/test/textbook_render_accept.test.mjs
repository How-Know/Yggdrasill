import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';
import { migrationsDir, openAiTestDb } from '../harness.mjs';

test('렌더 지적의 수동 처리와 다른 검수 기록을 독립적으로 저장한다', async () => {
  const t = await openAiTestDb({ files: [] });
  try {
    await t.exec(`
      create table textbook_problem_analyses (crop_id uuid primary key, render_checks jsonb,
        render_checked_at timestamptz, quality_status text, updated_at timestamptz);
      create table textbook_review_findings (crop_id uuid, check_key text, status text,
        resolution text, resolved_at timestamptz, axis text, proposal jsonb);
      create table textbook_subunit_workflows (academy_id uuid, book_id uuid, grade_label text, big_order int,
        mid_order int, work_order jsonb, confirmed_at timestamptz, pipeline_status text);
      create table textbook_problem_crops (id uuid, academy_id uuid, book_id uuid, grade_label text,
        big_order int, mid_order int, sub_key text, sub_index int, raw_page int);
    `);
    await t.exec(readFileSync(join(migrationsDir, '20261129020353_textbook_review_accept_render_finding.sql'), 'utf8'));
    const sql = 'select textbook_review_accept_render_finding($1,$2,$3,$4,$5)';
    const id = 'abc89900-1111-4111-8111-111111111111';
    const at = '2026-11-29T01:34:23.949Z';
    const hash = 'b'.repeat(64);
    const checks = {original_compared:true, checked_problem:true, checked_answer_solution:true,
      solution_ok:false, answer_ok:false, issue_title:'카드 대조'};
    const args = [id, at, checks, hash, 'solution_ok'];
    await t.one("insert into textbook_problem_analyses values ($1,$2,$3,'issue',now())", [id, checks, at]);
    await t.one(`insert into textbook_review_findings(crop_id,check_key,status,axis) values
      ($1,'ai_v2_render_student_view','open','output'), ($1,'ai_solution_logic','open','validity')`, [id]);
    await t.asUser(() => t.rejects(sql, args, /forbidden/));
    await t.asSuperadmin(() => t.one(sql, args));
    const read = () => t.one('select render_checks,quality_status from textbook_problem_analyses where crop_id=$1', [id]);
    const partial = await read();
    assert.equal(partial.quality_status, 'issue');
    assert.deepEqual(partial.render_checks.owner_review.fields, ['solution_ok']);
    await t.asSuperadmin(() => t.rejects(sql, args, /바뀌었습니다/));
    await t.asSuperadmin(() => t.one(sql, [id, at, partial.render_checks, hash, 'answer_ok']));
    const done = await read();
    assert.equal(done.quality_status, 'clean');
    assert.equal(done.render_checks.solution_ok, false);
    assert.equal(done.render_checks.owner_review.card_signature, hash);
    const findings = await t.all('select check_key,status from textbook_review_findings order by check_key');
    assert.deepEqual(findings.map((f) => f.status), ['open','resolved']);
    // An older app already closed the finding but left a failing render on a clean item.
    await t.one('update textbook_problem_analyses set render_checks=$1', [{...checks,answer_ok:true}]);
    await t.asSuperadmin(() => t.one(sql,[id,at,{...checks,answer_ok:true},hash,'solution_ok']));
    assert.equal((await read()).render_checks.owner_review.card_signature, hash);
    await t.one("insert into textbook_problem_crops values ($1,$1,$1,'나형',0,0,'A',0,12)",[id]);
    await t.one("insert into textbook_subunit_workflows values ($1,$1,'나형',0,0,'{}',now(),'done')",[id]);
    await t.asSuperadmin(() => t.rejects(sql,args,/확정됐거나 검수 중/));
  } finally { await t.close(); }
});
