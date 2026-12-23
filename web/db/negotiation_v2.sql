-- DealAmigo v2: input is never trusted for prices or owner decisions.
begin;
create or replace function public.start_negotiation(p_product uuid,p_quantity integer) returns public.negotiations
language plpgsql security definer set search_path='' as $$
declare p public.products; b public.businesses; n public.negotiations; u uuid := auth.uid(); price bigint; floor_rate bigint;
begin
 if u is null or not exists(select 1 from public.profiles where id=u and role='buyer') then raise exception 'Buyer sign-in required'; end if;
 select * into p from public.products where id=p_product;
 if not found or p_quantity is null or p_quantity<1 or p_quantity>p.stock then raise exception 'Invalid product or quantity'; end if;
 select * into b from public.businesses where id=p.business_id;
 price:=round(p.list_price*100); floor_rate:=ceil(price*(100-least(p.max_discount_pct,b.max_discount_pct))/100);
 insert into public.negotiations(buyer_id,business_id,product_id,quantity,state) values(u,b.id,p.id,p_quantity,jsonb_build_object('list',price,'floor',floor_rate,'offer',price,'asks',0,'moq',greatest(p.moq,b.small_order_min),'threshold',round(b.big_order_threshold*100),'product',p.name,'supplier',b.name,'log',jsonb_build_array('Order opened at list price.'))) returning * into n;
 return n;
end; $$;
revoke execute on function public.start_negotiation(uuid,integer) from public,anon;
grant execute on function public.start_negotiation(uuid,integer) to authenticated;

create or replace function public.negotiation_action(p_id uuid,p_action text,p_rate bigint default null) returns public.negotiations
language plpgsql security definer set search_path='' as $$
declare n public.negotiations; u uuid := auth.uid(); owner uuid; s jsonb; price bigint; floor_rate bigint; offer bigint; asks int; approved_rate bigint; reason text; message text; final_rate bigint; new_status text;
begin
 if u is null then raise exception 'Sign-in required'; end if;
 select * into n from public.negotiations where id=p_id for update;
 if not found then raise exception 'Negotiation unavailable'; end if;
 select owner_id into owner from public.businesses where id=n.business_id;
 if u<>n.buyer_id and u<>owner then raise exception 'Negotiation unavailable'; end if;
 s:=n.state; price:=(s->>'list')::bigint; floor_rate:=(s->>'floor')::bigint; offer:=(s->>'offer')::bigint; asks:=(s->>'asks')::integer; new_status:=n.status;
 if p_action in ('offer','accept') then
  if u<>n.buyer_id or n.status<>'negotiating' then raise exception 'Buyer negotiation not open'; end if;
  if p_action='offer' then
   if p_rate is null or p_rate<1 or p_rate>price then raise exception 'Invalid counteroffer'; end if;
   asks:=asks+1;
   if p_rate<floor_rate then reason:='Below automatic price floor';
   elsif n.quantity<(s->>'moq')::integer then reason:='Below minimum order quantity';
   elsif n.quantity*p_rate>(s->>'threshold')::bigint then reason:='Above approval threshold';
   end if;
   if reason is not null then new_status:='pending'; s:=s||jsonb_build_object('pending',p_rate,'reason',reason); message:=reason||'; awaiting owner.';
   elsif asks<=2 then message:='List price held for the first two discount requests.';
   else offer:=greatest(p_rate,floor_rate,price-((price-floor_rate)*least(asks-2,4)/4)); message:='Counteroffer calculated within limits.';
   end if;
  else
   if n.quantity<(s->>'moq')::integer or n.quantity*offer>(s->>'threshold')::bigint then
    new_status:='pending'; s:=s||jsonb_build_object('pending',offer,'reason','Order requires owner approval'); message:='Order requires owner approval.';
   else final_rate:=offer; message:='Buyer accepted.';
   end if;
  end if;
 elsif p_action in ('approve','reject') then
  if u<>owner or n.status<>'pending' then raise exception 'Owner approval required'; end if;
  if p_action='approve' then final_rate:=(s->>'pending')::bigint; message:='Owner explicitly approved the requested exception.';
  else new_status:='negotiating'; message:='Owner rejected the request; negotiation may continue.'; s:=s-'pending'-'reason'; end if;
 else raise exception 'Invalid action'; end if;
 if final_rate is not null then
  update public.products set stock=stock-n.quantity where id=n.product_id and business_id=n.business_id and stock>=n.quantity;
  if not found then raise exception 'Inventory no longer available'; end if;
  insert into public.deals(negotiation_id,buyer_id,business_id,product_id,quantity,unit_price) values(n.id,n.buyer_id,n.business_id,n.product_id,n.quantity,final_rate::numeric/100);
  new_status:='closed'; s:=(s-'pending'-'reason')||jsonb_build_object('final',final_rate);
 end if;
 s:=s||jsonb_build_object('offer',offer,'asks',asks,'log',coalesce(s->'log','[]'::jsonb)||jsonb_build_array(message));
 update public.negotiations set state=s,status=new_status,updated_at=now() where id=n.id returning * into n;
 return n;
end; $$;
revoke execute on function public.negotiation_action(uuid,text,bigint) from public,anon;
grant execute on function public.negotiation_action(uuid,text,bigint) to authenticated;
commit;