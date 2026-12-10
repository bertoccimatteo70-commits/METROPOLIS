# METROPOLIS

**Play in the browser:** <https://bertoccimatteo70-commits.github.io/METROPOLIS/>

Isometric 3D city builder. This repository is the Day 1 + Day 2 build: a Godot
4.7.2 project with seeded procedural terrain, selectable maps from 48 × 48 to
256 × 256 cells, camera-driven chunk streaming, a fixed isometric camera, a main
menu, a Web build and a GitHub Actions Android debug APK.

## Procedural map

Every map is generated from a seed. The island has an irregular coastline,
basins and lakes, plains, hills, sandy beaches and water. A new seed gives a
different map with natural height transitions.

- `TerrainGenerator` is pure data. It builds a height grid with a rounded-square
  falloff, seed-driven coast variation and six `FastNoiseLite` layers (hills,
  detail, ridges, domain warp, coast detail, basins).
- You choose the map size in the main menu. Every whole size from 48 to 256 is
  allowed, and the setting is saved between sessions.
- `CityTerrain` streams terrain chunks around the camera. The camera radius sets
  the load set, with hysteresis so chunks do not flicker at the edge. Distant
  chunks unload. The HUD shows the loaded and total chunk counts.
- Each chunk is one `ArrayMesh` with vertex colours, baked ambient occlusion,
  UVs, tangents and a procedural normal map. Meshes are built over several
  frames, so generation does not freeze the game.
- A height texture drives real shallow water, depth colour and a moving foam
  edge in the water shader.
- Trees, rocks, bushes and reeds use `MultiMesh` instances on the terrain
  surface. They avoid water and steep slopes, and density adapts to map area.

The terrain, water and props use the GL Compatibility renderer, so the same
project runs on Web and Android. No downloaded textures or paid addons are used.

## Controls

- Pan: mouse drag, one-finger drag, WASD / arrow keys
- Zoom: mouse wheel, trackpad pinch, two-finger pinch, `+` / `-`
- Reset the view: `Home`
- New map: **New Map** in the HUD
- Menu: `Esc` or the Menu button

## Run locally

```bash
godot --path .
```

## Tests

The committed headless suite checks seed reproducibility, five-seed variation,
land and water presence, height continuity, non-square grids, chunk streaming,
camera bounds and zoom, menu map-size persistence, a 128 × 128 city and HUD
readouts.

```bash
godot --headless --path . --import
godot --headless --path . --script tests/verify.gd
```

The Web and Android workflows run this suite before they export.

## Build the Web version

Install the Godot 4.7.2 editor and the 4.7.2 export templates, then:

```bash
godot --headless --path . --import
godot --headless --path . --export-release "Web" website/game/index.html
python3 -m http.server 8080 --directory website
```

Open <http://localhost:8080>. The Web export uses the single-threaded template,
so it does not need COOP/COEP headers and runs on GitHub Pages.

## Android

`.github/workflows/android.yml` installs JDK 17, the Android SDK and the Godot
export templates, runs the headless suite and exports a debug APK. The
downloadable artifact is named `METROPOLIS-android-debug` and contains:

- `METROPOLIS-debug.apk`
- `SHA256SUMS.txt`

The APK targets arm64-v8a and uses a generated debug keystore. To build locally:

```bash
godot --headless --path . --export-debug "Android" build/android/METROPOLIS-debug.apk
```

A JDK 17, Android SDK build-tools and the debug keystore environment variables
`GODOT_ANDROID_KEYSTORE_DEBUG_PATH`, `GODOT_ANDROID_KEYSTORE_DEBUG_USER` and
`GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD` are required.

## Layout

```
scenes/          main menu, city and HUD scenes
scripts/core/    settings storage and scene router (autoloads)
scripts/ui/      menu, HUD, theme and skyline drawing
scripts/world/   terrain generator, streaming chunks, water, props, camera rig
shaders/         menu background, terrain, water
tests/           headless verification suite
website/         static site, game build target for CI
.github/         Web deployment and Android APK workflows
```

## Deployment

`.github/workflows/web.yml` imports the project, runs the headless suite,
exports the Web build into `website/game/` and deploys `website/` to GitHub Pages
on every push to `main`.

`.github/workflows/android.yml` builds the debug APK on every push to `main`,
and can be started manually with **Run workflow**.
