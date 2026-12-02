-- Commands: /garrison.
--   /garrison                opens the settings page        /garrison sample     shows or hides sample bars
--   /garrison unlock | lock  drag the bars or fix them        /garrison reset      the position and settings back
--   /garrison dump | watch   what the game says in a match (Dump.lua)         /garrison minimap   the button

local _, Garrison = ...

SLASH_GARRISON1 = "/garrison"
SlashCmdList.GARRISON = function(msg)
    msg = tostring(msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "" then
        Garrison.openSettings()
    elseif msg == "sample" then
        Garrison.reply(Garrison.toggleSamples() and "showing sample bars" or "sample bars hidden")
    elseif msg == "unlock" or msg == "lock" then
        Garrison.stack:SetLocked(msg == "lock")
        Garrison.redraw()
        Garrison.refreshSettings()
        Garrison.reply(Garrison.stack:IsLocked() and "locked" or "unlocked: drag the handle; sample bars show")
    elseif msg == "reset" then
        Garrison.resetSettings()
        Garrison.refreshMinimapButton()
        Garrison.changed()
        Garrison.refreshSettings()
        Garrison.reply("settings and position back to the defaults")
    elseif msg == "minimap" then
        Garrison.setMinimapButtonShown(not Garrison.isMinimapButtonShown())
        Garrison.refreshSettings()
    elseif msg == "dump" then
        if Garrison.Dump then Garrison.Dump.run() end
    elseif msg == "watch" then
        if Garrison.Dump then Garrison.Dump.toggleWatch() end
    else
        Garrison.reply("/garrison - settings; sample - sample bars; unlock / lock - drag the bars; reset - defaults; dump - what the game says here; watch - log changes; minimap - the button")
    end
end
