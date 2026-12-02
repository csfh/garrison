-- Atelier: offers the bars' parts to Atelier (the interface restyler), if it is installed, so a look can restyle them like
-- the rest of the interface: a texture, colour and font for the fill, the border, the text. Behind `if Atelier then`:
-- Atelier is only an optional dependency (see Atelier's Api.lua for the three calls used here).
--
--   Garrison.offer(row)   hands the parts of a row made by Bars.lua to Atelier; nothing without Atelier
--
-- An item is saved under "@Garrison/<key>" and every row bound to it shares one override, so the real stack and the
-- samples in Atelier's studio change together. Garrison's own colours (a side's blue or red) are the default; Atelier's
-- value wins where a look sets one.
--
-- The studio gets one sample stack (Atelier.Template): a capture, a timer, a score and an ownership row.

local _, Garrison = ...

local ADDON = "Garrison"
local AREA = "Garrison -> Bars"

-- key, label, kind, type (Atelier's Types.lua)
local PARTS = {
    { "fill", "Fill", "StatusBar", "bar" },
    { "face", "Face", "Texture", "background" },
    { "border", "Border", "Frame", "boxEdge" },
    { "gloss", "Gloss", "Texture", "texture" },
    { "spark", "Spark", "Texture", "glow" },
    { "label", "Label", "FontString", "label" },
    { "text", "Time or count", "FontString", "barText" },
}

-- what the studio's sample stack shows
local SAMPLE = {
    { key = "sample:capture", kind = "capture", label = "Stables", side = "alliance", fraction = 0.6, text = "2:00" },
    { key = "sample:unknown", kind = "capture", label = "Farm", side = "horde", indeterminate = true, text = "?" },
    { key = "sample:score", kind = "score", label = "Score", side = "neutral", leftFraction = 0.8, rightFraction = 0.5, text = "400  250" },
    { key = "sample:timer", kind = "timer", label = "Gate opens", side = "neutral", fraction = 0.4, text = "0:48" },
    { key = "sample:owners", kind = "owners", label = "Battleground", side = "neutral", items = {
        { label = "Stables", side = "alliance", state = "held" }, { label = "Farm", side = "horde", state = "held" },
        { label = "Mine", side = "alliance", state = "assault" }, { label = "Smithy", side = "neutral", state = "unknown" } } },
}

function Garrison.offer(row)
    if not Atelier then return end
    local objects = { fill = row.fill, face = row.face, border = row.overlay, gloss = row.gloss, spark = row.spark,
        label = row.label, text = row.text }
    for key, object in pairs(objects) do Atelier.Bind(ADDON, key, object) end
    Atelier.Bind(ADDON, "fill", row.right) -- (the right half of a two-sided bar is the same item)
end

if Atelier then
    for _, part in ipairs(PARTS) do
        Atelier.Declare(ADDON, part[1], { area = AREA, label = part[2], kind = part[3], type = part[4] })
    end

    if Atelier.Template then
        Atelier.Template(ADDON, "sample", { label = "Garrison: bars",
            build = function(parent)
                -- a stack of its own, outside the real one: nothing can click it and it listens to nothing
                local frame = CreateFrame("Frame", nil, parent)
                local width, y = Garrison.DEFAULTS.width, 0
                for _, bar in ipairs(SAMPLE) do
                    local row = Garrison.Bars.build(frame)
                    row.frame:SetWidth(width)
                    Garrison.Bars.draw(row, bar)
                    row.frame:ClearAllPoints()
                    row.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
                    y = y + row.frame:GetHeight() + 3
                end
                frame:SetSize(width, y)
                return frame
            end })
    end
end
