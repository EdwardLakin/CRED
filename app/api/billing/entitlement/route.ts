import { NextResponse } from 'next/server'
import { getCurrentProfile } from '@/features/auth/server'
import { createClient } from '@/lib/supabase/server'
import { summarizeIndividualEntitlement } from '@/features/billing/individual-entitlement'

const headers = { 'Cache-Control': 'private, no-store' }

// Status for web and native clients. Only the DB finalization transaction is
// authoritative; this endpoint neither consumes credits nor grants access.
export async function GET() {
  const profile = await getCurrentProfile()
  if (!profile) return NextResponse.json({ error: 'Sign in to CRED.' }, { status: 401, headers })

  const db = await createClient()
  const { data: account, error } = await db.from('individual_report_accounts')
    .select('pro_access_until, preview')
    .eq('owner_user_id', profile.user_id)
    .eq('organization_id', profile.organization_id)
    .maybeSingle()
  if (error) return NextResponse.json({ error: 'Report allowance unavailable.' }, { status: 503, headers })
  if (!account) return NextResponse.json({ mode: 'legacy' }, { headers })

  const result = await db.from('individual_report_completions')
    .select('report_id', { count: 'exact', head: true })
    .eq('owner_user_id', profile.user_id)
    .eq('kind', 'free')
  if (result.error || result.count === null) return NextResponse.json({ error: 'Report allowance unavailable.' }, { status: 503, headers })

  const status = summarizeIndividualEntitlement(result.count, account.pro_access_until)
  return NextResponse.json({ ...status, preview: account.preview,
    canFinalizeNewReport: account.preview || status.canFinalizeNewReport }, { headers })
}
