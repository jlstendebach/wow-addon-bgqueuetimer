# BgQueueTimer

An addon for World of Warcraft: Forever that shows how long you have left to
enter a battleground. When your queue pops, the game's "Your Battleground is
ready!" window gets a bar under its Enter and Leave Queue buttons that drains
as the invite runs out, with the time left on it, red for the last 10
seconds. No more guessing whether you can still finish that fight first.

## Install

Download the latest `BgQueueTimer-<version>.zip` from the repository's **Releases** and unzip it into `World of Warcraft\_forever_\Interface\AddOns\`. Or copy the `BgQueueTimer` folder there yourself. Everything in it is the addon. Everything outside it (this README, `tests/`, `scripts/`, `.github/`) is for development only.

```
wow-addon-bgqueuetimer/
    BgQueueTimer/        <- the addon; copy this folder as-is
    tests/            <- stubbed-client tests
    scripts/          <- release versioning and version stamping
    .github/          <- the test and release workflows
    docs/             <- architecture and decisions
    deploy.bat        <- copies the addon into WoW (development)
    update.bat        <- brings your branch up to date with main, then deploys
    README.md
```

The folder must stay named `BgQueueTimer` to match `BgQueueTimer.toc`.

For development on Windows, `deploy.bat` mirrors the folder into AddOns and stamps the version from git. It shows the commit it deployed (and *+ uncommitted changes* when the addon has edits not committed yet). Run it, then `/reload` in game, or restart WoW if files were added or removed (it says which). It expects WoW in `C:\Program Files (x86)\World of Warcraft`; if yours is elsewhere, create a `deploy.local.bat` next to it (git ignores it) with one line:

```bat
set "ADDONS=D:\Games\World of Warcraft\_forever_\Interface\AddOns"
```

`update.bat` brings the branch you're on up to date with `main`, fetches the release tags, and runs `deploy.bat`. Run it after a pull request is merged.

## Using it

There's nothing to set up. When a battleground is ready, the bar is on the
game's window:

- **The bar** is full when the invite arrives and drains to empty when it
  runs out. It's orange, and red for the last 10 seconds.
- **The text** says the time left, *Expires in 0:42*, rounded up, so it
  says 0:01 until the time is really gone.
- **More than one queue**: the bar follows whichever invite the window
  shows.
- **After a `/reload`** with an invite up, the bar shows the time left as a
  share of the last full invite window seen, not full.

`/bgqt` says the version.

## How it works

The game only tells an addon how many whole seconds an invite has left
(`GetBattlefieldPortExpiration`). The addon notes when each invite started
and how long it was, counts down on the game's clock so the bar moves
smoothly, and checks the game's figure twice a second, correcting itself if
the two differ by more than a second.

The bar is added to the game's own window (`PVPReadyDialog`) as a child, so
it shows, hides and moves with it. Nothing of the game's window is changed:
its Enter button is what accepts the invite, and an addon touching what that
button reads could get the click blocked. `docs/architecture.md` lists the
game's code this relies on.

Files, one folder per module (`docs/architecture.md`), in `BgQueueTimer/`:

**`Core/`**: what every part of the addon shares.

| File | What it does |
| --- | --- |
| `Core.lua` | The in-game text, the version, the slash command and how a time is written |
| `Events.lua` | The events bus: how modules tell each other news without calling each other |
| `Invites.lua` | Watches the battleground queues: when each invite runs out and how long its window is |

**`ReadyBar/`**: the bar on the game's ready window.

| File | What it does |
| --- | --- |
| `ReadyBar.lua` | Adds the bar to the "Your Battleground is ready!" window and keeps it counting down |

Saved data, account-wide (`BgQueueTimerDB`):

| Field | What it is |
| --- | --- |
| `inviteSeconds` | How long the last invite seen from its start lasted, in seconds: the bar's full length after a `/reload` mid-invite |

## Tests

`tests/` loads the addon into a stubbed WoW client, running real Lua 5.1:

```powershell
pip install lupa
python tests/test.py
```

The stub is not the real client. Anything it passes still needs checking in game.

## Releases

Releases are automatic, and nobody sets the version by hand. `BgQueueTimer.toc` says `## Version: @project-version@`; the real version is worked out from the commit messages. Merging into `main` runs `.github/workflows/release.yml`, which, if anything in `BgQueueTimer/` changed since the last release, works out the version (`feat!:` major, `feat:` minor, anything else patch), runs the tests, stamps the version into the `.toc` inside the zip, and publishes the zip as a GitHub release with the commit messages as its notes.
