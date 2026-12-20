-- ============================================================
-- 0001_init.sql  |  Tables, constraints, indexes, triggers, seed data
-- Run FIRST in Supabase SQL Editor (or via `supabase db push`)
-- ============================================================

create extension if not exists pg_trgm;
create extension if not exists citext;

-- ---------- generic updated_at trigger ----------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end $$;

-- ============================================================
-- profiles  (1:1 with auth.users)
-- ============================================================
create table public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  username    citext not null unique check (username ~ '^[a-zA-Z0-9_]{3,30}$'),
  full_name   text not null check (char_length(full_name) between 1 and 80),
  bio         text check (char_length(bio) <= 300),
  avatar_url  text,
  cover_url   text,
  location    text check (char_length(location) <= 80),
  interests   text[] not null default '{}',
  visibility  text not null default 'public' check (visibility in ('public','friends','private')),
  role        text not null default 'user'   check (role in ('user','admin')),
  status      text not null default 'active' check (status in ('active','suspended','banned','deactivated')),
  is_verified boolean not null default false,
  onboarded   boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index profiles_username_trgm  on public.profiles using gin (username gin_trgm_ops);
create index profiles_full_name_trgm on public.profiles using gin (full_name gin_trgm_ops);
create index profiles_status_idx     on public.profiles (status);
create trigger profiles_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();

-- auto-create profile when a user signs up.
-- Registration must pass options.data = { username, full_name }.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, username, full_name)
  values (
    new.id,
    lower(trim(new.raw_user_meta_data->>'username')),
    trim(coalesce(new.raw_user_meta_data->>'full_name', ''))
  );
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ============================================================
-- friendships
-- ============================================================
create table public.friendships (
  id           uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles(id) on delete cascade,
  addressee_id uuid not null references public.profiles(id) on delete cascade,
  status       text not null default 'pending' check (status in ('pending','accepted','rejected')),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  check (requester_id <> addressee_id)
);
-- one row per pair, regardless of direction
create unique index friendships_pair_uniq on public.friendships
  (least(requester_id, addressee_id), greatest(requester_id, addressee_id));
create index friendships_addressee_idx on public.friendships (addressee_id, status);
create index friendships_requester_idx on public.friendships (requester_id, status);
create trigger friendships_updated_at before update on public.friendships
  for each row execute function public.set_updated_at();

-- ============================================================
-- followers
-- ============================================================
create table public.followers (
  id           uuid primary key default gen_random_uuid(),
  follower_id  uuid not null references public.profiles(id) on delete cascade,
  following_id uuid not null references public.profiles(id) on delete cascade,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  unique (follower_id, following_id),
  check (follower_id <> following_id)
);
create index followers_following_idx on public.followers (following_id);
create trigger followers_updated_at before update on public.followers
  for each row execute function public.set_updated_at();

-- ============================================================
-- categories
-- ============================================================
create table public.categories (
  id           uuid primary key default gen_random_uuid(),
  name         text not null unique check (char_length(name) between 1 and 50),
  slug         text not null unique,
  is_sensitive boolean not null default false,
  is_active    boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create trigger categories_updated_at before update on public.categories
  for each row execute function public.set_updated_at();

insert into public.categories (name, slug, is_sensitive) values
  ('Best Friends',     'best-friends',     false),
  ('Close Friends',    'close-friends',    false),
  ('College Friends',  'college-friends',  false),
  ('Classmates',       'classmates',       false),
  ('Work Friends',     'work-friends',     false),
  ('Favourite People', 'favourite-people', false),
  ('Trusted People',   'trusted-people',   false),
  ('Crush',            'crush',            true),
  ('Disliked People',  'disliked-people',  true),
  ('Other',            'other',            false);

-- ============================================================
-- lists
-- ============================================================
create table public.lists (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid not null references public.profiles(id) on delete cascade,
  name           text not null check (char_length(name) between 1 and 80),
  description    text check (char_length(description) <= 500),
  category_id    uuid references public.categories(id) on delete set null,
  cover_url      text,
  visibility     text not null default 'private' check (visibility in ('public','friends','private')),
  allow_comments boolean not null default true,
  allow_ratings  boolean not null default true,
  is_hidden      boolean not null default false,  -- set by admin moderation only
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create index lists_owner_idx      on public.lists (owner_id);
create index lists_category_idx   on public.lists (category_id);
create index lists_public_idx     on public.lists (created_at desc) where visibility = 'public' and not is_hidden;
create index lists_name_trgm      on public.lists using gin (name gin_trgm_ops);
create trigger lists_updated_at before update on public.lists
  for each row execute function public.set_updated_at();

-- ============================================================
-- list_members
--   accepted -> default: owner added the person directly, no approval needed
--   pending  -> only for sensitive categories, until the person accepts
--   declined -> person opted out (row kept so the owner cannot re-add)
-- consent_public -> person agreed to be SHOWN PUBLICLY (sensitive categories only)
-- ============================================================
create table public.list_members (
  id             uuid primary key default gen_random_uuid(),
  list_id        uuid not null references public.lists(id) on delete cascade,
  member_id      uuid not null references public.profiles(id) on delete cascade,
  position       integer not null default 0,
  status         text not null default 'pending' check (status in ('pending','accepted','declined')),
  consent_public boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  unique (list_id, member_id)
);
create index list_members_list_idx   on public.list_members (list_id, position);
create index list_members_member_idx on public.list_members (member_id, status);
create trigger list_members_updated_at before update on public.list_members
  for each row execute function public.set_updated_at();

-- private owner notes (separate table so they can never leak via list_members queries)
create table public.list_member_notes (
  id             uuid primary key default gen_random_uuid(),
  list_member_id uuid not null unique references public.list_members(id) on delete cascade,
  note           text not null check (char_length(note) <= 500),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create trigger list_member_notes_updated_at before update on public.list_member_notes
  for each row execute function public.set_updated_at();

-- ============================================================
-- ratings   (one rating per rater per list entry; default private)
-- ============================================================
create table public.ratings (
  id             uuid primary key default gen_random_uuid(),
  list_member_id uuid not null references public.list_members(id) on delete cascade,
  rater_id       uuid not null references public.profiles(id) on delete cascade,
  stars          smallint not null check (stars between 1 and 5),
  review         text check (char_length(review) <= 1000),
  visibility     text not null default 'private' check (visibility in ('private','public')),
  is_hidden      boolean not null default false,  -- admin moderation only
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  unique (list_member_id, rater_id)
);
create index ratings_member_idx on public.ratings (list_member_id);
create index ratings_rater_idx  on public.ratings (rater_id);
create trigger ratings_updated_at before update on public.ratings
  for each row execute function public.set_updated_at();

-- ============================================================
-- comments / comment_likes
-- ============================================================
create table public.comments (
  id         uuid primary key default gen_random_uuid(),
  list_id    uuid not null references public.lists(id) on delete cascade,
  author_id  uuid not null references public.profiles(id) on delete cascade,
  parent_id  uuid references public.comments(id) on delete cascade,
  body       text not null check (char_length(body) between 1 and 2000),
  is_hidden  boolean not null default false,  -- admin moderation only
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index comments_list_idx   on public.comments (list_id, created_at);
create index comments_parent_idx on public.comments (parent_id);
create index comments_author_idx on public.comments (author_id);
create trigger comments_updated_at before update on public.comments
  for each row execute function public.set_updated_at();

create table public.comment_likes (
  id         uuid primary key default gen_random_uuid(),
  comment_id uuid not null references public.comments(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (comment_id, user_id)
);
create index comment_likes_comment_idx on public.comment_likes (comment_id);
create trigger comment_likes_updated_at before update on public.comment_likes
  for each row execute function public.set_updated_at();

-- ============================================================
-- notifications  (rows are created by triggers/RPC, never by clients)
-- ============================================================
create table public.notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  actor_id   uuid references public.profiles(id) on delete set null,
  type       text not null,
  payload    jsonb not null default '{}'::jsonb,
  is_read    boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index notifications_user_idx on public.notifications (user_id, is_read, created_at desc);
create trigger notifications_updated_at before update on public.notifications
  for each row execute function public.set_updated_at();

-- ============================================================
-- reports
-- ============================================================
create table public.reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  target_type text not null check (target_type in ('profile','list','list_member','comment','rating')),
  target_id   uuid not null,
  reason      text not null check (char_length(reason) between 3 and 100),
  evidence    text check (char_length(evidence) <= 2000),
  status      text not null default 'pending' check (status in ('pending','resolved','rejected')),
  resolved_by uuid references public.profiles(id) on delete set null,
  resolved_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (reporter_id, target_type, target_id)   -- stops report spam on the same target
);
create index reports_status_idx on public.reports (status, created_at desc);
create trigger reports_updated_at before update on public.reports
  for each row execute function public.set_updated_at();

-- ============================================================
-- blocks
-- ============================================================
create table public.blocks (
  id         uuid primary key default gen_random_uuid(),
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index blocks_blocked_idx on public.blocks (blocked_id);
create trigger blocks_updated_at before update on public.blocks
  for each row execute function public.set_updated_at();

-- ============================================================
-- admin_logs  (written only by admin RPC / edge functions)
-- ============================================================
create table public.admin_logs (
  id          uuid primary key default gen_random_uuid(),
  admin_id    uuid references public.profiles(id) on delete set null,
  action      text not null,
  target_type text,
  target_id   uuid,
  details     jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index admin_logs_created_idx on public.admin_logs (created_at desc);
create trigger admin_logs_updated_at before update on public.admin_logs
  for each row execute function public.set_updated_at();

-- ============================================================
-- removal_requests  (dispute / remove unauthorized personal info)
-- ============================================================
create table public.removal_requests (
  id             uuid primary key default gen_random_uuid(),
  requester_id   uuid not null references public.profiles(id) on delete cascade,
  list_member_id uuid references public.list_members(id) on delete set null,
  reason         text not null check (char_length(reason) between 3 and 1000),
  status         text not null default 'pending' check (status in ('pending','resolved','rejected')),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create index removal_requests_status_idx on public.removal_requests (status, created_at desc);
create trigger removal_requests_updated_at before update on public.removal_requests
  for each row execute function public.set_updated_at();

-- ============================================================
-- announcements / platform_settings
-- ============================================================
create table public.announcements (
  id         uuid primary key default gen_random_uuid(),
  title      text not null check (char_length(title) between 1 and 120),
  body       text not null check (char_length(body) <= 2000),
  is_active  boolean not null default true,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger announcements_updated_at before update on public.announcements
  for each row execute function public.set_updated_at();

create table public.platform_settings (
  key        text primary key,
  value      jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger platform_settings_updated_at before update on public.platform_settings
  for each row execute function public.set_updated_at();
