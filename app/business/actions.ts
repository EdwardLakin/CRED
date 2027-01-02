'use server'

import { createHmac } from 'node:crypto'
import { headers } from 'next/headers'
import { z } from 'zod'
import { createAdminClient } from '@/lib/supabase/admin'

const schema = z.object({
  name: z.string().trim().min(1).max(100).regex(/^[^\r\n]+$/),
  company: z.string().trim().min(1).max(150).regex(/^[^\r\n]+$/),
  email: z.string().trim().max(254).email(),
  message: z.string().trim().max(1500),
})

type State = {
  status: 'idle' | 'error' | 'sent'
  error?: string
  values?: z.infer<typeof schema>
}

export async function inquire(_previous: State, form: FormData): Promise<State> {
  const field = (name: string) => String(form.get(name) ?? '')
  const values = { name: field('name'), company: field('company'), email: field('email'), message: field('message') }
  const parsed = schema.safeParse(values)
  if (!parsed.success || field('website')) {
    return { status: 'error', values, error: 'Check your name, company and email, then try again.' }
  }
  const { name, email, company, message } = parsed.data
  const key = process.env.SENDGRID_API_KEY?.trim()
  const from = process.env.REPORT_EMAIL_FROM?.trim()
  const to = process.env.CRED_BUSINESS_EMAIL?.trim()
  try {
    if (!key || !from || !to) throw Error('Missing mail configuration')
    const source = (await headers()).get('x-real-ip') || 'unknown'
    // Reuse the existing server-side counters in a separate namespace from password resets.
    const digest = (value: string) => createHmac('sha256', key).update('cred-business:' + value).digest('hex')
    const limit = await createAdminClient().rpc('cred_recovery_allowed', {
      mail_key: digest(email.toLowerCase()), source_key: digest(source),
    })
    if (limit.error) throw Error('Unavailable')
    if (!limit.data) return { status: 'error', values, error: 'Please wait a few minutes before submitting again.' }
    const result = await fetch('https://api.sendgrid.com/v3/mail/send', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
      signal: AbortSignal.timeout(12000),
      body: JSON.stringify({
        personalizations: [{ to: [{ email: to }] }],
        from: { email: from, name: 'CRED' },
        reply_to: { email },
        subject: 'CRED for Business early access request',
        content: [{ type: 'text/plain', value: [name, company, email, '', message].join('\n') }],
        tracking_settings: { click_tracking: { enable: false }, open_tracking: { enable: false } },
      }),
    })
    if (!result.ok) throw Error('Delivery failed')
    return { status: 'sent' }
  } catch {
    console.error('CRED business inquiry delivery unavailable')
    return { status: 'error', values, error: 'We couldn’t send your request. Please try again later.' }
  }
}
