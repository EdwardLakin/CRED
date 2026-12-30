alter table public.individual_report_accounts add column preview boolean not null default false;

-- Only the authenticated server action supplies a verified user ID.
create function public.start_personal_preview(p_owner uuid, p_name text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  workspace uuid;
  display_name text := btrim(p_name);
begin
  if nullif(display_name,'') is null or length(display_name)>120 then
    raise exception 'Invalid display name';
  end if;
  perform 1 from auth.users where id=p_owner for update;
  if not found then raise exception 'Unknown user'; end if;
  select organization_id into workspace from public.profiles where user_id=p_owner;
  if found then return workspace; end if;

  insert into public.organizations(name,industry,plan,subscription_status,trial_ends_at)
    values(display_name,'Other','individual','trialing',null) returning id into workspace;
  insert into public.profiles(user_id,organization_id,full_name,role)
    values(p_owner,workspace,display_name,'owner');
  insert into public.company_profiles(organization_id,company_name) values(workspace,display_name);
  insert into public.individual_report_accounts(owner_user_id,organization_id,preview)
    values(p_owner,workspace,true);
  return workspace;
end;
$$;
revoke all on function public.start_personal_preview(uuid,text) from public,anon,authenticated;
grant execute on function public.start_personal_preview(uuid,text) to service_role;

create or replace function cred_billing_private.record_completion(p_org uuid, p_report uuid, p_source text)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  account public.individual_report_accounts%rowtype;
  completion_kind text;
begin
  -- Serialize all first completions for the account (including from different
  -- devices and reports). Updating paid entitlement uses the same row lock.
  select * into account from public.individual_report_accounts
    where organization_id = p_org for update;
  if not found then
    return; -- legacy workspace: preserve the previous billing model
  end if;

  -- A client must not use a report from another workspace as a free credit.
  if not exists (
    select 1 from public.documentation_sessions
    where id = p_report and organization_id = p_org and deleted_at is null
  ) then
    raise exception 'CRED_REPORT_SCOPE_INVALID' using errcode = '23514';
  end if;

  if exists (select 1 from public.individual_report_completions
    where owner_user_id = account.owner_user_id and report_id = p_report) then
    return; -- re-approval, re-sign, retry and web/native duplicate
  end if;

  if account.pro_access_until > statement_timestamp() then
    completion_kind := 'pro';
  else
    if (select count(*) from public.individual_report_completions
        where owner_user_id = account.owner_user_id and kind = 'free') >= 3 then
      -- Beta keeps the fourth report accessible while checkout is unavailable.
      if account.preview then return; end if;
      raise exception 'CRED_FREE_REPORT_LIMIT' using errcode = 'P0001';
    end if;
    completion_kind := 'free';
  end if;

  insert into public.individual_report_completions(owner_user_id, report_id, kind, source)
    values (account.owner_user_id, p_report, completion_kind, p_source);
end;
$$;
revoke all on function cred_billing_private.record_completion(uuid, uuid, text) from public, anon, authenticated, service_role;

