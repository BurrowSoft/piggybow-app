-- The deploy's counts, printed by sql.ts (numbers only): the live idle
-- users' deletion, as the daily job would run it today (UTC). It runs right
-- after the migrations, before after-migrations.sql, so its count is the
-- first live call's, the one the deploy report quotes.
select public.tips_forget_idle((now() at time zone 'utc')::date)::integer as forgotten;
