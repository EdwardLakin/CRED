import Image from 'next/image'
import Link from 'next/link'
import { getCurrentUser } from '@/features/auth/server'
import { Workflow } from './Workflow'
import styles from './home.module.css'

export const metadata = {
  title: 'CRED Inspections | Voice inspections and PDF reports',
  description:
    'Speak your findings, add photos and video, then review, sign and share your inspection report. Your first three reports are free.',
  alternates: { canonical: 'https://credinspections.com' },
}

export default async function Home() {
  const user = await getCurrentUser()
  const start = user ? '/dashboard' : '/sign-up'
  return (
    <main className={styles.home}>
      <div className={styles.mast}>
        <header>
          <span className="cred-logo" role="img" aria-label="CRED" />
          <nav aria-label="Main">
            <a href="#workflow">How it works</a>
            <a href="#pricing">Pricing</a>
            <Link href="/business">For business</Link>
          </nav>
          <Link className={styles.login} href={user ? '/dashboard' : '/sign-in'}>
            {user ? 'Dashboard' : 'Sign in'} ↗
          </Link>
        </header>
        <section className={styles.hero}>
          <div className={styles.copy}>
            <strong className={styles.kicker}>Voice inspections for iPhone</strong>
            <h1>
              Speak your
              <br /> findings.
              <br />
              <em>Send the report.</em>
            </h1>
            <p>
              Walk the site, describe what you see and add photos or video. Review, sign and share a polished
              PDF before you leave.
            </p>
            <div className={styles.links}>
              <Link className={styles.cta} href={start}>
                {user ? 'Open CRED' : 'Start for free'} <span>→</span>
              </Link>
              <a href="#workflow">See all four steps ↓</a>
            </div>
            <small>Three free reports. No card or time limit.</small>
          </div>
          <div className={styles.stage}>
            <Image
              className={styles.back}
              unoptimized
              src="/marketing/cred/export.webp"
              width={850}
              height={1848}
              alt="CRED export screen"
            />
            <Image
              className={styles.front}
              unoptimized
              priority
              src="/marketing/cred/review.webp"
              width={850}
              height={1848}
              alt="Reviewing a vehicle inspection in CRED on iPhone"
            />
            <div className={styles.note}>
              <div>
                <span aria-hidden="true">
                  {[7, 13, 8, 18, 24, 13, 7, 17, 22, 11, 16, 8, 5].map((h, i) => (
                    <i key={i} style={{ height: h }} />
                  ))}
                </span>{' '}
                Sample voice note
              </div>
              “Scratches on the left rear bumper.”
            </div>
          </div>
        </section>
      </div>
      <Workflow />
      <section id="pricing" className={styles.pricing}>
        <strong className={styles.kicker}>Individual pricing · CAD</strong>
        <h2>Start with three free reports.</h2>
        <p>Use them at your own pace. Subscribe when you need to finish a fourth.</p>
        <div className={styles.plans}>
          <article>
            <h3>CRED Free</h3>
            <b>$0</b>
            <ul>
              <li>Three completed reports per account</li>
              <li>Photos, videos and signed PDFs</li>
              <li>Reopen and share completed reports anytime</li>
            </ul>
            <Link className={styles.cta} href={start}>
              {user ? 'Open dashboard' : 'Create a free account'}
            </Link>
          </article>
          <article>
            <h3>CRED Pro</h3>
            <b>
              $19.99 <small>/ month</small>
            </b>
            <ul>
              <li>Unlimited standard inspection reports</li>
              <li>Monthly or $199.99 annually</li>
              <li>Manage or cancel online</li>
            </ul>
            <Link className={styles.cta} href={user ? '/dashboard/upgrade' : '/sign-up'}>
              {user ? 'View my plan' : 'Start free, upgrade later'}
            </Link>
          </article>
        </div>
        <small>
          Drafts don’t use a report credit. Storage, email and AI usage limits apply. Pro renews automatically
          until cancelled.
        </small>
      </section>
      <section className={styles.business}>
        <div>
          <strong className={styles.kicker}>CRED for Business</strong>
          <h2>Inspecting as a team?</h2>
          <p>Help shape shared templates, repair tracking and reporting across locations.</p>
        </div>
        <Link className={styles.cta} href="/business">
          Request early access →
        </Link>
      </section>
      <footer>
        <span>CRED by ProFixIQ</span>
        <Link href="/business">CRED for Business</Link>
        <Link href="/sign-in">Sign in</Link>
      </footer>
    </main>
  )
}
