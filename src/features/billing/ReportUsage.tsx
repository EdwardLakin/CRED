import Link from 'next/link'
import { reportUsage } from './report-usage'
import { requireSessionWorkspace } from '@/features/sessions/data'

export async function ReportUsage({ workspace, completed = false }: {
  workspace: Awaited<ReturnType<typeof requireSessionWorkspace>>
  completed?: boolean
}) {
  if (!workspace.profile.personal) return null
  const usage = await reportUsage(workspace.supabase, workspace.profile)
  if (!usage) return <p role="status">Report usage is temporarily unavailable.</p>
  if (usage.plan === 'pro') return <p className="eyebrow">CRED Pro</p>
  const exhausted = usage.freeReportsRemaining === 0
  return <section aria-label="Free report usage" className="card">
    <p className="eyebrow">CRED Free</p>
    <strong>{usage.freeReportsUsed} of {usage.freeReportLimit} free reports completed</strong>
    <progress aria-label="Free reports used" style={{display:'block', width:'100%', margin:'0.6rem 0', accentColor:'#1454ef'}}
      max={usage.freeReportLimit} value={usage.freeReportsUsed} />
    {exhausted && <p>{completed && 'Your completed report is available. '}
      {usage.preview ? 'Preview access lets you keep completing reports for free.' : 'You can still capture evidence, save drafts and open completed reports.'}
    </p>}
    <Link href="/dashboard/upgrade">{exhausted ? 'View CRED Pro' : 'How free reports work'}</Link>
  </section>
}
