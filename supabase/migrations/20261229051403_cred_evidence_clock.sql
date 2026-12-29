-- Serialize evidence changes with the conditional session soft-delete.
create or replace function public.cred_touch_report_evidence()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op <> 'INSERT' then
    update public.documentation_sessions
       set updated_at = greatest(clock_timestamp(), updated_at + interval '1 microsecond')
     where id = old.documentation_session_id and organization_id = old.organization_id;
  end if;
  if tg_op = 'INSERT' or (tg_op = 'UPDATE' and new.documentation_session_id is distinct from old.documentation_session_id) then
    update public.documentation_sessions
       set updated_at = greatest(clock_timestamp(), updated_at + interval '1 microsecond')
     where id = new.documentation_session_id and organization_id = new.organization_id;
  end if;
  return null;
end;
$$;
revoke all on function public.cred_touch_report_evidence() from public, anon, authenticated;
create trigger cred_capture_evidence_changed
after insert or delete or update of documentation_session_id, documentation_item_id, attachment_order,
  report_order, technician_note, storage_path, thumbnail_path, content_hash_sha256, severity,
  captured_at, include_in_report, evidence_review_status, deleted_at
on public.capture_items for each row execute function public.cred_touch_report_evidence();
create trigger cred_item_evidence_changed
after insert or delete or update of documentation_session_id, title, description, item_order, item_kind,
  include_in_report, review_status, deleted_at
on public.documentation_items for each row execute function public.cred_touch_report_evidence();
