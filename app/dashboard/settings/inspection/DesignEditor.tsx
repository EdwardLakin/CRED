import { useState } from 'react'
import type { ReportDesign, Setup } from '@/features/ios/preferences'

const initial:ReportDesign={
  theme:'Modern',accent:'#145BFF',layout:'Featured',columns:2,fullWidth:true,
  timestamps:true,markup:true,header:'',footer:'Prepared with CRED',pageNumbers:true,signatureLeft:true
}

export function DesignEditor({value,edit}:{value:Setup;edit:(change:(draft:Setup)=>void)=>void}){
  const [target,setTarget]=useState('default')
  const scopes=[['default','All inspections'],['general','General'],['forklift','Forklift'],
    ...value.templates.map(t=>[t.id.toLowerCase(),t.name])]
  const key=scopes.some(([id])=>id===target)?target:'default'
  const design=value.designs?.[key] ?? value.designs?.default ?? initial
  const change=(patch:Partial<ReportDesign>)=>edit(d=>{
    d.designs={...d.designs,[key]:{...design,...patch}}
  })
  return <section className="card dashboard-grid">
    <h2>Report design</h2>
    <p>Defaults for new iPhone inspections. Signed reports keep their original design.</p>
    <label>Apply to<select value={key} onChange={e=>setTarget(e.target.value)}>
      {scopes.map(([id,label])=><option key={id} value={id}>{label}</option>)}
    </select></label>
    {key!=='default' && value.designs?.[key] &&
      <button type="button" onClick={()=>edit(d=>{if(d.designs) delete d.designs[key]})}>Use default design</button>}
    <div style={{background:'white',color:'#14213d',border:'1px solid #ccd5e2',borderRadius:10,overflow:'hidden'}}>
      <div style={{padding:16,background:design.theme==='Modern'?'#10203d':'white',
        color:design.theme==='Modern'?'white':'#14213d',borderBottom:'4px solid '+design.accent}}>
        <strong>{value.business.name || 'CRED'}</strong>
      </div>
      <div style={{padding:16}}><strong>{design.header || 'Vehicle inspection'}</strong>
        <div style={{display:'grid',gap:6,marginBlock:10,gridTemplateColumns:'repeat('+(design.layout==='Stacked'?1:design.columns)+',1fr)'}}>
          {[0,1,2].map(i=><div key={i} style={{height:48,background:'#dce6f4',borderRadius:5,
            gridColumn:i===0&&design.layout==='Featured'?'1 / -1':undefined}}/>)}
        </div><small>{design.footer}</small>
      </div>
    </div>
    <label>Theme<select value={design.theme} onChange={e=>change({theme:e.target.value as ReportDesign['theme']})}>
      <option>Classic</option><option>Modern</option><option>Minimal</option></select></label>
    <label>Accent color<input type="color" value={design.accent} onChange={e=>change({accent:e.target.value.toUpperCase()})}/></label>
    <label>Photo layout<select value={design.layout} onChange={e=>change({layout:e.target.value as ReportDesign['layout']})}>
      <option>Grid</option><option>Featured</option><option>Stacked</option></select></label>
    <label>Photos per row<select disabled={design.layout==='Stacked'} value={design.layout==='Stacked'?1:design.columns}
      onChange={e=>change({columns:Number(e.target.value)})}><option>1</option><option>2</option><option>3</option></select></label>
    {([['fullWidth','Full-width single photo'],['timestamps','Show timestamps'],['markup','Include markup'],
      ['pageNumbers','Page numbers'],['signatureLeft','Signature on left']] as const).map(([field,label])=>
      <label key={field}><input type="checkbox" checked={design[field]} onChange={e=>change({[field]:e.target.checked})}/> {label}</label>)}
    <label>Header<input value={design.header} maxLength={60} placeholder="Use inspection title" onChange={e=>change({header:e.target.value})}/></label>
    <label>Footer<input value={design.footer} maxLength={60} onChange={e=>change({footer:e.target.value})}/></label>
  </section>
}
