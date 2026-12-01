-- After the deploy's migrations, the suggestions part, run only by a deploy
-- that names the suggestions (after-migrations.sql is the tips part, which
-- every deploy runs): one settings row; no API role on the suggestions
-- tables, the service role included; the service role, and only it, calls
-- their functions; crisis_flag pinned false; the idle rule keeps a
-- suggestions ID while it has recent suggestions; and the tips functions
-- never read a suggestion. Any failure fails the deploy.
do $$
begin
  -- Suggestions: one settings row; no API role on the four tables (the
  -- service role included: it goes through the functions); the service role,
  -- and only it, calls those functions; crisis_flag pinned false; and the
  -- idle rule keeps a suggestions ID while it has recent suggestions.
  if (select count(*) from public.suggestion_settings) <> 1 then
    raise exception 'suggestion_settings should have exactly one row';
  end if;
  if exists (
    select from unnest(array['public.suggestion_settings', 'public.suggestions',
        'public.suggestion_usage', 'public.suggestion_day']) t,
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
      'public.admin_reply(uuid, text)'
    ]) f
      where not has_function_privilege('service_role', f, 'execute')
        or has_function_privilege('anon', f, 'execute')
        or has_function_privilege('authenticated', f, 'execute')
  ) then
    raise exception 'a suggestions function is callable by the wrong role';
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
end $$;
