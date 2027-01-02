import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { randomUUID } from 'node:crypto'
import { createRequire } from 'node:module'
import test from 'node:test'
import ts from 'typescript'

const require = createRequire(import.meta.url)
const { PGlite } = require('@electric-sql/pglite')
const migration = readFileSync('supabase/migrations/20261229134623_individual_report_entitlements.sql','utf8')
const entitlement = {}
new Function('exports', ts.transpileModule(readFileSync('src/features/billing/individual-entitlement.ts','utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 }
}).outputText)(entitlement)

test('entitlement summary preserves credits after expiry and maps only the exact database denial', () => {
  const now = new Date('2026-12-29T00:00:00Z')
  assert.equal(entitlement.summarizeIndividualEntitlement(0,null,now).freeReportsRemaining,3)
  assert.equal(entitlement.summarizeIndividualEntitlement(3,null,now).canFinalizeNewReport,false)
  assert.equal(entitlement.summarizeIndividualEntitlement(3,'2026-12-30T00:00:00Z',now).plan,'pro')
  assert.equal(entitlement.summarizeIndividualEntitlement(3,'2026-12-29T00:00:00Z',now).canFinalizeNewReport,false)
  assert.equal(entitlement.summarizeIndividualEntitlement(2,'invalid',now).freeReportsRemaining,1)
  assert.equal(entitlement.getReportLimitMessage({code:'P0001',message:'CRED_FREE_REPORT_LIMIT'}),entitlement.FREE_REPORT_LIMIT_MESSAGE)
  assert.equal(entitlement.getReportLimitMessage({code:'23514',message:'other error'}),'other error')
})

test('Postgres ledger enforces three distinct finalizations atomically, preserves existing plans, and prevents client writes', async () => {
  // Real PostgreSQL engine (WASM) with the minimum schema dependencies.
  // No live Supabase data or credentials; full chain and multi-connection
  // concurrency still need staging validation before rollout.
  const db = new PGlite()
  try {
    await db.exec(`
      create role anon;
      create role authenticated;
      create role service_role bypassrls;
      create schema auth;
      create table auth.users(id uuid primary key);
      create function auth.uid() returns uuid language sql stable as
        $$select nullif(current_setting('test.user_id', true),'')::uuid$$;
      grant usage on schema auth to authenticated;
      create table public.organizations(id uuid primary key);
      create table public.documentation_sessions(
        id uuid primary key, organization_id uuid not null references public.organizations,
        status text default 'capturing', review_status text default 'draft', deleted_at timestamptz
      );
      create table public.ai_report_drafts(
        id uuid primary key, organization_id uuid not null references public.organizations,
        documentation_session_id uuid not null references public.documentation_sessions,
        status text default 'draft'
      );
      create table public.ios_signed_reports(
        id uuid primary key, organization_id uuid not null references public.organizations,
        session_id uuid not null references public.documentation_sessions
      );
      grant select, update, insert on public.documentation_sessions, public.ai_report_drafts to authenticated;
      grant select, insert on public.ios_signed_reports to service_role;
    `)
    await db.exec(migration)
    await db.exec(readFileSync('supabase/migrations/20261230180000_personal_preview.sql','utf8'))
    await db.exec(`
      alter table organizations alter column id set default gen_random_uuid(),
        add name text, add industry text, add plan text, add subscription_status text, add trial_ends_at timestamptz;
      create table profiles(user_id uuid unique,organization_id uuid,full_name text,role text);
      create table company_profiles(organization_id uuid unique,company_name text);
    `)
    await db.exec(readFileSync('supabase/migrations/20270102050100_cred_pro_web.sql','utf8'))
    const enrolled = randomUUID()
    await db.query('insert into auth.users values ($1)',[enrolled])
    await db.exec('set role service_role')
    await db.query("select start_personal_account($1,'Sam')",[enrolled])
    await db.exec('reset role')
    assert.equal((await db.query('select preview from individual_report_accounts where owner_user_id=$1',[enrolled])).rows[0].preview,false)
    await db.query('delete from auth.users where id=$1',[enrolled])
    const previewUser = randomUUID()
    await db.query('insert into auth.users values ($1)', [previewUser])
    const enroll = () => db.query("select start_personal_preview($1,'Alex') as id", [previewUser])
    await db.exec('set role authenticated')
    await assert.rejects(enroll(), /permission denied/)
    await db.exec('set role service_role')
    const previewOrg = (await enroll()).rows[0].id
    assert.equal((await enroll()).rows[0].id, previewOrg)
    await db.exec('reset role')
    for (let i=0; i<4; i++) {
      const report = randomUUID()
      await db.query('insert into documentation_sessions(id,organization_id) values ($1,$2)',[report,previewOrg])
      await db.query('insert into ios_signed_reports values ($1,$2,$3)',[randomUUID(),previewOrg,report])
      await db.query("update documentation_sessions set review_status='ready_for_delivery' where id=$1",[report])
    }
    assert.equal((await db.query('select * from individual_report_completions where owner_user_id=$1',[previewUser])).rows.length,3)
    await db.query('delete from auth.users where id=$1',[previewUser])
    const [owner,other,org,otherOrg,legacyOrg] = Array.from({length:5},()=>randomUUID())
    await db.query('insert into auth.users values ($1),($2)',[owner,other])
    await db.query('insert into organizations values ($1),($2),($3)',[org,otherOrg,legacyOrg])
    await db.query('insert into individual_report_accounts(owner_user_id, organization_id) values ($1,$2),($3,$4)',[owner,org,other,otherOrg])
    const ids = Array.from({length:8},()=>randomUUID())
    for(const id of ids) await db.query('insert into documentation_sessions(id,organization_id) values ($1,$2)',[id,org])
    const count = async kind => Number((await db.query('select count(*) from individual_report_completions where owner_user_id=$1 and kind=$2',[owner,kind])).rows[0].count)
    const approve = id => db.query("update documentation_sessions set review_status='ready_for_delivery' where id=$1",[id])
    const signed = id => db.query('insert into ios_signed_reports values ($1,$2,$3)',[randomUUID(),org,id])
    const draft = id => db.query("insert into ai_report_drafts values ($1,$2,$3,'approved')",[randomUUID(),org,id])
    const fourth = err => err.code === 'P0001' && err.message === 'CRED_FREE_REPORT_LIMIT'
    assert.equal(await count('free'),0,'drafts cost no credits')
    // Verify rollback: approving then rolling back does not consume a credit.
    await db.exec('begin')
    await approve(ids[0])
    await db.exec('rollback')
    assert.equal(await count('free'),0)
    // Test the authenticated path; privileged trigger executes under its
    // owner, despite ordinary callers having no ledger write privilege.
    await db.query("select set_config('test.user_id',$1,false)",[owner])
    await db.exec('set role authenticated')
    await approve(ids[0])
    await db.exec('reset role')
    await signed(ids[0])
    await draft(ids[0])
    assert.equal(await count('free'),1,'same report across all approval paths costs once')
    await draft(ids[1])
    await db.exec('set role service_role')
    await signed(ids[2])
    await db.exec('reset role')
    assert.equal(await count('free'),3)
    await assert.rejects(approve(ids[3]),fourth)
    await assert.rejects(signed(ids[3]),fourth)
    await assert.rejects(draft(ids[3]),fourth)
    const status = (await db.query('select review_status from documentation_sessions where id=$1',[ids[3]])).rows[0].review_status
    assert.equal(status,'draft','rejected report remains a draft')
    assert.equal(Number((await db.query('select count(*) from ios_signed_reports where session_id=$1',[ids[3]])).rows[0].count),0)
    await db.query("update documentation_sessions set review_status='draft' where id=$1",[ids[0]])
    await approve(ids[0])
    await db.query('delete from ai_report_drafts where documentation_session_id=$1',[ids[1]])
    await db.query('delete from documentation_sessions where id=$1',[ids[1]])
    assert.equal(await count('free'),3,'deletion cannot refund credits')
    await assert.rejects(db.query('insert into documentation_sessions(id,organization_id) values ($1,$2)',[ids[1],org]),/CRED_REPORT_ID_ALREADY_USED/)
    await assert.rejects(db.query('update documentation_sessions set id=$1 where id=$2',[randomUUID(),ids[4]]),/CRED_REPORT_ID_IMMUTABLE/)
    await assert.rejects(approve(ids[4]),fourth)
    // Paid period uses separate completion kind. Expiry does not block
    // re-approval of paid reports or replenish credits.
    await db.query("update individual_report_accounts set pro_access_until=now()+interval '1 day' where owner_user_id=$1",[owner])
    await approve(ids[3])
    assert.equal(await count('pro'),1)
    assert.equal(await count('free'),3)
    await db.query("update individual_report_accounts set pro_access_until=now()-interval '1 second' where owner_user_id=$1",[owner])
    await signed(ids[3])
    await assert.rejects(approve(ids[4]),fourth)
    // A separate account gets its own allowance and cannot attach another
    // workspace's session. A legacy workspace bypasses this new model.
    const otherReport = randomUUID(), legacy = randomUUID()
    await db.query('insert into documentation_sessions(id,organization_id) values ($1,$2),($3,$4)',[otherReport,otherOrg,legacy,legacyOrg])
    await approve(otherReport)
    await approve(legacy)
    await assert.rejects(db.query("insert into ai_report_drafts values ($1,$2,$3,'approved')",[randomUUID(),otherOrg,ids[0]]), /CRED_REPORT_SCOPE_INVALID/)
    await db.query("select set_config('test.user_id',$1,false)",[other])
    await db.exec('set role authenticated')
    assert.equal((await db.query('select owner_user_id from individual_report_accounts')).rows[0].owner_user_id,other)
    assert.equal((await db.query('select * from individual_report_completions')).rows.length,1)
    await assert.rejects(db.query('update individual_report_accounts set pro_access_until=now()'),/permission denied/)
    await assert.rejects(db.query('delete from individual_report_completions'),/permission denied/)
    await assert.rejects(db.query("insert into individual_report_completions(owner_user_id,report_id,kind,source) values ($1,$2,'pro','migration')",[other,randomUUID()]),/permission denied/)
    await assert.rejects(db.query("select cred_billing_private.record_completion($1,$2,'web_session')",[otherOrg,otherReport]),/permission denied/)
    await db.exec('reset role')
    await db.exec('set role anon')
    await assert.rejects(db.query('select * from individual_report_accounts'),/permission denied/)
    await db.exec('reset role')
    assert.equal(await count('free'),3)
  } finally {
    await db.close()
  }
})

test('preview and Pro allow a fourth report while free accounts retain a zero balance', () => {
  const now = new Date('2026-12-30T00:00:00Z')
  for (const preview of [true, false]) {
    for (const used of [0,1,2,3]) {
      const usage = entitlement.summarizeIndividualEntitlement(used,null,now,preview)
      assert.equal(usage.freeReportsRemaining,3-used)
      assert.equal(usage.canFinalizeNewReport,preview || used<3)
      assert.equal(usage.preview,preview)
    }
  }
  assert.equal(entitlement.summarizeIndividualEntitlement(3,'2027-01-01T00:00:00Z',now).canFinalizeNewReport,true)
})
