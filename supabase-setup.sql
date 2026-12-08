-- ============================================================
-- מעקב לידים – משכנתק | הקמת מסד נתונים ב-Supabase
-- להדביק את כל הקובץ ב: SQL Editor -> New query -> Run
-- ============================================================

-- 1. רשימת המורשים (רק מיילים שכאן יכולים לראות ולעדכן לידים)
create table if not exists public.members (
  email text primary key,
  added_at timestamptz default now()
);

create or replace function public.is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.members
                 where lower(email) = lower(auth.jwt() ->> 'email'));
$$;

-- 2. פרופילים (שם להצגה)
create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text
);

-- 3. לידים
create table if not exists public.leads (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  phone text, amount text, source text,
  status text default 'new',
  due text, next text, notes text,
  created_at bigint, updated_at bigint,
  updated_by uuid
);

-- 4. יומן עדכונים (ממנו יוצאות ההתראות בפעמון)
create table if not exists public.updates (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid, lead_name text, text text,
  author uuid, at bigint
);
create index if not exists updates_at on public.updates (at desc);
create index if not exists updates_lead on public.updates (lead_id);

-- 5. מתי כל משתמש ראה עדכונים לאחרונה (לנקודה האדומה)
create table if not exists public.seen (
  user_id uuid primary key references auth.users on delete cascade,
  t bigint
);

-- 6. הרשאות (RLS)
alter table public.members  enable row level security;
alter table public.profiles enable row level security;
alter table public.leads    enable row level security;
alter table public.updates  enable row level security;
alter table public.seen     enable row level security;

drop policy if exists m_read on public.members;
create policy m_read on public.members for select to authenticated using (public.is_member());
drop policy if exists m_ins on public.members;
create policy m_ins on public.members for insert to authenticated with check (public.is_member());
drop policy if exists m_del on public.members;
create policy m_del on public.members for delete to authenticated using (public.is_member());

-- המשתמש הראשון שנכנס הופך אוטומטית למורשה (זה אתה)
create or replace function public.claim_first() returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.members) and auth.jwt() ->> 'email' is not null then
    insert into public.members(email) values (lower(auth.jwt() ->> 'email'));
  end if;
  return public.is_member();
end $$;

drop policy if exists p_read on public.profiles;
create policy p_read  on public.profiles for select to authenticated using (public.is_member());
drop policy if exists p_write on public.profiles;
create policy p_write on public.profiles for all to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists l_all on public.leads;
create policy l_all on public.leads for all to authenticated using (public.is_member()) with check (public.is_member());

drop policy if exists u_read on public.updates;
create policy u_read on public.updates for select to authenticated using (public.is_member());
drop policy if exists u_ins on public.updates;
create policy u_ins  on public.updates for insert to authenticated with check (public.is_member() and author = auth.uid());

drop policy if exists s_own on public.seen;
create policy s_own on public.seen for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- 7. עדכונים בזמן אמת
do $$ begin
  begin alter publication supabase_realtime add table public.leads;   exception when others then null; end;
  begin alter publication supabase_realtime add table public.updates; exception when others then null; end;
end $$;

-- 8. הרשאות גישה דרך ה-API
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant execute on function public.is_member() to authenticated;
grant execute on function public.claim_first() to authenticated;
