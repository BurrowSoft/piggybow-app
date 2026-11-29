-- Anonymous users (the app's random IDs) idle long enough are deleted, and
-- with each one its sessions (Supabase Auth keeps there the IP address each
-- session last came from), its counters and its suggestions. Idle means,
-- all at once:
-- - made on a UTC day 30 or more days before today;
-- - no tip or report counted on a UTC day after today - 30 (the counters
--   the daily clean-up keeps);
-- - no suggestion sent or replied to on a UTC day after today - 12 months.
-- A tips ID has no suggestions, so it goes after 30 days without tips; a
-- suggestions ID (its own, never the tips one) has no tips, so it goes 12
-- months after its last suggestion or reply. Someone who comes back after
-- that finds tips off (the app turns them off when its session is
-- refused). Only pg_cron calls it (the next migration), never a request.
-- The rule lives here, in this one file, so a deploy, which runs every file
-- in order, never has an older rule live after it. It reads
-- public.suggestions (20261129000000) when it runs, not when it's made.
-- Can run again without changing anything; returns how many users went.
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
      )
      and not exists (
        select from public.suggestions s
          where s.user_id = u.id
            and greatest(s.created_at, coalesce(s.replied_at, s.created_at))
              >= (((today - interval '12 months')::date + 1)::timestamp at time zone 'utc')
      );
  get diagnostics gone = row_count;
  return gone;
end;
$$;

-- No API role may call it, the service role included: only the job.
revoke all on function public.tips_forget_idle(date)
  from public, anon, authenticated, service_role;
