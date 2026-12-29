import assert from 'node:assert/strict'
import test from 'node:test'
import {randomUUID} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {createRequire} from 'node:module'
import ts from 'typescript'
import sharp from 'sharp'

const require=createRequire(import.meta.url)
const compile=path=>ts.transpileModule(readFileSync(path,'utf8'),{compilerOptions:{
  target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS,esModuleInterop:true
}}).outputText
const schema=compile('src/features/ios/preferences.ts')
const handler=compile('app/api/ios/v1/preferences/route.ts')
function fixture(){
  const userID=randomUUID(), organizationID=randomUUID()
  const profile={id:randomUUID(),user_id:userID,organization_id:organizationID,full_name:'Alex',
    role:'inspector',organization:{name:'Demo'},theme_preference:'dark'}
  const studio={display_name:'Rental',logo_storage_path:null}
  let row=null
  const db={from(name){
    if(name==='workspace_brand_profiles') return {select(){return this},eq(){return this},maybeSingle:()=>({data:studio})}
    assert.equal(name,'inspection_preferences')
    let patch,version,scope
    return {
      select(){return this}, match(s){scope=s;return this},eq(k,v){version=v;return this},
      insert(v){scope=v;patch=v;return this},update(v){patch=v;return this},
      maybeSingle(){
        assert.equal(scope.profile_id,profile.id)
        assert.equal(scope.organization_id,organizationID)
        if(patch && row?.revision!==version) return {data:null}
        if(patch) row={...row,...patch}
        return {data:row}
      }
    }
  }}
  const mocks={
    '@/features/auth/server':{getCurrentProfile:async()=>profile},
    '@/features/billing':{requireActiveBillingAccess:()=>({ok:true})},
    '@/lib/supabase/server':{createClient:async()=>db},
    '@/lib/supabase/admin':{createAdminClient:()=>db}
  }
  function load(js){
    const output={}
    new Function('require','exports',js)(key=>mocks[key]??require(key),output)
    return output
  }
  mocks['@/features/ios/preferences']=load(schema)
  const route=load(handler)
  async function call(data={},headers={}){
    const r=await route.POST(new Request('https://cred.test/api/ios/v1/preferences',{method:'POST',
      headers:{'x-cred-ios':'1',host:'cred.test',...headers},body:JSON.stringify({organizationID,userID,...data})}))
    return {status:r.status,...await r.json()}
  }
  return {call,profile,studio}
}
test('inherited business and inspector defaults follow web changes until overridden',async()=>{
  const {call,studio,profile}=fixture()
  const {revision,value}=await call()
  assert.equal(value.business.name,'Rental')
  assert.equal(value.appearance,'Dark')
  value.voice=false
  assert.equal((await call({revision,value},{origin:'https://cred.test'})).status,200)
  studio.display_name='New name'
  profile.full_name='Sam'
  const next=await call()
  assert.equal(next.value.business.name,'New name')
  assert.equal(next.value.inspector,'Sam')
  assert.equal(next.value.voice,false)
  next.value.business.name='Custom'
  const saved=await call({revision:next.revision,value:next.value})
  assert.equal(saved.followsBrand,false)
  assert.equal((await call({revision:saved.revision,value:saved.value,resetBrand:true})).value.business.name,'New name')
})
test('stale and concurrent writers cannot replace a newly saved checklist',async()=>{
  const {call}=fixture()
  const {revision,value}=await call()
  value.templates=[{id:randomUUID(),name:'Truck',sections:[{id:randomUUID(),name:'Cab',items:'Seat, Belt'}],requirePhotos:true}]
  const writes=await Promise.all([call({revision,value}),call({revision,value})])
  assert.deepEqual(writes.map(r=>r.status).sort(),[200,409])
  assert.deepEqual((await call()).value.templates,value.templates)
  assert.equal((await call({revision,value})).status,409)
})
test('reject other workspaces, accounts, reviewers and foreign origins',async()=>{
  const {call,profile}=fixture()
  assert.equal((await call({userID:randomUUID()})).status,403)
  assert.equal((await call({organizationID:randomUUID()})).status,403)
  assert.equal((await call({},{origin:'https://other.test'})).status,403)
  profile.role='reviewer'
  assert.equal((await call()).status,403)
})
test('reject signature, reserved checklist and duplicate prompts',async()=>{
  const {call}=fixture()
  const {revision,value}=await call()
  assert.equal((await call({revision,value:{...value,signature:'do not sync'}})).status,422)
  value.templates=[{id:randomUUID(),name:'General',sections:[{id:randomUUID(),name:'Cab',items:'Seat'}],requirePhotos:false}]
  assert.equal((await call({revision,value})).status,422)
  value.templates[0].name='Truck'
  value.templates[0].sections[0].items='Seat, seat'
  assert.equal((await call({revision,value})).status,422)
})
test('check actual PNG and preserve logo bytes',async()=>{
  const {call}=fixture()
  const {revision,value}=await call()
  value.business.logo='ZmFrZQ=='
  assert.equal((await call({revision,value})).status,422)
  value.business.logo=(await sharp({create:{width:20,height:10,channels:3,background:'blue'}}).png().toBuffer()).toString('base64')
  assert.equal((await call({revision,value})).status,200)
  assert.equal((await call()).value.business.logo,value.business.logo)
})

test('report designs round-trip, survive legacy clients and reject invalid layouts',async()=>{
  const {call}=fixture()
  const initial=await call()
  const design={theme:'Modern',accent:'#145BFF',layout:'Featured',columns:2,fullWidth:true,
    timestamps:true,markup:true,header:'Rental',footer:'Northline',pageNumbers:true,signatureLeft:true}
  const designs={default:design,[randomUUID()]:{...design,theme:'Minimal'}}
  const saved=await call({revision:initial.revision,value:{...initial.value,designs}})
  assert.equal(saved.status,200)
  assert.deepEqual((await call()).value.designs,designs)
  const legacy=await call({revision:saved.revision,value:initial.value})
  assert.deepEqual(legacy.value.designs,designs)
  for(const invalid of [{columns:0},{layout:'bad'},{accent:'red'},{signature:'private'}]){
    const res=await call({revision:legacy.revision,value:{...legacy.value,designs:{default:{...design,...invalid}}}})
    assert.equal(res.status,422)
  }
  assert.deepEqual((await call({revision:legacy.revision,value:{...legacy.value,designs:{}}})).value.designs,{})
})
