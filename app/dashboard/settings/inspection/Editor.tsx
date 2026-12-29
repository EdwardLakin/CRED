'use client'
import { DesignEditor } from './DesignEditor'
import Link from 'next/link'
import { useCallback, useEffect, useState } from 'react'
import type { Setup, Snapshot } from '@/features/ios/preferences'

async function logo(file:File) {
  if(file.size>5000000) throw Error('Choose a logo under 5 MB.')
  const image=await createImageBitmap(file)
  try {
    const scale=Math.min(1,512/Math.max(image.width,image.height))
    const canvas=document.createElement('canvas')
    canvas.width=Math.max(1,Math.round(image.width*scale))
    canvas.height=Math.max(1,Math.round(image.height*scale))
    const ctx=canvas.getContext('2d')
    if(!ctx) throw Error('Unable to resize this logo.')
    ctx.drawImage(image,0,0,canvas.width,canvas.height)
    return canvas.toDataURL('image/png').split(',')[1]
  } finally {image.close()}
}
const section=()=>({id:crypto.randomUUID(),name:'',items:''})
export default function Editor({userID,organizationID}:{userID:string;organizationID:string}) {
  const [state,set]=useState<Snapshot>()
  const [busy,lock]=useState(false)
  const [message,show]=useState('')
  const [brand,resetBrand]=useState(false)
  const [person,resetPerson]=useState(false)
  const request=useCallback(async (save?:Snapshot,signal?:AbortSignal)=>{
    lock(true)
    show(save?'Saving…':'Loading…')
    try {
      const response=await fetch('/api/ios/v1/preferences',{method:'POST',signal,
        headers:{'Content-Type':'application/json','X-CRED-iOS':'1'},
        body:JSON.stringify({userID,organizationID,...(save && {revision:save.revision,value:save.value,resetBrand:brand,resetInspector:person})})})
      const data=await response.json()
      if(!response.ok) throw Error(data.error)
      if(!signal?.aborted) { set(data); resetBrand(false); resetPerson(false); show(save?'Saved. Open the CRED dashboard to sync.':'') }
    } catch(error) { if(!signal?.aborted) show(error instanceof Error?error.message:'Check your connection.') }
    finally { if(!signal?.aborted) lock(false) }
  },[userID,organizationID,brand,person])
  // Changing a reset checkbox must never reload an open draft.
  const loaded=!!state
  useEffect(()=>{
    const controller=new AbortController()
    if(!loaded) queueMicrotask(()=>{ if(!controller.signal.aborted) void request(undefined,controller.signal) })
    return ()=>controller.abort()
  },[request,loaded])
  const value=state?.value
  function edit(update:(draft:Setup)=>void){
    if(!state) return
    const draft=structuredClone(state.value)
    update(draft)
    set({...state,value:draft});show('Unsaved changes')
  }
  return <main className="dashboard-grid" style={{maxWidth:760,margin:'auto'}}>
    <Link href="/dashboard/settings">← Settings</Link>
    <h1>Inspection settings</h1>
    <p>For your linked devices in this workspace. Changes apply to future inspections. Existing reports keep their original branding.</p>
    {value && <fieldset disabled={busy} className="dashboard-grid" style={{border:0,padding:0,minWidth:0}}>
      <section className="card dashboard-grid">
        <h2>Business branding</h2>
        {state.followsBrand && <small>Saved branding follows Report Studio.</small>}
        <label>Business name<input disabled={brand} maxLength={200} value={value.business.name} onChange={e=>edit(d=>d.business.name=e.target.value)}/></label>
        {value.business.logo && <div>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img alt="Business logo" style={{maxHeight:80,maxWidth:180}} src={'data:image/png;base64,'+value.business.logo}/>
          <button disabled={brand} onClick={()=>edit(d=>delete d.business.logo)}>Remove logo</button></div>}
        <label>Choose logo<input type="file" disabled={brand} accept="image/png,image/jpeg,image/webp" onChange={async e=>{
          const file=e.target.files?.[0];e.target.value=''
          if(!file) return
          lock(true)
          try {const data=await logo(file);edit(d=>d.business.logo=data)}
          catch {show('Choose a readable PNG, JPEG or WebP under 5 MB.')}
          finally {lock(false)}
        }}/></label>
        <label><input type="checkbox" checked={brand} onChange={e=>resetBrand(e.target.checked)}/> Use Report Studio branding on save</label>
      </section>
      <section className="card dashboard-grid">
        <h2>Inspector and device defaults</h2>
        <label>Inspector<input disabled={person} maxLength={200} value={value.inspector} onChange={e=>edit(d=>d.inspector=e.target.value)}/></label>
        <label><input type="checkbox" checked={person} onChange={e=>resetPerson(e.target.checked)}/> Use profile name on save</label>
        <label><input type="checkbox" checked={value.voice} onChange={e=>edit(d=>d.voice=e.target.checked)}/> Enable hands-free controls</label>
        <label>Wake word<select value={value.wake} onChange={e=>edit(d=>d.wake=e.target.value as Setup['wake'])}><option>CRED</option><option>Inspector</option></select></label>
        <label>App appearance<select value={value.appearance} onChange={e=>edit(d=>d.appearance=e.target.value as Setup['appearance'])}><option>System</option><option>Light</option><option>Dark</option></select></label>
      </section>
      <DesignEditor value={value} edit={edit}/>
      <h2>Inspection checklists</h2>
      {value.templates.map((t,i)=><section className="card dashboard-grid" key={t.id}>
        <label>Template name<input value={t.name} onChange={e=>edit(d=>d.templates[i].name=e.target.value)}/></label>
        <label><input type="checkbox" checked={t.requirePhotos} onChange={e=>edit(d=>d.templates[i].requirePhotos=e.target.checked)}/> Require a photo for each item</label>
        {t.sections.map((s,j)=><fieldset key={s.id} className="dashboard-grid"><legend>Section {j+1}</legend>
          <label>Section name<input value={s.name} onChange={e=>edit(d=>d.templates[i].sections[j].name=e.target.value)}/></label>
          <label>Items separated by commas<textarea value={s.items} onChange={e=>edit(d=>d.templates[i].sections[j].items=e.target.value)}/></label>
          {t.sections.length>1 && <button onClick={()=>edit(d=>d.templates[i].sections.splice(j,1))}>Remove section</button>}
        </fieldset>)}
        <button onClick={()=>edit(d=>d.templates[i].sections.push(section()))}>Add section</button>
        <button onClick={()=>{if(confirm('Remove this checklist when you save?')) edit(d=>d.templates.splice(i,1))}}>Remove checklist</button>
      </section>)}
      <button onClick={()=>edit(d=>d.templates.push({id:crypto.randomUUID(),name:'',requirePhotos:false,sections:[section()]}))}>Add checklist</button>
      <button className="button button-primary" onClick={()=>request(state)}>Save inspection settings</button>
    </fieldset>}
    <p role="status">{message}</p>
    <button disabled={busy} onClick={()=>{if(!state||confirm('Discard unsaved edits and reload?')) void request()}}>Reload settings</button>
  </main>
}
