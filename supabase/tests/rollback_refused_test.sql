-- After supabase/rollback/suggestions.sql was refused (a suggestion
-- existed): nothing changed. The tables and functions are all there, and the
-- idle rule still reads the suggestions. CI's "server SQL" job runs it.
\set ON_ERROR_STOP on
do $$
declare
  t text;
begin
  foreach t in array array['suggestions', 'suggestion_usage', 'suggestion_day', 'suggestion_settings',
      'admin_key_failures'] loop
    assert to_regclass('public.' || t) is not null, t || ' kept';
  end loop;
  assert to_regprocedure('public.send_suggestion(uuid, date, text, text)') is not null, 'functions kept';
  assert to_regprocedure('public.admin_bad_key(text)') is not null, 'the bad-key function kept';
  assert (select prosrc from pg_proc where oid = 'public.tips_forget_idle(date)'::regprocedure)
    like '%public.suggestions%', 'the combined rule kept';
  assert (select count(*) from public.suggestions) >= 1, 'the suggestion kept';
  assert obj_description('public.tips_forget_idle(date)'::regprocedure, 'pg_proc') is null, 'not marked';
end $$;
\echo 'suggestions rollback refused: nothing changed'
