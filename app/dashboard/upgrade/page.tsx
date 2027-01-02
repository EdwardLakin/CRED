import Link from 'next/link'
import { redirect } from 'next/navigation'
import { reportUsage } from '@/features/billing/report-usage'
import { requireSessionWorkspace } from '@/features/sessions/data'

export default async function UpgradePage({ searchParams }: { searchParams: Promise<{ draft?: string }> }) {
  const { profile, supabase } = await requireSessionWorkspace()
  if (!profile.personal) redirect('/dashboard')
  const { draft } = await searchParams
  const usage = await reportUsage(supabase, profile)
  const resume = draft && /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(draft)
    ? '/dashboard/sessions/' + draft + '/approve' : '/dashboard'
  return <main className="page-shell dashboard-shell">
    <section className="card stack">
      <p className="eyebrow">Individual plan</p>
      {!usage ? <h1>Report usage is temporarily unavailable</h1> :
        usage.plan === 'pro' ? <h1>You have CRED Pro</h1> : <>
          <h1>{usage.freeReportsRemaining ? 'Your first three reports are free' : 'You’ve completed your three free reports'}</h1>
          <p>{usage.freeReportsRemaining} of {usage.freeReportLimit} remaining across your devices. Offline reports count when synced.</p>
          <p>Drafts and photos stay available. Opening or exporting the same completed report again uses no extra credit. Deleting a report doesn’t restore a credit.</p>
          <h2>CRED Pro</h2>
          <p>Complete unlimited standard reports with a monthly or annual subscription.</p>
          <p>{usage.preview ? 'During preview you can continue completing reports at no charge.' :
            usage.canFinalizeNewReport ? 'Use your remaining free reports before subscribing.' :
            'Your draft is saved. Completing another new report requires Pro.'}</p>
          <p className="muted">Purchases aren’t available yet.</p>
        </>}
      <Link className="button button-primary touch-target" href={resume}>{resume === '/dashboard' ? 'Back to inspections' : 'Return to draft'}</Link>
      <Link href="/dashboard/sessions?filter=completed">Open completed inspections</Link>
    </section>
  </main>
}
