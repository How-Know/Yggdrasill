// Exercise the installed checkpoint, assignment and teacher-check paths on an isolated Postgres.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {PGlite} = require('@electric-sql/pglite');
const {randomUUID} = require('node:crypto');
async function main() {
  const db = new PGlite();
  const rows = async (q,p=[]) => (await db.query(q,p)).rows;
  const one = async (q,p=[]) => Object.values((await rows(q,p))[0])[0];
  try {
    await db.exec(`
      create role anon; create role authenticated;
      create table academies(id uuid primary key);
      create table students(id uuid primary key);
      create table homework_items(id uuid primary key default gen_random_uuid(), academy_id uuid,student_id uuid,title text,
        content text,flow_id uuid,type text,count int,pb_preset_id uuid,status int,phase int,learning_track_code text default 'EL',
        color int,body text,accumulated_ms bigint,check_count int,first_started_at timestamptz,submitted_at timestamptz,
        completed_at timestamptz,created_at timestamptz default now());
      create table homework_groups(id uuid primary key default gen_random_uuid(),academy_id uuid,student_id uuid,title text,flow_id uuid,learning_track_code text);
      create table homework_group_items(academy_id uuid,student_id uuid,group_id uuid,homework_item_id uuid);
      create table homework_assignments(academy_id uuid,student_id uuid,homework_item_id uuid,group_id uuid,group_title_snapshot text,
        assigned_at timestamptz,due_date date,due_at timestamptz,original_due_at timestamptz,status text,learning_track_code_snapshot text,live_release_id uuid,release_export_job_id uuid);
      create table homework_assignment_checks(academy_id uuid,student_id uuid,homework_item_id uuid,outcome text,checked_at timestamptz);
      create table pb_documents(id uuid primary key,academy_id uuid,source_filename text,source_storage_bucket text,source_storage_path text,status text,curriculum_code text,source_type_code text,material_name text,meta jsonb);
      create table pb_questions(id uuid primary key,question_uid uuid,academy_id uuid,document_id uuid,source_page int,source_order int,question_number text,question_type text,stem text,subjective_answer text,allow_subjective boolean,is_published boolean,is_checked boolean,curriculum_code text,source_type_code text,material_name text);
      create table pb_export_presets(id uuid primary key default gen_random_uuid(),academy_id uuid,source_document_id uuid,document_id uuid,display_name text,preset_kind text,render_config jsonb,source_document_ids uuid[],selected_question_uids uuid[],selected_question_ids uuid[],question_mode_by_question_uid jsonb,question_mode_by_question_id jsonb);
      create function student_app_identity() returns table(academy_id uuid,student_id uuid) language sql as $$ select current_setting('test.academy')::uuid,current_setting('test.student')::uuid $$;
      create function _homework_session_plan_next_attendance_at(uuid,uuid,timestamptz) returns timestamptz language sql as $$ select $3+interval '1 day' $$;
    `);
    for(const file of fs.readdirSync('supabase/migrations').filter(f=> /_(automatic_arithmetic_training|auto_arithmetic_checkpoint_clock|auto_arithmetic_followup)\.sql$/.test(f)).sort()){
      await db.exec(fs.readFileSync(path.join('supabase/migrations',file),'utf8'));
    }
    const academy=randomUUID(),student=randomUUID(),other=randomUUID(),item=randomUUID(),fixed=randomUUID();
    await rows('insert into academies values($1)',[academy]);
    await rows('insert into students values($1),($2)',[student,other]);
    await rows('insert into homework_items(id,student_id,academy_id,content) values($1,$2,$3,$4),($5,$2,$3,$6)',[item,student,academy,
      JSON.stringify({kind:'automatic_arithmetic_assessment_v1',scope:'middle_rational_completed_v1',timeLimitSec:180}),fixed,JSON.stringify({kind:'natural_addition_assessment_v4',mode:'adaptive'})]);
    const login = async s => {await db.exec('reset role');await rows("select set_config('test.academy',$1,false),set_config('test.student',$2,false)",[academy,s]);await db.exec('set role authenticated')};
    await login(student);
    const run=await one('select student_open_auto_arithmetic_v2($1,4)',[item]);
    const runKey=randomUUID().replaceAll('-','');
    const event={typeKey:'add:1x1:addition:false',expression:'2+3',op:'add',outcome:'wrong',independent:true,inputMs:1000,targetMs:2000,timeValid:true};
    const bank = e => {
      const pairs = [e.expression];
      for (let a = 1; a <= 8; a++) for (let b = 1; a + b <= 9; b++) {
        if (!pairs.includes(a+'+'+b)) pairs.push(a+'+'+b);
      }
      return pairs.slice(0,25).map(expr => ({expr,answer:String(expr.split('+').reduce((sum,n)=>sum+Number(n),0))}));
    };
    const ev={...event,key:run.id+':0',version:'common-12-v1',domain:'common',day:run.training_day,targetGrade:4,root:'add',intent:'diagnose',commonMs:2000};
    const packet={activeMs:1100,itemMs:1100,event:ev,bank:bank(ev)};
    const checkpoint=()=>one('select student_checkpoint_auto_arithmetic_v2($1,0,$2)',[run.id,packet]);
    assert.equal((await checkpoint()).total,3);assert.equal((await checkpoint()).total,3);
    const fixedSubmit=(step,e)=>one('select student_fixed_arithmetic_followup_v1($1,$2,$3,$4,$5)',[fixed,runKey,step,e,JSON.stringify(bank(e))]);
    const state=()=>one('select student_fixed_arithmetic_followup_v1($1,$2)',[fixed,runKey]);
    assert.equal((await fixedSubmit(1,{...event,expression:'3+4'})).total,3);
    assert.equal((await fixedSubmit(1,{...event,expression:'3+4'})).total,3);
    await login(other);await assert.rejects(state);await assert.rejects(checkpoint);
    await db.exec('reset role');
    assert.equal(await one("select arithmetic_followup_stem($1)",["(-2 1/3) × 0.1(6)"]),String.raw`$(-2 \frac{1}{3}) \times  0.1\overline{6}=$`);
    const checkPaper=async()=>{
      await db.exec('reset role');
      await db.exec("insert into homework_assignment_checks select academy_id,student_id,homework_item_id,'graded',now()-interval '2 days' from homework_assignments a where not exists (select 1 from homework_assignment_checks c where c.homework_item_id=a.homework_item_id)");
      await login(student);return (await state()).reviews[0];
    };
    for(const [step,target] of [[2,10],[3,25]]){
      const due=await checkPaper();assert.ok(due);
      const receipt=await fixedSubmit(step,{...event,reviewId:due.id,reviewStage:due.stage});
      assert.equal(receipt.total, target===10?13:38);
    }
    let due=await checkPaper();
    for(const [step,interval] of [[4,5],[5,14],[6,0]]){
      assert.ok(due);
      const good={...event,outcome:'correct',reviewId:due.id,reviewStage:due.stage};
      assert.equal((await fixedSubmit(step,good)).reviews.length,0);
      await db.exec('reset role');
      const gap=await one('select next_due-(now() at time zone \'Asia/Seoul\')::date from arithmetic_followup_cases where id=$1',[due.id]);
      assert.equal(gap,interval||null);
      if(interval) await rows('update arithmetic_followup_cases set next_due=current_date-1 where id=$1',[due.id]);
      await login(student);due=(await state()).reviews[0];
    }
    const slow={...event,typeKey:'add:1x1:addition:true',expression:'8+5',outcome:'correct',inputMs:4000};
    assert.equal((await fixedSubmit(7,slow)).total,41);
    await db.exec('reset role');
    const papers=await rows('select h.count as n,p.render_config as cfg,p.selected_question_ids as ids from homework_items h join pb_export_presets p on p.id=h.pb_preset_id order by n');
    assert.deepEqual(papers.map(p=>p.n),[3,6,10,25]);
    for(const p of papers){assert.equal(p.cfg.templateProfile,'assignment');assert.equal(p.cfg.maxQuestionsPerPage,99);assert.equal(p.ids.length,p.n);}
    if(process.argv[2]) {
      const sheet=papers.at(-1);
      const questions=await rows('select q.* from unnest($1::uuid[]) with ordinality sel(id,n) join pb_questions q on q.id=sel.id order by sel.n',[sheet.ids]);
      fs.writeFileSync(process.argv[2],JSON.stringify({questions,config:sheet.cfg}));
    }
    const fixedRational = randomUUID();
    const fixedPlan = {kind:'rational_addition_assessment_v1',mode:'fixed',items:[{expr:'(-1/3)+1/3'}]};
    await rows('insert into homework_items(id,student_id,academy_id,content) values($1,$2,$3,$4)',[fixedRational,student,academy,JSON.stringify(fixedPlan)]);
    await login(student);
    const exact = {...event,op:'rationalAdd',typeKey:'rationalAdd:signed',expression:'(-1/3) + 1/3',presented:fixedPlan.items[0].expr};
    const fractions = Array.from({length:25},(_,i)=>({expr:i ? '(-1/'+(i+3)+') + 1/'+(i+3) : exact.expression,answer:'0'}));
    const submitExact = e => one('select student_fixed_arithmetic_followup_v1($1,$2,$3,$4,$5)',[fixedRational,runKey,1,e,JSON.stringify(fractions)]);
    assert.equal((await submitExact(exact)).total,3);
    await assert.rejects(()=>submitExact({...exact,presented:'2+9'}));
    // Check only the speed paper here. The separate rational assignment has its own review queue.
    await db.exec('reset role');
    await rows("insert into homework_assignment_checks select a.academy_id,a.student_id,a.homework_item_id,'graded',now()-interval '2 days' from homework_assignments a join arithmetic_followup_papers p on p.item_id=a.homework_item_id join arithmetic_followup_cases f on f.id=p.case_id where f.purpose='pace'");
    await login(student);
    const paceReview=(await state()).reviews.find(r=>r.typeKey===slow.typeKey);
    assert.equal(paceReview.typeKey,slow.typeKey);
    const lateAgain=await fixedSubmit(8,{...slow,reviewId:paceReview.id,reviewStage:paceReview.stage});
    assert.equal(lateAgain.total,44);
    assert.deepEqual(lateAgain.reviews,[]);
    console.log('PASS: automatic and fixed, duplicate retry, ownership, 3/6/10/25, checked +2/+5/+14, timed speed review, print preset order');
  }finally{await db.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1});
