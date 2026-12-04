import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { PGlite } from '@electric-sql/pglite';

const schema = `
        create role anon; create role authenticated;
        create schema auth;
        create function auth.uid() returns uuid language sql as $$
          select current_setting('test.uid')::uuid $$;
        create table public.students(id uuid primary key);
        create table public.homework_items(id uuid primary key, academy_id uuid, student_id uuid, content text);
        create table public.student_app_accounts(user_id uuid, student_id uuid, academy_id uuid);
        create table public.memberships(user_id uuid, academy_id uuid);
        create function public.student_app_identity() returns table(academy_id uuid,student_id uuid)
          language sql as $$ select academy_id, student_id from public.student_app_accounts where user_id=auth.uid() $$;
        grant usage on schema auth to authenticated;
        grant select on student_app_accounts,memberships to authenticated;
      `;

test('rational skills survive an owned save, retry and per-operation history lookup', async () => {
  const db = new PGlite();
  const student = '00000000-0000-4000-8000-000000000001';
  const other = '00000000-0000-4000-8000-000000000002';
  const academy = '00000000-0000-4000-8000-000000000003';
  try {
    await db.exec(schema);
    await db.exec(readFileSync(new URL('../../../supabase/migrations/20261204102934_rational_assessment_results.sql', import.meta.url),'utf8'));
    await db.exec(readFileSync(new URL('../../../supabase/migrations/20261204143716_rational_training_cutoffs_v02.sql', import.meta.url),'utf8'));
    await db.query('insert into students values ($1),($2)',[student,other]);
    await db.query('insert into student_app_accounts values ($1,$1,$3),($2,$2,$3)',[student,other,academy]);
    const cases = [
      ['addition','rationalAdd','1/2 + 1/3','coprime'],
      ['subtraction','rationalSub','1/2 - 1/3','coprime'],
      ['multiplication','rationalMul','1/2 × 3/5','noCross'],
      ['division','rationalDiv','1/2 ÷ 3/5','reciprocalPlain'],
    ];
    for (const [i,[name,operation,expression,shape]] of cases.entries()) {
      const item = '00000000-0000-4000-8000-00000000001'+i;
      const kind = 'rational_'+name+'_assessment_v1';
      const outcome = {expression,skillId:operation+'.'+shape+'.pos.pos',outcome:'wrong'};
      const substep = {role:'분자 계산',expression:'3+2',operation:'add',skillIds:['addition.basic.no_carry'],regroups:0,direct:false};
      if (name==='addition') outcome.naturalSteps = [substep];
      const payload = {cutoffVersion:'rational-'+name+'-v0.2', rationalCourse:'middle',itemOutcomes:[outcome],reviewItems:[{reason:'wrong'}]};
      const save = (data, key='a') => db.query('select student_save_rational_result_v1($1,$2,$3::jsonb)',[item,key.repeat(32),JSON.stringify(data)]);
      await db.query('insert into homework_items values ($1,$2,$3,$4)',[item,academy,student,JSON.stringify({kind})]);
      await db.exec('set role authenticated');
      await db.query("select set_config('test.uid',$1,false)",[student]);
      await assert.rejects(save({...payload,cutoffVersion:'rational-'+cases[(i+1)%4][0]+'-v0.1'}));
      await assert.rejects(save({...payload,cutoffVersion:null}));
      await assert.rejects(save({...payload,cutoffVersion:'rational-'+name+'-v0.3'}));
      await assert.rejects(save({...payload,cutoffVersion:'rational-'+cases[(i+1)%4][0]+'-v0.2'}));
      await save(payload);
      await save({...payload,reviewItems:[]});
      const rows = (await db.query('select result,review_points from rational_assessment_runs where operation=$1',[operation])).rows;
      assert.deepEqual(rows,[{result:{...payload,reviewPoints:1},review_points:1}]);
      const legacy = {cutoffVersion:'rational-'+name+'-v0.1',reviewItems:[],itemOutcomes:[]};
      await save(legacy,'b');
      assert.equal((await db.query('select result from rational_assessment_runs where homework_item_id=$1 and run_key=$2',[item,'b'.repeat(32)])).rows[0].result.cutoffVersion,legacy.cutoffVersion);
      await db.query("select set_config('test.uid',$1,false)",[other]);
      assert.equal((await db.query('select * from rational_assessment_runs')).rows.length,0);
      await assert.rejects(save(payload));
      await db.exec('reset role');
    }
  } finally { await db.close(); }
});

for (const [operation, stamp, expression] of [
  ['addition','20261204091519','(-7)+3'],
  ['subtraction','20261204094757','3-7'],
]) {
  test(`signed ${operation} saves only an owned signed assignment, once per run`, async () => {
    const db = new PGlite();
    const a = '00000000-0000-4000-8000-000000000001';
    const b = '00000000-0000-4000-8000-000000000002';
    const academy = '00000000-0000-4000-8000-000000000003';
    const signed = '00000000-0000-4000-8000-000000000004';
    const natural = '00000000-0000-4000-8000-000000000005';
    const otherSigned = '00000000-0000-4000-8000-000000000006';
    const other = operation === 'addition' ? 'subtraction' : 'addition';
    try {
      await db.exec(schema);
      await db.exec(readFileSync(new URL(`../../../supabase/migrations/${stamp}_integer_${operation}_assessment_results.sql`, import.meta.url),'utf8'));
      await db.query('insert into students values ($1),($2)', [a,b]);
      await db.query('insert into student_app_accounts values ($1,$1,$3),($2,$2,$3)', [a,b,academy]);
      await db.query('insert into homework_items values ($1,$3,$4,$5),($2,$3,$4,$6)',
        [signed,natural,academy,a,JSON.stringify({kind:`integer_${operation}_assessment_v1`}),'{"kind":"natural_addition_assessment_v4"}']);
      await db.query('insert into homework_items values ($1,$2,$3,$4)',
        [otherSigned,academy,a,JSON.stringify({kind:`integer_${other}_assessment_v1`})]);
      await db.exec('set role authenticated');
      await db.query("select set_config('test.uid',$1,false)",[a]);
      const result = {cutoffVersion:`integer-${operation}-v0.1`,itemOutcomes:[{expression,outcome:'wrong'}],reviewItems:[{reason:'wrong'}]};
      const save = (item, payload) => db.query(`select student_save_integer_${operation}_result_v1($1,$2,$3::jsonb)`, [item,'a'.repeat(32),JSON.stringify(payload)]);
      await save(signed,result);
      await save(signed,{...result,reviewItems:[]});
      assert.deepEqual((await db.query(`select review_points from integer_${operation}_assessment_runs`)).rows,[{review_points:1}]);
      await assert.rejects(save(natural,result));
      await assert.rejects(save(otherSigned,result));
      await assert.rejects(save(signed,{...result,cutoffVersion:`integer-${other}-v0.1`}));
      await assert.rejects(save(signed,{...result,cutoffVersion:'subtraction-v0.1'}));
      await db.query("select set_config('test.uid',$1,false)",[b]);
      assert.equal((await db.query(`select * from integer_${operation}_assessment_runs`)).rows.length,0);
      await assert.rejects(save(signed,result));
      await db.exec('reset role');
      const {rows} = await db.query("select content::jsonb->'result' as result from homework_items where id=$1",[signed]);
      assert.deepEqual(rows[0].result,{...result,reviewPoints:1});
    } finally {
      await db.close();
    }
  });
}

test('natural and signed product results keep their assigned operation across migration and retry', async () => {
  const db = new PGlite();
  const student = '00000000-0000-4000-8000-000000000001';
  const other = '00000000-0000-4000-8000-000000000002';
  const academy = '00000000-0000-4000-8000-000000000003';
  const migrations = file => readFileSync(new URL('../../../supabase/migrations/' + file, import.meta.url),'utf8');
  const identity = id => db.query("select set_config('test.uid',$1,false)",[id]);
  const save = (id,data) => db.query('select student_save_product_result_v1($1,$2,$3::jsonb)',[id,'a'.repeat(32),JSON.stringify(data)]);
  try {
    await db.exec(schema);
    await db.exec(migrations('20261130170000_product_assessment_results.sql'));
    await db.query('insert into students values ($1),($2)',[student,other]);
    await db.query('insert into student_app_accounts values ($1,$1,$3),($2,$2,$3)',[student,other,academy]);
    const cases = [
      ['mul','natural_multiplication_assessment_v1','multiplication-v0.1','3×4'],
      ['div','natural_division_assessment_v1','division-v0.1','12÷4'],
      ['integerMul','integer_multiplication_assessment_v1','integer-multiplication-v0.1','(-3)×4'],
      ['integerDiv','integer_division_assessment_v1','integer-division-v0.1','12÷(-4)'],
    ];
    for (const [i,[op,kind,cutoffVersion,expression]] of cases.entries()) {
      if (i === 1) await db.exec(migrations('20261204100141_integer_product_assessment.sql'));
      const item = '00000000-0000-4000-8000-00000000001'+i;
      const payload = {cutoffVersion,itemOutcomes:[{expression,outcome:'wrong'}],reviewItems:[{reason:'wrong'}]};
      await db.query('insert into homework_items values ($1,$2,$3,$4)',[item,academy,student,JSON.stringify({kind})]);
      await db.exec('set role authenticated');
      await identity(student);
      await assert.rejects(save(item,{...payload,cutoffVersion:cases[(i+1)%4][2]}));
      await save(item,payload);
      await save(item,{...payload,reviewItems:[]});
      const result=await db.query('select operation,review_points from product_assessment_runs where homework_item_id=$1',[item]);
      assert.deepEqual(result.rows,[{operation:op,review_points:1}]);
      await identity(other);
      assert.equal((await db.query('select * from product_assessment_runs')).rows.length,0);
      await assert.rejects(save(item,payload));
      await db.exec('reset role');
      assert.deepEqual((await db.query("select content::jsonb->'result' as data from homework_items where id=$1",[item])).rows[0].data,{...payload,reviewPoints:1});
    }
    assert.deepEqual((await db.query('select operation from product_assessment_runs order by homework_item_id')).rows.map(r=>r.operation),cases.map(row=>row[0]));
  } finally { await db.close(); }
});
