<div align="center">

# Guild Ledger: Forever

**All-in-One Guild Management, Treasury, LFG, Achievements, Professions & Multimodal Travel GPS for World of Warcraft: Forever**

[![WoW Interface](https://img.shields.io/badge/WoW%3A%20Forever-16001-E5B842?style=for-the-badge)](https://github.com/realHachiDog/Guild-Ledger-Forever)
[![Version](https://img.shields.io/badge/Version-1.7.5-38D975?style=for-the-badge)](https://github.com/realHachiDog/Guild-Ledger-Forever/releases)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero%20External%20Libs-66CCFF?style=for-the-badge)](#architecture)
[![Locales](https://img.shields.io/badge/Locales-EN%20%7C%20HU%20%7C%20DE-8A63D2?style=for-the-badge)](#community-translations)
[![License](https://img.shields.io/badge/License-GPL--3.0-blue?style=for-the-badge)](LICENSE)

</div>

---

## Overview

**Guild Ledger: Forever** is a modern, lightweight, zero-dependency guild suite built specifically for **WoW: Forever (Interface `16001`)**. Everything syncs peer-to-peer across your guild in real time using a custom compressed binary/text dual-stack protocol — no external libraries, no companion apps required.

---

## Key Features

### Guild Operations & Economy
- **Treasury & Campaign Goals:** Automatic Guild Bank ledger scanning, live balance sync, donation leaderboards, and Officer-managed guild savings campaigns with live progress bars.
- **Remote Guild Bank Viewer:** Browse your guild bank tabs and items from anywhere in Azeroth.
- **Guild Achievements & Leveling (1–60):** 45+ custom guild achievements, Guild XP & Leveling progression, and Blizzard-style animated golden toast banners.
- **Alt Tracker & Armory Inspect:** Automatic main/alt linking across guild members plus remote talent & gear inspection.
- **Guild-Only Rank Chat Badges:** Customizable PvP military crest badges per guild rank, scoped cleanly to Guild and Officer chat.

### Group Play & Community
- **Guild LFG & Scheduled Runs:** Dungeon, Raid, and PvP group finder with role signups, pre-scheduled guild runs, and instant alerts (20 customizable WoW sound presets).
- **I Need Help (Quest Assistance):** One-click elite/group quest help requests with live ETA badges and automatic **Auto-GPS** routing when you click **Assist**.
- **Professions & Work Orders:** Searchable guild-wide recipe directory, reagent breakdowns, and a guild crafting Work Order board.
- **Officer Invite Tickets:** Verified alt/main guild invite popups for officers with one-click copyable `/ginvite` commands.

### Multimodal Travel GPS & Navigation (`GuildLedger_Nav`)
- **Offline Navmesh Pathfinding:** Computes true road/terrain walking paths across Eastern Kingdoms and Kalimdor — no straight-line placeholders.
- **Multimodal Routing:** Combines walking, Flight Masters (with Taxi Map destination highlights and Known vs. Undiscovered Flight Master pins), Boats, Zeppelins, Deeprun Tram (live Track 1 / Track 2 Minimap rails & platform status pill), Hearthstone, and class teleports.
- **World Map Party Routes:** Draws your party members' live class-colored routes to the dungeon entrance, including cross-continent transit bridges.
- **3D Navigation Arrow & Minimap Path:** Draggable 3D HUD arrow, live World Map & Minimap route lines, and `/way` waypoint support.

---

## Package Structure

When installed via CurseForge (or extracted from a release `.zip`), the suite installs 4 modular folders into `Interface\AddOns\`:

| Addon Folder | Role |
| :--- | :--- |
| **`GuildLedgerForever`** | Core guild suite, UI, P2P sync engine, and travel HUD |
| **`GuildLedger_Nav`** | Standalone navmesh routing engine |
| **`GuildLedger_Nav_EK`** | Eastern Kingdoms navmesh data (load-on-demand) |
| **`GuildLedger_Nav_Kalimdor`** | Kalimdor navmesh data (load-on-demand) |

---

## Installation

### CurseForge (Recommended)
Install **Guild Ledger: Forever** through the CurseForge app — all 4 folders are packaged and updated automatically.

### Manual Installation
1. Download the latest release `.zip` from [Releases](https://github.com/realHachiDog/Guild-Ledger-Forever/releases).
2. Extract all 4 folders (`GuildLedgerForever`, `GuildLedger_Nav`, `GuildLedger_Nav_EK`, `GuildLedger_Nav_Kalimdor`) into:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\
   ```
3. Restart the game or run `/reload`.

---

## Quick Slash Commands

| Command | Description |
| :--- | :--- |
| `/glf` | Toggle the Guild Ledger main window |
| `/way <x> <y> [label]` | Start GPS navigation to map coordinates |
| `/glf help` | Show available commands |

---

## Architecture

- **100% Pure Lua 5.1 + Native WoW `16001` APIs:** Zero external libraries (`Ace3`, `LibDeflate`, `LibSerialize` are not used).
- **Compressed Dual-Stack P2P Sync (`GLF2`):** Epidemic gossip synchronization with combat gating, token-bucket rate limiting, and ~70–80% payload compression.
- **5-Tab Settings Panel:** Fine-grained toggles for GPS & Travel, Map & Party, Alerts & Audio, System & UI, and Rank Badges.

---

## Community Translations

Want to help translate **Guild Ledger: Forever** into your language? Contributions are always welcome!

| Language | File | Status |
| :--- | :--- | :--- |
| English (Master) | [`Locales/enUS.lua`](Locales/enUS.lua) | Complete |
| Hungarian | [`Locales/huHU.lua`](Locales/huHU.lua) | Complete |
| German | [`Locales/deDE.lua`](Locales/deDE.lua) | Complete |

### How to Contribute a Translation
1. Fork this repository and open [`Locales/enUS.lua`](Locales/enUS.lua) as the reference.
2. Copy it to a new locale file (for example `Locales/frFR.lua`, `Locales/esES.lua`, `Locales/ruRU.lua`, `Locales/plPL.lua`) or improve an existing locale file.
3. Translate only the string values on the right side of `=`.
4. **Important:** Keep all format placeholders (`%s`, `%d`, `%%`) and WoW color codes (`|cff...|r`) intact.
5. Open a **Pull Request** — partial translations are completely safe, as any missing key automatically falls back to English.

---

## Credits & Third-Party Licenses

**Guild Ledger: Forever** includes modified and adapted navigation components derived from the following open-source **GPL-3.0-or-later** projects:

- **Shortest Path Forever** — Copyright © 2026 Cillian Berragan ([github.com/cjber/shortest-path-forever](https://github.com/cjber/shortest-path-forever)), licensed under **GPL-3.0-or-later**. Walking-map format and core pathfinding algorithms (`GuildLedger_Nav/Routing/Path.lua`, `PathGrid.lua`, `PathJobs.lua`, `Nav/Nav0.lua`, `Nav/Nav1.lua`).
- **Polestar** — Copyright © 2026 The Polestar authors, licensed under **GPL-3.0-or-later**. Navigation cost tables, chokepoints, and walking-map adaptations (`GuildLedger_Nav/`, `GuildLedger_Nav_EK/`, `GuildLedger_Nav_Kalimdor/`), further modified and adapted for Guild Ledger: Forever.
- **Leffe's Navigation Maps** — Navigation surface and floor data used in the packed Eastern Kingdoms and Kalimdor walking maps.

All original copyright and license headers are preserved in the respective source files in full compliance with the GNU General Public License v3.0.

---

## License

Licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE) for details.
