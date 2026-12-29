import { z } from 'zod'
import { createHash, randomUUID } from 'node:crypto'
import sharp from 'sharp'
import { getCurrentProfile } from '@/features/auth/server'
import { requireActiveBillingAccess } from '@/features/billing'
import { createClient } from '@/lib/supabase/server'
import { createAdminClient } from '@/lib/supabase/admin'
import { preferences, requestSchema, type Setup } from '@/features/ios/preferences'

function reply(body:object,status=200) {
  return Response.json(body,{status,headers:{'Cache-Control':'private, no-store'}})
}
const conflict = () => reply({error:'Settings changed. Refresh and review your edits.'},409)
const unavailable = () => reply({error:'Inspection settings temporarily unavailable.'},503)

export async function POST(req:Request) {
  try {
    const origin=req.headers.get('origin')
    if(req.headers.get('x-cred-ios')!=='1' || (origin && new URL(origin).host!==req.headers.get('host')))
      return reply({error:'Invalid request.'},403)
    const profile=await getCurrentProfile()
    if(!profile) return reply({error:'Sign in again.'},401)
    const org=profile.organization_id
    if(profile.role==='reviewer'||!requireActiveBillingAccess(profile).ok) return reply({error:'Workspace access required.'},403)
    const raw=await req.text()
    if(Buffer.byteLength(raw)>2600000) return reply({error:'Reduce logo or checklist size.'},413)
    let payload:unknown
    try { payload=JSON.parse(raw) } catch { return reply({error:'Invalid JSON.'},400) }
    const result=requestSchema.safeParse(payload)
    if(!result.success) return reply({error:'Check template names, section names, duplicate prompts and size limits.'},422)
    const input=result.data
    if(input.organizationID!==org||input.userID!==profile.user_id) return reply({error:'Workspace changed.'},403)
    const scope={organization_id:org,profile_id:profile.id}
    const table=()=>createAdminClient().from('inspection_preferences')
    const row=await table().select('revision,value').match(scope).maybeSingle()
    if(row.error) return unavailable()
    const saved=row.data ? z.object({value:preferences,followsBrand:z.boolean(),followsInspector:z.boolean()}).parse(row.data.value) : null
    const db=await createClient()
    const studio=await (db.from('workspace_brand_profiles' as never)).select('display_name,logo_storage_path').eq('organization_id',org).maybeSingle()
    if(studio.error) return unavailable()
    const brand=studio.data as {display_name:string|null;logo_storage_path:string|null}|null
    const business:Setup['business']={name:brand?.display_name?.trim() || profile.organization.name}
    const path=brand?.logo_storage_path
    if(path) {
      if(!path.startsWith('organizations/'+org+'/branding/')||path.includes('..')) return unavailable()
      const file=await db.storage.from('documentation-branding').download(path)
      if(!file.data||file.data.size>2000000) return unavailable()
      business.logo=(await sharp(Buffer.from(await file.data.arrayBuffer()),{limitInputPixels:25000000})
        .rotate().resize(512,512,{fit:'inside',withoutEnlargement:true}).png().toBuffer()).toString('base64')
    }
    const inspector=profile.full_name || ''
    const appearance=profile.theme_preference==='dark'?'Dark':profile.theme_preference==='light'?'Light':'System'
    const snapshot=(version:string,settings:Setup,followsBrand:boolean,followsInspector:boolean)=>{
      const value={...settings,business:followsBrand?business:settings.business,inspector:followsInspector?inspector:settings.inspector}
      const revision=createHash('sha256').update(JSON.stringify([version,business,inspector,appearance])).digest('hex')
      return {revision,value,followsBrand,followsInspector}
    }
    const current=saved ? snapshot(row.data!.revision,saved.value,saved.followsBrand,saved.followsInspector)
      : snapshot('',{business,inspector,appearance,voice:true,wake:'CRED',templates:[]},true,true)
    if(!('value' in input)) return reply(current)
    if(current.revision!==input.revision) return conflict()
    // Older apps omit this field. An explicit empty dictionary clears overrides.
    const value={...input.value, designs:input.value.designs ?? current.value.designs}
    if(value.business.logo && !input.resetBrand) {
      try {
        const image=sharp(Buffer.from(value.business.logo,'base64'),{limitInputPixels:512*512})
        const info=await image.metadata()
        if(info.format!=='png'||info.width>512||info.height>512) throw Error()
        await image.stats()
      } catch { return reply({error:'Choose a PNG logo up to 512 pixels.'},422) }
    }
    const revision=randomUUID()
    const next=snapshot(revision,value,!!input.resetBrand || (business.name===value.business.name && business.logo===value.business.logo),
      !!input.resetInspector || inspector===value.inspector)
    const change={revision,value:{value:next.value,followsBrand:next.followsBrand,followsInspector:next.followsInspector}}
    const write=row.data ? await table().update(change).match(scope).eq('revision',row.data.revision).select('revision').maybeSingle()
      : await table().insert({...scope,...change}).select('revision').maybeSingle()
    if(write.error && write.error.code!=='23505') return unavailable()
    return write.data ? reply(next) : conflict()
  } catch { return unavailable() }
}
