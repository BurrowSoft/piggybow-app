-- What a deploy that doesn't name the suggestions leaves (CI's "tips
-- migrations alone" step, after forget_idle_test.sql has shown the 30-day
-- rule there): nothing of the suggestions, and the idle users' deletion
-- runs with no error. Any failed assert stops the job.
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
  assert public.tips_forget_idle((now() at time zone 'utc')::date) is not null,
    'the idle users'' deletion runs';
end $$;

\echo 'tips only SQL: all asserts passed'
