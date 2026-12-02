-- Zones and Widgets: the lookups and the widget readers (pure). Run: lua5.1 tools/test_zones.lua
local here = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local src = here .. "/../src/"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end
local function is(got, want, what) check(got == want, what .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")") end

local G = {}
for _, f in ipairs({ "Zones.lua", "Widgets.lua" }) do assert(loadfile(src .. f))("Garrison", G) end
local Zones, Widgets = G.Zones, G.Widgets

-- instances
is(Zones.zoneFor(30), "av", "AV by instance id")
is(Zones.zoneFor(2197), "korrak", "Korrak's Revenge")
is(Zones.zoneFor(529), "ab", "AB"); is(Zones.zoneFor(2177), "ab", "AB variant")
is(Zones.zoneFor(489), "wsg", "WSG"); is(Zones.zoneFor(2997), "darkspear", "Darkspear")
is(Zones.zoneFor(1), nil, "an ordinary instance is no battleground")
is(Zones.zoneFor(nil), nil, "no instance id")
is(Zones.zoneFor(9999, true), "other", "an unknown battleground the game calls one")
is(Zones.zoneFor(30, false), "av", "AV even when the game's flag is false")
check(Zones.def("av") and Zones.def("av").name == "Alterac Valley", "def by key")
is(Zones.def("nope"), nil, "unknown def"); is(Zones.def(nil), nil, "nil def")

-- every zone has the tables the Tracker reads
for key, def in pairs(Zones.DEFS) do
    check(type(def.name) == "string" and type(def.capture) == "table" and type(def.contested) == "table"
        and type(def.controlled) == "table", key .. " has name, capture, contested, controlled")
    for index, hit in pairs(def.contested) do
        check(type(index) == "number" and (hit[1] == "alliance" or hit[1] == "horde") and type(hit[2]) == "string",
            key .. " contested[" .. tostring(index) .. "] is { side, kind }")
    end
end
for id, key in pairs(Zones.BY_INSTANCE) do check(Zones.DEFS[key] ~= nil, "instance " .. id .. " points at a def") end

-- classify
local av = Zones.def("av")
local side, state, kind = Zones.classify(av, { textureIndex = 4 })
local _ = nil

is(side, "alliance", "icon 4: Alliance"); is(state, "assault", "icon 4: assault"); is(kind, "graveyard", "icon 4: graveyard")
side, _, kind = Zones.classify(av, { textureIndex = 12 })
is(side, "horde", "icon 12: Horde"); is(kind, "tower", "icon 12: tower")
side, state = Zones.classify(av, { textureIndex = 999 })
is(side, nil, "an unlisted icon has no side"); is(state, "unknown", "and is unknown")
side, state = Zones.classify(av, { textureIndex = 999, atlas = "Poi-Alliance-Flag" })
is(side, "alliance", "an atlas that says a side"); is(state, "held", "is read as held")
side = Zones.classify(av, { atlas = "poi-HORDE-banner" })
is(side, "horde", "atlas match ignores case")
side, state = Zones.classify(nil, { textureIndex = 4 })
is(state, "unknown", "no def: unknown"); is(side, nil, "no def: no side")
local _, none = Zones.classify(av, nil)
is(none, "unknown", "no poi")
local d = { contested = {}, controlled = { [2] = "horde" }, capture = {} }
side, state = Zones.classify(d, { textureIndex = 2 })
is(side, "horde", "controlled table"); is(state, "held", "controlled: held")

is(Zones.captureSeconds(av, "graveyard"), 300, "AV graveyard 300 s")
is(Zones.captureSeconds(av, "mine"), nil, "a mine has no countdown")
is(Zones.captureSeconds(Zones.def("ab"), "base"), 61, "AB base 61 s")
is(Zones.captureSeconds(nil, "base"), nil, "no def")
is(Zones.captureSeconds(av, nil), nil, "no kind")

-- widgets
local w = Widgets.normalize("StatusBar", { barMin = 0, barMax = 100, barValue = 40, text = "Score" }, 7)
is(w.kind, "bar", "status bar"); is(w.value, 40, "its value"); is(w.id, 7, "its id"); is(w.text, "Score", "its text")
w = Widgets.normalize("StatusBar", { barMin = 0, barMax = 100, barValue = 40, text = "a", overrideBarText = "b" }, 1)
is(w.text, "b", "override text wins")
is(Widgets.normalize("StatusBar", { barMax = 100 }, 1), nil, "a status bar without a value")
is(Widgets.normalize("StatusBar", { barMax = 100, barValue = 5, shownState = 0 }, 1), nil, "hidden")
check(Widgets.normalize("StatusBar", { barMax = 100, barValue = 5, shownState = 1 }, 1) ~= nil, "shown")
w = Widgets.normalize("DoubleStatusBar", { leftBarValue = 300, leftBarMax = 500, rightBarValue = 250, rightBarMax = 500 }, 2)
is(w.kind, "double", "double bar"); is(w.left, 300, "left"); is(w.rightMax, 500, "right max")
w = Widgets.normalize("DoubleStatusBar", { leftBarValue = 0, rightBarValue = 0 }, 2)
is(w.leftMax, 1, "a missing max is never 0")
is(Widgets.normalize("DoubleStatusBar", { leftBarValue = 1 }, 2), nil, "one side missing")
w = Widgets.normalize("CaptureBar", { barMinValue = 0, barMaxValue = 100, barValue = 25, fillDirectionType = 1 }, 3)
is(w.kind, "tug", "capture bar"); is(w.value, 25, "tug value")
is(w.fromRight, false, "a left-to-right bar (type 1)")
w = Widgets.normalize("CaptureBar", { barMinValue = 0, barMaxValue = 100, barValue = 25, fillDirectionType = 0 }, 3)
is(w.fromRight, true, "a right-to-left bar")
w = Widgets.normalize("CaptureZone", { zoneInfo = { min = 0, max = 100, current = 40, state = 1, tooltip = "Tower\nline" } }, 4)
is(w.kind, "zones", "capture zone"); is(#w.zones, 1, "one zone"); is(w.zones[1].value, 40, "zone value")
w = Widgets.normalize("ZoneControl", { zoneEntries = { { min = 0, max = 10, current = 5 }, { min = 3, max = 3, current = 3 }, "x" } }, 5)
is(#w.zones, 1, "zone control drops bad entries")
is(Widgets.normalize("ZoneControl", { zoneEntries = {} }, 5), nil, "no zones")
check(Zones.isFlagCapture("The Horde captured the Alliance flag!"), "a capture line")
check(Zones.isFlagCapture("THE ALLIANCE CAPTURED THE HORDE FLAG"), "case does not matter")
check(not Zones.isFlagCapture("Bob has taken the flag!"), "a pickup is not a capture")
check(not Zones.isFlagCapture(nil) and not Zones.isFlagCapture(5), "not text, not a capture")
is(Zones.def("wsg").flagRespawn, 12, "Warsong Gulch has a flag respawn")
is(Widgets.normalize("CaptureBar", { barMinValue = 5, barMaxValue = 5, barValue = 5 }, 3), nil, "an empty range")
w = Widgets.normalize("ScenarioHeaderTimer", { timerMin = 0, timerMax = 600, timerValue = 120, headerText = "Time" }, 4)
is(w.kind, "timer", "header timer"); is(w.text, "Time", "its header")
w = Widgets.normalize("IconAndText", { text = "Reinforcements: 600" }, 5)
is(w.kind, "text", "icon and text"); is(w.text, "Reinforcements: 600", "its text")
is(Widgets.normalize("IconAndText", { text = "" }, 5), nil, "empty text")
w = Widgets.normalize("DoubleIconAndText", { label = "Reinf", leftText = "600", rightText = "590" }, 6)
is(w.text, "600  590", "both sides"); is(w.label, "Reinf", "label kept")
w = Widgets.normalize("DoubleIconAndText", { leftText = "600" }, 6)
is(w.text, "600", "one side only")
w = Widgets.normalize("DoubleStateIconRow", { leftIcons = { { iconState = 2, tooltip = "Mine\nowned" } }, rightIcons = {} }, 8)
is(w.kind, "icons", "icon row"); is(#w.left, 1, "left icons"); is(w.left[1].state, 2, "icon state"); is(#w.right, 0, "no right icons")
is(Widgets.normalize("DoubleStateIconRow", { leftIcons = {}, rightIcons = {} }, 8), nil, "an empty icon row")
is(Widgets.normalize("Mystery", { text = "x" }, 9), nil, "an unknown widget type")
is(Widgets.normalize("StatusBar", nil, 1), nil, "no info")
check(Widgets.reads("StatusBar") and not Widgets.reads("Mystery"), "reads()")

print(pass .. " passed, " .. fail .. " failed")
os.exit(fail == 0 and 0 or 1)
