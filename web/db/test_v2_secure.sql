-- Run in Supabase SQL Editor: all synthetic test records roll back.
begin;
do $$ declare seller uuid:=gen_random_uuid(); buyer uuid:=gen_random_uuid(); stranger uuid:=gen_random_uuid(); shop uuid; item uuid; n public.negotiations; blocked boolean:=false; begin
insert into auth.users(id,email,raw_user_meta_data) values(seller,'seller-test@example.invalid','{"role":"owner"}'),(buyer,'buyer-test@example.invalid','{"role":"buyer"}'),(stranger,'stranger-test@example.invalid','{"role":"buyer"}');
insert into public.businesses(owner_id,slug,name,max_discount_pct) values(seller,'v2-test-'||seller,'Test supplier',15) returning id into shop;
insert into public.products(business_id,name,list_price,max_discount_pct,moq,stock) values(shop,'Test notebook',60,15,10,500) returning id into item;
perform set_config('request.jwt.claim.sub',buyer::text,true);
n:=public.start_negotiation(item,100); if (n.state->>'floor')::integer<>5100 then raise exception 'wrong floor'; end if;
n:=public.negotiation_action(n.id,'offer',5000); if n.status<>'pending' then raise exception 'no escalation'; end if;
begin perform public.negotiation_action(n.id,'approve',null); exception when others then blocked:=true; end; if not blocked then raise exception 'buyer could approve'; end if;
perform set_config('request.jwt.claim.sub',stranger::text,true);blocked:=false;begin perform public.negotiation_action(n.id,'reject',null); exception when others then blocked:=true; end; if not blocked then raise exception 'stranger could change deal'; end if;
perform set_config('request.jwt.claim.sub',seller::text,true);n:=public.negotiation_action(n.id,'approve',null); if n.status<>'closed' or (n.state->>'final')::integer<>5000 then raise exception 'incorrect close'; end if;
if not exists(select 1 from public.deals where negotiation_id=n.id and total=5000) then raise exception 'incorrect receipt'; end if;
if has_table_privilege('anon','public.negotiations','select') or has_table_privilege('authenticated','public.negotiations','update') or has_table_privilege('anon','public.deals','select') then raise exception 'unsafe grants'; end if;
end $$;
rollback;
select 'PASS: floor, approvals, stranger denied, receipt, no unsafe grants; test rolled back' as result;