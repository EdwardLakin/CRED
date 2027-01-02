import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
import test from 'node:test'
import ts from 'typescript'

const code = ts.transpileModule(readFileSync('src/features/billing/pro.ts', 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
}).outputText
const subscription = {
  id: 'sub_test',
  customer: 'cus_test',
  metadata: { cred_owner: 'owner' },
  livemode: true,
  status: 'active',
  items: {
    data: [
      {
        quantity: 1,
        current_period_end: 1900000000,
        price: {
          livemode: true,
          id: 'monthly',
          product: 'cred',
          unit_amount: 1999,
          currency: 'cad',
          recurring: { interval: 'month', interval_count: 1 },
        },
      },
    ],
  },
  latest_invoice: { status: 'paid', amount_paid: 1999, currency: 'cad' },
}
async function reconcile(change) {
  const sub = structuredClone(subscription)
  change(sub)
  const changes = []
  const client = {
    from() {
      return this
    },
    select() {
      return this
    },
    eq() {
      return this
    },
    is() {
      return this
    },
    maybeSingle() {
      return { data: { owner_user_id: 'owner', pro_subscription: 'sub_test' } }
    },
    update(values) {
      changes.push(values)
      return this
    },
    single() {
      return { data: { owner_user_id: 'owner' } }
    },
  }
  const api = {}
  const modules = {
    'server-only': {},
    '@/lib/stripe': { getStripeSecretKey: () => 'fake' },
    '@/lib/supabase/admin': { createAdminClient: () => client },
  }
  new Function('require', 'exports', 'fetch', 'process', code)(
    (id) => modules[id],
    api,
    async () => ({ ok: true, json: async () => ({ data: [sub] }) }),
    {
      env: {
        CRED_PRO_MONTHLY_PRICE: 'monthly',
        CRED_PRO_YEARLY_PRICE: 'annual',
        CRED_PRO_PRODUCT: 'cred',
      },
    },
  )
  await api.reconcile('cus_test')
  return changes[0].pro_access_until
}

test('CRED Pro checks a paid monthly or yearly live subscription for this account', async () => {
  assert.equal(await reconcile(() => {}), new Date(1900000000000).toISOString())
  assert.ok(
    await reconcile((s) => {
      Object.assign(s.items.data[0].price, {
        id: 'annual',
        unit_amount: 19999,
        recurring: { interval: 'year', interval_count: 1 },
      })
      s.latest_invoice.amount_paid = 19999
    }),
  )
})
test('CRED Pro rejects mismatched and unpaid subscriptions', async () => {
  for (const change of [
    (s) => (s.livemode = false),
    (s) => (s.customer = 'other'),
    (s) => (s.status = 'canceled'),
    (s) => (s.latest_invoice.status = 'open'),
    (s) => (s.metadata.cred_owner = 'other'),
    (s) => (s.items.data[0].price.product = 'other'),
    (s) => (s.items.data[0].price.currency = 'usd'),
    (s) => (s.items.data[0].price.unit_amount = 1),
    (s) => (s.items.data[0].price.id = 'team'),
    (s) => (s.items.data[0].quantity = 2),
  ]) {
    assert.equal(await reconcile(change), null)
  }
})

test('an incomplete payment reopens checkout or its invoice without creating another subscription', async () => {
  const source = ts.transpileModule(readFileSync('app/dashboard/upgrade/actions.ts', 'utf8'),{
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}
  }).outputText
  for (const resume of [true,false]) {
    const api = {}
    const modules = {
      'next/navigation':{redirect: url=>{throw Error(url)}},
      '@/features/auth/server':{getCurrentUser: async()=>({id:'owner',email:'a@example.org'}),getCurrentProfile:async()=>({personal:{},user_id:'owner'})},
      '@/features/billing/pro':{plans:{month:{price:'monthly'}},priceReady:async()=>true,accountFor:async()=>({pro_customer:'customer'}),
        ensureCustomer:async()=>'customer',reconcile:async()=>({status:'incomplete', latest_invoice:{hosted_invoice_url:'invoice-url'}}),
        stripe:async path=>{
          assert.match(path,/^checkout\/sessions\?status=open/)
          return {data:resume?[{url:'resume-url',metadata:{interval:'month'}}]:[]}
        }}
    }
    new Function('require','exports','process',source)(id=>modules[id],api,{env:{CRED_PRO_PORTAL:'portal',CRED_PRO_WEBHOOK_SECRET:'mock'}})
    const form = new FormData()
    form.set('interval','month')
    await assert.rejects(api.billing(form),resume?/resume-url/:/invoice-url/)
  }
})
