"use server";

import sharp from "sharp";
import { requireSessionWorkspace } from "@/features/sessions/data";
import { requireActiveBillingAccess } from "@/features/billing";
import { invalidateReportApprovalForSessionId, revalidateReportWorkflow } from "@/features/reports/approval-state";
import { overlay, type Stroke } from "./ink";

export async function savePhotoMarkup(sessionId: string, id: string, strokes: Stroke[]) {
  const { supabase, profile } = await requireSessionWorkspace();
  const access = requireActiveBillingAccess(profile);
  if (!access.ok) throw new Error(access.message);
  const org = profile.organization_id;
  const scope = { organization_id: org, documentation_session_id: sessionId, id };
  const { data: item } = await supabase.from("capture_items")
    .select("storage_path, thumbnail_path, mime_type, updated_at")
    .match(scope).is("deleted_at", null).maybeSingle();
  const folder = `organizations/${org}/sessions/${sessionId}/captures/`;
  if (!item?.storage_path?.startsWith(folder) || !item.mime_type?.startsWith("image/")) {
    throw new Error("No editable photo found");
  }
  const bucket = supabase.storage.from("documentation-captures");
  const prefix = folder + "markup-" + id + "-";
  const previous = item.thumbnail_path?.startsWith(prefix) ? item.thumbnail_path : null;
  let path: string | null = null;
  if (strokes.length) {
    const { data: blob } = await bucket.download(previous || item.storage_path);
    if (!blob) throw new Error("Unable to read image");
    const {data, info} = await sharp(Buffer.from(await blob.arrayBuffer()), {limitInputPixels: 64000000})
      .rotate().resize(2048, 2048, { fit: "inside", withoutEnlargement: true })
      .png().toBuffer({ resolveWithObject: true });
    const ink = Buffer.from(overlay(strokes, info.width, info.height));
    const jpeg = await sharp(data).composite([{input: ink}]).jpeg({quality: 92}).toBuffer();
    path = prefix + crypto.randomUUID() + ".jpg";
    const {error} = await bucket.upload(path, jpeg, {contentType: "image/jpeg", upsert: false});
    if (error) throw error;
  } else if (!previous) {
    throw new Error("There is no markup to clear");
  }
  try {
    const failure = await invalidateReportApprovalForSessionId(supabase, org, sessionId);
    if (failure) throw new Error(failure);
    const query = supabase.from("capture_items").update({thumbnail_path: path, updated_at: new Date().toISOString()})
      .match(scope).is("deleted_at", null);
    const {data, error} = await (item.thumbnail_path ? query.eq("thumbnail_path", item.thumbnail_path) :
      query.is("thumbnail_path", null)).select("id").maybeSingle();
    if (!data || error) throw new Error("Photo changed. Reload the item.");
  } catch (error) {
    if (path) await bucket.remove([path]);
    throw error;
  }
  if (previous) await bucket.remove([previous]);
  revalidateReportWorkflow(sessionId);
  return { marked: Boolean(path) };
}
