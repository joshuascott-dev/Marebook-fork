-- Marebook · Supabase schema
-- Barns hold everything. Members of a barn share its records; roles limit writes.
-- Stallion listings are readable by everyone so Stallion Search works across barns.
-- Safe to run again. Running it on an older Marebook database upgrades that database in place.

create extension if not exists pgcrypto;

-- Helper functions live in a schema the API does not expose, so they cannot be called from outside.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- Join codes: 10 characters from 32 (no I, O, 0, 1), about a million billion combinations.
create or replace function private.new_join_code() returns text
language plpgsql volatile security definer set search_path = public as $$
declare a constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; b bytea; code text; i int;
begin
  loop
    b := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()); code := '';
    -- bytes 6 and 8 of a UUID carry fixed version bits, so they are skipped
    foreach i in array array[0,1,2,3,4,5,9,10,11,12] loop code := code || substr(a, (get_byte(b, i) % 32) + 1, 1); end loop;
    exit when not exists (select 1 from barns where join_code = code);
  end loop;
  return code;
end $$;

create table if not exists public.barns (
  id uuid primary key default gen_random_uuid(),
  name text not null default 'My barn',
  join_code text unique not null default private.new_join_code(),
  created_by uuid references auth.users(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
alter table public.barns alter column join_code set default private.new_join_code();
update public.barns set join_code = private.new_join_code() where char_length(join_code) < 10;   -- retire the old 6-character codes
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'barns_name_len') then
    alter table public.barns add constraint barns_name_len check (char_length(name) between 1 and 80);
  end if;
end $$;

-- 'Pending' = asked to join with the barn's code; sees nothing until an owner approves.
create table if not exists public.barn_members (
  barn_id uuid not null references public.barns(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'Pending',
  requested_role text,
  display_name text,
  email text,
  created_at timestamptz not null default now(),
  primary key (barn_id, user_id)
);
alter table public.barn_members add column if not exists requested_role text;
alter table public.barn_members alter column role set default 'Pending';
alter table public.barn_members drop constraint if exists barn_members_role_check;
alter table public.barn_members add constraint barn_members_role_check check (role in ('Owner','Barn manager','Staff','Vet','Trainer','Viewer','Pending'));
alter table public.barn_members drop constraint if exists barn_members_requested_role_check;
alter table public.barn_members add constraint barn_members_requested_role_check check (requested_role is null or requested_role in ('Staff','Vet','Trainer'));
create index if not exists barn_members_user on public.barn_members(user_id);

-- Wrong join codes are counted per person so codes cannot be guessed by trial.
create table if not exists private.join_attempts (user_id uuid not null, at timestamptz not null default now());
create index if not exists join_attempts_user on private.join_attempts(user_id, at desc);

-- Every record in the app (mares, foals, stallions, tasks, costs, settings…) is one row.
create table if not exists public.docs (
  barn_id uuid not null references public.barns(id) on delete cascade,
  coll text not null,
  id text not null,
  data jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid(),
  primary key (barn_id, coll, id)
);
create index if not exists docs_coll on public.docs(coll);
alter table public.docs replica identity full;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'docs_bounds') then
    alter table public.docs add constraint docs_bounds check (char_length(coll) between 1 and 40 and char_length(id) between 1 and 120 and octet_length(data::text) < 400000);
  end if;
end $$;

-- Public sign-ups and Contact us messages.
create table if not exists public.signups (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('member','inquiry')),
  data jsonb not null,
  created_at timestamptz not null default now(),
  src text
);
alter table public.signups add column if not exists src text;

create table if not exists public.site_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

-- ---------- helpers (private schema) ----------
create or replace function private.is_member(b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from barn_members where barn_id = b and user_id = auth.uid() and role <> 'Pending');
$$;
create or replace function private.can_write(b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from barn_members where barn_id = b and user_id = auth.uid() and role not in ('Viewer','Pending'));
$$;
create or replace function private.is_owner(b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from barn_members where barn_id = b and user_id = auth.uid() and role = 'Owner');
$$;
create or replace function private.member_role(b uuid) returns text
language sql stable security definer set search_path = public as $$
  select role from barn_members where barn_id = b and user_id = auth.uid();
$$;
create or replace function private.is_site_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from site_admins where user_id = auth.uid());
$$;
-- A stored file's barn is the first folder of its path. Anything that is not a barn id maps to nothing.
create or replace function private.barn_of(obj text) returns uuid
language sql immutable as $$
  select case when split_part(obj, '/', 1) ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then split_part(obj, '/', 1)::uuid end;
$$;
-- A file is public only while a listed stallion's record points at it (his photos, video, pedigree).
create or replace function private.is_listed_stud_media(obj text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from docs d where d.coll = 'studs' and coalesce(d.data->>'unlisted', 'false') <> 'true'
    and d.barn_id = private.barn_of(obj) and position('"' || obj || '"' in d.data::text) > 0);
$$;

-- ---------- barn actions (the app calls these) ----------
-- Create a barn and make the caller its owner.
create or replace function public.create_barn(barn_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare b uuid; u auth.users%rowtype;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if (select count(*) from barn_members where user_id = auth.uid() and role = 'Owner') >= 10 then raise exception 'You already own 10 barns'; end if;
  select * into u from auth.users where id = auth.uid();
  insert into barns(name, created_by) values (left(coalesce(nullif(trim(barn_name), ''), 'My barn'), 80), auth.uid()) returning id into b;
  insert into barn_members(barn_id, user_id, role, display_name, email)
    values (b, auth.uid(), 'Owner', coalesce(u.raw_user_meta_data->>'contact', split_part(u.email, '@', 1)), u.email);
  return b;
end $$;

-- Ask to join a barn with its code. The request waits as 'Pending' until an owner approves it.
-- Returns the barn id, or null when no barn has that code. Five wrong codes in an hour locks further tries.
drop function if exists public.join_barn(text);
create or replace function public.join_barn(code text, as_role text default 'Staff') returns uuid
language plpgsql security definer set search_path = public as $$
declare b uuid; u auth.users%rowtype;
  r text := case when as_role in ('Staff','Vet','Trainer') then as_role else 'Staff' end;
  c text := upper(regexp_replace(coalesce(code, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  delete from private.join_attempts where at < now() - interval '1 day';
  if (select count(*) from private.join_attempts where user_id = auth.uid() and at > now() - interval '1 hour') >= 5 then
    raise exception 'Too many tries. Wait an hour and try again.';
  end if;
  select id into b from barns where join_code = c;
  if b is null then insert into private.join_attempts(user_id) values (auth.uid()); return null; end if;
  select * into u from auth.users where id = auth.uid();
  insert into barn_members(barn_id, user_id, role, requested_role, display_name, email)
    values (b, auth.uid(), 'Pending', r, coalesce(u.raw_user_meta_data->>'contact', split_part(u.email, '@', 1)), u.email)
    on conflict (barn_id, user_id) do nothing;
  return b;
end $$;

-- Owners approve requests and set roles (Viewer = read only).
create or replace function public.set_member_role(b uuid, member uuid, new_role text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not private.is_owner(b) then raise exception 'Only the barn owner can change roles'; end if;
  if new_role is null or new_role not in ('Owner','Barn manager','Staff','Vet','Trainer','Viewer') then raise exception 'Unknown role'; end if;
  if member = auth.uid() and new_role <> 'Owner' and (select count(*) from barn_members where barn_id = b and role = 'Owner') < 2 then
    raise exception 'A barn needs at least one owner';
  end if;
  update barn_members set role = new_role, requested_role = null where barn_id = b and user_id = member;
end $$;

-- Owners can retire the barn's code and get a new one.
create or replace function public.reset_join_code(b uuid) returns text
language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if not private.is_owner(b) then raise exception 'Only the barn owner can reset the code'; end if;
  c := private.new_join_code();
  update barns set join_code = c where id = b;
  return c;
end $$;

-- The caller's barns, including requests still waiting. The join code is shown to members only.
create or replace function public.my_barns() returns table (barn_id uuid, role text, requested_role text, name text, join_code text)
language sql stable security definer set search_path = public as $$
  select m.barn_id, m.role, m.requested_role, b.name, case when m.role <> 'Pending' then b.join_code end
  from barn_members m join barns b on b.id = m.barn_id where m.user_id = auth.uid() order by m.created_at;
$$;

-- ---------- row level security ----------
alter table public.barns enable row level security;
alter table public.barn_members enable row level security;
alter table public.docs enable row level security;
alter table public.signups enable row level security;
alter table public.site_admins enable row level security;
alter table private.join_attempts enable row level security;   -- no policies: reachable only through join_barn

drop policy if exists "members read barn" on public.barns;
create policy "members read barn" on public.barns for select to authenticated using (private.is_member(id));
drop policy if exists "owners rename barn" on public.barns;
create policy "owners rename barn" on public.barns for update to authenticated using (private.is_owner(id)) with check (private.is_owner(id));

drop policy if exists "members read members" on public.barn_members;
create policy "members read members" on public.barn_members for select to authenticated using (private.is_member(barn_id) or user_id = auth.uid());
drop policy if exists "owners remove members" on public.barn_members;
create policy "owners remove members" on public.barn_members for delete to authenticated using (private.is_owner(barn_id) or user_id = auth.uid());

drop policy if exists "members read docs" on public.docs;
-- Vets see the barn's records but not its money.
create policy "members read docs" on public.docs for select to authenticated using (private.is_member(barn_id) and not (coll in ('expenses','recurring') and private.member_role(barn_id) = 'Vet'));
drop policy if exists "anyone reads stallion listings" on public.docs;
create policy "anyone reads stallion listings" on public.docs for select to anon, authenticated using (coll = 'studs' and coalesce(data->>'unlisted', 'false') <> 'true');
drop policy if exists "writers insert docs" on public.docs;
create policy "writers insert docs" on public.docs for insert to authenticated with check (private.can_write(barn_id));
drop policy if exists "writers update docs" on public.docs;
create policy "writers update docs" on public.docs for update to authenticated using (private.can_write(barn_id)) with check (private.can_write(barn_id));
drop policy if exists "writers delete docs" on public.docs;
create policy "writers delete docs" on public.docs for delete to authenticated using (private.can_write(barn_id));

drop policy if exists "anyone signs up" on public.signups;
create policy "anyone signs up" on public.signups for insert to anon, authenticated with check (true);
drop policy if exists "admins read signups" on public.signups;
create policy "admins read signups" on public.signups for select to authenticated using (private.is_site_admin());

drop policy if exists "admins see admins" on public.site_admins;
create policy "admins see admins" on public.site_admins for select to authenticated using (user_id = auth.uid());

-- Sign-up and Contact us forms are open to the public, so they are size-capped and rate-limited:
-- 5 an hour from one address, 300 an hour in total. The address is kept only as a hash.
create or replace function private.signups_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare h json := nullif(current_setting('request.headers', true), '')::json;
  ip text := coalesce(nullif(trim(split_part(coalesce(h->>'x-forwarded-for', ''), ',', 1)), ''), 'unknown');
begin
  new.id := gen_random_uuid(); new.created_at := now(); new.src := md5('marebook:' || ip);
  if octet_length(new.data::text) > 8000 then raise exception 'That message is too long'; end if;
  if (select count(*) from signups where src = new.src and created_at > now() - interval '1 hour') >= 5 then raise exception 'Too many messages. Try again in an hour.'; end if;
  if (select count(*) from signups where created_at > now() - interval '1 hour') >= 300 then raise exception 'Busy right now. Try again later.'; end if;
  return new;
end $$;
drop trigger if exists signups_guard_trg on public.signups;
create trigger signups_guard_trg before insert on public.signups for each row execute function private.signups_guard();
create index if not exists signups_recent on public.signups(created_at desc);

-- ---------- audit trail ----------
-- Every insert, change and delete on docs is recorded by the database: who, when, and which fields changed.
-- Nobody can write or edit these rows from the app; members of the barn can read them.
create table if not exists public.docs_audit (
  id bigint generated always as identity primary key,
  barn_id uuid not null references public.barns(id) on delete cascade,
  coll text not null,
  doc_id text not null,
  mare_id text,
  action text not null check (action in ('insert','update','delete')),
  label text,
  changes jsonb,
  changed_by uuid default auth.uid(),
  at timestamptz not null default now()
);
create index if not exists docs_audit_barn_at on public.docs_audit(barn_id, at desc);
create index if not exists docs_audit_mare on public.docs_audit(barn_id, mare_id, at desc);
alter table public.docs_audit enable row level security;
drop policy if exists "members read audit" on public.docs_audit;
create policy "members read audit" on public.docs_audit for select to authenticated using (private.is_member(barn_id) and not (coll in ('expenses','recurring') and private.member_role(barn_id) = 'Vet'));

create or replace function private.audit_docs() returns trigger
language plpgsql security definer set search_path = public as $$
declare ch jsonb := '{}'::jsonb; k text; src jsonb := coalesce(new.data, old.data);
begin
  if tg_op = 'UPDATE' then
    for k in select jsonb_object_keys(coalesce(old.data, '{}'::jsonb) || coalesce(new.data, '{}'::jsonb)) loop
      if (old.data -> k) is distinct from (new.data -> k) and k not in ('updatedAt') then
        ch := ch || jsonb_build_object(k, jsonb_build_array(old.data -> k, new.data -> k));
      end if;
    end loop;
    if ch = '{}'::jsonb then return new; end if;
  end if;
  if coalesce(new.coll, old.coll) = 'settings' then return coalesce(new, old); end if;
  insert into docs_audit(barn_id, coll, doc_id, mare_id, action, label, changes, changed_by)
  values (coalesce(new.barn_id, old.barn_id), coalesce(new.coll, old.coll), coalesce(new.id, old.id),
    case when coalesce(new.coll, old.coll) = 'mares' then coalesce(new.id, old.id) else src ->> 'mareId' end,
    lower(tg_op), left(coalesce(src ->> 'name', src ->> 'title'), 200),
    case when tg_op = 'UPDATE' then ch else null end, auth.uid());
  return coalesce(new, old);
end $$;
drop trigger if exists docs_audit_trg on public.docs;
create trigger docs_audit_trg after insert or update or delete on public.docs for each row execute function private.audit_docs();

-- ---------- photo, video and document storage ----------
-- The bucket is private. Members read their own barn's files through short-lived signed links;
-- the public can read only what a listed stallion's record points at.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('media', 'media', false, 20971520, array['image/jpeg','image/png','image/webp','image/gif','image/heic','image/heif','video/mp4','video/webm','video/quicktime','application/pdf','text/csv'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "barn members read media" on storage.objects;
create policy "barn members read media" on storage.objects for select to authenticated
  using (bucket_id = 'media' and private.is_member(private.barn_of(name)));
drop policy if exists "anyone reads listed stallion media" on storage.objects;
create policy "anyone reads listed stallion media" on storage.objects for select to anon, authenticated
  using (bucket_id = 'media' and private.is_listed_stud_media(name));
drop policy if exists "barn members upload media" on storage.objects;
create policy "barn members upload media" on storage.objects for insert to authenticated
  with check (bucket_id = 'media' and private.can_write(private.barn_of(name)));
drop policy if exists "barn members delete media" on storage.objects;
create policy "barn members delete media" on storage.objects for delete to authenticated
  using (bucket_id = 'media' and private.can_write(private.barn_of(name)));

-- ---------- retire the old public helpers (nothing depends on them now) ----------
drop function if exists public.is_member(uuid);
drop function if exists public.can_write(uuid);
drop function if exists public.is_owner(uuid);
drop function if exists public.member_role(uuid);
drop function if exists public.is_site_admin();
drop function if exists public.audit_docs();

-- ---------- API access ----------
-- Grant only what the app uses; row-level security still decides which rows each person sees.
revoke all on public.barns, public.barn_members, public.docs, public.docs_audit, public.signups, public.site_admins from public, anon, authenticated;
revoke all on private.join_attempts from public, anon, authenticated;
grant select on public.barns to authenticated;
grant update (name) on public.barns to authenticated;   -- join codes change only through reset_join_code
grant select, delete on public.barn_members to authenticated;
grant select, insert, update, delete on public.docs to authenticated;
grant select on public.docs to anon;                    -- public stallion listings only (policy)
grant select on public.docs_audit to authenticated;
grant insert (kind, data) on public.signups to anon, authenticated;  -- join + contact forms
grant select (kind, data, created_at) on public.signups to authenticated;  -- site admins only (policy)

-- Functions: nothing is callable unless listed here.
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on all functions in schema public from public, anon;
grant execute on function private.is_member(uuid), private.can_write(uuid), private.is_owner(uuid), private.member_role(uuid), private.is_site_admin(), private.barn_of(text), private.is_listed_stud_media(text) to authenticated;
grant execute on function private.barn_of(text), private.is_listed_stud_media(text) to anon;
revoke execute on function public.create_barn(text), public.join_barn(text, text), public.set_member_role(uuid, uuid, text), public.reset_join_code(uuid), public.my_barns() from public, anon;
grant execute on function public.create_barn(text), public.join_barn(text, text), public.set_member_role(uuid, uuid, text), public.reset_join_code(uuid), public.my_barns() to authenticated;

-- ---------- realtime ----------
do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; end $$;
