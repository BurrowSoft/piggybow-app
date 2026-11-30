-- Takes suggestions out of a project, in one transaction, in this order:
-- 1. the idle users' deletion back to its 30-day rule (as before
--    20261129000000: tips only);
-- 2. a count of suggestion and usage rows: any at all, and the whole
--    transaction stops, so nothing changes (suggestion_day and the bad-key
--    entries hold no one's text, and go with their tables);
-- 3. the suggestions tables, their functions and the bad-key sweep job
--    dropped.
-- The idle rule is marked, so deploys are refused until master's revert
-- lands (supabase/checks/deploy-allowed.sql); the workflow also deletes
-- both suggestions functions after this holds.
-- The workflow then runs the tips checks (after-migrations.sql and
-- after-migrations-calls.sql) and a live idle count. Running it again
-- changes nothing. Afterwards, master must drop the suggestions migrations
-- (20261129000000, 20261130000000, 20261130000100) and put back
-- 20261128180000's tips-only rule before any later deploy, or a deploy
-- would bring the combined rule back with no table for it to read.

begin;

-- 1. The 30-day rule, word for word as it was.
create or replace function public.tips_forget_idle(today date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  gone integer;
begin
  delete from auth.users u
    where u.is_anonymous
      and u.created_at < (today - 29)::timestamp at time zone 'utc'
      and not exists (
        select from public.tip_usage t
          where t.user_id = u.id and t.day > today - 30
      );
  get diagnostics gone = row_count;
  return gone;
end;
$$;

revoke all on function public.tips_forget_idle(date)
  from public, anon, authenticated, service_role;
-- The mark supabase/checks/deploy-allowed.sql reads: no deploy until
-- master's revert lands (it drops that check).
comment on function public.tips_forget_idle(date) is 'suggestions rolled back';

-- 2. Nobody's suggestion is ever dropped: any row, and nothing changes.
do $$
declare
  rows_left bigint := 0;
  n bigint;
begin
  if to_regclass('public.suggestions') is not null then
    execute 'select count(*) from public.suggestions' into n;
    rows_left := rows_left + n;
  end if;
  if to_regclass('public.suggestion_usage') is not null then
    execute 'select count(*) from public.suggestion_usage' into n;
    rows_left := rows_left + n;
  end if;
  if rows_left <> 0 then
    raise exception 'suggestions rollback: % suggestion or usage rows exist; nothing was changed', rows_left;
  end if;
end $$;

-- 3. The job, the functions and the tables.
do $$
begin
  if to_regclass('cron.job') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname = 'admin-key-failures-sweep';
  end if;
end $$;

drop function if exists public.suggestions_new_day(date);
drop function if exists public.send_suggestion(uuid, date, text, text);
drop function if exists public.my_suggestions(uuid);
drop function if exists public.delete_suggestion(uuid, uuid);
drop function if exists public.seen_replies(uuid);
drop function if exists public.suggestion_email_slot(date);
drop function if exists public.admin_suggestions_list(text, timestamptz, uuid, integer);
drop function if exists public.admin_mark_read(uuid);
drop function if exists public.admin_reply(uuid, text);
drop function if exists public.admin_bad_key(text);
drop function if exists public.admin_key_failures_sweep();

drop table if exists public.suggestions;
drop table if exists public.suggestion_usage;
drop table if exists public.suggestion_day;
drop table if exists public.suggestion_settings;
drop table if exists public.admin_key_failures;

commit;
