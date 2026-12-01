local addon = _G.LunaUITweaks
addon.ConfigSetup = addon.ConfigSetup or {}
local Procs, Sounds, Helpers = addon.CastProcs, addon.BuffAlerts, addon.ConfigHelpers
function addon.ConfigSetup.CastProcs(panel, navButton)
    Helpers.CreateResetButton(panel, "castProcs")
    local sound, refresh = {preset = "none"}, nil
    local function DB() return UIThingsDB.castProcs end
    local function Label(text, x, y, width, font)
        local f = panel:CreateFontString(nil, "OVERLAY", font or "LunaFontHighlightSmall")
        f:SetPoint("TOPLEFT", x, y)
        f:SetWidth(width or 500)
        f:SetJustifyH("LEFT")
        f:SetText(text)
        return f
    end
    local function Button(text, x, y, width, fn)
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetPoint("TOPLEFT", x, y)
        b:SetSize(width, 25)
        b:SetText(text)
        b:SetScript("OnClick", fn)
        return b
    end
    local function Edit(x, y, width, numeric)
        local e = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
        e:SetPoint("TOPLEFT", x, y)
        e:SetSize(width, 24)
        e:SetAutoFocus(false)
        e:SetNumeric(numeric or false)
        e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        return e
    end
    Label("Cast-Time Procs", 16, -16, 500, "LunaFontNormalHuge")
    Label("In combat the game hides your buffs from addons, but a spell's cast time can still be read. A proc that makes a spell cast faster, "
        .. "like Heating Up for Pyroblast, is detected from that, and Luna plays a sound when it reaches the stack you choose. "
        .. "Out of combat as well as in it.", 20, -46, 600)
    local enabled = CreateFrame("CheckButton", nil, panel, "ChatConfigCheckButtonTemplate")
    enabled:SetPoint("TOPLEFT", 16, -105)
    enabled.Text:SetText("Enable cast-time proc sounds")
    enabled:SetScript("OnClick", function(self)
        DB().enabled = not not self:GetChecked()
        Procs.UpdateSettings()
        refresh()
    end)

    Label("Spell the proc speeds up", 20, -145, 220)
    local spell = Edit(25, -165, 200)
    Label("Spells it does not change (comma separated)", 250, -145, 330)
    local refs = Edit(255, -165, 260)
    Label("Each stack makes it faster by (%)", 20, -200, 220)
    local percent = Edit(25, -220, 50, true)
    Label("Sound at stack", 250, -200, 150)
    local stacks = Edit(255, -220, 50, true)
    local function Preset()
        spell:SetText("Pyroblast")
        refs:SetText("Fireball, Frostbolt")
        percent:SetText("25")
        stacks:SetText("3")
    end
    Preset()
    Button("Heating Up preset", 345, -218, 140, Preset)

    Label("Sound", 20, -255, 200)
    local soundDD = CreateFrame("Frame", nil, panel, "UIDropDownMenuTemplate")
    soundDD:SetPoint("TOPLEFT", 4, -272)
    UIDropDownMenu_SetWidth(soundDD, 225)
    UIDropDownMenu_Initialize(soundDD, function()
        for _, option in ipairs(Sounds.GetSoundOptions()) do
            local value, label = option.value, option.label
            local info = UIDropDownMenu_CreateInfo()
            info.text = label
            info.checked = sound.preset == value
            info.func = function()
                sound = {preset = value}
                UIDropDownMenu_SetText(soundDD, label)
            end
            UIDropDownMenu_AddButton(info)
        end
    end)
    UIDropDownMenu_SetText(soundDD, Sounds.GetSoundLabel(sound))
    local status = Label("", 20, -355, 600)
    local function Status(message, ok)
        status:SetText(message or "")
        status:SetTextColor(ok and .4 or 1, ok and 1 or .3, .4)
    end
    Button("Test sound", 20, -310, 110, function()
        local ok, err = Procs.TestSound(sound)
        Status(err or "Sound played.", ok)
    end)
    Button("Save rule", 140, -310, 110, function()
        local ok, err = Procs.SaveRule(spell:GetText(), refs:GetText(), percent:GetText(), stacks:GetText(), sound)
        Status(err or "Rule saved.", ok)
        if ok then refresh() end
    end)
    Button("Check now", 260, -310, 110, function()
        local lines = {}
        for _, rule in ipairs(DB().rules) do
            local n, detail = Procs.Read(rule)
            lines[#lines + 1] = string.format("%s: %s stacks. %s", rule.spell, n == nil and "unreadable" or tostring(n), detail or "")
        end
        Status(#lines > 0 and table.concat(lines, "\n") or "No rules yet.", true)
    end)
    Label("Register custom sound files in Buff Alerts; they also appear in this sound list. /castprocs prints what each rule reads.", 20, -335, 600)

    Label("Rules", 20, -400, 200, "LunaFontNormal")
    local rows = {}
    refresh = function()
        enabled:SetChecked(DB().enabled)
        Helpers.UpdateModuleVisuals(panel, navButton, DB().enabled)
        for _, row in ipairs(rows) do row:Hide() end
        for i, rule in ipairs(DB().rules) do
            local row = rows[i]
            if not row then
                row = CreateFrame("Frame", nil, panel)
                row:SetSize(580, 26)
                row.text = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
                row.text:SetPoint("LEFT", 0, 0)
                row.load = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
                row.load:SetSize(60, 22)
                row.load:SetPoint("LEFT", 360, 0)
                row.load:SetText("Edit")
                row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
                row.remove:SetSize(70, 22)
                row.remove:SetPoint("LEFT", 426, 0)
                row.remove:SetText("Delete")
                rows[i] = row
            end
            row:SetPoint("TOPLEFT", 20, -425 - (i - 1) * 28)
            row.text:SetText(string.format("%s: sound at stack %d (%d%% per stack)", rule.spell, rule.stacks or 1, math.floor((rule.step or 0) * 100 + 0.5)))
            row.load:SetScript("OnClick", function()
                spell:SetText(rule.spell)
                refs:SetText(table.concat(rule.refs or {}, ", "))
                percent:SetText(tostring(math.floor((rule.step or 0) * 100 + 0.5)))
                stacks:SetText(tostring(rule.stacks or 1))
                sound = {preset = rule.sound and rule.sound.preset or "none"}
                UIDropDownMenu_SetText(soundDD, Sounds.GetSoundLabel(sound))
            end)
            row.remove:SetScript("OnClick", function()
                Procs.RemoveRule(i)
                refresh()
            end)
            row:Show()
        end
    end
    panel:HookScript("OnShow", refresh)
    panel:HookScript("OnHide", function() spell:ClearFocus(); refs:ClearFocus(); percent:ClearFocus(); stacks:ClearFocus() end)
    refresh()
end
