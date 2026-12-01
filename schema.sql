-- UztozEducation: Supabase SQL Editor'da bir marta ishga tushiring.
create table public.profiles(id uuid primary key references auth.users on delete cascade,full_name text not null default '',email text not null default '',created_at timestamptz not null default now(),last_seen timestamptz not null default now());
create table public.admin_roles(user_id uuid primary key references auth.users on delete cascade,role text not null default 'ADMIN',created_at timestamptz not null default now());
create table public.subscriptions(user_id uuid primary key references auth.users on delete cascade,trial_started_at timestamptz,premium_until timestamptz,updated_at timestamptz not null default now());
create table public.usage_logs(id bigint generated always as identity primary key,user_id uuid not null references auth.users on delete cascade,kind text not null,created_at timestamptz not null default now());
create table public.chats(user_id uuid primary key references auth.users on delete cascade,messages jsonb not null default '[]',updated_at timestamptz not null default now());
create table public.announcements(id text primary key default gen_random_uuid()::text,title text not null,body text not null default '',created_at timestamptz not null default now());
create table public.feedback(id bigint generated always as identity primary key,user_id uuid not null references public.profiles(id) on delete cascade,body text not null check(char_length(body)<5000),created_at timestamptz not null default now());
create table public.settings(key text primary key,value text not null);
insert into public.settings values('daily_limit','50');

create function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$ select exists(select 1 from admin_roles where user_id=auth.uid()) $$;
create function public.has_access(uid uuid) returns boolean language sql stable security definer set search_path=public as $$ select exists(select 1 from admin_roles where user_id=uid) or exists(select 1 from subscriptions s where s.user_id=uid and (s.premium_until>now() or s.trial_started_at>now()-interval '3 days')) $$;
revoke execute on function public.has_access(uuid) from public,anon,authenticated;
grant execute on function public.has_access(uuid) to service_role;
create function public.start_trial() returns boolean language plpgsql security definer set search_path=public as $$ begin update subscriptions set trial_started_at=now(),updated_at=now() where user_id=auth.uid() and trial_started_at is null; return found; end $$;
create function public.admin_set_premium(target uuid,until_at timestamptz) returns void language plpgsql security definer set search_path=public as $$ begin if not is_admin() then raise exception 'ruxsat yoq'; end if; insert into subscriptions(user_id,premium_until) values(target,until_at) on conflict(user_id) do update set premium_until=excluded.premium_until,updated_at=now(); end $$;
create function public.admin_users() returns table(id uuid,name text,email text,joined timestamptz,seen timestamptz,trial timestamptz,until timestamptz,c jsonb) language plpgsql security definer set search_path=public as $$ begin if not is_admin() then raise exception 'ruxsat yoq'; end if; return query select p.id,p.full_name,p.email,p.created_at,p.last_seen,s.trial_started_at,s.premium_until,(select coalesce(jsonb_object_agg(x.k,x.n),'{}'::jsonb) from (select u.kind k,count(*) n from usage_logs u where u.user_id=p.id group by u.kind) x) from profiles p left join subscriptions s on s.user_id=p.id order by p.created_at desc; end $$;

-- Hujjatlar, taqdimotlar, dars tahlillari: faqat egasi ko'radi
do $$ declare t text; begin foreach t in array array['documents','presentations','lesson_analyses'] loop
 execute format('create table public.%I(id text primary key default gen_random_uuid()::text,user_id uuid not null references auth.users on delete cascade,kind text not null default %L,title text not null check(char_length(title) between 1 and 200),body text not null default %L check(char_length(body)<200000),created_at timestamptz not null default now(),updated_at timestamptz not null default now())',t,'hujjat','');
 execute format('alter table public.%I enable row level security',t);
 execute format('create policy own_all on public.%I for all using(user_id=auth.uid()) with check(user_id=auth.uid())',t);
end loop; end $$;

alter table public.profiles enable row level security; alter table public.admin_roles enable row level security; alter table public.subscriptions enable row level security; alter table public.usage_logs enable row level security; alter table public.chats enable row level security; alter table public.announcements enable row level security; alter table public.feedback enable row level security; alter table public.settings enable row level security;
create policy p_sel on public.profiles for select using(id=auth.uid() or public.is_admin());
create policy p_upd on public.profiles for update using(id=auth.uid());
revoke update on public.profiles from anon,authenticated; grant update(full_name,last_seen) on public.profiles to authenticated;
create policy a_sel on public.admin_roles for select using(user_id=auth.uid());
create policy s_sel on public.subscriptions for select using(user_id=auth.uid() or public.is_admin());
create policy u_sel on public.usage_logs for select using(user_id=auth.uid() or public.is_admin());
revoke insert,update,delete on public.subscriptions,public.admin_roles,public.usage_logs from anon,authenticated;
create policy c_all on public.chats for all using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy n_sel on public.announcements for select to authenticated using(true);
create policy n_adm on public.announcements for all using(public.is_admin()) with check(public.is_admin());
create policy f_ins on public.feedback for insert with check(user_id=auth.uid());
create policy f_sel on public.feedback for select using(user_id=auth.uid() or public.is_admin());
create policy st_adm on public.settings for all using(public.is_admin()) with check(public.is_admin());

-- Yangi foydalanuvchi: profil + obuna qatori; ADMIN roli faqat TASDIQLANGAN email uchun (server tomonida)
create function public.on_user() returns trigger language plpgsql security definer set search_path=public as $$ begin
 insert into profiles(id,full_name,email) values(new.id,coalesce(nullif(new.raw_user_meta_data->>'full_name',''),split_part(new.email,'@',1)),coalesce(new.email,'')) on conflict(id) do nothing;
 insert into subscriptions(user_id) values(new.id) on conflict do nothing;
 if lower(new.email)='fazikxr@gmail.com' and new.email_confirmed_at is not null then insert into admin_roles(user_id) values(new.id) on conflict do nothing; end if;
 return new; end $$;
create trigger t_user after insert or update of email_confirmed_at on auth.users for each row execute function public.on_user();
