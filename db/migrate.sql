set local lock_timeout = '10s';
select pg_advisory_xact_lock(126430573, 1);

create schema if not exists barkits_meta;
revoke all on schema barkits_meta from public;
create table if not exists barkits_meta.schema_migrations (
  version text primary key,
  applied_at timestamptz not null default now()
);
revoke all on table barkits_meta.schema_migrations from public;

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0001_core'
) as apply_core
\gset

\if :apply_core
  \ir migrations/0001_core.sql
  insert into barkits_meta.schema_migrations (version) values ('0001_core');
\else
  \echo 0001_core already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0002_google_identity'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0002_google_identity.sql
  insert into barkits_meta.schema_migrations (version) values ('0002_google_identity');
\else
  \echo 0002_google_identity already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0003_shared_meetups'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0003_shared_meetups.sql
  insert into barkits_meta.schema_migrations (version) values ('0003_shared_meetups');
\else
  \echo 0003_shared_meetups already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0004_shared_decisions'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0004_shared_decisions.sql
  insert into barkits_meta.schema_migrations (version) values ('0004_shared_decisions');
\else
  \echo 0004_shared_decisions already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0005_shared_memories'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0005_shared_memories.sql
  insert into barkits_meta.schema_migrations (version) values ('0005_shared_memories');
\else
  \echo 0005_shared_memories already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0006_shared_api'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0006_shared_api.sql
  insert into barkits_meta.schema_migrations (version) values ('0006_shared_api');
\else
  \echo 0006_shared_api already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0007_abuse_limits'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0007_abuse_limits.sql
  insert into barkits_meta.schema_migrations (version) values ('0007_abuse_limits');
\else
  \echo 0007_abuse_limits already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0008_api_ip_budget'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0008_api_ip_budget.sql
  insert into barkits_meta.schema_migrations (version) values ('0008_api_ip_budget');
\else
  \echo 0008_api_ip_budget already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0009_account_profile'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0009_account_profile.sql
  insert into barkits_meta.schema_migrations (version) values ('0009_account_profile');
\else
  \echo 0009_account_profile already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0010_account_settings'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0010_account_settings.sql
  insert into barkits_meta.schema_migrations (version) values ('0010_account_settings');
\else
  \echo 0010_account_settings already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0011_account_security'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0011_account_security.sql
  insert into barkits_meta.schema_migrations (version) values ('0011_account_security');
\else
  \echo 0011_account_security already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0012_account_dashboard'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0012_account_dashboard.sql
  insert into barkits_meta.schema_migrations (version) values ('0012_account_dashboard');
\else
  \echo 0012_account_dashboard already applied.
\endif

select not exists (
  select 1 from barkits_meta.schema_migrations where version = '0013_circles'
) as apply_next
\gset

\if :apply_next
  \ir migrations/0013_circles.sql
  insert into barkits_meta.schema_migrations (version) values ('0013_circles');
\else
  \echo 0013_circles already applied.
\endif
