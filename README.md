# Akistos Craft Compendium

A World of Warcraft Classic Era addon for browsing every crafting and gathering recipe in the game — where to learn it, what it costs to make, and which of your characters already knows it.

## Features

- **All professions** — Alchemy, Blacksmithing, Cooking, Enchanting, Engineering, Fishing, First Aid, Herbalism, Leatherworking, Mining, Skinning, Tailoring
- **Recipe sources** — trainer name and location, vendor (with reputation requirements), creature drop with drop rate, quest reward, world drop, book, or holiday event
- **Full material list** with quantities for every craftable recipe
- **Training ranks** — Apprentice through Artisan shown in every profession's Misc tab, with shift-click linking
- **Gathering info** — Mining vein locations and smelting recipes; Herbalism herb zones; Skinning skill colour bands and max mob level calculator
- **Account-wide tracking** — Known / Not Known label on every recipe; lists which alts know it
- **Tooltip integration** — hover any recipe item link in chat or inventory to see Known / Not Known status
- **Shift-click linking** — insert recipe, item, or quest links directly into chat
- **Minimap button** — drag to reposition, right-click for options, toggle with `/acc minimap`
- **Persistent state** — selected profession, category, and page remembered across sessions
- **Engineering specialization** — Gnomish and Goblin recipes flagged accordingly

## Installation

1. Download or clone this repository
2. Copy the `AkistosCraftCompendium` folder into your WoW Classic Era addons directory:
   ```
   World of Warcraft/_classic_era_/Interface/AddOns/AkistosCraftCompendium
   ```
3. Launch WoW Classic Era and log in
4. Type `/acc` in chat to open the compendium

## Commands

| Command | Description |
|---|---|
| `/acc` | Toggle the compendium window |
| `/acc minimap` | Toggle the minimap button |
| `/acc help` | Show all available commands |

## Features to Come

- **Recipe search** — filter recipes by name directly inside your Blizzard profession window
- **Missing recipe scanner** — see at a glance which recipes your current character is still missing for each profession they have trained

## Data Sources

Game data used in this addon was gathered from the following sources:

- **[Wowhead](https://www.wowhead.com)** — drop rates, item data, NPC locations, and recipe sources were scraped from Wowhead's Classic Era database.
- **[Blizzard Entertainment](https://develop.battle.net)** — additional game data retrieved via the official Battle.net / WoW Game Data API.
- **[Questie](https://github.com/Questie/Questie)** — world map positions of the recipe vendors come from Questie's NPC database.
- **[GatherMate2](https://www.curseforge.com/wow/addons/gathermate2)** — the Rich Thorium Vein node icon (`Media/RichThorium.tga`) comes from GatherMate2's artwork, and Gather Timers' translated node names come from GatherMate2's locale files (both GPL-2.0-or-later).
- **[cmangos classic-db](https://github.com/cmangos/classic-db)** — the Rich Thorium Vein spawn groups used by the Gather Timers sub-addon come from the cmangos Classic world database (GPL-3.0).

This addon is a fan project and is not affiliated with or endorsed by Wowhead, Blizzard Entertainment, Questie, GatherMate2 or cmangos. World of Warcraft is a trademark of Blizzard Entertainment, Inc.

## Project Status

🚧 In active development — WoW Classic Era (patch 1.15)
