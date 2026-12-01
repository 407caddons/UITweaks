-- /luitoverlaps: opens each settings page in turn and reports checkbox labels whose text runs
-- into the control or label to its right. Uses the real font widths, so it only works in-game.
local addonTable = _G["LunaUITweaks"]

local function Say(text) print("|cff59e6c2Luna|r: " .. text) end

local function Describe(obj)
    if obj.GetText and obj:GetText() and obj:GetText() ~= "" then return string.format("%s \"%s\"", obj:GetObjectType(), obj:GetText()) end
    local name = obj.GetName and obj:GetName()
    return obj:GetObjectType() .. (name and (" " .. name) or "")
end

local function CheckLabel(check)
    local text = check.Text or check.text or (check.GetName and check:GetName() and _G[check:GetName() .. "Text"])
    return text and text.GetStringWidth and text or nil
end

-- All visible frames and font strings below root.
local function Collect(root, frames, strings)
    for _, child in ipairs({root:GetChildren()}) do
        if child:IsVisible() then
            frames[#frames + 1] = child
            Collect(child, frames, strings)
        end
    end
    for _, region in ipairs({root:GetRegions()}) do
        if region:IsVisible() and region:GetObjectType() == "FontString" and (region:GetText() or "") ~= "" then
            strings[#strings + 1] = region
        end
    end
end

local function Inside(frame, ancestor)
    while frame do
        if frame == ancestor then return true end
        frame = frame:GetParent()
    end
    return false
end

local function ScanPage(root)
    local frames, strings, found = {}, {}, {}
    Collect(root, frames, strings)
    for _, check in ipairs(frames) do
        local label = check:GetObjectType() == "CheckButton" and CheckLabel(check)
        if label and label:IsVisible() and label:GetLeft() then
            local left = label:GetLeft()
            local right = left + label:GetStringWidth()
            local top, bottom = label:GetTop(), label:GetBottom()
            local function Hits(l, r, t, b)
                return l and l > left and l < right - 1 and t and t > bottom + 2 and b < top - 2
            end
            for _, other in ipairs(frames) do
                local t = other:GetObjectType()
                if other ~= check and (t == "CheckButton" or t == "EditBox" or t == "Button" or t == "Slider")
                    and not Inside(other, check) and not Inside(check, other)
                    and Hits(other:GetLeft(), other:GetRight(), other:GetTop(), other:GetBottom()) then
                    found[#found + 1] = string.format("\"%s\" runs %dpx into %s", label:GetText() or "?", right - other:GetLeft(), Describe(other))
                end
            end
            for _, other in ipairs(strings) do
                if other ~= label and Hits(other:GetLeft(), other:GetRight(), other:GetTop(), other:GetBottom()) then
                    found[#found + 1] = string.format("\"%s\" runs %dpx into text \"%s\"", label:GetText() or "?", right - other:GetLeft(), other:GetText():sub(1, 30))
                end
            end
        end
    end
    return found
end

local function Run()
    if not addonTable.Config or not addonTable.Config.Initialize then return Say("Config is not loaded.") end
    local window = _G.UIThingsConfigWindow
    if not window then addonTable.Config.Initialize(); window = _G.UIThingsConfigWindow end
    if window and not window:IsShown() then window:Show() end
    local tabs, ids = addonTable.ConfigTabs or {}, {}
    for id in pairs(tabs) do ids[#ids + 1] = id end
    table.sort(ids)
    local total, index = 0, 0
    local function Step()
        index = index + 1
        local id = ids[index]
        if not id then return Say(string.format("Overlap check done: %d problem%s.", total, total == 1 and "" or "s")) end
        local button = tabs[id]
        if button and button:IsShown() and button.GetScript and button:GetScript("OnClick") then
            button:Click()
            C_Timer.After(0.2, function()
                local name = button:GetText() or ("page " .. id)
                for _, line in ipairs(ScanPage(window)) do
                    total = total + 1
                    print("  [" .. name .. "] " .. line)
                end
                Step()
            end)
        else
            Step()
        end
    end
    Say("Checking every settings page for overlapping labels...")
    Step()
end

SLASH_LUNAOVERLAPS1 = "/luitoverlaps"
SlashCmdList["LUNAOVERLAPS"] = Run
