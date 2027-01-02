import Link from 'next/link'
import { redirect } from 'next/navigation'
import { revalidatePath } from 'next/cache'
import { z } from 'zod'
import type { ReactNode } from 'react'
import { requireSessionWorkspace } from '@/features/sessions/data'
import { listBusinesses, loadBusiness } from './data'

const path = '/dashboard/business'
const operations = [
  'accept',
  'invite',
  'cancel',
  'remove',
  'site',
  'assign',
  'reassign',
  'submit',
  'approve',
  'repair',
  'transfer',
  'complete',
  'verify',
] as const
type Operation = (typeof operations)[number]

async function change(account: string, team: string, operation: Operation, id: string, data: FormData) {
  'use server'
  const { profile, supabase } = await requireSessionWorkspace()
  if (
    profile.user_id !== account ||
    !z.uuid().safeParse(team).success ||
    !operations.includes(operation)
  )
    redirect(path)
  const fields = Object.fromEntries(
    ['name', 'title', 'role', 'email', 'user', 'site', 'notes', 'due', 'issue', 'resolution'].map(
      (key) => [key, String(data.get(key) ?? '').trim()],
    ),
  )
  const { error } = await supabase.rpc('business_action', {
    p_team: team,
    p_op: operation,
    p_body: { ...fields, id: id || null, user: operation === 'remove' ? id : fields.user || null },
  })
  revalidatePath(path)
  revalidatePath('/dashboard/profile')
  redirect(path + '?team=' + team + (error ? '&error=1' : '&saved=1'))
}
export default async function Business({
  searchParams,
}: {
  searchParams: Promise<{ team?: string; error?: string; saved?: string }>
}) {
  const { profile } = await requireSessionWorkspace()
  const account = profile.user_id
  const status = await searchParams
  const index = await listBusinesses()
  if (!index)
    return (
      <main className="page-shell">
        <p role="alert">Unable to load teams. Try again shortly.</p>
      </main>
    )
  const selected =
    index.teams.find((t) => t.id === status.team) ??
    (!status.team && index.teams.length === 1 ? index.teams[0] : undefined)
  const data = selected ? await loadBusiness(selected.id) : null
  const manager = data?.role === 'owner' || data?.role === 'admin'
  const inspectors = data?.members.filter((m) => m.role !== 'reviewer') ?? []
  function action(op: Operation, label: string, children?: ReactNode, id = '', team = selected?.id) {
    if (!team) return null
    return (
      <form className="form-stack" action={change.bind(null, account, team, op, id)}>
        {children}
        <button type="submit" className="button button-primary">
          {label}
        </button>
      </form>
    )
  }
  function assignee(label = 'Inspector') {
    return (
      <label className="field-stack">
        {label}
        <select required className="input" name="user" defaultValue="">
          <option value="" disabled>
            Choose a team member
          </option>
          {inspectors.map((m) => (
            <option key={m.user} value={m.user}>
              {m.email ?? m.user}
            </option>
          ))}
        </select>
      </label>
    )
  }
  return (
    <main className="page-shell dashboard-shell stack" style={{ overflowWrap: 'anywhere' }}>
      <Link href="/dashboard/profile">← My profile</Link>
      <header>
        <p className="eyebrow">CRED for Business · Pilot</p>
        <h1>{selected?.name ?? 'Teams and invitations'}</h1>
        <p>
          These assignments belong to your company. Your personal reports and subscription stay separate.
        </p>
      </header>
      {status.error ? (
        <p role="alert">
          Couldn’t save this change. Check the details, your access and whether the record already
          exists.
        </p>
      ) : status.saved ? (
        <p role="status">Saved.</p>
      ) : null}
      {index.invites.map((i) => (
        <section className="card stack" key={i.id}>
          <h2>{i.name}</h2>
          <p>You’re invited as {i.role}.</p>
          {action('accept', 'Join team', null, i.id, i.team)}
        </section>
      ))}
      {!index.teams.length && !index.invites.length && (
        <Link href="/business">Request early access</Link>
      )}
      <nav aria-label="Your companies" className="stack">
        {index.teams.map((t) => (
          <Link key={t.id} href={path + '?team=' + t.id}>
            {t.name} · {t.role}
          </Link>
        ))}
      </nav>
      {selected && !data && <p role="alert">Team unavailable. Refresh to check your access.</p>}
      {manager && data && (
        <>
          <details className="card stack">
            <summary>Team and invitations ({data.members.length} active)</summary>
            <p>
              Invitations appear in My profile for seven days after the recipient signs in with the
              verified email below. No email is sent.
            </p>
            {action(
              'invite',
              'Create invitation',
              <>
                <label>
                  Email
                  <input className="input" name="email" type="email" required maxLength={254} />
                </label>
                <label>
                  Role
                  <select className="input" name="role">
                    <option value="inspector">Inspector</option>
                    <option value="reviewer">Reviewer</option>
                    {data.role === 'owner' && <option value="admin">Admin</option>}
                  </select>
                </label>
              </>,
            )}
            {data.invites.map((i) => (
              <div className="card" key={i.id}>
                {i.email} · {i.role} · Pending
                {(data.role === 'owner' || i.role !== 'admin') &&
                  action('cancel', 'Cancel invitation', null, i.id)}
              </div>
            ))}
            {data.members.map((m) => (
              <div className="card" key={m.user}>
                {m.email ?? m.user} · {m.role}
                {m.role !== 'owner' &&
                  m.user !== account &&
                  (m.role !== 'admin' || data.role === 'owner') && (
                    <details>
                      <summary>Manage access</summary>
                      <p>
                        Removing access keeps this person’s work with the company. Reassign open
                        inspections below.
                      </p>
                      {action('remove', 'Remove from team', null, m.user)}
                    </details>
                  )}
              </div>
            ))}
          </details>
          <details className="card stack">
            <summary>Sites and assignments</summary>
            {action(
              'site',
              'Add site',
              <label>
                Site or property
                <input className="input" name="name" required maxLength={160} />
              </label>,
            )}
            {data.sites.length > 0 &&
              action(
                'assign',
                'Assign inspection',
                <>
                  <label>
                    Property
                    <select className="input" name="site" required>
                      {data.sites.map((s) => (
                        <option value={s.id} key={s.id}>
                          {s.name}
                        </option>
                      ))}
                    </select>
                  </label>
                  <label>
                    Inspection
                    <input
                      className="input"
                      name="title"
                      required
                      maxLength={160}
                      placeholder="Possession walkthrough"
                    />
                  </label>
                  {assignee()}
                </>,
              )}
          </details>
        </>
      )}
      {data && (
        <section className="stack">
          <h2>Inspections</h2>
          {!data.jobs.length && <p>No inspections to show yet.</p>}
          {data.jobs.map((j) => (
            <article key={j.id} className="card stack">
              <p className="eyebrow">
                {j.location} · {j.state}
              </p>
              <h3>{j.title}</h3>
              {manager && (
                <p>
                  Inspector · {inspectors.find((m) => m.user === j.assignee)?.email ?? 'Former member'}
                </p>
              )}
              {j.notes && <p style={{ whiteSpace: 'pre-wrap' }}>{j.notes}</p>}
              {manager && j.state === 'assigned' && (
                <details>
                  <summary>Change inspector</summary>
                  {action('reassign', 'Reassign', assignee(), j.id)}
                </details>
              )}
              {j.state === 'assigned' &&
                account === j.assignee &&
                action(
                  'submit',
                  'Submit for review',
                  <label>
                    Findings
                    <textarea className="input" name="notes" rows={5} maxLength={6000} required />
                  </label>,
                  j.id,
                )}
              {j.state === 'submitted' &&
                account !== j.assignee &&
                (manager || data.role === 'reviewer') &&
                action('approve', 'Approve findings', null, j.id)}
              {manager && j.state === 'approved' && (
                <details>
                  <summary>Assign a repair</summary>
                  {action(
                    'repair',
                    'Assign repair',
                    <>
                      <label>
                        What needs fixing?
                        <textarea className="input" name="issue" required maxLength={1200} />
                      </label>
                      <label>
                        Due date
                        <input className="input" type="date" name="due" required />
                      </label>
                      {assignee('Assigned to')}
                    </>,
                    j.id,
                  )}
                </details>
              )}
            </article>
          ))}
        </section>
      )}
      {data && data.repairs.length > 0 && (
        <section className="stack">
          <h2>Repair follow-up</h2>
          {data.repairs.map((f) => (
            <article key={f.id} className="card stack">
              <p className="eyebrow">
                {f.location} · {f.title}
              </p>
              <h3>{f.issue}</h3>
              <p>
                Due {f.due} · {f.state}
              </p>
              {manager && (
                <p>
                  Assigned to {inspectors.find((m) => m.user === f.assignee)?.email ?? 'Former member'}
                </p>
              )}
              {f.resolution && <p style={{ whiteSpace: 'pre-wrap' }}>{f.resolution}</p>}
              {manager && f.state === 'open' && (
                <details>
                  <summary>Change assignment</summary>
                  {action('transfer', 'Reassign repair', assignee('Assigned to'), f.id)}
                </details>
              )}
              {f.assignee === account &&
                f.state === 'open' &&
                action(
                  'complete',
                  'Send for verification',
                  <label>
                    Work completed
                    <textarea className="input" name="resolution" required maxLength={1200} />
                  </label>,
                  f.id,
                )}
              {f.assignee !== account &&
                f.state === 'completed' &&
                (manager || data.role === 'reviewer') &&
                action('verify', 'Verify repair', null, f.id)}
            </article>
          ))}
        </section>
      )}
    </main>
  )
}
