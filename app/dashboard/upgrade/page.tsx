import Link from 'next/link'
import { redirect } from 'next/navigation'
import { reportUsage } from '@/features/billing/report-usage'
import { requireSessionWorkspace } from '@/features/sessions/data'
import { accountFor } from '@/features/billing/pro'
import { billing } from './actions'

export default async function UpgradePage({
  searchParams,
}: {
  searchParams: Promise<{ draft?: string; billing?: string }>
}) {
  const { profile, supabase } = await requireSessionWorkspace()
  if (!profile.personal) redirect('/dashboard/billing')
  const { draft, billing: status } = await searchParams
  const usage = await reportUsage(supabase, profile)
  const account = await accountFor(profile.user_id)
  const resume =
    draft && /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(draft)
      ? '/dashboard/sessions/' + draft + '/approve'
      : '/dashboard'
  return (
    <main className="page-shell dashboard-shell">
      <section className="card stack">
        <p className="eyebrow">Individual subscription</p>
        {status === 'error' && (
          <p role="alert">Billing is temporarily unavailable. Try again in a few minutes.</p>
        )}
        {status === 'cancelled' && (
          <p role="status">Checkout cancelled. Your reports are still available.</p>
        )}
        {!usage ? (
          <h1>Report usage is temporarily unavailable</h1>
        ) : usage.plan === 'pro' ? (
          <>
            <h1>CRED Pro</h1>
            <p>
              Unlimited standard reports. Current period ends{' '}
              {new Date(usage.proAccessUntil!).toLocaleDateString('en-CA')}.
            </p>
          </>
        ) : (
          <>
            <h1>
              {usage.freeReportsRemaining
                ? 'Your first three reports are free'
                : 'You’ve completed your three free reports'}
            </h1>
            <p>
              {usage.freeReportsRemaining} of {usage.freeReportLimit} remaining across your devices.
              Offline reports count when synced.
            </p>
            <p>
              Drafts and photos stay available. Reopening or exporting a completed report uses no extra
              credit. Deleting a report doesn’t restore a credit.
            </p>
            {status === 'success' || status === 'existing' ? (
              <p role="status">
                We’re confirming your subscription. Refresh access before starting another checkout.
              </p>
            ) : (
              <>
                <h2>CRED Pro</h2>
                <p>
                  Complete unlimited standard reports. Prices are in Canadian dollars. Your subscription
                  renews automatically until you cancel. Cancellation takes effect at the end of your
                  paid period.
                </p>
                <form action={billing} className="form-stack">
                  <button className="button button-primary" name="interval" value="month">
                    Subscribe for $19.99 monthly
                  </button>
                  <button className="button button-secondary" name="interval" value="year">
                    Subscribe for $199.99 annually
                  </button>
                </form>
              </>
            )}
          </>
        )}
        {account.pro_customer && (
          <form action={billing} className="form-stack">
            <button className="button button-secondary" name="interval" value="manage">
              Manage subscription
            </button>
            <button className="button button-secondary" name="interval" value="refresh">
              Refresh access
            </button>
          </form>
        )}
        <Link href={resume}>{resume === '/dashboard' ? 'Back to inspections' : 'Return to draft'}</Link>
        <Link href="/dashboard/sessions?filter=completed">Open completed inspections</Link>
      </section>
    </main>
  )
}
