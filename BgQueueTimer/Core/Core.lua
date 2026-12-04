-- BgQueueTimer: what every part of the addon shares. The in-game text (L), the
-- version, the slash command, and how a time is written.

local ADDON_NAME, ns = ...

-- The addon's table, private to its files (each gets it from ns): no global,
-- so no other addon or macro can reach into it. The only globals are what
-- the game needs by name: saved variables, the slash command, named frames.
local BgQueueTimer = {}
ns.BgQueueTimer = BgQueueTimer

BgQueueTimer.VERSION = C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")

-- Every piece of text shown in game. Each one is used somewhere (a test
-- checks); take one out when nothing uses it any more.
BgQueueTimer.L = {
    VERSION = "|cffffd100BgQueueTimer|r %s",
    EXPIRES_IN = "Invite expires in %s",
}
local L = BgQueueTimer.L

-- A time left as a clock: "1:05", "0:42". Rounded up to the whole second,
-- so it says 0:01 until the time is really gone, never 0:00 while there's
-- still time to click Enter.
function BgQueueTimer.FormatTime(seconds)
    local whole = math.ceil(math.max(0, seconds))
    return string.format("%d:%02d", math.floor(whole / 60), whole % 60)
end

-- /bgqt: says the version. The bar needs no settings.
SLASH_BGQUEUETIMER1 = "/bgqt"
SlashCmdList.BGQUEUETIMER = function()
    print(string.format(L.VERSION, tostring(BgQueueTimer.VERSION)))
end
