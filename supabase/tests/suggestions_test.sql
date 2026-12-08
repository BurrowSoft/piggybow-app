-- The suggestions migration on a bare Postgres (supabase/tests/stubs.sql
-- first, then the migrations twice): the seed, what the API's roles can't
-- touch, the limits (a delete never frees a slot), a person's own rows only,
-- the admin's list, read and reply, the email cap, and the cascade with the
-- person. CI's "server SQL" job runs it; any failed assert stops the job.
\set ON_ERROR_STOP on
-- A zone far from UTC: the days must still be UTC days.
set timezone = 'Asia/Bangkok';

-- The seed: one settings row, off, after two runs.
do $$
begin
  assert (select count(*) from public.suggestion_settings) = 1, 'one settings row';
  assert (
    select not enabled and per_person_daily = 3 and daily_cap = 500 and email_daily_cap = 20
    from public.suggestion_settings
  ), 'the seeded settings';
end $$;

-- Nothing for the API's roles on the tables, whatever the project grants
-- (these stubs grant all): RLS on, the two backstop policies only.
do $$
declare
  t text;
  r text;
begin
  foreach t in array array['suggestion_settings', 'suggestions', 'suggestion_usage', 'suggestion_day'] loop
    assert (select relrowsecurity from pg_class where oid = ('public.' || t)::regclass), t || ': RLS on';
    foreach r in array array['anon', 'authenticated', 'service_role'] loop
      assert not has_table_privilege(r, 'public.' || t, 'select, insert, update, delete'),
        t || ': nothing for ' || r;
    end loop;
  end loop;
  assert (select count(*) from pg_policies where schemaname = 'public' and tablename = 'suggestions') = 2,
    'the two backstop policies';
  assert not exists (
    select from pg_policies
      where schemaname = 'public' and tablename in ('suggestion_settings', 'suggestion_usage', 'suggestion_day')
  ), 'no policy on the settings or the counters';
end $$;

-- The functions: the service role only, and the day's own helper for none.
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.send_suggestion(uuid, date, text, text)',
    'public.my_suggestions(uuid)',
    'public.delete_suggestion(uuid, uuid)',
    'public.seen_replies(uuid)',
    'public.suggestion_email_slot(date)',
    'public.admin_suggestions_list(text, timestamptz, uuid, integer)',
    'public.admin_mark_read(uuid)',
    'public.admin_reply(uuid, text)'
  ] loop
    assert has_function_privilege('service_role', f, 'execute'), f || ': the service role';
    assert not has_function_privilege('anon', f, 'execute'), f || ': not anon';
    assert not has_function_privilege('authenticated', f, 'execute'), f || ': not authenticated';
  end loop;
  foreach f in array array['anon', 'authenticated', 'service_role'] loop
    assert not has_function_privilege(f, 'public.suggestions_new_day(date)', 'execute'),
      'suggestions_new_day: not ' || f;
  end loop;
end $$;

-- No matching of the text: crisis_flag can't be set.
do $$
declare
  u uuid := gen_random_uuid();
begin
  insert into auth.users (id) values (u);
  begin
    insert into public.suggestions (user_id, body, lang, crisis_flag) values (u, 'An idea.', 'en', true);
    raise exception 'crisis_flag was set';
  exception when check_violation then
    null;
  end;
end $$;

-- Off by default; then 3 a person a UTC day, and a delete frees nothing.
do $$
declare
  a uuid := gen_random_uuid();
  r record;
  first_id uuid;
begin
  insert into auth.users (id) values (a);
  select * into r from public.send_suggestion(a, '2027-01-10', 'An idea.', 'en');
  assert r.outcome = 'off' and r.suggestion_id is null, 'off by default';
  assert not exists (select from public.suggestions where user_id = a), 'nothing kept while off';
  update public.suggestion_settings set enabled = true where id = 1;
  select * into r from public.send_suggestion(a, '2027-01-10', 'One.', 'en');
  assert r.outcome = 'ok' and r.suggestion_id is not null and r.sent_at is not null, 'the first';
  first_id := r.suggestion_id;
  assert (select outcome from public.send_suggestion(a, '2027-01-10', 'Two.', 'de')) = 'ok';
  assert (select outcome from public.send_suggestion(a, '2027-01-10', 'Three.', 'pt')) = 'ok';
  assert (select outcome from public.send_suggestion(a, '2027-01-10', 'Four.', 'es')) = 'used', 'three a day';
  assert public.delete_suggestion(a, first_id), 'its own, deleted';
  assert (select outcome from public.send_suggestion(a, '2027-01-10', 'Again.', 'fr')) = 'used',
    'a delete frees no slot';
  assert (select outcome from public.send_suggestion(a, '2027-01-11', 'Next day.', 'en')) = 'ok', 'a new day';
  assert (select count(*) from public.suggestions where user_id = a) = 3;
end $$;

-- The day's cap across everyone.
do $$
declare
  b uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
begin
  insert into auth.users (id) values (b), (c);
  update public.suggestion_settings set enabled = true, daily_cap = 1 where id = 1;
  assert (select outcome from public.send_suggestion(b, '2027-02-01', 'Mine.', 'en')) = 'ok';
  assert (select outcome from public.send_suggestion(c, '2027-02-01', 'Theirs.', 'en')) = 'cap', 'the day''s cap';
  update public.suggestion_settings set daily_cap = 500 where id = 1;
end $$;

-- A person reads, marks seen and deletes only their own.
do $$
declare
  me uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  mine uuid;
  theirs uuid;
begin
  insert into auth.users (id) values (me), (other);
  update public.suggestion_settings set enabled = true where id = 1;
  select suggestion_id into mine from public.send_suggestion(me, '2027-03-01', 'Mine.', 'en');
  select suggestion_id into theirs from public.send_suggestion(other, '2027-03-01', 'Theirs.', 'en');
  assert (select count(*) from public.my_suggestions(me)) = 1, 'only my own listed';
  assert (select body from public.my_suggestions(me)) = 'Mine.';
  assert not public.delete_suggestion(me, theirs), 'someone else''s: not deleted';
  assert not public.delete_suggestion(me, gen_random_uuid()), 'one that isn''t there: the same answer';
  assert exists (select from public.suggestions where id = theirs), 'theirs stays';
  -- The admin replies; the person sees it as new, then seen.
  assert public.admin_reply(mine, 'Thank you!') is not null;
  assert (select reply from public.my_suggestions(me)) = 'Thank you!';
  assert not (select seen from public.my_suggestions(me)), 'new until shown';
  assert public.seen_replies(me) = 1;
  assert (select seen from public.my_suggestions(me)), 'seen';
  assert public.seen_replies(me) = 0, 'nothing new';
  assert not exists (select from public.my_suggestions(other) r where r.reply is not null),
    'the other person''s list has no reply';
  -- A second reply replaces the first and is new again.
  perform public.admin_reply(mine, 'Thanks again!');
  assert (select reply from public.my_suggestions(me)) = 'Thanks again!';
  assert not (select seen from public.my_suggestions(me)), 'a new reply is new';
end $$;

-- The backstop policies, if a grant were ever added: only one's own rows.
do $$
declare
  me uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  seen integer;
begin
  insert into auth.users (id) values (me), (other);
  insert into public.suggestions (user_id, body, lang) values (me, 'Mine.', 'en'), (other, 'Theirs.', 'en');
  grant select, delete on public.suggestions to authenticated;
  perform set_config('request.jwt.claim.sub', me::text, true);
  set local role authenticated;
  select count(*) into seen from public.suggestions;
  delete from public.suggestions where user_id = other;
  reset role;
  revoke all on public.suggestions from authenticated;
  perform set_config('request.jwt.claim.sub', '', true);
  assert seen = 1, 'a grant would show only one''s own row';
  assert exists (select from public.suggestions where user_id = other), 'and never delete someone else''s';
end $$;

-- The admin's list: by status, newest first, a cursor, at most 50.
do $$
declare
  u uuid := gen_random_uuid();
  i integer;
  page record;
  first_page integer;
  last_at timestamptz;
  last_id uuid;
begin
  insert into auth.users (id) values (u);
  update public.suggestions set status = 'read' where status = 'unread';
  for i in 1..55 loop
    insert into public.suggestions (user_id, body, lang, created_at)
      values (u, 'Idea ' || i, 'en', '2027-04-01'::timestamptz + make_interval(mins => i));
  end loop;
  select count(*) into first_page from public.admin_suggestions_list('unread', null, null, 100);
  assert first_page = 50, 'at most 50 a page';
  select l.sent_at, l.suggestion_id into last_at, last_id
    from public.admin_suggestions_list('unread', null, null, 50) l
    order by l.sent_at asc, l.suggestion_id asc limit 1;
  assert (select count(*) from public.admin_suggestions_list('unread', last_at, last_id, 50)) = 5,
    'the rest after the cursor';
  select * into page from public.admin_suggestions_list('unread', null, null, 1);
  assert page.body = 'Idea 55', 'newest first';
  assert public.admin_mark_read(page.suggestion_id);
  assert (select status from public.suggestions where id = page.suggestion_id) = 'read';
  perform public.admin_reply(page.suggestion_id, 'Noted.');
  assert public.admin_mark_read(page.suggestion_id), 'read again';
  assert (select status from public.suggestions where id = page.suggestion_id) = 'replied',
    'a replied one stays replied';
  assert not public.admin_mark_read(gen_random_uuid()), 'no such suggestion';
  assert public.admin_reply(gen_random_uuid(), 'Hello') is null, 'no such suggestion to reply to';
end $$;

-- The email cap: 20 a day by default, then none until the next day.
do $$
declare
  i integer;
  taken integer := 0;
begin
  perform public.suggestions_new_day('2027-05-01');
  for i in 1..25 loop
    if public.suggestion_email_slot('2027-05-01') then
      taken := taken + 1;
    end if;
  end loop;
  assert taken = 20, 'twenty emails a day';
  assert not public.suggestion_email_slot('2027-05-02'), 'no day row yet: no email';
end $$;

-- A person deleted takes their suggestions and counters with them.
do $$
declare
  u uuid := gen_random_uuid();
begin
  insert into auth.users (id) values (u);
  update public.suggestion_settings set enabled = true where id = 1;
  assert (select outcome from public.send_suggestion(u, '2027-06-01', 'Bye.', 'en')) = 'ok';
  delete from auth.users where id = u;
  assert not exists (select from public.suggestions where user_id = u), 'suggestions gone with the person';
  assert not exists (select from public.suggestion_usage where user_id = u), 'counters gone too';
end $$;

-- The day's first suggestion cleans counters older than 30 days.
do $$
declare
  u uuid := gen_random_uuid();
begin
  insert into auth.users (id) values (u);
  insert into public.suggestion_day (day, count) values ('2027-06-01', 1) on conflict (day) do nothing;
  insert into public.suggestion_usage (user_id, day, count) values (u, '2027-06-01', 1);
  perform public.suggestions_new_day('2027-07-02');
  assert not exists (select from public.suggestion_day where day = '2027-06-01'), 'a day 31 back goes';
  assert not exists (select from public.suggestion_usage where user_id = u and day = '2027-06-01');
end $$;

-- The settings as the migration seeds them (off), as a deploy leaves them:
-- the deploy checks run next and fail if suggestions are on.
update public.suggestion_settings
  set enabled = false, per_person_daily = 3, daily_cap = 500, email_daily_cap = 20
  where id = 1;

\echo 'suggestions SQL: all asserts passed'
