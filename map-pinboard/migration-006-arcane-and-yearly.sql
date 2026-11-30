-- ============================================================================
-- Migration 006 — Arcane Phenomenon pins + yearly map events
--
-- Run ONCE in the Supabase SQL editor on a database set up before this change.
-- Fresh installs using the current schema.sql do NOT need this file.
--
-- What it changes (no rows are deleted or rewritten):
--   1. map_pins.pin_type also accepts 'arcane'.
--   2. map_events.is_yearly   — held every year (festivals and the like).
--      map_events.yearly_when — optional free text, e.g. 'Midwinter'.
--   3. A yearly event's start_year / end_year are the first and last year it was
--      held and may be blank. One-off events still need both.
--
-- Supabase may warn about a "destructive operation": that is the old pin_type
-- rule being dropped so the new one (with 'arcane') can replace it.
-- Safe to re-run.
-- ============================================================================

-- ── 1. arcane pins ──────────────────────────────────────────────────────────
alter table public.map_pins drop constraint if exists map_pins_pin_type_check;
alter table public.map_pins
  add constraint map_pins_pin_type_check
  check (pin_type in ('city','town','village','dungeon','landmark','ruin','region','port','arcane','other'));

-- ── 2. yearly events ────────────────────────────────────────────────────────
alter table public.map_events
  add column if not exists is_yearly   boolean not null default false,
  add column if not exists yearly_when text;

-- ── 3. blank years, for yearly events only ──────────────────────────────────
alter table public.map_events
  alter column start_year drop not null,
  alter column end_year   drop not null;

alter table public.map_events drop constraint if exists map_events_years_required;
alter table public.map_events
  add constraint map_events_years_required
  check (is_yearly or (start_year is not null and end_year is not null));
