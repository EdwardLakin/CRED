# CRED Individual launch — subscription implementation plan

## Launch contract

- CRED Free: first three distinct completed reports, lifetime per signed-in
  account. No card, no time limit, same standard PDF quality.
- CRED Pro: proposed CAD $19.99/month or $199.99/year, no standard report
  count limit; continue enforcing storage, AI and email fair-use limits.
  Confirm the actual Stripe and Apple storefront prices before enabling sales.
- No seat selector or company requirement for new individual customers.
  Keep organizations, profiles, memberships, invitations, seat entitlements,
  advanced features and existing commercial tier identifiers intact.
- Drafts and evidence capture remain accessible, even at the limit. Reject
  a fourth distinct finalization, not capture, login, viewing, or existing
  report access. Re-export, re-sign and edit of the same report cost no credit;
  deletion does not refund credit. Existing signed PDFs stay readable.
- Never count by number of PDFs generated, number of devices, or storage rows.
  No time reset; never let a client decide that a payment is valid.

## Release milestones

1. **Shared entitlement foundation (this PR).** Introduce a server-owned,
   per-auth-user allowance, a durable write-once completion ledger, and
   database-level atomic enforcement for web approval and iOS signed receipt
   insertion. Provide authenticated read-only entitlement status. Keep
   enrollment opt-in and do not change any existing account or payment route.
   Exercise database permissions, three-report limit, retries, deletion,
   paid access, rollback, and unaffected legacy workspaces in tests.
2. **Individual web onboarding and activation.** Add one personal workspace
   per auth user and atomically enroll it; preserve existing company/team
   workspaces and paid subscribers. Switch the old trial gate to a
   personal-workspace-aware capability gate (draft/edit/read versus finalize
   versus expensive provider work). Backfill eligible existing accounts
   explicitly with already-completed reports grandfathered. Simplify the
   landing, onboarding, dashboard and billing UI for new individuals; hide
   team navigation and invitations there (enforce server-side too).
   Remove the public seat/plan selector for individuals. Audit all export,
   print, Report Studio, public share, signing and alternate completion paths
   so draft preview cannot be used as unrestricted final export. Report
   revisions that create a new session must retain a server-verified logical
   report root; an arbitrary client-supplied root is not sufficient.
3. **Payments.** Configure separate monthly/annual CRED Pro Stripe prices and
   checkout, webhook and portal handling. Map verified provider state to the
   personal entitlement, not the browser's success URL. Validate signatures,
   idempotency, amount/currency/product, renewals, expiry, refunds, restore,
   and prevent duplicate subscriptions across providers. Keep legacy Stripe
   price IDs and portal behavior unchanged for existing teams. Do not alter
   live Stripe prices until explicitly verified.
4. **Native iOS.** Configure Apple auto-renewable subscriptions and use
   StoreKit 2 for purchase, restore, management, and verified transaction
   synchronization. Use the same account allowance across native and web.
   Existing device-only mode must not become an unlimited bypass: require a
   signed-in account for unmetered draft capture, reserve unique report
   completion permits while online, and persist allocated permits securely
   for offline completion. Reserve permits atomically across devices;
   retries and sync of a consumed permit must be idempotent. When no
   offline permit is available, keep drafts and evidence intact and queue
   finalization until connectivity; do not silently spend a credit on a
   draft. Handle already-created local reports and linked report revisions
   explicitly. Native pricing comes from StoreKit's localized price.
5. **Release validation.** Exercise account A/B isolation, concurrent last
   credit, duplicate sync, same-report revision, deletion/recreation,
   expired subscription, cancellation, refund, offline retry and reconnect
   on two devices. Test in Stripe test mode and Apple sandbox/TestFlight.
   Run migrations against a disposable database, inspect security advisors,
   and verify rollout against a staging workspace before production.
6. **Public release.** Enable individual enrollment only after both web and
   iOS enforcement and all payment/recovery paths are ready. Keep the legacy
   commercial plans inaccessible to new personal workspaces, not deleted.
   Resume team/product expansion after launch.

## Foundation rollout boundary

The new tables are empty on migration. A workspace is affected only if a
trusted server enrolls its owner in `individual_report_accounts`. New personal
onboarding, old-trial replacement, offline permits, logical revision roots,
payment provisioning, and UI activation are deliberately separate milestones.
Do not populate enrollment in production or advertise the offer until those
milestones are complete. The entitlement API is read-only; its result is for
UX, never a substitute for the transaction-level gate.

A finalization transaction records one ledger row per account and session.
The private trigger locks the account row before checking existing completion
and free-credit count. Failed finalizations roll back consumption. Paid
completions are recorded without spending free credits and remain eligible
for revisions after expiry. A deleted report does not cascade into the
ledger. Privacy/account erasure still removes personal entitlement data.
