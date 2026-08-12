# Cadence Blocker (Chrome extension)

Pairs with the Cadence macOS app. While a focus session is active, listed sites
redirect to a "blocked" page in this extension.

**Safari doesn't need this** — Cadence blocks Safari itself over Apple Events.
See [Safari](#safari) below.

## Install (one time)

1. Open `chrome://extensions` in Chrome.
2. Toggle **Developer mode** on (top right).
3. Click **Load unpacked** and pick this folder.

The extension polls `http://127.0.0.1:53117/state` every few seconds. Cadence
serves that endpoint while it's running. No password prompts, no `/etc/hosts`
changes.

## How it works

- `background.js` (service worker) fetches the current `{ active, sites }`
  state from Cadence.
- When a session is active, dynamic `declarativeNetRequest` rules redirect
  matching requests to `blocked.html`.
- When the session ends, the rules are removed.

## Safari

Safari has no "load unpacked" flow — a Safari Web Extension has to ship as a
signed app-extension target — so Cadence drives Safari directly instead. While a
session is active it sweeps the open tabs every two seconds and points any tab
on a blocked host at `http://127.0.0.1:53117/blocked`, served by the app.

The first sweep triggers a macOS prompt asking to let Cadence control Safari
(Settings → Blocked Websites has an **Allow** button for this too). If it was
declined, re-enable Cadence under System Settings → Privacy & Security →
Automation → Safari.

Two differences from the Chrome extension:

- Only top-level tabs are blocked, not subresources or iframes.
- A blocked page paints for a moment before the tab is redirected.

In exchange, the blocked page remembers where the tab came from and navigates
back on its own once the session ends.
