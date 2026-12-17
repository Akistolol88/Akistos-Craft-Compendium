# Akistos Craft Compendium

A World of Warcraft Classic Era addon for crafters and gatherers: every profession recipe in the game with its sources and materials, what each of your characters knows, who on your realm can craft it for you, profession cooldowns for all your alts, and shared respawn timers for Black Lotus and Rich Thorium Veins.

**Download:** [CurseForge](https://www.curseforge.com/wow/addons/akistos-crafting-compendium) · **Source and issues:** [GitHub](https://github.com/Akistolol88/Akistos-Craft-Compendium)

## Features

### Recipe browser
- **All professions**: Alchemy, Blacksmithing, Cooking, Enchanting, Engineering, First Aid, Fishing, Herbalism, Leatherworking, Mining, Skinning and Tailoring
- **Where every recipe comes from**: trainer, vendor (with price and reputation), creature drop with drop rate, quest, world drop, chest or holiday event
- **Materials** with quantities, skill levels, and what the recipe makes
- **Gathering info**: vein locations and smelting, herb zones, fishing zones, skinning levels
- **Known / Not Known** for every recipe, and which of your characters knows it, also in item tooltips
- **Shift-click** recipes and items to link them in chat

### Finding vendors, trainers and drops
- Recipe vendors as pins on the world map and minimap, with the recipes they sell and the prices
- Click a vendor or trainer in a recipe to mark them: a marker on the world map and minimap, an arrow when you are close, and a button that targets them
- Click a creature under "Drops from" to see its spawn points on the world map
- Creature tooltips list the recipes that creature can drop, with the drop rate

### In your profession window
- Search your recipes by name, or show only the ones you have materials for
- A side panel lists the recipes you are still missing and where to get them

### Who can craft
- Click **Who can craft** in a recipe to ask everyone online on your realm who uses this addon, whatever their guild
- Answers include their alts that know the recipe
- For transmutes and Mooncloth, you also see each character's cooldown: ready, or the exact time left

### Profession cooldown tracker
- Mooncloth, transmute and Salt Shaker cooldowns of all your characters on the realm, in their own movable window
- Character name and time left as days:hours:minutes:seconds, or "ready", counting down even while you play another character or are logged out
- Listed in chat at login, with a message when a cooldown becomes ready while you play

### Gather Timers (included)
- **Respawn timers** for Black Lotus (per zone) and Rich Thorium Veins (per spawn group), started automatically when you gather, on the world map and in a small panel
- **Alerts** before a node can respawn, with optional sound and on-screen message
- **Shared** automatically with everyone on your realm who uses the addon
- **Seen up reports**: point at a node you cannot gather for two seconds and others are told it is up
- **Far Sight, Eagle Eye and Mind Vision**: nodes you spot are marked on your own characters' maps only
- **Always running**: timers keep counting while you are logged out and show on all your characters on the realm
- **Any game language**: gathered nodes are recognised in every client language

## Installation

Install from [CurseForge](https://www.curseforge.com/wow/addons/akistos-crafting-compendium) with your addon manager, or by hand:

1. Download the latest file from CurseForge and unzip it
2. Put both folders, `AkistosCraftCompendium` and `AkistosCraftCompendium_GatherTimers`, in
   ```
   World of Warcraft/_classic_era_/Interface/AddOns/
   ```
3. Start the game, or type `/reload` if you are updating

## How to use

1. **Click the minimap button** or type `/acc` to open the browser. Pick a profession, then click a recipe for its details.
2. **Right-click the minimap button** for a menu with the cooldown window, the timer panel and an on/off tick box for nearly every feature.
3. **Log in once on each character** and open its profession windows, so the addon learns which recipes and cooldowns it has.

### Commands

| Command | What it does |
|---|---|
| `/acc` | Open the recipe browser |
| `/acc help` | List all commands |
| `/acc cooldowns` | Show or hide the cooldown window (short: `/acc cd`) |
| `/acc cooldowns alerts` | Cooldowns in chat at login and when one is ready, on or off |
| `/acc cooldowns share` | Include your cooldowns in Who can craft answers, on or off |
| `/acc craft` | Who can craft (asking and answering), on or off |
| `/acc vendors` | Recipe vendor pins on the world map, on or off |
| `/acc vendors minimap` | Recipe vendor pins on the minimap, on or off |
| `/acc drops` | Recipe drops in creature tooltips, on or off |
| `/acc drops combat` | The same while in combat |
| `/acc droppins` | Showing a creature's spawn points when you click it, on or off |
| `/acc unmark` | Remove the marked vendor or trainer and the spawn points |
| `/acc minimap` | Show or hide the minimap button |

| Gather Timers | What it does |
|---|---|
| `/accgt` | List running timers |
| `/accgt panel` | Show or hide the timer panel |
| `/accgt ping` | See who is online with the addon and which version they run |
| `/accgt who` | Everyone who shared timers with you lately |
| `/accgt share` | Sharing timers, on or off |
| `/accgt alerts [lotus\|thorium]` | Respawn alerts, on or off |
| `/accgt sound` | Alert sound and on-screen message, on or off |
| `/accgt raid` | Hold back alert sound and message in raid groups, on or off |
| `/accgt lead <minutes>` | How long before a respawn you are warned (0 = off) |
| `/accgt seen` | Seen up reports, on or off |
| `/accgt seen lotus\|thorium` | Report the node where you stand as up |
| `/accgt map` | Timers on the world map, on or off |
| `/accgt subzones` | Rich Thorium spawn areas on the world map, on or off |
| `/accgt automap` | Opening the world map by itself after a Far Sight, Eagle Eye or Mind Vision sighting, on or off |
| `/accgt clear` | Remove all timers on this realm |
| `/accgt help` | List the remaining commands |

## Good to know

- Other players only show up in Who can craft, shared timers and `/accgt ping` if they are online on your realm, use this addon and have the feature turned on.
- The addon talks to other players through a hidden chat channel it joins about 15 seconds after login. You never see its messages. If you turn off both Who can craft and timer sharing, it leaves the channel.
- Who can craft answers send the names of your characters that know the recipe. Turn that off with `/acc craft`, or only the cooldowns with `/acc cooldowns share`.
- The Black Lotus in the Dire Maul arena comes with a boss, not a timer, so it is never shared.

## Data sources

- **[Wowhead](https://www.wowhead.com)**: drop rates, item data, NPC locations and recipe sources from its Classic Era database.
- **[Blizzard Entertainment](https://develop.battle.net)**: additional game data from the official WoW Game Data API.
- **[Questie](https://github.com/Questie/Questie)**: world map positions from Questie's NPC database.
- **[GatherMate2](https://www.curseforge.com/wow/addons/gathermate2)**: the Rich Thorium Vein node icon (`Media/RichThorium.tga`) and Gather Timers' translated node names (GPL-2.0-or-later).
- **[cmangos classic-db](https://github.com/cmangos/classic-db)**: the Rich Thorium Vein spawn groups used by Gather Timers (GPL-3.0).

This addon is a fan project and is not affiliated with or endorsed by Wowhead, Blizzard Entertainment, Questie, GatherMate2 or cmangos. World of Warcraft is a trademark of Blizzard Entertainment, Inc.
