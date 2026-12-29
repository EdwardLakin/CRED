'use client'

import { useEffect, useRef, useState, type FormEvent } from 'react'
import Link from 'next/link'
import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { getSupabaseAnonKey, getSupabaseUrl } from '@/lib/env'
import { Button, Card, Input, Label } from '@/components/ui'

export default function ResetPassword() {
  const token = useRef('')
  const verified = useRef<SupabaseClient | null>(null)
  const [status, setStatus] = useState<'loading'|'ready'|'invalid'|'saving'|'done'>('loading')
  const [error, setError] = useState('')
  useEffect(() => {
    function loadLink() {
      const fragment = new URLSearchParams(location.hash.slice(1))
      if (fragment.has('recovery')) {
        verified.current = null
        token.current = fragment.get('recovery') || ''
        history.replaceState(history.state, '', location.pathname)
        setError('')
      }
      setStatus(token.current ? 'ready' : 'invalid')
    }
    loadLink()
    // A second email can open in this same tab. Use a fresh form and client.
    const reopen = () => { if (location.hash) location.reload() }
    window.addEventListener('hashchange', reopen)
    return () => window.removeEventListener('hashchange', reopen)
  }, [])

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (status !== 'ready') return
    const form = new FormData(event.currentTarget)
    const password = String(form.get('password') ?? '')
    if (password.length < 8) return setError('Use at least 8 characters.')
    if (password !== form.get('confirm')) return setError('Passwords don’t match. Please try again.')
    setStatus('saving')
    setError('')
    try {
      // Verify only on submit so link previews do not consume the one-time link.
      // A signed-in account in this browser must never be used for recovery.
      if (!verified.current) {
        const client = createClient(getSupabaseUrl(), getSupabaseAnonKey(), {
          auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false, storageKey: 'cred-recovery' },
        })
        const {data, error} = await client.auth.verifyOtp({token_hash: token.current, type: 'recovery'})
        if (error && ((error.status ?? 0) >= 500 || !error.status)) throw error
        if (error || !data.session) return setStatus('invalid')
        verified.current = client
        token.current = ''
      }
      const client = verified.current
      const {error} = await client.auth.updateUser({password})
      if (error) {
        if (error.status === 401 || error.status === 403) return setStatus('invalid')
        if ((error.status ?? 0) >= 500 || error.status === 0) throw error
        setError('Choose a different, stronger password with at least 8 characters.')
        return setStatus('ready')
      }
      verified.current = null
      setStatus('done')
      await client.auth.signOut({scope:'global'}).catch(() => {})
    } catch {
      setError('Check your connection and try again.')
      setStatus('ready')
    }
  }

  return <main className="centered-page">
    <Card><div className="stack">
      <span className="cred-logo" role="img" aria-label="CRED" />
      {status === 'loading' && <p>Opening reset link…</p>}
      {status === 'invalid' && <>
        <h1>Request a new link</h1>
        <p role="alert">This reset link is missing, expired or already used.</p>
        <Link href="/forgot-password">Send a new reset link</Link>
      </>}
      {status === 'done' && <>
        <h1>Password updated</h1>
        <p role="status">Sign in with your new password. If you started in the CRED app, return there to sign in.</p>
      </>}
      {(status === 'ready' || status === 'saving') && <>
        <h1>Choose a new password</h1>
        <form onSubmit={submit} method="post" className="form-stack">
          <div className="field-stack">
            <Label htmlFor="password">New password</Label>
            <Input id="password" name="password" type="password" autoComplete="new-password" required minLength={8} />
            <small>At least 8 characters</small>
          </div>
          <div className="field-stack">
            <Label htmlFor="confirm">Confirm new password</Label>
            <Input id="confirm" name="confirm" type="password" autoComplete="new-password" required minLength={8} />
          </div>
          {error && <p role="alert" className="error">{error}</p>}
          <Button type="submit" disabled={status==='saving'}>{status==='saving'?'Saving…':'Update password'}</Button>
        </form>
      </>}
      <Link href="/sign-in">Back to sign in</Link>
    </div></Card>
  </main>
}
