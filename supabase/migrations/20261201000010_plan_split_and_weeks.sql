-- Training plans remember the chosen split (e.g. Arnold split) and weeks adapted to what is
-- possible (holiday: 2× gym + calisthenics). Goals stay on the profile/plan and never change here.
-- Owner-only access is covered by the existing training_plans RLS policies.
alter table public.training_plans
    add column if not exists split text
        check (split is null or split in ('automatic', 'full_body', 'upper_lower', 'push_pull_legs', 'arnold')),
    -- [{ id, week_start, reason, availability: [{ weekday, setting }], bodyweight_equipment, session_minutes, days, created_at }]
    add column if not exists week_overrides jsonb
        check (week_overrides is null or jsonb_typeof(week_overrides) = 'array');
