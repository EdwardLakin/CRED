import Link from 'next/link'
import { getCurrentUser } from '@/features/auth/server'
import styles from './home.module.css'

export const metadata = {
  title: 'CRED Inspections | Voice inspections and PDF reports',
  description: 'Speak your findings, add photos and video, then review, sign and share your inspection report. Your first three reports are free.',
  alternates: { canonical: 'https://credinspections.com' },
}

export default async function Home() {
  const user = await getCurrentUser()
  const start = user ? '/dashboard' : '/sign-up'
  return <main className={styles.home}>
    <header>
      <span className="cred-logo" role="img" aria-label="CRED" />
      <nav><a href="#pricing">Pricing</a><Link href="/business">For business</Link>
        <Link href={user ? '/dashboard' : '/sign-in'}>{user ? 'Dashboard' : 'Sign in'}</Link></nav>
    </header>
    <section className={styles.hero}>
      <div>
        <strong className={styles.kicker}>Voice inspections on iPhone</strong>
        <h1>Walk the site.<br />Speak your findings.</h1>
        <p>Describe what you see and add photos or video as you go. CRED turns your notes into a report you can review, sign and share.</p>
        <Link className={styles.cta} href={start}>{user ? 'Open CRED' : 'Start your first inspection'} →</Link>
        <small>Three free reports. No credit card or time limit.</small>
      </div>
      <article className={styles.sample} aria-label="Example inspection report">
        <div className={styles.record}><span>Voice note</span> “The ensuite shower door catches on the tile and won’t close all the way.”</div>
        <div className={styles.paper}>
          <strong className={styles.kicker}>Sample report &nbsp; / &nbsp; 01</strong>
          <h2>Pre-possession walkthrough</h2>
          <hr />
          <strong>Ensuite · Shower door</strong>
          <p>The door catches on the tile before it closes fully.</p>
          <strong>Suggested next step</strong>
          <p>Have the installer check the clearance and confirm the door closes after adjustment.</p>
        </div>
      </article>
    </section>
    <section className={styles.steps}>
      <div><strong>01 &nbsp; Capture</strong><p>Record a finding by voice or type it. Mark up photos to show exactly where the issue is.</p></div>
      <div><strong>02 &nbsp; Review and sign</strong><p>Check each observation, edit the wording and add your signature before sharing.</p></div>
      <div><strong>03 &nbsp; Share</strong><p>Send a branded PDF by text or email. Recipients can open linked videos from the report.</p></div>
    </section>
    <section id="pricing" className={styles.pricing}>
      <strong className={styles.kicker}>Individual pricing · CAD</strong>
      <h2>Start with three free reports.</h2>
      <div className={styles.plans}>
        <article><h3>CRED Free</h3><b>$0</b><p>Complete three inspections per account. Save drafts and reopen or share a completed report without using another credit.</p>
        <Link className={styles.cta} href={start}>{user ? 'Open dashboard' : 'Create a free account'}</Link></article>
        <article><h3>CRED Pro</h3><b>$19.99 <small>/ month</small></b><p>Or $199.99 per year. Complete unlimited standard reports. Your subscription renews automatically until cancelled.</p>
        <Link className={styles.cta} href={user ? '/dashboard/upgrade' : '/sign-up'}>{user ? 'View my plan' : 'Start free, upgrade later'}</Link></article>
      </div>
      <p>After your third report, Pro is required to complete a new one. Your drafts and completed reports stay available.</p>
    </section>
    <footer><span>CRED by ProFixIQ</span><Link href="/business">CRED for Business →</Link></footer>
  </main>
}
