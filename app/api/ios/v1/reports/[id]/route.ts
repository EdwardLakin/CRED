import { z } from 'zod'
import { getCurrentProfile } from '@/features/auth/server'
import { requireActiveBillingAccess } from '@/features/billing'
import { createClient } from '@/lib/supabase/server'
import { createAdminClient } from '@/lib/supabase/admin'
import { currentRevision, latest } from '@/features/ios/signed'
import { checkBytes, objectKey, receipt, signedBucket } from '@/features/ios/receipt'

export async function GET(request:Request,{params}:{params:Promise<{id:string}>}) {
  const {id} = await params
  const profile = await getCurrentProfile()
  const headers = {'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}
  if (!profile || !requireActiveBillingAccess(profile).ok || !z.uuid().safeParse(id).success)
    return new Response(null,{status:403,headers})
  const org = profile.organization_id
  const db = await createClient()
  const row = await latest(org,id)
  if (!row || new URL(request.url).searchParams.get('copy')!==row.id ||
      row.revision!==await currentRevision(db,org,id)) return new Response(null,{status:409,headers})
  const a = receipt(row)
  const file = await createAdminClient().storage.from(signedBucket).download(objectKey(org,id,a,'pdf'))
  if (!file.data || !checkBytes(Buffer.from(await file.data.arrayBuffer()),a,'pdf'))
    return new Response(null,{status:409,headers})
  return new Response(file.data,{headers:{...headers,'Content-Type':'application/pdf',
    'Content-Disposition':`attachment; filename="CRED-${id.slice(0,8)}-signed.pdf"`}})
}
