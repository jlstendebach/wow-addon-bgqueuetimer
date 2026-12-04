# Architecture

How BgQueueTimer is split into modules, what each owns, and how they may call
each other. The tests read this document (the public API list and the
events table) and check the code against it, so keep it in step. The method
is the playbook's (wow-addon-development/playbook.md, "Architecture").

## Layers

```
 Features      (one per tab or screen)
                    |
 Shared        (domain logic several features use)
                    |
 Foundation    Core (with the events bus)        UI kit
```

- **Features** are what a player sees and does.
- **Shared** modules hold logic more than one feature needs.
- **Foundation**: Core (text, version, slash command, the events bus, shared
  helpers and services, game watchers) and, once there's a window, the UI
  kit.

## The rules

1. **Calls go down.** A module may call the public API of any module in a
   lower layer. Nothing calls up.
2. **Across only through an API, never in a circle.** One feature may call
   another feature's public API only along a link listed here. Allowed
   today: none.
3. **News goes up as events.** What a lower layer, or a feature with no
   link, needs to hear about is an event on the bus (below).
4. **Data has one owner.** Each module owns its saved data (Modules,
   below). No other module reads or writes it.
5. **Sealed internals.** A module keeps its insides as file-local `local`s
   and exports one table: its API. Module tables live in the addon's
   private namespace (`ns`), never in a global.
6. **Pages belong to their feature.** The window shell only hosts pages;
   each feature registers its own.
7. **Tests belong to the module they test.** Helpers only tests use go
   under `Module._test`, which the addon never uses. Tests touch saved data
   directly only to seed an older save or check what's saved.
8. **The rules are tested.** `tests/test.py` checks every call between
   modules against the layers, the allowed links and the public API list
   below; that every listed name exists; that only Core puts names on the
   addon's own table; and that every event is in the catalogue and is both
   sent and heard.

## Modules

| Module | Folder and files | Owns saved data | Listens to |
|---|---|---|---|
| **Core** | `Core/`: Core, Events, Invites | `BgQueueTimerDB.inviteSeconds` (Invites) | game events: `PLAYER_LOGIN`, `UPDATE_BATTLEFIELD_STATUS` (Invites) |
| **ReadyBar** (feature) | `ReadyBar/`: ReadyBar | none | game: `ADDON_LOADED`, only if the game's window isn't there yet |

## Public APIs

What each module offers the others: the only names another module may use.
`Table.*` means every field of a table of data; `BgQueueTimer.X` is a name on
the addon's own table, which only Core fills.

- **Core**: `Events.Listen`, `Events.Send`, `Events.Unlisten`, `Invites.Get`, `BgQueueTimer.L`, `BgQueueTimer.FormatTime`
- **ReadyBar**: none (a feature; nothing calls it)

## Events

| Event | Sent by | Arguments | When |
|---|---|---|---|

None yet: the bar asks Invites for the time (a call down), and Invites
hears the game's own events.

## The game's code we rely on

Read in Forever's interface code (github.com/Gethe/wow-ui-source, branch
`forever`, build `1.60.1 (71139)`). Check these after a patch:

- **`PVPReadyDialog`** (`Blizzard_LFGUtil/Mainline/PVPHelper.xml` and
  `.lua`): the "Your Battleground is ready!" window. Forever loads it: the
  `.toc` line is `[AllowLoadGameType mainline]`, which takes in Forever
  (camelot) unless a line also says `[ExcludeLoadGameType camelot]`.
  - It's 306 wide; its Enter and Leave Queue buttons are 22 tall, anchored
    25 above its bottom (`BOTTOMRIGHT`/`BOTTOMLEFT` to `BOTTOM`, x -7 / 7);
    nothing else sits below them. The bar goes in that strip.
  - `PVPReadyDialog.activeIndex`: the queue index it shows, set by
    `PVPReadyDialog_Display`. Read only.
  - `PVPReadyDialog.Border` (`DialogBorderTranslucentTemplate`) is a child
    frame: the bar's level is set above it.
  - Its Enter button calls `AcceptBattlefieldPort(activeIndex, true)` from
    its `OnClick`. Nothing of ours is written to the window, so that click
    stays the game's own (a test checks no field is added and its size is
    unchanged).
  - It hides itself when its queue leaves `"confirm"`, and the player can
    close it (the `-` button) with the invite still up; the queue icon's
    menu brings it back.
- **`GetBattlefieldStatus(index)`**: `"confirm"` while an invite is up,
  `"queued"` before it, `"active"` once in.
- **`GetBattlefieldPortExpiration(index)`**: the invite's seconds left
  (warcraft.wiki.gg: seconds, on Forever since 1.60.1). Not documented in
  the game's generated API docs; whether it truncates or rounds is unknown.
- **`GetMaxBattlefieldID()`** and **`UPDATE_BATTLEFIELD_STATUS`** (its
  argument is the queue index, as the game's window reads it).

## Choices made along the way

Defaults chosen while planning, recorded so they can be changed on purpose.

- The bar isn't moved into a window of our own when the game's is closed:
  it lives and dies with the game's window (decisions.md).
