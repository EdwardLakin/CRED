import { sign } from 'node:crypto'
import { readFileSync } from 'node:fs'
const [path,bundle,build] = process.argv.slice(2)
const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url')
async function request(resource,query={},data) {
  const now=Math.floor(Date.now()/1000)
  const payload=encode({alg:'ES256',kid:process.env.CRED_KEY_ID,typ:'JWT'})+'.'+
    encode({iss:process.env.CRED_ISSUER_ID,iat:now,exp:now+300,aud:'appstoreconnect-v1'})
  const signature=sign('sha256',Buffer.from(payload),{key:readFileSync(path),dsaEncoding:'ieee-p1363'}).toString('base64url')
  const response=await fetch('https://api.appstoreconnect.apple.com/v1/'+resource+'?'+new URLSearchParams(query),
    {
      ...(data ? {method:'POST',body:JSON.stringify({data})} : {}),
      headers:{'Content-Type':'application/json',Authorization:'Bearer '+payload+'.'+signature},signal:AbortSignal.timeout(15000)})
  if(!response.ok) {
    const errors = (await response.json().catch(()=>({}))).errors ?? []
    for(const e of errors) console.log('Apple response',response.status,e.code,String(e.detail ?? e.title).slice(0,240))
    throw Error('App Store Connect status '+response.status)
  }
  if(response.status!==204) return (await response.json()).data
}
const [app]=await request('apps',{'filter[bundleId]':bundle})
if(!app) throw Error('CRED app unavailable')
for(let attempt=0;attempt<24;attempt++){
  const [record]=await request('builds',{'filter[app]':app.id,'filter[version]':build})
  const state=record?.attributes.processingState
  console.log('Apple processing:',state??'Awaiting receipt')
  if(state==='VALID'){
    const beta=await request('builds/'+record.id+'/buildBetaDetail')
    console.log('Internal testing:',beta.attributes.internalBuildState)
    if(record.attributes.usesNonExemptEncryption !== false ||
       beta.attributes.internalBuildState === 'MISSING_EXPORT_COMPLIANCE') {
      console.warn('Review export compliance in App Store Connect')
      break
    }
    const groups=await request('apps/'+app.id+'/betaGroups',{limit:200})
    const internal=groups.filter(g=>g.attributes.isInternalGroup &&
      g.attributes.name==='CRED Internal Testing')
    if(internal.length!==1) throw Error('CRED Internal Testing group unavailable')
    const group=internal[0]
    const membership=async()=> (await request('betaGroups/'+group.id+'/builds',{limit:200}))
      .some(b=>b.id===record.id)
    if(!await membership() && beta.attributes.internalBuildState !== 'IN_BETA_TESTING') {
      try { await request('betaGroups/'+group.id+'/relationships/builds',{},[{type:'builds',id:record.id}]) }
      catch(e) { if(!e.message.endsWith('422')) throw e }
    }
    console.log('CRED Internal Testing assigned:',await membership())
    const updated=await request('builds/'+record.id+'/buildBetaDetail')
    console.log('Final internal testing:',updated.attributes.internalBuildState)
    if(updated.attributes.internalBuildState==='IN_BETA_TESTING' && await membership()) process.exit(0)
    if(attempt>=3) throw Error('Tester group access unconfirmed')
  }
  if(state==='FAILED'||state==='INVALID') break
  await new Promise(resolve=>setTimeout(resolve,15000))
}

throw Error('Build distribution was not verified')
