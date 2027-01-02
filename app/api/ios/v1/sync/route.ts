import { validMovie } from '@/features/ios/movie'
import { NextResponse } from 'next/server'
import { createHash } from 'node:crypto'
import { z } from 'zod'
import { getCurrentProfile } from '@/features/auth/server'
import { requireActiveBillingAccess } from '@/features/billing'
import { validateCaptureBillingAccess } from '@/features/capture/actions'
import { revalidateReportWorkflow, invalidateReportApprovalForSessionId } from '@/features/reports/approval-state'
import { recordUsageEvent } from '@/features/usage'
import { createAdminClient } from '@/lib/supabase/admin'
import { createClient } from '@/lib/supabase/server'
import type { Database } from '@/lib/supabase/database.types'

import { approvalInput, evidenceRevision, receipt } from '@/features/ios/receipt'
import { latest, signedAction, signedArchive } from '@/features/ios/signed'

const id = z.uuid().transform(value => value.toLowerCase())
const clip = z.object({ id, key:id })
const videoMetadata = z.object({ playbackKey:id })
const media = z.object({ id, video:z.boolean().optional(), size: z.int().positive(), digest: z.string().regex(/^[a-f0-9]{64}$/) })
const item = z.object({
  id, name: z.string().max(250), note: z.string().max(2000),
  severity: z.enum(['low','medium','high','critical']).nullish(),
  form: z.boolean(), voice: z.boolean(), at: z.int(), photos: z.array(id).max(100), videos:z.array(clip).max(100).default([]),
})
const input = z.object({
  op: z.enum(['identity','list','open','read','upload','download','put','videoUpload','videoPut','prepare','approve','retrieve','finals','revision','delete','archive','restore','archived']),
  supportsVideo: z.boolean().optional(), userID: id.optional(), organizationID: id.optional(), session: id.optional(),
  title: z.string().trim().min(1).max(180).optional(), customer: z.string().max(250).optional(),
  date: z.int().optional(), file: media.optional(), files: z.array(media).max(100).optional(),
  assetVersion:id.optional(), approval:approvalInput.optional(), baseID:id.nullish(),
  photo: id.optional(), value: item.optional(), version: z.string().max(100).optional(),
})
const headers = { 'Cache-Control': 'private, no-store' }
function reply(body: object, status = 200) { return NextResponse.json(body, { status, headers }) }
function fail(error: string, status = 409) { return reply({ error }, status) }
function conflict() { return fail('Web evidence changed. Both copies are retained. Review this inspection before retrying.') }
function unavailable() { return fail('Workspace temporarily unavailable.', 503) }

export async function POST(request: Request) {
  try {
    if (request.headers.get('x-cred-ios') !== '1' || request.headers.has('origin')) return fail('Native requests only.', 403)
    const parsed = input.safeParse(await request.json().catch(() => null))
    if (!parsed.success) return fail('Unsupported data or field length. Check the inspection and try again.', 422)
    const b = parsed.data
    const profile = await getCurrentProfile()
    if (!profile) return fail('Sign in to CRED again.', 401)
    const org = profile.organization_id
    const user = profile.user_id
    if (profile.role === 'reviewer' || !requireActiveBillingAccess(profile).ok) return fail('Workspace access required.', 403)
    if (b.op === 'identity') return reply({ organizationID: org, userID: user, name: profile.organization.name })
    if (org !== b.organizationID || user !== b.userID) return fail('Workspace changed. Sign in with the linked account.', 403)
    const db = await createClient()
    const owned = () => db.from('documentation_sessions')
      .select('id,title,customer_name,created_at,updated_at,status,review_status,offline_client_id,workflow_template_id')
      .eq('organization_id', org).eq('created_by', profile.id).is('deleted_at', null).is('archived_at', null)
    // Capture edits do not necessarily touch the parent session timestamp.
    const index = (archived = false) => {
      const query = db.from('documentation_sessions')
      .select('id,title,updated_at,status,review_status,documentation_items!documentation_items_session_scope_fkey(id,updated_at,deleted_at),capture_items!capture_items_documentation_session_id_fkey(id,updated_at,deleted_at)')
      .eq('organization_id',org).eq('created_by',profile.id).is('deleted_at',null)
      return archived ? query.not('archived_at','is',null) : query.is('archived_at',null)
    }
    type Stamp = {id:string;updated_at:string|null;deleted_at:string|null}
    const version = (row: {updated_at:string|null;status:string;review_status:string;documentation_items:Stamp[];capture_items:Stamp[]}) => {
      const stamps = (items: Stamp[]) => items.map(i => [i.id,i.updated_at,i.deleted_at]).sort()
      return createHash('sha256').update(JSON.stringify([row.updated_at,row.status,row.review_status,
        stamps(row.documentation_items),stamps(row.capture_items)])).digest('hex')
    }
    const modified = (row: Parameters<typeof version>[0]) =>
      [...row.documentation_items, ...row.capture_items].reduce((latest, item) =>
        Math.max(latest, Date.parse(item.updated_at ?? '') || 0, Date.parse(item.deleted_at ?? '') || 0),
        Date.parse(row.updated_at ?? '') || 0) || undefined
    if (b.op === 'finals' || b.op === 'list' || b.op === 'archived') {
      // A partial index must never be treated as proof an offline PDF was deleted.
      const sessions = []
      for (let offset = 0; ; offset += 100) {
        const query = b.op === 'archived' ? index(true) : b.op === 'finals'
          ? index().or('review_status.eq.ready_for_delivery,status.eq.finalized')
          : index().eq('status','capturing').eq('review_status','draft').is('workflow_template_id',null)
        const {data,error} = await query.order('created_at',{ascending:false}).order('id').range(offset,offset+99)
        if (error) return unavailable()
        sessions.push(...data.map(s=>({id:s.id,title:s.title,version:version(s),modified:modified(s)})))
        if (data.length < 100) break
      }
      if (b.op==='list') {
        const signed=await signedArchive(db,profile,sessions.map(row=>row.id))
        return reply({sessions:sessions.map(row=>signed.has(row.id)?{...row,signed:true}:row)})
      }
      return reply({sessions})
    }
    const sid = b.session
    if (!sid) return fail('Missing session.',400)
    if (b.op === 'archive' || b.op === 'restore') {
      const restoring = b.op === 'restore'
      const current = await index(restoring).eq('id',sid).maybeSingle()
      if (current.error) return unavailable()
      if (!current.data?.updated_at || version(current.data) !== b.version) return conflict()
      const now = new Date().toISOString()
      const update = db.from('documentation_sessions')
        .update({archived_at:restoring ? null : now,updated_at:now})
        .eq('id',sid).eq('organization_id',org).eq('created_by',profile.id)
        .eq('updated_at',current.data.updated_at).is('deleted_at',null)
      const result = await (restoring ? update.not('archived_at','is',null) : update.is('archived_at',null))
        .select('id').maybeSingle()
      if (result.error) return unavailable()
      if (!result.data) return conflict()
      revalidateReportWorkflow(sid)
      return reply({archived:!restoring})
    }
    const lookup = () => owned().eq('id',sid).maybeSingle()
    let found = await lookup()
    if (found.error) return unavailable()
    if (b.op === 'delete') {
      // A retry after a lost response or a never-uploaded device draft is a no-op.
      if (!found.data) return reply({deleted:true})
      const current = await index().eq('id',sid).maybeSingle()
      if (current.error) return unavailable()
      if (!current.data || !found.data.updated_at || b.version !== version(current.data)) return conflict()
      const now = new Date().toISOString()
      const result = await createAdminClient().from('documentation_sessions')
        .update({deleted_at:now, updated_at:now}).eq('id',sid)
        .eq('organization_id',org).eq('created_by',profile.id)
        .eq('updated_at',found.data.updated_at).is('deleted_at',null).is('archived_at',null)
        .select('id').maybeSingle()
      if (result.error) return unavailable()
      if (!result.data) return conflict()
      revalidateReportWorkflow(sid)
      return reply({deleted:true})
    }
    const offlineID = 'cred-ios:' + sid
    if (b.op === 'open' && !found.data && b.title && b.date) {
      const { error } = await db.from('documentation_sessions').insert({
        id:sid, title:b.title, customer_name:b.customer || null, session_type:'General Evidence Report',
        session_metadata:{customer_client:b.customer || ''}, created_at:new Date(b.date).toISOString(),
        offline_client_id:offlineID, status:'capturing', created_by:profile.id, organization_id:org,
      })
      if (error && error.code !== '23505') return unavailable()
      found = await lookup()
    }
    const session = found.data
    if (!session || (b.op === 'open' && session.offline_client_id !== offlineID)) return conflict()
    // Approved originals are read-only. Revisions must sync as new sessions.
    const final = session.status === 'finalized' || session.review_status === 'ready_for_delivery'
    if (b.op === 'revision' && !final) return conflict()
    const copying = final && (b.op === 'revision' || b.op === 'download')
    if (!copying && (session.status !== 'capturing' || session.review_status !== 'draft' || session.workflow_template_id)) {
      return fail('This web inspection is locked or requires its web workflow.')
    }
    const bucket = db.storage.from('documentation-captures')
    const prefix = `organizations/${org}/sessions/${sid}/captures/`
    const path = (file: z.infer<typeof media>) => prefix + 'ios-' + file.id + '-' + file.digest + (file.video ? '.mp4' : '.jpg')
    const allowed = async (files: z.infer<typeof media>[]) => validateCaptureBillingAccess(sid,
      files.map(f => ({ size:f.size, mimeType:f.video ? 'video/mp4' : 'image/jpeg' })))
    if ((b.op === 'upload' || b.op === 'videoUpload') && b.file) {
      if ((b.op === 'videoUpload') !== !!b.file.video || (b.file.video && b.file.size > 48*1024*1024)) return conflict()
      const access = await allowed([b.file])
      if (!access.ok) return fail(access.error || 'Storage limit reached.',403)
      const key = path(b.file)
      const info = await bucket.info(key)
      if (info.data) return info.data.size === b.file.size ? reply({ exists:true }) : conflict()
      const signed = await bucket.createSignedUploadUrl(key, { upsert:false })
      if (signed.error) return unavailable()
      return reply({ url:signed.data.signedUrl })
    }
    const rows = () => db.from('capture_items')
      .select('id,documentation_item_id,attachment_order,technician_note,severity,note_source,storage_path,source_metadata,thumbnail_path,mime_type,file_size_bytes,captured_at,updated_at,report_order,include_in_report,type,content_hash_sha256,evidence_review_status')
      .eq('organization_id',org).eq('documentation_session_id',sid).is('deleted_at',null)
    if (b.op === 'download' && b.photo) {
      const { data: photo } = await rows().eq('id',b.photo).maybeSingle()
      if (!photo?.storage_path?.startsWith(prefix) || !photo.include_in_report ||
          photo.evidence_review_status === 'excluded') return conflict()
      if (copying) {
        const group = await db.from('documentation_items').select('id,review_status,include_in_report')
          .eq('organization_id',org).eq('documentation_session_id',sid).eq('id',photo.documentation_item_id)
          .is('deleted_at',null).maybeSingle()
        if (group.error || !group.data?.include_in_report || group.data.review_status === 'excluded') return conflict()
        // Copy the visible image into the new revision. The signed source keeps its untouched original.
        const key = photo.mime_type!=='video/mp4' && photo.thumbnail_path?.startsWith(prefix+'markup-'+photo.id+'-') ? photo.thumbnail_path : photo.storage_path
        const info = await bucket.info(key)
        if (info.error || !(photo.mime_type==='video/mp4' ? info.data.contentType==='video/mp4' : info.data.contentType?.startsWith('image/')) || !info.data.size ||
            info.data.size > 50*1024*1024) return conflict()
        const signed = await bucket.createSignedUrl(key,120)
        if (signed.error) return unavailable()
        let digest = photo.content_hash_sha256
        if (key !== photo.storage_path || !digest) {
          const file = await bucket.download(key)
          if (file.error || !file.data || file.data.size !== info.data.size) return unavailable()
          digest = createHash('sha256').update(Buffer.from(await file.data.arrayBuffer())).digest('hex')
        }
        return reply({url:signed.data.signedUrl,size:info.data.size,digest})
      }
      if (photo.mime_type !== 'video/mp4' && !photo.mime_type?.startsWith('image/')) return conflict()
      const signed = await bucket.createSignedUrl(photo.storage_path,120)
      if (signed.error) return unavailable()
      return reply({url:signed.data.signedUrl,size:photo.file_size_bytes,digest:photo.content_hash_sha256})
    }
    if (copying && b.op !== 'revision') return conflict()
    const groups = await db.from('documentation_items').select('id,item_kind,title,item_order,include_in_report,review_status,client_item_id')
      .eq('organization_id',org).eq('documentation_session_id',sid).is('deleted_at',null).order('item_order').limit(501)
    const captures = await rows().order('attachment_order').limit(501)
    if (groups.error || captures.error) return unavailable()
    if (groups.data.length > 500 || captures.data.length > 500) return conflict()
    if (copying) {
      const hidden = new Set(groups.data.filter(g=>!g.include_in_report || g.review_status==='excluded').map(g=>g.id))
      groups.data = groups.data.filter(g=>!hidden.has(g.id))
      captures.data = captures.data.filter(c=>c.include_in_report && c.evidence_review_status !== 'excluded' &&
        !hidden.has(c.documentation_item_id))
    }
    if (
        groups.data.some(g => !g.include_in_report || g.review_status === 'excluded') ||
        captures.data.some(c => !c.include_in_report || c.evidence_review_status === 'excluded' ||
          !groups.data.some(g => g.id === c.documentation_item_id) ||
          (c.storage_path ? !((c.mime_type==='video/mp4' && videoMetadata.safeParse(c.source_metadata).success) || c.mime_type?.startsWith('image/') || (copying && !c.mime_type && c.type === 'photo')) : c.type !== 'text_note'))) {
      return fail('This session includes excluded or unsupported evidence. Continue on the web.')
    }
    if (!b.supportsVideo && captures.data.some(c=>c.mime_type==='video/mp4')) {
      return fail('Update CRED to open this inspection with video evidence.',422)
    }
    const entries = groups.data.flatMap(g => {
      const attachments = captures.data.filter(c => c.documentation_item_id === g.id)
      const first = attachments[0]
      if (!first) return []
      return [{ id:g.id, name:g.title || '', note:first.technician_note || '', severity:first.severity,
        at:Date.parse(first.captured_at), form:g.item_kind === 'document', voice:first.note_source === 'voice',
        photos:attachments.filter(c => c.storage_path && c.mime_type!=='video/mp4').map(c => c.id),
        videos:attachments.filter(c=>c.mime_type==='video/mp4').map(c=>({
          id:c.id,key:videoMetadata.parse(c.source_metadata).playbackKey
        })), version:first.updated_at }]
    })
    if (b.op === 'revision') {
      if (!entries.length) return conflict()
      return reply({id:sid,title:session.title,customer:session.customer_name || '',
        date:Date.parse(session.created_at || '') || 0,items:entries})
    }
    const revision = evidenceRevision(session,groups.data,captures.data)
    if (['prepare','approve','retrieve'].includes(b.op)) {
      if (!entries.length) return conflict()
      const result = await signedAction(db,profile,sid,revision,b.op,b.approval,b.baseID,b.assetVersion)
      if (!result) return conflict()
      return reply(result, 'error' in result ? ('code' in result && result.code === 'free_report_limit' ? 402 : 403) : 200)
    }
    if (b.op === 'open' || b.op === 'read') {
      const last = await latest(org,sid)
      const approval = last?.revision === revision ? receipt(last) : null
      return reply({ revision, approval, id:sid, title:session.title, customer:session.customer_name || '',
        date:Date.parse(session.created_at || '') || 0, items:entries })
    }
    const v = b.value
    if (!v || b.op !== (v.videos.length ? 'videoPut' : 'put') || (v.form && v.videos.length) ||
        (!v.note.trim() && !v.photos.length && !v.videos.length) ||
        new Set([...v.photos,...v.videos.map(c=>c.id)]).size !== v.photos.length+v.videos.length) {
      return fail('Invalid observation.',422)
    }
    const existing = entries.find(e => e.id === v.id)
    const group = groups.data.find(g => g.id === v.id)
    if (group && (group.review_status !== 'unreviewed' || (group.title || '') !== v.name)) return conflict()
    if (existing && (existing.version !== b.version || existing.form !== v.form ||
        !existing.photos.every((p,i) => p === v.photos[i]) || !existing.videos.every((c,i)=>c.id===v.videos[i]?.id && c.key===v.videos[i]?.key) ||
        (!existing.photos.length && !existing.videos.length && v.photos.length))) return conflict()
    if (!existing && b.version) return conflict()
    const more = [
      ...v.photos.slice(existing?.photos.length ?? 0).map(id=>({id,video:false})),
      ...v.videos.slice(existing?.videos.length ?? 0).map(c=>({id:c.id,video:true}))
    ]
    const files = b.files ?? []
    if (more.length !== files.length || more.some((p,i) => files[i].id !== p.id || !!files[i].video !== p.video || (p.video && files[i].size>48*1024*1024))) return conflict()
    const access = await allowed(files)
    if (!access.ok) return fail(access.error || 'Storage limit reached.',403)
    for (const f of files) {
      const info = await bucket.info(path(f))
      if (info.error || info.data.size !== f.size || info.data.contentType !== (f.video ? 'video/mp4' : 'image/jpeg')) return conflict()
      const object = await bucket.download(path(f))
      if (object.error) return unavailable()
      const bytes = Buffer.from(await object.data.arrayBuffer())
      if (createHash('sha256').update(bytes).digest('hex') !== f.digest) return conflict()
      if (f.video && !validMovie(bytes)) return fail('CRED could not verify this video. Keep the original and try exporting a new MP4 up to 60 seconds long.',422)
      if (!f.video && (bytes[0] !== 255 || bytes[1] !== 216)) return conflict()
    }
    const current = await lookup()
    if (current.error || current.data?.status !== 'capturing' || current.data.review_status !== 'draft') return conflict()
    const scope = { organization_id:org, documentation_session_id:sid }
    if (!group) {
      const { error } = await db.from('documentation_items').insert({ ...scope, id:v.id, client_item_id:'ios:'+v.id,
        item_kind:v.form ? 'document' : files.length ? 'observation' : 'note', title:v.name || null,
        item_order:Math.max(0,...groups.data.map(g => g.item_order))+1, description:v.note || null })
      if (error) return error.code === '23505' ? conflict() : unavailable()
    }
    const primary = captures.data.find(c => c.documentation_item_id === v.id)
    if (primary && existing && (existing.note !== v.note || existing.severity !== (v.severity ?? null))) {
      const result = await db.from('capture_items').update({technician_note:v.note || null,
        severity:v.severity ?? null, note_source:v.voice ? 'voice' : 'edited', updated_at:new Date().toISOString()})
        .match(scope).eq('id',primary.id).eq('updated_at',existing.version).is('deleted_at',null).select('id').maybeSingle()
      if (result.error) return unavailable()
      if (!result.data) return conflict()
    }
    if (files.length || !existing) {
      const order = Math.max(0,...captures.data.map(c => c.report_order || 0))
      const additions: Database['public']['Tables']['capture_items']['Insert'][] = (files.length ? files : [null]).map((f,i) => {
        const position = captures.data.filter(c=>c.documentation_item_id===v.id).length+i+1
        const note = position === 1 ? v.note || null : null
        return { ...scope, id:f?.id ?? v.id, documentation_item_id:v.id, attachment_order:position,
          attachment_kind:!f ? 'note' : v.form ? 'document' : position === 1 ? 'primary' : 'supporting',
          type:!f ? 'text_note' : f.video ? 'video' : v.form ? 'document' : 'photo',
          media_kind:!f ? 'note' : f.video ? 'video' : 'image',
          ...(f?.video ? {source_metadata:{playbackKey:v.videos.find(c=>c.id===f.id)!.key}} : {}),
          captured_at:new Date(v.at).toISOString(), technician_note:note, note_source:v.voice ? 'voice' : 'manual',
          transcript_status:note ? 'completed' : 'not_started', transcript:v.voice ? note : null,
          severity:position === 1 ? v.severity ?? null : null, report_order:order+i+1,
          ai_status:f ? 'needs_review' : 'extracted', processing_status:'saved',
          storage_path:f ? path(f) : null, original_filename:f ? f.id+(f.video ? '.mp4' : '.jpg') : null,
          mime_type:!f ? null : f.video ? 'video/mp4' : 'image/jpeg', file_size_bytes:f?.size ?? null, content_hash_sha256:f?.digest ?? null }
      })
      const inserted = await db.from('capture_items').insert(additions)
      if (inserted.error) return inserted.error.code === '23505' ? conflict() : unavailable()
      const usage = {supabase:db,organizationId:org,createdBy:profile.id,metadata:{session_id:sid,item_id:v.id}}
      await recordUsageEvent({...usage,eventType:'capture_uploaded',quantity:additions.length})
      if (files.length) await recordUsageEvent({...usage,eventType:'storage_bytes_added',quantity:files.reduce((n,f)=>n+f.size,0)})
    }
    if (await invalidateReportApprovalForSessionId(db,org,sid)) return unavailable()
    revalidateReportWorkflow(sid)
    return reply({ok:true})
  } catch { return unavailable() }
}
