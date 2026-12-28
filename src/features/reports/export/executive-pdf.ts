import PDFDocument from "pdfkit";

import type { WorkspaceBrandProfile } from "@/features/branding/types";
import type {
  FinalReportDetail,
  FinalReportSnapshot,
} from "@/features/reports/final-report-snapshot";

export type ExecutivePdfAssets = Readonly<{
  logo?: Buffer | null;
  media?: Readonly<Record<string, Buffer | null | undefined>>;
}>;

const PAGE_WIDTH = 612;
const PAGE_HEIGHT = 792;
const MARGIN_X = 52;
const CONTENT_WIDTH = PAGE_WIDTH - MARGIN_X * 2;
const CONTENT_BOTTOM = PAGE_HEIGHT - 62;

type ExecutivePdfStyle = WorkspaceBrandProfile["report_style"];

function getExecutiveStyle(branding: WorkspaceBrandProfile) {
  return branding.report_style as ExecutivePdfStyle | undefined;
}

function getWatermarkText(style: ExecutivePdfStyle | undefined) {
  const watermark = style?.watermark;
  if (!watermark || watermark.option === "none") return "";
  if (watermark.draftOnly) return "";
  if (watermark.option === "custom_text") return watermark.text.trim();
  return watermark.option.toUpperCase();
}

function safeHex(value: string | null | undefined, fallback: string) {
  return typeof value === "string" && /^#[0-9a-f]{6}$/i.test(value)
    ? value
    : fallback;
}

function collectPdf(doc: PDFKit.PDFDocument): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = [];
    doc.on("data", (chunk: Buffer | Uint8Array) =>
      chunks.push(Buffer.from(chunk)),
    );
    doc.on("end", () => resolve(Buffer.concat(chunks)));
    doc.on("error", reject);
  });
}

function ensureSpace(doc: PDFKit.PDFDocument, needed: number) {
  if (doc.y + needed <= CONTENT_BOTTOM) return;
  doc.addPage();
}

function sectionHeading(
  doc: PDFKit.PDFDocument,
  title: string,
  primary: string,
) {
  ensureSpace(doc, 52);
  doc
    .moveTo(MARGIN_X, doc.y)
    .lineTo(MARGIN_X + 28, doc.y)
    .lineWidth(3)
    .strokeColor(primary)
    .stroke();
  doc.moveDown(0.65);
  doc
    .font("Helvetica-Bold")
    .fontSize(15)
    .fillColor("#172033")
    .text(title, MARGIN_X, doc.y, { width: CONTENT_WIDTH });
  doc.moveDown(0.7);
}

function drawDetailRows(
  doc: PDFKit.PDFDocument,
  rows: readonly FinalReportDetail[],
  options: {
    columns?: 1 | 2;
    compact?: boolean;
    muted?: string;
    x?: number;
    width?: number;
  } = {},
) {
  if (!rows.length) return;
  const columns = options.columns ?? 2;
  const gap = 18;
  const baseX = options.x ?? MARGIN_X;
  const availableWidth = options.width ?? CONTENT_WIDTH;
  const width = (availableWidth - gap * (columns - 1)) / columns;
  for (let start = 0; start < rows.length; start += columns) {
    const group = rows.slice(start, start + columns);
    doc.font("Helvetica-Bold").fontSize(7.5);
    const labelHeight = Math.max(
      ...group.map((entry) =>
        doc.heightOfString(entry.label.toUpperCase(), {
          width,
          characterSpacing: 0.6,
        }),
      ),
    );
    doc.font("Helvetica").fontSize(9.5);
    const valueHeight = Math.max(
      ...group.map((entry) =>
        doc.heightOfString(entry.value, { width, lineGap: 1 }),
      ),
    );
    const valueOffset = Math.max(13, labelHeight + 4);
    const minimumContentHeight = options.compact ? 28 : 36;
    const bottomPadding = options.compact ? 4 : 8;
    const groupHeight =
      Math.max(minimumContentHeight, valueOffset + valueHeight) + bottomPadding;

    ensureSpace(doc, groupHeight);
    const y = doc.y;
    group.forEach((row, column) => {
      const x = baseX + column * (width + gap);
      doc
        .font("Helvetica-Bold")
        .fontSize(7.5)
        .fillColor(options.muted ?? "#667085")
        .text(row.label.toUpperCase(), x, y, {
          width,
          characterSpacing: 0.6,
        });
      doc
        .font("Helvetica")
        .fontSize(9.5)
        .fillColor("#172033")
        .text(row.value, x, y + valueOffset, { width, lineGap: 1 });
    });
    doc.y = y + groupHeight;
  }
}

function drawImage(
  doc: PDFKit.PDFDocument,
  asset: Buffer | null | undefined,
  x: number,
  y: number,
  width: number,
  height: number,
  border: string,
) {
  if (!asset) {
    doc.roundedRect(x, y, width, height, 7).fillAndStroke("#F5F7FA", border);
    doc
      .font("Helvetica")
      .fontSize(8)
      .fillColor("#7A8495")
      .text("Preview unavailable", x + 10, y + height / 2 - 5, {
        width: width - 20,
        align: "center",
      });
    return;
  }
  try {
    doc.image(asset, x, y, {
      fit: [width, height],
      align: "center",
      valign: "center",
    });
  } catch {
    doc
      .font("Helvetica")
      .fontSize(8)
      .fillColor("#7A8495")
      .text("Preview unavailable", x + 10, y + height / 2 - 5, {
        width: width - 20,
        align: "center",
      });
  }
}

function getPrimaryMediaHeight(style: ExecutivePdfStyle | undefined) {
  const size = style?.evidenceImageSize ?? "standard";
  return size === "compact"
    ? 112
    : size === "large"
      ? 224
      : size === "full_width"
        ? 270
        : 190;
}

export function photoRows(mediaIds: readonly string[], height: number) {
  const rows: { ids: readonly string[]; height: number }[] = [];
  if (mediaIds.length === 1) return [{ ids: mediaIds, height }];
  const three = mediaIds.length === 3;
  if (three) rows.push({ ids: mediaIds.slice(0, 1), height: Math.round(height * 1.42) });
  for (let i = three ? 1 : 0; i < mediaIds.length; i += 2) {
    rows.push({ ids: mediaIds.slice(i, i + 2), height: Math.min(height, three ? 180 : 200) });
  }
  return rows;
}

function drawItemMedia(
  doc: PDFKit.PDFDocument,
  rows: ReturnType<typeof photoRows>,
  assets: ExecutivePdfAssets,
  border: string,
  heading: string,
  labels: ReadonlyMap<string, string>,
) {
  const gap = 12;
  for (const row of rows) {
    const hasLabels = row.ids.some(id => labels.has(id));
    const rowHeight = row.height + (hasLabels ? 17 : 0) + gap;
    if (doc.y + rowHeight > CONTENT_BOTTOM) {
      doc.addPage();
      doc.font("Helvetica-Bold").fontSize(10).fillColor("#334155")
        .text(heading + "  /  continued", MARGIN_X, doc.y, { width: CONTENT_WIDTH, height: 26, ellipsis: true });
      doc.y += 10;
    }
    const top = doc.y;
    const width = row.ids.length === 1 ? CONTENT_WIDTH : (CONTENT_WIDTH - gap) / 2;
    row.ids.forEach((id, column) => {
      const x = MARGIN_X + column * (width + gap);
      drawImage(doc, assets.media?.[id], x, top, width, row.height, border);
      const label = labels.get(id);
      if (label) doc.font("Helvetica").fontSize(8).fillColor("#52667D")
        .text(label, x, top + row.height + 4, { width, align: "center", lineBreak: false });
    });
    doc.y = top + rowHeight;
  }
}

function drawCompactOpening(
  doc: PDFKit.PDFDocument,
  snapshot: FinalReportSnapshot,
  branding: WorkspaceBrandProfile,
  assets: ExecutivePdfAssets,
  primary: string,
  accent: string,
  border: string,
  muted: string,
) {
  const style = getExecutiveStyle(branding);
  if (assets.logo && style?.showCoverLogo !== false) {
    try {
      doc.image(assets.logo, MARGIN_X, 46, { fit: [122, 38] });
    } catch {
      // Text identity remains available.
    }
  }
  doc
    .font("Helvetica-Bold")
    .fontSize(9)
    .fillColor(accent)
    .text(snapshot.organizationName, MARGIN_X, 50, {
      width: CONTENT_WIDTH,
      align: "right",
    });
  doc
    .moveTo(MARGIN_X, 98)
    .lineTo(MARGIN_X + CONTENT_WIDTH, 98)
    .lineWidth(1)
    .strokeColor(border)
    .stroke();
  doc
    .font("Helvetica-Bold")
    .fontSize(8)
    .fillColor(primary)
    .text(snapshot.reportType.toUpperCase(), MARGIN_X, 118, {
      characterSpacing: 1,
    });
  doc
    .font("Helvetica-Bold")
    .fontSize(24)
    .fillColor("#172033")
    .text(snapshot.reportTitle, MARGIN_X, 137, { width: CONTENT_WIDTH });
  doc.moveDown(0.6);
  drawDetailRows(
    doc,
    [
      { label: "Report reference", value: snapshot.reportId },
      { label: "Report date", value: snapshot.reportDate },
      ...snapshot.identity,
    ].slice(0, 6),
    { columns: 2 },
  );
  ensureSpace(doc, 98);
  const summaryHeight = Math.max(
    80,
    doc.font("Helvetica").fontSize(11).heightOfString(snapshot.summary, {
      width: CONTENT_WIDTH - 32,
      lineGap: 3,
    }) + 42,
  );
  doc.roundedRect(MARGIN_X, doc.y, CONTENT_WIDTH, summaryHeight, 9).fill(muted);
  const summaryY = doc.y;
  doc
    .font("Helvetica-Bold")
    .fontSize(8)
    .fillColor(primary)
    .text("EXECUTIVE SUMMARY", MARGIN_X + 16, summaryY + 15, {
      characterSpacing: 0.9,
    });
  doc
    .font("Helvetica")
    .fontSize(10)
    .fillColor("#263044")
    .text(snapshot.summary, MARGIN_X + 16, summaryY + 36, {
      width: CONTENT_WIDTH - 32,
      lineGap: 3,
    });
  doc.y = summaryY + summaryHeight + 24;
}

function drawCover(
  doc: PDFKit.PDFDocument,
  snapshot: FinalReportSnapshot,
  branding: WorkspaceBrandProfile,
  assets: ExecutivePdfAssets,
  primary: string,
  accent: string,
  border: string,
  muted: string,
) {
  const style = getExecutiveStyle(branding);
  const coverBackground = safeHex(style?.coverBackgroundColor, "#FFFFFF");
  if (coverBackground !== "#FFFFFF") {
    doc.rect(0, 0, PAGE_WIDTH, PAGE_HEIGHT).fill(coverBackground);
  }
  if (assets.logo && style?.showCoverLogo !== false) {
    try {
      doc.image(assets.logo, MARGIN_X, 45, {
        fit: [150, 46],
        valign: "center",
      });
    } catch {
      // The organization name remains the accessible identity fallback.
    }
  }
  if (style?.showCoverCompanyInfo !== false) {
    doc
      .font("Helvetica-Bold")
      .fontSize(10)
      .fillColor(accent)
      .text(snapshot.organizationName, MARGIN_X, 50, {
        width: CONTENT_WIDTH,
        align: "right",
      });
  }
  if (branding.tagline && style?.showCoverCompanyInfo !== false) {
    doc
      .font("Helvetica")
      .fontSize(8)
      .fillColor("#667085")
      .text(branding.tagline, MARGIN_X, 66, {
        width: CONTENT_WIDTH,
        align: "right",
      });
  }
  doc
    .moveTo(MARGIN_X, 101)
    .lineTo(PAGE_WIDTH - MARGIN_X, 101)
    .lineWidth(1)
    .strokeColor(border)
    .stroke();

  doc
    .font("Helvetica-Bold")
    .fontSize(8.5)
    .fillColor(primary)
    .text(snapshot.reportType.toUpperCase(), MARGIN_X, 134, {
      characterSpacing: 1.5,
    });
  if (style?.showCoverTitle !== false) {
    doc
      .font("Helvetica-Bold")
      .fontSize(31)
      .fillColor("#111827")
      .text(snapshot.reportTitle, MARGIN_X, 158, {
        width: CONTENT_WIDTH,
        lineGap: 2,
        align: style?.coverTitleAlignment ?? "left",
      });
  }
  const titleBottom = doc.y;

  doc.y = Math.max(titleBottom + 28, 242);
  const coverRows = [
    ...(style?.showCoverReportId === false
      ? []
      : [{ label: "Report reference", value: snapshot.reportId }]),
    ...(style?.showCoverDate === false
      ? []
      : [{ label: "Report date", value: snapshot.reportDate }]),
    ...snapshot.identity.filter((row) => {
      if (/customer|client/i.test(row.label)) return style?.showCoverClient !== false;
      if (/asset|equipment|subject/i.test(row.label)) return style?.showCoverAsset !== false;
      if (/location|address/i.test(row.label)) return style?.showCoverLocation !== false;
      return true;
    }),
  ].slice(0, 8);
  drawDetailRows(doc, coverRows, { columns: 2, muted: "#667085" });

  const summaryY = Math.max(doc.y + 8, 356);
  const summaryHeight = Math.max(
    128,
    doc.font("Helvetica").fontSize(11).heightOfString(snapshot.summary, {
      width: CONTENT_WIDTH - 36,
      lineGap: 4,
    }) + 58,
  );
  doc
    .roundedRect(MARGIN_X, summaryY, CONTENT_WIDTH, summaryHeight, 10)
    .fill(muted);
  doc
    .font("Helvetica-Bold")
    .fontSize(8)
    .fillColor(primary)
    .text("EXECUTIVE SUMMARY", MARGIN_X + 18, summaryY + 18, {
      characterSpacing: 1,
    });
  doc
    .font("Helvetica")
    .fontSize(11)
    .fillColor("#263044")
    .text(snapshot.summary, MARGIN_X + 18, summaryY + 41, {
      width: CONTENT_WIDTH - 36,
      lineGap: 4,
    });

  const metricsY = summaryY + summaryHeight + 24;
  const metrics = (
    [
      ["Documented items", snapshot.totals.items],
      ["Supporting photos", snapshot.totals.photos],
      ["Forms & documents", snapshot.totals.documents],
    ] as const
  )
    .filter(([, value]) => value > 0)
    .map(([label, value]) => [label, String(value)] as const);
  if (!metrics.length) {
    doc.y = metricsY;
    return;
  }
  const metricWidth = (CONTENT_WIDTH - 9 * (metrics.length - 1)) / metrics.length;
  metrics.forEach(([label, value], index) => {
    const x = MARGIN_X + index * (metricWidth + 9);
    doc.roundedRect(x, metricsY, metricWidth, 62, 8).strokeColor(border).stroke();
    doc
      .font("Helvetica-Bold")
      .fontSize(20)
      .fillColor(accent)
      .text(value, x + 12, metricsY + 10, { width: metricWidth - 24 });
    doc
      .font("Helvetica")
      .fontSize(7.5)
      .fillColor("#667085")
      .text(label.toUpperCase(), x + 12, metricsY + 38, {
        width: metricWidth - 24,
        characterSpacing: 0.5,
      });
  });
  doc.y = metricsY + 76;
}

function severityColor(label: string) {
  const key = label.trim().toLowerCase();
  if (key === "critical") return "#9E2B25";
  if (key === "high") return "#A65A16";
  if (key === "medium") return "#7A6318";
  return "#4A5568";
}

function drawItems(
  doc: PDFKit.PDFDocument,
  snapshot: FinalReportSnapshot,
  assets: ExecutivePdfAssets,
  primary: string,
  border: string,
  branding: WorkspaceBrandProfile,
  startOnNewPage = true,
) {
  if (!snapshot.items.length) return;
  const style = getExecutiveStyle(branding);
  if (startOnNewPage) doc.addPage();
  sectionHeading(doc, "Documented Items", primary);
  const times = new Map(snapshot.media.map(media => [media.id, media.captureLabel]));
  snapshot.items.forEach((item, index) => {
    const rows = photoRows(item.mediaIds, getPrimaryMediaHeight(style));
    const labels = new Map<string, string>();
    item.mediaIds.forEach((id, i) => {
      const parts = [
        item.mediaIds.length > 1 && style?.captions !== false ? "Photo " + (i + 1) : "",
        style?.timestamps !== false ? times.get(id) : "",
      ].filter(Boolean);
      if (parts.length) labels.set(id, parts.join("  ·  "));
    });
    doc.font("Helvetica-Bold").fontSize(17);
    const titleHeight = doc.heightOfString(item.title, { width: CONTENT_WIDTH });
    let descriptionHeight = 0;
    if (item.description) {
      doc.font("Helvetica").fontSize(10);
      descriptionHeight =
        doc.heightOfString(item.description, {
          width: CONTENT_WIDTH,
          lineGap: 3,
        }) + 10;
    }
    const introHeight = 18 + titleHeight + 7 + descriptionHeight;
    const minimumTogether = item.mediaIds.length
      ? introHeight + getPrimaryMediaHeight(style) + 14
      : Math.max(98, introHeight);
    const groupHeight = introHeight + rows.reduce((sum, row) => sum + row.height + 29, 0) + 18;
    const reserve = rows.length && groupHeight <= CONTENT_BOTTOM - 56
      ? groupHeight : Math.max(minimumTogether, introHeight + (rows[0]?.height ?? 0) + 30);
    ensureSpace(doc, Math.min(reserve, CONTENT_BOTTOM - 56));
    const startY = doc.y;
    if (style?.evidenceNumbering !== false) {
      doc
        .font("Helvetica-Bold")
        .fontSize(7.5)
        .fillColor(primary)
        .text(`ITEM ${String(index + 1).padStart(2, "0")}`, MARGIN_X, startY, {
          characterSpacing: 1,
        });
    }
    const topRight = [item.severity ? `${item.severity} severity` : null, /^documented item$/i.test(item.category ?? "") ? null : item.category]
      .filter(Boolean)
      .join("  ·  ");
    if (topRight) {
      doc
        .font(item.severity ? "Helvetica-Bold" : "Helvetica")
        .fontSize(7.5)
        .fillColor(item.severity ? severityColor(item.severity) : "#667085")
        .text(topRight.toUpperCase(), MARGIN_X, startY, {
          width: CONTENT_WIDTH,
          align: "right",
          characterSpacing: 0.5,
        });
    }
    doc
      .font("Helvetica-Bold")
      .fontSize(17)
      .fillColor("#172033")
      .text(item.title, MARGIN_X, startY + 18, { width: CONTENT_WIDTH });
    doc.y += 7;
    if (item.description) {
      doc
        .font("Helvetica")
        .fontSize(10)
        .fillColor("#374151")
        .text(item.description, MARGIN_X, doc.y, {
          width: CONTENT_WIDTH,
          lineGap: 3,
        });
      doc.moveDown(0.7);
    }
    drawItemMedia(doc, rows, assets, border, item.title, labels);
    drawDetailRows(
      doc,
      item.details.filter(
        (detail) => style?.timestamps !== false || !/captured|date|time/i.test(detail.label),
      ),
      { columns: 2 },
    );
    if (item.recommendations.length) {
      ensureSpace(doc, 44);
      doc
        .font("Helvetica-Bold")
        .fontSize(8)
        .fillColor("#667085")
        .text("NEXT ACTION", MARGIN_X, doc.y, { characterSpacing: 0.8 });
      doc.moveDown(0.35);
      item.recommendations.forEach((recommendation) => {
        ensureSpace(doc, 24);
        doc
          .font("Helvetica")
          .fontSize(9.5)
          .fillColor("#263044")
          .text(`-  ${recommendation}`, MARGIN_X + 3, doc.y, {
            width: CONTENT_WIDTH - 3,
            lineGap: 2,
          });
        doc.moveDown(0.25);
      });
    }
    doc.moveDown(0.8);
    doc
      .moveTo(MARGIN_X, doc.y)
      .lineTo(PAGE_WIDTH - MARGIN_X, doc.y)
      .lineWidth(0.6)
      .strokeColor(border)
      .stroke();
    doc.moveDown(1.1);
  });
}

function drawDocuments(
  doc: PDFKit.PDFDocument,
  snapshot: FinalReportSnapshot,
  assets: ExecutivePdfAssets,
  primary: string,
  border: string,
  branding: WorkspaceBrandProfile,
) {
  if (!snapshot.documents.length) return;
  const style = getExecutiveStyle(branding);
  ensureSpace(doc, 130);
  sectionHeading(doc, "Forms & Documents", primary);
  snapshot.documents.forEach((document, index) => {
    ensureSpace(doc, 106);
    const y = doc.y;
    const previewWidth = document.mediaId ? 112 : 0;
    if (document.mediaId) {
      drawImage(
        doc,
        assets.media?.[document.mediaId],
        MARGIN_X,
        y,
        previewWidth,
        82,
        border,
      );
    }
    const copyX = MARGIN_X + (previewWidth ? previewWidth + 16 : 0);
    const copyWidth = CONTENT_WIDTH - (previewWidth ? previewWidth + 16 : 0);
    doc
      .font("Helvetica-Bold")
      .fontSize(7.5)
      .fillColor(primary)
      .text(`DOCUMENT ${String(index + 1).padStart(2, "0")}`, copyX, y, {
        width: copyWidth,
        characterSpacing: 0.8,
      });
    doc
      .font("Helvetica-Bold")
      .fontSize(14)
      .fillColor("#172033")
      .text(document.title, copyX, y + 17, { width: copyWidth });
    if (document.summary) {
      doc
        .font("Helvetica")
        .fontSize(9)
        .fillColor("#4B5563")
        .text(document.summary, copyX, doc.y + 5, {
          width: copyWidth,
          lineGap: 2,
        });
    }
    doc.y = Math.max(doc.y + 9, y + (previewWidth ? 92 : 72));
    drawDetailRows(
      doc,
      document.details.filter(
        (detail) => style?.timestamps !== false || !/captured|date|time/i.test(detail.label),
      ),
      { columns: 2 },
    );
  });
}

function drawSections(
  doc: PDFKit.PDFDocument,
  snapshot: FinalReportSnapshot,
  primary: string,
) {
  snapshot.sections.forEach((section) => {
    ensureSpace(doc, 95);
    const title = section.id === "final-notes" ? "Closing Notes" : section.title;
    sectionHeading(doc, title, primary);
    if (section.summary) {
      doc
        .font("Helvetica")
        .fontSize(10)
        .fillColor("#374151")
        .text(section.summary, MARGIN_X, doc.y, {
          width: CONTENT_WIDTH,
          lineGap: 3,
        });
      doc.moveDown(0.7);
    }
    drawDetailRows(doc, section.rows, {
      columns: 2,
      compact: section.title === "Source Index",
    });
    doc.moveDown(0.45);
  });
}

function drawCompletion(
  doc: PDFKit.PDFDocument,
  snapshot: FinalReportSnapshot,
  primary: string,
  border: string,
) {
  const hasCompletion = Boolean(
    snapshot.approval.reviewedBy || snapshot.approval.approvedAt,
  );
  if (!hasCompletion) return;
  ensureSpace(doc, 154);
  sectionHeading(doc, "Report Completion", primary);
  const y = doc.y;
  doc.roundedRect(MARGIN_X, y, CONTENT_WIDTH, 102, 9).strokeColor(border).stroke();
  const completionRows = [
    snapshot.approval.reviewedBy
      ? { label: "Completed by", value: snapshot.approval.reviewedBy }
      : null,
    snapshot.approval.approvedAt
      ? { label: "Completed", value: snapshot.approval.approvedAt }
      : null,
  ].filter((value): value is FinalReportDetail => Boolean(value));
  doc.y = y + 18;
  drawDetailRows(doc, completionRows, {
    columns: 2,
    x: MARGIN_X + 18,
    width: CONTENT_WIDTH - 36,
  });
  doc.y = Math.max(doc.y, y + 118);
}

function addPageFurniture(
  doc: PDFKit.PDFDocument,
  snapshot: FinalReportSnapshot,
  border: string,
  branding: WorkspaceBrandProfile,
) {
  const style = getExecutiveStyle(branding);
  const watermarkText = getWatermarkText(style);
  const showPageNumber = style ? style.showPageNumber : true;
  const footerLabel =
    branding.footer_text?.trim() ||
    (branding.show_confidentiality_note || style?.showConfidentialityLabel
      ? "Confidential"
      : style?.showGeneratedByCred ? "CRED" : "");
  const range = doc.bufferedPageRange();
  for (let pageIndex = range.start; pageIndex < range.start + range.count; pageIndex += 1) {
    doc.switchToPage(pageIndex);
    const originalBottomMargin = doc.page.margins.bottom;
    doc.page.margins.bottom = 0;
    if (watermarkText) {
      const opacity =
        style?.watermark.opacity === "strong"
          ? 0.15
          : style?.watermark.opacity === "standard"
            ? 0.1
            : 0.065;
      doc.save();
      doc.opacity(opacity);
      doc
        .font("Helvetica-Bold")
        .fontSize(48)
        .fillColor("#64748B")
        .rotate(style?.watermark.placement === "diagonal" ? -34 : 0, {
          origin: [PAGE_WIDTH / 2, PAGE_HEIGHT / 2],
        })
        .text(watermarkText, 56, PAGE_HEIGHT / 2 - 24, {
          width: PAGE_WIDTH - 112,
          align: "center",
        });
      doc.restore();
    }
    if (pageIndex > 0) {
      doc
        .font("Helvetica")
        .fontSize(7.5)
        .fillColor("#7A8495")
        .text(snapshot.organizationName, MARGIN_X, 29, {
          width: CONTENT_WIDTH / 2,
        });
      if (branding.show_report_id) {
        doc.text(snapshot.reportId, MARGIN_X + CONTENT_WIDTH / 2, 29, {
          width: CONTENT_WIDTH / 2,
          align: "right",
        });
      }
      doc
        .moveTo(MARGIN_X, 43)
        .lineTo(PAGE_WIDTH - MARGIN_X, 43)
        .lineWidth(0.5)
        .strokeColor(border)
        .stroke();
    }
    if (footerLabel || showPageNumber) {
      doc
        .moveTo(MARGIN_X, PAGE_HEIGHT - 42)
        .lineTo(PAGE_WIDTH - MARGIN_X, PAGE_HEIGHT - 42)
        .lineWidth(0.5)
        .strokeColor(border)
        .stroke();
      doc.font("Helvetica").fontSize(7.5).fillColor("#7A8495");
      if (footerLabel) {
        doc.text(footerLabel, MARGIN_X, PAGE_HEIGHT - 31, {
          width: CONTENT_WIDTH / 2,
        });
      }
      if (showPageNumber) {
        doc.text(`Page ${pageIndex + 1} of ${range.count}`, MARGIN_X, PAGE_HEIGHT - 31, {
          width: CONTENT_WIDTH,
          align: "right",
          lineBreak: false,
        });
      }
    }
    doc.page.margins.bottom = originalBottomMargin;
  }
}

export async function renderExecutiveReportPdf(params: {
  snapshot: FinalReportSnapshot;
  branding: WorkspaceBrandProfile;
  assets?: ExecutivePdfAssets;
}): Promise<Buffer> {
  const { snapshot, branding } = params;
  const assets = params.assets ?? {};
  const primary = safeHex(branding.colors.primary, "#2457C5");
  const accent = safeHex(branding.colors.accent, "#172033");
  const border = safeHex(branding.colors.border, "#D9E0EA");
  const muted = safeHex(branding.colors.mutedBackground, "#F4F6F9");
  const stableDate = new Date(
    snapshot.approval.approvedAt || snapshot.reportDate || "2000-01-01T00:00:00.000Z",
  );
  const creationDate = Number.isNaN(stableDate.getTime())
    ? new Date("2000-01-01T00:00:00.000Z")
    : stableDate;
  const doc = new PDFDocument({
    autoFirstPage: true,
    bufferPages: true,
    compress: true,
    size: "LETTER",
    margins: { top: 56, right: MARGIN_X, bottom: 66, left: MARGIN_X },
    info: {
      Title: snapshot.reportTitle,
      Author: snapshot.organizationName,
      Subject: snapshot.reportType,
      Keywords: "executive report, documented items, supporting photos",
      CreationDate: creationDate,
      ModDate: creationDate,
    },
  });
  const output = collectPdf(doc);

  const style = getExecutiveStyle(branding);
  const hasCover = !style || style.coverPage !== "none";
  if (hasCover) {
    drawCover(doc, snapshot, branding, assets, primary, accent, border, muted);
  } else {
    drawCompactOpening(doc, snapshot, branding, assets, primary, accent, border, muted);
  }
  drawItems(doc, snapshot, assets, primary, border, branding, hasCover);
  drawDocuments(doc, snapshot, assets, primary, border, branding);
  drawSections(doc, snapshot, primary);
  if (!style || style.approvalBlock || branding.show_signature_block) {
    drawCompletion(doc, snapshot, primary, border);
  }
  addPageFurniture(doc, snapshot, border, branding);
  doc.end();

  return output;
}
