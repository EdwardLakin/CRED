import Link from 'next/link'
import { Button, Card, Input, Label } from '@/components/ui'
import { requestReset } from './actions'

export default async function ForgotPassword({searchParams}: {searchParams: Promise<{sent?: string; invalid?: string}>}) {
  const {sent, invalid} = await searchParams
  return <main className="centered-page">
    <Card><div className="stack">
      <span className="cred-logo" role="img" aria-label="CRED" />
      <h1>{sent ? 'Check your email' : 'Reset your password'}</h1>
      {sent ? <>
        <p role="status">If that address has a CRED account, we’ll send a one-time reset link. Open the newest email on any device.</p>
        <p className="muted">Check your junk folder. If it hasn’t arrived after a minute, try again.</p>
        <Link href="/forgot-password">Request another link</Link>
      </> : <>
        <p className="muted">Enter your CRED email and we’ll send you a link to choose a new password.</p>
        <form action={requestReset} className="form-stack">
          <div className="field-stack">
            <Label htmlFor="email">Email</Label>
            <Input id="email" name="email" type="email" autoComplete="email" maxLength={254} required />
          </div>
          {invalid && <p role="alert" className="error">Enter a valid email address.</p>}
          <Button type="submit">Send reset link</Button>
        </form>
      </>}
      <Link href="/sign-in">Back to sign in</Link>
    </div></Card>
  </main>
}
