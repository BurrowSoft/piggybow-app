-- After supabase/rollback/suggestions.sql ran (twice) with no suggestion or
-- usage row: the suggestions tables and functions are gone; the idle rule is
-- the 30-day tips rule again, callable by no API role, and it works on both
-- edges; and the tips functions' calls still work as service_role. CI's
-- "server SQL" job runs it last.
\set ON_ERROR_STOP on
set timezone = 'Asia/Bangkok';

do $$
declare
  t text;
  f text;
  r text;
begin
  foreach t in array array['suggestions', 'suggestion_usage', 'suggestion_day', 'suggestion_settings',
      'admin_key_failures'] loop
    assert to_regclass('public.' || t) is null, t || ' dropped';
  end loop;
  foreach f in array array[
    'public.suggestions_new_day(date)',
    'public.send_suggestion(uuid, date, text, text)',
    'public.my_suggestions(uuid)',
    'public.delete_suggestion(uuid, uuid)',
    'public.seen_replies(uuid)',
    'public.suggestion_email_slot(date)',
    'public.admin_suggestions_list(text, timestamptz, uuid, integer)',
    'public.admin_mark_read(uuid)',
    'public.admin_reply(uuid, text)',
    'public.admin_bad_key(text)',
    'public.admin_key_failures_sweep()'
  ] loop
    assert to_regprocedure(f) is null, f || ' dropped';
  end loop;
  assert (select prosrc from pg_proc where oid = 'public.tips_forget_idle(date)'::regprocedure)
    not like '%suggestion%', 'the idle rule reads no suggestion';
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    assert not has_function_privilege(r, 'public.tips_forget_idle(date)', 'execute'), 'idle rule: not ' || r;
  end loop;
  assert (select count(*) from public.tip_settings) = 1, 'the tips settings kept';
  assert obj_description('public.tips_forget_idle(date)'::regprocedure, 'pg_proc') = 'suggestions rolled back',
    'marked, so deploys are refused';
end $$;

-- The 30-day rule on both edges, in a zone far from UTC.
do $$
declare
  today constant date := '2027-06-01';
  old_idle uuid := gen_random_uuid();
  old_tipped uuid := gen_random_uuid();
  young uuid := gen_random_uuid();
begin
  insert into auth.users (id, created_at, is_anonymous) values
    (old_idle, (today - 30)::timestamp at time zone 'utc', true),
    (old_tipped, (today - 30)::timestamp at time zone 'utc', true),
    (young, (today - 29)::timestamp at time zone 'utc', true);
  insert into public.tip_usage (user_id, day, count) values (old_tipped, today - 29, 1);
  assert public.tips_forget_idle(today) >= 1, 'an idle user went';
  assert not exists (select from auth.users where id = old_idle), 'made 30 days ago, no tip: gone';
  assert exists (select from auth.users where id = old_tipped), 'a tip on today - 29: kept';
  assert exists (select from auth.users where id = young), 'made 29 days ago: kept';
end $$;

-- The tips functions' calls as service_role, rolled back.
\i supabase/checks/after-migrations-calls.sql

\echo 'suggestions rollback SQL: all asserts passed'
