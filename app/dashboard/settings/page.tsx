import Link from 'next/link'

import { signOut } from '../actions'
import { ThemeToggle } from '@/components/theme'
import { Button, Card } from '@/components/ui'
import { BrowserTimeZoneInput, SignaturePad } from '@/components/ui/SignaturePad'
import { clearDefaultSignature, inviteTeamMember, removeTeamMember, resendTeamInvite, saveDefaultSignature, saveInspectorFacilitySettings } from '@/features/settings/actions'
import { getCurrentSeatCount, getEffectiveSeatLimit, getRemainingSeats, TEAM_ROLE_LABELS, TEAM_STATUS_LABELS, type TeamRole } from '@/features/team'
import { canUseWorkspaceAdmin } from '@/features/navigation-dashboard'
import { hasInternalAdminAccess, requireSessionWorkspace } from '@/features/sessions/data'

export default async function SettingsPage() {
  const { supabase, profile } = await requireSessionWorkspace()
  const organization = profile.organization
  const industry = organization.industry || 'Not set'
  const canManageInternalTools = hasInternalAdminAccess(profile)
  const canManageWorkspace = canUseWorkspaceAdmin(profile)
  const settingsSaved = false
  const showTeamMembers = canManageWorkspace && !profile.personal
  const allowedSeats = getEffectiveSeatLimit(organization)
  const currentSeats = showTeamMembers ? await getCurrentSeatCount(supabase, profile.organization_id) : 1
  const remainingSeats = getRemainingSeats(currentSeats, organization)
  const { data: activeMembers } = showTeamMembers ? await supabase.from('profiles').select('id, full_name, role').eq('organization_id', profile.organization_id).order('created_at', { ascending: true }) : { data: [] }
  const { data: pendingInvites } = showTeamMembers ? await supabase.from('organization_invitations').select('id, email, role, status').eq('organization_id', profile.organization_id).eq('status', 'pending_invite').order('invited_at', { ascending: false }) : { data: [] }
  const { data: defaultSignatureUrl } = profile.default_signature_path ? await supabase.storage.from('documentation-signatures').createSignedUrl(profile.default_signature_path, 60 * 10) : { data: null }
  const fields = [
    ['inspector_name', 'Inspector name', profile.full_name],
    ['inspector_role_or_title', 'Role/title', profile.inspector_role_or_title ?? ''],
    ['technician_license_number', 'Technician licence number', profile.technician_license_number ?? ''],
    ['inspector_phone', 'Inspector phone', profile.inspector_phone ?? ''],
    ['inspector_email', 'Inspector email', profile.inspector_email ?? ''],
    ['facility_name', 'Facility/shop name', profile.company_profile?.facility_name ?? profile.company_profile?.company_name ?? organization.name],
    ['facility_number', 'Facility number', profile.company_profile?.facility_number ?? ''],
    ['facility_address_line_1', 'Address line 1', profile.company_profile?.facility_address_line_1 ?? ''],
    ['facility_address_line_2', 'Address line 2', profile.company_profile?.facility_address_line_2 ?? ''],
    ['facility_city', 'City', profile.company_profile?.facility_city ?? ''],
    ['facility_region', 'Region/state/province', profile.company_profile?.facility_region ?? ''],
    ['facility_postal_code', 'Postal/ZIP code', profile.company_profile?.facility_postal_code ?? ''],
    ['facility_country', 'Country', profile.company_profile?.facility_country ?? ''],
    ['facility_phone', 'Facility phone', profile.company_profile?.facility_phone ?? ''],
    ['facility_email', 'Facility email', profile.company_profile?.facility_email ?? ''],
    ['permit_number', 'Permit number', profile.company_profile?.permit_number ?? ''],
    ['certification_number', 'Certification number', profile.company_profile?.certification_number ?? ''],
  ] as const

  return (
    <main className="page-shell dashboard-shell">
      <div className="section-header page-header"><div><p className="eyebrow">Account</p><h1>Account and workspace</h1><p className="muted">Keep report details ready without adding setup to capture work.</p></div></div>
      {settingsSaved ? <p className="success">Settings saved.</p> : null}
      <Card className="dashboard-card workspace-card"><div className="dashboard-grid settings-summary-grid"><div><strong>User</strong><p className="muted">{profile.full_name}</p></div><div><strong>Organization</strong><p className="muted">{organization.name}</p></div><div><strong>Industry</strong><p className="muted">{industry}</p></div><div className="workspace-actions"><ThemeToggle /><form action={signOut} className="sign-out-form"><Button type="submit" variant="secondary">Sign out</Button></form></div></div></Card>

      <Card className="dashboard-card workspace-card">
        <form action={saveInspectorFacilitySettings} className="form-stack">
          <div><p className="eyebrow">Reports</p><h2>Inspector / Facility Details</h2><p className="muted">Saved details autofill Review and exported reports. You can still capture a report-specific signature.</p></div>
          <label className="field-stack"><span className="label">Timezone</span><BrowserTimeZoneInput name="timezone" defaultValue={profile.timezone ?? 'UTC'} /></label>
          <div className="field-grid">{fields.map(([name, label, value]) => <label key={name} className="field-stack"><span className="label">{label}</span><input className="input" name={name} defaultValue={value} /></label>)}</div>
          
          <div className="signature-review-panel form-stack">
            <div><h3>Reusable user signature</h3><p className="muted">Save a default signature that can be applied to individual reports from Review.</p></div>
            {defaultSignatureUrl?.signedUrl ? <div className="saved-signature-card"><strong>Saved signature preview</strong>
              {/* eslint-disable-next-line @next/next/no-img-element -- signed signature URLs are short-lived Supabase links and should render exactly as captured. */}
              <img className="saved-signature-image" src={defaultSignatureUrl.signedUrl} alt="Saved default signature" /></div> : <p className="muted">No reusable signature saved yet.</p>}
          </div>
          <label className="report-visibility-toggle"><input type="checkbox" name="use_default_signature" defaultChecked={profile.use_default_signature} /><span>Use saved default signature in reports when no report-specific signature is captured</span></label>
          <div className="form-actions"><Button type="submit">Save Inspector / Facility Details</Button></div>
        </form>
        <form action={saveDefaultSignature} className="form-stack signature-capture-form"><SignaturePad /><div className="form-actions"><Button type="submit">Save / Replace Default Signature</Button></div></form>
        {profile.default_signature_path ? <form action={clearDefaultSignature}><Button type="submit" variant="secondary">Clear Default Signature</Button></form> : null}
      </Card>



      <section className="settings-link-grid settings-secondary-grid" aria-label="Workspace setup">
        {profile.role !== 'reviewer' && <Link href="/dashboard/settings/inspection" className="card settings-link-card touch-target"><span className="eyebrow">iPhone and iPad</span><h2>Inspection settings</h2><p className="muted">Edit checklists, branding and hands-free preferences for your linked devices.</p></Link>}
        <Link href="/dashboard/settings/branding" className="card settings-link-card touch-target"><span className="eyebrow">Workspace setup</span><h2>Report Studio</h2><p className="muted">Customize report presentation, logo, colors, typography, headers, footers, signature defaults, and export presentation.</p></Link>
        <Link href="/offline.html" className="card settings-link-card touch-target"><span className="eyebrow">Workspace setup</span><h2>Offline Home Screen app</h2><p className="muted">Add CRED to the Home Screen from the dedicated Offline Install page so Airplane Mode launches the cached offline shell.</p></Link>
      </section>

      {showTeamMembers ? (
        <Card className="dashboard-card workspace-card">
          <div className="form-stack">
            <div>
              <p className="eyebrow">User management</p>
              <h2>Team Members</h2>
              <p className="muted">{currentSeats} of {allowedSeats} seats used. {remainingSeats} seats remaining. Additional users can be added as paid seat expansions.</p>
            </div>
            <div className="table-scroll">
              <table className="data-table">
                <thead><tr><th>User</th><th>Role</th><th>Status</th><th>Actions</th></tr></thead>
                <tbody>
                  {(activeMembers ?? []).map((member) => (
                    <tr key={member.id}>
                      <td>{member.full_name}</td>
                      <td>{TEAM_ROLE_LABELS[member.role as TeamRole]}</td>
                      <td>{TEAM_STATUS_LABELS.active}</td>
                      <td>{member.id !== profile.id && profile.role === 'owner' ? <form action={removeTeamMember}><input type="hidden" name="profile_id" value={member.id} /><Button type="submit" variant="secondary">Remove User</Button></form> : <span className="muted">Workspace owner</span>}</td>
                    </tr>
                  ))}
                  {(pendingInvites ?? []).map((invite) => (
                    <tr key={invite.id}>
                      <td>{invite.email}</td>
                      <td>{TEAM_ROLE_LABELS[invite.role as TeamRole]}</td>
                      <td>{TEAM_STATUS_LABELS.pending_invite}</td>
                      <td className="workspace-actions">
                        <form action={resendTeamInvite}><input type="hidden" name="invite_id" value={invite.id} /><Button type="submit" variant="secondary">Resend Invite</Button></form>
                        <form action={removeTeamMember}><input type="hidden" name="invite_id" value={invite.id} /><Button type="submit" variant="secondary">Remove User</Button></form>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <form action={inviteTeamMember} className="field-grid">
              <label className="field-stack"><span className="label">Email</span><input className="input" type="email" name="email" required placeholder="teammate@example.com" /></label>
              <label className="field-stack"><span className="label">Role</span><select className="input" name="role" defaultValue="inspector"><option value="admin">Admin</option><option value="inspector">Inspector</option><option value="reviewer">Reviewer</option></select></label>
              <div className="form-actions"><Button type="submit" disabled={remainingSeats <= 0}>Invite User</Button></div>
            </form>
          </div>
        </Card>
      ) : null}
      <section className="settings-link-grid settings-secondary-grid" aria-label="Workspace tools">
        {canManageInternalTools ? <Link href="/dashboard/templates" className="card settings-link-card touch-target"><span className="eyebrow">Workspace</span><h2>Report context library</h2><p className="muted">Reusable report context for workspace leads. Normal capture work does not require setup.</p></Link> : null}
        {canManageWorkspace ? <Link href="/dashboard/settings/archived-sessions" className="card settings-link-card touch-target"><span className="eyebrow">Workspace</span><h2>Archived sessions</h2><p className="muted">Search, restore, or safely delete archived workspace sessions.</p></Link> : null}
        {profile.personal ? <Link href="/dashboard/profile" className="card settings-link-card touch-target"><h2>My profile</h2><p className="muted">View your plan and completed reports.</p></Link> : canManageWorkspace ? <Link href="/dashboard/billing" className="card settings-link-card touch-target"><span className="eyebrow">Workspace</span><h2>Plan and usage</h2><p className="muted">Review billing status, usage, storage, report sends, and checkout access.</p></Link> : null}
      </section>
    </main>
  )
}
