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
  if(!response.ok) throw Error('App Store Connect status '+response.status)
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
    if(!await membership()) {
      try {
      await request('betaGroups/'+group.id+'/relationships/builds',{},[{type:'builds',id:record.id}])
      } catch(error) {
        if(error.message!=='App Store Connect status 422') throw error
        console.log('Checking for automatic assignment')
      }
    }
    const assigned=await membership()
    console.log('CRED Internal Testing assigned:',assigned)
    const updated=await request('builds/'+record.id+'/buildBetaDetail')
    console.log('Final internal testing:',updated.attributes.internalBuildState)
    if(assigned && updated.attributes.internalBuildState==='IN_BETA_TESTING') break
    if(attempt>=3) throw Error('Could not confirm internal testing')
  }
  if(state==='FAILED'||state==='INVALID') break
  await new Promise(resolve=>setTimeout(resolve,15000))
}
