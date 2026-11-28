-- Spell Macros (Retail and Forever): pick spells from the spellbook; Luna writes
-- one character macro per spell with the chosen targeting options (and, on
-- Forever, rank). Retail hides the rank controls and moves the rest up.
local addon = _G.LunaUITweaks
addon.ConfigSetup = addon.ConfigSetup or {}

local KINDS = {
    { value = "harm", label = "Harmful" },
    { value = "help", label = "Helpful" },
    { value = "both", label = "Harmful and helpful" },
    { value = "none", label = "No target" },
}
local function KindLabel(value)
    for _, kind in ipairs(KINDS) do if kind.value == value then return kind.label end end
    return "No target"
end

function addon.ConfigSetup.SpellMacros(panel)
    local Macros = addon.SpellMacros
    -- Without ranks (Retail) the targeting section takes the rank rows' space.
    local dy = Macros.hasRanks and 0 or 86
    local selected, loading, rows = nil, false, {}
    local book = {}
    local Refresh

    local function Label(parent, text, x, y, width, font)
        local f = parent:CreateFontString(nil, "OVERLAY", font or "LunaFontHighlightSmall")
        f:SetPoint("TOPLEFT", x, y)
        f:SetWidth(width or 320)
        f:SetJustifyH("LEFT")
        f:SetText(text)
        return f
    end
    local function Button(parent, text, x, y, width, fn)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetPoint("TOPLEFT", x, y)
        b:SetSize(width, 24)
        b:SetText(text)
        b:SetScript("OnClick", fn)
        return b
    end

    Label(panel, "Spell Macros", 16, -16, 500, "LunaFontNormalHuge")
    Label(panel, "Luna writes a character macro (named L:<spell>) for each spell you add, with the "
        .. (Macros.hasRanks and "rank and targeting" or "targeting (mouseover, focus, self...)") .. " you choose. "
        .. "Drag it onto your bars with Pick up, or from the Character tab of /macro. Changes made in combat apply when it ends.",
        20, -46, 620)

    local status = Label(panel, "", 250, -98, 400)
    local function Status(message, ok)
        status:SetText(message or "")
        status:SetTextColor(ok and .4 or 1, ok and 1 or .35, .4)
    end

    -- Add-spell menu: spellbook tabs, then their spells.
    local menu = CreateFrame("Frame", "LunaSpellMacrosAddMenu", panel, "UIDropDownMenuTemplate")
    UIDropDownMenu_Initialize(menu, function(_, level, value)
        -- value is the submenu's menuList (the tab index).
        level = level or 1
        local added = {}
        for _, e in ipairs(Macros.Spells()) do added[e.name] = true end
        local _, tabs = Macros.Spellbook()
        if level == 1 then
            for i, tab in ipairs(tabs) do
                local info = UIDropDownMenu_CreateInfo()
                info.text, info.menuList, info.hasArrow, info.notCheckable = tab.name, i, true, true
                UIDropDownMenu_AddButton(info, level)
            end
            if #tabs == 0 then
                local info = UIDropDownMenu_CreateInfo()
                info.text, info.disabled, info.notCheckable = "Spellbook not available", true, true
                UIDropDownMenu_AddButton(info, level)
            end
        elseif tabs[value] then
            for _, name in ipairs(tabs[value].spells) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = name
                info.icon = Macros.Icon(book[name] and book[name].id)
                info.checked = added[name]
                info.disabled = added[name]
                info.func = function()
                    CloseDropDownMenus()
                    local e, message = Macros.Add(name)
                    if e then selected = e end
                    Refresh()
                    Status(message or (e and ("Added " .. e.macro .. ".")), not message)
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end
    end, "MENU")
    Button(panel, "Add spell", 20, -94, 120, function(self)
        book = Macros.Spellbook()
        ToggleDropDownMenu(1, nil, menu, self, 0, 0)
    end)

    -- Spell list.
    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 20, -128)
    scroll:SetPoint("BOTTOMLEFT", 20, 20)
    scroll:SetWidth(195)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(195, 1)
    scroll:SetScrollChild(list)
    local empty = Label(list, "No spells yet. Use Add spell.", 4, -4, 185)

    -- Editor.
    local editor = CreateFrame("Frame", nil, panel)
    editor:SetPoint("TOPLEFT", 250, -128)
    editor:SetPoint("BOTTOMRIGHT", -36, 20)
    local icon = editor:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("TOPLEFT", 0, 0)
    local name = Label(editor, "", 36, -1, 360, "LunaFontNormalLarge")
    local info = Label(editor, "", 36, -19, 360)

    local rankCaption = Label(editor, "", 0, -44, 300, "LunaFontNormal")
    local slider = CreateFrame("Slider", nil, editor, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", 4, -66)
    slider:SetWidth(280)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    local cost = Label(editor, "", 300, -64, 100)

    local function Apply()
        if not selected or loading then return end
        local ok, message = Macros.Update(selected)
        Status(message or "Macro updated.", ok)
    end

    local checks = {}
    local function Check(key, text, x, y)
        local b = CreateFrame("CheckButton", nil, editor, "ChatConfigCheckButtonTemplate")
        b:SetPoint("TOPLEFT", x, y)
        b.Text:SetText(text)
        b:SetScript("OnClick", function(self)
            if not selected then return end
            selected[key] = self:GetChecked() and true or nil
            Apply()
            Refresh()
        end)
        checks[key] = b
        return b
    end
    Check("instanceMax", "Max rank in group instances", 0, -94)

    Label(editor, "Target type", 0, -130 + dy, 90)
    local kindDD = CreateFrame("Frame", nil, editor, "UIDropDownMenuTemplate")
    kindDD:SetPoint("TOPLEFT", 66, -120 + dy)
    UIDropDownMenu_SetWidth(kindDD, 150)
    UIDropDownMenu_Initialize(kindDD, function()
        for _, kind in ipairs(KINDS) do
            local item = UIDropDownMenu_CreateInfo()
            item.text = kind.label
            item.checked = selected and selected.kind == kind.value
            item.func = function()
                if not selected then return end
                selected.kind = kind.value
                Apply()
                Refresh()
            end
            UIDropDownMenu_AddButton(item)
        end
    end)

    Label(editor, "Targeting (tried in this order)", 0, -160 + dy, 300, "LunaFontNormal")
    Check("cursor", "At cursor (ground spells)", 0, -178 + dy)
    Check("mouseover", "Mouseover", 200, -178 + dy)
    Check("focus", "Focus", 0, -202 + dy)
    Check("targettarget", "Target of target", 200, -202 + dy)
    Check("pet", "Pet", 0, -226 + dy)
    Check("self", "Self if no friendly target", 200, -226 + dy)
    Check("dead", "Dead targets (resurrection)", 0, -250 + dy)
    Check("nochanneling", "Don't clip channels", 200, -250 + dy)
    Label(editor, "Extras", 0, -282 + dy, 300, "LunaFontNormal")
    Check("stopcasting", "/stopcasting first (interrupts)", 0, -300 + dy)
    Check("cancelform", "Leave form first", 200, -300 + dy)
    Check("locked", "Keep my edits (Luna stops updating this macro)", 0, -324 + dy)

    Label(editor, "Macro text", 0, -356 + dy, 300, "LunaFontNormal")
    local previewBg = editor:CreateTexture(nil, "BACKGROUND")
    previewBg:SetColorTexture(.045, .065, .085, 1)
    previewBg:SetPoint("TOPLEFT", 0, -372 + dy)
    previewBg:SetSize(400, 78)
    local preview = Label(editor, "", 6, -378 + dy, 388)
    preview:SetTextColor(.9, .94, .97)

    StaticPopupDialogs["LUNA_SPELL_MACRO_REMOVE"] = {
        text = "Remove %s and delete its macro?",
        button1 = YES, button2 = NO,
        OnAccept = function(_, e)
            local ok, message = Macros.Remove(e)
            if ok and selected == e then selected = nil end
            Refresh()
            Status(message or "Removed.", ok)
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    Button(editor, "Pick up", 0, -460 + dy, 100, function()
        if selected then Macros.Pickup(selected) end
    end)
    Button(editor, "Remove", 110, -460 + dy, 100, function()
        if selected then StaticPopup_Show("LUNA_SPELL_MACRO_REMOVE", selected.name, nil, selected) end
    end)

    slider:SetScript("OnValueChanged", function(self, value)
        if loading or not selected then return end
        local top = self.top
        value = math.floor(value + .5)
        selected.rank = (top and value <= top) and value or nil
        Apply()
        Refresh()
    end)

    local function SetEnabled(key, on)
        local b = checks[key]
        b:SetEnabled(on)
        b.Text:SetTextColor(on and 1 or .48, on and 1 or .53, on and 1 or .59)
    end

    local function ShowEditor(e)
        editor:SetShown(e ~= nil)
        if not e then return end
        loading = true
        local spell = book[e.name]
        icon:SetTexture(Macros.Icon(spell and spell.id))
        name:SetText(e.name)
        local state
        if e.locked then
            state = "|cffaaaaaaLuna isn't updating it|r"
        elseif Macros.Exists(e) then
            state = "|cff66ff66ready|r"
        else
            state = "|cffff6666missing|r"
        end
        info:SetText("Macro " .. e.macro .. " - " .. state .. (spell and "" or "  |cffff6666not in your spellbook|r"))

        local top = spell and spell.maxRank
        slider.top = top
        slider:SetShown(top ~= nil)
        cost:SetShown(top ~= nil)
        if top then
            slider:SetMinMaxValues(1, top + 1)
            if slider.Low then slider.Low:SetText("1") end
            if slider.High then slider.High:SetText("Max") end
            slider:SetValue(e.rank and math.min(e.rank, top) or top + 1)
            local rank = e.rank or top
            rankCaption:SetText(e.rank and ("Rank " .. e.rank .. " of " .. top) or ("Rank: Max (currently " .. top .. ")"))
            local text = Macros.Cost(spell.ids[rank])
            cost:SetText(text and ("Cost: " .. text) or "")
        elseif not Macros.hasRanks then
            rankCaption:SetText("")
        else
            rankCaption:SetText(spell and "This spell has no ranks." or "Rank: " .. (e.rank or "Max"))
        end
        checks.instanceMax:SetShown(Macros.hasRanks)
        SetEnabled("instanceMax", top ~= nil or e.rank ~= nil)
        checks.instanceMax:SetChecked(e.instanceMax)
        UIDropDownMenu_SetText(kindDD, KindLabel(e.kind))

        local kind, ground = e.kind or "none", e.cursor
        local targeted = kind ~= "none" and not ground
        SetEnabled("mouseover", targeted)
        SetEnabled("focus", targeted)
        SetEnabled("targettarget", targeted and kind ~= "both")
        SetEnabled("pet", kind == "help" and not ground)
        SetEnabled("self", kind == "help" and not ground)
        SetEnabled("dead", (kind == "help" or kind == "both") and not ground)
        checks.cancelform:SetShown((GetNumShapeshiftForms and GetNumShapeshiftForms() or 0) > 0 or e.cancelform)
        for key, b in pairs(checks) do
            if key ~= "instanceMax" then b:SetChecked(e[key]) end
        end
        preview:SetText(Macros.Build(e, Macros.EffectiveRank(e))
            .. (Macros.InGroupInstance() and e.instanceMax and e.rank and "\n|cffaaaaaa(max rank while in a group instance)|r" or ""))
        loading = false
    end

    local function Row(index, e)
        local row = rows[index]
        if not row then
            row = CreateFrame("Button", nil, list)
            row:SetSize(190, 24)
            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints()
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(20, 20)
            row.icon:SetPoint("LEFT", 2, 0)
            row.text = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
            row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.text:SetPoint("RIGHT", -4, 0)
            row.text:SetJustifyH("LEFT")
            row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
            row:GetHighlightTexture():SetVertexColor(.35, .9, .76, .17)
            row:SetScript("OnClick", function(self)
                selected = self.entry
                Status("")
                Refresh()
            end)
            rows[index] = row
        end
        row.entry = e
        row:SetPoint("TOPLEFT", 0, -(index - 1) * 26)
        local spell = book[e.name]
        row.icon:SetTexture(Macros.Icon(spell and spell.id))
        local rank = e.rank and (" |cffaaaaaaR" .. e.rank .. "|r") or ""
        row.text:SetText(e.name .. rank)
        if spell then row.text:SetTextColor(1, 1, 1) else row.text:SetTextColor(1, .4, .4) end
        if selected == e then row.bg:SetColorTexture(.35, .9, .76, .25) else row.bg:SetColorTexture(.11, .16, .19, 1) end
        row:Show()
    end

    Refresh = function()
        book = Macros.Spellbook()
        local spells = Macros.Spells()
        local found = false
        for _, row in ipairs(rows) do row:Hide() end
        for i, e in ipairs(spells) do
            if e == selected then found = true end
            Row(i, e)
        end
        if not found then selected = spells[1] end
        if selected and not found then Refresh() return end
        empty:SetShown(#spells == 0)
        list:SetHeight(math.max(1, #spells * 26))
        ShowEditor(selected)
    end

    Macros.onChanged = function() if panel:IsVisible() and not loading then Refresh() end end
    panel:HookScript("OnShow", Refresh)
    panel:HookScript("OnHide", function() CloseDropDownMenus() end)
    Refresh()
end
