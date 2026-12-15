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
    local pickTarget -- set while the spell menu is choosing a rule's spell; nil = adding a single-spell macro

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

    local status = Label(panel, "", 366, -98, 290)
    local ShowCombo -- defined with the multi-spell editor below
    local function Status(message, ok)
        status:SetText(message or "")
        status:SetTextColor(ok and .4 or 1, ok and 1 or .35, .4)
    end

    -- Rank preset (Forever): the slider below then sets each spell's rank for that preset.
    if Macros.hasRanks then
        Label(panel, "Rank preset", 330, -22, 80)
        local presetDD = CreateFrame("Frame", "LunaSpellMacrosPresetMenu", panel, "UIDropDownMenuTemplate")
        presetDD:SetPoint("TOPLEFT", 395, -14)
        UIDropDownMenu_SetWidth(presetDD, 110)
        local function Pick(name)
            local ok, message = Macros.SetPreset(name)
            if Refresh then Refresh() end
            Status(message, ok)
        end
        UIDropDownMenu_Initialize(presetDD, function()
            local current = Macros.ActivePreset()
            for _, name in ipairs({ "none", "solo", "group", "raid" }) do
                local item = UIDropDownMenu_CreateInfo()
                item.text = name:sub(1, 1):upper() .. name:sub(2)
                item.checked = (current or "none") == name
                item.func = function() Pick(name ~= "none" and name or nil) end
                UIDropDownMenu_AddButton(item)
            end
        end)
        panel:HookScript("OnShow", function()
            local current = Macros.ActivePreset() or "none"
            UIDropDownMenu_SetText(presetDD, current:sub(1, 1):upper() .. current:sub(2))
        end)
        Macros.onPresetChanged = function()
            local current = Macros.ActivePreset() or "none"
            UIDropDownMenu_SetText(presetDD, current:sub(1, 1):upper() .. current:sub(2))
        end
        Macros.onPresetChanged()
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
                info.checked = not pickTarget and added[name]
                info.disabled = not pickTarget and added[name]
                info.func = function()
                    CloseDropDownMenus()
                    if pickTarget then return pickTarget(name) end
                    local e, message = Macros.Add(name)
                    if e then selected = e end
                    Refresh()
                    Status(message or (e and ("Added " .. e.macro .. ".")), not message)
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end
    end, "MENU")
    Button(panel, "Add spell", 20, -94, 105, function(self)
        pickTarget = nil
        book = Macros.Spellbook()
        ToggleDropDownMenu(1, nil, menu, self, 0, 0)
    end)
    Button(panel, "New macro", 132, -94, 105, function()
        local e, message = Macros.AddCombo("New macro")
        if e then selected = e end
        Refresh()
        Status(message or "Pick a spell for each rule.", not message)
    end)
    Button(panel, "New sequence", 244, -94, 115, function()
        local e, message = Macros.AddSequence("New sequence")
        if e then selected = e end
        Refresh()
        Status(message or "Add the steps in order.", not message)
    end)
    if select(2, UnitClass("player")) == "DRUID" then
        Button(panel, "Druid forms", 367, -94, 115, function()
            local e, message = Macros.AddDruidForms()
            if e then selected = e end
            Refresh()
            Status(message or "Added. Edit the rules if you like.", not message)
        end)
    end

    -- "Also use" menu shared by the three editors: tick the equipment slots whose on-use item
    -- the macro should use as well ("/use 13").
    local useMenu = CreateFrame("Frame", "LunaSpellMacrosUseMenu", panel, "UIDropDownMenuTemplate")
    local useOwner
    UIDropDownMenu_Initialize(useMenu, function()
        local e = useOwner and useOwner.entry()
        if not e then return end
        for _, slot in ipairs(Macros.UseSlots) do
            local item = UIDropDownMenu_CreateInfo()
            local worn = Macros.SlotItemName(slot[1])
            item.text = slot[2] .. (worn and (" - " .. worn) or "")
            item.isNotRadio, item.keepShownOnClick = true, true
            item.checked = e.use and e.use[slot[1]] and true or false
            item.func = function()
                e.use = type(e.use) == "table" and e.use or {}
                e.use[slot[1]] = (not e.use[slot[1]]) or nil
                if not next(e.use) then e.use = nil end
                useOwner.apply()
            end
            UIDropDownMenu_AddButton(item)
        end
        -- Racial abilities this character knows (Blood Fury, Berserking, ...).
        for _, racial in ipairs(Macros.KnownRacials(book)) do
            local item = UIDropDownMenu_CreateInfo()
            local key = "racial:" .. racial
            item.text = "Racial - " .. racial
            item.isNotRadio, item.keepShownOnClick = true, true
            item.checked = e.use and e.use[key] and true or false
            item.func = function()
                e.use = type(e.use) == "table" and e.use or {}
                e.use[key] = (not e.use[key]) or nil
                if not next(e.use) then e.use = nil end
                useOwner.apply()
            end
            UIDropDownMenu_AddButton(item)
        end
    end, "MENU")
    local function UseButton(parent, x, y, entry, apply)
        return Button(parent, "", x, y, 200, function(self)
            useOwner = { entry = entry, apply = apply }
            ToggleDropDownMenu(1, nil, useMenu, self, 0, 0)
        end)
    end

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
    Check("locked", "Keep my edits", 0, -324 + dy)
    Check("catform", "Shift into Cat Form first", 200, -324 + dy)

    local useBtn = UseButton(editor, 0, -352 + dy, function() return selected end, function() Apply() Refresh() end)

    Label(editor, "Macro text", 0, -386 + dy, 300, "LunaFontNormal")
    local previewBg = editor:CreateTexture(nil, "BACKGROUND")
    previewBg:SetColorTexture(.045, .065, .085, 1)
    previewBg:SetPoint("TOPLEFT", 0, -402 + dy)
    previewBg:SetSize(400, 78)
    local preview = Label(editor, "", 6, -408 + dy, 388)
    preview:SetTextColor(.9, .94, .97)

    Button(editor, "Pick up", 0, -490 + dy, 100, function()
        if selected then Macros.Pickup(selected) end
    end)
    Button(editor, "Remove", 110, -490 + dy, 100, function()
        if selected then
            LunaUITweaksAPI.Style.Confirm{ key = "LunaSpellMacroRemove", title = "Remove Macro", accept = YES, cancel = NO,
                text = "Remove " .. tostring(selected.name) .. " and delete its macro?",
                data = selected, onAccept = function(e)
                    local ok, message = Macros.Remove(e)
                    if ok and selected == e then selected = nil end
                    Refresh()
                    Status(message or "Removed.", ok)
                end }
        end
    end)

    slider:SetScript("OnValueChanged", function(self, value)
        if loading or not selected then return end
        local top = self.top
        value = math.floor(value + .5)
        Macros.SetChosenRank(selected, (top and value <= top) and value or nil)
        Apply()
        Refresh()
    end)

    local function SetEnabled(key, on)
        local b = checks[key]
        b:SetEnabled(on)
        b.Text:SetTextColor(on and 1 or .48, on and 1 or .53, on and 1 or .59)
    end

    -- Multi-spell macro editor: a short list of rules, "When <situation> cast <spell>"; the first rule
    -- that fits is cast and the last row ("Otherwise") is the fallback.
    local MAX_RULES = 6
    local combo = CreateFrame("Frame", nil, panel)
    combo:SetPoint("TOPLEFT", 250, -128)
    combo:SetPoint("BOTTOMRIGHT", -36, 20)
    combo:Hide()
    local comboSel
    Label(combo, "Macro name", 0, 0, 120, "LunaFontNormal")
    local nameBox = CreateFrame("EditBox", nil, combo, "InputBoxTemplate")
    nameBox:SetPoint("TOPLEFT", 6, -22)
    nameBox:SetSize(200, 24)
    nameBox:SetAutoFocus(false)
    nameBox:SetMaxLetters(14)
    local comboInfo = Label(combo, "", 220, -27, 200)
    local function ApplyCombo()
        if not comboSel then return end
        local ok, message = Macros.Update(comboSel)
        Status(message or "Macro updated.", ok)
    end
    nameBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if comboSel and self:GetText() ~= comboSel.name then
            local ok, message = Macros.Rename(comboSel, self:GetText())
            Status(message or "Renamed.", ok)
            Refresh()
        end
    end)
    nameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus(); if comboSel then self:SetText(comboSel.name) end end)
    Label(combo, "The first rule that fits is cast. Harmful and helpful spells try your mouseover first, then your target.", 0, -56, 420)

    local ruleRows = {}
    local function RuleRow(i)
        local row = ruleRows[i]
        if row then return row end
        row = CreateFrame("Frame", nil, combo)
        row:SetSize(420, 30)
        row:SetPoint("TOPLEFT", 0, -96 - (i - 1) * 34)
        row.when = CreateFrame("Frame", nil, row, "UIDropDownMenuTemplate")
        row.when:SetPoint("TOPLEFT", -16, -2)
        UIDropDownMenu_SetWidth(row.when, 150)
        UIDropDownMenu_Initialize(row.when, function()
            for _, choice in ipairs(Macros.WhenChoices()) do
                local item = UIDropDownMenu_CreateInfo()
                item.text = choice.label
                item.checked = row.rule and row.rule.when == choice.value
                item.func = function()
                    if not row.rule then return end
                    row.rule.when = choice.value
                    UIDropDownMenu_SetText(row.when, choice.label)
                    ApplyCombo()
                    Refresh()
                end
                UIDropDownMenu_AddButton(item)
            end
        end)
        row.otherwise = Label(row, "Otherwise", 4, -8, 150)
        row.otherwise:SetTextColor(.35, .9, .76)
        row.cast = Label(row, "cast", 168, -8, 30)
        row.spell = Button(row, "", 200, -3, 130, function(self)
            pickTarget = function(name)
                if not row.rule then return end
                Macros.SetRuleSpell(row.rule, name)
                ApplyCombo()
                Refresh()
            end
            book = Macros.Spellbook()
            ToggleDropDownMenu(1, nil, menu, self, 0, 0)
        end)
        row.up = Button(row, "^", 336, -3, 24, function()
            local rules = comboSel and comboSel.rules
            if not rules or i < 2 or i >= #rules then return end
            rules[i - 1], rules[i] = rules[i], rules[i - 1]
            ApplyCombo()
            Refresh()
        end)
        row.down = Button(row, "v", 362, -3, 24, function()
            local rules = comboSel and comboSel.rules
            if not rules or i >= #rules - 1 then return end
            rules[i + 1], rules[i] = rules[i], rules[i + 1]
            ApplyCombo()
            Refresh()
        end)
        row.remove = Button(row, "X", 388, -3, 24, function()
            local rules = comboSel and comboSel.rules
            if not rules then return end
            if i == #rules then
                rules[i] = {} -- the fallback row stays; it just loses its spell
            else
                table.remove(rules, i)
            end
            ApplyCombo()
            Refresh()
        end)
        row.spell:GetFontString():SetWordWrap(false)
        ruleRows[i] = row
        return row
    end

    local addRule = Button(combo, "+ Add a rule", 0, 0, 110, function()
        local rules = comboSel and comboSel.rules
        if not rules or #rules >= MAX_RULES then return end
        table.insert(rules, #rules, { when = "nostealth" })
        ApplyCombo()
        Refresh()
    end)
    local comboUse = UseButton(combo, 120, 0, function() return comboSel end, function() ApplyCombo() Refresh() end)
    local summary = Label(combo, "", 0, 0, 420)
    summary:SetTextColor(.35, .9, .76)
    local comboPreviewBg = combo:CreateTexture(nil, "BACKGROUND")
    comboPreviewBg:SetColorTexture(.045, .065, .085, 1)
    local comboPreview = Label(combo, "", 6, 0, 388)
    comboPreview:SetTextColor(.9, .94, .97)
    local counter = Label(combo, "", 0, 0, 200)
    local pick = Button(combo, "Pick up", 0, 0, 100, function()
        if comboSel then Macros.Pickup(comboSel) end
    end)
    local remove = Button(combo, "Remove", 110, 0, 100, function()
        if not comboSel then return end
        LunaUITweaksAPI.Style.Confirm{ key = "LunaSpellMacroRemove", title = "Remove Macro", accept = YES, cancel = NO,
            text = "Remove " .. tostring(comboSel.name) .. " and delete its macro?",
            data = comboSel, onAccept = function(e)
                local ok, message = Macros.Remove(e)
                if ok and selected == e then selected = nil end
                Refresh()
                Status(message or "Removed.", ok)
            end }
    end)

    ShowCombo = function(e)
        comboSel = e
        combo:SetShown(e ~= nil)
        if not e then return end
        if not nameBox:HasFocus() then nameBox:SetText(e.name) end
        local state = Macros.Exists(e) and "|cff66ff66ready|r" or "|cffff6666missing|r"
        comboInfo:SetText(e.macro .. " - " .. state)
        local rules = e.rules or {}
        for i = 1, MAX_RULES do
            local rule = rules[i]
            local row = RuleRow(i)
            row.rule = rule
            row:SetShown(rule ~= nil)
            if rule then
                local last = i == #rules
                row.when:SetShown(not last)
                row.otherwise:SetShown(last)
                if not last then UIDropDownMenu_SetText(row.when, Macros.WhenLabel(rule.when) or "When...") end
                row.spell:SetText(rule.name or (last and "(nothing)" or "Choose spell"))
                row.up:SetEnabled(i > 1 and not last)
                row.down:SetEnabled(i < #rules - 1)
                row.remove:SetEnabled(not (last and not rule.name))
            end
        end
        local below = -96 - #rules * 34
        addRule:ClearAllPoints()
        addRule:SetPoint("TOPLEFT", combo, "TOPLEFT", 0, below)
        addRule:SetEnabled(#rules < MAX_RULES)
        comboUse:ClearAllPoints()
        comboUse:SetPoint("TOPLEFT", combo, "TOPLEFT", 120, below)
        comboUse:SetText(Macros.UseLabel(e))
        summary:ClearAllPoints()
        summary:SetPoint("TOPLEFT", combo, "TOPLEFT", 0, below - 36)
        summary:SetText(Macros.Describe(e))
        comboPreviewBg:ClearAllPoints()
        comboPreviewBg:SetPoint("TOPLEFT", combo, "TOPLEFT", 0, below - 76)
        comboPreviewBg:SetSize(400, 64)
        comboPreview:ClearAllPoints()
        comboPreview:SetPoint("TOPLEFT", combo, "TOPLEFT", 6, below - 82)
        local body = Macros.Build(e)
        comboPreview:SetText(body)
        counter:ClearAllPoints()
        counter:SetPoint("TOPLEFT", combo, "TOPLEFT", 0, below - 146)
        counter:SetText(string.format("%d / 255 characters", #body))
        counter:SetTextColor(#body > 255 and 1 or .7, #body > 255 and .3 or .7, #body > 255 and .3 or .7)
        pick:ClearAllPoints()
        pick:SetPoint("TOPLEFT", combo, "TOPLEFT", 0, below - 168)
        remove:ClearAllPoints()
        remove:SetPoint("TOPLEFT", combo, "TOPLEFT", 110, below - 168)
    end

    -- Sequence editor: an ordered list of spells and items, cast one per press (/castsequence).
    local MAX_STEPS = Macros.MaxSteps
    -- Scrolls: a full list of steps is taller than the page.
    local seqScroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    seqScroll:SetPoint("TOPLEFT", 250, -128)
    seqScroll:SetPoint("BOTTOMRIGHT", -24, 20)
    seqScroll:Hide()
    local seqF = CreateFrame("Frame", nil, seqScroll)
    seqF:SetSize(406, 500)
    seqScroll:SetScrollChild(seqF)
    local seqSel
    Label(seqF, "Macro name", 0, 0, 120, "LunaFontNormal")
    local seqName = CreateFrame("EditBox", nil, seqF, "InputBoxTemplate")
    seqName:SetPoint("TOPLEFT", 6, -22)
    seqName:SetSize(200, 24)
    seqName:SetAutoFocus(false)
    seqName:SetMaxLetters(14)
    local seqInfo = Label(seqF, "", 220, -27, 200)
    local function ApplySeq()
        if not seqSel then return end
        local ok, message = Macros.Update(seqSel)
        Status(message or "Macro updated.", ok)
    end
    seqName:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if seqSel and self:GetText() ~= seqSel.name then
            local ok, message = Macros.Rename(seqSel, self:GetText())
            Status(message or "Renamed.", ok)
            Refresh()
        end
    end)
    seqName:SetScript("OnEscapePressed", function(self) self:ClearFocus(); if seqSel then self:SetText(seqSel.name) end end)
    Label(seqF, "Each press does the next step, in order. Items are used by name.", 0, -56, 420)

    Label(seqF, "Start over on", 0, -92, 76)
    local resetDD = CreateFrame("Frame", nil, seqF, "UIDropDownMenuTemplate")
    resetDD:SetPoint("TOPLEFT", 62, -82)
    UIDropDownMenu_SetWidth(resetDD, 180)
    UIDropDownMenu_Initialize(resetDD, function()
        for _, reset in ipairs(Macros.Resets) do
            local item = UIDropDownMenu_CreateInfo()
            item.text = reset.label
            item.checked = seqSel and (seqSel.reset or "combat") == reset.value
            item.func = function()
                if not seqSel then return end
                seqSel.reset = reset.value
                UIDropDownMenu_SetText(resetDD, reset.label)
                ApplySeq()
                Refresh()
            end
            UIDropDownMenu_AddButton(item)
        end
    end)
    -- Optional timer on top of the dropdown: empty = off.
    Label(seqF, "or after", 296, -92, 50)
    local resetSecs = CreateFrame("EditBox", nil, seqF, "InputBoxTemplate")
    resetSecs:SetPoint("TOPLEFT", 352, -86)
    resetSecs:SetSize(30, 24)
    resetSecs:SetAutoFocus(false)
    resetSecs:SetNumeric(true)
    resetSecs:SetMaxLetters(3)
    Label(seqF, "sec", 388, -92, 24)
    resetSecs:SetScript("OnEditFocusGained", function(self) self.owner = seqSel end)
    resetSecs:SetScript("OnEditFocusLost", function(self)
        local e = self.owner
        if not e then return end
        local seconds = tonumber(self:GetText())
        if seconds == 0 then seconds = nil end
        if seconds == e.resetSeconds then return end
        e.resetSeconds = seconds
        local ok, message = Macros.Update(e)
        Status(message or "Macro updated.", ok)
        Refresh()
    end)
    resetSecs:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    resetSecs:SetScript("OnEscapePressed", function(self)
        self:SetText(self.owner and self.owner.resetSeconds or "")
        self:ClearFocus()
    end)
    local bagsCheck = CreateFrame("CheckButton", nil, seqF, "ChatConfigCheckButtonTemplate")
    bagsCheck:SetPoint("TOPLEFT", 0, -112)
    bagsCheck.Text:SetText("Leave out items that aren't in my bags (updates out of combat)")
    bagsCheck:SetScript("OnClick", function(self)
        if not seqSel then return end
        seqSel.bagsOnly = self:GetChecked() and true or nil
        ApplySeq()
        Refresh()
    end)

    local stepRows = {}
    local function StepRow(i)
        local row = stepRows[i]
        if row then return row end
        row = CreateFrame("Frame", nil, seqF)
        row:SetSize(420, 26)
        row:SetPoint("TOPLEFT", 0, -146 - (i - 1) * 26)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("TOPLEFT", 2, -3)
        row.text = Label(row, "", 30, -7, 250)
        row.up = Button(row, "^", 292, -1, 24, function()
            local steps = seqSel and seqSel.steps
            if not steps or i < 2 then return end
            steps[i - 1], steps[i] = steps[i], steps[i - 1]
            ApplySeq()
            Refresh()
        end)
        row.down = Button(row, "v", 318, -1, 24, function()
            local steps = seqSel and seqSel.steps
            if not steps or i >= #steps then return end
            steps[i + 1], steps[i] = steps[i], steps[i + 1]
            ApplySeq()
            Refresh()
        end)
        row.remove = Button(row, "X", 344, -1, 24, function()
            local steps = seqSel and seqSel.steps
            if not steps then return end
            table.remove(steps, i)
            ApplySeq()
            Refresh()
        end)
        row.text:SetWordWrap(false)
        stepRows[i] = row
        return row
    end

    local addSpell = Button(seqF, "Add spell", 0, 0, 100, function(self)
        pickTarget = function(spell)
            if not seqSel then return end
            local ok, message = Macros.AddStep(seqSel, spell, false)
            if not ok then Status(message) return end
            ApplySeq()
            Refresh()
        end
        book = Macros.Spellbook()
        ToggleDropDownMenu(1, nil, menu, self, 0, 0)
    end)
    local addGems = Button(seqF, "Add mana gems", 110, 0, 120, function()
        if not seqSel then return end
        local count = Macros.AddManaGems(seqSel)
        Status(count > 0 and ("Added " .. count .. " mana gems, best first.") or "The mana gems are already in the list.", count > 0)
        ApplySeq()
        Refresh()
    end)
    local itemLabel = Label(seqF, "Add item", 0, 0, 60)
    local itemBox = CreateFrame("EditBox", nil, seqF, "InputBoxTemplate")
    itemBox:SetSize(200, 24)
    itemBox:SetAutoFocus(false)
    itemBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if not seqSel or strtrim(self:GetText()) == "" then return end
        local ok, message = Macros.AddStep(seqSel, self:GetText(), true)
        Status(message or "Added.", ok)
        if ok then self:SetText("") ApplySeq() Refresh() end
    end)
    itemBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local itemHint = Label(seqF, "Type the item's name and press Enter.", 0, 0, 128)
    local seqUse = UseButton(seqF, 0, 0, function() return seqSel end, function() ApplySeq() Refresh() end)
    local seqPreviewBg = seqF:CreateTexture(nil, "BACKGROUND")
    seqPreviewBg:SetColorTexture(.045, .065, .085, 1)
    local seqPreview = Label(seqF, "", 6, 0, 388)
    seqPreview:SetTextColor(.9, .94, .97)
    local seqCounter = Label(seqF, "", 0, 0, 200)
    local seqPick = Button(seqF, "Pick up", 0, 0, 100, function()
        if seqSel then Macros.Pickup(seqSel) end
    end)
    local seqRemove = Button(seqF, "Remove", 110, 0, 100, function()
        if not seqSel then return end
        LunaUITweaksAPI.Style.Confirm{ key = "LunaSpellMacroRemove", title = "Remove Macro", accept = YES, cancel = NO,
            text = "Remove " .. tostring(seqSel.name) .. " and delete its macro?",
            data = seqSel, onAccept = function(e)
                local ok, message = Macros.Remove(e)
                if ok and selected == e then selected = nil end
                Refresh()
                Status(message or "Removed.", ok)
            end }
    end)

    local function ShowSequence(e)
        -- Switching macro while typing: save the seconds to the one they were typed for.
        if resetSecs:HasFocus() and resetSecs.owner ~= e then resetSecs:ClearFocus() end
        if e ~= seqSel then seqScroll:SetVerticalScroll(0) end
        seqSel = e
        seqScroll:SetShown(e ~= nil)
        if not e then return end
        if not seqName:HasFocus() then seqName:SetText(e.name) end
        local state = Macros.Exists(e) and "|cff66ff66ready|r" or "|cffff6666missing|r"
        seqInfo:SetText(e.macro .. " - " .. state)
        local resetLabel = "Combat ends"
        for _, reset in ipairs(Macros.Resets) do if reset.value == (e.reset or "combat") then resetLabel = reset.label end end
        UIDropDownMenu_SetText(resetDD, resetLabel)
        if not resetSecs:HasFocus() then resetSecs:SetText(e.resetSeconds and tostring(e.resetSeconds) or "") end
        bagsCheck:SetChecked(e.bagsOnly)
        local steps = e.steps or {}
        local stepBook = book -- the spellbook Refresh already scanned
        for i = 1, MAX_STEPS do
            local step = steps[i]
            local row = StepRow(i)
            row:SetShown(step ~= nil)
            if step then
                row.icon:SetTexture(Macros.StepIcon(step, stepBook))
                local text = i .. ". " .. step.name
                if step.item then
                    local count = Macros.ItemCount(step.name)
                    text = text .. (count > 0 and (" |cffaaaaaa(" .. count .. ")|r")
                        or (e.bagsOnly and " |cffff6666(none, left out)|r" or " |cffff6666(none)|r"))
                end
                row.text:SetText(text)
                row.up:SetEnabled(i > 1)
                row.down:SetEnabled(i < #steps)
            end
        end
        local below = -146 - #steps * 26 - 6
        local function Put(region, x, y)
            region:ClearAllPoints()
            region:SetPoint("TOPLEFT", seqF, "TOPLEFT", x, below + y)
        end
        Put(addSpell, 0, 0)
        Put(addGems, 110, 0)
        addSpell:SetEnabled(#steps < MAX_STEPS)
        addGems:SetEnabled(#steps < MAX_STEPS)
        addGems:SetShown(Macros.hasRanks) -- conjured mana gems no longer exist on Retail
        Put(itemLabel, 0, -34)
        Put(itemBox, 62, -28)
        itemBox:SetEnabled(#steps < MAX_STEPS)
        Put(itemHint, 276, -34)
        Put(seqUse, 0, -62)
        seqUse:SetText(Macros.UseLabel(e))
        Put(seqPreviewBg, 0, -94)
        seqPreviewBg:SetSize(400, 56)
        Put(seqPreview, 6, -100)
        local body = Macros.Build(e)
        seqPreview:SetText(body)
        Put(seqCounter, 0, -156)
        seqCounter:SetText(string.format("%d / 255 characters", #body))
        seqCounter:SetTextColor(#body > 255 and 1 or .7, #body > 255 and .3 or .7, #body > 255 and .3 or .7)
        Put(seqPick, 0, -176)
        Put(seqRemove, 110, -176)
        seqF:SetHeight(210 - below)
    end

    local function ShowEditor(e)
        local plain = e ~= nil and not e.combo and not e.sequence
        editor:SetShown(plain)
        ShowCombo(e and e.combo and e or nil)
        ShowSequence(e and e.sequence and e or nil)
        if not plain then return end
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
            local chosen, preset = Macros.ChosenRank(e), Macros.ActivePreset()
            slider:SetValue(chosen and math.min(chosen, top) or top + 1)
            local rank = chosen or top
            rankCaption:SetText((chosen and ("Rank " .. chosen .. " of " .. top) or ("Rank: Max (currently " .. top .. ")"))
                .. (preset and ("  |cff59e6c2[" .. preset .. "]|r") or ""))
            local text = Macros.Cost(spell.ids[rank])
            cost:SetText(text and ("Cost: " .. text) or "")
        elseif not Macros.hasRanks then
            rankCaption:SetText("")
        else
            rankCaption:SetText(spell and "This spell has no ranks." or "Rank: " .. (Macros.ChosenRank(e) or "Max"))
        end
        checks.instanceMax:SetShown(Macros.hasRanks)
        SetEnabled("instanceMax", top ~= nil or Macros.ChosenRank(e) ~= nil)
        checks.instanceMax:SetChecked(e.instanceMax)
        UIDropDownMenu_SetText(kindDD, KindLabel(e.kind))
        useBtn:SetText(Macros.UseLabel(e))

        local kind, ground = e.kind or "none", e.cursor
        local targeted = kind ~= "none" and not ground
        SetEnabled("mouseover", targeted)
        SetEnabled("focus", targeted)
        SetEnabled("targettarget", targeted and kind ~= "both")
        SetEnabled("pet", kind == "help" and not ground)
        SetEnabled("self", kind == "help" and not ground)
        SetEnabled("dead", (kind == "help" or kind == "both") and not ground)
        checks.catform:SetShown(Macros.CatForm() ~= nil or e.catform)
        checks.cancelform:SetShown((GetNumShapeshiftForms and GetNumShapeshiftForms() or 0) > 0 or e.cancelform)
        for key, b in pairs(checks) do
            if key ~= "instanceMax" then b:SetChecked(e[key]) end
        end
        preview:SetText(Macros.Build(e, Macros.EffectiveRank(e))
            .. (Macros.InGroupInstance() and e.instanceMax and Macros.ChosenRank(e) and "\n|cffaaaaaa(max rank while in a group instance)|r" or ""))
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
        if e.sequence then
            row.icon:SetTexture(Macros.StepIcon(e.steps and e.steps[1], book))
            row.text:SetText(e.name .. " |cffaaaaaa(" .. #(e.steps or {}) .. ")|r")
            row.text:SetTextColor(1, 1, 1)
        elseif e.combo then
            local first = e.rules and e.rules[1] and e.rules[1].name and book[e.rules[1].name]
            row.icon:SetTexture(Macros.Icon(first and first.id))
            row.text:SetText(e.name .. " |cffaaaaaa(" .. #(e.rules or {}) .. ")|r")
            row.text:SetTextColor(1, 1, 1)
        else
            row.icon:SetTexture(Macros.Icon(spell and spell.id))
            local chosen = Macros.ChosenRank(e)
            local rank = chosen and (" |cffaaaaaaR" .. chosen .. "|r") or ""
            row.text:SetText(e.name .. rank)
            if spell then row.text:SetTextColor(1, 1, 1) else row.text:SetTextColor(1, .4, .4) end
        end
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
