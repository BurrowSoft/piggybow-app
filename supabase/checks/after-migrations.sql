-- After the deploy's migrations, which run twice to prove they can: one
-- settings row each for tips and suggestions, the API roles' exact rights,
-- the clean-up, the idle users' deletion and the bad-key sweep each
-- scheduled exactly once, and that deletion able to do its work. Any
-- failure fails the deploy.
do $$
declare
  owner text := (
    select proowner::regrole::text from pg_proc
      where oid = 'public.tips_forget_idle(date)'::regprocedure
  );
begin
  if (select count(*) from public.tip_settings) <> 1 then
    raise exception 'tip_settings should have exactly one row';
  end if;
  -- The API roles on the tables, whatever the project's automatic grants:
  -- service_role reads tip_settings and nothing else; anon and authenticated
  -- have nothing.
  if not has_schema_privilege('service_role', 'public', 'usage') then
    raise exception 'service_role can''t use the public schema';
  end if;
  if not has_table_privilege('service_role', 'public.tip_settings', 'select') then
    raise exception 'service_role can''t read tip_settings';
  end if;
  if not has_function_privilege('service_role', 'public.take_tip(uuid, date)', 'execute')
     or not has_function_privilege('service_role', 'public.file_report(uuid, date, text, text, text)', 'execute') then
    raise exception 'service_role can''t call take_tip or file_report';
  end if;
  if has_table_privilege('service_role', 'public.tip_settings', 'insert, update, delete') then
    raise exception 'service_role can change tip_settings';
  end if;
  if exists (
    select from unnest(array['public.tip_usage', 'public.tip_day', 'public.tip_reports']) t
      where has_table_privilege('service_role', t, 'select, insert, update, delete')
  ) then
    raise exception 'service_role has a privilege on a pig tips table besides reading the settings';
  end if;
  if exists (
    select from unnest(array['public.tip_settings', 'public.tip_usage', 'public.tip_day', 'public.tip_reports']) t,
      unnest(array['anon', 'authenticated']) r
      where has_table_privilege(r, t, 'select, insert, update, delete')
  ) then
    raise exception 'anon or authenticated has a privilege on a pig tips table';
  end if;
  if (select count(*) from cron.job where jobname = 'pig-tips-clean-up') <> 1 then
    raise exception 'pig-tips-clean-up should be scheduled exactly once';
  end if;
  if (select count(*) from cron.job where jobname = 'pig-tips-forget-idle') <> 1 then
    raise exception 'pig-tips-forget-idle should be scheduled exactly once';
  end if;
  -- tips_forget_idle runs as its owner: it must be allowed to delete Auth
  -- users, row security included, or idle IDs would stay (then an admin
  -- deleteUser job takes over).
  if not has_table_privilege(owner, 'auth.users', 'delete') then
    raise exception 'tips_forget_idle''s owner (%) can''t delete from auth.users', owner;
  end if;
  if (select relrowsecurity from pg_class where oid = 'auth.users'::regclass)
     and not (select rolbypassrls or rolsuper from pg_roles where oid = owner::regrole) then
    raise exception 'auth.users has row security that tips_forget_idle''s owner (%) doesn''t bypass', owner;
  end if;
  -- And the job runs as a role that may call it.
  if not has_function_privilege(
    (select username from cron.job where jobname = 'pig-tips-forget-idle'),
    'public.tips_forget_idle(date)', 'execute'
  ) then
    raise exception 'the pig-tips-forget-idle job can''t call tips_forget_idle';
  end if;
  -- Suggestions: one settings row; no API role on the four tables (the
  -- service role included: it goes through the functions); the service role,
  -- and only it, calls those functions; crisis_flag pinned false; and the
  -- idle rule keeps a suggestions ID while it has recent suggestions.
  if (select count(*) from public.suggestion_settings) <> 1 then
    raise exception 'suggestion_settings should have exactly one row';
  end if;
  -- Off through every deploy until the enable's own change removes this.
  if (select enabled from public.suggestion_settings where id = 1) then
    raise exception 'suggestions are on: a deploy never turns them on';
  end if;
  if exists (
    select from unnest(array['public.suggestion_settings', 'public.suggestions',
        'public.suggestion_usage', 'public.suggestion_day', 'public.admin_key_failures']) t,
      unnest(array['anon', 'authenticated', 'service_role']) r
      where has_table_privilege(r, t, 'select, insert, update, delete')
  ) then
    raise exception 'an API role has a privilege on a suggestions table';
  end if;
  if exists (
    select from unnest(array[
      'public.send_suggestion(uuid, date, text, text)',
      'public.my_suggestions(uuid)',
      'public.delete_suggestion(uuid, uuid)',
      'public.seen_replies(uuid)',
      'public.suggestion_email_slot(date)',
      'public.admin_suggestions_list(text, timestamptz, uuid, integer)',
      'public.admin_mark_read(uuid)',
      'public.admin_reply(uuid, text)',
      'public.admin_bad_key(text)'
    ]) f
      where not has_function_privilege('service_role', f, 'execute')
        or has_function_privilege('anon', f, 'execute')
        or has_function_privilege('authenticated', f, 'execute')
  ) then
    raise exception 'a suggestions function is callable by the wrong role';
  end if;
  -- The bad-key entries' sweep: scheduled once, no API role calls it, and
  -- its job's role can.
  if exists (
    select from unnest(array['anon', 'authenticated', 'service_role']) r
      where has_function_privilege(r, 'public.admin_key_failures_sweep()', 'execute')
  ) then
    raise exception 'an API role can call admin_key_failures_sweep';
  end if;
  if (select count(*) from cron.job where jobname = 'admin-key-failures-sweep') <> 1 then
    raise exception 'admin-key-failures-sweep should be scheduled exactly once';
  end if;
  if not has_function_privilege(
    (select username from cron.job where jobname = 'admin-key-failures-sweep'),
    'public.admin_key_failures_sweep()', 'execute'
  ) then
    raise exception 'the admin-key-failures-sweep job can''t call admin_key_failures_sweep';
  end if;
  if not exists (
    select from pg_constraint
      where conrelid = 'public.suggestions'::regclass and contype = 'c'
        and pg_get_constraintdef(oid) like '%crisis_flag = false%'
  ) then
    raise exception 'crisis_flag is not pinned false';
  end if;
  if (select prosrc from pg_proc where oid = 'public.tips_forget_idle(date)'::regprocedure)
     not like '%public.suggestions%' then
    raise exception 'tips_forget_idle would delete a suggestions ID after 30 days';
  end if;
  -- Never to the AI: the tips functions never read a suggestion.
  if exists (
    select from pg_proc
      where oid in ('public.take_tip(uuid, date)'::regprocedure,
          'public.file_report(uuid, date, text, text, text)'::regprocedure)
        and prosrc like '%suggestion%'
  ) then
    raise exception 'a tips function reads the suggestions';
  end if;
  -- It runs, once, at the deploy: a number and no error (it deletes only
  -- what the daily job would).
  if public.tips_forget_idle((now() at time zone 'utc')::date) is null then
    raise exception 'tips_forget_idle returned no count';
  end if;
end $$;
