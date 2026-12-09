-- v0.3：报告夹、看病笔记、随手记、想问的问题、在用的药；报告原件和录音的私有存储；AI 调用限流。

-- 1. 记录类型
alter table public.records drop constraint if exists records_kind_check;
alter table public.records add constraint records_kind_check
  check (kind in ('doc','visit','reminder','note','question','med','lab','image'));
-- 随手记一天可以记好几笔，不再限制每天一条。
drop index if exists public.unique_note_day;
drop index if exists public.unique_lab_photo;
-- 同一张报告照片不重复保存。
create unique index if not exists unique_doc_photo on public.records(user_id,(data->>'source_hash'))
  where kind='doc' and data ? 'source_hash';

-- 2. 私有存储桶：路径第一段必须是本人的用户 id。
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('originals','originals',false,20971520,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do nothing;
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('recordings','recordings',false,209715200,array['audio/mp4','audio/m4a','audio/x-m4a','audio/aac','audio/mpeg','audio/wav'])
on conflict (id) do nothing;

create policy originals_select on storage.objects for select to authenticated
  using (bucket_id='originals' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy originals_insert on storage.objects for insert to authenticated
  with check (bucket_id='originals' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy originals_delete on storage.objects for delete to authenticated
  using (bucket_id='originals' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy recordings_select on storage.objects for select to authenticated
  using (bucket_id='recordings' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy recordings_insert on storage.objects for insert to authenticated
  with check (bucket_id='recordings' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy recordings_delete on storage.objects for delete to authenticated
  using (bucket_id='recordings' and (storage.foldername(name))[1]=(select auth.uid())::text);

-- 3. AI 调用限流：识别报告每小时 30 次，整理录音每小时 6 次。客户端不能直接改计数。
create table if not exists public.ai_usage(
  user_id uuid references auth.users(id) on delete cascade,
  kind text not null,
  bucket timestamptz not null,
  attempts int not null,
  primary key(user_id,kind,bucket)
);
alter table public.ai_usage enable row level security;
revoke all on public.ai_usage from anon,authenticated;
create or replace function public.claim_ai(p_kind text) returns boolean
language plpgsql security definer set search_path=public as $$
declare n int; u uuid:=auth.uid(); b timestamptz:=date_trunc('hour',now());
  lim int:=case p_kind when 'recognize' then 30 when 'visit' then 6 else 0 end;
begin
  if u is null or lim=0 then return false; end if;
  insert into ai_usage values(u,p_kind,b,1)
    on conflict(user_id,kind,bucket) do update set attempts=ai_usage.attempts+1
    returning attempts into n;
  return n<=lim;
end; $$;
revoke all on function public.claim_ai(text) from public;
grant execute on function public.claim_ai(text) to authenticated;

-- 4. 转文字任务归属：查询任务时核对是不是本人提交的。
create table if not exists public.asr_tasks(
  task_id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.asr_tasks enable row level security;
revoke all on public.asr_tasks from anon;
grant select,insert on public.asr_tasks to authenticated;
create policy asr_own_select on public.asr_tasks for select to authenticated using ((select auth.uid())=user_id);
create policy asr_own_insert on public.asr_tasks for insert to authenticated with check ((select auth.uid())=user_id);
