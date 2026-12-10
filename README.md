# METROPOLIS

**Play in the browser:** <https://bertoccimatteo70-commits.github.io/METROPOLIS/>

Isometric 3D city builder. This repository is the Day 1 foundation: a Godot 4
project with a 64 × 64 island, a fixed isometric camera, a main menu and a web
build that deploys to GitHub Pages.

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
- Menu: `Esc` or the Menu button

## Layout

```
scenes/          main_menu, city and HUD scenes
scripts/core/    settings storage and scene router (autoloads)
scripts/ui/      menu, HUD, theme and skyline drawing
scripts/world/   terrain, props, isometric camera rig
shaders/         menu background, terrain grid, water
website/         static site, game build target for CI
.github/         web build and GitHub Pages deployment
```

## Deployment

`.github/workflows/web.yml` imports the project, installs Godot and the web
export templates, exports the build into `website/game/`, and deploys
`website/` to GitHub Pages on every push to `main`.
