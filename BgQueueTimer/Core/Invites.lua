-- Battleground invites (Core, a game watcher): for each queue whose match is
-- ready (status "confirm"), when its invite runs out and how long the whole
-- window is, so a bar can show the time left as a share of the whole.
--
-- The game gives only the seconds left (GetBattlefieldPortExpiration, in
-- whole seconds), never the window's length. When we see an invite start
-- (its queue goes from "queued" to "confirm" while we're watching), the
-- length is the time left at that moment, and it's saved. When we didn't see
-- it start (a /reload or login with an invite already up), the saved length
-- stands in, so the bar doesn't start full with half the time gone.
--
-- The time left is counted down on GetTime() from the first reading, not
-- re-read as it ticks: the game's whole seconds would make the bar jump. It's
-- re-read whenever asked (Get), and the countdown is corrected only when the
-- game disagrees by more than a second (a whole-second reading is up to a
-- second short, so the bar may end a moment early, never late).
--
-- Sends InvitesChanged when a queue's invite comes or goes (or its time
-- becomes known), so a view can wake up without watching every frame.
--
-- Owns the saved field BgQueueTimerDB.inviteSeconds: the length of the last
-- invite seen from its start.

local _, ns = ...
local BgQueueTimer = ns.BgQueueTimer

local Invites = {}
BgQueueTimer.Invites = Invites

local invites = {}      -- queue index -> { expiresAt = GetTime() when it runs out, length = seconds }
local up = {}           -- queue index -> true while its status is "confirm", time known or not
local lastStatus = {}   -- queue index -> the status we last saw ("none", "queued", "confirm", "active", ...)
local watching = false  -- set at login, once the statuses then are known

local function Saved()
    BgQueueTimerDB = BgQueueTimerDB or {}
    return BgQueueTimerDB
end

-- Reads queue index from the game into invites, up and lastStatus.
local function Track(index)
    local status = GetBattlefieldStatus(index)
    up[index] = status == "confirm" or nil
    if status ~= "confirm" then
        invites[index] = nil
        lastStatus[index] = status
        return
    end
    local left = GetBattlefieldPortExpiration(index) or 0
    if left <= 0 then
        -- The game hasn't said yet. Leave the status as it was, so the
        -- invite still counts as seen from its start when the time comes.
        return
    end
    local now = GetTime()
    local invite = invites[index]
    if invite == nil then
        -- Only "queued" to "confirm" is an invite starting: at login, or
        -- straight from "none", it was already running.
        local sawStart = watching and lastStatus[index] == "queued"
        local length = left
        if sawStart then
            Saved().inviteSeconds = left
        else
            length = math.max(left, Saved().inviteSeconds or 0)
        end
        invites[index] = { expiresAt = now + left, length = length }
    elseif math.abs(invite.expiresAt - now - left) > 1 then
        invite.expiresAt = now + left
        invite.length = math.max(invite.length, left)
    end
    lastStatus[index] = status
end

-- Reads queue index from the game; tells the bus if its invite came, went, or
-- got its time.
local function Update(index)
    local wasUp, hadTime = up[index], invites[index] ~= nil
    Track(index)
    if wasUp ~= up[index] or hadTime ~= (invites[index] ~= nil) then
        BgQueueTimer.Events.Send("InvitesChanged")
    end
end

-- The invite of queue index: when it runs out (in GetTime() seconds) and the
-- whole window's length in seconds. nil when that queue has no invite up, or
-- the game hasn't said its time yet. Reads the game each call: cheap, but
-- callers that draw every frame ask a few times a second, not every frame.
function Invites.Get(index)
    if index == nil then
        return nil
    end
    Update(index)
    local invite = invites[index]
    if invite == nil then
        return nil
    end
    return invite.expiresAt, invite.length
end

-- The invite that runs out first, of every queue: its index, when it runs
-- out and its window's length; nil when none has a time. Reads the game.
function Invites.Soonest()
    local best
    for i = 1, GetMaxBattlefieldID() do
        Update(i)
        if invites[i] and (best == nil or invites[i].expiresAt < invites[best].expiresAt) then
            best = i
        end
    end
    if best == nil then
        return nil
    end
    return best, invites[best].expiresAt, invites[best].length
end

-- Whether any queue has an invite up, its time known yet or not. From what
-- was last read: doesn't ask the game.
function Invites.IsAnyUp()
    return next(up) ~= nil
end

-- The game says when a queue changes (UPDATE_BATTLEFIELD_STATUS, with its
-- index). The game's own window hears it first, so Get also reads the game
-- itself rather than waiting for this.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("UPDATE_BATTLEFIELD_STATUS")
frame:SetScript("OnEvent", function(_, event, index)
    if event == "PLAYER_LOGIN" then
        for i = 1, GetMaxBattlefieldID() do
            Update(i)
        end
        watching = true
    elseif watching then
        if index then
            Update(index)
        else
            for i = 1, GetMaxBattlefieldID() do
                Update(i)
            end
        end
    end
end)
