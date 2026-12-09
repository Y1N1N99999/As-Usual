-- v0.4：一个号管全家、家人一起看、家庭版（兑换码 + 苹果内购 + 支付宝/微信支付）、额度。

-- ───────── 家人 ─────────
create table if not exists public.members(
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 20),
  relation text not null default '其他',
  color text not null default '#1E6A72',
  is_self boolean not null default false,
  created_at timestamptz not null default now()
);
create unique index if not exists one_self_member on public.members(owner) where is_self;
alter table public.members enable row level security;
revoke all on public.members from anon;
grant select,insert,update,delete on public.members to authenticated;

-- 家庭版
create table if not exists public.entitlements(
  user_id uuid primary key references auth.users(id) on delete cascade,
  until timestamptz not null,
  source text not null,
  updated_at timestamptz not null default now()
);
alter table public.entitlements enable row level security;
revoke all on public.entitlements from anon,authenticated;
grant select on public.entitlements to authenticated;
create policy ent_own on public.entitlements for select to authenticated using ((select auth.uid())=user_id);

create or replace function public.is_family(u uuid) returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from entitlements where user_id=u and until>now());
$$;

-- 家人一起看
create table if not exists public.shares(
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members(id) on delete cascade,
  owner uuid not null references auth.users(id) on delete cascade,
  grantee uuid references auth.users(id) on delete cascade,
  label text not null check (char_length(label) between 1 and 20),
  perm text not null check (perm in ('view','edit')),
  status text not null default 'pending' check (status in ('pending','active','revoked')),
  code text unique,
  code_expires timestamptz,
  notify boolean not null default true,
  remind boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.shares enable row level security;
revoke all on public.shares from anon;
grant select,update on public.shares to authenticated;
create policy shares_read on public.shares for select to authenticated using ((select auth.uid()) in (owner,grantee));
create policy shares_owner_update on public.shares for update to authenticated using ((select auth.uid())=owner) with check ((select auth.uid())=owner);

-- 访问规则：本人，或被邀请且对方家庭版仍有效。
create or replace function public.can_read_member(m uuid) returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from members where id=m and owner=auth.uid())
      or exists(select 1 from shares s join members mm on mm.id=s.member_id
                where s.member_id=m and s.grantee=auth.uid() and s.status='active' and is_family(mm.owner));
$$;
create or replace function public.can_edit_member(m uuid) returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from members where id=m and owner=auth.uid())
      or exists(select 1 from shares s join members mm on mm.id=s.member_id
                where s.member_id=m and s.grantee=auth.uid() and s.status='active' and s.perm='edit' and is_family(mm.owner));
$$;

create policy members_read on public.members for select to authenticated using (owner=(select auth.uid()) or public.can_read_member(id));
create policy members_insert on public.members for insert to authenticated with check (owner=(select auth.uid()));
create policy members_update on public.members for update to authenticated using (owner=(select auth.uid())) with check (owner=(select auth.uid()));
create policy members_delete on public.members for delete to authenticated using (owner=(select auth.uid()) and not is_self);

-- 免费版只能有“自己”；家庭版最多 6 位（含自己）。
create or replace function public.check_member_limit() returns trigger
language plpgsql security definer set search_path=public as $$
declare n int;
begin
  if new.is_self then return new; end if;
  if not is_family(new.owner) then raise exception 'family_required'; end if;
  select count(*) into n from members where owner=new.owner;
  if n>=6 then raise exception 'member_limit'; end if;
  return new;
end; $$;
drop trigger if exists member_limit on public.members;
create trigger member_limit before insert on public.members for each row execute function public.check_member_limit();

-- 登录后确保有“自己”这一位，返回其 id。
create or replace function public.ensure_self() returns uuid
language plpgsql security definer set search_path=public as $$
declare u uuid:=auth.uid(); m uuid;
begin
  if u is null then raise exception 'unauthorized'; end if;
  select id into m from members where owner=u and is_self;
  if m is null then insert into members(owner,name,relation,is_self) values(u,'我','本人',true) returning id into m; end if;
  return m;
end; $$;
revoke all on function public.ensure_self() from public;
grant execute on function public.ensure_self() to authenticated;

-- ───────── 记录按家人归属 ─────────
alter table public.records add column if not exists member_id uuid references public.members(id) on delete cascade;
-- 旧数据归到各自的“自己”名下。
insert into public.members(owner,name,relation,is_self)
  select distinct r.user_id,'我','本人',true from public.records r
  where not exists(select 1 from public.members m where m.owner=r.user_id and m.is_self);
update public.records r set member_id=m.id from public.members m where r.member_id is null and m.owner=r.user_id and m.is_self;
alter table public.records alter column member_id set not null;
create index if not exists records_member on public.records(member_id, kind);

-- 记录的 user_id 永远是这位家人的所有者，帮忙改的家人写入时自动改成所有者。
create or replace function public.set_record_owner() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  select owner into new.user_id from members where id=new.member_id;
  if new.user_id is null then raise exception 'member_not_found'; end if;
  return new;
end; $$;
drop trigger if exists record_owner on public.records;
create trigger record_owner before insert on public.records for each row execute function public.set_record_owner();

create or replace function public.bump_record() returns trigger language plpgsql set search_path=public as $$
begin
 if new.user_id<>old.user_id or new.id<>old.id or new.kind<>old.kind or new.member_id<>old.member_id then raise exception 'immutable fields'; end if;
 new.revision=old.revision+1;new.updated_at=now();return new;
end; $$;

drop policy if exists own_select on public.records;
drop policy if exists own_insert on public.records;
drop policy if exists own_update on public.records;
drop policy if exists own_delete on public.records;
create policy rec_select on public.records for select to authenticated using (public.can_read_member(member_id));
create policy rec_insert on public.records for insert to authenticated with check (public.can_edit_member(member_id));
create policy rec_update on public.records for update to authenticated using (public.can_edit_member(member_id)) with check (public.can_edit_member(member_id));
create policy rec_delete on public.records for delete to authenticated using (public.can_edit_member(member_id));

alter table public.records drop constraint if exists records_kind_check;
alter table public.records add constraint records_kind_check
  check (kind in ('doc','visit','reminder','note','question','med','claim','lab','image'));

-- ───────── 邀请 ─────────
create or replace function public.create_invite(p_member uuid, p_label text, p_perm text) returns text
language plpgsql security definer set search_path=public as $$
declare u uuid:=auth.uid(); c text;
begin
  if not exists(select 1 from members where id=p_member and owner=u) then raise exception 'not_owner'; end if;
  if not is_family(u) then raise exception 'family_required'; end if;
  if p_perm not in ('view','edit') then raise exception 'bad_perm'; end if;
  loop
    c:=lpad((floor(random()*1000000))::int::text,6,'0');
    exit when not exists(select 1 from shares where code=c);
  end loop;
  insert into shares(member_id,owner,label,perm,code,code_expires) values(p_member,u,left(p_label,20),p_perm,c,now()+interval '24 hours');
  return c;
end; $$;
create or replace function public.accept_invite(p_code text) returns text
language plpgsql security definer set search_path=public as $$
declare u uuid:=auth.uid(); s shares; n text;
begin
  select * into s from shares where code=p_code and status='pending' and code_expires>now() for update;
  if s.id is null then raise exception 'invalid_code'; end if;
  if s.owner=u then raise exception 'own_invite'; end if;
  update shares set grantee=u,status='active',code=null,code_expires=null where id=s.id;
  select name into n from members where id=s.member_id;
  return n;
end; $$;
revoke all on function public.create_invite(uuid,text,text) from public;
revoke all on function public.accept_invite(text) from public;
grant execute on function public.create_invite(uuid,text,text) to authenticated;
grant execute on function public.accept_invite(text) to authenticated;

-- ───────── 家人动态（App 内提醒） ─────────
create table if not exists public.activity(
  id bigint generated always as identity primary key,
  member_id uuid not null references public.members(id) on delete cascade,
  actor uuid references auth.users(id) on delete set null,
  kind text not null,
  title text not null,
  created_at timestamptz not null default now()
);
alter table public.activity enable row level security;
revoke all on public.activity from anon,authenticated;
grant select on public.activity to authenticated;
create policy activity_read on public.activity for select to authenticated using (public.can_read_member(member_id));
create or replace function public.log_activity() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  if new.kind in ('doc','visit') then
    insert into activity(member_id,actor,kind,title) values(new.member_id,auth.uid(),new.kind,left(coalesce(new.data->>'title',new.kind),40));
  end if;
  return new;
end; $$;
drop trigger if exists record_activity on public.records;
create trigger record_activity after insert on public.records for each row execute function public.log_activity();

-- ───────── 存储：路径 所有者/家人/文件 ─────────
drop policy if exists originals_select on storage.objects;
drop policy if exists originals_insert on storage.objects;
drop policy if exists originals_delete on storage.objects;
create or replace function public.storage_used(u uuid) returns bigint
language sql stable security definer set search_path=public,storage as $$
  select coalesce(sum((metadata->>'size')::bigint),0) from storage.objects
  where bucket_id='originals' and (storage.foldername(name))[1]=u::text;
$$;
create or replace function public.storage_limit(u uuid) returns bigint
language sql stable security definer set search_path=public as $$
  select case when is_family(u) then 20::bigint*1024*1024*1024 else 1::bigint*1024*1024*1024 end;
$$;
create or replace function public.path_member(name text) returns uuid
language sql immutable as $$
  select case when (storage.foldername(name))[2] ~ '^[0-9a-f-]{36}$' then ((storage.foldername(name))[2])::uuid end;
$$;
create policy originals_select on storage.objects for select to authenticated
  using (bucket_id='originals' and public.can_read_member(public.path_member(name)));
create policy originals_insert on storage.objects for insert to authenticated
  with check (bucket_id='originals' and public.can_edit_member(public.path_member(name))
    and (storage.foldername(name))[1]=(select owner::text from public.members where id=public.path_member(name))
    and public.storage_used(((storage.foldername(name))[1])::uuid) < public.storage_limit(((storage.foldername(name))[1])::uuid));
create policy originals_delete on storage.objects for delete to authenticated
  using (bucket_id='originals' and public.can_edit_member(public.path_member(name)));

-- ───────── AI 额度：识别报告 免费 30 份/月；看病录音 家庭版 20 次/月 ─────────
create or replace function public.claim_ai(p_kind text) returns boolean
language plpgsql security definer set search_path=public as $$
declare u uuid:=auth.uid(); fam boolean; h timestamptz:=date_trunc('hour',now()); mo timestamptz:=date_trunc('month',now());
  nh int; nm int; hl int; ml int;
begin
  if u is null then return false; end if;
  fam:=is_family(u);
  if p_kind='recognize' then hl:=30; ml:=case when fam then 1000000 else 30 end;
  elsif p_kind='visit' then hl:=6; ml:=case when fam then 20 else 0 end;
  else return false; end if;
  if ml=0 then return false; end if;
  select attempts into nh from ai_usage where user_id=u and kind=p_kind and bucket=h;
  select attempts into nm from ai_usage where user_id=u and kind=p_kind||':month' and bucket=mo;
  if coalesce(nh,0)>=hl or coalesce(nm,0)>=ml then return false; end if;
  insert into ai_usage values(u,p_kind,h,1) on conflict(user_id,kind,bucket) do update set attempts=ai_usage.attempts+1;
  insert into ai_usage values(u,p_kind||':month',mo,1) on conflict(user_id,kind,bucket) do update set attempts=ai_usage.attempts+1;
  return true;
end; $$;

create or replace function public.my_status() returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare u uuid:=auth.uid(); mo timestamptz:=date_trunc('month',now()); e entitlements; fam boolean;
begin
  if u is null then raise exception 'unauthorized'; end if;
  select * into e from entitlements where user_id=u;
  fam:=is_family(u);
  return jsonb_build_object(
    'family',fam,
    'until',e.until,
    'source',e.source,
    'ocr_used',coalesce((select attempts from ai_usage where user_id=u and kind='recognize:month' and bucket=mo),0),
    'ocr_limit',case when fam then null else 30 end,
    'visit_used',coalesce((select attempts from ai_usage where user_id=u and kind='visit:month' and bucket=mo),0),
    'visit_limit',case when fam then 20 else 0 end,
    'storage_used',storage_used(u),
    'storage_limit',storage_limit(u));
end; $$;
revoke all on function public.my_status() from public;
grant execute on function public.my_status() to authenticated;

-- ───────── 兑换码（保险公司客户、礼品卡、试用） ─────────
create table if not exists public.codes(
  code text primary key,
  days int not null check (days between 1 and 1100),
  source text not null check (source in ('insurer','gift','trial')),
  batch text,
  created_at timestamptz not null default now(),
  used_by uuid references auth.users(id) on delete set null,
  used_at timestamptz
);
alter table public.codes enable row level security;
revoke all on public.codes from anon,authenticated;

create or replace function public.grant_days(u uuid, d int, src text) returns timestamptz
language plpgsql security definer set search_path=public as $$
declare t timestamptz;
begin
  insert into entitlements(user_id,until,source) values(u,now()+make_interval(days=>d),src)
  on conflict(user_id) do update set until=greatest(entitlements.until,now())+make_interval(days=>d),source=src,updated_at=now()
  returning until into t;
  return t;
end; $$;
create or replace function public.set_until(u uuid, t timestamptz, src text) returns void
language sql security definer set search_path=public as $$
  insert into entitlements(user_id,until,source) values(u,t,src)
  on conflict(user_id) do update set until=greatest(entitlements.until,excluded.until),source=src,updated_at=now();
$$;
revoke all on function public.grant_days(uuid,int,text) from public,authenticated;
revoke all on function public.set_until(uuid,timestamptz,text) from public,authenticated;

create or replace function public.redeem_code(p_code text) returns timestamptz
language plpgsql security definer set search_path=public as $$
declare u uuid:=auth.uid(); c codes; t timestamptz;
begin
  if u is null then raise exception 'unauthorized'; end if;
  select * into c from codes where code=upper(trim(p_code)) for update;
  if c.code is null or c.used_by is not null then raise exception 'invalid_code'; end if;
  update codes set used_by=u,used_at=now() where code=c.code;
  t:=grant_days(u,c.days,'code:'||c.source);
  return t;
end; $$;
revoke all on function public.redeem_code(text) from public;
grant execute on function public.redeem_code(text) to authenticated;

-- 批量生成兑换码（在 SQL Editor 里由管理员执行，例如给保险公司 500 个一年码）：
-- select public.make_codes(500, 365, 'insurer', '某某保险-2026Q4');
create or replace function public.make_codes(n int, d int, src text, b text) returns setof text
language plpgsql security definer set search_path=public as $$
declare i int; c text;
begin
  for i in 1..n loop
    loop
      c:=upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
      exit when not exists(select 1 from codes where code=c);
    end loop;
    insert into codes(code,days,source,batch) values(c,d,src,b);
    return next c;
  end loop;
end; $$;
revoke all on function public.make_codes(int,int,text,text) from public,authenticated;

-- ───────── 订单 ─────────
create table if not exists public.orders(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  provider text not null check (provider in ('apple','alipay','wechat')),
  product text not null check (product in ('family_month','family_year','gift_year')),
  amount_fen int not null,
  status text not null default 'created' check (status in ('created','paid','failed')),
  provider_txn text unique,
  gift_code text,
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
alter table public.orders enable row level security;
revoke all on public.orders from anon,authenticated;
grant select on public.orders to authenticated;
create policy orders_own on public.orders for select to authenticated using ((select auth.uid())=user_id);

create table if not exists public.apple_subs(
  original_transaction_id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id text not null,
  expires_at timestamptz,
  env text not null,
  updated_at timestamptz not null default now()
);
alter table public.apple_subs enable row level security;
revoke all on public.apple_subs from anon,authenticated;

-- 实时同步家人和授权变化
alter publication supabase_realtime add table public.members;
alter publication supabase_realtime add table public.shares;

-- 云函数用服务端身份调用这几个函数（客户端不能调用）。
grant execute on function public.grant_days(uuid,int,text) to service_role;
grant execute on function public.set_until(uuid,timestamptz,text) to service_role;
grant execute on function public.make_codes(int,int,text,text) to service_role;

-- 付款成功后在一个事务里完成：锁订单、核对金额、开通或生成礼品码。重复通知只处理一次。
create or replace function public.fulfill_order(p_id uuid, p_fen int, p_txn text) returns text
language plpgsql security definer set search_path=public as $$
declare o orders; c text;
begin
  select * into o from orders where id=p_id for update;
  if o.id is null then raise exception 'order_not_found'; end if;
  if o.status='paid' then return coalesce(o.gift_code,''); end if;
  if o.amount_fen<>p_fen then raise exception 'amount_mismatch'; end if;
  if o.product='gift_year' then
    select make_codes into c from make_codes(1,365,'gift','order:'||o.id::text) limit 1;
  else
    perform grant_days(o.user_id, case o.product when 'family_month' then 30 else 365 end, o.provider);
  end if;
  update orders set status='paid',paid_at=now(),provider_txn=p_txn,gift_code=c where id=o.id;
  return coalesce(c,'');
end; $$;
revoke all on function public.fulfill_order(uuid,int,text) from public,authenticated;
grant execute on function public.fulfill_order(uuid,int,text) to service_role;
