-- ============================================================================
-- Migration 007 — text labels on maps
--
-- Run ONCE in the Supabase SQL editor on a database set up before this change.
-- Fresh installs using the current schema.sql do NOT need this file.
--
-- Adds one new table, map_labels: lettering placed on a map to name regions.
-- Nothing existing is changed. Safe to re-run.
--
-- Supabase may warn about a "destructive operation": that is the "drop ... if
-- exists" lines, which only make the script safe to run twice.
-- ============================================================================

create table if not exists public.map_labels (
  id          uuid primary key default gen_random_uuid(),
  map_id      uuid not null references public.maps(id) on delete cascade,
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,

  -- Position of the middle of the lettering, as a fraction of the image (like pins).
  x           double precision not null check (x between 0 and 1),
  y           double precision not null check (y between 0 and 1),

  title       text not null,
  description text,

  color       text not null default 'ink',
  size        double precision not null default 0.03 check (size > 0 and size <= 0.5),   -- letter height / image width
  rotation    integer not null default 0 check (rotation between -180 and 180),          -- degrees, clockwise
  spacing     double precision not null default 0.1 check (spacing between 0 and 2),     -- gap between letters, in em
  curve       integer not null default 0 check (curve between -100 and 100),             -- + arches up, - sags down

  -- Optional link: opens a nested map.
  child_map_id uuid references public.maps(id) on delete set null,

  -- Absolute years. NULL start = always, NULL end = still today.
  start_year  integer,
  end_year    integer,
  constraint map_labels_year_order check (start_year is null or end_year is null or end_year >= start_year),

  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index if not exists map_labels_map_idx on public.map_labels (map_id);

drop trigger if exists map_labels_set_updated_at on public.map_labels;
create trigger map_labels_set_updated_at before update on public.map_labels
  for each row execute function public.set_updated_at();

-- ── Row-level security: owner only ──────────────────────────────────────────
alter table public.map_labels enable row level security;

drop policy if exists "map_labels: owner all" on public.map_labels;
create policy "map_labels: owner all" on public.map_labels
  for all to authenticated
  using (user_id = auth.uid())
  with check (
    user_id = auth.uid()
    and exists (select 1 from public.maps m where m.id = map_id and m.user_id = auth.uid())
  );
