-- Opt-in foundation only: existing accounts and legacy team infrastructure
-- are untouched. Enrollment and verified provider updates are server-owned.
create table public.individual_report_accounts (
  owner_user_id uuid primary key references auth.users(id) on delete cascade,
  organization_id uuid unique references public.organizations(id) on delete set null,
  pro_access_until timestamptz,
  created_at timestamptz not null default now()
);

create table public.individual_report_completions (
  owner_user_id uuid not null references public.individual_report_accounts(owner_user_id) on delete cascade,
  -- Intentionally not a foreign key to the report: deleting evidence or the
  -- entire report must never refund a lifetime credit.
  report_id uuid not null,
  kind text not null check (kind in ('free', 'pro', 'grandfathered')),
  source text not null check (source in ('web_session', 'web_draft', 'ios_receipt', 'migration')),
  completed_at timestamptz not null default now(),
  primary key (owner_user_id, report_id)
);

create index individual_report_free_count on public.individual_report_completions(owner_user_id)
  where kind = 'free';

alter table public.individual_report_accounts enable row level security;
alter table public.individual_report_completions enable row level security;
revoke all on public.individual_report_accounts, public.individual_report_completions from public, anon, authenticated;
grant select on public.individual_report_accounts, public.individual_report_completions to authenticated;
grant select, insert, update on public.individual_report_accounts to service_role;
grant select, insert on public.individual_report_completions to service_role;

create policy individual_report_account_read_own on public.individual_report_accounts
  for select to authenticated using (owner_user_id = (select auth.uid()));
create policy individual_report_completions_read_own on public.individual_report_completions
  for select to authenticated using (owner_user_id = (select auth.uid()));

-- A non-exposed internal schema prevents clients calling privileged helpers.
create schema if not exists cred_billing_private;
revoke all on schema cred_billing_private from public, anon, authenticated;

create function cred_billing_private.record_completion(p_org uuid, p_report uuid, p_source text)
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
      raise exception 'CRED_FREE_REPORT_LIMIT' using errcode = 'P0001';
    end if;
    completion_kind := 'free';
  end if;

  insert into public.individual_report_completions(owner_user_id, report_id, kind, source)
    values (account.owner_user_id, p_report, completion_kind, p_source);
end;
$$;
revoke all on function cred_billing_private.record_completion(uuid, uuid, text) from public, anon, authenticated, service_role;

-- The AFTER triggers are part of the same transaction as approval. Any
-- failed statement rolls back the ledger write as well.
create function cred_billing_private.on_session_completed()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    -- Never allow a hard-deleted report ID to be recycled into a new report.
    if exists (
      select 1 from public.individual_report_accounts a
      join public.individual_report_completions c on c.owner_user_id = a.owner_user_id
      where a.organization_id = new.organization_id and c.report_id = new.id
    ) then
      raise exception 'CRED_REPORT_ID_ALREADY_USED' using errcode = '23514';
    end if;
  elsif new.id is distinct from old.id or new.organization_id is distinct from old.organization_id then
    if exists (select 1 from public.individual_report_accounts
      where organization_id in (old.organization_id, new.organization_id)) then
      raise exception 'CRED_REPORT_ID_IMMUTABLE' using errcode = '23514';
    end if;
  end if;
  if new.review_status = 'ready_for_delivery' or new.status = 'finalized' then
    perform cred_billing_private.record_completion(new.organization_id, new.id, 'web_session');
  end if;
  return new;
end;
$$;
revoke all on function cred_billing_private.on_session_completed() from public, anon, authenticated, service_role;
create trigger individual_report_session_completed
  after insert or update of review_status, status, id, organization_id on public.documentation_sessions
  for each row execute function cred_billing_private.on_session_completed();

create function cred_billing_private.on_draft_approved()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'approved' then
    perform cred_billing_private.record_completion(new.organization_id, new.documentation_session_id, 'web_draft');
  end if;
  return new;
end;
$$;
revoke all on function cred_billing_private.on_draft_approved() from public, anon, authenticated, service_role;
create trigger individual_report_draft_approved
  after insert or update of status on public.ai_report_drafts
  for each row execute function cred_billing_private.on_draft_approved();

create function cred_billing_private.on_ios_receipt()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  perform cred_billing_private.record_completion(new.organization_id, new.session_id, 'ios_receipt');
  return new;
end;
$$;
revoke all on function cred_billing_private.on_ios_receipt() from public, anon, authenticated, service_role;
create trigger individual_report_ios_receipt
  after insert on public.ios_signed_reports
  for each row execute function cred_billing_private.on_ios_receipt();
