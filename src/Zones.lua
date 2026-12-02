-- Zones: what is known about each battleground. Plain data and two lookups: no game calls (tools/test_zones.lua).
--
-- EVERY NUMBER HERE IS SECONDHAND. The client's own UI source has no battleground ids at all; these are what the public
-- addons Capping and DBM-PvP measured on this client (WoW Forever, project camelot) and wrote down, taken as facts, and
-- none has been seen in our game yet. `/garrison dump` in a match is how they get checked and corrected. Where the
-- addons disagreed (a capture is 300 s in one, 301 in the other) the lower is used and the bar simply sits at zero for
-- a second. An icon or object not listed here is not hidden: Tracker.lua shows it generically.
--
-- A battleground is an entry in DEFS; BY_INSTANCE maps the instance id (the 8th value of GetInstanceInfo()) to it.

local _, Garrison = ...
local Zones = {}
Garrison.Zones = Zones

-- `capture`: seconds an assault takes to land, by object kind (no entry: no countdown, only ownership).
-- `contested`: POI icon index (AreaPOIInfo.textureIndex) -> { side that is assaulting it, object kind }. These are the
--   "being captured" icons, in the retail numbering that this client shares.
-- `controlled`: POI icon index -> side that holds it. Almost empty on purpose: only filled in from what the dump shows.
-- `npcBuff`: AV only, seconds from the match's start to the NPCs' buff, and the structures whose fall stacks it.
Zones.DEFS = {
    av = {
        name = "Alterac Valley",
        mapHint = 1459, -- the uiMapID the other addons use on this client (DBM-PvP); the dump shows the real one
        capture = { graveyard = 300, tower = 300 },
        contested = {
            [4] = { "alliance", "graveyard" }, [14] = { "horde", "graveyard" },
            [9] = { "alliance", "tower" }, [12] = { "horde", "tower" },
            [17] = { "alliance", "mine" }, [19] = { "horde", "mine" },
        },
        controlled = {},
        npcBuff = {
            seconds = 1200,
            -- POI ids of a destroyed structure: the Alliance's bunkers and the Horde's towers. Seen from the player's
            -- side, the ones that count are the enemy's.
            destroyed = {
                alliance = { [1352] = true, [1355] = true, [1380] = true, [1389] = true },
                horde = { [1362] = true, [1377] = true, [1405] = true, [1528] = true },
            },
            stacks = 4,
        },
    },
    korrak = { -- Korrak's Revenge, the Alterac Valley variant
        name = "Korrak's Revenge",
        capture = { graveyard = 241, tower = 241 },
        contested = {
            [4] = { "alliance", "graveyard" }, [14] = { "horde", "graveyard" },
            [9] = { "alliance", "tower" }, [12] = { "horde", "tower" },
            [17] = { "alliance", "mine" }, [19] = { "horde", "mine" },
        },
        controlled = {},
    },
    ab = {
        name = "Arathi Basin",
        capture = { base = 61 },
        contested = {}, -- the base icons differ by map (farm, stables, mine, ...); the dump fills this in
        controlled = {},
    },
    wsg = {
        name = "Warsong Gulch",
        flagRespawn = 12, -- seconds from a flag capture to the next flag (Capping's figure, unverified here)
        capture = {},
        contested = {},
        controlled = {},
    },
    darkspear = {
        name = "Darkspear Islands",
        capture = { base = 60 },
        contested = {},
        controlled = {},
    },
    other = { name = "Battleground", capture = {}, contested = {}, controlled = {} }, -- a battleground we have no table for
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
--   def     a zone definition (Zones.def(key)), or nil
--   poi     { textureIndex, atlas }
-- A contested icon is an assault by the side. A controlled one is held by its side. Failing both, an atlas name that
-- says a side outright ("...alliance...", "...horde...") is read as held by it; anything else is "unknown", side nil.
function Zones.classify(def, poi)
    local index = poi and poi.textureIndex
    if def and index then
        local hit = def.contested[index]
        if hit then return hit[1], "assault", hit[2] end
        local side = def.controlled[index]
        if side then return side, "held" end
    end
    local atlas = poi and type(poi.atlas) == "string" and poi.atlas:lower() or ""
    if atlas:find("alliance", 1, true) then return "alliance", "held" end
    if atlas:find("horde", 1, true) then return "horde", "held" end
    return nil, "unknown"
end

-- Seconds an assault of that object kind takes in this zone, or nil (a mine, say, has no countdown here).
function Zones.captureSeconds(def, kind)
    return def and kind and def.capture[kind] or nil
end
