import { sign } from 'node:crypto'
import { readFileSync } from 'node:fs'
const [path,bundle,build] = process.argv.slice(2)
const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url')
async function get(resource,query={}) {
  const now=Math.floor(Date.now()/1000)
  const payload=encode({alg:'ES256',kid:process.env.CRED_KEY_ID,typ:'JWT'})+'.'+
    encode({iss:process.env.CRED_ISSUER_ID,iat:now,exp:now+300,aud:'appstoreconnect-v1'})
  const signature=sign('sha256',Buffer.from(payload),{key:readFileSync(path),dsaEncoding:'ieee-p1363'}).toString('base64url')
  const response=await fetch('https://api.appstoreconnect.apple.com/v1/'+resource+'?'+new URLSearchParams(query),
    {headers:{Authorization:'Bearer '+payload+'.'+signature},signal:AbortSignal.timeout(15000)})
  if(!response.ok) throw Error('App Store Connect status '+response.status)
  return (await response.json()).data
}
const [app]=await get('apps',{'filter[bundleId]':bundle})
if(!app) throw Error('CRED app unavailable')
for(let attempt=0;attempt<24;attempt++){
  const [record]=await get('builds',{'filter[app]':app.id,'filter[version]':build})
  const state=record?.attributes.processingState
  console.log('Apple processing:',state??'Awaiting receipt')
  if(state==='VALID'){
    const beta=await get('builds/'+record.id+'/buildBetaDetail')
    console.log('Internal testing:',beta.attributes.internalBuildState)
    break
  }
  if(state==='FAILED'||state==='INVALID') break
  await new Promise(resolve=>setTimeout(resolve,15000))
}
