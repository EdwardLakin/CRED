# CRED for Business pilot

The Company dashboard lives at /dashboard/business. An active team membership or a pending invitation shows a link in My profile. Company data belongs to the team, separate from personal and legacy workspaces. Signing in on the web uses the existing CRED account.

## Starting a pilot

1. Check the company's approval and the intended owner's verified CRED account ID. A lead from /business grants no access. Check existing teams before provisioning to avoid duplicates.
2. From the privileged database connection only, call public.provision_business with that UUID and the company name. Record the returned team ID. Never put service credentials in the client.
3. The owner opens My profile, chooses the team and adds invitations. The recipient must sign in with the matching confirmed email and accept in My profile within seven days. Invitations do not send email. Cancel and recreate expired invitations as needed.
4. Create a site and assign an inspection. A second member with review permissions is required to approve findings. Managers can assign repairs with a due date against an approved inspection. Another reviewer verifies the completion notes.

## Roles

- Owner manages administrators and has all admin permissions.
- Admin manages inspectors and reviewers, sites, assignments, approvals and repairs.
- Inspector sees their own assignments and submits findings or repair notes.
- Reviewer sees submitted and approved inspections plus completed and verified repairs. They cannot manage membership or approve their own submissions.

Removing a member cancels invitations they issued. Reassign their outstanding work. Approvals and history remain. To pause access, a database operator can set cred_business.teams.enabled to false for the specific team ID. Review cred_business.events for the actor, operation, target and time. Direct client access to all pilot tables is disabled.

## Boundaries

This web pilot records text findings and follow-up separately. It does not import existing personal records, issue signed reports, share data with homeowners or contractors, synchronize with native devices or start billing. Approval here is internal review only. Use the existing individual workflow for signed PDFs. Never use a customer's real inspection as a demonstration without consent.

## Company checklists and branding

Owners and admins can set a display name, accent colour and inspection footer. Create a shared template with one check per line, then select it when assigning an inspection. Freeform assignments remain available. To replace a template, archive it and create its successor. The original checks and branding stay on previously assigned inspections.

The assigned inspector selects Pass, Issue or Not applicable for every check, then enters findings. Reviewers see the recorded answers and notes before approval. An issue does not automatically dispatch a repair. A manager decides which repairs to assign after approval. Branding applies to the web pilot, leaving personal and signed PDFs unchanged.
