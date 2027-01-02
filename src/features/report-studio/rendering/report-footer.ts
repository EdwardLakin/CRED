import { escapeHtml } from "./html";
import type { ExportBranding } from "./types";

export function buildPrintFooterHtml(params: { organizationName: string; reportId?: string | null; generatedAt: string; branding?: ExportBranding | null }) {
  const brand = params.branding;
  const reportId = params.reportId?.trim() || "Report";
  const name = brand?.display_name?.trim() || params.organizationName;
  const contact = [brand?.phone, brand?.email, brand?.website].filter(Boolean).join(" · ");
  const parts = [escapeHtml(name)];
  if (brand?.show_contact_info !== false && contact) parts.push(escapeHtml(contact));
  if (brand?.footer_text) parts.push(escapeHtml(brand.footer_text));
  if (brand?.show_confidentiality_note) parts.push("Confidential");
  if (brand?.show_report_id !== false) parts.push(escapeHtml(reportId));
  if (brand?.show_page_date !== false) parts.push(escapeHtml(params.generatedAt));
  return `<footer style="break-inside:avoid;text-align:center;border-top:1px solid #d8e2ef;margin-top:24px;padding:16px 0;color:#475569;font:14px/1.6 system-ui">
    <strong style="color:#172033">Created with CRED</strong><br>
    Voice-powered inspections and professional reporting.
    <div style="display:flex;flex-wrap:wrap;justify-content:center;column-gap:22px">
      <a style="color:#184fc2;text-decoration:underline;padding:10px 0" href="https://credinspections.com/sign-up" target="_blank" rel="noopener noreferrer">Create your own inspection</a>
      <a style="color:#184fc2;text-decoration:underline;padding:10px 0" href="https://credinspections.com/business" target="_blank" rel="noopener noreferrer">CRED for Business</a>
    </div>
  </footer><footer class="print-page-footer branded-report-footer" aria-hidden="true">${parts.map((part) => `<span>${part}</span>`).join("")}</footer>`;
}
