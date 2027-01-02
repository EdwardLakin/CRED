import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'

const page = readFileSync('app/page.tsx', 'utf8')
const publicPlans = readFileSync('src/features/billing/public-plans.ts', 'utf8')
const gates = readFileSync('src/features/billing/feature-gates.ts', 'utf8')
const seats = readFileSync('src/features/billing/seat-entitlements.ts', 'utf8')
const pricingButton = readFileSync('src/features/billing/components/PricingCheckoutButton.tsx', 'utf8')


test('public landing uses new plan names and included seats from centralized entitlements', () => {
  assert.match(publicPlans, /individual: 'essentials'/)
  assert.match(publicPlans, /team: 'professional'/)
  assert.match(publicPlans, /shop: 'investigation'/)
  assert.match(publicPlans, /CRED Essentials/)
  assert.match(publicPlans, /CRED Professional/)
  assert.match(publicPlans, /CRED Investigation/)
  assert.match(seats, /essentials: 3/)
  assert.match(seats, /professional: 10/)
  assert.match(seats, /investigation: 20/)
  assert.match(publicPlans, /getIncludedSeats\(billingKey\)/)
})

test('public pricing shows individual plans and keeps team plans off the homepage', () => {
  assert.match(page, /CRED Free/)
  assert.match(page, /CRED Pro/)
  assert.match(page, /19\.99/)
  assert.match(page, /199\.99/)
  assert.match(page, /three free reports/i)
  assert.doesNotMatch(page, /PUBLIC_CRED_PLANS|CRED Investigation|CRED Essentials|seat pack/i)
})

test('feature comparison derives booleans from centralized gates', () => {
  assert.match(gates, /const FEATURE_MINIMUM_TIER/)
  assert.match(publicPlans, /canUseFeature\('individual', feature\)/)
  assert.match(publicPlans, /canUseFeature\('team', feature\)/)
  assert.match(publicPlans, /canUseFeature\('shop', feature\)/)
  assert.match(publicPlans, /Investigation outputs/)
  assert.match(publicPlans, /label: 'Storage'/)
  assert.match(publicPlans, /label: 'AI actions \/ month'/)
})

test('free signup, team contact, sign in and dashboard have separate destinations', () => {
  assert.match(page, /user \? '\/dashboard' : '\/sign-up'/)
  assert.match(page, /href="\/business"/)
  assert.match(page, /'\/sign-in'/)
  assert.match(page, /'\/dashboard\/upgrade'/)
  assert.doesNotMatch(page, /checkout=|sign-up\?plan=/)
  assert.match(pricingButton, /router\.push/)
})

test('public plan and landing copy use the plain item vocabulary', () => {
  for (const label of ['Items', 'Advanced Review', 'Connections', 'Additional Outputs']) {
    assert.match(publicPlans + page, new RegExp(label))
  }
  for (const retired of ['Evidence Library', 'Relationship Explorer', 'structured evidence review', 'evidence workflow']) {
    assert.doesNotMatch(publicPlans + page, new RegExp(retired, 'i'))
  }
})

test('the public workflow uses all four app captures and keeps business accessible from reports', () => {
  const tour = readFileSync('app/Workflow.tsx', 'utf8')
  const links = readFileSync('src/features/report-studio/rendering/report-footer.ts','utf8')
  for (const step of ['Capture','Review','Approve','Export']) {
    assert.ok(tour.includes("name: '" + step + "'"))
    const screen = readFileSync('public/marketing/cred/' + step.toLowerCase() + '.webp')
    assert.equal(screen.toString('ascii',8,12), 'WEBP')
  }
  assert.match(tour,/aria-pressed/)
  assert.ok(links.includes('href="https://credinspections.com/business"'))
  assert.match(page,/href="\/business"/)
  assert.match(readFileSync('app/business/page.tsx','utf8'),/<InquiryForm/)
})
