-- Sports beyond weight training: what the user trains (profile + plan) and finished
-- running / endurance / Hyrox / mobility / athletics sessions. Strength and calisthenics stay in
-- workout_sessions with their sets. Apple Health workouts are never uploaded – only sessions the
-- user logged in the app.

alter table public.profiles
    add column if not exists disciplines text[]
        check (disciplines is null or disciplines <@ array['strength', 'calisthenics', 'running', 'hyrox',
                                                          'endurance', 'mobility', 'team_sport']::text[]);

-- Plan days (jsonb) may now carry "discipline" and "blocks" (sessions instead of exercises).
alter table public.training_plans
    add column if not exists disciplines text[]
        check (disciplines is null or disciplines <@ array['strength', 'calisthenics', 'running', 'hyrox',
                                                          'endurance', 'mobility', 'team_sport']::text[]);

create table public.sport_activities (
    id                 uuid primary key,
    user_id            uuid not null references auth.users (id) on delete cascade,
    discipline         text not null check (discipline in ('strength', 'calisthenics', 'running', 'hyrox',
                                                           'endurance', 'mobility', 'team_sport')),
    title              text not null check (char_length(title) between 1 and 80),
    started_at         timestamptz not null,
    duration_seconds   integer not null check (duration_seconds between 0 and 86400),
    distance_meters    integer check (distance_meters is null or distance_meters between 1 and 1000000),
    effort             integer check (effort is null or effort between 1 and 10),
    planned_workout_id uuid,
    blocks_completed   integer check (blocks_completed is null or blocks_completed between 0 and 200),
    blocks_planned     integer check (blocks_planned is null or blocks_planned between 0 and 200),
    notes              text check (char_length(notes) <= 2000),
    created_at         timestamptz not null default now(),
    updated_at         timestamptz not null default now(),
    deleted_at         timestamptz,
    synced_at          timestamptz not null default now()
);

create index on public.sport_activities (user_id, synced_at);
create index on public.sport_activities (user_id, started_at desc);

create trigger sync_write_guard before insert or update on public.sport_activities
    for each row execute function private.sync_write_guard();

alter table public.sport_activities enable row level security;

grant select, insert, update, delete on public.sport_activities to authenticated, service_role;

create policy "sport_activities: select own" on public.sport_activities
    for select to authenticated using ((select auth.uid()) = user_id);
create policy "sport_activities: insert own" on public.sport_activities
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "sport_activities: update own" on public.sport_activities
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "sport_activities: delete own" on public.sport_activities
    for delete to authenticated using ((select auth.uid()) = user_id);
