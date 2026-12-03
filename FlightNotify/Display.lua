-- FlightNotify: alert display (popup boxes, raid-warning text, chat, sound).
local _, ns = ...
local FN = ns.FN

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local MAX_ALERTS = 4
local ALERT_WIDTH = 380

-- name shown in the UI -> SOUNDKIT key (with numeric fallback for old clients)
FN.SOUNDS = {
    { value = "NONE",                 text = "None" },
    { value = "RAID_WARNING",         text = "Raid Warning",  id = 8959 },
    { value = "READY_CHECK",          text = "Ready Check",   id = 8960 },
    { value = "TELL_MESSAGE",         text = "Whisper",       id = 3081 },
    { value = "ALARM_CLOCK_WARNING_3",text = "Alarm Clock",   id = 12889 },
    { value = "UI_BNET_TOAST",        text = "Toast",         id = 18019 },
    { value = "IG_QUEST_LIST_COMPLETE", text = "Quest Complete", id = 619 },
}

function FN:PlayNotificationSound(key)
    if not key or key == "NONE" then return end
    local id = SOUNDKIT and SOUNDKIT[key]
    if not id then
        for _, s in ipairs(self.SOUNDS) do
            if s.value == key then id = s.id break end
        end
    end
    if id then pcall(PlaySound, id, "Master") end
end

---------------------------------------------------------------------------
-- Anchor (movable)
---------------------------------------------------------------------------

local anchor, alerts = nil, {}

local function SavePosition()
    local point, _, relPoint, x, y = anchor:GetPoint(1)
    FN.db.alertPoint = { point, "UIParent", relPoint, x, y }
end

local function RestorePosition()
    anchor:ClearAllPoints()
    local p = FN.db.alertPoint
    anchor:SetPoint(p[1] or "TOP", UIParent, p[3] or "TOP", p[4] or 0, p[5] or -140)
    anchor:SetScale(FN.db.alertScale or 1)
end
FN.RestoreAlertPosition = function() if anchor then RestorePosition() end end

function FN:SetAnchorUnlocked(unlocked)
    if not anchor then return end
    anchor.unlocked = unlocked
    if unlocked then
        anchor.bg:Show()
        anchor.label:Show()
        anchor:EnableMouse(true)
        self:Print("Alert position unlocked - drag the blue box, then type /fn lock.")
    else
        anchor.bg:Hide()
        anchor.label:Hide()
        anchor:EnableMouse(false)
        self:Print("Alert position locked.")
    end
end

---------------------------------------------------------------------------
-- Alert boxes
---------------------------------------------------------------------------

local function Relayout()
    local prev
    for _, f in ipairs(alerts) do
        if f:IsShown() then
            f:ClearAllPoints()
            if prev then
                f:SetPoint("TOP", prev, "BOTTOM", 0, -6)
            else
                f:SetPoint("TOP", anchor, "TOP", 0, 0)
            end
            prev = f
        end
    end
end

local function HideAlert(f)
    f.remaining = nil
    f:SetScript("OnUpdate", nil)
    f:Hide()
    f:SetAlpha(1)
    Relayout()
end

local FADE_TIME = 1.0

local function AlertOnUpdate(f, elapsed)
    if not f.remaining then return end
    f.remaining = f.remaining - elapsed
    if f.remaining <= 0 then
        HideAlert(f)
    elseif f.remaining < FADE_TIME then
        f:SetAlpha(f.remaining / FADE_TIME)
    end
end

local function CreateAlert(i)
    local f = CreateFrame("Frame", "FlightNotifyAlert" .. i, UIParent, BACKDROP_TEMPLATE)
    f:SetSize(ALERT_WIDTH, 70)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.05, 0.05, 0.1, 0.92)
    end

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("TOPLEFT", 12, -12)
    f.icon:SetTexture("Interface\\Icons\\Ability_Mount_Wyvern_01")

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, 0)
    f.title:SetWidth(ALERT_WIDTH - 86)
    f.title:SetJustifyH("LEFT")

    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    f.text:SetWidth(ALERT_WIDTH - 72)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    if f.text.SetWordWrap then f.text:SetWordWrap(true) end

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    close:SetScript("OnClick", function() HideAlert(f) end)

    -- Click anywhere on the alert to dismiss it.
    f:EnableMouse(true)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" or button == "RightButton" then HideAlert(f) end
    end)
    f:Hide()
    return f
end

local function AcquireAlert()
    for _, f in ipairs(alerts) do
        if not f:IsShown() then return f end
    end
    -- all busy: recycle the oldest
    local oldest = table.remove(alerts, 1)
    table.insert(alerts, oldest)
    HideAlert(oldest)
    return oldest
end

function FN:ShowAlert(title, text, color, duration)
    local f = AcquireAlert()
    -- move to the end so newest shows at the bottom of the stack
    for i, a in ipairs(alerts) do
        if a == f then table.remove(alerts, i) break end
    end
    table.insert(alerts, f)

    f.title:SetText(title or "")
    f.title:SetTextColor(color.r or 1, color.g or 0.82, color.b or 0)
    f.text:SetText(text or "")
    local h = 12 + (f.title:GetStringHeight() or 16) + 4 + (f.text:GetStringHeight() or 14) + 14
    f:SetHeight(math.max(60, h))
    f:SetAlpha(1)
    f:Show()
    duration = tonumber(duration) or 0
    if duration > 0 then
        f.remaining = duration
        f:SetScript("OnUpdate", AlertOnUpdate)
    else
        f.remaining = nil
        f:SetScript("OnUpdate", nil)
    end
    Relayout()
end

---------------------------------------------------------------------------
-- Entry point used by Core
---------------------------------------------------------------------------

function FN:ShowNotification(n, ctx)
    local title = (n.title and n.title ~= "") and n.title or n.name
    title = self:FormatText(title, ctx)
    local text = self:FormatText(n.text, ctx)
    local color = n.color or { r = 1, g = 0.82, b = 0 }

    if n.showAlert then
        self:ShowAlert(title, text, color, n.duration)
    end
    if n.showRaidWarning and RaidNotice_AddMessage and RaidWarningFrame then
        local info = { r = color.r, g = color.g, b = color.b }
        RaidNotice_AddMessage(RaidWarningFrame, title .. (text ~= "" and (": " .. text) or ""), info)
    end
    if n.showChat then
        local hex = ("|cff%02x%02x%02x"):format((color.r or 1) * 255, (color.g or 1) * 255, (color.b or 1) * 255)
        DEFAULT_CHAT_FRAME:AddMessage(hex .. "[" .. title .. "]|r " .. text)
    end
    self:PlayNotificationSound(n.sound)
end

function FN:InitDisplay()
    anchor = CreateFrame("Frame", "FlightNotifyAnchor", UIParent)
    anchor:SetSize(ALERT_WIDTH, 60)
    anchor:SetFrameStrata("DIALOG")
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    anchor:RegisterForDrag("LeftButton")
    anchor:SetScript("OnDragStart", anchor.StartMoving)
    anchor:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    anchor.bg = anchor:CreateTexture(nil, "BACKGROUND")
    anchor.bg:SetAllPoints()
    anchor.bg:SetColorTexture(0.1, 0.4, 0.9, 0.5)
    anchor.label = anchor:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    anchor.label:SetPoint("CENTER")
    anchor.label:SetText("FlightNotify alerts\n(drag me, /fn lock when done)")
    anchor.bg:Hide()
    anchor.label:Hide()
    anchor:EnableMouse(false)
    RestorePosition()

    for i = 1, MAX_ALERTS do
        alerts[i] = CreateAlert(i)
    end
end
