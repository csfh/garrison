# Garrison

Small status bars for the captures, timers and score of a battleground: Alterac Valley, Arathi Basin, Warsong Gulch and Darkspear Islands, and generic bars anywhere else. They show only inside a battleground, in one stack you can move, size and flip:

- **Capture progress**: a bar for every graveyard, tower or base being captured, with the point's own map icon, in two groups seen from your side: **Losing** (the enemy is taking it; full strength) and **Taking** (your side is; softer), and **Other** when the capturing side cannot be told, each soonest first. The fill is a plain red or blue, the capturing side's colour. A time marked "≤ 3:31" was already being captured when you arrived (or reloaded): the game does not say when it began, but it lands by then at the latest, and the fill shows the least it can have done. A "?" is a capture Garrison has no length for.
- **Countdown timers**: the battle's start, Alterac Valley's NPC buff (a line under the captures), the next flag after a capture in Warsong Gulch (12 seconds) and Darkspear Islands (23 seconds), started by the battleground chat line (English text only for now), and the game's own timers.
- **Score and reinforcements**: the game's own score bars and counters, as small bars (Alliance on the left).

Garrison only reads what the game shows: the battleground's UI widgets, its map points of interest and the match clock. It reads nothing the client hides during a match (the scoreboard, system and yell chat, unit health, the combat log), and says so in one line if something else turns out hidden. It does not touch the game's own frames.

The bars are drawn with the game's own art: each row is the cooldown bar (its ground, its fill tinted red or blue, its spark), captures carry the map's own icon, and the drag handle is the cooldown bar's ground with the loot roll window's grip. The words are Fira Sans Bold from Swatch, outlined, with a shadow. It needs **Swatch**, which provides the font.

## The compartment line and the page

Garrison has a line in the game's Addon Compartment (the button by the minimap). Click it for Garrison's page in the game's Settings (Options > AddOns > Garrison); right-click it to show or hide sample bars, to place and size the stack outside a battleground.

The page:

- **Bars**: a switch for each kind of bar above.
- **Position and size**: **Move the bars** (a handle shows above the stack: drag it; sample bars show outside a battleground), **Reset position** (back to the top of the screen; size and the rest stay), **Stack the bars upwards** (for a stack at the bottom of the screen), **Size**, **Width**, and **Sample bars** (show or hide).
- **Capture times**: **Record capture times**, with a **Report** button beside it, and **Clear the record**.

The game's **Defaults** button puts every setting back, the position too; what was recorded is kept.

**Not tested in the game yet.** The game's own UI has no battleground data in it, so the ids, icons and capture lengths in `Zones.lua` are taken from what other addons report for this client, and the bars for anything not in those tables are generic. **Report**, in a match, writes what the game really says (widgets, points of interest with their icons and seconds left, which map is read and why, how Garrison reads them), and **Record capture times** logs the changes and times every capture it sees from start to end (for the session). Both write to `GarrisonDB.dump`, which the game saves when you `/reload` or log out (`WTF/Account/<account>/SavedVariables/Garrison.lua`), so the tables can be corrected from the real thing. **Clear the record** empties it.

## Install

Put `src/` in the game's `Interface/AddOns/` folder under the name `Garrison` (or run `../link.sh garrison`), with Swatch beside it, then restart the game.

## How it works

Each second, and at once when a map point changes, Garrison reads the game into a plain snapshot (`Sources.lua`). `Tracker.lua` turns snapshots into bars and remembers what has to be remembered between them: it keys objectives by name, because the game gives a map point a new id as its state changes, and it starts a capture countdown only on a change it saw between two readings (or when the game itself gives the seconds left). `Display.lua` hands the bars to the stack (`Bars.lua`, with `Style.lua`'s fonts), whose place and size are kept in `GarrisonDB.layout`. `Settings.lua` builds the page and the compartment line, and `Dump.lua` is the report and the recording. `Zones.lua`, `Widgets.lua` and `Tracker.lua` are plain data and logic with no game calls, so all of it is tested offline.

### How a capture is timed

The game has no "this capture ends at" value. Its only time for a map point, `C_AreaPoiInfo.GetAreaPOISecondsLeft`, "may return nothing" (its own documentation), and whether a battleground's points carry one at all is up to the server. So a capture is timed the way the other addons time it, and the way its length was measured: the point's icon turns to a "being captured" icon, a bar of the battleground's fixed length starts at that moment (read in the event itself), and the next icon change ends it. The lengths are the middle of what DBM-PvP reports measuring on this client from icon change to icon change: 301 s in Alterac Valley (300.4-301.3), 61 s in Arathi Basin (60.5-61.4) and 60 s in Darkspear Islands. When the game does give seconds left, they are believed, and kept through readings that give none.

Three rules keep a wrong bar off the screen:

- **First sight is a limit, not a countdown**: a point already being captured when Garrison first sees it (after a loading screen or a `/reload`, or within 2 s of that while the game fills the map in) began before that sight, so it gets "≤" and the time to that sight plus its length, never a full-length countdown. If the limit runs out with no icon change, the length was wrong, and it shows "?". Every loading screen starts over, even into another match of the same battleground.
- **A gap is not a change**: a point missing from a reading, or whose icon cannot be read, is kept as it was (drawn for 3 s, then hidden until it is back). Back with the same icon, its countdown goes on; back with another icon after more than 3 s out of sight, when it changed is not known, so it is "?".
- **The end is the end**: once the match is over, capture and flag countdowns go.

With **Record capture times** on (the page), every capture is timed from icon change to icon change ("capture took 300.9 s: ...") in `GarrisonDB.dump.captures`, so your own matches show what the lengths really are.

## Tests

Offline, from the repository root, `lua5.1 tools/test_<name>.lua`:

- `test_zones.lua`: the battleground tables and the widget readers;
- `test_tracker.lua`: snapshots in, bars out, the first-reading rule above all;
- `test_bars.lua`: the stack of bars: its saved place and size put back, the lock and the handle, growing up or down, "≤" (or "<" in the game's own font), the game's art by name;
- `test_settings.lua`: the toc, the page and the compartment line, the game's Defaults;
- `test_load.lua`: the whole addon against a stub game (`tools/world.lua`), from login to leaving a battleground and going straight into the next, with the page, the report, the recording's measurements and the moves of the saved settings.

Lint: `luacheck .` from the repository root (its settings are in `.luacheckrc`).

## License

MIT. See [LICENSE](LICENSE). Copyright (c) 2026 Christoffer Hallas.

If you send a pull request or other contribution, you agree to the [CLA](CLA.md).
