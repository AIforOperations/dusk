# Dusk

Control the brightness and contrast of your external monitor from your Mac. Four presets, shortcuts, red mode and grey mode. No more buttons under the screen.

## Install

You need a Mac with an Apple chip, macOS 15 or later, and Apple's free Command Line Tools (`xcode-select --install`).

With Claude Code, ask:

> Install Dusk on my Mac from https://github.com/AIforOperations/dusk

Or by hand:

```sh
git clone https://github.com/AIforOperations/dusk.git
cd dusk
./build.sh
open ~/Applications/Dusk.app
```

To remove it, quit Dusk and delete `~/Applications/Dusk.app`.

## Use

Open Dusk from Spotlight. It has no Dock or menu bar icon. Close the panel with Escape, the cross or a click outside. The shortcuts work until you click Quit.

| Action | Keys |
|---|---|
| Code, Read, Video, Night | Ctrl + Option + 1 to 4 |
| Brightness down, up | Ctrl + Option + minus, equals |

To change a preset, choose it, move the sliders and click "Save to ...". Below 0, the monitor is at its lowest and Dusk dims the picture.

## Change it

Ask Claude, or edit the code, run `./build.sh` again and open Dusk. The build quits the running copy first.

| What | Where |
|---|---|
| Shortcuts | `registerHotkeys` in `src/main.swift`, `hotkey` in `src/model.swift` |
| First presets | `Preset.defaults` in `src/model.swift` |
| Look | `src/views.swift` |
| Red levels | `RedLevel` in `src/red_engine.swift` |
| Monitor control (DDC/CI) | `src/monitor.swift` |
| Grey mode | `src/grey.swift` |
| Icon | `icon/draw.swift`, then delete `icon/dusk.icns` |

## Good to know

- The monitor must support DDC/CI, and it must be on in the monitor's menu. Most monitors have it. Some hubs and adapters block it.
- Dusk runs only on your Mac. It sends nothing over the internet and asks for no permissions.
- It uses private Apple functions for monitor control and grey mode. A macOS update can break them.
- Tested on a MacBook Air M4 with an LG 27UP650K and macOS 27.

`artifact/index.html` is the product page, a Claude artifact.

MIT License. Prepared by [AIforOperations](https://aiforoperations.io).
