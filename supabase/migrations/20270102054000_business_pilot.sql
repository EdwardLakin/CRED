-- Pilot teams have no authority over personal profiles, sessions or billing.
create schema cred_business;
revoke all on schema cred_business from public, anon, authenticated;

create table cred_business.teams(
 id uuid primary key default gen_random_uuid(),
 name text not null check(length(name) between 1 and 120),
 enabled boolean not null default true,
 created_at timestamptz not null default now()
);
create table cred_business.members(
 team uuid references cred_business.teams, user_id uuid references auth.users,
 role text not null check(role in ('owner','admin','inspector','reviewer')),
 active boolean not null default true, primary key(team,user_id)
);
create unique index business_owner on cred_business.members(team) where role='owner';
create index business_user on cred_business.members(user_id,team) where active;
create table cred_business.invites(
 id uuid primary key default gen_random_uuid(), team uuid not null references cred_business.teams,
 email text not null check(email=lower(email) and length(email)<=254 and email ~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'),
 role text not null check(role in ('admin','inspector','reviewer')),
 issuer uuid not null, foreign key(team,issuer) references cred_business.members,
 expires timestamptz not null default now()+interval '7 days', unique(team,email)
);
create index business_email on cred_business.invites(email);
create table cred_business.sites(
 team uuid references cred_business.teams,id uuid default gen_random_uuid(),
 name text not null check(length(name) between 1 and 160), primary key(team,id),unique(team,name)
);
create table cred_business.jobs(
 team uuid not null, id uuid default gen_random_uuid(), site uuid not null,
 title text not null check(length(title) between 1 and 160),
 assignee uuid not null, notes text check(length(notes) between 1 and 6000),
 state text not null default 'assigned' check(state in ('assigned','submitted','approved')),
 approved_by uuid, updated_at timestamptz not null default now(),
 primary key(team,id),foreign key(team,site) references cred_business.sites,
 foreign key(team,assignee) references cred_business.members,
 foreign key(team,approved_by) references cred_business.members,
 check(approved_by is distinct from assignee)
);
create table cred_business.repairs(
 team uuid not null, id uuid default gen_random_uuid(), job uuid not null, due date not null,
 issue text not null check(length(issue) between 1 and 1200), assignee uuid not null,
 state text not null default 'open' check(state in ('open','completed','verified')),
 resolution text check(length(resolution) between 1 and 1200),
 verified_by uuid, updated_at timestamptz not null default now(),
 primary key(team,id),foreign key(team,job) references cred_business.jobs,
 foreign key(team,assignee) references cred_business.members,
 foreign key(team,verified_by) references cred_business.members,
 check(verified_by is distinct from assignee)
);
alter table cred_business.repairs enable row level security;
create table cred_business.events(
 id bigint generated always as identity primary key, team uuid not null references cred_business.teams,
 actor uuid not null, action text not null, subject uuid not null, happened_at timestamptz not null default now()
);
alter table cred_business.teams enable row level security;
alter table cred_business.members enable row level security;
alter table cred_business.invites enable row level security;
alter table cred_business.sites enable row level security;
alter table cred_business.jobs enable row level security;
alter table cred_business.events enable row level security;
revoke all on all tables in schema cred_business from public, anon, authenticated;

create function public.provision_business(p_owner uuid,p_name text) returns uuid
language plpgsql security definer set search_path='' as $$
declare k uuid;
begin
 if not exists(select from auth.users where id=p_owner and email_confirmed_at is not null) then raise exception 'Confirmed owner required'; end if;
 insert into cred_business.teams(name) values(trim(p_name)) returning id into k;
 insert into cred_business.members(team,user_id,role) values(k,p_owner,'owner');
 insert into cred_business.events(team,actor,action,subject) values(k,p_owner,'provision',k);
 return k;
end $$;
revoke all on function public.provision_business(uuid,text) from public,anon,authenticated;
grant execute on function public.provision_business(uuid,text) to service_role;

create function public.business_index() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'teams',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'name',t.name,'role',m.role) order by t.name)
 from cred_business.teams t join cred_business.members m on m.team=t.id
 where m.user_id=auth.uid() and m.active and t.enabled),'[]'),
 'invites',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'team',t.id,'name',t.name,'role',i.role))
 from cred_business.teams t join cred_business.invites i on i.team=t.id
 join auth.users u on lower(u.email)=i.email and u.email_confirmed_at is not null
 where t.enabled and i.expires>now() and u.id=auth.uid()),'[]'))
$$;

create function public.business_workspace(p_team uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); access_role text; manages boolean;
begin
 select role into strict access_role from cred_business.members m join cred_business.teams t on t.id=m.team
 where team=p_team and user_id=actor and active and t.enabled;
 manages:=access_role in ('owner','admin');
 return jsonb_build_object(
 'role',access_role,
 'members',coalesce((select jsonb_agg(jsonb_build_object('user',m.user_id,'role',m.role,'email',u.email) order by u.email)
 from cred_business.members m join auth.users u on u.id=m.user_id where manages and m.team=p_team and m.active),'[]'),
 'invites',coalesce((select jsonb_agg(to_jsonb(i)) from cred_business.invites i where manages and team=p_team and expires>now()),'[]'),
 'sites',coalesce((select jsonb_agg(to_jsonb(s) order by s.name) from cred_business.sites s where manages and team=p_team),'[]'),
 'repairs',coalesce((select jsonb_agg(to_jsonb(f)||jsonb_build_object('location',s.name,'title',j.title) order by f.due)
 from cred_business.repairs f join cred_business.jobs j on j.team=f.team and j.id=f.job
 join cred_business.sites s on s.team=j.team and j.site=s.id
 where f.team=p_team and (manages or f.assignee=actor or (access_role='reviewer' and f.state<>'open'))),'[]'),
 'jobs',coalesce((select jsonb_agg(to_jsonb(j)||jsonb_build_object('location',s.name) order by j.updated_at desc)
 from cred_business.jobs j join cred_business.sites s on s.team=j.team and j.site=s.id
 where j.team=p_team and (manages or j.assignee=actor or (access_role='reviewer' and j.state<>'assigned'))),'[]'));
end $$;

-- Serialize membership changes, acceptance and assignments for one company.
create function public.business_action(p_team uuid,p_op text,p_body jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid(); r text; manages boolean;
 ref uuid:=(p_body->>'id')::uuid; person uuid:=(p_body->>'user')::uuid;
 addr text:=lower(trim(p_body->>'email')); target text:=p_body->>'role';
begin
 perform 1 from cred_business.teams where id=p_team and enabled for update;
 if not found or actor is null then raise exception 'Unavailable'; end if;
 select role into r from cred_business.members where team=p_team and user_id=actor and active;
 manages:=r in ('owner','admin');
 if p_op='accept' and r is null then
   update cred_business.invites i set expires=now() from auth.users u
    where i.team=p_team and i.id=ref and i.expires>now() and u.id=actor
      and u.email_confirmed_at is not null and lower(u.email)=i.email returning i.role into strict target;
   insert into cred_business.members(team,user_id,role) values(p_team,actor,target)
     on conflict(team,user_id) do update set active=true,role=excluded.role;
 elsif manages and p_op='invite' and (target<>'admin' or r='owner') then
   if exists(select from cred_business.members m join auth.users u on u.id=m.user_id
     where m.team=p_team and m.active and lower(u.email)=addr) then raise exception 'Already a member'; end if;
   insert into cred_business.invites(team,email,role,issuer) values(p_team,addr,target,actor)
   on conflict(team,email) do update set expires=excluded.expires,issuer=excluded.issuer,role=excluded.role,id=excluded.id
   where cred_business.invites.expires<=now() returning id into strict ref;
 elsif manages and p_op='cancel' then
   update cred_business.invites set expires=now() where team=p_team and expires>now() and id=ref and (role<>'admin' or r='owner');
   if not found then raise exception 'Unavailable'; end if;
 elsif manages and p_op='remove' then
   update cred_business.members set active=false where team=p_team and user_id=person and active
    and role<>'owner' and (role<>'admin' or r='owner') and person<>actor;
   if not found then raise exception 'Unavailable'; end if;
   update cred_business.invites set expires=now() where team=p_team and expires>now() and (issuer=person or email=(select lower(email) from auth.users where id=person));
   ref:=person;
 elsif manages and p_op='site' then
   insert into cred_business.sites(team,name) values(p_team,trim(p_body->>'name')) returning id into ref;
 elsif manages and p_op in ('repair','transfer') then
   if not exists(select from cred_business.members where team=p_team and active and user_id=person and role<>'reviewer')
     then raise exception 'Invalid member'; end if;
   if p_op='repair' then
     insert into cred_business.repairs(team,job,due,issue,assignee)
       select p_team,j.id,(p_body->>'due')::date,trim(p_body->>'issue'),person from cred_business.jobs j
       where j.team=p_team and j.id=ref and j.state='approved' returning id into strict ref;
   else
     update cred_business.repairs set assignee=person,updated_at=now() where team=p_team and id=ref and state='open';
     if not found then raise exception 'Unavailable'; end if;
   end if;
 elsif r in ('owner','admin','inspector') and p_op='complete' and p_body->>'resolution' is not null then
   update cred_business.repairs set resolution=trim(p_body->>'resolution'),state='completed',updated_at=now()
    where team=p_team and id=ref and state='open' and assignee=actor;
   if not found then raise exception 'Unavailable'; end if;
 elsif r in ('owner','admin','reviewer') and p_op='verify' then
   update cred_business.repairs set verified_by=actor,state='verified',updated_at=now()
    where team=p_team and id=ref and state='completed' and assignee<>actor;
   if not found then raise exception 'Unavailable'; end if;
 elsif manages and p_op in ('assign','reassign') then
   if not exists(select from cred_business.members where team=p_team and active and user_id=person and role<>'reviewer')
    then raise exception 'Invalid inspector'; end if;
   if p_op='assign' then
     insert into cred_business.jobs(team,site,title,assignee)
       values(p_team,(p_body->>'site')::uuid,trim(p_body->>'title'),person) returning id into ref;
   else
     update cred_business.jobs set assignee=person,updated_at=now() where team=p_team and id=ref and state='assigned';
     if not found then raise exception 'Unavailable'; end if;
   end if;
 elsif r in ('inspector','admin','owner') and p_op='submit' and p_body->>'notes' is not null then
   update cred_business.jobs set notes=trim(p_body->>'notes'),state='submitted',updated_at=now()
    where team=p_team and id=ref and assignee=actor and state='assigned';
   if not found then raise exception 'Unavailable'; end if;
 elsif r in ('reviewer','admin','owner') and p_op='approve' then
   update cred_business.jobs set approved_by=actor,state='approved',updated_at=now()
    where team=p_team and id=ref and assignee<>actor and state='submitted';
   if not found then raise exception 'Unavailable'; end if;
 else raise exception 'Unavailable';
 end if;
 insert into cred_business.events(team,actor,action,subject) values(p_team,actor,p_op,ref);
end $$;
revoke all on function public.business_index(),public.business_workspace(uuid),public.business_action(uuid,text,jsonb) from public,anon;
grant execute on function public.business_index(),public.business_workspace(uuid),public.business_action(uuid,text,jsonb) to authenticated;
