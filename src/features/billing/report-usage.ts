import type { CurrentProfile } from '@/features/auth/server'
import type { createClient } from '@/lib/supabase/server'
import { summarizeIndividualEntitlement } from './individual-entitlement'

export async function reportUsage(db: Awaited<ReturnType<typeof createClient>>, profile: CurrentProfile) {
  if (!profile.personal) return null
  const { count, error } = await db.from('individual_report_completions')
    .select('report_id', { count: 'exact', head: true })
    .eq('owner_user_id', profile.user_id).eq('kind', 'free')
  if (error || count === null) return null
  return summarizeIndividualEntitlement(count, profile.personal.pro_access_until, new Date(), profile.personal.preview)
}
