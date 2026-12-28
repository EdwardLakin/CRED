create table public.inspection_preferences (
  organization_id uuid not null references public.organizations(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  revision uuid not null default gen_random_uuid(),
  value jsonb not null check (jsonb_typeof(value) = 'object' and octet_length(value::text) <= 3000000),
  primary key (organization_id, profile_id)
);
alter table public.inspection_preferences enable row level security;
revoke all on public.inspection_preferences from public, anon, authenticated;
grant select, insert, update on public.inspection_preferences to service_role;
