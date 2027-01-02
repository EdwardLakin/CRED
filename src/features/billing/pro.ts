import 'server-only'
import { getStripeSecretKey } from '@/lib/stripe'
import { createAdminClient } from '@/lib/supabase/admin'

export const plans = {
  month: { price: process.env.CRED_PRO_MONTHLY_PRICE, amount: 1999 },
  year: { price: process.env.CRED_PRO_YEARLY_PRICE, amount: 19999 },
}
type Price = {
  id: string
  active: boolean
  livemode: boolean
  product: string
  currency: string
  unit_amount: number
  recurring?: { interval: string; interval_count: number }
}
type Subscription = {
  id: string
  status: string
  customer: string
  livemode: boolean
  metadata: { cred_owner?: string }
  current_period_end?: number
  latest_invoice?: { hosted_invoice_url?: string; status: string; amount_paid: number; currency: string }
  items: { data: Array<{ price: Price; quantity: number; current_period_end?: number }> }
}
export function validPrice(p: Price, interval: keyof typeof plans) {
  return (
    p.livemode &&
    p.product === process.env.CRED_PRO_PRODUCT &&
    p.id === plans[interval].price &&
    p.currency === 'cad' &&
    p.unit_amount === plans[interval].amount &&
    p.recurring?.interval === interval &&
    p.recurring.interval_count === 1
  )
}
export async function stripe<T>(path: string, form?: Record<string, string>, key?: string): Promise<T> {
  const res = await fetch('https://api.stripe.com/v1/' + path, {
    method: form ? 'POST' : 'GET',
    cache: 'no-store',
    signal: AbortSignal.timeout(12000),
    headers: {
      Authorization: 'Bearer ' + getStripeSecretKey(),
      ...(key ? { 'Idempotency-Key': key } : {}),
    },
    body: form ? new URLSearchParams(form) : undefined,
  })
  if (!res.ok) throw Error('Stripe request failed ' + res.status)
  return res.json()
}

export async function priceReady(interval: keyof typeof plans) {
  const price = await stripe<Price>('prices/' + plans[interval].price)
  return price.active && validPrice(price, interval)
}

export async function accountFor(owner: string) {
  const { data, error } = await createAdminClient()
    .from('individual_report_accounts')
    .select('owner_user_id,pro_customer,pro_access_until')
    .eq('owner_user_id', owner)
    .single()
  if (error || !data) throw Error('Personal account unavailable')
  return data
}

export async function ensureCustomer(owner: string, email: string) {
  const account = await accountFor(owner)
  if (account.pro_customer) return account.pro_customer
  const { id } = await stripe<{ id: string }>(
    'customers',
    { email, 'metadata[cred_owner]': owner },
    'cred-personal-' + owner,
  )
  const { error } = await createAdminClient()
    .from('individual_report_accounts')
    .update({ pro_customer: id })
    .eq('owner_user_id', owner)
    .is('pro_customer', null)
  if (error || (await accountFor(owner)).pro_customer !== id) throw Error('Customer unavailable')
  return id
}

// Always reconcile current Stripe state. A redirect or stale webhook alone cannot grant access.
export async function reconcile(customer: string) {
  const db = createAdminClient()
  const { data: account, error } = await db
    .from('individual_report_accounts')
    .select('owner_user_id,pro_synced_at,pro_subscription')
    .eq('pro_customer', customer)
    .maybeSingle()
  if (error) throw Error('Account lookup failed')
  if (!account) return null
  const list = await stripe<{ data: Subscription[] }>(
    'subscriptions?customer=' +
      encodeURIComponent(customer) +
      '&status=all&limit=100&expand[]=data.latest_invoice',
  )
  const subscription = list.data.find(
    (s) =>
      s.customer === customer &&
      s.livemode &&
      s.metadata.cred_owner === account.owner_user_id &&
      !['canceled', 'incomplete_expired'].includes(s.status),
  )
  const item = subscription?.items.data[0]
  const invoice = subscription?.latest_invoice
  const end = item?.current_period_end ?? subscription?.current_period_end
  const interval = item?.price.recurring?.interval
  const paid =
    subscription?.status === 'active' &&
    subscription.items.data.length === 1 &&
    item?.quantity === 1 &&
    (interval === 'month' || interval === 'year') &&
    validPrice(item.price, interval) &&
    invoice?.status === 'paid' &&
    invoice.currency === 'cad' &&
    invoice.amount_paid >= plans[interval].amount
  if (subscription || account.pro_subscription) {
    const update = db
      .from('individual_report_accounts')
      .update({
        pro_access_until: paid && end ? new Date(end * 1000).toISOString() : null,
        pro_subscription: subscription?.id ?? null,
        pro_synced_at: new Date().toISOString(),
      })
      .eq('pro_customer', customer)
    const { data, error } = await (
      account.pro_synced_at
        ? update.eq('pro_synced_at', account.pro_synced_at)
        : update.is('pro_synced_at', null)
    )
      .select('owner_user_id')
      .single()
    if (error || !data) throw Error('Retry subscription reconciliation')
  }
  return subscription ?? null
}
