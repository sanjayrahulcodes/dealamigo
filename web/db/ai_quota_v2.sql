begin;
create table public.ai_usage (user_id uuid not null references public.profiles(id), day date not null, calls int not null default 0 check(calls between 0 and 5), primary key(user_id,day));
alter table public.ai_usage enable row level security;
revoke all on public.ai_usage from anon,authenticated;
create or replace function public.reserve_ai_call() returns boolean language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); d date:=(now() at time zone 'UTC')::date; num int;
begin
 if u is null or not exists(select 1 from public.profiles where id=u and role='buyer') then return false; end if;
 perform pg_advisory_xact_lock(hashtext('dealamigo-ai-'||d::text));
 if (select coalesce(sum(calls),0) from public.ai_usage where day=d)>=25 then return false; end if;
 insert into public.ai_usage(user_id,day,calls) values(u,d,1) on conflict(user_id,day) do update set calls=public.ai_usage.calls+1 where public.ai_usage.calls<5 returning calls into num;
 return num is not null;
end; $$;
revoke execute on function public.reserve_ai_call() from public,anon;
grant execute on function public.reserve_ai_call() to authenticated;
commit;