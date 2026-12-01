-- For CI's bare Postgres only, which runs the migrations without pg_cron's
-- files (there's no pg_cron here): cron.job as those files leave it, in the
-- shape the deploy's checks read (each job's name and role), so that the
-- checks themselves run in CI too. Never on a Supabase project.
create schema if not exists cron;
create table if not exists cron.job (
  jobid bigserial primary key,
  jobname text not null,
  username text not null default current_user
);
truncate cron.job;
insert into cron.job (jobname) values ('pig-tips-clean-up'), ('pig-tips-forget-idle');
