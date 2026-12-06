-- Mail Rules page: which items go to which character. The mailbox and bank buttons live in MailRules.lua.
local addon = _G.LunaUITweaks
addon.ConfigSetup = addon.ConfigSetup or {}

-- Item classes offered in the "item type" menu (Enum.ItemClass numbers).
local CLASSES = { 7, 0, 3, 9, 15, 8, 2, 4 }

function addon.ConfigSetup.MailRules(panel)
    local Rules = addon.MailRules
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
    local Refresh

    Label(panel, "Mail Rules", 16, -16, 500, "LunaFontNormalHuge")
    Label(panel, "Choose which items go to which of your characters. At a mailbox a button sends everything in your bags "
        .. "that matches a rule; at the bank another button takes matching items out of the bank first. Nothing is sent "
        .. "unless you click. The most specific rule wins: a single item beats a name, a name beats an item type. "
        .. "Soulbound items, Luna Bags favorites and vendor items are never sent.", 20, -46, 620)

    -- Mail expiry alert: saved each time the mailbox opens, announced after login.
    local alertCheck = CreateFrame("CheckButton", nil, panel, "ChatConfigCheckButtonTemplate")
    alertCheck:SetPoint("TOPLEFT", 20, -112)
    alertCheck.Text:SetText("Warn me at login when any character's mail expires within")
    alertCheck:SetScript("OnClick", function(self) Rules.DB().expiryAlert = not not self:GetChecked() end)
    local daysBox = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    daysBox:SetPoint("LEFT", alertCheck.Text, "RIGHT", 12, 0)
    daysBox:SetSize(34, 20)
    daysBox:SetAutoFocus(false)
    daysBox:SetNumeric(true)
    daysBox:SetMaxLetters(2)
    local function CommitDays(self)
        local days = tonumber(self:GetText()) or 5
        Rules.DB().expiryDays = math.min(29, math.max(1, days))
        self:SetText(tostring(Rules.DB().expiryDays))
        self:ClearFocus()
    end
    daysBox:SetScript("OnEnterPressed", CommitDays)
    daysBox:SetScript("OnEditFocusLost", CommitDays)
    local daysLabel = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    daysLabel:SetPoint("LEFT", daysBox, "RIGHT", 6, 0)
    daysLabel:SetText("days")

    local enable = CreateFrame("CheckButton", nil, panel, "ChatConfigCheckButtonTemplate")
    enable:SetPoint("TOPLEFT", 20, -140)
    enable.Text:SetText("Enable Mail Rules")
    enable:SetScript("OnClick", function(self)
        Rules.DB().enabled = not not self:GetChecked()
        Rules.Refresh()
    end)

    -- Add by item type: a menu of item classes, each with its subclasses.
    Label(panel, "Add a rule", 20, -174, 200, "LunaFontNormal")
    local typeDD = CreateFrame("Frame", "LunaMailRulesTypeMenu", panel, "UIDropDownMenuTemplate")
    typeDD:SetPoint("TOPLEFT", 4, -194)
    UIDropDownMenu_SetWidth(typeDD, 150)
    UIDropDownMenu_SetText(typeDD, "Item type...")
    local addNote = Label(panel, "", 20, -226, 350, "LunaFontHighlightSmall")
    local function AddRule(rule)
        local keys = Rules.Recipients()
        rule.recipient = keys[1] ~= Rules.Me() and keys[1] or ""
        local added, existing = Rules.AddRule(rule)
        if added then
            addNote:SetText("")
        else
            addNote:SetText("|cffff8844Already have a rule for " .. Rules.Describe(existing) .. ".|r")
        end
        Refresh()
    end
    UIDropDownMenu_Initialize(typeDD, function(_, level, classID)
        level = level or 1
        if level == 1 then
            for _, id in ipairs(CLASSES) do
                local name = Rules.ClassName(id)
                if name then
                    local info = UIDropDownMenu_CreateInfo()
                    info.text, info.menuList, info.hasArrow, info.notCheckable = name, id, true, true
                    UIDropDownMenu_AddButton(info, 1)
                end
            end
        else
            local info = UIDropDownMenu_CreateInfo()
            info.text, info.notCheckable = "All " .. (Rules.ClassName(classID) or "?"), true
            info.func = function() CloseDropDownMenus() AddRule({ kind = "class", classID = classID }) end
            UIDropDownMenu_AddButton(info, 2)
            for sub = 0, 20 do
                local name = Rules.SubClassName(classID, sub)
                if name then
                    local item = UIDropDownMenu_CreateInfo()
                    item.text, item.notCheckable = name, true
                    item.func = function() CloseDropDownMenus() AddRule({ kind = "class", classID = classID, subID = sub }) end
                    UIDropDownMenu_AddButton(item, 2)
                end
            end
        end
    end)

    -- Add one specific item: drop it on the slot (or click the slot while holding it).
    local slot = Button(panel, "Drop an item here", 200, -196, 160, function(self)
        local kind, itemID = GetCursorInfo()
        if kind == "item" and itemID then
            ClearCursor()
            local name = (C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)) or ("Item " .. itemID)
            AddRule({ kind = "item", itemID = itemID, name = name })
        end
    end)
    slot:SetScript("OnReceiveDrag", slot:GetScript("OnClick"))

    -- Add by name text.
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetPoint("TOPLEFT", 386, -198)
    box:SetSize(130, 20)
    box:SetAutoFocus(false)
    local function AddName()
        local text = strtrim(box:GetText())
        if text ~= "" then
            box:SetText("")
            box:ClearFocus()
            AddRule({ kind = "name", text = text })
        end
    end
    box:SetScript("OnEnterPressed", AddName)
    box:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    Button(panel, "Add name", 526, -196, 80, AddName)
    Label(panel, "Name rules match any item whose name contains the text, e.g. \"cloth\".", 386, -224, 240, "LunaFontDisableSmall")

    -- Recipient menu shared by every row.
    local menu = CreateFrame("Frame", "LunaMailRulesRecipientMenu", panel, "UIDropDownMenuTemplate")
    local owner
    UIDropDownMenu_Initialize(menu, function()
        local rule = owner
        if not rule then return end
        local keys = Rules.Recipients()
        if rule.recipient ~= "" then
            local present = false
            for _, key in ipairs(keys) do if key == rule.recipient then present = true end end
            if not present then table.insert(keys, 1, rule.recipient) end
        end
        for _, key in ipairs(keys) do
            local info = UIDropDownMenu_CreateInfo()
            info.text, info.checked = key == Rules.Me() and (Rules.ShortName(key) .. " (keep on this character)") or Rules.ShortName(key), rule.recipient == key
            info.func = function() rule.recipient = key Refresh() end
            UIDropDownMenu_AddButton(info)
        end
    end, "MENU")

    -- Rule list.
    Label(panel, "Rules", 20, -256, 200, "LunaFontNormal")
    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 20, -278)
    scroll:SetPoint("BOTTOMRIGHT", -34, 190)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(600, 1)
    scroll:SetScrollChild(list)
    local empty = Label(list, "No rules yet. Add one above.", 4, -4, 400)
    local rows = {}
    local function Row(i)
        local row = rows[i]
        if row then return row end
        row = CreateFrame("Frame", nil, list)
        row:SetSize(600, 26)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * 28)
        row.on = CreateFrame("CheckButton", nil, row, "ChatConfigCheckButtonTemplate")
        row.on:SetPoint("LEFT", 0, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
        row.text:SetPoint("LEFT", 30, 0)
        row.text:SetWidth(210)
        row.text:SetJustifyH("LEFT")
        row.who = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.who:SetSize(190, 22)
        row.who:SetPoint("LEFT", 246, 0)
        row.keepLabel = row:CreateFontString(nil, "OVERLAY", "LunaFontDisableSmall")
        row.keepLabel:SetPoint("LEFT", 446, 0)
        row.keepLabel:SetText("Keep")
        row.keep = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
        row.keep:SetSize(40, 20)
        row.keep:SetPoint("LEFT", 480, 0)
        row.keep:SetAutoFocus(false)
        row.keep:SetNumeric(true)
        row.keep:SetMaxLetters(5)
        row.del = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.del:SetSize(26, 22)
        row.del:SetPoint("LEFT", 534, 0)
        row.del:SetText("X")
        rows[i] = row
        return row
    end

    local preview = Label(panel, "", 24, 0, 590)
    preview:ClearAllPoints()
    preview:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 4, -34)
    preview:SetPoint("RIGHT", panel, "RIGHT", -30, 0)
    preview:SetHeight(140)
    preview:SetJustifyV("TOP")
    local previewTitle = Label(panel, "What your bags would send right now", 20, 0, 400, "LunaFontNormal")
    previewTitle:ClearAllPoints()
    previewTitle:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 0, -10)

    Refresh = function()
        local db = Rules.DB()
        if not db then return end
        enable:SetChecked(db.enabled ~= false)
        alertCheck:SetChecked(db.expiryAlert ~= false)
        daysBox:SetText(tostring(db.expiryDays or 5))
        local ordered = Rules.SortedRules()
        for i, rule in ipairs(ordered) do
            local row = Row(i)
            row.on:SetChecked(rule.on ~= false)
            row.on:SetScript("OnClick", function(self) rule.on = not not self:GetChecked() Refresh() end)
            row.text:SetText(Rules.Describe(rule))
            local missing = type(rule.recipient) ~= "string" or rule.recipient == ""
            row.who:SetText(missing and "|cffff5555Choose a character|r" or Rules.ShortName(rule.recipient))
            row.who:SetScript("OnClick", function(self)
                owner = rule
                ToggleDropDownMenu(1, nil, menu, self, 0, 0)
            end)
            row.keep:SetText(tostring(rule.keep or 0))
            local function Commit(self)
                rule.keep = tonumber(self:GetText()) or 0
                self:SetText(tostring(rule.keep))
                self:ClearFocus()
                Rules.Refresh()
            end
            row.keep:SetScript("OnEnterPressed", Commit)
            row.keep:SetScript("OnEditFocusLost", Commit)
            row.del:SetScript("OnClick", function() Rules.RemoveRule(rule.id) Refresh() end)
            row:Show()
        end
        for i = #ordered + 1, #rows do rows[i]:Hide() end
        list:SetHeight(math.max(1, #db.rules * 28))
        empty:SetShown(#db.rules == 0)
        local lines = {}
        for _, line in ipairs(Rules.Lines(Rules.Collect(Rules.BagIDs(), true))) do
            lines[#lines + 1] = line.header and ("|cff59e6c2" .. line.text .. "|r") or line.text
        end
        preview:SetText(#lines > 0 and table.concat(lines, "\n") or "|cff999999Nothing in your bags matches a rule.|r")
        Rules.Refresh()
    end

    local keepNote = Label(panel, "Keep holds back that many of an item in this character's bags (whole stacks only).", 190, -146, 440, "LunaFontDisableSmall")
    panel:HookScript("OnShow", Refresh)
    Refresh()
end
