-- The admin function's bad-key limit on a bare Postgres (stubs.sql first,
-- then the migrations twice): nothing for the API's roles but the service
-- role's call, 10 counted then limited per address hash, a limited one not
-- counted, other addresses on their own, nothing kept past 10 minutes by a
-- check or the sweep, and only hashes accepted. CI's "server SQL" job runs
-- it; any failed assert stops the job.
\set ON_ERROR_STOP on
set timezone = 'Asia/Bangkok';

do $$
declare
  r text;
begin
  assert (select relrowsecurity from pg_class where oid = 'public.admin_key_failures'::regclass), 'RLS on';
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    assert not has_table_privilege(r, 'public.admin_key_failures', 'select, insert, update, delete'),
      'the table: nothing for ' || r;
    assert not has_function_privilege(r, 'public.admin_key_failures_sweep()', 'execute'),
      'the sweep: not ' || r;
  end loop;
  assert has_function_privilege('service_role', 'public.admin_bad_key(text)', 'execute'), 'the service role calls it';
  assert not has_function_privilege('anon', 'public.admin_bad_key(text)', 'execute'), 'not anon';
  assert not has_function_privilege('authenticated', 'public.admin_bad_key(text)', 'execute'), 'not authenticated';
end $$;

-- 10 counted, then limited, and a limited one isn't counted.
do $$
declare
  a constant text := repeat('a', 64);
  b constant text := repeat('b', 64);
  i integer;
begin
  delete from public.admin_key_failures;
  for i in 1..10 loop
    assert public.admin_bad_key(a) = 'counted', 'bad key ' || i;
  end loop;
  assert public.admin_bad_key(a) = 'limited', 'the 11th';
  assert public.admin_bad_key(a) = 'limited', 'and the 12th';
  assert (select count(*) from public.admin_key_failures where address_hash = a) = 10, 'limited ones not counted';
  assert public.admin_bad_key(b) = 'counted', 'another address: its own count';
end $$;

-- Older than 10 minutes: deleted by the next check, anyone's, so the window
-- passes; and by the sweep.
do $$
declare
  a constant text := repeat('a', 64);
  c constant text := repeat('c', 64);
begin
  update public.admin_key_failures set at = now() - interval '10 minutes 1 second';
  assert public.admin_bad_key(a) = 'counted', 'the window passed';
  assert (select count(*) from public.admin_key_failures) = 1, 'the old ones went on that check';
  insert into public.admin_key_failures (address_hash, at)
    values (c, now() - interval '11 minutes'), (c, now() - interval '9 minutes');
  assert public.admin_key_failures_sweep() = 1, 'the sweep deletes the old one only';
  assert (select count(*) from public.admin_key_failures where address_hash = c) = 1;
  delete from public.admin_key_failures;
end $$;

-- Only a 64-hex hash is ever stored: never an address.
do $$
declare
  bad text;
begin
  foreach bad in array array['203.0.113.7', repeat('A', 64), repeat('a', 63), ''] loop
    begin
      perform public.admin_bad_key(bad);
      raise exception 'admin_bad_key took %', bad;
    exception when invalid_parameter_value then
      null;
    end;
  end loop;
  begin
    insert into public.admin_key_failures (address_hash) values ('203.0.113.7');
    raise exception 'the table took an address';
  exception when check_violation then
    null;
  end;
  begin
    perform public.admin_bad_key(null);
    raise exception 'admin_bad_key took null';
  exception when invalid_parameter_value then
    null;
  end;
end $$;

\echo 'admin key failures SQL: all asserts passed'
