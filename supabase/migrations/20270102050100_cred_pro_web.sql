-- Individual customer IDs never come from the browser or workspace profile.
alter table public.individual_report_accounts
  add column pro_customer text unique,
  add column pro_subscription text unique,
  add column pro_synced_at timestamptz;

-- Activate the lifetime allowance in the same transaction as enrollment.
create function public.start_personal_account(p_owner uuid, p_name text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  workspace uuid;
begin
  workspace := public.start_personal_preview(p_owner,p_name);
  update public.individual_report_accounts set preview = false
    where owner_user_id = p_owner and organization_id = workspace;
  return workspace;
end;
$$;
revoke all on function public.start_personal_account(uuid,text) from public,anon,authenticated;
grant execute on function public.start_personal_account(uuid,text) to service_role;
