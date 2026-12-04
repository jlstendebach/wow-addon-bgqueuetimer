"""Loads BgQueueTimer into a stubbed WoW: Forever client (real Lua 5.1) and
checks it: its features, and the rules every addon built this way follows
(docs/architecture.md, the module rules; the .toc, the README and the
in-game text kept in step with the code).

The stub (wowstub.lua) is not the real client: anything here still needs
checking in game.

    pip install lupa
    python tests/test.py
"""
import pathlib
import re
import sys

from lupa import lua51

ADDON = pathlib.Path(__file__).resolve().parent.parent / "BgQueueTimer"
HERE = pathlib.Path(__file__).resolve().parent
TOC = (ADDON / "BgQueueTimer.toc").read_text()
# The files it loads, in order, as paths in the addon folder (the .toc writes
# them the game's way, Core\Core.lua).
FILES = [f.replace("\\", "/") for f in re.findall(r"^([\w\\]+\.lua)\s*$", TOC, re.M)]
TOC_VERSION = re.search(r"^## Version: (.+)$", TOC, re.M).group(1).strip()

results = []


def check(label, cond):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label)


ADDED_GLOBALS = set()   # every global the addon's files define as they load


def client(before_load=""):
    """A fresh client with BgQueueTimer loaded. before_load runs after the stub
    and before the addon, to change what the addon sees at load."""
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute((HERE / "wowstub.lua").read_text())
    lua.execute('__stub.metadata.BgQueueTimer = { Version = "%s" }' % TOC_VERSION)
    lua.execute(before_load)
    ns = lua.eval("{}")
    loader = lua.execute("return function(src, name) return assert(loadstring(src, name)) end")
    names = "(function() local t = {} for k in pairs(_G) do t[#t + 1] = tostring(k) end return t end)()"
    before = set(lua.eval(names).values())
    for name in FILES:
        loader((ADDON / name).read_text(), "@" + name)("BgQueueTimer", ns)
    ADDED_GLOBALS.update(set(lua.eval(names).values()) - before)
    # The tests' handle on the addon. The game has no such global: the addon
    # keeps its table private (ns).
    lua.globals()["BgQueueTimer"] = ns["BgQueueTimer"]
    lua.execute('__stub.Fire("ADDON_LOADED", "BgQueueTimer")')
    lua.execute('__stub.Fire("PLAYER_LOGIN")')
    lua.execute('__stub.Fire("PLAYER_ENTERING_WORLD")')
    return lua.execute, lua.eval


run, ev = client()

# --- Loading -----------------------------------------------------------------
on_disk = sorted(f.relative_to(ADDON).as_posix() for f in ADDON.rglob("*.lua"))
check("the .toc loads every file in the addon's folders, and only those", on_disk == sorted(FILES))
# The README's file list, one table per folder, has every file under its own.
readme = (ADDON.parent / "README.md").read_text()
listed = {"%s/%s" % (folder, f) for folder, table in re.findall(r"^\*\*`(\w+)/`\*\*[^\n]*\n\n((?:\|[^\n]*\n)+)", readme, re.M)
          for f in re.findall(r"^\| `(\w+\.lua)` \|", table, re.M)}
check("the README lists every file under its folder", listed == set(FILES))
check("version read from the .toc", ev("BgQueueTimer.VERSION") == TOC_VERSION)
check("the .toc keeps the placeholder; releases and deploys stamp the real version", TOC_VERSION == "@project-version@")
check("loads with no errors", ev("#__stub.errors") == 0)

# --- The slash command -----------------------------------------------------------
run('SlashCmdList.BGQUEUETIMER("")')
check("/bgqt answers with the version", any(TOC_VERSION in line for line in ev("__stub.printed").values()))

# --- How a time is written ------------------------------------------------------
times = {0: "0:00", 0.2: "0:01", 42: "0:42", 59.5: "1:00", 65: "1:05", 125: "2:05", -3: "0:00"}
got = {t: ev("BgQueueTimer.FormatTime(%s)" % t) for t in times}
check("times read as a clock, rounded up to the whole second (0:01 until it's really gone)", got == times)


# --- The invite bar ----------------------------------------------------------------
BAR_STATE = """(function()
    local bar, text, frame = BgQueueTimer.ReadyBar._test.Frames()
    local _, hi = bar:GetMinMaxValues()
    local p = frame.__point or {}
    local where = p[2] == PVPReadyDialog and p[3] == "BOTTOM" and "under window"
        or p[2] == UIParent and p[3] == "TOP" and ("top " .. tostring(p[5])) or "?"
    return { frame:IsVisible() and bar:IsShown(), text:GetText(), bar:GetValue(), hi, where }
end)()"""
DIALOG_KEYS = "(function() local t = {} for k in pairs(PVPReadyDialog) do t[#t + 1] = tostring(k) end return t end)()"


def bar_state():
    """(shown, text, value, max, where) of the bar as the player sees it."""
    return list(ev(BAR_STATE).values())


# The game's window as it was before the addon loaded, to check nothing of ours is put on it.
run, ev = client("__keysBefore = %s; __heightBefore = PVPReadyDialog.__h" % DIALOG_KEYS)
dialog_keys = set(ev("__keysBefore").values())
dialog_height = ev("__heightBefore")
check("the bar looks like the game's battleground start timer: its size, texture, red, border and font",
      ev('''(function() local bar, text, frame = BgQueueTimer.ReadyBar._test.Frames()
          local c = bar.__barColor
          return frame.__w == 206 and bar.__w == 195 and bar.__h == 13 and c[1] == 1 and c[2] == 0 and c[3] == 0
              and bar.__barTexture == "Interface\\\\TargetingFrame\\\\UI-StatusBar" end)()'''))
run('__stub.SetBattlefield(1, "queued")')
check("nothing shows, and nothing runs, while only queued",
      bar_state()[0] is False and ev("select(3, BgQueueTimer.ReadyBar._test.Frames()):IsShown()") is False)
run('__stub.SetBattlefield(1, "confirm", 90)')
shown, text, value, top, where = bar_state()
check("an invite shows the bar under the ready window, full, with the time left",
      shown and text == "Invite expires in 1:30" and top == 90 and value == 90 and where == "under window")
check("the length of an invite seen from its start is saved", ev("BgQueueTimerDB.inviteSeconds") == 90)
run('__stub.Tick(30)')
shown, text, value, top, where = bar_state()
check("the bar drains with the clock and the text counts down", text == "Invite expires in 1:00" and value == 60)
run('__stub.Tick(0.0625)')
check("the bar moves between whole seconds too, so it drains smoothly", bar_state()[2] == 59.9375)
run('PVPReadyDialog:Hide()')
shown, text, value, top, where = bar_state()
check("the window closed with the invite still up: the bar moves to the top of the screen at once, still counting",
      shown and where == "top -155" and abs(value - 59.9375) < 0.001)
run('PVPReadyDialog:Show(); __stub.Tick(0.0625)')
check("the window open again: the bar goes back under it", bar_state()[4] == "under window")
run('PVPReadyDialog:Hide(); TimerTracker = { timerList = { CreateFrame("Frame"), CreateFrame("Frame") } }')
run('TimerTracker.timerList[2].isFree = true; __stub.Tick(0.5)')
check("at the top, below a battleground start timer the game is showing", bar_state()[4] == "top -179")
run('TimerTracker = nil; PVPReadyDialog:Show(); __stub.Tick(58.875)')
check("still 0:01 half a second before the end", bar_state()[1] == "Invite expires in 0:01")
run('__stub.SetBattlefield(1, "active")')
check("entering: the window and the bar go, and nothing runs",
      ev("PVPReadyDialog:IsShown()") is False and bar_state()[0] is False
      and ev("select(3, BgQueueTimer.ReadyBar._test.Frames()):IsShown()") is False)
added = set(ev(DIALOG_KEYS).values()) - dialog_keys
# activeIndex is the game's own; __children is the stub's note of our watcher frame as its child.
check("nothing of ours is written onto the game's window, nor its size changed"
      + (" (%s)" % ", ".join(sorted(added)) if added - {"activeIndex", "__children"} else ""),
      added <= {"activeIndex", "__children"} and ev("PVPReadyDialog.__h") == dialog_height)
check("no errors through an invite", ev("#__stub.errors") == 0)

# Two queues: the window shows the newest invite, and the bar follows it;
# with the window closed, the one that runs out first.
run, ev = client()
run('__stub.SetBattlefield(1, "queued"); __stub.SetBattlefield(2, "queued")')
run('__stub.SetBattlefield(1, "confirm", 90); __stub.Tick(20)')
run('__stub.SetBattlefield(2, "confirm", 100); __stub.Tick(0.625)')
shown, text, value, top, where = bar_state()
check("a second queue's invite: the bar follows the window to it", shown and top == 100 and text == "Invite expires in 1:40")
run('PVPReadyDialog:Hide()')
shown, text, value, top, where = bar_state()
check("window closed with two invites up: the top bar shows the one that runs out first",
      where == "top -155" and top == 90 and text == "Invite expires in 1:10")

# The game hasn't said the time yet: no bar, until it does.
run, ev = client()
run('__stub.unknownTime = true; __stub.SetBattlefield(1, "queued"); __stub.SetBattlefield(1, "confirm", 90)')
check("no bar while the game hasn't said the time left", bar_state()[0] is False and ev("PVPReadyDialog:IsShown()"))
run('__stub.Tick(2); __stub.unknownTime = false; __stub.Tick(0.625)')
shown, text, value, top, where = bar_state()
check("the bar appears when it does, still counted as an invite seen from its start",
      shown and text == "Invite expires in 1:27" and ev("BgQueueTimerDB.inviteSeconds") == 87)

# The game's time disagrees with ours by more than a second: ours follows.
run, ev = client()
run('__stub.SetBattlefield(1, "queued"); __stub.SetBattlefield(1, "confirm", 90)')
run('__stub.battlefields[1].expiresAt = __stub.now + 20; __stub.Tick(0.625)')
check("a time the game corrects is followed within half a second",
      bar_state()[1] in ("Invite expires in 0:19", "Invite expires in 0:20"))

# A /reload with an invite up: we didn't see it start, so the saved length stands in.
run, ev = client('BgQueueTimerDB = { inviteSeconds = 90 }; __stub.battlefields[1] = { status = "confirm", expiresAt = 40 }')
shown, text, value, top, where = bar_state()
check("after a /reload mid-invite with the window not shown, the bar is at the top of the screen",
      shown and where == "top -155")
run('__stub.Fire("UPDATE_BATTLEFIELD_STATUS", 1)')
shown, text, value, top, where = bar_state()
check("after a /reload mid-invite, the bar is the time left of the saved length, not full",
      shown and top == 90 and value == 40 and text == "Invite expires in 0:40" and where == "under window")
check("an invite not seen from its start doesn't change the saved length", ev("BgQueueTimerDB.inviteSeconds") == 90)
run, ev = client('__stub.battlefields[1] = { status = "confirm", expiresAt = 40 }')
run('__stub.Fire("UPDATE_BATTLEFIELD_STATUS", 1)')
shown, text, value, top, where = bar_state()
check("with nothing saved, a /reload mid-invite starts the bar full",
      shown and top == 40 and ev("BgQueueTimerDB.inviteSeconds == nil"))
run, ev = client()
run('__stub.SetBattlefield(1, "none"); __stub.SetBattlefield(1, "confirm", 50)')
check("straight from no queue to an invite isn't counted as seen from its start", ev("BgQueueTimerDB.inviteSeconds == nil"))

# The game's window not there yet when the addon loads: the bar goes to the
# top until it is, then under it.
run, ev = client('PVPReadyDialog = nil')
run('__stub.SetBattlefield(1, "queued"); __stub.SetBattlefield(1, "confirm", 90)')
check("no game window: the bar shows at the top of the screen, and no error",
      bar_state()[4] == "top -155" and ev("#__stub.errors") == 0)
run('__stub.MakeReadyDialog(); __stub.Fire("ADDON_LOADED", "Blizzard_LFGUtil")')
run('__stub.SetBattlefield(1, "confirm", 80)')
check("once the game's window loads, the bar goes under it", bar_state()[4] == "under window")


# =============================================================================
# The rules (docs/architecture.md). Keep these at the end of the file.
# =============================================================================

# --- Modules -------------------------------------------------------------------
# Every call one file makes into another module is checked against the rules:
# calls go down the layers, across between features only along the allowed
# links, never up; and only to names on the target module's list of public
# APIs, read from the architecture document. A file's module is its folder;
# a folder that's added needs its module here (and in the architecture
# document).
MODULE_FOLDER = {"Core": "Core", "ReadyBar": "ReadyBar"}
MODULE_OF = {name: MODULE_FOLDER[name.split("/")[0]] for name in FILES
             if "/" in name and name.split("/")[0] in MODULE_FOLDER}
LAYER = {"Core": 0, "ReadyBar": 1}
# Feature to feature (the architecture document's rule 2), as ("From", "To").
ALLOWED_ACROSS = set()
ARCHITECTURE = (ADDON.parent / "docs" / "architecture.md").read_text()


def public_apis():
    """{ module: { "Table.name" or "Table.*" } }, from the document's list."""
    section = ARCHITECTURE.split("## Public APIs", 1)[1].split("\n## ", 1)[0]
    apis = {}
    for module, names in re.findall(r"^- \*\*(.+?)\*\*: (.+)$", section, re.M):
        apis[module] = set(re.findall(r"`([\w.*]+)`", names))
    return apis


def module_tables():
    """{ table: file } for every module table (BgQueueTimer.X = X)."""
    owner = {}
    for name in FILES:
        for table in re.findall(r"^BgQueueTimer\.([A-Z]\w*)\s*=\s*\1\s*$", (ADDON / name).read_text(), re.M):
            owner.setdefault(table, name)
    return owner


def module_calls():
    """{ (from file, to file, "Table.name") }: every use a file makes of another
    file's module table, directly (BgQueueTimer.X.f) or through a local alias."""
    owner = module_tables()
    calls = set()
    for name in FILES:
        code = re.sub(r"--[^\n]*", "", (ADDON / name).read_text())
        uses = re.findall(r"BgQueueTimer\.([A-Z]\w+)[.:](\w+)", code)
        for alias, table in re.findall(r"local\s+(\w+)\s*=\s*BgQueueTimer\.([A-Z]\w+)\b(?![.:])", code):
            uses += [(table, field) for field in re.findall(r"(?<![\w.])" + alias + r"[.:](\w+)", code)]
        for table, field in uses:
            if table in owner and owner[table] != name:
                calls.add((name, owner[table], table + "." + field))
    return calls


def breaks_rules(source, target, used, apis):
    a, b = MODULE_OF[source], MODULE_OF[target]
    if a == b:
        return None
    if LAYER[b] > LAYER[a]:
        return "upward"
    if LAYER[b] == LAYER[a] and (a, b) not in ALLOWED_ACROSS:
        return "across without an allowed link"
    api = apis.get(b, set())
    if used not in api and used.split(".")[0] + ".*" not in api:
        return "not in %s's public API" % b
    return None


unplaced = [name for name in FILES if name not in MODULE_OF]
check("every file is in a module's folder" + (" (not placed: %s)" % ", ".join(unplaced) if unplaced else ""), not unplaced)
apis = public_apis()
check("the architecture document lists every module's public API", set(apis) == set(LAYER))
if not unplaced:
    broken = sorted("%s>%s (%s: %s)" % (source, used, target, why) for source, target, used in module_calls()
                    for why in [breaks_rules(source, target, used, apis)] if why)
    check("no calls that break the module rules" + (" (%s)" % "; ".join(broken) if broken else ""), not broken)
    # Every name on the list is one its module defines.
    owner = module_tables()
    sources = {module: "".join((ADDON / f).read_text() for f in FILES if MODULE_OF[f] == module) for module in LAYER}

    def defines(module, name):
        return re.search(r"(?:function\s+%s\s*\(|^%s\s*=)" % (re.escape(name), re.escape(name)), sources[module], re.M)
    stale = sorted(name for module, names in apis.items() for name in names
                   if name.startswith("BgQueueTimer.") and not (module == "Core" and defines(module, name))
                   or not name.endswith(".*") and not name.startswith("BgQueueTimer.")
                   and not (name.split(".")[0] in owner and MODULE_OF[owner[name.split(".")[0]]] == module
                            and defines(module, name)))
    check("every name on the public API lists is defined by its module" + (" (%s)" % ", ".join(stale) if stale else ""),
          not stale)
    # The addon's own table (BgQueueTimer.X that isn't a module table) is Core's:
    # only Core puts things there, and another module uses only what Core's
    # list names, as BgQueueTimer.X.
    root = {}
    for name in FILES:
        code = re.sub(r"--[^\n]*", "", (ADDON / name).read_text())
        for field in re.findall(r"^function\s+BgQueueTimer\.(\w+)\s*\(", code, re.M) + re.findall(r"^BgQueueTimer\.(\w+)\s*=", code, re.M):
            if field not in owner:
                root.setdefault(field, set()).add(name)
    outside = sorted("%s (%s)" % (field, ", ".join(sorted(files))) for field, files in root.items()
                     if any(MODULE_OF[f] != "Core" for f in files))
    check("only Core puts things on the addon's own table" + (" (%s)" % "; ".join(outside) if outside else ""), not outside)
    unlisted = sorted({"%s>BgQueueTimer.%s" % (name, field) for name in FILES if MODULE_OF[name] != "Core"
                       for field in re.findall(r"BgQueueTimer\.(\w+)", re.sub(r"--[^\n]*", "", (ADDON / name).read_text()))
                       if field in root and "BgQueueTimer." + field not in apis["Core"]})
    check("other modules use only the names Core lists on the addon's own table"
          + (" (%s)" % "; ".join(unlisted) if unlisted else ""), not unlisted)

# --- Globals ---------------------------------------------------------------------
# No global addon table: it's private (ns). Its globals are only what the game
# needs by name: saved variables, the slash command, named frames.
check("the addon defines no global BgQueueTimer", "BgQueueTimer" not in ADDED_GLOBALS)
stray = sorted(g for g in ADDED_GLOBALS if g not in ("BgQueueTimerDB", "BgQueueTimerCharDB")
               and not re.match(r"^SLASH_BGQUEUETIMER\d$", g) and not re.match(r"^BgQueueTimer\w+(Button|Frame|Panel)$", g))
check("its only globals are saved variables, the slash command and named frames" + (" (%s)" % ", ".join(stray) if stray else ""),
      not stray)

# --- Test-only helpers -------------------------------------------------------------
# They live under Module._test: the addon itself never reaches them, and none
# is left behind that no test uses.
helpers, misuse = set(), []
for name in FILES:
    code = re.sub(r"--[^\n]*", "", (ADDON / name).read_text())
    helpers |= set(re.findall(r"^function\s+(\w+\._test\.\w+)\s*\(", code, re.M))
    rest = re.sub(r"^\w+\._test = \{\}$|^function\s+\w+\._test\.\w+\s*\(", "", code, flags=re.M)
    misuse += ["%s:%d" % (name, rest.count("\n", 0, m.start()) + 1) for m in re.finditer(r"\b_test\b", rest)]
check("the addon never uses its test-only helpers" + (" (%s)" % ", ".join(misuse) if misuse else ""), not misuse)
tests = pathlib.Path(__file__).read_text()
unused = sorted(h for h in helpers if not re.search(r"\b%s\._test\.%s\b" % (re.escape(h.split(".")[0]), h.split(".")[2]), tests))
check("every test-only helper is used by a test" + (" (unused: %s)" % ", ".join(unused) if unused else ""), not unused)

# --- The events bus -------------------------------------------------------------------
run, ev = client()
run('''
    BgQueueTimer.Events.KNOWN.TestHappened = true
    __got = {}
    BgQueueTimer.Events.Listen("TestHappened", function(a, b) table.insert(__got, "a" .. a .. "x" .. b) end)
    BgQueueTimer.Events.Listen("TestHappened", function() error("listener broke") end)
    BgQueueTimer.Events.Listen("TestHappened", function(a, b, extra) table.insert(__got, "b" .. tostring(extra)) end)
    BgQueueTimer.Events.Send("TestHappened", 7, 3, nil)
''')
check("an event reaches every listener, in order, with its arguments, a broken one reported but not stopping the rest",
      list(ev("__got").values()) == ["a7x3", "bnil"] and ev("#__stub.errors") == 1)
misspelt = ev('(function() return select(2, pcall(BgQueueTimer.Events.Send, "TestHapened")) end)()')
check("a misspelt event name is an error, not silence", "unknown event TestHapened" in str(misspelt))
run('''
    __n = 0
    local function count() __n = __n + 1 end
    BgQueueTimer.Events.Listen("TestHappened", count)
    BgQueueTimer.Events.Unlisten("TestHappened", count)
    BgQueueTimer.Events.Send("TestHappened", 1, 1)
''')
check("a listener that stops listening hears nothing more", ev("__n") == 0)
known = set(re.findall(r"^    (\w+) = true,", (ADDON / "Core" / "Events.lua").read_text(), re.M))
documented = set(re.findall(r"^\| `(\w+)` \|", ARCHITECTURE, re.M))
check("the events the bus knows are the ones the architecture document lists", known == documented)
code = "".join(re.sub(r"--[^\n]*", "", (ADDON / name).read_text()) for name in FILES)
silent = sorted(e for e in known if not re.search(r'Send\("%s"' % e, code))
unheard = sorted(e for e in known if not re.search(r'Listen\("%s"' % e, code))
check("every event is sent somewhere and heard somewhere" + (" (never sent: %s; never heard: %s)" % (silent, unheard)
      if silent or unheard else ""), not silent and not unheard)

# --- In-game text ------------------------------------------------------------------------
# Every string in L is used somewhere.
sources = "".join((ADDON / name).read_text() for name in FILES)
keys = re.findall(r"^    ([A-Z][A-Z0-9_]+) = ", (ADDON / "Core" / "Core.lua").read_text(), re.M)
unused = [k for k in keys if not re.search(r"L\.%s\b" % k, sources)]
check("every string in L is used" + (" (unused: %s)" % ", ".join(unused) if unused else ""), not unused)


print()
failed = [label for label, ok in results if not ok]
print("%d passed, %d failed" % (len(results) - len(failed), len(failed)))
sys.exit(1 if failed else 0)
