# Cadence Blocker (Chrome extension)

Pairs with the Cadence macOS app. While a focus session is active, listed sites
redirect to a "blocked" page in this extension.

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
