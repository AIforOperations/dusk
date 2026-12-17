# Dusk

Brightness, contrast, extra dimming and red mode for an external monitor on a Mac with an Apple chip.

- `artifact/index.html`: the Claude artifact. In a browser it shows the product page, installed as an app it controls the monitor. No compiled code: the helper inside the page runs through `osascript`.
- `src/`, `build.sh`, `icon/`: the native Mac app. `./build.sh` builds `~/Applications/Dusk.app` and the `redswitch` command in `~/.local/bin`.
- `presets_backup.json`: the presets saved in the native app on 17 Dec 2026.

Brightness and contrast go over DDC/CI. Below 0 and in red mode, the display's gamma table is changed, which macOS resets when Dusk ends.
