import { createAdminClient } from '@/lib/supabase/admin'
import type { createClient } from '@/lib/supabase/server'
import type { CurrentProfile } from '@/features/auth/server'
import { requireActiveBillingAccess } from '@/features/billing'
import { isFreeReportLimitError, FREE_REPORT_LIMIT_MESSAGE } from '@/features/billing/individual-entitlement'
import { recordUsageEvent, requireUsageAllowance } from '@/features/usage'
import { revalidateReportWorkflow } from '@/features/reports/approval-state'
import { checkBytes, evidenceRevision, objectKey, receipt, signedBucket, type Approval } from './receipt'

type DB = Awaited<ReturnType<typeof createClient>>
export async function currentRevision(db:DB, org:string, sid:string) {
  const scope = {organization_id:org, documentation_session_id:sid}
  const [session,groups,captures] = await Promise.all([
    db.from('documentation_sessions').select('id,title,customer_name').eq('organization_id',org).eq('id',sid)
      .is('archived_at',null).is('deleted_at',null).maybeSingle(),
    db.from('documentation_items').select('id,title,item_kind,item_order,include_in_report,review_status').match(scope).is('deleted_at',null).limit(501),
    db.from('capture_items').select('id,documentation_item_id,attachment_order,report_order,technician_note,storage_path,content_hash_sha256,severity,captured_at,include_in_report,evidence_review_status').match(scope).is('deleted_at',null).limit(501)
  ])
  if (!session.data || !groups.data || !captures.data?.length || groups.data.length>500 || captures.data.length>500) return null
  return evidenceRevision(session.data,groups.data,captures.data)
}

export async function latest(org:string, sid:string) {
  const result = await createAdminClient().from('ios_signed_reports').select('*')
    .eq('organization_id',org).eq('session_id',sid).order('created_at',{ascending:false}).limit(1).maybeSingle()
  if (result.error) throw new Error('Could not check report status')
  return result.data
}

export async function signedAction(db:DB, profile:CurrentProfile, sid:string, revision:string,
  op:string, approval:Approval|undefined, baseID?:string|null, assetVersion?:string) {
  const org = profile.organization_id
  const billing = requireActiveBillingAccess(profile)
  if (!billing.ok || !approval || approval.revision !== revision) return null
  const admin = createAdminClient()
  const bucket = admin.storage.from(signedBucket)
  const a = approval
  const prior = await latest(org,sid)
  const parts = ['pdf','ink'] as const
  if (prior?.id === a.id) {
    const saved = receipt(prior)
    if (parts.some(p=>objectKey(org,sid,saved,p)!==objectKey(org,sid,a,p)) ||
        saved.signer!==a.signer || saved.signedAt!==a.signedAt || saved.revision!==revision) return null
    if (op !== 'retrieve') return {approval:saved}
    const links = await Promise.all(parts.map(p=>bucket.createSignedUrl(objectKey(org,sid,saved,p),120)))
    if (links.some(l=>l.error)) throw new Error('Unable to read signed report')
    return {approval:saved,pdf:links[0].data?.signedUrl,ink:links[1].data?.signedUrl}
  }
  if (op==='retrieve' || (prior?.revision===revision && prior.id!==baseID)) return null
  const quantity = a.pdfSize+a.inkSize
  const usage = await requireUsageAllowance({supabase:db,organizationId:org,plan:billing.access.plan,
    eventType:'storage_bytes_added',quantity})
  if (!usage.ok) return {error:usage.message}
  if (op==='prepare') {
    const tickets = await Promise.all(parts.map(async p=>{
      const key = objectKey(org,sid,a,p)
      if ((await bucket.info(key)).data) return null
      const result = await bucket.createSignedUploadUrl(key,{upsert:false})
      if (result.error) throw new Error('Cannot prepare upload')
      return result.data.signedUrl
    }))
    return {pdf:tickets[0],ink:tickets[1]}
  }
  if (op!=='approve') return null
  for (const part of parts) {
    const key=objectKey(org,sid,a,part)
    const info=await bucket.info(key)
    if (!info.data || info.data.size!==(part==='pdf'?a.pdfSize:a.inkSize) ||
        info.data.contentType!==(part==='pdf'?'application/pdf':'image/png')) return null
    const file=await bucket.download(key)
    if (!file.data || !checkBytes(Buffer.from(await file.data.arrayBuffer()),a,part)) return null
  }
  if (await currentRevision(db,org,sid)!==revision) return null
  const result = await admin.from('ios_signed_reports').insert({
    previous_id:prior?.id ?? null,id:a.id,organization_id:org,session_id:sid,created_by:profile.id,revision,signer:a.signer,
    asset_version:assetVersion ?? null, signed_at:new Date(a.signedAt).toISOString(),pdf_hash:a.pdfHash,ink_hash:a.inkHash,pdf_size:a.pdfSize,ink_size:a.inkSize
  })
  if (result.error) {
    if (result.error.code==='23505') return null
    if (isFreeReportLimitError(result.error)) return {error:FREE_REPORT_LIMIT_MESSAGE, code:'free_report_limit'}
    throw new Error('Unable to save signed copy')
  }
  revalidateReportWorkflow(sid)
  const event={supabase:db,organizationId:org,createdBy:profile.id,metadata:{session_id:sid,receipt_id:a.id}}
  await recordUsageEvent({...event,eventType:'storage_bytes_added',quantity})
  await recordUsageEvent({...event,eventType:'signature_captured'})
  return {approval:a}
}

// Only consider sessions already visible through the caller's RLS-filtered query.
// A signed copy is completed only while its evidence still matches the session.
export async function signedArchive(db:DB, profile:CurrentProfile, ids:string[]) {
  const current=new Map<string,string>()
  if(!ids.length || !requireActiveBillingAccess(profile).ok) return current
  const admin=createAdminClient()
  for(let start=0;start<ids.length;start+=60){
    const batch=ids.slice(start,start+60)
    const latestRows=new Map<string,{id:string;revision:string}>()
    for(let offset=0;;offset+=200){
      const result=await admin.from('ios_signed_reports').select('session_id,id,revision')
        .eq('organization_id',profile.organization_id).eq('created_by',profile.id)
        .in('session_id',batch).order('created_at',{ascending:false}).order('id').range(offset,offset+199)
      if(result.error) throw new Error('Unable to check signed inspections')
      for(const row of result.data) if(!latestRows.has(row.session_id)) latestRows.set(row.session_id,row)
      if(result.data.length<200)break
    }
    const entries=[...latestRows]
    for(let index=0;index<entries.length;index+=4){
      await Promise.all(entries.slice(index,index+4).map(async ([id,row])=>{
        if(row.revision===await currentRevision(db,profile.organization_id,id)) current.set(id,row.id)
      }))
    }
  }
  return current
}
