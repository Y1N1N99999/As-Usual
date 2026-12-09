-- Phase 1: safer report uploads.
-- Apply after 003_family_and_pay.sql. This migration does not drop or recreate the bucket
-- and does not modify existing objects or medical records.

-- Keep the existing 20 MiB per-object cap, while ensuring an already-created bucket
-- receives the same configuration (the original migration used ON CONFLICT DO NOTHING).
update storage.buckets
set file_size_limit = 20 * 1024 * 1024,
    allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
where id = 'originals';

-- Preflight quota check for the actual member owner. This matters when an editor uploads
-- a report for a family member whose storage quota belongs to a different account.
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

  select owner into v_owner
  from public.members
  where id = p_member_id;

  if v_owner is null or not public.can_edit_member(p_member_id) then
    raise exception using errcode = '42501', message = 'upload_permission_denied';
  end if;

  v_used := public.storage_used(v_owner);
  v_limit := public.storage_limit(v_owner);

  return jsonb_build_object(
    'allowed', (v_used + p_size) <= v_limit,
    'used', v_used,
    'limit', v_limit,
    'remaining', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.check_original_upload(uuid, bigint) from public, anon;
grant execute on function public.check_original_upload(uuid, bigint) to authenticated;

-- Enforce the incoming object's size as well as current usage in the final Storage RLS check.
-- Storage's metadata.size is supplied by the Storage API for uploaded objects.
drop policy if exists originals_insert on storage.objects;
create policy originals_insert on storage.objects
for insert to authenticated
with check (
  bucket_id = 'originals'
  and public.can_edit_member(public.path_member(name))
  and (storage.foldername(name))[1] = (
    select owner::text
    from public.members
    where id = public.path_member(name)
  )
  and coalesce(metadata->>'size', '') ~ '^[0-9]+$'
  and public.storage_used((
        select owner from public.members where id = public.path_member(name)
      ))
      + (metadata->>'size')::bigint
      <= public.storage_limit((
        select owner from public.members where id = public.path_member(name)
      ))
);
