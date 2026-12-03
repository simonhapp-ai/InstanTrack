-- Newer Supabase projects no longer grant table privileges to the API roles by
-- default. The app (authenticated role) got explicit grants in 0002; the
-- service_role (secret key, server-side tooling, Edge Function admin clients)
-- needs them too. service_role bypasses RLS – never use it from the iOS app.

grant usage on schema public to service_role;

grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;
grant execute on function public.delete_my_account() to service_role;
