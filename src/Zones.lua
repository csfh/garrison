-- Zones: what is known about each battleground. Plain data and a few lookups: no game calls (tools/test_zones.lua).
--
-- WHERE THE NUMBERS COME FROM. The client's own UI source has no battleground data at all. What is here was taken, as
-- facts and in our own words, from the public addons Capping and DBM-PvP, which time a capture the same way Garrison
-- does: the map point's icon turns to a "being captured" icon (AREA_POIS_UPDATED), a bar of a fixed length starts at
-- that moment, and the next icon change ends it. The lengths were reported measured that way on this client (DBM-PvP's
-- pull requests #181 and #186: Alterac Valley 300.4-301.3 s, Arathi Basin 60.5-61.4 s over 14 captures, Darkspear
-- Islands 60.0 s), with no raw data published. We take the middle of each range: the icon change is what removes the
-- bar, so a length a little short only sits at 0:00 for a moment and a little long vanishes at 0:01. None of it has
-- been seen in our game yet: `/garrison watch` measures every capture it sees from start to end, and `/garrison dump`
-- shows the icons, maps and widgets as they really are, so these tables can be corrected from the real thing.
--
-- A battleground is an entry in DEFS; BY_INSTANCE maps the instance id (the 8th value of GetInstanceInfo()) to it. An
-- icon or object not listed here is not hidden: Tracker.lua shows it generically.

local _, Garrison = ...
local Zones = {}
Garrison.Zones = Zones

-- The map point icons (AreaPOIInfo.textureIndex) every battleground shares: index -> { side, state, kind }. state is
-- "assault" (being captured, by that side) or "held" (by that side). One table for all battlegrounds, as both addons
-- have it; DBM-PvP says this client uses the retail numbering.
Zones.ICONS = {}
local function icon(index, side, state, kind)
    if Zones.ICONS[index] ~= nil then error("Zones: icon " .. index .. " listed twice") end
    Zones.ICONS[index] = { side, state, kind }
end
-- being captured: kind, the Alliance's icon, the Horde's
for _, entry in ipairs({
    { "graveyard", 4, 14 }, { "tower", 9, 12 }, { "mine", 17, 19 }, { "lumber", 22, 24 }, { "blacksmith", 27, 29 },
    { "farm", 32, 34 }, { "stables", 37, 39 }, { "workshop", 137, 139 }, { "hangar", 142, 144 }, { "docks", 147, 149 },
    { "refinery", 152, 154 }, { "market", 208, 209 }, { "ruins", 213, 214 }, { "shrine", 218, 219 },
}) do
    icon(entry[2], "alliance", "assault", entry[1])
    icon(entry[3], "horde", "assault", entry[1])
end
-- held (DBM-PvP's table): kind, the Alliance's icon, the Horde's
for _, entry in ipairs({
    { "graveyard", 15, 13 }, { "tower", 11, 10 }, { "mine", 18, 20 }, { "lumber", 23, 25 }, { "blacksmith", 28, 30 },
    { "farm", 33, 35 }, { "stables", 38, 40 },
}) do
    icon(entry[2], "alliance", "held", entry[1])
    icon(entry[3], "horde", "held", entry[1])
end

-- One battleground:
--   name            what the owners row and the dump call it
--   maps            the uiMapIDs its points are on (DBM-PvP's), tried before the player's own map; none: the player's
--   capture         seconds a capture takes, by kind (graveyard, tower, ...)
--   captureDefault  seconds for any other kind of point being captured (a base of any sort), when all take the same
--   icons           its own icons, over the shared ones (index -> { side, state, kind })
--   flagRespawn     seconds from a flag capture to the next flag
--   npcBuff         AV only: seconds from the match's start to the NPCs' buff, and the structures whose fall counts
Zones.DEFS = {
    av = {
        name = "Alterac Valley",
        maps = { 1459 },
        capture = { graveyard = 301, tower = 301 }, -- (a mine is taken by killing its boss: no countdown)
        icons = { [3] = { "alliance", "held", "mine" }, [2] = { "horde", "held", "mine" } }, -- (Capping's mine icons)
        npcBuff = {
            seconds = 1200, -- Capping on this client: 1200 minus the match's duration, once the match is engaged
            -- POI ids of a destroyed structure: the Alliance's bunkers and the Horde's towers. Seen from the player's
            -- side, the ones that count are the enemy's.
            destroyed = {
                alliance = { [1352] = true, [1355] = true, [1380] = true, [1389] = true },
                horde = { [1362] = true, [1377] = true, [1405] = true, [1528] = true },
            },
            stacks = 4,
        },
    },
    korrak = { -- Korrak's Revenge, the Alterac Valley variant (241 s is a retail figure; nobody measured it here)
        name = "Korrak's Revenge",
        maps = { 1537 },
        capture = { graveyard = 241, tower = 241 },
    },
    ab = {
        name = "Arathi Basin",
        maps = { 1461, 1383, 837, 93 },
        capture = {},
        captureDefault = 61, -- every base: mine, lumber mill, blacksmith, farm, stables
    },
    wsg = {
        name = "Warsong Gulch",
        capture = {},
        flagRespawn = 12, -- both addons
    },
    darkspear = {
        name = "Darkspear Islands",
        maps = { 2524 },
        capture = {},
        captureDefault = 60,
        flagRespawn = 23, -- Capping 23, DBM-PvP 24 (it reports 22.2-24.4 s seen)
    },
    other = { name = "Battleground", capture = {} }, -- a battleground we have no table for: the shared icons, no lengths
}

Zones.BY_INSTANCE = {
    [30] = "av", [2197] = "korrak",
    [529] = "ab", [2107] = "ab", [1681] = "ab", [2177] = "ab",
    [489] = "wsg", [2106] = "wsg", [726] = "wsg",
    [2997] = "darkspear",
}

-- The words of a flag capture in the battleground chat, lower case, matched as plain text. Capping's technique: the line
-- comes with the Alliance's or the Horde's chat event and says "captured the" (the English client's words; another
-- language adds its own here, and /garrison watch logs the real lines). A line we cannot read counts as no capture.
Zones.FLAG_CAPTURE_TEXT = { "captured the" }

function Zones.isFlagCapture(text)
    if type(text) ~= "string" then return false end
    local lower = text:lower()
    for _, words in ipairs(Zones.FLAG_CAPTURE_TEXT) do
        if lower:find(words, 1, true) then return true end
    end
    return false
end

-- The zone key for an instance id, or nil. `isBattleground` (the game's own say) makes an unknown one "other".
function Zones.zoneFor(instanceID, isBattleground)
    local key = instanceID and Zones.BY_INSTANCE[instanceID]
    if key then return key end
    if isBattleground then return "other" end
    return nil
end

function Zones.def(key) return key and Zones.DEFS[key] or nil end

-- What a POI's icon says: side, state ("assault" | "held" | "unknown"), and the object kind when it is known.
--   def     a zone definition (Zones.def(key)), or nil (then nothing is known)
--   poi     { textureIndex, atlas }
-- The zone's own icons first, then the shared ones. Failing both, an atlas name that says a side outright
-- ("...alliance...", "...horde...") is read as held by it; anything else is "unknown", side nil.
function Zones.classify(def, poi)
    local index = poi and poi.textureIndex
    if def and index then
        local hit = def.icons and def.icons[index] or Zones.ICONS[index]
        if hit then return hit[1], hit[2], hit[3] end
    end
    local atlas = poi and type(poi.atlas) == "string" and poi.atlas:lower() or ""
    if atlas:find("alliance", 1, true) then return "alliance", "held" end
    if atlas:find("horde", 1, true) then return "horde", "held" end
    return nil, "unknown"
end

-- Seconds a capture of that kind takes in this zone, or nil (a mine in Alterac Valley, say, has no countdown). "timed"
-- is a point only the game timed (its seconds left): no length of ours applies to it.
function Zones.captureSeconds(def, kind)
    if not (def and kind) then return nil end
    return def.capture[kind] or (kind ~= "timed" and def.captureDefault) or nil
end
