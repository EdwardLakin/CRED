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
  const tables = {inspection_assets:[],ios_signed_reports:[],documentation_sessions:[], documentation_items:[], capture_items:[]}
  const objects = new Map()
  const usage = []
  let allow = true, limit = false
  const profile = {user_id:userID,organization_id:organizationID,id:owner,role:'inspector',organization:{name:'Demo'}}
  const db = {
    from(name) {
      const table = tables[name]
      let rows = [...table], patch
      return {
        select(columns){
          if(columns?.includes('documentation_items!')) rows=rows.map(row=>({...row,
            documentation_items:tables.documentation_items.filter(i=>i.documentation_session_id===row.id),
            capture_items:tables.capture_items.filter(i=>i.documentation_session_id===row.id)}))
          return this
        },
        eq(k,v){rows=rows.filter(r=>r[k]===v);return this},
        in(k,values){rows=rows.filter(r=>values.includes(r[k]));return this},
        match(scope){for(const [k,v] of Object.entries(scope)) this.eq(k,v);return this},
        not(k,op,v){assert.equal(op,'is');assert.equal(v,null);rows=rows.filter(r=>r[k]!=null);return this},
        is(k){rows=rows.filter(r=>r[k]==null);return this},
        order(k){rows.sort((a,b)=>a[k]-b[k]);return this},
        or(){rows=rows.filter(r=>r.status==='finalized'||r.review_status==='ready_for_delivery');return this},
        range(a,b){return {data:rows.slice(a,b+1)}},
        limit(n){rows=rows.slice(0,n);return {data:rows,maybeSingle:()=>({data:rows.at(-1)??null})}},
        update(change){patch=change;return this},
        maybeSingle(){if(patch && rows[0]) Object.assign(rows[0],patch);return {data:rows[0]??null}},
        insert(input){
          if(name==='inspection_assets'){
            table.push(input); rows=[input];return this
          }
          const batch=[input].flat()
          if (name === "ios_signed_reports" && limit) return {error:{code:"P0001",message:"CRED_FREE_REPORT_LIMIT"}}
          if(batch.some(r=>table.some(prev=>prev.id===r.id))) return {error:{code:'23505'}}
          for(const row of batch) table.push({include_in_report:true,review_status:name==='documentation_sessions'?'draft':'unreviewed',updated_at:'v1',...row})
          return {error:null}
        },
      }
    },
    storage:{from(){return {
      async info(path){return {data:objects.has(path)?{size:objects.get(path).length,contentType:path.endsWith('.mp4')?'video/mp4':path.endsWith('.pdf')?'application/pdf':path.endsWith('.png')?'image/png':'image/jpeg'}:null}},
      async createSignedUrls(paths){return {data:paths.map(path=>({path,signedUrl:path}))}},
      async createSignedUrl(path){return {data:{signedUrl:path}}},
      async createSignedUploadUrl(path){return {data:{signedUrl:path}}},
      async download(path){return {data:new Blob([objects.get(path)])}},
    }}},
  }
  const mocks = {
    '@/features/auth/server':{getCurrentProfile:async()=>profile},
    '@/features/billing':{requireActiveBillingAccess:()=>({ok:allow,access:{plan:"team"}})},
    '@/features/capture/actions':{validateCaptureBillingAccess:async()=>({ok:allow})},
    '@/features/usage':{requireUsageAllowance:async()=>({ok:allow}),recordUsageEvent:async event=>usage.push(event)},
    '@/features/reports/approval-state':{revalidateReportWorkflow(){},invalidateReportApprovalForSessionId:async()=>null},
    '@/lib/supabase/server':{createClient:async()=>db},
  }
  mocks['@/lib/supabase/admin']={createAdminClient:()=>db}
  const entitlement = {}
  new Function('require','exports',ts.transpileModule(readFileSync('src/features/billing/individual-entitlement.ts','utf8'),
    {compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}}).outputText)(require,entitlement)
  mocks['@/features/billing/individual-entitlement']=entitlement
  for(const part of ['receipt','signed','movie']){
    const mod={}
    const js=ts.transpileModule(readFileSync('src/features/ios/'+part+'.ts','utf8'),
        {compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}}).outputText
    new Function('require','exports',js)(name=>mocks[name]??require(name),mod)
    mocks['@/features/ios/'+part]=mod
    mocks['./'+part]=mod
  }
  const route={}
  new Function('require','exports',compiled)(name=>mocks[name]??require(name),route)
  const session = randomUUID()
  const call = async (op, args={}, headers={}) => {
    const request = new Request('https://cred.example/api/ios/v1/sync',{method:'POST',
      headers:{'x-cred-ios':'1',...headers},body:JSON.stringify({...identity,supportsVideo:true,op,session,...args})})
    const response = await route.POST(request)
    return {status:response.status,...await response.json()}
  }
  const open = () => call('open',{title:'Rental inspection',date:Date.now()})
  const assets=async(op,args={},origin)=>{
    const mod={}
    const code=ts.transpileModule(readFileSync('app/api/inspection-assets/route.ts','utf8'),
      {compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS,esModuleInterop:true}}).outputText
    new Function('require','exports',code)(name=>mocks[name]??require(name),mod)
    const response=await mod.POST(new Request('https://cred.example/api/inspection-assets',{method:'POST',
      headers:{'content-type':'application/json',...(origin?{origin}:{'x-cred-ios':'1'})},
      body:JSON.stringify({...identity,session,op,...args})}))
    return {status:response.status,...await response.json()}
  }
  const watch = async body => {
    const mod={}
    const js=ts.transpileModule(readFileSync('app/api/watch/route.ts','utf8'),
      {compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}}).outputText
    new Function('require','exports',js)(name=>mocks[name]??require(name),mod)
    return mod.POST(new Request('https://cred.example/api/watch',{method:'POST',body:JSON.stringify(body)}))
  }
  return {watch,assets,open,call,objects,tables,usage,profile,deny:()=>{allow=false},limit:()=>{limit=true},unlimit:()=>{limit=false}}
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
  const [legacy,marked,excluded]=f.tables.capture_items
  f.tables.documentation_sessions[0].status='finalized'
  legacy.type='photo'
  legacy.file_size_bytes=null
  legacy.mime_type=null
  legacy.content_hash_sha256=null
  excluded.include_in_report=false
  marked.thumbnail_path=marked.storage_path.replace(/ios-[^/]+$/, 'markup-'+marked.id+'-overlay.jpg')
  const rendered=Buffer.from([255,216,42,1,255,217])
  f.objects.set(marked.thumbnail_path,rendered)
  assert.deepEqual((await f.call('revision')).items[0].photos,[legacy.id,marked.id])
  assert.equal((await f.call('download',{photo:legacy.id})).size,5)
  const ticket=await f.call('download',{photo:marked.id})
  assert.equal(ticket.url,marked.thumbnail_path)
  assert.equal(ticket.size,rendered.length)
  assert.equal(ticket.digest,createHash('sha256').update(rendered).digest('hex'))
  assert.equal((await f.call('download',{photo:excluded.id})).status,409)
})

test('signed report verifies both uploads, is retry-safe and goes stale on edit',async()=>{
  const f=fixture(), value=finding()
  await f.open()
  assert.equal((await f.call('put',{value})).status,200)
  const snapshot=await f.call('read')
  const pdf=Buffer.from('%PDF-1.7\nexample\n%%EOF')
  const ink=Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),Buffer.alloc(150)])
  const hash=b=>createHash('sha256').update(b).digest('hex')
  const approval={id:randomUUID(),revision:snapshot.revision,signer:'Alex',signedAt:Date.now(),
    pdfSize:pdf.length,pdfHash:hash(pdf),inkSize:ink.length,inkHash:hash(ink)}
  const ticket=await f.call('prepare',{approval})
  assert.equal(ticket.status,200)
  f.objects.set(ticket.pdf,pdf)
  assert.equal((await f.call('approve',{approval})).status,409)
  f.objects.set(ticket.ink,Buffer.alloc(ink.length))
  assert.equal((await f.call('approve',{approval})).status,409)
  f.objects.set(ticket.ink,ink)
  f.limit()
  const blocked=await f.call('approve',{approval})
  assert.equal(blocked.status,402)
  assert.equal(blocked.code,'free_report_limit')
  assert.match(blocked.error,/three free reports/)
  assert.equal(f.tables.ios_signed_reports.length,0)
  assert.equal(f.tables.capture_items.length,1)
  f.unlimit()
  assert.deepEqual((await f.call('approve',{approval})).approval,approval)
  assert.deepEqual((await f.call('approve',{approval})).approval,approval)
  assert.equal(f.tables.ios_signed_reports.length,1)
  assert.equal((await f.call('list')).sessions[0].signed,true)
  assert.equal(f.tables.documentation_sessions[0].review_status,'draft')
  assert.equal((await f.call('retrieve',{approval})).pdf,ticket.pdf)
  assert.equal((await f.call('prepare',{approval:{...approval,id:randomUUID()}})).status,409)
  assert.equal((await f.call('retrieve',{approval,organizationID:randomUUID()})).status,403)
  f.tables.capture_items[0].technician_note='Changed'
  assert.equal((await f.call('read')).approval,null)
  assert.equal((await f.call('list')).sessions[0].signed,undefined)
  assert.equal((await f.call('retrieve',{approval})).status,409)
  assert.equal((await f.call('approve',{approval})).status,409)
})

test('approved evidence is readable for revision but the original stays locked', async()=>{
  const f=fixture(), value=finding()
  await f.open()
  await f.call('put',{value})
  assert.equal((await f.call('revision')).status,409)
  f.tables.documentation_sessions[0].status='finalized'
  assert.equal((await f.call('revision')).items[0].note,value.note)
  assert.equal((await f.call('put',{value})).status,409)
  assert.equal((await f.call('download')).status,409)
  assert.equal((await f.call('revision',{userID:randomUUID()})).status,403)
})

test('deletion is scoped, version checked, soft and retryable', async()=>{
  const f=fixture()
  await f.open()
  const row=f.tables.documentation_sessions[0]
  assert.equal((await f.call('delete',{organizationID:randomUUID()})).status,403)
  assert.equal((await f.call('delete',{version:'old'})).status,409)
  row.created_by=randomUUID()
  await f.call('delete')
  assert.ok(!row.deleted_at)
  row.created_by=owner
  row.status='capturing'
  const before=(await f.call('list')).sessions[0].version
  await f.call('put',{value:finding()})
  assert.equal((await f.call('delete',{version:before})).status,409)
  const after=(await f.call('list')).sessions[0].version
  f.tables.capture_items[0].updated_at='v2'
  assert.equal((await f.call('delete',{version:after})).status,409)
  assert.equal((await f.call('delete')).status,409)
  const version=(await f.call('list')).sessions[0].version
  assert.equal((await f.call('delete',{version})).deleted,true)
  assert.ok(row.deleted_at)
  assert.equal((await f.call('delete')).deleted,true)
  assert.equal((await f.call('read')).status,409)
})

test('approved index includes older offline reports beyond the first page',async()=>{
  const f=fixture()
  await f.open()
  const row=f.tables.documentation_sessions[0]
  row.status='finalized'
  for(let i=0;i<106;i++) f.tables.documentation_sessions.push({...row,id:randomUUID()})
  const list=await f.call('finals')
  assert.equal(new Set(list.sessions.map(s=>s.id)).size,107)
})

test('asset-only inspection: native upload, private web read and edit, second device and stale save',async()=>{
  const f=fixture()
  await f.open()
  const bytes=await require('sharp')({create:{width:8,height:8,channels:3,background:'#345'}}).jpeg().toBuffer()
  const files=[]
  for(let i=0;i<2;i++){
    const file={id:randomUUID(),size:bytes.length,digest:createHash('sha256').update(bytes).digest('hex')}
    const ticket=await f.assets('upload',{file})
    assert.equal(ticket.status,200)
    f.objects.set(ticket.url,bytes)
    files.push(file)
  }
  const profile={kind:'Vehicle',fields:{Unit:'305'},cover:files[0].id,labels:[files[1].id],
    compact:false,appendix:false,summary:'',pendingSetup:false}
  const value={inspector:'Test',profile,files}
  assert.equal((await f.assets('save',{value:{...value,files:files.slice(1)}})).status,400)
  const created=await f.assets('save',{value})
  assert.equal(created.status,200)
  const web=await f.assets('read',{},'https://cred.example')
  assert.equal(web.version,created.version)
  assert.deepEqual(web.value,value)
  assert.equal(web.editable,true)
  for(const f1 of files)assert.deepEqual(f.objects.get(web.links[f1.id]),bytes)
  assert.equal(f.tables.capture_items.length,0)
  web.value.profile.fields.Unit='306'
  const updated=await f.assets('save',{version:web.version,value:web.value},'https://cred.example')
  assert.equal(updated.status,200)
  assert.equal((await f.assets('save',{version:web.version,value})).status,409)
  assert.equal((await f.assets('read')).value.profile.fields.Unit,'306')
  f.tables.documentation_sessions[0].status='finalized'
  assert.equal((await f.assets('save',{version:updated.version,value})).status,409)
  assert.equal((await f.assets('read')).editable,false)
})

test('asset endpoint enforces user, owner, origin, photo integrity and signed locks',async()=>{
  const f=fixture()
  const report=await f.open()
  assert.equal((await f.assets('read',{userID:randomUUID()})).status,403)
  assert.equal((await f.assets('read',{organizationID:randomUUID()})).status,403)
  assert.equal((await f.assets('read',{},'https://elsewhere.example')).status,403)
  const file={id:randomUUID(),size:3,digest:'1'.repeat(64)}
  const value={inspector:'Inspector',profile:{kind:'House',fields:{},labels:[],cover:file.id,summary:'',appendix:false,compact:false,pendingSetup:false},files:[file]}
  const ticket=await f.assets('upload',{file})
  f.objects.set(ticket.url,Buffer.from('bad'))
  assert.equal((await f.assets('save',{value})).status,400)
  f.tables.ios_signed_reports.push({session_id:report.id,organization_id:organizationID,id:randomUUID()})
  assert.equal((await f.assets('save',{value})).status,409)
  f.profile.id=randomUUID()
  assert.equal((await f.assets('read')).status,403)
})

function movie(seconds, kind='vide') {
  const box=(name,...parts)=>{
    const bytes=Buffer.concat([Buffer.alloc(4),Buffer.from(name),...parts])
    bytes.writeUInt32BE(bytes.length)
    return bytes
  }
  const header=Buffer.alloc(20)
  header.writeUInt32BE(1000,12)
  header.writeUInt32BE(seconds*1000,16)
  const track=box('trak',box('mdia',box('hdlr',Buffer.alloc(8),Buffer.from(kind))))
  return Buffer.concat([box('ftyp',Buffer.from('isom')),box('moov',box('mvhd',header),track),box('mdat',Buffer.from([1]))])
}

function extendedMovie(size = 17n) {
  const header = Buffer.alloc(16)
  header.writeUInt32BE(1)
  header.write('mdat',4)
  header.writeBigUInt64BE(size,8)
  return Buffer.concat([movie(10).subarray(0,-9),header,Buffer.from([1])])
}

test('native clips require valid bounded video, verified storage, signed evidence and the correct playback key',async()=>{
  const f=fixture(), value={...finding(),note:'',videos:[]}
  await f.open()
  const files=[]
  const toEnd = movie(12)
  toEnd.writeUInt32BE(0,toEnd.length-9)
  for(const bytes of [movie(60),extendedMovie(),toEnd]){
    const clip={id:randomUUID(),key:randomUUID()}
    value.videos.push(clip)
    const file={id:clip.id,size:bytes.length,digest:createHash('sha256').update(bytes).digest('hex'),video:true}
    const ticket=await f.call('videoUpload',{file})
    assert.match(ticket.url,/\.mp4$/)
    f.objects.set(ticket.url,bytes)
    files.push(file)
  }
  assert.equal((await f.call('put',{value,files})).status,422)
  assert.equal((await f.call('videoPut',{value,files})).status,200)
  const photo=Buffer.from([255,216,0,255,217])
  const attachment={id:randomUUID(),size:photo.length,digest:createHash('sha256').update(photo).digest('hex')}
  const ticket=await f.call('upload',{file:attachment})
  f.objects.set(ticket.url,photo)
  value.photos.push(attachment.id)
  const prior=await f.call('read')
  assert.equal((await f.call('videoPut',{value,files:[attachment],version:prior.items[0].version})).status,200)
  const remote=await f.call('read')
  assert.equal((await f.call('read',{supportsVideo:false})).status,422)
  assert.deepEqual(remote.items[0].videos,value.videos)
  assert.deepEqual(remote.items[0].photos,value.photos)
  const clip=value.videos[0]
  assert.equal((await f.call('download',{photo:clip.id})).digest,files[0].digest)
  assert.equal((await f.watch(clip)).status,404)
  f.tables.ios_signed_reports.push({organization_id:organizationID,session_id:remote.id,revision:remote.revision})
  assert.equal((await f.watch({...clip,key:randomUUID()})).status,404)
  assert.equal((await f.watch(clip)).status,200)
  const replacement=randomUUID()
  f.tables.capture_items[0].source_metadata.playbackKey=replacement
  assert.equal((await f.watch({...clip,key:replacement})).status,404)
  assert.equal((await f.call('read')).approval,null)
  f.tables.capture_items[0].source_metadata.playbackKey=clip.key
  f.tables.capture_items[0].technician_note='Changed'
  assert.equal((await f.watch(clip)).status,404)
  f.tables.capture_items[0].deleted_at='today'
  assert.equal((await f.watch(clip)).status,404)
})

test('reject overlong, audio-only and malformed MP4 uploads',async()=>{
  const f=fixture()
  await f.open()
  for(const bytes of [movie(61),movie(1,'soun'),movie(0),movie(1).subarray(0,24),extendedMovie(15n),extendedMovie(18n),extendedMovie(2n**63n),extendedMovie().subarray(0,-4)]){
    const clip={id:randomUUID(),key:randomUUID()}
    const file={id:clip.id,size:bytes.length,digest:createHash('sha256').update(bytes).digest('hex'),video:true}
    const ticket=await f.call('videoUpload',{file})
    f.objects.set(ticket.url,bytes)
    const value={...finding(),videos:[clip]}
    assert.equal((await f.call('videoPut',{value,files:[file]})).status,422)
  }
  assert.equal(f.tables.capture_items.length,0)
})

test('archiving and restoring checks ownership and versions and preserves signed evidence',async()=>{
  const f=fixture()
  await f.open()
  const session=f.tables.documentation_sessions[0]
  await f.call('put',{value:finding()})
  const snapshot=await f.call('read')
  f.tables.ios_signed_reports.push({id:randomUUID(),session_id:session.id,organization_id:organizationID,revision:snapshot.revision})
  const [before]=(await f.call('list')).sessions
  assert.equal(before.signed,true)
  assert.equal((await f.call('archive',{version:'stale'})).status,409)
  session.created_by=randomUUID()
  assert.equal((await f.call('archive',{version:before.version})).status,409)
  session.created_by=owner
  assert.equal((await f.call('archive',{version:before.version})).archived,true)
  assert.deepEqual((await f.call('list')).sessions,[])
  const [hidden]=(await f.call('archived')).sessions
  assert.equal(hidden.id,session.id)
  assert.equal((await f.call('restore',{version:before.version})).status,409)
  assert.equal((await f.call('restore',{version:hidden.version})).archived,false)
  assert.deepEqual((await f.call('archived')).sessions,[])
  assert.equal((await f.call('list')).sessions[0].signed,true)
  assert.equal(f.tables.capture_items.length,1)
})
