## Changelog

### 1.7.5
- "Guild:" in the recipe panel is now called "Who can craft", and so is its minimap menu entry; the command is `/acc craft` (`/acc guild` still works)
- Who can craft now works with GreenWall co-guilds: answers come straight back to you as a hidden whisper, because the game blocks GreenWall messages an addon sends without a click or key press

#### Gather Timers 1.3.5
- Timers and sightings are shared with GreenWall co-guilds again: they go out on your next key press, since the game only allows GreenWall messages then (this also ends the "ADDON_ACTION_BLOCKED … GreenWall" error)
- Players from co-guilds who log in get your running timers by whisper, and answer `/accgt ping` the same way
- `/accgt ping` also shows how many GreenWall messages went out on key presses and how many came back
