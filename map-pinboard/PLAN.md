# Map Pinboard — Plan

A world-map reference tool for the D&D Tools hub. Upload a map image, drop
labelled pins, link pins to timeline events, nest maps (continent → city), and
(later) overlay a hex grid with a real distance-measuring tool.

**Not a VTT.** No tokens, combat, fog or real-time sync. It's a browsable
reference map.

## Decisions (from the brainstorm)

| Question | Decision |
|---|---|
| Sharing | Owner-only for now (RLS on `user_id`). Revisit for player share links later. |
| Map structure | Several maps, with nesting: a pin can open a child map. |
| Pin links | Timeline events — **many per pin** (one place, many things over the years) via the `map_pin_events` join table. |
| Hex grid | Yes, later. Gridded reference image is pixel-aligned with the plain one. |
| Grid features | Visual overlay **and** a real distance tool (miles per hex). |
| Rendering | Leaflet.js with `L.CRS.Simple` (image map mode), loaded from CDN. |

## Stack / conventions

Same as the rest of the hub: single-file `map-pinboard/index.html`, vanilla JS,
`js/auth.js` + `js/supabase-client.js` copied like the other tool folders,
styling from `character builder/static/css/sheet.css`. New: Leaflet (CDN) and
Supabase **Storage** (first use).

## Data model

See [`schema.sql`](schema.sql) for the full, runnable version.

- **`maps`** — name, `image_path`, optional `grid_image_path`, natural
  `image_width`/`image_height`, and grid calibration columns (`grid_orientation`,
  `grid_hex_size_px`, `grid_origin_x_px/y_px`, `distance_per_hex`,
  `distance_unit`).
- **`map_pins`** — `map_id`, `x`/`y`, `title`, `pin_type`, `description`,
  `child_map_id`.
- **`map_labels`** — lettering naming regions (see the Text labels section).
- **`map_events`** / **`map_event_pins`** — per-map events with start/end years
  and their many-to-many links to pins (see the Year view section).
- **`map_pin_events`** — join table `(pin_id, event_id)` (primary key on the
  pair, both cascade-delete) linking a pin to any number of timeline events.
  Existing databases get it from
  [`migration-002-multi-event-pins.sql`](migration-002-multi-event-pins.sql),
  which also copies over the old single `map_pins.timeline_event_id` links.
- **Storage bucket `maps`** (private). Paths: `<user_id>/<map_id>/base.<ext>`
  and `<user_id>/<map_id>/grid.<ext>`. Policies check that the first folder
  equals `auth.uid()`.

### Key design choices

1. **Pin position is a fraction (0–1) of the image**, not pixels. Swapping in a
   higher-res image later doesn't move any pin.
2. **Image dimensions are stored on the map.** Leaflet needs them to build
   bounds without loading the image first.
3. **Private bucket + signed URLs.** The page calls
   `supabase.storage.from('maps').createSignedUrl(path, 3600)` and hands that
   URL to Leaflet.
4. **Grid "look" and grid "maths" are separate.** The look is the gridded
   image (exact match to your reference, zero drawing code). The maths
   (distance) uses the calibration columns. Both can coexist.
5. **Nesting:** the parent link lives on the pin (`child_map_id`), so a map can
   be reached from a pin without needing a parent column on `maps`.

## Leaflet mapping

```js
const map = L.map('map', { crs: L.CRS.Simple, minZoom: -3, maxZoom: 2, zoomSnap: 0.25 });
const bounds = [[0, 0], [H, W]];            // [lat, lng] = [y, x], y grows upward
L.imageOverlay(baseUrl, bounds).addTo(map);
if (gridUrl) gridLayer = L.imageOverlay(gridUrl, bounds); // toggle with addTo/remove
map.fitBounds(bounds);

// DB fraction (x, y from top-left)  →  Leaflet latlng
const toLatLng = p => [(1 - p.y) * H, p.x * W];
// Leaflet click latlng              →  DB fraction
const toFrac   = ll => ({ x: ll.lng / W, y: 1 - ll.lat / H });
```

Pins are `L.marker` with `L.divIcon` (icon per `pin_type`), `draggable: true`
for repositioning (save on `dragend`). Leaflet keeps markers a constant screen
size on zoom, so no counter-scaling code is needed.

## Hex grid layer (phase 3)

- **Look (✅ done):** Edit menu → Add/Replace/Remove grid image uploads the gridded
  copy (`grid-<time>.<ext>`, path in `maps.grid_image_path`). A **Grid** button
  beside Edit toggles it as a second `imageOverlay` (zIndex 2, under labels and
  pins) and remembers the choice in `maps.grid_enabled`. No migration needed.
- **Calibration (✅ done, flat-topped only):** Edit → Calibrate grid. Click the centre of a
  hex, a touching hex, and a far-away hex; the app fits hex size and origin to those
  three points, draws a red outline to check, and asks for miles per hex (e.g. 60).
  Saved to `grid_orientation`/`grid_hex_size_px`/`grid_origin_*_px`/`distance_per_hex`.
- **Measure tool (✅ done):** the **Measure** button appears once calibrated. Hover
  highlights a hex; clicks (or pins) add numbered waypoints; the hexes between are
  filled in along straight lines. Shows hexes, miles, and time on foot (24 mi/day) and
  on horseback (48 mi/day, `PACE` in the code). Routes are not saved.
- **Not built:** saved routes, terrain costs, editable paces, pointy-topped grids.

## Pin dates, map events & "Year view" (Phase 3b, ✅ done — redesigned)

Locations/items on the map and things that *happen* in the world are different
things, so they are modelled separately. The first version derived a pin's
lifetime from its timeline events, which blurred the two.

- **Pins** are places/things. Each has its own optional **start year** and **end
  year** (`map_pins.start_year/end_year`, absolute). Blank start = always
  existed; blank end = still exists today. Outside the range the pin fades in
  the Year view. Linking a pin to timeline events stays as a plain reference.
- **Map events** (`map_events`, per map) are things that happen: a title,
  description, **start and end year** (blank end = single year) and an optional
  link to a timeline event (just a reference; picking one fills an empty title
  and start year). They are listed oldest first on
  the **Events** side of the search panel.
- **Pin ↔ event links** (`map_event_pins`, many-to-many) can be edited from the
  pin form or the event form.

**Decisions:**

| Question | Decision |
|---|---|
| Where events live | Per map (new `map_events` table), optional timeline link. |
| Entering years | Age + year within the Age (or an absolute year); stored as absolute years. |
| Old event-derived range / "Still exists" | Replaced by the pin's own start/end. `still_exists` is no longer used. |
| Picking an event | Click it in the events list (or a map-event link in a pin's drawer): its pins are highlighted and the year jumps to its start. See *Map page layout*. |
| Default state | Year view **off**: every pin and event normal. |

**Behaviour:**

- With a year selected, a pin is `before` if Y < start, `after` if Y > end, else
  active; pins with neither date are "undated" and always shown. Faded pins are
  ~28% opacity (65% when selected), still clickable.
- The year control holds the Age select, the year box with ‹ › steps, a summary and **Show all**.
- Event rows: tinted and bold when the selected year is inside the event's
  range, dimmed when outside, all normal when the Year view is off. Each row
  shows its range and location (linked pin) count.
- Pin panel shows "Exists: …" and its state in the selected year, plus the map
  events it belongs to (click one to highlight it). Event panel shows its
  range, state, linked pins (click to focus) and timeline reference.
- The selected year carries over when you open a nested map; it resets on reload.

**Data:** [`migration-004-pin-dates-and-map-events.sql`](migration-004-pin-dates-and-map-events.sql)
(also folded into `schema.sql`). It does not copy any old derived ranges across,
so existing pins start undated.

**Not built (ideas):** a slider to scrub the year; remembering the year across
reloads or putting it in the URL; map events shared across maps; showing events
on the timeline page.

## Map page layout (redesign, ✅ done)

The map fills the browser window and everything else floats on it, in a
parchment style. Replaces the earlier stacked toolbar / bars / side panel.

| Where | What |
|---|---|
| Top left | "All maps", breadcrumbs, map name; **Locations and Events** button: a **Pins / Events / Yearly** toggle flips the search box, type chips and list between the three. |
| Right | **Details drawer**, only while a pin or event is selected or a form is open; circled ✕ closes. |
| Bottom left | **Edit** menu (Add pin, Add event, Rename map, Replace image) above the zoom buttons. |
| Bottom centre | **Year** control: Age (with a year slider under it), ‹ year ›, Show all. The slider runs from 0 to the Age's last year; an ongoing Age runs to its latest dated item (at least 100). |

- **Delete** is only inside the Edit form of a pin or event.
- **Event types** (optional) use the timeline page's keys, labels and colours,
  copied into `EVENT_TYPES` here (keep the two in step). Event lists show a
  vertical colour bar (neutral when untyped); the drawer shows a type badge.
  Needs [`migration-005-map-event-types.sql`](migration-005-map-event-types.sql).
- Event search and type chips only filter the list in the search panel. Each
  side of the toggle keeps its own search and filter. Type filters don't change
  which pins an event highlights.
- The separate events list in the top-right corner was removed "for now"; the
  search panel is the only events list.
- **Two independent pin states:** *faded* = does not exist in the selected year;
  *highlighted* (glow) = linked to the event clicked in the list. A pin can be both.
- Clicking an event highlights its pins and jumps the year to its start; click it
  again (or close the drawer, or Esc) to clear. Clearing also puts the year view
  back how it was, unless you changed the year in the meantime. The year bar no
  longer has an event dropdown.
- Events whose range covers the selected year light up in the list (tint and bold
  title; only a clicked event has a border).
- Pins are teardrops (tip marks the spot) with [Tabler](https://tabler.io/icons)
  line icons (CDN, `@tabler/icons-webfont@3.19.0`) instead of emojis. Fantasy
  silhouettes (game-icons.net, needs a credit line) were considered for later.
- The map opens covering the window; zooming out stops when the whole image shows.
- Under 800px wide the drawer becomes a bottom sheet.

Where the sections above describe the older toolbar, side panel or event
dropdown, or say an event selection fades other pins, this section wins.

## Arcane pins & yearly events (✅ done)

- **Arcane Phenomenon** pin type: a dark rune diamond centred on its spot (every
  other type is a teardrop whose tip marks the spot).
- **Yearly events**: a "Happens every year" tick on the event form, with an
  optional "When in the year" text. Start/end are the first and last year held
  and may be blank (always has / still happens).
- They have their own **Yearly** list with a switch each, so several can light
  their pins at once, alongside a clicked one-off event. "All off" clears them.
  Switches never move the year and are not remembered across reloads.
- Clicking the name opens the details without lighting pins or moving the year.
  A year the event was not held in greys its row; its switch still works.
- Needs [`migration-006-arcane-and-yearly.sql`](migration-006-arcane-and-yearly.sql).

## Text labels (✅ done)

Lettering placed on the map to name regions, separate from pins.

- **Edit → Add label**, click the map, type. Colour (six, each with a contrasting
  halo), size, letter spacing, rotation and curve, previewed live.
- Drawn into one SVG laid over the image (`L.svgOverlay`), so they grow and
  shrink with the map. Size is stored as a fraction of the image width.
- Optional "Named from" / "Until" years. In the Year view labels outside their
  years are hidden (not faded); with the year view off only labels with no
  "Until" year show.
- **Edit → Edit labels** shows every label (past ones faded), lets you drag them
  and opens the form on click. They can't be dragged otherwise, except the one
  whose form is open.
- Clicking opens the details (description, years, "Open map"). Not in the search
  panel; not linked to events.
- Needs [`migration-007-map-labels.sql`](migration-007-map-labels.sql).

## Phases

1. **Foundation** — run `schema.sql`; confirm `timeline_events.id` type; create
   `map-pinboard/` with the shared js files; add the hub card to `index.html`.
2. **MVP** — maps list, upload (base image + read dimensions), Leaflet view,
   add / edit / drag / delete pins, pin type icons, side panel with description.
3. **Links** — ✅ done (events many-to-many per pin). Timeline event picker on pins (grouped by Age); "📍"
   chips on timeline event cards that open the map focused on the pin
   (`#map=<id>&pin=<id>`); "View on timeline" back-link (`#event=<id>`); nested
   maps via a pin's "Opens map" (↳ badge on the pin, breadcrumbs back up).
3b. **Pin dates, map events & Year view** — ✅ done, see the section above.
4. **Hex grid** — optional gridded image upload, overlay toggle, calibration
   flow, measure tool.
5. **Later ideas** — pin type filters, routes/paths with travel time, secret
   pins + player share link (`is_public` / `is_secret`), more link types
   (NPCs, factions), image tiling if maps get very large.

## Open items / risks

- Confirm `timeline_events.id` type before running the schema.
- Large images (>25 MB or >8k px) will be slow in the browser; the bucket caps
  uploads at 25 MB. Tiling is the later fix if needed.
- Signed URLs expire (1 h in the sketch); refresh on load, not stored.
- Deleting a map should also delete its Storage objects (the DB cascade does
  not touch Storage) — handle in the delete function.
