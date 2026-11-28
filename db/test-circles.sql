\set ON_ERROR_STOP on
begin;
select encode(sha256(gen_random_uuid()::text::bytea),'hex') as owner_session,
  encode(sha256(gen_random_uuid()::text::bytea),'hex') as owner_second,
  encode(sha256(gen_random_uuid()::text::bytea),'hex') as admin_session,
  encode(sha256(gen_random_uuid()::text::bytea),'hex') as member_session,
  encode(sha256(gen_random_uuid()::text::bytea),'hex') as other_session,
  gen_random_uuid() as circle_id,gen_random_uuid() as meetup_id \gset
create function pg_temp.check_circle(ok boolean,message text) returns void language plpgsql as $$
begin if ok is not true then raise exception '%',message; end if; end; $$;
create function pg_temp.circle_rejected(command text,expected text) returns boolean language plpgsql as $$
begin execute command; return false;
exception when others then if sqlstate<>expected then raise; end if; return true; end; $$;
set local role barkits_runtime;
select barkits.start_google_session(:'owner_session','Circle owner',:'owner_session',null);
select barkits.start_google_session(:'owner_session','Ignored',:'owner_second',null);
select barkits.start_google_session(:'admin_session','Circle admin',:'admin_session',null);
select barkits.start_google_session(:'member_session','Circle member',:'member_session',null);
select barkits.start_google_session(:'other_session','Other account',:'other_session',null);
select id as owner_id from barkits.session_user(:'owner_session') \gset
select id as admin_id from barkits.session_user(:'admin_session') \gset
select id as member_id from barkits.session_user(:'member_session') \gset
select id as other_id from barkits.session_user(:'other_session') \gset
select barkits.create_circle(:'owner_session',:'circle_id','  Friday barkada 🥭  ') as initial \gset
select pg_temp.check_circle(:'initial'::jsonb->>'role'='owner' and :'initial'::jsonb->>'revision'='1'
  and jsonb_array_length(:'initial'::jsonb->'members')=1,'owner membership missing');
select pg_temp.check_circle(barkits.create_circle(:'owner_second',:'circle_id','Friday barkada 🥭')=:'initial'::jsonb,'duplicate creation changed state');
select pg_temp.check_circle(barkits.get_circle(:'owner_second',:'circle_id')=:'initial'::jsonb,'second session missed circle');
select pg_temp.check_circle(barkits.get_circle(:'other_session',:'circle_id') is null,'private circle leaked');
select pg_temp.check_circle(barkits.list_circles(:'other_session',0)->>'total'='0','list leaked another account');
select pg_temp.check_circle(barkits.list_circles(:'owner_session',0)->>'total'='1','owner circle not listed');
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.create_circle(%L,%L,%L)',
  :'other_session',:'circle_id','Friday barkada 🥭'),'P0001'),'another account reused creation');
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.create_circle(%L,gen_random_uuid(),%L)',
  :'owner_session',name),'22023'),'invalid name accepted') from unnest(array[' ',E'Line\nbreak',repeat('x',81),null]) name;
select pg_temp.check_circle(pg_temp.circle_rejected('select barkits.list_circles(null,0)','28000'),'anonymous read accepted');
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.list_circles(%L,1)',:'owner_session'),'22023'),'invalid page accepted');
select pg_temp.check_circle(not has_table_privilege('barkits.circles','SELECT,UPDATE,DELETE')
  and not has_table_privilege('barkits.circle_members','SELECT,INSERT,UPDATE,DELETE'),'runtime gained table access');
select pg_temp.check_circle(pg_temp.circle_rejected('update barkits.circles set name=''forged''','42501'),'direct write accepted');
reset role;
insert into barkits.circle_members(circle_id,user_id,role) values(:'circle_id',:'admin_id','admin'),(:'circle_id',:'member_id','member');
set local role barkits_runtime;
select pg_temp.check_circle(barkits.get_circle(:'admin_session',:'circle_id')->>'role'='admin','admin role missing');
select pg_temp.check_circle(barkits.get_circle(:'member_session',:'circle_id')->>'role'='member'
  and jsonb_array_length(barkits.get_circle(:'member_session',:'circle_id')->'members')=3,'member roster missing');
select barkits.rename_circle(:'admin_session',:'circle_id',1,'Weekend barkada') as renamed \gset
select pg_temp.check_circle(:'renamed'::jsonb->>'revision'='2','rename not versioned');
select pg_temp.check_circle(barkits.rename_circle(:'owner_second',:'circle_id',1,'Weekend barkada')->>'revision'='2','duplicate rename failed');
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.rename_circle(%L,%L,2,''forged'')',s,:'circle_id'),'42501'),
  'unauthorized rename accepted') from unnest(array[:'member_session',:'other_session']) s;
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.rename_circle(%L,%L,1,''stale'')',:'owner_session',:'circle_id'),'P0001'),
  'stale rename accepted');
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.delete_circle(%L,%L,2)',:'admin_session',:'circle_id'),'42501'),
  'admin deleted circle');
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.delete_circle(%L,%L,1)',:'owner_session',:'circle_id'),'P0001'),
  'stale deletion accepted');
select pg_temp.check_circle(barkits.delete_circle(:'owner_session',:'circle_id',2),'owner deletion failed');
select pg_temp.check_circle(barkits.get_circle(:'member_session',:'circle_id') is null,'deleted circle still visible');
select barkits.create_circle(:'owner_session',:'circle_id','Account deletion guard');
select barkits.authorize_session(:'owner_session');
select barkits.create_shared_meetup(:'meetup_id','Preserved meetup','Owner',null,null,null);
select barkits.own_account_security(:'owner_session')->>'revision' as account_revision \gset
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.delete_own_account(%L,%L,''{}''::jsonb)',
  :'owner_session',:'account_revision'),'P0001'),'account deletion erased an owned circle');
select pg_temp.check_circle(barkits.get_shared_meetup(:'meetup_id') is not null,'blocked deletion damaged meetup');
reset role;
insert into barkits.circle_members(circle_id,user_id,role) values(:'circle_id',:'admin_id','admin');
set local role barkits_runtime;
select barkits.own_account_security(:'admin_session')->>'revision' as admin_revision \gset
select barkits.delete_own_account(:'admin_session',:'admin_revision','{}');
select pg_temp.check_circle(jsonb_array_length(barkits.get_circle(:'owner_session',:'circle_id')->'members')=1,
  'nonowner deletion damaged circle');
select pg_temp.check_circle(barkits.delete_circle(:'owner_session',:'circle_id',1),'circle cleanup failed');
select barkits.delete_own_account(:'owner_session',:'account_revision','{}');
select pg_temp.check_circle(not exists(select 1 from barkits.session_user(:'owner_second')),'account deletion left sessions');
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.list_circles(%L,0)',:'owner_second'),'28000'),'deleted session accepted');
reset role;
select pg_temp.check_circle(not exists(select 1 from barkits.circle_members where circle_id=:'circle_id'),'member cascade failed');
select pg_temp.check_circle(pg_temp.circle_rejected(format(
  'insert into barkits.circles(id,owner_id,name) values(gen_random_uuid(),%L,''orphan''); set constraints all immediate',:'other_id'),'23503'),
  'owner membership invariant missing');
set local role barkits_runtime;
select barkits.create_circle(:'other_session',gen_random_uuid(),'Circle '||n) from generate_series(1,20) n;
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.create_circle(%L,gen_random_uuid(),''Over limit'')',:'other_session'),'P0001'),
  'ownership limit missing');
select barkits.list_circles(:'other_session',0)->'circles'->0->>'id' as full_circle \gset
select pg_temp.check_circle(barkits.list_circles(:'other_session',50)->'circles'='[]'::jsonb,'empty page invalid');
reset role;
with created as (insert into barkits.users(display_name) select 'Local member '||n from generate_series(1,99) n returning id)
insert into barkits.circle_members(circle_id,user_id) select :'full_circle',id from created;
select pg_temp.check_circle(pg_temp.circle_rejected(format('insert into barkits.circle_members values(%L,%L,''member'')',
  :'full_circle',:'member_id'),'P0001'),'member capacity missing');
set local role barkits_runtime;
select pg_temp.check_circle(jsonb_array_length(barkits.get_circle(:'other_session',:'full_circle')->'members')=100,'roster capacity wrong');
select barkits.end_session(:'other_session');
select pg_temp.check_circle(pg_temp.circle_rejected(format('select barkits.get_circle(%L,%L)',:'other_session',:'full_circle'),'28000'),
  'revoked session accepted');
rollback;
