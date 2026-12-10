# METROPOLIS

**Play in the browser:** <https://bertoccimatteo70-commits.github.io/METROPOLIS/>

Isometric 3D city builder. This repository is the Day 2 build: a Godot 4
project with a seeded, procedural 64 × 64 island, a fixed isometric camera, a
main menu and a web build that deploys to GitHub Pages.

## Procedural map

Every map is generated from a seed. The island has an irregular coastline,
plains, hills, sandy beaches and water; a new seed gives a different map.

- `TerrainGenerator` is pure data: it builds a height grid with a rounded-square
  falloff and four `FastNoiseLite` layers (hills, detail, ridges, domain warp).
- `Terrain` splits the map into 4 × 4 chunks of 16 × 16 cells (16 chunks on
  the 64 × 64 map). Each chunk is one `ArrayMesh`, built over several frames
  (three chunks per frame), so the game does not freeze. The old map stays
  hidden until the new one is ready.
- A small R8 height texture is passed to the water shader, which draws shallow
  water and a moving foam line from the real sea depth.
- Trees and rocks are four `MultiMesh` nodes placed on `get_height_at()`, and
  they avoid water and steep slopes.
- The camera limits and the water plane follow the map size; the terrain API
  already supports larger maps.
- The HUD shows the seed and the map size. **New Map** generates a new seed;
  **Menu** returns to the main menu.

Shaders use flat colors and noise, no downloaded textures. The terrain is
rendered with the GL Compatibility renderer, which works on web and Android.

## Stack

- Godot 4.7.2, GDScript
- GL Compatibility renderer, so one project runs on desktop, web and Android
- No third-party addons, no assets downloaded at runtime

## Run locally

```bash
godot --path .
```

## Android

The repository includes an Android export preset (arm64-v8a, debug signing).
With a JDK 17 and the Android SDK build-tools installed, run:

```bash
godot --headless --path . --export-debug "Android" build/android/METROPOLIS.apk
```

## Build the web version

Install the Godot 4.7.2 editor and the 4.7.2 export templates, then:

```bash
godot --headless --path . --import
godot --headless --path . --export-release "Web" website/game/index.html
python3 -m http.server 8080 --directory website
```

Open <http://localhost:8080>. The web export uses the single-threaded template,
so it does not need COOP/COEP headers and runs on GitHub Pages.

## Controls

- Pan: mouse drag, one-finger drag, WASD / arrow keys
- Zoom: mouse wheel, pinch, trackpad pinch
- New map: **New Map** in the HUD
- Menu: `Esc` or the Menu button

## Layout

```
scenes/          main_menu, city and HUD scenes
scripts/core/    settings storage and scene router (autoloads)
scripts/ui/      menu, HUD, theme and skyline drawing
scripts/world/   terrain generator, chunks, water, props, isometric camera rig
shaders/         menu background, terrain, water
website/         static site, game build target for CI
.github/         web build and GitHub Pages deployment
```

## Deployment

`.github/workflows/web.yml` imports the project, installs Godot and the web
export templates, exports the build into `website/game/`, and deploys
`website/` to GitHub Pages on every push to `main`.
