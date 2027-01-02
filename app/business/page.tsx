import Link from 'next/link'
import { InquiryForm } from './InquiryForm'
import styles from './business.module.css'

export const metadata = {
  title: 'CRED for Business | Request early access',
  description: 'Help shape team inspections, centralized reporting and repair follow-up for your organization.',
}

const steps = [
  ['Document the issue', 'A foreman dictates a finding and attaches a photo or video during a walkthrough.'],
  ['Assign the repair', 'A coordinator sends the finding to the right trade and tracks the due date.'],
  ['Verify the work', 'The trade adds a repair photo. The foreman checks the result and shares the update with the homeowner.'],
]

export default function BusinessPage() {
  return (
    <main className={styles.page}>
      <header>
        <Link href="/" aria-label="CRED home"><span className="cred-logo" /></Link>
        <Link href="/sign-up">Create your own inspection →</Link>
      </header>
      <div className={styles.grid}>
        <section>
          <strong className={styles.kicker}>CRED for Business</strong>
          <h1>From the first inspection to the final fix.</h1>
          <p>We’re building a shared workspace where field teams can use the same inspection templates, review reports across locations and see which repairs still need attention.</p>
          <a className={styles.jump} href="#contact">Request early access ↓</a>
          <h2>How a builder could use CRED</h2>
          <ol>
            {steps.map(([title, detail]) => (
              <li key={title}><strong>{title}</strong><p>{detail}</p></li>
            ))}
          </ol>
        </section>
        <section id="contact" className={styles.card}>
          <h2>Request early access</h2>
          <p>Tell us how your team handles inspections. We’ll follow up by email about a pilot or enterprise requirements.</p>
          <InquiryForm />
        </section>
      </div>
      <footer>CRED by ProFixIQ</footer>
    </main>
  )
}
