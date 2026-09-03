# Test plan: search page and swipe navigation

Manual checks for the two features added on `claude/search-swipe-navigation-1yepsn`.
Run the unit tests first (`CadenceTests`, scheme Cadence, macOS); `EntrySearchTests`
covers the matching, ordering, highlighting and swipe thresholds. `SnapshotRenderTests`
writes `8-search*.png` alongside the other pages for a visual once-over.

If Xcode complains that a new file is missing, run `xcodegen generate` (run.sh does
this automatically when a source file is newer than the project).

## Search — Mac

1. Open the app. A magnifying glass sits at the right end of the tab row, directly
   above the settings gear, its icon on the same gutter.
2. Click it (⌘F should also open it; if the system Find menu item claims the key
   instead, note it and use the button). The page slides up full screen: "Search" title, an X at
   the top right, a divider, the search bar, another divider, then the hint text.
   The cursor should already be in the field.
3. Type a word you know is in a note (e.g. part of a sentence you wrote). Results
   appear as you type, newest first, with a match count above them.
4. Each result reads like a Day-page row: icon, `Aug 28` in grey, the time in white,
   the type name at the right in its colour; the answer lines and note beneath. The
   typed word is highlighted with a gold background wherever it appears — in the
   name, the answer lines, or the note.
5. Type a chip word instead (a feeling like `tired`, a health word, a food, a sleep
   symptom). Those entries appear with the chip word highlighted inside its line
   (`Feelings: Tired`).
6. Type a session type name (`focus`). Every focus session appears, `Focus` highlighted
   at the right. With a long history the list caps at 200 and says how many more.
7. Type two words (`sync headache`). Only entries containing both appear; both are
   highlighted. Case and accents don't matter (`cafe` finds `Café`).
8. Type nonsense. "No matches for “…”." appears.
9. Click the small ⓧ in the bar. The field clears and the hint returns.
10. Click a result. The search closes, the Day tab is selected, and the page shows
    that day with the entry in its list. The result's date matches the day title.
11. Click a Wakeup result (search a sleep symptom). The Day page opens on the morning
    that entry was logged for.
12. Reopen search: the field is empty again. Press X to close.
13. Resize the window narrow: the header title shrinks rather than wrapping, the
    results stay in one column, long notes wrap.

## Search — iPhone / iPad

1. Tap the magnifying glass. The keyboard should come up with the field focused
   (if it doesn't on first open, note it — the focus request is deferred one turn
   and may need a longer delay).
2. Keyboard: no auto-capitalisation, the return key reads "Search".
3. Scroll the results: the keyboard dismisses on the first scroll.
4. Tap a result: lands on that day, Day tab selected.
5. Rotate to landscape and back; the header and search bar stay fixed while the
   results scroll under them.

## Swipe — iPhone / iPad (iOS only; nothing changes on the Mac)

1. Day tab, on Today. Swipe **left** anywhere on the page body (grid or list):
   nothing happens (today is the end). Swipe **right**: the page steps to
   yesterday with a light haptic tick; the title changes to the date. Swipe right
   again: two days back. Swipe left: forward one day. Keep swiping left until Today:
   further left swipes do nothing and give no haptic.
2. Scroll the day's list up and down with a vertical drag: the day must not change.
   Drag diagonally (mostly vertical): still no change.
3. A short sideways nudge (under ~60pt, slow) does nothing; a quick flick does step.
4. Week tab: swipe right steps a week back, the title shows the earlier range; left
   steps forward, dead on the current week. The card still scrolls vertically.
5. Month tab: same with months. Year tab: same with years.
6. Swiping on the tab row, the date bar, or the session bar at the bottom does
   nothing (the gesture covers only the page body).
7. Open Settings or the search page and swipe sideways inside it: the page behind
   does not change.
8. With a session running, the bottom bar's buttons still tap normally and swiping
   on the page still pages.
9. Tap a row in the day list after swiping: it still opens the entry (the swipe
   gesture must not swallow taps).
