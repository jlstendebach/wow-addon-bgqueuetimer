-- The bar on the game's "Your Battleground is ready!" window (PVPReadyDialog,
-- from Blizzard_LFGUtil): the time left to click Enter, draining as it runs
-- out, red for the last few seconds.
--
-- It's a child of the game's window, in the strip between the Enter / Leave
-- Queue buttons and the window's bottom border, so it shows, hides and moves
-- with it. We only add to that window: nothing of its size, anchors, scripts,
-- functions or fields is changed, because its Enter button accepts the port
-- (AcceptBattlefieldPort) and anything of ours it read could taint that click
-- and get it blocked. Its activeIndex (which queue it's showing) is only read.
-- The game's code this relies on is listed in docs/architecture.md.

local _, ns = ...
local BgQueueTimer = ns.BgQueueTimer
local Invites = BgQueueTimer.Invites
local L = BgQueueTimer.L

local ReadyBar = {}
BgQueueTimer.ReadyBar = ReadyBar

-- The strip under the buttons: they end 25 above the window's bottom, and
-- the border is about 10 thick. 12 tall from 11 up leaves 2 under the
-- buttons. Check in game; these are the numbers to change.
local HEIGHT, INSET_X, BOTTOM = 12, 16, 11
local SOON = 10            -- seconds left at which the bar turns red
local CHECK_EVERY = 0.5    -- seconds between readings of the game's time left
-- The game's cast bar: its texture and colors (casting orange, failed red).
local TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local NORMAL = { 1, 0.7, 0 }
local URGENT = { 1, 0, 0 }

local dialog, holder, bar, text
local expiresAt, length       -- the invite shown, from Invites.Get
local nextCheck = 0
local shownSecond             -- the whole second the text says, redrawn when it changes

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
        local color = second <= SOON and URGENT or NORMAL
        bar:SetStatusBarColor(color[1], color[2], color[3])
    end
end

-- Which queue the window shows and its invite: read a few times a second,
-- which also follows the window when it switches to another queue's invite.
local function Check()
    nextCheck = GetTime() + CHECK_EVERY
    expiresAt, length = Invites.Get(dialog.activeIndex)
    if expiresAt == nil then
        bar:Hide()
        return
    end
    bar:SetMinMaxValues(0, length)
    bar:Show()
end

local function Create(parent)
    dialog = parent
    -- The holder is always shown with the window and drives the bar; the
    -- bar inside hides when there's no time to show.
    holder = CreateFrame("Frame", nil, dialog)
    holder:SetPoint("BOTTOMLEFT", dialog, "BOTTOMLEFT", INSET_X, BOTTOM)
    holder:SetPoint("BOTTOMRIGHT", dialog, "BOTTOMRIGHT", -INSET_X, BOTTOM)
    holder:SetHeight(HEIGHT)
    -- Above the window's border, which is a frame of its own.
    holder:SetFrameLevel(dialog:GetFrameLevel() + 10)

    bar = CreateFrame("StatusBar", nil, holder)
    bar:SetAllPoints(holder)
    bar:SetStatusBarTexture(TEXTURE)
    local background = bar:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(bar)
    background:SetColorTexture(0, 0, 0, 0.5)
    text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", bar, "CENTER", 0, 0)

    holder:SetScript("OnShow", function()
        shownSecond = nil
        Check()
        Draw()
    end)
    -- Every frame while the window is up, so the bar drains smoothly; only
    -- a subtraction and a SetValue, and nothing at all once it's closed.
    holder:SetScript("OnUpdate", function()
        if GetTime() >= nextCheck then
            Check()
        end
        Draw()
    end)
end

-- The game's window comes with Blizzard_LFGUtil, normally loaded before any
-- addon; if not yet, the bar is made when it loads.
local function TryCreate()
    if holder == nil and PVPReadyDialog then
        Create(PVPReadyDialog)
    end
    return holder ~= nil
end

if not TryCreate() then
    local waiter = CreateFrame("Frame")
    waiter:RegisterEvent("ADDON_LOADED")
    waiter:SetScript("OnEvent", function(self)
        if TryCreate() then
            self:UnregisterAllEvents()
        end
    end)
end

ReadyBar._test = {}
-- The bar's frames: the bar, its text and the holder (nil before the game's window exists).
function ReadyBar._test.Frames()
    return bar, text, holder
end
