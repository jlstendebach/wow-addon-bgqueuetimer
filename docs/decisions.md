# Decisions

Why BgQueueTimer works the way it does: each choice with its date, who made it
and the reason, including ideas tried and dropped, and bugs with what really
caused them. Read the part you're about to change first, so a rejected idea
isn't tried again by accident. Add to it as decisions are made.

## The bar on the game's ready window (2026-12-03)

- **Inside the game's window, not beside it** (Josh asked for it embedded
  if possible, below the window if not). It goes in the strip under the
  Enter and Leave Queue buttons: the only free space in the window, about
  15 tall between the buttons and the border. The bar is 12 tall. If it
  looks cramped in game, the fallback Josh named is a bar hanging below the
  window, still parented to it.
- **We add to the window and change nothing of it.** Making the window
  taller was considered and dropped: its art stretches between parts
  anchored to its top and its bottom, and the game sets its height again
  each time it shows. More important, its Enter button accepts the port,
  and a value of ours read on that path could taint the click and get it
  blocked ("Interface action failed because of an AddOn"). So: no fields
  written to it, no size or anchors changed, no hooks on its functions.
  We only read `activeIndex`. (Claude's choice.)
- **No preview command.** Showing the game's window with made-up data to
  check the look would run its code from ours and could taint later
  popups. The look is checked on a real queue pop. (Claude's choice.)
- **The window's length.** The game only says the seconds left. The length
  is the time left when we see the invite start ("queued" to "confirm"),
  saved; after a `/reload` or login with an invite up, the saved length
  stands in, so the bar isn't full with half the time gone. With nothing
  saved yet, it starts full. "none" straight to "confirm" isn't counted as
  a start: at login the status may not be known yet. One length for all
  battlegrounds, not one per kind, until we see they differ. (Claude's
  choice.)
- **Counted on the clock, corrected by the game.** The game's whole
  seconds would make a bar jump, so it counts down on `GetTime()` from the
  first reading, re-read twice a second, corrected only when the game
  differs by more than a second. A whole-second reading can be up to a
  second short, so the bar may end a moment early, never late.
- **The look**: the game's cast bar (its texture, casting orange, red for
  the last 10 seconds), white small text "Expires in 0:42", on black at
  50%. Rounded up, so it says 0:01 until the time is really gone.
- **Draws every frame while the window is up**: a subtraction and a
  `SetValue`, so the bar drains smoothly; nothing runs while it's closed.

## Open items

- Not yet seen in game: the bar's place and look, the time against the
  game's own (and the real window length on Forever), and a `/reload`
  with an invite up.
- When the player closes the window with the invite still up, there's no
  timer anywhere. If that matters, a small timer elsewhere (or in chat)
  could follow.
