-- The idle users' deletion (tips_forget_idle, 20261128180000) with the
-- suggestions in. CI's "all the migrations" step runs it after
-- forget_idle_test.sql has shown that the tips rules still hold there.
-- 1. A suggestions ID goes 12 months after its last suggestion or reply, on
--    both edges, with its suggestions and its session; 30 days without tips
--    don't make it go.
-- 2. The same after 20261128180000 runs again on its own, as a deploy that
--    stops right after it leaves a project (each file commits on its own).
-- 3. Once the suggestions are dropped (a rollback), the 30-day rule again,
--    and no error.
-- One transaction, rolled back at the end: the database is left as it was.
-- Any failed assert stops the job.
\set ON_ERROR_STOP on
-- A zone far from UTC: the days must still be UTC days.
set timezone = 'Asia/Bangkok';
begin;

create function pg_temp.suggestions_idle_cases() returns void
language plpgsql
as $$
declare
  today constant date := '2027-03-01';
  -- Its last suggestion at the very start of today - 12 months + 1 day: stays.
  keep uuid := gen_random_uuid();
  -- Its last suggestion at the very end of today - 12 months: goes.
  gone uuid := gen_random_uuid();
  -- An old suggestion, replied to at the start of today - 12 months + 1 day: stays.
  replied uuid := gen_random_uuid();
  -- Made 40 days ago, never a tip, its suggestion that day: stays.
  fresh uuid := gen_random_uuid();
  -- Made 14 months ago, never a tip, its suggestion 13 months ago: goes.
  stale uuid := gen_random_uuid();
begin
  insert into auth.users (id, created_at, is_anonymous) values
    (keep, '2025-01-01 00:00:00+00', true),
    (gone, '2025-01-01 00:00:00+00', true),
    (replied, '2025-01-01 00:00:00+00', true),
    (fresh, '2027-01-20 00:00:00+00', true),
    (stale, '2026-01-01 00:00:00+00', true);
  -- Documentation addresses (RFC 5737), not anyone's.
  insert into auth.sessions (user_id, ip) values (keep, '203.0.113.10'), (gone, '203.0.113.11');
  insert into public.suggestions (user_id, body, lang, created_at) values
    (keep, 'Kept.', 'en', '2026-03-02 00:00:00+00'),
    (gone, 'Gone.', 'en', '2026-03-01 23:59:59+00'),
    (fresh, 'New.', 'en', '2027-01-20 12:00:00+00'),
    (stale, 'Stale.', 'en', '2026-02-01 00:00:00+00');
  insert into public.suggestions (user_id, body, lang, created_at, status, reply, replied_at) values
    (replied, 'Old.', 'en', '2025-02-01 00:00:00+00', 'replied', 'Thanks!', '2026-03-02 00:00:00+00');
  -- forget_idle_test.sql's own run on this day left nothing more to delete.
  assert public.tips_forget_idle(today) = 2, 'two suggestions IDs 12 months idle';
  assert not exists (select from auth.users where id in (gone, stale)), 'they are gone';
  assert not exists (select from public.suggestions where user_id in (gone, stale)),
    'with their suggestions';
  assert not exists (select from auth.sessions where user_id = gone), 'and their sessions and IPs';
  assert (select count(*) from auth.users where id in (keep, replied, fresh)) = 3,
    'a suggestion or a reply within 12 months keeps the ID, tips or no tips';
  assert exists (select from auth.sessions where user_id = keep), 'its session stays';
  assert (select count(*) from public.suggestions where user_id in (keep, replied, fresh)) = 3,
    'their suggestions stay';
end $$;

create function pg_temp.idle_without_suggestions() returns void
language plpgsql
as $$
declare
  today constant date := '2027-03-01';
  -- Made 40 days ago, never a tip: goes.
  idle uuid := gen_random_uuid();
  -- Made 40 days ago, a tip yesterday: stays.
  tipped uuid := gen_random_uuid();
begin
  assert to_regclass('public.suggestions') is null, 'the suggestions are gone';
  insert into auth.users (id, created_at, is_anonymous) values
    (idle, '2027-01-20 00:00:00+00', true),
    (tipped, '2027-01-20 00:00:00+00', true);
  insert into public.tip_usage (user_id, day, count) values (tipped, today - 1, 1);
  assert public.tips_forget_idle(today) = 1, 'one ID 30 days without tips, and no error';
  assert not exists (select from auth.users where id = idle), 'it is gone';
  assert exists (select from auth.users where id = tipped), 'a tip within 30 days keeps the other';
end $$;

savepoint cases;

-- 1. As the migrations left it.
select pg_temp.suggestions_idle_cases();
rollback to savepoint cases;

-- 2. 20261128180000 again, on its own: the rule in force stays the same.
\ir ../migrations/20261128180000_pig_tips_forget_idle.sql
select pg_temp.suggestions_idle_cases();
rollback to savepoint cases;

-- 3. The suggestions dropped, as a rollback drops them.
drop table public.suggestions, public.suggestion_usage, public.suggestion_day,
  public.suggestion_settings;
select pg_temp.idle_without_suggestions();

rollback;

\echo 'forget idle with suggestions SQL: all asserts passed'
