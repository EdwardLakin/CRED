import { NextResponse } from 'next/server'
import { getCurrentProfile } from '@/features/auth/server'
import { createClient } from '@/lib/supabase/server'
import { reportUsage } from '@/features/billing/report-usage'

const headers = { 'Cache-Control': 'private, no-store' }

// Status for web and native clients. Only the DB finalization transaction is
// authoritative; this endpoint neither consumes credits nor grants access.
export async function GET() {
  const profile = await getCurrentProfile()
  if (!profile) return NextResponse.json({ error: 'Sign in to CRED.' }, { status: 401, headers })

  if (!profile.personal) return NextResponse.json({ mode: 'legacy' }, { headers })
  const usage = await reportUsage(await createClient(), profile)
  if (!usage) return NextResponse.json({ error: 'Report allowance unavailable.' }, { status: 503, headers })
  return NextResponse.json({ ...usage, userID: profile.user_id, organizationID: profile.organization_id }, { headers })
}
