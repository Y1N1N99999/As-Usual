create table public.records (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('lab','image','reminder','note')),
  data jsonb not null check (jsonb_typeof(data)='object'),
  revision bigint not null default 1,
  updated_at timestamptz not null default now()
);
create index records_owner on public.records(user_id, kind);
create unique index unique_note_day on public.records(user_id,(data->>'date')) where kind='note';
create unique index unique_lab_photo on public.records(user_id,(data->>'source_hash')) where kind='lab' and data ? 'source_hash';
alter table public.records enable row level security;
revoke all on public.records from anon;
grant select,insert,update,delete on public.records to authenticated;
create policy own_select on public.records for select to authenticated using ((select auth.uid())=user_id);
create policy own_insert on public.records for insert to authenticated with check ((select auth.uid())=user_id);
create policy own_update on public.records for update to authenticated using ((select auth.uid())=user_id) with check ((select auth.uid())=user_id);
create policy own_delete on public.records for delete to authenticated using ((select auth.uid())=user_id);
create function public.bump_record() returns trigger language plpgsql set search_path=public as $$
begin
 if new.user_id<>old.user_id or new.id<>old.id or new.kind<>old.kind then raise exception 'immutable fields'; end if;
 new.revision=old.revision+1;new.updated_at=now();return new;
end; $$;
create trigger record_revision before update on public.records for each row execute function public.bump_record();
alter publication supabase_realtime add table public.records;
-- OCR 限流：每账号每小时最多 30 次；客户端不可直接修改计数。
create table public.ocr_usage(user_id uuid references auth.users(id) on delete cascade, bucket timestamptz, attempts int not null, primary key(user_id,bucket));
alter table public.ocr_usage enable row level security;
revoke all on public.ocr_usage from anon,authenticated;
create function public.claim_ocr() returns boolean language plpgsql security definer set search_path=public as $$
declare n int;u uuid:=auth.uid();b timestamptz:=date_trunc('hour',now());
begin
 if u is null then return false;end if;
 insert into ocr_usage values(u,b,1) on conflict(user_id,bucket) do update set attempts=ocr_usage.attempts+1 returning attempts into n;
 return n<=30;
end; $$;
revoke all on function public.claim_ocr() from public;
grant execute on function public.claim_ocr() to authenticated;
