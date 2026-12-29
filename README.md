# Ports of Call for macOS

**Amiga 1.1 · Mac app 1.2.22 (build 25) · Apple silicon and Intel · macOS 11 or later**

Run a shipping company from your first freighter to a worldwide fleet. Negotiate freight contracts, plan fuel stops and repairs, then take the helm to guide your ship into port. Switch between the original 320 × 200 view and a detailed HD bridge during the same voyage.

[Build on your Mac](dev/README.md) · [First voyage](#your-first-voyage) · [Controls](#controls-and-saves)

[![HD bridge with a freighter crossing the world map, a dotted sea route and the simulation clock](screenshots/world-map.jpg)](screenshots/world-map.jpg)

## Getting started

This is a source distribution. **You need your own English Amiga 1.1 disk image or its extracted files.** The build reads your copy locally, checks the required files and recompiles the 68000 program for both Mac architectures. The resulting app runs offline.

1. Install Xcode with the Metal toolchain and Python 3.10 or later.
2. Follow the [build instructions](dev/README.md) to create **Ports of Call.app**.
3. Choose **HD** or **Classic**, select a language and click **Play**.

<img src="screenshots/launcher.png" alt="Ports of Call launcher with language, sound, full screen and graphics controls" width="594">

The launcher, game and built-in Mac guide support English, German, Italian, Spanish, Greek, Japanese, Simplified Chinese, Dutch and European Portuguese. The guide follows the language in the launcher, even while the guide is open. Some translations are machine-assisted. Player and ship name fields retain the original Latin-1 character set.

## Your first voyage

Keep the clock stopped while you visit the **Ship Broker**. Check the ship's condition before buying and keep enough cash for repairs and fuel. Return to the bridge, press **Start** and wait for the captain's orders. Choose **Charter** before **Load** to secure a cargo and destination.

[![Captain's orders in Hamburg with a ship report, clipboard and port information](screenshots/bridge.jpg)](screenshots/bridge.jpg)

Take a tug or steer the ship yourself. The engine control sets ahead or astern power, the lower slider controls the rudder and the hourglass shows how much time remains. Aim for the marked area and slow down before reaching the berth.

[![A freighter approaching the marked berth in New York harbour](screenshots/harbour.jpg)](screenshots/harbour.jpg)

## Controls and saves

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

This independent Mac adaptation uses AppKit and Metal, with a compatibility renderer for older Macs. The [development folder](dev/) includes the native frontend, static translator, HD artwork, localization and two illustrated Mac guide chapters. The original executable, disk images, scanned manual, music recordings and personal saves are excluded.

**Ports of Call** was created by Rolf-Dieter Klein and Martin Ulrich. All rights in the original game remain with their respective owners. Noto Sans is distributed under the [SIL Open Font License](dev/artwork/HD/Fonts/OFL.txt).
