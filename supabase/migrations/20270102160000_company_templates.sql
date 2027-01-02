alter table cred_business.teams
 add column display_name text check(length(display_name) between 1 and 120),
 add column accent text not null default '#184FC2' check(accent ~ '^#[0-9a-fA-F]{6}$'),
 add column footer text not null default '' check(length(footer)<=240);

create table cred_business.templates(
 team uuid references cred_business.teams, id uuid default gen_random_uuid(),
 name text not null check(length(name) between 1 and 100),
 items text[] not null check(cardinality(items) between 1 and 40),
 archived boolean not null default false, primary key(team,id)
);
create unique index active_company_template on cred_business.templates(team,lower(name)) where not archived;
alter table cred_business.templates enable row level security;
revoke all on cred_business.templates from public,anon,authenticated;

alter table cred_business.jobs
 add column template_name text,
 add column items text[] not null default '{}',
 add column answers jsonb not null default '[]',
 add column brand jsonb;

create or replace function public.business_workspace(p_team uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); access_role text; manages boolean;
begin
 select role into strict access_role from cred_business.members m join cred_business.teams t on t.id=m.team
 where team=p_team and user_id=actor and active and t.enabled;
 manages:=access_role in ('owner','admin');
 return jsonb_build_object(
 'role',access_role,
 'brand',(select jsonb_build_object('name',coalesce(display_name,name),'accent',accent,'footer',footer)
          from cred_business.teams where id=p_team),
 'templates',coalesce((select jsonb_agg(to_jsonb(t) order by t.name)
   from cred_business.templates t where manages and t.team=p_team and not t.archived),'[]'),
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
create or replace function public.business_action(p_team uuid,p_op text,p_body jsonb) returns void
language plpgsql security definer set search_path='' as $$
<<answers_input>>
declare
 blueprint cred_business.templates%rowtype;
 answers jsonb; prompts text[];
 actor uuid:=auth.uid(); r text; manages boolean;
 ref uuid:=(p_body->>'id')::uuid; person uuid:=(p_body->>'user')::uuid;
 addr text:=lower(trim(p_body->>'email')); target text:=p_body->>'role';
begin
 perform 1 from cred_business.teams where id=p_team and enabled for update;
 if not found or actor is null then raise exception 'Unavailable'; end if;
 select role into r from cred_business.members where team=p_team and user_id=actor and active;
 manages:=r in ('owner','admin');
 if manages and p_op='brand' then
   update cred_business.teams set display_name=nullif(trim(p_body->>'name'),''),
     accent=p_body->>'accent',footer=trim(coalesce(p_body->>'footer','')) where id=p_team;
   ref:=p_team;
 elsif manages and p_op='template' then
   select array_agg(trim(line) order by n) into prompts
     from regexp_split_to_table(p_body->>'items', E'\r?\n') with ordinality as lines(line,n)
     where trim(line)<>'';
   if exists(select from unnest(prompts) x where length(x)>160) then raise exception 'Item too long'; end if;
   insert into cred_business.templates(team,name,items)
     values(p_team,trim(p_body->>'name'),prompts) returning id into ref;
 elsif manages and p_op='archive_template' then
   update cred_business.templates set archived=true where team=p_team and id=ref and not archived;
   if not found then raise exception 'Unavailable'; end if;
 elsif p_op='accept' and r is null then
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
     if nullif(p_body->>'template','') is not null then
       select * into strict blueprint from cred_business.templates
         where team=p_team and id=(p_body->>'template')::uuid and not archived;
     end if;
     -- Snapshot at assignment. Later edits and archival never change existing work.
     insert into cred_business.jobs(team,site,title,assignee,template_name,items,brand)
       select p_team,(p_body->>'site')::uuid,trim(p_body->>'title'),person,blueprint.name,
         coalesce(blueprint.items,'{}'),jsonb_build_object('name',coalesce(display_name,name),'accent',accent,'footer',footer)
       from cred_business.teams where id=p_team returning id into ref;
   else
     update cred_business.jobs set assignee=person,updated_at=now() where team=p_team and id=ref and state='assigned';
     if not found then raise exception 'Unavailable'; end if;
   end if;
 elsif r in ('inspector','admin','owner') and p_op='submit' and p_body->>'notes' is not null then
   select items into strict prompts from cred_business.jobs
     where team=p_team and id=ref and assignee=actor and state='assigned';
   answers:=coalesce(p_body->'answers','[]'::jsonb);
   if jsonb_typeof(answers)<>'array' or jsonb_array_length(answers)<>cardinality(prompts)
      or exists(select from jsonb_array_elements_text(answers) a where a is null or a not in ('pass','issue','na'))
     then raise exception 'Complete every checklist item'; end if;
   update cred_business.jobs set answers=answers_input.answers,notes=trim(p_body->>'notes'),state='submitted',updated_at=now()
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
