import Link from "next/link";
import type { ReactNode } from "react";

import { SessionFlowNav } from "@/features/sessions/components/SessionFlowNav";
import { requireSessionWorkspace } from "@/features/sessions/data";

import { latest, currentRevision } from "@/features/ios/signed";
import { requireActiveBillingAccess } from "@/features/billing";
import styles from "./layout.module.css";

export default async function SessionWorkspaceLayout({
  children,
  params,
}: {
  children: ReactNode;
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const { supabase, profile } = await requireSessionWorkspace();
  const { data: session } = await supabase
    .from("documentation_sessions")
    .select("status, review_status, archived_at")
    .eq("id", id)
    .eq("organization_id", profile.organization_id)
    .is("deleted_at", null)
    .maybeSingle();

  // The mobile approval covers the exact uploaded PDF only.
  const signed = session && !session.archived_at && requireActiveBillingAccess(profile).ok
    ? await latest(profile.organization_id, id).catch(() => null) : null;
  const current = signed && signed.revision === await currentRevision(supabase, profile.organization_id, id).catch(() => null);

  const maxAvailableStep =
    session?.review_status === "ready_for_delivery" ||
    session?.status === "finalized"
      ? 3
      : session?.status === "review" ||
          session?.review_status === "review_required"
        ? 2
        : 0;

  return (
    <>
      <div className={styles.shell}>
        <div className={styles.inner}>
          <div className={styles.utilityRow}>
            <Link href="/dashboard/sessions" className={styles.backLink}>
              ← All sessions
            </Link>
          </div>
          {signed && (
            <div className="card" style={{ padding: "12px 16px", marginBottom: 12 }}>
              {current ? (
                <>
                  <strong>iPhone report approved by {signed.signer}</strong>
                  <span> · {new Date(signed.signed_at).toLocaleDateString("en-CA")} · </span>
                  <a href={`/api/ios/v1/reports/${id}?copy=${signed.id}`}>Download signed PDF</a>
                  <div className="muted">This approval applies only to the signed iPhone copy.</div>
                </>
              ) : "The iPhone approval no longer matches the current evidence. Review and sign again."}
            </div>
          )}
          <SessionFlowNav
            maxAvailableStep={maxAvailableStep}
            sessionId={id}
          />
        </div>
      </div>
      {children}
    </>
  );
}
