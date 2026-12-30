'use client'
import {useEffect,useRef,useState} from 'react'

type Media={id:string;size:number;digest:string}
type Details={kind:string;fields:Record<string,string>;cover?:string;labels:string[];compact:boolean;appendix:boolean;summary:string;pendingSetup:false}
type Value={profile:Details|null;inspector:string;files:Media[]}
type Snapshot={value:Value|null;version:string|null;editable:boolean;links:Record<string,string>}
type Scope={session:string;userID:string;organizationID:string}
async function call<T>(scope:Scope,op:string,args:object={}):Promise<T>{
  const res=await fetch('/api/inspection-assets',{method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({...scope,op,...args}),cache:'no-store'})
  const data=await res.json()
  if(!res.ok) throw Error(data.error||'Could not load inspection assets.')
  return data
}
function blank():Details{
  return {kind:'',fields:{},labels:[],compact:false,appendix:false,summary:'',pendingSetup:false}
}
export function InspectionAssets({session,userID,organizationID}:Scope){
  const scope={session,userID,organizationID}
  const [state,set]=useState<Snapshot>()
  const [busy,working]=useState(false)
  const [message,show]=useState('')
  const [name,rename]=useState('')
  const localLinks=useRef(new Set<string>())
  useEffect(()=>{
    const urls=localLinks.current
    return ()=>{for(const link of urls)URL.revokeObjectURL(link)}
  },[])
  const [pending,stage]=useState<Record<string,File>>({})
  useEffect(()=>{
    let active=true
    call<Snapshot>({session,userID,organizationID},'read').then(s=>{if(active)set(s)})
      .catch(()=>{if(active)show('Unable to load asset details. Refresh to retry.')})
    return ()=>{active=false}
  },[session,userID,organizationID])
  if(!state)return message?<p role="status">{message}</p>:null
  if(!state.editable&&!state.value)return null
  const value=state.value??{profile:null,inspector:'',files:[]}
  const profile=value.profile??blank()
  const ids=[...(profile.cover?[profile.cover]:[]),...profile.labels]
  const update=(change:Partial<Details>)=>set({...state,value:{...value,profile:{...profile,...change}}})
  const field=(key:string,text:string)=>update({fields:{...profile.fields,[key]:text}})
  const add=(file:File|undefined,cover:boolean)=>{
    if(!file)return
    if(file.type!=='image/jpeg'||file.size>16777216){show('Choose a JPEG up to 16 MB.');return}
    const id=crypto.randomUUID()
    const url=URL.createObjectURL(file)
    localLinks.current.add(url)
    stage({...pending,[id]:file})
    set({...state,links:{...state.links,[id]:url},value:{...value,
      profile:cover?{...profile,cover:id}:{...profile,labels:[...profile.labels,id]}}})
  }
  const {version}=state
  const save=async()=>{
    working(true)
    show('Saving…')
    try{
      const files=value.files.filter(f=>ids.includes(f.id))
      for(const id of ids){
        const file=pending[id]
        if(!file)continue
        const bytes=await crypto.subtle.digest('SHA-256',await file.arrayBuffer())
        const meta={id,size:file.size,digest:Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,'0')).join('')}
        const ticket=await call<{exists?:boolean;url:string}>(scope,'upload',{file:meta,version})
        if(!ticket.exists&&!(await fetch(ticket.url,{method:'PUT',headers:{'Content-Type':'image/jpeg','x-upsert':'false'},body:file})).ok)
          throw Error('Photo upload failed. Retry saving.')
        files.push(meta)
      }
      const committed={...value,profile,files}
      const ack=await call<{version:string}>(scope,'save',{version,value:committed})
      // The write is durable even if fetching fresh signed URLs fails.
      stage({})
      set({...state,version:ack.version,value:committed})
      show('Saved to CRED.')
      try{
        const refreshed=await call<Snapshot>(scope,'read')
        set(refreshed)
        for(const url of localLinks.current)URL.revokeObjectURL(url)
        localLinks.current.clear()
      }catch{
        show('Saved to CRED. Refresh to renew photo links when online.')
      }
    }catch(e){show(e instanceof Error?e.message:'Save failed.')}finally{working(false)}
  }
  return <details className="card no-print" style={{marginBlock:16,padding:16}}>
    <summary style={{cursor:'pointer',fontWeight:600}}>Asset details &amp; photos · {profile.kind||'Inspection'} ({ids.length})</summary>
    <p>Private workspace photos. Identification images are excluded from the iOS PDF unless selected below.</p>
    <fieldset disabled={busy||!state.editable} style={{display:'grid',gap:12,border:0,padding:0}}>
      <label>Inspection type <input value={profile.kind} onChange={e=>update({kind:e.target.value})}/></label>
      <label>Inspector <input value={value.inspector} onChange={e=>set({...state,value:{...value,inspector:e.target.value}})}/></label>
      {Object.entries(profile.fields).map(([key,text])=><label key={key}>{key} <input value={text} onChange={e=>field(key,e.target.value)}/></label>)}
      {state.editable&&<div><input aria-label="New asset field" placeholder="VIN, address, serial number…" value={name} maxLength={150} onChange={e=>rename(e.target.value)}/>
      <button type="button" disabled={!name.trim()||name.trim() in profile.fields} onClick={()=>{field(name.trim(),'');rename('')}}>Add field</button></div>}
      <div style={{display:'flex',flexWrap:'wrap',gap:12}}>
      {ids.map(id=><figure key={id} style={{margin:0}}>
        <a href={state.links[id]} target="_blank" rel="noreferrer">
          {/* Private, expiring URLs must bypass the public image optimizer. */}
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img alt={profile.cover===id?'Asset cover':'Identification'} src={state.links[id]} width={180} style={{maxWidth:'100%'}}/>
        </a>
        <figcaption>{id===profile.cover?'Cover':'Identification'} {state.editable&&<button type="button" onClick={()=>update(id===profile.cover?{cover:undefined}:{labels:profile.labels.filter(v=>v!==id)})}>Remove</button>}</figcaption>
      </figure>)}
      </div>
      {state.editable&&<>
        <label>Cover photo <input type="file" accept="image/jpeg" onChange={e=>add(e.target.files?.[0],true)}/></label>
        <label>Identification photo <input type="file" accept="image/jpeg" onChange={e=>add(e.target.files?.[0],false)}/></label>
      </>}
      <label><input type="checkbox" checked={profile.appendix} onChange={e=>update({appendix:e.target.checked})}/> Include ID photos in iOS PDF</label>
      <label><input type="checkbox" checked={profile.compact} onChange={e=>update({compact:e.target.checked})}/> Compact iOS PDF</label>
      {state.editable&&<button type="button" className="button" onClick={save}>Save asset details</button>}
    </fieldset>
    <p role="status">{message}</p>
  </details>
}
