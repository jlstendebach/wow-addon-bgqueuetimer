-- The invite bar: how long is left to enter a battleground, draining as it
-- runs out. It hangs just below the game's "Your Battleground is ready!"
-- window (PVPReadyDialog, from Blizzard_LFGUtil) while that's open, and
-- moves to the top of the screen, where the game puts its own battleground
-- timers, when the window is closed with the invite still up.
--
-- It looks like the game's battleground start timer (StartTimerBar in
-- Blizzard_FrameXML/Timer.xml): the same size, bar texture, red, black
-- backing, cast-bar border and font. Built from those parts rather than from
-- that template, whose scripts expect the game's own timer data.
--
-- The bar is a frame of our own (parented to UIParent), only anchored to the
-- game's window. In that window there's just an empty, sizeless frame of
-- ours, to hear it open and close. Nothing of the window itself is changed:
-- its Enter button accepts the port (AcceptBattlefieldPort), and anything of
-- ours it read could taint that click and get it blocked. Its activeIndex
-- (which queue it shows) is only read. The game's code this relies on is
-- listed in docs/architecture.md.

local _, ns = ...
local BgQueueTimer = ns.BgQueueTimer
local Events = BgQueueTimer.Events
local Invites = BgQueueTimer.Invites
local L = BgQueueTimer.L

local ReadyBar = {}
BgQueueTimer.ReadyBar = ReadyBar

-- StartTimerBar's measurements.
local FRAME_WIDTH, FRAME_HEIGHT = 206, 26
local BAR_WIDTH, BAR_HEIGHT = 195, 13
-- Where it goes: under the window, a little apart; at the top of the screen,
-- where the game's start timers are (155 down, then 24 more for each).
local BELOW_WINDOW = -4
local TOP, TOP_STEP = -155, 24
local CHECK_EVERY = 0.5    -- seconds between readings of the game's time left

local dialog              -- the game's window, once it exists
local frame, bar, text
local expiresAt           -- the invite shown, from Invites
local placedTarget, placedY  -- where it's anchored now, so it's re-anchored only on a change
local nextCheck = 0
local shownSecond         -- the whole second the text says, redrawn when it changes

-- The game's own start timers showing now (TimerTracker, read only), so a
-- bar at the top of the screen goes below them rather than over them.
local function GameTimersShown()
    local count = 0
    for _, timer in ipairs(TimerTracker and TimerTracker.timerList or {}) do
        if not timer.isFree and timer:IsShown() then
            count = count + 1
        end
    end
    return count
end

local function Place(underWindow)
    local target = underWindow and dialog or UIParent
    local y = underWindow and BELOW_WINDOW or TOP - TOP_STEP * GameTimersShown()
    if placedTarget == target and placedY == y then
        return
    end
    placedTarget, placedY = target, y
    frame:ClearAllPoints()
    frame:SetPoint("TOP", target, underWindow and "BOTTOM" or "TOP", 0, y)
end

local function Draw()
    if expiresAt == nil then
        return
    end
    local left = math.max(0, expiresAt - GetTime())
    bar:SetValue(left)
    local second = math.ceil(left)
    if second ~= shownSecond then
        shownSecond = second
        text:SetText(string.format(L.EXPIRES_IN, BgQueueTimer.FormatTime(left)))
    end
end

-- Which invite to show, and where: the window's own while it's open,
-- otherwise the one that runs out first. Read a few times a second, which
-- also follows the window when it switches to another queue's invite.
local function Check()
    nextCheck = GetTime() + CHECK_EVERY
    local length, underWindow
    expiresAt = nil
    if dialog ~= nil and dialog:IsShown() then
        expiresAt, length = Invites.Get(dialog.activeIndex)
        underWindow = expiresAt ~= nil
    end
    if not underWindow then
        local _
        _, expiresAt, length = Invites.Soonest()
    end
    if expiresAt == nil then
        bar:Hide()
        return
    end
    Place(underWindow)
    bar:SetMinMaxValues(0, length)
    bar:Show()
    shownSecond = nil
    Draw()
end

-- Shown while any queue has an invite up (its time known or not), so it
-- runs only then; hidden, it costs nothing.
local function Wake()
    if Invites.IsAnyUp() then
        frame:Show()
        Check()
    else
        frame:Hide()
    end
end

frame = CreateFrame("Frame", nil, UIParent)
frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
frame:SetFrameStrata("DIALOG")
frame:EnableMouse(false)
frame:Hide()

bar = CreateFrame("StatusBar", nil, frame)
bar:SetSize(BAR_WIDTH, BAR_HEIGHT)
bar:SetPoint("TOP", frame, "TOP", 0, -2)
bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
bar:SetStatusBarColor(1, 0, 0)
local backing = bar:CreateTexture(nil, "BACKGROUND")
backing:SetAllPoints(bar)
backing:SetColorTexture(0, 0, 0, 0.5)
local border = bar:CreateTexture(nil, "OVERLAY")
border:SetTexture("Interface\\CastingBar\\UI-CastingBar-Border")
border:SetSize(256, 64)
border:SetPoint("TOP", bar, "TOP", 0, 25)
text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
text:SetPoint("CENTER", bar, "CENTER", 0, 0)

-- Every frame while an invite is up, so the bar drains smoothly: a
-- subtraction and a SetValue, and the game read only twice a second.
frame:SetScript("OnUpdate", function()
    if GetTime() >= nextCheck then
        Check()
    end
    Draw()
end)

Events.Listen("InvitesChanged", Wake)

-- The window opening or closing moves the bar at once. An empty frame of
-- ours inside it hears that (a child shows and hides with its parent).
local function WatchWindow()
    if dialog == nil and PVPReadyDialog then
        dialog = PVPReadyDialog
        local watcher = CreateFrame("Frame", nil, dialog)
        watcher:SetSize(1, 1)
        watcher:SetPoint("TOPLEFT", dialog, "TOPLEFT", 0, 0)
        local function Moved()
            if frame:IsShown() then
                Check()
            end
        end
        watcher:SetScript("OnShow", Moved)
        watcher:SetScript("OnHide", Moved)
    end
    return dialog ~= nil
end

-- The window comes with Blizzard_LFGUtil, normally loaded before any addon;
-- if not yet, it's watched once it loads. Until then the bar shows at the
-- top of the screen.
if not WatchWindow() then
    local waiter = CreateFrame("Frame")
    waiter:RegisterEvent("ADDON_LOADED")
    waiter:SetScript("OnEvent", function(self)
        if WatchWindow() then
            self:UnregisterAllEvents()
        end
    end)
end

ReadyBar._test = {}
-- The bar's frames: the bar, its text and the frame holding them.
function ReadyBar._test.Frames()
    return bar, text, frame
end
