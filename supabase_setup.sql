-- GymCircle database setup.
-- Run once in Supabase: SQL Editor > New query > paste this whole file > Run.

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null,
  created_at timestamptz not null default now()
);

create table public.posts (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  sport text,
  body text,
  stats jsonb not null default '[]',
  gym text,
  photo_url text,
  created_at timestamptz not null default now()
);

create table public.likes (
  post_id bigint not null references public.posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  primary key (post_id, user_id)
);

create table public.comments (
  id bigint generated always as identity primary key,
  post_id bigint not null references public.posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now()
);

create table public.checkins (
  id bigint generated always as identity primary key,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  gym_key text not null,
  gym_name text,
  lat double precision,
  lon double precision,
  sport text default 'Gym',
  created_at timestamptz not null default now()
);

create index on public.posts (created_at desc);
create index on public.checkins (created_at desc);

-- Create a profile automatically when someone signs up
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, name)
  values (new.id, coalesce(new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

-- Security: everyone can read, people can only write as themselves
alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.likes enable row level security;
alter table public.comments enable row level security;
alter table public.checkins enable row level security;

create policy "read profiles" on public.profiles for select using (true);
create policy "read posts" on public.posts for select using (true);
create policy "add own post" on public.posts for insert to authenticated with check (user_id = auth.uid());
create policy "delete own post" on public.posts for delete to authenticated using (user_id = auth.uid());
create policy "read likes" on public.likes for select using (true);
create policy "add own like" on public.likes for insert to authenticated with check (user_id = auth.uid());
create policy "delete own like" on public.likes for delete to authenticated using (user_id = auth.uid());
create policy "read comments" on public.comments for select using (true);
create policy "add own comment" on public.comments for insert to authenticated with check (user_id = auth.uid());
create policy "delete own comment" on public.comments for delete to authenticated using (user_id = auth.uid());
create policy "read checkins" on public.checkins for select using (true);
create policy "add own checkin" on public.checkins for insert to authenticated with check (user_id = auth.uid());

-- Photo storage (public bucket, people can only upload into their own folder)
insert into storage.buckets (id, name, public) values ('posts', 'posts', true) on conflict do nothing;
create policy "public read photos" on storage.objects for select using (bucket_id = 'posts');
create policy "upload own photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'posts' and (storage.foldername(name))[1] = auth.uid()::text);
