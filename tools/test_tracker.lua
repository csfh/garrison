-- Tracker: snapshots in, bars out; the seeding rule above all. Pure. Run: lua5.1 tools/test_tracker.lua
local here = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local src = here .. "/../src/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end
local function is(got, want, what) check(got == want, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")") end
local function near(got, want, what) check(type(got) == "number" and math.abs(got - want) < 1e-6, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")") end

local G = {}
for _, f in ipairs({ "Zones.lua", "Widgets.lua", "Tracker.lua" }) do assert(loadfile(src .. f))("Garrison", G) end
local Tracker = G.Tracker

local function find(bars, key) for _, b in ipairs(bars) do if b.key == key then return b end end end
local function ofKind(bars, kind) local n = 0; for _, b in ipairs(bars) do if b.kind == kind then n = n + 1 end end return n end

local function snap(t)
    local s = { now = 100, zone = "av", mapID = 1459, pois = {}, widgets = {} }
    for k, v in pairs(t or {}) do s[k] = v end
    return s
end
local function poi(name, texture, extra)
    local p = { id = 1, name = name, textureIndex = texture }
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end

-- no zone, no bars
local t = Tracker.new({})
local bars, info = t:update(snap({ zone = false }))
is(#bars, 0, "not in a battleground: no bars"); check(not info.zone, "info.zone empty")
bars = t:update(snap({ zone = "nope" }))
is(#bars, 0, "unknown zone key: no bars")

-- THE SEEDING RULE: contested at the first reading -> unknown start, no countdown
t = Tracker.new({})
bars = t:update(snap({ now = 100, pois = { poi("Stonehearth Graveyard", 4) } }))
local b = find(bars, "poi:Stonehearth Graveyard")
check(b ~= nil, "a POI already contested at the first reading still gets a bar")
check(b and b.indeterminate == true, "... an unknown-start bar")
is(b and b.text, "?", "... showing ?")
is(b and b.fraction, nil, "... with no fraction")
is(b and b.side, "alliance", "... on the assaulting side")
bars = t:update(snap({ now = 160, stamp = 160, pois = { poi("Stonehearth Graveyard", 4) } }))
b = find(bars, "poi:Stonehearth Graveyard")
check(b and b.indeterminate == true, "a minute later, still unknown: nothing ever starts it")

-- a change seen between two readings starts the countdown
t = Tracker.new({})
bars = t:update(snap({ now = 100, pois = { poi("Iceblood Tower", 8) } })) -- 8: not a contested icon
check(find(bars, "poi:Iceblood Tower") == nil, "a settled POI has no capture bar")
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("Iceblood Tower", 12) } }))
b = find(bars, "poi:Iceblood Tower")
check(b ~= nil and not b.indeterminate, "a POI that turns contested starts a countdown")
near(b.fraction, 0, "it starts empty"); is(b.text, "5:00", "AV tower: 300 s"); is(b.side, "horde", "assaulted by the Horde")
bars = t:update(snap({ now = 210, pois = { poi("Iceblood Tower", 12) } })) -- same reading, drawn 100 s later
b = find(bars, "poi:Iceblood Tower")
near(b.fraction, 100 / 300, "a cached reading drawn later keeps counting"); is(b.text, "3:20", "3:20 left")
bars = t:update(snap({ now = 500, pois = { poi("Iceblood Tower", 12) } }))
b = find(bars, "poi:Iceblood Tower")
near(b.fraction, 1, "past the end it sits full"); is(b.text, "0:00", "at 0:00")
bars = t:update(snap({ now = 520, stamp = 520, pois = { poi("Iceblood Tower", 8) } }))
check(find(bars, "poi:Iceblood Tower") == nil, "the bar goes when the POI settles")

-- the other side takes over: a new countdown
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("Frostwolf Graveyard", 8) } }))
t:update(snap({ now = 110, stamp = 110, pois = { poi("Frostwolf Graveyard", 14) } }))
bars = t:update(snap({ now = 200, stamp = 200, pois = { poi("Frostwolf Graveyard", 14) } }))
near(find(bars, "poi:Frostwolf Graveyard").fraction, 90 / 300, "same icon again: the countdown goes on")
bars = t:update(snap({ now = 210, stamp = 210, pois = { poi("Frostwolf Graveyard", 4) } }))
b = find(bars, "poi:Frostwolf Graveyard")
near(b.fraction, 0, "a new assault restarts it"); is(b.side, "alliance", "for the new side")

-- an unknown-start bar becomes timed when the icon changes to another assault
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("X Graveyard", 4) } }))
bars = t:update(snap({ now = 150, stamp = 150, pois = { poi("X Graveyard", 14) } }))
check(not find(bars, "poi:X Graveyard").indeterminate, "a seen change out of an unknown start is timed")

-- the game's own seconds are believed, even at the first reading
t = Tracker.new({})
bars = t:update(snap({ now = 100, pois = { poi("Stonehearth Graveyard", 4, { secondsLeft = 90 }) } }))
b = find(bars, "poi:Stonehearth Graveyard")
check(b and not b.indeterminate, "secondsLeft makes an unknown start known"); is(b.text, "1:30", "90 s left")
near(b.fraction, 1 - 90 / 300, "against the zone's length")
bars = t:update(snap({ now = 130, stamp = 100, pois = { poi("Stonehearth Graveyard", 4, { secondsLeft = 90 }) } }))
is(find(bars, "poi:Stonehearth Graveyard").text, "1:00", "counts down from when it was read")
bars = t:update(snap({ now = 140, stamp = 140, pois = { poi("Stonehearth Graveyard", 4, { secondsLeft = 0 }) } }))
check(find(bars, "poi:Stonehearth Graveyard") ~= nil, "a later 0 does not drop the bar")

-- a map that could not be told: POIs are not read, and nothing is seeded
t = Tracker.new({})
bars, info = t:update(snap({ mapID = false, pois = { poi("Stonehearth Graveyard", 4) } }))
check(find(bars, "poi:Stonehearth Graveyard") == nil, "no map: the POIs are not trusted")
is(info.seeded, false, "not seeded")
t:update(snap({ now = 101, stamp = 101, mapID = 1459, pois = { poi("Stonehearth Graveyard", 8) } })) -- the real first reading
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("Stonehearth Graveyard", 4) } }))
check(find(bars, "poi:Stonehearth Graveyard") and not find(bars, "poi:Stonehearth Graveyard").indeterminate,
    "the first reading WITH a map is the seed, so a change after it is timed")

-- reset seeds again
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("A Tower", 8) } }))
t:update(snap({ now = 110, stamp = 110, pois = { poi("A Tower", 9) } }))
t:reset()
bars = t:update(snap({ now = 120, stamp = 120, pois = { poi("A Tower", 9) } }))
check(find(bars, "poi:A Tower").indeterminate == true, "after reset an assault under way is unknown again")

-- a POI that first appears mid-match already contested is unknown, not timed
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("A Tower", 8) } }))
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("A Tower", 8), poi("B Tower", 9) } }))
check(find(bars, "poi:B Tower").indeterminate == true, "a new POI that is already contested: unknown")

-- a mine has no countdown but is in the owners row
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("Irondeep Mine", 2) } }))
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("Irondeep Mine", 17) } }))
check(find(bars, "poi:Irondeep Mine") == nil, "a mine assault has no bar here")
local owners = find(bars, "owners")
check(owners ~= nil and owners.items[1].label == "Irondeep Mine" and owners.items[1].state == "assault", "but it is in the owners row")
is(owners.items[1].side, "alliance", "with the assaulting side")

-- the owners row: unknown objects stay visible and neutral
t = Tracker.new({})
bars = t:update(snap({ pois = { poi("Mystery Camp", 999), poi("Horde Flag", 998, { atlas = "poi-horde" }) } }))
owners = find(bars, "owners")
is(#owners.items, 2, "both listed"); is(owners.items[1].side, "neutral", "an unknown icon is neutral")
is(owners.items[1].state, "unknown", "and unknown"); is(owners.items[2].side, "horde", "an atlas naming a side is used")

-- duplicates by name count once; a missing name falls back to the id
t = Tracker.new({})
bars = t:update(snap({ pois = { { id = 5, textureIndex = 8 }, { id = 5, textureIndex = 8 }, poi("Same", 8), poi("Same", 8) } }))
is(#find(bars, "owners").items, 2, "one per name or id")
is(find(bars, "owners").items[1].label, "poi:5", "no name: the key stands in")

-- switches
t = Tracker.new({ capture = false })
t:update(snap({ now = 100, pois = { poi("T", 8) } }))
bars = t:update(snap({ now = 110, stamp = 110, pois = { poi("T", 9) } }))
is(ofKind(bars, "capture"), 0, "capture off: no capture bars")
check(find(bars, "owners") ~= nil, "owners still on")
t = Tracker.new({ owners = false })
bars = t:update(snap({ pois = { poi("T", 8) } }))
check(find(bars, "owners") == nil, "owners off")

-- the gate countdown
t = Tracker.new({})
bars = t:update(snap({ now = 100, gate = { endsAt = 130, total = 120 } }))
b = find(bars, "gate")
is(b.text, "0:30", "gate: 30 s left"); near(b.fraction, 0.25, "against the total"); is(b.label, "Battle begins", "label")
bars = t:update(snap({ now = 131, gate = { endsAt = 130, total = 120 } }))
check(find(bars, "gate") == nil, "no gate bar once it has passed")
t = Tracker.new({ timer = false })
bars = t:update(snap({ now = 100, gate = { endsAt = 130, total = 120 } }))
check(find(bars, "gate") == nil, "timer off")

-- AV's NPC buff
t = Tracker.new({})
bars = t:update(snap({ matchState = "engaged", matchDuration = 300 }))
b = find(bars, "npcbuff")
is(b.text, "15:00", "1200 - 300 = 15:00 (no faction: no stacks)"); near(b.fraction, 900 / 1200, "fraction")
bars = t:update(snap({ matchState = "engaged", matchDuration = 300, faction = "alliance",
    pois = { poi("a", 8, { id = 1362 }), poi("b", 8, { id = 1377 }), poi("c", 8, { id = 1352 }) } }))
is(find(bars, "npcbuff").text, "15:00  x2", "two Horde towers down: 4 - 2 (the Alliance bunker does not count for an Alliance player)")
bars = t:update(snap({ matchState = "engaged", matchDuration = 300, faction = "horde",
    pois = { poi("a", 8, { id = 1362 }), poi("c", 8, { id = 1352 }) } }))
is(find(bars, "npcbuff").text, "15:00  x3", "a Horde player counts the Alliance bunkers")
check(find(t:update(snap({ matchState = "waiting", matchDuration = 300 })), "npcbuff") == nil, "only while the match is engaged")
check(find(t:update(snap({ matchState = "engaged", matchDuration = 1300 })), "npcbuff") == nil, "gone after 20 minutes")
check(find(t:update(snap({ zone = "ab", matchState = "engaged", matchDuration = 100 })), "npcbuff") == nil, "AV only")
check(find(t:update(snap({ matchState = "engaged" })), "npcbuff") == nil, "no duration, no bar")

-- widgets
t = Tracker.new({})
bars = t:update(snap({ widgets = {
    { kind = "double", id = 10, left = 400, leftMax = 500, right = 250, rightMax = 500 },
    { kind = "bar", id = 11, min = 0, max = 200, value = 50, text = "Resources" },
    { kind = "tug", id = 12, min = 0, max = 100, value = 25 },
    { kind = "timer", id = 13, min = 0, max = 600, value = 150, text = "Time left" },
    { kind = "text", id = 14, text = "Reinforcements 600", label = nil },
    { kind = "icons", id = 15, left = { { state = 2, tooltip = "Mine\nHeld" } }, right = { { state = 1, tooltip = "Farm" } } },
} }))
b = find(bars, "widget:10")
is(b.kind, "score", "double -> score"); near(b.leftFraction, 0.8, "left 400/500"); near(b.rightFraction, 0.5, "right 250/500"); is(b.text, "400  250", "text")
b = find(bars, "widget:11"); near(b.fraction, 0.25, "status bar 50/200"); is(b.label, "Resources", "its label"); is(b.text, "50/200", "its text")
b = find(bars, "widget:12"); is(b.kind, "capture", "tug -> capture kind"); near(b.leftFraction, 0.25, "tug"); near(b.rightFraction, 0.75, "tug rest")
b = find(bars, "widget:13"); is(b.kind, "timer", "timer widget"); near(b.fraction, 0.25, "its fraction")
b = find(bars, "widget:14"); is(b.label, "Reinforcements 600", "text row"); is(b.fraction, nil, "no fill")
owners = find(bars, "owners")
is(#owners.items, 2, "icon rows feed the owners row"); is(owners.items[1].side, "alliance", "left row = Alliance")
is(owners.items[1].state, "held", "iconState 2 = held"); is(owners.items[1].label, "Mine", "first line of the tooltip")
is(owners.items[2].side, "horde", "right row = Horde"); is(owners.items[2].state, "assault", "iconState 1 = assault")
t = Tracker.new({ score = false })
bars = t:update(snap({ widgets = { { kind = "double", id = 10, left = 1, leftMax = 2, right = 1, rightMax = 2 } } }))
check(find(bars, "widget:10") == nil, "score off hides score widgets")
t = Tracker.new({ capture = false })
bars = t:update(snap({ widgets = { { kind = "tug", id = 12, min = 0, max = 100, value = 25 } } }))
check(find(bars, "widget:12") == nil, "capture off hides the tug bar")

-- fill direction: a bar the game fills from the right is mirrored
t = Tracker.new({})
bars = t:update(snap({ widgets = { { kind = "tug", id = 12, min = 0, max = 100, value = 25, fromRight = true } } }))
near(find(bars, "widget:12").leftFraction, 0.75, "a right-to-left tug is mirrored")

-- a zone-control widget gives one capture bar per zone
bars = t:update(snap({ widgets = { { kind = "zones", id = 13, zones = {
    { value = 20, min = 0, max = 100, tooltip = "North\nmore" }, { value = 90, min = 0, max = 100 } } } } }))
b = find(bars, "widget:13:1"); check(b and b.kind == "capture", "zone 1 is a capture bar")
is(b.label, "North", "zone label is the tooltip's first line"); near(b.leftFraction, 0.2, "zone 1 fill")
near(find(bars, "widget:13:2").leftFraction, 0.9, "zone 2 fill")

-- zero maxima do not divide by zero
t = Tracker.new({})
bars = t:update(snap({ widgets = { { kind = "bar", id = 1, min = 5, max = 5, value = 5 }, { kind = "double", id = 2, left = 0, leftMax = 0, right = 0, rightMax = 0 } } }))
near(find(bars, "widget:1").fraction, 0, "empty range: 0"); near(find(bars, "widget:2").leftFraction, 0, "0/0: 0")

-- limited
t = Tracker.new({})
bars, info = t:update(snap({ limited = true }))
check(find(bars, "note") ~= nil and info.limited, "limited adds a note")
bars = t:update(snap({ limited = false }))
check(find(bars, "note") == nil, "no note otherwise")

-- order: gate, buff, captures by time left (unknown last), widgets, owners
t = Tracker.new({})
t:update(snap({ now = 100, pois = { poi("Zed", 8), poi("Amy", 8), poi("Bob", 8), poi("Old", 9) } }))
t:update(snap({ now = 110, stamp = 110, matchState = "engaged", matchDuration = 10, gate = { endsAt = 150, total = 60 },
    pois = { poi("Zed", 9), poi("Amy", 9), poi("Bob", 8), poi("Old", 9) } }))
t:update(snap({ now = 130, stamp = 130, pois = { poi("Zed", 9), poi("Amy", 9), poi("Bob", 9), poi("Old", 9) } })) -- Bob starts later
bars = t:update(snap({ now = 130, matchState = "engaged", matchDuration = 30, gate = { endsAt = 150, total = 60 },
    widgets = { { kind = "double", id = 10, left = 1, leftMax = 2, right = 1, rightMax = 2 } } }))
local keys = {}
for _, x in ipairs(bars) do keys[#keys + 1] = x.key end
is(table.concat(keys, ","), "gate,npcbuff,poi:Amy,poi:Zed,poi:Bob,poi:Old,widget:10,owners", "gate, buff, captures soonest first (unknown last), widgets, owners")

-- the cap
t = Tracker.new({})
local many = {}
for i = 1, 30 do many[i] = { kind = "text", id = i, text = "row " .. i } end
bars = t:update(snap({ widgets = many }))
is(#bars, 14, "at most 14 bars")
t = Tracker.new({})
many = {}
for i = 1, 40 do many[i] = poi("P" .. i, 8, { id = i }) end
owners = find(t:update(snap({ pois = many })), "owners")
is(#owners.items, 24, "at most 24 owner dots")

-- samples
local sample = Tracker.sample()
check(#sample >= 5, "sample bars")
local kinds = {}
for _, x in ipairs(sample) do kinds[x.kind] = true; check(x.key and x.label, "sample has key and label") end
check(kinds.capture and kinds.timer and kinds.score and kinds.owners, "sample covers every kind")
is(Tracker.mmss(65), "1:05", "mmss"); is(Tracker.mmss(-3), "0:00", "mmss clamps")

print(pass .. " passed, " .. fail .. " failed")
os.exit(fail == 0 and 0 or 1)
