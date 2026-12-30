# Ports of Call for macOS

**Version 1.0.0 · Build 10**

Run a shipping company from your first freighter to a worldwide fleet. Negotiate freight contracts, plan fuel stops and repairs, then take the helm to guide your ship into port. Switch between the original 320 × 200 view and a detailed HD bridge during the same voyage.

| Download | Requirements | How to start |
| --- | --- | --- |
| [macOS Universal](https://github.com/ProfDrLuigi/MacRecomp_Ports_Of_Call/releases/download/v1.0.0-build.10/Ports-of-Call-macOS-universal-1.0.0-build-10.zip) | macOS 11 or later, Apple silicon or Intel | Unzip and open **Ports of Call.app**. |

[SHA-256 checksum](https://github.com/ProfDrLuigi/MacRecomp_Ports_Of_Call/releases/download/v1.0.0-build.10/SHA256SUMS) · [First voyage](#your-first-voyage) · [Controls](#controls-and-saves)

[![HD bridge with a freighter crossing the world map, a dotted sea route and the simulation clock](screenshots/world-map.jpg)](screenshots/world-map.jpg)

## Getting started

**You need your own Amiga copy of Ports of Call.** For example, search Google for **"Ports of Call" MyAbandonware**. Choose the interface language in the launcher independently of the disk language.

1. Download the Universal app, unzip it and open **Ports of Call.app**. Allow the initial media download to finish.
2. Choose **HD** or **Classic**, select a language and click **Play**.
3. Select an 880 KiB Amiga OFS **ADF**, a **ZIP** containing an ADF, or an extracted game folder. The importer checks the game files inside the disk image, so you can keep the original archive name.

The importer supports verified English, Spanish and German Amiga 1.0 disks and the English 1.1 edition. Build 10 adds the 1989 English 1.1 disk from The Disc Company. It recognizes `PortsOfCall`, `PoC` and `PortsOfCallG`. You only need one supported disk. If you have already imported the game, you can continue with your existing installation and saves.

The launcher includes the disk importer and complete guide. On first launch it downloads [work.zip](work.zip) from this repository (about 98.5 MiB). The launcher verifies the archive and each extracted file before installing the media. After setup the launcher works offline as long as those files are intact. You can put away the original ADF or ZIP once the import is complete.

### Installation and game data

The macOS app is locally signed without Apple notarization. The launcher stores game data in `~/Library/Application Support/Ports of Call/`. It keeps saves in `Games/` and the downloaded graphics and music in `Work/`. Replacing the media leaves the saves intact.

<img src="screenshots/launcher.png" alt="Ports of Call launcher with language, sound, full screen and graphics controls" width="594">

The launcher, game and built-in guide support English, German, Italian, Spanish, Greek, Japanese, Simplified Chinese, Dutch and European Portuguese. Some translations are machine-assisted. Player and ship name fields retain the original Latin-1 character set.

## Offline manual

Open **Manual** in the launcher or press **F1** in the game. All 14 chapters are available before importing your disk. The manual follows the language selected in the launcher, even while it is open.

On macOS, press **⌘F** to search the chapters. Click a screenshot to enlarge it. **Original** opens the corresponding spread of the German manual, or the cover for the two Mac chapters. Use the arrow keys to browse all ten scans and **Esc** to return to the text.

## Your first voyage

Keep the clock stopped while you visit the **Ship Broker**. Check the ship's condition before buying and keep enough cash for repairs and fuel. Return to the bridge, press **Start** and wait for the captain's orders. Choose **Charter** before **Load** to secure a cargo and destination.

[![Captain's orders in Hamburg with a ship report, clipboard and port information](screenshots/bridge.jpg)](screenshots/bridge.jpg)

Take a tug or steer the ship yourself. The engine control sets ahead or astern power, the lower slider controls the rudder and the hourglass shows how much time remains. Aim for the marked area and slow down before reaching the berth.

[![A freighter approaching the marked berth in New York harbour](screenshots/harbour.jpg)](screenshots/harbour.jpg)

If a radar warning interrupts your voyage, watch the green echo relative to your ship at the centre of the screen. Use the engine control and rudder to change speed and heading.

[![HD radar showing a contact to port, the sweep and the ship’s heading](screenshots/radar.jpg)](screenshots/radar.jpg)

## Controls and saves

The soundtrack has two music tracks. **Global Routes** starts when the world map appears, even with the simulation stopped. **Global Horizons** plays during purchases and planning. The lift ride is silent.

| macOS shortcut | Action |
| --- | --- |
| ⌘G | Switch between HD and Classic |
| ⌘P | Pause or resume |
| ⌘O / ⌘S / ⇧⌘S | Load, save or save as |
| ⌃⌘F | Toggle full screen |
| ⌘M | Toggle sound |
| Right-click | Open the game menu and adjust music and effects separately |
| F1 / ⌘F | Open the guide and search it |

On macOS the game keeps saves in `~/Library/Application Support/Ports of Call/Games/`. On exit, **Autosave** records the last state the game could safely save. If you quit during a manoeuvre, that may be just before the manoeuvre began. Select **Autosave** in the load dialog to resume.

## About the project

The macOS launcher uses AppKit and Metal, with a compatibility renderer for older Macs. The [developer instructions](dev/README.md) explain how to build and test the Universal app. The game data comes from your own disk.

**Ports of Call** was created by Rolf-Dieter Klein and Martin Ulrich. All rights in the original game remain with their respective owners. Noto Sans is distributed under the [SIL Open Font License](dev/artwork/HD/Fonts/OFL.txt).
