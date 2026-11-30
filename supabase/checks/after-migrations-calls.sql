-- The functions' calls work as they make them, as service_role: take_tip and
-- file_report for a made-up user, then the suggestions functions for the same
-- made-up user and ids, each in a block that is always rolled back, so
-- nothing is kept and no real row is read. "off", or the made-up user's
-- missing row (23503), means the call reached the tables; a permission error
-- fails the deploy.
do $$
declare
  nobody constant uuid := '00000000-0000-4000-8000-000000000000';
  today constant date := (now() at time zone 'utc')::date;
begin
  begin
    set local role service_role;
    perform public.take_tip(nobody, today);
    raise exception 'pig tips deploy check: rolled back' using errcode = 'P0001';
  exception
    when foreign_key_violation then null;
    when raise_exception then
      if sqlerrm <> 'pig tips deploy check: rolled back' then raise; end if;
  end;
  begin
    set local role service_role;
    perform public.file_report(nobody, today, 'A deploy check.', 'other', 'claude-sonnet-5-5');
    raise exception 'pig tips deploy check: rolled back' using errcode = 'P0001';
  exception
    when foreign_key_violation then null;
    when raise_exception then
      if sqlerrm <> 'pig tips deploy check: rolled back' then raise; end if;
  end;
  begin
    set local role service_role;
    perform from public.send_suggestion(nobody, today, 'A deploy check.', 'en');
    raise exception 'pig tips deploy check: rolled back' using errcode = 'P0001';
  exception
    when foreign_key_violation then null;
    when raise_exception then
      if sqlerrm <> 'pig tips deploy check: rolled back' then raise; end if;
  end;
  begin
    set local role service_role;
    perform from public.my_suggestions(nobody);
    perform public.delete_suggestion(nobody, nobody);
    perform public.seen_replies(nobody);
    perform public.suggestion_email_slot(today);
    -- A cursor before any row: the list runs and reads nothing.
    perform from public.admin_suggestions_list(null, '1970-01-01 00:00:00+00', nobody, 1);
    perform public.admin_mark_read(nobody);
    perform public.admin_reply(nobody, 'A deploy check.');
    -- A made-up hash, never an address; rolled back with the rest.
    perform public.admin_bad_key(repeat('0', 64));
    raise exception 'pig tips deploy check: rolled back' using errcode = 'P0001';
  exception
    when raise_exception then
      if sqlerrm <> 'pig tips deploy check: rolled back' then raise; end if;
  end;
end $$;
