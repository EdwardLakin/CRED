import Link from 'next/link'

import type { DocumentationSession } from '../types'
import { formatDateTime } from '../utils'
import { archiveDocumentationSession, restoreDocumentationSession } from '../actions'
import { getSessionOperationalAction, getSessionWorkflowStatus } from '../status'
import { getSessionPrimaryTitle, getSessionSecondarySummary, type SessionCardTitleDraft } from '../display'
import { DeleteSessionButton } from './DeleteSessionButton'

function canArchiveFromCard(session: DocumentationSession) {
  return !session.archived_at
}

export function SessionCard({
  session,
  signedCopy,
  evidenceCount,
  showOperationalAction = false,
  showArchiveAction = false,
  showManagementActions = false,
  timeZone,
  currentReport,
}: {
  session: DocumentationSession
  signedCopy?: string
  evidenceCount?: number
  showOperationalAction?: boolean
  showArchiveAction?: boolean
  showManagementActions?: boolean
  timeZone?: string | null
  currentReport?: SessionCardTitleDraft
}) {
  const action = showOperationalAction ? getSessionOperationalAction(session) : null
  const href = signedCopy ? `/dashboard/sessions/${session.id}/report` : action?.href ?? `/dashboard/sessions/${session.id}`
  const status = getSessionWorkflowStatus(session)
  const label = signedCopy ? 'Completed · Signed PDF' : status === 'finalized' ? 'Completed'
    : status === 'archived' ? 'Archived' : status === 'review' ? 'In Progress · Review' : 'In Progress'
  const createdValue = formatDateTime(session.created_at, timeZone)
  const updatedValue = formatDateTime(session.updated_at ?? session.created_at, timeZone)
  const evidenceLabel = evidenceCount === undefined ? 'Not available' : `${evidenceCount} item${evidenceCount === 1 ? '' : 's'}`
  const isArchived = Boolean(session.archived_at)
  const archiveAction = archiveDocumentationSession.bind(null, session.id)
  const restoreAction = restoreDocumentationSession.bind(null, session.id)
  const primaryTitle = getSessionPrimaryTitle(session, currentReport)
  const secondarySummary = getSessionSecondarySummary(session, evidenceCount, timeZone)
  const renderArchiveAction = showArchiveAction && (isArchived || canArchiveFromCard(session))

  return (
    <article className="session-card session-card-shell">
      <Link href={href} className="session-card-link">
        <div className="session-card-header">
          <div className="session-card-title-block">
            <h3>{primaryTitle}</h3>
            <p className="muted">{secondarySummary}</p>
          </div>
          <span className={`status-badge status-badge-${signedCopy ? 'finalized' : status}`}>{label}</span>
        </div>
        <dl className="session-meta-grid">
          <div>
            <dt>Created</dt>
            <dd>{createdValue}</dd>
          </div>
          <div>
            <dt>Updated · Synced</dt>
            <dd>{updatedValue}</dd>
          </div>
          <div>
            <dt>Items</dt>
            <dd>{evidenceLabel}</dd>
          </div>
          {showOperationalAction ? (
            <div>
              <dt>Action</dt>
              <dd className="session-card-action">{signedCopy ? 'View report' : action?.label}</dd>
            </div>
          ) : null}
        </dl>
      </Link>
      {signedCopy && <a className="button button-secondary touch-target" href={`/api/ios/v1/reports/${session.id}?copy=${signedCopy}`}>Download signed PDF</a>}
      {showManagementActions ? (
        <details className="session-card-manage">
          <summary className="secondary-link touch-target">Manage</summary>
          {signedCopy && <p className="muted">Shared video links pause while this inspection is archived.</p>}
          <div className="session-card-actions">
            {renderArchiveAction ? (
              <form action={isArchived ? restoreAction : archiveAction} className="session-card-inline-action">
                <button className="button button-secondary touch-target">{isArchived ? 'Restore' : 'Archive'}</button>
              </form>
            ) : null}
            <DeleteSessionButton sessionId={session.id} sessionTitle={primaryTitle} />
          </div>
        </details>
      ) : null}
    </article>
  )
}
