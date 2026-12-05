// Run from the repository root. NODE_PATH may point to a temporary installation
// of @electric-sql/pglite. The only database used by this test lives in memory.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const { createInterface } = require('node:readline');
const { PGlite } = require('@electric-sql/pglite');

async function main() {
  const db = new PGlite();
  const engine = spawn(process.argv[2] || 'dart', [
    '--packages=packages/ygg_arithmetic/.dart_tool/package_config.json',
    'tools/test_auto_arithmetic/replay.dart',
  ], {stdio:['pipe','pipe','inherit']});
  const lines = createInterface({input:engine.stdout});
  async function answer(run, action) {
    const reply = once(lines, 'line');
    engine.stdin.write(JSON.stringify({run,action})+'\n');
    return JSON.parse((await reply)[0]);
  }
  try {
    await db.exec("create role anon; create role authenticated; create table students(id uuid primary key); create table homework_items(id uuid primary key,student_id uuid references students(id) on delete set null, academy_id uuid,content text);");
    await db.exec("create function student_app_identity() returns table(academy_id uuid,student_id uuid) language sql as $$ select current_setting('test.academy')::uuid,current_setting('test.student')::uuid $$");
    await db.exec(fs.readFileSync('supabase/migrations/20261205022454_automatic_arithmetic_training.sql','utf8'));
    const clockMigration = fs.readdirSync('supabase/migrations').find(f=>f.endsWith('_auto_arithmetic_checkpoint_clock.sql'));
    await db.exec(fs.readFileSync('supabase/migrations/'+clockMigration,'utf8'));
    const uuid = n => '00000000-0000-4000-8000-'+String(n).padStart(12,'0');
    const query = async (sql,params=[]) => (await db.query(sql,params)).rows;
    const scalar = async (sql,params) => Object.values((await query(sql,params))[0])[0];
    const login = async n => {
      await query("select set_config('test.student',$1,false),set_config('test.academy',$2,false)",[uuid(n),uuid(99)]);
      await db.exec('set role authenticated');
    };
    const open = async (item,grade=4) => scalar('select student_open_auto_arithmetic_v1($1,$2)',[uuid(item),grade]);
    const save = (r,change) => scalar('select student_checkpoint_auto_arithmetic_v1($1,$2,$3)',[r.id,r.revision,change]);
    const plan={kind:'automatic_arithmetic_assessment_v1',scope:'middle_rational_completed_v1',stop:'time',timeLimitSec:300};
    for(const n of [1,2]){
      await query('insert into students values($1)',[uuid(n)]);
      await query('insert into homework_items values($1,$2,$3,$4)',[uuid(n+10),uuid(n),uuid(99),JSON.stringify(plan)]);
    }
    const firstDays=[];
    for(const [n,mode] of [[1,'sign'],[2,'slow']]){
      await login(n);
      const r=await open(n+10,n);
      assert.equal(r.budget_ms,300000); assert.deepEqual(r.history,[]); assert.deepEqual(r.events,[]);
      const event=await answer(r,mode);
      const elapsed=event.inputMs+800;
      const change={activeMs:elapsed,itemMs:elapsed+1,event};
      assert.equal(await save(r,change),true);
      assert.equal(await save(r,change),true); // lost acknowledgment
      assert.equal(await save(r,{...change,activeMs:elapsed+1}),false);
      const resumed=await open(n+10,4);
      assert.equal(resumed.target_grade,n); assert.equal(resumed.events.length,1);
      assert.equal(resumed.active_ms,elapsed); assert.equal(resumed.item_ms,0);
      const follow=await answer(resumed,'correct');
      assert.equal(follow.intent,n===1?'probe':'fluency');
      assert.equal(follow.op,n===1?'integerAdd':'rationalAdd');
      assert.equal(await save(resumed,{activeMs:300000,itemMs:300000-elapsed}),true);
      assert.equal((await open(n+10)).done,true);
      await assert.rejects(open(n===1?12:11));
      await assert.rejects(query('select * from auto_arithmetic_events'));
      await db.exec('reset role');
      const summary=await scalar("select content::jsonb->'result' from homework_items where id=$1",[uuid(n+10)]);
      assert.equal(summary.answered,1); assert.equal(summary.correct,n===1?0:1);
      assert.equal(summary.lateCorrect,n===1?0:1); assert.equal(summary.status,'completed');
      firstDays.push(r);
    }
    // Shift only the isolated historical fixture one calendar day back.
    await db.exec("update auto_arithmetic_runs set training_day=training_day-1; update auto_arithmetic_events e set evidence=jsonb_set(evidence,'{day}',to_jsonb(r.training_day::text)) from auto_arithmetic_runs r where r.id=e.run_id");
    for(const n of [1,2]){
      await login(n);
      const fresh=await open(n+10,4);
      assert.notEqual(fresh.id,firstDays[n-1].id); assert.equal(fresh.active_ms,0);
      assert.equal(fresh.events.length,0); assert.equal(fresh.history.length,1);
      assert.equal(fresh.history[0].key,firstDays[n-1].id+':0');
      const next=await answer(fresh,'correct');
      assert.equal(next.intent,n===1?'probe':'fluency');
      assert.equal(next.op,n===1?'integerAdd':'rationalAdd');
      assert.equal(next.independent,false);
      await assert.rejects(save(firstDays[n===1?1:0],{activeMs:300000,itemMs:300000}));
      await db.exec('reset role');
      // A teacher may issue a different preset tomorrow. The new assignment
      // carries its own budget but retrieves the same student's observations.
      await query('insert into homework_items values($1,$2,$3,$4)',
        [uuid(n+20),uuid(n),uuid(99),JSON.stringify({...plan,timeLimitSec:600})]);
      await login(n);
      const reassigned=await open(n+20);
      assert.equal(reassigned.budget_ms,600000);
      assert.deepEqual(reassigned.history,fresh.history);
      assert.equal((await answer(reassigned,'correct')).intent,next.intent);
      await db.exec('reset role');
    }
    await query('update homework_items set student_id=null where id=$1',[uuid(11)]);
    assert.equal(await scalar('select count(*)::int from auto_arithmetic_runs where homework_item_id=$1',[uuid(11)]),0);
    assert.equal(await scalar('select count(*)::int from auto_arithmetic_runs where homework_item_id=$1',[uuid(21)]),1);
    assert.equal(await scalar("select content::jsonb ? 'result' from homework_items where id=$1",[uuid(11)]),false);
    await query('delete from students where id=$1',[uuid(1)]);
    assert.equal(await scalar('select count(*)::int from auto_arithmetic_runs where student_id=$1',[uuid(1)]),0);
    console.log('PASS: two assigned students, live engine, daily budgets, independent remediation, exact retries, competing device, ownership, summary, next day, withdrawal');
  } finally {
    engine.stdin.end(); lines.close(); engine.kill(); await db.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
