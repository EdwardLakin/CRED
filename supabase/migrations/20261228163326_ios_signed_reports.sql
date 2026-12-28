-- Separate, immutable iOS receipts. No client grants and no change to web draft approvals.
create table public.ios_signed_reports (
  id uuid primary key,
  organization_id uuid not null,
  session_id uuid not null,
  created_by uuid not null references public.profiles(id),
  revision text not null check (revision ~ '^[0-9a-f]{64}$'),
  signer text not null check (length(trim(signer)) between 1 and 200),
  signed_at timestamptz not null,
  pdf_hash text not null check (pdf_hash ~ '^[0-9a-f]{64}$'),
  ink_hash text not null check (ink_hash ~ '^[0-9a-f]{64}$'),
  pdf_size integer not null check (pdf_size between 1 and 52428800),
  ink_size integer not null check (ink_size between 1 and 2097152),
  created_at timestamptz not null default now(),
  foreign key (session_id,organization_id) references public.documentation_sessions(id,organization_id) on delete cascade
);
alter table public.ios_signed_reports enable row level security;
revoke all on public.ios_signed_reports from public, anon, authenticated;
grant select,insert on public.ios_signed_reports to service_role;
create index ios_signed_reports_lookup on public.ios_signed_reports (organization_id,session_id,created_at desc);
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('cred-signed-reports','cred-signed-reports',false,52428800,array['application/pdf','image/png']);

-- One successor per prior receipt, including the first publication.
alter table public.ios_signed_reports add column previous_id uuid;
create unique index ios_signed_reports_successor on public.ios_signed_reports
  (organization_id, session_id, previous_id) nulls not distinct;
