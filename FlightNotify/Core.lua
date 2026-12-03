-- FlightNotify: custom notifications when the player starts a flight path.
local ADDON_NAME, ns = ...

local FN = {}
ns.FN = FN
_G.FlightNotify = FN

FN.VERSION = "1.0.0"

---------------------------------------------------------------------------
-- Constants
---------------------------------------------------------------------------

FN.MODES = {
    { value = "all",         text = "All eligible",        desc = "Every notification whose conditions pass is shown." },
    { value = "random",      text = "Random (weighted)",   desc = "One eligible notification is picked at random, weighted by its Weight." },
    { value = "probability", text = "Set probability",     desc = "Each eligible notification rolls its own Chance % independently." },
    { value = "cycle",       text = "Cycle",               desc = "Eligible notifications are shown in list order, one per flight." },
    { value = "sequence",    text = "Custom sequence",     desc = "Follows your sequence of notification IDs, one step per flight." },
}

FN.GROUP_OPTIONS = {
    { value = "any",     text = "Any" },
    { value = "solo",    text = "Solo only" },
    { value = "group",   text = "In party or raid" },
    { value = "party",   text = "In party (not raid)" },
    { value = "raid",    text = "In raid" },
    { value = "notraid", text = "Not in raid" },
}

FN.TIME_SOURCES = {
    { value = "local",  text = "Local (computer) time" },
    { value = "server", text = "Realm (server) time" },
}

FN.DAY_NAMES = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" } -- matches date("*t").wday

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------

local function CopyTable(src)
    if type(src) ~= "table" then return src end
    local t = {}
    for k, v in pairs(src) do t[k] = CopyTable(v) end
    return t
end
FN.CopyTable = CopyTable

-- Fill in missing keys of `dst` from `defaults` (recursively), never overwriting.
local function ApplyDefaults(dst, defaults)
    for k, v in pairs(defaults) do
        if dst[k] == nil then
            dst[k] = CopyTable(v)
        elseif type(v) == "table" and type(dst[k]) == "table" then
            ApplyDefaults(dst[k], v)
        end
    end
    return dst
end

function FN:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffFlightNotify:|r " .. tostring(msg))
end

-- "HH:MM" -> minutes since midnight, or nil if invalid.
function FN.ParseTime(s)
    if type(s) ~= "string" then return nil end
    local h, m = s:match("^%s*(%d%d?):(%d%d)%s*$")
    if not h then
        h = s:match("^%s*(%d%d?)%s*$")
        m = "0"
    end
    h, m = tonumber(h), tonumber(m)
    if not h or h > 23 or m > 59 then return nil end
    return h * 60 + m
end

-- Parse "3, 1, 2" (or "3 1 2") into { 3, 1, 2 }.
function FN.ParseIdList(s)
    local list = {}
    for num in tostring(s or ""):gmatch("%d+") do
        list[#list + 1] = tonumber(num)
    end
    return list
end

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------

FN.NOTIFICATION_DEFAULTS = {
    name = "New notification",
    title = "",                 -- optional heading on the alert; defaults to the name
    text = "",
    enabled = true,

    -- timing (seconds)
    delay = 0,                  -- after takeoff
    repeatEvery = 0,            -- 0 = show once; otherwise re-show every N seconds while flying
    maxRepeats = 0,             -- 0 = unlimited repeats (only used when repeatEvery > 0)

    -- selection
    chance = 100,               -- % used by "Set probability" mode
    weight = 1,                 -- used by "Random (weighted)" mode

    -- output
    showAlert = true,           -- popup alert box
    showRaidWarning = false,    -- big raid-warning style text
    showChat = false,           -- chat frame line
    sound = "RAID_WARNING",
    duration = 10,              -- seconds the alert stays; 0 = until dismissed
    color = { r = 1, g = 0.82, b = 0 },

    -- conditions
    conditions = {
        group = "any",
        useTime = false,
        timeStart = "09:00",
        timeEnd = "17:00",
        timeSource = "local",
        days = {},              -- [wday] = true; nothing checked = every day
        minLevel = 0,           -- 0 = no limit
        maxLevel = 0,
        destination = "",       -- comma-separated substrings; empty = any
        origin = "",
    },
}

local DB_DEFAULTS = {
    enabled = true,
    mode = "random",
    flightChance = 100,         -- % chance that anything is shown at all on a flight
    sequence = {},              -- list of notification IDs
    sequenceLoop = true,
    sequenceSkipIneligible = true,
    nextId = 1,
    notifications = nil,        -- filled on first run
    alertPoint = { "TOP", "UIParent", "TOP", 0, -140 },
    alertScale = 1,
}

local CHAR_DEFAULTS = {
    cycleLastId = 0,
    sequencePos = 1,
    flights = 0,
}

local function DefaultNotifications()
    local list = {
        {
            name = "Posture Check", title = "Posture Check",
            text = "Sit up straight, drop your shoulders and unclench your jaw.",
            weight = 3, chance = 60,
        },
        {
            name = "Hydrate", title = "Hydration",
            text = "Take a sip of water while {player} flies to {dest}.",
            weight = 2, chance = 40, sound = "READY_CHECK",
        },
        {
            name = "Eye Break", title = "20-20-20",
            text = "Look at something 20 feet away for 20 seconds.",
            weight = 1, chance = 30, delay = 15, sound = "TELL_MESSAGE",
        },
        {
            name = "Wrist Stretch", title = "Stretch",
            text = "Stretch your wrists and fingers. Raid's waiting for you!",
            weight = 1, chance = 100, sound = "RAID_WARNING",
            conditions = { group = "raid" },
        },
    }
    for i, n in ipairs(list) do
        n.id = i
        ApplyDefaults(n, FN.NOTIFICATION_DEFAULTS)
    end
    return list
end

function FN:NewNotification()
    local n = CopyTable(self.NOTIFICATION_DEFAULTS)
    n.id = self.db.nextId
    self.db.nextId = self.db.nextId + 1
    n.name = "Notification " .. n.id
    n.title = ""
    n.text = "Time for a break!"
    table.insert(self.db.notifications, n)
    return n
end

function FN:GetNotification(id)
    for i, n in ipairs(self.db.notifications) do
        if n.id == id then return n, i end
    end
end

function FN:DeleteNotification(id)
    local _, index = self:GetNotification(id)
    if index then table.remove(self.db.notifications, index) end
    -- remove from the sequence too
    local seq = self.db.sequence
    for i = #seq, 1, -1 do
        if seq[i] == id then table.remove(seq, i) end
    end
    if self.char.sequencePos > #seq then self.char.sequencePos = 1 end
end

function FN:InitDB(reset)
    if reset or type(FlightNotifyDB) ~= "table" then FlightNotifyDB = {} end
    if reset or type(FlightNotifyCharDB) ~= "table" then FlightNotifyCharDB = {} end
    local db = ApplyDefaults(FlightNotifyDB, DB_DEFAULTS)
    if type(db.notifications) ~= "table" then
        db.notifications = DefaultNotifications()
        db.sequence = { 1, 2, 1, 3 }
    end
    local maxId = 0
    for _, n in ipairs(db.notifications) do
        ApplyDefaults(n, self.NOTIFICATION_DEFAULTS)
        if type(n.id) ~= "number" then
            maxId = maxId + 1
            n.id = maxId
        end
        if n.id > maxId then maxId = n.id end
    end
    if db.nextId <= maxId then db.nextId = maxId + 1 end
    self.db = db
    self.char = ApplyDefaults(FlightNotifyCharDB, CHAR_DEFAULTS)
end

---------------------------------------------------------------------------
-- Conditions
---------------------------------------------------------------------------

local function GetGroupState()
    if IsInRaid then
        if IsInRaid() then return "raid" end
        if IsInGroup and IsInGroup() then return "party" end
        return "solo"
    end
    -- very old API fallback
    if GetNumRaidMembers and GetNumRaidMembers() > 0 then return "raid" end
    if GetNumPartyMembers and GetNumPartyMembers() > 0 then return "party" end
    return "solo"
end
FN.GetGroupState = GetGroupState

local function MatchesGroup(want, state)
    if want == "any" or want == nil then return true end
    if want == "solo" then return state == "solo" end
    if want == "group" then return state ~= "solo" end
    if want == "party" then return state == "party" end
    if want == "raid" then return state == "raid" end
    if want == "notraid" then return state ~= "raid" end
    return true
end

-- Returns minutes since midnight and weekday (1 = Sunday) for the chosen clock.
local function GetClock(source)
    local t = date("*t")
    if source == "server" and GetGameTime then
        local h, m = GetGameTime()
        return h * 60 + m, t.wday
    end
    return t.hour * 60 + t.min, t.wday
end

local function InTimeWindow(nowMin, startMin, endMin)
    if startMin == endMin then return true end            -- whole day
    if startMin < endMin then
        return nowMin >= startMin and nowMin < endMin
    end
    return nowMin >= startMin or nowMin < endMin           -- wraps past midnight
end

local function MatchesText(filter, value)
    if not filter or filter:match("^%s*$") then return true end
    value = (value or ""):lower()
    for part in filter:gmatch("[^,]+") do
        part = part:match("^%s*(.-)%s*$"):lower()
        if part ~= "" and value:find(part, 1, true) then return true end
    end
    return false
end

-- Context describing the current flight (or a test flight).
function FN:BuildContext(dest, origin)
    return {
        group = GetGroupState(),
        level = UnitLevel("player") or 0,
        dest = dest or "",
        origin = origin or "",
    }
end

-- Returns true, or false plus a human readable reason.
function FN:CheckConditions(n, ctx)
    local c = n.conditions or {}
    if not MatchesGroup(c.group, ctx.group) then
        return false, "group (" .. ctx.group .. ")"
    end
    if c.useTime then
        local s, e = FN.ParseTime(c.timeStart), FN.ParseTime(c.timeEnd)
        if s and e then
            local now = GetClock(c.timeSource)
            if not InTimeWindow(now, s, e) then return false, "time of day" end
        end
    end
    if type(c.days) == "table" and next(c.days) then
        local _, wday = GetClock(c.timeSource)
        if not c.days[wday] then return false, "day of week" end
    end
    local minL, maxL = tonumber(c.minLevel) or 0, tonumber(c.maxLevel) or 0
    if minL > 0 and ctx.level < minL then return false, "level" end
    if maxL > 0 and ctx.level > maxL then return false, "level" end
    if not MatchesText(c.destination, ctx.dest) then return false, "destination" end
    if not MatchesText(c.origin, ctx.origin) then return false, "origin" end
    return true
end

function FN:GetEligible(ctx)
    local list = {}
    for _, n in ipairs(self.db.notifications) do
        if n.enabled and self:CheckConditions(n, ctx) then
            list[#list + 1] = n
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Selection (which notifications appear on this flight)
---------------------------------------------------------------------------

local Select = {}

Select.all = function(self, eligible)
    return eligible
end

Select.random = function(self, eligible)
    local total = 0
    for _, n in ipairs(eligible) do total = total + math.max(0, tonumber(n.weight) or 0) end
    if total <= 0 then return {} end
    local roll = math.random() * total
    for _, n in ipairs(eligible) do
        roll = roll - math.max(0, tonumber(n.weight) or 0)
        if roll < 0 then return { n } end
    end
    return { eligible[#eligible] }
end

Select.probability = function(self, eligible)
    local out = {}
    for _, n in ipairs(eligible) do
        local chance = tonumber(n.chance) or 0
        if chance > 0 and math.random() * 100 < chance then out[#out + 1] = n end
    end
    return out
end

-- Cycle: show the next eligible notification (in list order) after the last one shown.
Select.cycle = function(self, eligible, ctx, preview)
    if #eligible == 0 then return {} end
    local last = self.char.cycleLastId or 0
    local listIndexOf = {}
    for i, n in ipairs(self.db.notifications) do listIndexOf[n.id] = i end
    local _, lastIndex = self:GetNotification(last)
    lastIndex = lastIndex or 0
    local pick
    for _, n in ipairs(eligible) do
        if listIndexOf[n.id] > lastIndex then pick = n break end
    end
    pick = pick or eligible[1]
    if not preview then self.char.cycleLastId = pick.id end
    return { pick }
end

-- Sequence: step through db.sequence, one entry per flight.
Select.sequence = function(self, eligible, ctx, preview)
    local seq = self.db.sequence
    if #seq == 0 then return {} end
    local isEligible = {}
    for _, n in ipairs(eligible) do isEligible[n.id] = n end

    local pos = self.char.sequencePos or 1
    if pos > #seq then
        if not self.db.sequenceLoop then return {} end
        pos = 1
    end

    local pick
    local tries = self.db.sequenceSkipIneligible and #seq or 1
    for _ = 1, tries do
        local n = isEligible[seq[pos]]
        pos = pos + 1
        if n then pick = n break end
        if pos > #seq then
            if not self.db.sequenceLoop then break end
            pos = 1
        end
    end
    if not preview then
        if pos > #seq and self.db.sequenceLoop then pos = 1 end
        self.char.sequencePos = pos
    end
    return pick and { pick } or {}
end

-- Pick notifications for a flight. `preview` = don't advance cycle/sequence state.
function FN:Choose(ctx, preview)
    local fn = Select[self.db.mode] or Select.random
    return fn(self, self:GetEligible(ctx), ctx, preview)
end

---------------------------------------------------------------------------
-- Text formatting
---------------------------------------------------------------------------

function FN:FormatText(text, ctx)
    ctx = ctx or {}
    local subs = {
        player = UnitName("player") or "",
        dest = ctx.dest ~= "" and ctx.dest or "your destination",
        origin = ctx.origin ~= "" and ctx.origin or "here",
        zone = GetRealZoneText and GetRealZoneText() or "",
        time = date("%H:%M"),
        flights = tostring(self.char.flights or 0),
    }
    return (tostring(text or ""):gsub("{(%w+)}", function(key)
        return subs[key:lower()]
    end))
end

---------------------------------------------------------------------------
-- Scheduling notifications for a flight
---------------------------------------------------------------------------

FN.flightToken = 0
FN.onTaxi = false

local function After(seconds, fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(math.max(0, seconds), fn)
    else
        fn()
    end
end

function FN:ScheduleNotification(n, ctx, token, isTest)
    local shown = 0
    local function fire()
        if token ~= self.flightToken then return end      -- a newer flight (or landing) superseded us
        if not isTest and not self.onTaxi then return end -- landed already
        shown = shown + 1
        self:ShowNotification(n, ctx)
        local every = tonumber(n.repeatEvery) or 0
        local maxR = tonumber(n.maxRepeats) or 0
        if every > 0 and not isTest and (maxR == 0 or shown <= maxR) then
            After(every, fire)
        end
    end
    After(tonumber(n.delay) or 0, fire)
end

function FN:RunFlight(ctx, isTest)
    self.flightToken = self.flightToken + 1
    local token = self.flightToken
    local chance = tonumber(self.db.flightChance) or 100
    if not isTest and chance < 100 and math.random() * 100 >= chance then
        return {}
    end
    local picks = self:Choose(ctx, false)
    for _, n in ipairs(picks) do
        self:ScheduleNotification(n, ctx, token, isTest)
    end
    return picks
end

---------------------------------------------------------------------------
-- Flight detection
---------------------------------------------------------------------------

local pendingDest, pendingOrigin

local function FindCurrentNodeName()
    if not (NumTaxiNodes and TaxiNodeGetType and TaxiNodeName) then return nil end
    for i = 1, NumTaxiNodes() do
        if TaxiNodeGetType(i) == "CURRENT" then return TaxiNodeName(i) end
    end
end

if TakeTaxiNode then
    hooksecurefunc("TakeTaxiNode", function(index)
        pendingDest = TaxiNodeName and TaxiNodeName(index) or nil
        pendingOrigin = FindCurrentNodeName()
    end)
end

function FN:OnFlightStart()
    self.onTaxi = true
    self.char.flights = (self.char.flights or 0) + 1
    local ctx = self:BuildContext(pendingDest, pendingOrigin)
    pendingDest, pendingOrigin = nil, nil
    self.currentFlight = ctx
    if self.db.enabled then
        self:RunFlight(ctx, false)
    end
end

function FN:OnFlightEnd()
    self.onTaxi = false
    self.currentFlight = nil
    self.flightToken = self.flightToken + 1 -- cancels pending/repeating notifications
end

local watcher = CreateFrame("Frame")
local elapsedAcc = 0
watcher:SetScript("OnUpdate", function(_, elapsed)
    if not FN.db then return end
    elapsedAcc = elapsedAcc + elapsed
    if elapsedAcc < 0.2 then return end
    elapsedAcc = 0
    local now = UnitOnTaxi("player") and true or false
    if now ~= FN.onTaxi then
        if now then FN:OnFlightStart() else FN:OnFlightEnd() end
    end
end)

watcher:RegisterEvent("ADDON_LOADED")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        FN:InitDB()
        if FN.InitDisplay then FN:InitDisplay() end
        if FN.InitOptionsPanel then FN:InitOptionsPanel() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Don't fire for a flight already in progress after /reload or a loading screen.
        FN.onTaxi = UnitOnTaxi("player") and true or false
    end
end)

---------------------------------------------------------------------------
-- Testing helpers
---------------------------------------------------------------------------

function FN:TestNotification(n)
    -- Shown immediately (ignoring delay) so the preview is instant.
    local ctx = self.currentFlight or self:BuildContext("Ironforge", "Stormwind")
    self:ShowNotification(n, ctx)
end

function FN:SimulateFlight()
    local ctx = self:BuildContext("Ironforge", "Stormwind")
    local picks = self:RunFlight(ctx, true)
    if #picks == 0 then
        self:Print("Simulated flight: nothing selected (mode: " .. self.db.mode .. ").")
    else
        local names = {}
        for _, n in ipairs(picks) do names[#names + 1] = n.name .. " (#" .. n.id .. ")" end
        self:Print("Simulated flight: " .. table.concat(names, ", "))
    end
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function ModeByName(name)
    for _, m in ipairs(FN.MODES) do
        if m.value == name then return m end
    end
end
FN.ModeByName = ModeByName

local HELP = {
    "/fn - open the configuration window",
    "/fn on | off - enable or disable notifications",
    "/fn mode all|random|probability|cycle|sequence",
    "/fn seq 1,2,1,3 - set the custom sequence (notification IDs)",
    "/fn chance <0-100> - chance that a flight shows anything",
    "/fn list - list notifications and whether they're eligible right now",
    "/fn test [id] - preview one notification",
    "/fn sim - simulate a flight start with the current settings",
    "/fn unlock | lock - move the alert position",
    "/fn reset - restore default settings",
}

SLASH_FLIGHTNOTIFY1 = "/flightnotify"
SLASH_FLIGHTNOTIFY2 = "/fn"
SlashCmdList.FLIGHTNOTIFY = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "" or cmd == "config" or cmd == "options" then
        FN:ToggleConfig()
    elseif cmd == "on" or cmd == "off" then
        FN.db.enabled = (cmd == "on")
        FN:Print("Notifications " .. (FN.db.enabled and "enabled." or "disabled."))
    elseif cmd == "mode" then
        local m = ModeByName(rest:lower())
        if m then
            FN.db.mode = m.value
            FN:Print("Mode: " .. m.text .. " - " .. m.desc)
        else
            FN:Print("Unknown mode. Use: all, random, probability, cycle, sequence")
        end
    elseif cmd == "seq" or cmd == "sequence" then
        FN.db.sequence = FN.ParseIdList(rest)
        FN.char.sequencePos = 1
        FN:Print("Sequence: " .. (#FN.db.sequence > 0 and table.concat(FN.db.sequence, ", ") or "(empty)"))
    elseif cmd == "chance" then
        local v = tonumber(rest)
        if v then FN.db.flightChance = math.max(0, math.min(100, v)) end
        FN:Print("Flight chance: " .. FN.db.flightChance .. "%")
    elseif cmd == "list" then
        local ctx = FN.currentFlight or FN:BuildContext()
        for _, n in ipairs(FN.db.notifications) do
            local ok, why = FN:CheckConditions(n, ctx)
            local state = not n.enabled and "|cff888888disabled|r"
                or ok and "|cff00ff00eligible|r" or ("|cffff5555blocked: " .. why .. "|r")
            FN:Print(("#%d %s - %s"):format(n.id, n.name, state))
        end
    elseif cmd == "test" then
        local id = tonumber(rest)
        local n = id and FN:GetNotification(id)
        if not n then
            local picks = FN:Choose(FN:BuildContext("Ironforge", "Stormwind"), true)
            n = picks[1] or FN.db.notifications[1]
        end
        if n then FN:TestNotification(n) else FN:Print("No notifications defined.") end
    elseif cmd == "sim" or cmd == "simulate" then
        FN:SimulateFlight()
    elseif cmd == "unlock" or cmd == "lock" then
        FN:SetAnchorUnlocked(cmd == "unlock")
    elseif cmd == "reset" then
        FN:InitDB(true)
        if FN.RefreshConfig then FN:RefreshConfig() end
        FN:Print("Settings reset to defaults.")
    else
        for _, line in ipairs(HELP) do FN:Print(line) end
    end
end
