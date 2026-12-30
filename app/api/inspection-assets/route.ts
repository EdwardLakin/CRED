import { randomUUID } from 'node:crypto'
import { z } from 'zod'
import sharp from 'sharp'
import { createClient } from '@/lib/supabase/server'
import { createAdminClient } from '@/lib/supabase/admin'
import { getCurrentProfile } from '@/features/auth/server'
import { requireActiveBillingAccess } from '@/features/billing'
import { validateCaptureBillingAccess } from '@/features/capture/actions'
import { recordUsageEvent } from '@/features/usage'
import { latest } from '@/features/ios/signed'
import { digest } from '@/features/ios/receipt'

const uuid = z.uuid().transform(v => v.toLowerCase())
const file = z.object({id:uuid,size:z.int().positive().max(16777216),digest:z.string().regex(/^[a-f0-9]{64}$/)})
type FileInfo = z.infer<typeof file>
const key = z.string().min(1).max(150).refine(k => !['__proto__','constructor','prototype'].includes(k))
const payload = z.object({
  inspector:z.string().max(300),
  profile:z.object({
    kind:z.string().max(300),fields:z.record(key,z.string().max(4000)),
    labels:z.array(uuid).max(50),cover:uuid.optional(),appendix:z.boolean(),compact:z.boolean(),
    summary:z.string().max(20000),summarySource:z.array(z.union([uuid,z.string().max(10000)])).max(1000).optional(),
    pendingSetup:z.literal(false)
  }).nullable(),
  files:z.array(file).max(51)
}).superRefine(({profile,files},ctx)=>{
  const ids=profile ? [...profile.labels,...(profile.cover?[profile.cover]:[])] : []
  if(ids.length!==files.length || new Set(ids).size!==ids.length || ids.some(id=>!files.some(f=>f.id===id)))
    ctx.addIssue({code:'custom',message:'Photo manifest mismatch'})
})
const input = z.object({op:z.enum(['read','upload','save']),session:uuid,userID:uuid,organizationID:uuid,
  version:uuid.nullish(),receipt:uuid.optional(),file:file.optional(),value:payload.optional()})
function reply(body:object,status=200) {
  return Response.json(body,{status,headers:{'Cache-Control':'private, no-store'}})
}
const conflict=()=>reply({error:'Asset details changed or are locked. Refresh before editing. Your local changes were retained.'},409)
const denied=()=>reply({error:'Inspection unavailable.'},403)
const retry=()=>reply({error:'Could not verify assets. Retry when online.'},503)

export async function POST(req: Request) {
  try {
    const origin=req.headers.get('origin')
    if(origin ? origin!==new URL(req.url).origin : req.headers.get('x-cred-ios')!=='1') return denied()
    if(!req.headers.get('content-type')?.startsWith('application/json')) return denied()
    const parsed=input.safeParse(await req.json().catch(()=>null))
    if(!parsed.success) return reply({error:'Check the asset fields and JPEG sizes.'},400)
    const b=parsed.data, sid=b.session
    const user=await getCurrentProfile()
    if(!user || user.organization_id!==b.organizationID || user.user_id!==b.userID ||
      user.role==='reviewer' || !requireActiveBillingAccess(user).ok) return denied()
    const db=await createClient()
    const org=user.organization_id
    const scope={organization_id:org,created_by:user.id}
    const {data:session,error}=await db.from('documentation_sessions')
      .select('status,review_status,workflow_template_id').match({...scope,id:sid})
      .is('archived_at',null).is('deleted_at',null).maybeSingle()
    if(error) return retry()
    if(!session) return denied()
    const admin=createAdminClient()
    const table=admin.from('inspection_assets')
    const owner={...scope,session_id:sid}
    const {data:row,error:readError}=await table.select('version,payload').match(owner).maybeSingle()
    if(readError) return retry()
    const existing=row ? payload.parse(row.payload) : null
    const signed=await latest(org,sid)
    const editable=!signed && session.status==='capturing' && session.review_status==='draft' && !session.workflow_template_id
    const bucket=admin.storage.from('cred-inspection-assets')
    const path=(f:FileInfo)=>[org,sid,f.id+'-'+f.digest+'.jpg'].join('/')
    const version=row?.version??null
    if(b.op==='read'){
      const links:Record<string,string>={}
      if(existing && b.version!==version){
        const objects=existing.files.map(path)
        if(objects.length){
          const urls=await bucket.createSignedUrls(objects,900)
          if(urls.error || urls.data.some(v=>!v.signedUrl)) return retry()
          for(const f of existing.files){
            const link=urls.data.find(v=>v.path===path(f))
            if(!link?.signedUrl) return retry()
            links[f.id]=link.signedUrl
          }
        }
      }
      return reply({version,editable,value:existing,links})
    }
    if(!editable && !(signed && !row && b.receipt===signed.id)) return conflict()
    if((b.version??null)!==version) return conflict()
    const allowance=async(files:FileInfo[])=>validateCaptureBillingAccess(sid,files.map(f=>({size:f.size,mimeType:'image/jpeg'})))
    if(b.op==='upload' && b.file){
      const access=await allowance([b.file])
      if(!access.ok) return reply({error:access.error||'Storage unavailable.'},403)
      const object=path(b.file)
      const info=await bucket.info(object)
      if(info.data) return info.data.size===b.file.size ? reply({exists:true}) : conflict()
      const result=await bucket.createSignedUploadUrl(object,{upsert:false})
      return result.data ? reply({url:result.data.signedUrl}) : retry()
    }
    if(b.op!=='save'||!b.value) return conflict()
    const value=b.value
    const old=existing?.files??[]
    if(value.files.some(f=>old.some(o=>o.id===f.id && (o.digest!==f.digest||o.size!==f.size)))) return conflict()
    const fresh=value.files.filter(f=>!old.some(o=>o.id===f.id))
    if(fresh.length){
      const access=await allowance(fresh)
      if(!access.ok) return reply({error:access.error||'Storage unavailable.'},403)
      for(const f of fresh){
        const object=await bucket.download(path(f))
        if(!object.data || object.data.size!==f.size) return retry()
        const bytes=Buffer.from(await object.data.arrayBuffer())
        if(digest(bytes)!==f.digest || (await sharp(bytes,{limitInputPixels:40000000}).metadata()).format!=='jpeg')
          return reply({error:'Invalid JPEG.'},400)
      }
    }
    const next={version:randomUUID(),payload:value}
    const mutation=row ? table.update(next).match(owner).eq('version',row.version)
      : table.insert({...owner,...next,backfill_receipt:signed?.id??null})
    const saved=await mutation.select('version').maybeSingle()
    if(saved.error||!saved.data) return conflict()
    if(fresh.length) await recordUsageEvent({supabase:db,organizationId:org,createdBy:user.id,metadata:{session_id:sid},
      eventType:'storage_bytes_added',quantity:fresh.reduce((sum,f)=>sum+f.size,0)})
    return reply({version:saved.data.version})
  } catch {return retry()}
}
