# Garrison

Part of **Brassware**, our set of World of Warcraft addons (Almanac, Atelier, Automaton, Brassware, Garrison, Halo, Swatch, Tally, Tether, Toaster). With the Brassware addon installed, this addon's
minimap button is shown in its flyout instead of on the minimap's rim.

Small status bars for the captures, timers and score of a battleground: Alterac Valley, Arathi Basin, Warsong Gulch and Darkspear Islands, and generic bars anywhere else. They show only inside a battleground, in one stack you can move, size and flip:

- **Capture progress**: a bar for every graveyard, tower or base being captured, with the point's own map icon, in two groups seen from your side: **Losing** (the enemy is taking it; full strength) and **Taking** (your side is; softer), and **Other** when the capturing side cannot be told, each soonest first. The fill is the capturing side's colour. A time marked "≤ 3:31" was already being captured when you arrived (or reloaded): the game does not say when it began, but it lands by then at the latest, and the fill shows the least it can have done. A "?" is a capture Garrison has no length for.
- **Countdown timers**: the battle's start, Alterac Valley's NPC buff (a line under the captures), the next flag after a capture in Warsong Gulch (12 seconds) and Darkspear Islands (23 seconds), started by the battleground chat line (English text only for now), and the game's own timers.
- **Score and reinforcements**: the game's own score bars and counters, as small bars (Alliance on the left).

Garrison only reads what the game shows: the battleground's UI widgets, its map points of interest and the match clock. It reads nothing the client hides during a match (the scoreboard, system and yell chat, unit health, the combat log), and says so in one line if something else turns out hidden. It does not touch the game's own frames.

**Not tested in the game yet.** The game's own UI has no battleground data in it, so the ids, icons and capture lengths in `Zones.lua` are taken from what other addons report for this client, and the bars for anything not in those tables are generic. `/garrison dump` in a match shows what the game really says (widgets, points of interest with their icons and seconds left, which map is read and why, how Garrison reads them), and `/garrison watch` logs the changes and times every capture it sees from start to end; both write to `GarrisonDB.dump` (saved when you `/reload` or log out), so the tables can be corrected from the real thing.

| Command | |
|---|---|
| `/garrison` | opens the settings |
| `/garrison sample` | shows or hides sample bars, to place the stack outside a battleground |
| `/garrison unlock` / `lock` | drag the stack (a handle shows) or fix it |
| `/garrison reset` | position and settings back to the defaults |
| `/garrison dump` | what the game says here: widgets, map points, how they are read |
| `/garrison watch` | switches the change log on or off; while on, every capture is timed (`GarrisonDB.dump.captures`) |
| `/garrison minimap` | shows or hides the minimap button |

**Swatch is required** (since 0.4.0): Garrison draws nothing itself. Its bars, settings page, minimap button and chat lines are Swatch's Views (`Swatch.Views`), which draw with Swatch's design tokens. **Atelier** is optional: with it a look can restyle the bars' fill, face, border, gloss, spark and text (saved as `@Garrison/...`, as before), and its studio shows a sample stack.

## Installing

For the Forever client (interface 16001). Download `Garrison-<version>.zip` from the
[latest release](https://github.com/csfh/garrison/releases/latest) and unzip it into the game's `Interface/AddOns` folder (the zip
holds the `Garrison` folder). Or, from a checkout, copy `src` into `Interface/AddOns` and name the copy `Garrison`.

## How it works

Each second, and at once when a map point changes, Garrison reads the game into a plain snapshot (`Sources.lua`). `Tracker.lua` turns snapshots into bars and remembers what has to be remembered between them: it keys objectives by name, because the game gives a map point a new id as its state changes, and it starts a capture countdown only on a change it saw between two readings (or when the game itself gives the seconds left). Garrison keeps the models and the controllers; Swatch has the Views. `Display.lua` hands the bars to `Swatch.Views.BarStack`, `Settings.lua` says what is on the settings page (`Views.SettingsPage`), `Minimap.lua` is a few lines of `Views.MinimapButton`, and `Commands.lua` is `/garrison`. Garrison makes no frame that shows (only `Sources.lua`'s two invisible ones, for its events and its poll) and holds no colour, size, font or file: `brassware/scripts/tests/test_mvc.lua` fails if it does. `Zones.lua` and `Widgets.lua` are plain data and readers with no game calls, so all of it but the drawing is tested offline.

### How a capture is timed

The game has no "this capture ends at" value. Its only time for a map point, `C_AreaPoiInfo.GetAreaPOISecondsLeft`, "may return nothing" (its own documentation), and whether a battleground's points carry one at all is up to the server. So a capture is timed the way the other addons time it, and the way its length was measured: the point's icon turns to a "being captured" icon, a bar of the battleground's fixed length starts at that moment (read in the event itself), and the next icon change ends it. The lengths are the middle of what DBM-PvP reports measuring on this client from icon change to icon change: 301 s in Alterac Valley (300.4-301.3), 61 s in Arathi Basin (60.5-61.4) and 60 s in Darkspear Islands. When the game does give seconds left, they are believed, and kept through readings that give none.

Three rules keep a wrong bar off the screen:

- **First sight is a limit, not a countdown**: a point already being captured when Garrison first sees it (after a loading screen or a `/reload`, or within 2 s of that while the game fills the map in) began before that sight, so it gets "≤" and the time to that sight plus its length, never a full-length countdown. If the limit runs out with no icon change, the length was wrong, and it shows "?". Every loading screen starts over, even into another match of the same battleground.
- **A gap is not a change**: a point missing from a reading, or whose icon cannot be read, is kept as it was (drawn for 3 s, then hidden until it is back). Back with the same icon, its countdown goes on; back with another icon after more than 3 s out of sight, when it changed is not known, so it is "?".
- **The end is the end**: once the match is over, capture and flag countdowns go.

With `/garrison watch` on, every capture is timed from icon change to icon change ("capture took 300.9 s: ...") in `GarrisonDB.dump.captures`, so your own matches show what the lengths really are.

## Tests

Offline, from the repository root: `lua5.1 tools/test_<name>.lua` (`test_zones.lua`: the battleground tables and the widget readers; `test_tracker.lua`: snapshots in, bars out, the first-reading rule above all; `test_load.lua`: the whole addon against a stub game, with Swatch's real Views loaded first (`../swatch/src`), from login to leaving a battleground and going straight into the next, with the page, the commands, the dump, the watch's measurements and the move of the saved settings to 0.4.0's).
`brassware/scripts/run_tests.sh` (the brassware repository, with the repositories side by side) runs the tests of every addon.

Lint: `luacheck --std lua51 src tools` from the repository root (its settings are in `.luacheckrc`).

## Licence

MIT, see [LICENSE](LICENSE).
