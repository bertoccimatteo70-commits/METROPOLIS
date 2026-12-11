# METROPOLIS

Isometric 3D city builder made with Godot 4.7.2 (GDScript, GL Compatibility).
This repository is the Day 1 + Day 2 + Day 3 + Day 4 build: procedural maps,
streamed chunks, a road network and a building construction system.

Play in the browser through GitHub Pages, or build the same project for Android.

## Day 4: buildings

- **Four categories, twelve types.** Residential: cottage, townhouse, apartment
  block. Commercial: corner shop, office tower, retail hall. Industrial:
  factory, warehouse, workshop. Public: school, hospital, town hall.
- **Distinct 3D models.** Every type has its own dimensions, height, floors,
  palette and generated architecture: gable and flat roofs, sawtooth factory
  roof, parapets, balconies, shop awnings, roller doors, chimneys, silos,
  helipad, clock tower, columns, window rows, doors, canopies and trim.
  No placeholder boxes and no color-only variants.
- **Placement.** Pick a type in the buildings tab. A real translucent model
  preview follows the cursor, with a road-access line. Rotate in 90° steps,
  click to build, Cancel or Esc to stop. The plan is validated before it is
  committed.
- **Rules.** Footprints use their real dimensions. Buildings reject water,
  map edges, rough ground, deep foundations, other buildings, road corridors
  and plots without a road in front of the entrance. Access is checked from the
  entrance point, not the center.
- **Foundations.** A building pad is graded into the terrain in the same pass as
  the road grading. The pad height is the high point of the footprint and the
  foundation reaches down to the low point, capped at 4 m.
- **Selection and demolition.** Select shows a footprint/height selection cage.
  Demolish removes the building, regrades its pad, refreshes props and keeps the
  road network. Access is recalculated after every road or building change; a
  building can lose access without disappearing.
- **Save/load.** One city save stores the seed, map size, road network and every
  building's id, type, position, rotation, dimensions, pad height and
  foundation depth.

## Roads (Day 3, validated)

- Straight roads, curves, T-junctions, four-way intersections and roundabouts.
- Automatic connection and edge splitting, terrain grading, curbs, sidewalks,
  lane markings, previews, cost and length readout.
- Mouse, keyboard and touch construction. Demolition of edges and whole
  roundabouts.
- Strict save validation: a malformed JSON document, unknown version, bad
  node/edge, duplicate ids, invalid building entries, overlapping saved
  buildings or out-of-map data rejects the whole file. No entry is skipped and
  no partial city is applied. Existing roads-only saves (version 1 and the
  Day 3 version 2 file without a buildings key) still load.

## Controls

| Action | Mouse / keyboard | Touch |
| --- | --- | --- |
| Pan | Drag, WASD | One-finger drag |
| Zoom | Wheel, + / − | Pinch |
| Road tools | 1 straight, 2 curve, 3 roundabout, 4 demolish | Dock buttons |
| Road confirm | Click start, then endpoint | Tap start, tap endpoint |
| Building placement | B, or pick a type | Buildings tab, pick a type |
| Rotate | R | Rotate button |
| Select / demolish | X, Delete | Select / Demolish buttons |
| Cancel | Esc or right click | Cancel / Esc |
| Save / load | Save City / Load City | Save City / Load City |

The dock has ROADS and BUILDINGS tabs. On narrow screens the margins, dock width
and font sizes adapt.

## Architecture

- `scripts/core/settings.gd`: map size, seed and audio settings.
- `scripts/world/terrain.gd`: pure height generation plus streamed chunk meshes;
  accepts road and rectangular building-pad grading strokes.
- `scripts/roads/road_network.gd`: nodes, edges, classes, ports, junction
  classification, access queries and strict `validate_dict`.
- `scripts/roads/road_geometry.gd`, `road_renderer.gd`: road meshes in 16 m
  tiles, shared materials, previews.
- `scripts/roads/road_system.gd`: planning, validation, grading, save/load,
  input and the optional city hooks.
- `scripts/buildings/building_catalog.gd`: the twelve definitions.
- `scripts/buildings/building_network.gd`: instances, footprint math, OBB
  overlap, road clearance, access and strict save parsing.
- `scripts/buildings/building_geometry.gd`: per-style generated geometry,
  merged surfaces, preview, selection and access line.
- `scripts/buildings/building_renderer.gd`: one mesh per tile with up to five
  surfaces and five shared vertex-color materials.
- `scripts/buildings/building_system.gd`: planning, validation, pads, access,
  construction, demolition, selection and save hooks.
- `scripts/world/city.gd`: wires terrain, roads, buildings, props and the HUD;
  arbitrates road/building tools and owns the shared grading pass.

The systems are separate: definitions, instances, validation, geometry,
rendering and interaction do not depend on each other's scene nodes.

## Save format

`user://road_network.json`

```json
{
  "version": 2,
  "seed": 424242,
  "width": 96,
  "height": 96,
  "network": {"version": 1, "nodes": [], "edges": []},
  "buildings": [
    {"id": 1, "type": "cottage", "x": 4.5, "z": -17.0,
     "rotation": 90, "width": 8.0, "depth": 7.0,
     "height": 2.78, "foundation": 2.45}
  ],
  "saved_at": "..."
}
```

`height` is the pad height, not the model height. Saved dimensions must match
the catalog for the saved type. Loading a save from another seed or size
regenerates that map first.

## Tests

Headless suite:

```bash
./tools/Godot_v4.7.2-stable_linux.x86_64 --headless --path . --script tests/verify.gd
```

The suite covers terrain generation, streaming, camera input, menu settings,
city wiring, all Day 3 road operations, and the Day 4 catalog, geometry, HUD
tabs, one building per category, rotation, access, invalid placements, road
blocking, selection, demolition, save/load, corrupted save variants, roads-only
compatibility, keyboard, mouse and touch. Exit code 0 means every check passed.

Latest measured headless timings on the test machine (not frame rates):
2,000 cached placement plans took about 5–6 ms; generating the merged untriled
geometry for four buildings took about 8–14 ms. No FPS claim is made.

## Limits

- There is no zoning, population, economy, traffic or vehicle simulation.
- Building access uses the nearest road point in front of the entrance within
  9 m. There is no pathfinding.
- A building can lose road access after demolition; it stays in place and the
  HUD marks it as having no access.
- Web and Android use the same GL Compatibility renderer. Android is built as a
  debug APK by CI; no physical-device performance claim is made.
