-- 家人动态可以点开那一份报告或看病笔记。不删已有动态。
alter table public.activity add column if not exists record_id uuid;

create or replace function public.log_activity() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind in ('doc', 'visit') then
    insert into activity(member_id, actor, kind, title, record_id)
    values (
      new.member_id,
      auth.uid(),
      new.kind,
      left(coalesce(new.data->>'title', new.kind), 40),
      new.id
    );
  end if;
  return new;
end;
$$;
