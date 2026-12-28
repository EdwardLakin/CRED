import assert from 'node:assert/strict'
import test from 'node:test'
import { readFileSync } from 'node:fs'
import { createHash, randomUUID } from 'node:crypto'
import { createRequire } from 'node:module'
import ts from 'typescript'

const require = createRequire(import.meta.url)
const source = readFileSync('app/api/ios/v1/sync/route.ts', 'utf8')
const compiled = ts.transpileModule(source, {compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}}).outputText
const userID = randomUUID(), organizationID = randomUUID(), owner = randomUUID()
const identity = {userID, organizationID}
function fixture() {
  const tables = {documentation_sessions:[], documentation_items:[], capture_items:[]}
  const objects = new Map()
  const usage = []
  let allow = true
  const profile = {user_id:userID,organization_id:organizationID,id:owner,role:'inspector',organization:{name:'Demo'}}
  const db = {
    from(name) {
      const table = tables[name]
      let rows = [...table], patch
      return {
        select(){return this},
        eq(k,v){rows=rows.filter(r=>r[k]===v);return this},
        match(scope){for(const [k,v] of Object.entries(scope)) this.eq(k,v);return this},
        is(k){rows=rows.filter(r=>r[k]==null);return this},
        order(k){rows.sort((a,b)=>a[k]-b[k]);return this},
        limit(n){return {data:rows.slice(0,n)}},
        update(change){patch=change;return this},
        maybeSingle(){if(patch && rows[0]) Object.assign(rows[0],patch);return {data:rows[0]??null}},
        async insert(input){
          const batch=[input].flat()
          if(batch.some(r=>table.some(prev=>prev.id===r.id))) return {error:{code:'23505'}}
          for(const row of batch) table.push({include_in_report:true,review_status:name==='documentation_sessions'?'draft':'unreviewed',updated_at:'v1',...row})
          return {error:null}
        },
      }
    },
    storage:{from(){return {
      async info(path){return {data:objects.has(path)?{size:objects.get(path).length,contentType:'image/jpeg'}:null}},
      async createSignedUploadUrl(path){return {data:{signedUrl:path}}},
      async download(path){return {data:new Blob([objects.get(path)])}},
    }}},
  }
  const mocks = {
    '@/features/auth/server':{getCurrentProfile:async()=>profile},
    '@/features/billing':{requireActiveBillingAccess:()=>({ok:allow})},
    '@/features/capture/actions':{validateCaptureBillingAccess:async()=>({ok:allow})},
    '@/features/usage':{recordUsageEvent:async event=>usage.push(event)},
    '@/features/reports/approval-state':{revalidateReportWorkflow(){},invalidateReportApprovalForSessionId:async()=>null},
    '@/lib/supabase/server':{createClient:async()=>db},
  }
  const route={}
  new Function('require','exports',compiled)(name=>mocks[name]??require(name),route)
  const session = randomUUID()
  const call = async (op, args={}, headers={}) => {
    const request = new Request('https://cred.example/api/ios/v1/sync',{method:'POST',
      headers:{'x-cred-ios':'1',...headers},body:JSON.stringify({...identity,op,session,...args})})
    const response = await route.POST(request)
    return {status:response.status,...await response.json()}
  }
  const open = () => call('open',{title:'Rental inspection',date:Date.now()})
  return {open,call,objects,tables,usage,profile,deny:()=>{allow=false}}
}
function finding() {
  return {id:randomUUID(),name:'Tile',note:'Cracked',photos:[],severity:'high',voice:true,at:Date.now(),form:false}
}

test('native sync rejects wrong identity, web origin, reviewer and inactive plan',async()=>{
  const f=fixture()
  assert.equal((await f.call('list',{organizationID:randomUUID()})).status,403)
  assert.equal((await f.call('list',{userID:randomUUID()})).status,403)
  assert.equal((await f.call('identity',{}, {origin:'https://cred.example'})).status,403)
  f.profile.role='reviewer'
  assert.equal((await f.open()).status,403)
  f.profile.role='owner'
  f.deny()
  assert.equal((await f.open()).status,403)
  assert.equal(f.tables.documentation_sessions.length,0)
})

test('native session and note retry never duplicates evidence, stale changes and locked records fail',async()=>{
  const f=fixture(), value=finding()
  assert.equal((await f.open()).status,200)
  assert.equal((await f.open()).status,200)
  assert.equal(f.tables.documentation_sessions.length,1)
  assert.equal((await f.call('put',{value})).status,200)
  assert.equal((await f.call('put',{value})).status,409)
  assert.equal(f.tables.capture_items.length,1)
  const remote=(await f.call('read')).items[0]
  assert.equal(remote.note,value.note)
  assert.equal(remote.severity,'high')
  value.note='Updated'
  assert.equal((await f.call('put',{value,version:'stale'})).status,409)
  assert.equal((await f.call('put',{value,version:remote.version})).status,200)
  assert.equal((await f.call('read')).items[0].note,'Updated')
  f.tables.documentation_sessions[0].review_status='ready_for_delivery'
  assert.equal((await f.call('put',{value:finding()})).status,409)
  f.tables.documentation_sessions[0].created_by=randomUUID()
  assert.equal((await f.call('read')).status,409)
})

test('grouped native attachments require correct bytes and retain one note in order',async()=>{
  const f=fixture(), value=finding()
  await f.open()
  const files=[]
  for(let i=0;i<3;i++){
    const bytes=Buffer.from([255,216,i,255,217])
    const file={id:randomUUID(),size:bytes.length,digest:createHash('sha256').update(bytes).digest('hex')}
    const ticket=await f.call('upload',{file})
    assert.match(ticket.url,new RegExp('^organizations/'+organizationID+'/sessions/'))
    f.objects.set(ticket.url,bytes)
    assert.equal((await f.call('upload',{file})).exists,true)
    files.push(file)
    value.photos.push(file.id)
  }
  const key=[...f.objects.keys()][1]
  const original=f.objects.get(key)
  f.objects.set(key,Buffer.from([255,216,42,255,217]))
  assert.equal((await f.call('put',{value,files})).status,409)
  assert.equal(f.tables.capture_items.length,0)
  f.objects.set(key,original)
  assert.equal((await f.call('put',{value,files})).status,200)
  const synced=await f.call('read')
  assert.equal(synced.items.length,1)
  assert.deepEqual(synced.items[0].photos,value.photos)
  assert.deepEqual(f.tables.capture_items.map(r=>r.technician_note),['Cracked',null,null])
  assert.equal(f.usage.at(-1).quantity,15)
  assert.equal((await f.call('put',{value,files})).status,409)
  assert.equal(f.tables.capture_items.length,3)
})
