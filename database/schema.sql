-- SplitTogether | Run once in a NEW Supabase project's SQL editor.
-- All ledger writes use checked RPCs; the browser has read-only table grants.
begin;
create table public.profiles (
 id uuid primary key references auth.users(id) on delete restrict,
 name text not null check (char_length(name) between 1 and 80)
);
create table public.friendships (
 id uuid primary key default gen_random_uuid(), requester uuid not null references public.profiles(id), recipient uuid not null references public.profiles(id),
 status text not null default 'pending' check (status in ('pending','accepted','declined')),
 created_at timestamptz not null default now(), check(requester<>recipient)
);
create unique index friendships_pair on public.friendships((least(requester,recipient)),(greatest(requester,recipient)));
create table public.groups (
 id uuid primary key default gen_random_uuid(), name text not null check(char_length(name) between 1 and 100),
 owner_id uuid not null references public.profiles(id), direct_key text unique, created_at timestamptz not null default now()
);
create table public.group_members (
 group_id uuid references public.groups(id) on delete cascade, user_id uuid references public.profiles(id), primary key(group_id,user_id)
);
create table public.group_invites (
 id uuid primary key default gen_random_uuid(), group_id uuid not null references public.groups(id) on delete cascade,
 inviter uuid not null references public.profiles(id), recipient uuid not null references public.profiles(id),
 status text not null default 'pending' check(status in ('pending','accepted','declined')), created_at timestamptz not null default now(), unique(group_id,recipient)
);
create table public.expenses (
 id uuid primary key default gen_random_uuid(), group_id uuid not null references public.groups(id), author_id uuid not null references public.profiles(id),
 payer_id uuid not null references public.profiles(id), description text not null check(char_length(description) between 1 and 200),
 amount_cents integer not null check(amount_cents between 1 and 100000000), shares jsonb not null check(jsonb_typeof(shares)='object'),
 expense_date date not null, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.settlements (
 id uuid primary key default gen_random_uuid(), group_id uuid not null references public.groups(id), author_id uuid not null references public.profiles(id),
 from_id uuid not null references public.profiles(id), to_id uuid not null references public.profiles(id), amount_cents integer not null check(amount_cents between 1 and 100000000),
 payment_date date not null, created_at timestamptz not null default now(), check(from_id<>to_id)
);
create index members_user on public.group_members(user_id);
create index expenses_group on public.expenses(group_id);
create index settlements_group on public.settlements(group_id);
create index invites_recipient on public.group_invites(recipient);
create index friends_recipient on public.friendships(recipient);

create function public.st_new_profile() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.profiles(id,name) values(new.id,coalesce(nullif(left(btrim(new.raw_user_meta_data->>'name'),80),''),'New member')) on conflict(id) do nothing;
 return new;
end $$;
create trigger st_auth_profile after insert on auth.users for each row execute function public.st_new_profile();
insert into public.profiles(id,name) select id,coalesce(nullif(left(btrim(raw_user_meta_data->>'name'),80),''),'New member') from auth.users on conflict do nothing;

create function public.st_is_member(g uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.group_members where group_id=g and user_id=auth.uid())
$$;
create function public.st_can_see_profile(p uuid) returns boolean language sql stable security definer set search_path='' as $$
 select p=auth.uid() or exists(select 1 from public.group_members a join public.group_members b using(group_id) where a.user_id=auth.uid() and b.user_id=p)
 or exists(select 1 from public.friendships f where (f.requester=auth.uid() and f.recipient=p) or (f.recipient=auth.uid() and f.requester=p))
 or exists(select 1 from public.group_invites i where (i.inviter=auth.uid() and i.recipient=p) or (i.recipient=auth.uid() and i.inviter=p))
$$;
create function public.st_can_see_group(g uuid) returns boolean language sql stable security definer set search_path='' as $$
 select public.st_is_member(g) or exists(select 1 from public.group_invites where group_id=g and recipient=auth.uid() and status='pending')
$$;

alter table public.profiles enable row level security;
alter table public.friendships enable row level security;
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.group_invites enable row level security;
alter table public.expenses enable row level security;
alter table public.settlements enable row level security;
create policy profile_read on public.profiles for select to authenticated using(public.st_can_see_profile(id));
create policy friends_read on public.friendships for select to authenticated using(auth.uid() in (requester,recipient));
create policy groups_read on public.groups for select to authenticated using(public.st_can_see_group(id));
create policy members_read on public.group_members for select to authenticated using(public.st_is_member(group_id));
create policy invites_read on public.group_invites for select to authenticated using(auth.uid() in(inviter,recipient));
create policy expense_read on public.expenses for select to authenticated using(public.st_is_member(group_id));
create policy settlement_read on public.settlements for select to authenticated using(public.st_is_member(group_id));
revoke all on public.profiles,public.friendships,public.groups,public.group_members,public.group_invites,public.expenses,public.settlements from public,anon,authenticated;
grant select on public.profiles,public.friendships,public.groups,public.group_members,public.group_invites,public.expenses,public.settlements to authenticated;

create function public.st_update_name(p_name text) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 update public.profiles set name=btrim(p_name) where id=auth.uid();
end $$;
create function public.st_friend_request(p_email text) returns void language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); other uuid;
begin
 if me is null then raise exception 'Sign in required'; end if;
 select id into other from auth.users where lower(email)=lower(btrim(p_email)) and email_confirmed_at is not null limit 1;
 if other is null or other=me then raise exception 'Enter the email of another registered, verified user'; end if;
 insert into public.friendships(requester,recipient) values(me,other)
 on conflict ((least(requester,recipient)),(greatest(requester,recipient))) do update set requester=me,recipient=other,status='pending',created_at=now() where friendships.status='declined';
end $$;
create function public.st_friend_reply(p_id uuid,p_accept boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 update public.friendships set status=case when p_accept then 'accepted' else 'declined' end where id=p_id and recipient=auth.uid() and status='pending';
 if not found then raise exception 'Request not found'; end if;
end $$;
create function public.st_create_group(p_name text) returns uuid language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); g uuid;
begin
 if me is null then raise exception 'Sign in required'; end if;
 insert into public.groups(name,owner_id) values(btrim(p_name),me) returning id into g;
 insert into public.group_members values(g,me); return g;
end $$;
create function public.st_direct_group(p_friend uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); g uuid; k text;
begin
 if me is null or not exists(select 1 from public.friendships where status='accepted' and ((requester=me and recipient=p_friend) or (recipient=me and requester=p_friend))) then raise exception 'Accepted friendship required'; end if;
 k:=least(me,p_friend)::text||':'||greatest(me,p_friend)::text;
 insert into public.groups(name,owner_id,direct_key) values('Direct expenses',me,k) on conflict(direct_key) do nothing returning id into g;
 if g is null then select id into g from public.groups where direct_key=k; end if;
 insert into public.group_members values(g,me),(g,p_friend) on conflict do nothing; return g;
end $$;
create function public.st_invite(p_group uuid,p_email text) returns void language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); other uuid;
begin
 if not public.st_is_member(p_group) or exists(select 1 from public.groups where id=p_group and direct_key is not null) then raise exception 'Cannot invite to this group'; end if;
 select id into other from auth.users where lower(email)=lower(btrim(p_email)) and email_confirmed_at is not null limit 1;
 if other is null or other=me then raise exception 'Enter the email of another registered, verified user'; end if;
 if exists(select 1 from public.group_members where group_id=p_group and user_id=other) then raise exception 'Already a group member'; end if;
 insert into public.group_invites(group_id,inviter,recipient) values(p_group,me,other)
 on conflict(group_id,recipient) do update set inviter=me,status='pending',created_at=now() where group_invites.status='declined';
end $$;
create function public.st_invite_reply(p_id uuid,p_accept boolean) returns void language plpgsql security definer set search_path='' as $$
declare g uuid;
begin
 update public.group_invites set status=case when p_accept then 'accepted' else 'declined' end where id=p_id and recipient=auth.uid() and status='pending' returning group_id into g;
 if not found then raise exception 'Invitation not found'; end if;
 if p_accept then insert into public.group_members values(g,auth.uid()) on conflict do nothing; end if;
end $$;
create function public.st_save_expense(p_id uuid,p_group uuid,p_payer uuid,p_description text,p_amount integer,p_shares jsonb,p_date date) returns uuid language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); kv record; total bigint:=0; g uuid; result uuid;
begin
 if not public.st_is_member(p_group) then raise exception 'Group access required'; end if;
 if p_amount is null or p_amount not between 1 and 100000000 or p_date is null or p_description is null or char_length(btrim(p_description)) not between 1 and 200 then raise exception 'Invalid expense'; end if;
 if not exists(select 1 from public.group_members where group_id=p_group and user_id=p_payer) then raise exception 'Payer must be a member'; end if;
 if p_shares is null or jsonb_typeof(p_shares)<>'object' or p_shares='{}'::jsonb then raise exception 'Provide participants'; end if;
 for kv in select * from jsonb_each(p_shares) loop
   if not exists(select 1 from public.group_members where group_id=p_group and user_id::text=kv.key) then raise exception 'Participants must be members'; end if;
   if jsonb_typeof(kv.value)<>'number' or kv.value::text !~ '^[0-9]{1,9}$' then raise exception 'Shares must be integer cents'; end if;
   total:=total+kv.value::text::bigint;
 end loop;
 if total<>p_amount then raise exception 'Shares must sum to amount'; end if;
 if p_id is null then
 insert into public.expenses(group_id,author_id,payer_id,description,amount_cents,shares,expense_date) values(p_group,me,p_payer,btrim(p_description),p_amount,p_shares,p_date) returning id into result;
 else
 update public.expenses e set payer_id=p_payer,description=btrim(p_description),amount_cents=p_amount,shares=p_shares,expense_date=p_date,updated_at=now() where e.id=p_id and e.group_id=p_group and (e.author_id=me or exists(select 1 from public.groups where id=p_group and owner_id=me)) returning e.id into result;
 if not found then raise exception 'Only creator or group owner can edit'; end if;
 end if;
 return result;
end $$;
create function public.st_delete_expense(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 delete from public.expenses e where e.id=p_id and public.st_is_member(e.group_id) and (e.author_id=auth.uid() or exists(select 1 from public.groups where id=e.group_id and owner_id=auth.uid()));
 if not found then raise exception 'Expense not found or permission denied'; end if;
end $$;
create function public.st_settle(p_group uuid,p_from uuid,p_to uuid,p_amount integer,p_date date) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 if not public.st_is_member(p_group) or auth.uid() not in (p_from,p_to) or p_from=p_to or p_from is null or p_to is null then raise exception 'You must be a party to the payment'; end if;
 if not exists(select 1 from public.group_members where group_id=p_group and user_id=p_from) or not exists(select 1 from public.group_members where group_id=p_group and user_id=p_to) then raise exception 'Both parties must be members'; end if;
 insert into public.settlements(group_id,author_id,from_id,to_id,amount_cents,payment_date) values(p_group,auth.uid(),p_from,p_to,p_amount,p_date) returning id into result; return result;
end $$;
create function public.st_delete_settlement(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 delete from public.settlements where id=p_id and author_id=auth.uid() and public.st_is_member(group_id);
 if not found then raise exception 'Only the recorder can delete this payment'; end if;
end $$;
-- Lock down SECURITY DEFINER functions; allow only explicitly listed RPCs and policy helpers.
revoke execute on function public.st_new_profile() from public,anon,authenticated;
revoke execute on function public.st_is_member(uuid),public.st_can_see_profile(uuid),public.st_can_see_group(uuid),public.st_update_name(text),public.st_friend_request(text),public.st_friend_reply(uuid,boolean),public.st_create_group(text),public.st_direct_group(uuid),public.st_invite(uuid,text),public.st_invite_reply(uuid,boolean),public.st_save_expense(uuid,uuid,uuid,text,integer,jsonb,date),public.st_delete_expense(uuid),public.st_settle(uuid,uuid,uuid,integer,date),public.st_delete_settlement(uuid) from public,anon,authenticated;
grant execute on function public.st_is_member(uuid),public.st_can_see_profile(uuid),public.st_can_see_group(uuid),public.st_update_name(text),public.st_friend_request(text),public.st_friend_reply(uuid,boolean),public.st_create_group(text),public.st_direct_group(uuid),public.st_invite(uuid,text),public.st_invite_reply(uuid,boolean),public.st_save_expense(uuid,uuid,uuid,text,integer,jsonb,date),public.st_delete_expense(uuid),public.st_settle(uuid,uuid,uuid,integer,date),public.st_delete_settlement(uuid) to authenticated;
commit;
