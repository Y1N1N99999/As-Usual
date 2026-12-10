-- 看病录音不再要求家庭版。免费版和家庭版都是每月 20 次、每小时 6 次。
-- 替家人管、一起看、理赔、识别次数和原件空间仍按家庭版区分。

create or replace function public.claim_ai(p_kind text) returns boolean
language plpgsql security definer set search_path=public as $$
declare u uuid:=auth.uid(); fam boolean; h timestamptz:=date_trunc('hour',now()); mo timestamptz:=date_trunc('month',now());
  nh int; nm int; hl int; ml int;
begin
  if u is null then return false; end if;
  fam:=is_family(u);
  if p_kind='recognize' then hl:=30; ml:=case when fam then 1000000 else 30 end;
  elsif p_kind='visit' then hl:=6; ml:=20;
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
    'visit_limit',20,
    'storage_used',storage_used(u),
    'storage_limit',storage_limit(u));
end; $$;
