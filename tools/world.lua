-- The stub game the Garrison load test uses: every widget method is recorded; a few keep state the way the game's
-- widgets do; the game's battleground APIs answer from a table the test changes as the match goes on. Nothing outside
-- the addon is loaded: Swatch, the game's Settings and its Addon Compartment are stubs here.
--   local W = dofile(here .. "/world.lua")
--   local world = W.boot(config, addonDir)   config: fields of `game` below to start with
--   world.game       what the game says (change it, then fire an event or tick)
--   world.fire(event, ...)    world.tick(seconds)   advance the clock and run the poll
--   world.fire delivers an event as the game does: to every frame registered for it (RegisterEvent, or
--   RegisterUnitEvent for that unit), in the order the frames were made, through its OnEvent script; to no other frame.
--   world.tick runs the OnUpdate script of every visible frame (it and its parents shown).
--   world.driver (the poll's frame), world.garrison (the addon's namespace), world.printed, world.frames
--   world.made       every object the stub made (frames, textures, words)
--   world.rows()     the rows drawn now (Garrison.stack:Rows(), with the bar each came from)
--   world.settings   the game's Settings as the page left them: items (in order), categories, opened, callbacks
--   world.control(name)   a control on the page by its name: { kind, setting, get(), set(v), onClick(), options }
--   world.pressDefaults() the page's Defaults button, as the game does it: each setting to its default, then the event
--   world.compartment     the three compartment functions (click, enter, leave) and world.tooltip (what it showed)
-- Swatch's font counts as known (Swatch.Style sets its file) unless the test says `noMedia`.

local W = {}

local CHILDREN = { Text = true, Slider = true, Low = true, High = true }

function W.newObject(kind, parent)
    local o = { kind = kind, parent = parent, calls = {}, shown = true, scripts = {}, level = 0, width = 0, height = 0, alpha = 1,
        registered = {} } -- registered[event] = true, or the set of units a RegisterUnitEvent named
    if W.made then W.made[#W.made + 1] = o end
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
            -- showing and hiding tell the frame, as the game's do; IsVisible is the same flag.
            if name == "Show" or name == "Hide" or name == "SetShown" then
                local on = name == "Show" or (name == "SetShown" and a and true or false)
                if name == "Hide" then on = false end
                local changed = t.shown ~= on
                t.shown = on
                local script = changed and t.scripts[on and "OnShow" or "OnHide"]
                if script then script(t) end
            elseif name == "IsShown" or name == "IsVisible" then return t.shown
            elseif name == "SetScript" then t.scripts[a] = b
            -- the events this frame listens to: world.fire delivers an event to these frames only
            elseif name == "RegisterEvent" then t.registered[a] = true
            elseif name == "RegisterUnitEvent" then
                local units = {}
                for i = 2, select("#", ...) do units[(select(i, ...))] = true end
                t.registered[a] = units
            elseif name == "UnregisterEvent" then t.registered[a] = nil
            elseif name == "UnregisterAllEvents" then rawset(t, "registered", {})
            elseif name == "IsEventRegistered" then return t.registered[a] ~= nil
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
            elseif name == "SetFont" then t.font = { ... }
            elseif name == "GetFont" then local f = rawget(t, "font") or {}; return f[1], f[2], f[3]
            elseif name == "SetFontObject" then t.fontObject = a
            elseif name == "SetAtlas" then t.atlas = a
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

W.SWATCH_FONT = "Interface\\AddOns\\Swatch\\Media\\Fonts\\FiraSans-Bold.ttf"

-- The game's Settings, recording the page: `items` in the order the page adds them, each
-- { kind = "checkbox"|"checkboxButton"|"slider"|"button"|"header", name, setting, tooltip, parent, ... }.
-- Settings behave as the game's (Blizzard_Settings_Shared/Blizzard_Setting.lua:100-150): a value is handed to the setter
-- only when it differs from what the getter says.
function W.stubSettings(env)
    local S = { items = {}, categories = {}, opened = {}, callbacks = {}, settings = {} }
    local function add(item)
        S.items[#S.items + 1] = item
        function item.SetParentInitializer(self, parent, predicate) self.parent, self.predicate = parent, predicate end
        return item
    end
    local function newSetting(category, variable, kind, name, default, get, set)
        assert(type(default) == kind, name .. ": the default is a " .. kind)
        local s = { category = category, variable = variable, kind = kind, name = name, default = default, notified = 0 }
        function s.GetName(self) return self.name end
        function s.GetValue() return get() end
        function s.SetValue(_, v) if get() ~= v then set(v) end end
        function s.SetValueToDefault(self) self:SetValue(self.default) end
        function s.NotifyUpdate(self) self.notified = self.notified + 1 end
        S.settings[#S.settings + 1] = s
        return s
    end
    env.Settings = {
        VarType = { Boolean = "boolean", Number = "number", String = "string" },
        RegisterVerticalLayoutCategory = function(name)
            local category = { name = name, id = 4200 + #S.categories }
            function category.GetID(self) return self.id end
            S.categories[#S.categories + 1] = category
            return category, { AddInitializer = function(_, init) add(init) end }
        end,
        RegisterAddOnCategory = function(category) category.added = true end,
        RegisterProxySetting = function(category, variable, kind, name, default, get, set)
            return newSetting(category, variable, kind, name, default, get, set)
        end,
        CreateCheckbox = function(_, setting, tooltip)
            return add({ kind = "checkbox", name = setting.name, setting = setting, tooltip = tooltip })
        end,
        CreateSliderOptions = function(min, max, step)
            return { min = min, max = max, step = step, SetLabelFormatter = function(self, _, f) self.format = f end }
        end,
        CreateSlider = function(_, setting, options, tooltip)
            return add({ kind = "slider", name = setting.name, setting = setting, options = options, tooltip = tooltip })
        end,
        OpenToCategory = function(id) S.opened[#S.opened + 1] = id end,
    }
    env.CreateSettingsCheckboxWithButtonInitializer = function(setting, text, click, _, requiresSet, tooltip)
        return { kind = "checkboxButton", name = setting.name, setting = setting, buttonText = text, click = click,
            requiresSet = requiresSet, tooltip = tooltip }
    end
    env.CreateSettingsButtonInitializer = function(name, text, click, tooltip, searchTags)
        assert(searchTags ~= nil, "the game asserts addSearchTags is given (Blizzard_SettingControls.lua:1045)")
        return { kind = "button", name = name, buttonText = text, click = click, tooltip = tooltip }
    end
    env.CreateSettingsListSectionHeaderInitializer = function(name) return { kind = "header", name = name } end
    env.MinimalSliderWithSteppersMixin = { Label = { Right = 2 } }
    env.EventRegistry = { RegisterCallback = function(_, event, f) S.callbacks[event] = f end }
    return S
end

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
    W.made = {} -- every object of this boot, frames, textures and words alike (world.made)
    local printed = {}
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
        -- the toc's fields (## Title: ...), read from Garrison.toc, as the compartment line asks for its title and notes
        C_AddOns = { GetAddOnMetadata = function(owner, field)
            if owner ~= "Garrison" then return nil end
            for line in io.lines(addon .. "Garrison.toc") do
                local key, value = line:match("^## ([%w%-]+): (.-)%s*$")
                if key == field then return value end
            end
        end },
        print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end,
    }
    env._G = env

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

    -- Swatch (a dependency): its Style sets its own font file, unless the client does not know it (noMedia)
    env.Swatch = { styled = {}, Style = function(text, size)
        env.Swatch.styled[#env.Swatch.styled + 1] = { text, size }
        if not game.noMedia then text:SetFont(W.SWATCH_FONT, size, "OUTLINE") end
    end }
    env.CreateFont = function(name)
        local f = newObject("font")
        f.name = name
        return f
    end
    local settings = W.stubSettings(env)
    local tooltip = { lines = {} }
    env.GameTooltip = {
        SetOwner = function(_, owner) tooltip.owner, tooltip.lines = owner, {} end,
        SetText = function(_, t) tooltip.title = t end,
        AddLine = function(_, t) tooltip.lines[#tooltip.lines + 1] = t end,
        Show = function() tooltip.shown = true end, Hide = function() tooltip.shown = false end,
    }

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

    local world = { game = game, env = env, garrison = garrison, frames = frames, printed = printed,
        files = files, made = W.made, settings = settings, tooltip = tooltip }
    for _, f in ipairs(frames) do
        if f.scripts.OnUpdate and not world.driver then world.driver = f end
    end
    function world.fire(event, ...)
        local unit = ...
        local listening = {}
        for _, f in ipairs(frames) do listening[#listening + 1] = f end
        for _, f in ipairs(listening) do
            local on = f.registered[event]
            if on and (on == true or on[unit]) and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
        end
    end
    function world.boot()
        world.fire("ADDON_LOADED", "Garrison")
        world.fire("PLAYER_LOGIN")
        world.fire("PLAYER_ENTERING_WORLD")
    end
    -- a frame is drawn, and its OnUpdate runs, only while it and every parent are shown
    local function visible(f)
        while f do
            if not f.shown then return false end
            f = f.parent
        end
        return true
    end
    -- advance the clock and run the poll the way the game would: in steps of a quarter second
    function world.tick(seconds)
        local left = seconds
        while left > 0 do
            local step = math.min(0.25, left)
            game.time = game.time + step
            left = left - step
            for _, f in ipairs(frames) do
                if f.scripts.OnUpdate and visible(f) then f.scripts.OnUpdate(f, step) end
            end
        end
    end
    -- the rows the stack draws now, in order: { key, kind, label, text (as drawn), bar (the data handed over), view (what
    -- the stack says it drew: fills, colours by name, icon, height) }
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
    -- a control on the page, by its name
    function world.control(name)
        for _, item in ipairs(settings.items) do
            if item.name == name and item.kind ~= "header" then
                local s = item.setting
                return { kind = item.kind, item = item, setting = s, options = item.options, tooltip = item.tooltip,
                    get = s and function() return s:GetValue() end,
                    set = s and function(v) s:SetValue(v) end,
                    onClick = item.click }
            end
        end
    end
    -- the page's Defaults button, as the game's (Blizzard_SettingsPanel.lua:515-550): every setting of the page to its
    -- default first, then Settings.CategoryDefaulted
    function world.pressDefaults()
        local category = settings.categories[1]
        for _, s in ipairs(settings.settings) do
            if s.category == category then s:SetValueToDefault() end
        end
        settings.callbacks["Settings.CategoryDefaulted"](nil, category)
    end
    world.compartment = {
        click = function(button) env.Garrison_OnAddonCompartmentClick("Garrison", button) end,
        enter = function(line) env.Garrison_OnAddonCompartmentEnter("Garrison", line) end,
        leave = function(line) env.Garrison_OnAddonCompartmentLeave("Garrison", line) end,
    }
    function world.find(key) for _, r in ipairs(world.rows()) do if r.key == key then return r end end end
    return world
end

return W
