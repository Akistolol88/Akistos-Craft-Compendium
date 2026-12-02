## Changelog

### 1.6.0
- The minimap button's right-click menu now has tick boxes for every on/off setting: recipe vendor map pins, recipe drops in tooltips, recipe drops in combat, and (with Gather Timers loaded) gather timers on the map, Rich Thorium subzones and timer sharing

#### Gather Timers 1.1.0
- Timers are now shared with your guild: when you mine a Rich Thorium Vein or pick a Black Lotus, everyone online in your guild who runs Gather Timers gets the timer on their map, and a chat line confirms where it was sent
- With [GreenWall](https://www.curseforge.com/wow/addons/greenwall) installed, timers are also shared with every guild in your GreenWall confederation
- When you log in, guildmates who are online send you the timers that are running, so you catch up on what was gathered while you were away
- `/accgt share` (or the minimap menu) turns sharing on or off
- `/accgt ping` tests sharing: it checks that your messages get through the guild channel and GreenWall, and lists who else online runs Gather Timers
- Timers from other realms, timers from the future and timers that have already finished are ignored, and `/accgt test` timers are never shared
- Timers now start on every client language (German, French, Spanish, Russian, Korean, Chinese, Portuguese and Italian), not just English; node names are taken from GatherMate2's translations
- Rich Thorium subzone names on the world map no longer have the node icon in front of them, so they are not mistaken for GatherMate2 nodes
- Azshara: the Bay of Storms subzone outline now reaches further west
