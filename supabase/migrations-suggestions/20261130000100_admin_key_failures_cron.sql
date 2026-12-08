-- The bad-key entries' sweep (admin_key_failures_sweep), every 10 minutes:
-- with the delete on every check, no entry is kept more than 20 minutes.
-- Unscheduled by name, then scheduled again: only ever one. The deploy
-- checks it (supabase/checks/suggestions-after-migrations.sql).
select cron.unschedule(jobid) from cron.job where jobname = 'admin-key-failures-sweep';
select cron.schedule(
  'admin-key-failures-sweep',
  '*/10 * * * *',
  $$select public.admin_key_failures_sweep()$$
);
