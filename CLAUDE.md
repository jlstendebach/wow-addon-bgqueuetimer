# BgQueueTimer

A World of Warcraft: Forever addon (Interface 16001, a modern client with the
retail APIs). It shows a countdown bar for a battleground invite: below the
game's "Your Battleground is ready!" window (`PVPReadyDialog`), or at the top
of the screen when that's closed. `README.md` describes
every feature and file; read it before changing anything.
`docs/decisions.md` says why things are the way they are, including ideas
tried and dropped: read it before changing a feature. `docs/architecture.md`
sets out the modules, what each owns and how they may call each other: read
it before adding a file or making one part of the addon use another, and keep
it up to date.

This addon is built the way all of Josh's addons are: read
`C:\Users\Josh\Dropbox\Projects\personal\wow-addon-development\playbook.md`
(and its `forever-notes.md` and `ui-principles.md`) before starting work.
When you learn something about the game, or a better way to work, say so, so
it can be added there.

## Rules

- **It depends on the game's own `PVPReadyDialog` and only reads from it**:
  it anchors its bar to it, keeps an empty frame of its own inside it to hear
  it open and close, and reads `activeIndex`; it never writes a field,
  changes its size or anchors, or hooks its functions. Its Enter button
  accepts the port, and taint on that path gets the click blocked. A test
  checks nothing is added to it.
- **One folder.** Everything the addon needs lives in `BgQueueTimer/`;
  everything else (tests, README, workflows) is for development.
- **Text** shown in game goes in the `L` table in `Core/Core.lua`; every
  string there must be used, and nothing unused left behind.
- **No secure frames in the addon's own windows.** A secure button makes its
  parent protected in combat; use a separate overlay.
- **Other addons are references, not sources.** When unsure how a Forever API
  behaves, read how an established addon does it and say what you found.
  Don't copy their code.

## How we work

- **Pick a side.** When there are options, recommend one and say why, briefly;
  the developer may still choose differently. Push back when a request has a
  problem.
- **Just do clear, cheap work.** Ask first only when a change is big or costly
  to redo, or the request is ambiguous; then explain the plan in a few lines
  and ask once.
- **Be honest about what's untested.** The tests use a stub, not the game. Say
  which parts depend on game behavior you couldn't check, and what to look
  for in game. Never claim something works in game unless it was seen there.
- **Explain causes.** For a bug, say what actually went wrong before the fix,
  and whether that's confirmed or only likely.
- **Keep the look consistent.** Follow `ui-principles.md`; new controls match
  the addon's own style. Borrow the game's behavior, not a mismatched look.
- **Comments say why.** Each file starts with what it's for; comments explain
  reasons and game quirks, not what the code obviously does.
- **Short replies.** End with what changed (a few bullets at most), what to
  check in game, the release it makes and the test count, then the commands.
  No recap of the steps taken.

## Every change

1. **Run the tests**, and add tests for what changed:
   ```
   pip install lupa
   python tests/test.py
   ```
   They load the addon into a stubbed client (`tests/wowstub.lua`); extend the
   stub when the addon uses something new. For a bug, write the test that
   reproduces it first.
2. **Never set the version.** `BgQueueTimer.toc` says
   `## Version: @project-version@`, and stays that way: the release works the
   version out from the commit messages. The PR check fails if the line
   changes.
3. **Update the README** wherever the change shows, and `docs/decisions.md`
   with why.
4. If files were added or removed in `BgQueueTimer/`, say to restart WoW rather
   than `/reload` (the game only reads the file list at startup).
5. **Suggest the commands** (see below). Don't commit, push or merge yourself;
   the developer runs them.

## Releases come from commit messages

Merging into `main` releases the addon if anything in `BgQueueTimer/` changed
since the last release (`.github/workflows/release.yml`). The version is
worked out from the commits that changed the addon since then
(`scripts/next-version.sh`), the biggest wins:

| Commit | Release |
|---|---|
| `feat!: ...`, or `BREAKING CHANGE` in the body | major |
| `feat: ...` | minor |
| anything else that changed the addon | patch |
| changes outside `BgQueueTimer/` only | none |

- `feat`: something new a player can see or do. Not a tweak to wording or
  layout of something that exists (that's `fix` or `refactor`).
- `fix`: something that didn't work, or worked wrong, now does.
- `perf`: faster, same behavior. `refactor`: restructured, same behavior.
- `docs`, `test`, `ci`, `chore`: no player-facing change. Even these release
  a patch if they touch `BgQueueTimer/`.
- `!` after the type only for changes that break saved data or how players
  use the addon.

One commit per change, written for players to read: the release notes are
the commit messages.

## Branches and pull requests

`main` is protected: changes reach it only through a pull request, and the
**Tests and commits** check must pass. Josh works on a personal branch and
merges it with a merge commit, so its commits (and their types) reach `main`.

## The commands

End every reply that changes files with one copyable code block, one command
per line (no `&&`, which fails in Windows PowerShell 5.1):

```
git add -A
git commit -m "feat: show something new"
git push
.\deploy.bat
```

End with `.\deploy.bat` only when something in `BgQueueTimer/` changed. After a
merge, suggest `.\update.bat`. Keep git simple: add, commit, push; no amends,
rebases or force pushes unless truly needed.

The commit message is a short Conventional Commit: `type: what changed`,
lowercase, under about 50 characters, no period. Give the pull request's
title (`<Type> - <Scope> - <Short description>`) and summary (a line on what
it's for, a few bullets, what merging releases) only when asked, or when
Josh is clearly ready to open one.

A `CLAUDE.local.md` (not in git) may add personal steps; follow it too.
