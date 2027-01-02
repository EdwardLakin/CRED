import { listBusinesses } from '../business/data'
import { reportUsage } from '@/features/billing/report-usage'
import Link from 'next/link'
import { redirect } from 'next/navigation'
import { revalidatePath } from 'next/cache'
import { requireSessionWorkspace } from '@/features/sessions/data'

async function saveProfile(data:FormData) {
  'use server'
  const {supabase,profile}=await requireSessionWorkspace()
  const field=(name:string)=>String(data.get(name)??'').trim()
  if(field('account')!==profile.user_id || !field('name') || ['name','role','licence','phone','email'].some(k=>field(k).length>180))
    redirect('/dashboard/profile?error=1')
  const result=await supabase.from('profiles').update({
    full_name:field('name'),inspector_role_or_title:field('role')||null,
    technician_license_number:field('licence')||null,inspector_phone:field('phone')||null,
    inspector_email:field('email')||null
  }).eq('id',profile.id).eq('organization_id',profile.organization_id).eq('user_id',profile.user_id).select('id').single()
  if(result.error) redirect('/dashboard/profile?error=1')
  revalidatePath('/dashboard/settings')
  redirect('/dashboard/profile?saved=1')
}

export default async function MyProfile({searchParams}:{searchParams:Promise<{saved?:string;error?:string}>}){
  const {profile,supabase}=await requireSessionWorkspace()
  const allowance = await reportUsage(supabase,profile)
  const businesses = await listBusinesses()
  const status=await searchParams
  const fields=[
    ['name','Full name',profile.full_name],['role','Report title or role',profile.inspector_role_or_title],
    ['licence','Licence number',profile.technician_license_number],['phone','Contact phone',profile.inspector_phone],
    ['email','Report contact email',profile.inspector_email]
  ] as const
  return <main className="page-shell dashboard-shell">
    <div className="section-header page-header"><div><p className="eyebrow">{profile.organization.name}</p>
      <h1>My profile</h1><p className="muted">These details are used for web reports. Your sign-in email and access level stay the same.</p></div></div>
    {businesses && (businesses.teams.length > 0 || businesses.invites.length > 0) && <section className="card stack">
      <h2>CRED for Business</h2><Link href="/dashboard/business">Open teams and invitations</Link>
    </section>}
    {profile.personal && <section className="card stack" aria-label="Subscription">
      {!allowance ? <p role="alert">Report usage is temporarily unavailable.</p> :
        allowance.plan === 'pro' ? <><h2>CRED Pro</h2><Link href="/dashboard/upgrade">Manage subscription</Link></> : <>
          <h2>CRED Free</h2>
          <p>{allowance.freeReportsUsed} of {allowance.freeReportLimit} free reports completed</p>
          <progress aria-label="Free reports used" value={allowance.freeReportsUsed} max={allowance.freeReportLimit} />
          <p className="muted">Drafts are free. Offline completions appear after sync. Your allowance never resets.</p>
          <Link href="/dashboard/upgrade">View CRED Pro</Link>
          {profile.personal.preview && <p>During preview you can keep completing reports after your third.</p>}
        </>}
    </section>}
    <form action={saveProfile} className="card workspace-card form-stack">
      <input type="hidden" name="account" value={profile.user_id}/>
      {status.saved&&<p role="status">Profile saved.</p>}
      {status.error&&<p role="alert">Could not save your profile. Check the details and try again.</p>}
      {fields.map(([key,label,value])=><label key={key} className="field-stack"><span className="label">{label}</span>
        <input className="input" name={key} defaultValue={value??''} required={key==='name'} maxLength={180}
          type={key==='email'?'email':key==='phone'?'tel':'text'}/></label>)}
      <button className="button button-primary" type="submit">Save profile</button>
      <Link href="/dashboard/settings">Signature, business and workspace settings</Link>
    </form>
  </main>
}
