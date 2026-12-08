-- Style: the words on Garrison's bars, in Swatch's look (Swatch.Style: Fira Sans Bold, outlined, with a black shadow) on
-- two Font objects of our own, which the bars and the drag handle set on their texts. Where the client does not know
-- Swatch's font file yet, the game's standard font stays, outlined and shadowed all the same.
--
--   Garrison.FONTS.bar       a bar's name and its time or count (10 px)
--   Garrison.FONTS.caption   the words on the drag handle (10 px, centred)
--   Garrison.swatchFont(f)   true when `f` draws in Swatch's file (which has the "at most" sign; the game's may not)

local _, Garrison = ...

local SIZE = 10

local function font(name, justify)
    if not CreateFont then return nil end -- (the offline tests load some files alone)
    local f = CreateFont(name)
    f:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", SIZE, "OUTLINE")
    if Swatch and Swatch.Style then Swatch.Style(f, SIZE) end
    f:SetTextColor(1, 1, 1)
    if justify then f:SetJustifyH(justify) end
    return f
end

Garrison.FONTS = {
    bar = font("GarrisonBarFont"),
    caption = font("GarrisonCaptionFont", "CENTER"),
}

function Garrison.swatchFont(f)
    if not (f and f.GetFont) then return false end
    local file = f:GetFont()
    return type(file) == "string" and file:lower():find("swatch", 1, true) ~= nil
end
