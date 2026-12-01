-- Orbit database setup. Safe to run more than once.
-- Supabase: SQL Editor > New query > paste this whole file > Run.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.posts (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  sport text,
  body text,
  stats jsonb not null default '[]',
  gym text,
  photo_url text,
  created_at timestamptz not null default now()
);
alter table public.posts add column if not exists kind text not null default 'post';
alter table public.posts add column if not exists extra jsonb not null default '{}';

create table if not exists public.likes (
  post_id bigint not null references public.posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  primary key (post_id, user_id)
);

create table if not exists public.comments (
  id bigint generated always as identity primary key,
  post_id bigint not null references public.posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.checkins (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  gym_key text not null,
  gym_name text,
  lat double precision,
  lon double precision,
  sport text default 'Gym',
  created_at timestamptz not null default now()
);

-- Invites: who is joining a session
create table if not exists public.rsvps (
  post_id bigint not null references public.posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  primary key (post_id, user_id)
);

-- Following
create table if not exists public.follows (
  follower uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  following uuid not null references public.profiles(id) on delete cascade,
  primary key (follower, following)
);

-- Direct messages
create table if not exists public.messages (
  id bigint generated always as identity primary key,
  sender uuid not null default auth.uid() constraint messages_sender_fkey references public.profiles(id) on delete cascade,
  receiver uuid not null constraint messages_receiver_fkey references public.profiles(id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now()
);

create index if not exists posts_created_idx on public.posts (created_at desc);
create index if not exists checkins_created_idx on public.checkins (created_at desc);
create index if not exists messages_pair_idx on public.messages (sender, receiver, created_at);

-- Create a profile automatically when someone signs up
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, name)
  values (new.id, coalesce(new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)))
  on conflict do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

-- Security: everyone can read public content, people can only write as themselves
alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.likes enable row level security;
alter table public.comments enable row level security;
alter table public.checkins enable row level security;
alter table public.rsvps enable row level security;
alter table public.follows enable row level security;
alter table public.messages enable row level security;

drop policy if exists "read profiles" on public.profiles;
create policy "read profiles" on public.profiles for select using (true);
drop policy if exists "read posts" on public.posts;
create policy "read posts" on public.posts for select using (true);
drop policy if exists "add own post" on public.posts;
create policy "add own post" on public.posts for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "delete own post" on public.posts;
create policy "delete own post" on public.posts for delete to authenticated using (user_id = auth.uid());
drop policy if exists "read likes" on public.likes;
create policy "read likes" on public.likes for select using (true);
drop policy if exists "add own like" on public.likes;
create policy "add own like" on public.likes for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "delete own like" on public.likes;
create policy "delete own like" on public.likes for delete to authenticated using (user_id = auth.uid());
drop policy if exists "read comments" on public.comments;
create policy "read comments" on public.comments for select using (true);
drop policy if exists "add own comment" on public.comments;
create policy "add own comment" on public.comments for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "delete own comment" on public.comments;
create policy "delete own comment" on public.comments for delete to authenticated using (user_id = auth.uid());
drop policy if exists "read checkins" on public.checkins;
create policy "read checkins" on public.checkins for select using (true);
drop policy if exists "add own checkin" on public.checkins;
create policy "add own checkin" on public.checkins for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "read rsvps" on public.rsvps;
create policy "read rsvps" on public.rsvps for select using (true);
drop policy if exists "add own rsvp" on public.rsvps;
create policy "add own rsvp" on public.rsvps for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "delete own rsvp" on public.rsvps;
create policy "delete own rsvp" on public.rsvps for delete to authenticated using (user_id = auth.uid());
drop policy if exists "read follows" on public.follows;
create policy "read follows" on public.follows for select using (true);
drop policy if exists "add own follow" on public.follows;
create policy "add own follow" on public.follows for insert to authenticated with check (follower = auth.uid());
drop policy if exists "delete own follow" on public.follows;
create policy "delete own follow" on public.follows for delete to authenticated using (follower = auth.uid());
drop policy if exists "read own messages" on public.messages;
create policy "read own messages" on public.messages for select to authenticated using (sender = auth.uid() or receiver = auth.uid());
drop policy if exists "send own messages" on public.messages;
create policy "send own messages" on public.messages for insert to authenticated with check (sender = auth.uid());

-- Photo storage (public bucket, people can only upload into their own folder)
insert into storage.buckets (id, name, public) values ('posts', 'posts', true) on conflict do nothing;
drop policy if exists "public read photos" on storage.objects;
create policy "public read photos" on storage.objects for select using (bucket_id = 'posts');
drop policy if exists "upload own photos" on storage.objects;
create policy "upload own photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
