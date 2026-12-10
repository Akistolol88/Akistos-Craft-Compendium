## Changelog

### 1.7.1
- Recipe vendors now also show on the minimap when they are in range; click one to mark it (`/acc vendors minimap`)
- Drop sources with known spawn points are light blue in the recipe panel: click one to open the world map with a red dot on every spawn of that creature; click a dot or type `/acc unmark` to remove them (`/acc droppins`)
- "Who in my guild can craft this?": the recipe panel has a "Guild:" line; click it to ask everyone online in your guild (and GreenWall co-guilds) running ACC, and their characters that know the recipe are listed, alts included (`/acc guild`)
- Every feature can be turned off: each has a tick box in the minimap button's right-click menu, and `/acc help` lists all the toggle commands, Gather Timers' included

#### Gather Timers 1.3.1
- Timer panel: a movable window listing every running timer with its countdown and who gathered it; click a row to open the map on that zone (`/accgt panel`)
- Respawn alerts: a warning before a node can respawn (2 minutes by default, `/accgt lead <minutes>`), when it can, and when it should be up, with a sound and an on-screen message (`/accgt alerts [lotus|thorium]`, `/accgt sound`)
- "Seen up" reports: point at a Black Lotus or Rich Thorium Vein (in the world or its minimap blip) for 2 seconds and it is marked as up for everyone you share timers with; only characters that cannot gather it themselves report it (`/accgt seen`)
- Through Far Sight or Eagle Eye, the world map opens on your zone with every known spot of the node to click (Black Lotus spots come from GatherMate2); Alt+click any other spot or ping the minimap instead. A node your character could gather itself is kept to your own characters' maps (`/accgt automap` turns the map opening off)
- A newer sighting replaces the older one, as only one node can be up at a time; gathering the node replaces the sighting with its respawn timer, and a sighting nobody gathers disappears after 15 minutes
- Rich Thorium veins are filed under the subzone whose outline you stand in, so hand-drawn outlines count (`/accgt outlines`)
- `/accgt who` lists everyone who shared timers with you lately and the version they run; the panel shows how many shared this week
- Azshara: the Ruins of Eldarath outline no longer overlaps Bay of Storms, and its south-east spawn point now belongs to Bay of Storms
