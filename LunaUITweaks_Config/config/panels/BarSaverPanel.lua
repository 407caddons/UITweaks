-- Action Bar Saver (WoW Forever): saved snapshots of this spec's action bars.
local addon = _G.LunaUITweaks
addon.ConfigSetup = addon.ConfigSetup or {}

function addon.ConfigSetup.BarSaver(panel, navButton)
    local Saver, H = addon.BarSaver, addon.ConfigHelpers
    local chosen, rows = 1, {}
    local Refresh

    local function Label(text, x, y, width, font)
        local f = panel:CreateFontString(nil, "OVERLAY", font or "LunaFontHighlightSmall")
        f:SetPoint("TOPLEFT", x, y)
        f:SetWidth(width or 600)
        f:SetJustifyH("LEFT")
        f:SetText(text)
        return f
    end
    local function Button(text, x, y, width, fn)
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetPoint("TOPLEFT", x, y)
        b:SetSize(width, 24)
        b:SetText(text)
        b:SetScript("OnClick", fn)
        return b
    end

    Label("Action Bar Saver", 16, -16, 500, "LunaFontNormalHuge")
    Label("Keeps the last five snapshots of your action bars for each spec (spells at the same rank, macros by name, items). "
        .. "Bars are saved a few seconds after you change them. After login, /reload or a spec switch Luna checks them first "
        .. "and asks before putting back anything that was cleared; it never restores by itself.", 20, -46, 620)

    local enabled = CreateFrame("CheckButton", nil, panel, "ChatConfigCheckButtonTemplate")
    enabled:SetPoint("TOPLEFT", 16, -100)
    enabled.Text:SetText("Save automatically and check after login and spec switches")
    enabled:SetScript("OnClick", function(self)
        Saver.SetEnabled(self:GetChecked())
        Refresh()
    end)

    H.CreateSectionHeader(panel, "Snapshots", -140)
    local group = Label("", 20, -172, 600)
    local empty = Label("No snapshots yet for this spec. Use Save now.", 20, -196, 600)
    local status = Label("", 20, -392, 600)
    local function Status(message, ok)
        status:SetText(message or "")
        status:SetTextColor(ok and .4 or 1, ok and 1 or .35, .4)
    end

    local function Row(i)
        local row = rows[i]
        if row then return row end
        row = CreateFrame("CheckButton", nil, panel, "UIRadioButtonTemplate")
        row:SetPoint("TOPLEFT", 20, -194 - (i - 1) * 24)
        row.label = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
        row.label:SetPoint("LEFT", row, "RIGHT", 6, 0)
        row:SetScript("OnClick", function()
            chosen = i
            Status("")
            Refresh()
        end)
        rows[i] = row
        return row
    end

    local function Chosen() return Saver.Snapshots()[chosen] end
    Button("Save now", 20, -330, 120, function()
        Saver.Save(true)
        chosen = 1
        Status("Saved.", true)
        Refresh()
    end)
    Button("Restore empty slots", 150, -330, 170, function()
        local snap = Chosen()
        if not snap then return end
        local ok, message = Saver.Restore(snap, false)
        Status(message, ok)
        Refresh()
    end)
    StaticPopupDialogs["LUNA_BAR_SAVER_RESTORE_ALL"] = {
        text = "Make your action bars match this snapshot? Slots holding something else are replaced and slots that were empty are cleared.",
        button1 = YES, button2 = NO,
        OnAccept = function(_, snap)
            local ok, message = Saver.Restore(snap, true)
            Status(message, ok)
            Refresh()
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    Button("Restore all", 330, -330, 120, function()
        local snap = Chosen()
        if snap then StaticPopup_Show("LUNA_BAR_SAVER_RESTORE_ALL", nil, nil, snap) end
    end)
    local diff = Label("", 20, -366, 600)

    Refresh = function()
        enabled:SetChecked(Saver.Enabled())
        local list = Saver.Snapshots()
        if chosen > #list then chosen = 1 end
        group:SetText("Spec group " .. Saver.Group() .. " (switch spec to see the other group's snapshots)")
        empty:SetShown(#list == 0)
        for _, row in ipairs(rows) do row:Hide(); row.label:Hide() end
        for i, snap in ipairs(list) do
            local row = Row(i)
            row:SetChecked(i == chosen)
            row.label:SetText(string.format("%s  -  %d slots%s%s", date("%a %d %b %H:%M", snap.time or 0), snap.count or 0,
                snap.manual and "  (saved by you)" or "", i == 1 and "  |cff59e6c2newest|r" or ""))
            row:Show(); row.label:Show()
        end
        local snap = list[chosen]
        if snap then
            local missing, changed, extra = Saver.Compare(snap)
            if #missing + #changed + #extra == 0 then
                diff:SetText("Your bars match this snapshot.")
            else
                diff:SetText(string.format("Compared with your bars now: %d empty, %d holding something else, %d filled that were empty.",
                    #missing, #changed, #extra))
            end
        else
            diff:SetText("")
        end
        H.UpdateModuleVisuals(panel, navButton, Saver.Enabled())
    end

    Saver.onChanged = function() if panel:IsVisible() then Refresh() end end
    panel:HookScript("OnShow", function() Status("") Refresh() end)
    Refresh()
end
