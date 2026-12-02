-- The stub game the Garrison load test uses: every widget method is recorded; a few keep state the way the game's
-- widgets do; the game's battleground APIs answer from a table the test changes as the match goes on.
--   local W = dofile(here .. "/world.lua")
--   local world = W.boot(config, addonDir)   config: fields of `game` below to start with
--   world.game       what the game says (change it, then fire an event or tick)
--   world.fire(event, ...)    world.tick(seconds)   advance the clock and run the poll
--   world.driver, world.events, world.garrison (the addon's namespace), world.printed, world.frames
--   world.rows()     the rows drawn now (Swatch.Views.BarStack:Rows(), with the bar each came from)
-- Swatch's tokens and Views (its UI.lua, UIKit.lua and View*.lua, as its toc lists them) are loaded first from
-- ../swatch/src, as the game loads a dependency first: Garrison draws nothing itself. Swatch's media count as registered
-- (W.PATHS) unless the test says `noMedia`.

local W = {}

local CHILDREN = { Text = true, Slider = true, Low = true, High = true }

function W.newObject(kind, parent)
    local o = { kind = kind, parent = parent, calls = {}, shown = true, scripts = {}, level = 0, width = 0, height = 0, alpha = 1 }
    return setmetatable(o, { __index = function(t, name)
        if CHILDREN[name] then
            local child = W.newObject("child", t)
            rawset(t, name, child)
            return child
        end
        if type(name) == "string" and name:match("^%l") then return nil end -- a plain field of the stub, not a method
        return function(_, ...)
            local list = rawget(t, "calls")
            list[name] = list[name] or {}
            list[name][#list[name] + 1] = { ... }
            local a, b = ...
            if name == "Show" then t.shown = true
            elseif name == "Hide" then t.shown = false
            elseif name == "IsShown" then return t.shown
            elseif name == "SetShown" then t.shown = a and true or false
            elseif name == "SetScript" then t.scripts[a] = b
            elseif name == "GetScript" then return t.scripts[a]
            elseif name == "HookScript" then
                local hooks = rawget(t, "hooks") or {}
                rawset(t, "hooks", hooks)
                hooks[a] = b
            elseif name == "SetText" then t.text = a
            elseif name == "GetText" then return t.text
            elseif name == "SetValue" then t.value = a
            elseif name == "GetValue" then return t.value
            elseif name == "SetChecked" then t.checked = a and true or false
            elseif name == "GetChecked" then return t.checked
            elseif name == "SetEnabled" then t.enabled = a and true or false
            elseif name == "EnableMouse" then t.mouse = a and true or false
            elseif name == "SetFrameLevel" then t.level = a
            elseif name == "GetFrameLevel" then return t.level
            elseif name == "SetWidth" then t.width = a
            elseif name == "SetHeight" then t.height = a
            elseif name == "SetSize" then t.width, t.height = a, b
            elseif name == "GetWidth" then return t.width
            elseif name == "GetHeight" then return t.height
            elseif name == "SetScale" then t.scale = a
            elseif name == "SetStatusBarColor" then t.barColor = { ... }
            elseif name == "SetVertexColor" then t.vertex = { ... }
            elseif name == "SetPoint" then t.points = t.points or {}; t.points[#t.points + 1] = { ... }; t.point = { ... }
            elseif name == "ClearAllPoints" then t.points = {}
            elseif name == "GetPoint" then
                local p = t.savedPoint
                if p then return p[1], p[2], p[3], p[4], p[5] end
                return "CENTER", nil, "CENTER", 0, 0
            elseif name == "SetTexture" then
                return true
            elseif name == "GetStatusBarTexture" then
                local edge = rawget(t, "edge") or W.newObject("texture")
                rawset(t, "edge", edge)
                return edge
            elseif name == "CreateTexture" or name == "CreateFontString" or name == "CreateMaskTexture" then
                return W.newObject(name == "CreateFontString" and "fontstring" or "texture", t)
            end
        end
    end })
end

function W.last(object, name) local list = object.calls[name]; return list and list[#list] end
function W.count(object, name) return object.calls[name] and #object.calls[name] or 0 end

W.PATHS = {
    ["statusbar/Swatch Satin"] = "SATIN", ["background/Swatch Inset"] = "INSET", ["border/Swatch Bevel"] = "BEVEL",
    ["swatchsheen/Swatch Sheen"] = "SHEEN", ["swatchglint/Swatch Glint"] = "GLINT", ["font/Fira Sans Bold"] = "FIRA",
}

function W.boot(config, addon)
    config = config or {}
    local newObject = W.newObject
    local defaults = {
        time = 1000,
        instanceID = 1, isBattleground = false,
        map = nil, parent = {}, -- uiMapID of the player; parent[map] = its parent's id
        pois = {},               -- [map] = { { id=, name=, textureIndex=, atlasName=, timed=, secondsLeft= } }
        widgets = {},            -- { { id=, set="TopCenter", typeName="StatusBar", info={...} } }
        matchState = nil, matchDuration = nil, faction = "Alliance",
        secret = -987654.321,    -- a secret number still says it is a number: only the glue's filter stops it
        secretString = "<<secret>>",
        -- a table we may not look inside: indexing it throws, as the client's do (ipairs and rawget still work)
        secretTable = setmetatable({ "a table we may not look inside" },
            { __index = function(_, key) error("the stub's secret table was indexed (" .. tostring(key) .. ")", 2) end }),
    }
    local game = config -- the test's own table, so what it changes later is what the game says
    for k, v in pairs(defaults) do if game[k] == nil then game[k] = v end end
    game.secretTable = game.secretTable or defaults.secretTable

    -- Enum.UIWidgetVisualizationType as the client has it (1.60.1), and one number it does not know
    local TYPES = {
        IconAndText = 0, CaptureBar = 1, StatusBar = 2, DoubleStatusBar = 3, IconTextAndBackground = 4,
        DoubleIconAndText = 5, StackedResourceTracker = 6, IconTextAndCurrencies = 7, TextWithState = 8,
        HorizontalCurrencies = 9, BulletTextList = 10, ScenarioHeaderCurrenciesAndBackground = 11, TextureAndText = 12,
        SpellDisplay = 13, DoubleStateIconRow = 14, TextureAndTextRow = 15, ZoneControl = 16, CaptureZone = 17,
        TextureWithAnimation = 18, DiscreteProgressSteps = 19, ScenarioHeaderTimer = 20, TextColumnRow = 21, Spacer = 22,
        UnitPowerBar = 23, FillUpFrames = 24, TextWithSubtext = 25, MapPinAnimation = 26, ItemDisplay = 27, TugOfWar = 28,
        ScenarioHeaderDelves = 29, ButtonHeader = 30, PreyHuntProgress = 31,
        Mystery = 99,
    }
    local SETS = { TopCenter = 101, BelowMinimap = 102, ObjectiveTracker = 103 }

    local frames = {}
    local opened, printed = {}, {}
    local env = {
        type = type, pairs = pairs, ipairs = ipairs, pcall = pcall, tostring = tostring, tonumber = tonumber,
        string = string, math = math, table = table, select = select, setmetatable = setmetatable, rawget = rawget,
        error = error, next = next, unpack = unpack, rawset = rawset,
        UIParent = newObject("uiparent"), STANDARD_TEXT_FONT = "STANDARD",
        CreateFrame = function(kind, name, parent, template)
            local frame = newObject(kind, parent)
            frame.name, frame.template = name, template
            frames[#frames + 1] = frame
            return frame
        end,
        GetTime = function() return game.time end,
        date = function() return "2026-12-01 12:00:00" end,
        GameTooltip = newObject("tooltip"),
        issecretvalue = function(value) return value == game.secret or value == game.secretString end,
        issecrettable = function(value) return value == game.secretTable end,
        canaccesstable = function(value) return value ~= game.secretTable end,
        GetInstanceInfo = function() return "Alterac Valley", "pvp", 0, "", 40, 0, false, game.instanceID end,
        UnitFactionGroup = function() return game.faction end,
        -- the side in this match (0 the Horde, 1 the Alliance), when a test sets one; else nothing, as outside a match
        GetBattlefieldArenaFaction = function() return game.team end,
        IsActiveBattlefieldArena = function() return false end,
        -- an icon's place on the game's POI icon sheet: a made-up crop per index, so a test can see the right one was asked
        C_Minimap = { GetPOITextureCoords = function(index) return index / 1000, (index + 1) / 1000, 0, 0.1 end },
        Enum = {
            UIWidgetVisualizationType = TYPES,
            PvPMatchState = { Inactive = 0, Waiting = 1, StartUp = 2, Engaged = 3, PostRound = 4, Complete = 5 },
            StartTimerType = { PvPBeginTimer = 0, ChallengeModeCountdown = 1, PlayerCountdown = 2 },
            UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4, Micro = 5, Orphan = 6 },
            AddOnRestrictionType = { Combat = 0, Encounter = 1, ChallengeMode = 2, PvPMatch = 3, Map = 4, Chat = 5 },
        },
        C_RestrictedActions = { IsAddOnRestrictionActive = function() return game.restricted or false end },
        C_PvP = {
            IsBattleground = function() return game.isBattleground end,
            IsPVPMap = function() return game.isBattleground end,
            GetActiveMatchState = function() return game.matchState end,
            -- whole seconds, like the game's time_t: from matchStartedAt when the test sets one
            GetActiveMatchDuration = function()
                if game.matchStartedAt then return math.floor(game.time - game.matchStartedAt) end
                return game.matchDuration
            end,
        },
        C_Map = {
            GetBestMapForUnit = function() return game.map end,
            GetMapInfo = function(map) return { parentMapID = game.parent[map] or 0, mapType = game.mapType and game.mapType[map] } end,
        },
        C_AreaPoiInfo = {
            GetAreaPOIForMap = function(map)
                local ids = {}
                for _, p in ipairs(game.pois[map] or {}) do ids[#ids + 1] = p.id end
                return ids
            end,
            GetAreaPOIInfo = function(map, id)
                for _, p in ipairs(game.pois[map] or {}) do
                    if p.id == id then
                        if p.secretInfo then return game.secretTable end
                        return { name = p.name, textureIndex = p.textureIndex, atlasName = p.atlasName, factionID = p.factionID }
                    end
                end
            end,
            IsAreaPOITimed = function(id)
                for _, list in pairs(game.pois) do for _, p in ipairs(list) do if p.id == id then return p.timed or false end end end
            end,
            GetAreaPOISecondsLeft = function(id)
                -- nothing when the point has no time, as the client may ("MayReturnNothing")
                for _, list in pairs(game.pois) do for _, p in ipairs(list) do if p.id == id then return p.secondsLeft end end end
            end,
        },
        Settings = {
            RegisterCanvasLayoutCategory = function(panel, name)
                return { panel = panel, name = name, GetID = function() return 42 end }
            end,
            RegisterAddOnCategory = function(category) game.category = category end,
            OpenToCategory = function(id) opened[#opened + 1] = id end,
        },
        Minimap = newObject("minimap"),
        GetCursorPosition = function() return 0, 0 end,
        SlashCmdList = {},
        print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end,
    }
    env.Minimap.width = 140
    env.Minimap.GetCenter = function() return 100, 100 end
    env.Minimap.GetEffectiveScale = function() return 1 end
    if game.noSettings then env.Settings = nil end
    env._G = env
    env.Brassware = game.brassware -- a fake Brassware, or none
    env.Atelier = game.atelier     -- a fake Atelier api, or none

    -- the widget API reads game.widgets
    if not game.noWidgets then
        local mgr = {}
        for name, id in pairs(SETS) do mgr["Get" .. name .. "WidgetSetID"] = function() return id end end
        mgr.GetAllWidgetsBySetID = function(setID)
            if game.secretWidgetList then return game.secretTable end
            local out = {}
            for _, w in ipairs(game.widgets) do
                if SETS[w.set or "TopCenter"] == setID then out[#out + 1] = { widgetID = w.id, widgetType = TYPES[w.typeName], widgetSetID = setID } end
            end
            return out
        end
        -- the client's own spelling: these getters have no "Widget" in their name (typed from its API docs, not taken
        -- from the addon, so the test does not check the addon against itself)
        local NO_WIDGET = { CaptureZone = true, DiscreteProgressSteps = true, DoubleStateIconRow = true, ItemDisplay = true,
            Spacer = true, SpellDisplay = true, TextColumnRow = true, TextureAndTextRow = true, TextureAndText = true,
            TextureWithAnimation = true, ZoneControl = true }
        for typeName in pairs(TYPES) do
            mgr["Get" .. typeName .. (NO_WIDGET[typeName] and "" or "Widget") .. "VisualizationInfo"] = function(id)
                for _, w in ipairs(game.widgets) do if w.id == id then return w.info end end
            end
        end
        env.C_UIWidgetManager = mgr
    end
    if game.noPois then env.C_AreaPoiInfo = nil end

    -- Swatch first: its tokens and Views, with what Swatch.lua would have registered
    local swatch = { registered = {} }
    if game.noMedia == nil then
        for key, path in pairs(W.PATHS) do
            local kind, name = key:match("^([^/]+)/(.+)$")
            swatch.registered[#swatch.registered + 1] = { kind, name, path }
        end
    end
    local swatchDir = addon .. "../../swatch/src/"
    for line in io.lines(swatchDir .. "Swatch.toc") do
        local file = line:match("^([%w_]+%.lua)%s*$")
        if file and (file == "UI.lua" or file == "UIKit.lua" or file:find("^View")) then
            local chunk = assert(loadfile(swatchDir .. file))
            setfenv(chunk, env)
            chunk("Swatch", swatch)
        end
    end

    -- the addon's files, in the order its toc lists them
    local toc = assert(io.open(addon .. "Garrison.toc", "r"))
    local garrison = {}
    local files = {}
    for line in toc:lines() do
        local file = line:match("^([%w_]+%.lua)%s*$")
        if file then
            files[#files + 1] = file
            local chunk = assert(loadfile(addon .. file))
            setfenv(chunk, env)
            chunk("Garrison", garrison)
        end
    end
    toc:close()

    local world = { game = game, env = env, garrison = garrison, frames = frames, opened = opened, printed = printed,
        files = files, swatch = swatch }
    for _, f in ipairs(frames) do
        if f.scripts.OnUpdate and not world.driver then world.driver = f end
        if f.scripts.OnEvent and not world.events then world.events = f end
    end
    function world.fire(event, ...) world.events.scripts.OnEvent(world.events, event, ...) end
    function world.boot()
        world.fire("ADDON_LOADED", "Garrison")
        world.fire("PLAYER_LOGIN")
        world.fire("PLAYER_ENTERING_WORLD")
    end
    -- advance the clock and run the poll the way the game would: in steps of a quarter second
    function world.tick(seconds)
        local left = seconds
        while left > 0 do
            local step = math.min(0.25, left)
            game.time = game.time + step
            left = left - step
            if world.driver.shown then world.driver.scripts.OnUpdate(world.driver, step) end
        end
    end
    -- the rows the stack draws now, in order: { key, kind, label, text (as drawn), bar (the data handed over), view (what
    -- the View says it drew: fills, colours by token name, icon, height) }
    function world.rows()
        local out = {}
        local bars = garrison.shown()
        local drawn = garrison.stack:Rows()
        for i, bar in ipairs(bars) do
            local d = drawn[i]
            if d then out[#out + 1] = { key = bar.key, kind = bar.kind, label = d.label, text = d.text, bar = bar, view = d } end
        end
        return out
    end
    function world.stack() return garrison.stack:State() end
    function world.find(key) for _, r in ipairs(world.rows()) do if r.key == key then return r end end end
    return world
end

return W
