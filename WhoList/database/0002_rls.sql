-- ============================================================
-- 0002_rls.sql  |  Helper functions, Row Level Security, grants
-- Run SECOND, after 0001_init.sql
-- ============================================================

-- ------------------------------------------------------------
-- Helper functions (SECURITY DEFINER so they can read tables
-- without recursing into RLS). All pin search_path.
-- ------------------------------------------------------------
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles
    where id = auth.uid() and role = 'admin' and status = 'active'
  );
$$;

create or replace function public.is_active_user()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and status = 'active');
$$;

create or replace function public.is_blocked_between(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from blocks
    where (blocker_id = a and blocked_id = b) or (blocker_id = b and blocked_id = a)
  );
$$;

create or replace function public.are_friends(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from friendships
    where status = 'accepted'
      and ((requester_id = a and addressee_id = b) or (requester_id = b and addressee_id = a))
  );
$$;

-- Can the current user see this person's friends / followers / following?
create or replace function public.can_view_social(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_user = auth.uid()
      or exists (
        select 1 from profiles p
        where p.id = p_user and p.status = 'active'
          and not public.is_blocked_between(p.id, auth.uid())
          and (p.visibility = 'public'
               or (p.visibility = 'friends' and public.are_friends(p.id, auth.uid())))
      );
$$;

create or replace function public.is_list_owner(p_list uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from lists where id = p_list and owner_id = auth.uid());
$$;

create or replace function public.list_is_sensitive(p_list uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((
    select c.is_sensitive from lists l join categories c on c.id = l.category_id
    where l.id = p_list
  ), false);
$$;

-- A person who was added to a list may always see that list's row (informed consent).
create or replace function public.is_invited_or_member(p_list uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from list_members
    where list_id = p_list and member_id = auth.uid() and status in ('pending','accepted')
  );
$$;

create or replace function public.can_view_list(p_list uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from lists l join profiles p on p.id = l.owner_id
    where l.id = p_list and (
      l.owner_id = auth.uid()
      or public.is_admin()
      or (
        not l.is_hidden
        and p.status = 'active'
        and not public.is_blocked_between(l.owner_id, auth.uid())
        and (l.visibility = 'public'
             or (l.visibility = 'friends' and public.are_friends(l.owner_id, auth.uid())))
      )
    )
  );
$$;

-- Registration page calls this before sign-up (anon allowed; usernames are public anyway).
create or replace function public.is_username_available(p_username text)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from profiles where username = lower(trim(p_username))::citext);
$$;
grant execute on function public.is_username_available(text) to anon, authenticated;

-- ------------------------------------------------------------
-- Trigger: protect consent fields on list_members
--   owner  -> may only reorder (position)
--   member -> may only change status / consent_public
-- (auth.uid() is null for SQL editor / service role: bypass)
-- ------------------------------------------------------------
create or replace function public.guard_list_member_update()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_owner uuid;
begin
  if auth.uid() is null then return new; end if;

  if new.list_id <> old.list_id or new.member_id <> old.member_id then
    raise exception 'list_id and member_id cannot be changed';
  end if;

  select owner_id into v_owner from lists where id = old.list_id;

  if auth.uid() = v_owner then
    if new.status is distinct from old.status
       or new.consent_public is distinct from old.consent_public then
      raise exception 'List owners cannot change a member''s consent or status';
    end if;
  elsif auth.uid() = old.member_id then
    if new.position is distinct from old.position then
      raise exception 'Members cannot reorder a list';
    end if;
  else
    raise exception 'Not allowed';
  end if;
  return new;
end $$;

create trigger list_members_guard before update on public.list_members
  for each row execute function public.guard_list_member_update();

-- ------------------------------------------------------------
-- Trigger: blocking removes friendship and follows both ways
-- ------------------------------------------------------------
create or replace function public.on_block_created()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  delete from friendships
   where (requester_id = new.blocker_id and addressee_id = new.blocked_id)
      or (requester_id = new.blocked_id and addressee_id = new.blocker_id);
  delete from followers
   where (follower_id = new.blocker_id and following_id = new.blocked_id)
      or (follower_id = new.blocked_id and following_id = new.blocker_id);
  return new;
end $$;

create trigger blocks_cleanup after insert on public.blocks
  for each row execute function public.on_block_created();

-- ============================================================
-- Enable RLS on every table
-- ============================================================
alter table public.profiles          enable row level security;
alter table public.friendships       enable row level security;
alter table public.followers         enable row level security;
alter table public.categories        enable row level security;
alter table public.lists             enable row level security;
alter table public.list_members      enable row level security;
alter table public.list_member_notes enable row level security;
alter table public.ratings           enable row level security;
alter table public.comments          enable row level security;
alter table public.comment_likes     enable row level security;
alter table public.notifications     enable row level security;
alter table public.reports           enable row level security;
alter table public.blocks            enable row level security;
alter table public.admin_logs        enable row level security;
alter table public.removal_requests  enable row level security;
alter table public.announcements     enable row level security;
alter table public.platform_settings enable row level security;

-- ============================================================
-- profiles
-- (any logged-in user can see another active, non-blocked profile card;
--  `visibility` controls friends/followers lists, lists have their own visibility)
-- ============================================================
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin()
         or (status = 'active' and not public.is_blocked_between(id, auth.uid())));

create policy profiles_update_own on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- ============================================================
-- categories
-- ============================================================
create policy categories_select on public.categories for select to anon, authenticated
  using (is_active);

-- ============================================================
-- friendships
-- ============================================================
create policy friendships_select on public.friendships for select to authenticated
  using (
    requester_id = auth.uid() or addressee_id = auth.uid() or public.is_admin()
    or (status = 'accepted'
        and (public.can_view_social(requester_id) or public.can_view_social(addressee_id)))
  );

create policy friendships_insert on public.friendships for insert to authenticated
  with check (
    requester_id = auth.uid() and status = 'pending' and public.is_active_user()
    and not public.is_blocked_between(addressee_id, auth.uid())
    and exists (select 1 from profiles p where p.id = addressee_id and p.status = 'active')
  );

-- only the person who RECEIVED the request can accept/reject
create policy friendships_update on public.friendships for update to authenticated
  using (addressee_id = auth.uid() and status = 'pending')
  with check (addressee_id = auth.uid() and status in ('accepted','rejected'));

create policy friendships_delete on public.friendships for delete to authenticated
  using (requester_id = auth.uid() or addressee_id = auth.uid());

-- ============================================================
-- followers
-- ============================================================
create policy followers_select on public.followers for select to authenticated
  using (
    follower_id = auth.uid() or following_id = auth.uid() or public.is_admin()
    or public.can_view_social(following_id) or public.can_view_social(follower_id)
  );

create policy followers_insert on public.followers for insert to authenticated
  with check (
    follower_id = auth.uid() and public.is_active_user()
    and not public.is_blocked_between(following_id, auth.uid())
    and exists (select 1 from profiles p where p.id = following_id and p.status = 'active')
  );

create policy followers_delete on public.followers for delete to authenticated
  using (follower_id = auth.uid());

-- ============================================================
-- lists
-- ============================================================
create policy lists_select on public.lists for select to authenticated
  using (public.can_view_list(id) or public.is_invited_or_member(id));

create policy lists_insert on public.lists for insert to authenticated
  with check (
    owner_id = auth.uid() and public.is_active_user()
    and is_hidden = false
    and (category_id is null
         or exists (select 1 from categories c where c.id = category_id and c.is_active))
  );

create policy lists_update on public.lists for update to authenticated
  using (owner_id = auth.uid())
  with check (
    owner_id = auth.uid()
    and (category_id is null
         or exists (select 1 from categories c where c.id = category_id and c.is_active))
  );

create policy lists_delete on public.lists for delete to authenticated
  using (owner_id = auth.uid());

-- ============================================================
-- list_members
-- Public visibility requires: list viewable + status accepted
-- + (consent_public OR the list is not in a sensitive category)
-- ============================================================
create policy list_members_select on public.list_members for select to authenticated
  using (
    member_id = auth.uid()
    or public.is_list_owner(list_id)
    or public.is_admin()
    or (status = 'accepted'
        and public.can_view_list(list_id)
        and (consent_public or not public.list_is_sensitive(list_id))
        and not public.is_blocked_between(member_id, auth.uid()))
  );

-- owner can add anyone directly (no approval needed), never themselves.
-- Only sensitive categories (Crush, Disliked People) start as 'pending'.
create policy list_members_insert on public.list_members for insert to authenticated
  with check (
    public.is_active_user()
    and public.is_list_owner(list_id)
    and status = (case when public.list_is_sensitive(list_id) then 'pending' else 'accepted' end)
    and consent_public = false
    and member_id <> auth.uid()
    and not public.is_blocked_between(member_id, auth.uid())
    and exists (select 1 from profiles p where p.id = member_id and p.status = 'active')
  );

-- owner (reorder) or the member (respond). Column rules enforced by guard trigger.
create policy list_members_update on public.list_members for update to authenticated
  using (member_id = auth.uid() or public.is_list_owner(list_id))
  with check (member_id = auth.uid() or public.is_list_owner(list_id));

-- owner can remove a member. A member who wants out sets status = 'declined'
-- (row stays hidden, so the owner cannot keep re-adding them).
create policy list_members_delete on public.list_members for delete to authenticated
  using (
    public.is_list_owner(list_id) and status in ('pending','accepted')
  );

-- ============================================================
-- list_member_notes  (owner only)
-- ============================================================
create policy notes_all_owner on public.list_member_notes for all to authenticated
  using (exists (
    select 1 from list_members lm join lists l on l.id = lm.list_id
    where lm.id = list_member_id and l.owner_id = auth.uid()))
  with check (exists (
    select 1 from list_members lm join lists l on l.id = lm.list_id
    where lm.id = list_member_id and l.owner_id = auth.uid()));

-- ============================================================
-- ratings
-- private -> only the rater. public -> anyone who can see the list entry.
-- ============================================================
create policy ratings_select on public.ratings for select to authenticated
  using (
    rater_id = auth.uid()
    or public.is_admin()
    or (visibility = 'public' and not is_hidden
        and not public.is_blocked_between(rater_id, auth.uid())
        and exists (select 1 from list_members lm where lm.id = ratings.list_member_id))
  );

create policy ratings_insert on public.ratings for insert to authenticated
  with check (
    rater_id = auth.uid() and public.is_active_user() and is_hidden = false
    and exists (
      select 1 from list_members lm join lists l on l.id = lm.list_id
      where lm.id = ratings.list_member_id
        and lm.status = 'accepted'
        and lm.member_id <> auth.uid()      -- no self-rating
        and l.allow_ratings
        and public.can_view_list(l.id))
  );

create policy ratings_update on public.ratings for update to authenticated
  using (rater_id = auth.uid()) with check (rater_id = auth.uid());

create policy ratings_delete on public.ratings for delete to authenticated
  using (rater_id = auth.uid());

-- ============================================================
-- comments
-- ============================================================
create policy comments_select on public.comments for select to authenticated
  using (
    public.is_admin()
    or (public.can_view_list(list_id)
        and not public.is_blocked_between(author_id, auth.uid())
        and (not is_hidden or author_id = auth.uid()))
  );

create policy comments_insert on public.comments for insert to authenticated
  with check (
    author_id = auth.uid() and public.is_active_user() and is_hidden = false
    and public.can_view_list(list_id)
    and exists (select 1 from lists l where l.id = comments.list_id and l.allow_comments)
    and (parent_id is null
         or exists (select 1 from comments pc
                    where pc.id = comments.parent_id and pc.list_id = comments.list_id))
  );

create policy comments_update on public.comments for update to authenticated
  using (author_id = auth.uid()) with check (author_id = auth.uid());

-- author or the list owner can delete
create policy comments_delete on public.comments for delete to authenticated
  using (author_id = auth.uid() or public.is_list_owner(list_id));

-- ============================================================
-- comment_likes
-- ============================================================
create policy comment_likes_select on public.comment_likes for select to authenticated
  using (exists (select 1 from comments c where c.id = comment_likes.comment_id));

create policy comment_likes_insert on public.comment_likes for insert to authenticated
  with check (
    user_id = auth.uid() and public.is_active_user()
    and exists (select 1 from comments c where c.id = comment_likes.comment_id)
  );

create policy comment_likes_delete on public.comment_likes for delete to authenticated
  using (user_id = auth.uid());

-- ============================================================
-- notifications  (read/mark-read/delete own; inserts come from triggers/RPC)
-- ============================================================
create policy notifications_select on public.notifications for select to authenticated
  using (user_id = auth.uid());
create policy notifications_update on public.notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy notifications_delete on public.notifications for delete to authenticated
  using (user_id = auth.uid());

-- ============================================================
-- reports  (users file + see their own; admins read all; admin updates go via RPC)
-- ============================================================
create policy reports_select on public.reports for select to authenticated
  using (reporter_id = auth.uid() or public.is_admin());
create policy reports_insert on public.reports for insert to authenticated
  with check (reporter_id = auth.uid() and public.is_active_user() and status = 'pending');

-- ============================================================
-- blocks  (only the blocker can see them; the blocked user is never told)
-- ============================================================
create policy blocks_select on public.blocks for select to authenticated
  using (blocker_id = auth.uid());
create policy blocks_insert on public.blocks for insert to authenticated
  with check (blocker_id = auth.uid());
create policy blocks_delete on public.blocks for delete to authenticated
  using (blocker_id = auth.uid());

-- ============================================================
-- admin_logs  (read-only for admins; inserted by admin RPC only)
-- ============================================================
create policy admin_logs_select on public.admin_logs for select to authenticated
  using (public.is_admin());

-- ============================================================
-- removal_requests  (a listed person can dispute their own entry)
-- ============================================================
create policy removal_select on public.removal_requests for select to authenticated
  using (requester_id = auth.uid() or public.is_admin());
create policy removal_insert on public.removal_requests for insert to authenticated
  with check (
    requester_id = auth.uid() and status = 'pending'
    and (list_member_id is null
         or exists (select 1 from list_members lm
                    where lm.id = list_member_id and lm.member_id = auth.uid()))
  );

-- ============================================================
-- announcements / platform_settings
-- ============================================================
create policy announcements_select on public.announcements for select to authenticated
  using (is_active or public.is_admin());
create policy platform_settings_select on public.platform_settings for select to authenticated
  using (public.is_admin());

-- ============================================================
-- GRANTS: start from zero, then allow only what the app needs.
-- RLS decides WHICH rows; column grants decide WHICH columns.
-- (role, status, is_verified, owner_id, is_hidden are NOT updatable by clients)
-- ============================================================
revoke all on all tables in schema public from anon, authenticated;

grant select on public.categories to anon, authenticated;

grant select on public.profiles to authenticated;
grant update (full_name, username, bio, avatar_url, cover_url, location,
              interests, visibility, onboarded) on public.profiles to authenticated;

grant select, insert, delete on public.friendships to authenticated;
grant update (status) on public.friendships to authenticated;

grant select, insert, delete on public.followers to authenticated;

grant select, insert, delete on public.lists to authenticated;
grant update (name, description, category_id, cover_url, visibility,
              allow_comments, allow_ratings) on public.lists to authenticated;

grant select, insert, delete on public.list_members to authenticated;
grant update (position, status, consent_public) on public.list_members to authenticated;

grant select, insert, delete on public.list_member_notes to authenticated;
grant update (note) on public.list_member_notes to authenticated;

grant select, insert, delete on public.ratings to authenticated;
grant update (stars, review, visibility) on public.ratings to authenticated;

grant select, insert, delete on public.comments to authenticated;
grant update (body) on public.comments to authenticated;

grant select, insert, delete on public.comment_likes to authenticated;

grant select, delete on public.notifications to authenticated;
grant update (is_read) on public.notifications to authenticated;

grant select, insert on public.reports to authenticated;
grant select, insert, delete on public.blocks to authenticated;
grant select on public.admin_logs to authenticated;
grant select, insert on public.removal_requests to authenticated;
grant select on public.announcements to authenticated;
grant select on public.platform_settings to authenticated;
