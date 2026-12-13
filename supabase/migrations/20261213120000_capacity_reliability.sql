-- 容量和可靠性（只改源码，不在此文件里对线上库做任何操作）。
-- 必须先应用 20261212160000_security_review_fixes.sql。
-- 不改 originals_insert，不按成员姓名查额度，录音也不按时间自动删除。

do $$
begin
  if to_regprocedure('public.claim_ai(text, integer)') is null
     or to_regprocedure('public._is_family(uuid)') is null
     or to_regprocedure('public._storage_used(uuid)') is null then
    raise exception 'apply 20261212160000_security_review_fixes before 20261213120000_capacity_reliability';
  end if;
end $$;

-- ═══════════════════════════════════════
-- 1. 全站模型调用上限。单人额度不变，这里是所有人加在一起的天花板。
--    识别按页计，其余每次记 1。改 ai_global_cap 即可调整，不必改函数。
-- ═══════════════════════════════════════
create table if not exists public.ai_global_cap (
  id integer primary key default 1 check (id = 1),
  hourly_units integer not null check (hourly_units >= 1 and hourly_units <= 1000000),
  daily_units integer not null check (daily_units >= 1 and daily_units <= 1000000)
);

insert into public.ai_global_cap (hourly_units, daily_units)
values (1000, 10000)
on conflict (id) do nothing;

create table if not exists public.ai_global_usage (
  scope text not null check (scope in ('hour', 'day')),
  bucket timestamptz not null,
  attempts integer not null default 0 check (attempts >= 0),
  primary key (scope, bucket)
);

alter table public.ai_global_cap enable row level security;
alter table public.ai_global_usage enable row level security;
revoke all on table public.ai_global_cap from public, anon, authenticated;
revoke all on table public.ai_global_usage from public, anon, authenticated;
grant select, update on table public.ai_global_cap to service_role;
grant select, insert, update on table public.ai_global_usage to service_role;

create or replace function public._reserve_global_units(p_units integer)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  h timestamptz := date_trunc('hour', now());
  d timestamptz := date_trunc('day', now());
  hcap integer;
  dcap integer;
  nh integer;
  nd integer;
begin
  if p_units is null or p_units < 1 then
    return false;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('as_usual.ai_global', 0));
  select hourly_units, daily_units into hcap, dcap
    from public.ai_global_cap
   where id = 1;
  if hcap is null or dcap is null then
    return false;
  end if;

  insert into public.ai_global_usage (scope, bucket, attempts)
  values ('hour', h, 0)
  on conflict (scope, bucket) do nothing;
  insert into public.ai_global_usage (scope, bucket, attempts)
  values ('day', d, 0)
  on conflict (scope, bucket) do nothing;

  select attempts into nh
    from public.ai_global_usage
   where scope = 'hour' and bucket = h
   for update;
  select attempts into nd
    from public.ai_global_usage
   where scope = 'day' and bucket = d
   for update;

  if coalesce(nh, 0) + p_units > hcap or coalesce(nd, 0) + p_units > dcap then
    return false;
  end if;

  update public.ai_global_usage
     set attempts = attempts + p_units
   where scope = 'hour' and bucket = h;
  update public.ai_global_usage
     set attempts = attempts + p_units
   where scope = 'day' and bucket = d;
  return true;
end;
$$;

revoke all on function public._reserve_global_units(integer) from public, anon, authenticated, service_role;

-- 单人规则与 20261212160000 里的 claim_ai 相同。全站额度不够时不增加这个人的计数。
create or replace function public._claim_model(p_user uuid, p_kind text, p_units integer)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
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
  if p_user is null then
    return 'rejected';
  end if;
  if p_units is null or p_units < 1 then
    return 'rejected';
  end if;
  if p_kind = 'recognize' then
    if p_units > 80 then
      return 'rejected';
    end if;
  elsif p_units <> 1 then
    return 'rejected';
  end if;

  -- hashtextextended 返回 bigint。两参数的咨询锁只接受 int，所以合成一把 bigint 锁。
  perform pg_advisory_xact_lock(hashtextextended(p_user::text || chr(31) || coalesce(p_kind, ''), 0));

  fam := public._is_family(p_user);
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
    return 'rejected';
  end if;

  hour_kind := p_kind;
  month_kind := p_kind || ':month';

  insert into public.ai_usage (user_id, kind, bucket, attempts)
  values (p_user, hour_kind, h, 0)
  on conflict (user_id, kind, bucket) do nothing;
  insert into public.ai_usage (user_id, kind, bucket, attempts)
  values (p_user, month_kind, mo, 0)
  on conflict (user_id, kind, bucket) do nothing;

  select attempts into nh
    from public.ai_usage
   where user_id = p_user and kind = hour_kind and bucket = h
   for update;
  select attempts into nm
    from public.ai_usage
   where user_id = p_user and kind = month_kind and bucket = mo
   for update;

  if coalesce(nh, 0) + p_units > hl or coalesce(nm, 0) + p_units > ml then
    return 'user';
  end if;
  if not public._reserve_global_units(p_units) then
    return 'global';
  end if;

  update public.ai_usage
     set attempts = attempts + p_units
   where user_id = p_user and kind = hour_kind and bucket = h;
  update public.ai_usage
     set attempts = attempts + p_units
   where user_id = p_user and kind = month_kind and bucket = mo;
  return 'ok';
end;
$$;

revoke all on function public._claim_model(uuid, text, integer) from public, anon, authenticated, service_role;

create or replace function public.claim_model(p_kind text, p_units integer default 1)
returns text
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    return 'rejected';
  end if;
  return public._claim_model(auth.uid(), p_kind, p_units);
end;
$$;

revoke all on function public.claim_model(text, integer) from public, anon;
grant execute on function public.claim_model(text, integer) to authenticated, service_role;

create or replace function public.claim_model_for(p_user uuid, p_kind text, p_units integer)
returns text
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'unauthorized';
  end if;
  return public._claim_model(p_user, p_kind, p_units);
end;
$$;

revoke all on function public.claim_model_for(uuid, text, integer) from public, anon, authenticated;
grant execute on function public.claim_model_for(uuid, text, integer) to service_role;

create or replace function public.claim_ai(p_kind text, p_units integer default 1)
returns boolean
language sql
security definer
set search_path = public
as $$
  select public.claim_model(p_kind, p_units) = 'ok';
$$;

revoke all on function public.claim_ai(text, integer) from public, anon;
grant execute on function public.claim_ai(text, integer) to authenticated, service_role;

-- ═══════════════════════════════════════
-- 2. 看病录音的存储额度。免费 1 GiB，家庭版 10 GiB。
--    只拒绝新的超额上传。已有录音不按天数删除。
--    路径第一段是录音人的用户 id，不查 members.name。
-- ═══════════════════════════════════════
create or replace function public._recording_storage_used(u uuid)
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
       where bucket_id = 'recordings'
         and (storage.foldername(name))[1] = u::text
         and coalesce(metadata->>'size', '') ~ '^[0-9]+$'
    ), 0)::bigint
  end;
$$;

create or replace function public._recording_storage_limit(u uuid)
returns bigint
language sql
stable
security definer
set search_path = public
as $$
  select case
    when u is null then 0::bigint
    when public._is_family(u) then 10::bigint * 1024 * 1024 * 1024
    else 1::bigint * 1024 * 1024 * 1024
  end;
$$;

revoke all on function public._recording_storage_used(uuid) from public, anon, authenticated;
revoke all on function public._recording_storage_limit(uuid) from public, anon, authenticated;
grant execute on function public._recording_storage_used(uuid) to service_role;
grant execute on function public._recording_storage_limit(uuid) to service_role;

create or replace function public.recording_bytes_fit(p_extra bigint)
returns boolean
language plpgsql
stable
security definer
set search_path = public, storage
as $$
declare
  u uuid := auth.uid();
begin
  if u is null or p_extra is null or p_extra < 0 then
    return false;
  end if;
  return public._recording_storage_used(u) + p_extra <= public._recording_storage_limit(u);
end;
$$;

revoke all on function public.recording_bytes_fit(bigint) from public, anon;
grant execute on function public.recording_bytes_fit(bigint) to authenticated, service_role;

create or replace function public.check_recording_upload(p_size bigint)
returns jsonb
language plpgsql
security definer
set search_path = public, storage
as $$
declare
  u uuid := auth.uid();
  v_used bigint;
  v_limit bigint;
begin
  if u is null then
    raise exception using errcode = '28000', message = 'unauthorized';
  end if;
  if p_size is null or p_size <= 0 or p_size > 209715200 then
    raise exception using errcode = '22023', message = 'invalid_file_size';
  end if;
  v_used := public._recording_storage_used(u);
  v_limit := public._recording_storage_limit(u);
  return jsonb_build_object(
    'allowed', (v_used + p_size) <= v_limit,
    'used', v_used,
    'limit', v_limit,
    'remaining', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.check_recording_upload(bigint) from public, anon;
grant execute on function public.check_recording_upload(bigint) to authenticated, service_role;

drop policy if exists recordings_insert on storage.objects;
create policy recordings_insert on storage.objects
for insert to authenticated
with check (
  bucket_id = 'recordings'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and coalesce(metadata->>'size', '') ~ '^[0-9]+$'
  and public.recording_bytes_fit((metadata->>'size')::bigint)
);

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
    'storage_limit', public._storage_limit(u),
    'recording_used', public._recording_storage_used(u),
    'recording_limit', public._recording_storage_limit(u)
  );
end;
$$;

revoke all on function public.my_status() from public, anon;
grant execute on function public.my_status() to authenticated, service_role;

-- ═══════════════════════════════════════
-- 3. 记录增量同步用的墓碑。客户端漏掉一次删除时，下一次只拉变更也能去掉它。
-- ═══════════════════════════════════════
create table if not exists public.record_tombstones (
  id uuid primary key,
  user_id uuid not null,
  member_id uuid,
  deleted_at timestamptz not null default now()
);

create index if not exists record_tombstones_user_deleted
  on public.record_tombstones (user_id, deleted_at, id);
create index if not exists records_updated_id
  on public.records (updated_at, id);

alter table public.record_tombstones enable row level security;
revoke all on table public.record_tombstones from public, anon, authenticated;
grant select on table public.record_tombstones to authenticated, service_role;

drop policy if exists record_tombstones_select on public.record_tombstones;
create policy record_tombstones_select on public.record_tombstones
for select to authenticated
using (
  user_id = (select auth.uid())
  or public.can_read_member(member_id)
);

create or replace function public.record_tombstone()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    insert into public.record_tombstones as t (id, user_id, member_id, deleted_at)
    values (old.id, old.user_id, old.member_id, now())
    on conflict (id) do update
      set user_id = excluded.user_id,
          member_id = excluded.member_id,
          deleted_at = excluded.deleted_at;
    return old;
  elsif tg_op = 'INSERT' then
    delete from public.record_tombstones where id = new.id;
    return new;
  end if;
  return null;
end;
$$;

revoke all on function public.record_tombstone() from public, anon;
grant execute on function public.record_tombstone() to authenticated, service_role;

drop trigger if exists records_tombstone on public.records;
create trigger records_tombstone
  after insert or delete on public.records
  for each row execute function public.record_tombstone();

-- ═══════════════════════════════════════
-- 4. 多页识别的后台任务。每一步只做一小段，避免一次请求顶到函数时限。
--    临时页图在 recognize_work，不是用户的报告或录音。
-- ═══════════════════════════════════════
create table if not exists public.recognize_jobs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'preparing' check (status in ('preparing', 'running', 'done', 'failed')),
  paths jsonb not null,
  file_index integer not null default 0 check (file_index >= 0),
  pages jsonb not null default '[]'::jsonb,
  page_index integer not null default 0 check (page_index >= 0),
  slot jsonb not null default '[]'::jsonb,
  claimed boolean not null default false,
  units integer,
  page_count integer not null default 0 check (page_count >= 0),
  truncated boolean not null default false,
  quality text not null default 'ok',
  error text,
  result jsonb,
  locked_until timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint recognize_jobs_paths_array check (jsonb_typeof(paths) = 'array'),
  constraint recognize_jobs_pages_array check (jsonb_typeof(pages) = 'array'),
  constraint recognize_jobs_slot_array check (jsonb_typeof(slot) = 'array')
);

create index if not exists recognize_jobs_user_created
  on public.recognize_jobs (user_id, created_at);

alter table public.recognize_jobs enable row level security;
revoke all on table public.recognize_jobs from public, anon, authenticated;
grant select on table public.recognize_jobs to authenticated;
grant select, insert, update, delete on table public.recognize_jobs to service_role;

drop policy if exists recognize_jobs_select on public.recognize_jobs;
create policy recognize_jobs_select on public.recognize_jobs
for select to authenticated
using (user_id = (select auth.uid()));

create or replace function public.recognize_job_take(p_id uuid, p_user uuid, p_lock_seconds integer)
returns public.recognize_jobs
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.recognize_jobs;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'unauthorized';
  end if;
  if p_id is null or p_user is null or p_lock_seconds is null or p_lock_seconds < 5 or p_lock_seconds > 60 then
    raise exception 'invalid_lock';
  end if;
  update public.recognize_jobs
     set locked_until = now() + make_interval(secs => p_lock_seconds),
         updated_at = now()
   where id = p_id
     and user_id = p_user
     and (locked_until is null or locked_until < now())
  returning * into r;
  return r;
end;
$$;

revoke all on function public.recognize_job_take(uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.recognize_job_take(uuid, uuid, integer) to service_role;

create or replace function public.recognize_job_claim(p_id uuid, p_user uuid, p_units integer)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.recognize_jobs;
  v text;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'unauthorized';
  end if;
  if p_id is null or p_user is null then
    return 'rejected';
  end if;
  select * into r
    from public.recognize_jobs
   where id = p_id and user_id = p_user
   for update;
  if r.id is null then
    return 'missing';
  end if;
  if r.claimed then
    return 'already';
  end if;
  v := public._claim_model(p_user, 'recognize', p_units);
  if v = 'ok' then
    update public.recognize_jobs
       set claimed = true,
           units = p_units,
           status = 'running',
           updated_at = now()
     where id = p_id;
  end if;
  return v;
end;
$$;

revoke all on function public.recognize_job_claim(uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.recognize_job_claim(uuid, uuid, integer) to service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('recognize_work', 'recognize_work', false, 12582912, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;
