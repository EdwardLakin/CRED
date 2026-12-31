import { createHash } from 'node:crypto'
import { z } from 'zod'
import type { SignedReportRow } from '@/lib/supabase/database.types'

const hash = z.string().regex(/^[0-9a-f]{64}$/)
export const approvalInput = z.object({
  id: z.uuid().transform(id => id.toLowerCase()),
  revision: hash, signer: z.string().trim().min(1).max(200),
  signedAt: z.int().positive().max(8640000000000000),
  pdfHash: hash, inkHash: hash,
  pdfSize: z.int().positive().max(52428800), inkSize: z.int().min(100).max(2097152),
})
export type Approval = z.infer<typeof approvalInput>
export const signedBucket = 'cred-signed-reports'
export const digest = (data: string | Buffer) => createHash('sha256').update(data).digest('hex')

// Project only evidence, never background classification or processing timestamps.
export function evidenceRevision(session: {id:string;title:string;customer_name:string|null},
  groups: {id:string;title:string|null;item_kind:string;item_order:number;include_in_report:boolean;review_status:string}[],
  rows: {id:string;documentation_item_id:string;attachment_order:number;report_order:number|null;technician_note:string|null;
    mime_type?:string|null;source_metadata?:unknown;storage_path:string|null;content_hash_sha256:string|null;severity:string|null;captured_at:string;
    include_in_report:boolean;evidence_review_status:string}[]) {
  const byID = (a:{id:string},b:{id:string}) => a.id.localeCompare(b.id)
  return digest(JSON.stringify([session.id,session.title,session.customer_name,
    [...groups].sort(byID).map(g=>[g.id,g.title,g.item_kind,g.item_order,g.include_in_report,g.review_status]),
    [...rows].sort(byID).map(c=>[c.id,c.documentation_item_id,c.attachment_order,c.report_order,c.technician_note,
      c.storage_path,c.content_hash_sha256,c.severity,c.captured_at,c.include_in_report,c.evidence_review_status,
      // Preserve the exact hash projection of pre-video reports.
      ...(c.mime_type==='video/mp4' ? [z.object({playbackKey:z.uuid()}).parse(c.source_metadata).playbackKey] : [])
    ])]))
}

export function receipt(r:SignedReportRow): Approval {
  return {id:r.id,revision:r.revision,signer:r.signer,signedAt:Date.parse(r.signed_at),
    pdfSize:r.pdf_size,pdfHash:r.pdf_hash,inkSize:r.ink_size,inkHash:r.ink_hash}
}

export function objectKey(org:string, sid:string, a:Approval, part:'pdf'|'ink') {
  return [org,sid,a.id,part==='pdf' ? a.pdfHash+'.pdf' : a.inkHash+'.png'].join('/')
}

export function checkBytes(data:Buffer, a:Approval, part:'pdf'|'ink') {
  if (part==='pdf') return data.length===a.pdfSize && digest(data)===a.pdfHash &&
    data.subarray(0,5).toString()==='%PDF-' && data.subarray(-1024).includes('%%EOF')
  return data.length===a.inkSize && digest(data)===a.inkHash &&
    data.subarray(0,8).toString('hex')==='89504e470d0a1a0a'
}
