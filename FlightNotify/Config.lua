-- FlightNotify: configuration window.
local _, ns = ...
local FN = ns.FN

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local ROW_HEIGHT, NUM_ROWS = 22, 17

local frame            -- main config window
local editor           -- right-hand editor container
local selectedId       -- id of the notification being edited
local refreshers = {}  -- functions that push saved values into widgets

local COLORS = {
    { value = "gold",   text = "Gold",   r = 1,    g = 0.82, b = 0 },
    { value = "white",  text = "White",  r = 1,    g = 1,    b = 1 },
    { value = "red",    text = "Red",    r = 1,    g = 0.25, b = 0.25 },
    { value = "orange", text = "Orange", r = 1,    g = 0.55, b = 0.1 },
    { value = "green",  text = "Green",  r = 0.3,  g = 1,    b = 0.3 },
    { value = "blue",   text = "Blue",   r = 0.35, g = 0.7,  b = 1 },
    { value = "purple", text = "Purple", r = 0.8,  g = 0.45, b = 1 },
}

local function Sel()
    if not selectedId then return nil end
    return FN:GetNotification(selectedId) -- returns notification, index
end

local function Cond()
    local n = Sel()
    return n and n.conditions
end

-- Commit whatever edit box currently has keyboard focus.
local function CommitFocus()
    local f = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if f and f.isFlightNotifyEdit then f:ClearFocus() end
end

local function TextFor(options, value)
    for _, o in ipairs(options) do
        if o.value == value then return o.text end
    end
    return tostring(value or "")
end

---------------------------------------------------------------------------
-- Widget helpers
---------------------------------------------------------------------------

local function Label(parent, text, x, y, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

local function Tooltip(widget, text)
    if not text then return end
    widget:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    widget:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function MakeCheck(parent, label, x, y, get, set, tip)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", x, y)
    cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 1, 1)
    cb.label:SetText(label)
    cb:SetHitRectInsets(0, -cb.label:GetStringWidth() - 4, 0, 0)
    cb:SetScript("OnClick", function(self)
        CommitFocus()
        set(self:GetChecked() and true or false)
        FN:RefreshConfig()
    end)
    Tooltip(cb, tip)
    refreshers[#refreshers + 1] = function() cb:SetChecked(get() and true or false) end
    return cb
end

local function MakeEdit(parent, label, x, y, width, get, set, opts)
    opts = opts or {}
    if label then Label(parent, label, x, y) end
    local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    eb.isFlightNotifyEdit = true
    eb:SetSize(width, 20)
    eb:SetPoint("TOPLEFT", x + 6, y - 13)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(opts.maxLetters or 255)

    local function load()
        local v = get()
        eb:SetText(v ~= nil and tostring(v) or "")
        eb:SetCursorPosition(0)
    end
    eb:SetScript("OnEditFocusLost", function(self)
        if self.cancelled then
            self.cancelled = nil
            load()
            return
        end
        local v = self:GetText()
        if opts.numeric then
            v = tonumber(v)
            if not v then load() return end
            if opts.min then v = math.max(opts.min, v) end
            if opts.max then v = math.min(opts.max, v) end
        end
        set(v)
        FN:RefreshConfig()
    end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self)
        self.cancelled = true
        self:ClearFocus()
    end)
    eb:SetScript("OnTabPressed", function(self) self:ClearFocus() end)
    Tooltip(eb, opts.tip)
    refreshers[#refreshers + 1] = function()
        if not eb:HasFocus() then load() end
    end
    return eb
end

local dropdownCount = 0

local function CloseMenus()
    if CloseDropDownMenus then CloseDropDownMenus() end
end

-- Choose the newest menu system the client offers:
--   MenuUtil (modern client, e.g. Forever / Retail) -> UIDropDownMenu (older clients) -> cycling button.
local function MakeDropdown(parent, label, x, y, width, options, get, set, tip)
    dropdownCount = dropdownCount + 1
    if label then Label(parent, label, x, y) end

    local function choose(value)
        set(value)
        FN:RefreshConfig()
    end

    if (MenuUtil and MenuUtil.CreateContextMenu) or not UIDropDownMenu_Initialize then
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(width + 20, 22)
        b:SetPoint("TOPLEFT", x, y - 13)
        b.arrow = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.arrow:SetPoint("RIGHT", -6, 0)
        b.arrow:SetText("v")
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(self, button)
            CommitFocus()
            if MenuUtil and MenuUtil.CreateContextMenu then
                MenuUtil.CreateContextMenu(self, function(_, root)
                    for _, o in ipairs(options) do
                        root:CreateRadio(o.text,
                            function() return get() == o.value end,
                            function() choose(o.value) end)
                    end
                end)
                return
            end
            -- No menu API at all: left-click cycles forward, right-click backward.
            local cur = 1
            for i, o in ipairs(options) do
                if o.value == get() then cur = i end
            end
            local step = (button == "RightButton") and -1 or 1
            choose(options[((cur - 1 + step) % #options) + 1].value)
        end)
        Tooltip(b, tip)
        refreshers[#refreshers + 1] = function() b:SetText(TextFor(options, get())) end
        return b
    end

    local dd = CreateFrame("Frame", "FlightNotifyDropDown" .. dropdownCount, parent, "UIDropDownMenuTemplate")
    dd:SetPoint("TOPLEFT", x - 16, y - 10)
    UIDropDownMenu_SetWidth(dd, width)
    UIDropDownMenu_Initialize(dd, function(_, level)
        for _, o in ipairs(options) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = o.text
            info.value = o.value
            info.checked = (get() == o.value)
            info.func = function() choose(o.value) end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
    Tooltip(dd, tip)
    refreshers[#refreshers + 1] = function()
        UIDropDownMenu_SetText(dd, TextFor(options, get()))
    end
    return dd
end

local function MakeButton(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", function()
        CommitFocus()
        onClick()
        FN:RefreshConfig()
    end)
    return b
end

---------------------------------------------------------------------------
-- Notification list
---------------------------------------------------------------------------

local list = {}

local function UpdateList()
    local items = FN.db.notifications
    local offset
    if list.scroll then
        offset = FauxScrollFrame_GetOffset(list.scroll)
    else
        list.offset = math.max(0, math.min(list.offset or 0, #items - NUM_ROWS))
        offset = list.offset
    end
    local ctx = FN.currentFlight or FN:BuildContext()
    for i = 1, NUM_ROWS do
        local row = list.rows[i]
        local n = items[i + offset]
        if n then
            row.id = n.id
            local ok = FN:CheckConditions(n, ctx)
            local dot = not n.enabled and "|cff666666o|r " or ok and "|cff00ff00o|r " or "|cffff4444o|r "
            row.text:SetText(dot .. "#" .. n.id .. "  " .. (n.name or ""))
            if n.enabled then row.text:SetTextColor(1, 1, 1) else row.text:SetTextColor(0.5, 0.5, 0.5) end
            if n.id == selectedId then row.sel:Show() else row.sel:Hide() end
            row:Show()
        else
            row.id = nil
            row:Hide()
        end
    end
    if list.scroll then FauxScrollFrame_Update(list.scroll, #items, NUM_ROWS, ROW_HEIGHT) end
end

local function BuildList(parent, x, y, width)
    local box = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    box:SetPoint("TOPLEFT", x, y)
    box:SetSize(width, NUM_ROWS * ROW_HEIGHT + 10)
    if box.SetBackdrop then
        box:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        box:SetBackdropColor(0, 0, 0, 0.5)
    end

    -- Old-style FauxScrollFrame where available; otherwise scroll with the mouse wheel.
    local ok, scroll = false, nil
    if FauxScrollFrame_Update and FauxScrollFrame_GetOffset and FauxScrollFrame_OnVerticalScroll then
        ok, scroll = pcall(CreateFrame, "ScrollFrame", "FlightNotifyListScroll", box, "FauxScrollFrameTemplate")
    end
    if ok and scroll then
        list.scroll = scroll
        scroll:SetPoint("TOPLEFT", 4, -5)
        scroll:SetPoint("BOTTOMRIGHT", -26, 5)
        scroll:SetScript("OnVerticalScroll", function(self, offset)
            FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, UpdateList)
        end)
    else
        box:EnableMouseWheel(true)
        box:SetScript("OnMouseWheel", function(_, delta)
            list.offset = (list.offset or 0) - delta
            UpdateList()
        end)
    end

    list.rows = {}
    for i = 1, NUM_ROWS do
        local row = CreateFrame("Button", nil, box)
        row:SetSize(width - 30, ROW_HEIGHT)
        row:SetPoint("TOPLEFT", 5, -5 - (i - 1) * ROW_HEIGHT)
        row.sel = row:CreateTexture(nil, "BACKGROUND")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(0.2, 0.5, 1, 0.35)
        row.sel:Hide()
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 4, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row:SetScript("OnClick", function(self)
            CommitFocus()
            selectedId = self.id
            CloseMenus()
            FN:RefreshConfig()
        end)
        list.rows[i] = row
    end
    return box
end

local function MoveSelected(delta)
    local n, i = Sel()
    if not n then return end
    local items = FN.db.notifications
    local j = i + delta
    if j < 1 or j > #items then return end
    items[i], items[j] = items[j], items[i]
end

---------------------------------------------------------------------------
-- Editor (right side)
---------------------------------------------------------------------------

local function BuildEditor(parent, x, y)
    editor = CreateFrame("Frame", nil, parent)
    editor:SetPoint("TOPLEFT", x, y)
    editor:SetSize(520, 470)

    local function nGet(key) return function() local n = Sel() return n and n[key] end end
    local function nSet(key) return function(v) local n = Sel() if n then n[key] = v end end end
    local function cGet(key) return function() local c = Cond() return c and c[key] end end
    local function cSet(key) return function(v) local c = Cond() if c then c[key] = v end end end

    -- Identity
    MakeEdit(editor, "Name", 0, 0, 200, nGet("name"), nSet("name"))
    MakeEdit(editor, "Title (blank = name)", 225, 0, 160, nGet("title"), nSet("title"))
    MakeCheck(editor, "Enabled", 405, -12, nGet("enabled"), nSet("enabled"))

    MakeEdit(editor, "Message   (placeholders: {player} {dest} {origin} {zone} {time} {flights})",
        0, -40, 505, nGet("text"), nSet("text"))

    -- Timing / selection
    MakeEdit(editor, "Delay (s)", 0, -80, 55, nGet("delay"), nSet("delay"),
        { numeric = true, min = 0, tip = "Seconds after takeoff before the notification appears." })
    MakeEdit(editor, "Repeat every (s)", 85, -80, 55, nGet("repeatEvery"), nSet("repeatEvery"),
        { numeric = true, min = 0, tip = "0 = show once. Otherwise show again every N seconds until you land." })
    MakeEdit(editor, "Max repeats", 190, -80, 55, nGet("maxRepeats"), nSet("maxRepeats"),
        { numeric = true, min = 0, tip = "How many extra times to repeat. 0 = until you land." })
    MakeEdit(editor, "Chance %", 275, -80, 55, nGet("chance"), nSet("chance"),
        { numeric = true, min = 0, max = 100, tip = "Used by the 'Set probability' mode: chance this notification shows on a flight." })
    MakeEdit(editor, "Weight", 355, -80, 55, nGet("weight"), nSet("weight"),
        { numeric = true, min = 0, tip = "Used by the 'Random (weighted)' mode: higher = picked more often." })
    MakeEdit(editor, "Duration (s)", 435, -80, 55, nGet("duration"), nSet("duration"),
        { numeric = true, min = 0, tip = "How long the popup stays on screen. 0 = until you click it." })

    -- Output
    Label(editor, "Show as", 0, -122)
    MakeCheck(editor, "Popup", 0, -136, nGet("showAlert"), nSet("showAlert"))
    MakeCheck(editor, "Raid warning", 70, -136, nGet("showRaidWarning"), nSet("showRaidWarning"))
    MakeCheck(editor, "Chat", 175, -136, nGet("showChat"), nSet("showChat"))
    MakeDropdown(editor, "Sound", 240, -122, 110, FN.SOUNDS, nGet("sound"), function(v)
        nSet("sound")(v)
        FN:PlayNotificationSound(v)
    end)
    MakeDropdown(editor, "Color", 395, -122, 80, COLORS, function()
        local n = Sel()
        if not n or not n.color then return end
        for _, c in ipairs(COLORS) do
            if math.abs(c.r - n.color.r) < 0.01 and math.abs(c.g - n.color.g) < 0.01
                and math.abs(c.b - n.color.b) < 0.01 then return c.value end
        end
        return "custom"
    end, function(v)
        local n = Sel()
        for _, c in ipairs(COLORS) do
            if c.value == v and n then n.color = { r = c.r, g = c.g, b = c.b } end
        end
    end)

    -- Conditions
    local hdr = Label(editor, "Conditions (all must pass for this notification to be eligible)", 0, -180, "GameFontNormal")
    hdr:SetTextColor(0.4, 0.8, 1)

    MakeDropdown(editor, "Group", 0, -200, 140, FN.GROUP_OPTIONS, cGet("group"), cSet("group"))
    MakeEdit(editor, "Min level", 200, -200, 45, cGet("minLevel"), cSet("minLevel"),
        { numeric = true, min = 0, tip = "0 = no minimum." })
    MakeEdit(editor, "Max level", 270, -200, 45, cGet("maxLevel"), cSet("maxLevel"),
        { numeric = true, min = 0, tip = "0 = no maximum." })

    MakeCheck(editor, "Only between", 0, -252, cGet("useTime"), cSet("useTime"),
        "Only show during this time window. If start is later than end the window wraps past midnight (e.g. 22:00 - 06:00).")
    MakeEdit(editor, nil, 105, -239, 45, cGet("timeStart"), function(v)
        if FN.ParseTime(v) then cSet("timeStart")(v) else FN:Print("Use HH:MM (24h), e.g. 09:30") end
    end, { tip = "Start time, HH:MM (24h)." })
    Label(editor, "and", 165, -257, "GameFontHighlightSmall")
    MakeEdit(editor, nil, 190, -239, 45, cGet("timeEnd"), function(v)
        if FN.ParseTime(v) then cSet("timeEnd")(v) else FN:Print("Use HH:MM (24h), e.g. 17:00") end
    end, { tip = "End time, HH:MM (24h)." })
    MakeDropdown(editor, nil, 260, -238, 150, FN.TIME_SOURCES, cGet("timeSource"), cSet("timeSource"))

    Label(editor, "Days (none checked = every day)", 0, -284)
    for i, day in ipairs(FN.DAY_NAMES) do
        MakeCheck(editor, day, (i - 1) * 62, -298,
            function() local c = Cond() return c and c.days and c.days[i] end,
            function(v) local c = Cond() if c then c.days[i] = v or nil end end)
    end

    MakeEdit(editor, "Destination contains", 0, -334, 230, cGet("destination"), cSet("destination"),
        { tip = "Comma-separated words, e.g. 'Ironforge, Menethil'. Empty = any destination." })
    MakeEdit(editor, "Origin contains", 260, -334, 230, cGet("origin"), cSet("origin"),
        { tip = "Comma-separated words matched against the flight master you leave from. Empty = anywhere." })

    editor.status = Label(editor, "", 0, -380, "GameFontHighlightSmall")
    editor.status:SetWidth(505)

    local preview = MakeButton(editor, "Preview", 90, function()
        local n = Sel()
        if n then FN:TestNotification(n) end
    end)
    preview:SetPoint("TOPLEFT", 0, -405)

    refreshers[#refreshers + 1] = function()
        local n = Sel()
        if not n then
            editor:Hide()
            return
        end
        editor:Show()
        local ok, why = FN:CheckConditions(n, FN.currentFlight or FN:BuildContext())
        if not n.enabled then
            editor.status:SetText("|cff888888This notification is disabled.|r")
        elseif ok then
            editor.status:SetText("|cff00ff00Eligible right now|r (group: " .. FN.GetGroupState() .. ")")
        else
            editor.status:SetText("|cffff5555Not eligible right now - blocked by " .. why .. ".|r")
        end
    end
end

---------------------------------------------------------------------------
-- Main window
---------------------------------------------------------------------------

local function SequenceStatus()
    local seq = FN.db.sequence
    if FN.db.mode ~= "sequence" then return "" end
    if #seq == 0 then return "|cffff5555Sequence is empty - enter notification IDs.|r" end
    local pos = FN.char.sequencePos or 1
    if pos > #seq then
        return FN.db.sequenceLoop and "Next: step 1/" .. #seq or "|cffffaa00Sequence finished (loop off).|r"
    end
    local n = FN:GetNotification(seq[pos])
    return ("Next: step %d/%d (%s)"):format(pos, #seq, n and n.name or ("|cffff5555#" .. seq[pos] .. " missing|r"))
end

local function BuildFrame()
    local ok, f = pcall(CreateFrame, "Frame", "FlightNotifyConfig", UIParent, "BasicFrameTemplateWithInset")
    if not ok then
        f = CreateFrame("Frame", "FlightNotifyConfig", UIParent, BACKDROP_TEMPLATE)
        if f.SetBackdrop then
            f:SetBackdrop({
                bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile = true, tileSize = 32, edgeSize = 32,
                insets = { left = 11, right = 12, top = 12, bottom = 11 },
            })
        end
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
    end
    frame = f
    f:SetSize(790, 640)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnHide", function() CommitFocus() CloseMenus() end)
    f:Hide()
    tinsert(UISpecialFrames, "FlightNotifyConfig")

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -6)
    title:SetText("FlightNotify " .. FN.VERSION)

    local db = function() return FN.db end

    -- General settings ------------------------------------------------------
    MakeCheck(f, "Enable FlightNotify", 16, -36,
        function() return db().enabled end, function(v) db().enabled = v end)

    MakeDropdown(f, "Selection mode (per flight)", 190, -30, 150, FN.MODES,
        function() return db().mode end, function(v) db().mode = v end)

    MakeEdit(f, "Flight chance %", 385, -30, 50,
        function() return db().flightChance end, function(v) db().flightChance = v end,
        { numeric = true, min = 0, max = 100, tip = "Chance that a flight shows anything at all, applied before the selection mode." })

    local sim = MakeButton(f, "Simulate flight", 120, function() FN:SimulateFlight() end)
    sim:SetPoint("TOPLEFT", 470, -40)
    Tooltip(sim, "Runs the selection exactly as a real takeoff would (advancing cycle/sequence), ignoring Flight chance.")

    local unlock = MakeButton(f, "Move alerts", 100, function()
        local a = _G.FlightNotifyAnchor
        FN:SetAnchorUnlocked(not (a and a.unlocked))
    end)
    unlock:SetPoint("TOPLEFT", 600, -40)

    f.modeDesc = Label(f, "", 18, -68, "GameFontHighlightSmall")
    f.modeDesc:SetWidth(750)

    MakeEdit(f, "Custom sequence (notification IDs, in order)", 16, -88, 260,
        function() return table.concat(db().sequence, ", ") end,
        function(v)
            db().sequence = FN.ParseIdList(v)
            FN.char.sequencePos = 1
        end,
        { tip = "Example: 1, 2, 1, 3 - each flight advances one step. IDs are shown in the list as #N." })
    MakeCheck(f, "Loop", 290, -99,
        function() return db().sequenceLoop end, function(v) db().sequenceLoop = v end,
        "Start over from step 1 after the last step.")
    MakeCheck(f, "Skip ineligible steps", 350, -99,
        function() return db().sequenceSkipIneligible end, function(v) db().sequenceSkipIneligible = v end,
        "If a step's conditions fail, jump to the next eligible step. Otherwise that flight shows nothing and the step is consumed.")
    local restart = MakeButton(f, "Restart", 70, function()
        FN.char.sequencePos = 1
        FN.char.cycleLastId = 0
    end)
    restart:SetPoint("TOPLEFT", 510, -100)
    Tooltip(restart, "Reset the sequence and cycle position to the start.")
    f.seqStatus = Label(f, "", 590, -105, "GameFontHighlightSmall")

    -- Divider
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", 14, -132)
    line:SetPoint("TOPRIGHT", -14, -132)
    line:SetHeight(1)

    -- List + list buttons ---------------------------------------------------
    Label(f, "Notifications", 16, -140, "GameFontNormal")
    local listBox = BuildList(f, 14, -158, 220)

    local add = MakeButton(f, "Add", 70, function()
        selectedId = FN:NewNotification().id
    end)
    add:SetPoint("TOPLEFT", listBox, "BOTTOMLEFT", 0, -6)

    local copy = MakeButton(f, "Copy", 70, function()
        local n = Sel()
        if not n then return end
        local c = FN.CopyTable(n)
        c.id = FN.db.nextId
        FN.db.nextId = FN.db.nextId + 1
        c.name = n.name .. " (copy)"
        table.insert(FN.db.notifications, c)
        selectedId = c.id
    end)
    copy:SetPoint("LEFT", add, "RIGHT", 5, 0)

    local del = MakeButton(f, "Delete", 70, function()
        local n, i = Sel()
        if not n then return end
        FN:DeleteNotification(n.id)
        local items = FN.db.notifications
        local nxt = items[i] or items[i - 1]
        selectedId = nxt and nxt.id
    end)
    del:SetPoint("LEFT", copy, "RIGHT", 5, 0)

    local up = MakeButton(f, "Move up", 107, function() MoveSelected(-1) end)
    up:SetPoint("TOPLEFT", add, "BOTTOMLEFT", 0, -4)
    local down = MakeButton(f, "Move down", 107, function() MoveSelected(1) end)
    down:SetPoint("LEFT", up, "RIGHT", 6, 0)

    local legend = Label(f, "|cff00ff00o|r eligible now  |cffff4444o|r blocked  |cff666666o|r disabled",
        16, 0, "GameFontHighlightSmall")
    legend:ClearAllPoints()
    legend:SetPoint("TOPLEFT", up, "BOTTOMLEFT", 2, -8)

    -- Editor ---------------------------------------------------------------
    BuildEditor(f, 255, -140)

    refreshers[#refreshers + 1] = function()
        local m = FN.ModeByName(FN.db.mode)
        f.modeDesc:SetText(m and ("|cffaaaaaa" .. m.desc .. "|r") or "")
        f.seqStatus:SetText(SequenceStatus())
        UpdateList()
    end
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

function FN:RefreshConfig()
    if not frame or not frame:IsShown() then return end
    if selectedId and not self:GetNotification(selectedId) then selectedId = nil end
    for _, fn in ipairs(refreshers) do fn() end
end

function FN:ToggleConfig(forceShow)
    if not frame then BuildFrame() end
    if frame:IsShown() and not forceShow then
        frame:Hide()
        return
    end
    if not selectedId and self.db.notifications[1] then
        selectedId = self.db.notifications[1].id
    end
    frame:Show()
    self:RefreshConfig()
end

-- Small page in the game's Interface/AddOns options that opens the window.
function FN:InitOptionsPanel()
    local panel = CreateFrame("Frame")
    panel.name = "FlightNotify"
    local t = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 16, -16)
    t:SetText("FlightNotify")
    local d = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -8)
    d:SetWidth(560)
    d:SetJustifyH("LEFT")
    d:SetText("Custom notifications when you take a flight path. Type /fn for the settings window or /fn help for commands.")
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(200, 26)
    b:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, -16)
    b:SetText("Open FlightNotify settings")
    b:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        if InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then HideUIPanel(InterfaceOptionsFrame) end
        if GameMenuFrame and GameMenuFrame:IsShown() then HideUIPanel(GameMenuFrame) end
        FN:ToggleConfig(true)
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, "FlightNotify")
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end
