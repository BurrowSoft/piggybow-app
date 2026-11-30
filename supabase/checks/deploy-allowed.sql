-- Before a deploy's migrations: refused after a suggestions rollback
-- (supabase/rollback/suggestions.sql marks the idle rule), until master's
-- revert has dropped the suggestions migrations and this check with them.
-- Otherwise a deploy would bring back an idle rule that reads a table the
-- rollback dropped, and the daily idle job would fail.
do $$
begin
  if to_regprocedure('public.tips_forget_idle(date)') is not null
     and obj_description('public.tips_forget_idle(date)'::regprocedure, 'pg_proc') = 'suggestions rolled back' then
    raise exception 'deploy barred: suggestions were rolled back; master''s revert must land first';
  end if;
end $$;
