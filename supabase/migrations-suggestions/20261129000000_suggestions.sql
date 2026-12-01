-- Suggestions (Piggybow Plus): a person's ideas for the app, and the
-- team's replies, read in the app. Each person sends with an anonymous ID of
-- its own, never the tips one. The text is kept until the person deletes
-- it, deletes all their data, or 12 months after their last suggestion or
-- reply (tips_forget_idle deletes the ID, and with it its suggestions).
-- RLS is on, and no API role gets a table grant. The suggestions functions
-- reach the tables only through the functions below, as their owner, with
-- the person's ID from their verified token. Nothing here is ever read by
-- the pig tips function or any model. Every statement can run again without
-- changing anything. Days are UTC days, whatever the database's time zone.

-- The switches, changed with one SQL update and no build or deploy.
create table if not exists public.suggestion_settings (
  id smallint primary key default 1 check (id = 1),
  -- The kill switch: off, every send is refused (the app keeps the draft).
  enabled boolean not null default false,
  -- Suggestions a UTC day for one person (one anonymous ID).
  per_person_daily integer not null default 3
    check (per_person_daily between 0 and 100),
  -- Suggestions a UTC day across everyone: bounds what anyone can make the
  -- server store.
  daily_cap integer not null default 500
    check (daily_cap between 0 and 100000),
  -- Notification emails a UTC day: past it, none until the next day. The
  -- admin list shows every suggestion anyway.
  email_daily_cap integer not null default 20
    check (email_daily_cap between 0 and 1000),
  updated_at timestamptz not null default now()
);
insert into public.suggestion_settings (id) values (1) on conflict (id) do nothing;

-- One suggestion and, once there is one, its reply.
create table if not exists public.suggestions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  -- The app's language when it was sent.
  lang text not null check (lang in ('en', 'de', 'pt', 'es', 'fr')),
  -- No matching of the text in this version: always false.
  crisis_flag boolean not null default false check (crisis_flag = false),
  status text not null default 'unread'
    check (status in ('unread', 'read', 'replied')),
  reply text check (reply is null or char_length(reply) between 1 and 2000),
  replied_at timestamptz,
  -- When the person's app showed the reply: the dot in Me until then.
  reply_seen_at timestamptz,
  created_at timestamptz not null default now(),
  check ((reply is null) = (replied_at is null)),
  check ((status = 'replied') = (reply is not null))
);
create index if not exists suggestions_by_user
  on public.suggestions (user_id, created_at desc, id desc);
create index if not exists suggestions_by_status
  on public.suggestions (status, created_at desc, id desc);

-- How many suggestions each person sent on a day. A deleted suggestion
-- stays counted, so deleting never frees a slot. Gone with the person, and
-- after 30 days.
create table if not exists public.suggestion_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  count integer not null default 0 check (count >= 0),
  primary key (user_id, day)
);

-- How many suggestions everyone sent on a day, and the emails sent for
-- them, for the daily caps. Gone after 30 days.
create table if not exists public.suggestion_day (
  day date primary key,
  count integer not null default 0 check (count >= 0),
  emails integer not null default 0 check (emails >= 0)
);

alter table public.suggestion_settings enable row level security;
alter table public.suggestions enable row level security;
alter table public.suggestion_usage enable row level security;
alter table public.suggestion_day enable row level security;

revoke all on public.suggestion_settings, public.suggestions,
  public.suggestion_usage, public.suggestion_day
  from anon, authenticated, service_role;

-- A backstop only: if a grant were ever added, a person would still reach
-- only their own suggestions.
do $$
begin
  if not exists (
    select from pg_policies
      where schemaname = 'public' and tablename = 'suggestions'
        and policyname = 'suggestions_own_select'
  ) then
    create policy suggestions_own_select on public.suggestions
      for select to authenticated using (user_id = auth.uid());
  end if;
  if not exists (
    select from pg_policies
      where schemaname = 'public' and tablename = 'suggestions'
        and policyname = 'suggestions_own_delete'
  ) then
    create policy suggestions_own_delete on public.suggestions
      for delete to authenticated using (user_id = auth.uid());
  end if;
end $$;

-- A UTC day's row, made by its first suggestion, which cleans up the
-- counters older than 30 days.
create or replace function public.suggestions_new_day(today date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_day date;
begin
  insert into public.suggestion_day (day) values (today)
    on conflict (day) do nothing
    returning day into new_day;
  if new_day is not null then
    delete from public.suggestion_usage where day < today - 30;
    delete from public.suggestion_day where day < today - 30;
  end if;
end;
$$;

-- One suggestion from [uid] on [today] (UTC): 'off' when switched off,
-- 'cap' when everyone's for the day are in, 'used' when this person's are,
-- else 'ok' with the new suggestion's id and time, counted and kept. One
-- transaction, with the day's row locked, so two sends at once can't both
-- pass a cap. The function has trimmed and checked the text.
create or replace function public.send_suggestion(
  uid uuid, today date, body text, lang text
)
returns table (outcome text, suggestion_id uuid, sent_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.suggestion_settings;
  total integer;
  used integer;
  new_id uuid;
  new_at timestamptz;
begin
  perform public.suggestions_new_day(today);

  select * into s from public.suggestion_settings where id = 1;
  if not found or not s.enabled then
    return query select 'off'::text, null::uuid, null::timestamptz;
    return;
  end if;

  select d.count into total from public.suggestion_day d
    where d.day = today for update;
  if total >= s.daily_cap then
    return query select 'cap'::text, null::uuid, null::timestamptz;
    return;
  end if;

  select u.count into used from public.suggestion_usage u
    where u.user_id = uid and u.day = today for update;
  if coalesce(used, 0) >= s.per_person_daily then
    return query select 'used'::text, null::uuid, null::timestamptz;
    return;
  end if;

  insert into public.suggestion_usage as u (user_id, day, count)
    values (uid, today, 1)
    on conflict (user_id, day) do update set count = u.count + 1;
  update public.suggestion_day d set count = d.count + 1 where d.day = today;
  insert into public.suggestions as n (user_id, body, lang)
    values (uid, send_suggestion.body, send_suggestion.lang)
    returning n.id, n.created_at into new_id, new_at;
  return query select 'ok'::text, new_id, new_at;
end;
$$;

-- The person's suggestions with their replies, newest first: at most 200.
create or replace function public.my_suggestions(uid uuid)
returns table (
  suggestion_id uuid, body text, sent_at timestamptz,
  reply text, replied_at timestamptz, seen boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.body, s.created_at, s.reply, s.replied_at,
      s.reply_seen_at is not null
    from public.suggestions s
    where s.user_id = uid
    order by s.created_at desc, s.id desc
    limit 200;
$$;

-- Deletes suggestion [sid] if it's [uid]'s. True when one went; the same
-- false for one that isn't there and one that's someone else's.
create or replace function public.delete_suggestion(uid uuid, sid uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  gone integer;
begin
  delete from public.suggestions s where s.id = sid and s.user_id = uid;
  get diagnostics gone = row_count;
  return gone > 0;
end;
$$;

-- The person's app has shown their replies: how many were new.
create or replace function public.seen_replies(uid uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  seen integer;
begin
  update public.suggestions s set reply_seen_at = now()
    where s.user_id = uid and s.replied_at is not null
      and s.reply_seen_at is null;
  get diagnostics seen = row_count;
  return seen;
end;
$$;

-- One notification email on [today]: true, and counted, while the day's
-- emails are under the cap.
create or replace function public.suggestion_email_slot(today date)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  taken boolean;
begin
  update public.suggestion_day d set emails = d.emails + 1
    where d.day = today
      and d.emails < (select s.email_daily_cap from public.suggestion_settings s where s.id = 1)
    returning true into taken;
  return coalesce(taken, false);
end;
$$;

-- The admin's list: within [want] (every status when null), newest first,
-- older than the cursor ([before_at], [before_id]) when one is given, at
-- most [lim] (1 to 50). The function turns user_id into a short tag and
-- never passes the ID on.
create or replace function public.admin_suggestions_list(
  want text, before_at timestamptz, before_id uuid, lim integer
)
returns table (
  suggestion_id uuid, user_id uuid, sent_at timestamptz, lang text,
  body text, status text, crisis_flag boolean, reply text,
  replied_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.user_id, s.created_at, s.lang, s.body, s.status,
      s.crisis_flag, s.reply, s.replied_at
    from public.suggestions s
    where (want is null or s.status = want)
      and (before_at is null or (s.created_at, s.id) < (before_at, before_id))
    order by s.created_at desc, s.id desc
    limit least(greatest(coalesce(lim, 50), 1), 50);
$$;

-- The admin read suggestion [sid]: 'read' unless it's replied. False when
-- there's no such suggestion.
create or replace function public.admin_mark_read(sid uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.suggestions s set status = 'read'
    where s.id = sid and s.status = 'unread';
  return exists (select from public.suggestions s where s.id = sid);
end;
$$;

-- The admin's reply to [sid], which replaces any earlier one and shows as
-- new in the person's app. Its time, or null when there's no such
-- suggestion. The function has checked the reply's length.
create or replace function public.admin_reply(sid uuid, reply text)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  at timestamptz;
begin
  update public.suggestions s
    set reply = admin_reply.reply, replied_at = now(), status = 'replied',
      reply_seen_at = null
    where s.id = sid
    returning s.replied_at into at;
  return at;
end;
$$;

revoke all on function public.suggestions_new_day(date)
  from public, anon, authenticated, service_role;
revoke all on function public.send_suggestion(uuid, date, text, text)
  from public, anon, authenticated;
revoke all on function public.my_suggestions(uuid) from public, anon, authenticated;
revoke all on function public.delete_suggestion(uuid, uuid) from public, anon, authenticated;
revoke all on function public.seen_replies(uuid) from public, anon, authenticated;
revoke all on function public.suggestion_email_slot(date) from public, anon, authenticated;
revoke all on function public.admin_suggestions_list(text, timestamptz, uuid, integer)
  from public, anon, authenticated;
revoke all on function public.admin_mark_read(uuid) from public, anon, authenticated;
revoke all on function public.admin_reply(uuid, text) from public, anon, authenticated;
grant execute on function public.send_suggestion(uuid, date, text, text) to service_role;
grant execute on function public.my_suggestions(uuid) to service_role;
grant execute on function public.delete_suggestion(uuid, uuid) to service_role;
grant execute on function public.seen_replies(uuid) to service_role;
grant execute on function public.suggestion_email_slot(date) to service_role;
grant execute on function public.admin_suggestions_list(text, timestamptz, uuid, integer)
  to service_role;
grant execute on function public.admin_mark_read(uuid) to service_role;
grant execute on function public.admin_reply(uuid, text) to service_role;
