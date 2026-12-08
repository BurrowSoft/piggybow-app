-- For CI's bare Postgres only, after cron_jobs_stub.sql, in the database
-- with the suggestions server: its cron file's job (the bad-key entries'
-- sweep), as 20261130000100 leaves it. Never on a Supabase project.
insert into cron.job (jobname) values ('admin-key-failures-sweep');
