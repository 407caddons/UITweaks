-- Flight Timer: a bar in Encounter Bars' pull/break group while you ride a flight
-- path ("Flight to Ironforge"). No API gives a flight's length, so:
--   * a route flown before uses its recorded time (exact);
--   * otherwise an estimate from the straight-line distance between the route's
--     flight masters (world yards via C_Map.GetWorldPosFromMapPos), at a rate in
--     seconds per yard learned from finished flights (a default until then).
-- Only flights seen from takeoff to landing are recorded; a /reload mid-flight
-- resumes the bar from the saved takeoff time but records nothing.
-- Saved in UIThingsDB.encounterBars: flights (on/off), flightTimes[route] = seconds,
-- flightRates = { rate, samples }, currentFlight (for a /reload).
local _, addon = ...
local Flight = {}
addon.FlightTimer = Flight

local DEFAULT_RATE = 1.3 / 30.22 -- paths curve: ~1.3x the straight line at ~30 yd/s
local POLL, TAKEOFF_WINDOW = 0.1, 8
local KIND, ICON = "flight", 132239
local pending, flying, ticker

local function DB() return UIThingsDB and UIThingsDB.encounterBars end
-- With BigWigs loaded Luna's bars are off; the flight bar goes to BigWigs instead.
local bwText
local function Bridged()
    local c = addon.CustomEncounterTimers
    return c and c.BridgeWanted and c.BridgeWanted() and c.SendBar and true or false
end
local function Enabled()
    local db = DB()
    if not (db and db.flights and addon.EncounterBars) then return false end
    return addon.EncounterBars.IsActive() or Bridged()
end
local function ShortName(name)
    return type(name) == "string" and (name:match("^([^,]+)") or name) or "?"
end

-- World position (yards) of a taxi map's normalized point, or nil.
local function WorldPos(mapID, position)
    if not (mapID and position and C_Map and C_Map.GetWorldPosFromMapPos) then return end
    local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, mapID, position)
    if not ok or not world then return end
    local x, y = world.x, world.y
    if world.GetXY then x, y = world:GetXY() end
    if type(x) ~= "number" or type(y) ~= "number" then return end
    return continent, x, y
end

-- Route of the slot clicked on the taxi map: key "node>node>...", destination name
-- and straight-line yards summed over each hop (nil when unreadable).
function Flight.ReadRoute(slot)
    if type(slot) ~= "number" or not GetNumRoutes or not TaxiGetNodeSlot then return end
    local mapID = GetTaxiMapID and GetTaxiMapID()
    local nodes = {}
    if mapID and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        for _, node in ipairs(C_TaxiMap.GetAllTaxiNodes(mapID) or {}) do
            if node.slotIndex then nodes[node.slotIndex] = node end
        end
    end
    local hops = GetNumRoutes(slot)
    if type(hops) ~= "number" or hops < 1 then return end
    local path, yards = {}, 0
    for hop = 1, hops do
        local from, to = TaxiGetNodeSlot(slot, hop, true), TaxiGetNodeSlot(slot, hop, false)
        local a, b = nodes[from], nodes[to]
        if hop == 1 then path[1] = a and a.nodeID or ("s" .. tostring(from)) end
        path[#path + 1] = b and b.nodeID or ("s" .. tostring(to))
        local ca, ax, ay = WorldPos(mapID, a and a.position)
        local cb, bx, by = WorldPos(mapID, b and b.position)
        if yards and ax and bx and ca == cb then
            yards = yards + math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
        else
            yards = nil
        end
    end
    local name = TaxiNodeName and TaxiNodeName(slot)
    return table.concat(path, ">"), ShortName(name), yards
end

-- Seconds for a route: recorded time, else distance x learned (or default) rate.
function Flight.Estimate(key, yards)
    local db = DB()
    local known = db.flightTimes and db.flightTimes[key]
    if type(known) == "number" then return known, true end
    if yards and yards > 0 then
        local rates = db.flightRates or {}
        return yards * (rates.rate or DEFAULT_RATE), false
    end
end

local function ShowBar(name, remaining, duration)
    if not Enabled() or not remaining or remaining <= 0 then return end
    if not addon.EncounterBars.IsActive() then
        local c = addon.CustomEncounterTimers
        if bwText then c.StopBar(bwText) end
        bwText = "Flight to " .. name
        c.SendBar(bwText, math.min(remaining, 3600), ICON)
        return
    end
    addon.EncounterBars.StartExternalTimer(KIND, "Flight to " .. name, ICON, math.min(remaining, 3600), math.min(duration, 3600))
end

local function StopTicker()
    if ticker then ticker:Cancel(); ticker = nil end
end

-- Landing: record a flight seen from takeoff (not one resumed after a /reload).
local function Land()
    StopTicker()
    if bwText and addon.CustomEncounterTimers and addon.CustomEncounterTimers.StopBar then addon.CustomEncounterTimers.StopBar(bwText) end
    bwText = nil
    if addon.EncounterBars and addon.EncounterBars.StopExternalTimer then addon.EncounterBars.StopExternalTimer(KIND) end
    local flight = flying
    flying = nil
    local db = DB()
    if db then db.currentFlight = nil end
    if not (flight and flight.recordable and db) then return end
    local seconds = GetTime() - flight.startedAt
    if seconds < 10 then return end
    local known = db.flightTimes[flight.key]
    -- A time far off the known one was interrupted or rerouted: keep the old one.
    if known and (seconds < known * 0.6 or seconds > known * 1.5) then return end
    db.flightTimes[flight.key] = math.floor(seconds + 0.5)
    if flight.yards and flight.yards > 100 then
        local rates = db.flightRates
        local n = math.min(rates.samples or 0, 19)
        rates.rate = ((rates.rate or DEFAULT_RATE) * n + seconds / flight.yards) / (n + 1)
        rates.samples = n + 1
    end
end

local function WatchFlight()
    StopTicker()
    ticker = addon.Core.NewTicker(0.5, function()
        if not UnitOnTaxi("player") then Land() end
    end)
end

local function TakeOff()
    local p = pending
    pending = nil
    local seconds = Flight.Estimate(p.key, p.yards)
    flying = { key = p.key, name = p.name, yards = p.yards, startedAt = GetTime(), recordable = true }
    DB().currentFlight = { key = p.key, name = p.name, started = time(), duration = seconds }
    if seconds then ShowBar(p.name, seconds, seconds) end
    WatchFlight()
end

-- Post-hook: TakeTaxiNode(slot) from Blizzard's taxi map (or any addon).
function Flight.OnTakeTaxiNode(slot)
    local db = DB()
    if not db or not db.flights then return end
    local ok, key, name, yards = pcall(Flight.ReadRoute, slot)
    if not ok or not key then return end
    pending = { key = key, name = name, yards = yards }
    StopTicker()
    local waited = 0
    -- Boarding is not instant: wait a few seconds for UnitOnTaxi.
    ticker = addon.Core.NewTicker(POLL, function(self)
        waited = waited + POLL
        if not pending then self:Cancel(); return end
        if UnitOnTaxi("player") then
            self:Cancel(); ticker = nil
            TakeOff()
        elseif waited >= TAKEOFF_WINDOW then
            self:Cancel(); ticker = nil
            pending = nil
        end
    end)
end

-- After a /reload or loading screen while flying: resume the bar, record nothing.
function Flight.Resume()
    local db = DB()
    if not db or flying then return end
    local saved = db.currentFlight
    if not UnitOnTaxi("player") then
        db.currentFlight = nil
        return
    end
    if type(saved) ~= "table" or type(saved.started) ~= "number" then return end
    flying = { key = saved.key, name = saved.name, recordable = false }
    if type(saved.duration) == "number" then
        ShowBar(saved.name or "?", saved.duration - (time() - saved.started), saved.duration)
    end
    WatchFlight()
end

if hooksecurefunc and TakeTaxiNode then
    hooksecurefunc("TakeTaxiNode", function(slot) Flight.OnTakeTaxiNode(slot) end)
end
addon.EventBus.Register("PLAYER_ENTERING_WORLD", function() Flight.Resume() end, "FlightTimer")
