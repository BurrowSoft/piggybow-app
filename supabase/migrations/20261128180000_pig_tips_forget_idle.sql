-- Anonymous users (the app's random IDs) idle long enough are deleted, and
-- with each one its sessions (Supabase Auth keeps there the IP address each
-- session last came from), its counters and its suggestions. Idle means,
-- all at once:
-- - made on a UTC day 30 or more days before today;
-- - no tip or report counted on a UTC day after today - 30 (the counters
--   the daily clean-up keeps);
-- - while public.suggestions is there (supabase/migrations-suggestions): no
--   suggestion sent or replied to on a UTC day after today - 12 months.
-- So a tips ID goes after 30 days without tips, and a suggestions ID (its
-- own, never the tips one, so it has no tips) 12 months after its last
-- suggestion or reply. Whether the suggestions are there is read at each
-- run, not when the function is made: without them (a deploy that doesn't
-- name them, or after a rollback drops them) it's the 30-day rule and no
-- error, and with them no deploy, whole or stopped halfway, leaves a rule
-- that forgets them. This file is the rule's only text. Both parts are
-- fixed SQL; only [today] goes in, as $1. Someone who comes back after that
-- finds tips off (the app turns them off when its session is refused). Only
-- pg_cron calls it (the next migration), never a request. Can run again
-- without changing anything; returns how many users went.
create or replace function public.tips_forget_idle(today date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  gone integer;
  tips_idle constant text := $q$
    delete from auth.users u
      where u.is_anonymous
        and u.created_at < ($1 - 29)::timestamp at time zone 'utc'
        and not exists (
          select from public.tip_usage t
            where t.user_id = u.id and t.day > $1 - 30
        )$q$;
  suggestions_idle constant text := $q$
        and not exists (
          select from public.suggestions s
            where s.user_id = u.id
              and greatest(s.created_at, coalesce(s.replied_at, s.created_at))
                >= ((($1 - interval '12 months')::date + 1)::timestamp at time zone 'utc')
        )$q$;
begin
  if to_regclass('public.suggestions') is null then
    execute tips_idle using today;
  else
    execute tips_idle || suggestions_idle using today;
  end if;
  get diagnostics gone = row_count;
  return gone;
end;
$$;

-- No API role may call it, the service role included: only the job.
revoke all on function public.tips_forget_idle(date)
  from public, anon, authenticated, service_role;
