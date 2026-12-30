import { ReportUsage } from '@/features/billing/ReportUsage'
import { InspectionAssets } from "@/features/ios/InspectionAssets";
import { headers } from "next/headers";
import Link from "next/link";
import { notFound } from "next/navigation";

import {
  getCaptureProcessingStatus,
  getRequiredEvidenceCompletion,
} from "@/features/capture";
import {
  buildNormalizedReportModel,
  classifyReferenceDocumentTitle,
  deriveFormSectionsFromCaptures,
  getFormSourceCaptureIds,
  getFormStructureSummary,
  sanitizeReportStructureForSession,
  normalizeDraftSections,
  normalizeFormBlueprintSections,
  stripConfidenceText,
  sanitizeCapturesForImageAiAssist,
} from "@/features/reports/report-structure";
import { buildUniversalReportDocument } from "@/features/reports/report-document";
import { isHiddenFromReport } from "@/features/reports/capture-inclusion";
import { getDisplayReportTitle } from "@/features/reports/report-title";
import { getObservationReportTitleState } from "@/features/reports/observation-titles";
import {
  createReportShareLink,
  emailReport,
  generateAiReportDraft,
  generateFinalNotesForSession,
  markReportReviewed,
  saveFinalNotes,
  saveReport,
  saveReportEdits,
} from "@/features/reports/actions";
import { formatDateTime } from "@/features/sessions";
import { requireSessionWorkspace } from "@/features/sessions/data";
import type { Database } from "@/lib/supabase/database.types";
import {
  DiagnosticProcedureReport,
  ExportPanel,
  getDiagnosticProcedureInfo,
  InlineReviewPanel,
  InspectorFacilityPanel,
  ReportReview,
  type SupportingEvidenceItem,
} from "@/features/reports/review/ReviewComponents";
import { AutoPrepareReport } from "@/features/reports/components/AutoPrepareReport";
import { FinalNotesEditor } from "@/features/reports/components/FinalNotesEditor";
import { getIncludedCaptureReviewSummary, isCaptureIncludedInOutput } from "@/features/reports/capture-inclusion";

import flowStyles from "./flow.module.css";

type Tables = Database["public"]["Tables"];
type CaptureItem = Tables["capture_items"]["Row"];

function getReportOrigin(headersList: Headers) {
  const configuredUrl =
    process.env.NEXT_PUBLIC_APP_URL?.trim() ??
    process.env.NEXT_PUBLIC_SITE_URL?.trim();
  if (configuredUrl) return configuredUrl.replace(/\/$/, "");
  const vercelUrl = process.env.VERCEL_URL?.trim();
  if (vercelUrl) return `https://${vercelUrl.replace(/\/$/, "")}`;
  const host = headersList.get("x-forwarded-host") ?? headersList.get("host");
  const protocol = headersList.get("x-forwarded-proto") ?? "https";
  return host ? `${protocol}://${host}` : "";
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function getDisplayEntries(value: unknown) {
  if (!isRecord(value)) return [];
  return Object.entries(value)
    .filter(
      ([key, entryValue]) =>
        entryValue !== null &&
        entryValue !== undefined &&
        entryValue !== "" &&
        !/confidence|classification|ocr|document_type|workflow|template/i.test(
          key,
        ),
    )
    .slice(0, 16);
}

function isPhotoCapture(capture: CaptureItem) {
  return (
    capture.media_kind === "image" ||
    capture.type === "photo" ||
    Boolean(capture.storage_path?.match(/\.(jpg|jpeg|png|webp|gif|heic)$/i))
  );
}

function getEvidenceKind(capture: CaptureItem): SupportingEvidenceItem["kind"] {
  if (capture.type === "text_note" || capture.media_kind === "note")
    return "note";
  if (isPhotoCapture(capture)) return "photo";
  if (
    capture.media_kind === "document" &&
    capture.storage_path?.match(/\.(jpg|jpeg|png|webp|gif|heic)$/i)
  )
    return "photo";
  if (capture.media_kind === "video" || capture.type === "video")
    return "video";
  if (capture.media_kind === "audio" || capture.type === "voice_note")
    return "audio";
  if (capture.media_kind === "document") return "document";
  return "file";
}

function getShortTechnicianTitle(item: CaptureItem) {
  const note = getEvidenceNote(item);
  if (!note) return null;
  const firstSentence = note.split(/(?<=[.!?])\s+/)[0]?.trim() ?? note.trim();
  const clean = stripConfidenceText(firstSentence).replace(/\s+/g, " ").trim();
  if (
    !clean ||
    clean.length > 72 ||
    /\b(recommend|severity|diagnos|fault|failed|root cause)\b/i.test(clean)
  )
    return null;
  return /[.!?]$/.test(clean) ? clean : `${clean}.`;
}

function getEvidenceTitle(item: CaptureItem) {
  const storedTitle = getObservationReportTitleState(item.extracted_data);
  if (storedTitle.approved) return storedTitle.approved;
  if (storedTitle.suggested) return storedTitle.suggested;

  const technicianTitle = getShortTechnicianTitle(item);
  if (
    technicianTitle &&
    (isPhotoCapture(item) ||
      item.media_kind === "video" ||
      item.type === "video")
  )
    return technicianTitle;
  const referenceTitle = classifyReferenceDocumentTitle(item);
  if (referenceTitle !== "Reference Document" || item.media_kind === "document")
    return referenceTitle;
  if (item.type === "text_note" || item.media_kind === "note")
    return "Technician Note";
  if (isPhotoCapture(item)) return "Supporting Photo";
  if (item.media_kind === "video" || item.type === "video")
    return "Supporting Video";
  if (item.media_kind === "audio" || item.type === "voice_note")
    return "Voice Note";
  return "Supporting Item";
}

function getEvidenceNote(capture: CaptureItem) {
  return capture.technician_note?.trim() || capture.transcript?.trim() || null;
}

export default async function SessionReportPreviewPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{
    approved_draft?: string;
    disabled?: string;
    draft?: string;
    emailed?: string;
    edit?: string;
    edited?: string;
    error?: string;
    reviewed?: string;
    saved?: string;
    shared?: string;
    notes?: string;
    notes_generated?: string;
    prepare?: string;
    flow_step?: "approve" | "export";
  }>;
}) {
  const { id } = await params;
  const status = await searchParams;
  const flowStep = status.flow_step ?? "review";
  const { supabase, profile } = await requireSessionWorkspace();
  const { data: session, error: sessionError } = await supabase
    .from("documentation_sessions")
    .select(
      "id, created_by, title, status, session_type, session_metadata, organization_id, workflow_template_id, review_status, reviewed_at, reviewed_by, display_id, asset_label, vin, unit_number, customer_name, suggested_details, final_notes, final_notes_ai_generated, final_notes_updated_at, final_notes_edited_by_user, include_final_notes_in_export, created_at, updated_at",
    )
    .eq("id", id)
    .eq("organization_id", profile.organization_id)
    .single();

  if (sessionError || !session) notFound();

  const { data: captures } = await supabase
    .from("capture_items")
    .select("*")
    .eq("documentation_session_id", session.id)
    .eq("organization_id", profile.organization_id)
    .is("deleted_at", null)
    .order("report_order", { ascending: true, nullsFirst: false })
    .order("captured_at", { ascending: true });

  const { data: template } = session.workflow_template_id
    ? await supabase
        .from("documentation_workflow_templates")
        .select("name, required_evidence")
        .eq("id", session.workflow_template_id)
        .eq("organization_id", profile.organization_id)
        .maybeSingle()
    : { data: null };

  const { data: reviewer } = session.reviewed_by
    ? await supabase
        .from("profiles")
        .select("full_name")
        .eq("id", session.reviewed_by)
        .eq("organization_id", profile.organization_id)
        .maybeSingle()
    : { data: null };

  const { data: shareTokens } = await supabase
    .from("report_share_tokens")
    .select("*")
    .eq("documentation_session_id", session.id)
    .eq("organization_id", profile.organization_id)
    .order("created_at", { ascending: false });

  const { data: aiDrafts } = await supabase
    .from("ai_report_drafts")
    .select("*")
    .eq("documentation_session_id", session.id)
    .eq("organization_id", profile.organization_id)
    .order("generated_at", { ascending: false })
    .order("created_at", { ascending: false });

  const { data: signatures } = await supabase
    .from("signature_captures")
    .select("*")
    .eq("documentation_session_id", session.id)
    .eq("organization_id", profile.organization_id)
    .order("signed_at", { ascending: false });

  const signatureUrls: Record<string, string> = {};
  await Promise.all(
    (signatures ?? []).map(async (signature) => {
      const { data } = await supabase.storage
        .from("documentation-signatures")
        .createSignedUrl(signature.signature_image_path, 60 * 10);
      if (data?.signedUrl) signatureUrls[signature.id] = data.signedUrl;
    }),
  );
  if (
    profile.use_default_signature &&
    profile.default_signature_path &&
    !(signatures ?? []).length
  ) {
    const { data } = await supabase.storage
      .from("documentation-signatures")
      .createSignedUrl(profile.default_signature_path, 60 * 10);
    if (data?.signedUrl) signatureUrls.__default_signature = data.signedUrl;
  }

  // The signature panel renders either a report-specific signature or, failing
  // that, the profile's enabled default. The outline has to agree with what the
  // page actually shows, or it reports "Signature needed" beside a visible one.
  const hasRenderedSignature =
    (signatures ?? []).length > 0 ||
    Boolean(profile.use_default_signature && profile.default_signature_path);

  const currentReport =
    (aiDrafts ?? []).find((draft) => draft.status === "approved") ??
    (aiDrafts ?? []).find((draft) => draft.status !== "superseded") ??
    aiDrafts?.[0] ??
    null;

  const { data: reportSections } = currentReport
    ? await supabase
        .from("ai_report_draft_sections")
        .select("*")
        .eq("ai_report_draft_id", currentReport.id)
        .eq("documentation_session_id", session.id)
        .eq("organization_id", profile.organization_id)
        .order("sort_order", { ascending: true })
    : { data: [] };

  const reportPath = `/api/dashboard/sessions/${session.id}/report-pdf`;
  const { data: reportTemplateRows } = await supabase.from('workspace_report_templates').select('id,name,is_default').eq('organization_id', profile.organization_id).order('is_default', { ascending: false }).order('updated_at', { ascending: false });
  const headersList = await headers();
  const origin = getReportOrigin(headersList);
  const evidence = getRequiredEvidenceCompletion(
    captures ?? [],
    session.session_type,
    template?.required_evidence ?? null,
  );
  const allCaptures = sanitizeCapturesForImageAiAssist(captures ?? [], true);
  const visibleCaptures = allCaptures.filter(isCaptureIncludedInOutput);
  const includedReviewSummary = getIncludedCaptureReviewSummary(visibleCaptures);
  const signedEvidenceUrls: Record<string, string> = {};
  const originalEvidenceUrls: Record<string, string> = {};
  await Promise.all(
    visibleCaptures.map(async (capture) => {
      const previewPath = isPhotoCapture(capture)
        ? (capture.thumbnail_path ?? capture.storage_path)
        : (capture.thumbnail_path ?? capture.storage_path);
      const originalPath = capture.storage_path ?? previewPath;
      if (previewPath) {
        const { data } = await supabase.storage
          .from("documentation-captures")
          .createSignedUrl(previewPath, 60 * 10);
        if (data?.signedUrl) signedEvidenceUrls[capture.id] = data.signedUrl;
      }
      if (originalPath) {
        const { data } = await supabase.storage
          .from("documentation-captures")
          .createSignedUrl(originalPath, 60 * 10);
        if (data?.signedUrl) originalEvidenceUrls[capture.id] = data.signedUrl;
      }
    }),
  );
  const supportingEvidence = visibleCaptures.map((capture) => ({
    capture,
    signedUrl: signedEvidenceUrls[capture.id] ?? null,
    originalUrl:
      originalEvidenceUrls[capture.id] ??
      signedEvidenceUrls[capture.id] ??
      null,
    downloadUrl: capture.storage_path
      ? `/api/dashboard/sessions/${session.id}/evidence/${capture.id}/media?download=1`
      : null,
    title: getEvidenceTitle(capture),
    note: getEvidenceNote(capture),
    kind: getEvidenceKind(capture),
  }));
  const visibleReportSections = (reportSections ?? []).filter(
    (section) => !isHiddenFromReport(section.metadata),
  );
  const normalizedReportSections = normalizeDraftSections(
    visibleReportSections,
    visibleCaptures,
  );
  const derivedFormSections = deriveFormSectionsFromCaptures(visibleCaptures);
  const sanitizedReportStructure = sanitizeReportStructureForSession(
    currentReport?.report_structure ?? null,
    visibleCaptures.map((capture) => capture.id),
  );
  const blueprintSections = normalizeFormBlueprintSections(
    sanitizedReportStructure,
    visibleCaptures,
    visibleReportSections,
  );
  const documentSections =
    blueprintSections.length > 0
      ? blueprintSections
      : normalizedReportSections.length > 0
        ? normalizedReportSections
        : derivedFormSections;
  const formStructureSummary = getFormStructureSummary(
    sanitizedReportStructure,
    documentSections,
  );
  const reviewDocument = buildNormalizedReportModel({
    captures: visibleCaptures,
    sections: documentSections,
    draftSections: visibleReportSections,
    measurements: currentReport?.measurements ?? [],
    findings: currentReport?.findings ?? [],
  });
  const reportDocument = buildUniversalReportDocument({
    captures: visibleCaptures,
    timeZone: profile.timezone,
  });
  const formSourceCaptureIds = getFormSourceCaptureIds(sanitizedReportStructure, documentSections);
  const renderedCaptureIds = new Set(reviewDocument.renderedCaptureIds);
  const missingIncludedCaptures = visibleCaptures.filter(
    (capture) => !renderedCaptureIds.has(capture.id),
  );
  const fallbackSupportingEvidence = supportingEvidence.filter((item) =>
    missingIncludedCaptures.some((capture) => capture.id === item.capture.id),
  );
  const renderedSupportingEvidence = supportingEvidence.filter(
    (item, index, items) =>
      items.findIndex((candidate) => candidate.capture.id === item.capture.id) === index,
  );
  const photoEvidence = renderedSupportingEvidence.filter(
    (item) => item.kind === "photo",
  );
  const noteEvidence = renderedSupportingEvidence.filter(
    (item) =>
      Boolean(item.note) || item.kind === "note" || item.kind === "audio",
  );
  const otherEvidence = renderedSupportingEvidence.filter(
    (item) => item.kind !== "photo" && !noteEvidence.includes(item),
  );
  if (process.env.NODE_ENV !== "production") {
    console.info("[report-evidence]", {
      sessionId: session.id,
      queried: allCaptures.length,
      included: visibleCaptures.length,
      formSources: formSourceCaptureIds.size,
      rendered: renderedCaptureIds.size,
      fallback: fallbackSupportingEvidence.length,
      finalPhotoCount: photoEvidence.length,
      finalNoteCount: noteEvidence.length,
      finalOtherCount: otherEvidence.length,
    });
  }
  const hasPendingEvidence = visibleCaptures.some((capture) => {
    const captureStatus = getCaptureProcessingStatus(capture);
    return (
      captureStatus === "processing" ||
      captureStatus === "pending" ||
      captureStatus === "ready_for_review"
    );
  });
  const isReadyForExport =
    session.review_status === "ready_for_delivery" ||
    session.status === "finalized";
  const reviewedLabel = session.reviewed_at
    ? formatDateTime(session.reviewed_at, profile.timezone)
    : null;
  const markReviewedAction = markReportReviewed.bind(null, session.id);
  const saveAction = saveReport.bind(null, session.id);
  const emailAction = emailReport.bind(null, session.id);
  const shareAction = createReportShareLink.bind(null, session.id);
  const generateReportAction = generateAiReportDraft.bind(null, session.id);
  const generateFinalNotesAction = generateFinalNotesForSession.bind(
    null,
    session.id,
  );
  const saveFinalNotesAction = saveFinalNotes.bind(null, session.id);
  const saveReportEditsAction = currentReport
    ? saveReportEdits.bind(null, currentReport.id)
    : null;
  const shouldAutoPrepareReport = Boolean(
    flowStep === "review" && status.prepare && !status.error && !currentReport,
  );
  const sourceFieldEntries = getDisplayEntries(currentReport?.header_fields);
  const isGenericEvidenceReport =
    formStructureSummary.source === "generic_fallback";
  const displayReportTitle = getDisplayReportTitle(currentReport, session, {
    genericFallback: isGenericEvidenceReport,
  });
  const isEditingReport = Boolean(
    flowStep === "review" && currentReport && status.edit,
  );
  const isCompletedReportView = Boolean(
    flowStep === "review" && isReadyForExport && !isEditingReport,
  );
  if (
    currentReport &&
    getDiagnosticProcedureInfo(currentReport) &&
    flowStep !== "export"
  ) {
    return (
      <DiagnosticProcedureReport
        session={session}
        currentReport={currentReport}
        sections={visibleReportSections}
        captures={visibleCaptures}
        supportingEvidence={supportingEvidence}
        reportPath={reportPath}
        origin={origin}
        markReviewedAction={markReviewedAction}
        showApprovalAction={flowStep === "approve"}
        isReadyForExport={isReadyForExport}
        timeZone={profile.timezone}
      />
    );
  }
  return (
    <main className="page-shell dashboard-shell report-preview-shell report-review-shell">
      <div className="section-header page-header report-preview-header report-review-header">
        <div>
          <p className="eyebrow guided-eyebrow">
            {isCompletedReportView
              ? "Completed"
              : flowStep === "approve"
              ? "Approve"
              : flowStep === "export"
                ? "Export"
                : "Review"}
          </p>
          <h1>
            {isCompletedReportView
              ? "Completed report"
              : flowStep === "approve"
              ? "Approve report"
              : flowStep === "export"
                ? "Export report"
                : "Review items"}
          </h1>
          <p className="muted">
            {isCompletedReportView
              ? "Review the approved report, make changes, or export the finished document."
              : flowStep === "approve"
              ? "Confirm the finished report before approving it for delivery."
              : flowStep === "export"
                ? "Download, send, or securely share the approved report."
                : "Check each item and make any final report changes."}
          </p>
        </div>
        <div className="page-actions report-preview-actions compact-report-actions">
          <span
            className={
              isReadyForExport && !isEditingReport
                ? "status-pill success"
                : "status-pill neutral"
            }
          >
            {isEditingReport && isReadyForExport
              ? "Editing approved report"
              : isReadyForExport
                ? "Approved"
                : "Review Required"}
          </span>
          {currentReport && flowStep === "review" ? (
            <Link
              href={
                isEditingReport
                  ? `/dashboard/sessions/${session.id}/report`
                  : `/dashboard/sessions/${session.id}/report?edit=1`
              }
              className="button button-secondary touch-target"
            >
              {isEditingReport ? "View report" : "Edit report"}
            </Link>
          ) : null}
          {isReadyForExport && flowStep === "review" && !isEditingReport ? (
            <Link
              href={`/dashboard/sessions/${session.id}/export`}
              className="button button-primary touch-target"
            >
              Export report
            </Link>
          ) : null}
        </div>
      </div>

      {shouldAutoPrepareReport ? (
        <AutoPrepareReport
          action={generateReportAction}
          sessionId={session.id}
        />
      ) : null}

      {session.created_by === profile.id && profile.role !== "reviewer" && (
        <InspectionAssets key={session.id} session={session.id} userID={profile.user_id} organizationID={profile.organization_id} />
      )}
      <div className="report-alert-stack">
      {(status.reviewed || status.approved_draft) && <ReportUsage workspace={{ supabase, profile }} completed />}
        {status.error ? <p className="error">{status.error}</p> : null}
        {status.emailed ? <p className="success">Report email sent.</p> : null}
        {status.shared ? (
          <p className="success">Secure share link generated.</p>
        ) : null}
        {status.saved ? <p className="success">Report saved.</p> : null}
        {status.edited ? (
          <p className="success">Report changes saved.</p>
        ) : null}
        {status.reviewed ? (
          <p className="success">Approved and ready to export.</p>
        ) : null}
        {status.draft ? (
          <p className="success">Report is ready for review.</p>
        ) : null}
        {status.approved_draft ? (
          <p className="success">Report approved and ready to export.</p>
        ) : null}
        {status.disabled ? (
          <p className="success">Share link disabled.</p>
        ) : null}
        {status.notes ? <p className="success">Final notes saved.</p> : null}
        {status.notes_generated ? (
          <p className="success">Executive summary prepared.</p>
        ) : null}
        {isEditingReport && isReadyForExport ? (
          <p className="notice warning">
            This report is approved. Saving a change will return it to approval
            before it can be exported again.
          </p>
        ) : null}
      </div>

      {flowStep !== "export" ? (
        <div className="report-review-layout report-document-layout">
          <div className="report-workspace-column">
          <ReportReview
            reportSections={reportSections ?? []}
            currentReport={currentReport}
            isEditingReport={isEditingReport}
            generateReportAction={generateReportAction}
            hasPendingEvidence={hasPendingEvidence}
            hasPrepareError={Boolean(status.error)}
            noteEvidence={noteEvidence}
            otherEvidence={otherEvidence}
            photoEvidence={photoEvidence}
            reviewDocument={reviewDocument}
            supportingEvidence={supportingEvidence}
            includedReviewSummary={includedReviewSummary}
            session={session}
            saveReportEditsAction={saveReportEditsAction}
            sourceFieldEntries={sourceFieldEntries}
            facilityName={
              profile.company_profile?.facility_name ??
              profile.company_profile?.company_name ??
              profile.organization.name
            }
            facilityLocation={[
              profile.company_profile?.facility_city,
              profile.company_profile?.facility_region,
            ]
              .filter(Boolean)
              .join(", ")}
            displayReportTitle={displayReportTitle}
            isGenericEvidenceReport={isGenericEvidenceReport}
            reportDocument={reportDocument}
            timeZone={profile.timezone}
            hasSignature={hasRenderedSignature}
            isReadyForExport={isReadyForExport}
          />

          {isEditingReport ? (
            <FinalNotesEditor
              defaultValue={session.final_notes ?? ""}
              editedByUser={session.final_notes_edited_by_user}
              includeInExport={session.include_final_notes_in_export}
              generateAction={generateFinalNotesAction}
              saveAction={saveFinalNotesAction}
            />
          ) : null}

          <InspectorFacilityPanel
            profile={profile}
            sessionId={session.id}
            signatures={signatures ?? []}
            signatureUrls={signatureUrls}
            isEditingReport={isEditingReport}
          />
            {flowStep === "review" ? (
              <section className={`card ${flowStyles.nextAction}`}>
                <div className={flowStyles.nextActionCopy}>
                  <p className="eyebrow">
                    {isEditingReport
                      ? "Editing"
                      : isReadyForExport
                        ? "Completed"
                        : "Next"}
                  </p>
                  <h2>
                    {isEditingReport
                      ? "Finish your changes"
                      : isReadyForExport
                        ? "Approved report"
                        : "Ready to approve?"}
                  </h2>
                  <p className="muted">
                    {isEditingReport
                      ? "Changes save automatically. Return to the report view when you are finished."
                      : isReadyForExport
                        ? "This report is approved and ready to export. You can still edit it; saved changes require approval again."
                        : "Continue when the item details and report read correctly."}
                  </p>
                </div>
                {currentReport && isEditingReport ? (
                  <Link
                    className="button button-secondary touch-target"
                    href={`/dashboard/sessions/${session.id}/report`}
                  >
                    View report
                  </Link>
                ) : currentReport && isReadyForExport ? (
                  <div className="form-actions report-inline-actions">
                    <Link
                      className="button button-secondary touch-target"
                      href={`/dashboard/sessions/${session.id}/report?edit=1`}
                    >
                      Edit report
                    </Link>
                    <Link
                      className="button button-primary touch-target"
                      href={`/dashboard/sessions/${session.id}/export`}
                    >
                      Export report
                    </Link>
                  </div>
                ) : currentReport ? (
                  <Link
                    className="button button-primary touch-target"
                    href={`/dashboard/sessions/${session.id}/approve`}
                  >
                    Continue to approval
                  </Link>
                ) : (
                  <span
                    className="button button-secondary touch-target"
                    aria-disabled="true"
                  >
                    Preparing report…
                  </span>
                )}
              </section>
            ) : null}
          </div>

          {flowStep === "approve" ? (
            <div className={flowStyles.approvalColumn}>
              <InlineReviewPanel
                isReadyForExport={isReadyForExport}
                markReviewedAction={markReviewedAction}
                missingEvidenceCount={evidence.missing.length}
                reviewedBy={reviewer?.full_name ?? session.reviewed_by}
                reviewedLabel={reviewedLabel}
              />
              {isReadyForExport ? (
                <Link
                  className="button button-primary touch-target"
                  href={`/dashboard/sessions/${session.id}/export`}
                >
                  Continue to export
                </Link>
              ) : null}
            </div>
          ) : null}
        </div>
      ) : (
        <div className={flowStyles.exportLayout}>
          <section className={`card ${flowStyles.exportSummary}`}>
            <div className={flowStyles.exportSummaryCopy}>
              <p className="eyebrow">Approved report</p>
              <h2>{displayReportTitle}</h2>
              <p className="muted">
                {reviewedLabel
                  ? `Approved ${reviewedLabel}${reviewer?.full_name ? ` by ${reviewer.full_name}` : ""}.`
                  : "Approval is required before delivery options unlock."}
              </p>
            </div>
            <span className={flowStyles.approvalStatus}>
              {isReadyForExport ? "Approved" : "Approval required"}
            </span>
            <div className="form-actions report-inline-actions">
              <Link
                className="button button-secondary touch-target"
                href={`/dashboard/sessions/${session.id}/report`}
              >
                View report
              </Link>
              <Link
                className="button button-secondary touch-target"
                href={`/dashboard/sessions/${session.id}/report?edit=1`}
              >
                Edit report
              </Link>
            </div>
          </section>

          <ExportPanel
            emailAction={emailAction}
            isReadyForExport={isReadyForExport}
            origin={origin}
            reportPath={reportPath}
            saveAction={saveAction}
            sessionId={session.id}
            shareAction={shareAction}
            shareTokens={shareTokens ?? []}
            timeZone={profile.timezone}
            reportTemplates={reportTemplateRows ?? []}
          />
        </div>
      )}
    </main>
  );
}
