# CRED | Native inspection and reporting plan

27 December 2026 · Source baseline 3a48caa1 (main, PR #381)

## Decision

Keep the web workspace and its customer links running. Add a SwiftUI iPhone and iPad client in this repository. Start with the Essentials field workflow. Keep complex investigations, team administration and template design available on the web. Use the same organization, evidence IDs, access rules and report snapshot for both clients when connected. No separate billing catalog, Shop dependency or production migrations in the preview.

A field test should start with an asset, capture an observation and photos under that asset, confirm the inspector's words and rating, and produce a reviewed document before leaving the site. Measure time from first capture to approved PDF, corrections per dictated finding, missing photos, duplicate uploads and recovery after interruption. Never record evidence or speech content in analytics.

## Offline sync pilot

The current branch adds optional native draft and signed report sync. See [the pilot runbook](IOS-SYNC.md) for its scope, web deployment dependency and device checks. The original preview descriptions below record earlier milestones.

## Repository audit

This is a source and unit-test audit. Deployment, live database policies, secrets, paid subscriptions, actual mail delivery and device performance remain unverified. The September snapshot in docs/STATE.md is historical. Verify current environments independently before rollout.

| Area | Evidence in main | Consequence for iOS |
| --- | --- | --- |
| Client | package.json, app/, scripts/generate-offline-sw.mjs, e2e/ | Next.js PWA with offline browser assets. No tracked Swift target found. Browser storage does not transfer to an installed app. Keep the PWA available to flush pending work. |
| Capture and speech | src/features/capture/components/AddCaptureForm.tsx | Photo, audio intake, browser SpeechRecognition and typed fallback already exist. Native audio sessions, command targeting, interruption recovery and hands-free operation need their own implementation. |
| Inspection structure | src/features/templates/types.ts, src/features/capture/guided-workflow.ts | Ten system templates include forklift, fleet PM, trailer, CVIP and general reports. Template requirements, signature rules and guided steps are distinct. Load a versioned snapshot per inspection. |
| Ratings | src/features/capture/item-severity.ts, supabase/migrations/20260910140000_capture_item_severity.sql | Low, medium, high and critical are human choices. Null stays blank. Keep condition or disposition separate if added. |
| Offline | src/features/offline/{types,queue,sync-engine}.ts, app/api/dashboard/sessions/offline/route.ts, app/api/offline/captures/verify/route.ts | Reuse client IDs, idempotency and verification semantics. OfflineCaptureMetadata carries noteSource and guidedStep but lacks an explicit severity member. Trace severity end to end before assuming parity. |
| Identity and access | src/lib/supabase/server.ts, src/features/billing/{public-plans,feature-gates}.ts, src/features/usage/ | Browser cookies and server actions need a native authentication path. Public tiers are Essentials, Professional and Investigation. Legacy Stripe keys persist. Do not copy older README labels into the app. |
| Reports | src/features/reports/{actions,approval-state,final-report-snapshot}.ts, src/features/reports/export/executive-pdf.ts, app/api/dashboard/sessions/[id]/report-pdf/route.ts | Drafting, review, approval invalidation, printable and PDF paths exist. Check every delivery path against the same approved revision. Reuse server rendering for connected reports. |
| Delivery | docs/REVIEW_AND_DELIVERY_GATE.md, src/features/evidence/deliverables/share.ts, src/features/branding/, src/features/signatures/ | Web email, sharing, branding and signature flows exist. Evidence deliverable links support expiry and disabling. Check each report type separately. Local PDF copies cannot be revoked. |
| Operations | .github/workflows/, tests/, docs/STATE.md | Local web suite excludes integration tests. Verify credentials and actual executed test counts on the test project. Confirm monitoring, sender setup, storage limits and migration history before release. |

## Four-step capture preview

Capture → Review → Approve → Export. Findings own the note and rating. Ordered photos point to untouched local originals and optional marked copies. Review and PDF display the marked copy. Editing a saved item clears approval and signature. The web composer now scopes the viewer to one item, continues attachment order on append and retains a shared note when reordering queued photos. Markup is native only.

Start voice once in the inspection. Say “CRED, add finding, severity high, cylinder leaking.” Wait for readback, then say “Take photo”, “Another photo”, “Add note, left side” or “Save item”. Use the wake word again after ten seconds. Say “CRED, stop listening” to end the session. The app uses on-device English speech, with Bluetooth routing and background audio requested. This implementation needs physical testing for false wakes, interruptions, speaker feedback, locked capture and AirPods. The camera needs a visible app and authorization. While protected storage is unavailable, a new spoken draft is in memory only until unlock. Approval, signatures and delivery remain manual.

Test with fictional data. Add three images in order, mark the second, change the first photo, restore the original, remove one and reopen. Inspect the exported PDF for one note, correct order and markup. Verify cancelling an edit leaves the saved item untouched. Current internal checks include 12 Swift tests and 510 web tests.

## Previous engineering preview

The second increment adds a guided forklift inspection, explicit field routing, a drawn inspector signature and draft recovery. Unit number comes from the starting asset. Name the other five fields as listed in the checklist, or say “Hydraulics, severity high, left cylinder leaking.” Review the proposed destination and save. Editing a saved finding clears the signature and approval. Saved photos must exist and have content before approval. Draft recovery covers finding-editor changes and pending editor transcripts after a successful checkpoint. The initial workspace dictation needs Review before it is checkpointed. Removed photo files may remain locally.

Nine Swift tests pass on Linux, including 50 synthetic attachment files, isolation of future account directories, legacy decoding and draft recovery. No live authentication or sync is enabled. The web typecheck and 508 web unit tests passed. Xcode, camera, audio, PDF rendering, actual image load, signing and TestFlight remain unverified.

## Original preview scope

Local engineering preview for fictional data only. iOS 17+, English (US) on-device speech on supported devices, explicit microphone control, typed fallback, general inspection with asset ID, camera and library photos, editable findings, local JSON and JPEG files, review confirmation and an independent CRED PDF via the system share sheet. A leading “severity high” command proposes a rating. Ordinary text stays literal. Applying and saving are manual. Editing a saved finding invalidates review. Missing photos block export.

The preview has no account boundary or organization controls. It stores saved findings and the last applied transcript on the device. Unapplied speech and unsaved edits can be lost if terminated. No recovery queue, photo removal, account sync, server approval, signature enforcement or template fidelity yet. The local renderer is for testing only. Disable local final export for connected workspaces until authorized offline delivery is designed. Do not use this build for customer records or regulatory sign-off.

## Delivery milestones and acceptance gates

Each milestone ends in a reviewable change with tests. Release order follows dependencies. Treat device and backend checks as outstanding until observed.

1. **Native preview and device baseline** (source started here). Generate the project, build without signing, then test on physical iPhone and iPad. Check Dynamic Type, dark mode, split view, permissions, two successive recordings, AirPods, incoming calls and Airplane Mode. Fix photo orientation, long notes, missing images, memory pressure and temporary file cleanup. Pass when a tester can reopen a saved inspection, correct a finding, review and share a readable multipage PDF. Use fake data.
2. **Identity and workspace isolation.** Configure separate test and production environments, a dedicated bundle ID, callback URLs and Keychain session storage. Validate bearer tokens server-side, derive organization membership and enforce billing, role, seat and usage checks. Use existing business services behind versioned routes. Keep service credentials off the phone. Test expired tokens, removed members, account switching, two organizations and access denied to other users’ photos. Prevent local preview records from silently joining an account.
3. **Durable evidence and sync.** Replace the preview index with transactional storage, per-account protected media, persisted pending edits and an outbox. Map local UUIDs to session, documentation item and ordered capture IDs. Persist timestamps, source, original transcript, corrections, explicit nullable severity, inclusion and template revision. Upload via authorized private paths. Verify object size, identity and server row before marking synced. Retry transient failures with backoff, pause for auth or quota errors, surface conflicts and retain originals until verified. Test 50 photos offline, force quit at each stage, resume, reconnect twice, and compare web and phone counts, order, ratings and content. Zero loss or duplicates.
4. **Guided field inspections.** Bring in the template catalog, recent assets and customers, required evidence, units, progress, annotations, retakes, deletion and signatures. Start with general and forklift inspection. Require the forklift unit, hours, fork and chain conditions, hydraulic leaks, capacity plate and inspector signature. Separate missing, captured, reviewed and excluded items. Freeze template revisions for open work. Verify existing web sessions reopen correctly and incomplete required evidence blocks approval.
5. **Voice-first operation.** Add an opt-in continuous session, spoken prompts, target readback, next or previous item, add note, attach photo, measurement with units, change severity, undo and repeat. Example sequence “Hydraulics, oil at left cylinder” → confirm target → “Severity high” → attach photo → “Next missing item.” Resolve ambiguous assets and numbers through confirmation. Keep manual controls equivalent. Never send, sign or approve through unconfirmed speech. Evaluate shared ProFixIQ audio patterns independently before reuse. Test noise, accents, headset changes, music ducking and interruptions. Require zero wrong-asset writes in the scripted suite. Evaluate locked-screen behavior separately on device.
6. **Report parity and delivery.** Feed verified evidence to existing draft processing. Keep AI suggestions separate from inspector statements. Show source photos and changes alongside the draft. Apply branding, signatures, redactions, exclusions and outstanding-item checks. Bind approval to an immutable revision, invalidate on edits and enforce delivery server-side. Download approved PDFs, support expiring links, revocation and email receipts. Queue draft work offline. Require fresh approval after conflict. Compare web and native outputs for the same fixture and prove draft, excluded and cross-tenant evidence cannot leak.
7. **Pilot and release.** Verify entitlements against current Stripe mappings, investigate purchase requirements before adding native checkout, and complete retention, deletion, privacy disclosures and accessibility testing. Establish crash reports without customer data. Configure an isolated signing profile and internal TestFlight group. Run a small equipment-inspector pilot first. Expand to property walkthroughs and damage reports after validating their templates. Release only after restore, rollback, offline recovery, delivery and account isolation pass. Stop rollout on missing evidence, unauthorized access or incorrect reports. Preserve web access and pending outbox data during rollback.

## Verification and handoff

Run npm ci at the repository root, then run from ios/ on macOS with Xcode and XcodeGen installed. The preview bundle identifier is provisional. No signing assets or CI spending are required for local simulator compilation.

~~~sh
swift test
node Release/icon.mjs
xcodegen generate
xcodebuild -project CRED.xcodeproj -scheme CRED -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
~~~

Use the root npm test command for web regression coverage. Run integration and browser suites against isolated test infrastructure before enabling connected writes. At branch creation 508 web tests and four Swift core tests passed on Linux. Swift frontend parsing covered the app sources. Parsing cannot type-check Apple frameworks, prove an Xcode build or validate speech, camera and PDF behavior.


## Internal release runbook

Keep ios/Release/runner.yml identical to .github/workflows/cred-ios.yml. Both use the xcode-27 runner. The build checks the selected iOS 27 SDK and the upload checks the archive SDK and iOS 17.0 deployment target. A fresh branch named cred-ios-check-<unique suffix> from that commit triggers unsigned checks. A cred-ios-internal-<unique suffix> branch repeats those checks and attempts internal upload. Use just the internal path if signing is ready. Do not open a web PR just to trigger checks. Check job logs and Apple processing independently.

The upload requires an existing CRED App Store Connect app, a matching registered identifier, an authorized Apple team key with automatic signing access and available certificate capacity. Supply CRED_TEAM_ID, CRED_BUNDLE_ID, CRED_KEY_ID, CRED_ISSUER_ID and CRED_P8_BASE64 as protected Actions secrets. Never put signing material in source or logs. Verify the identifier allowlist against the actual CRED record. Leave other apps and certificates alone. Confirm a current Xcode toolchain and accepted SDK on the runner. Keep the release internal. Confirm the tester can install before reporting availability.

Device acceptance sequence
1. Start a forklift inspection with fictional data and confirm a missing inspector prevents creation.
2. Use Start voice for the hydraulics example, correct the note, attach two photos and save. Dictate a second observation for the same field and verify the first remains.
3. Enter a partial meter note, terminate the app after checkpoint, reopen the same inspection and resume. Confirm no other inspection sees that draft.
4. Complete all remaining fields. Sign using touch or Pencil, approve and inspect PDF pages and photo captions. Change one finding and verify signing and approval are required again.
5. Repeat offline, try microphone denial and test a headset interruption. Confirm typed capture remains available. No preview records should appear on the web.
