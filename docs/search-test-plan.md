# Test plan: search page

Manual checks for the search page. Run the unit tests first (`CadenceTests`, scheme
Cadence, macOS); `EntrySearchTests` covers the matching, ordering and highlighting.
`SnapshotRenderTests` writes `8-search*.png` alongside the other pages for a visual
once-over.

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
   the type name at the right in its colour; what was written beneath. The typed
   word is highlighted with a gold background wherever it appears — in the name
   or in the text.
5. Type a word that used to be a chip (`tired`, a food, a sleep symptom). Entries
   written before the forms collapsed to one text box carry those words inside
   their text now, so they still turn up with the word highlighted.
6. Type a session type name (`focus`). Every focus session appears, `Focus` highlighted
   at the right. With a long history the list caps at 200 and says how many more.
7. Type two words (`sync headache`). Only entries containing both appear; both are
   highlighted. Case and accents don't matter (`cafe` finds `Café`).
8. Type nonsense. "No matches for “…”." appears.
9. Click the small ⓧ in the bar. The field clears and the hint returns.
10. Click a result. The search closes, the Day tab is selected, and the page shows
    that day with the entry in its list. The result's date matches the day title.
11. Click a Wakeup result (search something you wrote about a night). The Day page
    opens on the morning that entry was logged for.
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
