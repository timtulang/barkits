create table barkits.circles (
  id uuid primary key,
  owner_id uuid not null references barkits.users(id),
  name text not null check (name=btrim(name) and char_length(name) between 1 and 80 and name !~ '[[:cntrl:]]'),
  revision integer not null default 1 check (revision>0),
  created_at timestamptz not null default now()
);
create index circles_by_owner on barkits.circles(owner_id);
create table barkits.circle_members (
  circle_id uuid references barkits.circles(id) on delete cascade,
  user_id uuid references barkits.users(id) on delete cascade,
  role text not null default 'member' check (role in ('admin','member')),
  primary key (circle_id,user_id)
);
create index circle_members_by_user on barkits.circle_members(user_id,circle_id);
alter table barkits.circles add constraint circle_owner_member foreign key (id,owner_id)
  references barkits.circle_members(circle_id,user_id) deferrable initially deferred;
revoke all on barkits.circles,barkits.circle_members from public,barkits_runtime;

create function barkits.guard_circle_capacity() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from barkits.circles where id=new.circle_id for no key update;
  if not exists(select 1 from barkits.circle_members where circle_id=new.circle_id and user_id=new.user_id)
    and (select count(*) from barkits.circle_members where circle_id=new.circle_id)>=100 then
    raise exception 'A circle can have at most 100 members.';
  end if;
  return new;
end;
$$;
create trigger circle_capacity before insert on barkits.circle_members
  for each row execute function barkits.guard_circle_capacity();

create function barkits.guard_circle_owner_deletion() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from barkits.circles where owner_id=old.id) then
    raise exception 'Delete your owned circles before deleting your account.';
  end if;
  return old;
end;
$$;
create trigger circle_owner_deletion before delete on barkits.users
  for each row execute function barkits.guard_circle_owner_deletion();

create function barkits.get_circle(digest text,target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid; result jsonb;
begin
  select id into actor from barkits.session_user(digest);
  if actor is null then raise exception 'Sign in again to continue.' using errcode='28000'; end if;
  select jsonb_build_object('id',c.id,'name',c.name,'owner_id',c.owner_id,'revision',c.revision,
    'role',case when c.owner_id=actor then 'owner' else mine.role end,
    'members',(select jsonb_agg(jsonb_build_object('user_id',m.user_id,'name',coalesce(u.display_name,'Member'),
      'role',case when m.user_id=c.owner_id then 'owner' else m.role end)
      order by (m.user_id=c.owner_id) desc,m.user_id)
      from barkits.circle_members m join barkits.users u on u.id=m.user_id where m.circle_id=c.id))
    into result from barkits.circles c join barkits.circle_members mine on mine.circle_id=c.id and mine.user_id=actor
    where c.id=target;
  return result;
end;
$$;

create function barkits.list_circles(digest text,page_offset integer) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid; items jsonb; total integer;
begin
  select id into actor from barkits.session_user(digest);
  if actor is null then raise exception 'Sign in again to continue.' using errcode='28000'; end if;
  if page_offset is null or page_offset not between 0 and 100000 or page_offset%50<>0 then
    raise exception 'Choose a valid circles page.' using errcode='22023';
  end if;
  select count(*) into total from barkits.circle_members where user_id=actor;
  select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'owner_id',p.owner_id,'revision',p.revision,
    'role',case when p.owner_id=actor then 'owner' else p.role end,
    'member_count',(select count(*) from barkits.circle_members where circle_id=p.id))
    order by p.created_at desc,p.id),'[]'::jsonb) into items from (
      select c.*,m.role from barkits.circles c join barkits.circle_members m on m.circle_id=c.id
      where m.user_id=actor order by c.created_at desc,c.id limit 50 offset page_offset) p;
  return jsonb_build_object('circles',items,'total',total,'offset',page_offset,
    'next_offset',case when page_offset+50<total then page_offset+50 else null end);
end;
$$;

create function barkits.create_circle(digest text,request_id uuid,circle_name text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; existing barkits.circles; inserted uuid; clean text:=btrim(circle_name);
begin
  select id into actor from barkits.session_user(digest);
  if actor is null then raise exception 'Sign in again to continue.' using errcode='28000'; end if;
  perform 1 from barkits.users where id=actor for update;
  if not found then raise exception 'Sign in again to continue.' using errcode='28000'; end if;
  if request_id is null or clean is null or char_length(clean) not between 1 and 80 or clean~'[[:cntrl:]]' then
    raise exception 'Enter a circle name of 1–80 characters without control characters.' using errcode='22023';
  end if;
  select * into existing from barkits.circles where id=request_id;
  if found then
    if existing.owner_id=actor and existing.name=clean then return barkits.get_circle(digest,request_id); end if;
    raise exception 'This creation request was already used. Start a new circle.';
  end if;
  if (select count(*) from barkits.circles where owner_id=actor)>=20 then
    raise exception 'You can own at most 20 circles.';
  end if;
  insert into barkits.circles(id,owner_id,name) values(request_id,actor,clean)
    on conflict do nothing returning id into inserted;
  if inserted is null then raise exception 'This creation request was already used. Start a new circle.'; end if;
  insert into barkits.circle_members(circle_id,user_id) values(request_id,actor);
  return barkits.get_circle(digest,request_id);
end;
$$;

create function barkits.rename_circle(digest text,target uuid,expected_revision integer,circle_name text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; current_circle barkits.circles; clean text:=btrim(circle_name);
begin
  select id into actor from barkits.session_user(digest);
  if actor is null then raise exception 'Sign in again to continue.' using errcode='28000'; end if;
  select * into current_circle from barkits.circles where id=target for no key update;
  if not found or not exists(select 1 from barkits.circle_members
    where circle_id=target and user_id=actor and (actor=current_circle.owner_id or role='admin')) then
    raise exception 'Only the circle owner or an administrator can rename it.' using errcode='42501';
  end if;
  if expected_revision is null or expected_revision<1 or clean is null or char_length(clean) not between 1 and 80 or clean~'[[:cntrl:]]' then
    raise exception 'Enter a valid circle name and reload the saved revision.' using errcode='22023';
  end if;
  if current_circle.name=clean then return barkits.get_circle(digest,target); end if;
  if current_circle.revision<>expected_revision then raise exception 'This circle changed. Reload before saving.'; end if;
  update barkits.circles set name=clean,revision=revision+1 where id=target;
  return barkits.get_circle(digest,target);
end;
$$;

create function barkits.delete_circle(digest text,target uuid,expected_revision integer) returns boolean
language plpgsql security definer set search_path='' as $$
declare actor uuid; current_circle barkits.circles;
begin
  select id into actor from barkits.session_user(digest);
  if actor is null then raise exception 'Sign in again to continue.' using errcode='28000'; end if;
  select * into current_circle from barkits.circles where id=target for no key update;
  if not found or current_circle.owner_id<>actor then
    raise exception 'Only the circle owner can delete it.' using errcode='42501';
  end if;
  if expected_revision is null or expected_revision<1 then
    raise exception 'Reload the saved circle revision.' using errcode='22023';
  end if;
  if current_circle.revision<>expected_revision then raise exception 'This circle changed. Reload before deleting it.'; end if;
  delete from barkits.circles where id=target;
  return true;
end;
$$;

revoke all on function barkits.guard_circle_capacity(),barkits.guard_circle_owner_deletion() from public,barkits_runtime;
revoke all on function barkits.get_circle(text,uuid),barkits.list_circles(text,integer),
  barkits.create_circle(text,uuid,text),barkits.rename_circle(text,uuid,integer,text),
  barkits.delete_circle(text,uuid,integer) from public;
grant execute on function barkits.get_circle(text,uuid),barkits.list_circles(text,integer),
  barkits.create_circle(text,uuid,text),barkits.rename_circle(text,uuid,integer,text),
  barkits.delete_circle(text,uuid,integer) to barkits_runtime;
