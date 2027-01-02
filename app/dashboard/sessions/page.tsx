import Link from 'next/link'
import { InspectionTabs } from '@/features/sessions/components/InspectionTabs'
import { inspectionIndex, normalizeFilter } from '@/features/sessions/inspection-index'

import { EmptyState, SessionCard } from '@/features/sessions'
import { createQuickCaptureSession } from '@/features/sessions/actions'
import { requireSessionWorkspace } from '@/features/sessions/data'
import { loadCurrentReportDraftsBySession } from '@/features/sessions/report-title-data'

function getItemCounts(items: Array<{ documentation_session_id: string }> | null) {
  const itemCountBySession = new Map<string, number>()

  for (const item of items ?? []) {
    itemCountBySession.set(
      item.documentation_session_id,
      (itemCountBySession.get(item.documentation_session_id) ?? 0) + 1,
    )
  }

  return itemCountBySession
}

export default async function SessionsPage({ searchParams }: { searchParams: Promise<{ q?: string; filter?: string; page?: string }> }) {
  const { q, filter, page } = await searchParams
  const currentPage = Math.max(1,Math.min(100000,Math.floor(Number(page)||1)))
  const offset = (currentPage-1)*40
  const sessionFilter = normalizeFilter(filter)
  const searchTerm = q?.trim() ?? ''
  const querySearchTerm = searchTerm.replace(/[%,]/g, ' ').trim()
  const { supabase, profile } = await requireSessionWorkspace()

  const {groups,signed,hasNext,sessions:sessionResults} = await inspectionIndex(
    {supabase,profile}, querySearchTerm, sessionFilter, offset)
  const pageURL=(n:number)=>'/dashboard/sessions?'+new URLSearchParams({filter:sessionFilter,q:searchTerm,page:String(n)})
  const sessionIds = sessionResults.map((session) => session.id)
  const { data: items } = sessionIds.length > 0
    ? await supabase
        .from('documentation_items')
        .select('documentation_session_id')
        .eq('organization_id', profile.organization_id)
        .in('documentation_session_id', sessionIds)
        .eq('item_kind', 'observation')
        .is('deleted_at', null)
    : { data: null }
  const itemCountBySession = getItemCounts(items)
  const reportDraftBySession = await loadCurrentReportDraftsBySession(
    (organizationId, ids) =>
      supabase
        .from('ai_report_drafts')
        .select('id, documentation_session_id, title, header_fields, generated_at, created_at')
        .eq('organization_id', organizationId)
        .in('documentation_session_id', ids)
        .order('generated_at', { ascending: false }),
    profile.organization_id,
    sessionIds,
  )

  return (
    <main className="page-shell dashboard-shell">
      <div className="section-header page-header">
        <div>
          <h1>Inspections</h1>
          <p className="muted">Open a session and keep moving: capture, review, approve, export.</p>
        </div>
        <div className="page-actions">
          <form action={createQuickCaptureSession}>
            <button className="button button-primary touch-target">New Session</button>
          </form>
          <Link href="/dashboard" className="button button-secondary touch-target">
            Dashboard
          </Link>
        </div>
      </div>

      <InspectionTabs groups={groups} filter={sessionFilter} search={searchTerm} />

      <form action="/dashboard/sessions" className="search-card">
        <input type="hidden" name="filter" value={sessionFilter} />
        <label className="label" htmlFor="q">
          Find a session
        </label>
        <div className="search-row">
          <input id="q" name="q" type="search" defaultValue={searchTerm} placeholder="Search by Report ID, title, customer, asset, VIN" className="input" />
          <button className="button button-primary touch-target">Search</button>
        </div>
      </form>

      {sessionResults.length > 0 ? (
        <div className="session-list-grid">
          {sessionResults.map((session) => (
            <SessionCard
              signedCopy={signed.get(session.id)}
              key={session.id}
              session={session}
              evidenceCount={itemCountBySession.get(session.id) ?? 0}
              showOperationalAction
              showArchiveAction
              showManagementActions
              timeZone={profile.timezone}
              currentReport={reportDraftBySession.get(session.id)}
            />
          ))}
        </div>
      ) : (hasNext || currentPage>1) ? (
        <p>No matching inspections on this page. Try another page or search all inspections.</p>
      ) : (
        <EmptyState
          title={searchTerm ? 'No matching sessions' : sessionFilter === 'archived' ? 'No archived sessions' : sessionFilter === 'completed' ? 'No completed sessions' : sessionFilter === 'active' ? 'No inspections in progress' : 'No inspections yet'}
          description={searchTerm ? 'Try a different search or start a new session.' : sessionFilter === 'archived' ? 'Archived sessions will appear here.' : sessionFilter === 'completed' ? 'Approved and exported sessions will appear here.' : 'Press New Session and start adding items.'}
          actionHref="/dashboard/sessions/new"
          actionLabel="New Session"
        />
      )}
      {(currentPage>1 || hasNext) && <nav className="page-actions" aria-label="Inspection pages">
        {currentPage>1&&<Link href={pageURL(currentPage-1)}>Newer inspections</Link>}
        <span>Page {currentPage}</span>
        {hasNext&&<Link href={pageURL(currentPage+1)}>Older inspections</Link>}
      </nav>}
    </main>
  )
}
