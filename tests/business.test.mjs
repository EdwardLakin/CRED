import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import test from 'node:test'
import ts from 'typescript'

const require = createRequire(import.meta.url)
const code = ts.transpileModule(readFileSync('app/business/actions.ts', 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
}).outputText

async function submit({ allowed = true, ok = true, email = 'pat@example.org', website = '' } = {}) {
  const out = {}
  const sent = []
  const modules = {
    'next/headers': { headers: async () => new Headers() },
    '@/lib/supabase/admin': { createAdminClient: () => ({ rpc: async () => ({ data: allowed }) }) },
  }
  const env = { SENDGRID_API_KEY: 'test', REPORT_EMAIL_FROM: 'app@example.org', CRED_BUSINESS_EMAIL: 'team@example.org' }
  new Function('require', 'exports', 'process', 'fetch', code)(
    id => modules[id] ?? require(id), out, { env },
    async (_, options) => { sent.push(JSON.parse(options.body)); return { ok } },
  )
  const form = new FormData()
  for (const [key, value] of Object.entries({ email, website, name: 'Pat', company: 'Example', to: 'ignored@example.org' })) {
    form.set(key, value)
  }
  return { state: await out.inquire({}, form), sent }
}

test('inquiries only go to the configured inbox with the submitter as reply-to', async () => {
  const { state, sent } = await submit()
  assert.equal(state.status, 'sent')
  assert.deepEqual(sent[0].personalizations, [{ to: [{ email: 'team@example.org' }] }])
  assert.equal(sent[0].reply_to.email, 'pat@example.org')
})

test('invalid, automated and throttled inquiries never send mail', async () => {
  for (const options of [{ email: 'invalid' }, { website: 'spam' }, { allowed: false }]) {
    const { state, sent } = await submit(options)
    assert.equal(state.status, 'error')
    assert.equal(sent.length, 0)
  }
})

test('delivery failure preserves the inquiry for retry', async () => {
  const { state } = await submit({ ok: false })
  assert.equal(state.status, 'error')
  assert.equal(state.values.company, 'Example')
})
