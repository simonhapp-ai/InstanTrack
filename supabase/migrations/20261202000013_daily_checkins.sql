-- Daily check-in: how the user feels (1 = krank … 5 = kraftvoll) and a quick food status until a
-- nutrition app delivers real data. Drives the daily streak and the regeneration picture.
-- Health-related self-report: owner-only (RLS), never in analytics or logs.
-- One row per user and day: the client derives the id from user + day, so devices upsert the same row.

create table public.daily_checkins (
    id         uuid primary key,
    user_id    uuid not null references auth.users (id) on delete cascade,
    day        text not null check (day ~ '^\d{4}-\d{2}-\d{2}$'),
    feeling    integer not null check (feeling between 1 and 5),
    food       text check (food is null or food in ('on_track', 'so_so', 'off')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    deleted_at timestamptz,
    synced_at  timestamptz not null default now(),
    unique (user_id, day)
);

create index on public.daily_checkins (user_id, synced_at);

create trigger sync_write_guard before insert or update on public.daily_checkins
    for each row execute function private.sync_write_guard();

alter table public.daily_checkins enable row level security;

grant select, insert, update, delete on public.daily_checkins to authenticated, service_role;

create policy "daily_checkins: select own" on public.daily_checkins
    for select to authenticated using ((select auth.uid()) = user_id);
create policy "daily_checkins: insert own" on public.daily_checkins
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "daily_checkins: update own" on public.daily_checkins
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "daily_checkins: delete own" on public.daily_checkins
    for delete to authenticated using ((select auth.uid()) = user_id);
