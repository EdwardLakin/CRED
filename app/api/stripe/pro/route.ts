import { verifyStripeWebhookPayload } from '@/lib/stripe'
import { priceReady, reconcile } from '@/features/billing/pro'

export async function POST(request: Request) {
  const secret = process.env.CRED_PRO_WEBHOOK_SECRET
  if (!secret) return new Response(null, { status: 503 })
  const signature = request.headers.get('stripe-signature')
  const time = Number(signature?.match(/(?:^|,)t=(\d+)/)?.[1])
  if (!Number.isFinite(time) || Math.abs(Date.now() / 1000 - time) > 300)
    return new Response(null, { status: 400 })
  let event
  try {
    event = verifyStripeWebhookPayload(await request.text(), signature, secret)
  } catch {
    return new Response(null, { status: 400 })
  }
  const customer = event.data.object.customer
  if (typeof customer === 'string') {
    try {
      await reconcile(customer)
    } catch {
      return new Response(null, { status: 503 })
    }
  }
  return new Response(null, { status: 200 })
}

// Public pricing readiness never returns Stripe identifiers or credentials.
export async function GET() {
  try {
    const ready =
      process.env.CRED_PRO_WEBHOOK_SECRET &&
      process.env.CRED_PRO_PORTAL &&
      (await Promise.all([priceReady('month'), priceReady('year')])).every(Boolean)
    if (ready)
      return Response.json(
        { currency: 'CAD', monthly: 1999, annual: 19999 },
        {
          headers: { 'Cache-Control': 'public, s-maxage=300' },
        },
      )
  } catch {
    console.error('CRED Pro price lookup failed')
  }
  return Response.json({ available: false }, { status: 503 })
}
