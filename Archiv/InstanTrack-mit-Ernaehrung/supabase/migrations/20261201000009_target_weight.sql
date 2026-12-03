-- Desired body weight: the app derives calorie and macro targets from it (estimates).
-- Owner-only access is covered by the existing profiles RLS policies.
alter table public.profiles
    add column if not exists target_weight_kg numeric check (target_weight_kg between 30 and 300);
