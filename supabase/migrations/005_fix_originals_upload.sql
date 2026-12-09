-- 修复报告原件 Storage RLS 的字段作用域问题，并兼容 Storage 上传时
-- 单文件 20 MiB 限制仍由 bucket 配置执行，并在 RLS 中再次按所有者额度兜底。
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
  and public.storage_used((select m.owner from public.members as m
      where m.id = public.path_member(storage.objects.name)))
      + (storage.objects.metadata->>'size')::bigint
      <= public.storage_limit((select m.owner from public.members as m
      where m.id = public.path_member(storage.objects.name)))
);

-- 统一使用明确别名，避免 members.name 遮蔽 storage.objects.name。
create or replace function public.check_original_upload(p_member_id uuid, p_size bigint)
returns jsonb language plpgsql security definer
set search_path = public, storage as $$
declare
  v_owner uuid;
  v_used bigint;
  v_limit bigint;
begin
  if auth.uid() is null then raise exception using errcode='28000', message='unauthorized'; end if;
  if p_size is null or p_size <= 0 then raise exception using errcode='22023', message='invalid_file_size'; end if;
  select m.owner into v_owner from public.members as m where m.id = p_member_id;
  if v_owner is null or not public.can_edit_member(p_member_id) then
    raise exception using errcode='42501', message='upload_permission_denied';
  end if;
  v_used := public.storage_used(v_owner);
  v_limit := public.storage_limit(v_owner);
  return jsonb_build_object('allowed',(v_used+p_size)<=v_limit,'used',v_used,
    'limit',v_limit,'remaining',greatest(v_limit-v_used,0));
end; $$;
revoke all on function public.check_original_upload(uuid,bigint) from public, anon;
grant execute on function public.check_original_upload(uuid,bigint) to authenticated;
