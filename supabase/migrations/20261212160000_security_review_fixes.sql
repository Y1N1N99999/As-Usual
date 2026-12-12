-- 安全审查修复（只改源码，不在此文件里对线上库做任何操作）。
-- 额度按页原子扣减；家庭识别不再是 1000000；失败次数随事务提交；
-- 到期后不能读写非本人成员；撤销的共享不能再打开；录音对象随记录删除；
-- 新表默认不对 authenticated 开放；path_member 遇到非法片段返回 null。

-- ═══════════════════════════════════════
-- 1. 以后新建的表不再默认对 authenticated 开放
--    已有表的授权不动。
-- ═══════════════════════════════════════
alter default privileges for role postgres in schema public
  revoke select, insert, update, delete, references, trigger, truncate on tables from authenticated;

-- ═══════════════════════════════════════
-- 2. 短信钩子的手机号额度（不存明文号码）
-- ═══════════════════════════════════════
create table if not exists public.sms_send_budget (
  phone_hash text primary key,
  window_start timestamptz not null default now(),
  last_sent timestamptz not null default now(),
  sends int not null default 0
);
alter table public.sms_send_budget enable row level security;
revoke all on table public.sms_send_budget from public, anon, authenticated;

create or replace function public.claim_sms_send(p_hash text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.sms_send_budget;
begin
  if p_hash is null or length(p_hash) < 32 then
    return false;
  end if;
  insert into public.sms_send_budget(phone_hash, window_start, last_sent, sends)
  values (p_hash, now(), now() - interval '1 hour', 0)
  on conflict (phone_hash) do nothing;

  select * into r from public.sms_send_budget where phone_hash = p_hash for update;
  if r.window_start <= now() - interval '1 hour' then
    update public.sms_send_budget
       set window_start = now(), last_sent = now(), sends = 1
     where phone_hash = p_hash;
    return true;
  end if;
  if r.sends >= 5 or r.last_sent > now() - interval '60 seconds' then
    return false;
  end if;
  update public.sms_send_budget
     set sends = sends + 1, last_sent = now()
   where phone_hash = p_hash;
  return true;
end;
$$;

revoke all on function public.claim_sms_send(text) from public, anon, authenticated;
grant execute on function public.claim_sms_send(text) to service_role;

-- ═══════════════════════════════════════
-- 3. 家庭资格与空间：内部函数不做“当前用户”判断
--    对外函数只回答调用者自己的数据。
-- ═══════════════════════════════════════
create or replace function public._is_family(u uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select u is not null and exists (
    select 1 from public.entitlements where user_id = u and until > now()
  );
$$;

create or replace function public._storage_used(u uuid)
returns bigint
language sql
stable
security definer
set search_path = public, storage
as $$
  select case
    when u is null then 0::bigint
    else coalesce((
      select sum((metadata->>'size')::bigint)
        from storage.objects
       where bucket_id = 'originals'
         and (storage.foldername(name))[1] = u::text
    ), 0)::bigint
  end;
$$;

create or replace function public._storage_limit(u uuid)
returns bigint
language sql
stable
security definer
set search_path = public
as $$
  select case
    when u is null then 0::bigint
    when public._is_family(u) then 20::bigint * 1024 * 1024 * 1024
    else 1::bigint * 1024 * 1024 * 1024
  end;
$$;

revoke all on function public._is_family(uuid) from public, anon, authenticated;
revoke all on function public._storage_used(uuid) from public, anon, authenticated;
revoke all on function public._storage_limit(uuid) from public, anon, authenticated;
grant execute on function public._is_family(uuid) to service_role;
grant execute on function public._storage_used(uuid) to service_role;
grant execute on function public._storage_limit(uuid) to service_role;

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
  -- 登录用户只能问自己。service_role 供云函数使用。
  if auth.role() is distinct from 'service_role' and auth.uid() is distinct from u then
    return false;
  end if;
  return public._is_family(u);
end;
$$;

create or replace function public.storage_used(u uuid)
returns bigint
language plpgsql
stable
security definer
set search_path = public, storage
as $$
begin
  if u is null then
    return 0;
  end if;
  if auth.role() is distinct from 'service_role' and auth.uid() is distinct from u then
    return 0;
  end if;
  return public._storage_used(u);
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
  if auth.role() is distinct from 'service_role' and auth.uid() is distinct from u then
    return 0;
  end if;
  return public._storage_limit(u);
end;
$$;

revoke all on function public.is_family(uuid) from public, anon;
revoke all on function public.storage_used(uuid) from public, anon;
revoke all on function public.storage_limit(uuid) from public, anon;
grant execute on function public.is_family(uuid) to authenticated, service_role;
grant execute on function public.storage_used(uuid) to authenticated, service_role;
grant execute on function public.storage_limit(uuid) to authenticated, service_role;

-- ═══════════════════════════════════════
-- 4. 非本人成员必须仍有家庭版。本人那一条不受影响。
-- ═══════════════════════════════════════
create or replace function public.can_read_member(m uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.members
     where id = m
       and owner = (select auth.uid())
       and (is_self or public._is_family((select auth.uid())))
  )
  or exists (
    select 1
      from public.shares s
      join public.members mm on mm.id = s.member_id
     where s.member_id = m
       and s.owner = mm.owner
       and s.grantee = (select auth.uid())
       and s.status = 'active'
       and public._is_family(mm.owner)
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
    select 1 from public.members
     where id = m
       and owner = (select auth.uid())
       and (is_self or public._is_family((select auth.uid())))
  )
  or exists (
    select 1
      from public.shares s
      join public.members mm on mm.id = s.member_id
     where s.member_id = m
       and s.owner = mm.owner
       and s.grantee = (select auth.uid())
       and s.status = 'active'
       and s.perm = 'edit'
       and public._is_family(mm.owner)
  );
$$;

revoke all on function public.can_read_member(uuid) from public, anon;
revoke all on function public.can_edit_member(uuid) from public, anon;
grant execute on function public.can_read_member(uuid) to authenticated, service_role;
grant execute on function public.can_edit_member(uuid) to authenticated, service_role;

drop policy if exists members_read on public.members;
create policy members_read on public.members
  for select to authenticated
  using (public.can_read_member(id));

drop policy if exists members_update on public.members;
create policy members_update on public.members
  for update to authenticated
  using (
    owner = (select auth.uid())
    and public.can_edit_member(id)
  )
  with check (
    owner = (select auth.uid())
    and public.can_edit_member(id)
  );

drop policy if exists members_delete on public.members;
create policy members_delete on public.members
  for delete to authenticated
  using (
    owner = (select auth.uid())
    and not is_self
    and public.can_edit_member(id)
  );

create or replace function public.check_member_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  n int;
begin
  if new.is_self then
    return new;
  end if;
  if not public._is_family(new.owner) then
    raise exception 'family_required';
  end if;
  select count(*) into n from public.members where owner = new.owner;
  if n >= 6 then
    raise exception 'member_limit';
  end if;
  return new;
end;
$$;

-- ═══════════════════════════════════════
-- 5. 原件额度：策略不再直接拿别人的 storage_used
-- ═══════════════════════════════════════
create or replace function public.original_bytes_fit(p_member_id uuid, p_extra bigint)
returns boolean
language plpgsql
stable
security definer
set search_path = public, storage
as $$
declare
  v_owner uuid;
begin
  if p_member_id is null or p_extra is null or p_extra < 0 then
    return false;
  end if;
  if (select auth.uid()) is null then
    return false;
  end if;
  select m.owner into v_owner from public.members m where m.id = p_member_id;
  if v_owner is null or not public.can_edit_member(p_member_id) then
    return false;
  end if;
  return public._storage_used(v_owner) + p_extra <= public._storage_limit(v_owner);
end;
$$;

revoke all on function public.original_bytes_fit(uuid, bigint) from public, anon;
grant execute on function public.original_bytes_fit(uuid, bigint) to authenticated, service_role;

drop policy if exists originals_insert on storage.objects;
create policy originals_insert on storage.objects
for insert to authenticated
with check (
  bucket_id = 'originals'
  and public.can_edit_member(public.path_member(storage.objects.name))
  and (storage.foldername(storage.objects.name))[1] = (
    select m.owner::text
    from public.members as m
    where m.id = public.path_member(storage.objects.name)
  )
  and coalesce(storage.objects.metadata->>'size', '') ~ '^[0-9]+$'
  and public.original_bytes_fit(
    public.path_member(storage.objects.name),
    (storage.objects.metadata->>'size')::bigint
  )
);

create or replace function public.check_original_upload(p_member_id uuid, p_size bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, storage
as $$
declare
  v_owner uuid;
  v_used bigint;
  v_limit bigint;
begin
  if auth.uid() is null then
    raise exception using errcode = '28000', message = 'unauthorized';
  end if;
  if p_size is null or p_size <= 0 then
    raise exception using errcode = '22023', message = 'invalid_file_size';
  end if;
  select m.owner into v_owner from public.members as m where m.id = p_member_id;
  if v_owner is null or not public.can_edit_member(p_member_id) then
    raise exception using errcode = '42501', message = 'upload_permission_denied';
  end if;
  v_used := public._storage_used(v_owner);
  v_limit := public._storage_limit(v_owner);
  return jsonb_build_object(
    'allowed', (v_used + p_size) <= v_limit,
    'used', v_used,
    'limit', v_limit,
    'remaining', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.check_original_upload(uuid, bigint) from public, anon;
grant execute on function public.check_original_upload(uuid, bigint) to authenticated, service_role;

-- ═══════════════════════════════════════
-- 6. 路径第二段不是 uuid 时返回 null，策略据此拒绝，而不是让查询失败
-- ═══════════════════════════════════════
create or replace function public.path_member(p_name text)
returns uuid
language plpgsql
immutable
set search_path = public
as $$
declare
  seg text;
begin
  seg := split_part(regexp_replace(coalesce(p_name, ''), '^/+', ''), '/', 2);
  if seg !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return null;
  end if;
  return seg::uuid;
exception
  when invalid_text_representation then
    return null;
end;
$$;

revoke all on function public.path_member(text) from public, anon;
grant execute on function public.path_member(text) to authenticated, service_role;

-- ═══════════════════════════════════════
-- 7. 额度：锁住同一用户的计数，按实际页数扣；家庭版每月 600 页
--    整理、起草、扩展各有上限，不占用看病录音的 20 次。
-- ═══════════════════════════════════════
drop function if exists public.claim_ai(text);

create or replace function public.claim_ai(p_kind text, p_units integer default 1)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
  fam boolean;
  h timestamptz := date_trunc('hour', now());
  mo timestamptz := date_trunc('month', now());
  hl int;
  ml int;
  nh int;
  nm int;
  hour_kind text;
  month_kind text;
begin
  if u is null then
    return false;
  end if;
  if p_units is null or p_units < 1 then
    return false;
  end if;
  if p_kind = 'recognize' then
    if p_units > 80 then
      return false;
    end if;
  elsif p_units <> 1 then
    return false;
  end if;

  perform pg_advisory_xact_lock(hashtextextended(u::text, 0), hashtextextended(coalesce(p_kind, ''), 0));

  fam := public._is_family(u);
  if p_kind = 'recognize' then
    hl := 30;
    ml := case when fam then 600 else 30 end;
  elsif p_kind = 'visit' then
    hl := 6;
    ml := 20;
  elsif p_kind = 'summarize' then
    hl := 6;
    ml := 20;
  elsif p_kind = 'prepare' then
    hl := 12;
    ml := 60;
  elsif p_kind = 'expand' then
    hl := 30;
    ml := 120;
  else
    return false;
  end if;

  hour_kind := p_kind;
  month_kind := p_kind || ':month';

  insert into public.ai_usage(user_id, kind, bucket, attempts)
  values (u, hour_kind, h, 0)
  on conflict (user_id, kind, bucket) do nothing;
  insert into public.ai_usage(user_id, kind, bucket, attempts)
  values (u, month_kind, mo, 0)
  on conflict (user_id, kind, bucket) do nothing;

  select attempts into nh
    from public.ai_usage
   where user_id = u and kind = hour_kind and bucket = h
   for update;
  select attempts into nm
    from public.ai_usage
   where user_id = u and kind = month_kind and bucket = mo
   for update;

  if coalesce(nh, 0) + p_units > hl or coalesce(nm, 0) + p_units > ml then
    return false;
  end if;

  update public.ai_usage
     set attempts = attempts + p_units
   where user_id = u and kind = hour_kind and bucket = h;
  update public.ai_usage
     set attempts = attempts + p_units
   where user_id = u and kind = month_kind and bucket = mo;
  return true;
end;
$$;

revoke all on function public.claim_ai(text, integer) from public, anon;
grant execute on function public.claim_ai(text, integer) to authenticated, service_role;

create or replace function public.my_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
  mo timestamptz := date_trunc('month', now());
  e public.entitlements;
  fam boolean;
begin
  if u is null then
    raise exception 'unauthorized';
  end if;
  select * into e from public.entitlements where user_id = u;
  fam := public._is_family(u);
  return jsonb_build_object(
    'family', fam,
    'until', e.until,
    'source', e.source,
    'ocr_used', coalesce((select attempts from public.ai_usage where user_id = u and kind = 'recognize:month' and bucket = mo), 0),
    'ocr_limit', case when fam then 600 else 30 end,
    'visit_used', coalesce((select attempts from public.ai_usage where user_id = u and kind = 'visit:month' and bucket = mo), 0),
    'visit_limit', 20,
    'summarize_used', coalesce((select attempts from public.ai_usage where user_id = u and kind = 'summarize:month' and bucket = mo), 0),
    'summarize_limit', 20,
    'prepare_used', coalesce((select attempts from public.ai_usage where user_id = u and kind = 'prepare:month' and bucket = mo), 0),
    'prepare_limit', 60,
    'expand_used', coalesce((select attempts from public.ai_usage where user_id = u and kind = 'expand:month' and bucket = mo), 0),
    'expand_limit', 120,
    'storage_used', public._storage_used(u),
    'storage_limit', public._storage_limit(u)
  );
end;
$$;

revoke all on function public.my_status() from public, anon;
grant execute on function public.my_status() to authenticated, service_role;

-- ═══════════════════════════════════════
-- 8. 邀请码 / 兑换码失败次数必须留下。
--    预期失败不再 raise，否则同一事务会把计数回滚。
--    邀请码仍是 6 位：输入框写死 6 位，加长会使已经发出的码对不上。
-- ═══════════════════════════════════════
drop function if exists public.redeem_code(text);
drop function if exists public.accept_invite(text);

create or replace function public.redeem_code(p_code text)
returns jsonb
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
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  update public.codes
     set used_by = u,
         used_at = now()
   where code = c.code;

  t := public.grant_days(u, c.days, 'code:' || c.source);
  perform public._clear_rpc_fail('redeem');
  return jsonb_build_object('ok', true, 'until', t);
end;
$$;

create or replace function public.accept_invite(p_code text)
returns jsonb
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
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  if s.owner = u then
    perform public._note_rpc_fail('invite');
    return jsonb_build_object('ok', false, 'error', 'own_invite');
  end if;
  if not exists (
    select 1 from public.members m
     where m.id = s.member_id and m.owner = s.owner
  ) then
    perform public._note_rpc_fail('invite');
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;

  update public.shares
     set grantee = u,
         status = 'active',
         code = null,
         code_expires = null
   where id = s.id;

  select name into n from public.members where id = s.member_id;
  perform public._clear_rpc_fail('invite');
  return jsonb_build_object('ok', true, 'name', n);
end;
$$;

revoke all on function public.redeem_code(text) from public, anon;
revoke all on function public.accept_invite(text) from public, anon;
grant execute on function public.redeem_code(text) to authenticated, service_role;
grant execute on function public.accept_invite(text) to authenticated, service_role;

-- ═══════════════════════════════════════
-- 9. 已撤销的共享不能再改回可用。撤销或失去编辑权时删掉帮手留下的录音。
-- ═══════════════════════════════════════
create or replace function public._delete_recording_object(p_path text)
returns void
language plpgsql
security definer
set search_path = public, storage
as $$
begin
  if p_path is null or p_path !~ '^[0-9a-fA-F-]{36}/[^/]+$' then
    return;
  end if;
  delete from storage.objects
   where bucket_id = 'recordings'
     and name = p_path;
end;
$$;

revoke all on function public._delete_recording_object(text) from public, anon, authenticated;

create or replace function public.shares_guard()
returns trigger
language plpgsql
security definer
set search_path = public, storage
as $$
declare
  audio text;
begin
  if old.status = 'revoked'
     and (new.status is distinct from 'revoked' or new.code is not null) then
    raise exception 'share_revoked';
  end if;

  if old.grantee is not null
     and old.perm = 'edit'
     and (
       new.status = 'revoked'
       or new.perm is distinct from 'edit'
       or new.grantee is distinct from old.grantee
     ) then
    for audio in
      select r.data->>'audio_path'
        from public.records r
       where r.member_id = old.member_id
         and coalesce(r.data->>'audio_path', '') like old.grantee::text || '/%'
    loop
      perform public._delete_recording_object(audio);
    end loop;
  end if;
  return new;
end;
$$;

drop trigger if exists shares_guard on public.shares;
create trigger shares_guard
  before update on public.shares
  for each row execute function public.shares_guard();

revoke all on function public.shares_guard() from public, anon, authenticated;

-- ═══════════════════════════════════════
-- 10. 删笔记或成员时删掉 audio_path 指向的录音。理赔记录必须有家庭版。
-- ═══════════════════════════════════════
create or replace function public.records_delete_audio()
returns trigger
language plpgsql
security definer
set search_path = public, storage
as $$
begin
  if tg_op = 'UPDATE' then
    if old.data->>'audio_path' is distinct from new.data->>'audio_path' then
      perform public._delete_recording_object(old.data->>'audio_path');
    end if;
    return new;
  end if;
  perform public._delete_recording_object(old.data->>'audio_path');
  return old;
end;
$$;

drop trigger if exists records_delete_audio on public.records;
drop trigger if exists records_delete_audio_upd on public.records;
create trigger records_delete_audio
  before delete on public.records
  for each row execute function public.records_delete_audio();
create trigger records_delete_audio_upd
  before update of data on public.records
  for each row execute function public.records_delete_audio();

revoke all on function public.records_delete_audio() from public, anon, authenticated;

create or replace function public.records_require_family_claim()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.kind = 'claim' and not public._is_family(auth.uid()) then
    raise exception 'family_required';
  end if;
  return new;
end;
$$;

drop trigger if exists records_require_family_claim on public.records;
create trigger records_require_family_claim
  before insert or update of kind on public.records
  for each row execute function public.records_require_family_claim();

revoke all on function public.records_require_family_claim() from public, anon, authenticated;

create or replace function public.assert_claims_access()
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'unauthorized';
  end if;
  if not public._is_family(auth.uid()) then
    raise exception 'family_required';
  end if;
  return true;
end;
$$;

revoke all on function public.assert_claims_access() from public, anon;
grant execute on function public.assert_claims_access() to authenticated, service_role;

-- ═══════════════════════════════════════
-- 11. 导出自己的资料；删除自己的账号及其文件
-- ═══════════════════════════════════════
create or replace function public.export_my_data()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  u uuid := auth.uid();
begin
  if u is null then
    raise exception 'unauthorized';
  end if;
  return jsonb_build_object(
    'exported_at', now(),
    'user_id', u,
    'members', coalesce((
      select jsonb_agg(to_jsonb(m)) from public.members m where m.owner = u
    ), '[]'::jsonb),
    'records', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', r.id,
        'member_id', r.member_id,
        'kind', r.kind,
        'data', r.data,
        'revision', r.revision,
        'updated_at', r.updated_at
      ))
      from public.records r
      join public.members m on m.id = r.member_id
      where m.owner = u
    ), '[]'::jsonb),
    'shares', coalesce((
      select jsonb_agg(
        case when s.owner = u then to_jsonb(s) else to_jsonb(s) - 'code' end
      )
      from public.shares s
      where s.owner = u or s.grantee = u
    ), '[]'::jsonb),
    'orders', coalesce((
      select jsonb_agg(to_jsonb(o)) from public.orders o where o.user_id = u
    ), '[]'::jsonb),
    'entitlement', (
      select to_jsonb(e) from public.entitlements e where e.user_id = u
    ),
    'activity', coalesce((
      select jsonb_agg(to_jsonb(a))
      from public.activity a
      join public.members m on m.id = a.member_id
      where m.owner = u
    ), '[]'::jsonb),
    'files', coalesce((
      select jsonb_agg(jsonb_build_object('bucket', bucket, 'path', path))
      from (
        select 'originals'::text as bucket, f->>'path' as path
          from public.records r
          join public.members m on m.id = r.member_id
          cross join lateral jsonb_array_elements(
            case when jsonb_typeof(r.data->'files') = 'array' then r.data->'files' else '[]'::jsonb end
          ) f
         where m.owner = u
           and coalesce(f->>'path', '') <> ''
           and position('..' in f->>'path') = 0
        union
        select 'recordings'::text, r.data->>'audio_path'
          from public.records r
          join public.members m on m.id = r.member_id
         where m.owner = u
           and coalesce(r.data->>'audio_path', '') <> ''
           and position('..' in r.data->>'audio_path') = 0
      ) paths
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated, service_role;

create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = public, auth, storage
as $$
declare
  u uuid := auth.uid();
begin
  if u is null then
    raise exception 'unauthorized';
  end if;

  delete from storage.objects o
   where o.bucket_id = 'recordings'
     and o.name in (
       select r.data->>'audio_path'
         from public.records r
         join public.members m on m.id = r.member_id
        where m.owner = u
          and coalesce(r.data->>'audio_path', '') <> ''
     );

  delete from storage.objects
   where bucket_id in ('originals', 'recordings')
     and split_part(name, '/', 1) = u::text;

  if exists (
    select 1 from information_schema.columns
     where table_schema = 'storage' and table_name = 'objects' and column_name = 'owner'
  ) then
    execute 'delete from storage.objects where owner = $1' using u;
  end if;
  if exists (
    select 1 from information_schema.columns
     where table_schema = 'storage' and table_name = 'objects' and column_name = 'owner_id'
  ) then
    execute 'delete from storage.objects where owner_id = $1' using u;
  end if;

  delete from public.rpc_fail_budget where user_id = u;

  -- 会话表结构随 Auth 版本变化。删不掉就交给 auth.users 的级联。
  begin
    delete from auth.refresh_tokens where user_id = u;
  exception
    when undefined_table or undefined_column or datatype_mismatch or undefined_function then
      null;
  end;
  begin
    delete from auth.sessions where user_id = u;
  exception
    when undefined_table or undefined_column or datatype_mismatch or undefined_function then
      null;
  end;

  delete from auth.users where id = u;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated, service_role;

-- ═══════════════════════════════════════
-- 12. 苹果：正式环境才能写家庭版；退款可以缩短到期时间。沙盒直接返回。
-- ═══════════════════════════════════════
create or replace function public.set_apple_until(
  u uuid,
  t timestamptz,
  p_env text,
  p_revoked boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if u is null then
    raise exception 'bad_user';
  end if;
  if p_env is distinct from 'production' then
    return;
  end if;
  if coalesce(p_revoked, false) then
    update public.entitlements
       set until = least(until, now()),
           updated_at = now()
     where user_id = u
       and source = 'apple';
    return;
  end if;
  if t is null or t <= now() then
    return;
  end if;
  perform public.set_until(u, t, 'apple');
end;
$$;

revoke all on function public.set_apple_until(uuid, timestamptz, text, boolean) from public, anon, authenticated;
grant execute on function public.set_apple_until(uuid, timestamptz, text, boolean) to service_role;
