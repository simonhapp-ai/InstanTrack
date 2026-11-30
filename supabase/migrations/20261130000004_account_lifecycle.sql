-- Account lifecycle: create a profile on sign-up, let users delete their own account.

create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.profiles (id, email, display_name)
    values (
        new.id,
        new.email,
        nullif(left(coalesce(new.raw_user_meta_data ->> 'display_name', ''), 80), '')
    )
    on conflict (id) do nothing;
    return new;
end;
$$;

revoke all on function private.handle_new_user() from public;

create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function private.handle_new_user();

-- Deletes the calling user. Every user table references auth.users with
-- ON DELETE CASCADE, so all workouts, sets, foods and body weights go with it.
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
begin
    if uid is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    delete from auth.users where id = uid;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
