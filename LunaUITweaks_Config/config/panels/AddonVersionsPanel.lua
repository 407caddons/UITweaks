local addonName, addonTable = "LunaUITweaks", _G["LunaUITweaks"]

addonTable.ConfigSetup = addonTable.ConfigSetup or {}

local Helpers = addonTable.ConfigHelpers
local exportFrame, importFrame

function addonTable.ConfigSetup.AddonVersions(panel, tab, configWindow)
    local title = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Addon Versions")

    local description = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
    description:SetPoint("TOPLEFT", 20, -50)
    description:SetWidth(620)
    description:SetJustifyH("LEFT")
    description:SetText(
        "Shows which party/raid members have LunaUITweaks installed, their version, keystone, and level. Data is exchanged automatically when joining a group.")

    -- Hide from the world checkbox
    local hideFromWorldCheckbox = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
    hideFromWorldCheckbox:SetPoint("TOPLEFT", 20, -90)
    hideFromWorldCheckbox.Text:SetText("Hide from the world")
    hideFromWorldCheckbox.Text:SetFontObject("LunaFontHighlight")
    hideFromWorldCheckbox:SetChecked(UIThingsDB.addonComm.hideFromWorld)
    hideFromWorldCheckbox:SetScript("OnClick", function(self)
        UIThingsDB.addonComm.hideFromWorld = self:GetChecked()
        -- Notify user
        if UIThingsDB.addonComm.hideFromWorld then
            print("|cFF00FF00[LunaUITweaks]|r Addon communication disabled - you are hidden from other addon users")
        else
            print("|cFF00FF00[LunaUITweaks]|r Addon communication enabled")
            -- Immediately announce presence and request data from the group
            addonTable.AddonVersions.BroadcastPresence()
        end
    end)

    local hideTooltip = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    hideTooltip:SetPoint("TOPLEFT", hideFromWorldCheckbox, "BOTTOMLEFT", 5, -2)
    hideTooltip:SetWidth(600)
    hideTooltip:SetJustifyH("LEFT")
    hideTooltip:SetTextColor(0.7, 0.7, 0.7)
    hideTooltip:SetText(
        "When enabled, addon communication with other players is disabled (including Addon Versions)")

    -- Debug mode checkbox
    local debugCheckbox = CreateFrame("CheckButton", nil, panel, "InterfaceOptionsCheckButtonTemplate")
    debugCheckbox:SetPoint("TOPLEFT", hideTooltip, "BOTTOMLEFT", -5, -8)
    debugCheckbox.Text:SetText("Debug mode")
    debugCheckbox.Text:SetFontObject("LunaFontHighlight")
    debugCheckbox:SetChecked(UIThingsDB.addonComm.debugMode)
    debugCheckbox:SetScript("OnClick", function(self)
        UIThingsDB.addonComm.debugMode = self:GetChecked()
        if UIThingsDB.addonComm.debugMode then
            addonTable.Core.currentLogLevel = addonTable.Core.LogLevel.DEBUG
            addonTable.Core.Log("Core", "Debug mode enabled", addonTable.Core.LogLevel.INFO)
        else
            addonTable.Core.currentLogLevel = addonTable.Core.LogLevel.INFO
            addonTable.Core.Log("Core", "Debug mode disabled", addonTable.Core.LogLevel.INFO)
        end
    end)

    local debugTooltip = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    debugTooltip:SetPoint("TOPLEFT", debugCheckbox, "BOTTOMLEFT", 5, -2)
    debugTooltip:SetWidth(600)
    debugTooltip:SetJustifyH("LEFT")
    debugTooltip:SetTextColor(0.7, 0.7, 0.7)
    debugTooltip:SetText("Shows detailed debug messages in chat for addon communication and module activity")

    -- ============================================================
    -- Settings Serialization (Import / Export)
    -- ============================================================

    local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    -- Full settings include large saved lists and caches. Use the same bound
    -- on both sides so we never generate an export our importer rejects.
    local MAX_SETTINGS_BYTES = 4 * 1024 * 1024
    local MAX_ENCODED_BYTES = 4 * math.ceil(MAX_SETTINGS_BYTES / 3)
    local SIZE_ERROR = "Settings exceed the 4 MiB limit. Export settings and talent builds separately."

    local function Base64Encode(data)
        local out = {}
        local len = #data
        for i = 1, len, 3 do
            local b1 = data:byte(i)
            local b2 = (i + 1 <= len) and data:byte(i + 1) or 0
            local b3 = (i + 2 <= len) and data:byte(i + 2) or 0
            local n = b1 * 65536 + b2 * 256 + b3
            out[#out + 1] = B64_CHARS:sub(math.floor(n / 262144) + 1, math.floor(n / 262144) + 1)
            out[#out + 1] = B64_CHARS:sub(math.floor(n / 4096) % 64 + 1, math.floor(n / 4096) % 64 + 1)
            out[#out + 1] = (i + 1 <= len) and B64_CHARS:sub(math.floor(n / 64) % 64 + 1, math.floor(n / 64) % 64 + 1) or
                "="
            out[#out + 1] = (i + 2 <= len) and B64_CHARS:sub(n % 64 + 1, n % 64 + 1) or "="
        end
        return table.concat(out)
    end

    local function Base64Decode(data)
        if #data%4~=0 or not data:match("^[A-Za-z0-9+/]*=?=?$") then return nil end
        local lookup = {}
        for i = 1, 64 do lookup[B64_CHARS:sub(i, i)] = i - 1 end
        local out = {}
        for i = 1, #data, 4 do
            local c1 = lookup[data:sub(i, i)] or 0
            local c2 = lookup[data:sub(i + 1, i + 1)] or 0
            local c3 = lookup[data:sub(i + 2, i + 2)] or 0
            local c4 = lookup[data:sub(i + 3, i + 3)] or 0
            local n = c1 * 262144 + c2 * 4096 + c3 * 64 + c4
            out[#out + 1] = string.char(math.floor(n / 65536) % 256)
            if data:sub(i + 2, i + 2) ~= "=" then
                out[#out + 1] = string.char(math.floor(n / 256) % 256)
            end
            if data:sub(i + 3, i + 3) ~= "=" then
                out[#out + 1] = string.char(n % 256)
            end
        end
        return table.concat(out)
    end

    local function SerializeValue(val, depth)
        depth = depth or 0
        if depth > 20 then return "nil" end
        local t = type(val)
        if t == "string" then
            return string.format("%q", val)
        elseif t == "number" then
            return tostring(val)
        elseif t == "boolean" then
            return val and "true" or "false"
        elseif t == "table" then
            local parts = {}
            -- Check for array portion
            local isArray = true
            local maxN = 0
            for k in pairs(val) do
                if type(k) == "number" and k == math.floor(k) and k > 0 then
                    if k > maxN then maxN = k end
                else
                    isArray = false
                end
            end
            if isArray and maxN > 0 and maxN == #val then
                for i = 1, maxN do
                    parts[#parts + 1] = SerializeValue(val[i], depth + 1)
                end
            else
                -- Sort keys for deterministic output
                local keys = {}
                for k in pairs(val) do keys[#keys + 1] = k end
                table.sort(keys, function(a, b)
                    if type(a) ~= type(b) then return type(a) < type(b) end
                    if type(a)=="boolean" then return a==false and b==true end
                    return a < b
                end)
                for _, k in ipairs(keys) do
                    local keyStr
                    if type(k) == "string" and k:match("^[%a_][%w_]*$") then
                        keyStr = k
                    else
                        keyStr = "[" .. SerializeValue(k, depth + 1) .. "]"
                    end
                    parts[#parts + 1] = keyStr .. "=" .. SerializeValue(val[k], depth + 1)
                end
            end
            return "{" .. table.concat(parts, ",") .. "}"
        else
            return "nil"
        end
    end

    local function DeserializeString(str)
        if not str or str=="" then return nil,"Empty string" end
        if #str>MAX_SETTINGS_BYTES then return nil,SIZE_ERROR end
        return addonTable.SettingsData.Parse(str)
    end

    -- Companions keep their own saved variables; UIThingsDB alone does not
    -- include their options or positions. Optional fields preserve LUIT1 imports.
    local companionSettings = {
        {key="actionBars", variable="LunaUITweaksActionBarsDB", name="Action Bars"},
        {key="bags", variable="LunaUITweaksBagsDB", name="Bags"},
        {key="unitFrames", variable="LunaUFDB", name="Unit Frames"},
        {key="objectiveTracker", variable="LunaObjectiveTrackerDB", name="Objective Tracker"},
        {key="nameplates", variable="LunaNameplatesDB", name="Nameplates"},
    }
    local function ValidateImportData(data)
        local client=addonTable.Client
        if client then
            if data.gameFlavor and data.gameFlavor~=client.flavor and not (client.isForever and data.gameFlavor=="retail") then
                return nil, "This export belongs to a different WoW version (Retail/Forever)."
            end

        end
        if data.settings ~= nil and type(data.settings) ~= "table" then return nil, "Invalid settings data" end
        if data.talentBuilds ~= nil and type(data.talentBuilds) ~= "table" then return nil, "Invalid talent build data" end
        if data.questReminders ~= nil and type(data.questReminders) ~= "table" then return nil, "Invalid quest reminder data" end
        if data.version ~= nil and type(data.version) ~= "string" and type(data.version) ~= "number" then return nil, "Invalid version" end
        if data.companions ~= nil then
            if type(data.companions) ~= "table" then return nil, "Invalid companion settings" end
            local known={}
            for _,entry in ipairs(companionSettings) do
                known[entry.key]=true
                local settings=data.companions[entry.key]
                if settings ~= nil then
                    if type(settings) ~= "table" then return nil, "Invalid "..entry.name.." settings" end
                    if type(_G[entry.variable]) ~= "table" and not (client and client.isForever) then
                        return nil, "Enable LunaUITweaks "..entry.name.." and /reload before importing this export."
                    end
                end
            end
            for key in pairs(data.companions) do
                if not known[key] and not (client and client.isForever) then return nil, "Unsupported companion settings in this export" end
            end
        end
        local checker=addonTable.SettingsData
        local valid,err=checker.Validate(data,nil,"export")
        if not valid then return nil,err end
        local settings=data.settings
        if settings and client and client.isForever and client.FilterImportedSettings then
            settings=client.FilterImportedSettings(settings)
        end
        if settings then
            local schema=addonTable.Core and addonTable.Core.DEFAULTS or UIThingsDB
            valid,err=checker.Validate(settings,schema,"settings")
            if not valid then return nil,err end
            valid,err=checker.ValidateMainSettings(settings)
            if not valid then return nil,err end
        end
        for _,entry in ipairs(companionSettings) do
            local value=data.companions and data.companions[entry.key]
            if value and type(_G[entry.variable])=="table" then
                valid,err=checker.Validate(value,_G[entry.variable],entry.name)
                if not valid then return nil,err end
                if entry.key=="actionBars" then
                    valid,err=checker.ValidateActionBars(value)
                    if not valid then return nil,err end
                end
            end
        end
        return true
    end

    -- Per-character data and logs live inside UIThingsDB but are not settings: they belong to
    -- one character (spell macros, saved action bars), or are a local record (blocked-action log,
    -- best boss kills). They are left out of exports and ignored on import.
    -- Data that belongs to this account's characters or is learned from play, not a setting: never exported
    -- and ignored on import (a path of keys from the settings root).
    local localOnly = {
        {"spellMacros", "characters"}, {"barSaver", "characters"}, {"blockedActions"}, {"dungeonProgress", "best"},
        {"widgets", "bags", "goldData"}, {"widgets", "bags", "bankSlots"}, {"widgets", "jumps", "lifetime"},
        {"widgets", "respecTalents", "characters"}, {"widgets", "respecLegacy", "characters"}, {"widgets", "professionCooldowns", "characters"},
        {"gearReview", "ignored"}, {"mplusTimer", "runHistory"}, {"combat", "reminders", "consumableUsage"},
        {"encounterBars", "flights"}, {"mailRules", "rules"}, {"mailRules", "expiry"}, {"mailRules", "expiryNew"}, {"combatNumbers", "saved"},
        -- The Session Stats widget keeps the running session (and who it belongs to) next to its settings.
        {"widgets", "sessionStats", "charKey"}, {"widgets", "sessionStats", "sessionStart"},
        {"widgets", "sessionStats", "lastSeen"}, {"widgets", "sessionStats", "goldAtLogin"},
        {"widgets", "sessionStats", "deathCount"}, {"widgets", "sessionStats", "itemsLooted"},
        {"widgets", "sessionStats", "xpAtLogin"}, {"widgets", "sessionStats", "xpEarned"},
        {"widgets", "sessionStats", "lastXP"}, {"widgets", "sessionStats", "lastXPMax"},
        {"widgets", "sessionStats", "lastLevel"},
    }
    -- The same for the companion addons' saved variables, by export key: Bags' favorite/vendor marks are
    -- per character; Action Bars keeps a diagnostic log.
    local companionLocalOnly = { bags = {{"marks"}}, actionBars = {{"log"}} }
    local function WithoutLocalData(tree, paths)
        if type(tree) ~= "table" then return tree end
        paths = paths or localOnly
        local function Copy(source)
            local copy = {}
            for key, value in pairs(source) do copy[key] = value end
            return copy
        end
        local result = Copy(tree)
        for _, path in ipairs(paths) do
            -- Copy each table on the way down so the live settings are never changed.
            local node = result
            for i = 1, #path - 1 do
                local child = node[path[i]]
                if type(child) ~= "table" then node = nil break end
                child = Copy(child)
                node[path[i]] = child
                node = child
            end
            if node then node[path[#path]] = nil end
        end
        return result
    end
    local function BuildExportString(includeSettings, includeTalentBuilds)
        local exportData = {}
        if addonTable.Client then exportData.gameFlavor=addonTable.Client.flavor end
        if includeSettings and UIThingsDB then
            exportData.settings = WithoutLocalData(UIThingsDB)
            if type(LunaUITweaks_QuestReminders)=="table" then exportData.questReminders=LunaUITweaks_QuestReminders end
            local companions={}
            for _,entry in ipairs(companionSettings) do
                if type(_G[entry.variable]) == "table" then companions[entry.key]=WithoutLocalData(_G[entry.variable], companionLocalOnly[entry.key] or {}) end
            end
            if next(companions) then exportData.companions=companions end
        end
        if includeTalentBuilds and addonTable.Client and addonTable.Client.isForever then return nil, "Talent build export is disabled in the Forever first pass." end
        if includeTalentBuilds and LunaUITweaks_TalentReminders then
            exportData.talentBuilds = LunaUITweaks_TalentReminders
        end
        exportData.version = C_AddOns.GetAddOnMetadata(addonName, "Version") or "unknown"
        exportData.exportDate = date("%Y-%m-%d %H:%M:%S")

        local valid,err=ValidateImportData(exportData)
        if not valid then return nil,err end
        local serialized = SerializeValue(exportData)
        if #serialized > MAX_SETTINGS_BYTES then return nil, SIZE_ERROR end
        return "LUIT1:" .. Base64Encode(serialized)
    end

    local function ParseImportString(importStr)
        if not importStr or importStr == "" then
            return nil, "Empty import string"
        end
        importStr = importStr:gsub("%s+", "")

        -- Check prefix
        if not importStr:match("^LUIT1:") then
            return nil, "Invalid format - not a LunaUITweaks export string"
        end

        local b64Data = importStr:sub(7)
        if #b64Data > MAX_ENCODED_BYTES then return nil, SIZE_ERROR end
        local decoded = Base64Decode(b64Data)
        if not decoded or decoded == "" then
            return nil, "Failed to decode data"
        end

        local data, err = DeserializeString(decoded)
        if not data then
            return nil, err
        end

        local valid, validationError=ValidateImportData(data)
        if not valid then return nil, validationError end
        return data
    end

    local function DeepMerge(target, source)
        for k, v in pairs(source) do
            -- Lists are snapshots, not dictionaries: replace them completely,
            -- including empty imported lists, so removed entries stay removed.
            if type(v) == "table" and (rawget(v, 1) ~= nil
                or (next(v) == nil and type(target[k]) == "table" and rawget(target[k], 1) ~= nil)) then
                target[k] = v
            elseif type(v) == "table" and type(target[k]) == "table" then
                -- Check if it's a color table (has 'r' field)
                if v.r ~= nil then
                    target[k] = v
                else
                    DeepMerge(target[k], v)
                end
            else
                target[k] = v
            end
        end
    end
    local function ImportPlan(data)
        local client=addonTable.Client
        local forever=client and client.isForever
        local plan={settings=WithoutLocalData(data.settings),companions={},questReminders=data.questReminders,talentBuilds=data.talentBuilds}
        local skipped={}
        if forever then
            if data.settings and client.FilterImportedSettings then plan.settings,skipped=client.FilterImportedSettings(plan.settings) end
            if data.talentBuilds then plan.talentBuilds=nil;skipped[#skipped+1]="Retail talent builds/reminders" end
            if data.questReminders and data.gameFlavor~="forever" then plan.questReminders=nil;skipped[#skipped+1]="Retail quest reminders" end
        end
        local known={}
        for _,entry in ipairs(companionSettings) do
            known[entry.key]=true
            local settings=data.companions and data.companions[entry.key]
            if settings then
                if type(_G[entry.variable])=="table" then plan.companions[entry.key]=WithoutLocalData(settings, companionLocalOnly[entry.key] or {})
                else skipped[#skipped+1]=entry.name.." (companion not loaded)" end
            end
        end
        for key in pairs(data.companions or {}) do
            if not known[key] then skipped[#skipped+1]="unknown companion: "..tostring(key) end
        end
        return plan,skipped
    end
    local function ApplyImportData(data)
        -- Validate every section before touching any saved variables.
        local valid, err=ValidateImportData(data)
        if not valid then return nil, err end
        local skipped
        data,skipped=ImportPlan(data)
        local count=0
        if data.settings then
            DeepMerge(UIThingsDB,data.settings)
            count=count+1
        end
        if data.companions then
            for _,entry in ipairs(companionSettings) do
                local settings=data.companions[entry.key]
                if settings then
                    DeepMerge(_G[entry.variable],settings)
                    count=count+1
                end
            end
        end
        if data.questReminders then
            LunaUITweaks_QuestReminders=data.questReminders
            count=count+1
        end
        if data.talentBuilds then
            LunaUITweaks_TalentReminders=data.talentBuilds
            count=count+1
        end
        if count==0 then return nil,"This export contains no compatible settings for this client." end
        if addonTable.Client then addonTable.Client.ApplySettings(UIThingsDB) end
        return count,nil,skipped
    end

    -- Export dialog
    local function ShowExportDialog()
        if exportFrame then
            exportFrame.editBox:SetText("")
            exportFrame:Show()
            return
        end
        local f = CreateFrame("Frame", "LunaSettingsExportFrame", UIParent, "BackdropTemplate")
        f:SetSize(500, 380)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.1, 0.1, 0.1, 0.95)
        f:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)

        local titleText = f:CreateFontString(nil, "OVERLAY", "LunaFontNormalLarge")
        titleText:SetPoint("TOP", 0, -12)
        titleText:SetText("Export Settings")

        -- Checkboxes
        local settingsCheck = CreateFrame("CheckButton", nil, f, "InterfaceOptionsCheckButtonTemplate")
        settingsCheck:SetPoint("TOPLEFT", 15, -45)
        settingsCheck.Text:SetText("Include Settings (Luna + enabled companions)")
        settingsCheck.Text:SetFontObject("LunaFontHighlight")
        settingsCheck:SetChecked(true)

        local talentCheck = CreateFrame("CheckButton", nil, f, "InterfaceOptionsCheckButtonTemplate")
        talentCheck:SetPoint("TOPLEFT", 15, -70)
        talentCheck.Text:SetText("Include Talent Builds")
        talentCheck.Text:SetFontObject("LunaFontHighlight")
        talentCheck:SetChecked(false)

        -- Generate button
        local generateBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        generateBtn:SetSize(100, 22)
        generateBtn:SetPoint("TOPLEFT", 15, -100)
        generateBtn:SetText("Generate")

        -- Scroll + EditBox
        local scrollFrame = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scrollFrame:SetPoint("TOPLEFT", 10, -130)
        scrollFrame:SetPoint("BOTTOMRIGHT", -30, 40)

        local editBox = CreateFrame("EditBox", nil, scrollFrame)
        editBox:SetMultiLine(true)
        editBox:SetAutoFocus(false)
        editBox:SetFontObject("LunaFontChat")
        editBox:SetWidth(450)
        editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        scrollFrame:SetScrollChild(editBox)
        exportFrame=f; f.editBox=editBox
        f:HookScript("OnHide",function() editBox:ClearFocus() end)

        generateBtn:SetScript("OnClick", function()
            local includeSettings = settingsCheck:GetChecked()
            local includeTalents = talentCheck:GetChecked()
            if not includeSettings and not includeTalents then
                editBox:SetText("Please select at least one option to export.")
                return
            end
            local exportStr, err = BuildExportString(includeSettings, includeTalents)
            if not exportStr then
                editBox:SetText("Error: " .. err)
                return
            end
            editBox:SetText(exportStr)
            editBox:HighlightText()
            editBox:SetFocus()
        end)

        -- Close button
        local closeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        closeBtn:SetSize(80, 22)
        closeBtn:SetPoint("BOTTOMRIGHT", -10, 10)
        closeBtn:SetText("Close")
        closeBtn:SetScript("OnClick", function()
            f:Hide()
        end)

        f:Show()
    end

    -- Import dialog
    local function ShowImportDialog()
        if importFrame then
            importFrame.editBox:SetText("")
            importFrame:Show()
            importFrame.editBox:SetFocus()
            return
        end
        local f = CreateFrame("Frame", "LunaSettingsImportFrame", UIParent, "BackdropTemplate")
        f:SetSize(500, 320)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.1, 0.1, 0.1, 0.95)
        f:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)

        local titleText = f:CreateFontString(nil, "OVERLAY", "LunaFontNormalLarge")
        titleText:SetPoint("TOP", 0, -12)
        titleText:SetText("Import Settings")

        local helpText = f:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
        helpText:SetPoint("TOPLEFT", 15, -40)
        helpText:SetWidth(470)
        helpText:SetJustifyH("LEFT")
        helpText:SetTextColor(0.7, 0.7, 0.7)
        helpText:SetText("Paste an export string below and click Import. A /reload will be performed to apply changes.")

        -- Scroll + EditBox
        local scrollFrame = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scrollFrame:SetPoint("TOPLEFT", 10, -65)
        scrollFrame:SetPoint("BOTTOMRIGHT", -30, 40)

        local editBox = CreateFrame("EditBox", nil, scrollFrame)
        editBox:SetMultiLine(true)
        editBox:SetAutoFocus(true)
        editBox:SetFontObject("LunaFontChat")
        editBox:SetWidth(450)
        editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        scrollFrame:SetScrollChild(editBox)
        importFrame=f; f.editBox=editBox
        f:HookScript("OnHide",function() editBox:ClearFocus() end)

        -- Import button
        local importBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        importBtn:SetSize(80, 22)
        importBtn:SetPoint("BOTTOMRIGHT", -100, 10)
        importBtn:SetText("Import")
        importBtn:SetScript("OnClick", function()
            local importStr = editBox:GetText()
            local data, err = ParseImportString(importStr)
            if not data then
                editBox:SetText("Error: " .. (err or "Unknown error"))
                return
            end

            local plan,skipped=ImportPlan(data)
            local what = {}
            if plan.settings then table.insert(what, "settings") end
            if data.companions then
                for _,entry in ipairs(companionSettings) do
                    if plan.companions[entry.key] then table.insert(what,entry.name.." settings") end
                end
            end
            if plan.questReminders then table.insert(what, "quest reminders") end
            if plan.talentBuilds then table.insert(what, "talent builds") end
            if #what==0 then editBox:SetText("No compatible settings in this export.");return end
            local desc = table.concat(what, " and ")
            if data.version then desc = desc .. " (from v" .. data.version .. ")" end

            if #skipped>0 then desc=desc.."\n\nSkipped: "..table.concat(skipped,", ") end
            LunaUITweaksAPI.Style.Confirm{ key = "LunaImportConfirm", title = "Import Settings", accept = "Import & Reload",
                text = "Import " .. desc .. "?\n\nThis will overwrite your current settings and /reload the UI.",
                data = { data = data, frame = f }, onAccept = function(popupData)
                    local count, err=ApplyImportData(popupData.data)
                    if not count then
                        print("|cffff0000LunaUITweaks import:|r "..err)
                        return
                    end
                    if popupData.frame then
                        popupData.frame:Hide()
                    end
                    ReloadUI()
                end }
        end)

        -- Cancel button
        local cancelBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        cancelBtn:SetSize(80, 22)
        cancelBtn:SetPoint("BOTTOMRIGHT", -10, 10)
        cancelBtn:SetText("Cancel")
        cancelBtn:SetScript("OnClick", function()
            f:Hide()
        end)

        f:Show()
    end

    -- Refresh button
    local refreshBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    refreshBtn:SetSize(120, 24)
    refreshBtn:SetPoint("TOPLEFT", debugTooltip, "BOTTOMLEFT", -5, -8)
    refreshBtn:SetText("Refresh")
    refreshBtn:SetScript("OnClick", function()
        if addonTable.AddonVersions then
            addonTable.AddonVersions.RefreshVersions()
        end
    end)

    -- Import button
    local importSettingsBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    importSettingsBtn:SetSize(120, 24)
    importSettingsBtn:SetPoint("LEFT", refreshBtn, "RIGHT", 5, 0)
    importSettingsBtn:SetText("Import")
    importSettingsBtn:SetScript("OnClick", ShowImportDialog)

    -- Export button
    local exportSettingsBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    exportSettingsBtn:SetSize(120, 24)
    exportSettingsBtn:SetPoint("LEFT", importSettingsBtn, "RIGHT", 5, 0)
    exportSettingsBtn:SetText("Export")
    exportSettingsBtn:SetScript("OnClick", ShowExportDialog)

    -- Reset All button
    local resetAllBtn = Helpers.CreateResetAllButton(panel)
    resetAllBtn:SetPoint("LEFT", exportSettingsBtn, "RIGHT", 5, 0)

    -- Games dropdown button
    local gamesBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    gamesBtn:SetSize(80, 24)
    gamesBtn:SetPoint("LEFT", resetAllBtn, "RIGHT", 10, 0)
    gamesBtn:SetText("Games")
    gamesBtn:SetScript("OnClick", function(self)
        MenuUtil.CreateContextMenu(self, function(ownerRegion, rootDescription)
            rootDescription:CreateCheckbox("Close in Combat",
                function() return UIThingsDB.games.closeInCombat end,
                function()
                    UIThingsDB.games.closeInCombat = not UIThingsDB.games.closeInCombat
                end)
            rootDescription:CreateDivider()
            rootDescription:CreateButton("Snek", function()
                if addonTable.Snek and addonTable.Snek.ShowGame then
                    addonTable.Snek.ShowGame()
                end
            end)
            rootDescription:CreateButton("Bombs", function()
                if addonTable.Bombs and addonTable.Bombs.ShowGame then
                    addonTable.Bombs.ShowGame()
                end
            end)
            rootDescription:CreateButton("Gems", function()
                if addonTable.Gems and addonTable.Gems.ShowGame then
                    addonTable.Gems.ShowGame()
                end
            end)
            rootDescription:CreateButton("Cards", function()
                if addonTable.Cards and addonTable.Cards.ShowGame then
                    addonTable.Cards.ShowGame()
                end
            end)
            rootDescription:CreateButton("Tiles", function()
                if addonTable.Game2048 and addonTable.Game2048.ShowGame then
                    addonTable.Game2048.ShowGame()
                end
            end)
            rootDescription:CreateButton("Boxes", function()
                if addonTable.Boxes and addonTable.Boxes.ShowGame then
                    addonTable.Boxes.ShowGame()
                end
            end)
            rootDescription:CreateButton("Slide", function()
                if addonTable.Slide and addonTable.Slide.ShowGame then
                    addonTable.Slide.ShowGame()
                end
            end)
            rootDescription:CreateButton("Toggle", function()
                if addonTable.Lights and addonTable.Lights.ShowGame then
                    addonTable.Lights.ShowGame()
                end
            end)
            rootDescription:CreateButton("Blocks", function()
                if addonTable.Blocks and addonTable.Blocks.ShowGame then
                    addonTable.Blocks.ShowGame()
                end
            end)
            rootDescription:CreateButton("Barrels", function()
                if addonTable.Barrels and addonTable.Barrels.ShowGame then
                    addonTable.Barrels.ShowGame()
                end
            end)
        end)
    end)

    -- Column headers
    local nameHeader = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormal")
    nameHeader:SetPoint("TOPLEFT", refreshBtn, "BOTTOMLEFT", 0, -10)
    nameHeader:SetText("Player")

    local versionHeader = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormal")
    versionHeader:SetPoint("TOPLEFT", nameHeader, "TOPLEFT", 130, 0)
    versionHeader:SetText("Version")

    local keystoneHeader = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormal")
    keystoneHeader:SetPoint("TOPLEFT", nameHeader, "TOPLEFT", 260, 0)
    keystoneHeader:SetText("Keystone")

    local levelHeader = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormal")
    levelHeader:SetPoint("TOPLEFT", nameHeader, "TOPLEFT", 460, 0)
    levelHeader:SetText("Level")

    -- Separator line
    local separator = panel:CreateTexture(nil, "ARTWORK")
    separator:SetPoint("TOPLEFT", nameHeader, "BOTTOMLEFT", 0, -3)
    separator:SetSize(550, 1)
    separator:SetColorTexture(0.4, 0.4, 0.4, 1)

    -- Container for rows
    local rowFrames = {}
    local MAX_ROWS = 40

    for i = 1, MAX_ROWS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetSize(550, 20)
        row:SetPoint("TOPLEFT", separator, "BOTTOMLEFT", 0, -3 - ((i - 1) * 22))

        row.nameText = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
        row.nameText:SetPoint("LEFT", 0, 0)
        row.nameText:SetWidth(125)
        row.nameText:SetJustifyH("LEFT")

        row.versionText = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
        row.versionText:SetPoint("LEFT", 130, 0)
        row.versionText:SetWidth(125)
        row.versionText:SetJustifyH("LEFT")

        row.keystoneText = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
        row.keystoneText:SetPoint("LEFT", 260, 0)
        row.keystoneText:SetWidth(195)
        row.keystoneText:SetJustifyH("LEFT")

        row.levelText = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlight")
        row.levelText:SetPoint("LEFT", 460, 0)
        row.levelText:SetWidth(60)
        row.levelText:SetJustifyH("LEFT")

        row:Hide()
        rowFrames[i] = row
    end

    -- No data message
    local noDataText = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    noDataText:SetPoint("TOPLEFT", separator, "BOTTOMLEFT", 0, -8)
    noDataText:SetText("Not in a group, or no responses received yet.")
    noDataText:SetTextColor(0.5, 0.5, 0.5)

    -- Blocked actions (BlockedActions.lua; same list as /luit blocked), kept
    -- just below the player rows (re-anchored in UpdateList).
    local BLOCKED_SHOWN = 12
    local blockedHeader = panel:CreateFontString(nil, "OVERLAY", "LunaFontNormal")
    blockedHeader:SetText("Blocked actions")
    blockedHeader:SetTextColor(.35, .9, .76)

    local clearBlockedBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    clearBlockedBtn:SetSize(80, 22)
    clearBlockedBtn:SetPoint("LEFT", blockedHeader, "RIGHT", 12, 0)
    clearBlockedBtn:SetText("Clear")
    clearBlockedBtn:SetScript("OnClick", function()
        if addonTable.BlockedActions then addonTable.BlockedActions.Clear() end
    end)

    local blockedHint = panel:CreateFontString(nil, "OVERLAY", "LunaFontDisableSmall")
    blockedHint:SetPoint("TOPLEFT", blockedHeader, "BOTTOMLEFT", 0, -6)
    blockedHint:SetWidth(550)
    blockedHint:SetJustifyH("LEFT")
    blockedHint:SetText("Protected actions the game blocked for Luna or its companions (taint), newest first. Also /luit blocked.")

    local blockedText = panel:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    blockedText:SetPoint("TOPLEFT", blockedHint, "BOTTOMLEFT", 0, -6)
    blockedText:SetWidth(550)
    blockedText:SetJustifyH("LEFT")
    blockedText:SetSpacing(3)

    local function UpdateBlocked()
        local entries = addonTable.BlockedActions and addonTable.BlockedActions.Entries() or {}
        clearBlockedBtn:SetEnabled(#entries > 0)
        if #entries == 0 then
            blockedText:SetText("|cff808080None recorded.|r")
            return
        end
        local lines = {}
        for i = 1, math.min(#entries, BLOCKED_SHOWN) do
            local e = entries[i]
            lines[i] = string.format("%s x%d|r  %s  |cffaaaaaa%s  (last %s%s)|r",
                e.kind == "forbidden" and "|cffff5555forbidden" or "|cffffaa33blocked",
                e.count or 1, tostring(e.func):gsub("|", "||"), tostring(e.addon),
                e.last or "?", e.combat and ", in combat" or "")
        end
        if #entries > BLOCKED_SHOWN then
            lines[#lines + 1] = string.format("|cff808080+%d more (/luit blocked)|r", #entries - BLOCKED_SHOWN)
        end
        blockedText:SetText(table.concat(lines, "\n"))
    end

    local function UpdateList()
        local playerData = {}
        if addonTable.AddonVersions then
            playerData = addonTable.AddonVersions.GetPlayerData()
        end

        -- Sort names: player first, then alphabetical
        local names = {}
        local playerName = UnitName("player")
        for name in pairs(playerData) do
            if name ~= playerName then
                table.insert(names, name)
            end
        end
        table.sort(names)
        if playerData[playerName] then
            table.insert(names, 1, playerName)
        end

        local count = #names
        for i = 1, MAX_ROWS do
            if i <= count then
                local name = names[i]
                local data = playerData[name]
                local isPlayer = name == playerName
                local hasAddon = data and data.version ~= nil

                -- Name
                rowFrames[i].nameText:SetText(name)

                -- Version
                if hasAddon then
                    rowFrames[i].versionText:SetText(data.version)
                else
                    rowFrames[i].versionText:SetText("No Addon")
                end

                -- Keystone
                if hasAddon and data.keystoneName then
                    rowFrames[i].keystoneText:SetText(string.format("%s +%d", data.keystoneName, data.keystoneLevel))
                elseif hasAddon then
                    rowFrames[i].keystoneText:SetText("No Key")
                else
                    rowFrames[i].keystoneText:SetText("-")
                end

                -- Level
                if hasAddon and data.playerLevel and data.playerLevel > 0 then
                    rowFrames[i].levelText:SetText(tostring(data.playerLevel))
                else
                    rowFrames[i].levelText:SetText("-")
                end

                -- Colors
                if isPlayer then
                    rowFrames[i].nameText:SetTextColor(0, 1, 0.5)
                    rowFrames[i].versionText:SetTextColor(0, 1, 0.5)
                    rowFrames[i].keystoneText:SetTextColor(0, 1, 0.5)
                    rowFrames[i].levelText:SetTextColor(0, 1, 0.5)
                elseif hasAddon then
                    rowFrames[i].nameText:SetTextColor(1, 1, 1)
                    rowFrames[i].versionText:SetTextColor(1, 0.82, 0)
                    rowFrames[i].keystoneText:SetTextColor(1, 0.82, 0)
                    rowFrames[i].levelText:SetTextColor(1, 0.82, 0)
                else
                    rowFrames[i].nameText:SetTextColor(0.5, 0.5, 0.5)
                    rowFrames[i].versionText:SetTextColor(1, 0.3, 0.3)
                    rowFrames[i].keystoneText:SetTextColor(0.5, 0.5, 0.5)
                    rowFrames[i].levelText:SetTextColor(0.5, 0.5, 0.5)
                end

                rowFrames[i]:Show()
            else
                rowFrames[i]:Hide()
            end
        end

        if count > 0 then
            noDataText:Hide()
        else
            noDataText:Show()
        end

        blockedHeader:ClearAllPoints()
        blockedHeader:SetPoint("TOPLEFT", count > 0 and rowFrames[math.min(count, MAX_ROWS)] or noDataText, "BOTTOMLEFT", 0, -18)
        UpdateBlocked()
    end

    -- Register callback
    if addonTable.AddonVersions then
        addonTable.AddonVersions.onVersionsUpdated = UpdateList
    end

    panel:SetScript("OnShow", function()
        UpdateList()
    end)
    if addonTable.BlockedActions then
        addonTable.BlockedActions.onChanged = function()
            if panel:IsVisible() then UpdateBlocked() end
        end
    end

    UpdateList()
end
