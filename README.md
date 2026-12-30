# Ports of Call for macOS

**Mac app 1.0.0 (build 6) · Apple silicon and Intel · macOS 11 or later**

Run a shipping company from your first freighter to a worldwide fleet. Negotiate freight contracts, plan fuel stops and repairs, then take the helm to guide your ship into port. Switch between the original 320 × 200 view and a detailed HD bridge during the same voyage.

**[Download the macOS Universal app](https://github.com/ProfDrLuigi/MacRecomp_Ports_Of_Call/releases/download/v1.0.0-build.6/Ports-of-Call-macOS-universal-1.0.0-build-6.zip)** · [SHA-256](https://github.com/ProfDrLuigi/MacRecomp_Ports_Of_Call/releases/download/v1.0.0-build.6/SHA256SUMS) · [First voyage](#your-first-voyage) · [Controls](#controls-and-saves)

[![HD bridge with a freighter crossing the world map, a dotted sea route and the simulation clock](screenshots/world-map.jpg)](screenshots/world-map.jpg)

## Getting started

**You need your own Amiga copy of Ports of Call.** For example, search Google for **"Ports of Call" MyAbandonware**. Choose the interface language in the launcher independently of the disk language.

1. Download the app ZIP above, unzip it and open **Ports of Call.app**.
2. Choose **HD** or **Classic**, select a language and click **Play**.
3. Select an 880 KiB Amiga OFS **ADF**, a **ZIP** containing an ADF, or the extracted game folder. The importer checks the game files inside the disk image, so you can keep the original archive name.

Build 6 adds support for verified English, Spanish and German Amiga 1.0 disks. The importer recognizes `PortsOfCall`, `PoC` and `PortsOfCallG`. You only need one supported disk. If you have already imported the game, you can continue with your existing installation and saves.

The app includes the importer, graphics, soundtrack and guide. It works offline and needs no Xcode, Python or external emulator. The first import stores the verified game files directly in `~/Library/Application Support/Ports of Call/`. You can start the game again without the ZIP or ADF. The launcher automatically migrates a valid earlier import and keeps your saves in `Games/`.

<img src="screenshots/launcher.png" alt="Ports of Call launcher with language, sound, full screen and graphics controls" width="594">

The launcher, game and built-in Mac guide support English, German, Italian, Spanish, Greek, Japanese, Simplified Chinese, Dutch and European Portuguese. Some translations are machine-assisted. Player and ship name fields retain the original Latin-1 character set.

## Offline manual

Open **Manual** in the launcher or press **F1** in the game. All 14 chapters are available before importing your disk. The manual follows the language selected in the launcher, even while it is open.

Press **⌘F** to search the chapters. Click a screenshot to enlarge it. **Original** opens the corresponding spread of the German manual, or the cover for the two Mac chapters. Use the arrow keys to browse all ten scans and **Esc** to return to the text.

## Your first voyage

Keep the clock stopped while you visit the **Ship Broker**. Check the ship's condition before buying and keep enough cash for repairs and fuel. Return to the bridge, press **Start** and wait for the captain's orders. Choose **Charter** before **Load** to secure a cargo and destination.

[![Captain's orders in Hamburg with a ship report, clipboard and port information](screenshots/bridge.jpg)](screenshots/bridge.jpg)

Take a tug or steer the ship yourself. The engine control sets ahead or astern power, the lower slider controls the rudder and the hourglass shows how much time remains. Aim for the marked area and slow down before reaching the berth.

[![A freighter approaching the marked berth in New York harbour](screenshots/harbour.jpg)](screenshots/harbour.jpg)

If a radar warning interrupts your voyage, watch the green echo relative to your ship at the centre of the screen. Use the engine control and rudder to change speed and heading.

[![HD radar showing a contact to port, the sweep and the ship’s heading](screenshots/radar.jpg)](screenshots/radar.jpg)

## Controls and saves

The app includes two music tracks. **Global Routes** starts when the world map appears, even with the simulation stopped. **Global Horizons** plays during purchases and planning. The lift ride is silent.

| Shortcut | Action |
| --- | --- |
| ⌘G | Switch between HD and Classic |
| ⌘P | Pause or resume |
| ⌘O / ⌘S / ⇧⌘S | Load, save or save as |
| ⌃⌘F | Toggle full screen |
| ⌘M | Toggle sound |
| Right-click | Open the game menu and adjust music and effects separately |
| F1 / ⌘F | Open the guide and search it |

The game keeps saves in `~/Library/Application Support/Ports of Call/Games/`. On exit, **Autosave** records the last state the game could safely save. If you quit during a manoeuvre, that may be just before the manoeuvre began. Select **Autosave** in the load dialog to resume.

## About the project

This independent Mac adaptation uses AppKit and Metal, with a compatibility renderer for older Macs. The [developer instructions](dev/README.md) cover building the app from source. The release includes the native frontend, HD artwork, localization, soundtrack and the complete illustrated manual. The game data comes from your own disk.

**Ports of Call** was created by Rolf-Dieter Klein and Martin Ulrich. All rights in the original game remain with their respective owners. Noto Sans is distributed under the [SIL Open Font License](dev/artwork/HD/Fonts/OFL.txt).
