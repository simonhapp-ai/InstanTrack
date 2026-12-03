-- Fitness profile fields (onboarding) and training plans.
-- Apple Health data is NOT stored here – only values the user entered.

alter table public.profiles
    add column goal_end_date timestamptz,
    add column sex text check (sex in ('male', 'female', 'diverse')),
    add column birth_year integer check (birth_year between 1900 and 2100),
    add column height_cm numeric check (height_cm between 100 and 250),
    add column experience text check (experience in ('new', 'under_one_year', 'one_to_three_years', 'more_than_three_years')),
    add column injuries text[],
    add column sub_goals text[],
    add column strength_benchmarks jsonb check (strength_benchmarks is null or jsonb_typeof(strength_benchmarks) = 'array'),
    add column endurance jsonb check (endurance is null or jsonb_typeof(endurance) = 'object'),
    add column onboarding_completed_at timestamptz;

create table public.training_plans (
    id                     uuid primary key,
    user_id                uuid not null references auth.users (id) on delete cascade,
    name                   text not null check (char_length(name) between 1 and 80),
    location               text not null check (location in ('gym', 'home', 'other')),
    equipment              text[] not null default '{}',
    session_minutes        integer not null check (session_minutes between 10 and 240),
    sub_goals              text[] not null default '{}',
    preferred_exercise_ids uuid[] not null default '{}',
    -- [{ weekday, workout: { id, title, focus, exercises: [{ exercise_id, sets, rep_min, rep_max }] } }]
    days                   jsonb not null default '[]'::jsonb check (jsonb_typeof(days) = 'array'),
    is_active              boolean not null default true,
    starts_on              timestamptz not null default now(),
    created_at             timestamptz not null default now(),
    updated_at             timestamptz not null default now(),
    deleted_at             timestamptz,
    synced_at              timestamptz not null default now()
);

create index on public.training_plans (user_id, synced_at);

create trigger sync_write_guard before insert or update on public.training_plans
    for each row execute function private.sync_write_guard();

alter table public.training_plans enable row level security;

grant select, insert, update, delete on public.training_plans to authenticated, service_role;

create policy "training_plans: select own" on public.training_plans
    for select to authenticated using ((select auth.uid()) = user_id);
create policy "training_plans: insert own" on public.training_plans
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "training_plans: update own" on public.training_plans
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "training_plans: delete own" on public.training_plans
    for delete to authenticated using ((select auth.uid()) = user_id);
