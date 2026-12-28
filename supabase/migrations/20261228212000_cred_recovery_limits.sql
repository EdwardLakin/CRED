-- Shared across serverless instances. Store opaque counters only, never mail or reset tokens.
create table public.cred_recovery_limits (
  bucket text primary key,
  started_at timestamptz not null default now(),
  requests integer not null default 1
);
alter table public.cred_recovery_limits enable row level security;
revoke all on public.cred_recovery_limits from public, anon, authenticated;
grant select,insert,update,delete on public.cred_recovery_limits to service_role;

create function public.cred_recovery_allowed(mail_key text, source_key text)
returns boolean language plpgsql security invoker set search_path = '' as $$
declare
  used integer;
  k text;
  window_size interval;
  capacity integer;
begin
  delete from public.cred_recovery_limits where started_at < now() - interval '1 day';
  foreach k in array array['source:' || source_key, 'mail:' || mail_key] loop
    if k like 'source:%' then
      window_size := interval '15 minutes';
      capacity := 20;
    else
      window_size := interval '1 minute';
      capacity := 1;
    end if;
    insert into public.cred_recovery_limits as counters (bucket) values (k)
    on conflict (bucket) do update set
      requests = case when counters.started_at <= now()-window_size then 1 else counters.requests+1 end,
      started_at = case when counters.started_at <= now()-window_size then now() else counters.started_at end
    returning requests into used;
    if used > capacity then return false; end if;
  end loop;
  return true;
end;
$$;
revoke all on function public.cred_recovery_allowed(text,text) from public, anon, authenticated;
grant execute on function public.cred_recovery_allowed(text,text) to service_role;
