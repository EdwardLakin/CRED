import Link from 'next/link'
import { tabs, type SessionFilter } from '../inspection-index'

export function InspectionTabs({groups, filter, search = ''}: {
  groups: Record<SessionFilter,string[]>
  filter: SessionFilter
  search?: string
}) {
  return <nav className="tab-row" aria-label="Inspection filters">
    {tabs.map(([value,label]) => (
      <Link key={value} aria-current={filter === value ? 'page' : undefined}
        href={`/dashboard/sessions?filter=${value}${search ? `&q=${encodeURIComponent(search)}` : ''}`}
        className={filter === value ? 'button button-primary touch-target' : 'button button-secondary touch-target'}>
        {label} ({groups[value].length})
      </Link>
    ))}
  </nav>
}
