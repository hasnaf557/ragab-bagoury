-- =============================================================
--  برنامج رجب الباجوري للاستيراد والتصدير
--  إعداد قاعدة البيانات على Supabase
--  الطريقة: افتح مشروعك في Supabase، بعدين SQL Editor، بعدين New query
--           الصق الملف ده كله واضغط Run
--  الملف آمن لو شغلته أكتر من مرة.
-- =============================================================

create extension if not exists pgcrypto;

-- 1) الأصناف
create table if not exists public.items (
  id          text primary key,
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name        text not null default '',
  unit        text not null default '',
  cost        numeric not null default 0,
  price       numeric not null default 0,
  opening     numeric not null default 0,
  min_qty     numeric not null default 0,
  img         text,
  deleted     boolean not null default false,
  updated_at  timestamptz not null default now()
);

-- 2) العملاء والموردين
create table if not exists public.parties (
  id          text primary key,
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind        text not null default 'customer' check (kind in ('customer','supplier')),
  name        text not null default '',
  phone       text not null default '',
  opening     numeric not null default 0,
  deleted     boolean not null default false,
  updated_at  timestamptz not null default now()
);

-- 3) الفواتير
create table if not exists public.invoices (
  id            text primary key,
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  no            text not null default '',
  type          text not null default 'sale' check (type in ('sale','purchase','saleReturn','purchaseReturn')),
  party_id      text,
  party_name    text not null default '',
  party_phone   text not null default '',
  date          text not null default '',
  lines         jsonb not null default '[]'::jsonb,
  total         numeric not null default 0,
  paid          numeric not null default 0,
  created_at_ms bigint not null default 0,
  deleted       boolean not null default false,
  updated_at    timestamptz not null default now()
);

-- 4) المقبوضات والمسددات
create table if not exists public.payments (
  id            text primary key,
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind          text not null default 'receipt' check (kind in ('receipt','payment')),
  party_id      text,
  party_type    text not null default 'customer',
  amount        numeric not null default 0,
  date          text not null default '',
  note          text not null default '',
  created_at_ms bigint not null default 0,
  deleted       boolean not null default false,
  updated_at    timestamptz not null default now()
);

-- 5) روابط مشاركة الفواتير (تتفتح من غير حساب)
create table if not exists public.shares (
  token       text primary key default replace(gen_random_uuid()::text,'-',''),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  payload     jsonb not null,
  created_at  timestamptz not null default now()
);

-- 6) فهارس للسرعة
create index if not exists items_user_idx    on public.items(user_id);
create index if not exists parties_user_idx  on public.parties(user_id);
create index if not exists invoices_user_idx on public.invoices(user_id);
create index if not exists payments_user_idx on public.payments(user_id);
create index if not exists shares_user_idx   on public.shares(user_id);

-- 7) تحديث وقت التعديل تلقائياً
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $fn$
begin
  new.updated_at = now();
  return new;
end $fn$;

do $do$
declare t text;
begin
  foreach t in array array['items','parties','invoices','payments'] loop
    execute format('drop trigger if exists trg_touch_%1$s on public.%1$s', t);
    execute format('create trigger trg_touch_%1$s before update on public.%1$s for each row execute function public.touch_updated_at()', t);
  end loop;
end $do$;

-- 8) الصلاحيات: كل حساب يشوف بياناته هو بس
alter table public.items    enable row level security;
alter table public.parties  enable row level security;
alter table public.invoices enable row level security;
alter table public.payments enable row level security;
alter table public.shares   enable row level security;

drop policy if exists items_own on public.items;
create policy items_own on public.items for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists parties_own on public.parties;
create policy parties_own on public.parties for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists invoices_own on public.invoices;
create policy invoices_own on public.invoices for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists payments_own on public.payments;
create policy payments_own on public.payments for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists shares_own on public.shares;
create policy shares_own on public.shares for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

grant select, insert, update, delete on public.items, public.parties, public.invoices, public.payments, public.shares to authenticated;

-- 9) دوال المشاركة
create or replace function public.create_share(p_payload jsonb)
returns text language plpgsql security definer set search_path = public as $fn2$
declare t text;
begin
  if auth.uid() is null then
    raise exception 'لازم تسجل دخول الأول';
  end if;
  insert into public.shares(user_id, payload) values (auth.uid(), p_payload) returning token into t;
  return t;
end $fn2$;

create or replace function public.get_share(p_token text)
returns jsonb language sql security definer set search_path = public stable as $fn3$
  select payload from public.shares where token = p_token;
$fn3$;

revoke all on function public.create_share(jsonb) from anon;
grant execute on function public.create_share(jsonb) to authenticated;
grant execute on function public.get_share(text) to anon, authenticated;

-- خلاص. ارجع للبرنامج والصق Project URL و API Key.
