-- Tracker: a snapshot of the game goes in, a list of bars comes out. Holds what has to be remembered between snapshots
-- (which objectives are being assaulted and since when). Pure: no game calls (tools/test_tracker.lua).
--
--   local tracker = Tracker.new(enabled)   `enabled` is the saved switch per kind of bar (kept by reference)
--   local bars, info = tracker:update(snapshot)
--   tracker:note(fact)                     one fact the game reported (the battle's start timer, its stop, a
--                                          battleground chat line, the match ending). Remembered until reset.
--   tracker:reset()                        a new battleground: the clock and the capture memory start over
--   tracker:points()                       the points in memory, in their order (names)
--   tracker:point(name)                    one point: side, state, kind. Nil when it is not in memory.
--   tracker:takeEvents()                   captures that ended since the last take. Dump writes them down; this is
--                                          the only capture decision it gets (it does not read the memory below).
--   Tracker.sample()                       a few made-up bars, for the page's "show sample bars"
--
-- snapshot = {
--   now        GetTime() (the clock the bars run on)
--   stamp      when the game was last read (so a cached reading can be drawn at a later `now`; default: now)
--   serial     which reading this is (a new number for each reading; default: stamp). Two readings can share a stamp:
--              GetTime() stands still within a frame, and the game can be read twice in one
--   zone       a Zones key, or nil (not in a battleground: no bars)
--   mapID      the map the POIs were read from; nil means "could not tell yet": the POIs are not trusted or seeded
--   pois       { { id, name, textureIndex, atlas, secondsLeft } }   (secondsLeft: > 0 only when the game gave a time)
--   widgets    { Widgets.normalize(...) }  in the game's order
--   matchState "engaged" | ... | nil      matchDuration  whole seconds the match has run, or nil
--   gate       { endsAt, total } | nil    the "battle begins" countdown, when this snapshot brings one (the tests).
--                                          Live play leaves it out: note() remembered it, and that one is drawn.
--   flag       { endsAt, total } | nil    likewise the next flag. A snapshot's own gate or flag wins over the memory.
--   faction    "alliance" | "horde" | nil  the player's side
--   limited    true when something in the game could not be read (secret in a match)
-- }
--
-- bar = { key, kind = "capture" | "timer" | "score" | "header" | "line" | "note", label, text, side, fraction,
--         indeterminate, bound, icon, strong, leftFraction, rightFraction }
--   fraction: 0..1, how full the bar is (nil: no fill, just the words); `indeterminate`: full but dim, "start unknown";
--   bound: the time is an upper limit (text "3:31", which Bars.lua draws as "≤ 3:31"): the capture was under way when
--     Garrison first saw it, so it ends no later than that sight plus its length; the fill is the least it can have done;
--   a capture: side = the side capturing it, icon = its map icon (AreaPOIInfo.textureIndex), strong = drawn at full
--     strength (the enemy taking ours);
--   header: a group's title over its captures ("Losing", "Taking"), text = how many; line: words only (the NPC buff);
--   leftFraction/rightFraction: a two-sided bar (the Alliance's side on the left); share = true when the two are shares
--     of one bar (a tug or a zone: they add up to 1), not two scores each against its own max.
--
-- THE ORDER: the gate and the flag countdowns; the captures, in groups seen from the player's side -- "Losing" (the
-- enemy is taking it) then "Taking" (we are), then "Other" (no side known), each soonest first (an upper limit counts
-- as its time; no time at all last) -- then the NPC buff, the game's widgets, and the note. With the player's side
-- unknown, the captures are one list with no headers. When there are more than MAX_BARS, captures are left
-- out from the end of the list first; the header still counts them all.
--
-- THE SEEDING RULE. The first POI reading after a reset (a loading screen or a /reload) only fills the cache and starts
-- nothing: a POI already being assaulted then gets a bar with no time ("?"), because the game does not say when the
-- assault began, and a full-length bar would be wrong. A countdown starts only on a change SEEN between two readings --
-- unless the game itself gives the seconds left, which is then believed at any time (and kept through readings that
-- give none). See readPois for settling (a change just after the seed is still first sight) and for points that go
-- missing for a moment. Once the match is over, no capture, flag or NPC-buff countdown is shown.

local _, Garrison = ...
local Tracker = {}
Garrison.Tracker = Tracker
Tracker.__index = Tracker

local Zones = Garrison.Zones

local MAX_BARS = 16
local TIMED_GRACE = 2  -- seconds a countdown the game timed stands past its end while the game says nothing more
local SETTLE = 2       -- seconds after a point is first seen in which a change of its icon still counts as first sight
local KEEP_MISSING = 3 -- seconds a point can be out of sight and a change still be timed (and it still be drawn)

local RESTART_SLACK = 3 -- seconds the match's start may seem to move later before the clock counts as started over

function Tracker.new(enabled)
    return setmetatable({ enabled = enabled or {}, objects = {}, order = {}, seeded = false, lastSerial = nil,
        matchStart = nil }, Tracker)
end

function Tracker:reset()
    -- one reset: the capture memory and the match clock (gate, flag, ended, the NPC-buff anchor). A loading screen
    -- must not carry any of them into the next battleground. Whoever is told (Dump) clears its own per-match buffers
    -- in the same call, so a capture is not measured across it either.
    self.objects, self.order, self.seeded, self.lastSerial, self.matchStart = {}, {}, false, nil, nil
    self.gate, self.flag, self.ended, self.events = nil, nil, nil, nil
    if self.onReset then pcall(self.onReset) end
end

-- The names of the points in memory, in the order they are drawn, and one point's side, state and kind. The memory
-- itself (when a capture began, whether it was seen) stays here; this is the read a caller is offered.
function Tracker:points()
    local names = {}
    for i, key in ipairs(self.order) do names[i] = key end
    return names
end

function Tracker:point(name)
    local obj = self.objects[name]
    if not obj then return nil end
    return { name = obj.name, side = obj.side, state = obj.state, kind = obj.kind }
end

-- Captures that ended since the last take, oldest first, and the list starts empty again. One entry:
--   { type = "capture", name, zone, captureKind, seconds, sawStart, fromIcon, toIcon }
--   sawStart: the icon change that began it was seen (settled, and not after a long gap); false means the log's "at least"
--   seconds: from that beginning to the reading that ended it. The beginning is the one the bar uses.
function Tracker:takeEvents()
    local events = self.events or {}
    self.events = nil
    return events
end

local function rememberCapture(self, prev, toIcon, at, zoneName)
    if not prev.episodeAt then return end
    local events = self.events
    if not events then events = {}; self.events = events end
    events[#events + 1] = { type = "capture", name = prev.name, zone = zoneName, captureKind = prev.episodeKind,
        seconds = at - prev.episodeAt, sawStart = prev.episodeSeen and true or false,
        fromIcon = prev.episodeIcon, toIcon = toIcon }
end

-- One fact from the game, already plain (a secret never arrives here). Only a "begin" timer is the gate; any other
-- timer type is noted and ignored. A flag line counts only while the match has not ended, only in a zone with a flag
-- respawn, and only when the text is a capture (Zones.isFlagCapture). That rule lives here and nowhere else.
-- Returns true when a flag countdown was started, so the caller can read the game again at once.
function Tracker:note(fact)
    if type(fact) ~= "table" then return false end
    if fact.complete then
        self.ended, self.flag = true, nil
    end
    local now = fact.now
    local start = fact.start
    if type(start) == "table" and start.kind == "begin" and type(now) == "number"
        and type(start.remaining) == "number" and start.remaining > 0 then
        local total = type(start.total) == "number" and start.total or start.remaining
        self.gate = { endsAt = now + start.remaining, total = total }
    end
    local stop = fact.stop
    if type(stop) == "table" and stop.kind == "begin" then self.gate = nil end
    if fact.flag == nil or self.ended or type(now) ~= "number" then return false end
    local def = Zones.def(fact.zone)
    if not (def and def.flagRespawn and Zones.isFlagCapture(fact.flag)) then return false end
    self.flag = { endsAt = now + def.flagRespawn, total = def.flagRespawn }
    return true
end

-- When the match began, from one reading of its clock. The game's duration is whole seconds (it rounds down), so a
-- reading's `stamp - duration` is the start or up to a second after it: the earliest seen is the closest, and it only
-- ever moves earlier, so the countdowns that hang on it never count up. A start more than a few seconds later than the
-- one kept means the clock started over (a new round, a new match), and is taken as it is.
function Tracker:readClock(snap, stamp)
    if self.ended or snap.matchState ~= "engaged" or type(snap.matchDuration) ~= "number" then return end
    local start = stamp - snap.matchDuration
    if not self.matchStart or start < self.matchStart or start > self.matchStart + RESTART_SLACK then
        self.matchStart = start
    end
end

-- A countdown's text: whole seconds rounded up, so it says 0:00 only when the time is up (and the fill is full). The
-- thousandth taken off first keeps float noise (12.0000000002) from showing a second too many.
local function mmss(seconds)
    seconds = math.max(0, math.ceil(seconds - 1e-3))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end
Tracker.mmss = mmss

local function opposite(side)
    if side == "alliance" then return "horde" elseif side == "horde" then return "alliance" end
    return nil
end

-- The objectives, from one reading of the POIs. Runs once per reading (serial).
--
-- Besides the seeding rule, each point remembers when it was first seen and since when it has been out of sight:
--   SETTLING     a change within SETTLE seconds of a point's first sight counts as first sight ("?"), never a full
--                countdown: the game may still be filling the map in (after a loading screen, or for a point that only
--                just appeared), and an old assault must not look new.
--   OUT OF SIGHT a point missing from a reading, or whose icon cannot be read, or every point in a reading that has
--                none, is out of sight from that reading on. A change seen when it is back began when it went out of
--                sight (most likely the change itself: the game gives a point a new id with each state), if that was
--                at most KEEP_MISSING seconds before; after a longer time we cannot tell when, and it is "?". A point
--                back with its icon unchanged goes on as it was: we still know when that began.
--   MISSING      a point missing from the readings is drawn as it was for KEEP_MISSING seconds, then hidden, and kept
--                (hidden) until it is back or the battleground ends.
--   GAME'S TIME  seconds left from the game are believed at any time, and stand through readings that give none (the
--                game "may return nothing for long intervals"), until a little past their end; then our own timing
--                (if we saw the start) or "?" takes over again.
function Tracker:readPois(def, snap, stamp)
    local pois = snap.pois or {}
    if #pois == 0 and next(self.objects) then
        -- a reading with no points at all, while we know some, says nothing, except that from now on we are blind
        for _, obj in pairs(self.objects) do obj.lostAt = obj.lostAt or stamp end
        return
    end
    local seen, order = {}, {}
    for _, poi in ipairs(pois) do
        local key = poi.name or ("poi:" .. tostring(poi.id))
        if not seen[key] then
            seen[key] = true
            order[#order + 1] = key
            local obj = self.objects[key]
            if obj then obj.hidden = nil end
            -- the icon: its index, or the atlas of a point that never had an index (an index that cannot be read this
            -- time is not to be replaced by the atlas: that would look like a change)
            local texture = poi.textureIndex
            if texture == nil and not (obj and type(obj.texture) == "number") then texture = poi.atlas end
            local left = type(poi.secondsLeft) == "number" and poi.secondsLeft > 0 and poi.secondsLeft or nil
            if obj and texture == nil and not left then
                -- the icon could not be read: what we knew stands, and from now on it is out of sight
                obj.lostAt = obj.lostAt or stamp
                obj.id = poi.id or obj.id
            else
                local lostAt = obj and obj.lostAt
                if obj then obj.lostAt = nil end
                -- A time the game gave that is over (and a little), the icon unchanged: it no longer stands. Our own timing
                -- takes over if we saw the start; if not, the game and our length disagree, so no limit of ours either:
                -- "?" until the icon changes.
                if obj and obj.endsAt and not left and stamp > obj.endsAt + TIMED_GRACE then
                    obj.endsAt = nil
                    if not obj.startedAt then obj.latest, obj.noLimit = nil, true end
                end
                local side, state, kind = Zones.classify(def, poi)
                -- the game giving a time left says it is being counted down, whatever icon we do or do not know
                if left and state ~= "assault" then state, kind = "assault", kind or "timed" end
                -- the game's time still standing, the icon the same: the countdown goes on as it was
                if obj and not left and texture == obj.texture and obj.endsAt then
                    side, state, kind = obj.side, obj.state, obj.kind
                end
                -- the assault this point was in, before this reading changes it: the capture log measures that one
                local prev
                if obj then
                    prev = { name = obj.name, texture = obj.texture, episodeAt = obj.episodeAt,
                        episodeSeen = obj.episodeSeen, episodeIcon = obj.episodeIcon, episodeKind = obj.episodeKind }
                end
                if not obj then
                    -- first sight of it. Seeding or not, we did not see it change: an assault is already under way.
                    obj = { name = poi.name or key, firstSeen = stamp }
                    self.objects[key] = obj
                elseif obj.texture ~= nil and obj.texture ~= texture then
                    -- a change seen between two readings: now, or when it went out of sight not long before
                    obj.startedAt, obj.endsAt, obj.leftMax, obj.latest, obj.noLimit = nil, nil, nil, nil, nil
                    local at = lostAt or stamp
                    local blind = lostAt and stamp - lostAt > KEEP_MISSING
                    if state == "assault" and not blind and at - obj.firstSeen >= SETTLE then obj.startedAt = at end
                end
                -- (obj.texture == nil: the first icon we could read at all; we did not see it change, so no start)
                obj.texture, obj.side, obj.state, obj.kind, obj.id = texture, side, state, kind, poi.id
                obj.icon = type(poi.textureIndex) == "number" and poi.textureIndex or obj.icon
                if state == "assault" then
                    if left then
                        obj.endsAt = stamp + left -- the game's own time
                        obj.leftMax = math.max(obj.leftMax or 0, left)
                    end
                    -- the length for the fill: ours by kind, else the longest time the game gave
                    obj.duration = Zones.captureSeconds(def, kind) or obj.leftMax
                    -- Not seen to start: it began no later than this reading, the first to show it being captured (the
                    -- latest it can have begun), so it ends no later than that plus its length: the upper limit.
                    if obj.startedAt then obj.latest = nil elseif not (obj.latest or obj.noLimit) then obj.latest = stamp end
                else
                    obj.endsAt, obj.startedAt, obj.leftMax, obj.duration, obj.latest, obj.noLimit = nil, nil, nil, nil, nil, nil
                end
                -- One assault, from the reading that began it to the icon change that ended it. The same rules as the
                -- bar: a start inside the settle window, or a first sight, or a change after a long gap, was not seen
                -- (the log says "at least"); a gap no longer than KEEP_MISSING counts from when the point went missing.
                local iconChanged = prev and prev.texture ~= nil and prev.texture ~= texture
                local continuing = prev and prev.episodeAt and not iconChanged and state == "assault"
                if prev and prev.episodeAt and not continuing then rememberCapture(self, prev, texture, stamp, def.name) end
                if continuing then
                    if obj.episodeIcon == nil then obj.episodeIcon = texture end
                elseif state == "assault" then
                    local saw = iconChanged and obj.startedAt ~= nil
                    if saw then obj.episodeAt = obj.startedAt else obj.episodeAt = stamp end
                    obj.episodeSeen = saw and true or false
                    obj.episodeIcon = texture
                    obj.episodeKind = kind
                else
                    obj.episodeAt, obj.episodeSeen, obj.episodeIcon, obj.episodeKind = nil, nil, nil, nil
                end
            end
        end
    end
    -- the points this reading did not have: out of sight; drawn as they were for a while, in their place, then hidden
    for key, obj in pairs(self.objects) do
        if not seen[key] then
            obj.lostAt = obj.lostAt or stamp
            if stamp - obj.lostAt >= KEEP_MISSING then obj.hidden = true end
        end
    end
    for i, key in ipairs(self.order) do
        local obj = self.objects[key]
        if not seen[key] and obj and not obj.hidden then table.insert(order, math.min(i, #order + 1), key) end
    end
    self.order = order
    self.seeded = true
end

-- remaining seconds of an assault, or nil when unknown
local function remaining(obj, now)
    if obj.endsAt then return math.max(0, obj.endsAt - now) end
    if obj.startedAt and obj.duration then return math.max(0, obj.duration - (now - obj.startedAt)) end
    return nil
end

-- At most this many seconds left (an assault not seen to start), or nil. Once the limit has run out with no icon change,
-- the length we have for it was wrong (they are reported, not proven: Zones.lua), so it is "?" again, not "≤ 0:00".
local function upperLimit(obj, now)
    if obj.latest and obj.duration then
        local left = obj.latest + obj.duration - now
        if left > 0 then return left end
    end
    return nil
end

local function widgetBar(w)
    if w.kind == "double" then
        local lf = w.leftMax > 0 and math.min(1, w.left / w.leftMax) or 0
        local rf = w.rightMax > 0 and math.min(1, w.right / w.rightMax) or 0
        return { key = "widget:" .. tostring(w.id), kind = "score", label = "Score", side = "neutral",
            leftFraction = lf, rightFraction = rf, text = ("%d  %d"):format(w.left, w.right) }
    elseif w.kind == "tug" then
        -- f: the marker's place from the left edge, as Blizzard_UIWidgetTemplateCaptureBar puts it (RightToLeft draws
        -- 1 - percent). The marker goes towards the side that is winning, and the left end is taken to be the
        -- Alliance's (unverified: the page's Report shows the widget), so the Alliance's share is the rest, 1 - f.
        local f = math.max(0, math.min(1, (w.value - w.min) / (w.max - w.min)))
        if w.fromRight then f = 1 - f end
        return { key = "widget:" .. tostring(w.id), kind = "capture", label = w.label or "Capture", side = "neutral",
            leftFraction = 1 - f, rightFraction = f, share = true }
    elseif w.kind == "zones" then
        local bars = {}
        for i, z in ipairs(w.zones) do
            local f = math.max(0, math.min(1, (z.value - z.min) / (z.max - z.min)))
            bars[i] = { key = "widget:" .. tostring(w.id) .. ":" .. i, kind = "capture",
                label = z.tooltip and z.tooltip:match("^[^\n]+") or "Zone", side = "neutral",
                leftFraction = f, rightFraction = 1 - f, share = true }
        end
        return bars
    elseif w.kind == "bar" then
        local span = w.max - w.min
        local f = span > 0 and math.max(0, math.min(1, (w.value - w.min) / span)) or 0
        return { key = "widget:" .. tostring(w.id), kind = "score", label = w.text or "Bar", side = "neutral",
            fraction = f, text = ("%d/%d"):format(w.value, w.max) }
    elseif w.kind == "timer" then
        -- as the game's own header timer: the value clamped to its range, value - min left, the bar from min to max
        local span = w.max - w.min
        local value = math.max(w.min, math.min(w.max, w.value))
        local f = span > 0 and (value - w.min) / span or 0
        return { key = "widget:" .. tostring(w.id), kind = "timer", label = w.text or "Timer", side = "neutral", fraction = f,
            text = mmss(value - w.min) }
    elseif w.kind == "text" then
        return { key = "widget:" .. tostring(w.id), kind = "score", label = w.label and (w.label .. ": " .. w.text) or w.text,
            side = "neutral" }
    end
    return nil
end

function Tracker:update(snap)
    local info = { zone = snap.zone, zoneName = nil, seeded = self.seeded, limited = snap.limited and true or false }
    local def = Zones.def(snap.zone)
    if not def then return {}, info end
    info.zoneName = def.name
    local now = snap.now
    local stamp = snap.stamp or now
    local want = self.enabled
    local function on(kind) return want[kind] ~= false end

    -- a reading not seen before (a cached one is drawn again at a later `now`, and read once)
    local serial = snap.serial or stamp
    if serial ~= self.lastSerial then
        self.lastSerial = serial
        self:readClock(snap, stamp)
        if snap.mapID then
            self:readPois(def, snap, stamp)
            info.seeded = true
        end
    end

    -- the match is over: nothing is being captured any more and nothing respawns (a nil state is not known to be over).
    -- note() remembering that it ended wins over a reading that has not caught up yet.
    local matchState = self.ended and "complete" or snap.matchState
    local over = matchState == "postround" or matchState == "complete"
    -- a snapshot that brings its own gate or flag (the tests) is drawn as given; otherwise the one note() remembered
    local gate = snap.gate or self.gate
    local flag = snap.flag or self.flag

    -- the gate and the flag countdowns
    local top = {}
    if gate and on("timer") then
        local left = gate.endsAt - now
        if left > 0 then
            top[#top + 1] = { key = "gate", kind = "timer", label = "Battle begins", side = "neutral",
                fraction = gate.total and gate.total > 0 and math.min(1, left / gate.total) or nil,
                text = mmss(left) }
        end
    end
    if flag and def.flagRespawn and on("timer") and not over then
        local left = flag.endsAt - now
        if left > 0 then
            top[#top + 1] = { key = "flag", kind = "timer", label = "Flag respawns", side = "neutral",
                fraction = flag.total and flag.total > 0 and math.min(1, left / flag.total) or nil,
                text = mmss(left) }
        end
    end

    -- after the captures: the NPC buff (AV), from the match's start, so it runs on between readings and through one that
    -- has no duration; then the game's widgets
    local bottom = {}
    local buff = def.npcBuff
    if buff and on("timer") and matchState == "engaged" and self.matchStart then -- (engaged: never when over)
        local left = buff.seconds - (now - self.matchStart)
        if left > 0 then
            local stacks
            local enemy = opposite(snap.faction)
            if enemy then
                local fallen = 0
                for _, poi in ipairs(snap.pois or {}) do
                    if buff.destroyed[enemy][poi.id] then fallen = fallen + 1 end
                end
                local n = math.max(0, buff.stacks - fallen)
                stacks = n == 1 and "1 stack" or (n .. " stacks")
            end
            bottom[#bottom + 1] = { key = "npcbuff", kind = "line", label = "NPC buff in " .. mmss(left), text = stacks,
                side = "neutral", fraction = left / buff.seconds }
        end
    end
    for _, w in ipairs(snap.widgets or {}) do
        local made = widgetBar(w)
        if made and made.kind then made = { made } end -- (one bar, or a list of them)
        for _, bar in ipairs(made or {}) do
            if on(bar.kind) then bottom[#bottom + 1] = bar end
        end
    end

    -- the captures, in groups seen from the player's side
    local groups = { losing = {}, taking = {}, other = {} }
    if on("capture") and not over then
        local mine = snap.faction
        for _, key in ipairs(self.order) do
            local obj = self.objects[key]
            if obj and obj.state == "assault" and (obj.duration or obj.endsAt) then
                local left = remaining(obj, now)
                local limit = not left and upperLimit(obj, now) or nil
                local attacker = obj.side
                local group = not (mine and attacker) and "other" or attacker == mine and "taking" or "losing"
                local bar = { key = "poi:" .. key, kind = "capture", label = obj.name, side = attacker or "neutral",
                    icon = obj.icon, strong = group ~= "taking" }
                if left then
                    bar.fraction = obj.duration and obj.duration > 0 and (1 - left / obj.duration) or 0
                    bar.text = mmss(left)
                elseif limit then
                    bar.bound, bar.fraction, bar.text = true, 1 - limit / obj.duration, mmss(limit)
                else
                    bar.indeterminate, bar.text = true, "?"
                end
                if bar.fraction then bar.fraction = math.max(0, math.min(1, bar.fraction)) end
                local list = groups[group]
                list[#list + 1] = { bar = bar, sortBy = left or limit, name = obj.name }
            end
        end
    end
    local function soonest(a, b)
        if (a.sortBy == nil) ~= (b.sortBy == nil) then return a.sortBy ~= nil end
        if a.sortBy and a.sortBy ~= b.sortBy then return a.sortBy < b.sortBy end
        return a.name < b.name
    end

    -- put together: the top, the groups as far as they fit, the bottom, the note. Each group with captures keeps its
    -- header (room for the headers is set aside first), and the captures share what is left, from the start of the list.
    local bars = {}
    for _, bar in ipairs(top) do bars[#bars + 1] = bar end
    local room = MAX_BARS - #top - #bottom
    local mySide, enemySide = snap.faction, opposite(snap.faction)
    -- (captures with no known side get a neutral "Other" header, so they never read as Taking; with the player's side
    -- unknown every capture is in that last group, as one list with no headers)
    local order = { { "losing", "Losing", enemySide }, { "taking", "Taking", mySide }, { "other", mySide and "Other" or nil, "neutral" } }
    local headers = 0
    for _, g in ipairs(order) do
        if g[2] and #groups[g[1]] > 0 then headers = headers + 1 end
    end
    local rowRoom = math.max(0, room - headers)
    for _, g in ipairs(order) do
        local list = groups[g[1]]
        if #list > 0 then
            table.sort(list, soonest)
            if g[2] and room > 0 then
                bars[#bars + 1] = { key = "head:" .. g[1], kind = "header", label = g[2], text = tostring(#list), side = g[3] }
                room = room - 1
            end
            for _, entry in ipairs(list) do
                if rowRoom <= 0 or room <= 0 then break end
                bars[#bars + 1] = entry.bar
                rowRoom, room = rowRoom - 1, room - 1
            end
        end
    end
    for i = 1, math.min(#bottom, MAX_BARS - #bars) do bars[#bars + 1] = bottom[i] end
    if snap.limited then
        bars[#bars + 1] = { key = "note", kind = "note", label = "Some data is hidden in this match", side = "neutral" }
    end
    return bars, info
end

-- Made-up bars, shown by the page's sample button and while the stack is unlocked outside a battleground.
function Tracker.sample()
    return {
        { key = "s:gate", kind = "timer", label = "Battle begins", side = "neutral", fraction = 0.6, text = "0:36" },
        { key = "s:losing", kind = "header", label = "Losing", text = "2", side = "horde" },
        { key = "s:sh", kind = "capture", label = "Stonehearth Graveyard", side = "horde", icon = 14,
            strong = true, fraction = 0.7, text = "1:30" },
        { key = "s:db", kind = "capture", label = "Dun Baldar South Bunker", side = "horde", icon = 12, strong = true,
            bound = true, fraction = 0.3, text = "3:31" },
        { key = "s:taking", kind = "header", label = "Taking", text = "2", side = "alliance" },
        { key = "s:tp", kind = "capture", label = "Tower Point", side = "alliance", icon = 9,
            fraction = 0.25, text = "3:45" },
        { key = "s:fw", kind = "capture", label = "Frostwolf Graveyard", side = "alliance", icon = 4, indeterminate = true,
            text = "?" },
        { key = "s:buff", kind = "line", label = "NPC buff in 11:53", text = "2 stacks", side = "neutral" },
        { key = "s:score", kind = "score", label = "Reinforcements", side = "neutral", leftFraction = 0.8, rightFraction = 0.55,
            text = "400  275" },
    }
end
