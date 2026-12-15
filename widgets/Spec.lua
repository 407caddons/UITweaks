local addonName, addonTable = ...
local Widgets = addonTable.Widgets

-- Forever: dual spec groups (switched with C_SpecializationInfo.SetActiveSpecGroup,
-- a cast); some classes also pick a named spec per group. No loot spec, no loadouts.
local isForever = addonTable.Client and addonTable.Client.isForever
local function Plain(v) if issecretvalue and issecretvalue(v) then return nil end return v end
local function ForeverActiveGroup()
    local S = C_SpecializationInfo
    local ok, g = pcall(S and S.GetActiveSpecGroup or GetActiveTalentGroup)
    g = ok and Plain(g)
    return type(g) == "number" and g >= 1 and g or 1
end
local function ForeverNumGroups()
    local fn = GetNumSpecGroups or GetNumTalentGroups
    local ok, n = false, nil
    if fn then ok, n = pcall(fn) end
    n = ok and Plain(n)
    return type(n) == "number" and n or 1
end
-- Name and icon of a spec group: its chosen spec, else "Spec N" and the class icon.
local function ForeverGroupInfo(group)
    local S = C_SpecializationInfo
    if S and S.GetSpecialization and S.GetSpecializationInfo then
        local ok, index = pcall(S.GetSpecialization, false, false, group)
        index = ok and Plain(index)
        if type(index) == "number" and index > 0 then
            local okI, _, name, _, icon = pcall(S.GetSpecializationInfo, index, false, false, nil, nil, group)
            name, icon = okI and Plain(name), okI and Plain(icon)
            if type(name) == "string" and name ~= "" then return name, icon end
        end
    end
    local _, class = UnitClass("player")
    return "Spec " .. group, nil, class
end
local function ForeverIconText(icon, class)
    if icon then return string.format("|T%s:16:16|t", icon) end
    if class then return string.format("|A:classicon-%s:16:16|a", class:lower()) end
    return ""
end

table.insert(Widgets.moduleInits, function()
    local specFrame = Widgets.CreateWidgetFrame("Spec", "spec")
    specFrame:RegisterForClicks("AnyUp")

    specFrame:SetScript("OnClick", function(self, button)
        if isForever then
            if button ~= "LeftButton" then return end
            MenuUtil.CreateContextMenu(self, function(owner, rootDescription)
                rootDescription:CreateTitle("Switch Specialization")
                local active, count = ForeverActiveGroup(), ForeverNumGroups()
                local inCombat = InCombatLockdown()
                for group = 1, math.max(count, 1) do
                    local name, icon, class = ForeverGroupInfo(group)
                    local label = ForeverIconText(icon, class) .. " " .. name
                    if group == active then label = label .. "  |cff888888(active)|r" end
                    local btn = rootDescription:CreateButton(label, function()
                        local S = C_SpecializationInfo
                        local set = S and S.SetActiveSpecGroup or SetActiveTalentGroup
                        if set and not InCombatLockdown() then pcall(set, group) end
                    end)
                    if group == active or inCombat then btn:SetEnabled(false) end
                end
                if count < 2 then
                    local btn = rootDescription:CreateButton("Dual spec not learned yet", function() end)
                    btn:SetEnabled(false)
                end
                rootDescription:CreateButton("Cancel", function() end)
            end)
            return
        end
        if button == "LeftButton" then
            -- Change Spec
            MenuUtil.CreateContextMenu(self, function(owner, rootDescription)
                rootDescription:CreateTitle("Switch Specialization")
                local currentSpecIndex = GetSpecialization()
                for i = 1, GetNumSpecializations() do
                    local id, name, _, icon = GetSpecializationInfo(i)
                    if id then
                        local btn = rootDescription:CreateButton(name,
                            function() C_SpecializationInfo.SetSpecialization(i) end)
                        if currentSpecIndex == i then
                            btn:SetEnabled(false)
                        end
                    end
                end

                rootDescription:CreateDivider()
                rootDescription:CreateTitle("Talent Loadouts")

                local _, _, playerClassID = UnitClass("player")
                local currentSpecId = currentSpecIndex and select(1, GetSpecializationInfo(currentSpecIndex))
                local inCombat = InCombatLockdown()
                local anyBuilds = false

                if LunaUITweaks_TalentReminders and LunaUITweaks_TalentReminders.reminders then
                    for _, diffs in pairs(LunaUITweaks_TalentReminders.reminders) do
                        for _, zones in pairs(diffs) do
                            for _, builds in pairs(zones) do
                                if type(builds) == "table" then
                                    for _, reminder in ipairs(builds) do
                                        local classOk = not reminder.classID or reminder.classID == playerClassID
                                        local specOk = not reminder.specID or reminder.specID == currentSpecId
                                        if classOk and specOk then
                                            anyBuilds = true
                                            local label = reminder.name or "Unnamed"
                                            if reminder.instanceName and reminder.instanceName ~= "" then
                                                label = label .. "  |cff888888(" .. reminder.instanceName .. ")|r"
                                            end
                                            local btn = rootDescription:CreateButton(label, function()
                                                addonTable.TalentManager.LoadBuild(reminder)
                                            end)
                                            if inCombat then
                                                btn:SetEnabled(false)
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end

                if not anyBuilds then
                    local btn = rootDescription:CreateButton("No saved builds", function() end)
                    btn:SetEnabled(false)
                end

                rootDescription:CreateButton("Cancel", function() end)
            end)
        elseif button == "RightButton" then
            -- Change Loot Spec
            MenuUtil.CreateContextMenu(self, function(owner, rootDescription)
                rootDescription:CreateTitle("Loot Specialization")

                local currentLootSpec = GetLootSpecialization()

                -- Current Spec Option (0)
                local currentSpecIndex = GetSpecialization()
                local _, currentSpecName = GetSpecializationInfo(currentSpecIndex)
                local btn0 = rootDescription:CreateButton(
                    "Current Specialization (" .. (currentSpecName or "Unknown") .. ")",
                    function() SetLootSpecialization(0) end)
                if currentLootSpec == 0 then
                    btn0:SetEnabled(false)
                end

                for i = 1, GetNumSpecializations() do
                    local id, name, _, icon = GetSpecializationInfo(i)
                    if id then
                        local btn = rootDescription:CreateButton(name, function() SetLootSpecialization(id) end)
                        if currentLootSpec == id then
                            btn:SetEnabled(false)
                        end
                    end
                end
                rootDescription:CreateButton("Cancel", function() end)
            end)
        end
    end)

    specFrame.UpdateContent = function(self)
        if isForever then
            local name, icon, class = ForeverGroupInfo(ForeverActiveGroup())
            self.text:SetText(ForeverIconText(icon, class) .. " " .. name)
            return
        end
        local currentSpecIndex = GetSpecialization()
        if currentSpecIndex then
            local currentSpecId, _, _, currentSpecIcon = GetSpecializationInfo(currentSpecIndex)
            local lootSpecId = GetLootSpecialization()

            local lootSpecIcon = currentSpecIcon
            if lootSpecId ~= 0 then
                local _, _, _, icon = GetSpecializationInfoByID(lootSpecId)
                if icon then lootSpecIcon = icon end
            end

            if currentSpecIcon and lootSpecIcon then
                self.text:SetFormattedText("|T%s:16:16|t |T%s:16:16|t", currentSpecIcon, lootSpecIcon)
            end
        end
    end
end)
