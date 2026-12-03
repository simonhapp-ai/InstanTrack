-- Row level security: every user-owned row is visible and writable only by its owner.
-- The iOS app uses the *publishable* key only; these policies are the access control.

-- ---------------------------------------------------------------------------
-- Grants (explicit, so the intent is visible; RLS still applies on top)
-- ---------------------------------------------------------------------------

revoke all on all tables in schema public from anon;
grant usage on schema public to anon, authenticated;

grant select on public.exercises, public.conversion_rules to anon, authenticated;

grant select, insert, update, delete on
    public.profiles,
    public.custom_exercises,
    public.workout_sessions,
    public.workout_exercises,
    public.set_logs,
    public.food_products,
    public.food_entries,
    public.body_weight_entries,
    public.user_conversion_preferences,
    public.sync_metadata
to authenticated;

grant select on public.sync_conflicts to authenticated;

-- ---------------------------------------------------------------------------
-- Enable RLS everywhere
-- ---------------------------------------------------------------------------

alter table public.exercises enable row level security;
alter table public.conversion_rules enable row level security;
alter table public.profiles enable row level security;
alter table public.custom_exercises enable row level security;
alter table public.workout_sessions enable row level security;
alter table public.workout_exercises enable row level security;
alter table public.set_logs enable row level security;
alter table public.food_products enable row level security;
alter table public.food_entries enable row level security;
alter table public.body_weight_entries enable row level security;
alter table public.user_conversion_preferences enable row level security;
alter table public.sync_metadata enable row level security;
alter table public.sync_conflicts enable row level security;

-- ---------------------------------------------------------------------------
-- System data: read-only for everyone
-- ---------------------------------------------------------------------------

create policy "exercises are readable" on public.exercises
    for select to anon, authenticated using (true);

create policy "conversion rules are readable" on public.conversion_rules
    for select to anon, authenticated using (true);

-- ---------------------------------------------------------------------------
-- Profiles (keyed by id = auth.uid())
-- ---------------------------------------------------------------------------

create policy "profiles: select own" on public.profiles
    for select to authenticated using ((select auth.uid()) = id);
create policy "profiles: insert own" on public.profiles
    for insert to authenticated with check ((select auth.uid()) = id);
create policy "profiles: update own" on public.profiles
    for update to authenticated using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
create policy "profiles: delete own" on public.profiles
    for delete to authenticated using ((select auth.uid()) = id);

-- ---------------------------------------------------------------------------
-- Simple owner tables: auth.uid() = user_id for SELECT / INSERT / UPDATE / DELETE
-- ---------------------------------------------------------------------------

do $$
declare
    t text;
begin
    foreach t in array array[
        'custom_exercises', 'workout_sessions', 'body_weight_entries',
        'user_conversion_preferences', 'sync_metadata'
    ]
    loop
        execute format('create policy "%1$s: select own" on public.%1$I for select to authenticated
                        using ((select auth.uid()) = user_id)', t);
        execute format('create policy "%1$s: insert own" on public.%1$I for insert to authenticated
                        with check ((select auth.uid()) = user_id)', t);
        execute format('create policy "%1$s: update own" on public.%1$I for update to authenticated
                        using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id)', t);
        execute format('create policy "%1$s: delete own" on public.%1$I for delete to authenticated
                        using ((select auth.uid()) = user_id)', t);
    end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Child tables: owner check + the parent must belong to the same user
-- ---------------------------------------------------------------------------

create policy "workout_exercises: select own" on public.workout_exercises
    for select to authenticated using ((select auth.uid()) = user_id);
create policy "workout_exercises: insert own" on public.workout_exercises
    for insert to authenticated with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.workout_sessions w where w.id = workout_id and w.user_id = (select auth.uid()))
        and (custom_exercise_id is null or exists (
            select 1 from public.custom_exercises c where c.id = custom_exercise_id and c.user_id = (select auth.uid())))
    );
create policy "workout_exercises: update own" on public.workout_exercises
    for update to authenticated using ((select auth.uid()) = user_id) with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.workout_sessions w where w.id = workout_id and w.user_id = (select auth.uid()))
    );
create policy "workout_exercises: delete own" on public.workout_exercises
    for delete to authenticated using ((select auth.uid()) = user_id);

create policy "set_logs: select own" on public.set_logs
    for select to authenticated using ((select auth.uid()) = user_id);
create policy "set_logs: insert own" on public.set_logs
    for insert to authenticated with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.workout_exercises e where e.id = workout_exercise_id and e.user_id = (select auth.uid()))
    );
create policy "set_logs: update own" on public.set_logs
    for update to authenticated using ((select auth.uid()) = user_id) with check (
        (select auth.uid()) = user_id
        and exists (select 1 from public.workout_exercises e where e.id = workout_exercise_id and e.user_id = (select auth.uid()))
    );
create policy "set_logs: delete own" on public.set_logs
    for delete to authenticated using ((select auth.uid()) = user_id);

create policy "food_products: select own or shared" on public.food_products
    for select to authenticated using (user_id is null or (select auth.uid()) = user_id);
create policy "food_products: insert own" on public.food_products
    for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "food_products: update own" on public.food_products
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "food_products: delete own" on public.food_products
    for delete to authenticated using ((select auth.uid()) = user_id);

create policy "food_entries: select own" on public.food_entries
    for select to authenticated using ((select auth.uid()) = user_id);
create policy "food_entries: insert own" on public.food_entries
    for insert to authenticated with check (
        (select auth.uid()) = user_id
        and (food_product_id is null or exists (
            select 1 from public.food_products p
            where p.id = food_product_id and (p.user_id is null or p.user_id = (select auth.uid()))))
    );
create policy "food_entries: update own" on public.food_entries
    for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "food_entries: delete own" on public.food_entries
    for delete to authenticated using ((select auth.uid()) = user_id);

create policy "sync_conflicts: select own" on public.sync_conflicts
    for select to authenticated using ((select auth.uid()) = user_id);
