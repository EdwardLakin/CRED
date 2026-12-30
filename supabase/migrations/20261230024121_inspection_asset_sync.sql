-- Editable, account-scoped assets are separate from evidence and public reports.
create table public.inspection_assets (
  session_id uuid primary key,
  organization_id uuid not null,
  created_by uuid not null references public.profiles(id),
  version uuid not null default gen_random_uuid(),
  payload jsonb not null check (jsonb_typeof(payload)='object' and octet_length(payload::text)<=1048576),
  backfill_receipt uuid,
  foreign key (session_id,organization_id) references public.documentation_sessions(id,organization_id) on delete cascade
);
alter table public.inspection_assets enable row level security;
revoke all on public.inspection_assets from public, anon, authenticated;
grant select,insert,update on public.inspection_assets to service_role;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('cred-inspection-assets','cred-inspection-assets',false,16777216,array['image/jpeg']);

alter table public.ios_signed_reports add column asset_version uuid;
-- Serialize signing and asset changes on the same parent, including first writes.
create function public.cred_asset_guard() returns trigger language plpgsql
set search_path='' as $$
declare s public.documentation_sessions%rowtype; prior uuid;
begin
 select * into s from public.documentation_sessions where id=new.session_id and organization_id=new.organization_id for update;
 if not found or s.created_by<>new.created_by or s.deleted_at is not null or s.archived_at is not null then
   raise exception 'Inspection unavailable';
 end if;
 if tg_table_name='ios_signed_reports' then
   if new.asset_version is distinct from (select version from public.inspection_assets where session_id=s.id) then
     raise exception 'Asset version changed';
   end if;
   return new;
 end if;
 select id into prior from public.ios_signed_reports where session_id=s.id order by created_at desc limit 1;
 if prior is not null then
   if tg_op <> 'INSERT' or prior is distinct from new.backfill_receipt then
     raise exception 'Signed inspection is immutable';
   end if;
 elsif s.status <> 'capturing' or s.review_status <> 'draft' or s.workflow_template_id is not null then
   raise exception 'Inspection locked';
 end if;
 update public.documentation_sessions set updated_at=clock_timestamp() where id=s.id;
 return new;
end $$;
revoke all on function public.cred_asset_guard() from public,anon,authenticated;
create trigger guard_inspection_asset before insert or update on public.inspection_assets
for each row execute function public.cred_asset_guard();
create trigger guard_signed_asset before insert on public.ios_signed_reports
for each row execute function public.cred_asset_guard();
