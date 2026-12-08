-- The admin-suggestions function's limit on bad keys (the shared admin
-- contract, transport.rate_limit): after 10 bad keys in 10 minutes from one
-- address, a bad key gets 429 until the window passes. A correct key is
-- never counted or limited (the function checks it first).
--
-- The address is never stored: only a keyed hash of it (HMAC-SHA-256 under a
-- server secret the function holds, as 64 hex characters). Entries older
-- than 10 minutes are deleted on every check, and by a sweep every 10
-- minutes (the next migration's job), so none is kept more than 20 minutes.
-- Re-runnable like the others: running it again changes nothing.

create table if not exists public.admin_key_failures (
  address_hash text not null check (address_hash ~ '^[0-9a-f]{64}$'),
  at timestamptz not null default now()
);
create index if not exists admin_key_failures_hash_at
  on public.admin_key_failures (address_hash, at);
alter table public.admin_key_failures enable row level security;
-- No API role touches the table: the function goes through admin_bad_key.
revoke all on table public.admin_key_failures
  from public, anon, authenticated, service_role;

-- A bad key from the address hashed as [h]: 'limited' when that address
-- already has 10 in the last 10 minutes (and this one isn't counted), else
-- 'counted'. Older entries, anyone's, are deleted first. One address's
-- checks run one at a time (a lock on its hash), so two at once can't both
-- slip under the limit.
create or replace function public.admin_bad_key(h text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  if h is null or h !~ '^[0-9a-f]{64}$' then
    raise exception 'admin_bad_key: not a hash' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('admin_bad_key:' || h, 0));
  delete from public.admin_key_failures f where f.at < now() - interval '10 minutes';
  select count(*) into n from public.admin_key_failures f where f.address_hash = h;
  if n >= 10 then
    return 'limited';
  end if;
  insert into public.admin_key_failures (address_hash) values (h);
  return 'counted';
end;
$$;

-- The sweep: deletes the entries older than 10 minutes; how many went.
create or replace function public.admin_key_failures_sweep()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  delete from public.admin_key_failures f where f.at < now() - interval '10 minutes';
  get diagnostics n = row_count;
  return n;
end;
$$;

revoke all on function public.admin_bad_key(text) from public, anon, authenticated;
grant execute on function public.admin_bad_key(text) to service_role;
-- The sweep is the job's only: no API role calls it.
revoke all on function public.admin_key_failures_sweep()
  from public, anon, authenticated, service_role;
