'use server'

import { redirect } from 'next/navigation'
import { getCurrentProfile, getCurrentUser } from '@/features/auth/server'
import { accountFor, ensureCustomer, plans, priceReady, reconcile, stripe } from '@/features/billing/pro'

const base = 'https://credinspections.com/dashboard/upgrade'
export async function billing(form: FormData) {
  const user = await getCurrentUser()
  const profile = await getCurrentProfile()
  if (!user?.email || !profile?.personal || profile.user_id !== user.id) redirect('/sign-in')
  const interval = form.get('interval')
  let target = '/dashboard/upgrade?billing=error'
  try {
    const account = await accountFor(user.id)
    const portal = process.env.CRED_PRO_PORTAL
    if (!portal || !process.env.CRED_PRO_WEBHOOK_SECRET) throw Error('Not configured')
    if (interval === 'manage' && account.pro_customer) {
      target = (
        await stripe<{ url: string }>('billing_portal/sessions', {
          customer: account.pro_customer,
          configuration: portal,
          return_url: base,
        })
      ).url
    } else if (interval === 'refresh' && account.pro_customer) {
      await reconcile(account.pro_customer)
      target = '/dashboard/upgrade'
    } else if (interval === 'month' || interval === 'year') {
      const price = plans[interval].price
      if (!price || !(await priceReady(interval))) throw Error('Price unavailable')
      const customer = await ensureCustomer(user.id, user.email)
      const current = await reconcile(customer)
      if (current && ['incomplete', 'past_due', 'unpaid'].includes(current.status)) {
        const open = await stripe<{data: {url: string; metadata: {interval: string}}[]}>(
          'checkout/sessions?status=open&customer=' + encodeURIComponent(customer))
        const resume = open.data.find(session => session.metadata.interval === interval)
        target = resume?.url || current.latest_invoice?.hosted_invoice_url ||
          (await stripe<{url: string}>('billing_portal/sessions', {
            customer, configuration: portal, return_url: base,
          })).url
      } else if (current || Date.parse(account.pro_access_until ?? '') > Date.now()) {
        target = '/dashboard/upgrade?billing=existing'
      } else {
        const open = await stripe<{
          data: { id: string; url: string; metadata: { interval: string } }[]
        }>('checkout/sessions?status=open&customer=' + encodeURIComponent(customer))
        const session = open.data[0]
        if (session && session.metadata.interval !== interval) {
          await stripe('checkout/sessions/' + session.id + '/expire', {})
        }
        target =
          session?.metadata.interval === interval
            ? session.url
            : (
                await stripe<{ url: string }>(
                  'checkout/sessions',
                  {
                    customer,
                    mode: 'subscription',
                    'line_items[0][price]': price,
                    'line_items[0][quantity]': '1',
                    'payment_method_types[0]': 'card',
                    'metadata[interval]': interval,
                    'subscription_data[metadata][cred_owner]': user.id,
                    success_url: base + '?billing=success',
                    cancel_url: base + '?billing=cancelled',
                  },
                  'cred-checkout-' + customer + '-' + (session?.id ?? Math.floor(Date.now() / 1800000)),
                )
              ).url
      }
    }
  } catch {
    console.error('CRED Pro billing unavailable')
  }
  redirect(target)
}
