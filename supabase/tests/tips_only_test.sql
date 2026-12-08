-- What a deploy that doesn't name the suggestions leaves (CI's "tips
-- migrations alone" step, after forget_idle_test.sql has shown the 30-day
-- rule there): nothing of the suggestions (the admin function's bad-key
-- limit included), and the idle users' deletion runs with no error. Any
-- failed assert stops the job.
\set ON_ERROR_STOP on
do $$
begin
  assert not exists (
    select from pg_class c join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relname like '%suggestion%'
  ), 'no suggestions table';
  assert not exists (
    select from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public'
        and (p.proname like '%suggestion%' or p.proname like 'admin\_%')
  ), 'no suggestions function';
  -- The admin function's bad-key limit is the suggestions server's too.
  assert to_regclass('public.admin_key_failures') is null, 'no admin_key_failures table';
  assert to_regprocedure('public.admin_bad_key(text)') is null, 'no admin_bad_key';
  assert to_regprocedure('public.admin_key_failures_sweep()') is null, 'no sweep';
  -- Its sweep job: there's no pg_cron here, so the tips cron files don't run;
  -- test/supabase_prod_suggestions_test.dart reads them and finds only the
  -- tips jobs.
  assert public.tips_forget_idle((now() at time zone 'utc')::date) is not null,
    'the idle users'' deletion runs';
end $$;

\echo 'tips only SQL: all asserts passed'
