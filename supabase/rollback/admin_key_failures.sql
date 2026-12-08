-- Rolls back the admin function's bad-key limit (20261130000000 and
-- 20261130000100, in supabase/migrations-suggestions): its sweep job
-- unscheduled, then its two functions and its table dropped. It goes with
-- the suggestions server's rollback. Its rows are keyed hashes of
-- addresses, kept 20 minutes at most and never anyone's text, so they go
-- with the table. Runs again with no error. CI runs it on every push
-- (supabase/tests/admin_key_failures_rollback_test.sql).
select cron.unschedule(jobid) from cron.job where jobname = 'admin-key-failures-sweep';
drop function if exists public.admin_key_failures_sweep();
drop function if exists public.admin_bad_key(text);
drop table if exists public.admin_key_failures;
