-- For the Topics app only. Run once in Supabase: SQL Editor -> New query -> paste -> Run.
-- Uses its own tables, so it never touches the original task app's data (even in the same Supabase project).

create table if not exists public.topics_data (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null,
  version bigint not null default 1,
  updated_at timestamptz not null default now()
);
alter table public.topics_data enable row level security;
create policy "topics own select" on public.topics_data for select using (auth.uid() = user_id);
create policy "topics own insert" on public.topics_data for insert with check (auth.uid() = user_id);
create policy "topics own update" on public.topics_data for update using (auth.uid() = user_id) with check (auth.uid() = user_id);

create table if not exists public.topics_data_history (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  data jsonb not null,
  saved_at timestamptz not null default now()
);
alter table public.topics_data_history enable row level security;
create policy "topics history select" on public.topics_data_history for select using (auth.uid() = user_id);

create or replace function public.keep_topics_data_history()
returns trigger language plpgsql security definer set search_path = public as $$
declare old_count int; new_count int; last_saved timestamptz;
begin
  select count(*) into old_count from jsonb_path_query(old.data, '$.days[*].tasks[*]');
  select count(*) into new_count from jsonb_path_query(new.data, '$.days[*].tasks[*]');
  select max(saved_at) into last_saved from public.topics_data_history where user_id = old.user_id;
  if old_count > 0 and (last_saved is null or last_saved < now() - interval '20 minutes' or new_count < old_count * 0.5) then
    insert into public.topics_data_history (user_id, data) values (old.user_id, old.data);
    delete from public.topics_data_history where user_id = old.user_id
      and id not in (select id from public.topics_data_history where user_id = old.user_id order by id desc limit 100);
  end if;
  return new;
end; $$;

drop trigger if exists topics_data_history_trg on public.topics_data;
create trigger topics_data_history_trg before update on public.topics_data
  for each row execute function public.keep_topics_data_history();
