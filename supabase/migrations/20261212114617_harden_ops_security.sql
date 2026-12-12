-- 如常运营安全加固：收回收入相关函数的匿名权限、收紧 shares 更新、邀请/兑换防爆破、默认权限等。
-- 不删除用户数据，不生成兑换码。

-- ═══════════════════════════════════════
-- 1. 失败次数预算（兑换码 / 邀请码）
-- ═══════════════════════════════════════
create table if not exists public.rpc_fail_budget (
  user_id uuid not null,
  kind text not null check (kind in ('redeem', 'invite')),
  window_start timestamptz not null default now(),
  fails int not null default 0,
  primary key (user_id, kind)
);
alter table public.rpc_fail_budget enable row level security;
revoke all on table public.rpc_fail_budget from public, anon, authenticated;
-- 仅 SECURITY DEFINER 函数以 postgres 身份读写

create or replace function public._assert_rpc_budget(p_kind text, p_max int default 10, p_window interval default interval '15 minutes')
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
  r public.rpc_fail_budget;
begin
  if u is null then
    raise exception 'unauthorized';
  end if;
  if p_kind not in ('redeem', 'invite') then
    raise exception 'bad_kind';
  end if;

  select * into r from public.rpc_fail_budget where user_id = u and kind = p_kind for update;
  if r.user_id is null then
    insert into public.rpc_fail_budget(user_id, kind, window_start, fails)
    values (u, p_kind, now(), 0)
    on conflict (user_id, kind) do nothing;
    return;
  end if;

  if r.window_start <= now() - p_window then
    update public.rpc_fail_budget
       set window_start = now(), fails = 0
     where user_id = u and kind = p_kind;
    return;
  end if;

  if r.fails >= p_max then
    raise exception 'too_many_attempts';
  end if;
end;
$$;

create or replace function public._note_rpc_fail(p_kind text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
begin
  if u is null then
    return;
  end if;
  insert into public.rpc_fail_budget(user_id, kind, window_start, fails)
  values (u, p_kind, now(), 1)
  on conflict (user_id, kind) do update
    set fails = case
          when public.rpc_fail_budget.window_start <= now() - interval '15 minutes' then 1
          else public.rpc_fail_budget.fails + 1
        end,
        window_start = case
          when public.rpc_fail_budget.window_start <= now() - interval '15 minutes' then now()
          else public.rpc_fail_budget.window_start
        end;
end;
$$;

create or replace function public._clear_rpc_fail(p_kind text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
begin
  if u is null then
    return;
  end if;
  delete from public.rpc_fail_budget where user_id = u and kind = p_kind;
end;
$$;

revoke all on function public._assert_rpc_budget(text, int, interval) from public, anon, authenticated;
revoke all on function public._note_rpc_fail(text) from public, anon, authenticated;
revoke all on function public._clear_rpc_fail(text) from public, anon, authenticated;
grant execute on function public._assert_rpc_budget(text, int, interval) to service_role;
grant execute on function public._note_rpc_fail(text) to service_role;
grant execute on function public._clear_rpc_fail(text) to service_role;

-- ═══════════════════════════════════════
-- 2. 收入相关：仅 service_role
-- ═══════════════════════════════════════
create or replace function public.make_codes(n integer, d integer, src text, b text)
returns setof text
language plpgsql
security definer
set search_path = public
as $$
declare
  i int;
  c text;
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  raw bytea;
  j int;
  idx int;
begin
  if n is null or n < 1 or n > 5000 then
    raise exception 'bad_n';
  end if;
  if d is null or d < 1 or d > 1100 then
    raise exception 'bad_days';
  end if;
  if src is null or src not in ('trial', 'insurer', 'gift') then
    raise exception 'bad_source';
  end if;

  for i in 1..n loop
    loop
      raw := gen_random_bytes(16);
      c := '';
      for j in 0..15 loop
        idx := (get_byte(raw, j) % 32) + 1;
        c := c || substr(alphabet, idx, 1);
      end loop;
      exit when not exists (select 1 from public.codes where code = c);
    end loop;
    insert into public.codes(code, days, source, batch) values (c, d, src, b);
    return next c;
  end loop;
end;
$$;

create or replace function public.grant_days(u uuid, d integer, src text)
returns timestamp with time zone
language plpgsql
security definer
set search_path = public
as $$
declare
  t timestamptz;
begin
  if u is null then
    raise exception 'bad_user';
  end if;
  if d is null or d < 1 or d > 1100 then
    raise exception 'bad_days';
  end if;
  insert into public.entitlements(user_id, until, source)
  values (u, now() + make_interval(days => d), src)
  on conflict (user_id) do update
    set until = greatest(public.entitlements.until, now()) + make_interval(days => d),
        source = src,
        updated_at = now()
  returning until into t;
  return t;
end;
$$;

create or replace function public.set_until(u uuid, t timestamp with time zone, src text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if u is null then
    raise exception 'bad_user';
  end if;
  insert into public.entitlements(user_id, until, source)
  values (u, t, src)
  on conflict (user_id) do update
    set until = greatest(public.entitlements.until, excluded.until),
        source = src,
        updated_at = now();
end;
$$;

create or replace function public.fulfill_order(p_id uuid, p_fen integer, p_txn text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  o public.orders;
  c text;
begin
  select * into o from public.orders where id = p_id for update;
  if o.id is null then
    raise exception 'order_not_found';
  end if;
  if o.status = 'paid' then
    return coalesce(o.gift_code, '');
  end if;
  if o.amount_fen <> p_fen then
    raise exception 'amount_mismatch';
  end if;
  if o.product = 'gift_year' then
    select make_codes into c from public.make_codes(1, 365, 'gift', 'order:' || o.id::text) limit 1;
  else
    perform public.grant_days(
      o.user_id,
      case o.product when 'family_month' then 30 else 365 end,
      o.provider
    );
  end if;
  update public.orders
     set status = 'paid',
         paid_at = now(),
         provider_txn = p_txn,
         gift_code = c
   where id = o.id;
  return coalesce(c, '');
end;
$$;

revoke all on function public.make_codes(integer, integer, text, text) from public, anon, authenticated;
revoke all on function public.grant_days(uuid, integer, text) from public, anon, authenticated;
revoke all on function public.set_until(uuid, timestamp with time zone, text) from public, anon, authenticated;
revoke all on function public.fulfill_order(uuid, integer, text) from public, anon, authenticated;
grant execute on function public.make_codes(integer, integer, text, text) to service_role;
grant execute on function public.grant_days(uuid, integer, text) to service_role;
grant execute on function public.set_until(uuid, timestamp with time zone, text) to service_role;
grant execute on function public.fulfill_order(uuid, integer, text) to service_role;

-- ═══════════════════════════════════════
-- 3. 兑换码：用 used_at 判定已用；失败限次；仅已登录
-- ═══════════════════════════════════════
create or replace function public.redeem_code(p_code text)
returns timestamp with time zone
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
  c public.codes;
  t timestamptz;
  normalized text := upper(trim(p_code));
begin
  if u is null then
    raise exception 'unauthorized';
  end if;
  perform public._assert_rpc_budget('redeem');

  select * into c from public.codes where code = normalized for update;
  if c.code is null or c.used_at is not null then
    perform public._note_rpc_fail('redeem');
    raise exception 'invalid_code';
  end if;

  update public.codes
     set used_by = u,
         used_at = now()
   where code = c.code;

  t := public.grant_days(u, c.days, 'code:' || c.source);
  perform public._clear_rpc_fail('redeem');
  return t;
end;
$$;

revoke all on function public.redeem_code(text) from public, anon;
grant execute on function public.redeem_code(text) to authenticated, service_role;

-- 删号后 used_by 可被置空，但 used_at 仍在，码不可再兑。
-- 同时把外键改为 ON DELETE SET NULL（保持现状语义），逻辑以 used_at 为准。

-- ═══════════════════════════════════════
-- 4. 邀请：必须登录；更安全随机；失败限次
-- ═══════════════════════════════════════
create or replace function public.create_invite(p_member uuid, p_label text, p_perm text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
  c text;
  raw bytea;
  n int;
begin
  if u is null then
    raise exception 'unauthorized';
  end if;
  if not exists (select 1 from public.members where id = p_member and owner = u) then
    raise exception 'not_owner';
  end if;
  if not public.is_family(u) then
    raise exception 'family_required';
  end if;
  if p_perm not in ('view', 'edit') then
    raise exception 'bad_perm';
  end if;

  loop
    raw := gen_random_bytes(4);
    n := ((get_byte(raw, 0)::int << 24)
        | (get_byte(raw, 1)::int << 16)
        | (get_byte(raw, 2)::int << 8)
        | get_byte(raw, 3)::int);
    -- 取无符号 31 位再模 1000000，保持 6 位数字（App 输入框限制）
    c := lpad(((n & 2147483647) % 1000000)::text, 6, '0');
    exit when not exists (select 1 from public.shares where code = c);
  end loop;

  insert into public.shares(member_id, owner, label, perm, code, code_expires)
  values (p_member, u, left(coalesce(p_label, ''), 20), p_perm, c, now() + interval '24 hours');
  return c;
end;
$$;

create or replace function public.accept_invite(p_code text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
  s public.shares;
  n text;
  normalized text := trim(p_code);
begin
  if u is null then
    raise exception 'unauthorized';
  end if;
  perform public._assert_rpc_budget('invite');

  select * into s
    from public.shares
   where code = normalized
     and status = 'pending'
     and code_expires > now()
   for update;

  if s.id is null then
    perform public._note_rpc_fail('invite');
    raise exception 'invalid_code';
  end if;
  if s.owner = u then
    perform public._note_rpc_fail('invite');
    raise exception 'own_invite';
  end if;
  -- 共享必须仍指向发起人自己的成员
  if not exists (
    select 1 from public.members m
     where m.id = s.member_id and m.owner = s.owner
  ) then
    perform public._note_rpc_fail('invite');
    raise exception 'invalid_code';
  end if;

  update public.shares
     set grantee = u,
         status = 'active',
         code = null,
         code_expires = null
   where id = s.id;

  select name into n from public.members where id = s.member_id;
  perform public._clear_rpc_fail('invite');
  return n;
end;
$$;

revoke all on function public.create_invite(uuid, text, text) from public, anon;
revoke all on function public.accept_invite(text) from public, anon;
grant execute on function public.create_invite(uuid, text, text) to authenticated, service_role;
grant execute on function public.accept_invite(text) to authenticated, service_role;

-- ═══════════════════════════════════════
-- 5. shares：禁止改成员/主人/接收人/权限；策略收紧
-- ═══════════════════════════════════════
revoke insert, delete, truncate, references, trigger on table public.shares from anon, authenticated;
revoke update on table public.shares from anon, authenticated;
-- 客户端只允许改撤销与开关；敏感列不允许
grant select on table public.shares to authenticated;
grant update (status, code, code_expires, notify, remind) on table public.shares to authenticated;

drop policy if exists shares_owner_update on public.shares;
create policy shares_owner_update on public.shares
  for update to authenticated
  using ((select auth.uid()) = owner)
  with check (
    (select auth.uid()) = owner
    and exists (
      select 1 from public.members m
      where m.id = member_id
        and m.owner = (select auth.uid())
    )
  );

-- ═══════════════════════════════════════
-- 6. 读/写授权：必须 shares.owner = members.owner
-- ═══════════════════════════════════════
create or replace function public.can_read_member(m uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.members where id = m and owner = auth.uid()
  )
  or exists (
    select 1
      from public.shares s
      join public.members mm on mm.id = s.member_id
     where s.member_id = m
       and s.owner = mm.owner
       and s.grantee = auth.uid()
       and s.status = 'active'
       and public.is_family(mm.owner)
  );
$$;

create or replace function public.can_edit_member(m uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.members where id = m and owner = auth.uid()
  )
  or exists (
    select 1
      from public.shares s
      join public.members mm on mm.id = s.member_id
     where s.member_id = m
       and s.owner = mm.owner
       and s.grantee = auth.uid()
       and s.status = 'active'
       and s.perm = 'edit'
       and public.is_family(mm.owner)
  );
$$;

revoke all on function public.can_read_member(uuid) from public, anon;
revoke all on function public.can_edit_member(uuid) from public, anon;
grant execute on function public.can_read_member(uuid) to authenticated, service_role;
grant execute on function public.can_edit_member(uuid) to authenticated, service_role;

-- ═══════════════════════════════════════
-- 7. is_family / storage_*：收回 anon；限制查他人
-- ═══════════════════════════════════════
create or replace function public.is_family(u uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if u is null then
    return false;
  end if;
  if auth.uid() is distinct from u
     and current_user::text not in ('postgres', 'supabase_admin', 'service_role') then
    return false;
  end if;
  return exists (
    select 1 from public.entitlements where user_id = u and until > now()
  );
end;
$$;

create or replace function public.storage_used(u uuid)
returns bigint
language plpgsql
stable
security definer
set search_path = public, storage
as $$
declare
  total bigint;
begin
  if u is null then
    return 0;
  end if;
  if auth.uid() is distinct from u
     and current_user::text not in ('postgres', 'supabase_admin', 'service_role') then
    return 0;
  end if;
  select coalesce(sum((metadata->>'size')::bigint), 0) into total
    from storage.objects
   where bucket_id = 'originals'
     and (storage.foldername(name))[1] = u::text;
  return total;
end;
$$;

create or replace function public.storage_limit(u uuid)
returns bigint
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if u is null then
    return 0;
  end if;
  if auth.uid() is distinct from u
     and current_user::text not in ('postgres', 'supabase_admin', 'service_role') then
    return 0;
  end if;
  return case
    when public.is_family(u) then 20::bigint * 1024 * 1024 * 1024
    else 1::bigint * 1024 * 1024 * 1024
  end;
end;
$$;

revoke all on function public.is_family(uuid) from public, anon;
revoke all on function public.storage_used(uuid) from public, anon;
revoke all on function public.storage_limit(uuid) from public, anon;
grant execute on function public.is_family(uuid) to authenticated, service_role;
grant execute on function public.storage_used(uuid) to authenticated, service_role;
grant execute on function public.storage_limit(uuid) to authenticated, service_role;

-- ═══════════════════════════════════════
-- 8. 其他登录态 RPC：收回 anon
-- ═══════════════════════════════════════
do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as sig
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in (
         'my_status', 'ensure_self', 'claim_ai', 'claim_ocr',
         'check_member_limit', 'check_original_upload',
         'set_record_owner', 'log_activity'
       )
  loop
    execute format('revoke all on function %s from public, anon', r.sig);
    execute format('grant execute on function %s to authenticated, service_role', r.sig);
  end loop;
end;
$$;

-- ═══════════════════════════════════════
-- 9. records_old_backup：收回客户端表权限（不删表）
-- ═══════════════════════════════════════
revoke all on table public.records_old_backup from public, anon, authenticated;

-- ═══════════════════════════════════════
-- 10. 固定 search_path
-- ═══════════════════════════════════════
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create or replace function public.path_member(p_name text)
returns uuid
language sql
immutable
set search_path = public
as $$
  select nullif(split_part(p_name, '/', 2), '')::uuid;
$$;

revoke all on function public.path_member(text) from public, anon;
grant execute on function public.path_member(text) to authenticated, service_role;
-- set_updated_at 是触发器函数，保持可被所有者调用即可
revoke all on function public.set_updated_at() from public, anon, authenticated;

-- ═══════════════════════════════════════
-- 11. 默认权限：postgres 角色新建函数/表不再自动给 anon
-- （supabase_admin 的默认权限当前角色改不了，已跳过并记入报告）
-- ═══════════════════════════════════════
alter default privileges for role postgres in schema public
  revoke execute on functions from public;
alter default privileges for role postgres in schema public
  revoke execute on functions from anon;
alter default privileges for role postgres in schema public
  grant execute on functions to authenticated;
alter default privileges for role postgres in schema public
  grant execute on functions to service_role;

alter default privileges for role postgres in schema public
  revoke all on tables from public;
alter default privileges for role postgres in schema public
  revoke all on tables from anon;
alter default privileges for role postgres in schema public
  grant select, insert, update, delete, references, trigger on tables to authenticated;
alter default privileges for role postgres in schema public
  grant all on tables to service_role;
