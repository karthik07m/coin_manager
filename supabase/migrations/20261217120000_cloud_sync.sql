-- Cloud sync between a user's devices (phone app and web app).
-- One row per local SQLite row: `tbl` is the local table, `k` its key,
-- `data` the row as JSON. Deletes are kept as tombstones (deleted = true)
-- so other devices learn about them. Devices pull rows by `synced_at`.

create table if not exists public.sync_rows (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  tbl text not null,
  k text not null,
  data jsonb,
  deleted boolean not null default false,
  synced_at timestamptz not null default clock_timestamp(),
  primary key (user_id, tbl, k)
);

create index if not exists sync_rows_user_synced_at
  on public.sync_rows (user_id, synced_at);

-- Every write moves the row past other devices' pull cursors.
create or replace function public.sync_rows_touch()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.synced_at := clock_timestamp();
  return new;
end;
$$;

drop trigger if exists sync_rows_touch on public.sync_rows;
create trigger sync_rows_touch
  before insert or update on public.sync_rows
  for each row execute function public.sync_rows_touch();

-- Signed-in (non-anonymous) users see and write only their own rows. The
-- anonymous users the AI assistant creates per install get nothing here.
alter table public.sync_rows enable row level security;

drop policy if exists "own rows" on public.sync_rows;
create policy "own rows" on public.sync_rows
  for all to authenticated
  using (
    user_id = (select auth.uid())
    and not coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false)
  )
  with check (
    user_id = (select auth.uid())
    and not coalesce(((select auth.jwt()) ->> 'is_anonymous')::boolean, false)
  );

revoke all on public.sync_rows from anon;
grant select, insert, update on public.sync_rows to authenticated;
