'use server'

import { createHmac } from 'node:crypto'
import { headers } from 'next/headers'
import { redirect } from 'next/navigation'
import { after } from 'next/server'
import { z } from 'zod'
import { createAdminClient } from '@/lib/supabase/admin'

async function sendReset(email: string, source: string) {
  const key = process.env.SENDGRID_API_KEY?.trim()
  const from = process.env.REPORT_EMAIL_FROM?.trim()
  if (!key || !from) throw Error('Unavailable')
  const admin = createAdminClient()
  const digest = (value: string) => createHmac('sha256', key).update('cred-recovery:' + value).digest('hex')
  const limit = await admin.rpc('cred_recovery_allowed', { mail_key: digest(email), source_key: digest(source) })
  if (limit.error) throw Error('Unavailable')
  if (!limit.data) return

  const { data, error } = await admin.auth.admin.generateLink({ type: 'recovery', email })
  if (error?.code === 'user_not_found') return
  if (error || !data?.properties?.hashed_token || data.user?.email?.toLowerCase() !== email) throw Error('Unavailable')
  // Keep the one-time credential out of HTTP request URLs and email tracking redirects.
  const url = 'https://credinspections.com/reset-password#recovery=' + encodeURIComponent(data.properties.hashed_token)
  const response = await fetch('https://api.sendgrid.com/v3/mail/send', {
    method: 'POST',
    headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: { email: from, name: 'CRED' },
      personalizations: [{ to: [{ email: data.user.email }] }],
      subject: 'Reset your CRED password',
      tracking_settings: { click_tracking: { enable: false, enable_text: false }, open_tracking: { enable: false } },
      content: [
        { type: 'text/plain', value: 'Choose a new CRED password using this one-time link.\n\n' + url +
            '\n\nIf you did not request this, ignore this email. Your password will stay the same.' },
        { type: 'text/html', value: '<h2>Reset your CRED password</h2><p>Use this one-time link to choose a new password.</p>' +
            '<p><a style="display:inline-block;background:#155dfc;color:white;padding:14px 22px;border-radius:10px" href="' +
            url + '">Reset password</a></p><p>If you did not request this, ignore this email. Your password will stay the same.</p>' },
      ],
    }),
    signal: AbortSignal.timeout(12000),
  })
  if (!response.ok) throw Error('Unavailable')
}

export async function requestReset(form: FormData) {
  const parsed = z.string().trim().max(254).email().safeParse(form.get('email'))
  if (!parsed.success) redirect('/forgot-password?invalid=1')
  const source = (await headers()).get('x-real-ip') || 'unknown'
  // Return the same response before account lookup, including for throttled requests.
  after(async () => {
    try { await sendReset(parsed.data.toLowerCase(), source) }
    catch { console.error('CRED recovery delivery unavailable') }
  })
  redirect('/forgot-password?sent=1')
}
