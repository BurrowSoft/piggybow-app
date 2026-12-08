-- The bad-key limit's rollback (supabase/rollback/admin_key_failures.sql)
-- on CI's bare Postgres, after the deploy checks (cron.job stubbed, the
-- sweep's job in it): run twice, it leaves no table, no function and no
-- sweep job; the tips jobs and the suggestions stay; and the tips deploy
-- checks still hold. One transaction, rolled back at the end: the database
-- is left as it was. Any failed assert stops the job.
\set ON_ERROR_STOP on
begin;

-- pg_cron's unschedule as it acts on cron.job: the job's row goes.
create function cron.unschedule(job_id bigint) returns boolean
language sql
as $$ delete from cron.job where jobid = job_id returning true $$;

do $$
begin
  assert exists (select from cron.job where jobname = 'admin-key-failures-sweep'), 'the job is there first';
  insert into public.admin_key_failures (address_hash) values (repeat('d', 64));
end $$;

\ir ../rollback/admin_key_failures.sql
\ir ../rollback/admin_key_failures.sql

do $$
begin
  assert to_regclass('public.admin_key_failures') is null, 'the table is gone';
  assert to_regprocedure('public.admin_bad_key(text)') is null, 'admin_bad_key is gone';
  assert to_regprocedure('public.admin_key_failures_sweep()') is null, 'the sweep is gone';
  assert not exists (select from cron.job where jobname = 'admin-key-failures-sweep'), 'its job is unscheduled';
  assert (select count(*) from cron.job where jobname in ('pig-tips-clean-up', 'pig-tips-forget-idle')) = 2,
    'the tips jobs stay';
  assert to_regclass('public.suggestions') is not null, 'the suggestions stay';
  assert public.tips_forget_idle((now() at time zone 'utc')::date) is not null,
    'the idle users'' deletion runs';
end $$;

\ir ../checks/after-migrations.sql
\ir ../checks/after-migrations-calls.sql

rollback;

\echo 'admin key failures rollback SQL: all asserts passed'
